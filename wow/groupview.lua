local _, ns = ...

local L = ns.L

local Dungeons = ns.Dungeons
local Party = ns.Party
local Widgets = ns.Widgets
local Log = ns.Log

-- Follows a party that Forever Groups helped to form: who plays what, which
-- slots are still open, and the moment it is complete.
local GroupView = {}

local LETTER = { TANK = "T", HEALER = "H", DAMAGER = "D" }
local JOIN_TIMEOUT = 180
local MAX_AGE = 3 * 3600

local context

-- Called when Forever Groups starts building a group for this dungeon.
-- Saved per character so the tracked group survives a /reload.
local function setContext(value)
    -- No group followed, or a new one (not a run going on with a
    -- replacement): who left before was in another group.
    if ns.charDb and not (value and (value.complete or value.entered)) then
        ns.charDb.leavers = nil
        ns.Run.forgetDeparted()
    end
    context = value
    if ns.charDb then
        ns.charDb.groupContext = value
    end
end

-- playstyles: the formed group's (core/playstyles.lua ids), if known.
function GroupView.track(dungeon, playstyles)
    if not context or context.dungeon ~= dungeon or context.entered then
        -- A replacement for a run: the group was complete before.
        local complete = context and context.dungeon == dungeon and (context.complete or context.entered) or nil
        -- Whether the player led the search: a party's leader always does,
        -- alone only with Lead chosen.
        local state = Party.state()
        local led = state == "leader" or (state == "solo" and ns.charDb.wantsLead == true)
        setContext({ dungeon = dungeon, announced = false, startedAt = GetServerTime(), complete = complete,
            led = led })
        ns.Entrances.request(dungeon)
        ns.QuestGroup.startDungeon(dungeon)
    end
    if playstyles and #playstyles > 0 then
        context.playstyles = playstyles
    end
end

local function leads(name)
    for _, member in ipairs(Party.members() or {}) do
        if member.name == name then
            return member.unit ~= nil and UnitIsGroupLeader(member.unit) == true
        end
    end
    return false
end

-- A member whose party leader fills the party for a dungeon (the leader's
-- place reports name it) follows that group too: a member who was in the
-- party before the search began hears of no group otherwise. A group the
-- member follows already is kept, unless it was taken from the leader too.
function GroupView.followLeader(name, dungeon)
    if Party.state() ~= "member" or not leads(name) then
        return
    end
    if context and not (context.fromLeader and context.dungeon ~= dungeon) then
        return
    end
    GroupView.track(dungeon)
    context.fromLeader = name
    Log.debug("following %s's group for %s", name, Dungeons.name(dungeon))
end

-- The leader whose group was taken over (GroupView.followLeader), or nil;
-- GroupPlaces lets it go once that leader stops naming it.
function GroupView.leaderFollowed()
    return context and context.fromLeader
end

-- The same group goes on to another dungeon (or the same one again): it is
-- followed for that one from now on, and complete as it is.
function GroupView.goOn(dungeon)
    setContext({ dungeon = dungeon, announced = false, startedAt = GetServerTime(), led = true, joined = true,
        next = true })
    ns.Entrances.request(dungeon)
    ns.QuestGroup.startDungeon(dungeon)
    GroupView.check()
end

function GroupView.playstyles()
    return GroupView.dungeon() and context.playstyles or {}
end

-- "The Deadmines (Relaxed)", or just the name without a known playstyle.
local function groupName()
    local name = Dungeons.name(context.dungeon)
    local styles = ns.Playstyle.describe(context.playstyles)
    return styles and (name .. " (" .. styles .. ")") or name
end

-- The dungeon of the group being followed, while outside it; else nil.
function GroupView.dungeon()
    return context and not context.entered and context.dungeon or nil
end

-- The dungeon of the group being followed, inside it as well; else nil.
-- Whether the player led the search for the group followed (nil when not
-- known: a group followed before this was kept).
function GroupView.ledSearch()
    return context and context.led
end

function GroupView.trackedDungeon()
    return context and Party.inGroup() and context.dungeon or nil
end

-- After loading: picks up the tracked group if the player is still in it.
-- early: right at login, when the group may not be known yet; then only
-- follows a saved group that is already there, and forgets nothing.
function GroupView.restore(early)
    local saved = ns.charDb.groupContext
    if early and not (saved and saved.dungeon and IsInGroup()) then
        return
    end
    if not saved or not saved.dungeon or GetServerTime() - (saved.startedAt or 0) > MAX_AGE then
        setContext(nil)
        return
    end
    if IsInGroup() or (not saved.joined and GetServerTime() - (saved.startedAt or 0) <= JOIN_TIMEOUT) then
        context = saved
    else
        setContext(nil)
    end
end

function GroupView.partySize()
    return #GroupView.composition().members
end

-- Whether the followed group was complete once (or went in): an open place
-- now is someone who left.
function GroupView.wasComplete()
    return context ~= nil and (context.complete == true or context.entered == true)
end

-- Whether the followed group was ever full (not only gone in).
function GroupView.wasFull()
    return context ~= nil and context.complete == true
end

function GroupView.isTracking()
    return context ~= nil
end

-- Dead or a ghost: after a wipe the player runs back from the graveyard,
-- outside the dungeon, and the run goes on.
local function deadOrGhost()
    if type(UnitIsDeadOrGhost) ~= "function" then
        return false
    end
    local ok, dead = pcall(UnitIsDeadOrGhost, "player")
    return ok and dead == true
end

-- In the followed group and its run still ahead or going on: not once the
-- group came back out of the dungeon alive.
function GroupView.isActive()
    return context ~= nil and Party.inGroup()
        and (not context.entered or IsInInstance() == true or (deadOrGhost() and not context.cameOut))
end

-- Stops following the group (another kind of group took its place).
function GroupView.forget()
    setContext(nil)
end

-- The player stopped building a group that was never complete: it is no
-- longer followed, also when invites sent before the stop are accepted
-- after it. A group that was complete once, or went in, stays followed.
function GroupView.stopBuilding()
    if context and not context.entered and not context.complete and not context.announced then
        setContext(nil)
    end
end

-- Puts another group in place of the one followed, without saving it;
-- returns the one it replaced.
function GroupView.swapContext(value)
    local old = context
    context = value
    return old
end

-- The role a member plays: the one agreed (RoleSync), also while WoW still
-- shows another (WoW blocks setting it in combat), else WoW's.
local function roleOf(unit, name)
    local assigned = UnitGroupRolesAssigned and LETTER[UnitGroupRolesAssigned(unit)]
    return ns.RoleSync.expected(name) or assigned or ns.Filler.roleOf(name)
end

-- The followed group's layout (core/groupsize.lua): five, or ten for a
-- dungeon of ten.
function GroupView.layout()
    return ns.GroupSize.forDungeon(context and context.dungeon)
end

local function groupUnits()
    local units = { "player" }
    for _, unit in ipairs(Party.units()) do
        units[#units + 1] = unit
    end
    return units
end

-- The player first, then the party (or the raid): { { name, role,
-- classToken, unit } }.
function GroupView.members()
    local members = {}
    for _, unit in ipairs(groupUnits()) do
        if unit == "player" or UnitExists(unit) then
            local name = Party.unitName(unit)
            if name then
                local _, classToken = UnitClass(unit)
                members[#members + 1] = { name = name, role = roleOf(unit, name), classToken = classToken, unit = unit }
            end
        end
    end
    return members
end

-- { members = { { name, role } }, slots = { { role, name } x5 (x10) },
-- open = "D" }
function GroupView.composition()
    local members = GroupView.members()
    local layout = GroupView.layout()
    -- Every member in the place of their own role (two tanks show as two
    -- tanks), then the open places: the roles the group's layout still
    -- lacks, as far as places are left. A member without a known role takes
    -- a place that is lacking.
    local lacking, counts = {}, { T = 0, H = 0, D = 0 }
    for _, member in ipairs(members) do
        if counts[member.role] then
            counts[member.role] = counts[member.role] + 1
        end
    end
    local open = ns.GroupSize.open(layout, counts, ns.Filler.flex())
    for _, role in ipairs({ "T", "H", "D" }) do
        for _ = 1, open[role] do
            lacking[#lacking + 1] = role
        end
    end
    local order = { T = 1, H = 2, D = 3 }
    local placed = {}
    for i, member in ipairs(members) do
        local role = member.role
        if not order[role] then
            role = table.remove(lacking, 1) or "D"
        end
        placed[#placed + 1] = { role = role, name = member.name, classToken = member.classToken, unit = member.unit,
            index = i }
    end
    local openText = ""
    for _, role in ipairs(lacking) do
        if #placed < layout.size then
            placed[#placed + 1] = { role = role, index = #members + #placed + 1 }
            openText = openText .. role
        end
    end
    while #placed < layout.size do
        placed[#placed + 1] = { role = "D", index = #members + #placed + 1 }
        openText = openText .. "D"
    end
    -- Tank, healer, DPS, whether a place is taken or open; within a role the
    -- members come first.
    table.sort(placed, function(x, y)
        if order[x.role] ~= order[y.role] then
            return order[x.role] < order[y.role]
        end
        return x.index < y.index
    end)
    local slots = {}
    for _, slot in ipairs(placed) do
        slots[#slots + 1] = { role = slot.role, name = slot.name, classToken = slot.classToken, unit = slot.unit }
    end
    return { members = members, slots = slots, open = openText }
end

local function describeOpen(open)
    local names = {}
    for letter in string.gmatch(open, ".") do
        names[#names + 1] = Widgets.roleName(letter)
    end
    return table.concat(names, ", ")
end

-- Status for the bar and window while in a tracked group, or nil.
function GroupView.status()
    if not context or not Party.inGroup() then
        return nil
    end
    local composition = GroupView.composition()
    local count = #composition.members
    local size = GroupView.layout().size
    local name = Dungeons.name(context.dungeon)
    local status = {
        slots = composition.slots, complete = count >= size, count = count, size = size, dungeon = context.dungeon,
        playstyles = context.playstyles or {}, openText = describeOpen(composition.open),
        inside = context.entered == true,
    }
    local run = status.inside and ns.Run.current()
    if run and run.dungeon == context.dungeon then
        status.run = ns.Run.describe(run)
    end
    -- For the status bar; the window's card spells it out. progress fills
    -- the bar: the bosses down inside, the players found outside.
    if status.complete then
        status.text = name .. "  ·  " .. (status.run or L["group complete"])
    else
        status.text = string.format(L["%s  ·  %d/%d  ·  open: %s"], name, count, size, status.openText)
        if status.run then
            status.text = status.text .. "  ·  " .. status.run
        end
    end
    if run and run.dungeon == context.dungeon and run.total and run.total > 0 then
        status.progress = math.min(run.kills, run.total) / run.total
    elseif not status.inside then
        status.progress = math.min(count, size) / size
    end
    return status
end

-- One line per slot for the window, for any party the player is in.
function GroupView.lines()
    if not Party.inGroup() then
        return nil
    end
    local lines = {}
    for _, slot in ipairs(GroupView.composition().slots) do
        lines[#lines + 1] = Widgets.ROLE_NAMES[slot.role] .. ": " .. (slot.name or "(open)")
    end
    return lines
end

-- again: the group was complete before (someone left and was replaced); the
-- party met already, so nothing is said in party chat.
local function announce(again)
    local dungeon = groupName()
    local goingOn = context.next == true
    local text = string.format(goingOn and L["Next: %s"] or L["Group complete! %s"], dungeon)
    if RaidNotice_AddMessage and RaidWarningFrame then
        pcall(RaidNotice_AddMessage, RaidWarningFrame, text, ChatTypeInfo and ChatTypeInfo.RAID_WARNING)
    end
    if PlaySound and not ns.db.noSound then
        pcall(PlaySound, SOUNDKIT and SOUNDKIT.READY_CHECK or 8960)
    end
    if goingOn then
        Log.info("Your group goes on to %s.", dungeon)
    else
        Log.info("Your group for %s is complete.", dungeon)
    end
    if not IsInInstance() and not ns.Entrances.setWaypoint(context.dungeon) then
        ns.Entrances.request(context.dungeon)
    end
    local lockdown = C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown()
    local announcement = ns.Messages.text(goingOn and "partyNext" or "partyComplete",
        { dungeon = Dungeons.englishName(context.dungeon) })
    if Party.state() ~= "leader" then
        Log.debug("no party chat for the complete group: not the leader")
    elseif again then
        Log.debug("no party chat for the complete group: a replacement joined a group that met already")
    elseif ns.db.noPartyAnnounce or not announcement then
        Log.debug("no party chat for the complete group: turned off in the settings")
    elseif lockdown then
        Log.debug("no party chat for the complete group: WoW blocks chat messages right now")
    else
        ns.Whispers.sayParty(announcement)
    end
    ns.Filler.stop(true)
    if ns.engine and ns.engine.myEntry then
        ns.engine:leave()
    end
    if ns.Listing.isOurs() then
        Log.info("Your Group Finder listing is removed on your next key press.")
    elseif GroupView.isListed() and Party.state() == "leader" then
        Log.info("You are still listed in WoW's Group Finder. Remove the listing in the Forever Groups window.")
    end
end

-- Watches for the moment the tracked group becomes complete.
function GroupView.check()
    if not context then
        return
    end
    if not IsInGroup() then
        -- WoW makes a party of the first invite and breaks it up again when
        -- it is declined: the group being built is not gone.
        if not ns.inWorld or ns.Filler.isActive() then
            return
        end
        if context.joined or GetServerTime() - context.startedAt > JOIN_TIMEOUT then
            setContext(nil)
        end
        return
    end
    local count = #GroupView.composition().members
    local size = GroupView.layout().size
    if count >= 2 then
        context.joined = true
    end
    local wasComplete = context.complete
    if count >= size then
        context.complete = true
    end
    if context.entered then
        return
    end
    if count >= size and not context.announced then
        context.announced = true
        announce(wasComplete)
    elseif count < size then
        context.announced = false
    end
end

-- Whether the group's completion was announced (and "Group complete!" said).
function GroupView.wasAnnounced()
    return context ~= nil and context.announced == true
end

function GroupView.isListed()
    local fn = C_LFGList and C_LFGList.HasActiveEntryInfo
    if type(fn) ~= "function" then
        return false
    end
    local ok, listed = pcall(fn)
    return ok and listed == true
end

-- Only from a click: removing a listing may be protected.
function GroupView.removeListing()
    local fn = C_LFGList and C_LFGList.RemoveListing
    if type(fn) == "function" then
        local ok, err = pcall(fn)
        Log.debug("remove Group Finder listing: %s", ok and "ok" or tostring(err))
    end
end

-- cameOut: the player left the dungeon alive; dying outside after that is
-- no wipe of the run.
local function onEnteringWorld()
    if context and IsInInstance() then
        context.entered, context.cameOut = true, nil
    elseif context and context.entered and not deadOrGhost() then
        context.cameOut = true
    end
end

function GroupView.init()
    ns.on("GROUP_ROSTER_UPDATE", GroupView.check)
    ns.on("PLAYER_ENTERING_WORLD", onEnteringWorld)
end

ns.GroupView = GroupView
