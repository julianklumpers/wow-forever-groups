"""Reads the Forever QuestieDB addon's baked data (its .toc metadata: base64 CBOR rows).

    from questiedb import QuestieDB
    db = QuestieDB("<AddOns>/QuestieDB")
    db.quest(176)  # {"name": ..., "questLevel": ..., ...}

QuestieDB is GPL-3.0 (Questie's data authors); see core/groupquestdata.lua for what is taken.
"""
import base64
import os
import re
import struct

QUEST_FIELDS = {1: "name", 2: "startedBy", 4: "requiredLevel", 5: "questLevel", 6: "requiredRaces",
                7: "requiredClasses", 17: "zoneOrSort", 18: "requiredSkill", 23: "questFlags", 24: "specialFlags",
                12: "preQuestGroup", 13: "preQuestSingle", 27: "breadcrumbForQuestId"}
NPC_FIELDS = {1: "name", 7: "spawns", 9: "zoneID"}
OBJECT_FIELDS = {1: "name", 4: "spawns", 5: "zoneID"}


class Reader:
    def __init__(self, data):
        self.data, self.pos = data, 0

    def byte(self):
        value = self.data[self.pos]
        self.pos += 1
        return value

    def take(self, size):
        chunk = self.data[self.pos:self.pos + size]
        self.pos += size
        return chunk

    def length(self, info):
        if info < 24:
            return info
        size = {24: 1, 25: 2, 26: 4, 27: 8}[info]
        return int.from_bytes(self.take(size), "big")

    def item(self):
        head = self.byte()
        major, info = head >> 5, head & 31
        if major == 0:
            return self.length(info)
        if major == 1:
            return -1 - self.length(info)
        if major == 2:
            return self.take(self.length(info))
        if major == 3:
            return self.take(self.length(info)).decode("utf-8", "replace")
        if major == 4:
            return [self.item() for _ in range(self.length(info))]
        if major == 5:
            result = {}
            for _ in range(self.length(info)):
                key = self.item()
                result[key] = self.item()
            return result
        if major == 6:
            self.length(info)
            return self.item()
        if info == 20:
            return False
        if info == 21:
            return True
        if info in (22, 23):
            return None
        if info == 25:
            return half(self.take(2))
        if info == 26:
            return struct.unpack(">f", self.take(4))[0]
        if info == 27:
            return struct.unpack(">d", self.take(8))[0]
        raise ValueError("CBOR simple value %d" % info)


def half(raw):
    bits = int.from_bytes(raw, "big")
    sign, exponent, fraction = bits >> 15, (bits >> 10) & 31, bits & 1023
    if exponent == 0:
        value = fraction * 2 ** -24
    elif exponent == 31:
        value = float("inf")
    else:
        value = (1 + fraction / 1024) * 2 ** (exponent - 15)
    return -value if sign else value


def cbor(text):
    return Reader(base64.b64decode(text)).item()


def lua_list(value):
    """CBOR arrays and Lua-style maps keyed 1..n both as a Python list."""
    if isinstance(value, list):
        return value
    if isinstance(value, dict):
        return [value[k] for k in sorted(k for k in value if isinstance(k, int))]
    return []


class QuestieDB:
    def __init__(self, folder):
        self.folder = folder
        self.meta = {}
        toc = os.path.join(folder, "QuestieDB_Forever.toc")
        with open(toc, encoding="utf-8") as handle:
            for line in handle:
                match = re.match(r"^## (X-[^:]+): (.*)$", line.rstrip("\n"))
                if match:
                    self.meta[match.group(1)] = match.group(2)

    def stored(self, key):
        value = self.meta.get(key)
        if value is None:
            return None
        count = re.match(r"^~(\d+)~$", value)
        if count:
            return "".join(self.meta[key + "-" + str(i)] for i in range(1, int(count.group(1)) + 1))
        return value

    def ids(self, prefix):
        pattern = re.compile(r"^X-" + prefix + r"-(\d+)-S$")
        return sorted(int(m.group(1)) for m in (pattern.match(k) for k in self.meta) if m)

    def row(self, prefix, entity_id, fields):
        scalar = self.stored("X-%s-%d-S" % (prefix, entity_id))
        if scalar is None:
            return None
        row = cbor(scalar)
        if isinstance(row, list):
            row = {i + 1: value for i, value in enumerate(row)}
        result = {}
        for index, name in fields.items():
            value = row.get(index)
            if value is None:
                table = self.stored("X-%s-%d-%d" % (prefix, entity_id, index))
                value = cbor(table) if table is not None else None
            if value is not None:
                result[name] = value
        return result

    def quest(self, quest_id):
        return self.row("Quest", quest_id, QUEST_FIELDS)

    def npc(self, npc_id):
        return self.row("Npc", npc_id, NPC_FIELDS)

    def object(self, object_id):
        return self.row("Object", object_id, OBJECT_FIELDS)

    def area_to_map(self):
        """areaId -> uiMapId, the Forever table and its overrides."""
        mapping = {}
        path = os.path.join(self.folder, "support", "Forever", "Zones", "areaIdToUiMapId.lua")
        with open(path, encoding="utf-8") as handle:
            for match in re.finditer(r"\[(\d+)\]\s*=\s*(\d+)", handle.read()):
                mapping.setdefault(int(match.group(1)), int(match.group(2)))
        return mapping

    def dungeon_areas(self):
        areas = set()
        path = os.path.join(self.folder, "support", "Forever", "Zones", "dungeons.lua")
        with open(path, encoding="utf-8") as handle:
            for match in re.finditer(r"^\s*\[(\d+)\]\s*=\s*\{", handle.read(), re.M):
                areas.add(int(match.group(1)))
        return areas
