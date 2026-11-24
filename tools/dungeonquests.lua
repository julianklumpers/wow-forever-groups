-- Writes core/dungeonquestdata.lua from the ForeverDungeonJournal addon's data:
--   .lua51/bin/lua tools/dungeonquests.lua "<AddOns>/ForeverDungeonJournal" > core/dungeonquestdata.lua
-- Only facts are taken (quest ids, names, levels, faction, class and race
-- limits, the quest giver's name and map position, chain steps); none of the
-- journal's own texts.

local dir = assert(arg[1], "usage: lua tools/dungeonquests.lua <ForeverDungeonJournal folder>")

local FDJ = { Constants = { ALBA_FAIRMOON_LOCATION = "Alba Fairmoon, Sentinel Hill inn, Westfall" } }
setmetatable(FDJ, { __index = function(t, k)
    local v = {}
    rawset(t, k, v)
    return v
end })
local dummy
dummy = setmetatable({}, { __index = function()
    return dummy
end, __call = function()
    return dummy
end })
setmetatable(_G, { __index = function()
    return dummy
end })
for _, file in ipairs({ "Dungeons", "QuestMaps", "QuestChains", "QuestRewards", "QuestShareability",
    "QuestUpdates" }) do
    local chunk = assert(loadfile(dir .. "/Data/" .. file .. ".lua"))
    chunk("ForeverDungeonJournal", FDJ)
end
setmetatable(_G, nil)

local Dungeons = assert(loadfile("core/dungeons.lua"))(nil, {})
local ourId = {}
for _, dungeon in ipairs(Dungeons.list) do
    ourId[dungeon.name] = dungeon.id
end

local function round(v)
    return math.floor(v * 1000 + 0.5) / 1000
end

local function place(map)
    if type(map) == "table" and type(map.mapID) == "number" and map.x and map.y then
        return map.mapID, round(map.x), round(map.y)
    end
end

-- The quest giver's name: the map pin's target, else the pickup text up to
-- its first comma when that is a name; an item or object start by its name.
local function giverOf(pickup, map, startItem, startObject)
    if type(startItem) == "table" and type(startItem[2]) == "string" then
        return nil, startItem[2]
    end
    if type(startObject) == "table" and type(startObject[1]) == "string" then
        return nil, startObject[1]
    end
    if type(map) == "table" and type(map.targetName) == "string" then
        return map.targetName
    end
    local name = type(pickup) == "string" and pickup:match("^([^,]+),")
    local sentence = name and (name:find("%l%l+ %l%l+ ") or name:lower():find("^inside") or name:find("^From "))
    if name and #name <= 32 and not sentence then
        return name
    end
end

local function isInside(entry)
    return entry.startsInDungeon == true or entry.needsDungeon == true
        or (type(entry.pickup) == "string" and entry.pickup:lower():find("inside") ~= nil)
        or entry.startItem ~= nil
end

local quests, steps, wantedSteps = {}, {}, {}
for dungeonName, dungeon in pairs(FDJ.DB) do
    local id = ourId[dungeonName]
    for _, q in ipairs(id and dungeon.quests or {}) do
        local skip = type(q.id) ~= "number" or q.id <= 0 or q.unavailable or q.noPickUp or q.hideFromMainList
            or q.repeatable or q.profession or q.repNeeds
        if not skip then
            local map = FDJ.QUEST_START_MAPS[q.id] or q.startMap
            local mapID, x, y = place(map)
            local giver, starter = giverOf(q.pickup, map, q.startItem, q.startObject)
            local races
            if type(q.unavailableRaces) == "table" then
                races = {}
                for race in pairs(q.unavailableRaces) do
                    races[#races + 1] = race
                end
                table.sort(races)
            end
            local chain
            if type(FDJ.QUEST_PREREQ_CHAINS[q.id]) == "table" then
                chain = {}
                for _, step in ipairs(FDJ.QUEST_PREREQ_CHAINS[q.id]) do
                    chain[#chain + 1] = step.id
                    wantedSteps[step.id] = wantedSteps[step.id] or step
                end
            end
            quests[#quests + 1] = { id = q.id, dungeon = id, name = q.name, level = q.level, requires = q.requires,
                faction = q.faction ~= "Both" and q.faction or nil,
                class = type(q.classOnly) == "string" and q.classOnly or nil,
                races = races, giver = giver, starter = starter, map = mapID, x = x, y = y,
                inside = isInside(q) and not mapID or nil, chain = chain,
                doneBy = FDJ.QUEST_DONE_BY[q.id], lostIf = q.lostIf }
        end
    end
end
for stepId, step in pairs(wantedSteps) do
    local detail = FDJ.QUEST_PREREQ_DETAILS[stepId] or {}
    local map = detail.map or FDJ.QUEST_START_MAPS[stepId]
    local mapID, x, y = place(map)
    local giver, starter = giverOf(detail.pickup, map, detail.startItem, detail.startObject)
    steps[stepId] = { name = step.name, requires = detail.requires, giver = giver, starter = starter,
        map = mapID, x = x, y = y,
        inside = (isInside(step) or isInside(detail)) and not mapID or nil }
end

table.sort(quests, function(a, b)
    if a.dungeon ~= b.dungeon then
        return tonumber(a.dungeon) < tonumber(b.dungeon)
    end
    return a.id < b.id
end)

local function value(v)
    if type(v) == "string" then
        return string.format("%q", v)
    elseif type(v) == "boolean" or type(v) == "number" then
        return tostring(v)
    end
    local parts = {}
    for _, item in ipairs(v) do
        parts[#parts + 1] = value(item)
    end
    return "{ " .. table.concat(parts, ", ") .. " }"
end

local ORDER = { "id", "dungeon", "name", "level", "requires", "faction", "class", "races", "giver", "starter", "map",
    "x", "y", "inside", "chain", "doneBy", "lostIf" }
local function line(entry)
    local parts = {}
    for _, key in ipairs(ORDER) do
        if entry[key] ~= nil then
            parts[#parts + 1] = key .. " = " .. value(entry[key])
        end
    end
    return "{ " .. table.concat(parts, ", ") .. " }"
end

local out = {
    "local _, ns = ...",
    "ns = ns or {}",
    "",
    "-- Written by tools/dungeonquests.lua from the ForeverDungeonJournal addon's",
    "-- data (facts only). Do not edit by hand: run the tool again.",
    "-- luacheck: push no max line length",
    "local QUESTS = {",
}
for _, q in ipairs(quests) do
    out[#out + 1] = "    " .. line(q) .. ","
end
out[#out + 1] = "}"
out[#out + 1] = ""
out[#out + 1] = "local STEPS = {"
local stepIds = {}
for stepId in pairs(steps) do
    stepIds[#stepIds + 1] = stepId
end
table.sort(stepIds)
for _, stepId in ipairs(stepIds) do
    out[#out + 1] = string.format("    [%d] = %s,", stepId, line(steps[stepId]))
end
out[#out + 1] = "}"
out[#out + 1] = "-- luacheck: pop"
out[#out + 1] = ""
out[#out + 1] = "ns.DungeonQuestData = { quests = QUESTS, steps = STEPS }"
out[#out + 1] = "return ns.DungeonQuestData"
print(table.concat(out, "\n"))
