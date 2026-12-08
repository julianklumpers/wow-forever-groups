local _, ns = ...
ns = ns or {}

-- The raids Forever opens on 2026-12-09. Ids are saved and go into
-- whispers' logs: never renumber or reuse one, only append. size: players.
-- bosses: in the order the raid is usually done. Boss names of Hyjal Summit
-- come from OneForAll's data (wowtbc.gg's Forever loot tables), those of
-- Barrow Deeps from the client's achievement as the guides read it before
-- the raids opened (Chillhowl took Deepscar Matriarch's place); the
-- entrance only where it is known (QuestieDB Forever).
-- quests: one done of these attunes the player (none: no attunement known).
-- key: an item (id, from Wowhead's Forever data) that opens part of the
-- raid, quality its rarity (2: green) until WoW tells. art: the raid's
-- loading screen in the client (file id, as OneForAll found it; Barrow
-- Deeps has none, so OneForAll's own picture in media/), area: the picture
-- inside the file { left, right, top, bottom }, aspect: that picture's own
-- width / height. typical: tanks, healers and DPS a raid group usually brings.
-- dungeon: a raid WoW keeps among the dungeons (Upper Blackrock Spire, a
-- dungeon of core/dungeons.lua, its Group Finder activity `lfg`): found
-- with the dungeons' search, listed for always (core/dungeons.lua's own).
-- order: its place among the raids of its size.
local LIST = {
    { id = "barrow", name = "Barrow Deeps", short = "BD", size = 10, level = 60, about = "Beneath Mount Hyjal",
        bosses = { "Chillhowl", "Elder Tangleclaw", "Khalith the Dreadspinner", "Well of Sorrow",
            "Amethrax", "Del'lynar Songwood", "Ravus and Darlissa", "Sonya Darkhallow" },
        key = { item = 277136, name = "Brooch of the Wardens", quality = 2 }, typical = { T = 2, H = 3, D = 5 },
        art = { file = "Interface\\AddOns\\ForeverGroups\\media\\raids\\barrow-deeps", area = { 0, 1, 0, 1 },
            aspect = 3 } },
    { id = "hyjal", name = "Hyjal Summit", short = "HS", size = 20, level = 60, about = "Summit of Mount Hyjal",
        bosses = { "Bandalar", "Ancient of Decay", "Time-Lost Battalion", "Sylvestris Dusksong", "Old Gloomlurker",
            "Gharalis the Abyssal", "Kathris the Haunted", "Anara Chillwind", "Elder Minderel", "Tracker Stillwind",
            "Council of Thorns", "Nythus the Dreambound", "The Wild King" }, typical = { T = 3, H = 5, D = 12 },
        art = { file = 131847, area = { 0.02, 0.98, 0.27, 0.80 }, aspect = 2.415 } },
    { id = "onyxia", name = "Onyxia's Lair", short = "ONY", size = 40, level = 60, about = "Dustwallow Marsh",
        bosses = { "Onyxia" }, entrance = { map = 1445, x = 0.526, y = 0.768 },
        quests = { Alliance = 6502, Horde = 6602 }, typical = { T = 3, H = 10, D = 27 },
        art = { file = 131863, area = { 0.03, 0.97, 0.20, 0.80 }, aspect = 2.089 } },
    { id = "ubrs", name = "Upper Blackrock Spire", short = "UBRS", size = 10, level = 60, about = "Blackrock Mountain",
        dungeon = "29", lfg = 837, order = 0,
        bosses = { "Pyroguard Emberseer", "Solakar Flamewreath", "Goraluk Anvilcrack", "Warchief Rend Blackhand",
            "The Beast", "General Drakkisath" },
        entrance = { map = 1427, x = 0.348, y = 0.840 }, typical = { T = 2, H = 3, D = 5 },
        art = { file = "Interface\\Glues\\LoadingScreens\\LoadScreenBlackrockSpire",
            area = { 0.115, 0.885, 0.25, 0.82 }, aspect = 2.7 } },
}

-- Onyxia's attunement per faction, from QuestieDB Forever (quests, their
-- order and who starts them): where it starts, then its steps, each done
-- once its last quest is. title: the quest a step is named after (WoW's
-- name for it when known, cut at a comma: "The Test of Skulls, Scryer");
-- places: zones (map: WoW's map, for its name in the player's language; to:
-- a zone it leads on to) and dungeons (an id of core/dungeons.lua); elite:
-- elite enemies outside a dungeon, a group needed. item: the amulet that
-- attunes, quality its rarity (3: blue) until WoW tells.
local ONYXIA = LIST[3]
ONYXIA.attunement = {
    item = 16309, itemName = "Drakefire Amulet", quality = 3,
    Alliance = {
        start = { npc = "Helendis Riverhorn", short = "Helendis", quest = 4182, level = 48,
            map = 1428, zone = "Burning Steppes", x = 0.8582, y = 0.6895 },
        steps = {
            { title = 4182, quests = { 4182, 4183, 4184, 4185, 4186, 4223, 4224 },
                places = { { map = 1428, name = "Burning Steppes" } } },
            { title = 4241, quests = { 4241, 4242, 4264, 4282, 4322 }, places = { { dungeon = "25" } } },
            { title = 6403, quests = { 6402, 6403, 6501 }, places = { { map = 1453, name = "Stormwind City" } } },
            { title = 6502, quests = { 6502 },
                places = { { dungeon = "29" }, { map = 1452, name = "Winterspring" } } },
        },
    },
    Horde = {
        start = { npc = "Warlord Goretooth", short = "Goretooth", quest = 4903, level = 55,
            map = 1418, zone = "Badlands", x = 0.0581, y = 0.4752 },
        steps = {
            { title = 4903, quests = { 4903 }, places = { { map = 1418, name = "Badlands" }, { dungeon = "28" } } },
            { title = 4974, quests = { 4941, 4974 },
                places = { { map = 1454, name = "Orgrimmar" }, { dungeon = "29" } } },
            { title = 6567, quests = { 6566, 6567, 6568, 6569 },
                places = { { map = 1443, name = "Desolace", to = { map = 1422, name = "Western Plaguelands" } },
                    { dungeon = "29" } } },
            { title = 6582, quests = { 6570, 6582, 6583, 6584, 6585 }, elite = true,
                places = { { map = 1445, name = "Dustwallow Marsh" } } },
            { title = 6602, quests = { 6601, 6602 }, places = { { dungeon = "29" } } },
        },
    },
}

-- English names of the quests above (WoW's own, in the player's language,
-- replace them once it has them).
local QUEST_NAMES = {
    [4182] = "Dragonkin Menace", [4183] = "The True Masters", [4184] = "The True Masters",
    [4185] = "The True Masters", [4186] = "The True Masters", [4223] = "The True Masters",
    [4224] = "The True Masters", [4241] = "Marshal Windsor", [4242] = "Abandoned Hope",
    [4264] = "A Crumpled Up Note", [4282] = "A Shred of Hope", [4322] = "Jail Break!",
    [6402] = "Stormwind Rendezvous", [6403] = "The Great Masquerade", [6501] = "The Dragon's Eye",
    [6502] = "Drakefire Amulet", [4903] = "Warlord's Command", [4941] = "Eitrigg's Wisdom",
    [4974] = "For The Horde!", [6566] = "What the Wind Carries", [6567] = "The Champion of the Horde",
    [6568] = "The Testament of Rexxar", [6569] = "Oculus Illusions", [6570] = "Emberstrife",
    [6582] = "The Test of Skulls, Scryer", [6583] = "The Test of Skulls, Somnus",
    [6584] = "The Test of Skulls, Chronalis", [6585] = "The Test of Skulls, Axtroz", [6601] = "Ascension...",
    [6602] = "Blood of the Black Dragon Champion",
}

-- byActivity: WoW's Group Finder activity of each raid, read in game
-- (Raids.setActivity); lfg: that activity, once known.
-- byDungeon: the raids WoW keeps among the dungeons, by dungeon id.
local Raids = { list = LIST, byId = {}, byActivity = {}, byDungeon = {}, QUEST_NAMES = QUEST_NAMES }

for _, raid in ipairs(LIST) do
    Raids.byId[raid.id] = raid
    if raid.dungeon then
        Raids.byDungeon[raid.dungeon] = raid
    end
end

-- Whether no other raid has this raid's size (so a lockout or activity
-- of that size can only be its).
function Raids.onlyOfSize(id)
    local raid = Raids.byId[id]
    for _, other in ipairs(LIST) do
        if other ~= raid and raid and other.size == raid.size then
            return false
        end
    end
    return raid ~= nil
end

-- The raids by size, smallest first: { { size, raids } }, each size's raids
-- in their order.
function Raids.bySize()
    local sizes, bySize = {}, {}
    for i, raid in ipairs(LIST) do
        if not bySize[raid.size] then
            bySize[raid.size] = { size = raid.size, raids = {} }
            sizes[#sizes + 1] = bySize[raid.size]
        end
        table.insert(bySize[raid.size].raids, { raid = raid, at = i })
    end
    table.sort(sizes, function(a, b)
        return a.size < b.size
    end)
    for _, group in ipairs(sizes) do
        table.sort(group.raids, function(a, b)
            local orderA, orderB = a.raid.order or a.at, b.raid.order or b.at
            if orderA ~= orderB then
                return orderA < orderB
            end
            return a.at < b.at
        end)
        for i, item in ipairs(group.raids) do
            group.raids[i] = item.raid
        end
    end
    return sizes
end

function Raids.get(id)
    return Raids.byId[id]
end

-- The raid a Group Finder activity is for, by its name (English clients)
-- or else by its size, as only one raid WoW lists as a raid has each size:
-- nil for any other (and for those it keeps among the dungeons).
-- dungeon: the activity is one of a dungeon (Upper Blackrock Spire has ten
-- players too). Returns the raid, or nil.
function Raids.match(name, size, dungeon)
    if dungeon then
        return nil
    end
    local lower = type(name) == "string" and string.lower(name) or ""
    for _, raid in ipairs(LIST) do
        if not raid.dungeon and string.find(lower, string.lower(raid.name), 1, true) then
            return raid
        end
    end
    for _, raid in ipairs(LIST) do
        if not raid.dungeon and size == raid.size then
            return raid
        end
    end
    return nil
end

function Raids.setActivity(activity, raid, localName)
    Raids.byActivity[activity] = raid
    raid.lfg = raid.lfg or activity
    if type(localName) == "string" and localName ~= "" and localName ~= raid.name then
        Raids.localNames[raid.id] = localName
    end
end

-- The names in the player's language: the Group Finder's, once read.
Raids.localNames = {}

function Raids.name(id)
    local raid = Raids.byId[id]
    if raid and raid.dungeon and ns.Dungeons then
        return ns.Dungeons.name(raid.dungeon)
    end
    return Raids.localNames[id] or Raids.englishName(id)
end

-- For whispers, which stay English.
function Raids.englishName(id)
    local raid = Raids.byId[id]
    return raid and raid.name or tostring(id)
end

-- The raid's picture cut to fill a place of this width / height from its
-- middle: the file and { left, right, top, bottom }, or nil without one.
function Raids.art(id, aspect)
    local raid = Raids.byId[id]
    local art = raid and raid.art
    if not art or not (aspect and aspect > 0) then
        return nil
    end
    local l, r, t, b = art.area[1], art.area[2], art.area[3], art.area[4]
    if aspect >= art.aspect then
        local part = (b - t) * art.aspect / aspect
        t = t + ((b - t) - part) / 2
        return art.file, { l, r, t, t + part }
    end
    local part = (r - l) * aspect / art.aspect
    l = l + ((r - l) - part) / 2
    return art.file, { l, l + part, t, b }
end

-- Whether a player of this faction (WoW's "Alliance"/"Horde") with these
-- quests done (function(questId) -> boolean) may enter: true without an
-- attunement, nil when it can't be told.
function Raids.attuned(id, faction, isDone)
    local raid = Raids.byId[id]
    if not raid or not raid.quests then
        return true
    end
    local quest = raid.quests[faction]
    if not quest or type(isDone) ~= "function" then
        return nil
    end
    return isDone(quest) == true
end

-- Whether the player has the raid's key: true or false, nil without a key
-- or when it can't be told. count: function(item) -> how many the player
-- has, bank included.
function Raids.hasKey(id, count)
    local raid = Raids.byId[id]
    if not raid or not raid.key or type(count) ~= "function" then
        return nil
    end
    local n = tonumber(count(raid.key.item))
    if not n then
        return nil
    end
    return n > 0
end

-- How far a player of this faction is in the raid's attunement:
-- { steps (the faction's), done = { [step] = true }, current (the first step
-- not done; one past the last when all are), started (a quest of it done or
-- in the log), quests = { [step] = { { quest, done, on } } } (all done once
-- their step is), count = { [step] = how many of its quests are done } },
-- or nil without one. isDone, isOn: function(questId) ->
-- boolean (done; in the quest log).
function Raids.attunementProgress(id, faction, isDone, isOn)
    local raid = Raids.byId[id]
    local chain = raid and raid.attunement and raid.attunement[faction]
    if not chain then
        return nil
    end
    local progress = { steps = chain.steps, done = {}, quests = {}, count = {}, started = false }
    for i, step in ipairs(chain.steps) do
        progress.done[i] = isDone(step.quests[#step.quests]) == true
        progress.quests[i], progress.count[i] = {}, 0
        for _, quest in ipairs(step.quests) do
            local state = { quest = quest, done = progress.done[i] or isDone(quest) == true,
                on = isOn ~= nil and isOn(quest) == true }
            progress.quests[i][#progress.quests[i] + 1] = state
            progress.count[i] = progress.count[i] + (state.done and 1 or 0)
            if state.done or state.on then
                progress.started = true
            end
        end
        if not progress.done[i] and not progress.current then
            progress.current = i
        end
    end
    progress.current = progress.current or #chain.steps + 1
    return progress
end

ns.Raids = Raids
return Raids
