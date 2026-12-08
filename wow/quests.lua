local _, ns = ...

local L = ns.L

local Dungeons = ns.Dungeons
local Log = ns.Log

-- The quests in the player's quest log for each dungeon. WoW's quest log
-- lists quests under a header per area, and a dungeon's quests sit under the
-- dungeon's name ("Scarlet Monastery" covers all of its wings); a quest the
-- dungeon quest data ties to a dungeon counts for it under any header.
local Quests = {}

local byDungeon = {}
local entriesByDungeon = {}
local groupQuests = {}
local inLog = {}
local DEFAULT_GROUP_SIZE = 3
local dirty = true
local loggedHeaders = false

local function entries()
    local list = {}
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        for i = 1, C_QuestLog.GetNumQuestLogEntries() or 0 do
            local info = C_QuestLog.GetInfo(i)
            if type(info) == "table" and not info.isHidden then
                list[#list + 1] = { title = info.title, isHeader = info.isHeader, questID = info.questID,
                    suggestedGroup = info.suggestedGroup, level = info.level }
            end
        end
    elseif GetNumQuestLogEntries and GetQuestLogTitle then
        for i = 1, GetNumQuestLogEntries() or 0 do
            local title, level, _, isHeader, _, _, _, questID = GetQuestLogTitle(i)
            list[#list + 1] = { title = title, isHeader = isHeader, questID = questID, level = level }
        end
    end
    return list
end

local function tagOf(questId)
    if not (C_QuestLog and C_QuestLog.GetQuestTagInfo) then
        return nil
    end
    local ok, info = pcall(C_QuestLog.GetQuestTagInfo, questId)
    return ok and type(info) == "table" and info or nil
end

local function questTag(name, fallback)
    local tags = Enum and Enum.QuestTag
    return tags and tags[name] or fallback
end

-- A quest for a group outside dungeons: WoW tags it Group (elite quests in
-- this client) or suggests a group size. Dungeon, raid and PvP quests are
-- left to the other tab or not matched at all.
local function asGroupQuest(entry, zone)
    if not entry.questID or entry.questID == 0 then
        return nil
    end
    local tag = tagOf(entry.questID)
    local tagId = tag and tag.tagID
    if tagId == questTag("Dungeon", 81) or tagId == questTag("Raid", 62) or tagId == questTag("PvP", 41) then
        return nil
    end
    local size = tonumber(entry.suggestedGroup) or 0
    if tagId ~= questTag("Group", 1) and size < 2 then
        return nil
    end
    size = size >= 2 and math.min(size, 5) or DEFAULT_GROUP_SIZE
    return {
        questID = entry.questID, title = entry.title, zone = zone, size = size,
        level = tonumber(entry.level) and entry.level > 0 and entry.level or nil,
        label = (tag and type(tag.tagName) == "string" and tag.tagName ~= "") and tag.tagName or "Group",
        key = ns.QuestMatch.key(entry.questID, size),
    }
end

local function refresh()
    byDungeon, entriesByDungeon, groupQuests, inLog = {}, {}, {}, {}
    dirty = false
    local current = {}
    local headers = {}
    local zone
    for _, entry in ipairs(entries()) do
        if type(entry.title) == "string" then
            if entry.isHeader then
                current = Dungeons.forArea(entry.title)
                zone = entry.title
                headers[#headers + 1] = entry.title
            else
                if entry.questID then
                    inLog[entry.questID] = true
                end
                local group = #current == 0 and asGroupQuest(entry, zone)
                if group then
                    groupQuests[#groupQuests + 1] = group
                end
                local dungeons, seen = {}, {}
                for _, id in ipairs(current) do
                    seen[id] = true
                    dungeons[#dungeons + 1] = id
                end
                for _, id in ipairs(entry.questID and ns.DungeonQuests.dungeonsOf(entry.questID) or {}) do
                    if not seen[id] then
                        seen[id] = true
                        dungeons[#dungeons + 1] = id
                    end
                end
                for _, id in ipairs(dungeons) do
                    byDungeon[id] = byDungeon[id] or {}
                    table.insert(byDungeon[id], entry.title)
                    entriesByDungeon[id] = entriesByDungeon[id] or {}
                    table.insert(entriesByDungeon[id], { title = entry.title, questID = entry.questID })
                end
            end
        end
    end
    if not loggedHeaders and #headers > 0 then
        loggedHeaders = true
        Log.debug("quest log headers: %s", table.concat(headers, ", "))
    end
end

-- The titles of the quests for this dungeon, possibly empty.
function Quests.forDungeon(id)
    if dirty then
        refresh()
    end
    return byDungeon[id] or {}
end

-- { { title, questID } } for this dungeon, possibly empty.
function Quests.entriesFor(id)
    if dirty then
        refresh()
    end
    return entriesByDungeon[id] or {}
end

-- { { questID, title, zone, size, label, key, level } }: the group and elite quests
-- in the quest log, outside dungeons.
function Quests.groupQuests()
    if dirty then
        refresh()
    end
    return groupQuests
end

function Quests.has(questId)
    if dirty then
        refresh()
    end
    return inLog[questId] == true
end

-- Words of a quest's title too common to tell it apart.
local COMMON_WORDS = { the = true, ["and"] = true, ["for"] = true, with = true, from = true, into = true,
    wanted = true, quest = true, part = true }
local MIN_WORD = 4

local function plainWords(text)
    return " " .. ns.Locale.lower(text):gsub("[%p%c]", " "):gsub("%s+", " ") .. " "
end

local function letters(word)
    return #(string.gsub(word, "[\128-\191]", ""))
end

-- Whether a listing note names the quest: its whole title, or one of the
-- title's telling words ("raptor" for Raptor Mastery), whatever the case
-- or punctuation.
function Quests.noteNames(note, title)
    if type(note) ~= "string" or type(title) ~= "string" or title == "" then
        return false
    end
    local text, name = plainWords(note), plainWords(title)
    if string.find(text, name, 1, true) then
        return true
    end
    for word in string.gmatch(name, "%S+") do
        if letters(word) >= MIN_WORD and not COMMON_WORDS[word] and string.find(text, " " .. word .. " ", 1, true) then
            return true
        end
    end
    return false
end

function Quests.titleOf(questId)
    for _, quest in ipairs(Quests.groupQuests()) do
        if tostring(quest.questID) == tostring(questId) then
            return quest.title
        end
    end
    if C_QuestLog and C_QuestLog.GetTitleForQuestID then
        local ok, title = pcall(C_QuestLog.GetTitleForQuestID, tonumber(questId))
        if ok and type(title) == "string" and title ~= "" then
            return title
        end
    end
    local known = ns.GroupQuests.get(questId)
    if known then
        return known.name
    end
    return string.format(L["quest %s"], tostring(questId))
end

-- The quest as a link players can click in chat (WoW's own GetQuestLink),
-- or its title when WoW gives none.
function Quests.linkOf(questId, title)
    local get = GetQuestLink or (C_QuestLog and C_QuestLog.GetQuestLink)
    if type(get) == "function" and tonumber(questId) then
        local ok, link = pcall(get, tonumber(questId))
        if ok and type(link) == "string" and not ns.isSecret(link) and string.find(link, "|Hquest:", 1, true) then
            return link
        end
    end
    return title or Quests.titleOf(questId)
end

-- Message values with the quest as a link, the plain name kept for a
-- message the link would make too long (Messages.text).
function Quests.withLink(values, quest)
    local linked = {}
    for key, value in pairs(values) do
        linked[key] = value
    end
    linked.quest = Quests.linkOf(quest.questID, values.quest)
    linked.plain = values
    return linked
end

-- What a whisper says about a quest besides its name: "elite, level 24,
-- The Barrens, group of 3" (English, as every whisper); parts not known are
-- left out.
function Quests.aboutText(quest, size)
    local parts = {}
    if quest.label ~= "Group" then
        parts[#parts + 1] = "elite"
    end
    if quest.level then
        parts[#parts + 1] = "level " .. quest.level
    end
    if quest.zone then
        parts[#parts + 1] = quest.zone
    end
    if size then
        parts[#parts + 1] = "group of " .. size
    end
    return table.concat(parts, ", ")
end

-- A map's name ("The Barrens") from its id, or nil.
function Quests.mapName(map)
    if not (map and C_Map and C_Map.GetMapInfo) then
        return nil
    end
    local ok, info = pcall(C_Map.GetMapInfo, map)
    return ok and type(info) == "table" and info.name or nil
end

-- A group quest the player does not have yet (core/groupquestdata.lua), in
-- the shape of Quests.groupQuests' entries, with notInLog and its giver.
function Quests.fromData(quest, size)
    size = size or ns.GroupQuests.size(quest)
    return {
        questID = quest.id, title = quest.name, zone = Quests.mapName(quest.zone), size = size, level = quest.level,
        label = "Elite", key = ns.QuestMatch.key(quest.id, size), notInLog = true,
        giver = quest.giver, map = quest.map, x = quest.x, y = quest.y,
    }
end

-- The quest of a key: from the quest log, else from the group quest data.
function Quests.forKey(key)
    for _, quest in ipairs(Quests.groupQuests()) do
        if quest.key == key then
            return quest
        end
    end
    local questId, size = ns.QuestMatch.parse(key)
    -- A leader's key carries the size they chose ("176-5" for "176-3").
    for _, quest in ipairs(questId and Quests.groupQuests() or {}) do
        if tostring(quest.questID) == questId then
            return quest
        end
    end
    local known = questId and ns.GroupQuests.get(questId)
    return known and Quests.fromData(known, size) or nil
end

-- The name of what a group is for: a dungeon, or a quest key ("176-3").
function Quests.nameOf(key)
    local questId = ns.QuestMatch.parse(key)
    if questId then
        return Quests.titleOf(questId)
    end
    local battleground = ns.Battlegrounds.parseKey(key)
    if battleground then
        return ns.Battlegrounds.name(battleground)
    end
    return Dungeons.name(key)
end

function Quests.init()
    ns.on("QUEST_LOG_UPDATE", function()
        dirty = true
    end)
end

ns.Quests = Quests
