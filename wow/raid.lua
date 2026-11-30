local _, ns = ...

local Log = ns.Log

-- A dungeon group of ten (Upper Blackrock Spire) is a raid in WoW: a party
-- holds five, so past that the group is turned into a raid first. While
-- the player follows, builds or searches such a group, the raid is their
-- own group (Party.state), not another one.
local Raid = {}

local CONVERT_WAIT = 5
local convertedAt

-- The dungeons that decide the group's size: the group followed while in a
-- group, else the queue entry, else the ticked dungeons. nil for a raid the
-- player leads without either: it can only be a group of ten.
local function dungeons()
    local context = ns.charDb and ns.charDb.groupContext
    if context and context.dungeon and IsInGroup() then
        return { context.dungeon }
    end
    local entry = ns.engine and ns.engine.myEntry
    if entry then
        return entry.dungeons
    end
    if IsInRaid() and UnitIsGroupLeader("player") then
        return nil
    end
    local ids = {}
    for id, ticked in pairs(ns.charDb and ns.charDb.lastDungeons or {}) do
        if ticked then
            ids[#ids + 1] = id
        end
    end
    return ns.GroupSize.apart(ids)
end

function Raid.layout()
    local ids = dungeons()
    return ids and ns.GroupSize.forDungeons(ids) or ns.GroupSize.RAID
end

-- Whether the raid the player is in can be a group of ten: not bigger, and
-- not a battleground's.
function Raid.fits()
    local _, instanceType = IsInInstance()
    return (GetNumGroupMembers() or 0) <= ns.GroupSize.RAID.size and instanceType ~= "pvp"
end

function Raid.isOn()
    return Raid.layout() == ns.GroupSize.RAID
end

function Raid.size()
    return Raid.layout().size
end

-- Turns a party that has no room left into a raid, at most once in a few
-- seconds (WoW takes a moment). True while the group is not a raid yet, so
-- the caller waits before inviting more. Only once someone else joined:
-- the first invite already makes a party of one, and what WoW does with
-- that one turned into a raid is not known (the battleground filler waits
-- for two as well).
function Raid.makeRoom(have, waiting)
    if IsInRaid() or not IsInGroup() or (GetNumGroupMembers() or 0) < 2 or have + waiting < 5 then
        return false
    end
    if not convertedAt or GetTime() - convertedAt > CONVERT_WAIT then
        convertedAt = GetTime()
        local ok = pcall(C_PartyInfo.ConvertToRaid)
        Log.detail("Turning the group into a raid for its ten players: %s", ok and "ok" or "failed")
    end
    return true
end

ns.Raid = Raid
