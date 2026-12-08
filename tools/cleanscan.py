"""Candidates for /cleanup: module functions nothing calls, and repeated blocks of code.

Usage (from the repo root):
    python3 tools/cleanscan.py [--window N] [paths...]

Paths are files or folders (default: core wow). Dead candidates are searched in the
given paths but checked against every source file (core, wow, locales, tests), so a
narrow scope still sees its callers. A candidate is not proof: a name can be reached
through a string, a table of handlers or _G; read the code before removing it.
"""
import os
import re
import sys
from collections import defaultdict

SOURCE_DIRS = ["core", "wow", "locales"]
TEST_DIRS = ["tests"]

DEF_PATTERNS = [
    re.compile(r"^\s*function\s+([A-Za-z_][\w]*(?:\.[A-Za-z_]\w*)*)[.:]([A-Za-z_]\w*)\s*\("),
    re.compile(r"^\s*([A-Za-z_][\w]*(?:\.[A-Za-z_]\w*)*)\.([A-Za-z_]\w*)\s*=\s*function\b"),
]


def lua_files(paths):
    for path in paths:
        if os.path.isfile(path):
            if path.endswith(".lua"):
                yield path
            continue
        for root, _, names in os.walk(path):
            for name in sorted(names):
                if name.endswith(".lua"):
                    yield os.path.join(root, name)


def read(path):
    with open(path, encoding="utf-8", errors="replace") as handle:
        return handle.read().split("\n")


def strip_comment(line):
    out, quote, i = [], None, 0
    while i < len(line):
        ch = line[i]
        if quote:
            out.append(ch)
            if ch == "\\" and i + 1 < len(line):
                out.append(line[i + 1])
                i += 1
            elif ch == quote:
                quote = None
        elif ch in "\"'":
            quote = ch
            out.append(ch)
        elif line.startswith("--", i):
            break
        else:
            out.append(ch)
        i += 1
    return "".join(out).strip()


def dead_candidates(scope_files):
    sources = list(lua_files(SOURCE_DIRS))
    tests = list(lua_files(TEST_DIRS))
    texts = {path: read(path) for path in set(sources) | set(tests) | set(scope_files)}

    definitions = []
    for path in scope_files:
        for number, line in enumerate(texts[path], 1):
            for pattern in DEF_PATTERNS:
                match = pattern.match(line)
                if match:
                    definitions.append((path, number, match.group(1), match.group(2)))
                    break

    ref = re.compile(r"[.:]\s*([A-Za-z_]\w*)|[\"']([A-Za-z_]\w*)[\"']")

    def index(files):
        uses = defaultdict(list)
        for path in files:
            for number, line in enumerate(texts[path], 1):
                for match in ref.finditer(strip_comment(line)):
                    uses[match.group(1) or match.group(2)].append((path, number))
        return uses

    in_sources, in_tests = index(sources), index(tests)

    def count(uses, name, skip):
        return sum(1 for spot in uses.get(name, ()) if spot != skip)

    found = []
    for path, number, owner, name in definitions:
        if count(in_sources, name, (path, number)):
            continue
        found.append((path, number, owner, name, count(in_tests, name, (path, number))))
    return found


TRIVIAL = re.compile(r"^(end[),]*|else|\}[),]*|\)|return|break|do|then|local \w+|\{)$")


def duplicates(scope_files, window):
    blocks = defaultdict(list)
    key_at, lines_of = {}, {}
    for path in scope_files:
        kept = []
        for number, line in enumerate(read(path), 1):
            code = re.sub(r"\s+", " ", strip_comment(line))
            if code:
                kept.append((number, code))
        lines_of[path] = kept
        for start in range(len(kept) - window + 1):
            chunk = kept[start:start + window]
            meaningful = [c for _, c in chunk if len(c) > 12 and not TRIVIAL.match(c)]
            if len(meaningful) < (window + 1) // 2:
                continue
            key = "\n".join(c for _, c in chunk)
            blocks[key].append((path, start))
            key_at[(path, start)] = key

    def group_of(places):
        key = key_at.get(places[0])
        if key is None or any(key_at.get(p) != key for p in places):
            return None
        return tuple(sorted(blocks[key])) == places and places or None

    reported, seen = [], set()
    for places in sorted({tuple(sorted(v)) for v in blocks.values() if len(v) >= 2}):
        if places in seen:
            continue
        seen.add(places)
        span = window
        while True:
            shifted = tuple((p, s + span - window + 1) for p, s in places)
            if not group_of(shifted):
                break
            seen.add(shifted)
            span += 1
        spots = []
        for path, start in places:
            kept = lines_of[path]
            spots.append("%s:%d-%d" % (path, kept[start][0], kept[min(start + span - 1, len(kept) - 1)][0]))
        reported.append((span, spots))
    reported.sort(key=lambda item: -item[0])
    return reported


def main(argv):
    window = 6
    if len(argv) >= 2 and argv[0] == "--window":
        window = int(argv[1])
        argv = argv[2:]
    scope = sorted(set(lua_files(argv or ["core", "wow"])))
    if not scope:
        print("no Lua files in", " ".join(argv))
        return 2

    print("== Functions no source file calls (%d files scanned)" % len(scope))
    dead = dead_candidates(scope)
    for path, number, owner, name, in_tests in dead:
        note = "  (tests only: %d)" % in_tests if in_tests else ""
        print("%s:%d  %s.%s%s" % (path, number, owner, name, note))
    if not dead:
        print("none")

    print()
    print("== Repeated blocks of %d+ code lines" % window)
    dupes = duplicates(scope, window)
    for span, spots in dupes:
        print("%d lines: %s" % (span, "  ".join(spots)))
    if not dupes:
        print("none")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
