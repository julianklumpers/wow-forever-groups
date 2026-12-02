local _, ns = ...
ns = ns or {}

-- The dungeon quests a player can still pick up: their faction, class and
-- race, level high enough, not done, not in the log, not grey. For a quest
-- behind a chain, the chain's first step still open stands in for it.
local DungeonQuests = {}

local data = ns.DungeonQuestData or { quests = {}, steps = {} }
local byId = {}

function DungeonQuests.setData(newData)
    data = newData
    byId = {}
    for _, quest in ipairs(data.quests) do
        byId[quest.id] = quest
    end
end
DungeonQuests.setData(data)

function DungeonQuests.quest(id)
    return byId[id]
end

function DungeonQuests.step(id)
    return data.steps[id]
end

-- The highest quest level that is grey (no or little experience) for a
-- player of `level`: the same levels as grey creatures in classic WoW.
function DungeonQuests.greyLevel(level)
    if level <= 5 then
        return 0
    elseif level <= 39 then
        return level - math.floor(level / 10) - 5
    elseif level <= 59 then
        return level - math.floor(level / 5) - 1
    end
    return level - 9
end

local function anyDone(ids, done)
    for _, id in ipairs(ids or {}) do
        if done(id) then
            return true
        end
    end
    return false
end

local function fits(quest, player)
    if quest.faction and quest.faction ~= player.faction then
        return false
    end
    if quest.class and quest.class ~= player.class then
        return false
    end
    for _, race in ipairs(quest.races or {}) do
        if race == player.race then
            return false
        end
    end
    return true
end

local function isDone(id, done)
    local quest = byId[id]
    return done(id) or (quest ~= nil and anyDone(quest.doneBy, done))
end

-- wanted: { [dungeon] = true }. player: { level, faction ("Alliance" or
-- "Horde"), class and race (tokens), done(id), inLog(id) }. Returns the
-- quests to get, each { quest = <quest>, step = <step id or nil> }, and how
-- many of the wanted dungeons' quests are in the log already (a chain step
-- in the log counts for its quest).
function DungeonQuests.toGet(wanted, player)
    local list, inLog, usedSteps, seen = {}, 0, {}, {}
    local grey = DungeonQuests.greyLevel(player.level or 1)
    for _, quest in ipairs(data.quests) do
        local first = wanted[quest.dungeon] and not seen[quest.id]
        if first then
            seen[quest.id] = true
        end
        if first and fits(quest, player) and not isDone(quest.id, player.done)
            and not anyDone(quest.lostIf, player.done) and (quest.level or 0) > grey then
            local open
            for _, stepId in ipairs(quest.chain or {}) do
                if not isDone(stepId, player.done) then
                    open = stepId
                    break
                end
            end
            local onChain = false
            for _, stepId in ipairs(quest.chain or {}) do
                onChain = onChain or player.inLog(stepId)
            end
            if player.inLog(quest.id) or onChain then
                inLog = inLog + 1
            elseif not open then
                if (player.level or 1) >= (quest.requires or 1) then
                    list[#list + 1] = { quest = quest }
                end
            else
                local step = data.steps[open] or {}
                local listedItself = byId[open] ~= nil and wanted[byId[open].dungeon]
                if not listedItself and not usedSteps[open] and (player.level or 1) >= (step.requires or 1) then
                    usedSteps[open] = true
                    list[#list + 1] = { quest = quest, step = open }
                end
            end
        end
    end
    return list, inLog
end

-- The quests to get (status "get", as toGet), and those of the wanted
-- dungeons the player has in the log ("log"; with `step` when only a chain
-- step is) or has done ("done"), whatever their level.
function DungeonQuests.list(wanted, player)
    local list = {}
    for _, entry in ipairs((DungeonQuests.toGet(wanted, player))) do
        entry.status = "get"
        list[#list + 1] = entry
    end
    local seen = {}
    for _, quest in ipairs(data.quests) do
        local first = wanted[quest.dungeon] and not seen[quest.id]
        if first then
            seen[quest.id] = true
        end
        if first and fits(quest, player) then
            if isDone(quest.id, player.done) then
                list[#list + 1] = { quest = quest, status = "done" }
            elseif player.inLog(quest.id) then
                list[#list + 1] = { quest = quest, status = "log" }
            else
                for _, stepId in ipairs(quest.chain or {}) do
                    if player.inLog(stepId) then
                        list[#list + 1] = { quest = quest, step = stepId, status = "log" }
                        break
                    end
                end
            end
        end
    end
    return list
end

-- The dungeons a quest in the log is for under the data: the dungeon's quest
-- itself, or a step of its chain (a class quest's step may send the player
-- there while sitting under the class's header in the log).
function DungeonQuests.dungeonsOf(id)
    local list, seen = {}, {}
    for _, quest in ipairs(data.quests) do
        local hit = quest.id == id
        for _, stepId in ipairs(quest.chain or {}) do
            hit = hit or stepId == id
        end
        if hit and not seen[quest.dungeon] then
            seen[quest.dungeon] = true
            list[#list + 1] = quest.dungeon
        end
    end
    return list
end

-- The dungeon's quest a quest in the log leads to when it is only a step of
-- that quest's chain, not one of the dungeon's quests itself; nil otherwise.
function DungeonQuests.leadsTo(id, dungeon)
    local own = byId[id]
    if own and own.dungeon == dungeon then
        return nil
    end
    for _, quest in ipairs(data.quests) do
        if quest.dungeon == dungeon then
            for _, stepId in ipairs(quest.chain or {}) do
                if stepId == id then
                    return quest
                end
            end
        end
    end
    return nil
end

-- Where to go for an entry: the open chain step's giver, else the quest's.
-- Returns { giver, starter, map, x, y, inside }.
function DungeonQuests.place(entry)
    return entry.step and data.steps[entry.step] or entry.quest
end

ns.DungeonQuests = DungeonQuests
return DungeonQuests
