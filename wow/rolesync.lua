local _, ns = ...

local Party = ns.Party
local Log = ns.Log

-- Shows each player's Forever Groups role in WoW's party frames. A leader may
-- set anyone's role, everyone else only their own (UnitSetRole). The role is
-- set once, when the player joins, and is the role they were taken for: WoW
-- sets a role from the spec by itself (a Feral druid becomes the tank a few
-- seconds after joining as healer, a Protection warrior invited as DPS the
-- tank), so another role is set back: the player's own unless they ticked
-- that one too; a party member's always (Deadly Boss Mods sets it from the
-- spec again after each of their /reloads). Only the leader changing a
-- member's role in WoW's party frames makes it their new role (onRoleSet, or
-- WoW's report of it, leaderChanged).
-- Each change is answered at once; only LOOP_MAX set-backs of one player
-- within LOOP_WINDOW seconds (something keeps changing it) pause it, so that
-- is not answered in a loop. The roles are kept per character, so they still
-- hold after a /reload.
local RoleSync = {}

local WOW_ROLES = { T = "TANK", H = "HEALER", D = "DAMAGER" }
local LETTERS = { TANK = "T", HEALER = "H", DAMAGER = "D" }
local MAX_ATTEMPTS = 3
local LOOP_WINDOW, LOOP_MAX = 10, 6
-- Seconds between two tries: the server takes a moment to apply a role, and
-- roster updates come in bursts.
local RETRY_AFTER = 2
-- UnitSetRole is restricted: from addon code WoW blocks it while the player
-- is in combat (ADDON_ACTION_BLOCKED inside the call, the role unchanged;
-- measured 2026-12-03 with /fgp setrole) and, as LFG Forever found, under
-- these restrictions too. A set by hand in WoW's party frames still works.
-- So roles wait until none of that is on, and are set when WoW says so.
local RESTRICTIONS = { "Encounter", "ChallengeMode", "PvPMatch" }
-- After tries that did not take, a role WoW gives that the group has no room
-- for is not taken over, and a try WoW blocked is not counted: the tries
-- start again after HOLD_RETRY seconds.
local HOLD_RETRY = 15

local expected = {}
local attempts = {}
local attemptedAt = {}
local settled = {}
-- Per player until when no new tries start, after a role that did not fit
-- or a blocked try.
local holdUntil = {}
-- Whether the wait for the end of a fight was logged, and whether WoW
-- blocked the set in progress.
local waitLogged = false
local blocked = false
-- Per player the times of their set-backs within LOOP_WINDOW, and whether a
-- pause for a loop was logged.
local resets = {}
local paused = {}
local listeners = {}
local onRoleChanged
-- While Forever Groups itself sets a role (onRoleSet leaves that alone).
local setting = false
-- The player's role is held for their single tick, not agreed (claimTicked).
local tickHeld = false
-- Per member the roles Forever Groups set and when ({ [role] = time }): a
-- report of the leader's change that is none of these is the leader's own,
-- also when it came through no UnitSetRole we see. A set that did not take
-- is never reported, so a set counts for OWN_REPORT_WINDOW seconds only.
local ownSets = {}
local OWN_REPORT_WINDOW = 5
-- Per member the role WoW reported taking from Forever Groups' own set
-- (ROLE_CHANGED_INFORM). On Forever a member set to DAMAGER keeps showing
-- their spec's role (UnitGroupRolesAssigned: a Protection paladin TANK, a
-- Feral druid TANK) while WoW's report says DAMAGER (measured 2026-12-05);
-- the report counts.
local confirmed = {}
local shownLogged = {}

-- The player's name, also before the channel told it (right after a
-- /reload, when WoW may already have changed the role).
local function me()
    return ns.selfName or Party.unitName("player")
end

local function save()
    ns.charDb.roleSync = next(expected) and RoleSync.all() or nil
    ns.charDb.roleSyncTick = tickHeld or nil
    ns.charDb.roleSyncOffered = nil
end

-- Whether another role is the player's own choice: never a party member's
-- (only the leader changes it, onRoleSet); the player's own among the roles
-- they queued for.
local function ownChoice(name, role)
    if name ~= me() then
        return false
    end
    local entry = ns.engine and ns.engine.myEntry
    local roles = (entry and entry.members[1].roles) or ns.charDb.lastRoles
    return roles == nil or string.find(roles, role, 1, true) ~= nil
end

-- Seconds to wait before setting a player's role back again: nil while
-- fewer than LOOP_MAX set-backs fell within LOOP_WINDOW.
local function loopWait(name, now)
    local kept = {}
    for _, at in ipairs(resets[name] or {}) do
        if now - at < LOOP_WINDOW then
            kept[#kept + 1] = at
        end
    end
    resets[name] = kept
    if #kept < LOOP_MAX then
        return nil
    end
    return LOOP_WINDOW - (now - kept[1])
end

-- For the log: what may keep WoW from taking a role, as nothing tells when
-- it doesn't (UnitSetRole returns nothing and no event follows).
local function yesNo(fn, ...)
    if type(fn) ~= "function" then
        return "n/a"
    end
    local ok, value = pcall(fn, ...)
    if not ok or value == nil or ns.isSecret(value) then
        return "?"
    end
    return value and "yes" or "no"
end

local function unitState(unit)
    local current = UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit)
    local allowed = "n/a"
    if type(UnitGetAvailableRoles) == "function" then
        local ok, tank, heal, dps = pcall(UnitGetAvailableRoles, unit)
        if ok and not (ns.isSecret(tank) or ns.isSecret(heal) or ns.isSecret(dps)) then
            allowed = (tank and "T" or "") .. (heal and "H" or "") .. (dps and "D" or "")
        else
            allowed = "?"
        end
    end
    return string.format("WoW has %s; in combat %s, online %s, visible %s, in range %s, dead %s, roles WoW "
        .. "allows %s; you in combat %s", tostring(current), yesNo(UnitAffectingCombat, unit),
        yesNo(UnitIsConnected, unit), yesNo(UnitIsVisible, unit), yesNo(UnitInRange, unit),
        yesNo(UnitIsDeadOrGhost, unit), allowed, yesNo(UnitAffectingCombat, "player"))
end

-- WoW's messages in the second after a role was set, which may say why it
-- did not take.
local WATCH = 1
local watchUntil, watchName = 0, nil

local function onMessage(first, second)
    if GetTime() > watchUntil then
        return
    end
    local text = type(first) == "string" and first or second
    if type(text) == "string" and not ns.isSecret(text) then
        Log.debug("after setting %s's role, WoW said: %s", tostring(watchName), text)
    end
end

local function canSet(unit)
    return unit == "player" or UnitIsGroupLeader("player")
end

-- Deadly Boss Mods plans its role check (below) as it loads, before Forever
-- Groups does: once the player's role is held, that planned check is called
-- off through DBM's own DBM:Unschedule.
local function cancelBossModsCheck()
    local dbm = _G.DBM
    local original = type(dbm) == "table" and dbm.foreverGroupsRoleCheck
    if original and type(dbm.Unschedule) == "function" then
        pcall(dbm.Unschedule, dbm, original)
    end
end

function RoleSync.expect(name, role)
    local self = me()
    if name and WOW_ROLES[role] and (self == nil or name == self) then
        cancelBossModsCheck()
    end
    if name and WOW_ROLES[role] then
        if name == self then
            tickHeld = false
        end
        expected[name] = role
        attempts[name] = 0
        attemptedAt[name] = nil
        settled[name] = false
        resets[name] = nil
        holdUntil[name] = nil
        save()
    end
end

function RoleSync.expected(name)
    return expected[name]
end

-- Everyone Forever Groups expects in the current group, joined or on the way.
function RoleSync.all()
    local copy = {}
    for name, role in pairs(expected) do
        copy[name] = role
    end
    return copy
end

function RoleSync.forget(name)
    expected[name], attempts[name], settled[name], attemptedAt[name], resets[name] = nil, nil, nil, nil, nil
    paused[name], ownSets[name], holdUntil[name], confirmed[name], shownLogged[name] = nil, nil, nil, nil, nil
    save()
end

-- The group's roles are over: a run ended, or a new group is searched for.
function RoleSync.forgetAll()
    for name in pairs(RoleSync.all()) do
        RoleSync.forget(name)
    end
end

function RoleSync.onChange(listener)
    listeners[#listeners + 1] = listener
end

-- When the next look is planned; a sooner one is planned on top of it.
local retryAt

local function retryLater(seconds)
    local at = GetTime() + math.max(0.1, seconds)
    if retryAt and retryAt <= at then
        return
    end
    retryAt = at
    C_Timer.After(at - GetTime(), function()
        if retryAt == at then
            retryAt = nil
        end
        RoleSync.apply()
    end)
end

local function changed(name, role)
    expected[name] = role
    save()
    Log.debug("%s now plays %s", name, WOW_ROLES[role])
    for _, listener in ipairs(listeners) do
        listener(name, role)
    end
end

-- In a group Forever Groups follows, the player's own role is held at one
-- they ticked, also when nothing was agreed for it (a group formed before
-- an update, or by a leader without the addon): the current one if they
-- ticked it, else the first ticked one.
local function claimOwn()
    local name = me()
    if not name or expected[name] or not ns.GroupView.isTracking() then
        return
    end
    local roles = ns.charDb.lastRoles
    if type(roles) ~= "string" or roles == "" then
        return
    end
    local current = UnitGroupRolesAssigned and LETTERS[UnitGroupRolesAssigned("player")]
    RoleSync.expect(name, (current and string.find(roles, current, 1, true)) and current or roles:sub(1, 1))
end

-- In any other party (a friend's, before or without a queue) a single
-- ticked role is the player's role in WoW too; with several ticked their
-- role is left alone. tickHeld: the hold is the tick's, not an agreed one.

local function claimTicked()
    local name = me()
    if not name or ns.GroupView.isTracking() or (ns.Demo and ns.Demo.isOn()) then
        return
    end
    if IsInRaid() then
        if tickHeld then
            tickHeld = false
            RoleSync.forget(name)
        end
        return
    end
    local roles = ns.charDb.lastRoles
    local single = type(roles) == "string" and #roles == 1 and WOW_ROLES[roles] and roles or nil
    if single and (tickHeld or not expected[name]) then
        if expected[name] ~= single then
            RoleSync.expect(name, single)
        end
        if not tickHeld then
            tickHeld = true
            save()
        end
    elseif not single and tickHeld then
        tickHeld = false
        RoleSync.forget(name)
    end
end

-- Whether WoW would block a role set now.
local function mustWait()
    if type(InCombatLockdown) == "function" and InCombatLockdown() then
        return true
    end
    local active = C_RestrictedActions and C_RestrictedActions.IsAddOnRestrictionActive
    local kinds = Enum and Enum.AddOnRestrictionType
    if type(active) ~= "function" or type(kinds) ~= "table" then
        return false
    end
    for _, kind in ipairs(RESTRICTIONS) do
        if kinds[kind] ~= nil then
            local ok, on = pcall(active, kinds[kind])
            if ok and on == true then
                return true
            end
        end
    end
    return false
end

-- The role a member has in WoW: the one WoW reported as set when it still
-- shows another.
local function currentRole(name, unit, role)
    local current = UnitGroupRolesAssigned and LETTERS[UnitGroupRolesAssigned(unit)]
    if role and current ~= role and confirmed[name] == role then
        if not shownLogged[name] then
            shownLogged[name] = true
            Log.debug("WoW took %s for %s but shows %s (the spec's role); keeping %s", WOW_ROLES[role], name,
                tostring(current and WOW_ROLES[current]), WOW_ROLES[role])
        end
        return role
    end
    return current
end

-- One try to set a member's role. WoW tells nothing when it does not take,
-- so it is looked at again; a try WoW blocked (a restriction mustWait does
-- not know) is not counted and waits HOLD_RETRY seconds.
local function trySet(name, unit, role, now)
    setting, blocked = true, false
    local ok, err = pcall(UnitSetRole, unit, WOW_ROLES[role])
    setting = false
    if blocked then
        Log.debug("WoW blocked setting %s's role to %s; trying again in %d s (%s)", name, WOW_ROLES[role],
            HOLD_RETRY, unitState(unit))
        holdUntil[name] = now + HOLD_RETRY
        retryLater(HOLD_RETRY)
        return
    end
    attempts[name] = attempts[name] + 1
    attemptedAt[name] = now
    if ok and unit ~= "player" then
        ownSets[name] = ownSets[name] or {}
        ownSets[name][role] = now
    end
    Log.debug("set role of %s to %s (try %d): %s (%s)", name, WOW_ROLES[role], attempts[name],
        ok and "ok" or tostring(err), unitState(unit))
    watchUntil, watchName = GetTime() + WATCH, name
    if currentRole(name, unit, role) == role then
        -- Taken at once: the next change is answered at once too.
        settled[name], attemptedAt[name] = true, nil
    else
        retryLater(RETRY_AFTER)
    end
end

-- Whether the group has room for this member in this role, the others in
-- the roles they hold (or WoW gives them). Only for a dungeon group followed;
-- any other group has room.
local function hasRoom(name, role, units)
    if not (ns.GroupView.isTracking() and ns.GroupSize) then
        return true
    end
    local counts = { T = 0, H = 0, D = 0 }
    for _, unit in ipairs(units) do
        local other = Party.unitName(unit)
        local letter = other == name and role or expected[other] or currentRole(other, unit)
        if letter then
            counts[letter] = counts[letter] + 1
        end
    end
    return ns.GroupSize.fits(ns.GroupView.layout(), counts)
end

function RoleSync.apply()
    if not IsInGroup() then
        return
    end
    claimTicked()
    claimOwn()
    local units = { "player" }
    for _, unit in ipairs(Party.units()) do
        units[#units + 1] = unit
    end
    local now = GetTime()
    for _, unit in ipairs(units) do
        local name = Party.unitName(unit)
        local role = name and expected[name]
        local current = currentRole(name, unit, role)
        local waiting = (attemptedAt[name] ~= nil and now - attemptedAt[name] < RETRY_AFTER)
            or (holdUntil[name] ~= nil and now < holdUntil[name])
        if role and current == role then
            settled[name], holdUntil[name] = true, nil
        elseif role and current and settled[name] and (ownChoice(name, current) or not canSet(unit)) then
            -- Theirs, or not ours to set back (only a leader sets others' roles).
            changed(name, current)
        elseif role and current and settled[name] then
            local wait = loopWait(name, now)
            if not wait then
                Log.debug("WoW made %s %s; setting %s back", name, WOW_ROLES[current], WOW_ROLES[role])
                table.insert(resets[name], now)
                paused[name] = nil
                settled[name], attempts[name], attemptedAt[name] = false, 0, nil
                RoleSync.apply()
                return
            end
            if not paused[name] then
                paused[name] = true
                Log.debug("%s's role keeps changing; pausing %d s", name, math.ceil(wait))
            end
            retryLater(wait)
        elseif not role or waiting then -- luacheck: ignore 542
            -- Nothing to set, or the last try may still be on its way.
        elseif type(UnitSetRole) == "function" and canSet(unit) and attempts[name] < MAX_ATTEMPTS
            and mustWait() then
            if not waitLogged then
                waitLogged = true
                Log.debug("roles wait until you are out of combat (WoW blocks them for addons until then): %s %s",
                    name, WOW_ROLES[role])
            end
        elseif type(UnitSetRole) == "function" and canSet(unit) and attempts[name] < MAX_ATTEMPTS then
            trySet(name, unit, role, now)
        elseif current and attempts[name] >= MAX_ATTEMPTS and (name ~= me() or (ownChoice(name, current)
            and not hasRoom(name, current, units))) then
            -- A member's role WoW shows is their spec's, not the one they
            -- play (a Retribution paladin who tanks shows DPS), so it is
            -- never taken over: once a DPS left, that made the group's tank
            -- a DPS and looked for another tank. Neither is the player's own
            -- choice the group has no room for. Try again a little later.
            Log.debug("WoW never took %s for %s in %d tries (%s); keeping %s, %s, trying again in %d s",
                WOW_ROLES[role], name, MAX_ATTEMPTS, unitState(unit), WOW_ROLES[role], name ~= me()
                and "the role they were taken for" or ("the group has no room for " .. WOW_ROLES[current]),
                HOLD_RETRY)
            attempts[name], attemptedAt[name] = 0, nil
            holdUntil[name] = now + HOLD_RETRY
            retryLater(HOLD_RETRY)
        elseif current and attempts[name] >= MAX_ATTEMPTS and ownChoice(name, current) then
            -- The player's own role could not be set: they play the one
            -- they have, as they ticked it.
            Log.debug("WoW never took %s for %s in %d tries (%s)", WOW_ROLES[role], name, MAX_ATTEMPTS,
                unitState(unit))
            settled[name] = true
            changed(name, current)
        end
    end
end

-- Another addon that sets the player's role anyway is answered at once,
-- before WoW even reports the change, so the wrong role barely shows. A
-- member's role the leader sets (in WoW's party frames, not Forever Groups
-- itself) is their new role.
local answering = false

local function onRoleSet(unit, role)
    if answering or setting then
        return
    end
    if unit ~= "player" then
        local name = Party.unitName(unit)
        local letter = LETTERS[role]
        if name and letter and expected[name] and expected[name] ~= letter and UnitIsGroupLeader("player") then
            changed(name, letter)
            settled[name], attempts[name], attemptedAt[name] = false, 0, nil
            Log.debug("you made %s %s", name, role)
        end
        return
    end
    local name = me()
    local wanted = name and expected[name]
    local letter = LETTERS[role]
    if not wanted or not letter or letter == wanted or ownChoice(name, letter) or mustWait() then
        return
    end
    answering = true
    local ok = pcall(UnitSetRole, "player", WOW_ROLES[wanted])
    answering = false
    Log.debug("something set %s to %s; set %s right back: %s", name, role, WOW_ROLES[wanted], ok and "ok" or "failed")
end

-- Deadly Boss Mods sets the role from the spec two seconds after a group
-- forms and after every /reload (DBM:RoleCheck; in Forever's client that is
-- all it does). While Forever Groups holds the player's role, that check is
-- skipped, so the spec's role never shows; otherwise DBM works as always.
local function quietBossMods()
    local dbm = _G.DBM
    if type(dbm) ~= "table" or type(dbm.RoleCheck) ~= "function" or dbm.foreverGroupsRoleCheck then
        return
    end
    local original = dbm.RoleCheck
    dbm.foreverGroupsRoleCheck = original
    dbm.RoleCheck = function(self, ...)
        local name = me()
        if name and expected[name] then
            Log.debug("Deadly Boss Mods' role check skipped: Forever Groups holds your role")
            return
        end
        return original(self, ...)
    end
end

-- Whether a name as WoW's role event gives it (maybe the first part only)
-- is this full name.
local function sameName(full, given)
    return type(full) == "string" and type(given) == "string"
        and (full == given or string.match(full, "^(%S+)") == given)
end

-- Whether a name (as WoW's role event gives it) is the party's leader.
local function isLeaderName(name)
    for _, unit in ipairs(Party.units()) do
        if UnitIsGroupLeader(unit) and sameName(Party.unitName(unit), name) then
            return true
        end
    end
    return false
end

-- The full name of the party member a role event names, or nil.
local function memberNamed(name)
    for _, unit in ipairs(Party.units()) do
        local full = Party.unitName(unit)
        if sameName(full, name) then
            return full
        end
    end
    return nil
end

-- The player, leading, changed a member's role (WoW's party frames): that is
-- the member's new role. WoW reports Forever Groups' own set-backs the same
-- way, so a report of a role it set itself (ownSets) is not one.
local function leaderChanged(who, changedBy, letter)
    local member = memberNamed(who)
    if not member or not letter or not expected[member] or not sameName(me(), changedBy)
        or not UnitIsGroupLeader("player") then
        return
    end
    local mine = ownSets[member]
    if mine and mine[letter] and GetTime() - mine[letter] <= OWN_REPORT_WINDOW then
        mine[letter] = nil
    elseif expected[member] ~= letter then
        changed(member, letter)
        settled[member], attempts[member], attemptedAt[member] = false, 0, nil
        Log.debug("you made %s %s", member, WOW_ROLES[letter])
    end
end

-- The party's leader setting the player's role (WoW's party frames) makes it
-- the player's own: the leader's client holds it from then on, so this one
-- must not set it back (ROLE_CHANGED_INFORM: changed, changed by, old, new).
function onRoleChanged(who, changedBy, oldRole, newRole)
    local name = me()
    local letter = LETTERS[newRole]
    if who ~= nil then
        Log.debug("WoW: %s made %s %s (was %s)", tostring(changedBy), tostring(who), tostring(newRole),
            tostring(oldRole))
    end
    local named = memberNamed(who)
    if named then
        local mine = ownSets[named]
        local ours = letter and mine and mine[letter] and GetTime() - mine[letter] <= OWN_REPORT_WINDOW
        confirmed[named] = (ours or (letter and confirmed[named] == letter)) and letter or nil
        if not confirmed[named] then
            shownLogged[named] = nil
        end
    end
    leaderChanged(who, changedBy, letter)
    if name and letter and expected[name] and expected[name] ~= letter and changedBy ~= who
        and sameName(name, who) and isLeaderName(changedBy) then
        tickHeld = false
        changed(name, letter)
        -- WoW's role data may still show the old role: set the new one
        -- rather than take the old one over.
        settled[name], attempts[name], attemptedAt[name] = false, 0, nil
        Log.debug("your leader made you %s", newRole)
    end
    RoleSync.apply()
end

-- After a /reload the roles agreed before still count, from the moment the
-- addon loads (the roster comes later; not being in a group then clears
-- them).
local function restore()
    local saved, tick = ns.charDb.roleSync, ns.charDb.roleSyncTick == true
    if next(expected) or type(saved) ~= "table" then
        return
    end
    for name, role in pairs(saved) do
        RoleSync.expect(name, role)
    end
    tickHeld = tick and expected[me()] ~= nil
    save()
end

-- WoW may allow role sets again: the waiting ones go out now.
local function canSetAgain()
    if mustWait() then
        return
    end
    waitLogged = false
    holdUntil = {}
    RoleSync.apply()
end

local function onActionBlocked(addon)
    if setting and addon == ns.addonName then
        blocked = true
    end
end

-- The roles ticked in the window changed.
function RoleSync.ticked()
    RoleSync.apply()
end

local function onRosterUpdate()
    if not IsInGroup() then
        if not ns.inWorld then
            return
        end
        expected, attempts, settled, attemptedAt, resets, paused, ownSets = {}, {}, {}, {}, {}, {}, {}
        holdUntil, confirmed, shownLogged = {}, {}, {}
        tickHeld = false
        ns.charDb.roleSync, ns.charDb.roleSyncOffered, ns.charDb.roleSyncTick = nil, nil, nil
        return
    end
    restore()
    RoleSync.apply()
end

function RoleSync.init()
    if type(hooksecurefunc) == "function" and type(UnitSetRole) == "function" then
        hooksecurefunc("UnitSetRole", onRoleSet)
    end
    quietBossMods()
    restore()
    ns.on("ADDON_LOADED", quietBossMods)
    ns.on("PLAYER_LOGIN", quietBossMods)
    ns.on("PLAYER_ENTERING_WORLD", onRosterUpdate)
    ns.on("GROUP_ROSTER_UPDATE", onRosterUpdate)
    ns.on("PLAYER_ROLES_ASSIGNED", RoleSync.apply)
    ns.on("ROLE_CHANGED_INFORM", onRoleChanged)
    ns.on("UI_ERROR_MESSAGE", onMessage)
    ns.on("CHAT_MSG_SYSTEM", onMessage)
    ns.on("PLAYER_REGEN_ENABLED", canSetAgain)
    ns.on("ADDON_RESTRICTION_STATE_CHANGED", canSetAgain)
    ns.on("ADDON_ACTION_BLOCKED", onActionBlocked)
    ns.on("ADDON_ACTION_FORBIDDEN", onActionBlocked)
end

ns.RoleSync = RoleSync
