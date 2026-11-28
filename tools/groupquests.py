#!/usr/bin/env python3
"""Group and elite quests outside dungeons, from the Forever QuestieDB, in two steps:

  python3 tools/groupquests.py ids  "<AddOns>/QuestieDB"
      writes probe/ForeverGroupsProbe/QuestTagIds.lua: the quests to ask WoW about (/fgp questtags);
  python3 tools/groupquests.py bake "<AddOns>/QuestieDB" "<AddOns>/Questie" "<SavedVariables>/ForeverGroupsProbe.lua"
      writes core/groupquestdata.lua: those WoW tags Elite or Group (Questie's Era corrections on top).

Offline nothing tells an elite quest from another; WoW does (C_QuestLog.GetQuestTagInfo), also for quests not
in the quest log, as Questie relies on.
"""
import os
import re
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from questiedb import QuestieDB  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ALLIANCE, HORDE = 1 | 4 | 8 | 64, 2 | 16 | 32 | 128
ELITE, GROUP = 1, 1
ORDER = {"Era": 1, "Tbc": 2, "Wotlk": 3, "Cata": 4, "MoP": 5}
NOT_GROUP_TAGS = {81, 62, 41}


def text(value):
    return value.decode("utf-8", "replace") if isinstance(value, bytes) else value


def part(starters, index):
    if isinstance(starters, list):
        return (starters[index] if len(starters) > index else None) or []
    if isinstance(starters, dict):
        return starters.get(index + 1) or []
    return []


def faction(races):
    races = (races or 0) & 0xFF
    alliance, horde = races & ALLIANCE, races & HORDE
    if alliance and not horde:
        return "Alliance"
    if horde and not alliance:
        return "Horde"
    return None


def giver(db, quest, area_map):
    """The first quest giver with a place on a map: name, map, x, y (0..1)."""
    zone = quest.get("zoneOrSort")
    for kind, ids in (("npc", part(quest.get("startedBy"), 0)), ("object", part(quest.get("startedBy"), 1))):
        for entity_id in ids:
            entity = db.npc(entity_id) if kind == "npc" else db.object(entity_id)
            if not entity or not isinstance(entity.get("spawns"), dict):
                continue
            spawns = entity["spawns"]
            areas = sorted(spawns, key=lambda a: (a != zone, a))
            for area in areas:
                points = spawns[area]
                if area in area_map and area_map[area] and points and isinstance(points[0], list):
                    x, y = points[0][0], points[0][1]
                    if x is None or y is None or x < 0 or y < 0:
                        continue
                    return text(entity.get("name")), area_map[area], round(x / 100, 3), round(y / 100, 3)
    return None


def candidates(db):
    area_map, dungeons = db.area_to_map(), db.dungeon_areas()
    found = []
    for quest_id in db.ids("Quest"):
        quest = db.quest(quest_id)
        level = quest.get("questLevel")
        zone = quest.get("zoneOrSort") or 0
        if not quest.get("name") or not isinstance(level, int) or not 1 <= level <= 60:
            continue
        if quest.get("requiredClasses") or quest.get("requiredSkill") or zone <= 0 or zone in dungeons:
            continue
        place = giver(db, quest, area_map)
        if not place:
            continue
        found.append({
            "id": quest_id, "name": text(quest["name"]), "level": level,
            "requires": quest.get("requiredLevel") or 1, "faction": faction(quest.get("requiredRaces")),
            "giver": place[0], "map": place[1], "x": place[2], "y": place[3],
            "zone": area_map.get(zone) or place[1],
        })
    return found


def lua_string(value):
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def write_ids(db):
    ids = [quest["id"] for quest in candidates(db)]
    path = os.path.join(ROOT, "probe", "ForeverGroupsProbe", "QuestTagIds.lua")
    lines = ["local _, probe = ...", "",
             "-- Written by tools/groupquests.py ids: the quests /fgp questtags asks WoW about.",
             "-- luacheck: push no max line length", "probe.questTagIds = {"]
    for start in range(0, len(ids), 20):
        lines.append("    " + ", ".join(str(i) for i in ids[start:start + 20]) + ",")
    lines += ["}", "-- luacheck: pop", ""]
    with open(path, "w", encoding="utf-8") as handle:
        handle.write("\n".join(lines))
    print("%s: %d quests" % (path, len(ids)))


def corrections(questie):
    """Questie's tag corrections that hold for Era (Forever): id -> tag id."""
    path = os.path.join(questie, "Database", "Corrections", "questTagInfoCorrections.lua")
    result = {}
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            match = re.match(r"\s*\[(\d+)\]\s*=\s*(.*?)\{(\d+),", line)
            if not match:
                continue
            condition = match.group(2)
            holds = True
            for op, other in re.findall(r"Expansions\.Current\s*([<>=~]=?|==)\s*Expansions\.(\w+)", condition):
                era, value = ORDER["Era"], ORDER.get(other, 99)
                holds = holds and {"==": era == value, "~=": era != value, ">=": era >= value, "<=": era <= value,
                                   ">": era > value, "<": era < value}[op]
            if holds:
                result[int(match.group(1))] = int(match.group(3))
    return result


def probe_tags(saved):
    """id -> (tag id, 0 for no tag; suggested size or None) from /fgp questtags, read with the project's Lua."""
    script = ('dofile(os.getenv("FG_PROBE_SV")) local t = ForeverGroupsProbeDB and ForeverGroupsProbeDB.questTags '
              'if not t then os.exit(2) end '
              'for id, v in pairs(t) do if v == false then print(id, 0, 0) '
              'elseif type(v) == "table" then print(id, tonumber(v[1]) or 0, tonumber(v[3]) or 0) end end')
    lua = os.path.join(ROOT, ".lua51", "bin", "lua")
    result = subprocess.run([lua, "-e", script], capture_output=True, text=True,
                            env=dict(os.environ, FG_PROBE_SV=saved))
    if result.returncode == 2:
        sys.exit("no questTags in %s: run /fgp questtags in game, then /reload" % saved)
    result.check_returncode()
    tags = {}
    for line in result.stdout.splitlines():
        quest_id, tag, size = (int(v) for v in line.split())
        tags[quest_id] = (tag, size if size >= 2 else None)
    return tags


def bake(db, questie, saved):
    tags, fixes = probe_tags(saved), corrections(questie)
    rows = []
    for quest in candidates(db):
        tag, size = tags.get(quest["id"], (None, None))
        tag = fixes.get(quest["id"], tag)
        if tag in (None, 0) or tag in NOT_GROUP_TAGS or tag != ELITE:
            continue
        quest["size"] = size if size and size >= 2 else None
        rows.append(quest)
    path = os.path.join(ROOT, "core", "groupquestdata.lua")
    lines = [
        "local _, ns = ...", "ns = ns or {}", "",
        "-- Written by tools/groupquests.py from the Forever QuestieDB (GPL-3.0; data by Questie's authors:",
        "-- Muehe, TheCrux (BreakBB), Drejjmit, Dyaxler, Cheeq, TechnoHunter, Yttrium and everyone else),",
        "-- and WoW's own quest tags (/fgp questtags). This file is under the GPL-3.0. Do not edit by hand.",
        "-- luacheck: push no max line length", "local QUESTS = {",
    ]
    for q in sorted(rows, key=lambda r: (r["level"], r["id"])):
        fields = ["id = %d" % q["id"], "name = %s" % lua_string(q["name"]), "level = %d" % q["level"],
                  "requires = %d" % q["requires"]]
        if q["faction"]:
            fields.append("faction = %s" % lua_string(q["faction"]))
        if q["size"]:
            fields.append("size = %d" % q["size"])
        fields += ["zone = %d" % q["zone"], "giver = %s" % lua_string(q["giver"]), "map = %d" % q["map"],
                   "x = %s" % q["x"], "y = %s" % q["y"]]
        lines.append("    { " + ", ".join(fields) + " },")
    lines += ["}", "-- luacheck: pop", "", "ns.GroupQuestData = QUESTS", ""]
    with open(path, "w", encoding="utf-8") as handle:
        handle.write("\n".join(lines))
    print("%s: %d group and elite quests" % (path, len(rows)))


def main():
    if len(sys.argv) < 3 or sys.argv[1] not in ("ids", "bake"):
        sys.exit(__doc__)
    db = QuestieDB(sys.argv[2])
    if sys.argv[1] == "ids":
        write_ids(db)
    else:
        bake(db, sys.argv[3], sys.argv[4])


if __name__ == "__main__":
    main()
