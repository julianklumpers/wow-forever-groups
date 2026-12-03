local _, ns = ...

local Protocol = ns.Protocol
local Outbox = ns.Outbox
local Log = ns.Log

local Comm = {}

Comm.PREFIX = "ForeverGroups"

-- The channel's name and password are put together here, so neither stands
-- as plain text in the files. That keeps out a curious /join; whoever reads
-- the code can still work them out. Every version keeps the same two.
local function unscramble(codes, seed)
    local chars, key = {}, seed
    for i, code in ipairs(codes) do
        chars[i] = string.char((code - key) % 256)
        key = (key * 73 + 41) % 251
    end
    return table.concat(chars)
end

Comm.CHANNEL = unscramble({ 13, 67, 145, 49, 163, 234, 169, 100, 100, 118, 219, 3 }, 157)
local PASSWORD = unscramble({ 166, 90, 21, 76, 40, 106, 113, 140, 195, 159, 225, 110, 76, 227, 50, 221, 53, 115,
    146, 198 }, 89)
local OLD_CHANNELS = { "ForeverGroupsNet", "DungeonQueueNet" }
-- Older versions listen only there; told that a newer one runs, they show their
-- own update warning (once two players have said so).
local OLD_ANNOUNCE = "ForeverGroupsNet"
local OLD_STAY = 5
local OLD_LATE = 30

local JOIN_DELAY = 5
local JOIN_POLL_ATTEMPTS = 15
local RETRY_WAITS = { 30, 60, 120, 300 }
local HANDSHAKE_RETRY = 10
local HANDSHAKE_ATTEMPTS = 5
local RECENT_EVENTS = 10
-- Every message we put on the channel comes back to us, normally within a
-- second. One that has not after ECHO_WAIT gets a second one after it; when
-- that one does not come back either, the channel is dead for us. Kept short:
-- until then the player misses proposals, and spoils them for the others.
local ECHO_WAIT = 8
local ECHO_CHECK = 2
local RECOVER_WAITS = { 10, 120, 300 }
local GROUP_PROBE_DELAY = 3
-- An echo this late is journaled (at most once a minute): how close a
-- laggy channel comes to the 2 x ECHO_WAIT that counts as dead.
local SLOW_ECHO = 3
local SLOW_NOTE_EVERY = 60

-- Seen on Forever (2026-11-29): a group invite can move the invited player to
-- the leader's server ("the world around you was refreshed"). From then on
-- the channel delivers nothing to or from that player, not even its own
-- messages, and no notice says so; joining again is answered with
-- INVALID_NAME or YOU_LEFT. Logging out and in fixes it, /reload does not.
local MOVED = ns.Locale.mark("WoW moved you to another server; log out to the character screen and back in "
    .. "(/reload does not help)")
local REFUSALS = ns.Locale.mark({
    WRONG_PASSWORD = "wrong password",
    BANNED = "you are banned from it",
    WRONG_FACTION = "it belongs to the other faction",
    THROTTLED = "WoW limits joining channels right now",
})
REFUSALS.INVALID_NAME = MOVED
REFUSALS.YOU_LEFT = MOVED
local NO_ANSWER = ns.Locale.mark("WoW did not answer")

local channelId
local joining = false
local failure
local attempts, failures = 0, 0
local refusal, warnedReason
-- A join warning went to the chat, so "connected again" is worth saying.
local warned = false
local connectedAt
local events = {}
local handshakeText
local handshakeAttempts = 0
local callbacks = {}
local lastSentAt
local unconfirmedSince, probedAt
local dead = false
local recoveries = 0
local deadSince, lastEchoAt, groupChangedAt, groupProbeAt
local slowNotedAt, slowEchoes = -math.huge, 0
-- Inside a battleground or arena WoW blocks joining (and maybe leaving) a
-- channel even under pcall, as ADDON_ACTION_BLOCKED (report 0.35.1). Both
-- wait until the next loading screen takes the player out.
local afterPvp, leaveAfterPvp = false, false
local dev = {}
--@do-not-package@
-- The developer copy (a symlink, tested before a release) never tells the old
-- channel about its version: that would set off update warnings for everyone.
dev.copy = true

-- Developer copy only, the packager strips it from releases: with /fg debug
-- on, the same party message (sent every few seconds) is logged once per
-- 10 minutes, so it doesn't push the rest out of the log.
local partyLogged, partyLoggedCount = {}, 0
function dev.skipPartyLog(line)
    if not (ns.db and ns.db.debug) then
        return false
    end
    local now = GetTime()
    if partyLogged[line] and now - partyLogged[line] < 600 then
        return true
    end
    if partyLoggedCount >= 200 then
        partyLogged, partyLoggedCount = {}, 0
    end
    if not partyLogged[line] then
        partyLoggedCount = partyLoggedCount + 1
    end
    partyLogged[line] = now
    return false
end
--@end-do-not-package@

local function isSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) == true
end

local function inPvp()
    local _, kind = IsInInstance()
    return kind == "pvp" or kind == "arena"
end

local function isOurChannel(name)
    return type(name) == "string" and not isSecret(name) and string.lower(name) == string.lower(Comm.CHANNEL)
end

local function remember(fmt, ...)
    local line = date("%H:%M:%S") .. " " .. string.format(fmt, ...)
    events[#events + 1] = line
    if #events > RECENT_EVENTS then
        table.remove(events, 1)
    end
    ns.ChannelLog.note(fmt, ...)
end

local function ago(at)
    return at and string.format("%d s ago", GetTime() - at) or "never"
end

local function groupText()
    if not IsInGroup() then
        return "solo"
    end
    return string.format("in a group of %d (changed %s)", GetNumGroupMembers and GetNumGroupMembers() or 0,
        ago(groupChangedAt))
end

local function result(code)
    local enum = Enum and Enum.SendAddonMessageResult or {}
    if code == true or code == nil or code == (enum.Success or 0) then
        return "ok"
    elseif code == (enum.AddonMessageThrottle or 3) or code == (enum.ChannelThrottle or 8) then
        return "throttled"
    elseif code == (enum.AddOnMessageLockdown or 11) then
        return "blocked"
    elseif code == (enum.InvalidChannel or 7) then
        channelId = nil
        Comm.join()
        return "blocked"
    elseif code == (enum.InvalidPrefix or 1) or code == (enum.InvalidMessage or 2)
        or code == (enum.InvalidChatType or 4) then
        return "error"
    end
    return "retry"
end

-- Every client announces its version every few seconds; logged, they pushed
-- everything else out of the saved log within minutes.
local function isVersionPing(text)
    local prefix = ns.Version and ns.Version.PREFIX
    return prefix ~= nil and string.sub(text, 1, #prefix) == prefix
end

-- Our proposals that reached the channel at least once: a resent copy that
-- expires in the queue does not call them off.
local proposalsOut = {}

local function transmit(text)
    if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        return "blocked"
    end
    if not channelId then
        return "blocked"
    end
    local ok, code
    if dev.dead then
        ok, code = true, 0
    else
        ok, code = pcall(C_ChatInfo.SendAddonMessage, Comm.PREFIX, text, "CHANNEL", tostring(channelId))
    end
    local outcome = ok and result(code) or "retry"
    if outcome ~= "ok" then
        Log.debug("-> %s [%s, %s]", text, outcome, ok and ("code " .. tostring(code)) or tostring(code))
    elseif not isVersionPing(text) then
        Log.debug("-> %s [%s]", text, outcome)
    end
    if outcome == "ok" then
        lastSentAt = GetServerTime()
        unconfirmedSince = unconfirmedSince or GetTime()
        local proposal = string.match(text, "^(%a%d+|P|%d+)|")
        if proposal then
            proposalsOut[proposal] = true
        end
    end
    return outcome
end

-- Whether a message could go on the channel now (joined, no lockdown).
function Comm.canSend()
    return channelId ~= nil and not (C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown())
end

-- When this client last put a message on the channel (server time), or nil.
function Comm.lastSent()
    return lastSentAt
end

-- P shares A's priority so a matchmaker's own answer never overtakes its proposal.
local PRIORITY = { A = Outbox.HIGH, P = Outbox.HIGH, L = Outbox.NORMAL, Q = Outbox.LOW, S = Outbox.LOW }
-- How long a message may wait in the queue before it is worthless: a
-- proposal must reach its members before they count as gone (10 s), an
-- answer before the proposal ends, a keep-alive before the next one.
local TTL = { P = 8, A = 30, K = 10 }

-- The dungeon (v2|) and questing (q1|) queues each have their own heartbeat.
function Comm.send(text)
    if ns.Demo.isOn() then
        return
    end
    local space, kind = string.match(text, "^(%a%d+)|(%a)")
    local heartbeat = space and (space .. "heartbeat")
    if kind == "L" then
        -- A heartbeat still waiting would go out after the leave (it has a
        -- lower priority) and put us back in everyone's queue.
        Comm.outbox:remove(heartbeat)
    end
    Comm.outbox:push(text, PRIORITY[kind] or Outbox.NORMAL, kind == "Q" and heartbeat or nil, TTL[kind])
    Comm.outbox:flush()
end

-- A proposal of ours that never went out: its queue drops it, so nobody
-- waits for it and its players are not counted as gone.
function Comm.onDropped(text)
    local space, seq = string.match(text, "^(%a%d+)|P|(%d+)|")
    if not space or proposalsOut[space .. "|P|" .. seq] then
        return
    end
    for _, engine in ipairs(ns.Queues.engines()) do
        if engine:prefix() == space then
            engine:cancelOwnProposal(tonumber(seq))
        end
    end
end

-- Bypasses the queue; used on logout when there is no next tick.
function Comm.sendNow(text)
    if ns.Demo.isOn() then
        return
    end
    if channelId then
        pcall(C_ChatInfo.SendAddonMessage, Comm.PREFIX, text, "CHANNEL", tostring(channelId))
    end
end

function Comm.flush()
    Comm.outbox:flush()
end

local function hideChannel()
    for i = 1, NUM_CHAT_WINDOWS or 10 do
        local frame = _G["ChatFrame" .. i]
        if frame and ChatFrame_RemoveChannel then
            pcall(ChatFrame_RemoveChannel, frame, Comm.CHANNEL)
        end
    end
end

local function randomNonce()
    local chars = {}
    for i = 1, 10 do
        local n = math.random(0, 35)
        chars[i] = n < 10 and string.char(48 + n) or string.char(87 + n)
    end
    return table.concat(chars)
end

-- Leaves the channel and joins it again, without a word in the chat: asking
-- players to log out and in does not get them to do it. From the second time
-- the connection status says what happened.
local function channelDead(why)
    unconfirmedSince, probedAt = nil, nil
    if not dead then
        deadSince = GetTime()
    end
    dead = true
    recoveries = recoveries + 1
    local wait = RECOVER_WAITS[math.min(recoveries, #RECOVER_WAITS)]
    remember("dead (%s); leaving it, joining again in %d s; last echo %s, %s", why, wait, ago(lastEchoAt),
        groupText())
    if recoveries > 1 then
        failure = MOVED
    end
    channelId = nil
    if inPvp() then
        leaveAfterPvp = true
        Comm.join()
        return
    end
    if type(LeaveChannelByName) == "function" then
        pcall(LeaveChannelByName, Comm.CHANNEL)
    end
    C_Timer.After(wait, Comm.join)
end

local function echoed()
    local now = GetTime()
    if unconfirmedSince and now - unconfirmedSince >= SLOW_ECHO then
        slowEchoes = slowEchoes + 1
        if now - slowNotedAt >= SLOW_NOTE_EVERY then
            remember("slow echo: %.1f s (%d slow since the last note)", now - unconfirmedSince, slowEchoes)
            slowNotedAt, slowEchoes = now, 0
        end
    end
    if groupProbeAt and not dead then
        remember("our messages still come back %.1f s after the group change", now - groupProbeAt)
    end
    unconfirmedSince, probedAt, groupProbeAt, lastEchoAt = nil, nil, nil, now
    if not dead then
        return
    end
    remember("our messages come through again after %d s (%d rounds)", now - (deadSince or now), recoveries)
    dead, recoveries = false, 0
    failure, warnedReason = nil, nil
    if warned then
        warned = false
        Log.info("Connected to the Forever Groups channel again.")
    end
end

function Comm.isDead()
    return dead
end

-- Forever Groups starts without the channel (the Group Finder and the party
-- work without it), under the name WoW gives: so far always the one the
-- channel shows.
local function startAnyway(why)
    if Comm.selfName then
        return
    end
    local name = ns.Party.unitName("player")
    if name then
        Comm.selfName = name
        remember("%s; going on as '%s'", why, name)
        callbacks.onReady(name)
    end
end

local function checkEcho()
    if not channelId or not Comm.selfName or not unconfirmedSince or ns.Demo.isOn() or inPvp() then
        return
    end
    -- A boss fight's lockdown holds our messages and may hide the echo.
    if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        return
    end
    local now = GetTime()
    if now - unconfirmedSince < ECHO_WAIT then
        return
    end
    if not probedAt then
        probedAt = now
        ns.Version.announce()
    elseif now - probedAt >= ECHO_WAIT then
        channelDead("our own messages do not come back")
    end
end

local function handshake()
    if Comm.selfName or not channelId then
        return
    end
    -- A boss fight's lockdown holds every send: no answer is no failure then.
    if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        C_Timer.After(HANDSHAKE_RETRY, handshake)
        return
    end
    handshakeAttempts = handshakeAttempts + 1
    if handshakeAttempts > HANDSHAKE_ATTEMPTS then
        startAnyway("no answer to the handshake")
        channelDead("no answer to the handshake")
        return
    end
    handshakeText = Protocol.encode({ kind = "sync", nonce = randomNonce() })
    Comm.send(handshakeText)
    Comm.flush()
    C_Timer.After(HANDSHAKE_RETRY, handshake)
end

-- Asks everyone on the channel for their queue entries again, the way a
-- newcomer does (which also has them announce themselves).
function Comm.resync()
    Comm.send(Protocol.encode({ kind = "sync", nonce = randomNonce() }))
end

local function joinFailed()
    joining = false
    failures = failures + 1
    local reason = refusal or NO_ANSWER
    local wait = RETRY_WAITS[math.min(failures, #RETRY_WAITS)]
    failure = string.format(ns.L["could not join the channel: %s"], ns.L[reason])
    remember("not joined after attempt %d (%s); next try in %d s", attempts, reason, wait)
    if reason == MOVED then
        if not dead then
            deadSince = GetTime()
        end
        dead = true
    end
    startAnyway("the channel refuses us")
    -- A moved player is only told in the connection status (see channelDead).
    if reason ~= warnedReason and reason ~= MOVED then
        warnedReason, warned = reason, true
        if ns.Features.groupFinder() then
            Log.warn("Could not join the Forever Groups channel: %s. Trying again in %s. Until then Forever Groups "
                .. "works through WoW's Group Finder only.", ns.L[reason], ns.Widgets.formatTime(wait))
        else
            Log.warn("Could not join the Forever Groups channel: %s. Trying again in %s.", ns.L[reason],
                ns.Widgets.formatTime(wait))
        end
    end
    C_Timer.After(wait, Comm.join)
end

local function pollJoined(attempt)
    local id = GetChannelName(Comm.CHANNEL)
    if type(id) == "number" and id > 0 then
        joining = false
        channelId = id
        connectedAt = GetTime()
        hideChannel()
        remember("joined as /%d (attempt %d)", id, attempts)
        failures, refusal, handshakeAttempts = 0, nil, 0
        if not dead then
            if warned then
                Log.info("Connected to the Forever Groups channel again.")
            end
            failure, warnedReason, warned = nil, nil, false
        end
        if not Comm.selfName then
            handshake()
        elseif dead then
            ns.Version.announce()
        end
        if ns.ChannelGuard then
            ns.ChannelGuard.onJoined()
        end
        return
    end
    if refusal or attempt >= JOIN_POLL_ATTEMPTS then
        joinFailed()
        return
    end
    C_Timer.After(1, function()
        pollJoined(attempt + 1)
    end)
end

function Comm.join()
    if joining or afterPvp then
        return
    end
    if inPvp() then
        afterPvp = true
        remember("in a battleground: joining waits until we are out")
        return
    end
    joining = true
    refusal = nil
    attempts = attempts + 1
    if type(LeaveChannelByName) == "function" then
        for _, old in ipairs(OLD_CHANNELS) do
            if (tonumber((GetChannelName(old))) or 0) > 0 then
                pcall(LeaveChannelByName, old)
                remember("left the old channel %s", old)
            end
        end
    end
    remember("joining, attempt %d", attempts)
    local ok, err = pcall(JoinTemporaryChannel, Comm.CHANNEL, PASSWORD)
    if not ok then
        remember("JoinTemporaryChannel raised %s", tostring(err))
        refusal = ns.Locale.mark("joining the channel failed")
        joinFailed()
        return
    end
    C_Timer.After(1, function()
        pollJoined(1)
    end)
end

function Comm.setPassword()
    if not channelId then
        return false
    end
    local ok, err = pcall(SetChannelPassword, Comm.CHANNEL, PASSWORD)
    if not ok then
        remember("SetChannelPassword raised %s", tostring(err))
    end
    return ok
end

function Comm.isDevCopy()
    return dev.copy == true
end

local announcedOld = false

-- Once per session, released copies only: into the old channel, our version
-- said once, out again.
local function announceToOld()
    if announcedOld or Comm.isDevCopy() or not ns.Version.mine() or inPvp() then
        return
    end
    announcedOld = true
    pcall(JoinTemporaryChannel, OLD_ANNOUNCE)
    local tries = 0
    local function sendWhenIn()
        tries = tries + 1
        local id = tonumber((GetChannelName(OLD_ANNOUNCE)))
        if id and id > 0 then
            local ok, code = pcall(C_ChatInfo.SendAddonMessage, Comm.PREFIX, ns.Version.announcementText(), "CHANNEL",
                tostring(id))
            remember("told %s that version %s runs (%s)", OLD_ANNOUNCE, ns.Version.mine(),
                ok and tostring(code) or "error")
            C_Timer.After(OLD_STAY, function()
                pcall(LeaveChannelByName, OLD_ANNOUNCE)
            end)
        elseif tries < 10 then
            C_Timer.After(1, sendWhenIn)
        else
            remember("could not get into %s to tell it about version %s", OLD_ANNOUNCE, ns.Version.mine())
            -- WoW may still let us in later; nobody should stay behind in it.
            pcall(LeaveChannelByName, OLD_ANNOUNCE)
            C_Timer.After(OLD_LATE, function()
                if (tonumber((GetChannelName(OLD_ANNOUNCE))) or 0) > 0 then
                    pcall(LeaveChannelByName, OLD_ANNOUNCE)
                end
            end)
        end
    end
    C_Timer.After(1, sendWhenIn)
end

-- When the channel was last joined (GetTime), or nil while not in it.
function Comm.connectedAt()
    return channelId and connectedAt or nil
end

-- For the bug report: { attempts, failure, events = { "12:00:01 joined as /6", ... } }.
function Comm.diagnostics()
    return { attempts = attempts, failure = failure, events = { unpack(events) } }
end

local function allowed(sender)
    local ok, justMuted = Comm.limit:allow(sender)
    if justMuted then
        Log.debug("%s sends too many messages; ignoring them for a while", sender)
        if callbacks.onFlood then
            callbacks.onFlood(sender)
        end
    end
    return ok
end

local function onAddonMessage(prefix, text, chatType, sender, _, _, _, channelName)
    if prefix ~= Comm.PREFIX or type(text) ~= "string" or type(sender) ~= "string" then
        return
    end
    if chatType == "PARTY" or chatType == "RAID" then
        if Comm.selfName and sender ~= Comm.selfName and not isSecret(text) and not isSecret(sender)
            and allowed(sender) then
            Log.debug("<- party %s: %s", sender, text)
            callbacks.onParty(sender, text)
        end
        return
    end
    if chatType ~= "CHANNEL" then
        return
    end
    if isSecret(text) or isSecret(sender) or not isOurChannel(channelName) or dev.dead then
        return
    end
    if not Comm.selfName then
        if text == handshakeText then
            Comm.selfName = sender
            echoed()
            failure = nil
            Log.debug("handshake: I am '%s'", sender)
            if ns.ChannelGuard then
                ns.ChannelGuard.onJoined()
            end
            callbacks.onReady(sender)
            announceToOld()
        end
        return
    end
    if sender == Comm.selfName then
        echoed()
        return
    end
    if not allowed(sender) then
        return
    end
    if not isVersionPing(text) then
        Log.debug("<- %s: %s", sender, text)
    end
    callbacks.onMessage(sender, text)
end

local function onChannelNotice(text, player, _, _, player2, _, _, _, baseName)
    if not isOurChannel(baseName) or isSecret(text) or type(text) ~= "string" then
        return
    end
    remember("WoW: %s%s%s", text, player and player ~= "" and (" " .. tostring(player)) or "",
        player2 and player2 ~= "" and (" / " .. tostring(player2)) or "")
    if REFUSALS[text] and joining then
        refusal = REFUSALS[text]
    elseif text == "YOU_LEFT" and channelId then
        channelId = nil
        C_Timer.After(JOIN_DELAY, Comm.join)
    elseif text == "INVALID_NAME" and channelId then
        channelDead("WoW: INVALID_NAME")
    end
end

-- Owner, password, ban and moderator notices of our channel.
local function onChannelUserNotice(text, player, _, _, player2, _, _, _, baseName)
    if not isOurChannel(baseName) or isSecret(text) or type(text) ~= "string" or isSecret(player)
        or isSecret(player2) then
        return
    end
    remember("WoW: %s%s%s", text, player and player ~= "" and (" " .. tostring(player)) or "",
        player2 and player2 ~= "" and (" / " .. tostring(player2)) or "")
    -- Forever sent INVALID_NAME as this event (2026-11-29: logged, but not
    -- taken as a refusal, while only CHAT_MSG_CHANNEL_NOTICE was checked).
    if REFUSALS[text] and joining then
        refusal = REFUSALS[text]
    elseif text == "INVALID_NAME" and channelId then
        channelDead("WoW: INVALID_NAME")
    end
    if ns.ChannelGuard then
        ns.ChannelGuard.onNotice(text, player)
    end
end

local function hideNotice(_, _, _, _, _, _, _, _, _, _, baseName)
    return isOurChannel(baseName)
        or (type(baseName) == "string" and not isSecret(baseName) and string.lower(baseName) == "forevergroupsnet")
end

function Comm.channelId()
    return channelId
end

-- { state = "connected"|"connecting"|"paused"|"sending"|"failed", text, detail }
function Comm.connection()
    -- Cut off (a server move): Forever Groups goes on through the Group
    -- Finder, so the bar does not say "Not connected" (user's choice); the
    -- detail says what happened.
    if afterPvp then
        return { state = "paused", text = ns.Locale.mark("Paused"),
            detail = ns.Locale.mark("WoW does not let addons join a channel in a battleground; Forever Groups "
                .. "joins once you are out.") }
    end
    if dead and ns.Features.groupFinder() then
        return { state = "connected", text = ns.Locale.mark("Connected"),
            detail = ns.Locale.mark("WoW cut you off from the Forever Groups channel (it moved you to another "
                .. "server). Groups come from WoW's Group Finder until it is back, at the latest after your next "
                .. "login.") }
    end
    if dead then
        return { state = "failed", text = ns.Locale.mark("Not connected"), detail = ns.L[MOVED] }
    end
    if failure then
        local detail = ns.L[failure]
        if ns.Features.groupFinder() then
            detail = detail .. "\n" .. ns.L["Until then Forever Groups works through WoW's Group Finder only."]
        end
        return { state = "failed", text = ns.Locale.mark("Not connected"), detail = detail }
    end
    if not channelId or not Comm.selfName then
        return { state = "connecting", text = ns.Locale.mark("Connecting..."),
            detail = ns.Locale.mark("Joining the Forever Groups channel.") }
    end
    local detail = string.format(ns.L["Channel /%s (%s)"], tostring(channelId), Comm.CHANNEL)
    if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        return { state = "paused", text = ns.Locale.mark("Paused"),
            detail = ns.Locale.mark("WoW blocks addon messages right now; they go out later.") }
    end
    local waiting = Comm.outbox and Comm.outbox:size() or 0
    if waiting > 3 then
        return { state = "sending", text = ns.Locale.mark("Sending..."),
            detail = string.format(ns.L["%d messages wait for the server's limit."], waiting) }
    end
    return { state = "connected", text = ns.Locale.mark("Connected"), detail = detail }
end

-- Small, rare party status messages; sent directly instead of queued.
-- Returns whether WoW took the message.
function Comm.sendParty(text)
    if ns.Demo.isOn() then
        return false
    end
    if not IsInGroup() or (C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown()) then
        return false
    end
    local ok, code = pcall(C_ChatInfo.SendAddonMessage, Comm.PREFIX, text, ns.Party.chatType())
    local line = text .. " [" .. (ok and tostring(code) or "error") .. "]"
    if not (dev.skipPartyLog and dev.skipPartyLog(line)) then
        Log.debug("-> party %s", line)
    end
    return ok and result(code) == "ok"
end

function Comm.init(onReady, onMessage, onParty, onFlood)
    callbacks.onReady = onReady
    callbacks.onMessage = onMessage
    callbacks.onParty = onParty
    callbacks.onFlood = onFlood
    Comm.limit = ns.RateLimit.new({ clock = GetTime })
    Comm.outbox = Outbox.new({
        clock = GetTime,
        transmit = transmit,
        onDrop = function(text, reason)
            Log.debug("dropped %s (%s)", text, reason)
            Comm.onDropped(text)
        end,
    })
    C_ChatInfo.RegisterAddonMessagePrefix(Comm.PREFIX)
    if ChatFrame_AddMessageEventFilter then
        ChatFrame_AddMessageEventFilter("CHAT_MSG_CHANNEL_NOTICE", hideNotice)
        ChatFrame_AddMessageEventFilter("CHAT_MSG_CHANNEL_NOTICE_USER", hideNotice)
    end
    ns.on("CHAT_MSG_ADDON", onAddonMessage)
    ns.on("CHAT_MSG_CHANNEL_NOTICE", onChannelNotice)
    ns.on("CHAT_MSG_CHANNEL_NOTICE_USER", onChannelUserNotice)
end

-- Joining or leaving a group is when WoW may move the player, and an idle
-- client sends only every few minutes: a message soon after shows whether
-- ours still come back.
local inGroup
local function onRosterUpdate()
    local now = IsInGroup() == true
    if inGroup ~= nil and now ~= inGroup then
        groupChangedAt = GetTime()
        remember(now and "joined a group of %d" or "left the group", GetNumGroupMembers and GetNumGroupMembers() or 0)
        C_Timer.After(GROUP_PROBE_DELAY, function()
            if channelId and Comm.selfName and not ns.Demo.isOn() then
                groupProbeAt = GetTime()
                ns.Version.announce()
            end
        end)
    end
    inGroup = now
end

function Comm.start()
    remember("start: version %s, %s", tostring(ns.Version.mine()), groupText())
    C_Timer.After(JOIN_DELAY, Comm.join)
    C_Timer.NewTicker(ECHO_CHECK, function()
        checkEcho()
    end)
    ns.on("GROUP_ROSTER_UPDATE", onRosterUpdate)
    onRosterUpdate()
    -- Whether a server move comes with a loading screen is not known yet.
    ns.on("PLAYER_ENTERING_WORLD", function(isLogin, isReload)
        remember("entering the world (%s), %s", isLogin and "login" or (isReload and "reload" or "loading screen"),
            groupText())
        if afterPvp and not inPvp() then
            afterPvp = false
            if leaveAfterPvp and type(LeaveChannelByName) == "function" then
                pcall(LeaveChannelByName, Comm.CHANNEL)
            end
            leaveAfterPvp = false
            remember("out of the battleground: joining")
            C_Timer.After(JOIN_DELAY, Comm.join)
            if Comm.selfName then
                C_Timer.After(JOIN_DELAY, announceToOld)
            end
        end
    end)
end

--@do-not-package@
-- Developer copy only: "/fg chandead" makes the channel act dead for this
-- client (nothing sent, nothing heard, as after WoW moved the player) and
-- back, to see the detection and the status in game.
function Comm.devCommand(name)
    if name ~= "chandead" then
        return false
    end
    dev.dead = not dev.dead
    remember("/fg chandead: %s", dev.dead and "acting dead" or "normal again")
    print("Forever Groups (dev): channel " .. (dev.dead and "acts dead now" or "normal again") .. ".")
    return true
end
--@end-do-not-package@

ns.Comm = Comm
