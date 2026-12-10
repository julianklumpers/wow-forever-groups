local _, ns = ...

local Log = ns.Log
local Raids = ns.Raids

-- Find group on the Raids tab, joining (beta): the player is listed in WoW's
-- Group Finder for the raid (wow/lfglisting.lua), so raid leaders browsing
-- there can invite them, and the leaders of listed raid groups with room
-- for one of the player's roles are asked to invite them, one at a time,
-- the fullest group first. An invite from a leader asked, or from the
-- leader of a group listed for the raid, is joined at once.
-- Leading (beta): the group is listed in the Group Finder for the raid and
-- built from players listed there alone for it, up to the raid's size,
-- turning the party into a raid past five: only players who fit a free
-- place of the leader's plan (a role they listed with, a class the place
-- takes: wow/raidcompose.lua), as do those who apply to the listing.
local RaidFinder = {}

local ASK_WAIT = 20
local PROMISE_WAIT = 30
local STALE = 30
-- An invited player keeps their place until they answer or WoW drops the
-- invite (60 s, a little slack): nobody else can have it meanwhile.
local INVITE_TIMEOUT = 62
local PARTY_SIZE = 5

local state
-- Leaders asked by hand from Who is looking (no Find group running), for
-- REQUEST_KEPT seconds, as for dungeons.
local requested, requestedRaid = {}, {}
local REQUEST_KEPT = 300
-- A led raid that became full: its players are still moved into their
-- spot's raid group (one a second, not in a fight) for SORT_TIME seconds.
local sorting
local SORT_TIME = 300

local function now()
    return GetTime()
end

local function raidName()
    return Raids.name(state.raid)
end

local function whisper(name, text)
    return ns.Whispers.sendIfAllowed(name, text)
end

local function forRaid(listing, raid)
    for _, id in ipairs(listing.raids or {}) do
        if id == raid then
            return true
        end
    end
    return false
end

-- Whether a listed group has room for one of these roles: any room while
-- WoW's places per role can't be told.
function RaidFinder.hasRoom(listing, roles)
    if listing.solo or (listing.open or 0) <= 0 then
        return false
    end
    local left = listing.remaining
    if not left then
        return true
    end
    for role in string.gmatch(roles or "", "%a") do
        if (left[role] or 0) > 0 then
            return true
        end
    end
    return false
end

-- The listed groups for this raid with room for one of the roles.
function RaidFinder.groupsWithRoom(raid, roles)
    local groups = {}
    for _, listing in ipairs(ns.LfgChat.merge((ns.LfgList.raidListings()), "raids", true)) do
        if forRaid(listing, raid) and listing.leader ~= ns.selfName and RaidFinder.hasRoom(listing, roles) then
            groups[#groups + 1] = listing
        end
    end
    return groups
end

local function finish()
    state = nil
    ns.Window.refresh()
    ns.Status.refresh()
end

local function leading()
    return state ~= nil and state.lead == true
end

local function members()
    return IsInGroup() and math.max(1, GetNumGroupMembers() or 1) or 1
end

-- WoW makes a party of one of the first invite and breaks it up again when
-- that invite is turned down: only a second member makes it a group.
local function grouped()
    return members() >= 2
end

-- The names in the player's party or raid.
local function groupNames()
    local names = {}
    local prefix, count = "party", 4
    if IsInRaid() then
        prefix, count = "raid", 40
    end
    for i = 1, count do
        local name = ns.Party.unitName(prefix .. i)
        if name then
            names[name] = true
        end
    end
    return names
end

local function pendingCount()
    local count = 0
    for _ in pairs(state.pending) do
        count = count + 1
    end
    return count
end

local function raidSize()
    local raid = Raids.get(state.raid)
    return raid and raid.size or 0
end

local function freePlaces()
    return ns.RaidCompose.seating(state.raid, state.roles).free
end

-- Up to count players listed alone for the raid: of a class a free place
-- prefers first (the typical layout's, with Any class), then longest
-- listed; each only while everyone picked still gets a free place of their
-- own (a role they listed with, a class the place takes).
local function picks(count)
    local candidates, joined = {}, groupNames()
    local free = freePlaces()
    for _, listing in ipairs((ns.LfgList.raidListings())) do
        if listing.solo and listing.name ~= ns.selfName and forRaid(listing, state.raid)
            and not state.tried[listing.name] and not ns.Whispers.find(joined, listing.name) then
            candidates[#candidates + 1] = { listing = listing, preferred = ns.RaidCompose.preferred(free, listing) }
        end
    end
    table.sort(candidates, function(a, b)
        if a.preferred ~= b.preferred then
            return a.preferred
        end
        return (a.listing.age or 0) > (b.listing.age or 0)
    end)
    for i, candidate in ipairs(candidates) do
        candidates[i] = candidate.listing
    end
    local result, players = {}, {}
    for _, listing in ipairs(candidates) do
        if #result >= count then
            break
        end
        players[#players + 1] = { roles = listing.roles or "", class = listing.classToken }
        if ns.Compose.fitsFree(free, players) then
            result[#result + 1] = listing
        else
            players[#players] = nil
            if not state.skipped[listing.name] then
                state.skipped[listing.name] = true
                Log.detail("Group Finder: %s (%s) fits none of your free raid places.", listing.name,
                    ns.Widgets.describeRolesEnglish(listing.roles or ""))
            end
        end
    end
    return result
end

local function track(name, roles, class)
    state.tried[name] = true
    state.pending[name] = now()
    state.listedRoles[name] = roles
    state.listedClass[name] = class
end

local function invite(listing)
    track(listing.name, listing.roles, listing.classToken)
    if not state.told[listing.name] then
        state.told[listing.name] = true
        whisper(listing.name, ns.Messages.text("raidInvite", { raid = Raids.englishName(state.raid),
            size = raidSize() }))
    end
    ns.Invites.send(listing.name, "raids")
    Log.detail("Invited %s from the Group Finder for %s.", listing.name, raidName())
end

-- Invites as many listed players as fit: up to five in a party; past that
-- the party first becomes a raid (WoW takes a moment to make it one).
local function fill()
    if IsInGroup() and not UnitIsGroupLeader("player") then
        return
    end
    local have, waiting = members(), math.max(pendingCount(), ns.Invites.held())
    local need = raidSize() - have - waiting
    if need <= 0 then
        return
    end
    local room = need
    if not IsInRaid() then
        room = math.min(need, PARTY_SIZE - have - waiting)
        if room <= 0 and have >= 2 then
            if not state.convertedAt or now() - state.convertedAt > 5 then
                state.convertedAt = now()
                local ok = pcall(C_PartyInfo.ConvertToRaid)
                Log.detail("Turning the group into a raid for %s: %s", raidName(), ok and "ok" or "failed")
            end
            return
        end
    end
    for _, listing in ipairs(picks(room)) do
        invite(listing)
    end
end

local function checkDone()
    if members() >= raidSize() then
        Log.info("Your %s raid is complete (%d players).", raidName(), members())
        ns.RaidRun.remember(state.raid)
        if state.lead then
            sorting = { raid = state.raid, roles = state.roles, placed = state.placed,
                listedRoles = state.listedRoles, till = now() + SORT_TIME }
        end
        finish()
        return true
    end
    return false
end

local function askText(raid, role)
    return ns.Messages.text("raidAsk", {
        level = ns.Party.playerLevel(), spec = ns.Spec.myLabel(role), role = ns.Widgets.describeRolesEnglish(role),
        raid = Raids.englishName(raid),
    })
end

local function ask(listing)
    local role = ns.LfgPick.askRole(state.roles, listing.remaining)
    if whisper(listing.leader, askText(state.raid, role)) then
        state.asks:add(listing.leader, listing.id, role)
        ns.Apply.rememberAsk(listing.leader)
        ns.Whispers.expectReplies(listing.leader, 90)
        Log.detail("Asked %s to invite you for %s.", listing.leader, raidName())
    end
end

-- The next group to ask: not asked before (also not in the last 15
-- minutes), the fullest first (it starts soonest), then the most recently
-- listed.
local function nextGroup()
    local best
    for _, listing in ipairs(RaidFinder.groupsWithRoom(state.raid, state.roles)) do
        if not state.asks:find(listing.leader) and not ns.Apply.recentlyAsked(listing.leader)
            and (not best or listing.members > best.members
                or (listing.members == best.members and (listing.age or 0) < (best.age or 0))) then
            best = listing
        end
    end
    return best
end

local function settleAsks()
    local listings, updatedAt = ns.LfgList.raidListings()
    local ended = state.asks:settle(updatedAt, function(leader, id)
        local listed = ns.LfgList.stillListed(id)
        for _, listing in ipairs(listings) do
            listed = listed or (not listing.solo and listing.leader == leader)
        end
        return listed
    end, ns.LfgList.isDelisted)
    for _, leader in ipairs(ended) do
        Log.detail("%s's raid is no longer listed; asking another.", leader)
    end
end

local function newState(opts)
    return {
        raid = opts.raid, roles = opts.roles, startedAt = now(), lead = opts.lead == true or nil,
        asks = ns.Asks.new({ clock = now, find = ns.Whispers.find, wait = ASK_WAIT, promiseWait = PROMISE_WAIT }),
        pending = {}, tried = {}, told = {}, skipped = {}, listedRoles = {}, listedClass = {}, placed = {},
    }
end

-- opts: raid (id), roles ("HD"), lead (building the player's own raid
-- group). From a click: it also searches. Returns true, or false and why
-- (an English text, translated where shown).
function RaidFinder.start(opts)
    if opts.lead then
        local party = ns.Party.state()
        if party == "member" or (party == "raid" and not UnitIsGroupLeader("player")) then
            return false, ns.Locale.mark("your group's leader leads the raid")
        end
    elseif IsInGroup() then
        return false, ns.Locale.mark("join a raid on your own; leave your group first")
    end
    if not ns.Features.groupFinder() then
        return false, ns.Locale.mark("WoW's Group Finder is turned off in the settings (/fg settings)")
    end
    if not ns.LfgList.raidActivity(opts.raid) then
        return false, ns.Locale.mark("WoW's Group Finder does not list this raid yet")
    end
    ns.Queues.leaveOthers("raids", true)
    state = newState(opts)
    RaidFinder.search(opts.raid)
    if opts.lead then
        ns.RaidRun.remember(opts.raid)
        Log.info("Building your %s raid.", raidName())
    else
        Log.info("Looking for a %s raid.", raidName())
    end
    ns.Window.refresh()
    ns.Status.refresh()
    return true
end

function RaidFinder.stop()
    if not (IsInRaid and IsInRaid()) then
        ns.charDb.raidJoined = nil
    end
    if state then
        Log.info("Stopped looking for a raid.")
        finish()
    end
end

-- Another group formed for the player: no more looking, without a word.
function RaidFinder.cancel()
    if state then
        if not (IsInRaid and IsInRaid()) then
            ns.charDb.raidJoined = nil
        end
        finish()
    end
end

function RaidFinder.isActive()
    return state ~= nil
end

function RaidFinder.raid()
    return state and state.raid
end

function RaidFinder.isLeading()
    return leading()
end

-- Roles by name of the players invited from the Group Finder.
function RaidFinder.joinedRoles()
    return (state and state.listedRoles) or (sorting and sorting.listedRoles) or {}
end

-- The players invited and not in the group yet, { name, roles, class }.
function RaidFinder.coming()
    local list = {}
    if not state then
        return list
    end
    local joined, names = groupNames(), {}
    for name in pairs(state.pending) do
        if not ns.Whispers.find(joined, name) then
            names[#names + 1] = name
        end
    end
    table.sort(names)
    for _, name in ipairs(names) do
        list[#list + 1] = { name = name, roles = state.listedRoles[name] or "D", class = state.listedClass[name] }
    end
    return list
end

-- An applicant to the leader's listing ({ name, roles, classToken }): the
-- role they are invited as when they fit a free place (and are then counted
-- as invited), else nil.
function RaidFinder.takeApplicant(player)
    if not leading() or type(player.name) ~= "string" or (player.roles or "") == "" then
        return nil
    end
    local waiting = math.max(pendingCount(), ns.Invites.held())
    if members() + pendingCount() >= raidSize() or (not IsInRaid() and members() + waiting >= PARTY_SIZE) then
        return nil
    end
    local free = freePlaces()
    local placed = ns.Compose.placeIn(free, { { roles = player.roles, class = player.classToken } })
    if not placed then
        return nil
    end
    local role = free[placed[1]].role
    if role == ns.Compose.ANY_ROLE then
        role = string.sub(player.roles, 1, 1)
    end
    track(player.name, player.roles, player.classToken)
    return role
end

-- What our own Group Finder listing is for while looking or leading:
-- { activity, name }, or nil.
function RaidFinder.listing()
    local activity = state and (state.lead or not IsInGroup()) and ns.LfgList.raidActivity(state.raid)
    if not activity then
        return nil
    end
    return { activity = activity, name = raidName() }
end

-- For the status line: { raid, asked (leaders waited on), groups (listed
-- groups with room for the player) }; leading: { raid, lead, members, size,
-- invited }; or nil.
function RaidFinder.summary()
    if not state then
        return nil
    end
    if state.lead then
        return { raid = state.raid, lead = true, members = members(), size = raidSize(), invited = pendingCount() }
    end
    return { raid = state.raid, asked = state.asks:waiting(),
        groups = #RaidFinder.groupsWithRoom(state.raid, state.roles) }
end

function RaidFinder.onResults()
    if not state then
        return
    end
    if state.lead then
        if not checkDone() then
            fill()
        end
        return
    end
    settleAsks()
    if state.asks:waiting() == 0 then
        local listing = nextGroup()
        if listing then
            ask(listing)
        end
    end
end

-- Joining a group another queue proposed: that queue's group, not a raid.
local function joiningOther()
    for _, engine in ipairs(ns.Queues.engines()) do
        if ns.Queues.joining(engine) then
            return true
        end
    end
    return false
end

function RaidFinder.tick()
    if sorting and (state or now() > sorting.till) then
        sorting = nil
    end
    if sorting then
        ns.RaidCompose.sortRaid(sorting.raid, sorting.roles, sorting.placed)
    end
    if not state then
        return
    end
    if state.lead then
        local party = ns.Party.state()
        if party == "member" or (party == "raid" and not UnitIsGroupLeader("player")) then
            finish()
            return
        end
        for name, at in pairs(state.pending) do
            if now() - at > INVITE_TIMEOUT then
                state.pending[name] = nil
                Log.detail("%s did not answer the invite; inviting someone else.", name)
            end
        end
        ns.RaidCompose.sortRaid(state.raid, state.roles, state.placed)
        RaidFinder.onResults()
        return
    end
    if IsInGroup() and not UnitIsGroupLeader("player") and not joiningOther() then
        Log.info("You joined a %s raid.", raidName())
        ns.RaidRun.remember(state.raid)
        ns.Queues.leaveOthers("raids")
        finish()
        return
    end
    RaidFinder.onResults()
end

local function keptAmongDungeons(id)
    local raid = Raids.get(id)
    return raid and raid.dungeon or nil
end

-- Searches the Group Finder for this raid: the dungeons' search for one WoW
-- keeps among the dungeons. Only from player input.
function RaidFinder.search(id)
    if keptAmongDungeons(id) then
        return ns.LfgList.search()
    end
    return ns.LfgList.searchRaids()
end

-- Seconds since the raid's listings were last searched for.
function RaidFinder.secondsSinceSearch(id)
    if keptAmongDungeons(id) then
        return ns.LfgList.isSearched(keptAmongDungeons(id)) and ns.LfgList.secondsSinceSearch() or math.huge
    end
    return ns.LfgList.secondsSinceRaidSearch()
end

-- Whether the raid's listings were searched for (or the Group Finder is
-- off).
function RaidFinder.searched(id)
    if keptAmongDungeons(id) then
        return ns.LfgList.isSearched(keptAmongDungeons(id)) and ns.LfgList.hasSearched()
    end
    return ns.LfgList.raidsSearched()
end

-- The dungeons the dungeons' search covers for the raids: the raid looked
-- for, and while the Raids tab shows, each raid WoW keeps among the
-- dungeons (Upper Blackrock Spire).
function RaidFinder.dungeonIds()
    local ids, seen = {}, {}
    local function add(id)
        local dungeon = keptAmongDungeons(id)
        if dungeon and not seen[dungeon] then
            ids[#ids + 1], seen[dungeon] = dungeon, true
        end
    end
    if state then
        add(state.raid)
    end
    local W = ns.WindowParts
    if W and W.currentTab and W.currentTab() == "raids" and ns.Window.isShown() then
        for _, raid in ipairs(Raids.list) do
            add(raid.id)
        end
    end
    return ids
end

-- Results older than this are refreshed on the player's next key press.
function RaidFinder.searchIfUseful(interval)
    if not state or RaidFinder.secondsSinceSearch(state.raid) < math.max(interval, STALE) then
        return false
    end
    return RaidFinder.search(state.raid)
end

-- Asking one leader by hand (Who is looking): a whisper; their invite is
-- joined as for Find group.
function RaidFinder.request(listing)
    if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        Log.info("WoW blocks whispers right now (a boss fight?); try again in a moment.")
        return
    end
    local raid = (listing.raids or {})[1] or "onyxia"
    requested[listing.leader] = now()
    requestedRaid[listing.leader] = raid
    whisper(listing.leader, askText(raid, ns.LfgPick.askRole(ns.charDb.lastRoles or "D", listing.remaining)))
    Log.info("Asked %s to invite you for %s.", listing.leader, Raids.name(raid))
end

local function recentRequests()
    for leader, at in pairs(requested) do
        if now() - at > REQUEST_KEPT then
            requested[leader] = nil
        end
    end
    return requested
end

function RaidFinder.wasAsked(leader)
    return (state and state.asks:find(leader) ~= nil) or ns.Whispers.find(recentRequests(), leader) ~= nil
end

function RaidFinder.onWhisper(text, sender)
    local asked
    if state then
        asked, sender = state.asks:get(sender)
    end
    if not asked or asked.over then
        return
    end
    local ok, answer = pcall(ns.Replies.classify, text)
    if not ok then
        return
    end
    Log.detail("%s answered: \"%s\" (%s)", sender, text, answer or "unclear")
    state.asks:answer(sender, answer)
    if answer == "no" then
        if not asked.request then
            ns.Apply.rememberRefusal(sender)
        end
        RaidFinder.onResults()
        return
    end
    if ns.Replies.isQuestion(text) and state.asks:firstQuestion(sender) then
        ns.Apply.answerQuestion(sender, asked.role)
    end
end

-- The listed group for the raid this leader leads, or nil.
local function listedBy(leader)
    for _, listing in ipairs((ns.LfgList.raidListings())) do
        if not listing.solo and forRaid(listing, state.raid)
            and ns.Whispers.find({ [listing.leader] = true }, leader) then
            return listing
        end
    end
    return nil
end

-- An invite while looking alone, from a leader the player asked or one
-- whose group is listed for the raid (who found the player's listing), is
-- joined at once (unless switched off).
function RaidFinder.onInvite(inviter)
    if leading() then
        return
    end
    local asked = (state and state.asks:find(inviter)) or ns.Whispers.find(recentRequests(), inviter)
    local listing = state and not asked and listedBy(inviter)
    if not (asked or listing) or IsInGroup() or ns.db.noAutoAcceptAsked or ns.Group.justAccepted() then
        return
    end
    local roles = (state and state.roles) or ns.charDb.lastRoles or "D"
    if ns.Group.acceptInvite(ns.LfgPick.askRole(roles, listing and listing.remaining)) then
        if asked then
            ns.Whispers.stopQuiet(asked)
        end
        local raid = (state and state.raid) or (listing and (listing.raids or {})[1])
            or (asked and requestedRaid[asked])
        if raid then
            ns.RaidRun.remember(raid)
        end
        requested, requestedRaid = {}, {}
        Log.info("Joined %s's raid.", asked or listing.leader)
        ns.Queues.leaveOthers("raids")
        finish()
    end
end

-- This week's kills in a raid from WoW's saved instances: { killed, total },
-- or nil when not saved (a raid's name may be WoW's in the player's
-- language, so its size and raid flag match too, for a raid alone of its
-- size).
function RaidFinder.lockout(id)
    local raid = Raids.get(id)
    local count, info = _G.GetNumSavedInstances, _G.GetSavedInstanceInfo
    if not raid or type(count) ~= "function" or type(info) ~= "function" then
        return nil
    end
    local ok, n = pcall(count)
    for i = 1, ok and tonumber(n) or 0 do
        local got, name, _, reset, _, locked, _, _, isRaid, players, _, encounters, progress = pcall(info, i)
        local same = got and type(name) == "string" and not ns.isSecret(name)
            and (name == raid.name or name == Raids.name(id)
                or (isRaid and players == raid.size and Raids.onlyOfSize(id)))
        if same and locked and (tonumber(reset) or 0) > 0 then
            return { killed = tonumber(progress) or 0, total = tonumber(encounters) or #raid.bosses }
        end
    end
    return nil
end

-- Whether the player may enter: false when an attunement quest is still to
-- do, true otherwise (also when it can't be told).
function RaidFinder.attuned(id)
    local done = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    return Raids.attuned(id, faction, done) ~= false
end

-- Whether the player has the raid's key item (bags or bank): true, false,
-- or nil without a key or when it can't be told.
function RaidFinder.hasKey(id)
    local count = (C_Item and C_Item.GetItemCount) or _G.GetItemCount
    if type(count) ~= "function" then
        return nil
    end
    return Raids.hasKey(id, function(item)
        local ok, n = pcall(count, item, true)
        return ok and n or nil
    end)
end

local function readable(ok, text)
    return ok and type(text) == "string" and text ~= "" and not ns.isSecret(text) and text or nil
end

local asked = {}

-- An item's name in the player's language once WoW has it, else english.
function RaidFinder.itemName(item, english)
    local byId = C_Item and C_Item.GetItemNameByID
    if type(byId) == "function" then
        return readable(pcall(byId, item)) or english
    end
    return english
end

local QUALITY_COLOR = { [2] = "itemUncommon", [3] = "itemRare", [4] = "itemEpic" }

-- The colour token of an item's rarity, as WoW knows it, else fallback's
-- (a quality).
function RaidFinder.itemColor(item, fallback)
    local byId = C_Item and C_Item.GetItemQualityByID
    local ok, quality = false, nil
    if type(byId) == "function" then
        ok, quality = pcall(byId, item)
    end
    return QUALITY_COLOR[ok and tonumber(quality) or fallback] or QUALITY_COLOR[fallback] or "text"
end

-- An item's icon, as WoW has it, or nil.
function RaidFinder.itemIcon(item)
    local byId = (C_Item and C_Item.GetItemIconByID) or _G.GetItemIcon
    if type(byId) ~= "function" then
        return nil
    end
    local ok, icon = pcall(byId, item)
    return ok and icon or nil
end

function RaidFinder.keyName(id)
    local raid = Raids.get(id)
    return raid and raid.key and RaidFinder.itemName(raid.key.item, raid.key.name) or nil
end

-- A quest's name in the player's language once WoW has it (asked for once
-- when not), else the English one; cut: only what comes before a comma.
function RaidFinder.questName(quest, cut)
    local log = C_QuestLog
    local name = log and type(log.GetTitleForQuestID) == "function" and readable(pcall(log.GetTitleForQuestID, quest))
    if not name and log and type(log.RequestLoadQuestByID) == "function" and not asked[quest] then
        asked[quest] = true
        pcall(log.RequestLoadQuestByID, quest)
    end
    name = name or Raids.QUEST_NAMES[quest] or ""
    return cut and (string.match(name, "^([^,]+),") or name) or name
end

-- A zone's name in the player's language from WoW's map, else english.
function RaidFinder.mapName(map, english)
    local get = C_Map and C_Map.GetMapInfo
    if type(get) == "function" then
        local ok, info = pcall(get, map)
        return ok and type(info) == "table" and readable(true, info.name) or english
    end
    return english
end

function RaidFinder.faction()
    local ok, faction = pcall(UnitFactionGroup, "player")
    return ok and faction or nil
end

-- How far the player is in the raid's attunement for this faction (the
-- player's own by default): Raids.attunementProgress from the quest log.
function RaidFinder.attunement(id, faction)
    local log = C_QuestLog
    local function isDone(quest)
        local ok, done = pcall(log.IsQuestFlaggedCompleted, quest)
        return ok and done == true
    end
    local function isOn(quest)
        local ok, on = pcall(log.IsOnQuest, quest)
        return ok and on == true
    end
    if not (log and log.IsQuestFlaggedCompleted) then
        return nil
    end
    return Raids.attunementProgress(id, faction or RaidFinder.faction(), isDone, log.IsOnQuest and isOn or nil)
end

local function onRoster()
    if not leading() then
        return
    end
    if not IsInGroup() then
        if state.grouped then
            Log.info("Your %s raid broke up; stopped building it.", raidName())
            finish()
        end
        return
    end
    state.grouped = state.grouped or grouped() or nil
    local names = groupNames()
    for name in pairs(state.pending) do
        if ns.Whispers.find(names, name) then
            state.pending[name] = nil
        end
    end
    if not checkDone() then
        fill()
    end
end

local function onSystem(text)
    if not leading() or type(text) ~= "string" then
        return
    end
    local declined = ns.Filler.declinedName(text)
    local name = declined and ns.Whispers.find(state.pending, declined)
    if name then
        state.pending[name] = nil
        Log.detail("%s can't join; inviting someone else.", name)
    end
end

-- WoW turned the invite down, the group being full: that player was not
-- invited after all and may be picked again.
local function onRefused(name)
    if state and state.pending[name] then
        state.pending[name] = nil
        state.tried[name] = nil
    end
end

local function copyNames(names)
    local copy = {}
    for name, value in pairs(names or {}) do
        if type(name) == "string" then
            copy[name] = value
        end
    end
    return copy
end

-- A /reload keeps the search going; leading, with the invites still out
-- (their ages: GetTime is not kept over a relog) and who was tried.
local function persist()
    if not state then
        ns.charDb.raidFinder = nil
        return
    end
    local pending = {}
    for name, at in pairs(state.pending) do
        pending[name] = now() - at
    end
    ns.charDb.raidFinder = { raid = state.raid, roles = state.roles, lead = state.lead, pending = pending,
        tried = copyNames(state.tried), listedRoles = copyNames(state.listedRoles),
        listedClass = copyNames(state.listedClass), savedAt = GetServerTime() }
end

local function restore()
    local saved = ns.charDb.raidFinder
    ns.charDb.raidFinder = nil
    if type(saved) ~= "table" or not Raids.byId[saved.raid] or not ns.Features.groupFinder() then
        return
    end
    local away = math.max(0, GetServerTime() - (tonumber(saved.savedAt) or 0))
    if away > ns.Config.RESTORE_WINDOW then
        return
    end
    state = newState({ raid = saved.raid, roles = type(saved.roles) == "string" and saved.roles or "D",
        lead = saved.lead == true })
    if state.lead then
        for name, age in pairs(copyNames(saved.pending)) do
            age = tonumber(age)
            if age and age + away < INVITE_TIMEOUT then
                state.pending[name] = now() - age - away
            end
        end
        state.tried = copyNames(saved.tried)
        state.listedRoles = copyNames(saved.listedRoles)
        state.listedClass = copyNames(saved.listedClass)
        state.grouped = grouped() or nil
    end
    Log.detail(state.lead and "Building your %s raid again after the reload."
        or "Looking for a %s raid again after the reload.", raidName())
end

function RaidFinder.init()
    restore()
    ns.on("PLAYER_LOGOUT", persist)
    ns.LfgList.onUpdate(RaidFinder.onResults)
    ns.on("CHAT_MSG_WHISPER", RaidFinder.onWhisper)
    ns.on("PARTY_INVITE_REQUEST", RaidFinder.onInvite)
    ns.on("GROUP_ROSTER_UPDATE", onRoster)
    ns.on("CHAT_MSG_SYSTEM", onSystem)
    ns.Invites.onRefused("raids", onRefused)
    ns.on("PLAYER_LOGIN", function()
        if type(_G.RequestRaidInfo) == "function" then
            pcall(_G.RequestRaidInfo)
        end
    end)
    ns.on("UPDATE_INSTANCE_INFO", function()
        ns.Window.refresh()
    end)
    ns.on("QUEST_DATA_LOAD_RESULT", function(quest)
        if asked[quest] then
            ns.Window.refresh()
        end
    end)
end

ns.RaidFinder = RaidFinder
