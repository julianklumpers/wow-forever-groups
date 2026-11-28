local _, ns = ...
ns = ns or {}

-- The group and elite quests outside dungeons a player could pick up
-- (core/groupquestdata.lua): for the Quests tab's "Not in your quest log".
local GroupQuests = {}

-- Quests this far under and over the player's level are near enough.
GroupQuests.BELOW, GroupQuests.ABOVE = 5, 6
GroupQuests.DEFAULT_SIZE = 3

local byId

local function data()
    return ns.GroupQuestData or {}
end

function GroupQuests.get(questId)
    if not byId then
        byId = {}
        for _, quest in ipairs(data()) do
            byId[quest.id] = quest
        end
    end
    return byId[tonumber(questId)]
end

-- The quest's group size: its own, else the default the quest log uses.
function GroupQuests.size(quest)
    return quest.size or GroupQuests.DEFAULT_SIZE
end

-- player: { level, faction, inLog(id), done(id) } (QuestPrep.player()).
-- The quests near the player's level that the player can take: the right
-- faction, the level to start it, not in the log and not done yet.
function GroupQuests.nearby(player)
    local list = {}
    for _, quest in ipairs(data()) do
        if (not quest.faction or quest.faction == player.faction) and quest.requires <= player.level
            and quest.level >= player.level - GroupQuests.BELOW and quest.level <= player.level + GroupQuests.ABOVE
            and not player.inLog(quest.id) and not player.done(quest.id) then
            list[#list + 1] = quest
        end
    end
    return list
end

ns.GroupQuests = GroupQuests
return GroupQuests
