local ADDON_NAME = ...

local PREFIX = "FGProbe"
local DEFAULT_CHANNEL = "FGProbeChan"
local MAX_LOG_LINES = 1500
local SYSTEM_WATCH_SECONDS = 6

local db
local channelName = DEFAULT_CHANNEL
local pendingPings = {}
local pingSeq = 0
local recvCounts = {}
local recvSummaryScheduled = false
local watchSystemUntil = 0
local unknownEvents = {}
local lastGroupSize

local COLORS = {
    PASS = "ff40ff40",
    FAIL = "ffff4040",
    WARN = "ffffd040",
    INFO = "ffa0c8ff",
    RECV = "ffd0a0ff",
    EVENT = "ffc0c0c0",
}

local API_PATHS = {
    "C_ChatInfo.RegisterAddonMessagePrefix",
    "C_ChatInfo.IsAddonMessagePrefixRegistered",
    "C_ChatInfo.SendAddonMessage",
    "C_ChatInfo.SendAddonMessageLogged",
    "C_ChatInfo.InChatMessagingLockdown",
    "C_ChatInfo.SendChatMessage",
    "SendChatMessage",
    "Enum.SendAddonMessageResult",
    "Enum.RegisterAddonMessagePrefixResult",
    "JoinTemporaryChannel",
    "JoinChannelByName",
    "JoinPermanentChannel",
    "LeaveChannelByName",
    "GetChannelName",
    "GetChannelList",
    "GetChatWindowChannels",
    "RemoveChatWindowChannel",
    "ChatFrame_RemoveChannel",
    "ChatFrameUtil.RemoveChannel",
    "ChatFrame_AddMessageEventFilter",
    "ChatFrameUtil.AddMessageEventFilter",
    "C_PartyInfo.InviteUnit",
    "C_PartyInfo.ConfirmInviteUnit",
    "C_PartyInfo.LeaveParty",
    "InviteUnit",
    "AcceptGroup",
    "DeclineGroup",
    "UninviteUnit",
    "PromoteToLeader",
    "UnitIsGroupLeader",
    "IsInGroup",
    "GetNumGroupMembers",
    "StaticPopup_Show",
    "StaticPopup_Hide",
    "StaticPopupDialogs",
    "FlashClientIcon",
    "PlaySound",
    "C_Timer.After",
    "C_Timer.NewTicker",
    "GetServerTime",
    "GetTime",
    "UnitFullName",
    "GetNormalizedRealmName",
    "Ambiguate",
    "issecretvalue",
    "canaccessvalue",
    "InCombatLockdown",
    "IsInInstance",
    "C_GameRules.IsGameRuleActive",
    "C_LFGList.GetActiveEntryInfo",
    "C_AddOns.GetAddOnMetadata",
    "ChatThrottleLib",
}

local function resolve(path)
    local node = _G
    for part in string.gmatch(path, "[^%.]+") do
        if type(node) ~= "table" then
            return nil
        end
        node = node[part]
    end
    return node
end

local function isSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) == true
end

local function show(value)
    if isSecret(value) then
        return "<secret>"
    end
    if type(value) == "string" then
        return (value:gsub("|", "||"))
    end
    return tostring(value)
end

local function showAll(...)
    local parts = {}
    for i = 1, select("#", ...) do
        parts[#parts + 1] = show((select(i, ...)))
    end
    if #parts == 0 then
        return "(no returns)"
    end
    return table.concat(parts, ", ")
end

local function format(fmt, ...)
    if select("#", ...) > 0 then
        return string.format(fmt, ...)
    end
    return fmt
end

local function store(tag, fmt, ...)
    if not db then
        return
    end
    local lines = db.lines
    lines[#lines + 1] = string.format("%s [%s] %s", date("%Y-%m-%d %H:%M:%S"), tag, format(fmt, ...))
    while #lines > MAX_LOG_LINES do
        table.remove(lines, 1)
    end
end

local function log(tag, fmt, ...)
    local msg = format(fmt, ...)
    print(string.format("|c%s[DQP %s]|r %s", COLORS[tag] or "ffffffff", tag, msg))
    store(tag, "%s", msg)
end

local function myFullName()
    local name, realm = UnitFullName("player")
    if not realm or realm == "" then
        realm = GetNormalizedRealmName and GetNormalizedRealmName()
    end
    if realm and realm ~= "" then
        return name .. "-" .. realm
    end
    return name
end

local function isMe(sender)
    return sender == myFullName() or sender == UnitName("player")
end

local function resultName(ret)
    if ret == nil then
        return "nil", nil
    end
    if type(ret) == "boolean" then
        return tostring(ret), ret
    end
    local enum = Enum and Enum.SendAddonMessageResult
    if enum then
        for key, value in pairs(enum) do
            if value == ret then
                return string.format("%s(%s)", key, tostring(ret)), ret == enum.Success
            end
        end
    end
    return tostring(ret), ret == 0
end

local function sendAddon(text, chatType, target, quiet)
    local ok, ret = pcall(C_ChatInfo.SendAddonMessage, PREFIX, text, chatType, target)
    if not ok then
        log("FAIL", "SendAddonMessage %s raised an error: %s", chatType, show(ret))
        return false
    end
    local name, success = resultName(ret)
    if not quiet then
        local tag = (success == true and "PASS") or (success == nil and "WARN") or "FAIL"
        log(tag, "SendAddonMessage %s target=%s (%d bytes) -> %s", chatType, show(target), #text, name)
    end
    return success, name
end

local function channelId()
    local id = GetChannelName(channelName)
    if type(id) == "number" and id > 0 then
        return id
    end
    return nil
end

local function chatFramesShowingChannel()
    local frames = {}
    if not GetChatWindowChannels then
        return frames, false
    end
    local wanted = channelName:lower()
    for i = 1, NUM_CHAT_WINDOWS or 10 do
        local list = { GetChatWindowChannels(i) }
        for j = 1, #list, 2 do
            if type(list[j]) == "string" and list[j]:lower() == wanted then
                frames[#frames + 1] = i
            end
        end
    end
    return frames, true
end

local function tryRemoveFromFrame(index, frame)
    local attempts = {
        { "ChatFrame_RemoveChannel", ChatFrame_RemoveChannel, function(f) f(frame, channelName) end },
        { "ChatFrameUtil.RemoveChannel", resolve("ChatFrameUtil.RemoveChannel"),
            function(f) f(frame, channelName) end },
        { "frame:RemoveChannel", frame.RemoveChannel, function(f) f(frame, channelName) end },
        { "RemoveChatWindowChannel", RemoveChatWindowChannel, function(f) f(index, channelName) end },
    }
    for _, attempt in ipairs(attempts) do
        local label, fn, call = attempt[1], attempt[2], attempt[3]
        if type(fn) == "function" then
            local ok, err = pcall(call, fn)
            if ok then
                return label
            end
            store("WARN", "%s on ChatFrame%d raised: %s", label, index, show(err))
        end
    end
    return nil
end

local function hideChannel()
    local methods = {}
    for i = 1, NUM_CHAT_WINDOWS or 10 do
        local frame = _G["ChatFrame" .. i]
        if frame then
            local method = tryRemoveFromFrame(i, frame)
            if method then
                methods[method] = true
            end
        end
    end
    local used = {}
    for method in pairs(methods) do
        used[#used + 1] = method
    end
    log("INFO", "hide: removal methods used: %s", #used > 0 and table.concat(used, ", ") or "none worked")

    local frames, checkable = chatFramesShowingChannel()
    if not checkable then
        log("WARN", "hide: GetChatWindowChannels missing, cannot verify; check chat windows visually")
    elseif #frames == 0 then
        log("PASS", "hide: channel '%s' is not listed in any chat window", channelName)
    else
        log("FAIL", "hide: channel still listed in chat window(s): %s", table.concat(frames, ", "))
    end
end

local function checkJoined()
    local id = channelId()
    if id then
        log("PASS", "join: GetChannelName('%s') -> id %d", channelName, id)
        hideChannel()
    else
        log("FAIL", "join: not in channel '%s' after waiting (GetChannelName -> 0)", channelName)
    end
end

local function cmdJoin(name)
    if name and name ~= "" then
        channelName = name
    end
    if channelId() then
        log("INFO", "join: already in '%s' (id %d)", channelName, channelId())
        hideChannel()
        return
    end
    local joinFn, label = JoinTemporaryChannel, "JoinTemporaryChannel"
    if type(joinFn) ~= "function" then
        joinFn, label = JoinChannelByName, "JoinChannelByName"
    end
    if type(joinFn) ~= "function" then
        log("FAIL", "join: neither JoinTemporaryChannel nor JoinChannelByName exists")
        return
    end
    local ok, a, b = pcall(joinFn, channelName)
    if not ok then
        log("FAIL", "join: %s('%s') raised: %s", label, channelName, show(a))
        return
    end
    log("INFO", "join: %s('%s') returned %s; checking in 3s", label, channelName, showAll(a, b))
    C_Timer.After(3, checkJoined)
end

local function cmdLeave()
    if not channelId() then
        log("INFO", "leave: not in '%s'", channelName)
        return
    end
    local ok, err = pcall(LeaveChannelByName, channelName)
    log(ok and "INFO" or "FAIL", "leave: LeaveChannelByName('%s') %s", channelName, ok and "called" or show(err))
end

local function cmdChannel(text)
    local id = channelId()
    if not id then
        log("FAIL", "chan: not in '%s', run /fgp join first", channelName)
        return
    end
    sendAddon("HELLO|" .. (text ~= "" and text or "channel test"), "CHANNEL", tostring(id))
end

local function cmdWhisper(rest)
    local target, text = rest:match("^(%S*)%s*(.-)$")
    if not target or target == "" then
        target = myFullName()
    end
    sendAddon("HELLO|" .. (text ~= "" and text or "whisper test"), "WHISPER", target)
end

local function cmdParty()
    if not IsInGroup() then
        log("WARN", "party: not in a group")
        return
    end
    sendAddon("HELLO|party test", "PARTY")
end

local function cmdPing()
    local id = channelId()
    if not id then
        log("FAIL", "ping: not in '%s', run /fgp join first", channelName)
        return
    end
    pingSeq = pingSeq + 1
    local key = tostring(pingSeq)
    pendingPings[key] = GetTime()
    sendAddon("PING|" .. key, "CHANNEL", tostring(id))
    log("INFO", "ping: sent PING %s; other probe clients answer with a WHISPER PONG", key)
end

local function cmdBig()
    local target = myFullName()
    for _, size in ipairs({ 255, 256 }) do
        local body = "BIG|"
        body = body .. string.rep("x", size - #body)
        sendAddon(body, "WHISPER", target)
    end
end

local function cmdBurst(rest)
    local n = tonumber(rest:match("^(%d+)")) or 30
    local id = channelId()
    local chatType, target = "WHISPER", myFullName()
    if id then
        chatType, target = "CHANNEL", tostring(id)
    end
    C_Timer.After(0.1, function()
        local counts, order = {}, {}
        for i = 1, n do
            local _, name = sendAddon("BURST|" .. i, chatType, target, true)
            name = name or "error"
            if not counts[name] then
                counts[name] = 0
                order[#order + 1] = name
            end
            counts[name] = counts[name] + 1
        end
        local parts = {}
        for _, name in ipairs(order) do
            parts[#parts + 1] = name .. "=" .. counts[name]
        end
        log("INFO", "burst: sent %d via %s from a timer: %s", n, chatType, table.concat(parts, ", "))
    end)
end

local function invite(name, context)
    local fn = resolve("C_PartyInfo.InviteUnit") or InviteUnit
    if type(fn) ~= "function" then
        log("FAIL", "invite: no InviteUnit function")
        return
    end
    watchSystemUntil = GetTime() + SYSTEM_WATCH_SECONDS
    local ok, err = pcall(fn, name)
    if ok then
        log("INFO", "invite: InviteUnit('%s') from %s raised no error; watch for system message,"
            .. " ADDON_ACTION_* events and the invite popup on the target", name, context)
    else
        log("FAIL", "invite: InviteUnit('%s') from %s raised: %s", name, context, show(err))
    end
end

local function cmdInvite(rest, defaultDelay)
    local name, delay = rest:match("^(.-)%s*(%d*)$")
    if name == "" then
        name = nil
    end
    if not name then
        log("WARN", "usage: /fgp invite <Name> | /fgp invitelater <Name> [seconds]")
        return
    end
    delay = tonumber(delay) or defaultDelay
    if delay and delay > 0 then
        log("INFO", "invite: inviting '%s' in %ds from a timer (no hardware event)", name, delay)
        C_Timer.After(delay, function()
            invite(name, "timer")
        end)
    else
        invite(name, "slash command")
    end
end

local function cmdTell(rest)
    local name, text = rest:match("^([^:]+):?%s*(.-)$")
    name = name and name:match("^%s*(.-)%s*$")
    if not name then
        log("WARN", "usage: /fgp tell <Name>[: message]")
        return
    end
    if text == "" then
        text = "Forever Groups probe whisper test"
    end
    local fn, label = resolve("C_ChatInfo.SendChatMessage"), "C_ChatInfo.SendChatMessage"
    if type(fn) ~= "function" then
        fn, label = SendChatMessage, "SendChatMessage"
    end
    if type(fn) ~= "function" then
        log("FAIL", "tell: no SendChatMessage function")
        return
    end
    log("INFO", "tell: whispering '%s' in 2s from a timer via %s", name, label)
    C_Timer.After(2, function()
        watchSystemUntil = GetTime() + SYSTEM_WATCH_SECONDS
        local ok, err = pcall(fn, text, "WHISPER", nil, name)
        log(ok and "INFO" or "FAIL", "tell: %s %s", label, ok and "raised no error; check that the whisper arrived"
            or ("raised: " .. show(err)))
    end)
end

StaticPopupDialogs.DQPROBE_PROPOSAL = {
    text = "Forever Groups probe: group found for %s. Accept?",
    button1 = ACCEPT or "Accept",
    button2 = DECLINE or "Decline",
    timeout = 30,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
    OnShow = function()
        log("PASS", "popup: shown")
    end,
    OnAccept = function(_, data)
        log("PASS", "popup: Accept clicked")
        if type(data) == "table" and data.inviteName then
            invite(data.inviteName, "popup Accept click")
        end
    end,
    OnCancel = function(_, _, reason)
        log("INFO", "popup: cancelled, reason=%s", show(reason))
    end,
}

local function cmdPopup(rest)
    local inviteName = rest:match("^(%S+)")
    log("INFO", "popup: showing in 2s from a timer%s", inviteName and (", Accept invites " .. inviteName) or "")
    C_Timer.After(2, function()
        local ok, dialog = pcall(StaticPopup_Show, "DQPROBE_PROPOSAL", "Probe Dungeon", nil,
            { inviteName = inviteName })
        if not ok then
            log("FAIL", "popup: StaticPopup_Show raised: %s", show(dialog))
            return
        end
        if not dialog then
            log("FAIL", "popup: StaticPopup_Show returned nil")
        end
        local soundOk = pcall(PlaySound, SOUNDKIT and SOUNDKIT.READY_CHECK or 8960)
        local flashOk = pcall(FlashClientIcon)
        log("INFO", "popup: PlaySound %s, FlashClientIcon %s", soundOk and "ok" or "error", flashOk and "ok" or "error")
    end)
end

local function cmdApi()
    local present, missing = 0, {}
    for _, path in ipairs(API_PATHS) do
        local value = resolve(path)
        if value == nil then
            missing[#missing + 1] = path
            store("WARN", "api missing: %s", path)
        else
            present = present + 1
            store("PASS", "api present: %s (%s)", path, type(value))
        end
    end
    log("INFO", "api: %d of %d present", present, #API_PATHS)
    for _, path in ipairs(missing) do
        log("WARN", "api missing: %s", path)
    end
end

local function cmdInfo()
    log("INFO", "GetBuildInfo: %s", showAll(GetBuildInfo()))
    log("INFO", "UnitFullName: %s | GetNormalizedRealmName: %s | myFullName: %s",
        showAll(UnitFullName("player")), show(GetNormalizedRealmName and GetNormalizedRealmName()), myFullName())
    log("INFO", "GetServerTime=%s time()=%s GetTime=%.3f", show(GetServerTime()), show(time()), GetTime())
    local lockdown = resolve("C_ChatInfo.InChatMessagingLockdown")
    log("INFO", "InChatMessagingLockdown: %s | InCombatLockdown: %s | IsInInstance: %s",
        type(lockdown) == "function" and showAll(lockdown()) or "missing",
        show(InCombatLockdown()), showAll(IsInInstance()))
    log("INFO", "IsInGroup: %s | GetNumGroupMembers: %s | leader: %s",
        show(IsInGroup()), show(GetNumGroupMembers()), show(UnitIsGroupLeader("player")))
    local registered = resolve("C_ChatInfo.IsAddonMessagePrefixRegistered")
    log("INFO", "prefix '%s' registered: %s", PREFIX,
        type(registered) == "function" and show(registered(PREFIX)) or "unknown")
    local enum = Enum and Enum.SendAddonMessageResult
    if enum then
        local keys = {}
        for key, value in pairs(enum) do
            keys[#keys + 1] = key .. "=" .. tostring(value)
        end
        table.sort(keys)
        log("INFO", "Enum.SendAddonMessageResult: %s", table.concat(keys, ", "))
    else
        log("WARN", "Enum.SendAddonMessageResult missing")
    end
    if #unknownEvents > 0 then
        log("WARN", "events that could not be registered: %s", table.concat(unknownEvents, ", "))
    else
        log("PASS", "all probe events registered")
    end
    log("INFO", "channel '%s' id: %s", channelName, show(channelId()))
end

local function cmdAll()
    log("INFO", "all: running info, api, join, then chan/whisper/big/ping/popup over ~12s")
    cmdInfo()
    cmdApi()
    cmdJoin()
    C_Timer.After(5, function()
        cmdChannel("")
        cmdWhisper("")
        cmdBig()
    end)
    C_Timer.After(7, cmdPing)
    C_Timer.After(9, function()
        cmdPopup("")
    end)
end

local function cmdLog(rest)
    local n = tonumber(rest:match("^(%d+)")) or 20
    local lines = db.lines
    for i = math.max(1, #lines - n + 1), #lines do
        print(show(lines[i]))
    end
end

local function cmdClear()
    db.lines = {}
    log("INFO", "log cleared")
end

local LFG_FUNCTIONS = {
    "Search", "GetSearchResults", "GetFilteredSearchResults", "GetSearchResultInfo", "GetSearchResultPlayerInfo",
    "GetSearchResultLeaderInfo", "GetSearchResultMemberCounts", "GetSearchResultMemberInfo",
    "GetAvailableCategories", "GetLfgCategoryInfo", "GetAvailableActivities", "GetActivityInfoTable",
    "CreateListing", "RemoveListing", "GetActiveEntryInfo", "HasActiveEntryInfo", "ApplyToGroup",
}
local LFG_MAX_RESULTS = 8

local lfgCategory

local function dumpValue(value)
    if isSecret(value) then
        return "<secret>"
    elseif type(value) == "table" then
        local n, items = 0, {}
        for _ in pairs(value) do
            n = n + 1
        end
        if n == #value and n <= 10 then
            for i = 1, n do
                items[i] = type(value[i]) == "table" and "{...}" or show(value[i])
            end
            return "[" .. table.concat(items, ",") .. "]"
        end
        return "{" .. n .. " keys}"
    elseif type(value) == "string" and #value > 60 then
        return show(value:sub(1, 60)) .. "..."
    end
    return show(value)
end

local function dumpTable(t)
    if type(t) ~= "table" then
        return dumpValue(t)
    end
    local keys = {}
    for key in pairs(t) do
        keys[#keys + 1] = tostring(key)
    end
    table.sort(keys)
    local parts = {}
    for _, key in ipairs(keys) do
        local value = t[key]
        if value == nil then
            value = t[tonumber(key)]
        end
        parts[#parts + 1] = key .. "=" .. dumpValue(value)
    end
    return "{" .. table.concat(parts, ", ") .. "}"
end

local function lfgCall(name, ...)
    local fn = resolve("C_LFGList." .. name)
    if type(fn) ~= "function" then
        return false, "missing"
    end
    return pcall(fn, ...)
end

local function lfgInfo()
    local present, missing = {}, {}
    for _, name in ipairs(LFG_FUNCTIONS) do
        if type(resolve("C_LFGList." .. name)) == "function" then
            present[#present + 1] = name
        else
            missing[#missing + 1] = name
        end
    end
    log("INFO", "lfg: present: %s", table.concat(present, ", "))
    log(#missing > 0 and "WARN" or "PASS", "lfg: missing: %s", #missing > 0 and table.concat(missing, ", ") or "none")

    local ok, categories = lfgCall("GetAvailableCategories")
    if not ok or type(categories) ~= "table" then
        log("FAIL", "lfg: GetAvailableCategories -> %s", show(categories))
        return
    end
    for _, id in ipairs(categories) do
        local infoOk, info = lfgCall("GetLfgCategoryInfo", id)
        local name = infoOk and type(info) == "table" and info.name or (infoOk and info) or "?"
        log("INFO", "lfg: category %s = %s %s", show(id), dumpValue(name), infoOk and dumpTable(info) or "")
        if not lfgCategory and type(name) == "string" and not isSecret(name) and name:lower():find("dungeon") then
            lfgCategory = id
        end
    end
    lfgCategory = lfgCategory or categories[1]
    log("INFO", "lfg: using category %s for search", show(lfgCategory))

    local actOk, activities = lfgCall("GetAvailableActivities", lfgCategory)
    if not actOk or type(activities) ~= "table" then
        log("FAIL", "lfg: GetAvailableActivities(%s) -> %s", show(lfgCategory), show(activities))
        return
    end
    log("INFO", "lfg: %d activities in category %s", #activities, show(lfgCategory))
    for _, id in ipairs(activities) do
        local infoOk, info = lfgCall("GetActivityInfoTable", id)
        if infoOk and type(info) == "table" then
            store("INFO", "lfg: activity %s: %s", show(id), dumpTable(info))
            print(string.format("  %s  %s (%s-%s)", show(id), dumpValue(info.fullName or info.shortName),
                dumpValue(info.minLevel), dumpValue(info.maxLevel or info.maxLevelSuggestion)))
        else
            log("WARN", "lfg: GetActivityInfoTable(%s) -> %s", show(id), show(info))
        end
    end
    local entryOk, entry = lfgCall("GetActiveEntryInfo")
    log("INFO", "lfg: GetActiveEntryInfo -> %s", entryOk and dumpTable(entry) or show(entry))
end

local function lfgSearch(context)
    if not lfgCategory then
        lfgInfo()
    end
    local ok, a, b = lfgCall("Search", lfgCategory)
    log(ok and "INFO" or "FAIL", "lfg: Search(%s) from %s -> %s", show(lfgCategory), context,
        ok and showAll(a, b) or show(a))
end

local function lfgDumpResults()
    local ok, count, results = lfgCall("GetFilteredSearchResults")
    if not ok or type(results) ~= "table" then
        ok, count, results = lfgCall("GetSearchResults")
    end
    if not ok or type(results) ~= "table" then
        log("FAIL", "lfg: no search results table (%s)", show(count))
        return
    end
    log("PASS", "lfg: %s results", show(count))
    for i = 1, math.min(#results, LFG_MAX_RESULTS) do
        local id = results[i]
        local _, info = lfgCall("GetSearchResultInfo", id)
        log("RECV", "lfg: result %s info %s", show(id), dumpTable(info))
        local countsOk, counts = lfgCall("GetSearchResultMemberCounts", id)
        if countsOk then
            store("RECV", "lfg: result %s counts %s", show(id), dumpTable(counts))
        end
        local leaderOk, leader = lfgCall("GetSearchResultLeaderInfo", id)
        if leaderOk then
            store("RECV", "lfg: result %s leader %s", show(id), dumpTable(leader))
        end
        local playerOk, player = lfgCall("GetSearchResultPlayerInfo", id, 1)
        if playerOk then
            store("RECV", "lfg: result %s player1 %s", show(id), dumpTable(player))
        end
        local memberOk, a, b, c = lfgCall("GetSearchResultMemberInfo", id, 1)
        if memberOk then
            store("RECV", "lfg: result %s member1 %s", show(id), showAll(a, b, c))
        end
    end
end

-- Search from the player's own key presses: a keyboard frame that lets every
-- key through, searching at most every 10 s while the test runs.
local keyFrame
local pendingKeyAction
local keySearch = { on = false, last = 0, tries = 0, blocked = 0 }

local function onKeyDown(_, key)
    if pendingKeyAction then
        local action = pendingKeyAction
        pendingKeyAction = nil
        action()
        if not keySearch.on then
            keyFrame:EnableKeyboard(false)
        end
        return
    end
    if not keySearch.on or GetTime() - keySearch.last < 10 then
        return
    end
    keySearch.last = GetTime()
    keySearch.tries = keySearch.tries + 1
    keySearch.pending = true
    local ok, err = lfgCall("Search", lfgCategory or 2)
    log(ok and "INFO" or "FAIL", "keysearch: Search after key %s (try %d) -> %s", show(key), keySearch.tries,
        ok and "called" or show(err))
    C_Timer.After(1, function()
        if keySearch.pending then
            keySearch.pending = false
            log("PASS", "keysearch: no ADDON_ACTION_BLOCKED within 1 s after try %d", keySearch.tries)
        end
    end)
end

local function cmdKeySearch(rest)
    if not keyFrame then
        keyFrame = CreateFrame("Frame", "ForeverGroupsProbeKeyFrame", UIParent)
        keyFrame:SetScript("OnKeyDown", onKeyDown)
    end
    keySearch.on = rest:match("^%s*off") == nil
    local ok, err = pcall(function()
        keyFrame:EnableKeyboard(keySearch.on)
        keyFrame:SetPropagateKeyboardInput(true)
    end)
    log(ok and "INFO" or "FAIL", "keysearch: %s %s", keySearch.on and "on" or "off", ok and "" or show(err))
    if keySearch.on then
        log("INFO", "keysearch: walk around or press keys for 30 s, then /fgp lfg keysearch off")
    end
end

-- Search from mouse actions in the 3D world: which of them WoW counts as the
-- player's own action (a hardware event) for a Group Finder search. Tries at
-- most every 5 s, never in combat.
local clickSearch = { on = false, hooked = false, last = 0, results = {} }

local function clickResult(source, field)
    local result = clickSearch.results[source] or { ok = 0, blocked = 0 }
    result[field] = result[field] + 1
    clickSearch.results[source] = result
end

local function clickTry(source)
    if not clickSearch.on or GetTime() - clickSearch.last < 5 or InCombatLockdown() then
        return
    end
    -- One action can fire several of these; a source with a verdict leaves
    -- the try to one without, so each is tested on its own.
    local known = clickSearch.results[source]
    if known and known.ok + known.blocked > 0 then
        return
    end
    clickSearch.last = GetTime()
    clickSearch.pending = source
    local ok, err = lfgCall("Search", lfgCategory or 2)
    log(ok and "INFO" or "FAIL", "clicksearch: Search from %s -> %s", source, ok and "called" or show(err))
    C_Timer.After(1, function()
        if clickSearch.pending == source then
            clickSearch.pending = nil
            clickResult(source, "ok")
            log("PASS", "clicksearch: %s allowed (no ADDON_ACTION_BLOCKED within 1 s)", source)
        end
    end)
end

local function hookClicks()
    if clickSearch.hooked then
        return
    end
    clickSearch.hooked = true
    if WorldFrame and WorldFrame.HookScript then
        WorldFrame:HookScript("OnMouseDown", function(_, button)
            clickTry("WorldFrame OnMouseDown " .. tostring(button))
        end)
    end
    local mouse = CreateFrame("Frame")
    local registered = pcall(mouse.RegisterEvent, mouse, "GLOBAL_MOUSE_DOWN")
    mouse:SetScript("OnEvent", function(_, _, button)
        clickTry("GLOBAL_MOUSE_DOWN " .. tostring(button))
    end)
    log("INFO", "clicksearch: GLOBAL_MOUSE_DOWN %s", registered and "registered" or "missing")
    local window = _G.ForeverGroupsFrame
    if window and window.HookScript then
        window:HookScript("OnEnter", function()
            clickTry("Forever Groups window OnEnter (hover)")
        end)
        if not window:IsMouseEnabled() then
            window:EnableMouse(true)
        end
    end
    for _, name in ipairs({ "CameraOrSelectOrMoveStart", "TurnOrActionStart", "CameraZoomIn", "CameraZoomOut",
        "UseAction", "ActionButtonDown", "InteractUnit" }) do
        if type(_G[name]) == "function" then
            hooksecurefunc(name, function()
                clickTry(name)
            end)
        else
            log("INFO", "clicksearch: %s missing", name)
        end
    end
end

local function cmdClickSearch(rest)
    clickSearch.on = rest:match("^%s*off") == nil
    if clickSearch.on then
        hookClicks()
        log("INFO", "clicksearch: on. About 5 s apart, a few times each: left-click and right-click the world, "
            .. "turn the camera with a mouse button held, scroll to zoom, click a spell on your action bar, "
            .. "right-click an NPC, click on a WoW window (bags, map), move the mouse onto the open Forever Groups "
            .. "window without clicking. Then /fgp clicksearch off")
        return
    end
    local parts = {}
    for source, result in pairs(clickSearch.results) do
        parts[#parts + 1] = source .. " ok=" .. result.ok .. " blocked=" .. result.blocked
    end
    log("INFO", "clicksearch: off. %s", #parts > 0 and table.concat(parts, "; ") or "no tries")
end

-- Searching filtered on one dungeon (activity). Two call shapes are tried,
-- because retail and classic pass the activity list in different places.
local filterTest

local function cmdSearchFor(rest)
    local variant, activity = rest:match("^%s*(%a)%s+(%d+)")
    activity = tonumber(activity)
    if not variant or not activity then
        log("WARN", "usage: /fgp lfg searchfor A|B <activityID>   (Deadmines = 799, Wailing Caverns = 796)")
        return
    end
    variant = variant:upper()
    local category = lfgCategory or 2
    local ok, err
    if variant == "A" then
        ok, err = lfgCall("Search", category, { activity })
    else
        ok, err = lfgCall("Search", category, nil, nil, nil, nil, nil, { activity })
    end
    filterTest = { variant = variant, activity = activity }
    log(ok and "INFO" or "FAIL", "searchfor %s: Search with activity %d -> %s", variant, activity,
        ok and "called" or show(err))
end

local function checkFilterTest()
    if not filterTest then
        return
    end
    local _, count, results = pcall(C_LFGList.GetSearchResults)
    if type(results) ~= "table" then
        return
    end
    local matching = 0
    for _, id in ipairs(results) do
        local _, info = lfgCall("GetSearchResultInfo", id)
        for _, activity in ipairs(type(info) == "table" and info.activityIDs or {}) do
            if activity == filterTest.activity then
                matching = matching + 1
                break
            end
        end
    end
    log(matching == #results and "PASS" or "WARN",
        "searchfor %s: %s results, %d of them for activity %d", filterTest.variant, show(count), matching,
        filterTest.activity)
    filterTest = nil
end

-- Applying to listed groups and listing yourself. Both have real effects, so
-- every test undoes itself: an application is cancelled after 5 s, a listing
-- removed after 10 s. "key" variants run on the next key press instead of the
-- command itself, to see whether a key press counts as player input.

local function lastResults()
    local _, _, results = pcall(C_LFGList.GetSearchResults)
    return type(results) == "table" and results or {}
end

local function cmdGroups()
    local shown = 0
    for _, id in ipairs(lastResults()) do
        local _, info = lfgCall("GetSearchResultInfo", id)
        local _, counts = lfgCall("GetSearchResultMemberCounts", id)
        if type(info) == "table" and (info.numMembers or 0) > 1 and type(counts) == "table" then
            shown = shown + 1
            log("INFO", "group %s: leader %s, %s members, activity %s, still needs T%s H%s D%s",
                show(id), show(info.leaderName), show(info.numMembers), dumpValue(info.activityIDs),
                show(counts.TANK_REMAINING), show(counts.HEALER_REMAINING), show(counts.DAMAGER_REMAINING))
            if shown >= 8 then
                break
            end
        end
    end
    if shown == 0 then
        log("WARN", "groups: no groups in the last search; search first (/fgp lfg searchfor B <activity>)")
    end
end

local function apply(id, context)
    local variants = {
        { "id, tank, healer, dps", function() return lfgCall("ApplyToGroup", id, false, false, true) end },
        { "id, comment, tank, healer, dps", function() return lfgCall("ApplyToGroup", id, "", false, false, true) end },
    }
    for _, variant in ipairs(variants) do
        local ok, err = variant[2]()
        log(ok and "INFO" or "WARN", "apply %s (%s) from %s -> %s", show(id), variant[1], context,
            ok and "called" or show(err))
        if ok then
            C_Timer.After(3, function()
                local _, a, b, c, d, e = lfgCall("GetApplicationInfo", id)
                log("INFO", "apply %s: application info after 3 s: %s", show(id), showAll(a, b, c, d, e))
                log("INFO", "apply %s: press any key to withdraw it again", show(id))
                pendingKeyAction = function()
                    local cancelOk, cancelErr = lfgCall("CancelApplication", id)
                    log(cancelOk and "INFO" or "FAIL", "apply %s: CancelApplication on a key press -> %s", show(id),
                        cancelOk and "called" or show(cancelErr))
                end
                keyFrame:EnableKeyboard(true)
            end)
            return
        end
    end
end

local function list(activity, context)
    local variants = {
        { "{activity}, 0, 0, false, false", function()
            return lfgCall("CreateListing", { activity }, 0, 0, false, false)
        end },
        { "{activity}", function() return lfgCall("CreateListing", { activity }) end },
        { "activity", function() return lfgCall("CreateListing", activity) end },
    }
    for _, variant in ipairs(variants) do
        local ok, err = variant[2]()
        log(ok and "INFO" or "WARN", "list %s (%s) from %s -> %s", show(activity), variant[1], context,
            ok and "called" or show(err))
        if ok then
            C_Timer.After(3, function()
                local _, entry = lfgCall("GetActiveEntryInfo")
                log(entry and "PASS" or "WARN", "list: GetActiveEntryInfo -> %s", dumpTable(entry))
            end)
            C_Timer.After(5, function()
                log("INFO", "list: press any key to remove the listing again")
                pendingKeyAction = function()
                    local removeOk, removeErr = lfgCall("RemoveListing")
                    log(removeOk and "INFO" or "FAIL", "list: RemoveListing on a key press -> %s",
                        removeOk and "called" or show(removeErr))
                end
                keyFrame:EnableKeyboard(true)
            end)
            return
        end
    end
end

local function onApplicationStatus(event, id, newStatus, oldStatus, groupName)
    log("EVENT", "%s result %s: %s -> %s (%s)", event, show(id), show(oldStatus), show(newStatus), show(groupName))
end

local function ensureKeyFrame()
    if keyFrame == nil then
        cmdKeySearch("")
        cmdKeySearch("off")
    end
end

local function cmdApplyOrList(word, rest)
    ensureKeyFrame()
    if word == "cancel" or word == "unlist" then
        local id = tonumber(rest:match("(%d+)"))
        local ok, err
        if word == "cancel" then
            ok, err = lfgCall("CancelApplication", id)
        else
            ok, err = lfgCall("RemoveListing")
        end
        log(ok and "INFO" or "FAIL", "%s %s from slash command -> %s", word, show(id), ok and "called" or show(err))
        return
    end
    local id = tonumber(rest:match("(%d+)"))
    if not id then
        log("WARN", "usage: /fgp lfg %s <%s>", word, word:find("list") and "activityID" or "resultID")
        return
    end
    local action = word:find("list") and list or apply
    if word:find("key$") then
        pendingKeyAction = function()
            action(id, "key press")
        end
        keyFrame:EnableKeyboard(true)
        log("INFO", "%s: press any key to run it", word)
    else
        action(id, "slash command")
    end
end

local function cmdLfg(rest)
    local word = rest:match("^(%S*)"):lower()
    if word == "info" then
        lfgInfo()
    elseif word == "search" then
        lfgSearch("slash command")
    elseif word == "searchlater" then
        log("INFO", "lfg: searching in 3s from a timer (no hardware event)")
        C_Timer.After(3, function()
            lfgSearch("timer")
        end)
    elseif word == "results" then
        lfgDumpResults()
    elseif word == "keysearch" then
        cmdKeySearch(rest:gsub("^%S+", ""))
    elseif word == "searchfor" then
        cmdSearchFor((rest:gsub("^%S+", "")))
    elseif word == "groups" then
        cmdGroups()
    elseif word == "apply" or word == "applykey" or word == "list" or word == "listkey" or word == "cancel"
        or word == "unlist" then
        cmdApplyOrList(word, (rest:gsub("^%S+", "")))
    else
        log("WARN", "usage: /fgp lfg info | search | searchlater | results | keysearch [off]"
            .. " | searchfor A|B <activityID> | groups | apply[key] <groupID> | cancel <groupID>"
            .. " | list[key] <activityID> | unlist")
    end
end

local function probeCall(path, ...)
    local fn = resolve(path)
    if type(fn) ~= "function" then
        return "missing"
    end
    local result = { pcall(fn, ...) }
    if not result[1] then
        return "error: " .. show(result[2])
    end
    local parts = {}
    for i = 2, table.maxn(result) do
        parts[#parts + 1] = dumpTable(result[i])
    end
    return #parts > 0 and table.concat(parts, " | ") or "(no returns)"
end

-- What Forever tells about the quests in the log: group size, elite/group
-- tags, objectives; and whether the Group Finder has categories besides
-- dungeons (for questing groups).
local function cmdQuests()
    local count = resolve("C_QuestLog.GetNumQuestLogEntries")
    if type(count) ~= "function" then
        log("FAIL", "quests: C_QuestLog.GetNumQuestLogEntries missing")
        return
    end
    log("INFO", "quests: GetNumQuestLogEntries -> %s", probeCall("C_QuestLog.GetNumQuestLogEntries"))
    log("INFO", "quests: Enum.QuestTag = %s", dumpTable(resolve("Enum.QuestTag")))
    local ok, entries = pcall(count)
    local quests = 0
    for index = 1, ok and tonumber(entries) or 0 do
        local infoOk, info = pcall(C_QuestLog.GetInfo, index)
        if infoOk and type(info) == "table" then
            store("INFO", "quests: GetInfo(%d) = %s", index, dumpTable(info))
            if info.isHeader then
                print(string.format("  [%s]", show(info.title)))
            elseif info.questID then
                quests = quests + 1
                local id = info.questID
                print(string.format("  %s (id %s, level %s, suggestedGroup %s)", show(info.title), show(id),
                    show(info.level), show(info.suggestedGroup)))
                store("INFO", "quests: %s C_QuestLog.GetQuestTagInfo -> %s", show(id),
                    probeCall("C_QuestLog.GetQuestTagInfo", id))
                store("INFO", "quests: %s GetQuestTagInfo -> %s", show(id), probeCall("GetQuestTagInfo", id))
                store("INFO", "quests: %s C_QuestLog.GetQuestObjectives -> %s", show(id),
                    probeCall("C_QuestLog.GetQuestObjectives", id))
                store("INFO", "quests: %s C_QuestLog.IsPushableQuest -> %s", show(id),
                    probeCall("C_QuestLog.IsPushableQuest", id))
                store("INFO", "quests: %s C_QuestLog.GetQuestDifficultyLevel -> %s", show(id),
                    probeCall("C_QuestLog.GetQuestDifficultyLevel", id))
                store("INFO", "quests: %s C_QuestLog.IsComplete -> %s", show(id),
                    probeCall("C_QuestLog.IsComplete", id))
            end
        else
            log("WARN", "quests: GetInfo(%d) -> %s", index, show(info))
        end
    end
    log("INFO", "quests: %d quests dumped (details in the saved log)", quests)

    local catOk, categories = lfgCall("GetAvailableCategories")
    if not catOk or type(categories) ~= "table" then
        log("FAIL", "quests: GetAvailableCategories -> %s", show(categories))
        return
    end
    for _, id in ipairs(categories) do
        local infoOk, info = lfgCall("GetLfgCategoryInfo", id)
        local actOk, activities = lfgCall("GetAvailableActivities", id)
        local names = {}
        for i, activity in ipairs(actOk and type(activities) == "table" and activities or {}) do
            local aOk, aInfo = lfgCall("GetActivityInfoTable", activity)
            if i <= 12 then
                names[#names + 1] = show(activity) .. "=" .. dumpValue(aOk and type(aInfo) == "table"
                    and (aInfo.fullName or aInfo.shortName) or aInfo)
            end
        end
        log("INFO", "quests: lfg category %s %s: %d activities: %s", show(id),
            infoOk and dumpTable(info) or show(info), actOk and type(activities) == "table" and #activities or 0,
            table.concat(names, ", "))
    end
end

-- How Forever tells a character's specialization: retail specs, classic
-- talent trees, or neither.
local function cmdSpec()
    local _, classToken = UnitClass("player")
    log("INFO", "spec: class %s, level %s", show(classToken), show(UnitLevel("player")))
    for _, path in ipairs({ "GetSpecialization", "GetNumSpecializations", "GetSpecializationRole",
        "C_SpecializationInfo.GetSpecialization", "C_SpecializationInfo.GetSpecializationInfo",
        "GetActiveSpecGroup", "GetNumTalentTabs", "GetTalentTabInfo", "GetPrimaryTalentTree",
        "C_ClassTalents.GetActiveConfigID", "UnitCharacterPoints", "GetUnspentTalentPoints",
        "GetInspectSpecialization", "C_LFGList.GetPlayerInfo" }) do
        log("INFO", "spec: %s %s", path, type(resolve(path)) == "function" and "present" or "missing")
    end
    log("INFO", "spec: GetSpecialization() -> %s", probeCall("GetSpecialization"))
    log("INFO", "spec: GetNumSpecializations() -> %s", probeCall("GetNumSpecializations"))
    for i = 1, 4 do
        log("INFO", "spec: GetSpecializationInfo(%d) -> %s", i, probeCall("GetSpecializationInfo", i))
        log("INFO", "spec: GetSpecializationRole(%d) -> %s", i, probeCall("GetSpecializationRole", i))
    end
    log("INFO", "spec: GetActiveSpecGroup() -> %s", probeCall("GetActiveSpecGroup"))
    log("INFO", "spec: GetNumTalentTabs() -> %s", probeCall("GetNumTalentTabs"))
    for i = 1, 4 do
        log("INFO", "spec: GetTalentTabInfo(%d) -> %s", i, probeCall("GetTalentTabInfo", i))
    end
    log("INFO", "spec: GetPrimaryTalentTree() -> %s", probeCall("GetPrimaryTalentTree"))
    log("INFO", "spec: GetNumTalentGroups() -> %s", probeCall("GetNumTalentGroups"))
    log("INFO", "spec: GetActiveTalentGroup() -> %s", probeCall("GetActiveTalentGroup"))
    for group = 1, 2 do
        for i = 1, 3 do
            log("INFO", "spec: GetTalentTabInfo(%d, false, false, %d) -> %s", i, group,
                probeCall("GetTalentTabInfo", i, false, false, group))
        end
    end
    log("INFO", "spec: UnitCharacterPoints(player) -> %s", probeCall("UnitCharacterPoints", "player"))
    log("INFO", "spec: GetUnspentTalentPoints() -> %s", probeCall("GetUnspentTalentPoints"))
    log("INFO", "spec: UnitGroupRolesAssigned(player) -> %s", probeCall("UnitGroupRolesAssigned", "player"))
end

-- The talent tree: which nodes have points and where they sit, to see
-- whether the tree is split into sections (like the classic three trees).
local function cmdTalents()
    log("INFO", "talents: C_SpecializationInfo.GetSpecialization() -> %s",
        probeCall("C_SpecializationInfo.GetSpecialization"))
    log("INFO", "talents: C_SpecializationInfo.GetSpecializationInfo(1) -> %s",
        probeCall("C_SpecializationInfo.GetSpecializationInfo", 1))
    local getConfig = resolve("C_ClassTalents.GetActiveConfigID")
    local ok, configID = pcall(getConfig or error)
    log("INFO", "talents: active config -> %s", show(configID))
    if not ok or not configID then
        return
    end
    local infoOk, config = pcall(C_Traits.GetConfigInfo, configID)
    log("INFO", "talents: GetConfigInfo -> %s", infoOk and dumpTable(config) or show(config))
    local trees = infoOk and type(config) == "table" and config.treeIDs or {}
    for _, treeID in ipairs(trees) do
        log("INFO", "talents: tree %s info -> %s", show(treeID), probeCall("C_Traits.GetTreeInfo", configID, treeID))
        local nodesOk, nodes = pcall(C_Traits.GetTreeNodes, treeID)
        nodes = nodesOk and type(nodes) == "table" and nodes or {}
        local purchased, subTrees, minX, maxX = 0, {}, math.huge, -math.huge
        for _, nodeID in ipairs(nodes) do
            local nOk, node = pcall(C_Traits.GetNodeInfo, configID, nodeID)
            if nOk and type(node) == "table" and node.ID and node.ID ~= 0 then
                minX, maxX = math.min(minX, node.posX or 0), math.max(maxX, node.posX or 0)
                if node.subTreeID then
                    subTrees[node.subTreeID] = true
                end
                local spell = ""
                local entryID = node.activeEntry and node.activeEntry.entryID or (node.entryIDs or {})[1]
                if entryID then
                    local eOk, entry = pcall(C_Traits.GetEntryInfo, configID, entryID)
                    local dOk, def = pcall(C_Traits.GetDefinitionInfo, eOk and entry and entry.definitionID or 0)
                    local spellID = dOk and type(def) == "table" and def.spellID
                    if spellID and C_Spell and C_Spell.GetSpellName then
                        spell = show(C_Spell.GetSpellName(spellID))
                    end
                end
                local ranks = node.ranksPurchased or node.currentRank or 0
                if ranks > 0 then
                    purchased = purchased + ranks
                end
                store("INFO", "talents: node %s x=%s y=%s ranks=%s/%s sub=%s type=%s %s", show(nodeID),
                    show(node.posX), show(node.posY), show(ranks), show(node.maxRanks), show(node.subTreeID),
                    show(node.type), spell)
            end
        end
        local subs = {}
        for id in pairs(subTrees) do
            subs[#subs + 1] = show(id) .. "=" .. probeCall("C_Traits.GetSubTreeInfo", configID, id)
        end
        log("INFO", "talents: tree %s: %d nodes, %d points spent, x from %s to %s, sub trees: %s", show(treeID),
            #nodes, purchased, show(minX), show(maxX), #subs > 0 and table.concat(subs, "; ") or "none")
    end
end

-- Whether another player's talents can be read: inspect a unit, wait for
-- INSPECT_READY, then read the inspect talent config (points per tree, by
-- the same x columns as the player's own tree).
local inspecting

local function readInspect(unit)
    do
    -- Item level: WoW's own numbers, then the average of the equipped items' levels
    -- read from their links (slots 1-17 without the shirt, 4).
        log("INFO", "ilvl: GetAverageItemLevel() (own) -> %s", probeCall("GetAverageItemLevel"))
        log("INFO", "ilvl: C_PaperDollInfo.GetInspectItemLevel(%s) -> %s", unit,
            probeCall("C_PaperDollInfo.GetInspectItemLevel", unit))
        local detailed = resolve("C_Item.GetDetailedItemLevelInfo") or resolve("GetDetailedItemLevelInfo")
        local links, total, counted = 0, 0, 0
        for slot = 1, 17 do
            if slot ~= 4 then
                local ok, link = pcall(resolve("GetInventoryItemLink") or function() end, unit, slot)
                if ok and type(link) == "string" and not isSecret(link) then
                    links = links + 1
                    local lok, level = pcall(detailed or function() end, link)
                    if lok and type(level) == "number" then
                        total, counted = total + level, counted + 1
                    end
                    if slot == 1 then
                        log("INFO", "ilvl: slot 1 link %s, level %s", link, lok and show(level) or "error")
                    end
                end
            end
        end
        log(links > 0 and "PASS" or "WARN", "ilvl: %s: %d slots with an item link, %d with a level, average %s", unit,
            links, counted, counted > 0 and string.format("%.1f", total / counted) or "-")
    end
    log("INFO", "inspect: GetInspectSpecialization(%s) -> %s", unit, probeCall("GetInspectSpecialization", unit))
    log("INFO", "inspect: C_Traits.HasValidInspectData() -> %s", probeCall("C_Traits.HasValidInspectData"))
    local consts = resolve("Constants.TraitConsts")
    local configID = type(consts) == "table" and consts.INSPECT_TRAIT_CONFIG_ID or nil
    log("INFO", "inspect: Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID -> %s", show(configID))
    local export = resolve("C_Traits.GenerateInspectImportString")
    if type(export) == "function" then
        local ok, text = pcall(export, unit)
        log("INFO", "inspect: GenerateInspectImportString -> %s", ok and (type(text) == "string"
            and (#text .. " chars: " .. text:sub(1, 60)) or show(text)) or ("error: " .. show(text)))
    else
        log("INFO", "inspect: GenerateInspectImportString missing")
    end
    if not configID then
        return
    end
    local infoOk, config = pcall(C_Traits.GetConfigInfo, configID)
    log("INFO", "inspect: GetConfigInfo(%s) -> %s", show(configID), infoOk and dumpTable(config) or show(config))
    local trees = infoOk and type(config) == "table" and config.treeIDs or {}
    for _, treeID in ipairs(trees) do
        local nodesOk, nodes = pcall(C_Traits.GetTreeNodes, treeID)
        nodes = nodesOk and type(nodes) == "table" and nodes or {}
        local points, readable = { 0, 0, 0 }, 0
        for _, nodeID in ipairs(nodes) do
            local nOk, node = pcall(C_Traits.GetNodeInfo, configID, nodeID)
            if nOk and type(node) == "table" and node.ID and node.ID ~= 0 then
                readable = readable + 1
                local ranks = node.ranksPurchased or 0
                if not isSecret(ranks) and type(ranks) == "number" and ranks > 0 and type(node.posX) == "number" then
                    local tree = node.posX < 4000 and 1 or node.posX < 8000 and 2 or 3
                    points[tree] = points[tree] + ranks
                end
            end
        end
        log(points[1] + points[2] + points[3] > 0 and "PASS" or "WARN",
            "inspect: tree %s: %d nodes, %d readable, points per tree %d / %d / %d", show(treeID), #nodes,
            readable, points[1], points[2], points[3])
    end
end

local function onInspectReady(_, guid)
    if not inspecting then
        return
    end
    log("EVENT", "INSPECT_READY %s (asked %s)", show(guid), show(inspecting.guid))
    if guid == inspecting.guid then
        local unit = inspecting.unit
        inspecting = nil
        readInspect(unit)
        local clear = resolve("ClearInspectPlayer")
        if type(clear) == "function" then
            pcall(clear)
        end
    end
end

local function cmdInspect(rest)
    local unit = rest ~= "" and rest or (UnitExists("target") and "target" or "party1")
    if not UnitExists(unit) then
        log("FAIL", "inspect: no %s; target a party member or use /fgp inspect party1", unit)
        return
    end
    log("INFO", "inspect: %s = %s, player=%s, CanInspect -> %s, in inspect range -> %s", unit,
        show(UnitName(unit)), show(UnitIsPlayer(unit)), probeCall("CanInspect", unit),
        probeCall("CheckInteractDistance", unit, 1))
    local notify = resolve("NotifyInspect")
    if type(notify) ~= "function" then
        log("FAIL", "inspect: NotifyInspect missing")
        return
    end
    inspecting = { unit = unit, guid = UnitGUID(unit) }
    local ok, err = pcall(notify, unit)
    log(ok and "INFO" or "FAIL", "inspect: NotifyInspect(%s) -> %s", unit, ok and "sent" or show(err))
    C_Timer.After(5, function()
        if inspecting and inspecting.guid == UnitGUID(unit) then
            inspecting = nil
            log("FAIL", "inspect: no INSPECT_READY within 5 s (too far away?)")
        end
    end)
end

-- The /fgp lfgapi checks live in their own block: the file is near Lua's
-- limit of 200 locals in one chunk.
local cmdLfgApi, checkApiTest, checkTwice, checkGap
do
    -- /fgp lfgapi: every Group Finder function and Blizzard's own finder code,
    -- then test searches for one dungeon (Ruins of Lordaeron), plain or with the
    -- server-side filter; each search is its own command (a slash command counts
    -- as player input).
    local RUINS_OF_LORDAERON = 1982
    local LFG_TABLES = { "C_LFGList", "C_LFGInfo", "C_LFGBrowse", "C_LFGListBrowse", "C_LFGFinder" }
    local FINDER_PREFIXES = { "LFGListSearchPanel", "LFGListFrame", "LFGListUtil", "LFGBrowse", "LFGList_",
        "LFG_LIST_SEARCH", "LFG_LIST_TOO_MANY", "LFG_LIST_MAX", "MAX_LFG_LIST" }
    local apiTest

    local function functionNames(t)
        local names = {}
        for name, value in pairs(t) do
            if type(value) == "function" then
                names[#names + 1] = tostring(name)
            end
        end
        table.sort(names)
        return names
    end

    local function finderGlobals()
        local names = {}
        for name, value in pairs(_G) do
            if type(name) == "string" then
                for _, prefix in ipairs(FINDER_PREFIXES) do
                    if name:sub(1, #prefix) == prefix then
                        local shown = type(value) == "function" and (name .. "()")
                            or ((type(value) == "string" or type(value) == "number")
                                and (name .. "=" .. tostring(value)))
                            or (name .. ":" .. type(value))
                        names[#names + 1] = shown
                        break
                    end
                end
            end
        end
        table.sort(names)
        return names
    end

    local function apiSearch(mode)
        local languages
        local _, offered = lfgCall("GetAvailableLanguageSearchFilter")
        if type(offered) == "table" then
            languages = {}
            for _, code in ipairs(offered) do
                languages[code] = true
            end
        end
        local advanced
        if mode == "heal" or mode == "dps" or mode == "tank" or mode == "healdps" then
            local _, base = lfgCall("GetAdvancedFilter")
            advanced = {}
            for key, value in pairs(type(base) == "table" and base or {}) do
                advanced[key] = value
            end
            local _, info = lfgCall("GetActivityInfoTable", RUINS_OF_LORDAERON)
            local group = type(info) == "table" and info.groupFinderActivityGroupID
            advanced.activities = group and { group } or {}
            advanced.needsHealer = mode == "heal" or mode == "healdps"
            advanced.needsDamage = mode == "dps" or mode == "healdps"
            advanced.needsTank = mode == "tank"
        end
        apiTest = { mode = mode, at = GetTime() }
        local ok, err = lfgCall("Search", 2, 0, 0, languages, false, advanced, { RUINS_OF_LORDAERON })
        log(ok and "INFO" or "FAIL", "lfgapi %s: Search for Ruins of Lordaeron%s -> %s", mode,
            advanced and (" with " .. dumpValue(advanced)) or "", ok and "called" or show(err))
    end

    -- The quests in the log: their Group Finder activity, whether WoW calls them
    -- elite, and the first one with an activity to search for.
    local function questActivities()
        local first
        local countOk, count = pcall(C_QuestLog.GetNumQuestLogEntries)
        count = countOk and tonumber(count) or 0
        for index = 1, count do
            local ok, info = pcall(C_QuestLog.GetInfo, index)
            if ok and type(info) == "table" and not info.isHeader and info.questID then
                local _, activity = lfgCall("GetActivityIDForQuestID", info.questID)
                local eliteOk, elite = pcall(resolve("C_QuestLog.IsEliteQuest") or error, info.questID)
                store("INFO", "lfgapi quest %s \"%s\": activity %s, suggestedGroup %s, IsEliteQuest %s",
                    show(info.questID), show(info.title), show(activity), show(info.suggestedGroup),
                    eliteOk and show(elite) or "missing")
                if activity and not first then
                    first = { questID = info.questID, title = info.title, activity = activity }
                end
            end
        end
        return first
    end

    local function apiQuestSearch(rest)
        local quest = questActivities()
        local questID = tonumber(rest)
        if questID then
            local _, activity = lfgCall("GetActivityIDForQuestID", questID)
            quest = { questID = questID, title = "#" .. questID, activity = activity }
        end
        if not quest or not quest.activity then
            log("FAIL", "lfgapi quest: no quest in the log has a Group Finder activity")
            return
        end
        local _, info = lfgCall("GetActivityInfoTable", quest.activity)
        local category = type(info) == "table" and info.categoryID or 116
        local set, setErr = lfgCall("SetSearchToQuestID", quest.questID)
        apiTest = { mode = "quest", at = GetTime(), questID = quest.questID }
        local ok, err = lfgCall("Search", category)
        log(ok and "INFO" or "FAIL", "lfgapi quest: SetSearchToQuestID(%s \"%s\") -> %s; Search(category %s) -> %s",
            show(quest.questID), show(quest.title), set and "ok" or show(setErr), show(category),
            ok and "called" or show(err))
    end

    -- Two searches from one command, straight after each other: Ruins of
    -- Lordaeron, then Wailing Caverns. Does WoW run both (two result events,
    -- each with its own dungeon), or does the second replace or fail the first?
    local twiceTest

    local function apiTwice()
        twiceTest = { at = GetTime(), events = 0 }
        local first = { lfgCall("Search", 2, 0, 0, nil, false, nil, { RUINS_OF_LORDAERON }) }
        local second = { lfgCall("Search", 2, 0, 0, nil, false, nil, { 796 }) }
        log("INFO", "lfgapi twice: first Search -> %s %s, second Search -> %s %s", show(first[1]), show(first[2]),
            show(second[1]), show(second[2]))
    end

    function checkTwice(event)
        if not twiceTest or GetTime() - twiceTest.at > 10 then
            return
        end
        twiceTest.events = twiceTest.events + 1
        local _, _, results = pcall(C_LFGList.GetSearchResults)
        local ruins, caverns = 0, 0
        for _, id in ipairs(type(results) == "table" and results or {}) do
            local _, info = lfgCall("GetSearchResultInfo", id)
            for _, activity in ipairs(type(info) == "table" and info.activityIDs or {}) do
                ruins = ruins + (activity == RUINS_OF_LORDAERON and 1 or 0)
                caverns = caverns + (activity == 796 and 1 or 0)
            end
        end
        log("RECV", "lfgapi twice: %s #%d after %.2f s: %d results, %d Ruins, %d Wailing Caverns", event,
            twiceTest.events, GetTime() - twiceTest.at, type(results) == "table" and #results or 0, ruins, caverns)
    end

    -- How soon a search may follow the previous one: for 30 s every key press
    -- (at most every 0.2 s) searches, Ruins of Lordaeron and Wailing Caverns in
    -- turn; each result or failure is matched to its search and gap.
    local GAP_TIME, GAP_MIN = 30, 0.2
    local gapTest, gapFrame
    local gapMin = GAP_MIN

    local function gapSearch(source)
        local now = GetTime()
        local gap = now - gapTest.last
        gapTest.last = now
        gapTest.count = gapTest.count + 1
        local activity = gapTest.count % 2 == 1 and RUINS_OF_LORDAERON or 796
        gapTest.searches[#gapTest.searches + 1] = { number = gapTest.count, at = now, gap = gap, activity = activity }
        local ok, err = lfgCall("Search", 2, 0, 0, nil, false, nil, { activity })
        log("INFO", "lfgapi gap: search %d (%s, %s) %.2f s after the previous -> %s", gapTest.count,
            activity == 796 and "Wailing Caverns" or "Ruins", source, gap, ok and "called" or show(err))
    end

    local function apiGap(arg)
        gapMin = math.max(GAP_MIN, tonumber(arg) or GAP_MIN)
        if not gapFrame then
            gapFrame = CreateFrame("Frame", "ForeverGroupsProbeGapFrame", UIParent)
            gapFrame:SetScript("OnKeyDown", function()
                if gapTest and GetTime() < gapTest.ends and GetTime() - gapTest.last >= gapMin then
                    gapSearch("key")
                end
            end)
            pcall(gapFrame.SetPropagateKeyboardInput, gapFrame, true)
        end
        gapTest = { ends = GetTime() + GAP_TIME, last = -math.huge, count = 0, searches = {} }
        pcall(gapFrame.EnableKeyboard, gapFrame, true)
        gapSearch("command")
        log("INFO", "lfgapi gap: for %d s a key press searches when %.1f s have passed; keep pressing keys",
            GAP_TIME, gapMin)
        C_Timer.After(GAP_TIME + 3, function()
            pcall(gapFrame.EnableKeyboard, gapFrame, false)
            log("INFO", "lfgapi gap: done after %d searches", gapTest and gapTest.count or 0)
            gapTest = nil
        end)
    end

    function checkGap(event)
        if not gapTest then
            return
        end
        local last = gapTest.searches[#gapTest.searches]
        if not last then
            return
        end
        if event == "LFG_LIST_SEARCH_FAILED" then
            log("RECV", "lfgapi gap: FAILED after search %d (%.2f s after the previous)", last.number, last.gap)
            return
        end
        local _, _, results = pcall(C_LFGList.GetSearchResults)
        local ruins, caverns = 0, 0
        for _, id in ipairs(type(results) == "table" and results or {}) do
            local _, info = lfgCall("GetSearchResultInfo", id)
            for _, activity in ipairs(type(info) == "table" and info.activityIDs or {}) do
                ruins = ruins + (activity == RUINS_OF_LORDAERON and 1 or 0)
                caverns = caverns + (activity == 796 and 1 or 0)
            end
        end
        local fits = (last.activity == 796 and caverns > ruins) or (last.activity ~= 796 and ruins > caverns)
        log("RECV", "lfgapi gap: results %.2f s after search %d (%.2f s after the previous): %d Ruins, %d Caverns"
            .. " -> %s",
            GetTime() - last.at, last.number, last.gap, ruins, caverns, fits and "this search" or "an older search")
    end

    -- Who is in the listed groups of the last search, member by member.
    local function apiMembers()
        local shown = 0
        local _, _, results = pcall(C_LFGList.GetSearchResults)
        for _, id in ipairs(type(results) == "table" and results or {}) do
            local _, info = lfgCall("GetSearchResultInfo", id)
            if type(info) == "table" and (info.numMembers or 0) > 1 and shown < 4 then
                shown = shown + 1
                for member = 1, info.numMembers do
                    local _, player = lfgCall("GetSearchResultPlayerInfo", id, member)
                    store("INFO", "lfgapi members: group %s member %d -> %s", show(id), member, dumpValue(player))
                end
                local _, a, b, c = lfgCall("GetSearchResultFriends", id)
                store("INFO", "lfgapi members: group %s friends -> %s | %s | %s", show(id), dumpValue(a), dumpValue(b),
                    dumpValue(c))
            end
        end
        log(shown > 0 and "INFO" or "WARN", "lfgapi members: %d groups read (search first)", shown)
    end

    function cmdLfgApi(rest)
        local mode = (rest or ""):lower()
        if mode == "" then
            for _, path in ipairs(LFG_TABLES) do
                local t = resolve(path)
                local names = type(t) == "table" and table.concat(functionNames(t), ", ") or type(t)
                store("INFO", "lfgapi: %s: %s", path, names)
            end
            store("INFO", "lfgapi: finder globals: %s", table.concat(finderGlobals(), ", "))
            for _, name in ipairs({ "GetAdvancedFilter", "GetSearchResultsCount", "GetFilteredSearchResults",
                "GetLanguageSearchFilter", "GetDefaultLanguageSearchFilter" }) do
                if type(resolve("C_LFGList." .. name)) == "function" then
                    store("INFO", "lfgapi: C_LFGList.%s() -> %s", name, probeCall("C_LFGList." .. name))
                end
            end
            local roles = resolve("C_LFGListRoles")
            store("INFO", "lfgapi: C_LFGListRoles: %s",
                type(roles) == "table" and table.concat(functionNames(roles), ", ")
                or type(roles))
            for _, path in ipairs({ "C_LFGListRoles.GetRoles", "C_LFGListRoles.GetSavedRoles",
                "C_LFGList.GetAvailableRoles", "C_LFGList.GetRoleCheckInfo", "C_LFGInfo.GetLevelUpInstances",
                "IsTrialAccount", "IsVeteranTrialAccount", "IsRestrictedAccount" }) do
                if type(resolve(path)) == "function" then
                    store("INFO", "lfgapi: %s() -> %s", path, probeCall(path))
                else
                    store("INFO", "lfgapi: %s missing", path)
                end
            end
            log("INFO", "lfgapi: stored; then /fgp lfgapi plain | heal | dps | quest | members")
            return
        end
        local word, arg = mode:match("^(%S+)%s*(.-)$")
        if word == "quest" then
            apiQuestSearch(arg)
        elseif word == "members" then
            apiMembers()
        elseif word == "twice" then
            apiTwice()
        elseif word == "gap" then
            apiGap(arg)
        elseif word == "plain" or word == "heal" or word == "dps" or word == "tank" or word == "healdps" then
            apiSearch(word)
        else
            log("FAIL", "lfgapi: use /fgp lfgapi, or plain | heal | dps | tank | quest [questID] | members")
        end
    end

    function checkApiTest()
        if not apiTest then
            return
        end
        local test = apiTest
        apiTest = nil
        local _, count, results = pcall(C_LFGList.GetSearchResults)
        results = type(results) == "table" and results or {}
        if test.mode == "quest" then
            local forQuest, solo = 0, 0
            for _, id in ipairs(results) do
                local _, info = lfgCall("GetSearchResultInfo", id)
                if type(info) == "table" then
                    forQuest = forQuest + (info.questID == test.questID and 1 or 0)
                    solo = solo + ((info.numMembers or 0) <= 1 and 1 or 0)
                    if forQuest + solo <= 3 then
                        store("INFO", "lfgapi quest: result %s -> %s", show(id), dumpValue(info))
                    end
                end
            end
            log("RECV", "lfgapi quest: %s found, %d returned, %d with questID %s, %d solo", show(count), #results,
                forQuest, show(test.questID), solo)
            return
        end
        local ruins, solo, needing, other = 0, 0, 0, 0
        local roleKey = ({ heal = "HEALER_REMAINING", dps = "DAMAGER_REMAINING", tank = "TANK_REMAINING" })[test.mode]
        local both, healOnly, dpsOnly = 0, 0, 0
        for _, id in ipairs(results) do
            local _, info = lfgCall("GetSearchResultInfo", id)
            local _, counts = lfgCall("GetSearchResultMemberCounts", id)
            local forRuins = false
            for _, activity in ipairs(type(info) == "table" and info.activityIDs or {}) do
                forRuins = forRuins or activity == RUINS_OF_LORDAERON
            end
            if forRuins then
                ruins = ruins + 1
            else
                other = other + 1
            end
            if type(info) == "table" and (info.numMembers or 0) > 1 and type(counts) == "table" then
                local heal, dps = (counts.HEALER_REMAINING or 0) > 0, (counts.DAMAGER_REMAINING or 0) > 0
                both = both + ((heal and dps) and 1 or 0)
                healOnly = healOnly + ((heal and not dps) and 1 or 0)
                dpsOnly = dpsOnly + ((dps and not heal) and 1 or 0)
            end
            if type(info) == "table" and (info.numMembers or 0) <= 1 then
                solo = solo + 1
            elseif roleKey and type(counts) == "table" and (counts[roleKey] or 0) > 0 then
                needing = needing + 1
            end
        end
        log("RECV", "lfgapi %s: %s found, %d returned in %.1f s: %d for Ruins, %d for other activities, %d solo%s",
            test.mode, show(count), #results, GetTime() - test.at, ruins, other, solo,
            roleKey and string.format(", %d groups with a %s place", needing, test.mode) or "")
        log("RECV", "lfgapi %s: groups needing healer and DPS %d, only a healer %d, only DPS %d", test.mode, both,
            healOnly, dpsOnly)
    end
end

-- /fgp languages: what Forever Groups assumes about game languages. The
-- client's language and the languages the Group Finder offers; whether a
-- whisper's GUID gives the whisperer's class (GetPlayerInfoByGUID); and
-- whether the server filters search results by the lister's language
-- (own | ru | all: one search each, counting Cyrillic leader names).
local languageProbe = {}

do
    local whisperUntil = 0
    local test

    local function cyrillic(name)
        return type(name) == "string" and not isSecret(name) and name:find("[\208\209][\128-\191]") ~= nil
    end

    local function classOfGuid(guid)
        local fn = _G.GetPlayerInfoByGUID
        if type(fn) ~= "function" then
            return "GetPlayerInfoByGUID missing"
        end
        local ok, localized, token = pcall(fn, guid)
        return ok and string.format("%s / %s", show(localized), show(token)) or ("error " .. show(localized))
    end

    function languageProbe.cmd(rest)
        local mode = (rest or ""):match("^%s*(%S*)") or ""
        if mode == "" then
            log("INFO", "languages: GetLocale = %s", show(GetLocale and GetLocale()))
            local _, offered = lfgCall("GetAvailableLanguageSearchFilter")
            log("INFO", "languages: offered = %s", dumpValue(offered))
            local _, defaults = lfgCall("GetDefaultLanguageSearchFilter")
            log("INFO", "languages: default filter = %s", dumpValue(defaults))
            local guidOk, guid = pcall(UnitGUID, "player")
            log("INFO", "languages: own GUID %s -> class %s", show(guidOk and guid), classOfGuid(guidOk and guid))
            whisperUntil = GetTime() + 600
            log("INFO", "languages: for 10 minutes every whisper you get logs the sender's class from its GUID; "
                .. "then /fgp languages own, /fgp languages ru and /fgp languages all (one search each)")
            return
        end
        local filter
        if mode == "ru" then
            filter = { ruRU = true }
        elseif mode == "all" then
            local _, offered = lfgCall("GetAvailableLanguageSearchFilter")
            filter = {}
            for _, code in ipairs(type(offered) == "table" and offered or {}) do
                filter[code] = true
            end
        elseif mode ~= "own" then
            log("FAIL", "languages: use /fgp languages, or own | ru | all")
            return
        end
        local _, activities = lfgCall("GetAvailableActivities", 2)
        activities = type(activities) == "table" and activities or {}
        test = { mode = mode, at = GetTime() }
        local ok, err = lfgCall("Search", 2, 0, 0, filter, false, nil, activities)
        log(ok and "INFO" or "FAIL", "languages %s: Search over %d dungeon activities with filter %s -> %s", mode,
            #activities, dumpValue(filter), ok and "called" or show(err))
    end

    function languageProbe.check()
        if not test then
            return
        end
        local current = test
        test = nil
        local _, count, results = pcall(C_LFGList.GetSearchResults)
        results = type(results) == "table" and results or {}
        local names, sample = 0, {}
        for _, id in ipairs(results) do
            local _, info = lfgCall("GetSearchResultInfo", id)
            local leader = type(info) == "table" and info.leaderName or nil
            if cyrillic(leader) then
                names = names + 1
                if #sample < 5 then
                    sample[#sample + 1] = leader
                end
            end
        end
        log("RECV", "languages %s: %s found, %d returned in %.1f s, %d with a Cyrillic name%s", current.mode,
            show(count), #results, GetTime() - current.at, names,
            #sample > 0 and (" (" .. table.concat(sample, ", ") .. ")") or "")
    end

    function languageProbe.onWhisper(...)
        if GetTime() > whisperUntil then
            return
        end
        local sender, guid = select(2, ...), select(12, ...)
        if isSecret(guid) or isSecret(sender) then
            log("WARN", "languages: whisper with a secret sender or GUID")
            return
        end
        log("RECV", "languages: whisper from %s, GUID %s -> class %s", show(sender), show(guid),
            guid and classOfGuid(guid) or "no GUID")
    end
end

local function onLfgResults(event)
    log("EVENT", "%s%s", event, keySearch.on and " (keysearch active)" or "")
    checkFilterTest()
    checkApiTest()
    languageProbe.check()
    checkTwice(event)
    checkGap(event)
    lfgDumpResults()
end

local function onLfgFailed(event, reason)
    log("FAIL", "%s reason=%s", event, show(reason))
    checkTwice(event)
    checkGap(event)
end

-- Accepting a party invite from the invite event itself (no click): what
-- Forever Groups would do for the leader of a proposal the player accepted.
local autoAccept = { on = false, until_ = 0 }

local function cmdAutoAccept(rest)
    autoAccept.on = rest:match("^%s*off") == nil
    autoAccept.until_ = GetTime() + 600
    log("INFO", "autoaccept: %s. AcceptGroup=%s StaticPopup_Hide=%s StaticPopup_Visible=%s", autoAccept.on and "on"
        or "off", type(_G.AcceptGroup), type(_G.StaticPopup_Hide), type(_G.StaticPopup_Visible))
    if autoAccept.on then
        log("INFO", "autoaccept: leave your group and let someone invite you within 10 min; do NOT click the popup")
    end
end

local function tryAutoAccept(inviter)
    if not autoAccept.on or GetTime() > autoAccept.until_ then
        return
    end
    autoAccept.on = false
    local visible = type(_G.StaticPopup_Visible) == "function" and show(_G.StaticPopup_Visible("PARTY_INVITE")) or "?"
    autoAccept.pending = true
    local ok, err = pcall(_G.AcceptGroup)
    log(ok and "INFO" or "FAIL", "autoaccept: AcceptGroup() for %s -> %s (popup was %s)", show(inviter),
        ok and "called" or show(err), visible)
    local hideOk, hideErr = pcall(_G.StaticPopup_Hide, "PARTY_INVITE")
    log(hideOk and "INFO" or "FAIL", "autoaccept: StaticPopup_Hide(PARTY_INVITE) -> %s",
        hideOk and "called" or show(hideErr))
    C_Timer.After(3, function()
        autoAccept.pending = false
        local popup = type(_G.StaticPopup_Visible) == "function" and show(_G.StaticPopup_Visible("PARTY_INVITE")) or "?"
        if IsInGroup() then
            log("PASS", "autoaccept: in a group of %s after 3 s, invite popup %s", show(GetNumGroupMembers()), popup)
        else
            log("FAIL", "autoaccept: not in a group after 3 s, invite popup %s", popup)
        end
    end)
end

-- Which dungeon background pictures (the dungeon finder's art) the client
-- has: a window with each dungeon's candidates side by side, and what the
-- LFG dungeon list calls their texture.
local IMAGE_DUNGEONS = {
    { "Ragefire Chasm", "RAGEFIRECHASM" }, { "Wailing Caverns", "WAILINGCAVERNS" },
    { "The Deadmines", "DEADMINES" }, { "Shadowfang Keep", "SHADOWFANGKEEP" },
    { "Blackfathom Deeps", "BLACKFATHOMDEEPS" }, { "The Stockade", "STORMWINDSTOCKADES", "STOCKADES" },
    { "Gnomeregan", "GNOMEREGAN" }, { "Razorfen Kraul", "RAZORFENKRAUL" },
    { "Scarlet Monastery: Graveyard", "SCARLETMONASTERY", "SCARLETMONASTERYGRAVEYARD" },
    { "Scarlet Monastery: Library", "SCARLETMONASTERY", "SCARLETMONASTERYLIBRARY" },
    { "Scarlet Monastery: Armory", "SCARLETMONASTERY", "SCARLETMONASTERYARMORY" },
    { "Scarlet Monastery: Cathedral", "SCARLETMONASTERY", "SCARLETMONASTERYCATHEDRAL" },
    { "Razorfen Downs", "RAZORFENDOWNS" }, { "Uldaman", "ULDAMAN" }, { "Zul'Farrak", "ZULFARAK", "ZULFARRAK" },
    { "Maraudon", "MARAUDON" }, { "Sunken Temple", "SUNKENTEMPLE", "TEMPLEOFATALHAKKAR" },
    { "Blackrock Depths", "BLACKROCKDEPTHS" },
    { "Lower Blackrock Spire", "BLACKROCKSPIRE", "LOWERBLACKROCKSPIRE" },
    { "Upper Blackrock Spire", "BLACKROCKSPIRE", "UPPERBLACKROCKSPIRE" },
    { "Dire Maul: East", "DIREMAUL", "DIREMAULEAST" }, { "Dire Maul: North", "DIREMAUL", "DIREMAULNORTH" },
    { "Dire Maul: West", "DIREMAUL", "DIREMAULWEST" }, { "Scholomance", "SCHOLOMANCE" },
    { "Stratholme: Living", "STRATHOLME", "STRATHOLMELIVING" },
    { "Stratholme: Undead", "STRATHOLME", "STRATHOLMEUNDEAD" },
    { "Hall of Thanes", "HALLOFTHANES" }, { "Ruins of Lordaeron", "RUINSOFLORDAERON" },
    { "Excavation Site: Wetlands", "EXCAVATIONSITE" }, { "City of Dalaran", "CITYOFDALARAN", "DALARAN" },
    { "The Drowned City", "DROWNEDCITY" }, { "Krol'dok Stronghold", "KROLDOKSTRONGHOLD" },
    { "Alcaz Prison", "ALCAZPRISON" }, { "Blackmaw Hold", "BLACKMAWHOLD" },
    { "Shaper's Terrace", "SHAPERSTERRACE" },
}
local IMAGE_PREFIX = "Interface\\LFGFrame\\UI-LFG-BACKGROUND-"
local IMAGES_PER_PAGE = 12
local imageFrame
local lfgTextures

-- GetLFGDungeonInfo's name and texture name (11th value), by dungeon name.
local function scanLfgTextures()
    if lfgTextures then
        return lfgTextures
    end
    lfgTextures = {}
    local get = _G.GetLFGDungeonInfo
    if type(get) ~= "function" then
        log("INFO", "images: GetLFGDungeonInfo missing")
        return lfgTextures
    end
    local found = 0
    for id = 1, 3000 do
        local ok, name, _, _, _, _, _, _, _, _, _, texture = pcall(get, id)
        if ok and type(name) == "string" and name ~= "" then
            found = found + 1
            lfgTextures[name] = { id = id, texture = texture }
        end
    end
    log("INFO", "images: GetLFGDungeonInfo knows %d dungeons", found)
    for _, d in ipairs(IMAGE_DUNGEONS) do
        local known = lfgTextures[d[1]] or lfgTextures[(d[1]:gsub("^The ", ""))]
        if known then
            store("RECV", "images: LFG %s id=%s texture=%s", d[1], show(known.id), show(known.texture))
        end
    end
    return lfgTextures
end

local function candidates(d)
    local paths = {}
    local known = lfgTextures[d[1]] or lfgTextures[(d[1]:gsub("^The ", ""))]
    if known and type(known.texture) == "string" and known.texture ~= "" then
        paths[#paths + 1] = IMAGE_PREFIX .. known.texture
    end
    for i = 2, #d do
        paths[#paths + 1] = IMAGE_PREFIX .. d[i]
    end
    return paths
end

local function buildImageFrame()
    local ok, f = pcall(CreateFrame, "Frame", "ForeverGroupsProbeImages", UIParent, "BasicFrameTemplateWithInset")
    if not ok then
        f = CreateFrame("Frame", "ForeverGroupsProbeImages", UIParent)
    end
    f:SetSize(3 * 216 + 24, 4 * 132 + 40)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOP", 0, -5)
    f.cells = {}
    for i = 1, IMAGES_PER_PAGE do
        local cell = CreateFrame("Frame", nil, f)
        cell:SetSize(208, 124)
        cell:SetPoint("TOPLEFT", 12 + ((i - 1) % 3) * 216, -30 - math.floor((i - 1) / 3) * 132)
        local back = cell:CreateTexture(nil, "BACKGROUND")
        back:SetPoint("TOPLEFT")
        back:SetSize(208, 104)
        back:SetColorTexture(0, 0.4, 0, 0.6)
        cell.image = cell:CreateTexture(nil, "ARTWORK")
        cell.image:SetPoint("TOPLEFT")
        cell.image:SetSize(208, 104)
        cell.label = cell:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        cell.label:SetPoint("TOPLEFT", cell, "TOPLEFT", 0, -106)
        cell.label:SetWidth(208)
        cell.label:SetJustifyH("LEFT")
        cell.label:SetWordWrap(false)
        f.cells[i] = cell
    end
    table.insert(UISpecialFrames, "ForeverGroupsProbeImages")
    return f
end

local function cmdImages(rest)
    scanLfgTextures()
    imageFrame = imageFrame or buildImageFrame()
    local pages = math.ceil(#IMAGE_DUNGEONS / IMAGES_PER_PAGE)
    local page = math.max(1, math.min(pages, tonumber(rest:match("%d+")) or 1))
    imageFrame.title:SetText(string.format("Dungeon backgrounds %d/%d  (/fgp images %d)", page, pages,
        page % pages + 1))
    for i, cell in ipairs(imageFrame.cells) do
        local d = IMAGE_DUNGEONS[(page - 1) * IMAGES_PER_PAGE + i]
        if d then
            local shown, results = nil, {}
            for _, path in ipairs(candidates(d)) do
                local setOk, loaded = pcall(cell.image.SetTexture, cell.image, path)
                results[#results + 1] = path:sub(#IMAGE_PREFIX + 1) .. "=" .. show(setOk and loaded)
                if setOk and loaded ~= false and not shown then
                    shown = path
                end
            end
            cell.image:SetTexture(shown)
            cell.label:SetText(d[1])
            store("RECV", "images: %s -> %s", d[1], table.concat(results, " "))
            cell:Show()
        else
            cell:Hide()
        end
    end
    imageFrame:Show()
    log("INFO", "images: page %d/%d shown; a green box means no picture. SetTexture results are in /fgp log",
        page, pages)
end

-- Loading screens: the classic ones by name (GetFileIDFromPath tells which
-- exist) and file ids around Forever's own (7963775 City of Dalaran, 7963777
-- Excavation Site) to find the other Forever dungeons' screens.
local LOAD_PREFIX = "Interface\\Glues\\LoadingScreens\\LoadScreen"
local LOAD_NAMES = {
    "RagefireChasm", "WailingCaverns", "Deadmines", "ShadowFangKeep", "BlackFathomDeeps", "Stockade",
    "StormwindStockade", "Gnomeregan", "RazorfenKraul", "ScarletMonastery", "ScarletMonastery2", "Monastery",
    "RazorfenDowns", "Uldaman", "ZulFarrak", "Maraudon", "SunkenTemple", "BlackrockDepths", "BlackrockSpire",
    "DireMaul", "Scholomance", "Stratholme",
}
local LOAD_FIRST_ID, LOAD_LAST_ID = 7963760, 7963795

local loadScreens

local function loadScreenList()
    if loadScreens then
        return loadScreens
    end
    loadScreens = {}
    local has = _G.GetFileIDFromPath
    for _, name in ipairs(LOAD_NAMES) do
        local id
        if type(has) == "function" then
            local ok, result = pcall(has, LOAD_PREFIX .. name)
            id = ok and result or nil
        end
        store("RECV", "loadscreens: %s -> fileID %s", name, show(id))
        if id or type(has) ~= "function" then
            loadScreens[#loadScreens + 1] = { label = name, texture = LOAD_PREFIX .. name }
        end
    end
    for id = LOAD_FIRST_ID, LOAD_LAST_ID do
        loadScreens[#loadScreens + 1] = { label = tostring(id), texture = id }
    end
    log("INFO", "loadscreens: %d classic screens found, %d Forever ids to look at", #loadScreens -
        (LOAD_LAST_ID - LOAD_FIRST_ID + 1), LOAD_LAST_ID - LOAD_FIRST_ID + 1)
    return loadScreens
end

local function cmdLoadScreens(rest)
    local screens = loadScreenList()
    imageFrame = imageFrame or buildImageFrame()
    local pages = math.ceil(#screens / IMAGES_PER_PAGE)
    local page = math.max(1, math.min(pages, tonumber(rest:match("%d+")) or 1))
    imageFrame.title:SetText(string.format("Loading screens %d/%d  (/fgp loadscreens %d)", page, pages,
        page % pages + 1))
    for i, cell in ipairs(imageFrame.cells) do
        local item = screens[(page - 1) * IMAGES_PER_PAGE + i]
        if item then
            cell.image:SetTexture(nil)
            pcall(cell.image.SetTexture, cell.image, item.texture)
            cell.label:SetText(item.label)
            cell:Show()
        else
            cell:Hide()
        end
    end
    imageFrame:Show()
    log("INFO", "loadscreens: page %d/%d; a green box means nothing at that name or id", page, pages)
end

-- How many members a chat channel has: every count API the client might
-- have is tried, by display index and by channel number, and the roster
-- events are logged for a while. A named channel the player is not in is
-- joined for the check and left again.
local CHANNEL_COUNT_APIS = {
    "GetChannelList", "GetNumDisplayChannels", "GetChannelDisplayInfo", "SetSelectedDisplayChannel",
    "GetSelectedDisplayChannel", "GetNumChannelMembers", "C_ChatInfo.GetNumChannelMembers",
    "GetChannelRosterInfo", "C_ChatInfo.GetChannelRosterInfo", "C_ChatInfo.GetChannelInfoFromIdentifier",
    "ListChannelByName",
}
local CHANNEL_WATCH_SECONDS = 20
local ROUTINE_NOTICES = { YOU_JOINED = true, YOU_LEFT = true, YOU_CHANGED = true }
local channelWatchUntil = 0
local channelCounts = {}

local function watchingChannels()
    return GetTime() <= channelWatchUntil
end

local function callLogged(label, path, ...)
    local fn = resolve(path)
    if type(fn) ~= "function" then
        return false
    end
    local argText = select("#", ...) > 0 and showAll(...) or ""
    local function unpackResult(ok, ...)
        if not ok then
            log("WARN", "%s: %s(%s) raised %s", label, path, argText, show((...)))
            return false
        end
        store("RECV", "%s: %s(%s) -> %s", label, path, argText, showAll(...))
        return true, ...
    end
    return unpackResult(pcall(fn, ...))
end

local function noteCount(name, count, source)
    if type(name) ~= "string" or isSecret(name) or type(count) ~= "number" or count <= 0 then
        return
    end
    local known = channelCounts[name]
    if not known or known.count ~= count then
        channelCounts[name] = { count = count, source = source }
        log("PASS", "channels: '%s' has %d members (%s)", name, count, source)
    end
end

local function displayChannels()
    local ok, n = callLogged("channels", "GetNumDisplayChannels")
    local channels = {}
    for i = 1, (ok and tonumber(n)) or 0 do
        local found, name, header, _, number, count = callLogged("channels", "GetChannelDisplayInfo", i)
        if found and not header then
            channels[#channels + 1] = { index = i, name = name, number = number }
            noteCount(name, count, "GetChannelDisplayInfo")
        end
    end
    return channels
end

local function readCounts(channel)
    local found, _, _, _, _, count = callLogged("channels", "GetChannelDisplayInfo", channel.index)
    if found then
        noteCount(channel.name, count, "GetChannelDisplayInfo after selecting")
    end
    for _, path in ipairs({ "GetNumChannelMembers", "C_ChatInfo.GetNumChannelMembers" }) do
        for _, key in ipairs({ channel.index, channel.number }) do
            if key ~= nil then
                local ok, members = callLogged("channels", path, key)
                if ok then
                    noteCount(channel.name, members, path .. "(" .. tostring(key) .. ")")
                end
            end
        end
    end
end

local function surveyChannels()
    local ids = { callLogged("channels", "GetChannelList") }
    if ids[1] then
        local parts = {}
        for i = 2, #ids do
            parts[#parts + 1] = show(ids[i])
        end
        log("INFO", "channels: joined %s", table.concat(parts, " "))
    end
    local channels = displayChannels()
    if #channels == 0 then
        log("WARN", "channels: GetNumDisplayChannels/GetChannelDisplayInfo listed no channels")
    end
    for step, channel in ipairs(channels) do
        C_Timer.After(step * 1.5, function()
            callLogged("channels", "SetSelectedDisplayChannel", channel.index)
            C_Timer.After(1, function()
                readCounts(channel)
            end)
        end)
    end
    C_Timer.After(#channels * 1.5 + 3, function()
        local names = {}
        for _, channel in ipairs(channels) do
            local known = channelCounts[channel.name]
            names[#names + 1] = string.format("%s=%s", show(channel.name), known and known.count or "?")
        end
        log("INFO", "channels: done. %s", table.concat(names, ", "))
        log("INFO", "channels: /reload or log out to save the results to ForeverGroupsProbeDB")
    end)
end

local function cmdChannels(rest)
    local present = {}
    for _, path in ipairs(CHANNEL_COUNT_APIS) do
        present[#present + 1] = path .. "=" .. (type(resolve(path)) == "function" and "yes" or "no")
    end
    log("INFO", "channels: APIs %s", table.concat(present, ", "))
    channelWatchUntil = GetTime() + CHANNEL_WATCH_SECONDS + 30
    local name = rest ~= "" and rest or nil
    if not name or (GetChannelName(name) or 0) > 0 then
        surveyChannels()
        return
    end
    local ok, err = pcall(JoinTemporaryChannel, name)
    if not ok then
        log("FAIL", "channels: JoinTemporaryChannel('%s') raised %s", name, show(err))
        return
    end
    log("INFO", "channels: joining '%s' for the check, leaving it again after %d s", name, CHANNEL_WATCH_SECONDS + 15)
    C_Timer.After(3, function()
        if (GetChannelName(name) or 0) == 0 then
            log("FAIL", "channels: could not join '%s' (see the notices above, if any)", name)
        end
        if type(resolve("ListChannelByName")) == "function" then
            callLogged("channels", "ListChannelByName", name)
        end
        surveyChannels()
    end)
    C_Timer.After(CHANNEL_WATCH_SECONDS + 15, function()
        pcall(LeaveChannelByName, name)
        log("INFO", "channels: left '%s'", name)
    end)
end

local function onChannelCount(event, index, count)
    if not watchingChannels() then
        return
    end
    local found, name = callLogged("channels", "GetChannelDisplayInfo", index)
    log("EVENT", "%s index=%s count=%s (%s)", event, show(index), show(count), found and show(name) or "?")
    if found then
        noteCount(name, count, event)
    end
end

local function onChannelList(event, text, _, _, channelString, _, _, _, _, baseName)
    if not watchingChannels() or isSecret(text) then
        return
    end
    local members = 0
    if type(text) == "string" and text ~= "" then
        members = select(2, text:gsub(",", ",")) + 1
    end
    log("EVENT", "%s %s: %d names listed", event, show(channelString), members)
    noteCount(baseName, members, event)
end

-- Level ranges of the "Quests & Zones" activities, as the Group Finder
-- gives them for dungeons (GetActivityInfoTable), and the zone map's own
-- (C_Map.GetMapLevels) when the activity names a map.
local function cmdZoneLevels()
    local category
    local catOk, categories = lfgCall("GetAvailableCategories")
    for _, id in ipairs(catOk and type(categories) == "table" and categories or {}) do
        local infoOk, info = lfgCall("GetLfgCategoryInfo", id)
        local name = infoOk and type(info) == "table" and info.name
        if type(name) == "string" and string.find(string.lower(name), "quest") then
            category = id
        end
    end
    local actOk, activities = lfgCall("GetAvailableActivities", category)
    local count, withLevels = 0, 0
    for _, activity in ipairs(actOk and type(activities) == "table" and activities or {}) do
        local ok, info = lfgCall("GetActivityInfoTable", activity)
        if ok and type(info) == "table" then
            count = count + 1
            local min = tonumber(info.minLevelSuggestion) or tonumber(info.minLevel) or 0
            local max = tonumber(info.maxLevelSuggestion) or tonumber(info.maxLevel) or 0
            if min > 0 or max > 0 then
                withLevels = withLevels + 1
            end
            local mapLevels = ""
            local getLevels = resolve("C_Map.GetMapLevels")
            if type(info.mapID) == "number" and type(getLevels) == "function" then
                mapLevels = " map " .. showAll(pcall(getLevels, info.mapID))
            end
            store("RECV", "zonelevels: %s %s min=%s max=%s minSug=%s maxSug=%s mapID=%s%s", show(activity),
                show(info.fullName or info.shortName), show(info.minLevel), show(info.maxLevel),
                show(info.minLevelSuggestion), show(info.maxLevelSuggestion), show(info.mapID), mapLevels)
        end
    end
    log("INFO", "zonelevels: %d zone activities in category %s, %d with a level range; details in /fgp log",
        count, show(category), withLevels)
end

local dropdownFrame
local DROPDOWN_STYLES = { "Any", "Relaxed", "Learning", "Competitive", "Carry Offered" }

-- Which dropdowns this client has: the 11.0 one (WowStyle1DropdownTemplate,
-- SetupMenu with radios) and the old UIDropDownMenu. Shows each that exists.
local function cmdDropdown()
    log("INFO", "dropdown: MenuUtil=%s CreateContextMenu=%s UIDropDownMenu_Initialize=%s",
        type(MenuUtil), type(MenuUtil) == "table" and type(MenuUtil.CreateContextMenu) or "nil",
        type(UIDropDownMenu_Initialize))
    if dropdownFrame then
        dropdownFrame:SetShown(not dropdownFrame:IsShown())
        return
    end
    dropdownFrame = CreateFrame("Frame", "ForeverGroupsProbeDropdowns", UIParent, "BasicFrameTemplateWithInset")
    dropdownFrame:SetSize(420, 170)
    dropdownFrame:SetPoint("CENTER")
    dropdownFrame:SetFrameStrata("FULLSCREEN_DIALOG")
    dropdownFrame:EnableMouse(true)
    dropdownFrame:SetMovable(true)
    dropdownFrame:RegisterForDrag("LeftButton")
    dropdownFrame:SetScript("OnDragStart", dropdownFrame.StartMoving)
    dropdownFrame:SetScript("OnDragStop", dropdownFrame.StopMovingOrSizing)
    local title = dropdownFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -5)
    title:SetText("Dropdowns (/fgp dropdown)")

    local chosenNew, chosenOld = 1, 1
    local newLabel = dropdownFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    newLabel:SetPoint("TOPLEFT", 20, -40)
    newLabel:SetText("1) WowStyle1DropdownTemplate")
    local ok, newDropdown = pcall(CreateFrame, "DropdownButton", nil, dropdownFrame, "WowStyle1DropdownTemplate")
    if ok and newDropdown and type(newDropdown.SetupMenu) == "function" then
        newDropdown:SetPoint("TOPLEFT", 20, -60)
        if newDropdown.SetWidth then
            newDropdown:SetWidth(150)
        end
        local setupOk, err = pcall(newDropdown.SetupMenu, newDropdown, function(_, root)
            for i, word in ipairs(DROPDOWN_STYLES) do
                local radio = root:CreateRadio(word, function()
                    return chosenNew == i
                end, function()
                    chosenNew = i
                    log("RECV", "dropdown: new style picked %s", word)
                end)
                if radio and radio.SetTooltip then
                    radio:SetTooltip(function(tooltip)
                        GameTooltip_SetTitle(tooltip, word)
                        GameTooltip_AddNormalLine(tooltip, "Tooltip for " .. word)
                    end)
                end
            end
        end)
        log("INFO", "dropdown: new style created, SetupMenu %s %s", show(setupOk), show(err))
    else
        log("WARN", "dropdown: no WowStyle1DropdownTemplate (%s)", show(newDropdown))
        newLabel:SetText("1) WowStyle1DropdownTemplate: not available")
    end

    local oldLabel = dropdownFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    oldLabel:SetPoint("TOPLEFT", 20, -100)
    oldLabel:SetText("2) UIDropDownMenuTemplate")
    local oldOk, oldDropdown = pcall(CreateFrame, "Frame", "ForeverGroupsProbeOldDropdown", dropdownFrame,
        "UIDropDownMenuTemplate")
    if oldOk and oldDropdown and type(UIDropDownMenu_Initialize) == "function" then
        oldDropdown:SetPoint("TOPLEFT", 4, -116)
        UIDropDownMenu_SetWidth(oldDropdown, 130)
        UIDropDownMenu_Initialize(oldDropdown, function()
            for i, word in ipairs(DROPDOWN_STYLES) do
                local info = UIDropDownMenu_CreateInfo()
                info.text = word
                info.checked = chosenOld == i
                info.func = function()
                    chosenOld = i
                    UIDropDownMenu_SetText(oldDropdown, word)
                    log("RECV", "dropdown: old style picked %s", word)
                end
                UIDropDownMenu_AddButton(info)
            end
        end)
        UIDropDownMenu_SetText(oldDropdown, DROPDOWN_STYLES[1])
        log("INFO", "dropdown: old style created")
    else
        log("WARN", "dropdown: no UIDropDownMenuTemplate (%s)", show(oldDropdown))
        oldLabel:SetText("2) UIDropDownMenuTemplate: not available")
    end
    table.insert(UISpecialFrames, "ForeverGroupsProbeDropdowns")
end

-- Hiding our own outgoing whispers: registers a filter for "To X: ..."
-- lines (CHAT_MSG_WHISPER_INFORM) and whispers yourself twice; the line
-- with "fgp-hide" should not show in chat, the other should. Run it again
-- in combat to see whether the text is readable then (secret values).
local chatFilterAdded = false
local function cmdChatFilter()
    local add = resolve("ChatFrameUtil.AddMessageEventFilter") or ChatFrame_AddMessageEventFilter
    log("INFO", "chatfilter: ChatFrameUtil.AddMessageEventFilter=%s ChatFrame_AddMessageEventFilter=%s",
        type(resolve("ChatFrameUtil.AddMessageEventFilter")), type(ChatFrame_AddMessageEventFilter))
    if type(add) ~= "function" then
        log("FAIL", "chatfilter: no filter function")
        return
    end
    if not chatFilterAdded then
        local ok, err = pcall(add, "CHAT_MSG_WHISPER_INFORM", function(_, _, text, target)
            local readable = not isSecret(text)
            local hide = false
            if readable then
                hide = string.find(text, "fgp-hide", 1, true) ~= nil
            end
            store("RECV", "chatfilter: called, readable=%s target=%s hide=%s", show(readable),
                readable and show(target) or "secret", show(hide))
            return hide
        end)
        chatFilterAdded = ok
        log(ok and "INFO" or "FAIL", "chatfilter: filter added %s %s", show(ok), show(err))
    end
    local me = myFullName()
    local send = resolve("C_ChatInfo.SendChatMessage") or SendChatMessage
    pcall(send, "fgp-hide this line should NOT show", "WHISPER", nil, me)
    pcall(send, "fgp-show this line should show", "WHISPER", nil, me)
    log("INFO", "chatfilter: whispered yourself twice; only the 'should show' line should be in chat")
end

-- Class art for the role tiles: the Classic talent tab backgrounds and
-- icons, retail atlases that might hold class art, and what the spec APIs
-- return. Files are checked with GetFileIDFromPath, atlases with
-- C_Texture.GetAtlasInfo; everything found is drawn so a screenshot shows it.
local CLASS_TREES = {
    WARRIOR = { "WarriorArms", "WarriorFury", "WarriorProtection" },
    PALADIN = { "PaladinHoly", "PaladinProtection", "PaladinCombat" },
    HUNTER = { "HunterBeastMastery", "HunterMarksmanship", "HunterSurvival" },
    ROGUE = { "RogueAssassination", "RogueCombat", "RogueSubtlety" },
    PRIEST = { "PriestDiscipline", "PriestHoly", "PriestShadow" },
    SHAMAN = { "ShamanElementalCombat", "ShamanEnhancement", "ShamanRestoration" },
    MAGE = { "MageArcane", "MageFire", "MageFrost" },
    WARLOCK = { "WarlockCurses", "WarlockSummoning", "WarlockDestruction" },
    DRUID = { "DruidBalance", "DruidFeralCombat", "DruidRestoration" },
}
local CLASS_SPECS = {
    WARRIOR = { "arms", "fury", "protection" }, PALADIN = { "holy", "protection", "retribution" },
    HUNTER = { "beastmastery", "marksmanship", "survival" }, ROGUE = { "assassination", "outlaw", "subtlety" },
    PRIEST = { "discipline", "holy", "shadow" }, SHAMAN = { "elemental", "enhancement", "restoration" },
    MAGE = { "arcane", "fire", "frost" }, WARLOCK = { "affliction", "demonology", "destruction" },
    DRUID = { "balance", "feral", "restoration" },
}
local CLASS_TAB_ICONS = {
    WARRIOR = { "Ability_Rogue_Eviscerate", "Ability_Warrior_InnerRage", "INV_Shield_06" },
    PALADIN = { "Spell_Holy_HolyBolt", "Spell_Holy_DevotionAura", "Spell_Holy_AuraOfLight" },
    HUNTER = { "Ability_Hunter_BeastTaming", "Ability_Marksmanship", "Ability_Hunter_SwiftStrike" },
    ROGUE = { "Ability_Rogue_Eviscerate", "Ability_BackStab", "Ability_Stealth" },
    PRIEST = { "Spell_Holy_WordFortitude", "Spell_Holy_HolyBolt", "Spell_Shadow_ShadowWordPain" },
    SHAMAN = { "Spell_Nature_Lightning", "Spell_Nature_LightningShield", "Spell_Nature_MagicImmunity" },
    MAGE = { "Spell_Holy_MagicalSentry", "Spell_Fire_FireBolt02", "Spell_Frost_FrostBolt02" },
    WARLOCK = { "Spell_Shadow_DeathCoil", "Spell_Shadow_Metamorphosis", "Spell_Shadow_RainOfFire" },
    DRUID = { "Spell_Nature_StarFall", "Ability_Racial_BearForm", "Spell_Nature_HealingTouch" },
}
local CLASS_IDS = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, SHAMAN = 7, MAGE = 8, WARLOCK = 9,
    DRUID = 11 }

local classArtFrame

local function fileExists(path)
    local has = _G.GetFileIDFromPath
    if type(has) ~= "function" then
        return nil
    end
    local ok, id = pcall(has, path)
    return ok and id ~= nil and id ~= 0, ok and id or nil
end

local function atlasExists(name)
    local get = resolve("C_Texture.GetAtlasInfo")
    if type(get) ~= "function" then
        return nil
    end
    local ok, info = pcall(get, name)
    return ok and type(info) == "table", ok and type(info) == "table" and info or nil
end

local function classAtlases(class)
    local lower = class:lower()
    local proper = class:sub(1, 1) .. class:sub(2):lower()
    local names = {
        "talents-background-" .. lower, "classicon-" .. lower, "GarrMission_ClassIcon-" .. proper,
        "groupfinder-icon-class-" .. lower, "charactercreate-class-" .. lower, "class-" .. lower,
        "Class-" .. proper, "talents-heroclass-" .. lower, "UI-HUD-ActionBar-" .. proper,
    }
    for _, spec in ipairs(CLASS_SPECS[class] or {}) do
        names[#names + 1] = "spec-thumbnail-" .. lower .. "-" .. spec
        names[#names + 1] = "talents-background-" .. lower .. "-" .. spec
        names[#names + 1] = "spec-background-" .. lower .. "-" .. spec
        names[#names + 1] = "talents-background-" .. lower .. spec
    end
    return names
end

local function classArtCell(parent, x, y, width, height)
    local cell = CreateFrame("Frame", nil, parent)
    cell:SetSize(width, height + 14)
    cell:SetPoint("TOPLEFT", x, y)
    cell.image = cell:CreateTexture(nil, "ARTWORK")
    cell.image:SetSize(width, height)
    cell.image:SetPoint("TOP")
    cell.label = cell:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cell.label:SetPoint("TOP", cell.image, "BOTTOM", 0, -1)
    cell.label:SetWidth(width + 20)
    return cell
end

local function cmdClassArt(rest)
    local class = (rest or ""):upper():match("%a+")
    if not class or not CLASS_TREES[class] then
        class = select(2, UnitClass("player"))
    end
    if classArtFrame then
        classArtFrame:Hide()
    end
    local frame = CreateFrame("Frame", nil, UIParent, "BasicFrameTemplateWithInset")
    classArtFrame = frame
    frame:SetSize(780, 600)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -5)
    title:SetText(string.format("Class art for %s  (/fgp classart [class])", class))

    local x, y = 16, -34
    for i, name in ipairs(CLASS_TREES[class]) do
        local path = "Interface\\TalentFrame\\" .. name .. "-TopLeft"
        local exists, id = fileExists(path)
        store("RECV", "classart: file %s exists=%s id=%s", path, show(exists), show(id))
        local cell = classArtCell(frame, x + (i - 1) * 180, y, 160, 160)
        cell.image:SetTexture(exists ~= false and path or nil)
        if exists == false then
            cell.image:SetColorTexture(0.3, 0, 0, 0.5)
        end
        cell.label:SetText(name .. (exists == false and " (missing)" or ""))
        local icon = "Interface\\Icons\\" .. CLASS_TAB_ICONS[class][i]
        local iconExists = fileExists(icon)
        store("RECV", "classart: icon %s exists=%s", icon, show(iconExists))
        local iconCell = classArtCell(frame, x + (i - 1) * 180 + 60, y - 182, 40, 40)
        iconCell.image:SetTexture(icon)
        iconCell.label:SetText(CLASS_TAB_ICONS[class][i] .. (iconExists == false and " (missing)" or ""))
    end

    local tabInfo = _G.GetTalentTabInfo
    for i = 1, 3 do
        if type(tabInfo) == "function" then
            store("RECV", "classart: GetTalentTabInfo(%d) -> %s", i, showAll(pcall(tabInfo, i)))
        end
    end
    local specInfo = _G.GetSpecializationInfoForClassID
    local classId = CLASS_IDS[class]
    if type(specInfo) == "function" and classId then
        for i = 1, 4 do
            local ok, id, name, _, icon, role, _, _ = pcall(specInfo, classId, i)
            store("RECV", "classart: GetSpecializationInfoForClassID(%d,%d) -> %s %s %s icon=%s role=%s", classId, i,
                show(ok), show(id), show(name), show(icon), show(role))
            if ok and icon then
                local cell = classArtCell(frame, 560 + (i - 1) * 52, y, 40, 40)
                cell.image:SetTexture(icon)
                cell.label:SetText(tostring(name))
            end
        end
    else
        store("RECV", "classart: GetSpecializationInfoForClassID=%s", type(specInfo))
    end

    local found, missing = {}, {}
    for _, name in ipairs(classAtlases(class)) do
        local exists, info = atlasExists(name)
        if exists then
            found[#found + 1] = { name = name, info = info }
        else
            missing[#missing + 1] = name
        end
    end
    store("RECV", "classart: atlases missing: %s", table.concat(missing, ", "))
    local ax, ay = 16, y - 250
    for _, atlas in ipairs(found) do
        local w, h = atlas.info.width or 100, atlas.info.height or 100
        local scale = math.min(170 / w, 110 / h, 1)
        local cell = classArtCell(frame, ax, ay, math.max(20, w * scale), math.max(20, h * scale))
        cell.image:SetAtlas(atlas.name)
        cell.label:SetText(atlas.name)
        store("RECV", "classart: atlas %s exists %dx%d", atlas.name, w, h)
        ax = ax + 190
        if ax > 760 - 180 then
            ax, ay = 16, ay - 140
        end
    end
    frame:Show()
    log("INFO", "classart: %s: %d atlases found, %d not; details in /fgp log. Please take a screenshot.", class,
        #found, #missing)
end

-- Which retail spec art atlases exist for every class: spec-thumbnail-*
-- and talents-background-*, with a few spellings per spec.
local SPEC_ART_NAMES = {
    warrior = { "arms", "fury", "protection" },
    paladin = { "holy", "protection", "retribution" },
    hunter = { "beastmastery", "beast-mastery", "marksmanship", "survival" },
    rogue = { "assassination", "outlaw", "combat", "subtlety" },
    priest = { "discipline", "holy", "shadow" },
    shaman = { "elemental", "enhancement", "restoration" },
    mage = { "arcane", "fire", "frost" },
    warlock = { "affliction", "demonology", "destruction" },
    druid = { "balance", "feral", "guardian", "restoration" },
}

local function cmdSpecArt()
    local found, missing = 0, {}
    for class, specs in pairs(SPEC_ART_NAMES) do
        for _, spec in ipairs(specs) do
            for _, prefix in ipairs({ "spec-thumbnail-", "talents-background-" }) do
                local name = prefix .. class .. "-" .. spec
                local exists, info = atlasExists(name)
                if exists then
                    found = found + 1
                    store("RECV", "specart: %s %dx%d", name, info.width or 0, info.height or 0)
                else
                    missing[#missing + 1] = name
                end
            end
        end
    end
    store("RECV", "specart: missing: %s", table.concat(missing, ", "))
    log("INFO", "specart: %d found, %d missing; details in the saved log", found, #missing)
end

-- Race art for the role tiles: atlases and files that might show the
-- player's race, and the player's own 3D model at tile size, alone and over
-- the spec art.
local RACE_ALIASES = { scourge = { "scourge", "undead" }, nightelf = { "nightelf", "night-elf" },
    bloodelf = { "bloodelf", "blood-elf" } }

local raceArtFrame

local function raceAtlases(race, gender)
    local names = {}
    for _, r in ipairs(RACE_ALIASES[race] or { race }) do
        for _, pattern in ipairs({ "raceicon128-%s-%s", "raceicon-%s-%s", "charactercreate-race-%s-%s",
            "charactercreate-ring-race-%s-%s", "racebanner-%s-%s" }) do
            names[#names + 1] = string.format(pattern, r, gender)
        end
        for _, pattern in ipairs({ "charactercreate-startingzone-%s", "alliedrace-unlock-%s",
            "racebanner-%s", "race-%s", "charactercreate-race-%s" }) do
            names[#names + 1] = string.format(pattern, r)
        end
    end
    return names
end

local function raceModel(parent, x, y, width, height, label, setup)
    local cell = CreateFrame("Frame", nil, parent)
    cell:SetSize(width, height)
    cell:SetPoint("TOPLEFT", x, y)
    local back = cell:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0.08, 0.08, 0.08, 1)
    cell.back = back
    local ok, model = pcall(CreateFrame, "PlayerModel", nil, cell)
    store("RECV", "raceart: CreateFrame(PlayerModel) ok=%s", show(ok and model ~= nil))
    if ok and model then
        model:SetAllPoints()
        local fine, err = pcall(setup, model, cell)
        store("RECV", "raceart: model '%s' ok=%s err=%s", label, show(fine), show(err))
    end
    local text = cell:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("TOP", cell, "BOTTOM", 0, -1)
    text:SetText(label)
    return cell
end

local function cmdRaceArt()
    local raceName, raceFile = UnitRace("player")
    local race = string.lower(raceFile or "")
    local gender = UnitSex("player") == 3 and "female" or "male"
    local class = select(2, UnitClass("player"))
    store("RECV", "raceart: UnitRace=%s file=%s sex=%s class=%s", show(raceName), show(raceFile),
        show(UnitSex("player")), show(class))
    if raceArtFrame then
        raceArtFrame:Hide()
    end
    local frame = CreateFrame("Frame", nil, UIParent, "BasicFrameTemplateWithInset")
    raceArtFrame = frame
    frame:SetSize(560, 560)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -5)
    title:SetText(string.format("Race art for %s %s (%s)  (/fgp raceart)", tostring(raceName), gender, race))

    local W, H = 250, 88
    local spec = CLASS_SPECS[class] and CLASS_SPECS[class][1]
    local specAtlas = spec and ("spec-thumbnail-" .. string.lower(class) .. "-" .. spec)
    raceModel(frame, 16, -34, W, H, "full body", function(model)
        model:SetUnit("player")
    end)
    raceModel(frame, 290, -34, W, H, "portrait zoom 0.7", function(model)
        model:SetUnit("player")
        model:SetPortraitZoom(0.7)
    end)
    raceModel(frame, 16, -150, W, H, "zoom 0.7 on the right, over faded spec art", function(model, cell)
        if specAtlas and atlasExists(specAtlas) then
            cell.back:SetAtlas(specAtlas)
            cell.back:SetAlpha(0.35)
        end
        model:ClearAllPoints()
        model:SetPoint("TOPRIGHT")
        model:SetPoint("BOTTOMRIGHT")
        model:SetWidth(W * 0.55)
        model:SetUnit("player")
        model:SetPortraitZoom(0.7)
    end)
    raceModel(frame, 290, -150, W, H, "full body, turned, camera further", function(model)
        model:SetUnit("player")
        model:SetFacing(0.5)
        if model.SetCamDistanceScale then
            model:SetCamDistanceScale(1.3)
        end
    end)

    local files = {}
    for _, path in ipairs({
        "Interface\\CharacterFrame\\TemporaryPortrait-" .. (gender == "female" and "Female" or "Male") .. "-"
            .. tostring(raceFile),
        "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Races",
        "Interface\\Glues\\CharacterCreate\\CharacterCreate-" .. tostring(raceFile),
        "Interface\\Glues\\LoadingScreens\\LoadScreen" .. tostring(raceFile),
    }) do
        local exists = fileExists(path)
        store("RECV", "raceart: file %s exists=%s", path, show(exists))
        if exists ~= false then
            files[#files + 1] = path
        end
    end
    local found, missing = {}, {}
    for _, name in ipairs(raceAtlases(race, gender)) do
        local exists, info = atlasExists(name)
        if exists then
            found[#found + 1] = { name = name, info = info }
            store("RECV", "raceart: atlas %s %dx%d", name, info.width or 0, info.height or 0)
        else
            missing[#missing + 1] = name
        end
    end
    store("RECV", "raceart: atlases missing: %s", table.concat(missing, ", "))
    local ax, ay = 16, -270
    local function place(width, height)
        if ax + width > 540 then
            ax, ay = 16, ay - 130
        end
        local cell = classArtCell(frame, ax, ay, width, height)
        ax = ax + width + 30
        return cell
    end
    for _, path in ipairs(files) do
        local cell = place(110, 110)
        cell.image:SetTexture(path)
        cell.label:SetText(path:match("[^\\]+$"))
    end
    for _, atlas in ipairs(found) do
        local w, h = atlas.info.width or 100, atlas.info.height or 100
        local scale = math.min(160 / w, 110 / h, 1)
        local cell = place(math.max(20, w * scale), math.max(20, h * scale))
        cell.image:SetAtlas(atlas.name)
        cell.label:SetText(atlas.name)
    end
    frame:Show()
    log("INFO", "raceart: %d files, %d atlases found; details in the saved log. Please take a screenshot.", #files,
        #found)
end

-- The art on the category buttons of WoW's Group Finder (Dungeons, Quests &
-- Zones): reads the textures of the real buttons (open the Group Finder
-- first) and checks likely atlas names; what exists is drawn.
local FINDER_ATLASES = {
    "groupfinder-button-dungeons", "groupfinder-button-questing", "groupfinder-button-raids",
    "groupfinder-button-raids-classic", "groupfinder-button-raids-bc", "groupfinder-button-arenas",
    "groupfinder-button-rbg", "groupfinder-button-skirmishes", "groupfinder-button-custom-pve",
    "groupfinder-button-custom-pvp", "groupfinder-button-delves", "groupfinder-button-cover",
    "groupfinder-button-select", "groupfinder-button-questing-classic", "groupfinder-button-dungeons-classic",
    "groupfinder-background", "groupfinder-background-dungeons", "groupfinder-background-questing",
}

local finderArtFrame

local function scanFinderArt(frame, depth, seen, found)
    if not frame or depth > 8 or seen[frame] then
        return
    end
    seen[frame] = true
    local label
    if frame.GetRegions then
        for _, region in ipairs({ frame:GetRegions() }) do
            if region.GetObjectType and region:GetObjectType() == "FontString" then
                local text = region:GetText()
                if type(text) == "string" and text ~= "" then
                    label = label or text
                end
            end
        end
        for _, region in ipairs({ frame:GetRegions() }) do
            if region.GetObjectType and region:GetObjectType() == "Texture" then
                local atlas = region.GetAtlas and region:GetAtlas()
                local texture = region.GetTexture and region:GetTexture()
                if (atlas and atlas ~= "") or texture then
                    local w, h = region:GetSize()
                    local fw, fh = frame:GetSize()
                    local points = {}
                    for i = 1, region:GetNumPoints() do
                        local point, _, relativePoint, px, py = region:GetPoint(i)
                        points[#points + 1] = string.format("%s>%s(%s,%s)", tostring(point), tostring(relativePoint),
                            tostring(px), tostring(py))
                    end
                    found[#found + 1] = { label = label or "?", atlas = atlas, texture = texture,
                        coords = { region:GetTexCoord() }, name = region:GetDebugName(),
                        size = string.format("%.0fx%.0f in %.0fx%.0f %s", w or 0, h or 0, fw or 0, fh or 0,
                            table.concat(points, " ")) }
                end
            end
        end
    end
    if frame.GetChildren then
        for _, child in ipairs({ frame:GetChildren() }) do
            scanFinderArt(child, depth + 1, seen, found)
        end
    end
end

local function cmdFinderArt()
    local found, seen = {}, {}
    for _, name in ipairs({ "LFGListFrame", "LFGParentFrame", "PVEFrame", "GroupFinderFrame" }) do
        local root = _G[name]
        if root then
            scanFinderArt(root, 0, seen, found)
        end
    end
    local kept = 0
    for _, item in ipairs(found) do
        local atlas, texture = tostring(item.atlas), tostring(item.texture)
        if item.label ~= "?" or atlas:find("groupfinder") or texture:find("[Gg]roup") then
            kept = kept + 1
            store("RECV", "finderart: [%s] %s atlas=%s texture=%s size=%s", item.label, tostring(item.name), atlas,
                texture, item.size)
        end
    end
    if finderArtFrame then
        finderArtFrame:Hide()
    end
    local frame = CreateFrame("Frame", nil, UIParent, "BasicFrameTemplateWithInset")
    finderArtFrame = frame
    frame:SetSize(700, 520)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -5)
    title:SetText("Group Finder art (/fgp finderart)")
    local x, y, shown = 16, -34, 0
    for _, name in ipairs(FINDER_ATLASES) do
        local exists, info = atlasExists(name)
        if exists then
            shown = shown + 1
            store("RECV", "finderart: atlas %s %dx%d", name, info.width or 0, info.height or 0)
            local w, h = info.width or 100, info.height or 100
            local scale = math.min(320 / w, 70 / h, 1)
            local cell = classArtCell(frame, x, y, math.max(20, w * scale), math.max(20, h * scale))
            cell.image:SetAtlas(name)
            cell.label:SetText(name)
            if x > 16 then
                x, y = 16, y - 92
            else
                x = 350
            end
        else
            store("RECV", "finderart: atlas %s missing", name)
        end
    end
    frame:Show()
    log("INFO", "finderart: %d textures read from the Group Finder (%d kept), %d atlases found. Open the Group "
        .. "Finder first for the first number.", #found, kept, shown)
end

-- Battlegrounds: which functions exist, which battlegrounds the client
-- knows, the Group Finder's battleground activities, and (once a
-- battlemaster's window opens or the queue changes) what those tell.
local PVP_FUNCTIONS = {
    "JoinBattlefield", "GetNumBattlefields", "GetBattlefieldInfo", "GetBattlefieldStatus", "GetMaxBattlefieldID",
    "GetNumBattlegroundTypes", "GetBattlegroundInfo", "CanJoinBattlefieldAsGroup", "RequestBattlegroundInstanceInfo",
    "SetSelectedBattlefield", "GetSelectedBattlefield", "AcceptBattlefieldPort", "GetBattlefieldPortExpiration",
    "GetBattlefieldEstimatedWaitTime", "GetBattlefieldTimeWaited", "GetBattlefieldInstanceInfo",
    "JoinBattlegroundQueue", "JoinSkirmish", "CloseBattlefield", "UnitInBattleground", "GetBattlefieldWinner",
}

local function pvpStatus(context)
    local max = resolve("GetMaxBattlefieldID")
    local count = type(max) == "function" and select(2, pcall(max)) or 3
    for i = 1, tonumber(count) or 3 do
        store("RECV", "pvp: %s GetBattlefieldStatus(%d) -> %s", context, i, probeCall("GetBattlefieldStatus", i))
        store("RECV", "pvp: %s GetBattlefieldEstimatedWaitTime(%d) -> %s", context, i,
            probeCall("GetBattlefieldEstimatedWaitTime", i))
    end
end

local function pvpBattlemaster(context)
    local count = probeCall("GetNumBattlefields")
    log("RECV", "pvp: %s GetNumBattlefields -> %s, CanJoinBattlefieldAsGroup -> %s, GetSelectedBattlefield -> %s",
        context, count, probeCall("CanJoinBattlefieldAsGroup"), probeCall("GetSelectedBattlefield"))
    for i = 1, math.min(tonumber(count) or 0, 20) do
        store("RECV", "pvp: %s GetBattlefieldInfo(%d) -> %s", context, i, probeCall("GetBattlefieldInfo", i))
    end
    for _, name in ipairs({ "BattlefieldFrame", "PVPBattlegroundFrame", "PVPUIFrame", "PVPFrame",
        "HonorFrame", "BattlefieldFrameJoinButton", "BattlefieldFrameGroupJoinButton" }) do
        local frame = _G[name]
        if frame then
            store("RECV", "pvp: %s frame %s shown=%s", context, name,
                show(frame.IsShown and frame:IsShown()))
        end
    end
end

local function onBattlefieldsShow(event, ...)
    log("RECV", "pvp: %s %s", event, showAll(...))
    pvpBattlemaster(event)
end

local function onBattlefieldStatus(event, ...)
    log("RECV", "pvp: %s %s", event, showAll(...))
    pvpStatus(event)
end

local function cmdPvp()
    local present, missing = {}, {}
    for _, name in ipairs(PVP_FUNCTIONS) do
        if type(resolve(name)) == "function" then
            present[#present + 1] = name
        else
            missing[#missing + 1] = name
        end
    end
    log("INFO", "pvp: present: %s", table.concat(present, ", "))
    log("INFO", "pvp: missing: %s", #missing > 0 and table.concat(missing, ", ") or "none")
    if type(_G.C_PvP) == "table" then
        local names = {}
        for name, value in pairs(_G.C_PvP) do
            if type(value) == "function" then
                names[#names + 1] = name
            end
        end
        table.sort(names)
        store("INFO", "pvp: C_PvP: %s", table.concat(names, ", "))
        for _, name in ipairs({ "GetBattlegroundInfo", "GetAvailableBattlegrounds", "IsBattleground",
            "GetRandomBGInfo", "IsWarModeActive", "GetActiveBrawlInfo" }) do
            if type(_G.C_PvP[name]) == "function" then
                store("INFO", "pvp: C_PvP.%s() -> %s", name, probeCall("C_PvP." .. name))
            end
        end
    end
    local types = probeCall("GetNumBattlegroundTypes")
    log("INFO", "pvp: GetNumBattlegroundTypes -> %s", types)
    for i = 1, math.min(tonumber(types) or 0, 30) do
        store("INFO", "pvp: GetBattlegroundInfo(%d) -> %s", i, probeCall("GetBattlegroundInfo", i))
        log("INFO", "pvp: C_PvP.GetBattlegroundInfo(%d) -> %s", i, probeCall("C_PvP.GetBattlegroundInfo", i))
    end
    store("INFO", "pvp: C_PvP.GetLevelUpBattlegrounds() -> %s", probeCall("C_PvP.GetLevelUpBattlegrounds"))
    store("INFO", "pvp: C_PvP.GetRandomEpicBGInfo() -> %s", probeCall("C_PvP.GetRandomEpicBGInfo"))
    pvpStatus("now")
    pvpBattlemaster("now")
    local ok, categories = lfgCall("GetAvailableCategories")
    if ok and type(categories) == "table" then
        for _, id in ipairs(categories) do
            local infoOk, info = lfgCall("GetLfgCategoryInfo", id)
            local name = infoOk and type(info) == "table" and info.name or ""
            store("INFO", "pvp: lfg category %s = %s", show(id), dumpValue(name))
            if type(name) == "string" and not isSecret(name) and name:lower():find("battle") then
                local actOk, activities = lfgCall("GetAvailableActivities", id)
                for _, activity in ipairs(actOk and type(activities) == "table" and activities or {}) do
                    local aOk, aInfo = lfgCall("GetActivityInfoTable", activity)
                    store("INFO", "pvp: lfg battleground activity %s: %s", show(activity),
                        aOk and dumpTable(aInfo) or show(aInfo))
                end
                log("INFO", "pvp: Group Finder category %s (%s) has %d activities", show(id), name,
                    actOk and type(activities) == "table" and #activities or 0)
            end
        end
    end
    log("INFO", "pvp: now talk to a battlemaster (the window logs itself); queue alone and leave the queue again "
        .. "if you can. Then /fgp log or just say done.")
end

-- Rounded corners for art: draws a place like the group card's (106 x 80,
-- the tooltip border on top) filled with spec art, once per mask candidate,
-- so a screenshot shows which mask makes the art follow the round corners.
local MASK_CANDIDATES = {
    { "none", nil },
    { "common-iconmask", "Interface\\Common\\common-iconmask" },
    { "UI-Frame-IconMask", "Interface\\FrameGeneral\\UIFrameIconMask" },
    { "SquareMask", "Interface\\Masks\\SquareMask" },
    { "white rounded", "Interface\\Buttons\\WHITE8X8" },
}

local maskFrame

local function cmdMask()
    if maskFrame then
        maskFrame:SetShown(not maskFrame:IsShown())
        return
    end
    maskFrame = CreateFrame("Frame", nil, UIParent, "BasicFrameTemplateWithInset")
    maskFrame:SetSize(660, 170)
    maskFrame:SetPoint("CENTER")
    maskFrame:SetFrameStrata("FULLSCREEN_DIALOG")
    maskFrame:EnableMouse(true)
    maskFrame:SetMovable(true)
    maskFrame:RegisterForDrag("LeftButton")
    maskFrame:SetScript("OnDragStart", maskFrame.StartMoving)
    maskFrame:SetScript("OnDragStop", maskFrame.StopMovingOrSizing)
    local title = maskFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -5)
    title:SetText("Masks for rounded art (/fgp mask)")
    log("INFO", "mask: CreateMaskTexture=%s", show(type(maskFrame.CreateMaskTexture)))
    for i, candidate in ipairs(MASK_CANDIDATES) do
        local ok, place = pcall(CreateFrame, "Frame", nil, maskFrame, "BackdropTemplate")
        if not ok then
            place = CreateFrame("Frame", nil, maskFrame)
        end
        place:SetSize(106, 80)
        place:SetPoint("TOPLEFT", 16 + (i - 1) * 126, -40)
        local art = place:CreateTexture(nil, "BACKGROUND", nil, 1)
        art:SetPoint("TOPLEFT", 2, -2)
        art:SetPoint("BOTTOMRIGHT", -2, 2)
        local atlasOk = pcall(art.SetAtlas, art, "spec-thumbnail-druid-feral")
        if not atlasOk then
            art:SetColorTexture(0.6, 0.3, 0.1, 1)
        end
        local path = candidate[2]
        local exists = path and fileExists(path)
        if path and type(place.CreateMaskTexture) == "function" then
            local mask = place:CreateMaskTexture()
            mask:SetAllPoints(art)
            local setOk, err = pcall(mask.SetTexture, mask, path, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            local addOk, addErr = pcall(art.AddMaskTexture, art, mask)
            store("RECV", "mask: %s exists=%s set=%s %s add=%s %s", candidate[1], show(exists), show(setOk), show(err),
                show(addOk), show(addErr))
        end
        if place.SetBackdrop then
            place:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14 })
            place:SetBackdropBorderColor(1, 1, 1, 0.5)
        end
        local label = maskFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("TOP", place, "BOTTOM", 0, -4)
        label:SetText(i .. ") " .. candidate[1] .. (path and exists == false and " (missing)" or ""))
    end
    maskFrame:Show()
    log("INFO", "mask: shown; please take a screenshot")
end

-- Commands added later live in one table: the main chunk is near Lua's 200
-- locals.
local Extra = {}

-- Scroll bars for Who is looking: each candidate template in a test window,
-- which exist and what they offer, and where a drag or a click on an arrow
-- scrolls to.
Extra.SCROLLBAR_TEMPLATES = { "WowTrimScrollBar", "MinimalScrollBar", "WowClassicScrollBar",
    "UIPanelScrollBarTemplate" }
Extra.SCROLLBAR_METHODS = { "SetScrollPercentage", "GetScrollPercentage", "SetVisibleExtentPercentage",
    "SetPanExtentPercentage", "RegisterCallback", "SetMinMaxValues", "SetValue", "SetValueStep" }

function Extra.scrollbar()
    if Extra.scrollFrame then
        Extra.scrollFrame:SetShown(not Extra.scrollFrame:IsShown())
        return
    end
    local f = CreateFrame("Frame", nil, UIParent, "BasicFrameTemplateWithInset")
    Extra.scrollFrame = f
    f:SetSize(460, 250)
    f:SetPoint("CENTER")
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -5)
    title:SetText("Scroll bars (/fgp scrollbar)")
    for i, name in ipairs(Extra.SCROLLBAR_TEMPLATES) do
        local kind = name == "UIPanelScrollBarTemplate" and "Slider" or "EventFrame"
        local ok, bar = pcall(CreateFrame, kind, "ForeverGroupsProbeScroll" .. i, f, name)
        if not ok or not bar then
            ok, bar = pcall(CreateFrame, "Frame", "ForeverGroupsProbeScrollF" .. i, f, name)
        end
        local label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", 20 + (i - 1) * 110, -210)
        label:SetText(i .. ") " .. name .. ((ok and bar) and "" or " (missing)"))
        if ok and bar then
            bar:ClearAllPoints()
            bar:SetPoint("TOPLEFT", 40 + (i - 1) * 110, -40)
            bar:SetHeight(160)
            local methods = {}
            for _, method in ipairs(Extra.SCROLLBAR_METHODS) do
                if type(bar[method]) == "function" then
                    methods[#methods + 1] = method
                end
            end
            store("INFO", "scrollbar %s: made (%s), width %s, methods %s", name, kind, show(bar:GetWidth()),
                table.concat(methods, ","))
            if bar.SetVisibleExtentPercentage then
                pcall(bar.SetVisibleExtentPercentage, bar, 0.3)
            end
            if bar.SetPanExtentPercentage then
                pcall(bar.SetPanExtentPercentage, bar, 0.1)
            end
            if bar.SetScrollPercentage then
                pcall(bar.SetScrollPercentage, bar, 0)
            end
            if bar.SetMinMaxValues then
                pcall(bar.SetMinMaxValues, bar, 0, 100)
                pcall(bar.SetValue, bar, 0)
            end
            if bar.RegisterCallback then
                local events = _G.BaseScrollBoxEvents
                local event = (events and events.OnScroll) or "OnScroll"
                local cbOk, err = pcall(bar.RegisterCallback, bar, event, function(_, percentage)
                    log("RECV", "scrollbar %s scrolled to %s", name, show(percentage))
                end, f)
                store("INFO", "scrollbar %s: callback %s on %s %s", name, show(cbOk), show(event), show(err))
            end
            if bar.HookScript then
                pcall(bar.HookScript, bar, "OnValueChanged", function(_, value)
                    log("RECV", "scrollbar %s value %s", name, show(value))
                end)
            end
        else
            store("WARN", "scrollbar %s: missing (%s)", name, show(bar))
        end
    end
    f:Show()
    log("INFO", "scrollbar: shown; drag each bar and click its arrows, take a screenshot, then /reload")
end

-- Raids for battleground premades: whether the addon may turn the party
-- into a raid without a click (from a timer), and back again. Only as the
-- leader of a party outside an instance: the group is a raid for a few
-- seconds.
local raidTest

local function raidStep(text, fnName)
    local fn = resolve("C_PartyInfo." .. fnName) or resolve(fnName)
    if type(fn) ~= "function" then
        log("FAIL", "raid: %s missing", fnName)
        return
    end
    raidTest.blocked = nil
    local ok, err = pcall(fn)
    log(ok and "INFO" or "FAIL", "raid: %s from a timer -> %s %s", text, show(ok), show(err))
    C_Timer.After(2, function()
        log("RECV", "raid: after %s: IsInRaid=%s IsInGroup=%s members=%s blocked=%s", text, show(IsInRaid()),
            show(IsInGroup()), show(GetNumGroupMembers()), show(raidTest.blocked))
    end)
end

Extra.ROLE_WORDS = { tank = "TANK", heal = "HEALER", healer = "HEALER", dps = "DAMAGER", damager = "DAMAGER" }

function Extra.restrictionState()
    local active = C_RestrictedActions and C_RestrictedActions.IsAddOnRestrictionActive
    local kinds = Enum and Enum.AddOnRestrictionType
    if type(active) ~= "function" or type(kinds) ~= "table" then
        return "restrictions n/a"
    end
    local parts = {}
    for _, name in ipairs({ "Combat", "Encounter", "ChallengeMode", "PvPMatch" }) do
        if kinds[name] ~= nil then
            local ok, value = pcall(active, kinds[name])
            parts[#parts + 1] = name .. "=" .. (ok and show(value) or "error")
        end
    end
    return "restrictions " .. table.concat(parts, " ")
end

function Extra.setRoleTry(unit, wanted, how)
    log("INFO", "setrole (%s): %s %s has %s, setting %s; leader=%s InCombatLockdown=%s you in combat=%s "
        .. "%s in combat=%s; %s", how, unit, show(UnitName(unit)), show(UnitGroupRolesAssigned(unit)), wanted,
        show(UnitIsGroupLeader("player")), show(InCombatLockdown()), show(UnitAffectingCombat("player")), unit,
        show(UnitAffectingCombat(unit)), Extra.restrictionState())
    local ok, err = pcall(UnitSetRole, unit, wanted)
    log(ok and "INFO" or "FAIL", "setrole (%s): UnitSetRole %s", how, ok and "returned without error" or show(err))
    for _, delay in ipairs({ 0.5, 2 }) do
        C_Timer.After(delay, function()
            local now = UnitGroupRolesAssigned(unit)
            log(now == wanted and "PASS" or "FAIL", "setrole (%s) after %.1f s: %s has %s (wanted %s)", how, delay,
                unit, show(now), wanted)
        end)
    end
end

-- Whether UnitSetRole from addon code takes while the player fights: from
-- a timer as Forever Groups calls it, or (now) right in the slash command.
function Extra.setRole(rest)
    local unit, wanted, now = "party1", nil, false
    for word in (rest or ""):lower():gmatch("%S+") do
        if Extra.ROLE_WORDS[word] then
            wanted = Extra.ROLE_WORDS[word]
        elseif word == "now" then
            now = true
        elseif word:match("^party%d$") then
            unit = word
        end
    end
    if not UnitExists(unit) then
        log("FAIL", "setrole: no %s; be in a party (as its leader)", unit)
        return
    end
    if not wanted then
        local current = UnitGroupRolesAssigned(unit)
        local allowed = { TANK = true, HEALER = true, DAMAGER = true }
        if type(UnitGetAvailableRoles) == "function" then
            local ok, tank, heal, dps = pcall(UnitGetAvailableRoles, unit)
            if ok then
                allowed = { TANK = tank == true, HEALER = heal == true, DAMAGER = dps == true }
            end
        end
        for _, role in ipairs({ "DAMAGER", "HEALER", "TANK" }) do
            if not wanted and role ~= current and allowed[role] then
                wanted = role
            end
        end
    end
    if not wanted then
        log("FAIL", "setrole: no other role WoW allows for %s; name one (tank, heal, dps)", unit)
        return
    end
    if now then
        Extra.setRoleTry(unit, wanted, "in the slash command")
        return
    end
    log("INFO", "setrole: setting %s's role to %s in 3 s from a timer, as Forever Groups does", unit, wanted)
    C_Timer.After(3, function()
        Extra.setRoleTry(unit, wanted, "from a timer")
    end)
end

local function cmdRaid()
    log("INFO", "raid: C_PartyInfo.ConvertToRaid=%s ConvertToRaid=%s C_PartyInfo.ConvertToParty=%s ConvertToParty=%s",
        type(resolve("C_PartyInfo.ConvertToRaid")), type(_G.ConvertToRaid), type(resolve("C_PartyInfo.ConvertToParty")),
        type(_G.ConvertToParty))
    if not IsInGroup() or IsInRaid() or not UnitIsGroupLeader("player") then
        log("FAIL", "raid: be the leader of a party (not a raid) for this test")
        return
    end
    if IsInInstance() then
        log("FAIL", "raid: leave the instance first; the group is a raid for a few seconds")
        return
    end
    raidTest = {}
    C_Timer.After(1, function()
        raidStep("ConvertToRaid", "ConvertToRaid")
    end)
    C_Timer.After(6, function()
        raidStep("ConvertToParty", "ConvertToParty")
    end)
    log("INFO", "raid: turning the party into a raid in 1 s and back in 6 s, both from a timer")
end

function Extra.bossLocks(when)
    log("INFO", "bosses %s: GetInstanceLockTimeRemaining = %s", when, probeCall("GetInstanceLockTimeRemaining"))
    for i = 1, 8 do
        log("INFO", "bosses %s: encounter %d = %s", when, i, probeCall("GetInstanceLockTimeRemainingEncounter", i))
    end
    log("INFO", "bosses %s: GetNumSavedInstances = %s", when, probeCall("GetNumSavedInstances"))
end

-- After /fgp bosses: asks the server for fresh instance info, and reads the
-- lock info again after every boss kill seen for the next hour.
function Extra.watchBosses()
    if not Extra.bossFrame then
        Extra.bossFrame = CreateFrame("Frame")
        Extra.bossFrame:RegisterEvent("UPDATE_INSTANCE_INFO")
        Extra.bossFrame:RegisterEvent("ENCOUNTER_END")
        Extra.bossFrame:RegisterEvent("BOSS_KILL")
        Extra.bossFrame:SetScript("OnEvent", function(_, event, ...)
            if GetTime() > (Extra.bossWatchUntil or 0) then
                return
            end
            if event == "UPDATE_INSTANCE_INFO" then
                Extra.bossLocks("after UPDATE_INSTANCE_INFO")
                return
            end
            log("INFO", "bosses: %s %s", event, dumpTable({ ... }))
            C_Timer.After(2, function()
                Extra.bossLocks("2 s after " .. event)
                if _G.RequestRaidInfo then
                    _G.RequestRaidInfo()
                end
            end)
        end)
    end
    Extra.bossWatchUntil = GetTime() + 3600
    if _G.RequestRaidInfo then
        _G.RequestRaidInfo()
    end
    log("INFO", "bosses: asked the server for instance info; boss kills are watched for an hour")
end

-- /fgp bossart: which bosses WoW's Adventure Guide has a 2D portrait for
-- (EJ_GetCreatureInfo's iconImage) and a model (displayInfo), per dungeon
-- of every tier. show <dungeon>: a test window with those portraits, and
-- beside each the portrait WoW draws from the model
-- (SetPortraitTextureFromCreatureDisplayID); off: close it.
function Extra.journalDungeons()
    local found = {}
    if type(EJ_GetInstanceByIndex) ~= "function" or type(EJ_GetEncounterInfoByIndex) ~= "function" then
        return found
    end
    local tiers = 1
    if type(EJ_GetNumTiers) == "function" then
        local ok, count = pcall(EJ_GetNumTiers)
        tiers = ok and type(count) == "number" and count > 0 and count or 1
    end
    for tier = 1, tiers do
        if type(EJ_SelectTier) == "function" then
            pcall(EJ_SelectTier, tier)
        end
        for index = 1, 200 do
            local ok, instance, name = pcall(EJ_GetInstanceByIndex, index, false)
            if not ok or not instance then
                break
            end
            if type(EJ_SelectInstance) == "function" then
                pcall(EJ_SelectInstance, instance)
            end
            local dungeon = { tier = tier, id = instance, name = name, bosses = {} }
            for i = 1, 40 do
                local okBoss, bossName, _, encounter = pcall(EJ_GetEncounterInfoByIndex, i, instance)
                if not okBoss or not bossName then
                    break
                end
                local okCreature, _, creatureName, _, displayInfo, iconImage = false, nil, nil, nil, nil, nil
                if type(EJ_GetCreatureInfo) == "function" then
                    okCreature, _, creatureName, _, displayInfo, iconImage = pcall(EJ_GetCreatureInfo, 1, encounter)
                end
                dungeon.bosses[#dungeon.bosses + 1] = { name = bossName, encounter = encounter,
                    creature = okCreature and creatureName or nil, display = okCreature and displayInfo or nil,
                    icon = okCreature and iconImage or nil }
            end
            found[#found + 1] = dungeon
        end
    end
    return found
end

function Extra.hasValue(value)
    return value ~= nil and value ~= 0 and value ~= ""
end

-- The Adventure Guide is empty on Forever: these bosses' models (display
-- ids, from ForeverDungeonJournal's data) to try the model portraits with.
Extra.BOSS_MODELS = {
    { name = "Ragefire Chasm", bosses = { { name = "Oggleflint", display = 11611 },
        { name = "Taragaman", display = 7970 }, { name = "Jergosh", display = 11429 },
        { name = "Bazzalan", display = 2007 } } },
    { name = "Ruins of Lordaeron", bosses = { { name = "The Baron", display = 144188 },
        { name = "Witherfang", display = 144189 }, { name = "The Abandoned", display = 138667 },
        { name = "Bjork", display = 144170 }, { name = "Rath'mael", display = 144175 } } },
    { name = "Hall of Thanes", bosses = { { name = "Faldrim", display = 142826 },
        { name = "Plunder", display = 142840 }, { name = "Durgen", display = 142837 } } },
}

function Extra.bossArtShow(query)
    local wanted = query:lower()
    local found
    for _, dungeon in ipairs(Extra.journalDungeons()) do
        if not found and type(dungeon.name) == "string" and dungeon.name:lower():find(wanted, 1, true) then
            found = dungeon
        end
    end
    for _, dungeon in ipairs(Extra.BOSS_MODELS) do
        if not found and dungeon.name:lower():find(wanted, 1, true) then
            found = dungeon
        end
    end
    if not found then
        log("INFO", "bossart: no dungeon in the Adventure Guide matches '%s'", query)
        return
    end
    local frame = Extra.bossArtFrame
    if not frame then
        frame = CreateFrame("Frame", "ForeverGroupsProbeBossArt", UIParent, "BackdropTemplate")
        frame:SetPoint("CENTER")
        frame:SetFrameStrata("DIALOG")
        frame:SetMovable(true)
        frame:EnableMouse(true)
        frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart", frame.StartMoving)
        frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
        if frame.SetBackdrop then
            frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8" })
            frame:SetBackdropColor(0.08, 0.07, 0.05, 0.95)
        end
        frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        frame.title:SetPoint("TOPLEFT", 10, -8)
        frame.cells = {}
        Extra.bossArtFrame = frame
    end
    local count = math.min(#found.bosses, 10)
    frame:SetSize(20 + count * 76, 190)
    frame.title:SetText(string.format("%s  (top: Adventure Guide icon, bottom: from the model)", tostring(found.name)))
    local drawPortrait = rawget(_G, "SetPortraitTextureFromCreatureDisplayID")
    for i = 1, math.max(count, #frame.cells) do
        local cell = frame.cells[i]
        if i <= count then
            if not cell then
                cell = {}
                cell.icon = frame:CreateTexture(nil, "ARTWORK")
                cell.icon:SetSize(64, 64)
                cell.model = frame:CreateTexture(nil, "ARTWORK")
                cell.model:SetSize(64, 64)
                cell.label = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                cell.label:SetWidth(72)
                frame.cells[i] = cell
            end
            local boss = found.bosses[i]
            local x = 10 + (i - 1) * 76
            cell.icon:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -30)
            cell.model:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -100)
            cell.label:SetPoint("TOP", cell.model, "BOTTOM", 0, -2)
            cell.label:SetText(tostring(boss.name))
            if Extra.hasValue(boss.icon) then
                cell.icon:SetTexture(boss.icon)
            else
                cell.icon:SetColorTexture(0.3, 0, 0, 0.6)
            end
            local drawn = false
            if Extra.hasValue(boss.display) and type(drawPortrait) == "function" then
                drawn = pcall(drawPortrait, cell.model, boss.display)
            end
            if not drawn then
                cell.model:SetColorTexture(0.3, 0, 0, 0.6)
            end
            for _, part in pairs(cell) do
                part:Show()
            end
            log("RECV", "bossart show: %s: icon %s, display %s, drawn from model %s", tostring(boss.name),
                show(boss.icon), show(boss.display), tostring(drawn))
        elseif cell then
            for _, part in pairs(cell) do
                part:Hide()
            end
        end
    end
    frame:Show()
    print("  Red squares: nothing there. Drag the window; /fgp bossart off closes it.")
end

function Extra.bossArt(rest)
    rest = rest or ""
    if rest == "off" then
        if Extra.bossArtFrame then
            Extra.bossArtFrame:Hide()
        end
        return
    end
    local query = rest:match("^show%s+(.+)$")
    if query then
        Extra.bossArtShow(query)
        return
    end
    for _, path in ipairs({ "EJ_GetNumTiers", "EJ_SelectTier", "EJ_GetInstanceByIndex", "EJ_SelectInstance",
        "EJ_GetEncounterInfoByIndex", "EJ_GetCreatureInfo", "SetPortraitTextureFromCreatureDisplayID" }) do
        store("INFO", "bossart: %s %s", path, type(resolve(path)))
    end
    local dungeons = Extra.journalDungeons()
    local withIcons, total = 0, 0
    for _, dungeon in ipairs(dungeons) do
        local icons, displays = 0, 0
        for _, boss in ipairs(dungeon.bosses) do
            icons = icons + (Extra.hasValue(boss.icon) and 1 or 0)
            displays = displays + (Extra.hasValue(boss.display) and 1 or 0)
            store("RECV", "bossart: %s | %s (encounter %s, creature %s): icon %s, display %s", tostring(dungeon.name),
                tostring(boss.name), show(boss.encounter), show(boss.creature), show(boss.icon), show(boss.display))
        end
        total = total + 1
        withIcons = withIcons + (icons > 0 and 1 or 0)
        log("RECV", "bossart: tier %d %s (%s): %d bosses, %d with an icon, %d with a model", dungeon.tier,
            tostring(dungeon.name), show(dungeon.id), #dungeon.bosses, icons, displays)
    end
    log("INFO", "bossart: %d dungeons in the Adventure Guide, %d with boss icons. Every boss is in the saved log.",
        total, withIcons)
    print("  Then: /fgp bossart show ragefire, ruins or thanes (built-in models when the guide has none).")
end

-- /fgp font: does a font made with CreateFont + SetFont(FRIZQT__) (as the
-- addon's design system does) show Cyrillic names, next to WoW's own
-- GameFontNormal and, when the client has it, a CreateFontFamily font.
function Extra.font(rest)
    if rest == "off" then
        if Extra.fontFrame then
            Extra.fontFrame:Hide()
        end
        return
    end
    local frame = Extra.fontFrame
    if not frame then
        frame = CreateFrame("Frame", "ForeverGroupsProbeFont", UIParent, "BackdropTemplate")
        frame:SetSize(520, 130)
        frame:SetPoint("CENTER")
        frame:SetFrameStrata("DIALOG")
        if frame.SetBackdrop then
            frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8" })
            frame:SetBackdropColor(0.08, 0.07, 0.05, 0.95)
        end
        frame.lines = {}
        Extra.fontFrame = frame
    end
    local sample = "Roos Bieff  ·  Привет Мир  ·  Nóa Aurora"
    local fonts = {}
    local plain = CreateFont("ForeverGroupsProbeFontPlain")
    plain:SetFont("Fonts\\FRIZQT__.TTF", 14, "")
    fonts[#fonts + 1] = { "CreateFont + FRIZQT__", plain }
    fonts[#fonts + 1] = { "GameFontNormal", GameFontNormal }
    local makeFamily = rawget(_G, "CreateFontFamily")
    if type(makeFamily) == "function" then
        local ok, family = pcall(makeFamily, "ForeverGroupsProbeFontFamily", {
            { alphabet = "roman", file = "Fonts\\FRIZQT__.TTF", height = 14, flags = "" },
            { alphabet = "russian", file = "Fonts\\FRIZQT___CYR.TTF", height = 14, flags = "" },
        })
        fonts[#fonts + 1] = { "CreateFontFamily", ok and family or nil }
        log("INFO", "font: CreateFontFamily -> %s", ok and "ok" or show(family))
    else
        log("INFO", "font: CreateFontFamily missing")
    end
    log("INFO", "font: locale %s, STANDARD_TEXT_FONT %s, GameFontNormal %s", tostring(GetLocale()),
        tostring(STANDARD_TEXT_FONT), tostring((GameFontNormal:GetFont())))
    for i, item in ipairs(fonts) do
        local line = frame.lines[i] or frame:CreateFontString(nil, "OVERLAY")
        frame.lines[i] = line
        line:SetPoint("TOPLEFT", 10, -10 - (i - 1) * 36)
        if item[2] then
            line:SetFontObject(item[2])
            line:SetText(item[1] .. ":  " .. sample)
        else
            line:SetFontObject(GameFontNormal)
            line:SetText(item[1] .. ": failed")
        end
        line:Show()
    end
    frame:Show()
    print("  Look whether the Cyrillic words show on each line; /fgp font off closes it.")
end

-- /fgp screen: how big UIParent, the screen and both windows really are,
-- in UI units and in screen pixels.
function Extra.screen()
    local function call(object, method)
        local fn = object and object[method]
        if type(fn) ~= "function" then
            return "n/a"
        end
        local ok, a, b = pcall(fn, object)
        if not ok then
            return "error"
        end
        return b ~= nil and (tostring(a) .. " x " .. tostring(b)) or tostring(a)
    end
    local physical = type(GetPhysicalScreenSize) == "function" and call(_G, "GetPhysicalScreenSize") or "n/a"
    log("INFO", "screen: physical %s, GetScreenWidth %s, GetScreenHeight %s, useUiScale=%s uiScale=%s",
        physical, call(_G, "GetScreenWidth"), call(_G, "GetScreenHeight"),
        tostring(GetCVar and GetCVar("useUiScale")), tostring(GetCVar and GetCVar("uiScale")))
    log("INFO", "screen: UIParent %s x %s, scale %s, effective %s", call(UIParent, "GetWidth"),
        call(UIParent, "GetHeight"), call(UIParent, "GetScale"), call(UIParent, "GetEffectiveScale"))
    for _, name in ipairs({ "ForeverGroupsFrame", "LFGForeverFrame" }) do
        local frame = _G[name]
        if frame then
            log("INFO", "screen: %s %s x %s, scale %s, effective %s, shown %s", name, call(frame, "GetWidth"),
                call(frame, "GetHeight"), call(frame, "GetScale"), call(frame, "GetEffectiveScale"),
                call(frame, "IsShown"))
        else
            log("INFO", "screen: %s not there", name)
        end
    end
    log("INFO", "screen: GameFontNormal %s", show(select(2, GameFontNormal:GetFont())))
    print("  Saved; /reload to write it to ForeverGroupsProbeDB.")
end

-- /fgp circle: which round mask this client draws sharp. Three blue discs:
-- A CircleMaskScalable as a file, B as an atlas, C TempPortraitAlphaMask;
-- what each call returns is logged.
function Extra.circle(rest)
    if rest == "off" then
        if Extra.circleFrame then
            Extra.circleFrame:Hide()
        end
        return
    end
    local frame = Extra.circleFrame
    if not frame then
        frame = CreateFrame("Frame", "ForeverGroupsProbeCircle", UIParent)
        frame:SetSize(560, 220)
        frame:SetPoint("CENTER")
        frame:SetFrameStrata("DIALOG")
        local bg = frame:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.12, 0.1, 0.07, 1)
        Extra.circleFrame = frame
        local tries = {
            { "A", function(m) return m:SetTexture("Interface\\Masks\\CircleMaskScalable", "CLAMPTOBLACKADDITIVE",
                "CLAMPTOBLACKADDITIVE") end },
            { "B", function(m) return m:SetAtlas("CircleMaskScalable") end },
            { "C", function(m) return m:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask",
                "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE") end },
        }
        for i, try in ipairs(tries) do
            local disc = frame:CreateTexture(nil, "ARTWORK")
            disc:SetSize(160, 160)
            disc:SetPoint("LEFT", 20 + (i - 1) * 180, 0)
            disc:SetColorTexture(0.2, 0.45, 1, 1)
            local mask = frame:CreateMaskTexture()
            local ok, result = pcall(try[2], mask)
            mask:SetAllPoints(disc)
            disc:AddMaskTexture(mask)
            local fileId = mask.GetTextureFileID and select(2, pcall(mask.GetTextureFileID, mask))
            local label = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            label:SetPoint("TOP", disc, "BOTTOM", 0, -4)
            label:SetText(try[1])
            log("INFO", "circle %s: ok=%s returned=%s fileID=%s texture=%s", try[1], tostring(ok), show(result),
                show(fileId), show(mask.GetTexture and select(2, pcall(mask.GetTexture, mask))))
        end
    end
    frame:Show()
    print("  Three discs A, B, C: which have a sharp edge? /fgp circle off closes it; /reload saves the log.")
end

-- /fgp loadscreens [from | next | off]: 40 file ids from `from` (Forever's
-- own loading screens sit around 7963734-7963784) as small pictures with
-- their id, and a few guessed paths, to find Barrow Deeps' picture by eye.
Extra.LOADSCREEN_PATHS = { "LoadScreenBarrowDeeps", "LoadScreenBarrowDens", "LoadScreenHyjalSummit",
    "LoadScreenMountHyjal" }

function Extra.loadscreens(rest)
    local frame = Extra.loadscreenFrame
    if rest == "off" then
        if frame then
            frame:Hide()
        end
        return
    end
    local from = tonumber(rest) or (rest == "next" and Extra.loadscreenFrom and Extra.loadscreenFrom + 40) or 7963730
    Extra.loadscreenFrom = from
    local cols, w, h = 8, 140, 70
    if not frame then
        frame = CreateFrame("Frame", "ForeverGroupsProbeLoadscreens", UIParent)
        frame:SetSize(cols * (w + 6) + 14, 6 * (h + 20) + 20)
        frame:SetPoint("CENTER")
        frame:SetFrameStrata("DIALOG")
        local bg = frame:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.05, 0.05, 0.05, 0.95)
        frame.cells = {}
        for i = 1, 48 do
            local cell = frame:CreateTexture(nil, "ARTWORK")
            cell:SetSize(w, h)
            cell:SetPoint("TOPLEFT", 10 + ((i - 1) % cols) * (w + 6), -10 - math.floor((i - 1) / cols) * (h + 20))
            cell.label = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            cell.label:SetPoint("TOP", cell, "BOTTOM", 0, -2)
            frame.cells[i] = cell
        end
        Extra.loadscreenFrame = frame
    end
    for i, cell in ipairs(frame.cells) do
        local texture, name
        if i <= 40 then
            texture, name = from + i - 1, tostring(from + i - 1)
        elseif Extra.LOADSCREEN_PATHS[i - 40] then
            name = Extra.LOADSCREEN_PATHS[i - 40]
            texture = "Interface\\Glues\\LoadingScreens\\" .. name
        end
        cell:SetShown(texture ~= nil)
        cell.label:SetText(name or "")
        if texture then
            local ok, result = pcall(cell.SetTexture, cell, texture)
            local fileId = cell.GetTextureFileID and select(2, pcall(cell.GetTextureFileID, cell))
            log("INFO", "loadscreens %s: ok=%s returned=%s fileID=%s", name, tostring(ok), show(result), show(fileId))
        end
    end
    frame:Show()
    print(string.format("  File ids %d-%d (and a few paths). Which one is Barrow Deeps? /fgp loadscreens next"
        .. " shows the next 40, /fgp loadscreens <id> from that id, /fgp loadscreens off closes it.", from, from + 39))
end

-- /fgp bosses: inside a dungeon, does the client know which bosses of this
-- instance are already down (also ones killed before the player joined)?
function Extra.bosses()
    local instanceInfo = { pcall(GetInstanceInfo) }
    log("INFO", "bosses: GetInstanceInfo = %s", dumpTable({ unpack(instanceInfo, 2) }))
    local difficulty = instanceInfo[5]
    local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    log("INFO", "bosses: map %s, IsInInstance %s", show(map), show(IsInInstance()))
    for _, path in ipairs({ "C_EncounterJournal.IsEncounterComplete", "C_RaidLocks.IsEncounterComplete",
        "C_EncounterJournal.GetEncountersOnMap", "GetInstanceLockTimeRemaining", "GetNumSavedInstances",
        "GetSavedInstanceInfo", "GetInstanceLockTimeRemainingEncounter", "RequestRaidInfo",
        "C_ScenarioInfo.GetScenarioInfo", "C_ScenarioInfo.GetCriteriaInfo" }) do
        log("INFO", "bosses: %s %s", path, type(resolve(path)))
    end
    Extra.bossLocks("now")
    Extra.watchBosses()
    local count = resolve("GetNumSavedInstances")
    local saved = count and select(2, pcall(count))
    for i = 1, type(saved) == "number" and math.min(saved, 10) or 0 do
        log("INFO", "bosses: GetSavedInstanceInfo(%d) = %s", i, probeCall("GetSavedInstanceInfo", i))
    end
    if map then
        log("INFO", "bosses: GetEncountersOnMap(%s) = %s", show(map),
            probeCall("C_EncounterJournal.GetEncountersOnMap", map))
    end
    local journal = map and EJ_GetInstanceForMap and select(2, pcall(EJ_GetInstanceForMap, map))
    log("INFO", "bosses: EJ_GetInstanceForMap = %s", show(journal))
    for i = 1, type(journal) == "number" and journal ~= 0 and 20 or 0 do
        local ok, name, _, journalEncounter, _, _, _, dungeonEncounter = pcall(EJ_GetEncounterInfoByIndex, i, journal)
        if not ok or not name then
            break
        end
        log("INFO", "bosses: %d %s (journal %s, encounter %s): EJ complete %s, RaidLocks complete %s", i, show(name),
            show(journalEncounter), show(dungeonEncounter),
            probeCall("C_EncounterJournal.IsEncounterComplete", journalEncounter),
            probeCall("C_RaidLocks.IsEncounterComplete", map, dungeonEncounter, difficulty))
    end
    Extra.bossScenario()
    Extra.bossLfgDungeon(instanceInfo[2], instanceInfo[9])
    Extra.bossListings()
    Extra.bossUnits()
    Extra.bossGlobals()
end

-- The objective tracker's source: a scenario with steps and criteria.
function Extra.bossScenario()
    log("INFO", "bosses: GetScenarioInfo %s | C_ScenarioInfo.GetScenarioInfo %s | GetScenarioStepInfo %s",
        probeCall("GetScenarioInfo"), probeCall("C_ScenarioInfo.GetScenarioInfo"), probeCall("GetScenarioStepInfo"))
    log("INFO", "bosses: C_ScenarioInfo.GetScenarioStepInfo %s", probeCall("C_ScenarioInfo.GetScenarioStepInfo"))
    for i = 1, 10 do
        local criteria = probeCall("C_ScenarioInfo.GetCriteriaInfo", i)
        local old = probeCall("C_Scenario.GetCriteriaInfo", i)
        if criteria ~= "(no returns)" and criteria ~= "nil" or old ~= "(no returns)" and old ~= "missing" then
            log("INFO", "bosses: criteria %d: C_ScenarioInfo %s | C_Scenario %s", i, criteria, old)
        end
    end
    log("INFO", "bosses: C_Scenario.IsInScenario %s, GetInfo %s", probeCall("C_Scenario.IsInScenario"),
        probeCall("C_Scenario.GetInfo"))
end

-- The Dungeon Finder knows which bosses are down when it puts a player into
-- a run in progress: GetLFGDungeonEncounterInfo's isKilled.
function Extra.bossLfgDungeon(instanceName, instanceId)
    local info = resolve("GetLFGDungeonInfo")
    if type(info) ~= "function" then
        log("FAIL", "bosses: GetLFGDungeonInfo missing")
        return
    end
    local found = 0
    for id = 1, 4000 do
        local ok, name = pcall(info, id)
        if ok and name and (name == instanceName or select(23, pcall(info, id)) == instanceId) then
            found = found + 1
            log("INFO", "bosses: LFG dungeon %d %s: map %s, encounters %s", id, show(name),
                show(select(23, pcall(info, id))), probeCall("GetLFGDungeonNumEncounters", id))
            for i = 1, 10 do
                local encounter = probeCall("GetLFGDungeonEncounterInfo", id, i)
                if encounter == "(no returns)" or encounter:find("^nil") then
                    break
                end
                log("INFO", "bosses: LFG dungeon %d encounter %d = %s", id, i, encounter)
            end
        end
    end
    log("INFO", "bosses: %d LFG dungeons named %s or with map %s; GetPartyLFGID %s", found, show(instanceName),
        show(instanceId), probeCall("GetPartyLFGID"))
end

-- A listed group's defeated bosses, as the Group Finder shows in a tooltip.
function Extra.bossListings()
    log("INFO", "bosses: HasActiveEntryInfo %s, GetActiveEntryInfo %s", probeCall("C_LFGList.HasActiveEntryInfo"),
        probeCall("C_LFGList.GetActiveEntryInfo"))
    local ok, _, results = pcall(C_LFGList.GetSearchResults)
    local shown = 0
    for _, id in ipairs(ok and type(results) == "table" and results or {}) do
        local encounters = probeCall("C_LFGList.GetSearchResultEncounterInfo", id)
        if encounters ~= "(no returns)" and encounters ~= "nil" and encounters ~= "{}" and shown < 15 then
            shown = shown + 1
            log("INFO", "bosses: listing %s defeated %s", show(id), encounters)
        end
    end
    log("INFO", "bosses: %d of %d Group Finder results tell defeated bosses (GetSearchResultEncounterInfo %s)", shown,
        ok and type(results) == "table" and #results or 0, type(resolve("C_LFGList.GetSearchResultEncounterInfo")))
end

-- Target, mouseover and nameplates: a boss corpse in sight says dead.
function Extra.bossUnits()
    local units = { "target", "mouseover", "focus" }
    for i = 1, 40 do
        units[#units + 1] = "nameplate" .. i
    end
    local identities = 0
    for _, unit in ipairs(units) do
        if UnitExists(unit) then
            log("INFO", "bosses: %s boss mob %s, quest boss %s", unit, probeCall("UnitIsBossMob", unit),
                probeCall("UnitIsQuestBoss", unit))
            log("INFO", "bosses: %s %s dead %s classification %s level %s guid %s", unit, show(UnitName(unit)),
                show(_G.UnitIsDead(unit)), show(_G.UnitClassification(unit)), show(UnitLevel(unit)),
                show(UnitGUID(unit)))
            if unit == "target" or unit == "mouseover" or (not UnitIsPlayer(unit) and identities < 2) then
                identities = identities + 1
                Extra.bossIdentity(unit)
            end
        end
    end
end

-- With name and GUID secret: what else tells which NPC this is (its 3D
-- model, the tooltip, creature type, health)?
function Extra.bossIdentity(unit)
    log("INFO", "bosses: %s identity secret %s, creature type %s, family %s, health max %s, sex %s", unit,
        probeCall("C_Secrets.ShouldUnitIdentityBeSecret", unit), probeCall("UnitCreatureType", unit),
        probeCall("UnitCreatureFamily", unit), probeCall("UnitHealthMax", unit), probeCall("UnitSex", unit))
    local ok, tooltip = pcall(resolve("C_TooltipInfo.GetUnit"), unit)
    for i, line in ipairs(ok and type(tooltip) == "table" and tooltip.lines or {}) do
        log("INFO", "bosses: %s tooltip line %d: %s", unit, i, show(line.leftText))
    end
    log("INFO", "bosses: %s tooltip %s", unit, ok and type(tooltip) == "table" and ("id " .. show(tooltip.id)
        .. ", guid " .. show(tooltip.guid)) or show(tooltip))
    Extra.models = Extra.models or {}
    local model = Extra.models[unit] or CreateFrame("PlayerModel", nil, UIParent)
    Extra.models[unit] = model
    model:SetSize(64, 64)
    model:SetPoint("CENTER")
    model:SetAlpha(0)
    model:Show()
    local set = pcall(model.SetUnit, model, unit)
    local function read(when)
        for _, method in ipairs({ "GetModelFileID", "GetDisplayInfo", "GetCreatureDisplayID", "GetModel" }) do
            if type(model[method]) == "function" then
                local okRead, value = pcall(model[method], model)
                log("INFO", "bosses: %s model %s (%s) = %s", unit, method, when,
                    okRead and show(value) or "error: " .. show(value))
            end
        end
    end
    log("INFO", "bosses: %s model SetUnit ok %s", unit, show(set))
    read("now")
    C_Timer.After(1, function()
        read("after 1 s")
        model:Hide()
    end)
end

-- /fgp zones: every zone with its continent and where it lies on it, how
-- far each is from a few dungeon entrances, and whether the zone names the
-- Group Finder gives (areaName) are found among the map names.
Extra.ENTRANCES = {
    { "Ruins of Lordaeron", 1420, 0.634, 0.674 }, { "Ragefire Chasm", 1454, 0.526, 0.490 },
    { "Wailing Caverns", 1413, 0.460, 0.364 }, { "The Deadmines", 1436, 0.425, 0.717 },
}

function Extra.continentOf(map)
    local continent = Enum and Enum.UIMapType and Enum.UIMapType.Continent or 2
    local current, guard = map, 0
    while current and current ~= 0 and guard < 10 do
        local info = C_Map.GetMapInfo(current)
        if not info then
            return nil
        end
        if info.mapType == continent then
            return current
        end
        current, guard = info.parentMapID, guard + 1
    end
    return nil
end

function Extra.zoneMaps()
    local zones, seen = {}, {}
    local zoneType = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
    for _, root in ipairs({ 946, 947, 1414, 1415 }) do
        local ok, children = pcall(C_Map.GetMapChildrenInfo, root, zoneType, true)
        for _, child in ipairs(ok and type(children) == "table" and children or {}) do
            if not seen[child.mapID] then
                seen[child.mapID] = true
                local continent = Extra.continentOf(child.mapID)
                local rect = continent and { pcall(C_Map.GetMapRectOnMap, child.mapID, continent) }
                zones[#zones + 1] = { id = child.mapID, name = child.name, continent = continent,
                    rect = rect and rect[1] and { rect[2], rect[3], rect[4], rect[5] } or nil,
                    error = rect and not rect[1] and show(rect[2]) or nil }
            end
        end
    end
    table.sort(zones, function(a, b)
        return (a.continent or 0) < (b.continent or 0) or (a.continent == b.continent and a.name < b.name)
    end)
    return zones
end

function Extra.yardsTo(zone, continent, px, py)
    local r = zone.rect
    if not r or zone.continent ~= continent then
        return nil
    end
    local minX, maxX, minY, maxY = r[1], r[2], r[3], r[4]
    local dx = math.max(minX - px, 0, px - maxX)
    local dy = math.max(minY - py, 0, py - maxY)
    local ok, width, height = pcall(C_Map.GetMapWorldSize, continent)
    if not ok or not width or width == 0 then
        return nil
    end
    return math.floor(math.sqrt((dx * width) ^ 2 + (dy * height) ^ 2))
end

function Extra.zones()
    local zones = Extra.zoneMaps()
    log("INFO", "zones: GetMapRectOnMap %s, GetMapWorldSize %s, %d zone maps", type(C_Map.GetMapRectOnMap),
        type(C_Map.GetMapWorldSize), #zones)
    local byName, line = {}, {}
    for _, zone in ipairs(zones) do
        byName[zone.name] = zone
        local r = zone.rect
        line[#line + 1] = string.format("%d %s c%s %s", zone.id, zone.name, tostring(zone.continent),
            r and string.format("[%.2f-%.2f,%.2f-%.2f]", r[1], r[2], r[3], r[4]) or ("no rect " .. (zone.error or "")))
        if #line == 4 then
            log("INFO", "zones: %s", table.concat(line, " | "))
            line = {}
        end
    end
    if #line > 0 then
        log("INFO", "zones: %s", table.concat(line, " | "))
    end
    for _, continent in ipairs({ 1414, 1415, 947 }) do
        log("INFO", "zones: continent %d %s, world size %s", continent,
            show((C_Map.GetMapInfo(continent) or {}).name), probeCall("C_Map.GetMapWorldSize", continent))
    end
    for _, entrance in ipairs(Extra.ENTRANCES) do
        local continent = Extra.continentOf(entrance[2])
        local ok, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, entrance[2], continent or 0)
        if ok and minX then
            local px, py = minX + entrance[3] * (maxX - minX), minY + entrance[4] * (maxY - minY)
            local near = {}
            for _, zone in ipairs(zones) do
                local yards = Extra.yardsTo(zone, continent, px, py)
                if yards then
                    near[#near + 1] = { zone.name, yards }
                end
            end
            table.sort(near, function(a, b)
                return a[2] < b[2]
            end)
            local parts = {}
            for i = 1, math.min(14, #near) do
                parts[#parts + 1] = near[i][1] .. " " .. near[i][2]
            end
            log("INFO", "zones: nearest to %s (continent %s): %s", entrance[1], tostring(continent),
                table.concat(parts, ", "))
        else
            log("FAIL", "zones: no place for the %s entrance on continent %s", entrance[1], tostring(continent))
        end
    end
    local where = C_Map.GetBestMapForUnit("player")
    log("INFO", "zones: you are in GetZoneText %s, GetRealZoneText %s, map %s %s", show(_G.GetZoneText()),
        show(_G.GetRealZoneText()), show(where), show(where and (C_Map.GetMapInfo(where) or {}).name))
    local ok, _, results = pcall(C_LFGList.GetSearchResults)
    local names, found, missing = {}, 0, {}
    for _, id in ipairs(ok and type(results) == "table" and results or {}) do
        local okInfo, info = pcall(C_LFGList.GetSearchResultInfo, id)
        for i = 1, okInfo and info and info.numMembers or 0 do
            local okPlayer, player = pcall(C_LFGList.GetSearchResultPlayerInfo, id, i)
            local area = okPlayer and type(player) == "table" and player.areaName
            if type(area) == "string" and not isSecret(area) and not names[area] then
                names[area] = true
                if byName[area] then
                    found = found + 1
                else
                    missing[#missing + 1] = area
                end
            end
        end
    end
    log("INFO", "zones: Group Finder areas: %d found on the map, %d not: %s", found, #missing,
        table.concat(missing, ", "))
end

-- /fgp zonegraph: which zones border each other, from the zone WoW names at
-- each point of a grid over a continent (C_Map.GetMapInfoAtPosition), and
-- the rings of zones around a few dungeons' entrances.
function Extra.zoneAt(continent, x, y)
    local zoneType = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
    local ok, info = pcall(C_Map.GetMapInfoAtPosition, continent, x, y)
    local guard = 0
    while ok and info and info.mapType ~= zoneType and info.parentMapID and info.parentMapID ~= 0 and guard < 5 do
        if info.mapType == (Enum and Enum.UIMapType and Enum.UIMapType.Continent or 2) then
            return nil
        end
        info, guard = C_Map.GetMapInfo(info.parentMapID), guard + 1
    end
    return ok and info and info.mapType == zoneType and info.mapID or nil
end

function Extra.zoneGraph()
    if type(C_Map.GetMapInfoAtPosition) ~= "function" then
        log("FAIL", "zonegraph: C_Map.GetMapInfoAtPosition missing")
        return
    end
    Extra.neighbors = {}
    for _, continent in ipairs({ 1414, 1415 }) do
        local width, height = 150, 100
        local started = _G.debugprofilestop()
        local grid, cells, empty = {}, {}, 0
        for gy = 1, height do
            grid[gy] = {}
            for gx = 1, width do
                local zone = Extra.zoneAt(continent, (gx - 0.5) / width, (gy - 0.5) / height)
                grid[gy][gx] = zone or false
                if zone then
                    cells[zone] = (cells[zone] or 0) + 1
                else
                    empty = empty + 1
                end
            end
        end
        local took = _G.debugprofilestop() - started
        for gy = 1, height do
            for gx = 1, width do
                local here = grid[gy][gx]
                for _, other in ipairs({ grid[gy][gx + 1], grid[gy + 1] and grid[gy + 1][gx] }) do
                    if here and other and other ~= here then
                        Extra.neighbors[here] = Extra.neighbors[here] or {}
                        Extra.neighbors[other] = Extra.neighbors[other] or {}
                        Extra.neighbors[here][other], Extra.neighbors[other][here] = true, true
                    end
                end
            end
        end
        local count = 0
        for _ in pairs(cells) do
            count = count + 1
        end
        log("INFO", "zonegraph: continent %d: %dx%d points in %.0f ms, %d zones, %d points on no zone", continent,
            width, height, took, count, empty)
        for zone, n in pairs(cells) do
            local names = {}
            for other in pairs(Extra.neighbors[zone] or {}) do
                names[#names + 1] = (C_Map.GetMapInfo(other) or {}).name or tostring(other)
            end
            table.sort(names)
            log("INFO", "zonegraph: %s (%d, %d points): %s", (C_Map.GetMapInfo(zone) or {}).name or "?", zone, n,
                table.concat(names, ", "))
        end
    end
    for _, entrance in ipairs(Extra.ENTRANCES) do
        local continent = Extra.continentOf(entrance[2])
        local ok, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, entrance[2], continent or 0)
        local start = ok and minX and Extra.zoneAt(continent, minX + entrance[3] * (maxX - minX),
            minY + entrance[4] * (maxY - minY))
        local ring, seen, rings = { start }, { [start or 0] = true }, {}
        for hop = 0, 4 do
            local names, nextRing = {}, {}
            for _, zone in ipairs(ring) do
                names[#names + 1] = (C_Map.GetMapInfo(zone) or {}).name or tostring(zone)
                for other in pairs(Extra.neighbors[zone] or {}) do
                    if not seen[other] then
                        seen[other] = true
                        nextRing[#nextRing + 1] = other
                    end
                end
            end
            rings[#rings + 1] = hop .. ": " .. table.concat(names, ", ")
            ring = nextRing
        end
        log("INFO", "zonegraph: rings around %s: %s", entrance[1], table.concat(rings, " | "))
    end
end

-- /fgp invitewatch [minutes]: how WoW shows what becomes of a party invite
-- (accepted, declined, ignored until it expires, refused as full): every
-- invite sent (ours and the addon's), system and UI messages, the party's size
-- and names, and the invite events, with seconds since each invite went out.
-- First the global strings about invites, so the messages can be matched.
function Extra.inviteWatch(rest)
    local minutes = tonumber(rest and rest:match("%d+")) or 5
    local globals = {}
    for key, value in pairs(_G) do
        if type(key) == "string" and type(value) == "string"
            and (key:find("INVITE") or key:find("DECLINE") or key:find("GROUP_FULL") or key:find("PARTY_FULL")) then
            globals[#globals + 1] = key .. " = " .. value
        end
    end
    table.sort(globals)
    for _, line in ipairs(globals) do
        log("INFO", "invitewatch string: %s", line)
    end
    Extra.inviteWatchUntil = GetTime() + minutes * 60
    Extra.invitesSent = Extra.invitesSent or {}
    local function since()
        local parts = {}
        for name, at in pairs(Extra.invitesSent) do
            parts[#parts + 1] = string.format("%s +%.1fs", name, GetTime() - at)
        end
        table.sort(parts)
        return #parts > 0 and table.concat(parts, ", ") or "no invites yet"
    end
    local function roster()
        local names = {}
        for i = 1, 4 do
            local name = UnitName("party" .. i)
            if name then
                names[#names + 1] = name
            end
        end
        return string.format("%s in the group (%s)", show(GetNumGroupMembers()), table.concat(names, ", "))
    end
    if not Extra.inviteFrame then
        Extra.inviteFrame = CreateFrame("Frame")
        for _, event in ipairs({ "CHAT_MSG_SYSTEM", "UI_ERROR_MESSAGE", "UI_INFO_MESSAGE", "GROUP_ROSTER_UPDATE",
            "PARTY_INVITE_REQUEST", "PARTY_INVITE_CANCEL", "GROUP_INVITE_CONFIRMATION", "PARTY_LEADER_CHANGED",
            "GROUP_JOINED", "GROUP_LEFT" }) do
            pcall(Extra.inviteFrame.RegisterEvent, Extra.inviteFrame, event)
        end
        Extra.inviteFrame:SetScript("OnEvent", function(_, event, ...)
            if GetTime() > (Extra.inviteWatchUntil or 0) then
                return
            end
            log("EVENT", "invitewatch %s: %s | %s | invites: %s", event, showAll(...), roster(), since())
        end)
        local function hook(owner, key, label)
            if type(owner) == "table" and type(owner[key]) == "function" and type(hooksecurefunc) == "function" then
                hooksecurefunc(owner, key, function(name)
                    if GetTime() > (Extra.inviteWatchUntil or 0) then
                        return
                    end
                    Extra.invitesSent[tostring(name)] = GetTime()
                    log("EVENT", "invitewatch %s(%s) | %s", label, show(name), roster())
                end)
            end
        end
        hook(C_PartyInfo, "InviteUnit", "C_PartyInfo.InviteUnit")
        hook(_G, "InviteUnit", "InviteUnit")
    end
    log("INFO", "invitewatch: watching for %d minutes. %s. Invite players and have one accept, one decline, one "
        .. "ignore it; invite into a full party too. Then /reload so the log is written.", minutes, roster())
end

-- /fgp chanlock: how a custom channel can be locked (password, ban) and who
-- owns it, with two players on the same test channel. Every channel notice,
-- password request and system line is logged while the test runs.
Extra.LOCK_CHANNEL = "FGProbeLock"
Extra.LOCK_WATCH = 300

function Extra.lockWatch()
    Extra.lockWatchUntil = GetTime() + Extra.LOCK_WATCH
    if Extra.lockFrame then
        return
    end
    Extra.lockFrame = CreateFrame("Frame")
    for _, event in ipairs({ "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER", "CHANNEL_PASSWORD_REQUEST",
        "CHANNEL_INVITE_REQUEST", "CHANNEL_FLAGS_UPDATED", "CHANNEL_UI_UPDATE", "CHAT_MSG_SYSTEM",
        "UI_ERROR_MESSAGE", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do
        if not pcall(Extra.lockFrame.RegisterEvent, Extra.lockFrame, event) then
            log("WARN", "chanlock: event %s does not exist", event)
        end
    end
    Extra.lockFrame:SetScript("OnEvent", function(_, event, ...)
        if GetTime() <= (Extra.lockWatchUntil or 0) then
            log("EVENT", "chanlock %s: %s", event, showAll(...))
        end
    end)
end

-- /fgp ubrs: what the client says about a 10-player dungeon. Where the
-- player is (instance type, size, raid or party), then a Group Finder search
-- for Upper Blackrock Spire whose results log each listing's members and
-- its places left per role.
Extra.UBRS = 837

-- Raids (season from 2026-12-09: Barrow Deeps 10, Hyjal Summit 20, Onyxia's
-- Lair 40): every Group Finder category with its activities that are raids
-- (more than 5 players, a raid name, or in a category named raid), then one
-- search of those to see who lists already.
Extra.RAID_WORDS = { "raid", "barrow", "hyjal", "onyxia" }

function Extra.isRaidText(text)
    if type(text) ~= "string" or isSecret(text) then
        return false
    end
    local lower = text:lower()
    for _, word in ipairs(Extra.RAID_WORDS) do
        if lower:find(word, 1, true) then
            return true
        end
    end
    return false
end

function Extra.raids()
    local ok, categories = lfgCall("GetAvailableCategories")
    if not ok or type(categories) ~= "table" then
        log("FAIL", "raids: GetAvailableCategories -> %s", show(categories))
        return
    end
    Extra.raidActivities = {}
    local searchCategory
    for _, category in ipairs(categories) do
        local _, info = lfgCall("GetLfgCategoryInfo", category)
        local name = type(info) == "table" and info.name or info
        local raidCategory = Extra.isRaidText(name)
        log("INFO", "raids: category %s %s %s", show(category), dumpValue(name), dumpTable(info))
        local _, activities = lfgCall("GetAvailableActivities", category)
        local count = 0
        for _, id in ipairs(type(activities) == "table" and activities or {}) do
            local _, activity = lfgCall("GetActivityInfoTable", id)
            if type(activity) == "table" then
                local big = tonumber(activity.maxNumPlayers) and activity.maxNumPlayers > 5
                if raidCategory or big or Extra.isRaidText(activity.fullName)
                    or Extra.isRaidText(activity.shortName) then
                    count = count + 1
                    Extra.raidActivities[id] = activity.fullName or activity.shortName or "?"
                    searchCategory = searchCategory or category
                    log("RECV", "raids: activity %s in category %s: %s", show(id), show(category), dumpTable(activity))
                    if activity.groupFinderActivityGroupID then
                        local _, group = lfgCall("GetActivityGroupInfo", activity.groupFinderActivityGroupID)
                        log("RECV", "raids:   activity group %s -> %s", show(activity.groupFinderActivityGroupID),
                            show(group))
                    end
                end
            end
        end
        log("INFO", "raids: category %s: %d activities, %d look like raids",
            show(category), type(activities) == "table" and #activities or 0, count)
    end
    local levelUp = resolve("C_LFGInfo.GetLevelUpInstances")
    if type(levelUp) == "function" then
        local level = UnitLevel("player")
        log("INFO", "raids: GetLevelUpInstances(%s, true) -> %s", show(level),
            dumpTable(select(2, pcall(levelUp, level, true))))
    end
    local ids = {}
    for id in pairs(Extra.raidActivities) do
        ids[#ids + 1] = id
    end
    if #ids == 0 then
        log("FAIL", "raids: no raid activities found in any category")
        return
    end
    Extra.raidsAt = GetTime()
    if not Extra.raidsFrame then
        Extra.raidsFrame = CreateFrame("Frame")
        Extra.raidsFrame:RegisterEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
        Extra.raidsFrame:SetScript("OnEvent", Extra.checkRaids)
    end
    local searched, err = lfgCall("Search", searchCategory, 0, 0, nil, false, nil, ids)
    log(searched and "INFO" or "FAIL", "raids: Search(category %s, %d activities) -> %s; results follow",
        show(searchCategory), #ids, searched and "called" or show(err))
end

-- LookingForGroup chat (2026-12-09): how WoW names WoW's own LFG channel on
-- Forever (also translated), and its posts, to build a reader of LFM / LFG
-- lines on. Each post goes to db.lfgchat, not to the chat frame; the first
-- post of every other channel logs its arguments once, so a translated name
-- shows up too. join / leave: whether an addon can be in the channel without
-- it showing in any chat tab (leave first if you joined it by hand).
Extra.LFG_CHAT_MINUTES = 30
Extra.LFG_CHAT_MAX = 4000
Extra.LFG_CHAT_SUMMARY = 300
Extra.LFG_CHAT_NAME = "LookingForGroup"
Extra.LFG_NAMES = { "lookingforgroup", "suchenachgruppe", "buscargrupo", "поискспутников", "recherchegroupe" }
-- WoW's id of the LookingForGroup channel in its channel data (ChatChannels).
Extra.LFG_ZONE_ID = 26

function Extra.isLfgChannel(baseName, channelString, zoneId)
    if zoneId == Extra.LFG_ZONE_ID then
        return true
    end
    for _, text in ipairs({ baseName, channelString }) do
        if type(text) == "string" and not isSecret(text) then
            local lower = text:lower():gsub("^%d+%.%s*", "")
            for _, name in ipairs(Extra.LFG_NAMES) do
                if lower:find(name:lower(), 1, true) == 1 then
                    return true
                end
            end
        end
    end
    return false
end

function Extra.lfgChatSurvey()
    log("INFO", "lfgchat: GetChannelList -> %s", showAll(pcall(resolve("GetChannelList"))))
    log("INFO", "lfgchat: GetChannelName(%s) -> %s", Extra.LFG_CHAT_NAME,
        showAll(pcall(GetChannelName, Extra.LFG_CHAT_NAME)))
    local enumerate = resolve("EnumerateServerChannels")
    if type(enumerate) == "function" then
        log("INFO", "lfgchat: EnumerateServerChannels -> %s", showAll(pcall(enumerate)))
    end
    local ok, n = pcall(GetNumDisplayChannels)
    for i = 1, ok and tonumber(n) or 0 do
        log("INFO", "lfgchat: display channel %d: %s", i, showAll(pcall(GetChannelDisplayInfo, i)))
    end
    if GetChatWindowChannels then
        for i = 1, NUM_CHAT_WINDOWS or 10 do
            local shown = { GetChatWindowChannels(i) }
            if #shown > 0 then
                log("INFO", "lfgchat: chat window %d shows %s", i, showAll(unpack(shown)))
            end
        end
    end
end

function Extra.lfgChatStore(line)
    local lines = db.lfgchat
    lines[#lines + 1] = line
    while #lines > Extra.LFG_CHAT_MAX do
        table.remove(lines, 1)
    end
end

function Extra.onLfgChat(_, _, text, sender, language, channelString, _, flags, zoneId, index, baseName, languageId,
                         lineId, guid)
    local watch = Extra.lfgChat
    if not watch then
        return
    end
    local lfg = Extra.isLfgChannel(baseName, channelString, zoneId)
    local key = show(baseName) .. "/" .. show(zoneId)
    if not lfg and not watch.others[key] then
        watch.others[key] = true
        log("RECV", "lfgchat: other channel %s: zone id %s, index %s, base %s", show(channelString), show(zoneId),
            show(index), show(baseName))
        return
    end
    if not lfg then
        return
    end
    local class = "?"
    local byGuid = resolve("GetPlayerInfoByGUID")
    if type(guid) == "string" and not isSecret(guid) and type(byGuid) == "function" then
        local found, _, english = pcall(byGuid, guid)
        class = found and show(english) or "error"
    end
    if not watch.first then
        watch.first = true
        log("RECV", "lfgchat: first LFG post, all arguments: text %s | sender %s | language %s | channel %s | "
            .. "flags %s | zone id %s | index %s | base %s | language id %s | line %s | guid %s | class %s",
            show(text), show(sender), show(language), show(channelString), show(flags), show(zoneId), show(index),
            show(baseName), show(languageId), show(lineId), show(guid), class)
    end
    watch.posts = watch.posts + 1
    if type(sender) == "string" and not isSecret(sender) and not watch.senders[sender] then
        watch.senders[sender] = true
        watch.senderCount = watch.senderCount + 1
    end
    Extra.lfgChatStore(string.format("%s | %s | %s | %s | %s", date("%H:%M:%S"), show(sender), class,
        show(language), isSecret(text) and "<secret>" or tostring(text)))
end

function Extra.lfgChatSummary(generation)
    local watch = Extra.lfgChat
    if not watch or watch.generation ~= generation then
        return
    end
    log("INFO", "lfgchat: %d LFG posts from %d players so far", watch.posts, watch.senderCount)
    C_Timer.After(Extra.LFG_CHAT_SUMMARY, function()
        Extra.lfgChatSummary(generation)
    end)
end

function Extra.lfgChatStop()
    local watch = Extra.lfgChat
    if not watch then
        return
    end
    Extra.lfgChat = nil
    Extra.lfgChatFrame:UnregisterEvent("CHAT_MSG_CHANNEL")
    Extra.lfgChatStore(string.format("--- stop %s: %d posts from %d players", date("%Y-%m-%d %H:%M:%S"),
        watch.posts, watch.senderCount))
    log("INFO", "lfgchat: stopped, %d LFG posts from %d players; /reload or log out to save them "
        .. "(ForeverGroupsProbeDB.lfgchat)", watch.posts, watch.senderCount)
end

function Extra.lfgChatHide()
    local name = Extra.LFG_CHAT_NAME
    for i = 1, NUM_CHAT_WINDOWS or 10 do
        local frame = _G["ChatFrame" .. i]
        if frame then
            for _, attempt in ipairs({
                { ChatFrame_RemoveChannel, function(f) f(frame, name) end },
                { resolve("ChatFrameUtil.RemoveChannel"), function(f) f(frame, name) end },
                { RemoveChatWindowChannel, function(f) f(i, name) end },
            }) do
                if type(attempt[1]) == "function" and pcall(attempt[2], attempt[1]) then
                    break
                end
            end
        end
    end
end

function Extra.lfgChatJoin()
    local id = GetChannelName(Extra.LFG_CHAT_NAME)
    if type(id) == "number" and id > 0 then
        log("WARN", "lfgchat join: already in %s (channel %d); /fgp lfgchat leave first", Extra.LFG_CHAT_NAME, id)
        return
    end
    log("INFO", "lfgchat join: JoinChannelByName -> %s", showAll(pcall(JoinChannelByName, Extra.LFG_CHAT_NAME)))
    C_Timer.After(2, function()
        Extra.lfgChatHide()
        C_Timer.After(1, function()
            local joined = GetChannelName(Extra.LFG_CHAT_NAME)
            log(type(joined) == "number" and joined > 0 and "PASS" or "FAIL", "lfgchat join: GetChannelName -> %s",
                showAll(GetChannelName(Extra.LFG_CHAT_NAME)))
            Extra.lfgChatSurvey()
            log("INFO", "lfgchat join: a world channel lists among General and Trade in the Social window's "
                .. "Chat Channels with many members; a player channel of the same name has an owner and few")
        end)
    end)
end

function Extra.lfgChatCmd(rest)
    local word = (rest or ""):lower():match("^%s*(%S*)")
    if word == "off" then
        Extra.lfgChatStop()
        return
    elseif word == "join" then
        Extra.lfgChatJoin()
        return
    elseif word == "leave" then
        log("INFO", "lfgchat leave: LeaveChannelByName -> %s", showAll(pcall(LeaveChannelByName, Extra.LFG_CHAT_NAME)))
        return
    end
    Extra.lfgChatStop()
    local minutes = tonumber(word) or Extra.LFG_CHAT_MINUTES
    db.lfgchat = db.lfgchat or {}
    Extra.lfgChatSurvey()
    local id = GetChannelName(Extra.LFG_CHAT_NAME)
    if not (type(id) == "number" and id > 0) then
        log("WARN", "lfgchat: not in %s by that name; posts of a translated LFG channel are still kept",
            Extra.LFG_CHAT_NAME)
    end
    Extra.lfgChatGeneration = (Extra.lfgChatGeneration or 0) + 1
    local generation = Extra.lfgChatGeneration
    Extra.lfgChat = { generation = generation, posts = 0, senders = {}, senderCount = 0, others = {} }
    Extra.lfgChatStore(string.format("--- start %s, %d minutes", date("%Y-%m-%d %H:%M:%S"), minutes))
    if not Extra.lfgChatFrame then
        Extra.lfgChatFrame = CreateFrame("Frame")
        Extra.lfgChatFrame:SetScript("OnEvent", Extra.onLfgChat)
    end
    Extra.lfgChatFrame:RegisterEvent("CHAT_MSG_CHANNEL")
    log("INFO", "lfgchat: keeping every LFG post for %d minutes (/fgp lfgchat off stops)", minutes)
    C_Timer.After(minutes * 60, function()
        if Extra.lfgChat and Extra.lfgChat.generation == generation then
            Extra.lfgChatStop()
        end
    end)
    C_Timer.After(Extra.LFG_CHAT_SUMMARY, function()
        Extra.lfgChatSummary(generation)
    end)
end

-- What a raid leader's addon can do in this client: which functions exist,
-- the raid as WoW tells it, the lockouts; with "try" (raid leader, a second
-- member in the raid) each action from a timer as an addon would, then
-- undone, each followed by what WoW shows after 1.5 s.
Extra.RAID_FUNCTIONS = { "ConvertToRaid", "ConvertToParty", "C_PartyInfo.ConvertToRaid", "GetRaidRosterInfo",
    "SetRaidSubgroup", "SwapRaidSubgroup", "GetLootMethod", "SetLootMethod", "C_PartyInfo.GetLootMethod",
    "C_PartyInfo.SetLootMethod", "GetLootThreshold", "SetLootThreshold", "DoReadyCheck", "GetReadyCheckStatus",
    "InitiateRolePoll", "PromoteToAssistant", "DemoteAssistant", "SetEveryoneIsAssistant", "IsEveryoneAssistant",
    "UnitIsGroupAssistant", "SetRaidTarget", "GetRaidTargetIndex", "PlaceRaidMarker", "RequestRaidInfo",
    "GetNumSavedInstances", "GetSavedInstanceInfo", "C_RestrictedActions.IsAddOnRestrictionActive" }

function Extra.raidApiRead()
    local present, missing = {}, {}
    for _, name in ipairs(Extra.RAID_FUNCTIONS) do
        local into = type(resolve(name)) == "function" and present or missing
        into[#into + 1] = name
    end
    log("INFO", "raidapi: present: %s", table.concat(present, ", "))
    log(#missing > 0 and "WARN" or "PASS", "raidapi: missing: %s", #missing > 0 and table.concat(missing, ", ")
        or "none")
    log("INFO", "raidapi: MAX_RAID_MEMBERS %s, MAX_PARTY_MEMBERS %s, NUM_RAID_GROUPS %s, IsInRaid %s, members %s, "
        .. "leader %s, %s", show(_G.MAX_RAID_MEMBERS), show(_G.MAX_PARTY_MEMBERS), show(_G.NUM_RAID_GROUPS),
        show(IsInRaid()), show(GetNumGroupMembers()), show(UnitIsGroupLeader("player")), Extra.restrictionState())
    local lootMethod = resolve("C_PartyInfo.GetLootMethod") or resolve("GetLootMethod")
    if type(lootMethod) == "function" then
        log("INFO", "raidapi: loot method -> %s; threshold -> %s", showAll(pcall(lootMethod)),
            type(resolve("GetLootThreshold")) == "function" and showAll(pcall(resolve("GetLootThreshold"))) or "n/a")
    end
    local roster = resolve("GetRaidRosterInfo")
    if IsInRaid() and type(roster) == "function" then
        for i = 1, GetNumGroupMembers() do
            log("RECV", "raidapi: roster %d -> %s", i, showAll(pcall(roster, i)))
        end
    end
    local request = resolve("RequestRaidInfo")
    if type(request) == "function" then
        if not Extra.raidApiFrame then
            Extra.raidApiFrame = CreateFrame("Frame")
            Extra.raidApiFrame:SetScript("OnEvent", function(_, event, ...)
                if event == "UPDATE_INSTANCE_INFO" then
                    Extra.raidApiLocks()
                else
                    log("RECV", "raidapi: %s %s", event, showAll(...))
                end
            end)
            for _, event in ipairs({ "UPDATE_INSTANCE_INFO", "READY_CHECK", "READY_CHECK_CONFIRM",
                "READY_CHECK_FINISHED", "PARTY_LOOT_METHOD_CHANGED", "RAID_TARGET_UPDATE", "PARTY_LEADER_CHANGED" }) do
                pcall(Extra.raidApiFrame.RegisterEvent, Extra.raidApiFrame, event)
            end
        end
        pcall(request)
    end
end

function Extra.raidApiLocks()
    local count, info = resolve("GetNumSavedInstances"), resolve("GetSavedInstanceInfo")
    if type(count) ~= "function" or type(info) ~= "function" then
        return
    end
    local ok, n = pcall(count)
    log("RECV", "raidapi: %s saved instances", show(ok and n or "error"))
    for i = 1, ok and tonumber(n) or 0 do
        log("RECV", "raidapi: saved %d -> %s", i, showAll(pcall(info, i)))
    end
end

-- One action from a timer, then what WoW shows 1.5 s later; undo runs
-- after that.
function Extra.raidApiStep(label, action, check, undo)
    local ok, err = pcall(action)
    log(ok and "INFO" or "FAIL", "raidapi try %s: %s", label, ok and "called without error" or show(err))
    C_Timer.After(1.5, function()
        log("RECV", "raidapi try %s: after 1.5 s %s", label, check())
        if undo then
            pcall(undo)
        end
    end)
end

function Extra.raidApiTry()
    if not IsInRaid() or not UnitIsGroupLeader("player") or GetNumGroupMembers() < 2 then
        log("FAIL", "raidapi try: lead a raid with at least one other member first (party frame: Convert to Raid)")
        return
    end
    local roster = resolve("GetRaidRosterInfo")
    if type(roster) ~= "function" then
        log("FAIL", "raidapi try: GetRaidRosterInfo is missing")
        return
    end
    local other, otherName, otherGroup
    for i = 1, GetNumGroupMembers() do
        local name, _, group = roster(i)
        if name and not UnitIsUnit("raid" .. i, "player") then
            other, otherName, otherGroup = i, name, group
            break
        end
    end
    local function groupOf(index)
        return show(select(3, roster(index)))
    end
    local steps = {
        function()
            local to = otherGroup == 2 and 3 or 2
            Extra.raidApiStep("SetRaidSubgroup(" .. other .. ", " .. to .. ")", function()
                resolve("SetRaidSubgroup")(other, to)
            end, function()
                return otherName .. " in group " .. groupOf(other) .. " (was " .. show(otherGroup) .. ")"
            end, function()
                resolve("SetRaidSubgroup")(other, otherGroup)
            end)
        end,
        function()
            local get = resolve("C_PartyInfo.GetLootMethod") or resolve("GetLootMethod")
            local set = resolve("C_PartyInfo.SetLootMethod") or resolve("SetLootMethod")
            local before = get and select(2, pcall(get))
            Extra.raidApiStep("SetLootMethod(group)", function()
                set(type(before) == "number" and 3 or "group")
            end, function()
                return "loot method " .. showAll(pcall(get)) .. " (was " .. show(before) .. ")"
            end, function()
                set(before)
            end)
        end,
        function()
            Extra.raidApiStep("SetRaidTarget(player, 1)", function()
                resolve("SetRaidTarget")("player", 1)
            end, function()
                return "your marker " .. showAll(pcall(resolve("GetRaidTargetIndex"), "player"))
            end, function()
                resolve("SetRaidTarget")("player", 0)
            end)
        end,
        function()
            Extra.raidApiStep("PromoteToAssistant(" .. otherName .. ")", function()
                resolve("PromoteToAssistant")("raid" .. other)
            end, function()
                return otherName .. " assistant " .. showAll(pcall(resolve("UnitIsGroupAssistant"), "raid" .. other))
            end, function()
                resolve("DemoteAssistant")("raid" .. other)
            end)
        end,
        function()
            Extra.raidApiStep("DoReadyCheck()", function()
                resolve("DoReadyCheck")()
            end, function()
                return "ready check status " .. showAll(pcall(resolve("GetReadyCheckStatus"), "player"))
            end)
        end,
    }
    log("INFO", "raidapi try: %d steps, 4 s apart, from timers; %s", #steps, Extra.restrictionState())
    for i, step in ipairs(steps) do
        C_Timer.After(i * 4, step)
    end
    C_Timer.After(#steps * 4 + 3, function()
        log("INFO", "raidapi try: done; check the raid frames that everything is back")
    end)
end

function Extra.raidApi(rest)
    if (rest or ""):lower() == "try" then
        Extra.raidApiTry()
    else
        Extra.raidApiRead()
    end
end

function Extra.checkRaids()
    if not Extra.raidsAt or GetTime() - Extra.raidsAt > 15 then
        return
    end
    Extra.raidsAt = nil
    local ok, _, results = pcall(C_LFGList.GetSearchResults)
    local per, shown = {}, 0
    for _, id in ipairs(ok and type(results) == "table" and results or {}) do
        local _, info = lfgCall("GetSearchResultInfo", id)
        local members = type(info) == "table" and tonumber(info.numMembers) or 0
        for _, activity in ipairs(type(info) == "table" and info.activityIDs or {}) do
            if Extra.raidActivities[activity] then
                per[activity] = per[activity] or { solo = 0, groups = 0 }
                local key = members <= 1 and "solo" or "groups"
                per[activity][key] = per[activity][key] + 1
            end
        end
        if shown < 6 then
            shown = shown + 1
            local _, counts = lfgCall("GetSearchResultMemberCounts", id)
            log("RECV", "raids: listing %s leader %s, %s members, activities %s, counts %s", show(id),
                show(info and info.leaderName), show(members), dumpTable(info and info.activityIDs),
                dumpTable(counts))
            local _, player = lfgCall("GetSearchResultPlayerInfo", id, 1)
            log("RECV", "raids:   first member %s", dumpTable(player))
        end
    end
    for activity, count in pairs(per) do
        log("RECV", "raids: %s %s: %d solo, %d groups listed", show(activity),
            dumpValue(Extra.raidActivities[activity]), count.solo, count.groups)
    end
    log("RECV", "raids: %d results in all", ok and type(results) == "table" and #results or 0)
end

function Extra.ubrs()
    log("INFO", "ubrs: GetInstanceInfo -> %s", showAll(GetInstanceInfo()))
    log("INFO", "ubrs: IsInRaid %s, IsInGroup %s, GetNumGroupMembers %s, UnitIsGroupLeader %s, zone %s, map %s",
        show(IsInRaid()), show(IsInGroup()), show(GetNumGroupMembers()), show(UnitIsGroupLeader("player")),
        show(_G.GetRealZoneText()), show(C_Map.GetBestMapForUnit("player")))
    local _, info = lfgCall("GetActivityInfoTable", Extra.UBRS)
    log("INFO", "ubrs: activity %s -> %s", show(Extra.UBRS), dumpTable(info))
    Extra.ubrsAt = GetTime()
    if not Extra.ubrsFrame then
        Extra.ubrsFrame = CreateFrame("Frame")
        Extra.ubrsFrame:RegisterEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
        Extra.ubrsFrame:SetScript("OnEvent", Extra.checkUbrs)
    end
    local ok, err = lfgCall("Search", 2, 0, 0, nil, false, nil, { Extra.UBRS })
    log(ok and "INFO" or "FAIL", "ubrs: Search for activity %s -> %s; results follow", show(Extra.UBRS),
        ok and "called" or show(err))
end

function Extra.checkUbrs()
    if not Extra.ubrsAt or GetTime() - Extra.ubrsAt > 15 then
        return
    end
    Extra.ubrsAt = nil
    local ok, _, results = pcall(C_LFGList.GetSearchResults)
    local solo, groups, shownSolo = 0, 0, 0
    for _, id in ipairs(ok and type(results) == "table" and results or {}) do
        local _, info = lfgCall("GetSearchResultInfo", id)
        local forUbrs = false
        for _, activity in ipairs(type(info) == "table" and info.activityIDs or {}) do
            forUbrs = forUbrs or activity == Extra.UBRS
        end
        local members = forUbrs and tonumber(info.numMembers) or 0
        if forUbrs and members <= 1 then
            solo = solo + 1
        elseif forUbrs then
            groups = groups + 1
        end
        if forUbrs and (members > 1 or shownSolo < 2) then
            shownSolo = shownSolo + (members <= 1 and 1 or 0)
            local _, counts = lfgCall("GetSearchResultMemberCounts", id)
            log("RECV", "ubrs: listing %s leader %s, %s members, counts %s", show(id), show(info.leaderName),
                show(members), dumpTable(counts))
            for member = 1, math.min(members, 10) do
                local _, player = lfgCall("GetSearchResultPlayerInfo", id, member)
                log("RECV", "ubrs:   member %d %s", member, dumpTable(player))
            end
        end
    end
    log("RECV", "ubrs: %d Upper Blackrock Spire listings: %d solo, %d groups (all groups and 2 solo shown); %d results",
        solo + groups, solo, groups, ok and type(results) == "table" and #results or 0)
end

function Extra.lockDisplayIndex()
    for i = 1, (GetNumDisplayChannels and GetNumDisplayChannels() or 0) do
        local name = GetChannelDisplayInfo(i)
        if type(name) == "string" and not isSecret(name) and name:lower() == Extra.lockName:lower() then
            return i
        end
    end
end

-- Id, members with their owner and moderator flags, and WoW's own owner line.
function Extra.lockStatus()
    local id = GetChannelName(Extra.lockName)
    log("INFO", "chanlock status: GetChannelName('%s') -> %s", Extra.lockName, showAll(GetChannelName(Extra.lockName)))
    if type(id) ~= "number" or id == 0 then
        log("INFO", "chanlock status: not in the channel")
        return
    end
    local index = Extra.lockDisplayIndex()
    if not index then
        log("WARN", "chanlock status: in the channel, but it is not in the display list")
        return
    end
    pcall(SetSelectedDisplayChannel, index)
    pcall(DisplayChannelOwner, Extra.lockName)
    C_Timer.After(2, function()
        local roster = C_ChatInfo and C_ChatInfo.GetChannelRosterInfo or GetChannelRosterInfo
        local count = GetNumChannelMembers and GetNumChannelMembers(index) or 0
        log("INFO", "chanlock status: display %d, %s members, display info: %s", index, show(count),
            showAll(GetChannelDisplayInfo(index)))
        for i = 1, math.min(count or 0, 40) do
            log("INFO", "chanlock member %d: %s", i, roster and showAll(roster(index, i)) or "no roster function")
        end
    end)
end

function Extra.lockCall(label, fn, ...)
    if type(fn) ~= "function" then
        log("FAIL", "chanlock: %s does not exist", label)
        return
    end
    local results = { pcall(fn, ...) }
    if results[1] then
        log("INFO", "chanlock: %s(%s) returned %s", label, showAll(...), showAll(unpack(results, 2)))
    else
        log("FAIL", "chanlock: %s(%s) raised %s", label, showAll(...), show(results[2]))
    end
end

function Extra.lockApi()
    local names = { "JoinTemporaryChannel", "JoinChannelByName", "JoinPermanentChannel", "LeaveChannelByName",
        "SetChannelPassword", "SetChannelOwner", "DisplayChannelOwner", "ChannelBan", "ChannelUnban", "ChannelKick",
        "ChannelModerator", "ChannelUnmoderator", "ChannelSetAllSilent", "ChannelToggleAnnouncements",
        "GetChannelRosterInfo", "C_ChatInfo.GetChannelRosterInfo", "C_ChatInfo.GetChannelInfoFromIdentifier",
        "C_ChatInfo.GetChannelRuleset", "C_ChatInfo.GetChannelShortcut", "C_ChatInfo.IsChannelRegional" }
    for _, path in ipairs(names) do
        log(type(resolve(path)) == "function" and "PASS" or "FAIL", "chanlock api: %s", path)
    end
    local strings = {}
    for key, value in pairs(_G) do
        if type(key) == "string" and type(value) == "string" and key:find("^CHAT_") and key:find("NOTICE") then
            strings[#strings + 1] = key .. " = " .. value
        end
    end
    table.sort(strings)
    for _, line in ipairs(strings) do
        log("INFO", "chanlock string: %s", show(line))
    end
end

Extra.LOCK_STEPS = {
    api = { "which channel functions and notice texts exist", function() Extra.lockApi() end },
    create = { "[password] make the test channel (with a password), you become its owner", function(rest)
        Extra.lockCall("JoinTemporaryChannel", JoinTemporaryChannel, Extra.lockName, rest ~= "" and rest or nil)
        C_Timer.After(3, Extra.lockStatus)
    end },
    join = { "[password] join it (no, wrong or right password)", function(rest)
        Extra.lockCall("JoinTemporaryChannel", JoinTemporaryChannel, Extra.lockName, rest ~= "" and rest or nil)
        C_Timer.After(3, Extra.lockStatus)
    end },
    joinlater = { "[password] the same from a timer, as the addon would", function(rest)
        C_Timer.After(2, function()
            Extra.lockCall("JoinTemporaryChannel (timer)", JoinTemporaryChannel, Extra.lockName,
                rest ~= "" and rest or nil)
            C_Timer.After(3, Extra.lockStatus)
        end)
    end },
    status = { "id, members with owner and moderator flags, owner line", function() Extra.lockStatus() end },
    setpw = { "[password] as owner: set the password (empty: take it off)", function(rest)
        Extra.lockCall("SetChannelPassword", SetChannelPassword, Extra.lockName, rest)
    end },
    setpwlater = { "[password] the same from a timer, as the addon would", function(rest)
        C_Timer.After(2, function()
            Extra.lockCall("SetChannelPassword (timer)", SetChannelPassword, Extra.lockName, rest)
        end)
    end },
    owner = { "<Name> as owner: hand the channel to Name", function(rest)
        Extra.lockCall("SetChannelOwner", SetChannelOwner, Extra.lockName, rest)
    end },
    ban = { "<Name> as owner: ban Name", function(rest)
        Extra.lockCall("ChannelBan", ChannelBan, Extra.lockName, rest)
    end },
    unban = { "<Name> as owner: unban Name", function(rest)
        Extra.lockCall("ChannelUnban", ChannelUnban, Extra.lockName, rest)
    end },
    unbanlater = { "<Name> the same from a timer, as the addon would", function(rest)
        C_Timer.After(2, function()
            Extra.lockCall("ChannelUnban (timer)", ChannelUnban, Extra.lockName, rest)
        end)
    end },
    unmodlater = { "<Name> as owner, from a timer: take moderator away from Name", function(rest)
        C_Timer.After(2, function()
            Extra.lockCall("ChannelUnmoderator (timer)", ChannelUnmoderator, Extra.lockName, rest)
        end)
    end },
    modlater = { "<Name> as owner, from a timer: make Name moderator", function(rest)
        C_Timer.After(2, function()
            Extra.lockCall("ChannelModerator (timer)", ChannelModerator, Extra.lockName, rest)
        end)
    end },
    leave = { "leave it", function()
        Extra.lockCall("LeaveChannelByName", LeaveChannelByName, Extra.lockName)
    end },
}

Extra.LOCK_ORDER = { "api", "create", "join", "joinlater", "status", "setpw", "setpwlater", "owner", "ban", "unban",
    "unbanlater", "modlater", "unmodlater", "leave" }

function Extra.chanLock(rest)
    local step, arg = (rest or ""):match("^(%S*)%s*(.-)%s*$")
    step = (step or ""):lower()
    local channel = arg and arg:match("^#(%S+)%s*")
    if channel then
        Extra.lockName = channel
        arg = arg:gsub("^#%S+%s*", "")
    end
    Extra.lockName = Extra.lockName or Extra.LOCK_CHANNEL
    local entry = Extra.LOCK_STEPS[step]
    if not entry then
        print("|cffa0c8ffForever Groups Probe|r /fgp chanlock <step> [#channel] [argument]  (channel: "
            .. Extra.lockName .. ")")
        for _, key in ipairs(Extra.LOCK_ORDER) do
            print(string.format("  %s - %s", key, Extra.LOCK_STEPS[key][1]))
        end
        return
    end
    Extra.lockWatch()
    log("INFO", "chanlock %s on '%s' (%s)", step, Extra.lockName, arg ~= "" and arg or "no argument")
    entry[2](arg or "")
end

-- /fgp club: whether a community can carry the addon's messages. Make a
-- community in WoW's own window (J) first; then list, add its stream as a
-- chat channel, send an addon message there (now and from a timer), and post
-- a plain community message from a timer. Everything that comes back is logged.
function Extra.clubWatch()
    Extra.clubWatchUntil = GetTime() + 300
    if Extra.clubFrame then
        return
    end
    Extra.clubFrame = CreateFrame("Frame")
    for _, event in ipairs({ "CHAT_MSG_ADDON", "CHAT_MSG_ADDON_LOGGED", "CHAT_MSG_COMMUNITIES_CHANNEL",
        "CLUB_MESSAGE_ADDED", "CLUB_ERROR", "CLUB_STREAM_SUBSCRIBED", "CHAT_MSG_CHANNEL_NOTICE",
        "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN", "UI_ERROR_MESSAGE" }) do
        if not pcall(Extra.clubFrame.RegisterEvent, Extra.clubFrame, event) then
            log("WARN", "club: event %s does not exist", event)
        end
    end
    Extra.clubFrame:SetScript("OnEvent", function(_, event, ...)
        if GetTime() > (Extra.clubWatchUntil or 0) then
            return
        end
        if (event == "CHAT_MSG_ADDON" or event == "CHAT_MSG_ADDON_LOGGED") and (...) ~= PREFIX then
            return
        end
        log("EVENT", "club %s: %s", event, showAll(...))
    end)
end

function Extra.clubIds(rest)
    local club, stream = (rest or ""):match("^(%S*)%s*(%S*)")
    club = club ~= "" and club or Extra.clubId
    stream = stream ~= "" and stream or Extra.streamId
    return club, stream
end

function Extra.clubChannelName(club, stream)
    local fn = resolve("Chat_GetCommunitiesChannelName") or resolve("ChatFrameUtil.GetCommunitiesChannelName")
    if type(fn) == "function" then
        local ok, name = pcall(fn, tonumber(club) or club, tonumber(stream) or stream)
        if ok and name then
            return name
        end
    end
    return "Community:" .. tostring(club) .. ":" .. tostring(stream)
end

function Extra.clubSendAddon(club, stream, label)
    local name = Extra.clubChannelName(club, stream)
    local index = GetChannelName(name)
    log("INFO", "club: channel '%s' -> GetChannelName %s", show(name), showAll(GetChannelName(name)))
    if type(index) ~= "number" or index == 0 then
        log("FAIL", "club: the stream is not a chat channel here; run /fgp club addchat first")
        return
    end
    local ok, code = pcall(C_ChatInfo.SendAddonMessage, PREFIX, "club test " .. label, "CHANNEL", tostring(index))
    log(ok and "INFO" or "FAIL", "club: SendAddonMessage CHANNEL %d (%s) -> %s", index, label,
        ok and select(1, resultName(code)) or show(code))
end

Extra.CLUB_STEPS = {
    list = { "your communities: id, name, type, members, and their streams", function()
        local ok, clubs = pcall(C_Club.GetSubscribedClubs)
        if not ok or type(clubs) ~= "table" then
            log("FAIL", "club: GetSubscribedClubs -> %s", show(clubs))
            return
        end
        log("INFO", "club: %d communities", #clubs)
        for _, info in ipairs(clubs) do
            log("INFO", "club %s: %s, type %s, members %s, crossFaction %s", show(info.clubId), show(info.name),
                show(info.clubType), show(info.memberCount), show(info.crossFaction))
            local okStreams, streams = pcall(C_Club.GetStreams, info.clubId)
            for _, s in ipairs(okStreams and streams or {}) do
                log("INFO", "  stream %s: %s, type %s, leadersOnly %s", show(s.streamId), show(s.name),
                    show(s.streamType), show(s.leadersAndModeratorsOnly))
            end
            if info.clubType ~= 2 and not Extra.clubId then
                Extra.clubId = info.clubId
                Extra.streamId = okStreams and streams and streams[1] and streams[1].streamId or nil
            end
        end
        for _, kind in ipairs({ 0, 1 }) do
            local okLimits, limits = pcall(C_Club.GetClubLimits, kind)
            log("INFO", "club: limits for type %d -> %s", kind,
                okLimits and type(limits) == "table" and dumpTable(limits) or show(limits))
        end
        log("INFO", "club: using community %s, stream %s (pass other ids as: <club> <stream>)",
            show(Extra.clubId), show(Extra.streamId))
    end },
    addchat = { "[club stream] put the community's stream in chat as a channel", function(rest)
        local club, stream = Extra.clubIds(rest)
        local add = resolve("ChatFrame_AddCommunitiesChannel") or resolve("ChatFrameUtil.AddCommunitiesChannel")
        local direct = resolve("C_Club.AddClubStreamChatChannel")
        if type(direct) == "function" then
            log("INFO", "club: C_Club.AddClubStreamChatChannel -> %s",
                showAll(pcall(direct, tonumber(club) or club, tonumber(stream) or stream)))
        end
        if type(add) == "function" and DEFAULT_CHAT_FRAME then
            log("INFO", "club: AddCommunitiesChannel -> %s",
                showAll(pcall(add, DEFAULT_CHAT_FRAME, tonumber(club) or club, tonumber(stream) or stream)))
        end
        C_Timer.After(2, function()
            local name = Extra.clubChannelName(club, stream)
            log("INFO", "club: '%s' -> GetChannelName %s", show(name), showAll(GetChannelName(name)))
        end)
    end },
    addon = { "[club stream] addon message to the stream's channel", function(rest)
        local club, stream = Extra.clubIds(rest)
        Extra.clubSendAddon(club, stream, "click")
    end },
    addonlater = { "[club stream] the same from a timer, as the addon would", function(rest)
        local club, stream = Extra.clubIds(rest)
        C_Timer.After(2, function()
            Extra.clubSendAddon(club, stream, "timer")
        end)
    end },
    msglater = { "[club stream] plain community message from a timer", function(rest)
        local club, stream = Extra.clubIds(rest)
        C_Timer.After(2, function()
            log("INFO", "club: C_Club.SendMessage (timer) -> %s", showAll(pcall(C_Club.SendMessage,
                tonumber(club) or club, tonumber(stream) or stream, "FG probe test from a timer")))
        end)
    end },
}

Extra.CLUB_ORDER = { "list", "addchat", "addon", "addonlater", "msglater" }

function Extra.club(rest)
    local step, arg = (rest or ""):match("^(%S*)%s*(.-)%s*$")
    step = (step or ""):lower()
    local entry = Extra.CLUB_STEPS[step]
    if type(C_Club) ~= "table" then
        log("FAIL", "club: C_Club does not exist")
        return
    end
    if not entry then
        print("|cffa0c8ffForever Groups Probe|r /fgp club <step> [club stream]  (make a community with J first)")
        for _, key in ipairs(Extra.CLUB_ORDER) do
            print(string.format("  %s - %s", key, Extra.CLUB_STEPS[key][1]))
        end
        return
    end
    Extra.clubWatch()
    log("INFO", "club %s (%s)", step, arg ~= "" and arg or "no argument")
    entry[2](arg or "")
end

-- /fgp chanwatch: follows one channel the player is in (default
-- ForeverGroupsNet) for some hours, also over /reload and relog: every owner,
-- password, ban and moderator notice, and every 5 minutes its owner and size.
Extra.WATCH_POLL = 300

function Extra.watchOwner()
    local watch = db and db.chanWatch
    if not watch or time() > watch.untilAt then
        return
    end
    local index
    for i = 1, (GetNumDisplayChannels and GetNumDisplayChannels() or 0) do
        local name = GetChannelDisplayInfo(i)
        if type(name) == "string" and not isSecret(name) and name:lower() == watch.name:lower() then
            index = i
        end
    end
    if not index then
        log("INFO", "chanwatch: not in '%s' (GetChannelName %s)", watch.name, showAll(GetChannelName(watch.name)))
        return
    end
    pcall(SetSelectedDisplayChannel, index)
    C_Timer.After(2, function()
        local count = GetNumChannelMembers and GetNumChannelMembers(index) or 0
        local owners, moderators = {}, {}
        for i = 1, count or 0 do
            local ok, name, owner, moderator = pcall(C_ChatInfo.GetChannelRosterInfo, index, i)
            if ok and owner then
                owners[#owners + 1] = show(name)
            elseif ok and moderator then
                moderators[#moderators + 1] = show(name)
            end
        end
        local text = string.format("%s members, owner %s, moderators %s", show(count),
            #owners > 0 and table.concat(owners, ", ") or "none seen",
            #moderators > 0 and table.concat(moderators, ", ") or "none")
        if text ~= Extra.lastWatch then
            Extra.lastWatch = text
            log("INFO", "chanwatch '%s': %s", watch.name, text)
        end
    end)
end

function Extra.watchStart()
    local watch = db and db.chanWatch
    if not watch or time() > watch.untilAt then
        return
    end
    if not Extra.watchFrame then
        Extra.watchFrame = CreateFrame("Frame")
        Extra.watchFrame:RegisterEvent("CHAT_MSG_CHANNEL_NOTICE_USER")
        Extra.watchFrame:RegisterEvent("CHAT_MSG_CHANNEL_NOTICE")
        Extra.watchFrame:SetScript("OnEvent", function(_, event, text, ...)
            local current = db and db.chanWatch
            local baseName = select(8, ...)
            if not current or time() > current.untilAt or isSecret(baseName) or type(baseName) ~= "string"
                or baseName:lower() ~= current.name:lower() then
                return
            end
            log("EVENT", "chanwatch %s: %s, %s", event, show(text), showAll(...))
            C_Timer.After(1, Extra.watchOwner)
        end)
        C_Timer.NewTicker(Extra.WATCH_POLL, Extra.watchOwner)
    end
    C_Timer.After(10, Extra.watchOwner)
end

function Extra.chanWatch(rest)
    local word, arg = (rest or ""):match("^(%S*)%s*(.-)%s*$")
    if word == "off" then
        db.chanWatch = nil
        log("INFO", "chanwatch: off")
        return
    end
    local hours = tonumber(word) or 72
    local name = (tonumber(word) and arg ~= "" and arg) or (not tonumber(word) and word ~= "" and word)
        or "ForeverGroupsNet"
    db.chanWatch = { name = name, untilAt = time() + hours * 3600 }
    log("INFO", "chanwatch: following '%s' for %d hours, also after /reload and relog (/fgp chanwatch off stops)",
        name, hours)
    Extra.watchStart()
end

-- Gear icons this client has, shown side by side with a number so the player
-- can pick one: atlases (C_Texture.GetAtlasInfo) and files (GetFileIDFromPath).
-- "red": WoW's red title bar buttons, and a gold gear laid on each.
Extra.GEAR_ATLASES = {
    "QuestLog-icon-setting", "GM-icon-settings", "GM-icon-settings-hover", "GM-icon-settings-pressed",
    "OptionsIcon-Brown", "mechagon-projects", "Garr_Building-Workshop", "orderhalltalents-gear",
    "common-icon-settings", "Options_Gear", "uitools-icon-settings",
    "chatframe-button-icon-settings", "communities-icon-settings", "lfg-icon-settings", "Gear",
}
Extra.GEAR_FILES = {
    "Interface\\Buttons\\UI-OptionsButton", "Interface\\Worldmap\\Gear_64Grey", "Interface\\Worldmap\\Gear_64",
    "Interface\\Scenarios\\ScenarioIcon-Interact", "Interface\\GossipFrame\\BinderGossipIcon",
    "Interface\\HelpFrame\\HelpIcon-GameSettings", "Interface\\Icons\\Trade_Engineering",
    "Interface\\Icons\\INV_Misc_Gear_01",
}
Extra.RED_ATLASES = {
    "RedButton-Exit", "RedButton-Exit-Pressed", "RedButton-exit-disabled", "RedButton-Expand",
    "RedButton-Expand-Pressed", "RedButton-Condense", "RedButton-Condense-Pressed", "RedButton-MiniCondense",
    "RedButton-Highlight", "RedButton-Blank", "RedButton-Blank-Pressed", "RedButton-Normal", "RedButton-Background",
    "RedButton-Settings", "RedButton-Gear", "RedButton-Options", "128-RedButton-Exit", "128-RedButton-Blank",
    "128-RedButton-Refresh", "128-RedButton-Delete", "128-RedButton-Settings", "128-RedButton-Gear",
    "128-RedButton-Visibility", "128-RedButton-UP", "128-RedButton-Back", "common-button-square-red",
    "common-button-square-gray-up", "common-button-square-gray-down", "UI-Frame-Button-Red",
}
Extra.RED_GEARS = { "QuestLog-icon-setting", "GM-icon-settings", "OptionsIcon-Brown" }

function Extra.hasAtlas(atlas)
    local ok, info = pcall(function()
        return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
    end)
    return ok and info ~= nil
end

-- How WoW's own menu (DropdownButton:SetupMenu) can be scaled: which hooks
-- the root description and the button have, and which frame is the open menu.
function Extra.menu()
    local Menu = _G.Menu
    local function methods(object, pattern)
        local found, seen = {}, {}
        local function scan(t)
            if type(t) ~= "table" then
                return
            end
            for key, value in pairs(t) do
                if type(key) == "string" and type(value) == "function" and not seen[key]
                    and string.find(string.lower(key), pattern) then
                    seen[key] = true
                    found[#found + 1] = key
                end
            end
        end
        scan(object)
        local meta = getmetatable(object)
        if meta and type(meta.__index) == "table" then
            scan(meta.__index)
        end
        table.sort(found)
        return table.concat(found, ", ")
    end
    log("INFO", "menu: Menu=%s MenuUtil=%s Menu.GetManager=%s", show(Menu), show(MenuUtil),
        show(Menu and Menu.GetManager))
    local ok, button = pcall(CreateFrame, "DropdownButton", nil, UIParent, "WowStyle1DropdownTemplate")
    if not ok or not button then
        ok, button = pcall(CreateFrame, "DropdownButton", nil, UIParent)
    end
    if not ok or not button or not button.SetupMenu then
        log("FAIL", "menu: no DropdownButton with SetupMenu (%s)", show(button))
        return
    end
    button:SetSize(120, 24)
    button:SetPoint("CENTER", UIParent, "CENTER", 0, 200)
    button:SetScale(0.6)
    Extra.menuButton = button
    button:SetupMenu(function(_, root)
        log("RECV", "menu: root menu/callback methods: %s", methods(root, "menu"))
        log("RECV", "menu: root callback methods: %s", methods(root, "callback"))
        if root.AddMenuAcquiredCallback then
            root:AddMenuAcquiredCallback(function(menu)
                log("RECV", "menu: acquired callback fired, menu=%s parent=%s scale=%s", show(menu),
                    show(menu and menu.GetParent and menu:GetParent()),
                    show(menu and menu.GetScale and menu:GetScale()))
            end)
        end
        root:CreateButton("Probe one")
        root:CreateButton("Probe two")
    end)
    log("RECV", "menu: button menu/open methods: %s", methods(button, "menu"))
    local opened = pcall(button.OpenMenu, button)
    log("INFO", "menu: OpenMenu -> %s", show(opened))
    local open = Menu and Menu.GetManager and Menu.GetManager() and Menu.GetManager().GetOpenMenu
        and Menu.GetManager():GetOpenMenu()
    log("RECV", "menu: button.menu=%s GetOpenMenu=%s", show(button.menu), show(open))
    local frame = button.menu or open
    if frame and frame.GetScale then
        log("RECV", "menu: open menu parent=%s scale=%s effective=%s", show(frame.GetParent and frame:GetParent()),
            show(frame:GetScale()), show(frame.GetEffectiveScale and frame:GetEffectiveScale()))
        pcall(frame.SetScale, frame, 0.6)
        log("INFO", "menu: set the open menu to 0.6; look whether it shrank, then /fgp menu off and /reload")
    end
end

function Extra.menuOff()
    if Extra.menuButton then
        pcall(Extra.menuButton.CloseMenu, Extra.menuButton)
        Extra.menuButton:Hide()
    end
end

function Extra.gears(rest)
    if Extra.gearFrame then
        Extra.gearFrame:Hide()
    end
    if rest == "off" then
        return
    end
    local cells = {}
    if rest == "red" then
        local reds = {}
        for _, atlas in ipairs(Extra.RED_ATLASES) do
            local has = Extra.hasAtlas(atlas)
            store("RECV", "gears: red atlas %s %s", atlas, has and "yes" or "no")
            if has then
                reds[#reds + 1] = atlas
                cells[#cells + 1] = { label = atlas, layers = { { atlas = atlas, size = 24 } } }
            end
        end
        for _, red in ipairs(reds) do
            if not red:find("Highlight") and not red:find("Pressed") and not red:find("disabled") then
                for _, gear in ipairs(Extra.RED_GEARS) do
                    cells[#cells + 1] = { label = red .. " + " .. gear,
                        layers = { { atlas = red, size = 24 }, { atlas = gear, size = 14 } } }
                end
            end
        end
    else
        for _, atlas in ipairs(Extra.GEAR_ATLASES) do
            local has = Extra.hasAtlas(atlas)
            store("RECV", "gears: atlas %s %s", atlas, has and "yes" or "no")
            if has then
                cells[#cells + 1] = { label = atlas, layers = { { atlas = atlas, size = 32 } } }
            end
        end
        for _, path in ipairs(Extra.GEAR_FILES) do
            local ok, id = pcall(function()
                return GetFileIDFromPath and GetFileIDFromPath(path)
            end)
            local has = ok and id ~= nil
            store("RECV", "gears: file %s %s (%s)", path, has and "yes" or "no", tostring(id))
            if has then
                cells[#cells + 1] = { label = path:match("([^\\]+)$"), layers = { { file = path, size = 32 } } }
            end
        end
    end
    local columns, cell = 4, 190
    local frame = CreateFrame("Frame", nil, UIParent)
    Extra.gearFrame = frame
    frame:SetSize(columns * cell + 20, math.ceil(math.max(#cells, 1) / columns) * 62 + 40)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    local back = frame:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0.05, 0.05, 0.08, 0.95)
    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", 0, -8)
    title:SetText("Gear icons (/fgp gears off closes)")
    for i, item in ipairs(cells) do
        local x, y = 10 + ((i - 1) % columns) * cell, -32 - math.floor((i - 1) / columns) * 62
        for level, layer in ipairs(item.layers) do
            for _, scale in ipairs({ 1, 0.6 }) do
                local texture = frame:CreateTexture(nil, "ARTWORK", nil, level)
                local size = layer.size * scale
                texture:SetSize(size, size)
                local centre = scale == 1 and 16 or 56
                texture:SetPoint("CENTER", frame, "TOPLEFT", x + centre, y - 16)
                if layer.atlas then
                    texture:SetAtlas(layer.atlas)
                else
                    texture:SetTexture(layer.file)
                end
            end
        end
        local label = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", x, y - 36)
        label:SetWidth(cell - 6)
        label:SetJustifyH("LEFT")
        label:SetText(i .. ". " .. item.label)
    end
    frame:Show()
    print(string.format("Forever Groups Probe: %d shown; /fgp gears off closes the window.", #cells))
end

-- Dungeon quests from ForeverDungeonJournal's data (both factions, old and
-- Forever's own dungeons) and the maps of their quest givers.
Extra.QUEST_IDS = { 5723, 5722, 1221, 1144, 1142, 96395, 96403, 96394, 92422, 214, 166, 168 }
Extra.QUEST_MAPS = { 1456, 1458, 1453, 1454, 1455, 1426, 1420, 1421, 1417, 1433, 1436 }
Extra.QUEST_API = { "C_QuestLog.IsQuestFlaggedCompleted", "IsQuestFlaggedCompleted",
    "C_QuestLog.GetAllCompletedQuestIDs", "GetQuestsCompleted", "C_QuestLog.GetTitleForQuestID",
    "C_QuestLog.RequestLoadQuestByID", "C_QuestLog.GetQuestInfo", "QuestUtils_GetQuestName",
    "C_Map.GetMapInfo", "C_Map.CanSetUserWaypointOnMap", "C_Map.SetUserWaypoint", "C_Map.HasUserWaypoint",
    "C_Map.GetUserWaypoint", "C_Map.ClearUserWaypoint", "UiMapPoint.CreateFromCoordinates",
    "C_SuperTrack.SetSuperTrackedUserWaypoint", "C_SuperTrack.IsSuperTrackingUserWaypoint" }

function Extra.questTitles(tag)
    for _, id in ipairs(Extra.QUEST_IDS) do
        log("RECV", "questdata %s: quest %d done %s | title %s | GetQuestInfo %s", tag, id,
            probeCall("C_QuestLog.IsQuestFlaggedCompleted", id), probeCall("C_QuestLog.GetTitleForQuestID", id),
            probeCall("C_QuestLog.GetQuestInfo", id))
    end
end

function Extra.questWaypoint(rest)
    if rest == "wp off" then
        log("INFO", "questdata: ClearUserWaypoint -> %s", probeCall("C_Map.ClearUserWaypoint"))
        return
    end
    local map, x, y = rest:match("^wp%s+(%d+)%s+([%d%.]+)%s+([%d%.]+)")
    map, x, y = tonumber(map) or 1456, tonumber(x) or 0.701, tonumber(y) or 0.295
    log("INFO", "questdata: CanSetUserWaypointOnMap(%d) -> %s", map, probeCall("C_Map.CanSetUserWaypointOnMap", map))
    local ok, point = pcall(UiMapPoint.CreateFromCoordinates, map, x, y)
    log("INFO", "questdata: UiMapPoint(%d, %s, %s) -> %s", map, x, y, ok and dumpTable(point) or show(point))
    if not ok then
        return
    end
    log("INFO", "questdata: SetUserWaypoint -> %s", probeCall("C_Map.SetUserWaypoint", point))
    log("INFO", "questdata: SetSuperTrackedUserWaypoint -> %s",
        probeCall("C_SuperTrack.SetSuperTrackedUserWaypoint", true))
    log("RECV", "questdata: HasUserWaypoint -> %s | GetUserWaypoint -> %s | IsSuperTracking -> %s",
        probeCall("C_Map.HasUserWaypoint"), probeCall("C_Map.GetUserWaypoint"),
        probeCall("C_SuperTrack.IsSuperTrackingUserWaypoint"))
    print("  Look for the pin on the world map and an arrow on screen; /fgp questdata wp off clears it.")
end

function Extra.questData(rest)
    rest = rest or ""
    if rest:match("^wp") then
        Extra.questWaypoint(rest)
        return
    end
    for _, path in ipairs(Extra.QUEST_API) do
        store("INFO", "questdata: %s %s", path, type(resolve(path)) == "function" and "yes" or "missing")
    end
    local okAll, all = pcall(function()
        return C_QuestLog.GetAllCompletedQuestIDs()
    end)
    local ids = okAll and type(all) == "table" and all or {}
    local sample = {}
    for i = 1, math.min(#ids, 8) do
        sample[#sample + 1] = string.format("%s=%s", tostring(ids[i]),
            probeCall("C_QuestLog.IsQuestFlaggedCompleted", ids[i]))
    end
    log("RECV", "questdata: GetAllCompletedQuestIDs -> %s, %d quests; flagged check on the first: %s",
        okAll and "ok" or show(all), #ids, table.concat(sample, ", "))
    local okOld, old = pcall(function()
        return GetQuestsCompleted()
    end)
    local oldCount = 0
    for _ in pairs(okOld and type(old) == "table" and old or {}) do
        oldCount = oldCount + 1
    end
    log("RECV", "questdata: GetQuestsCompleted -> %s, %d quests", okOld and "ok" or show(old), oldCount)
    log("RECV", "questdata: IsQuestFlaggedCompleted(%s) -> %s (no quest has this id)", "999999",
        probeCall("C_QuestLog.IsQuestFlaggedCompleted", 999999))
    Extra.questTitles("now")
    for _, id in ipairs(Extra.QUEST_IDS) do
        pcall(C_QuestLog.RequestLoadQuestByID, id)
    end
    C_Timer.After(3, function()
        Extra.questTitles("after RequestLoadQuestByID")
    end)
    for _, map in ipairs(Extra.QUEST_MAPS) do
        local ok, info = pcall(C_Map.GetMapInfo, map)
        log("RECV", "questdata: map %d -> %s", map, ok and type(info) == "table"
            and string.format("%s (type %s, parent %s)", show(info.name), show(info.mapType), show(info.parentMapID))
            or show(info))
    end
    print("  Titles are logged again in 3 s. Then /fgp questdata wp sets a waypoint at Rahauro, Thunder Bluff.")
end

-- /fgp realm: every global and C_ function with Realm, Region, Server or
-- Shard in its name; the getters (Get/Is, no arguments) are called. Plus the
-- player's and party's GUIDs. To find what still tells the internal realm
-- now that GetNormalizedRealmName is empty.
function Extra.realm()
    local hits = {}
    local function wanted(key)
        return not key:find("Discord") and not key:find("AgeVerification") and not key:find("IsGameAccountOnSameRealm")
            and (key:find("Realm") or key:find("Region") or key:find("Server")
            or key:find("Shard") or key:find("^C_SocialRestrictions$"))
    end
    for key, value in pairs(_G) do
        if type(key) == "string" and type(value) == "function" and wanted(key) then
            hits[#hits + 1] = { label = key, fn = value }
        elseif type(key) == "string" and key:find("^C_") and type(value) == "table" then
            for inner, fn in pairs(value) do
                if type(inner) == "string" and type(fn) == "function" and (wanted(inner) or wanted(key))
                    and not inner:find("AgeVerification") and not inner:find("IsGameAccountOnSameRealm") then
                    hits[#hits + 1] = { label = key .. "." .. inner, fn = fn }
                end
            end
        end
    end
    table.sort(hits, function(a, b)
        return a.label < b.label
    end)
    for _, hit in ipairs(hits) do
        local short = hit.label:match("([^%.]+)$")
        if short:find("^Get") or short:find("^Is") then
            log("INFO", "realm %s() -> %s", hit.label, showAll(pcall(hit.fn)))
        else
            log("INFO", "realm %s (not called)", hit.label)
        end
    end
    log("INFO", "realm UnitGUID(player) -> %s", show(UnitGUID("player")))
    for i = 1, 4 do
        local unit = "party" .. i
        local guid = UnitGUID(unit)
        if guid then
            log("INFO", "realm %s %s -> %s, UnitFullName %s", unit, show(UnitName(unit)), show(guid),
                showAll(UnitFullName(unit)))
            for _, path in ipairs({ "UnitIsSameServer", "UnitRealmRelationship", "UnitInPartyShard" }) do
                local fn = resolve(path)
                log("INFO", "realm %s(%s) -> %s", path, unit, type(fn) == "function" and showAll(pcall(fn, unit))
                    or "missing")
            end
        end
    end
    local regional = resolve("C_ChatInfo.IsChannelRegional")
    local info = resolve("C_ChatInfo.GetChannelInfoFromIdentifier")
    for i = 1, (GetNumDisplayChannels and GetNumDisplayChannels() or 0) do
        local name, header, _, number = GetChannelDisplayInfo(i)
        if not header and type(name) == "string" then
            local details = ""
            if type(info) == "function" then
                local ok, t = pcall(info, name)
                details = ok and type(t) == "table" and dumpTable(t) or show(t)
            end
            log("INFO", "realm channel %s (/%s): IsChannelRegional %s, info %s", show(name), show(number),
                type(regional) == "function" and number and showAll(pcall(regional, number)) or "?", details)
        end
    end
end

-- Every global and C_ namespace function whose name hints at bosses or
-- progress, to find what this client has.
function Extra.bossGlobals()
    local hits = {}
    local pattern = { "Encounter", "Boss", "Scenario", "Defeat", "Killed", "Progress", "Lockout", "Objective",
        "InstanceLock", "Dungeon" }
    local function matches(name)
        for _, word in ipairs(pattern) do
            if name:find(word) then
                return true
            end
        end
    end
    for key, value in pairs(_G) do
        if type(key) == "string" then
            if type(value) == "function" and matches(key) then
                hits[#hits + 1] = key
            elseif type(value) == "table" and key:find("^C_") then
                for inner, fn in pairs(value) do
                    if type(inner) == "string" and type(fn) == "function" and (matches(key) or matches(inner)) then
                        hits[#hits + 1] = key .. "." .. inner
                    end
                end
            end
        end
    end
    table.sort(hits)
    for i = 1, #hits, 8 do
        log("INFO", "bosses: functions %s", table.concat(hits, ", ", i, math.min(i + 7, #hits)))
    end
end

-- /fgp rescind <Name> [expire]: invite a player, then take the invite back
-- after 5 s with C_PartyInfo.UninviteUnit (or, with "expire", leave it to
-- see how long WoW keeps it open); every system message and roster change
-- is logged meanwhile.
local cmdRescind
do
    local watch, watchFrame, keyFrameRescind

    local function groupState()
        return string.format("IsInGroup=%s members=%s", show(IsInGroup()), show(GetNumGroupMembers()))
    end

    local function startWatch(name, seconds)
        if not watchFrame then
            watchFrame = CreateFrame("Frame")
            watchFrame:SetScript("OnEvent", function(_, event, text)
                if not watch or GetTime() > watch.ends then
                    return
                end
                log("RECV", "rescind %s +%.1fs: %s %s | %s", watch.name, GetTime() - watch.at, event,
                    event == "CHAT_MSG_SYSTEM" and show(text) or "", groupState())
            end)
            for _, event in ipairs({ "CHAT_MSG_SYSTEM", "GROUP_ROSTER_UPDATE", "PARTY_INVITE_CANCEL",
                "GROUP_INVITE_CONFIRMATION" }) do
                pcall(watchFrame.RegisterEvent, watchFrame, event)
            end
        end
        watch = { name = name, at = GetTime(), ends = GetTime() + seconds }
    end

    function cmdRescind(rest)
        local name, mode = (rest or ""):match("^%s*(.-)%s*(expire)%s*$")
        name = name or (rest or ""):match("^%s*(.-)%s*$")
        if (not name or name == "") and UnitExists("target") and UnitIsPlayer("target") then
            -- Forever names have a space: UnitFullName gives the two parts.
            local first, second = UnitFullName("target")
            name = second and second ~= "" and (first .. " " .. second) or first
            log("INFO", "rescind: using your target, %s", show(name))
        end
        if not name or name == "" then
            log("FAIL", "rescind: target a player (or give a name): /fgp rescind [Name] [expire], not in a group")
            return
        end
        if IsInGroup() then
            log("FAIL", "rescind: leave your group first, so the invite is the only thing in it")
            return
        end
        local uninvite = resolve("C_PartyInfo.UninviteUnit") or _G.UninviteUnit
        log("INFO", "rescind: C_PartyInfo.UninviteUnit=%s UninviteUnit=%s", type(resolve("C_PartyInfo.UninviteUnit")),
            type(_G.UninviteUnit))
        startWatch(name, mode == "expire" and 180 or 15)
        local ok, err = pcall(C_PartyInfo.InviteUnit, name)
        log(ok and "INFO" or "FAIL", "rescind: invited %s -> %s %s | %s", name, show(ok), show(err), groupState())
        if mode == "expire" then
            log("INFO", "rescind: leaving the invite open; ask %s not to answer, logging for 3 minutes", name)
            return
        end
        if type(uninvite) ~= "function" then
            log("FAIL", "rescind: no UninviteUnit function")
            return
        end
        -- UninviteUnit is protected: from a timer it is blocked, so it waits
        -- for the first key press after 5 s.
        if not keyFrameRescind then
            keyFrameRescind = CreateFrame("Frame", "ForeverGroupsProbeRescindFrame", UIParent)
            pcall(keyFrameRescind.SetPropagateKeyboardInput, keyFrameRescind, true)
        end
        keyFrameRescind:SetScript("OnKeyDown", function()
            if GetTime() - watch.at < 5 then
                return
            end
            keyFrameRescind:EnableKeyboard(false)
            local okU, errU = pcall(uninvite, name)
            log(okU and "INFO" or "FAIL", "rescind: UninviteUnit(%s) on a key press %.1f s after the invite"
                .. " -> %s %s | %s", name, GetTime() - watch.at, show(okU), show(errU), groupState())
        end)
        keyFrameRescind:EnableKeyboard(true)
        log("INFO", "rescind: press any key after 5 s to take the invite back")
    end
end

-- Sharing a quest with the party: which quests can be shared, which party
-- members WoW says are on each (IsUnitOnQuest, both the classic and the
-- C_QuestLog form), then QuestLogPushQuest for the first shareable one:
-- right away from the command (a hardware event), or with "later" from a
-- timer 3 s on (no hardware event). Blocked actions and WoW's system lines
-- (shared, already has it, ...) show for 10 s.
local function cmdShareQuest(rest)
    local later = (rest or ""):lower():find("later") ~= nil
    local units = {}
    for i = 1, 4 do
        if UnitExists("party" .. i) then
            units[#units + 1] = "party" .. i
        end
    end
    local countOk, count = pcall(C_QuestLog.GetNumQuestLogEntries)
    count = countOk and tonumber(count) or 0
    local first
    for index = 1, count do
        local ok, info = pcall(C_QuestLog.GetInfo, index)
        if ok and type(info) == "table" and not info.isHeader and info.questID then
            local pushable = probeCall("C_QuestLog.IsPushableQuest", info.questID)
            local onQuest = {}
            for _, unit in ipairs(units) do
                onQuest[#onQuest + 1] = string.format("%s classic=%s c=%s", unit,
                    probeCall("IsUnitOnQuest", index, unit), probeCall("C_QuestLog.IsUnitOnQuest", unit, info.questID))
            end
            store("INFO", "sharequest %s \"%s\": pushable %s; %s", show(info.questID), show(info.title), pushable,
                table.concat(onQuest, "; "))
            if not first and pushable:find("true") then
                first = info
            end
        end
    end
    if #units == 0 then
        log("FAIL", "sharequest: you are not in a party; invite someone first")
        return
    end
    if not first then
        log("FAIL", "sharequest: no quest in your log can be shared")
        return
    end
    local function push(how)
        watchSystemUntil = GetTime() + 10
        local selected = probeCall("C_QuestLog.SetSelectedQuest", first.questID)
        local pushed = probeCall("QuestLogPushQuest")
        log("INFO", "sharequest %s: \"%s\" SetSelectedQuest -> %s, QuestLogPushQuest -> %s (watch for blocked "
            .. "and system lines)", how, show(first.title), selected, pushed)
    end
    if later then
        log("INFO", "sharequest: sharing \"%s\" from a timer in 3 s", show(first.title))
        C_Timer.After(3, function()
            push("from a timer")
        end)
    else
        push("from the command")
    end
end

-- A note on our own Group Finder listing: what WoW's own window sends when
-- the player lists with a note (CreateListing/UpdateListing are watched and
-- their arguments logged, then the active listing), and with "try" a
-- listing of our own with a note in a few likely fields. "remove" takes the
-- listing down again. Listing is protected, so all from the command.
local listNoteHooked = false

local function dumpActiveListing(when)
    local _, info = lfgCall("GetActiveEntryInfo")
    log("RECV", "listnote %s: GetActiveEntryInfo -> %s", when, dumpTable(info))
end

local function hookListing()
    if listNoteHooked or not C_LFGList then
        return
    end
    listNoteHooked = true
    for _, name in ipairs({ "CreateListing", "UpdateListing" }) do
        if type(C_LFGList[name]) == "function" then
            hooksecurefunc(C_LFGList, name, function(...)
                local args = {}
                for i = 1, select("#", ...) do
                    args[i] = dumpTable((select(i, ...)))
                end
                log("RECV", "listnote: %s(%s) from %s", name, table.concat(args, ", "),
                    tostring(debugstack and (debugstack(3, 1, 0) or ""):match("AddOns[/\\]([^/\\]+)") or "?"))
                C_Timer.After(2, function()
                    dumpActiveListing("after " .. name)
                end)
            end)
        end
    end
end

local function cmdListNote(rest)
    hookListing()
    local what = (rest or ""):lower()
    if what:find("remove") then
        log("INFO", "listnote: RemoveListing -> %s", show(lfgCall("RemoveListing")))
        return
    end
    if not what:find("try") then
        dumpActiveListing("now")
        log("INFO", "listnote: watching. List yourself in WoW's own Group Finder WITH a note now, then /reload.")
        return
    end
    local activity
    for _, id in ipairs({ 799, 796, 1982, 800 }) do
        local _, info = lfgCall("GetActivityInfoTable", id)
        if type(info) == "table" then
            activity = id
            break
        end
    end
    if not activity then
        log("FAIL", "listnote try: no dungeon activity found")
        return
    end
    local note = "Forever Groups note test"
    local ok, err = lfgCall("CreateListing", { activityIDs = { activity }, isAutoAccept = false,
        isPrivateGroup = false, generalPlaystyle = 1, isCrossFactionListing = false,
        comment = note, description = note, note = note, questID = nil })
    log(ok and "INFO" or "FAIL", "listnote try: CreateListing with comment/description/note -> %s",
        ok and "called" or show(err))
    C_Timer.After(2, function()
        dumpActiveListing("after try")
        log("INFO", "listnote: done; /fgp listnote remove takes it down, then /reload")
    end)
end

-- How WoW's own Group Finder window passes a listing's note: every
-- C_LFGList function it calls (with its arguments) while the player lists
-- themselves WITH a note, the C_LFGList functions whose names hint at a note,
-- and the edit boxes in the Group Finder's frames with their text.
-- In a block of its own: the main chunk is at Lua's 200 locals.
do
local everyHooked = false
local HINTS = { "comment", "note", "description", "title", "text", "entry", "listing" }

local function scanBoxes(frame, path, depth, seen, found)
    if depth > 8 or type(frame) ~= "table" or seen[frame] then
        return
    end
    seen[frame] = true
    local objectType = frame.GetObjectType and frame:GetObjectType()
    if objectType == "EditBox" then
        found[#found + 1] = string.format("%s (%s) text=%s", path, tostring(frame.GetName and frame:GetName()),
            dumpValue(frame.GetText and frame:GetText()))
    end
    if frame.GetChildren then
        for i, child in ipairs({ frame:GetChildren() }) do
            local name = child.GetName and child:GetName()
            scanBoxes(child, path .. "/" .. (name or ("#" .. i)), depth + 1, seen, found)
        end
    end
end

function Extra.listNoteScan()
    if not C_LFGList then
        log("FAIL", "listnote scan: no C_LFGList")
        return
    end
    local names = {}
    for name, value in pairs(C_LFGList) do
        if type(value) == "function" then
            local lower = string.lower(name)
            for _, hint in ipairs(HINTS) do
                if lower:find(hint, 1, true) then
                    names[#names + 1] = name
                    break
                end
            end
        end
    end
    table.sort(names)
    store("RECV", "listnote scan: C_LFGList functions: %s", table.concat(names, ", "))
    local found = {}
    for _, root in ipairs({ "LFGListingFrame", "LFGParentFrame", "LFGBrowseFrame", "PVEFrame", "LFGListFrame",
        "GroupFinderFrame" }) do
        if _G[root] then
            scanBoxes(_G[root], root, 0, {}, found)
        end
    end
    for _, line in ipairs(found) do
        store("RECV", "listnote scan: edit box %s", line)
    end
    if #found == 0 then
        store("WARN", "listnote scan: no edit boxes found (open the Group Finder first)")
    end
    if not everyHooked then
        everyHooked = true
        -- The older LFG browser's comment (warcraft.wiki.gg: SetLFGComment, in
        -- Forever 1.60.1): WoW's own window may set the note through it.
        if type(SetLFGComment) == "function" then
            hooksecurefunc("SetLFGComment", function(...)
                log("RECV", "listnote call: SetLFGComment(%s)", dumpValue((...)))
            end)
        end
        for name, value in pairs(C_LFGList) do
            if type(value) == "function" and not name:find("^Get") and not name:find("^Is") and not name:find("^Has")
                and not name:find("^Can") and name ~= "Search" then
                hooksecurefunc(C_LFGList, name, function(...)
                    local args = {}
                    for i = 1, select("#", ...) do
                        args[i] = dumpTable((select(i, ...)))
                    end
                    log("RECV", "listnote call: C_LFGList.%s(%s)", name, table.concat(args, ", "))
                end)
            end
        end
    end
    store("RECV", "listnote scan: SetLFGComment is %s", type(SetLFGComment))
    store("INFO", "listnote scan: watching every C_LFGList call. List yourself in WoW's own window WITH a note "
        .. "now, then /fgp listnote scan again with the window still open, then /reload.")
end
end

-- Sets the listing's note with SetLFGComment while a listing of ours is up
-- (/fgp listnote try first), and shows what the listing says after.
function Extra.listNoteComment()
    if type(SetLFGComment) ~= "function" then
        store("FAIL", "listnote comment: SetLFGComment is %s", type(SetLFGComment))
        return
    end
    local ok, err = pcall(SetLFGComment, "Forever Groups comment test")
    store(ok and "INFO" or "FAIL", "listnote comment: SetLFGComment -> %s", ok and "called" or show(err))
    C_Timer.After(2, function()
        local _, info = lfgCall("GetActiveEntryInfo")
        store("RECV", "listnote comment: GetActiveEntryInfo -> %s", dumpTable(info))
    end)
end

-- WoW's own note box (Blizzard_LFGVanilla_Listing.xml): registered with
-- StoreSecureReference("LFGListingComment"), SetText and paste disabled for
-- addons; CreateListing/UpdateListing take the note from it. So a note the
-- player typed there may end up on a listing an addon makes. Steps:
--   check   the box: found, enabled, text; does SetText/Insert from an addon work
--   try     our own CreateListing (type a note in WoW's box first, don't list)
--   update  UpdateListing with the current activities (change the note first)
--   embed   WoW's box moved into a test frame to type in; "embed off" puts it back
--   remove  take our listing down
--   seen    search for our own listing: its note as the server hands it out
-- In a block of its own: the main chunk is at Lua's 200 locals.
do
local embedded, seenFrame

local function loadFinder()
    local load = C_AddOns and C_AddOns.LoadAddOn or LoadAddOn
    if type(load) == "function" and not LFGListingFrame then
        pcall(load, "Blizzard_GroupFinder_VanillaStyle")
    end
end

local function noteBox()
    loadFinder()
    local view = LFGListingFrame and LFGListingFrame.ActivityView
    return view and view.Comment, view and view.Comment and view.Comment.EditBox
end

local function boxText(box)
    local ok, text = pcall(box.GetText, box)
    return ok and dumpValue(text) or ("error " .. show(text))
end

local function activeNote(when)
    local ok, info = lfgCall("GetActiveEntryInfo")
    if not ok or type(info) ~= "table" then
        log("RECV", "notebox %s: no active listing (%s)", when, show(info))
        return
    end
    log("RECV", "notebox %s: listing comment raw=%s, activities=%s", when, dumpValue(info.comment),
        dumpTable(info.activityIDs))
    if type(info.comment) == "string" and info.comment ~= "" then
        print("|cffa0c8ff[DQP notebox]|r note as WoW shows it: " .. info.comment)
    end
end

local function firstActivity()
    for _, id in ipairs({ 799, 796, 1982, 800 }) do
        local _, info = lfgCall("GetActivityInfoTable", id)
        if type(info) == "table" then
            return id
        end
    end
end

local STEPS = {
    check = function()
        local names = {}
        for name, value in pairs(C_LFGList or {}) do
            local lower = string.lower(name)
            if type(value) == "function" and (lower:find("creation", 1, true) or lower:find("text", 1, true)) then
                names[#names + 1] = name
            end
        end
        table.sort(names)
        log("RECV", "notebox check: C_LFGList creation/text functions: %s", table.concat(names, ", "))
        local _, box = noteBox()
        if not box then
            log("FAIL", "notebox check: WoW's note box not found (LFGListingFrame.ActivityView.Comment.EditBox)")
            return
        end
        log("RECV", "notebox check: box found, enabled=%s, shown=%s, text=%s", show(box:IsEnabled()),
            show(box:IsVisible()), boxText(box))
        local before = boxText(box)
        local ok, err = pcall(box.SetText, box, "Forever Groups SetText test")
        log("RECV", "notebox check: SetText -> %s, text now %s", ok and "no error" or show(err), boxText(box))
        if type(box.Insert) == "function" then
            ok, err = pcall(box.Insert, box, " +Insert")
            log("RECV", "notebox check: Insert -> %s, text now %s", ok and "no error" or show(err), boxText(box))
        end
        log("INFO", "notebox check: text before the tests was %s. Next: type a note in WoW's own Group Finder "
            .. "(Create tab, pick a category), close it WITHOUT listing, then /fgp notebox try", before)
    end,
    try = function()
        local _, box = noteBox()
        log("RECV", "notebox try: WoW's box text before = %s", box and boxText(box) or "no box")
        local activity = firstActivity()
        if not activity then
            log("FAIL", "notebox try: no dungeon activity found")
            return
        end
        local ok, err = lfgCall("CreateListing", { activityIDs = { activity }, generalPlaystyle = 1,
            newPlayerFriendly = false })
        log(ok and "INFO" or "FAIL", "notebox try: CreateListing (no note in the call) -> %s",
            ok and "called" or show(err))
        C_Timer.After(2, function()
            activeNote("after try")
            log("INFO", "notebox: a comment above means the typed note went along. Change the note in WoW's box "
                .. "and /fgp notebox update; /fgp notebox remove when done")
        end)
    end,
    update = function()
        local ok, info = lfgCall("GetActiveEntryInfo")
        if not ok or type(info) ~= "table" then
            log("FAIL", "notebox update: no active listing")
            return
        end
        local _, box = noteBox()
        log("RECV", "notebox update: WoW's box text before = %s", box and boxText(box) or "no box")
        local called, err = lfgCall("UpdateListing", { activityIDs = info.activityIDs, newPlayerFriendly = false })
        log(called and "INFO" or "FAIL", "notebox update: UpdateListing -> %s", called and "called" or show(err))
        C_Timer.After(2, function()
            activeNote("after update")
        end)
    end,
    embed = function(rest)
        local scroll, box = noteBox()
        if not scroll then
            log("FAIL", "notebox embed: WoW's note box not found")
            return
        end
        if rest:find("off") then
            if embedded then
                scroll:SetParent(embedded.parent)
                scroll:ClearAllPoints()
                for _, point in ipairs(embedded.points) do
                    scroll:SetPoint(unpack(point))
                end
                embedded.frame:Hide()
                embedded = nil
                log("INFO", "notebox embed: WoW's box is back in its window")
            end
            return
        end
        if embedded then
            return
        end
        local points = {}
        for i = 1, scroll:GetNumPoints() do
            points[i] = { scroll:GetPoint(i) }
        end
        local frame = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        frame:SetSize(430, 90)
        frame:SetPoint("CENTER", 0, 150)
        frame:SetFrameStrata("DIALOG")
        if frame.SetBackdrop then
            frame:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
                insets = { left = 3, right = 3, top = 3, bottom = 3 } })
            frame:SetBackdropColor(0, 0, 0, 0.9)
        end
        embedded = { parent = scroll:GetParent(), points = points, frame = frame }
        local ok, err = pcall(function()
            scroll:SetParent(frame)
            scroll:ClearAllPoints()
            scroll:SetPoint("CENTER", frame, "CENTER", 0, 0)
            scroll:Show()
        end)
        frame:Show()
        log(ok and "INFO" or "FAIL", "notebox embed: %s; box enabled=%s, text=%s. Type a note in it, then "
            .. "/fgp notebox try (or update); /fgp notebox embed off to put it back", ok and "moved" or show(err),
            show(box:IsEnabled()), boxText(box))
    end,
    remove = function()
        local ok, err = lfgCall("RemoveListing")
        log("INFO", "notebox remove: RemoveListing -> %s", ok and "called" or show(err))
    end,
    seen = function()
        local ok, info = lfgCall("GetActiveEntryInfo")
        if not ok or type(info) ~= "table" or type(info.activityIDs) ~= "table" then
            log("FAIL", "notebox seen: no active listing; /fgp notebox try first")
            return
        end
        seenFrame = seenFrame or CreateFrame("Frame")
        seenFrame:SetScript("OnEvent", function(frame)
            frame:UnregisterAllEvents()
            local _, _, ids = lfgCall("GetSearchResults")
            local count, own = type(ids) == "table" and #ids or 0, nil
            for _, id in ipairs(type(ids) == "table" and ids or {}) do
                local _, result = lfgCall("GetSearchResultInfo", id)
                if type(result) == "table" and result.hasSelf == true then
                    own = result
                end
            end
            if not own then
                log("WARN", "notebox seen: own listing not among the %d results from the server", count)
                return
            end
            log("RECV", "notebox seen: own listing among %d results, comment raw=%s", count, dumpValue(own.comment))
            if type(own.comment) == "string" and own.comment ~= "" then
                print("|cffa0c8ff[DQP notebox]|r note as others get it from the server: " .. own.comment)
            end
        end)
        seenFrame:RegisterEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
        local called, err = lfgCall("Search", 2, 0, 0, nil, false, nil, info.activityIDs)
        log(called and "INFO" or "FAIL", "notebox seen: Search for %s -> %s", dumpTable(info.activityIDs),
            called and "called, waiting for the results" or show(err))
    end,
}

-- Two untried ways to get text into WoW's note box (/fgp notefill):
--   history [text]  puts the text in the box's own history (AddHistoryLine,
--                   SetHistoryLines); then click in the box and press Up, then
--                   Alt+Up: WoW fills it itself if the history works there
--   watch [off]     logs every change of the box's text (and whether WoW calls
--                   it user input)
--   swap [text]     registers an edit box of our own as "LFGListingComment"
--                   (StoreSecureReference) and lists: a note on the listing while
--                   WoW's box is empty means the client read ours. /reload after
--   check           the box's text, history size and arrow key mode
local fillWatch, ownBox
local FILL_STEPS

FILL_STEPS = {
    check = function()
        local _, box = noteBox()
        if not box then
            log("FAIL", "notefill check: WoW's note box not found")
            return
        end
        local function ask(name)
            if type(box[name]) ~= "function" then
                return "missing"
            end
            local ok, value = pcall(box[name], box)
            return ok and show(value) or ("error " .. show(value))
        end
        log("RECV", "notefill check: text=%s, enabled=%s, multiLine=%s, historyLines=%s, altArrowKeyMode=%s, "
            .. "focus=%s", boxText(box), ask("IsEnabled"), ask("IsMultiLine"), ask("GetHistoryLines"),
            ask("GetAltArrowKeyMode"), ask("HasFocus"))
    end,
    history = function(rest)
        local _, box = noteBox()
        if not box then
            log("FAIL", "notefill history: WoW's note box not found")
            return
        end
        local text = rest ~= "" and rest or "Forever Groups history test"
        local function try(name, ...)
            if type(box[name]) ~= "function" then
                log("RECV", "notefill history: %s missing", name)
                return
            end
            local ok, err = pcall(box[name], box, ...)
            log("RECV", "notefill history: %s -> %s", name, ok and "no error" or show(err))
        end
        try("SetHistoryLines", 10)
        try("SetAltArrowKeyMode", false)
        try("AddHistoryLine", text)
        log("RECV", "notefill history: historyLines now %s, text %s",
            type(box.GetHistoryLines) == "function" and show(select(2, pcall(box.GetHistoryLines, box))) or "?",
            boxText(box))
        FILL_STEPS.watch("")
        log("INFO", "notefill history: open WoW's Group Finder (Create, pick a category) or /fgp notebox embed, "
            .. "click in the note box, press Up, then Alt+Up. Then /fgp notefill check")
    end,
    watch = function(rest)
        local _, box = noteBox()
        if not box then
            log("FAIL", "notefill watch: WoW's note box not found")
            return
        end
        if rest:find("off") then
            fillWatch = false
            log("INFO", "notefill watch: off")
            return
        end
        if fillWatch == nil then
            box:HookScript("OnTextChanged", function(self, userInput)
                if fillWatch then
                    log("RECV", "notefill watch: text now %s (userInput=%s)", boxText(self), show(userInput))
                end
            end)
        end
        fillWatch = true
        log("INFO", "notefill watch: logging every change of the note box's text")
    end,
    swap = function(rest)
        local _, box = noteBox()
        log("RECV", "notefill swap: StoreSecureReference=%s, GetSecureReference=%s, WoW's box text=%s",
            type(StoreSecureReference), type(_G.GetSecureReference), box and boxText(box) or "no box")
        if type(StoreSecureReference) ~= "function" then
            return
        end
        ownBox = ownBox or CreateFrame("EditBox", nil, UIParent)
        ownBox:SetAutoFocus(false)
        ownBox:SetSize(10, 10)
        ownBox:Hide()
        local text = rest ~= "" and rest or "Forever Groups swap test"
        ownBox:SetText(text)
        local ok, err = pcall(StoreSecureReference, "LFGListingComment", ownBox)
        log(ok and "INFO" or "FAIL", "notefill swap: StoreSecureReference(\"LFGListingComment\", own box with %q) "
            .. "-> %s", text, ok and "no error" or show(err))
        if not ok then
            return
        end
        local activity = firstActivity()
        if not activity then
            log("FAIL", "notefill swap: no dungeon activity found")
            return
        end
        local called, cerr = lfgCall("CreateListing", { activityIDs = { activity }, generalPlaystyle = 1,
            newPlayerFriendly = false })
        log(called and "INFO" or "FAIL", "notefill swap: CreateListing -> %s", called and "called" or show(cerr))
        C_Timer.After(2, function()
            activeNote("after swap")
            log("INFO", "notefill swap: a note above while WoW's box was empty means the client read our box. "
                .. "/fgp notebox seen to see it as others do, /fgp notebox remove, then /reload")
        end)
    end,
}

function Extra.noteFill(rest)
    local step, more = (rest or ""):match("^(%S*)%s*(.-)$")
    step = (step or ""):lower()
    if FILL_STEPS[step] then
        FILL_STEPS[step](more or "")
        return
    end
    log("INFO", "notefill steps: check, history [text], watch [off], swap [text] (see the comment above "
        .. "Extra.noteFill)")
end

function Extra.noteBox(rest)
    local step, more = (rest or ""):match("^(%S*)%s*(.-)$")
    step = (step or ""):lower()
    if STEPS[step] then
        STEPS[step](more or "")
        return
    end
    log("INFO", "notebox steps: check, try, update, embed [off], seen, remove (see the comment above Extra.noteBox)")
end
end

-- Other players' listing notes come in as protected strings (|K...|k) that
-- WoW resolves only when it draws them. /fgp noteread puts the notes of the
-- current search results into our own hidden font string, edit box,
-- tooltip and message frame, and reads each back: is the typed text
-- readable there? Browse a Group Finder category with notes first.
-- In a block of its own: the main chunk is at Lua's 200 locals.
do
local READ_MAX = 5
local readFrame, readText, readEdit, readTip, readMessages, readWait, waiting

local function readable(value)
    if isSecret(value) or type(value) ~= "string" or value == "" then
        return false
    end
    local ok, found = pcall(string.find, value, "|K", 1, true)
    return ok and not found
end

local function readParts()
    if readFrame then
        return
    end
    readFrame = CreateFrame("Frame", nil, UIParent)
    readFrame:SetSize(400, 200)
    readFrame:SetPoint("TOPLEFT", UIParent, "BOTTOMRIGHT", 100, -100)
    readText = readFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    readText:SetPoint("TOPLEFT")
    readText:SetWidth(400)
    readEdit = CreateFrame("EditBox", nil, readFrame)
    readEdit:SetFontObject(GameFontNormal)
    readEdit:SetAutoFocus(false)
    readEdit:SetMultiLine(true)
    readEdit:SetSize(400, 100)
    readEdit:SetPoint("TOPLEFT")
    readTip = CreateFrame("GameTooltip", "ForeverGroupsProbeNoteTip", UIParent, "GameTooltipTemplate")
    readMessages = CreateFrame("ScrollingMessageFrame", nil, readFrame)
    readMessages:SetFontObject(GameFontNormal)
    readMessages:SetSize(400, 100)
    readMessages:SetPoint("TOPLEFT")
end

local READS = {
    { "fontstring", function(note)
        readText:SetText(note)
        return readText:GetText(), "width " .. show(readText:GetStringWidth())
    end },
    { "editbox", function(note)
        readEdit:SetText(note)
        return readEdit:GetText()
    end },
    { "tooltip", function(note)
        readTip:SetOwner(UIParent, "ANCHOR_NONE")
        readTip:SetText(note)
        local line = _G.ForeverGroupsProbeNoteTipTextLeft1
        local text = line and line:GetText()
        readTip:Hide()
        return text
    end },
    { "messageframe", function(note)
        readMessages:Clear()
        readMessages:AddMessage(note)
        return readMessages:GetMessageInfo(1)
    end },
}

function Extra.noteRead()
    readParts()
    local _, _, ids = lfgCall("GetSearchResults")
    local tried, readVia = 0, {}
    for _, id in ipairs(type(ids) == "table" and ids or {}) do
        local _, info = lfgCall("GetSearchResultInfo", id)
        local note = type(info) == "table" and info.comment
        if tried < READ_MAX and note ~= nil and note ~= "" then
            tried = tried + 1
            log("RECV", "noteread %s: raw=%s, type=%s, secret=%s", show(info.leaderName), dumpValue(note),
                type(note), show(isSecret(note)))
            print("|cffa0c8ff[DQP noteread]|r note as WoW shows it: " .. tostring(note))
            for _, read in ipairs(READS) do
                local ok, text, extra = pcall(read[2], note)
                local yes = ok and readable(text)
                if yes then
                    readVia[read[1]] = true
                end
                log(yes and "INFO" or "RECV", "noteread %s via %s: %s -> %s%s", show(info.leaderName), read[1],
                    yes and "READABLE" or "not readable", ok and dumpValue(text) or ("error " .. show(text)),
                    extra and (", " .. extra) or "")
            end
        end
    end
    if tried == 0 then
        if waiting then
            log("WARN", "noteread: these results have no note either; still waiting for the next ones")
            return
        end
        waiting = true
        readWait = readWait or CreateFrame("Frame")
        readWait:SetScript("OnEvent", function(frame)
            local _, _, results = lfgCall("GetSearchResults")
            local noted = false
            for _, id in ipairs(type(results) == "table" and results or {}) do
                local _, info = lfgCall("GetSearchResultInfo", id)
                noted = noted or (type(info) == "table" and info.comment ~= nil and info.comment ~= "")
            end
            if noted then
                frame:UnregisterAllEvents()
                waiting = false
                Extra.noteRead()
            end
        end)
        readWait:RegisterEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
        log("INFO", "noteread: no search result with a note yet; runs by itself once results with a note "
            .. "come in. Browse a Group Finder category that has notes (WoW's window or ours)")
        return
    end
    local via = {}
    for name in pairs(readVia) do
        via[#via + 1] = name
    end
    table.sort(via)
    log(#via > 0 and "INFO" or "WARN", "noteread: %d notes tried; readable via %s", tried,
        #via > 0 and table.concat(via, ", ") or "nothing (protected everywhere)")
end
end

-- A quest on our own listing: LfgListingCreateData has a questID field and
-- every search result returns questID as a plain number (retail's API docs;
-- Blizzard's vanilla window does not show it, retail shows the quest then).
-- Untried on Forever (only a search per quest was: GetActivityIDForQuestID
-- was nil). Steps:
--   check                 the quests in the log: zone, tag, CanCreateQuestGroup,
--                         GetActivityIDForQuestID, the zone's Group Finder activity
--   try [questID] [dungeon] [noquest]  CreateListing with that quest (default:
--                         the first elite/group quest) on its zone's activity
--                         (dungeon: 799); noquest: the same without questID
--   seen                  search for our own listing: questID, name, comment
--   remove                take our listing down
-- In a block of its own: the main chunk is at Lua's 200 locals.
do
local questFrame

local function questsInLog()
    local quests, zone = {}, nil
    local countOk, count = pcall(C_QuestLog.GetNumQuestLogEntries)
    for index = 1, countOk and tonumber(count) or 0 do
        local ok, info = pcall(C_QuestLog.GetInfo, index)
        if ok and type(info) == "table" then
            if info.isHeader then
                zone = info.title
            elseif info.questID then
                local tagOk, tag = pcall(C_QuestLog.GetQuestTagInfo, info.questID)
                quests[#quests + 1] = { id = info.questID, title = info.title, zone = zone,
                    tag = tagOk and type(tag) == "table" and tag.tagID or nil }
            end
        end
    end
    return quests
end

local function zoneActivity(zone)
    local _, activities = lfgCall("GetAvailableActivities", 116)
    for _, id in ipairs(type(activities) == "table" and activities or {}) do
        local _, info = lfgCall("GetActivityInfoTable", id)
        if type(info) == "table" and zone and info.fullName == zone then
            return id
        end
    end
end

local function watchListing(what)
    questFrame = questFrame or CreateFrame("Frame")
    questFrame:UnregisterAllEvents()
    questFrame:RegisterEvent("LFG_LIST_ENTRY_CREATION_FAILED")
    questFrame:RegisterEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE")
    questFrame:SetScript("OnEvent", function(frame, event, ...)
        frame:UnregisterAllEvents()
        log("RECV", "questlist %s: %s %s", what, event, showAll(...))
        C_Timer.After(1, function()
            local ok, info = lfgCall("GetActiveEntryInfo")
            if ok and type(info) == "table" then
                log("RECV", "questlist %s: active entry questID=%s, name=%s, comment=%s, activities=%s", what,
                    show(info.questID), dumpValue(info.name), dumpValue(info.comment), dumpTable(info.activityIDs))
            else
                log("RECV", "questlist %s: no active entry", what)
            end
        end)
    end)
end

local QUEST_STEPS = {
    check = function()
        local quests = questsInLog()
        for _, quest in ipairs(quests) do
            local canOk, can = lfgCall("CanCreateQuestGroup", quest.id)
            local _, activity = lfgCall("GetActivityIDForQuestID", quest.id)
            store("RECV", "questlist check: %s \"%s\" zone=%s tag=%s CanCreateQuestGroup=%s "
                .. "GetActivityIDForQuestID=%s zoneActivity=%s", show(quest.id), show(quest.title), show(quest.zone),
                show(quest.tag), canOk and show(can) or ("error " .. show(can)), show(activity),
                show(zoneActivity(quest.zone)))
        end
        log("INFO", "questlist check: %d quests stored; next /fgp questlist try (optionally a questID)", #quests)
    end,
    try = function(rest)
        local wanted = tonumber(rest:match("%d+"))
        local dungeon = rest:find("dungeon") ~= nil
        local noQuest = rest:find("noquest") ~= nil
        local quests, quest = questsInLog(), nil
        for _, entry in ipairs(quests) do
            if (wanted and entry.id == wanted) or (not wanted and entry.tag == 1 and not quest) then
                quest = entry
            end
        end
        quest = quest or (wanted and { id = wanted, title = "#" .. wanted }) or quests[1]
        if not quest then
            log("FAIL", "questlist try: no quest in the log")
            return
        end
        local activity = dungeon and 799 or zoneActivity(quest.zone) or zoneActivity(GetRealZoneText())
        if not activity then
            log("FAIL", "questlist try: no Group Finder activity for zone %s; add 'dungeon' to use 799",
                show(quest.zone))
            return
        end
        watchListing("try")
        local ok, result = lfgCall("CreateListing", { activityIDs = { activity },
            questID = not noQuest and quest.id or nil, generalPlaystyle = 1, newPlayerFriendly = false })
        log(ok and "INFO" or "FAIL", "questlist try: CreateListing(activity %s, questID %s \"%s\") -> %s",
            show(activity), noQuest and "none (control)" or show(quest.id), show(quest.title), show(result))
    end,
    seen = function()
        local ok, info = lfgCall("GetActiveEntryInfo")
        if not ok or type(info) ~= "table" or type(info.activityIDs) ~= "table" then
            log("FAIL", "questlist seen: no active listing")
            return
        end
        local _, activityInfo = lfgCall("GetActivityInfoTable", info.activityIDs[1])
        local category = type(activityInfo) == "table" and activityInfo.categoryID or 116
        questFrame = questFrame or CreateFrame("Frame")
        questFrame:UnregisterAllEvents()
        questFrame:SetScript("OnEvent", function(frame)
            frame:UnregisterAllEvents()
            local _, _, ids = lfgCall("GetSearchResults")
            for _, id in ipairs(type(ids) == "table" and ids or {}) do
                local _, result = lfgCall("GetSearchResultInfo", id)
                if type(result) == "table" and result.hasSelf == true then
                    log("RECV", "questlist seen: own listing questID=%s, name=%s, comment=%s", show(result.questID),
                        dumpValue(result.name), dumpValue(result.comment))
                    return
                end
            end
            log("WARN", "questlist seen: own listing not among %d results", type(ids) == "table" and #ids or 0)
        end)
        questFrame:RegisterEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
        local called, err = lfgCall("Search", category, 0, 0, nil, false, nil, info.activityIDs)
        log(called and "INFO" or "FAIL", "questlist seen: Search(category %s, %s) -> %s", show(category),
            dumpTable(info.activityIDs), called and "called" or show(err))
    end,
    remove = function()
        local ok, err = lfgCall("RemoveListing")
        log("INFO", "questlist remove: RemoveListing -> %s", ok and "called" or show(err))
    end,
}

function Extra.questList(rest)
    local step, more = (rest or ""):match("^(%S*)%s*(.-)$")
    step = (step or ""):lower()
    if QUEST_STEPS[step] then
        QUEST_STEPS[step](more or "")
        return
    end
    log("INFO", "questlist steps: check, try [questID] [dungeon] [noquest], seen, remove")
end
end

-- Which quests WoW tags Elite or Group (C_QuestLog.GetQuestTagInfo), for the
-- quests tools/groupquests.py lists (QuestTagIds.lua). WoW answers nil for a
-- quest it has not loaded yet as well as for one without a tag: those are
-- asked to load (RequestLoadQuestByID) and asked again, three times at most.
-- In a block of its own: the main chunk is at Lua's 200 locals.
do
local probeSpace = select(2, ...)
local questTagsRunning = false

function Extra.questTags()
    local ids = probeSpace.questTagIds or {}
    local getTag = resolve("C_QuestLog.GetQuestTagInfo")
    local request = resolve("C_QuestLog.RequestLoadQuestByID")
    local suggested = resolve("C_QuestLog.GetSuggestedGroupSize")
    if type(getTag) ~= "function" then
        store("FAIL", "questtags: C_QuestLog.GetQuestTagInfo is missing")
        return
    end
    if questTagsRunning then
        log("WARN", "questtags: already running")
        return
    end
    db.questTags = db.questTags or {}
    local queue, tries = {}, {}
    for _, id in ipairs(ids) do
        if db.questTags[id] == nil then
            queue[#queue + 1] = id
        end
    end
    store("INFO", "questtags: %d of %d quests to ask (RequestLoadQuestByID %s, GetSuggestedGroupSize %s)",
        #queue, #ids, type(request) == "function" and "yes" or "no", type(suggested) == "function" and "yes" or "no")
    questTagsRunning = true
    local tagged, untagged, done, steps = 0, 0, 0, 0
    local function step()
        local retry = {}
        for _ = 1, math.min(60, #queue) do
            local id = table.remove(queue, 1)
            local ok, info = pcall(getTag, id)
            if ok and type(info) == "table" and info.tagID then
                local size
                if type(suggested) == "function" then
                    local sizeOk, value = pcall(suggested, id)
                    size = sizeOk and tonumber(value) or nil
                end
                db.questTags[id] = { info.tagID, info.tagName, size }
                tagged = tagged + 1
                done = done + 1
            elseif (tries[id] or 0) >= 3 then
                db.questTags[id] = false
                untagged = untagged + 1
                done = done + 1
            else
                tries[id] = (tries[id] or 0) + 1
                if type(request) == "function" then
                    pcall(request, id)
                end
                retry[#retry + 1] = id
            end
        end
        for _, id in ipairs(retry) do
            queue[#queue + 1] = id
        end
        steps = steps + 1
        if steps % 20 == 0 then
            log("INFO", "questtags: %d done, %d left", done, #queue)
        end
        if #queue > 0 then
            C_Timer.After(0.5, step)
        else
            questTagsRunning = false
            store("PASS", "questtags: done, %d tagged, %d without a tag. Type /reload to save.", tagged, untagged)
        end
    end
    step()
end
end

local COMMANDS = {
    { "all", "run info, api, join, chan, whisper, big, ping and popup", cmdAll },
    { "info", "build, names, time, lockdown, group state", cmdInfo },
    { "api", "check which API functions exist", cmdApi },
    { "join", "[name] join and hide the probe channel", cmdJoin },
    { "leave", "leave the probe channel", cmdLeave },
    { "chan", "[text] addon message to the channel", cmdChannel },
    { "whisper", "[Name] [text] addon whisper (default: yourself)", cmdWhisper },
    { "party", "addon message to PARTY", cmdParty },
    { "ping", "PING on the channel, other probes answer by whisper", cmdPing },
    { "big", "255 and 256 byte addon whispers to yourself", cmdBig },
    { "burst", "[n] send n messages at once (throttle test, default 30)", cmdBurst },
    { "invite", "<Name> invite now (slash command = hardware event)", function(rest) cmdInvite(rest, 0) end },
    { "invitelater", "<Name> [s] invite from a timer (no hardware event)", function(rest) cmdInvite(rest, 3) end },
    { "tell", "<Name>[: text] plain chat whisper from a timer", cmdTell },
    { "popup", "[Name] proposal popup from a timer; Accept invites Name", cmdPopup },
    { "lfg", "info | search | searchlater | results  WoW group finder checks", cmdLfg },
    { "lfgapi", "[plain|heal|dps|tank|quest [id]|members|twice|gap] Group Finder functions, test searches",
        cmdLfgApi },
    { "quests", "quest log details (group size, elite, objectives) and Group Finder categories", cmdQuests },
    { "spec", "how the client tells your specialization (specs, talent trees)", cmdSpec },
    { "talents", "dump the talent tree: nodes, points spent, positions", cmdTalents },
    { "inspect", "[unit] read another player's talents and item level (default: target, else party1)", cmdInspect },
    { "clicksearch", "[off] test Group Finder searches from mouse clicks and scrolls in the world", cmdClickSearch },
    { "loadscreens", "[page] show the loading screens (classic by name, Forever's by file id)", cmdLoadScreens },
    { "images", "[page] show the dungeon background pictures the client has", cmdImages },
    { "zonelevels", "level ranges of the Quests & Zones activities", cmdZoneLevels },
    { "dropdown", "show the dropdown styles this client has", cmdDropdown },
    { "chatfilter", "check that our own outgoing whispers can be hidden from chat", cmdChatFilter },
    { "classart", "[class] show the class art this client has (talent backgrounds, icons, atlases)", cmdClassArt },
    { "specart", "check the retail spec art atlases for every class", cmdSpecArt },
    { "raceart", "your race: race atlases and files, and your own 3D model at role tile size", cmdRaceArt },
    { "finderart", "the art of the Group Finder's category buttons (open the Group Finder first)", cmdFinderArt },
    { "pvp", "battlegrounds: functions, the battlegrounds and the Group Finder's battleground activities", cmdPvp },
    { "mask", "draw art with rounded-corner mask candidates, to see which one fits the frames", cmdMask },
    { "scrollbar", "draw WoW's scroll bar templates, to see which one Who is looking can use", Extra.scrollbar },
    { "bosses", "inside a dungeon: which bosses the client says are already down", Extra.bosses },
    { "zones", "every zone, where it lies, nearest zones to some dungeons, Group Finder zone names", Extra.zones },
    { "zonegraph", "which zones border each other (from a grid over each continent), rings around dungeons",
        Extra.zoneGraph },
    { "invitewatch", "[minutes] what becomes of party invites: messages, events, party size (default 5 min)",
        Extra.inviteWatch },
    { "ubrs", "Upper Blackrock Spire: where you are (raid or party), its Group Finder listings and places per role",
        Extra.ubrs },
    { "raid", "as party leader outside an instance: turn the party into a raid and back, from a timer", cmdRaid },
    { "raids", "the raids in the Group Finder: categories, activities, sizes, and who lists for them now",
        Extra.raids },
    { "lfgchat", "[minutes | off | join | leave] keep WoW's LookingForGroup chat posts (default 30 min) in "
        .. "ForeverGroupsProbeDB.lfgchat; join / leave: be in it without a chat tab showing it", Extra.lfgChatCmd },
    { "raidapi", "[try] raid functions, roster, loot and lockouts; try: as raid leader, subgroup, loot, marker, "
        .. "assistant and ready check from timers, then undone", Extra.raidApi },
    { "setrole", "[tank|heal|dps] [party2] [now] as leader: set party1's role from a timer in 3 s (now: at once), "
        .. "to see if WoW takes it in combat", Extra.setRole },
    { "rescind", "[Name] [expire] invite your target (or Name), take it back on a key press after 5 s", cmdRescind },
    { "autoaccept", "[off] accept the next party invite by itself, without a click (10 min)", cmdAutoAccept },
    { "sharequest", "[later] share the first shareable quest with the party (later: from a timer, no click)",
        cmdShareQuest },
    { "languages", "[own | ru | all] game language, Group Finder language filter, class from a whisper's GUID",
        function(rest) languageProbe.cmd(rest) end },
    { "listnote", "[try | remove] how a note gets on our Group Finder listing (watch WoW's window, or try)",
        cmdListNote },
    { "notescan", "how WoW's own Group Finder passes a listing note (open the Group Finder first)",
        Extra.listNoteScan },
    { "notecomment", "set the note of our listing with SetLFGComment (after /fgp listnote try)",
        Extra.listNoteComment },
    { "questlist", "<check | try [questID] [dungeon] [noquest] | seen | remove> a quest (questID) on our own listing",
        Extra.questList },
    { "notebox", "<check | try | update | embed [off] | seen | remove> does a note typed in WoW's own box go on our "
        .. "listing", Extra.noteBox },
    { "notefill", "<check | history [text] | watch [off] | swap [text]> ways to get text into WoW's note box",
        Extra.noteFill },
    { "noteread", "can an addon read other players' listing notes (browse a category with notes first)",
        Extra.noteRead },
    { "questtags", "which quests WoW tags Elite or Group (for tools/groupquests.py; then /reload)",
        Extra.questTags },
    { "channels", "[name] member count of every joined channel (with a name: join it for the check)", cmdChannels },
    { "chanlock", "<step> lock a test channel with a password or ban, with two players (no step: the steps)",
        Extra.chanLock },
    { "club", "<step> can a community carry addon messages (make one with J first; no step: the steps)",
        Extra.club },
    { "chanwatch", "[hours] [channel] follow a channel's owner, password and bans (ForeverGroupsNet, 72 h; off)",
        Extra.chanWatch },
    { "realm", "every realm, region, server and shard function and what the getters return", Extra.realm },
    { "gears", "[red | off] the gear icons this client has (red: WoW's red buttons, with a gear on them)",
        Extra.gears },
    { "questdata", "[wp [map x y] | wp off] completed quests, quest titles by id, quest-giver maps; wp: a waypoint",
        Extra.questData },
    { "bossart", "[show <dungeon> | off] the Adventure Guide's boss portraits per dungeon; show: a test window",
        Extra.bossArt },
    { "font", "[off] whether the window's own font (CreateFont + FRIZQT__) shows Cyrillic names", Extra.font },
    { "menu", "[off] how WoW's own dropdown menu can be scaled (opens a test menu)", function(rest)
        if rest == "off" then Extra.menuOff() else Extra.menu() end
    end },
    { "screen", "how big UIParent, the screen and the Forever Groups / LFG Forever windows are", Extra.screen },
    { "circle", "[off] which round mask draws a sharp edge (three test discs)", Extra.circle },
    { "loadscreens", "[from | next | off] 40 loading screens by file id, to find a raid's picture",
        Extra.loadscreens },
    { "log", "[n] print the last n stored log lines", cmdLog },
    { "clear", "clear the stored log", cmdClear },
}

local function cmdHelp()
    print("|cffa0c8ffForever Groups Probe|r commands (results are saved in ForeverGroupsProbeDB):")
    for _, command in ipairs(COMMANDS) do
        print(string.format("  /fgp %s - %s", command[1], command[2]))
    end
end

SLASH_FOREVERGROUPSPROBE1 = "/fgp"
SLASH_FOREVERGROUPSPROBE2 = "/dqp"
SlashCmdList.FOREVERGROUPSPROBE = function(input)
    local name, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
    name = (name or ""):lower()
    for _, command in ipairs(COMMANDS) do
        if command[1] == name then
            store("CMD", "/fgp %s %s", name, rest)
            command[3](rest)
            return
        end
    end
    cmdHelp()
end

local function scheduleRecvSummary()
    if recvSummaryScheduled then
        return
    end
    recvSummaryScheduled = true
    C_Timer.After(4, function()
        recvSummaryScheduled = false
        local parts = {}
        for key, count in pairs(recvCounts) do
            parts[#parts + 1] = key .. "=" .. count
        end
        recvCounts = {}
        log("RECV", "burst received: %s", table.concat(parts, ", "))
    end)
end

local function onAddonMessage(event, prefix, text, chatType, sender, target, zoneChannelID, localID, chanName)
    if prefix ~= PREFIX then
        return
    end
    if isSecret(text) or isSecret(sender) then
        log("WARN", "%s: payload or sender is a secret value (chatType=%s)", event, show(chatType))
        return
    end
    local kind, arg = strsplit("|", text)
    if kind == "BURST" then
        local key = event .. ":" .. tostring(chatType)
        recvCounts[key] = (recvCounts[key] or 0) + 1
        scheduleRecvSummary()
        return
    end
    log("RECV", "%s %s from %s (me=%s) target=%s zone=%s local=%s chan=%s: %s (%d bytes)",
        event, show(chatType), show(sender), tostring(isMe(sender)), show(target), show(zoneChannelID),
        show(localID), show(chanName), show(kind == "BIG" and "BIG|..." or text), #text)
    if kind == "PING" and not isMe(sender) then
        sendAddon("PONG|" .. tostring(arg), "WHISPER", sender)
    elseif kind == "PONG" then
        local sentAt = pendingPings[arg]
        if sentAt then
            log("PASS", "ping: PONG %s from %s, round trip %.0f ms", arg, sender, (GetTime() - sentAt) * 1000)
        end
    end
end

local function onLoaded(_, name)
    if name ~= ADDON_NAME then
        return
    end
    ForeverGroupsProbeDB = ForeverGroupsProbeDB or {}
    db = ForeverGroupsProbeDB
    db.lines = db.lines or {}
    store("INFO", "==== session start, build: %s ====", showAll(GetBuildInfo()))
    local ok, ret = pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
    store(ok and "INFO" or "FAIL", "RegisterAddonMessagePrefix('%s') -> %s", PREFIX, ok and showAll(ret) or show(ret))
end

local function onLogin()
    log("INFO", "loaded. Type /fgp help, or /fgp all for the standard checks")
    Extra.watchStart()
end

local function onChannelNotice(event, text, _, _, channelString, _, _, _, _, baseName)
    local ours = type(baseName) == "string" and not isSecret(baseName) and baseName:lower() == channelName:lower()
    local unusual = type(text) == "string" and not isSecret(text) and not ROUTINE_NOTICES[text]
    if ours or unusual or watchingChannels() then
        log("EVENT", "%s %s %s", event, show(text), show(channelString))
    end
end

local function onActionBlocked(event, addon, func)
    if raidTest then
        raidTest.blocked = tostring(func)
    end
    if autoAccept.pending then
        log("FAIL", "autoaccept: blocked (%s)", show(func))
    end
    if keySearch and keySearch.pending then
        keySearch.pending = false
        keySearch.blocked = keySearch.blocked + 1
    end
    if clickSearch.pending then
        clickResult(clickSearch.pending, "blocked")
        log("FAIL", "clicksearch: %s blocked", clickSearch.pending)
        clickSearch.pending = nil
    end
    log("FAIL", "%s addon=%s function=%s", event, show(addon), show(func))
end

-- Which window WoW shows for an invite (the plain popup, or one asking for
-- a role), the event's extra values, and the role functions there are.
local function describeInvitePopups(when)
    local popup = LFGInvitePopup
    local plain = type(StaticPopup_Visible) == "function" and StaticPopup_Visible("PARTY_INVITE")
    log("RECV", "invite %s: StaticPopup PARTY_INVITE=%s LFGInvitePopup=%s shown=%s", when, show(plain),
        type(popup), show(type(popup) == "table" and popup.IsShown and popup:IsShown()))
    if type(popup) == "table" and popup.GetChildren then
        for i, child in ipairs({ popup:GetChildren() }) do
            local name = child.GetName and child:GetName()
            local checked = child.checkButton and child.checkButton.GetChecked and child.checkButton:GetChecked()
            store("RECV", "LFGInvitePopup child %d: %s shown=%s checked=%s", i, show(name),
                show(child.IsShown and child:IsShown()), show(checked))
        end
    end
end

local function onInviteRequest(event, inviter, ...)
    log("RECV", "%s from %s, extra: %s", event, show(inviter), showAll(...))
    log("RECV", "role functions: SetLFGRoles=%s GetLFGRoles=%s UnitSetRole=%s LFGInvitePopup_Show=%s "
        .. "LFGInvitePopupAccept_OnClick=%s StaticPopupSpecial_Hide=%s", type(SetLFGRoles), type(GetLFGRoles),
        type(UnitSetRole), type(LFGInvitePopup_Show), type(LFGInvitePopupAccept_OnClick),
        type(StaticPopupSpecial_Hide))
    if type(GetLFGRoles) == "function" then
        log("RECV", "GetLFGRoles(): %s", showAll(pcall(GetLFGRoles)))
    end
    C_Timer.After(0.3, function()
        describeInvitePopups("after 0.3 s")
    end)
    tryAutoAccept(inviter)
end

local function onRoleEvent(event, ...)
    log("RECV", "%s: %s; my role %s", event, showAll(...), show(UnitGroupRolesAssigned("player")))
end

-- For 20 s after loading: the player's role as WoW tells it, and the role
-- the party frames show for the player, written down whenever either
-- changes, with the time to a tenth of a second.
local ROLE_WATCH_SECONDS = 20
local roleWatchStart = GetTime()
local lastRoleWatch

local function shownRole()
    local parts = {}
    for _, prefix in ipairs({ "CompactPartyFrameMember", "CompactRaidFrame" }) do
        for i = 1, 5 do
            local frame = _G[prefix .. i]
            local unit = frame and frame.unit
            if unit and UnitExists(unit) and UnitIsUnit(unit, "player") then
                local icon = frame.roleIcon
                local atlas = icon and icon.GetAtlas and icon:GetAtlas()
                local coords = icon and icon.GetTexCoord and table.concat({ icon:GetTexCoord() }, ",")
                parts[#parts + 1] = string.format("%s%d shown=%s atlas=%s coords=%s", prefix, i,
                    show(icon and icon:IsShown()), show(atlas), show(coords))
            end
        end
    end
    return #parts > 0 and table.concat(parts, "; ") or "no party frame for the player"
end

local roleWatch = CreateFrame("Frame")
roleWatch:SetScript("OnUpdate", function(self)
    local elapsed = GetTime() - roleWatchStart
    if elapsed > ROLE_WATCH_SECONDS then
        self:SetScript("OnUpdate", nil)
        store("INFO", "rolewatch: done after %d s", ROLE_WATCH_SECONDS)
        return
    end
    local now = string.format("role=%s ingroup=%s | %s", show(UnitGroupRolesAssigned("player")), show(IsInGroup()),
        shownRole())
    if now ~= lastRoleWatch then
        lastRoleWatch = now
        store("RECV", "rolewatch +%.1fs: %s", elapsed, now)
    end
end)

-- Who sets a role: every call of a role function, with the code that made
-- it (the Lua stack without this hook), for the whole session.
local function hookRoleSetter(path)
    local parent, key = path:match("^(.-)%.?([^%.]+)$")
    local owner = parent ~= "" and resolve(parent) or _G
    if type(owner) ~= "table" or type(owner[key]) ~= "function" or type(hooksecurefunc) ~= "function" then
        return
    end
    hooksecurefunc(owner, key, function(...)
        local stack = type(debugstack) == "function" and debugstack(2, 8, 0) or "no debugstack"
        stack = stack:gsub("\n", " <- ")
        store("RECV", "rolewatch +%.1fs: %s(%s) from %s", GetTime() - roleWatchStart, path, showAll(...), stack)
    end)
end

for _, path in ipairs({ "UnitSetRole", "SetLFGRoles", "C_LFGList.SetRoles", "C_PartyInfo.SetRole",
    "SetPVPRoles", "C_LFGList.SetRole" }) do
    hookRoleSetter(path)
end

local function onRoleChanged(event, ...)
    store("RECV", "rolewatch +%.1fs: %s %s; my role %s", GetTime() - roleWatchStart, event, showAll(...),
        show(UnitGroupRolesAssigned("player")))
end

local function onRoster()
    local size = GetNumGroupMembers()
    if size ~= lastGroupSize then
        lastGroupSize = size
        log("EVENT", "GROUP_ROSTER_UPDATE: %s members, leader=%s", show(size), show(UnitIsGroupLeader("player")))
    end
end

local function onSystem(_, text)
    if GetTime() <= watchSystemUntil then
        log("EVENT", "system: %s", show(text))
    end
end

local function onCombat(event)
    local lockdown = resolve("C_ChatInfo.InChatMessagingLockdown")
    log("EVENT", "%s, InChatMessagingLockdown=%s", event,
        type(lockdown) == "function" and showAll(lockdown()) or "missing")
end

local handlers = {
    ADDON_LOADED = onLoaded,
    PLAYER_LOGIN = onLogin,
    CHAT_MSG_ADDON = onAddonMessage,
    CHAT_MSG_ADDON_LOGGED = onAddonMessage,
    CHAT_MSG_CHANNEL_NOTICE = onChannelNotice,
    CHAT_MSG_CHANNEL_NOTICE_USER = onChannelNotice,
    CHAT_MSG_CHANNEL_LIST = onChannelList,
    CHANNEL_COUNT_UPDATE = onChannelCount,
    CHANNEL_ROSTER_UPDATE = onChannelCount,
    ADDON_ACTION_BLOCKED = onActionBlocked,
    ADDON_ACTION_FORBIDDEN = onActionBlocked,
    PARTY_INVITE_REQUEST = onInviteRequest,
    ROLE_POLL_BEGIN = onRoleEvent,
    LFG_ROLE_CHECK_SHOW = onRoleEvent,
    PLAYER_ROLES_ASSIGNED = onRoleEvent,
    ROLE_CHANGED_INFORM = onRoleChanged,
    GROUP_ROSTER_UPDATE = onRoster,
    CHAT_MSG_SYSTEM = onSystem,
    CHAT_MSG_WHISPER = function(_, ...)
        languageProbe.onWhisper(...)
    end,
    PLAYER_REGEN_DISABLED = onCombat,
    PLAYER_REGEN_ENABLED = onCombat,
    LFG_LIST_SEARCH_RESULTS_RECEIVED = onLfgResults,
    LFG_LIST_SEARCH_FAILED = onLfgFailed,
    LFG_LIST_APPLICATION_STATUS_UPDATED = onApplicationStatus,
    LFG_LIST_ACTIVE_ENTRY_UPDATE = onApplicationStatus,
    INSPECT_READY = onInspectReady,
    BATTLEFIELDS_SHOW = onBattlefieldsShow,
    BATTLEFIELDS_CLOSED = onBattlefieldsShow,
    PVPQUEUE_ANYWHERE_SHOW = onBattlefieldsShow,
    UPDATE_BATTLEFIELD_STATUS = onBattlefieldStatus,
}

local eventFrame = CreateFrame("Frame")
eventFrame:SetScript("OnEvent", function(_, event, ...)
    local handler = handlers[event]
    if handler then
        handler(event, ...)
    end
end)
for event in pairs(handlers) do
    if not pcall(eventFrame.RegisterEvent, eventFrame, event) then
        unknownEvents[#unknownEvents + 1] = event
    end
end
