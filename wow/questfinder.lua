local _, ns = ...

local Log = ns.Log

-- WoW's Group Finder for the questing queue, next to the Forever Groups
-- players: the "Quests & Zones" category lists players and groups per zone.
-- Joining and still alone, the player first asks the leader of a listed
-- group in the zone of one of the queued quests to invite them; with no group
-- left to ask, or when leading, a listed player there is invited with a
-- whisper that says what for; and the group is listed in its zone while it
-- needs players. Someone listed for a zone may be doing any quest there, so the
-- whisper names the quest and offers to share it. Only players (and groups)
-- near the quest's level are taken: the player's own level limit when set,
-- else LEVEL_SPREAD either side of the quest's level.
local QuestFinder = {}

local STALE = 20
-- An invited player keeps their place until they answer or WoW drops the
-- invite (60 s, a little slack): nobody else can have it meanwhile.
local INVITE_TIMEOUT = 62
local PARTY_SIZE = 5
-- One leader at a time, the next after this long without an invite.
local MAX_ASKS = 1
local ASK_WAIT = 20
local PROMISE_WAIT = 30
-- How long a request the player clicked (Who is looking) is remembered, also
-- while not queued, so the leader's answer is recognised.
local REQUEST_KEPT = 300
local LEVEL_SPREAD = 3

local invited = {}

local function newAsks()
    return ns.Asks.new({ clock = GetTime, find = ns.Whispers.find, wait = ASK_WAIT, promiseWait = PROMISE_WAIT })
end

-- Leaders asked to invite the player, with the one role offered to each.
local asks = newAsks()
-- Everyone invited while this queue entry lasts: a player who let the
-- invite run out is not invited again.
local tried = {}
-- focus: the quest the first invite was for; the entry is narrowed to it.
-- chosen: the quests queued for before that, given back when every invite
-- ran out and nobody joined.
local focus, chosen, focusJoined

local function entry()
    return ns.QuestQueue.entry()
end

local function questFor(key)
    return ns.Quests.forKey(key)
end

local function zonesOf(keys)
    local zones, seen = {}, {}
    for _, key in ipairs(keys) do
        local quest = questFor(key)
        if quest and quest.zone and not seen[quest.zone] and ns.LfgList.zoneActivity(quest.zone) then
            seen[quest.zone] = true
            zones[#zones + 1] = quest.zone
        end
    end
    return zones
end

local function pendingRoles()
    local roles = ""
    for _, invite in pairs(invited) do
        roles = roles .. invite.role
    end
    return roles
end

local function hasZone(listing, zone)
    for _, name in ipairs(listing.zones or {}) do
        if name == zone then
            return true
        end
    end
    return false
end

-- { min, max }: the levels a listed player or group leader may have for
-- this quest. With the quest's level unknown, the player's own counts.
local function levelRange(quest)
    local limit = ns.PartyLevels.rules("quests")
    if limit then
        return limit
    end
    local middle = quest.level or ns.Party.playerLevel() or 1
    return { min = math.max(1, middle - LEVEL_SPREAD), max = middle + LEVEL_SPREAD }
end

-- Listings left out for their level, each line logged once per queue entry.
local loggedSkips = {}

local function logLevelSkips(quest, range, skipped)
    if #skipped == 0 then
        return
    end
    table.sort(skipped)
    local text = string.format("quest finder: left out for %s, level outside %d-%d: %s", quest.title,
        range.min, range.max, table.concat(skipped, ", "))
    if not loggedSkips[text] then
        loggedSkips[text] = true
        Log.debug("%s", text)
    end
end

-- The role a listed player gets: tank or healer while the group has none,
-- else DPS when they play it, else their own tank or healer role (questing
-- groups take any mix).
local function roleFor(roles, taken)
    for _, role in ipairs({ "T", "H" }) do
        if string.find(roles, role, 1, true) and taken[role] == 0 then
            return role
        end
    end
    for _, role in ipairs({ "D", "T", "H" }) do
        if string.find(roles, role, 1, true) then
            return role
        end
    end
end

local function takenRoles(current)
    local taken = { T = 0, H = 0, D = 0 }
    local options = ns.Roles.options(ns.Roles.withReserved(current.members, current.reserved),
        ns.Protocol.QUESTS.slots)
    local best = options[1]
    for _, option in ipairs(options) do
        if option.counts.T + option.counts.H > best.counts.T + best.counts.H then
            best = option
        end
    end
    if best then
        taken = { T = best.counts.T, H = best.counts.H, D = best.counts.D }
    end
    return taken
end

local function inParty(name)
    for _, member in ipairs(ns.Party.members() or {}) do
        if member.name == name then
            return true
        end
    end
    return false
end

-- Narrows the queue entry to the quest the party is now being built for,
-- with the invited roles reserved.
local function updateEntry(key)
    local current = entry()
    if not current then
        return
    end
    ns.QuestQueue.sync(current.members, { key })
end

-- Returns whether the whisper went out.
local function whisper(name, text)
    return ns.Whispers.sendIfAllowed(name, text)
end

-- Holds a place for a player about to be invited (by name, or as an
-- applicant to our listing) and tells them what for.
local function hold(listing, key, role, quest)
    tried[listing.name] = true
    invited[listing.name] = { role = role, at = GetTime(), key = key, class = listing.classToken }
    if not focus then
        local current = entry()
        chosen = current and { unpack(current.dungeons) } or nil
        focusJoined = false
    end
    focus = key
    local _, size = ns.QuestMatch.parse(key)
    local values = { quest = quest.title, about = ns.Quests.aboutText(quest, size), zone = quest.zone, size = size,
        level = quest.level, spec = ns.Spec.myLabel() }
    whisper(listing.name, ns.Messages.text("questInvite", ns.Quests.withLink(values, quest)))
end

local function invite(listing, key, role, quest)
    hold(listing, key, role, quest)
    ns.Invites.send(listing.name, "quests")
    Log.detail("Invited %s from the Group Finder for %s.", listing.name, quest.title)
end

local function askLeader(listing, quest)
    local role = ns.LfgPick.askRole(entry().members[1].roles, listing.remaining)
    local sent = whisper(listing.leader, ns.Messages.text("questAsk", ns.Quests.withLink({
        level = ns.Party.playerLevel(), spec = ns.Spec.myLabel(role), role = ns.Widgets.describeRolesEnglish(role),
        quest = quest.title,
    }, quest)))
    if not sent then
        return
    end
    asks:add(listing.leader, listing.id, role)
    ns.Apply.rememberAsk(listing.leader)
    ns.Whispers.expectReplies(listing.leader, 90)
    Log.detail("Asked %s, who leads a group in %s, to invite you for %s.", listing.leader, quest.zone, quest.title)
end

local function askCount()
    return asks:waiting()
end

-- Zone results that came in after an ask: a group no longer listed is over.
local function settleAsks(listings, updatedAt)
    local ended = asks:settle(updatedAt, function(leader, id)
        local listed = ns.LfgList.stillListed(id)
        for _, listing in ipairs(listings) do
            listed = listed or (not listing.solo and listing.leader == leader)
        end
        return listed
    end, ns.LfgList.isDelisted)
    for _, leader in ipairs(ended) do
        Log.detail("%s's group is no longer listed; asking another.", leader)
    end
end

-- With fresh zone results: invite listed players for the first queued quest
-- that has some, else ask a listed group in its zone.
function QuestFinder.onResults()
    local current = entry()
    local listings, updatedAt = ns.LfgList.zoneListings()
    if not current or not updatedAt or GetTime() - updatedAt > STALE then
        return
    end
    if ns.questEngine.myProposalKey or ns.questEngine.held or ns.Filler.isActive() then
        return
    end
    settleAsks(listings, updatedAt)
    -- Oldest listing first, on a copy: the list belongs to LfgList.
    local byAge = {}
    for i, listing in ipairs(listings) do
        byAge[i] = listing
    end
    table.sort(byAge, function(a, b)
        return (a.age or 0) > (b.age or 0)
    end)
    listings = byAge
    local keys = focus and { focus } or current.dungeons
    -- Joining (not leading) and still alone: first ask the leader of a group
    -- listed for one of the quests, one at a time; only when there is no
    -- group left to ask does the player start a group of their own.
    local joining = ns.Features.apply() and not ns.charDb.wantsLeadQuests and #current.members == 1
        and next(invited) == nil
    if joining then
        if askCount() >= MAX_ASKS then
            return
        end
        for _, key in ipairs(keys) do
            local quest = questFor(key)
            local _, size = ns.QuestMatch.parse(key)
            local groups, skipped = {}, {}
            local range = quest and levelRange(quest)
            for _, listing in ipairs(quest and listings or {}) do
                if not listing.solo and hasZone(listing, quest.zone) and not asks:find(listing.leader)
                    and not ns.Apply.recentlyAsked(listing.leader) and (listing.members or 1) < size then
                    if ns.Levels.fits(range, listing.level) then
                        groups[#groups + 1] = listing
                    else
                        skipped[#skipped + 1] = string.format("%s %s", listing.leader, tostring(listing.level))
                    end
                end
            end
            if quest then
                logLevelSkips(quest, range, skipped)
            end
            -- Recent listings first, then the fullest, then the newest.
            table.sort(groups, function(a, b)
                local oldA, oldB = ns.LfgPick.isOld(a), ns.LfgPick.isOld(b)
                if oldA ~= oldB then
                    return oldB
                end
                if (a.members or 1) ~= (b.members or 1) then
                    return (a.members or 1) > (b.members or 1)
                end
                return (a.age or 0) < (b.age or 0)
            end)
            if groups[1] then
                askLeader(groups[1], quest)
                return
            end
        end
    end
    for _, key in ipairs(keys) do
        local quest = questFor(key)
        local _, size = ns.QuestMatch.parse(key)
        local open = quest and size - #current.members - #(current.reserved or "") or 0
        -- Without the quest nobody in the party could share it: only a group
        -- that is listed for its zone is asked (above).
        if open > 0 and current.lacking and current.lacking[key] then
            Log.debug("no Group Finder invites for %s: not in the quest log, nobody could share it", key)
            open = 0
        end
        if not IsInRaid() then
            -- Invites we stopped waiting for still hold a place in WoW.
            local free = PARTY_SIZE - (IsInGroup() and math.max(1, GetNumGroupMembers() or 1) or 1)
                - math.max(#(current.reserved or ""), ns.Invites.held())
            open = math.min(open, free)
        end
        if open > 0 then
            local taken = takenRoles(current)
            local picked, skipped, otherClass = 0, {}, {}
            local range = levelRange(quest)
            local wishes = ns.QuestCompose.isBuilder()
            for _, listing in ipairs(ns.Features.fill() and listings or {}) do
                local candidate = listing.solo and hasZone(listing, quest.zone) and not tried[listing.name]
                    and listing.name ~= ns.selfName and not inParty(listing.name)
                local fits = candidate and ns.Levels.fits(range, listing.level)
                if candidate and not fits then
                    skipped[#skipped + 1] = string.format("%s %s", listing.name, tostring(listing.level))
                end
                -- The leader's class wishes for the places still open.
                if fits and picked < open and wishes
                    and not ns.QuestCompose.allowsNext(listing.classToken) then
                    fits = false
                    otherClass[#otherClass + 1] = string.format("%s %s", listing.name, tostring(listing.classToken))
                end
                local role = fits and roleFor(listing.roles, taken)
                if role and picked < open then
                    taken[role] = taken[role] + 1
                    picked = picked + 1
                    invite(listing, key, role, quest)
                end
            end
            logLevelSkips(quest, range, skipped)
            if #otherClass > 0 then
                Log.debug("questing: not a class you chose for %s: %s", quest.title, table.concat(otherClass, ", "))
            end
            if picked > 0 then
                updateEntry(key)
                return
            end
        end
    end
end

-- From a key press (KeySearch) or click: searches the zones of the queued
-- quests when their results are older than the dungeon results.
function QuestFinder.searchIfUseful(interval)
    if not ns.Features.fill() and not ns.Features.apply() then
        return false
    end
    local current = entry()
    if not current or ns.LfgList.secondsSinceZoneSearch() < math.max(interval, STALE) then
        return false
    end
    local dungeonAge = ns.LfgList.secondsSinceSearch()
    if ns.Filler.isActive() and ns.LfgList.secondsSinceZoneSearch() < dungeonAge then
        return false
    end
    return ns.LfgList.searchZones(zonesOf(focus and { focus } or current.dungeons))
end

function QuestFinder.searchNow()
    local current = entry()
    if current and (ns.Features.fill() or ns.Features.apply()) then
        ns.LfgList.searchZones(zonesOf(current.dungeons))
    end
end

-- The roles a player who whispers about our listing can still get, as
-- letters ("HD": the healer place and DPS places are free), or "".
function QuestFinder.openRoles()
    local current = entry()
    local key = current and (focus or current.dungeons[1])
    local _, size = ns.QuestMatch.parse(key or "")
    if not size then
        return ""
    end
    if size - #current.members - #(current.reserved or "") <= 0 then
        return ""
    end
    local taken = takenRoles(current)
    return (taken.T == 0 and "T" or "") .. (taken.H == 0 and "H" or "") .. "D"
end

-- A player who applied to our questing listing ({ name, roles, classToken,
-- level }): the role they get when they fit like a listed player (a place
-- open, the quest's level, the leader's class wishes), with their place
-- held and the whisper sent; the caller invites them (InviteApplicant).
-- Else nil, and why is logged.
function QuestFinder.takeApplicant(applicant)
    local current = entry()
    local key = current and (focus or current.dungeons[1])
    local quest = key and questFor(key)
    if not quest or invited[applicant.name] or inParty(applicant.name) then
        return nil
    end
    local _, size = ns.QuestMatch.parse(key)
    local why
    local range = levelRange(quest)
    if size - #current.members - #(current.reserved or "") <= 0 then
        why = "no place open"
    elseif current.lacking and current.lacking[key] then
        why = "nobody in the party has the quest to share"
    elseif not ns.Levels.fits(range, applicant.level) then
        why = string.format("level %s outside %d-%d", tostring(applicant.level), range.min, range.max)
    elseif ns.QuestCompose.isBuilder() and not ns.QuestCompose.allowsNext(applicant.classToken) then
        why = string.format("%s is not a class you chose", tostring(applicant.classToken))
    end
    local role = not why and roleFor(applicant.roles, takenRoles(current))
    if not role then
        local text = string.format("questing: applicant %s not invited for %s: %s", applicant.name, quest.title,
            why or "no role")
        if not loggedSkips[text] then
            loggedSkips[text] = true
            Log.debug("%s", text)
        end
        return nil
    end
    hold(applicant, key, role, quest)
    updateEntry(key)
    return role, quest
end

-- Invites a player who whispered about our listing, like a listed player.
function QuestFinder.inviteWhisperer(name, role)
    local current = entry()
    local key = current and (focus or current.dungeons[1])
    local quest = key and questFor(key)
    if not quest or invited[name] or inParty(name) then
        return false
    end
    invite({ name = name }, key, role, quest)
    updateEntry(key)
    return true
end

-- { activity, name } for the group's own Group Finder listing, or nil.
function QuestFinder.listing()
    local current = entry()
    if not current then
        return nil
    end
    local quest = questFor(focus or current.dungeons[1])
    local activity = quest and ns.LfgList.zoneActivity(quest.zone)
    if not activity then
        return nil
    end
    return { activity = activity, name = quest.title .. " (" .. quest.zone .. ")" }
end

-- Invited players who are in the party now: { [name] = role }. They stop
-- being pending, so the queue entry can take them as members.
function QuestFinder.takeJoined()
    local joined = {}
    for name, pending in pairs(invited) do
        if inParty(name) then
            joined[name] = pending.role
            invited[name] = nil
            focusJoined = true
        end
    end
    return joined
end

function QuestFinder.isInvited(name)
    return invited[name] ~= nil
end

function QuestFinder.pendingRoles()
    return pendingRoles()
end

-- The players invited and not in the party yet: { { name, class } }, the
-- class nil where not known.
function QuestFinder.coming()
    local list = {}
    for name, pending in pairs(invited) do
        list[#list + 1] = { name = name, class = pending.class }
    end
    return list
end

function QuestFinder.focus()
    return focus
end

-- A click on "Request to join" on a listed questing group in Who is looking:
-- asks its leader to invite the player, naming a wanted quest in its zone.
function QuestFinder.request(listing, roles, wanted)
    if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        Log.info("WoW blocks whispers right now (a boss fight?); try again in a moment.")
        return
    end
    local keys = {}
    for key in pairs(wanted or {}) do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    local subject, asked
    for _, key in ipairs(keys) do
        local quest = questFor(key)
        if quest and hasZone(listing, quest.zone) then
            subject, asked = quest.title, quest
            break
        end
    end
    subject = subject or (listing.zones and listing.zones[1]) or "your group"
    local role = ns.LfgPick.askRole(roles or "D", listing.remaining)
    local values = { level = ns.Party.playerLevel(), spec = ns.Spec.myLabel(role),
        role = ns.Widgets.describeRolesEnglish(role), quest = subject }
    local sent = whisper(listing.leader, ns.Messages.text("questAsk",
        asked and ns.Quests.withLink(values, asked) or values))
    if not sent then
        Log.debug("asking %s failed: the whisper did not go out", listing.leader)
        return
    end
    asks:add(listing.leader, listing.id, role, true)
    Log.info("Asked %s to invite you for %s.", listing.leader, subject)
end

function QuestFinder.wasAsked(leader)
    return asks:find(leader) ~= nil
end

-- A whisper from a leader we asked: a clear no moves on to the next group,
-- a clear yes holds off asking others while the invite comes.
function QuestFinder.onWhisper(text, sender)
    local ask
    ask, sender = asks:get(sender)
    if not ask or ask.over then
        return
    end
    local ok, answer = pcall(ns.Replies.classify, text)
    if not ok then
        return
    end
    Log.detail("%s answered: \"%s\" (%s)", sender, text, answer or "unclear")
    asks:answer(sender, answer)
    if answer == "no" then
        Log.detail("%s can't take you; asking another group.", sender)
        QuestFinder.onResults()
        return
    end
    if ns.Replies.isQuestion(text) and asks:firstQuestion(sender) then
        ns.Apply.answerQuestion(sender, ask.role)
    end
end

function QuestFinder.reset()
    invited, tried, focus, chosen, focusJoined, loggedSkips = {}, {}, nil, nil, nil, {}
    asks:keepRequests(REQUEST_KEPT)
end

-- For the status: { invited = n, asked = n }.
function QuestFinder.summary()
    local count = 0
    for _ in pairs(invited) do
        count = count + 1
    end
    return { invited = count, asked = askCount() }
end

-- An invite ended without the player joining: their place goes to someone
-- else at once, from the results there are; with every invite over and
-- nobody joined, the quests queued for before come back.
local function placeFreed()
    local current = entry()
    if not current or not focus then
        return
    end
    if next(invited) == nil and not focusJoined and chosen then
        focus = nil
        ns.QuestQueue.sync(current.members, chosen)
        chosen = nil
    else
        updateEntry(focus)
    end
    QuestFinder.onResults()
end

function QuestFinder.tick()
    if not entry() then
        if next(invited) or next(tried) or focus then
            QuestFinder.reset()
        else
            asks:keepRequests(REQUEST_KEPT)
        end
        return
    end
    local expired = false
    for name, pending in pairs(invited) do
        if GetTime() - pending.at > INVITE_TIMEOUT and not inParty(name) then
            invited[name] = nil
            expired = true
            Log.detail("%s did not answer the invite; inviting someone else.", name)
        end
    end
    if expired then
        placeFreed()
    end
end

-- "X declines your group invitation." (also what WoW says when an invite
-- runs out unanswered) or a like refusal for a player we invited.
local function onSystem(text)
    local declined = ns.Filler.declinedName(text)
    local name = declined and ns.Whispers.find(invited, declined)
    if not name then
        return
    end
    invited[name] = nil
    Log.detail("%s can't join; inviting someone else.", name)
    placeFreed()
end

-- The invited players who have not joined yet, sorted, and the seconds since
-- the first of those invites went out (at most WoW's 60); nil if none.
function QuestFinder.waiting()
    local names, first = {}, nil
    for name, pending in pairs(invited) do
        if not inParty(name) then
            names[#names + 1] = name
            first = math.min(first or pending.at, pending.at)
        end
    end
    if not first then
        return nil
    end
    table.sort(names)
    return names, math.min(ns.Invites.LIFETIME, math.max(0, GetTime() - first))
end

-- An invite from a leader we asked while still looking alone is joined at
-- once, unless switched off.
function QuestFinder.onInvite(inviter, tank, healer, dps)
    local current = entry()
    local ask
    ask, inviter = asks:get(inviter)
    if not ask or ns.db.noAutoAcceptAsked or ns.Group.justAccepted() then
        return
    end
    local queuedAlone = current ~= nil and #current.members == 1 and next(invited) == nil
        and (current.reserved or "") == ""
    -- A "Request to join" the player clicked counts also when not queued.
    if not queuedAlone and not (ask.request and not current and not IsInGroup()) then
        return
    end
    local remaining
    for _, listing in ipairs((ns.LfgList.zoneListings())) do
        if not listing.solo and listing.leader == inviter then
            remaining = listing.remaining
        end
    end
    local invitedRoles = ns.LfgPick.inviteRoles(tank == true, healer == true, dps == true)
    local role = ask.role
    if not role or (invitedRoles and invitedRoles[role] == 0) then
        role = ns.LfgPick.joinRole(current and current.members[1].roles or ask.role or "D",
            remaining or invitedRoles)
    end
    if ns.Group.acceptInvite(role) then
        ns.Whispers.stopQuiet(inviter)
        Log.info("Questing group found: you're the %s.", ns.Widgets.roleName(role) or "?")
        Log.detail("Joined %s's group.", inviter)
    end
end

-- WoW turned the invite down, the party being full: that player was not
-- invited after all and may be picked again.
local function onRefused(name)
    if invited[name] then
        invited[name] = nil
        tried[name] = nil
        if focus then
            updateEntry(focus)
        end
    end
end

-- A /reload keeps the invites still out (their ages: GetTime is not kept over
-- a relog), who was tried and the quest the entry was narrowed to, so an
-- invitee joining after it is not taken for a stranger. Taken back with the
-- queue entry (QuestQueue.restore): without one, tick forgets it all.
local unrestored

local function persist()
    if unrestored then
        ns.charDb.questFinder = unrestored
        return
    end
    local now, out = GetTime(), {}
    for name, pending in pairs(invited) do
        out[name] = { role = pending.role, age = now - pending.at, key = pending.key, class = pending.class }
    end
    if next(out) == nil and not focus then
        ns.charDb.questFinder = nil
        return
    end
    ns.charDb.questFinder = { invited = out, tried = tried, focus = focus, chosen = chosen,
        focusJoined = focusJoined, savedAt = GetServerTime() }
end

function QuestFinder.restore()
    local saved = unrestored
    unrestored = nil
    if type(saved) ~= "table" then
        return
    end
    local away = math.max(0, GetServerTime() - (tonumber(saved.savedAt) or 0))
    if away > ns.Config.RESTORE_WINDOW then
        return
    end
    local now = GetTime()
    for name, pending in pairs(type(saved.invited) == "table" and saved.invited or {}) do
        local age = type(pending) == "table" and tonumber(pending.age)
        if type(name) == "string" and age and age + away < INVITE_TIMEOUT then
            invited[name] = { role = pending.role, at = now - age - away, key = pending.key, class = pending.class }
        end
    end
    tried = type(saved.tried) == "table" and saved.tried or {}
    focus = type(saved.focus) == "string" and saved.focus or nil
    chosen = type(saved.chosen) == "table" and saved.chosen or nil
    focusJoined = saved.focusJoined == true
end

function QuestFinder.init()
    unrestored = ns.charDb.questFinder
    ns.charDb.questFinder = nil
    ns.on("PLAYER_LOGOUT", persist)
    ns.Invites.onRefused("quests", onRefused)
    ns.LfgList.onUpdate(QuestFinder.onResults)
    ns.on("CHAT_MSG_WHISPER", QuestFinder.onWhisper)
    ns.on("PARTY_INVITE_REQUEST", QuestFinder.onInvite)
    ns.on("CHAT_MSG_SYSTEM", onSystem)
end

ns.QuestFinder = QuestFinder
