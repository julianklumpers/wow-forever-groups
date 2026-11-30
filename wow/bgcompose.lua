local _, ns = ...

-- A leader's places on the Battlegrounds tab: as many as the group size
-- (Party: 5; Premade: 10, and for a battleground of fifteen a side five more
-- that start closed, "Add a place"), each with a role (DPS until the leader
-- picks Tank or Healer) and the classes it takes. With several battlegrounds
-- ticked the premade is as big as the smallest of them, so it fits each.
-- Kept per character (charDb.bgCompose: roles, masks, opened). Who is in
-- the group and who is invited take places first (Compose.seatPlaces); the
-- places left go with the queue entry (Compose.encodePlaces, core/bgmatch.lua)
-- and decide whom the Group Finder invites (wow/bgfinder.lua). A player who
-- builds a group without leading on the tab (Find group found no group to
-- join) has places of any role and class.
local BgCompose = {}

local PARTY, PREMADE = 5, 10
local PLACES = ns.Compose.BG_PLACES
local ROLES = { T = true, H = true, D = true }

local function saved()
    local db = ns.charDb.bgCompose
    if type(db) ~= "table" then
        db = {}
        ns.charDb.bgCompose = db
    end
    db.roles = type(db.roles) == "table" and db.roles or {}
    db.masks = type(db.masks) == "table" and db.masks or {}
    db.opened = type(db.opened) == "table" and db.opened or {}
    return db
end

-- Leading on the Battlegrounds tab: a party's or raid's leader, or alone
-- with Lead.
function BgCompose.isBuilder()
    local state = ns.Party.state()
    return state == "leader" or (state == "raid" and UnitIsGroupLeader("player") == true)
        or (state == "solo" and ns.charDb.wantsLeadBattlegrounds == true)
end

-- How many places there can be: 5 for a party, else the smallest ticked
-- battleground's size (10 without any ticked).
function BgCompose.limit()
    if ns.BgFinder.chosenSize() == PARTY then
        return PARTY
    end
    local W = ns.WindowParts
    local smallest
    for _, id in ipairs(W and W.tickedBattlegroundIds and W.tickedBattlegroundIds() or {}) do
        local battleground = ns.Battlegrounds.get(id)
        if battleground then
            smallest = math.min(smallest or battleground.size, battleground.size)
        end
    end
    return math.min(PLACES, smallest or PREMADE)
end

-- A place past ten is closed until the leader adds it.
function BgCompose.isClosed(place)
    return place > PREMADE and not saved().opened[place]
end

function BgCompose.role(place)
    local role = saved().roles[place]
    return ROLES[role] and role or "D"
end

function BgCompose.mask(place)
    return saved().masks[place] or 0
end

-- The open places, { role, mask } each, in order; any role and class for a
-- player who does not lead on the tab.
function BgCompose.places()
    local builder, list = BgCompose.isBuilder(), {}
    for place = 1, BgCompose.limit() do
        if not BgCompose.isClosed(place) then
            list[#list + 1] = builder and { role = BgCompose.role(place), mask = BgCompose.mask(place), place = place }
                or { role = ns.Compose.ANY_ROLE, mask = 0, place = place }
        end
    end
    return list
end

-- The player's roles: those ticked on the tab (or while looking, those it
-- looks with).
local function myRoles()
    local entry = ns.BgQueue.entry()
    local W = ns.WindowParts
    return (entry and entry.members[1].roles) or ns.BgFinder.myRoles()
        or (W and W.selectedRoles and W.selectedRoles()) or ns.charDb.lastRoles or "D"
end

local ROLE_FROM_WOW = { TANK = "T", HEALER = "H", DAMAGER = "D" }

-- The player and everyone in the party or raid, { name, roles, class, self }.
function BgCompose.people()
    local people = { { name = ns.selfName, roles = myRoles(), class = ns.Party.playerClass(), self = true } }
    local prefix, count = "party", 4
    if IsInRaid and IsInRaid() then
        prefix, count = "raid", 40
    end
    local listed = ns.BgFinder.joinedRoles()
    for i = 1, count do
        local unit = prefix .. i
        local name = UnitExists(unit) and ns.Party.unitName(unit)
        if name and name ~= ns.selfName then
            local _, class = UnitClass(unit)
            local assigned = UnitGroupRolesAssigned and ROLE_FROM_WOW[UnitGroupRolesAssigned(unit)]
            local roles = listed[name] or ns.RoleSync.expected(name) or assigned or ns.BgFinder.formedRole(name)
            roles = (roles and ns.Classes.filter(roles, class)) or ns.Classes.allowed(class) or "D"
            people[#people + 1] = { name = name, roles = roles ~= "" and roles or "D", class = class }
        end
    end
    return people
end

-- Compose.seatPlaces for the group now, with the Group Finder invites
-- still out.
function BgCompose.seating()
    local places = BgCompose.places()
    local seat = ns.Compose.seatPlaces(places, BgCompose.people(), ns.BgFinder.coming())
    seat.places = places
    return seat
end

-- How many players the group is for: its open places, or everyone in it
-- when that is more.
function BgCompose.size()
    local seat = BgCompose.seating()
    local count = 0
    for _ in pairs(seat.seats) do
        count = count + 1
    end
    for _ in pairs(seat.coming) do
        count = count + 1
    end
    return math.max(#seat.places, count)
end

-- The free places for the queue entry, or nil when not leading.
function BgCompose.wireText()
    if not BgCompose.isBuilder() then
        return nil
    end
    return ns.Compose.encodePlaces(BgCompose.seating().free)
end

-- How many open places there are of each role ({ T, H, D }).
function BgCompose.roleCounts()
    local counts = { T = 0, H = 0, D = 0 }
    for _, place in ipairs(BgCompose.places()) do
        if counts[place.role] then
            counts[place.role] = counts[place.role] + 1
        end
    end
    return counts
end

local function keepPlayable(place, role)
    local db = saved()
    local kept = {}
    for _, class in ipairs(ns.Compose.classesOf(db.masks[place] or 0)) do
        if ns.Classes.canPlay(class, role) then
            kept[#kept + 1] = class
        end
    end
    db.masks[place] = ns.Compose.maskOf(kept)
end

local function open(place)
    if place > PREMADE then
        saved().opened[place] = true
    end
end

-- Choosing a role keeps the place's classes that can play it.
function BgCompose.setRole(place, role)
    if not ROLES[role] then
        return
    end
    saved().roles[place] = role ~= "D" and role or nil
    keepPlayable(place, role)
    open(place)
end

function BgCompose.setClasses(place, classes)
    saved().masks[place] = ns.Compose.maskOf(classes)
    keepPlayable(place, BgCompose.role(place))
    open(place)
end

-- Only the places past ten close ("Not needed"), and only while nobody is
-- on them.
function BgCompose.canClose(place)
    if place <= PREMADE then
        return false
    end
    if BgCompose.isClosed(place) then
        return true
    end
    local seat = BgCompose.seating()
    for _, slot in pairs(seat.seats) do
        if seat.places[slot].place == place then
            return false
        end
    end
    for _, slot in pairs(seat.coming) do
        if seat.places[slot].place == place then
            return false
        end
    end
    return true
end

function BgCompose.setClosed(place, on)
    if not on then
        open(place)
        return true
    end
    if not BgCompose.canClose(place) then
        return false
    end
    saved().opened[place] = nil
    return true
end

function BgCompose.reset()
    local db = saved()
    db.roles, db.masks, db.opened = {}, {}, {}
end

function BgCompose.hasChoices()
    local db = saved()
    for place = 1, PLACES do
        if db.roles[place] or (db.masks[place] or 0) ~= 0 or db.opened[place] then
            return true
        end
    end
    return false
end

ns.BgCompose = BgCompose
