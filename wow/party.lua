local _, ns = ...

local Party = {}

local ROLE_FROM_WOW = { TANK = "T", HEALER = "H", DAMAGER = "D" }

local function isSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) == true
end

-- Forever puts the surname in UnitFullName's realm slot ("Roos", "Bieff"),
-- while the server identifies the player as "Roos Bieff".
function Party.unitName(unit)
    local name, second = UnitFullName(unit)
    if type(name) ~= "string" or isSecret(name) or name == "" or name == UNKNOWNOBJECT then
        return nil
    end
    if type(second) == "string" and second ~= "" and second ~= GetNormalizedRealmName() then
        return name .. " " .. second
    end
    return name
end

function Party.playerClass()
    local _, classToken = UnitClass("player")
    return classToken
end

function Party.playerLevel()
    return UnitLevel("player")
end

function Party.inGroup()
    return IsInGroup()
end

-- Where a message to the whole group goes: in a raid, party chat reaches
-- only the player's own subgroup of five.
function Party.chatType()
    return IsInRaid and IsInRaid() and "RAID" or "PARTY"
end

-- "solo", "leader", "member" or "raid". A raid built for a dungeon of ten
-- is the player's own group: there "leader" or "member" as in a party.
function Party.state()
    if IsInRaid and IsInRaid() then
        if not (ns.Raid and ns.Raid.fits() and ns.Raid.isOn()) then
            return "raid"
        end
        return UnitIsGroupLeader("player") and "leader" or "member"
    end
    if not Party.inGroup() then
        return "solo"
    end
    return UnitIsGroupLeader("player") and "leader" or "member"
end

-- The units of the other players in the group: party1-4, or in a raid
-- the raid's units but the player's own.
function Party.units()
    local units = {}
    if IsInRaid and IsInRaid() then
        for i = 1, GetNumGroupMembers() or 0 do
            if not UnitIsUnit("raid" .. i, "player") then
                units[#units + 1] = "raid" .. i
            end
        end
        return units
    end
    for i = 1, 4 do
        units[#units + 1] = "party" .. i
    end
    return units
end

-- The other party members (in a raid: the other raid members), or nil
-- while some name is not loaded yet.
function Party.members()
    local members = {}
    if Party.state() == "solo" then
        return members
    end
    for _, unit in ipairs(Party.units()) do
        if UnitExists(unit) then
            local name = Party.unitName(unit)
            if not name then
                return nil
            end
            local assigned = UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit)
            local _, classToken = UnitClass(unit)
            members[#members + 1] = {
                unit = unit, name = name, level = UnitLevel(unit) or 0, wowRole = ROLE_FROM_WOW[assigned],
                classToken = classToken,
            }
        end
    end
    return members
end

ns.Party = Party
