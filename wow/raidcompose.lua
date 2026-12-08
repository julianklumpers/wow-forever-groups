local _, ns = ...

local Log = ns.Log

-- A raid leader's plan on the Raids tab, per raid and kept per character
-- (charDb.raidCompose[raid]): a spot per player, five to a raid group, each a
-- role and the classes it takes (a mask, 0 for any class of the role; with
-- one class the spec's name follows from the two), or open.
-- Any class (the default) shows the raid's typical layout: each spot takes
-- its role, a player of its class first (RaidFinder's picks), any class of
-- the role while it is open. Choose classes: the leader's own spots (from
-- the typical layout at first), each taking only its classes, chosen as a
-- dungeon place's are; an open spot takes any role and class. Who is in the group and who is invited take
-- spots first (Compose.seatPlaces); the spots left decide whom the Group
-- Finder invites (wow/raidfinder.lua). In the raid, players are moved to
-- the raid group of their spot (once each, out of combat).
local RaidCompose = {}

RaidCompose.GROUP = 5

-- The typical layout of a raid of this size, five spots a group, as the
-- design has it ("T:WARRIOR"; "-": open for any class); a size without one
-- takes its raid's typical tanks, healers and DPS in that order, without
-- classes.
local LAYOUTS = {
    [10] = {
        "T:WARRIOR", "T:DRUID", "H:PRIEST", "D:WARRIOR", "D:ROGUE",
        "H:DRUID", "H:SHAMAN", "D:MAGE", "D:WARLOCK", "D:HUNTER",
    },
    [20] = {
        "T:WARRIOR", "T:WARRIOR", "T:DRUID", "H:PALADIN", "H:PRIEST",
        "D:WARRIOR", "D:ROGUE", "D:ROGUE", "D:SHAMAN", "H:DRUID",
        "D:MAGE", "D:MAGE", "D:MAGE", "D:WARLOCK", "H:PRIEST",
        "-", "-", "-", "-", "-",
    },
    [40] = {
        "T:WARRIOR", "T:WARRIOR", "T:WARRIOR", "H:PALADIN", "H:PRIEST",
        "D:WARRIOR", "D:WARRIOR", "D:WARRIOR", "D:ROGUE", "H:SHAMAN",
        "D:WARRIOR", "D:WARRIOR", "D:ROGUE", "D:ROGUE", "H:PALADIN",
        "D:ROGUE", "D:ROGUE", "D:SHAMAN", "D:DRUID", "H:SHAMAN",
        "-", "-", "-", "-", "-",
        "D:MAGE", "D:MAGE", "D:MAGE", "D:WARLOCK", "H:PRIEST",
        "D:WARLOCK", "D:WARLOCK", "D:WARLOCK", "H:DRUID", "H:PRIEST",
        "D:HUNTER", "D:HUNTER", "D:HUNTER", "D:HUNTER", "H:DRUID",
    },
}

local TYPICAL = {}
for size, layout in pairs(LAYOUTS) do
    TYPICAL[size] = {}
    for i, text in ipairs(layout) do
        local role, class = string.match(text, "^(%a):(%u+)$")
        TYPICAL[size][i] = role and { role = role, mask = ns.Compose.maskOf({ class }) } or false
    end
end

-- The spec a class plays a role with, where it has one for that role.
local SPECS = ns.Locale.mark({
    WARRIOR = { T = "Protection" }, PALADIN = { T = "Protection", H = "Holy" }, PRIEST = { H = "Holy" },
    SHAMAN = { H = "Restoration" }, DRUID = { T = "Feral", H = "Restoration" },
})

-- What kind of player a spot is, for its group's name.
local CASTERS = { MAGE = true, WARLOCK = true, PRIEST = true }
local MELEE = { WARRIOR = true, ROGUE = true, PALADIN = true, SHAMAN = true, DRUID = true }

local ROLES = { T = true, H = true, D = true }

local function copySpot(spot)
    return spot and { role = spot.role, mask = spot.mask or 0 } or false
end

-- The classes a spot takes ({} for any class of its role).
function RaidCompose.classesOf(spot)
    return spot and ns.Compose.classesOf(spot.mask or 0) or {}
end

-- The spot's one class, or nil (any, or several).
local function onlyClass(spot)
    local classes = RaidCompose.classesOf(spot)
    return #classes == 1 and classes[1] or nil
end
RaidCompose.onlyClass = onlyClass

function RaidCompose.typical(id)
    local raid = ns.Raids.get(id)
    local spots = {}
    if not raid then
        return spots
    end
    local layout = TYPICAL[raid.size]
    if layout then
        for i = 1, #layout do
            spots[i] = copySpot(layout[i])
        end
    else
        local typical = raid.typical or {}
        for _, role in ipairs({ "T", "H", "D" }) do
            for _ = 1, typical[role] or 0 do
                spots[#spots + 1] = { role = role, mask = 0 }
            end
        end
    end
    for i = #spots + 1, raid.size do
        spots[i] = false
    end
    for i = #spots, raid.size + 1, -1 do
        spots[i] = nil
    end
    return spots
end

-- Whether the typical layout names classes (else only roles).
function RaidCompose.hasTypicalClasses(id)
    local raid = ns.Raids.get(id)
    return raid ~= nil and TYPICAL[raid.size] ~= nil
end

-- Only the classes that can play the role, and every one of them is any
-- class of the role ("Any tank"); a spot saved with one class (before the
-- masks) keeps it.
local function cleanSpot(spot)
    if type(spot) ~= "table" or not ROLES[spot.role] then
        return false
    end
    local mask = tonumber(spot.mask) or (type(spot.class) == "string" and ns.Compose.maskOf({ spot.class })) or 0
    local kept = {}
    for _, class in ipairs(ns.Compose.classesOf(mask)) do
        if ns.Classes.canPlay(class, spot.role) then
            kept[#kept + 1] = class
        end
    end
    if #kept == #ns.Compose.classesFor(spot.role) then
        kept = {}
    end
    return { role = spot.role, mask = ns.Compose.maskOf(kept) }
end

local function saved(id)
    local raid = ns.Raids.get(id)
    if not raid then
        return nil, nil
    end
    local all = ns.charDb.raidCompose
    if type(all) ~= "table" then
        all = {}
        ns.charDb.raidCompose = all
    end
    local plan = all[id]
    if type(plan) ~= "table" then
        plan = {}
        all[id] = plan
    end
    if plan.classPlan and type(plan.spots) ~= "table" then
        plan.spots = RaidCompose.typical(id)
    end
    return plan, raid
end

function RaidCompose.anyClass(id)
    local plan = saved(id)
    return plan ~= nil and plan.classPlan ~= true
end

-- Choose classes starts from the typical layout the first time.
function RaidCompose.setAnyClass(id, on)
    local plan = saved(id)
    if plan then
        plan.classPlan = not on or nil
        saved(id)
    end
end

-- The spots in the mode shown, one per player of the raid: { role, mask }
-- or false (open).
function RaidCompose.spots(id)
    local plan, raid = saved(id)
    if not plan then
        return {}
    end
    if not plan.classPlan then
        return RaidCompose.typical(id)
    end
    local spots = {}
    for i = 1, raid.size do
        spots[i] = cleanSpot(plan.spots[i])
    end
    return spots
end

-- Choose classes: spot i takes this role and these classes (a list; none:
-- any class of the role); role nil opens it.
function RaidCompose.setSpot(id, i, role, classes)
    local plan, raid = saved(id)
    if not (plan and plan.classPlan and i >= 1 and i <= raid.size) then
        return false
    end
    if not role then
        plan.spots[i] = false
        return true
    end
    for _, class in ipairs(classes or {}) do
        if not ns.Classes.canPlay(class, role) then
            return false
        end
    end
    plan.spots[i] = cleanSpot({ role = role, mask = ns.Compose.maskOf(classes or {}) })
    return plan.spots[i] ~= false
end

-- A spot's role (an open one becomes a spot of it), keeping the classes
-- that play it.
function RaidCompose.setRole(id, i, role)
    local spot = RaidCompose.spots(id)[i]
    local kept = {}
    for _, class in ipairs(RaidCompose.classesOf(spot)) do
        if ns.Classes.canPlay(class, role) then
            kept[#kept + 1] = class
        end
    end
    return RaidCompose.setSpot(id, i, role, kept)
end

-- A spot's classes, keeping its role (DPS for an open one).
function RaidCompose.setClasses(id, i, classes)
    local spot = RaidCompose.spots(id)[i]
    return RaidCompose.setSpot(id, i, spot and spot.role or "D", classes)
end

function RaidCompose.startFromTypical(id)
    local plan = saved(id)
    if plan and plan.classPlan then
        plan.spots = RaidCompose.typical(id)
    end
end

function RaidCompose.clearAll(id)
    local plan, raid = saved(id)
    if plan and plan.classPlan then
        plan.spots = {}
        for i = 1, raid.size do
            plan.spots[i] = false
        end
    end
end

-- The spots planned: { total, T, H, D }.
function RaidCompose.planned(id)
    local result = { total = 0, T = 0, H = 0, D = 0 }
    for _, spot in ipairs(RaidCompose.spots(id)) do
        if spot then
            result[spot.role] = result[spot.role] + 1
            result.total = result.total + 1
        end
    end
    return result
end

-- "Protection" for a warrior tank; nil where the role has no one spec.
function RaidCompose.specName(class, role)
    local specs = SPECS[class]
    local spec = specs and specs[role]
    return spec and ns.L[spec] or nil
end

-- A raid group's kind by its spots: "Tanks", "Healers", "Casters", "Melee"
-- or "Ranged"; nil while it has none planned.
function RaidCompose.groupKind(spots, group)
    local counts, any = { T = 0, H = 0, caster = 0, melee = 0, ranged = 0 }, false
    for i = (group - 1) * RaidCompose.GROUP + 1, group * RaidCompose.GROUP do
        local spot = spots[i]
        if spot then
            any = true
            local class = RaidCompose.classesOf(spot)[1]
            if spot.role == "T" or spot.role == "H" then
                counts[spot.role] = counts[spot.role] + 1
            elseif CASTERS[class] then
                counts.caster = counts.caster + 1
            elseif MELEE[class] then
                counts.melee = counts.melee + 1
            else
                counts.ranged = counts.ranged + 1
            end
        end
    end
    if not any then
        return nil
    elseif counts.T > 0 then
        return "Tanks"
    elseif counts.H >= 3 then
        return "Healers"
    elseif counts.melee > counts.caster + counts.ranged then
        return "Melee"
    elseif counts.caster + counts.H >= counts.ranged then
        return "Casters"
    end
    return "Ranged"
end

-- The raid's places in spot order, { role, mask, prefer } each: Any class
-- takes any class of the spot's role (prefer: its class, invited first);
-- Choose classes only the spot's classes; an open spot any role and class.
function RaidCompose.places(id)
    local any = RaidCompose.anyClass(id)
    local places = {}
    for i, spot in ipairs(RaidCompose.spots(id)) do
        if not spot then
            places[i] = { role = ns.Compose.ANY_ROLE, mask = 0 }
        elseif any then
            places[i] = { role = spot.role, mask = 0, prefer = onlyClass(spot) }
        else
            places[i] = { role = spot.role, mask = spot.mask or 0 }
        end
    end
    return places
end

local ROLE_FROM_WOW = { TANK = "T", HEALER = "H", DAMAGER = "D" }

-- The player and everyone in the party or raid, { name, roles, class }.
function RaidCompose.people(roles)
    local people = { { name = ns.selfName, roles = roles or ns.charDb.lastRoles or "D",
        class = ns.Party.playerClass(), self = true } }
    local prefix, size = "party", 4
    if IsInRaid and IsInRaid() then
        prefix, size = "raid", 40
    end
    local listed = ns.RaidFinder.joinedRoles()
    for i = 1, size do
        local unit = prefix .. i
        local name = UnitExists(unit) and ns.Party.unitName(unit)
        if name and name ~= ns.selfName then
            local _, class = UnitClass(unit)
            local assigned = UnitGroupRolesAssigned and ROLE_FROM_WOW[UnitGroupRolesAssigned(unit)]
            local theirs = listed[name] or ns.RoleSync.expected(name) or assigned
            theirs = (theirs and ns.Classes.filter(theirs, class)) or ns.Classes.allowed(class) or "D"
            people[#people + 1] = { name = name, roles = theirs ~= "" and theirs or "D", class = class }
        end
    end
    return people
end

-- Compose.seatPlaces for the group now, with the invites still out; a
-- player first takes a spot that prefers their class, for a role of theirs
-- (in their order), so the typical layout's groups hold. Free places keep
-- what they prefer.
function RaidCompose.seating(id, roles)
    local places = RaidCompose.places(id)
    local people = RaidCompose.people(roles)
    local seats, taken = {}, {}
    for i, person in ipairs(people) do
        for r = 1, #(person.roles or "") do
            local role = string.sub(person.roles, r, r)
            for slot, place in ipairs(places) do
                if not seats[i] and not taken[slot] and place.prefer and place.prefer == person.class
                    and place.role == role then
                    seats[i], taken[slot] = slot, true
                end
            end
        end
    end
    local rest, restPeople, slots, owners = {}, {}, {}, {}
    for slot, place in ipairs(places) do
        if not taken[slot] then
            rest[#rest + 1], slots[#rest + 1] = place, slot
        end
    end
    for i, person in ipairs(people) do
        if not seats[i] then
            restPeople[#restPeople + 1], owners[#restPeople + 1] = person, i
        end
    end
    local seat = ns.Compose.seatPlaces(rest, restPeople, ns.RaidFinder.coming())
    for k, at in pairs(seat.seats) do
        seats[owners[k]] = slots[at]
    end
    local coming = {}
    for k, at in pairs(seat.coming) do
        coming[k] = slots[at]
    end
    local free = {}
    for _, place in ipairs(seat.free) do
        local slot = slots[place.slot]
        free[#free + 1] = { slot = slot, role = place.role, mask = place.mask, prefer = places[slot].prefer }
    end
    return { seats = seats, coming = coming, free = free, places = places }
end

-- Whether a listed player ({ roles, classToken }) is of a class a free
-- place of their role prefers (Any class: the layout's class).
function RaidCompose.preferred(free, listing)
    for _, place in ipairs(free) do
        if place.prefer and place.prefer == listing.classToken
            and string.find(listing.roles or "", place.role, 1, true) then
            return true
        end
    end
    return false
end

-- The raid group (1-8) each member's spot is in, by name, for the members
-- seated now.
function RaidCompose.groupsByName(id, roles)
    local seat = RaidCompose.seating(id, roles)
    local people = RaidCompose.people(roles)
    local groups = {}
    for i, slot in pairs(seat.seats) do
        local person = people[i]
        if person and person.name then
            groups[person.name] = math.ceil(slot / RaidCompose.GROUP)
        end
    end
    return groups
end

-- Moving players to their spot's raid group: each once, in WoW's raid
-- (SetRaidSubgroup into a group with room, else SwapRaidSubgroup with a
-- member who is not in their own group yet), one move a second, out of
-- combat. placed: names already moved or found in their group.
local lastMove = 0

function RaidCompose.sortRaid(id, roles, placed)
    if not (IsInRaid and IsInRaid()) or not UnitIsGroupLeader("player") or InCombatLockdown() then
        return false
    end
    local roster, setGroup, swap = _G.GetRaidRosterInfo, _G.SetRaidSubgroup, _G.SwapRaidSubgroup
    if type(roster) ~= "function" or type(setGroup) ~= "function" or GetTime() - lastMove < 1 then
        return false
    end
    local wanted = RaidCompose.groupsByName(id, roles)
    local members, sizes = {}, {}
    for i = 1, 40 do
        local ok, name, _, group = pcall(roster, i)
        -- Forever's names have a space; the roster's form is unmeasured, the
        -- raid unit's (same index) is the one the rest of the addon reads.
        name = ok and (ns.Party.unitName("raid" .. i) or name)
        if ok and type(name) == "string" and not ns.isSecret(name) and tonumber(group) then
            members[#members + 1] = { index = i, name = name, group = tonumber(group) }
            sizes[tonumber(group)] = (sizes[tonumber(group)] or 0) + 1
        end
    end
    local function wantedOf(member)
        local key = ns.Whispers.find(wanted, member.name)
        return key and wanted[key]
    end
    for _, member in ipairs(members) do
        local target = wantedOf(member)
        if target and member.group == target then
            placed[member.name] = true
        elseif target and not placed[member.name] then
            local ok
            if (sizes[target] or 0) < RaidCompose.GROUP then
                ok = pcall(setGroup, member.index, target)
            elseif type(swap) == "function" then
                for _, other in ipairs(members) do
                    if other.group == target and wantedOf(other) ~= target then
                        ok = pcall(swap, member.index, other.index)
                        break
                    end
                end
            end
            if ok ~= nil then
                lastMove = GetTime()
                placed[member.name] = true
                Log.detail("Raid groups: %s to group %d (%s).", member.name, target, ok and "ok" or "failed")
                return true
            end
        end
    end
    return false
end

ns.RaidCompose = RaidCompose
