local _, ns = ...

local L = ns.L

local Dungeons = ns.Dungeons
local Widgets = ns.Widgets
local Log = ns.Log

-- Follows a dungeon run: which bosses are down, and how many bosses the
-- dungeon has (learned from earlier runs: the most ever killed in one run).
-- When a player leaves the full group before every boss is down, the leader
-- is asked whether to queue the group for a replacement (or it happens by
-- itself, setting autoReplace).
local Run = {}

local POPUP = "DUNGEONQUEUE_REPLACEMENT"
local SAME_RUN = 2 * 3600

local run
local journalChecked = {}
local lastNames = {}
local lastSize = 0
local DEPARTED_KEEP = 3 * 3600
local AVOID_MOST = 4
-- The run kept at entering until the party is known (right after a login
-- WoW may not know it yet): then it goes on, or another group starts over.
local pending
local PENDING_WAIT = 10

local function setRun(value)
    run = value
    ns.charDb.run = value
end

local function killCount()
    local count = 0
    for _ in pairs(run and run.kills or {}) do
        count = count + 1
    end
    return count
end

local function bossCounts()
    ns.db.bossCounts = ns.db.bossCounts or {}
    return ns.db.bossCounts
end

-- Remembers how many bosses this run killed, once it is over. Not for a
-- run whose wing was a guess (an area with several dungeons).
local function commitRun()
    if not run or run.ambiguous then
        return
    end
    local count = killCount()
    if count > (bossCounts()[run.dungeon] or 0) then
        bossCounts()[run.dungeon] = count
    end
end

local function endRun(reason)
    if run and reason then
        Log.debug("run ended: %s", reason)
    end
    commitRun()
    setRun(nil)
end

local function journalCounts()
    ns.db.journalBossCounts = ns.db.journalBossCounts or {}
    return ns.db.journalBossCounts
end

local function encounterCount(journal)
    if type(journal) ~= "number" or journal == 0 or type(EJ_GetEncounterInfoByIndex) ~= "function" then
        return nil
    end
    local count = 0
    while count < 40 do
        local ok, name = pcall(EJ_GetEncounterInfoByIndex, count + 1, journal)
        if not ok or not name then
            break
        end
        count = count + 1
    end
    return count > 0 and count or nil
end

local function insideOf(dungeon)
    if not IsInInstance() then
        return false
    end
    for _, id in ipairs(Dungeons.forArea((GetInstanceInfo()))) do
        if id == dungeon then
            return true
        end
    end
    return false
end

-- Stratholme's two wings share one instance name, so a run there starts as
-- a guess (ambiguous); the followed group's dungeon or a boss only one wing
-- has settles it.
local function settleWing(dungeon, why)
    if not run or not run.ambiguous or not dungeon or not insideOf(dungeon) then
        return
    end
    if dungeon ~= run.dungeon then
        Log.debug("run is %s, not %s (%s)", Dungeons.name(dungeon), Dungeons.name(run.dungeon), why)
    end
    run.dungeon, run.ambiguous = dungeon, nil
    ns.charDb.run = run
end

local function wingOfKill(encounterId, name)
    local single, found = { [tostring(encounterId)] = name }, nil
    for _, id in ipairs(Dungeons.forArea((GetInstanceInfo()))) do
        for _, boss in ipairs(ns.DungeonBosses.list(id)) do
            if ns.DungeonBosses.isKilled(boss, single) then
                if found and found ~= id then
                    return nil
                end
                found = id
            end
        end
    end
    return found
end

-- The Adventure Guide's bosses of the dungeon, found by the map the player
-- stands on inside it, once per visit; remembered for later.
local function journalTotal(dungeon)
    local fromEntrance = encounterCount(ns.Entrances.journalInstance(dungeon))
    if fromEntrance then
        return fromEntrance
    end
    if journalChecked[dungeon] or not insideOf(dungeon) then
        return journalCounts()[dungeon]
    end
    journalChecked[dungeon] = true
    local count
    if type(EJ_GetInstanceForMap) == "function" and C_Map and C_Map.GetBestMapForUnit then
        local okMap, map = pcall(C_Map.GetBestMapForUnit, "player")
        local okJournal, journal = pcall(EJ_GetInstanceForMap, okMap and map or 0)
        count = okJournal and encounterCount(journal) or nil
    end
    if count and journalCounts()[dungeon] ~= count then
        journalCounts()[dungeon] = count
        Log.debug("%s has %d bosses in the Adventure Guide", Dungeons.name(dungeon), count)
    end
    return count or journalCounts()[dungeon]
end

-- How many bosses the dungeon has: WoW's Adventure Guide when it lists the
-- dungeon, else the built-in count (core/dungeons.lua); the most ever killed
-- in one run here when that is higher.
function Run.bossTotal(dungeon)
    local listed = journalTotal(dungeon)
    if not listed then
        listed = Dungeons.get(dungeon) and Dungeons.get(dungeon).bosses
    end
    local learnedCount = bossCounts()[dungeon]
    if listed and learnedCount then
        return math.max(listed, learnedCount)
    end
    return listed or learnedCount
end

-- { dungeon, kills, total } for the run in progress, or nil. No total for a
-- run whose wing was a guess.
function Run.current()
    if not run then
        return nil
    end
    return { dungeon = run.dungeon, kills = killCount(), startedAt = run.startedAt,
        total = not run.ambiguous and Run.bossTotal(run.dungeon) or nil }
end

-- Whether the player is inside the dungeon of the run.
function Run.isInside()
    return run ~= nil and insideOf(run.dungeon)
end

-- "3/8 bosses", or "3 bosses down" while the total is not known.
function Run.describe(info)
    if info.total then
        return string.format(L["%d/%d bosses"], math.min(info.kills, info.total), info.total)
    end
    return ns.Locale.count(info.kills, "%d boss down", "%d bosses down")
end

local function finished(info)
    return info.total ~= nil and info.total > 0 and info.kills >= info.total
end

-- Whether the player and every party member are inside the run's dungeon
-- (GroupPlaces: in sight or on the dungeon's map); one whose place is not
-- known counts as not inside.
local function everyoneInside()
    if not Run.isInside() then
        return false
    end
    for _, member in ipairs(ns.Party.members() or {}) do
        if ns.GroupPlaces.of(member.name, member.unit, run.dungeon) ~= "in" then
            return false
        end
    end
    return true
end

-- For the invite whisper of a replacement, in English: "1/6 bosses down,
-- group is inside" ("2 bosses down" without a known total; the group part
-- while everyone is inside). nil without a boss down in a run of that
-- dungeon that goes on.
function Run.replacementProgress(dungeon)
    if not run or run.ended or run.dungeon ~= dungeon or not IsInGroup() then
        return nil
    end
    local info = Run.current()
    if info.kills < 1 or finished(info) then
        return nil
    end
    local text = info.total and string.format("%d/%d bosses down", math.min(info.kills, info.total), info.total)
        or (info.kills == 1 and "1 boss down" or string.format("%d bosses down", info.kills))
    if everyoneInside() then
        text = text .. ", group is inside"
    end
    return text
end

-- Who left the group, { [name] = server time } in charDb.departed: Forever
-- Groups invites none of them again (Group Finder, applicants, whispers, the
-- queue's matchmaking through the entry's avoid list) until a new search or
-- a new group; Invite back still can, and one back in the group is off it.
function Run.departed()
    local list, now = {}, GetServerTime()
    for name, at in pairs(ns.charDb and ns.charDb.departed or {}) do
        if now - at < DEPARTED_KEEP then
            list[#list + 1] = { name = name, at = at }
        end
    end
    table.sort(list, function(a, b)
        return a.at > b.at or (a.at == b.at and a.name < b.name)
    end)
    local names = {}
    for i, entry in ipairs(list) do
        names[i] = entry.name
    end
    return names
end

function Run.hasLeft(name)
    local at = ns.charDb and ns.charDb.departed and ns.charDb.departed[name]
    return at ~= nil and GetServerTime() - at < DEPARTED_KEEP
end

-- The queue entry's avoid list: the newest who left, or nil.
function Run.avoidText()
    local names = {}
    for i, name in ipairs(Run.departed()) do
        if i <= AVOID_MOST then
            names[#names + 1] = name
        end
    end
    return #names > 0 and table.concat(names, ",") or nil
end

local function departedChanged()
    if not ns.engine then
        return
    end
    if not ns.engine:setAvoid(Run.avoidText()) then
        Log.debug("the players who left do not fit in the queue message; the queue may group them again")
        ns.engine:setAvoid(nil)
    end
end

function Run.forgetDeparted()
    if ns.charDb and ns.charDb.departed then
        ns.charDb.departed = nil
        departedChanged()
    end
end

local function noteDeparted(previous, names, size)
    if not ns.inWorld or size < 2 then
        return
    end
    local changed = false
    for name in pairs(previous) do
        if not names[name] and name ~= ns.selfName then
            ns.charDb.departed = ns.charDb.departed or {}
            ns.charDb.departed[name] = GetServerTime()
            ns.Filler.keepOut(name)
            Log.debug("%s left the group; not invited again until a new search", name)
            changed = true
        end
    end
    for name in pairs(names) do
        if ns.charDb.departed and ns.charDb.departed[name] then
            ns.charDb.departed[name] = nil
            changed = true
        end
    end
    if changed then
        departedChanged()
    end
end

local function partyNames()
    local members = ns.Party.members()
    if not members then
        return nil
    end
    local names = {}
    for _, member in ipairs(members) do
        names[member.name] = true
    end
    return names
end

-- The same group: at least one of the run's party members is still here
-- (or the player was and is alone). nil while that can't be told: some
-- name not loaded yet, or no party where the run had one.
local function sameGroup(members)
    local now = partyNames()
    if not now then
        return nil
    end
    local any = false
    for name in pairs(members or {}) do
        any = true
        if now[name] then
            return true
        end
    end
    if any and next(now) == nil then
        return nil
    end
    return not any and next(now) == nil
end

local function startRun(dungeon, instanceId, ambiguous)
    pending = nil
    endRun(run and "a new run of the dungeon" or nil)
    setRun({ dungeon = dungeon, instance = instanceId, kills = {}, startedAt = GetServerTime(),
        lastAt = GetServerTime(), members = partyNames() or {}, ambiguous = ambiguous or nil })
    Log.debug("run started: %s", Dungeons.name(dungeon))
end

-- Entering another instance, or coming out without a group, ends the run;
-- coming out with the group keeps it (they may go back in).
-- The party, known some seconds after logging in, decides a run kept
-- undecided: the same group goes on with it, another one or none (a player
-- alone now) starts a new run; names still loading wait longer.
local function settleAlone()
    if not (pending and run) then
        return
    end
    if not partyNames() then
        C_Timer.After(PENDING_WAIT, settleAlone)
    elseif sameGroup(run.members) then
        pending = nil
        run.lastAt = GetServerTime()
    else
        startRun(pending.dungeon, pending.instance, pending.ambiguous)
    end
end

local function onEnteringWorld()
    journalChecked = {}
    local inInstance, kind = IsInInstance()
    if not inInstance then
        pending = nil
        if run and not IsInGroup() then
            endRun("out of the dungeon without a group")
        end
        return
    end
    local name, _, _, _, _, _, _, instanceId = GetInstanceInfo()
    -- A dungeon of ten may count as a raid instance (not measured on
    -- Forever yet): there only the dungeons of ten.
    local ids = {}
    if kind == "party" or kind == "raid" then
        for _, id in ipairs(Dungeons.forArea(name)) do
            if kind == "party" or ns.GroupSize.forDungeon(id) == ns.GroupSize.RAID then
                ids[#ids + 1] = id
            end
        end
    end
    if #ids == 0 then
        if run then
            endRun("in another instance")
        end
        return
    end
    local dungeon, known = ids[1], #ids == 1
    local tracked = ns.GroupView.trackedDungeon()
    if run and run.instance == instanceId then
        settleWing(tracked, "the followed group's dungeon")
    end
    for _, id in ipairs(ids) do
        if run and id == run.dungeon then
            dungeon, known = id, known or not run.ambiguous
        end
    end
    for _, id in ipairs(ids) do
        if id == tracked then
            dungeon, known = id, true
        end
    end
    pending = nil
    if run and run.dungeon == dungeon and run.instance == instanceId
        and GetServerTime() - (run.lastAt or run.startedAt) < SAME_RUN then
        local same = sameGroup(run.members)
        if same then
            run.lastAt = GetServerTime()
            return
        elseif same == nil then
            pending = { dungeon = dungeon, instance = instanceId, ambiguous = not known }
            Log.debug("run kept until the party is known")
            C_Timer.After(PENDING_WAIT, settleAlone)
            return
        end
    end
    startRun(dungeon, instanceId, not known)
end

local function settlePending()
    if not pending or not run then
        pending = nil
        return
    end
    local same = sameGroup(run.members)
    if same then
        pending = nil
        run.lastAt = GetServerTime()
    elseif same == false then
        startRun(pending.dungeon, pending.instance, pending.ambiguous)
    end
end

local function isSecret(value)
    if canaccessvalue ~= nil then
        return not canaccessvalue(value)
    end
    return issecretvalue ~= nil and issecretvalue(value) == true
end

-- Inside an instance WoW may hand the boss name as a secret value: it is
-- only kept when it can be read.
-- Only kills inside the run's dungeon count; a boss killed again means the
-- group started over (a new run of the same dungeon).
local function onEncounterEnd(encounterId, encounterName, _, _, success)
    if not run or isSecret(encounterId) or isSecret(success) or type(encounterId) ~= "number" or success ~= 1
        or not insideOf(run.dungeon) then
        return
    end
    if run.kills[tostring(encounterId)] then
        startRun(run.dungeon, run.instance, run.ambiguous)
    end
    local name = not isSecret(encounterName) and type(encounterName) == "string" and encounterName or true
    if run.ambiguous then
        settleWing(wingOfKill(encounterId, name), "a boss of that wing down")
    end
    if Dungeons.isRareBoss(run.dungeon, name) then
        run.rares = run.rares or {}
        run.rares[tostring(encounterId)] = name
        ns.charDb.run = run
        Log.debug("rare boss down, not counted: %s (%s)", name, Run.describe(Run.current()))
        ns.Window.refresh()
        return
    end
    run.lastAt = GetServerTime()
    run.kills[tostring(encounterId)] = name
    ns.charDb.run = run
    Log.debug("boss down: %s (%s)", name == true and "a boss" or name, Run.describe(Run.current()))
    -- For the bosses list's data: a kill it can't place (a boss without an
    -- encounter id there, or a name in the client's language).
    local single = { [tostring(encounterId)] = name }
    local placed = false
    for _, boss in ipairs(ns.DungeonBosses.list(run.dungeon)) do
        placed = placed or ns.DungeonBosses.isKilled(boss, single)
    end
    if not placed then
        Log.debug("boss kill not in the bosses list of %s: encounter %s, %s", Dungeons.name(run.dungeon),
            tostring(encounterId), name == true and "name hidden" or name)
    end
    ns.Window.refresh()
end

local function runOf(dungeon)
    return run and run.dungeon == dungeon and not run.ended and run or nil
end

-- The dungeon's bosses for the window, in order: { name, level, small,
-- display (the model, for the portrait), killed }; killed from this run's kills (rare ones too).
function Run.bosses(dungeon)
    local current = runOf(dungeon)
    local kills = {}
    for id, name in pairs(current and current.kills or {}) do
        kills[id] = name
    end
    for id, name in pairs(current and current.rares or {}) do
        kills[id] = name
    end
    local list = {}
    for _, boss in ipairs(ns.DungeonBosses.list(dungeon)) do
        list[#list + 1] = { name = boss.name, level = boss.level, small = boss.small, display = boss.display,
            killed = ns.DungeonBosses.isKilled(boss, kills) }
    end
    return list
end



-- Queues the party for its open roles: Forever Groups players and WoW's
-- Group Finder both look, as with Find group. Only a click may search the
-- Group Finder; otherwise the next key press refreshes it. Returns the
-- dungeon and the open roles, or nil.
local function queueGroup(fromClick)
    local tracked = ns.GroupView.trackedDungeon()
    settleWing(tracked, "the followed group's dungeon")
    local dungeon = tracked or (run and run.dungeon)
    local composition = ns.GroupView.composition()
    local open = composition.open
    if not dungeon or open == "" or ns.Party.state() ~= "leader" then
        return nil
    end
    if not tracked and run.ambiguous then
        Log.debug("no replacement asked for: which wing of %s this is is not known yet (no boss down)",
            (GetInstanceInfo()))
        return nil
    end
    local members, names = {}, {}
    for _, member in ipairs(composition.members) do
        names[#names + 1] = member.name
        local entry = { name = member.name, roles = member.role or "D", level = UnitLevel(member.unit or "player"),
            class = member.classToken }
        if member.name == ns.selfName then
            table.insert(members, 1, entry)
        else
            members[#members + 1] = entry
        end
    end
    for _, member in ipairs(members) do
        ns.RoleSync.expect(member.name, member.roles)
    end
    if ns.engine and not ns.engine.myEntry then
        ns.join(members, { dungeon })
    end
    if ns.Features.fill() then
        ns.Filler.start({ dungeon = dungeon, missing = open, members = names, replacement = true })
    end
    -- After the fill started, so the click's one search covers its dungeon.
    if fromClick then
        ns.LfgList.search()
    end
    return dungeon, open
end

function Run.findReplacement(fromClick)
    local dungeon, open = queueGroup(fromClick)
    if not dungeon then
        return false
    end
    Log.info("Looking for a replacement %s for %s.", Widgets.describeRoles(open), Dungeons.name(dungeon))
    local lockdown = C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown()
    if not ns.db.noPartyAnnounce and not lockdown then
        local text = ns.Messages.text("partyReplacement", { role = Widgets.describeRolesEnglish(open) })
        if text then
            ns.Whispers.sayParty(text)
        end
    end
    return true
end

-- The player ends the run while still in the group: Forever Groups stops
-- following it and asks for no more replacements; the bosses still count.
function Run.endFollowing()
    if run then
        run.ended = true
        ns.charDb.run = run
    end
    pcall(StaticPopup_Hide, POPUP)
    ns.GroupView.forget()
    ns.RoleSync.forgetAll()
    ns.charDb.leavers = nil
    Log.info("You ended the run; Forever Groups no longer follows this group.")
end

-- A new search from the dungeon list: the run the party did before, and the
-- group Forever Groups followed then, are over; else a search for the same
-- dungeon would pass for a replacement in that run.
function Run.startOver()
    if ns.GroupView.isTracking() then
        Log.debug("no longer following the earlier group: a new search for a group")
        ns.GroupView.forget()
    end
    endRun(run and "a new search for a group" or nil)
    ns.RoleSync.forgetAll()
    Run.forgetDeparted()
    ns.charDb.leavers = nil
    pcall(StaticPopup_Hide, POPUP)
end

-- Fills the open places of a group the player just took the lead of.
function Run.fillGroup()
    local dungeon, open = queueGroup(false)
    if not dungeon then
        return false
    end
    Log.info("You lead now; looking for %s for %s.", Widgets.describeRoles(open), Dungeons.name(dungeon))
    return true
end

local function ask(leaver, open, info)
    local bosses = ""
    if info then
        bosses = (info.total and string.format(L["%d/%d bosses down"], math.min(info.kills, info.total), info.total)
            or Run.describe(info)) .. ". "
    end
    StaticPopupDialogs[POPUP] = {
        text = string.format(L["%s left the group. %sQueue the group to find a replacement %s?"],
            leaver or L["Someone"], bosses, Widgets.describeRoles(open)),
        button1 = L["Find replacement"],
        button2 = L["No"],
        OnAccept = function()
            Run.findReplacement(true)
        end,
        timeout = 60,
        whileDead = true,
        hideOnEscape = true,
    }
    ns.Notify.attention()
    pcall(StaticPopup_Show, POPUP)
end

-- Who left the followed group, for the window: { name, class, role, at,
-- offline (disconnected when they left) }, the newest first; kept for the
-- whole run (charDb.leavers, also over a /reload) until a new search, Leave
-- group, or Forever Groups no longer following the group.
local LEFT_KEEP = 3 * 3600
local known = {}

local function leaverList()
    ns.charDb.leavers = ns.charDb.leavers or {}
    return ns.charDb.leavers
end

local function noteLeavers(names)
    if not ns.inWorld then
        return
    end
    if not ns.GroupView.isTracking() or next(names) == nil then
        known = {}
        return
    end
    local now = GetServerTime()
    for name, info in pairs(known) do
        if not names[name] then
            local list = leaverList()
            for i = #list, 1, -1 do
                if list[i].name == name then
                    table.remove(list, i)
                end
            end
            table.insert(list, 1, { name = name, class = info.class, role = info.role, at = now,
                offline = info.offline or nil })
        end
    end
    known = {}
    for _, member in ipairs(ns.GroupView.members()) do
        -- By unit: right after a /reload the player's own name is not known yet.
        if member.unit ~= "player" and member.name ~= ns.selfName then
            local ok, connected = false, nil
            if member.unit and type(UnitIsConnected) == "function" then
                ok, connected = pcall(UnitIsConnected, member.unit)
            end
            known[member.name] = { role = member.role, class = member.classToken, offline = ok and connected == false }
        end
    end
end

-- The players who left the followed group during this run and are not
-- back in it, the newest first.
function Run.leavers()
    if ns.charDb and not ns.GroupView.isTracking() then
        ns.charDb.leavers = nil
        return {}
    end
    local now, list, kept = GetServerTime(), {}, {}
    local here = partyNames() or {}
    for _, leaver in ipairs(ns.charDb and leaverList() or {}) do
        if now - leaver.at < LEFT_KEEP then
            kept[#kept + 1] = leaver
            if not here[leaver.name] and leaver.name ~= ns.selfName then
                list[#list + 1] = leaver
            end
        end
    end
    if ns.charDb then
        ns.charDb.leavers = kept
    end
    return list
end

local function onRosterUpdate()
    local names = partyNames()
    if not names then
        return
    end
    noteLeavers(names)
    settleWing(ns.GroupView.trackedDungeon(), "the followed group's dungeon")
    -- Who joins inside belongs to the run too: a group formed in the dungeon
    -- (the player waited there alone) is the same run after a /reload.
    if run and insideOf(run.dungeon) then
        for name in pairs(names) do
            run.members[name] = true
        end
        ns.charDb.run = run
    end
    local size = 1
    for _ in pairs(names) do
        size = size + 1
    end
    local full = ns.GroupView.layout().size
    local hadFull, previous = lastSize >= full, lastNames
    lastSize, lastNames = size, names
    noteDeparted(previous, names, size)
    if not hadFull or size >= full or size < 2 or ns.Party.state() ~= "leader" or ns.Filler.isActive() then
        return
    end
    local tracked = ns.GroupView.trackedDungeon()
    local current = run and (not tracked or run.dungeon == tracked) and run or nil
    if current and current.ended then
        Log.info("Someone left; you ended this run, so no replacement is asked for.")
        return
    end
    if current and current.ambiguous then
        Log.debug("someone left; no replacement asked for: which wing of %s this is is not known yet (no boss down)",
            (GetInstanceInfo()))
        return
    end
    local dungeon = current and current.dungeon or ns.GroupView.dungeon()
    if not dungeon then
        return
    end
    local info = current and Run.current() or nil
    if info and finished(info) then
        Log.info("Someone left, but every boss is down; no replacement needed.")
        return
    end
    local leaver
    for name in pairs(previous) do
        if not names[name] then
            leaver = name
        end
    end
    if leaver then
        ns.RoleSync.forget(leaver)
    end
    local open = ns.GroupView.composition().open
    if open == "" then
        return
    end
    if ns.db.autoReplace then
        Run.findReplacement(false)
    else
        ask(leaver, open, info)
    end
end

local function onLeavingInstance()
    if run and ns.inWorld and not IsInInstance() and not IsInGroup() then
        endRun("left the group outside the dungeon")
    end
end

function Run.init()
    local saved = ns.charDb.run
    if saved and saved.startedAt and GetServerTime() - (saved.lastAt or saved.startedAt) < SAME_RUN then
        run = saved
    else
        setRun(nil)
    end
    ns.on("PLAYER_ENTERING_WORLD", onEnteringWorld)
    ns.on("ENCOUNTER_END", onEncounterEnd)
    ns.on("GROUP_ROSTER_UPDATE", settlePending)
    ns.on("GROUP_ROSTER_UPDATE", onRosterUpdate)
    ns.on("GROUP_ROSTER_UPDATE", onLeavingInstance)
end

ns.Run = Run
