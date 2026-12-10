local _, ns = ...

-- Item levels of the player and of party and raid members: a member with
-- Forever Groups tells theirs over the party addon channel
-- ("v1|IL|<level>"), any other is read when inspected (wow/inspectspec.lua,
-- C_PaperDollInfo.GetInspectItemLevel, /fgp inspect 2026-12-10). Kept for
-- the session.
local ItemLevel = {}

local PREFIX = "v1|IL|"
local SHARE_DELAY = 3
local MAX_LEVEL = 1000

local known = {}
local sharedText
local shareScheduled = false

local function isSecret(value)
    if canaccessvalue ~= nil then
        return not canaccessvalue(value)
    end
    return issecretvalue ~= nil and issecretvalue(value) == true
end

local function whole(value)
    if value == nil or isSecret(value) or type(value) ~= "number" or value <= 0 or value > MAX_LEVEL then
        return nil
    end
    return math.floor(value + 0.5)
end

-- The player's own: the items worn (GetAverageItemLevel's second return).
function ItemLevel.own()
    if type(GetAverageItemLevel) ~= "function" then
        return nil
    end
    local ok, overall, equipped = pcall(GetAverageItemLevel)
    if not ok then
        return nil
    end
    return whole(equipped) or whole(overall)
end

function ItemLevel.learn(name, level)
    level = whole(level)
    if name and level then
        known[name] = level
        return true
    end
    return false
end

-- A player's item level, or nil while not known.
function ItemLevel.of(name)
    if not name then
        return nil
    end
    if name == ns.selfName then
        return ItemLevel.own()
    end
    return known[name]
end

-- The average of the names whose level is known, and how many those are.
function ItemLevel.average(names)
    local total, count = 0, 0
    for _, name in ipairs(names) do
        local level = ItemLevel.of(name)
        if level then
            total, count = total + level, count + 1
        end
    end
    if count == 0 then
        return nil, 0
    end
    return math.floor(total / count + 0.5), count
end

-- force: the group changed, so a newcomer gets it even when it is the same.
function ItemLevel.shareSoon(force)
    if force then
        sharedText = nil
    end
    if shareScheduled then
        return
    end
    shareScheduled = true
    C_Timer.After(SHARE_DELAY, function()
        shareScheduled = false
        local level = IsInGroup() and ItemLevel.own()
        local text = level and (PREFIX .. level)
        if text and text ~= sharedText then
            if ns.Comm.sendParty(text) then
                sharedText = text
            else
                ItemLevel.shareSoon(false)
            end
        end
    end)
end

-- From the party addon channel; returns true when the message was ours.
function ItemLevel.onMessage(sender, text)
    if string.sub(text, 1, #PREFIX) ~= PREFIX then
        return false
    end
    if ItemLevel.learn(sender, tonumber(string.match(text, "^v1|IL|(%d+)$"))) and ns.Window then
        ns.Window.refresh()
    end
    return true
end

function ItemLevel.init()
    local members
    ns.on("GROUP_ROSTER_UPDATE", function()
        local list = ns.Party.members()
        if not list and IsInGroup() then
            return
        end
        local names = {}
        for _, member in ipairs(list or {}) do
            names[#names + 1] = member.name
        end
        table.sort(names)
        local now = table.concat(names, ",")
        ItemLevel.shareSoon(now ~= members)
        members = now
    end)
    ns.on("PLAYER_EQUIPMENT_CHANGED", function()
        ItemLevel.shareSoon(false)
    end)
end

ns.ItemLevel = ItemLevel
