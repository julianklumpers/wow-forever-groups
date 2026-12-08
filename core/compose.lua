local _, ns = ...
ns = ns or {}

local Roles = ns.Roles or require("core.roles")
local Classes = ns.Classes or require("core.classes")

-- A leader's wishes for the classes in their group ("Compose your party"):
-- per place of a dungeon group (tank, healer, three DPS) the classes allowed
-- there, 0 for any class. Prefer mode lets anyone in after a while (`until`,
-- server time); 0 keeps the wishes for good. On the wire it is one field of
-- the queue entry: "<until>:<mask>.<mask>.<mask>.<mask>.<mask>".
local Compose = {}

Compose.CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
Compose.SLOT_ROLES = { "T", "H", "D", "D", "D" }

local BIT = {}
for i, class in ipairs(Compose.CLASSES) do
    BIT[class] = 2 ^ (i - 1)
end
local ALL = 2 ^ #Compose.CLASSES - 1

local function hasBit(mask, bit)
    return mask % (bit * 2) >= bit
end

function Compose.allows(mask, class)
    if mask == 0 then
        return true
    end
    return class ~= nil and BIT[class] ~= nil and hasBit(mask, BIT[class])
end

function Compose.maskOf(classes)
    local mask = 0
    for _, class in ipairs(classes) do
        if BIT[class] and not hasBit(mask, BIT[class]) then
            mask = mask + BIT[class]
        end
    end
    return mask
end

function Compose.classesOf(mask)
    local list = {}
    for _, class in ipairs(Compose.CLASSES) do
        if mask ~= 0 and hasBit(mask, BIT[class]) then
            list[#list + 1] = class
        end
    end
    return list
end

-- The classes that can play a place's role, in the order above.
function Compose.classesFor(role)
    local list = {}
    for _, class in ipairs(Compose.CLASSES) do
        if Classes.canPlay(class, role) then
            list[#list + 1] = class
        end
    end
    return list
end

local function anyWish(masks)
    for _, mask in ipairs(masks or {}) do
        if mask ~= 0 then
            return true
        end
    end
    return false
end

-- rules: { untilAt = server time or 0, masks = { one per place } }; nil
-- when no place has a wish.
function Compose.encode(rules)
    if not rules or not anyWish(rules.masks) then
        return nil
    end
    local parts = {}
    for i = 1, #Compose.SLOT_ROLES do
        parts[i] = tostring(math.floor(rules.masks[i] or 0))
    end
    return tostring(math.floor(rules.untilAt or 0)) .. ":" .. table.concat(parts, ".")
end

function Compose.decode(text)
    if type(text) ~= "string" then
        return nil
    end
    local untilText, rest = string.match(text, "^(%d+):([%d%.]+)$")
    if not untilText then
        return nil
    end
    local masks = {}
    for mask in string.gmatch(rest, "%d+") do
        masks[#masks + 1] = tonumber(mask)
    end
    if #masks ~= #Compose.SLOT_ROLES then
        return nil
    end
    for _, mask in ipairs(masks) do
        if mask > ALL then
            return nil
        end
    end
    local rules = { untilAt = tonumber(untilText), masks = masks }
    return anyWish(masks) and rules or nil
end

function Compose.isValid(text)
    return Compose.decode(text) ~= nil
end

-- The wishes still in force at `now`: prefer mode ends at untilAt.
function Compose.active(text, now)
    local rules = Compose.decode(text)
    if rules and (rules.untilAt == 0 or (type(now) == "number" and now < rules.untilAt)) then
        return rules
    end
    return nil
end

-- Gives each member a place of their own: places { { role, mask } },
-- members { { role or roles ("TD"), class or nil } }. A member takes a place
-- of a role they play whose mask allows their class (unknown class: only a
-- place for any class). Places with a wish are tried first, the strictest
-- (fewest classes) before the others, so the open ones stay free for players
-- whose class is not known and a Rogue does not take the "Mage or Rogue"
-- place while a "Rogue" one is free. Returns the place (index) of each
-- member, or nil when they don't all fit.
local function classCount(mask)
    if mask == 0 then
        return math.huge
    end
    local count = 0
    for _, class in ipairs(Compose.CLASSES) do
        if hasBit(mask, BIT[class]) then
            count = count + 1
        end
    end
    return count
end

local ANY_ROLE = "*"

local function takes(place, member)
    local roles = member.roles or member.role or ""
    return (place.role == ANY_ROLE or string.find(roles, place.role, 1, true) ~= nil)
        and (member.anyClass or Compose.allows(place.mask, member.class))
end

-- Whether members from `from` on can each still get a place not taken
-- (augmenting paths): lets `match` drop a choice that leads nowhere at once,
-- instead of trying every way to seat the members before it (a raid's open
-- places for any role made that exponential).
local function completable(places, members, from, taken)
    local owner = {}
    local function augment(index, seen)
        for at = 1, #places do
            if not taken[at] and not seen[at] and takes(places[at], members[index]) then
                seen[at] = true
                if not owner[at] or augment(owner[at], seen) then
                    owner[at] = index
                    return true
                end
            end
        end
        return false
    end
    for index = from, #members do
        if not augment(index, {}) then
            return false
        end
    end
    return true
end

local function match(places, members)
    local order = {}
    for i = 1, #places do
        order[i] = i
    end
    table.sort(order, function(a, b)
        local countA, countB = classCount(places[a].mask), classCount(places[b].mask)
        if countA ~= countB then
            return countA < countB
        end
        if (places[a].last == true) ~= (places[b].last == true) then
            return not places[a].last
        end
        return a < b
    end)
    local taken, placed = {}, {}
    local function walk(index)
        if index > #members then
            return true
        end
        local member = members[index]
        -- A place like one that failed here fails too: without this, ten
        -- alike DPS places make a misfit try every order of those before it.
        local failed = {}
        for _, at in ipairs(order) do
            local place = places[at]
            local kind = place.role .. ":" .. place.mask .. ":" .. tostring(place.last == true)
            if not taken[at] and not failed[kind] and takes(place, member) then
                taken[at], placed[index] = true, at
                if completable(places, members, index + 1, taken) and walk(index + 1) then
                    return true
                end
                taken[at], placed[index] = nil, nil
                failed[kind] = true
            end
        end
        return false
    end
    if walk(1) then
        return placed
    end
    return nil
end

local function allPlaces(masks, roles, lastSlot)
    local places = {}
    for slot, role in ipairs(roles or Compose.SLOT_ROLES) do
        places[slot] = { slot = slot, role = role, mask = masks[slot] or 0, last = slot == lastSlot or nil }
    end
    return places
end

-- members: { { role or roles, class } }. The place of each member, by index,
-- or nil.
function Compose.place(rules, members)
    return match(allPlaces(rules.masks), members)
end

function Compose.fits(rules, members)
    return match(allPlaces(rules.masks), members) ~= nil
end

-- Whether these members (picks still to come) all fit the free places
-- ({ { role, mask } }) left of a group.
function Compose.fitsPlaces(places, members)
    return match(places, members) ~= nil
end

-- One way to seat a leader's own group under their wishes, used for what
-- goes with the queue entry, the filler and the window alike, so they always
-- agree. people: the player and the party, each { role, class, slot }: a
-- remembered place (slot) is kept; otherwise a place of their role without a
-- wish, so they never use up a wish meant for someone still to come (a Mage
-- leader wishing for a Mage wants a second one); only then a wished place
-- their class fits, then any. coming: players on their way (invites still
-- out, players a formed group brought), { role, class }: matched with
-- `match`, a wished place their class fits first, the strictest first, as
-- that is what they were taken for. Returns { seats (place per person),
-- coming (place per player coming), wire (the masks with every place taken
-- set to 0: the matchmaker knows these players only by role), free (the
-- places left, { slot, role, mask }) }. roles: the role of each place
-- (Compose.SLOT_ROLES by default; ten for a group of ten). lastSlot: a place
-- taken only when no other of the role is left (a group of ten's
-- healer-or-DPS place, so the leader can still choose its role).
function Compose.seat(masks, people, coming, roles, lastSlot)
    roles = roles or Compose.SLOT_ROLES
    local slotOrder = {}
    for slot = 1, #roles do
        if slot ~= lastSlot then
            slotOrder[#slotOrder + 1] = slot
        end
    end
    if lastSlot and roles[lastSlot] then
        slotOrder[#slotOrder + 1] = lastSlot
    end
    local taken, seats = {}, {}
    local function mask(slot)
        return masks[slot] or 0
    end
    for i, person in ipairs(people) do
        local slot = person.slot
        if slot and roles[slot] == person.role and not taken[slot] then
            taken[slot], seats[i] = true, slot
        end
    end
    for i, person in ipairs(people) do
        if not seats[i] then
            local chosen
            for _, wanted in ipairs({ "open", "fits", "any" }) do
                for _, slot in ipairs(slotOrder) do
                    local role = roles[slot]
                    if not chosen and not taken[slot] and role == person.role
                        and ((wanted == "open" and mask(slot) == 0)
                            or (wanted == "fits" and Compose.allows(mask(slot), person.class))
                            or wanted == "any") then
                        chosen = slot
                    end
                end
            end
            if chosen then
                taken[chosen], seats[i] = true, chosen
            end
        end
    end
    local left = {}
    for _, place in ipairs(allPlaces(masks, roles, lastSlot)) do
        if not taken[place.slot] then
            left[#left + 1] = place
        end
    end
    local comingSeats = {}
    local placed = match(left, coming)
    if placed then
        for i, at in pairs(placed) do
            taken[left[at].slot], comingSeats[i] = true, left[at].slot
        end
    else
        -- The wishes changed after inviting: a player coming still takes a
        -- place of their role, so it is not filled twice over.
        for i, player in ipairs(coming) do
            for _, lastToo in ipairs({ false, true }) do
                for _, place in ipairs(left) do
                    if not comingSeats[i] and not taken[place.slot] and place.role == player.role
                        and (lastToo or not place.last) then
                        taken[place.slot], comingSeats[i] = true, place.slot
                    end
                end
            end
        end
    end
    local wire, free = {}, {}
    for slot, role in ipairs(roles) do
        wire[slot] = taken[slot] and 0 or mask(slot)
        if not taken[slot] then
            free[#free + 1] = { slot = slot, role = role, mask = mask(slot) }
        end
    end
    return { seats = seats, coming = comingSeats, wire = wire, free = free }
end

-- Questing groups: the leader's five places carry no role (a questing group
-- takes any role), and the leader closes the places they don't want filled.
-- On the wire the group's size rides in the quest key ("176-4") and the
-- masks are those of its open places in order, padded with 0 to five; a
-- player takes a place whose mask allows their class, a player whose class is
-- not known only a place without a wish (anyClass: any place).
local function questPlaces(masks, size)
    local places = {}
    for i = 1, size do
        places[i] = { slot = i, role = "Q", mask = masks[i] or 0 }
    end
    return places
end

local function questMembers(members)
    local list = {}
    for i, member in ipairs(members) do
        list[i] = { roles = "Q", class = member.class, anyClass = member.anyClass }
    end
    return list
end

-- Whether these members ({ class, anyClass } each) all get a place of their
-- own among the first `size` places.
function Compose.fitsQuest(masks, size, members)
    if #members > size then
        return false
    end
    return match(questPlaces(masks, size), questMembers(members)) ~= nil
end

-- Seats a questing leader's own group under their wishes: people (the
-- player and the party, { class }) take a place without a wish first, then
-- one their class fits, then any open one, and a closed place only when no
-- open one is left (it opens again); coming (invites out, { class }) a place
-- their class fits, the strictest first, else any open one. masks and closed
-- per place (1-5). Returns { seats (place per person), coming (place per
-- player coming), size (the group's places: open or taken), wire (the open
-- places' masks in order with every taken place 0, padded to five), free
-- (the open places left: { slot, mask }) }.
function Compose.seatQuest(masks, closed, people, coming)
    local count = #Compose.SLOT_ROLES
    local taken, seats, opened = {}, {}, {}
    local function mask(slot)
        return masks[slot] or 0
    end
    local function isOpen(slot)
        return not closed[slot] or opened[slot]
    end
    for i, person in ipairs(people) do
        local chosen
        for _, wanted in ipairs({ "open", "fits", "any", "closed" }) do
            for slot = 1, count do
                if not chosen and not taken[slot]
                    and ((wanted == "open" and isOpen(slot) and mask(slot) == 0)
                        or (wanted == "fits" and isOpen(slot) and Compose.allows(mask(slot), person.class))
                        or (wanted == "any" and isOpen(slot))
                        or wanted == "closed") then
                    chosen = slot
                end
            end
        end
        if chosen then
            taken[chosen], seats[i], opened[chosen] = true, chosen, true
        end
    end
    local left = {}
    for slot = 1, count do
        if isOpen(slot) and not taken[slot] then
            left[#left + 1] = { slot = slot, role = "Q", mask = mask(slot) }
        end
    end
    local comingSeats = {}
    local placed = match(left, questMembers(coming))
    for i in ipairs(coming) do
        local at = placed and placed[i]
        if not at then
            for index, place in ipairs(left) do
                if not taken[place.slot] then
                    at = index
                    break
                end
            end
        end
        if at and not taken[left[at].slot] then
            taken[left[at].slot], comingSeats[i] = true, left[at].slot
        end
    end
    local wire, free, size = {}, {}, 0
    for slot = 1, count do
        if isOpen(slot) then
            size = size + 1
            wire[size] = taken[slot] and 0 or mask(slot)
            if not taken[slot] then
                free[#free + 1] = { slot = slot, mask = mask(slot) }
            end
        end
    end
    for i = size + 1, count do
        wire[i] = 0
    end
    return { seats = seats, coming = comingSeats, size = size, wire = wire, free = free }
end

-- Whether every place of the group can get a player at all: each place a
-- different one of these members (each { roles, class }) whose roles include
-- the place's and whose class the place allows. A quick test before a
-- search: a wish for a class nobody in the queue plays fails it at once.
function Compose.canFill(rules, members)
    local owner = {}
    local function augment(slot, seen)
        for index, member in ipairs(members) do
            if not seen[index] and string.find(member.roles or member.role or "", Compose.SLOT_ROLES[slot], 1, true)
                and Compose.allows(rules.masks[slot] or 0, member.class) then
                seen[index] = true
                local current
                for other, holder in pairs(owner) do
                    if holder == index then
                        current = other
                    end
                end
                -- A member who holds another place may move when that place can
                -- get someone else (augment fills it again).
                if not current or augment(current, seen) then
                    owner[slot] = index
                    return true
                end
            end
        end
        return false
    end
    for slot = 1, #Compose.SLOT_ROLES do
        if not augment(slot, {}) then
            return false
        end
    end
    return true
end

-- Battleground groups: up to fifteen places, each with a role (T, H or D;
-- "*" takes any role) and the classes it takes (a mask, 0 for any). On the
-- wire only the places still free, counted per role and mask:
-- "B:H0x2.D0" is two healer places and a DPS place for any class; "B:" a
-- group without free places.
Compose.BG_PLACES = 15
Compose.ANY_ROLE = ANY_ROLE
local PLACE_ROLES = { T = 1, H = 2, D = 3, [ANY_ROLE] = 4 }

function Compose.encodePlaces(places)
    local counts, keys = {}, {}
    for _, place in ipairs(places) do
        local key = place.role .. math.floor(place.mask or 0)
        if not counts[key] then
            keys[#keys + 1] = { key = key, role = place.role, mask = math.floor(place.mask or 0) }
            counts[key] = 0
        end
        counts[key] = counts[key] + 1
    end
    table.sort(keys, function(a, b)
        if a.role ~= b.role then
            return PLACE_ROLES[a.role] < PLACE_ROLES[b.role]
        end
        return a.mask < b.mask
    end)
    local parts = {}
    for i, key in ipairs(keys) do
        local count = counts[key.key]
        parts[i] = key.key .. (count > 1 and ("x" .. count) or "")
    end
    return "B:" .. table.concat(parts, ".")
end

-- The free places ({ role, mask } each) of a wire text, or nil.
function Compose.decodePlaces(text)
    if type(text) ~= "string" then
        return nil
    end
    local rest = string.match(text, "^B:(.*)$")
    if not rest then
        return nil
    end
    local places = {}
    if rest == "" then
        return places
    end
    for part in string.gmatch(rest .. ".", "([^%.]*)%.") do
        local role, mask, count = string.match(part, "^([THD%*])(%d+)x?(%d*)$")
        mask, count = tonumber(mask), count == "" and 1 or tonumber(count)
        if not role or mask > ALL or count < 1 or (count > 1 and not string.find(part, "x", 1, true)) then
            return nil
        end
        for _ = 1, count do
            places[#places + 1] = { role = role, mask = mask }
            if #places > Compose.BG_PLACES then
                return nil
            end
        end
    end
    return places
end

function Compose.isValidPlaces(text)
    return Compose.decodePlaces(text) ~= nil
end

-- Whether these members ({ role or roles, class, anyClass } each) all get a
-- free place of their own.
function Compose.fitsFree(places, members)
    return #members <= #places and match(places, members) ~= nil
end

-- The place (index in places) of each member, or nil when they don't all
-- fit.
function Compose.placeIn(places, members)
    return match(places, members)
end

-- Seats a battleground leader's own group: places ({ role, mask } each, the
-- open ones); people (the player and the group, { roles, class }) each take a
-- place of one of their roles without a wish first, then one their class
-- fits, then any of their roles, then a DPS place for any class (so a tank
-- without a tank place leaves the healer places free), then any place
-- left; coming (invites out,
-- { roles, class }) are matched to the rest as players picked for it (a
-- wished place their class fits), else a place of their role, else any.
-- Returns { seats (place per person), coming (place per player coming), free
-- (the places left, { slot, role, mask }) }.
function Compose.seatPlaces(places, people, coming)
    local taken, seats = {}, {}
    local function playable(place, roles)
        return place.role == ANY_ROLE or string.find(roles, place.role, 1, true) ~= nil
    end
    local function rolesOf(person)
        return person.roles or person.role or ""
    end
    local function pass(list, result, tries)
        for i, person in ipairs(list) do
            local roles = rolesOf(person)
            for _, wanted in ipairs(tries) do
                for slot, place in ipairs(places) do
                    if not result[i] and not taken[slot]
                        and ((wanted == "open" and playable(place, roles) and (place.mask or 0) == 0)
                            or (wanted == "fits" and playable(place, roles)
                                and Compose.allows(place.mask or 0, person.class))
                            or (wanted == "role" and playable(place, roles))
                            or (wanted == "dps" and playable(place, "D") and (place.mask or 0) == 0)
                            or wanted == "any") then
                        taken[slot], result[i] = true, slot
                    end
                end
            end
        end
    end
    -- One role after the other, in the order the player gave them, so a
    -- leader who heals takes a healer place before a DPS one.
    for i, person in ipairs(people) do
        local roles = rolesOf(person)
        for r = 1, #roles do
            local one = { roles = string.sub(roles, r, r), class = person.class }
            local seat = {}
            pass({ one }, seat, { "open", "fits" })
            if seat[1] then
                seats[i] = seat[1]
                break
            end
        end
    end
    local rest = {}
    for i, person in ipairs(people) do
        if not seats[i] then
            rest[#rest + 1] = { index = i, person = person }
        end
    end
    for _, item in ipairs(rest) do
        local seat = {}
        pass({ item.person }, seat, { "role", "dps", "any" })
        seats[item.index] = seat[1]
    end
    local left = {}
    for slot, place in ipairs(places) do
        if not taken[slot] then
            left[#left + 1] = { slot = slot, role = place.role, mask = place.mask or 0 }
        end
    end
    local comingSeats = {}
    local placed = match(left, coming)
    if placed then
        for i, at in pairs(placed) do
            taken[left[at].slot], comingSeats[i] = true, left[at].slot
        end
    else
        pass(coming, comingSeats, { "role", "dps", "any" })
    end
    local free = {}
    for slot, place in ipairs(places) do
        if not taken[slot] then
            free[#free + 1] = { slot = slot, role = place.role, mask = place.mask or 0 }
        end
    end
    return { seats = seats, coming = comingSeats, free = free }
end

-- The roles of `roles` a player of this class could still take at all.
function Compose.rolesFor(rules, class, roles)
    local result = ""
    for _, role in ipairs(Roles.ORDER) do
        if Roles.has(roles, role) then
            for slot, slotRole in ipairs(Compose.SLOT_ROLES) do
                if slotRole == role and Compose.allows(rules.masks[slot], class) then
                    result = result .. role
                    break
                end
            end
        end
    end
    return result
end

ns.Compose = Compose
return Compose
