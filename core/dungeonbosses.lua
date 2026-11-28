local _, ns = ...
ns = ns or {}

-- A dungeon's bosses in their order (core/dungeonbossdata.lua), which of
-- them a run killed, and the quests that ask for a boss.
local DungeonBosses = {}

local data = ns.DungeonBossData or { bosses = {}, questBosses = {} }

function DungeonBosses.setData(newData)
    data = newData
end

-- { name, level, encounters, aliases, small } in the dungeon's order; small:
-- a rare or optional boss, not counted.
function DungeonBosses.list(dungeon)
    return data.bosses[dungeon] or {}
end

local function isBoss(boss, encounterId, name)
    for _, id in ipairs(boss.encounters or {}) do
        if tostring(id) == encounterId then
            return true
        end
    end
    if type(name) ~= "string" then
        return false
    end
    if boss.name == name then
        return true
    end
    for _, alias in ipairs(boss.aliases or {}) do
        if alias == name then
            return true
        end
    end
    return false
end

-- Whether a boss is down: a kill of `kills` ({ [encounter id as text] =
-- name or true }) is this boss.
function DungeonBosses.isKilled(boss, kills)
    for encounterId, name in pairs(kills or {}) do
        if isBoss(boss, encounterId, name) then
            return true
        end
    end
    return false
end

-- The names of the bosses whose kill the quest asks for.
function DungeonBosses.forQuest(questId)
    return data.questBosses[questId] or {}
end

ns.DungeonBosses = DungeonBosses
return DungeonBosses
