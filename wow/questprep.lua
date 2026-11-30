local _, ns = ...

local L = ns.L

local DungeonQuests = ns.DungeonQuests
local Log = ns.Log

-- The dungeon quests the player can still pick up (core/dungeonquests.lua)
-- with what the client knows: the player's quests, the quests' names in the
-- client's language, the zones of the quest givers, and how far they are.
local QuestPrep = {}

local requested = {}
local refreshDue = false

local function done(id)
    local ok, value = pcall(C_QuestLog.IsQuestFlaggedCompleted, id)
    return ok and value == true
end

function QuestPrep.player()
    local _, race = UnitRace("player")
    local known = {}
    return { level = UnitLevel("player") or 1, faction = (UnitFactionGroup("player")), race = race,
        class = ns.Party.playerClass(), inLog = ns.Quests.has,
        done = function(id)
            if known[id] == nil then
                known[id] = done(id)
            end
            return known[id]
        end }
end

-- wanted: { [dungeon] = true }. The quests to get and how many are in the
-- log already.
function QuestPrep.toGet(wanted)
    if not (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) then
        return {}, 0
    end
    return DungeonQuests.toGet(wanted, QuestPrep.player())
end

function QuestPrep.count(dungeon)
    return #(QuestPrep.toGet({ [dungeon] = true }))
end

-- The quest's name in the client's language once the client has it (asked
-- for the first time it is missing), the English one until then.
function QuestPrep.title(id, english)
    local ok, title = pcall(C_QuestLog.GetTitleForQuestID, id)
    if ok and type(title) == "string" and title ~= "" then
        return title
    end
    if not requested[id] and C_QuestLog.RequestLoadQuestByID then
        requested[id] = true
        pcall(C_QuestLog.RequestLoadQuestByID, id)
    end
    return english or string.format(L["quest %s"], tostring(id))
end

function QuestPrep.mapName(map)
    local ok, info = pcall(C_Map.GetMapInfo, map)
    return ok and type(info) == "table" and type(info.name) == "string" and info.name or nil
end

-- Only a quest to get has a place to go (its chain's open step when it has
-- one); a quest in the log shows its own quest giver. A chain step in the
-- log stands under its own name, leading to the dungeon's quest.
local function line(entry)
    local quest = entry.quest
    local toGet = entry.status == "get"
    local logStep = entry.status == "log" and entry.step or nil
    local place = (toGet or logStep) and DungeonQuests.place(entry) or quest
    local step = toGet and entry.step and DungeonQuests.step(entry.step)
    local zone
    if place.map then
        zone = QuestPrep.mapName(place.map) or "?"
    elseif place.inside then
        zone = L["Inside the dungeon"]
    end
    local id = logStep or quest.id
    local progress = entry.status == "log" and ns.QuestGroup.progressOf(id)
    return { entry = entry, id = id,
        name = QuestPrep.title(id, logStep and (DungeonQuests.step(logStep) or {}).name or quest.name),
        leadsTo = logStep and QuestPrep.title(quest.id, quest.name) or nil, status = entry.status,
        complete = progress and progress.complete or false,
        giver = place.giver or place.starter, zone = zone, fromItem = place.giver == nil and place.starter ~= nil,
        stepName = step and QuestPrep.title(entry.step, step.name) or nil,
        map = toGet and place.map or nil, giverMap = place.map, x = place.x, y = place.y,
        inside = place.inside == true }
end

local function entries(dungeon)
    if not (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) then
        return {}
    end
    local list = {}
    for _, entry in ipairs(DungeonQuests.list({ [dungeon] = true }, QuestPrep.player())) do
        if entry.status ~= "done" then
            list[#list + 1] = entry
        end
    end
    return list
end

-- How many quests of the dungeon there are to get and in the log.
function QuestPrep.summary(dungeon)
    local counts = { get = 0, log = 0 }
    for _, entry in ipairs(entries(dungeon)) do
        counts[entry.status] = counts[entry.status] + 1
    end
    return counts
end

-- The dungeon's quests to get and in the log, as lines: to get first, those
-- whose quest giver is in the player's zone, then nearer before further,
-- inside the dungeon and unknown places last; then the ones in the log.
function QuestPrep.lines(dungeon)
    local myZone = ns.ZoneMap.myZone()
    local steps = ns.ZoneMap.stepsFrom(myZone) or {}
    local lines = {}
    for _, entry in ipairs(entries(dungeon)) do
        local item = line(entry)
        if item.status == "log" then
            item.rank = 2000
        elseif item.giverMap then
            local zone = ns.ZoneMap.zoneOfMap(item.giverMap)
            item.rank = (zone and zone == myZone) and 0 or (zone and steps[zone]) or 900
        else
            item.rank = item.inside and 1000 or 1001
        end
        lines[#lines + 1] = item
    end
    table.sort(lines, function(a, b)
        if a.rank ~= b.rank then
            return a.rank < b.rank
        end
        return a.name < b.name
    end)
    return lines
end

function QuestPrep.setWaypoint(item)
    if not item.map or not ns.Entrances.setWaypointAt(item.map, item.x, item.y) then
        return false
    end
    Log.info("Waypoint set to %s.", string.format("%s, %s", item.giver or item.name,
        QuestPrep.mapName(item.map) or "?"))
    return true
end

local function refreshSoon()
    if refreshDue then
        return
    end
    refreshDue = true
    C_Timer.After(0.3, function()
        refreshDue = false
        if ns.Window.isShown() then
            ns.Window.refresh()
        end
    end)
end

function QuestPrep.init()
    for _, event in ipairs({ "QUEST_LOG_UPDATE", "QUEST_TURNED_IN", "QUEST_DATA_LOAD_RESULT", "PLAYER_LEVEL_UP",
        "ZONE_CHANGED_NEW_AREA" }) do
        ns.on(event, refreshSoon)
    end
end

ns.QuestPrep = QuestPrep
