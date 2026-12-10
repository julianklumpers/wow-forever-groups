local _, ns = ...

local Dungeons = ns.Dungeons
local Fill = ns.Fill
local LfgPick = ns.LfgPick
local Roles = ns.Roles
local Log = ns.Log
local Widgets = ns.Widgets

-- The other direction: a solo player asks groups listed in WoW's Group Finder
-- that need one of their roles to invite them, and waits a short while for an
-- invite. Forever's Group Finder is the board-style one, without applications:
-- asking is a whisper to the leader, as its own "Send Message" does. Inviting
-- players yourself makes you a party leader at once, after which another
-- group's invite cannot be accepted, so building your own group only starts
-- when no group fits or no invite came in time.
local Apply = {}

-- One leader at a time: two invites at once would leave one leader
-- waiting for nothing. The next is asked when this one sent no invite.
local ASK_TIMEOUT = 20
-- A leader who whispered yes gets this long to send the invite, also past
-- the time we would otherwise start building our own group.
local PROMISE_WAIT = 30
-- How long an asked leader's whispers stay out of the chat.
local REPLY_QUIET = 90
-- How long a player looks for a group to join before building their own:
-- a DPS player's own group still needs a tank and a healer, so they wait
-- longer. Groups listed in the meantime are asked too.
local JOIN_WINDOW = 60
local JOIN_WINDOW_DPS = 120
local ASK_SPACING = 2
local INVITE_VALID = 60
-- The Find group click searches a moment before the first tick sees us
-- seeking; that search still counts as fresh.
local SEARCH_SLACK = 2
-- How long a request the player clicked (Who is looking) is remembered, so
-- the leader's invite is recognised.
local REQUEST_KEPT = 300

local asks = {}
local nextPick
-- A leader asked automatically is not asked again for a while, also in a
-- later queue or after a reload: longer after a clear no than when they did
-- not answer, as they may have missed the whisper.
local ASKED_COOLDOWN = 5 * 60
local REFUSED_COOLDOWN = 15 * 60
local seekingSince
local seekingStartedAt
local seekingLogged
local lastAskAt = -math.huge
-- Building our own group was found to suit better than any listed group.
local buildChosen

-- Group Finder results from a search made after this search started; older
-- ones may be for other dungeons or about groups that have filled since,
-- and ones from before a language was added lack that language's groups.
local function freshResults()
    local _, updatedAt = ns.LfgList.listings()
    return updatedAt ~= nil and seekingStartedAt ~= nil and updatedAt >= seekingStartedAt
        and updatedAt >= ns.LfgList.languagesChangedAt()
end

-- The automatic asks; the player's own requests (Who is looking) do not
-- count against them.
local function askCount()
    local count = 0
    for _, a in pairs(asks) do
        if not a.request then
            count = count + 1
        end
    end
    return count
end

-- A leader who said yes and has not invited yet.
local function promised()
    for _, a in pairs(asks) do
        if a.yesAt and not a.over and GetServerTime() - a.yesAt < PROMISE_WAIT then
            return true
        end
    end
    return false
end

-- An automatic ask still waiting for its invite: not refused, not gone.
local function waitingForInvite()
    for _, a in pairs(asks) do
        if not a.request and not a.over and GetServerTime() - a.at < ASK_TIMEOUT then
            return true
        end
    end
    return promised()
end

-- Results that came in after an ask tell whether its group still has a
-- place for us: gone from the Group Finder or full, the ask is over.
local function settleAsks(roles)
    local _, updatedAt = ns.LfgList.listings()
    for leader, a in pairs(asks) do
        local news = (updatedAt and a.askedAt and updatedAt > a.askedAt) or ns.LfgList.isDelisted(a.listingId)
        if not a.over and not a.invitedAt and not a.yesAt and news then
            local found
            for _, group in ipairs(ns.LfgChat.merge(ns.LfgList.groups(), "dungeons", true)) do
                if group.leader == leader then
                    found = group
                end
            end
            local room = false
            for role in string.gmatch(found and roles or "", ".") do
                room = room or (found.remaining[role] or 0) > 0
            end
            if not found and ns.LfgList.stillListed(a.listingId) then
                room = true
            end
            if not room then
                a.over = true
                Log.detail("%s's group %s; asking another.", leader, found and "is full" or "is no longer listed")
            end
        end
    end
end

local function invitedBy()
    for leader, a in pairs(asks) do
        if a.invitedAt then
            return leader, a
        end
    end
end

-- A listed group's members as far as WoW tells them (memberInfo), else its
-- leader: { classToken, role, level, area } each.
local function membersOf(group)
    if group.memberInfo and #group.memberInfo > 0 then
        return group.memberInfo
    end
    return { { classToken = group.classToken, level = group.level, area = group.area } }
end

-- Zones between a listed group's furthest member and the dungeon
-- (wow/zonemap.lua): everyone waits for that one. nil when no member's zone
-- is known.
function Apply.groupSteps(group, dungeon)
    local worst
    for _, member in ipairs(membersOf(group)) do
        local steps, most = ns.ZoneMap.areaDistance(dungeon, member.area)
        if most ~= nil then
            worst = math.max(worst or 0, ns.Zones.rank(steps, most))
        end
    end
    return worst
end

local function rangeOf(id)
    local dungeon = Dungeons.get(id)
    return dungeon and dungeon.min and { min = dungeon.min, max = dungeon.max } or nil
end

-- The solo players listed now who could fill places, for comparing.
local function available(entry)
    return (ns.Playstyle.filter(ns.LfgList.listings(), entry.playstyle))
end

-- Scores are worked out once per Group Finder results (LfgList.version).
local scores = {}

local function remembered(key, work)
    local version = ns.LfgList.version()
    if scores.version ~= version then
        scores = { version = version }
    end
    if scores[key] == nil then
        scores[key] = work()
    end
    return scores[key]
end

-- How joining a listed group would turn out (Fill.score), from who is
-- available now: its places left after the player (role), filled from the
-- solo players listed for the dungeon; its members and the player for the
-- walk to the dungeon and the levels.
function Apply.groupScore(entry, group, dungeon, role)
    local avoid, levels = {}, { ns.Party.playerLevel() }
    local steps = Apply.groupSteps(group, dungeon)
    local mine = ns.Filler.groupSteps(dungeon)
    if mine then
        steps = math.max(steps or 0, mine)
    end
    local myClass = ns.Party.playerClass()
    if myClass then
        Fill.addClass(avoid, myClass, role)
    end
    for _, member in ipairs(membersOf(group)) do
        if member.classToken then
            Fill.addClass(avoid, member.classToken, member.role)
        end
        levels[#levels + 1] = member.level
    end
    local missing = ""
    for _, letter in ipairs({ "T", "H", "D" }) do
        local open = (group.remaining[letter] or 0) - (letter == role and 1 or 0)
        missing = missing .. string.rep(letter, math.max(0, open))
    end
    return Fill.plan(available(entry), {
        missing = missing, dungeons = { dungeon }, ranges = { [dungeon] = rangeOf(dungeon) },
        exclude = { [ns.selfName] = true, [group.leader] = true }, avoid = avoid, steps = ns.Filler.zoneSteps,
        groupSteps = function()
            return steps
        end, groupLevels = levels,
    }).score
end

-- How building our own group would turn out (Fill.score of the dungeon that
-- suits best), from who is available now.
function Apply.buildScore(entry)
    local missing, assignment = ns.Filler.missingFor(Roles.withReserved(entry.members, entry.reserved))
    if not missing then
        return nil
    end
    local avoid = {}
    local myClass = ns.Party.playerClass()
    if myClass then
        Fill.addClass(avoid, myClass, assignment[1])
    end
    local ranges = {}
    for _, id in ipairs(entry.dungeons) do
        ranges[id] = rangeOf(id)
    end
    return Fill.plan(available(entry), {
        missing = missing, dungeons = entry.dungeons, ranges = ranges, exclude = { [ns.selfName] = true },
        levels = ns.PartyLevels.rules("dungeons"), avoid = avoid, steps = ns.Filler.zoneSteps,
        groupSteps = ns.Filler.groupSteps, groupLevels = ns.Filler.groupLevels(),
    }).score
end

local function joinWindow(entry)
    local roles = entry and entry.members[1] and entry.members[1].roles or ""
    return roles:find("[TH]") and JOIN_WINDOW or JOIN_WINDOW_DPS
end

-- The next listed group to ask, or nil when none is left or building our
-- own group suits clearly better than the best of them (Fill.clearlyBetter:
-- otherwise the group is asked, as the player chose to join one); then true
-- as the second value.
function nextPick(entry)
    local wanted, exclude = {}, {}
    for _, id in ipairs(entry.dungeons) do
        wanted[id] = true
    end
    local groups = ns.Playstyle.filter(ns.LfgChat.merge(ns.LfgList.groups(), "dungeons", true), entry.playstyle)
    for _, group in ipairs(groups) do
        if Apply.recentlyAsked(group.leader) or asks[group.leader] then
            exclude[group.id] = true
        end
    end
    local pick = LfgPick.groupsToApply(groups, {
        roles = entry.members[1].roles, dungeons = wanted, exclude = exclude, max = 1, steps = Apply.groupSteps,
        score = function(group, dungeon, role)
            return remembered(table.concat({ "group", group.id, dungeon, role, entry.playstyle or "" }, ":"),
                function()
                    return Apply.groupScore(entry, group, dungeon, role)
                end)
        end,
    })[1]
    if not pick then
        return nil
    end
    local build = remembered(table.concat({ "build", table.concat(entry.dungeons, ","), #entry.members,
        entry.reserved or "", entry.members[1].roles, entry.playstyle or "" }, ":"), function()
        return Apply.buildScore(entry) or false
    end) or nil
    if build and Fill.clearlyBetter(build, pick.score) then
        if not buildChosen then
            buildChosen = true
            Log.detail("Building your own group: it suits better than asking %s (%s; asking: %s).", pick.leader,
                ns.Filler.describeScore(build), ns.Filler.describeScore(pick.score))
        end
        return nil, true
    end
    return pick
end

-- A solo player in the queue who is not building a group yet. A player who
-- would like to lead never asks other groups.
function Apply.isSeeker()
    if not ns.Features.apply() or ns.charDb.wantsLead or not ns.Messages.isOn("applyAsk") then
        return false
    end
    local entry = ns.engine and ns.engine.myEntry
    return entry ~= nil and #entry.members == 1 and (entry.reserved or "") == "" and not IsInGroup()
        and not ns.Filler.isActive()
end

-- True once building our own group should take over: the join window is
-- over without an invite, or building suits clearly better than every group
-- left to ask.
function Apply.wantsToBuild()
    if not Apply.isSeeker() then
        return true
    end
    if invitedBy() then
        return false
    end
    if promised() then
        return false
    end
    local entry = ns.engine.myEntry
    if seekingSince ~= nil and GetServerTime() - seekingSince >= joinWindow(entry) then
        return true
    end
    if not freshResults() or GetTime() - lastAskAt < ASK_SPACING then
        return false
    end
    local pick, build = nextPick(entry)
    if pick or (not build and ns.Config.WAIT_FOR_NEW_GROUPS) then
        return false
    end
    -- Building suits better (or no group to wait for): once every leader
    -- asked has clearly ended it (a no, a full or delisted group); one who
    -- did not answer may still invite.
    for _, a in pairs(asks) do
        if not a.request and not a.over then
            return false
        end
    end
    return true
end

function Apply.reset()
    asks = {}
    seekingSince, seekingStartedAt, buildChosen, seekingLogged = nil, nil, nil, nil
end

local function dropAutomaticAsks()
    for leader, a in pairs(asks) do
        if not a.request or GetServerTime() - a.at > REQUEST_KEPT then
            asks[leader] = nil
        end
    end
end

-- Out of the queue: the automatic asks end, the player's own requests stay
-- for a while.
function Apply.stopSeeking()
    dropAutomaticAsks()
    seekingSince, seekingStartedAt, buildChosen, seekingLogged = nil, nil, nil, nil
end

local function askText(pick)
    local roles, letters = {}, ""
    for _, role in ipairs({ "T", "H", "D" }) do
        if (role == "T" and pick.tank) or (role == "H" and pick.healer) or (role == "D" and pick.dps) then
            roles[#roles + 1] = Widgets.ROLE_NAMES[role]
            letters = letters .. role
        end
    end
    return ns.Messages.text("applyAsk", {
        level = ns.Party.playerLevel(), spec = ns.Spec.myLabel(letters), role = table.concat(roles, "/"),
        dungeon = Dungeons.englishName(pick.dungeon),
    })
end

local ask

-- A click on "Request to join" in Who is looking: asks the leader of a listed
-- group to invite the player (roles: the player's letters), for a dungeon both
-- look for. The invite is then followed like any ask.
function Apply.request(listing, roles, dungeon)
    if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        Log.info("WoW blocks whispers right now (a boss fight?); try again in a moment.")
        return
    end
    local role = LfgPick.askRole(roles, listing.remaining)
    ask({ leader = listing.leader, dungeon = dungeon, request = true, role = role,
        tank = role == "T", healer = role == "H", dps = role == "D" })
end

function ask(pick)
    lastAskAt = GetTime()
    if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        return
    end
    local text = askText(pick)
    if not text then
        return
    end
    local ok, err = ns.Whispers.send(pick.leader, text)
    if not ok then
        Log.debug("asking %s failed: %s", pick.leader, tostring(err))
        return
    end
    if not pick.request then
        Apply.rememberAsk(pick.leader)
        ns.Whispers.expectReplies(pick.leader, REPLY_QUIET)
    end
    asks[pick.leader] = { dungeon = pick.dungeon, at = GetServerTime(), askedAt = GetTime(), request = pick.request,
        listingId = pick.id, role = pick.role }
    -- The player's own "Request to join" says it was sent; automatic asks don't.
    local say = pick.request and Log.info or Log.detail
    say("Asked %s to invite you for %s.", pick.leader, Dungeons.name(pick.dungeon))
end

-- Follows an invite from a leader we asked: joined, or expired.
local function followInvite()
    local leader, invited = invitedBy()
    if not leader then
        return false
    end
    if IsInGroup() and not UnitIsGroupLeader("player") then
        ns.Whispers.stopQuiet(leader)
        Log.detail("You joined %s's group for %s.", leader, Dungeons.name(invited.dungeon))
        Apply.reset()
        ns.Filler.stop(true)
        if ns.engine and ns.engine.myEntry then
            ns.engine:leave()
        end
        ns.GroupView.track(invited.dungeon)
    elseif GetServerTime() - invited.invitedAt > INVITE_VALID then
        asks[leader] = nil
    end
    return true
end

function Apply.tick()
    if followInvite() then
        return
    end
    if not Apply.isSeeker() then
        Apply.stopSeeking()
        return
    end
    seekingSince = seekingSince or GetServerTime()
    seekingStartedAt = seekingStartedAt or GetTime() - SEARCH_SLACK
    if ns.Features.fill() and GetServerTime() - seekingSince >= joinWindow(ns.engine.myEntry) and not promised() then
        if askCount() > 0 then
            Log.detail("No invite from the groups you asked; building your own group now.")
        elseif not seekingLogged then
            seekingLogged = true
            Log.detail("No group to join within %d s; building your own group now.", joinWindow(ns.engine.myEntry))
        end
        dropAutomaticAsks()
        return
    end
    local entry = ns.engine.myEntry
    settleAsks(entry.members[1].roles)
    -- A leader who neither invited nor said yes in time: said once, then the
    -- next group is asked.
    local now = GetServerTime()
    for leader, a in pairs(asks) do
        if not a.request and not a.over and not a.yesAt and not a.invitedAt and not a.silenceLogged
            and now - a.at >= ASK_TIMEOUT then
            a.silenceLogged = true
            Log.detail("No invite or answer from %s within %d s; asking another group.", leader, ASK_TIMEOUT)
        end
    end
    if waitingForInvite() or GetTime() - lastAskAt < ASK_SPACING or ns.Queues.anyProposalOpen()
        or not freshResults() then
        return
    end
    local pick = nextPick(entry)
    if pick then
        ask(pick)
    end
end

-- The role to join an asked group with: DPS while it has a DPS place, else
-- tank, else healer, of the roles the player plays. The open places come
-- from the group's listing, else from the invite (the roles it asks for).
local function joinRole(inviter, tank, healer, dps)
    local entry = ns.engine and ns.engine.myEntry
    local roles = entry and #entry.members == 1 and entry.members[1].roles or ns.charDb.lastRoles
    local remaining
    for _, group in ipairs(ns.LfgList.groups()) do
        if group.leader == inviter then
            remaining = group.remaining
        end
    end
    return LfgPick.joinRole(roles, remaining or LfgPick.inviteRoles(tank, healer, dps))
end

-- The role the player offered, unless the invite asks for other roles.
local function offeredRole(a, tank, healer, dps)
    local invited = LfgPick.inviteRoles(tank, healer, dps)
    if a.role and (not invited or invited[a.role] > 0) then
        return a.role
    end
    return nil
end

-- An invite from a leader we asked is joined at once, while still looking
-- (or for a request the player clicked), unless switched off; with the role
-- the player offered.
local function onInviteRequest(inviter, tank, healer, dps)
    inviter = ns.Whispers.find(asks, inviter)
    local a = inviter and asks[inviter]
    if not a and next(asks) then
        local names = {}
        for leader in pairs(asks) do
            names[#names + 1] = leader
        end
        table.sort(names)
        Log.debug("the invite is from none of the leaders you asked (%s)", table.concat(names, ", "))
    end
    if not a or ns.Group.justAccepted() then
        return
    end
    a.invitedAt = GetServerTime()
    local role = offeredRole(a, tank == true, healer == true, dps == true)
        or joinRole(inviter, tank == true, healer == true, dps == true)
    if not ns.db.noAutoAcceptAsked and (a.request or Apply.isSeeker()) and ns.Group.acceptInvite(role) then
        ns.Whispers.stopQuiet(inviter)
        Log.info("Group found for %s: you're the %s.", Dungeons.name(a.dungeon), Widgets.roleName(role) or "?")
        Log.detail("Joined %s's group.", inviter)
        return
    end
    Log.info("%s invited you for %s. Accept the invite!", inviter, Dungeons.name(a.dungeon))
    ns.Notify.attention()
    ns.Status.refresh()
end

local function remember(key, cooldown, leader)
    ns.charDb[key] = ns.charDb[key] or {}
    local now = GetServerTime()
    for name, at in pairs(ns.charDb[key]) do
        if now - at >= cooldown then
            ns.charDb[key][name] = nil
        end
    end
    ns.charDb[key][leader] = now
end

function Apply.rememberAsk(leader)
    remember("askedLeaders", ASKED_COOLDOWN, leader)
end

-- A leader who answered an ask with a clear no.
function Apply.rememberRefusal(leader)
    remember("refusedLeaders", REFUSED_COOLDOWN, leader)
end

function Apply.recentlyAsked(leader)
    local asked = ns.charDb.askedLeaders and ns.charDb.askedLeaders[leader]
    local refused = ns.charDb.refusedLeaders and ns.charDb.refusedLeaders[leader]
    local now = GetServerTime()
    return (asked ~= nil and now - asked < ASKED_COOLDOWN) or (refused ~= nil and now - refused < REFUSED_COOLDOWN)
end

-- For the status bar: { invitedBy = leader, dungeon } or { asked = n, left =
-- seconds until building our own group }, or nil.
function Apply.summary()
    local leader, invited = invitedBy()
    if leader then
        return { invitedBy = leader, dungeon = invited.dungeon }
    end
    local count = askCount()
    if count > 0 and seekingSince then
        local window = joinWindow(ns.engine and ns.engine.myEntry)
        return { asked = count, left = math.max(0, window - (GetServerTime() - seekingSince)) }
    end
    return nil
end

-- The group being asked for an invite right now, for the window:
-- { leader, role, dungeon, listingId }, or nil. An invite that came in
-- counts, as does a yes still waiting for its invite and a "Request to join".
function Apply.current()
    local leader, invited = invitedBy()
    if leader then
        return { leader = leader, role = invited.role, dungeon = invited.dungeon, listingId = invited.listingId }
    end
    local now, best, bestAt = GetServerTime(), nil, nil
    for name, a in pairs(asks) do
        local live = not a.over and (now - a.at < ASK_TIMEOUT
            or (a.yesAt and now - a.yesAt < PROMISE_WAIT))
        if live and (not bestAt or a.at > bestAt) then
            best, bestAt = name, a.at
        end
    end
    local a = best and asks[best]
    return a and { leader = best, role = a.role, dungeon = a.dungeon, listingId = a.listingId } or nil
end

-- A whisper from a leader we asked: a clear no moves on to the next group
-- at once, a clear yes holds off asking others while the invite comes.
-- A question from an asked leader ("lvl?", "what spec?") gets the player's
-- level, spec and role, as unseen as the question. role: the one role the
-- quest or battleground ask offered; a dungeon ask's is known here.
function Apply.answerQuestion(leader, role)
    local entry = ns.engine and ns.engine.myEntry
    local roles = role or (asks[leader] and asks[leader].role) or (entry and entry.members[1].roles)
        or ns.charDb.lastRoles or ""
    local text = ns.Messages.text("askAnswer", {
        level = ns.Party.playerLevel(), spec = ns.Spec.myLabel(roles) or "", role = Widgets.describeRolesEnglish(roles),
    })
    if text and not (C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown()) then
        ns.Whispers.send(leader, text)
        Log.detail("Answered %s's question: %s", leader, text)
    end
end

function Apply.wasAsked(name)
    return ns.Whispers.find(asks, name) ~= nil
end

function Apply.onWhisper(text, sender)
    local key = ns.Whispers.find(asks, sender)
    local a = key and asks[key]
    if not a or a.over or a.invitedAt then
        return
    end
    local ok, answer = pcall(ns.Replies.classify, text)
    if not ok then
        return
    end
    Log.detail("%s answered: \"%s\" (%s)", key, text, answer or "unclear")
    if answer == "no" then
        a.over = true
        if not a.request then
            Apply.rememberRefusal(key)
        end
        Log.detail("%s can't take you; asking another group.", key)
        return
    end
    if answer == "yes" then
        a.yesAt = GetServerTime()
    end
    if not a.request and not a.answered and ns.Replies.isQuestion(text) then
        a.answered = true
        Apply.answerQuestion(key)
    end
end

function Apply.init()
    ns.on("PARTY_INVITE_REQUEST", onInviteRequest)
    ns.on("CHAT_MSG_WHISPER", Apply.onWhisper)
end

ns.Apply = Apply
