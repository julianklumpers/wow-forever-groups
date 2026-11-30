local _, ns = ...

-- A leader's places on the Quests tab: five, like a dungeon group's, with
-- no role (a questing group takes any role). As many are open as the ticked
-- quests suggest (the largest), the rest stay empty ("Not needed"); the
-- leader may open more or close some, so they decide how big the group gets.
-- Each open place takes any class or the classes the leader chose. Kept per
-- character (charDb.questCompose: masks, and closed / opened for the places
-- the leader closed or opened against that start). The group's size goes out in the quest keys
-- ("176-4"), the wishes in the queue entry's compose field
-- (Compose.seatQuest, core/questmatch.lua).
local QuestCompose = {}

local PLACES = 5
local MIN_SIZE = 2

local function saved()
    local db = ns.charDb.questCompose
    if type(db) ~= "table" then
        db = {}
        ns.charDb.questCompose = db
    end
    db.masks = type(db.masks) == "table" and db.masks or {}
    db.closed = type(db.closed) == "table" and db.closed or {}
    db.opened = type(db.opened) == "table" and db.opened or {}
    return db
end

-- The smallest and largest group size the ticked quests suggest, or nil.
function QuestCompose.suggested(keys)
    local low, high
    for _, key in ipairs(keys) do
        local _, size = ns.QuestMatch.parse(key)
        if size then
            low, high = math.min(low or size, size), math.max(high or size, size)
        end
    end
    return low, high
end

-- How many places are open to start with: the largest size the ticked
-- quests suggest, all five without any.
function QuestCompose.baseSize()
    local W = ns.WindowParts
    local keys = W and W.tickedQuestKeys and W.tickedQuestKeys() or {}
    local _, high = QuestCompose.suggested(keys)
    return high or PLACES
end

-- Building the group: a party's leader, or alone with Lead on the Quests tab.
function QuestCompose.isBuilder()
    local state = ns.Party.state()
    return state == "leader" or (state == "solo" and ns.charDb.wantsLeadQuests == true)
end

function QuestCompose.masks()
    return saved().masks
end

-- The places that stay empty: past the start size unless opened, and those
-- the leader closed.
function QuestCompose.closed()
    local db, base, closed = saved(), QuestCompose.baseSize(), {}
    for place = 1, PLACES do
        closed[place] = db.closed[place] or (place > base and not db.opened[place]) or nil
    end
    return closed
end

-- The player and the party, each { name, class, self }.
function QuestCompose.people()
    local people = { { name = ns.selfName, class = ns.Party.playerClass(), self = true } }
    for _, member in ipairs(ns.Party.members() or {}) do
        people[#people + 1] = { name = member.name, class = member.classToken }
    end
    return people
end

-- Compose.seatQuest for the player's group now, with the Group Finder
-- invites still out.
function QuestCompose.seating()
    return ns.Compose.seatQuest(QuestCompose.masks(), QuestCompose.closed(), QuestCompose.people(),
        ns.QuestFinder.coming())
end

-- How many players the group is for: its open and taken places.
function QuestCompose.size()
    return QuestCompose.seating().size
end

-- The keys at the leader's size ("176-3" -> "176-4").
function QuestCompose.keysFor(keys)
    local size = math.max(MIN_SIZE, QuestCompose.size())
    local result, seen = {}, {}
    for _, key in ipairs(keys) do
        local questId = ns.QuestMatch.parse(key)
        local sized = questId and ns.QuestMatch.key(questId, size) or key
        if not seen[sized] then
            seen[sized] = true
            result[#result + 1] = sized
        end
    end
    return result
end

-- The wishes for the queue entry, or nil without any.
function QuestCompose.wireText()
    return ns.Compose.encode({ untilAt = 0, masks = QuestCompose.seating().wire })
end

local function open(place)
    local db = saved()
    db.closed[place] = nil
    db.opened[place] = place > QuestCompose.baseSize() or nil
end

-- Choosing classes (or any class) for a place opens it.
function QuestCompose.setClasses(place, classes)
    saved().masks[place] = ns.Compose.maskOf(classes)
    open(place)
end

-- Whether closing this place still leaves room for a group: at least one
-- other player besides the player.
function QuestCompose.canClose(place)
    if QuestCompose.closed()[place] then
        return true
    end
    local seat = QuestCompose.seating()
    for _, slot in pairs(seat.seats) do
        if slot == place then
            return false
        end
    end
    return seat.size - 1 >= MIN_SIZE
end

function QuestCompose.setClosed(place, on)
    if not on then
        open(place)
        return true
    end
    if not QuestCompose.canClose(place) then
        return false
    end
    local db = saved()
    db.closed[place], db.opened[place], db.masks[place] = place <= QuestCompose.baseSize() or nil, nil, nil
    return true
end

function QuestCompose.reset()
    local db = saved()
    db.masks, db.closed, db.opened = {}, {}, {}
end

function QuestCompose.hasChoices()
    local db = saved()
    for place = 1, PLACES do
        if (db.masks[place] or 0) ~= 0 or db.closed[place] or db.opened[place] then
            return true
        end
    end
    return false
end

-- Whether a Group Finder player of this class may still come
-- (Compose.fitsQuest over the free places; the seating already holds the
-- players invited).
function QuestCompose.allowsNext(class)
    local seat = QuestCompose.seating()
    local masks, any = {}, false
    for i, place in ipairs(seat.free) do
        masks[i] = place.mask
        any = any or place.mask ~= 0
    end
    if not any then
        return true
    end
    return ns.Compose.fitsQuest(masks, #masks, { { class = class } })
end

ns.QuestCompose = QuestCompose
