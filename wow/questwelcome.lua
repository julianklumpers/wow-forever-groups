local _, ns = ...

local Log = ns.Log

-- A questing group in WoW's Group Finder shows only its zone, and a listing
-- can't carry a note: players who join may not know the quest. So the
-- leader says it in party chat to whoever joins while Forever Groups builds
-- or follows the questing group (Messages "partyQuestWelcome"), once per
-- player, those joining close together in one line.
local QuestWelcome = {}

local DELAY = 2

local scheduled = false

-- Kept per character (charDb.questWelcomed): a /reload must not welcome the
-- party again.
local function welcomed()
    if type(ns.charDb.questWelcomed) ~= "table" then
        ns.charDb.questWelcomed = {}
    end
    return ns.charDb.questWelcomed
end

-- The quest the party is for now, and the group's size: the questing
-- group's, else the quest the leader's search is filling for.
local function questNow()
    local group = ns.QuestGroup.isQuesting() and ns.QuestGroup.current()
    if group then
        local id = group.core and group.core[1] or group.quests[1]
        local size = group.size
        local quest = size and ns.Quests.forKey(ns.QuestMatch.key(id, size))
        return quest or { questID = id, title = ns.Quests.titleOf(id) }, size
    end
    local entry = ns.QuestQueue.entry()
    local key = entry and (ns.QuestFinder.focus() or entry.dungeons[1])
    if not key then
        return nil
    end
    local _, size = ns.QuestMatch.parse(key)
    return ns.Quests.forKey(key), size
end

local function newcomers()
    local list = {}
    for _, member in ipairs(ns.Party.members() or {}) do
        if not welcomed()[member.name] then
            list[#list + 1] = member.name
        end
    end
    return list
end

-- The players in the party now know the quest (they queued with the
-- player, or were just told).
function QuestWelcome.markParty()
    local known = welcomed()
    for _, member in ipairs(ns.Party.members() or {}) do
        known[member.name] = true
    end
end

local function say()
    scheduled = false
    if ns.Party.state() ~= "leader" or #newcomers() == 0 then
        return
    end
    local quest, size = questNow()
    if not quest then
        return
    end
    local text = ns.Messages.text("partyQuestWelcome", ns.Quests.withLink({ quest = quest.title,
        about = ns.Quests.aboutText(quest, size) }, quest))
    local lockdown = C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown()
    QuestWelcome.markParty()
    if ns.db.noPartyAnnounce or not text then
        Log.debug("no welcome in party chat: turned off in the settings")
    elseif lockdown then
        Log.debug("no welcome in party chat: WoW blocks chat messages right now")
    else
        ns.Whispers.sayParty(text)
    end
end

function QuestWelcome.check()
    local state = ns.Party.state()
    if state == "solo" then
        -- While loading WoW may briefly report no group.
        if ns.inWorld then
            ns.charDb.questWelcomed = nil
        end
        return
    end
    if state ~= "leader" or scheduled or #newcomers() == 0 or not questNow() then
        return
    end
    scheduled = true
    C_Timer.After(DELAY, say)
end

function QuestWelcome.init()
    ns.on("GROUP_ROSTER_UPDATE", QuestWelcome.check)
end

ns.QuestWelcome = QuestWelcome
