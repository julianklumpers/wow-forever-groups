local _, ns = ...
ns = ns or {}

local Config = ns.Config or require("core.config")
local Dungeons = ns.Dungeons or require("core.dungeons")

-- The places of a dungeon group. A party of five has Config.SLOTS. A group
-- of ten (Upper Blackrock Spire) has two tanks, two healers, five DPS and
-- one place that takes a healer or a DPS: slots are the most of each role,
-- least the healers and DPS it needs at the very least.
local GroupSize = {}

GroupSize.PARTY = { size = 5, slots = Config.SLOTS }
GroupSize.RAID = { size = 10, slots = { T = 2, H = 3, D = 6 }, least = { H = 2, D = 5 } }

function GroupSize.forDungeon(id)
    return Dungeons.size(id) > GroupSize.PARTY.size and GroupSize.RAID or GroupSize.PARTY
end

-- The layout of a search: a group of ten never mixes with a party, so one
-- dungeon of ten in the list makes it ten.
function GroupSize.forDungeons(ids)
    for _, id in ipairs(ids or {}) do
        if GroupSize.forDungeon(id) == GroupSize.RAID then
            return GroupSize.RAID
        end
    end
    return GroupSize.PARTY
end

-- The list without its dungeons for a group of ten when it has others too
-- (ticks saved or typed before a group of ten was searched on its own).
function GroupSize.apart(ids)
    local party, raid = {}, {}
    for _, id in ipairs(ids or {}) do
        local list = GroupSize.forDungeon(id) == GroupSize.RAID and raid or party
        list[#list + 1] = id
    end
    return #party > 0 and party or raid
end

-- Whether players in these roles ({ T, H, D } counts) fit the layout
-- together: no role over its most, and room left for every tank.
function GroupSize.fits(layout, counts)
    for role, most in pairs(layout.slots) do
        if (counts[role] or 0) > most then
            return false
        end
    end
    return (counts.H or 0) + (counts.D or 0) <= layout.size - layout.slots.T
end

-- The places still open ({ T, H, D }) with these roles filled. flex ("H"
-- or "D", default "H") is what the place for a healer or a DPS asks for
-- while it is open.
function GroupSize.open(layout, counts, flex)
    local t, h, d = counts.T or 0, counts.H or 0, counts.D or 0
    local open = { T = math.max(0, layout.slots.T - t) }
    if not layout.least then
        open.H = math.max(0, layout.slots.H - h)
        open.D = math.max(0, layout.slots.D - d)
        return open
    end
    local both = math.max(0, layout.size - layout.slots.T - h - d)
    open.H = math.min(both, math.max(0, layout.least.H - h))
    open.D = math.min(both - open.H, math.max(0, layout.least.D - d))
    local free = both - open.H - open.D
    if flex == "D" then
        open.D = open.D + free
    else
        open.H = open.H + free
    end
    return open
end

-- Whether the place for a healer or a DPS is still open.
function GroupSize.flexOpen(layout, counts)
    if not layout.least then
        return false
    end
    local open = GroupSize.open(layout, counts, "H")
    return open.H > math.max(0, layout.least.H - (counts.H or 0))
end

-- The role of each place, in the order the window shows them: tanks,
-- healers, then the place for a healer or a DPS (as flex asks now), DPS.
function GroupSize.roles(layout, flex)
    if not layout.least then
        return { "T", "H", "D", "D", "D" }
    end
    local roles = {}
    for _ = 1, layout.slots.T do
        roles[#roles + 1] = "T"
    end
    for _ = 1, layout.least.H do
        roles[#roles + 1] = "H"
    end
    roles[#roles + 1] = flex == "D" and "D" or "H"
    for _ = 1, layout.least.D do
        roles[#roles + 1] = "D"
    end
    return roles
end

ns.GroupSize = GroupSize
return GroupSize
