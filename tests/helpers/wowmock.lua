local World = {}
World.__index = World

local ADDON = "ForeverGroups"
local SERVER_TIME_BASE = 1794387000
local STEP = 0.1

local function tocVersion()
    for line in io.lines(ADDON .. ".toc") do
        local version = line:match("^## Version: (%S+)")
        if version then
            return version
        end
    end
end

local function tocFiles()
    local files = {}
    for line in io.lines(ADDON .. ".toc") do
        if line:match("%.lua$") then
            files[#files + 1] = (line:gsub("\\", "/"))
        end
    end
    return files
end

-- A value WoW hides during chat-messaging lockdown (Midnight's secret
-- values): using it (compare, concatenate, index) raises an error, as in
-- the game. Group Finder results are secret while client.lockdown is set.
World.SECRET = setmetatable({}, {
    __tostring = function()
        error("attempt to perform string conversion on a secret string value", 2)
    end,
    __index = function()
        error("attempt to index a secret value", 2)
    end,
    __lt = function()
        error("attempt to compare a secret value", 2)
    end,
    __le = function()
        error("attempt to compare a secret value", 2)
    end,
    __concat = function()
        error("attempt to concatenate a secret value", 2)
    end,
})

local function secretCopy(fields)
    local copy = {}
    for key in pairs(fields) do
        copy[key] = World.SECRET
    end
    return copy
end

-- The "Quests & Zones" activities of the Group Finder in the tests.
World.ZONE_ACTIVITIES = { [9001] = "Elwynn Forest", [9002] = "Westfall", [9003] = "Stranglethorn Vale" }
World.ZONE_LEVELS = { [9001] = { 1, 14 }, [9002] = { 8, 24 }, [9003] = { 28, 50 } }

-- As in Forever: an activity per battleground and level bracket.
World.BATTLEGROUND_ACTIVITIES = {
    [919] = { map = 489, levels = { 10, 19 } },
    [920] = { map = 489, levels = { 20, 29 } },
    [926] = { map = 529, levels = { 20, 29 } },
}

-- Forever's raids as the Group Finder lists them since they opened
-- (/fgp raids, 2026-12-10): not in the client before. A test sets
-- world.raidActivities to these to have them.
World.RAID_ACTIVITIES = {
    [1988] = { name = "The Barrow Deeps", size = 10, category = 114 },
    [1987] = { name = "Hyjal Summit", size = 20, category = 114 },
    [838] = { name = "Onyxia's Lair", size = 40, category = 114 },
}

World.QUEST_TAG_NAMES = { [1] = "Elite", [41] = "PvP", [81] = "Dungeon" }

World.QUEST_TITLES = { [101] = "Red Silk Bandanas", [102] = "Oh Brother...", [103] = "The Defias Brotherhood" }

-- Level ranges WoW's Group Finder gives in the tests, per activity id.
World.ACTIVITY_LEVELS = {
    [798] = { 13, 18 }, [1984] = { 13, 20 }, [1982] = { 15, 22 }, [796] = { 15, 24 }, [799] = { 17, 26 },
    [800] = { 20, 30 }, [801] = { 24, 32 }, [1981] = { 26, 33 }, [1983] = { 28, 33 }, [803] = { 29, 38 },
    [804] = { 29, 38 }, [805] = { 30, 38 }, [829] = { 33, 41 }, [827] = { 34, 42 }, [1985] = { 35, 40 },
    [828] = { 36, 45 }, [806] = { 37, 46 }, [807] = { 38, 48 }, [1986] = { 40, 45 }, [808] = { 43, 50 },
    [809] = { 45, 52 }, [1980] = { 48, 53 }, [810] = { 49, 56 }, [811] = { 52, 60 }, [1979] = { 55, 60 },
    [813] = { 55, 60 }, [812] = { 55, 60 }, [837] = { 55, 60 }, [815] = { 57, 60 }, [814] = { 57, 60 },
    [797] = { 58, 60 }, [1978] = { 58, 60 }, [816] = { 58, 60 }, [1603] = { 58, 60 },
}

function World.new()
    return setmetatable({ time = 0, timers = {}, clients = {}, inbox = {}, channelIds = {}, channelStates = {},
        listings = {} }, World)
end

-- A custom channel as the server keeps it: members in join order, the owner,
-- the password, bans and moderators. Gone with its last member. shard: a
-- client's shard (client.shard); WoW gives each its own channel of a name.
function World:channel(name, shard)
    local key = string.lower(name) .. "@" .. tostring(shard or "")
    self.channelStates[key] = self.channelStates[key] or { members = {}, bans = {}, moderators = {} }
    return self.channelStates[key]
end

-- A CHAT_MSG_CHANNEL_NOTICE(_USER) as WoW sends it, to these clients.
function World:channelNotice(clients, event, name, code, player, player2)
    local id = self.channelIds[name] or 0
    for _, client in ipairs(clients) do
        self.inbox[#self.inbox + 1] = { to = client, event = event, args = { code, player or "", "",
            id .. ". " .. name, player2 or "", "", 0, id, name, 0, 0, nil, n = 12 } }
    end
end

-- Someone outside the test's clients (not in the channel's member list)
-- changes its password, bans, or makes a moderator; every member hears it.
function World:foreignPassword(name, password, by)
    local state = self:channel(name)
    state.password = password
    self:channelNotice(state.members, "CHAT_MSG_CHANNEL_NOTICE_USER", name, "PASSWORD_CHANGED", by)
end

function World:foreignBan(name, target, by)
    self:channel(name).bans[target] = true
    self:channelNotice(self:channel(name).members, "CHAT_MSG_CHANNEL_NOTICE_USER", name, "PLAYER_BANNED", target, by)
end

-- WoW names the new moderator by the first name only.
function World:foreignModerator(name, target)
    self:channel(name).moderators[target] = true
    self:channelNotice(self:channel(name).members, "CHAT_MSG_CHANNEL_NOTICE_USER", name, "SET_MODERATOR",
        (string.match(target, "^(%S+)")))
end

-- Enum.LFGEntryGeneralPlaystyle values, deliberately unlike Forever Groups's
-- own ids so a missing translation shows.
World.PLAYSTYLE = { Learning = 11, FunRelaxed = 12, FunSerious = 13, Expert = 14 }

-- A solo player in WoW's Group Finder. roles: "TD" etc.; playstyle: a key
-- of World.PLAYSTYLE. Forever reports assignedRole DAMAGER for nearly every
-- solo lister, whatever roles they ticked (measured 2026-11-30).
function World:list(name, roles, activity, level, age, playstyle)
    local lfgRoles = {
        TANK = roles:find("T") ~= nil, HEALER = roles:find("H") ~= nil, DAMAGER = roles:find("D") ~= nil,
    }
    self.listings[#self.listings + 1] = {
        id = #self.listings + 1, leaderName = name, numMembers = 1, activityIDs = { activity or 799 },
        age = age or 60, level = level or 20, lfgRoles = lfgRoles, generalPlaystyle = World.PLAYSTYLE[playstyle],
        assignedRole = "DAMAGER",
    }
end

-- A group in WoW's Group Finder. remaining: { T = 0, H = 1, D = 1 }.
function World:listGroup(leader, activity, remaining, age, playstyle)
    local open = remaining.T + remaining.H + remaining.D
    self.listings[#self.listings + 1] = {
        id = #self.listings + 1, leaderName = leader, numMembers = 5 - open, activityIDs = { activity or 799 },
        age = age or 60, level = 20, lfgRoles = { TANK = true }, assignedRole = "TANK", remaining = remaining,
        generalPlaystyle = World.PLAYSTYLE[playstyle],
    }
    return #self.listings
end

function World:serverTime()
    return SERVER_TIME_BASE + math.floor(self.time)
end

function World:schedule(client, delay, fn, interval)
    self.timers[#self.timers + 1] = { client = client, at = self.time + delay, fn = fn, interval = interval }
end

function World:deliver()
    while #self.inbox > 0 do
        local msg = table.remove(self.inbox, 1)
        if msg.to.online then
            msg.to:fire(msg.event, unpack(msg.args, 1, msg.args.n))
        end
    end
end

function World:advance(seconds)
    local target = self.time + seconds
    while self.time < target - 1e-9 do
        self.time = self.time + STEP
        local due = {}
        for i = #self.timers, 1, -1 do
            local timer = self.timers[i]
            if timer.at <= self.time + 1e-9 then
                table.remove(self.timers, i)
                due[#due + 1] = timer
            end
        end
        table.sort(due, function(a, b)
            return a.at < b.at
        end)
        for _, timer in ipairs(due) do
            if timer.client.online then
                timer.fn()
                if timer.interval then
                    self:schedule(timer.client, timer.interval, timer.fn, timer.interval)
                end
            end
            self:deliver()
        end
    end
end

local function inParty(a, b)
    for _, name in ipairs(a.party) do
        if name == b.name then
            return true
        end
    end
    return false
end

function World:route(from, prefix, text, chatType, target)
    assert(#text <= 255, "addon message over 255 bytes: " .. text)
    if chatType == "PARTY" or chatType == "RAID" then
        for _, client in ipairs(self.clients) do
            if client.online and (client == from or inParty(from, client) or inParty(client, from)) then
                self.inbox[#self.inbox + 1] = {
                    to = client, event = "CHAT_MSG_ADDON", args = { prefix, text, chatType, from.name, n = 4 },
                }
            end
        end
        return
    end
    if chatType ~= "CHANNEL" then
        return
    end
    local channelName
    for name, id in pairs(from.channels) do
        if tostring(id) == tostring(target) then
            channelName = name
        end
    end
    assert(channelName, "sent to a channel the client is not in")
    -- client.channelDead: WoW moved the client to another server; the channel
    -- delivers nothing to or from it, not even its own messages.
    if from.channelDead then
        return
    end
    for _, client in ipairs(self.clients) do
        if client.online and client.channels[channelName] and client.shard == from.shard
            and not client.channelDead then
            self.inbox[#self.inbox + 1] = {
                to = client, event = "CHAT_MSG_ADDON",
                args = { prefix, text, "CHANNEL", from.name, "", 0, client.channels[channelName], channelName, 0,
                    n = 9 },
            }
        end
    end
end

function World:findClient(name)
    for _, client in ipairs(self.clients) do
        if client.name == name and client.online then
            return client
        end
    end
end

local Client = {}
Client.__index = Client

function Client:fire(event, ...)
    if event == "PARTY_INVITE_REQUEST" then
        self.lastInviter = ...
    end
    for _, frame in ipairs(self.frames) do
        if frame.events[event] and frame.scripts.OnEvent then
            frame.scripts.OnEvent(frame, event, ...)
        end
    end
end

local function isVisible(widget)
    while widget do
        if not widget.shown then
            return false
        end
        widget = widget.parent
    end
    return true
end

local function isInside(widget, root)
    while widget do
        if widget == root then
            return true
        end
        widget = widget.parent
    end
    return false
end

function Client:find(kind, text, root)
    for _, widget in ipairs(self.widgets) do
        if widget.kind == kind and isVisible(widget) and (not root or isInside(widget, root)) then
            local label = widget.label and widget.label.text or widget.text or widget.iconLabel
            if label == text then
                return widget
            end
        end
    end
    return nil
end

-- The shown group card in Who is looking whose leader is leader (and whose
-- "+N" is extra, when given).
function Client:groupCard(leader, extra)
    for _, widget in ipairs(self.widgets) do
        local card = widget.parent
        if widget.kind == "FontString" and widget.text == leader and card and card.extra and card.leader == widget
            and isVisible(widget) and (not extra or card.extra.text.text == extra) then
            return card
        end
    end
    return nil
end

-- The party row in the main window for a member (not the group slot).
function Client:findRow(name)
    for _, widget in ipairs(self.widgets) do
        if widget.kind == "FontString" and widget.text == name and widget.parent and widget.parent.partyRow
            and isVisible(widget) then
            return widget.parent
        end
    end
    error(self.name .. ": no party row for " .. name)
end

-- The roles of the open places in the proposal popup, top to bottom ("HDD").
function Client:openPlaces()
    local places = {}
    for _, widget in ipairs(self.widgets) do
        if widget.openRole and isVisible(widget) then
            places[#places + 1] = { role = widget.openRole, y = widget.point and widget.point[3] or 0 }
        end
    end
    table.sort(places, function(a, b)
        return a.y > b.y
    end)
    local letters = ""
    for _, place in ipairs(places) do
        letters = letters .. place.role
    end
    return letters
end

-- A player's name as shown: whole on one line, or on a group card first
-- name and the rest on two lines (card.lastName).
function Client:findName(name)
    local first, rest = string.match(name, "^(%S+)%s+(.+)$")
    for _, widget in ipairs(self.widgets) do
        if widget.kind == "FontString" and isVisible(widget) then
            local card = widget.parent
            if widget.text == name then
                return widget
            elseif first and widget.text == first and card and card.lastName and card.lines[1] == widget
                and card.lastName.text == rest and isVisible(card.lastName) then
                return widget
            end
        end
    end
    return nil
end

function Client:findText(pattern)
    for _, widget in ipairs(self.widgets) do
        -- As on screen: colour codes are not part of what the player reads.
        local text = widget.kind == "FontString" and widget.text
            and string.gsub(string.gsub(widget.text, "|c%x%x%x%x%x%x%x%x", ""), "|r", "")
        if text and isVisible(widget) and text:find(pattern) then
            return widget
        end
    end
    return nil
end

function Client:click(kind, text, root)
    local widget = assert(self:find(kind, text, root), self.name .. ": no visible " .. kind .. " '" .. text .. "'")
    assert(widget.enabled, self.name .. ": " .. kind .. " '" .. text .. "' is disabled")
    if kind == "CheckButton" then
        widget.checked = not widget.checked
    end
    self.inClick = true
    self.inputs = (self.inputs or 0) + 1
    self.clickSearched = false
    widget.scripts.OnClick(widget)
    self.inClick = false
end

-- The text of a menu entry without colour codes and icon markup.
local function plainText(text)
    text = string.gsub(text, "|c%x%x%x%x%x%x%x%x", "")
    text = string.gsub(text, "|r", "")
    text = string.gsub(text, "|A.-|a", "")
    text = string.gsub(text, "|T.-|t", "")
    return (string.gsub(text, "^%s+", ""))
end

-- The radios, checks, titles and buttons of a WoW dropdown menu (SetupMenu),
-- as WoW builds them on opening: { text, selected, pick(), tooltip lines };
-- text without colour codes and icons. An entry of a submenu has `menu`, the
-- text of the button it hangs under.
function Client:dropdownItems(button)
    local items = {}
    local function newRoot(menu)
        local root = {}
        function root.CreateCheckbox(_, text, isSelected, setSelected, data)
            local item = { text = plainText(text), selected = isSelected(data) and true or false, check = true,
                menu = menu }
            item.pick = function()
                setSelected(data)
            end
            items[#items + 1] = item
            return { AddInitializer = function(_, fn)
                fn({
                    fontString = {
                        SetFontObject = function(_, font) item.font = font end,
                        SetTextColor = function(_, ...) item.color = { ... } end,
                        ClearAllPoints = function() end,
                        SetPoint = function(_, ...) item.textPoint = { ... } end,
                    },
                    leftTexture1 = { Hide = function() item.boxHidden = true end },
                    leftTexture2 = item.selected and { Hide = function() item.tickHidden = true end } or nil,
                })
            end }
        end
        function root.CreateRadio(_, text, isSelected, setSelected, data)
            local item = { text = text, selected = isSelected(data) and true or false, menu = menu }
            item.pick = function()
                setSelected(data)
            end
            items[#items + 1] = item
            return { SetTooltip = function(_, fn)
                local lines = {}
                local tooltip = {
                    SetText = function(_, line) lines[#lines + 1] = line end,
                    AddLine = function(_, line) lines[#lines + 1] = line end,
                }
                fn(tooltip)
                item.tooltip = lines
            end }
        end
        function root.CreateTitle(_, text)
            local item = { text = plainText(text), title = true, menu = menu }
            items[#items + 1] = item
            return { AddInitializer = function(_, fn)
                local label = { SetFontObject = function(_, font) item.font = font end }
                fn({ fontString = label })
            end }
        end
        function root.CreateSpacer(_, extent)
            items[#items + 1] = { spacer = extent, menu = menu }
        end
        function root.CreateDivider()
            items[#items + 1] = { divider = true, menu = menu }
        end
        function root.CreateButton(_, text, fn)
            local item = { text = plainText(text), button = true, enabled = true, menu = menu }
            item.pick = function()
                if fn then
                    fn()
                end
            end
            items[#items + 1] = item
            local submenu = newRoot(item.text)
            function submenu.SetEnabled(_, on)
                item.enabled = on and true or false
            end
            return submenu
        end
        return root
    end
    assert(not button.mouseOff, self.name .. ": this dropdown takes no clicks (EnableMouse(false))")
    assert(button.menuGenerator, self.name .. ": no menu on this dropdown")(button, newRoot(nil))
    return items
end

-- Picks an entry of a dropdown menu: its text, after the text of the submenu
-- button it hangs under when given (a button's text starts with it).
function Client:pickMenu(button, first, second)
    local menu
    for _, item in ipairs(self:dropdownItems(button)) do
        local text = second and item.menu == nil and item.button and item.text:sub(1, #first) == first
        if text then
            menu = item.text
        end
    end
    for _, item in ipairs(self:dropdownItems(button)) do
        if item.pick and ((not second and item.text == first and item.menu == nil)
            or (second and menu and item.menu == menu and item.text == second)) then
            assert(item.enabled ~= false, self.name .. ": menu entry '" .. (second or first) .. "' is disabled")
            item.pick()
            return item
        end
    end
    error(self.name .. ": no menu entry '" .. first .. (second and (" > " .. second) or "") .. "'")
end

function Client:frame(name)
    return self.env[name]
end

function Client:proposalShown()
    local frame = self.env.ForeverGroupsProposalFrame
    return frame ~= nil and frame.shown
end

function Client:slash(text)
    local command, rest = text:match("^(/%S+)%s*(.-)$")
    for key, fn in pairs(self.env.SlashCmdList) do
        for i = 1, 5 do
            if self.env["SLASH_" .. key .. i] == command then
                self.inClick = true
                self.inputs = (self.inputs or 0) + 1
                self.clickSearched = false
                fn(rest)
                self.inClick = false
                return
            end
        end
    end
    error("unknown slash command " .. command)
end

function Client:acceptPopup()
    assert(self:proposalShown(), self.name .. " has no proposal popup")
    self:click("Button", "Accept")
end

function Client:declinePopup()
    assert(self:proposalShown(), self.name .. " has no proposal popup")
    self:click("Button", "Decline")
end

function Client:said(pattern)
    for _, line in ipairs(self.chat) do
        if line:find(pattern) then
            return true
        end
    end
    return false
end

-- A line in the saved log (also the details kept out of the chat).
function Client:logged(pattern)
    for _, line in ipairs(self.ns.db.log or {}) do
        if line:find(pattern) then
            return true
        end
    end
    return false
end

-- The player presses a key while playing.
-- A mouse click on the 3D world (not on a window): player input, like a key.
function Client:clickWorld(button)
    local frame = self.env.WorldFrame
    self.inClick = true
    self.inputs = (self.inputs or 0) + 1
    self.clickSearched = false
    for _, fn in ipairs(frame.hooks and frame.hooks.OnMouseDown or {}) do
        fn(frame, button or "LeftButton")
    end
    self.inClick = false
end

function Client:press(key)
    local frame = self.env.ForeverGroupsKeySearchFrame
    if frame and frame.keyboard and frame.scripts.OnKeyDown then
        self.inClick = true
        self.inputs = (self.inputs or 0) + 1
        self.clickSearched = false
        frame.scripts.OnKeyDown(frame, key)
        self.inClick = false
    end
end

-- The player moves the mouse onto a window: WoW counts that as input.
function Client:hover(frame)
    self.inClick = true
    self.inputs = (self.inputs or 0) + 1
    self.clickSearched = false
    for _, fn in ipairs(frame.hooks and frame.hooks.OnEnter or {}) do
        fn(frame)
    end
    self.inClick = false
end

-- Answers the last StaticPopup this client showed.
function Client:acceptStaticPopup()
    local which = assert(self.popups[#self.popups], self.name .. " has no popup")
    self.inClick = true
    self.inputs = (self.inputs or 0) + 1
    self.clickSearched = false
    self.env.StaticPopupDialogs[which].OnAccept()
    self.inClick = false
end

function Client:leaves(name)
    for i, n in ipairs(self.party) do
        if n == name then
            table.remove(self.party, i)
        end
    end
    self:fire("GROUP_ROSTER_UPDATE")
end

-- Whether chat filters keep it out of the chat is in client.incoming.
-- class (optional): the whisperer's class token, which the whisper's GUID
-- tells through GetPlayerInfoByGUID.
function Client:whisperFrom(name, text, class)
    local hidden = false
    for _, filter in ipairs(self.chatFilters.CHAT_MSG_WHISPER or {}) do
        hidden = hidden or filter(self.env.ChatFrame1, "CHAT_MSG_WHISPER", text, name) == true
    end
    self.incoming = self.incoming or {}
    self.incoming[#self.incoming + 1] = { name = name, text = text, hidden = hidden }
    local guid = "Player-1-" .. name
    self.guids[guid] = class
    self:fire("CHAT_MSG_WHISPER", text, name, "Common", "", name, "", 0, 0, "", 7, #self.incoming, guid)
end

function Client:invitedBy(leader)
    self:fire("PARTY_INVITE_REQUEST", leader)
end

-- Accepts the pending invite and becomes a member of leader's group.
function Client:joinGroupOf(leader)
    self.party[#self.party + 1] = leader
    self.isLeader = false
    self:fire("GROUP_ROSTER_UPDATE")
end

-- A solo player applies to this client's listing.
function Client:applicant(name, roles, level)
    local id = #self.applicants + 1
    self.applicants[id] = {
        name = name, level = level or 20, status = "applied",
        tank = roles:find("T") ~= nil, healer = roles:find("H") ~= nil, damage = roles:find("D") ~= nil,
    }
    self:fire("LFG_LIST_APPLICANT_LIST_UPDATED")
    return id
end

function Client:joins(name)
    self.party[#self.party + 1] = name
    self.heldInvites[name] = nil
    self.isLeader = true
    self:fire("GROUP_ROSTER_UPDATE")
end

-- A declined invite, or one to a player already in a group (WoW never sends
-- it), holds no party place any more.
function Client:system(text)
    local declined = type(text) == "string" and (string.match(text, "^(.-) declines your group invitation%.$")
        or string.match(text, "^(.-) is already in a group%.$"))
    if declined then
        self.answeredInvites[declined] = true
    end
    self:fire("CHAT_MSG_SYSTEM", text)
end

function Client:logout()
    self:fire("PLAYER_LOGOUT")
    self.online = false
    return { db = self.env.ForeverGroupsDB, charDb = self.env.ForeverGroupsCharDB }
end

local function buildEnv(world, client)
    local env = setmetatable({}, { __index = _G })
    -- A secret string is still a string to type(), as in the game.
    env.type = function(value)
        if rawequal(value, World.SECRET) then
            return "string"
        end
        return type(value)
    end
    env._G = env
    -- WoW's short names for the string and table functions (the bundled
    -- libraries use them).
    env.strmatch, env.strfind, env.strsub, env.strlen = string.match, string.find, string.sub, string.len
    env.strlower, env.strupper, env.format, env.strrep = string.lower, string.upper, string.format, string.rep
    env.tinsert, env.tremove, env.tconcat = table.insert, table.remove, table.concat
    env.wipe = function(t)
        for key in pairs(t) do
            t[key] = nil
        end
        return t
    end
    -- WoW has no require: every module must come after the ones it uses in
    -- the TOC.
    env.require = function(module)
        error("WoW has no require (" .. tostring(module) .. "): fix the TOC order", 2)
    end
    env.print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do
            parts[#parts + 1] = tostring((select(i, ...)))
        end
        client.chat[#client.chat + 1] = table.concat(parts, " ")
    end
    env.date = os.date
    env.time = function()
        return world:serverTime()
    end
    -- Each player input is a frame of its own, as in WoW; GetTime() is
    -- the same within a frame.
    env.GetTime = function()
        return world.time + (client.inputs or 0) * 1e-6
    end
    env.GetServerTime = function()
        return world:serverTime()
    end
    local function unitName(unit)
        if unit == "player" then
            return client.name
        end
        local index = tonumber(string.match(unit, "^party(%d)$"))
        if index then
            return client.party[index]
        end
        -- In a raid, raid1 .. raidN: the player first, then the others.
        local raid = client.inRaid and tonumber(string.match(unit, "^raid(%d+)$"))
        if raid then
            return raid == 1 and client.name or client.party[raid - 1]
        end
        return nil
    end
    -- A party member's own level when the test gives one (client.partyLevels).
    env.UnitLevel = function(unit)
        local name = unit ~= "player" and unitName(unit)
        if name and client.partyLevels and client.partyLevels[name] then
            return client.partyLevels[name]
        end
        return client.level
    end
    env.UnitFullName = function(unit)
        local name = unitName(unit)
        if not name then
            return nil
        end
        local first, second = string.match(name, "^(%S+) (.+)$")
        if first then
            return first, second
        end
        return name, nil
    end
    env.UnitClass = function(unit)
        local name = unitName(unit)
        local token = name and (unit == "player" and client.class or client.partyClasses[name])
        if token then
            return token:sub(1, 1) .. token:sub(2):lower(), token
        end
        return nil, nil
    end
    env.UnitRace = function(unit)
        local race = unit == "player" and (client.race or "Human") or nil
        return race, race
    end
    env.UnitFactionGroup = function(unit)
        if unit == "player" then
            return client.faction or "Alliance", client.faction or "Alliance"
        end
    end
    env.GetPlayerInfoByGUID = function(guid)
        local token = client.guids[guid]
        if token then
            return token:sub(1, 1) .. token:sub(2):lower(), token, "Human", "Human", 2, nil, nil
        end
    end
    env.UnitExists = function(unit)
        return unitName(unit) ~= nil
    end
    env.UnitIsUnit = function(a, b)
        return unitName(a) ~= nil and unitName(a) == unitName(b)
    end
    -- WoW draws the round portrait of a creature's model on the texture.
    env.SetPortraitTextureFromCreatureDisplayID = function(texture, display)
        texture.portrait = display
    end
    env.UnitIsConnected = function(unit)
        if type(unit) ~= "string" then
            error("bad argument #1 to 'UnitIsConnected' (Usage: local isConnected = UnitIsConnected(unit))")
        end
        local name = unitName(unit)
        return name ~= nil and not client.offline[name]
    end
    env.GetNormalizedRealmName = function()
        return "CAMWOWEU5Realm6PvP"
    end
    env.IsInGroup = function()
        return client.inGroup or #client.party > 0
    end
    env.InCombatLockdown = function()
        return client.inCombat == true
    end
    env.UnitIsVisible = function(unit)
        return client.visible[unit] == true
    end
    env.UnitIsDeadOrGhost = function(unit)
        return (unit == "player" and client.dead) == true
    end
    env.IsInInstance = function()
        return client.inInstance == true, client.inInstance and (client.instanceType or "party") or "none"
    end
    env.GetInstanceInfo = function()
        if not client.inInstance then
            return client.instanceName, "none"
        end
        return client.instanceName, client.instanceType or "party"
    end
    -- A quest in the log as a chat link, as WoW gives it.
    env.GetQuestLink = function(id)
        for _, entry in ipairs(client.questLog) do
            if entry[3] == id then
                return string.format("|cffffff00|Hquest:%d:%d|h[%s]|h|r", id, entry.level or 20, entry[1])
            end
        end
        return nil
    end
    local function vector(x, y)
        return { GetXY = function()
            return x, y
        end }
    end
    env.C_Map = {
        GetBestMapForUnit = function(unit)
            local p = client.positions[unit]
            return p and p[1]
        end,
        GetMapInfo = function(map)
            return client.mapInfo[map]
        end,
        GetPlayerMapPosition = function(map, unit)
            local p = client.positions[unit]
            if p and p[1] == map then
                return vector(p[2], p[3])
            end
        end,
        GetMapWorldSize = function()
            return 1000, 1000
        end,
        GetMapChildrenInfo = function(root)
            if root ~= 946 then
                return {}
            end
            local children = {}
            for map in pairs(client.journalEntrances) do
                children[#children + 1] = { mapID = map }
            end
            return children
        end,
        SetUserWaypoint = function(point)
            client.waypoint = point
        end,
    }
    env.UiMapPoint = {
        CreateFromCoordinates = function(map, x, y)
            return { map = map, x = x, y = y }
        end,
    }
    env.C_SuperTrack = { SetSuperTrackedUserWaypoint = function() end }
    env.RaidWarningFrame = {}
    env.ChatTypeInfo = { RAID_WARNING = {} }
    env.RaidNotice_AddMessage = function(_, text)
        client.notices[#client.notices + 1] = text
    end
    env.C_QuestLog = {
        GetNumQuestLogEntries = function()
            return #client.questLog
        end,
        GetInfo = function(i)
            local entry = client.questLog[i]
            return entry and { title = entry[1], isHeader = entry[2] == true, questID = entry[3],
                suggestedGroup = entry[5] or 0, level = entry.level or 0 }
        end,
        GetQuestObjectives = function(id)
            for _, entry in ipairs(client.questLog) do
                if entry[3] == id then
                    return entry[6] or {}
                end
            end
        end,
        IsComplete = function(id)
            for _, entry in ipairs(client.questLog) do
                if entry[3] == id then
                    return entry[7] == true
                end
            end
            return false
        end,
        IsQuestFlaggedCompleted = function(id)
            return client.completedQuests ~= nil and client.completedQuests[id] == true
        end,
        GetQuestTagInfo = function(id)
            for _, entry in ipairs(client.questLog) do
                if entry[3] == id and entry[4] then
                    return { tagID = entry[4], tagName = World.QUEST_TAG_NAMES[entry[4]] }
                end
            end
        end,
        IsPushableQuest = function(id)
            return id ~= 999
        end,
        -- unitQuests: { [name] = { [questID] = true } } for party members
        -- WoW can see on a quest.
        IsUnitOnQuest = function(unit, id)
            local index = tonumber(string.match(unit or "", "^party(%d)$"))
            local name = index and client.party[index]
            return name ~= nil and client.unitQuests[name] ~= nil and client.unitQuests[name][id] == true
        end,
        SetSelectedQuest = function(id)
            client.selectedQuest = id
        end,
        -- questTitles: titles the client has only after RequestLoadQuestByID.
        RequestLoadQuestByID = function(id)
            client.questLoads = client.questLoads or {}
            client.questLoads[#client.questLoads + 1] = id
            client.loadedQuests = client.loadedQuests or {}
            client.loadedQuests[id] = true
        end,
        GetTitleForQuestID = function(id)
            if client.questTitles and client.questTitles[id] then
                return client.loadedQuests and client.loadedQuests[id] and client.questTitles[id] or nil
            end
            if World.QUEST_TITLES[id] then
                return World.QUEST_TITLES[id]
            end
            for _, entry in ipairs(client.questLog) do
                if entry[3] == id then
                    return entry[1]
                end
            end
        end,
    }
    env.QuestLogPushQuest = function()
        client.pushed[#client.pushed + 1] = client.selectedQuest
    end
    env.C_EncounterJournal = {
        GetDungeonEntrancesForMap = function(map)
            return client.journalEntrances[map]
        end,
    }
    env.EJ_GetInstanceForMap = function(map)
        return client.journalMaps[map]
    end
    env.EJ_GetEncounterInfoByIndex = function(index, journal)
        local count = client.journalBosses[journal] or 0
        if index <= count then
            return "Boss " .. index
        end
    end
    env.StaticPopupDialogs = {}
    env.StaticPopup_Show = function(which)
        client.popups[#client.popups + 1] = which
    end
    env.StaticPopup1 = {}
    env.StaticPopup_Visible = function(which)
        if which == "PARTY_INVITE" and client.lastInviter and not (client.hiddenPopups or {}).PARTY_INVITE then
            return "StaticPopup1"
        end
        return nil
    end
    env.StaticPopup_Hide = function(which)
        client.hiddenPopups = client.hiddenPopups or {}
        client.hiddenPopups[which] = true
    end
    -- Joins the group of the last player who invited this client.
    env.AcceptGroup = function()
        local leader = assert(client.lastInviter, client.name .. " accepted without an invite")
        client.acceptedFrom = leader
        client.party = { leader }
        client.isLeader = false
        world:schedule(client, 0.2, function()
            client:fire("GROUP_ROSTER_UPDATE")
        end)
    end
    local errorHandler = function(err)
        error(err, 0)
    end
    env.geterrorhandler = function()
        return errorHandler
    end
    env.seterrorhandler = function(handler)
        errorHandler = handler
    end
    env.GetBuildInfo = function()
        return "1.60.1", "70888", "Nov 1 2026", 16001
    end
    env.GameFontHighlightSmall = {
        GetFont = function()
            return "Fonts\\FRIZQT__.TTF", 10, ""
        end,
    }
    env.GetLocale = function()
        return client.locale or "enUS"
    end
    env.IsInRaid = function()
        return client.inRaid == true
    end
    env.GetNumGroupMembers = function()
        return #client.party > 0 and #client.party + 1 or (client.inGroup and 1 or 0)
    end
    env.UnitIsGroupLeader = function(unit)
        if unit == nil or unit == "player" then
            return client.isLeader
        end
        local name = unitName(unit)
        if client.leaderName then
            return name == client.leaderName
        end
        local other = name and world:findClient(name)
        return other ~= nil and other.isLeader == true
    end
    -- specRoles: on Forever a member set to DAMAGER shows their spec's role
    -- (a Protection paladin TANK) while WoW reports the set (measured
    -- 2026-12-05).
    env.UnitGroupRolesAssigned = function(unit)
        local name = unitName(unit)
        local role = name and client.roles[name]
        if role == "DAMAGER" and client.specRoles and client.specRoles[name] then
            return client.specRoles[name]
        end
        return role or "NONE"
    end
    env.UnitSetRole = function(unit, role)
        local name = unitName(unit)
        if unit ~= "player" and not client.isLeader then
            error("only the leader can set other roles")
        end
        client.roleSets[#client.roleSets + 1] = name .. "=" .. role
        -- Restricted: from addon code WoW blocks it in combat (measured
        -- 2026-12-03), and under a restriction such as a boss encounter.
        if client.inCombat or next(client.restrictions) then
            client:fire("ADDON_ACTION_BLOCKED", "ForeverGroups", "UNKNOWN()")
            return
        end
        if client.rolesIgnored and client.rolesIgnored[name] then
            return
        end
        if client.specRoles then
            local old = client.roles[name] or "NONE"
            client.roles[name] = role
            world:schedule(client, 1, function()
                client:fire("ROLE_CHANGED_INFORM", name, client.name, old, role)
            end)
            return
        end
        if client.roleDelay then
            -- The server applies the role a moment later.
            world:schedule(client, client.roleDelay, function()
                client.roles[name] = role
                client:fire("PLAYER_ROLES_ASSIGNED")
            end)
        else
            client.roles[name] = role
        end
    end
    -- Runs the hook after the named global function, as WoW does.
    env.hooksecurefunc = function(first, second, third)
        local owner, key, hook = env, first, second
        if type(first) == "table" then
            owner, key, hook = first, second, third
        end
        local original = owner[key]
        owner[key] = function(...)
            local results = { original(...) }
            hook(...)
            return unpack(results)
        end
    end
    env.UnitInParty = function()
        return false
    end
    local function noop() end
    local methods = {}
    local function newWidget(kind, name, parent)
        local widget = setmetatable({
            kind = kind, parent = parent, shown = true, enabled = true, checked = false, events = {}, scripts = {},
        }, { __index = function(_, key)
            if methods[key] then
                return methods[key]
            end
            if type(key) == "string" and key:match("^%u") then
                return noop
            end
        end })
        client.widgets[#client.widgets + 1] = widget
        if name then
            env[name] = widget
        end
        return widget
    end
    function methods.SetCustomOnMouseUpHandler(widget, handler)
        widget.mouseUpHandler = handler
    end
    function methods.GetParent(widget)
        return widget.parent
    end
    function methods.SetParent(widget, parent)
        widget.parent = parent
    end
    function methods.SetupMenu(widget, generator)
        widget.menuGenerator = generator
    end
    function methods.CloseMenu(widget)
        widget.menuClosed = (widget.menuClosed or 0) + 1
    end
    function methods.RegisterEvent(widget, event)
        widget.events[event] = true
    end
    function methods.SetPoint(widget, ...)
        widget.point = { ... }
    end
    function methods.SetScript(widget, script, fn)
        widget.scripts[script] = fn
    end
    function methods.HookScript(widget, script, fn)
        widget.hooks = widget.hooks or {}
        widget.hooks[script] = widget.hooks[script] or {}
        table.insert(widget.hooks[script], fn)
    end
    function methods.Show(widget)
        local wasShown = widget.shown
        widget.shown = true
        if not wasShown and widget.scripts.OnShow then
            widget.scripts.OnShow(widget)
        end
        if not wasShown then
            for _, fn in ipairs(widget.hooks and widget.hooks.OnShow or {}) do
                fn(widget)
            end
        end
    end
    function methods.Hide(widget)
        local wasShown = widget.shown
        widget.shown = false
        if wasShown then
            for _, fn in ipairs(widget.hooks and widget.hooks.OnHide or {}) do
                fn(widget)
            end
        end
    end
    function methods.SetShown(widget, shown)
        if shown then
            widget:Show()
        else
            widget:Hide()
        end
    end
    function methods.IsShown(widget)
        return widget.shown
    end
    function methods.IsVisible(widget)
        return isVisible(widget)
    end
    -- As in WoW, a button's text is its font string's text.
    function methods.SetText(widget, text)
        widget.text = text
        if widget.fontString and widget.fontString ~= widget then
            widget.fontString.text = text
        end
    end
    function methods.SetFontString(widget, fontString)
        widget.fontString = fontString
    end
    function methods.GetFontString(widget)
        return widget.fontString
    end
    -- A tooltip keeps its lines from SetOwner on.
    function methods.SetOwner(widget)
        widget.lines = {}
    end
    function methods.AddLine(widget, text)
        widget.lines = widget.lines or {}
        widget.lines[#widget.lines + 1] = text
    end
    -- A two-column line, kept as "left | right".
    function methods.AddDoubleLine(widget, left, right)
        widget.lines = widget.lines or {}
        widget.lines[#widget.lines + 1] = left .. " | " .. right
    end
    function methods.GetText(widget)
        return widget.text
    end
    function methods.SetChecked(widget, checked)
        widget.checked = checked and true or false
    end
    function methods.GetChecked(widget)
        return widget.checked
    end
    function methods.SetScale(widget, scale)
        widget.scale = scale
    end
    function methods.GetScale(widget)
        return widget.scale or 1
    end
    function methods.SetEnabled(widget, enabled)
        if enabled then
            widget:Enable()
        else
            widget:Disable()
        end
    end
    function methods.Enable(widget)
        widget.enabled = true
    end
    -- As in WoW: a frame that takes no mouse can't be clicked, also when
    -- enabled; Enable() doesn't give the mouse back.
    function methods.EnableMouse(widget, value)
        widget.mouseOff = value == false or nil
    end
    function methods.Disable(widget)
        widget.enabled = false
    end
    function methods.IsEnabled(widget)
        return widget.enabled
    end
    function methods.GetStringWidth(widget)
        return #(widget.text or "") * 7
    end
    -- Wrapped at the width set on it, 12 per line, as WoW measures it.
    function methods.GetStringHeight(widget)
        local width = widget.width
        local full = #(widget.text or "") * 7
        local lines = (type(width) == "number" and width > 0) and math.max(1, math.ceil(full / width)) or 1
        return lines * 12
    end
    function methods.SetFontObject(widget, font)
        widget.font = font
    end
    function methods.GetFontObject(widget)
        return widget.font
    end
    -- As in WoW, a font set by hand stays through SetFontObject, and a
    -- height of 0 or less is an error.
    function methods.SetFont(widget, file, size, flags)
        assert(type(size) == "number" and size > 0, "FontString:SetFont(): Invalid font height")
        widget.fontFile, widget.fontSize, widget.fontFlags = file, size, flags
    end
    function methods.GetFont(widget)
        return widget.fontFile, widget.fontSize, widget.fontFlags
    end
    function methods.SetWordWrap(widget, wrap)
        widget.wordWrap = wrap
    end
    function methods.SetPropagateKeyboardInput(widget, value)
        widget.propagate = value
    end
    function methods.GetPropagateKeyboardInput(widget)
        return widget.propagate
    end
    function methods.EnableKeyboard(widget, value)
        widget.keyboard = value
    end
    function methods.SetHitRectInsets(widget, left, right, top, bottom)
        widget.hitInsets = { left, right, top, bottom }
    end
    function methods.SetHeight(widget, height)
        widget.height = height
    end
    function methods.SetWidth(widget, width)
        widget.width = width
    end
    function methods.SetSize(widget, width, height)
        widget.width, widget.height = width, height
    end
    function methods.SetFrameLevel(widget, level)
        widget.frameLevel = level
    end
    function methods.GetFrameLevel(widget)
        return widget.frameLevel or (widget.parent and widget.parent.GetFrameLevel
            and widget.parent:GetFrameLevel() + 1) or 1
    end
    -- A scroll bar (MinimalScrollBar): like WoW's, setting the place calls
    -- back with it too.
    function methods.RegisterCallback(widget, event, fn, owner)
        widget.callbacks = widget.callbacks or {}
        widget.callbacks[event] = { fn = fn, owner = owner }
    end
    function methods.SetScrollPercentage(widget, percentage)
        widget.scrollPercentage = percentage
        local callback = widget.callbacks and widget.callbacks.OnScroll
        if callback then
            callback.fn(callback.owner, percentage)
        end
    end
    function methods.SetVisibleExtentPercentage(widget, percentage)
        widget.visibleExtent = percentage
    end
    function methods.SetPanExtentPercentage(widget, percentage)
        widget.panExtent = percentage
    end
    function methods.SetTexture(widget, texture)
        widget.texture, widget.atlas = texture, nil
    end
    function methods.SetAlpha(widget, value)
        widget.alpha = value
    end
    function methods.SetFrameStrata(widget, strata)
        widget.strata = strata
    end
    -- Raise() counts, in order over all widgets, so a test can tell which
    -- came to the front last.
    function methods.Raise(widget)
        client.raises = (client.raises or 0) + 1
        widget.raisedAt = client.raises
    end
    function methods.IsMouseOver(widget)
        return widget.mouseOver == true
    end
    function methods.SetColorTexture(widget, r, g, b, a)
        widget.color = { r, g, b, a }
    end
    function methods.SetTexCoord(widget, ...)
        widget.texCoord = { ... }
    end
    function methods.SetTextColor(widget, r, g, b, a)
        widget.textColor = { r, g, b, a }
    end
    function methods.SetDesaturated(widget, value)
        widget.desaturated = value
    end
    function methods.SetAtlas(widget, atlas)
        widget.atlas, widget.texture = atlas, nil
    end
    function methods.SetValue(widget, value)
        widget.value = value
    end
    function methods.CreateFontString(widget)
        return newWidget("FontString", nil, widget)
    end
    function methods.CreateTexture(widget)
        return newWidget("Texture", nil, widget)
    end
    -- Animations (LibDBIcon fades its button): groups and animations that
    -- take every setting.
    function methods.CreateAnimationGroup(widget)
        return newWidget("AnimationGroup", nil, widget)
    end
    function methods.CreateAnimation(widget)
        return newWidget("Animation", nil, widget)
    end
    function methods.StartSearchingAnimation(widget)
        widget.animating = true
    end
    function methods.StopAnimating(widget)
        widget.animating = false
    end
    env.CreateFrame = function(kind, name, parent, template)
        if template == "EyeTemplate" and client.noEyeTemplate then
            error("Couldn't find inherited node \"EyeTemplate\"")
        end
        if kind == "DropdownButton" and client.noDropdownButton then
            error("Unknown frame type 'DropdownButton'")
        end
        local frame = newWidget(kind, name, parent)
        frame.template = template
        client.frames[#client.frames + 1] = frame
        if template == "BasicFrameTemplateWithInset" or template == "ButtonFrameTemplate" then
            -- Blizzard's close button hides through HideUIPanel, which does
            -- nothing in combat for an addon frame.
            local close = newWidget("Button", nil, frame)
            close.scripts.OnClick = function()
                if not client.inCombat then
                    frame:Hide()
                end
            end
            client.frames[#client.frames + 1] = close
            frame.CloseButton = close
            if template == "ButtonFrameTemplate" and client.withInset then
                local inset = newWidget("Frame", nil, frame)
                inset.points = {
                    { "TOPLEFT", frame, "TOPLEFT", 4, -60 }, { "BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, 26 },
                }
                inset.GetNumPoints = function()
                    return #inset.points
                end
                inset.GetPoint = function(_, i)
                    return unpack(inset.points[i])
                end
                inset.NineSlice = {}
                for _, key in ipairs({ "TopEdge", "TopLeftCorner", "TopRightCorner", "LeftEdge" }) do
                    inset.NineSlice[key] = newWidget("Texture", nil, inset)
                end
                frame.Inset = inset
            end
        end
        return frame
    end
    env.C_Texture = {
        GetAtlasInfo = function(atlas)
            if client.atlases[atlas] then
                return { width = 64, height = 64 }
            end
        end,
    }
    env.CreateFont = function(name)
        local font = newWidget("Font", name)
        font.SetFont = function(self, file, size, flags)
            assert(type(size) == "number" and size > 0, "Font:SetFont(): Invalid font height")
            self.fontFile, self.fontSize, self.fontFlags = file, size, flags
            return true
        end
        return font
    end
    env.CreateColor = function(r, g, b, a)
        return { r = r, g = g, b = b, a = a }
    end
    env.UIParent = newWidget("Frame")
    env.WorldFrame = newWidget("Frame")
    env.Minimap = newWidget("Frame")
    env.Minimap.GetWidth = function()
        return 140
    end
    env.Minimap.GetHeight = function()
        return 140
    end
    env.Minimap.GetCenter = function()
        return 500, 500
    end
    env.Minimap.GetEffectiveScale = function()
        return 1
    end
    env.ChatFrame_SendTell = function(name)
        client.tellTarget = name
    end
    env.GetCursorPosition = function()
        return client.cursorX or 500, client.cursorY or 500
    end
    env.GameTooltip = newWidget("GameTooltip")
    env.UISpecialFrames = {}
    env.C_Timer = {
        After = function(delay, fn)
            world:schedule(client, delay, fn)
        end,
        NewTicker = function(interval, fn)
            world:schedule(client, interval, fn, interval)
        end,
    }
    env.Enum = {
        SendAddonMessageResult = { Success = 0, AddonMessageThrottle = 3, InvalidChannel = 7, ChannelThrottle = 8,
            AddOnMessageLockdown = 11 },
        LFGEntryGeneralPlaystyle = World.PLAYSTYLE,
        QuestTag = { Group = 1, PvP = 41, Raid = 62, Dungeon = 81 },
        AddOnRestrictionType = { Combat = 0, Encounter = 1, ChallengeMode = 2, PvPMatch = 3 },
    }
    -- restrictions: { [Enum.AddOnRestrictionType value] = true } while on.
    env.C_RestrictedActions = {
        IsAddOnRestrictionActive = function(kind)
            return client.restrictions[kind] == true
        end,
    }
    -- talents: { { x, ranks } }, nodes of Forever's talent tree.
    env.C_ClassTalents = {
        GetActiveConfigID = function()
            return client.talents and 1 or nil
        end,
    }
    -- inspectTalents: { [name] = talents } of party members; inspecting
    -- answers half a second later, out of range or in combat never.
    local function talentsOf(configID)
        if configID == -1 then
            return client.inspectTalents[client.inspected or ""] or {}
        end
        return client.talents or {}
    end
    env.Constants = { TraitConsts = { INSPECT_TRAIT_CONFIG_ID = -1 } }
    env.C_Traits = {
        GetConfigInfo = function(configID)
            return { treeIDs = { configID == -1 and 2 or 1 } }
        end,
        GetTreeNodes = function(treeID)
            local ids = {}
            for i in ipairs(talentsOf(treeID == 2 and -1 or 1)) do
                ids[i] = i
            end
            return ids
        end,
        GetNodeInfo = function(configID, id)
            local node = talentsOf(configID)[id]
            return { ID = id, posX = node[1], posY = 0, ranksPurchased = node[2] }
        end,
    }
    env.UnitGUID = function(unit)
        local name = unitName(unit)
        return name and ("Player-" .. name)
    end
    env.CanInspect = function(unit)
        return unitName(unit) ~= nil
    end
    env.CheckInteractDistance = function(unit)
        return unitName(unit) ~= nil and not client.farAway[unitName(unit)]
    end
    env.NotifyInspect = function(unit)
        local name = unitName(unit)
        client.inspects[#client.inspects + 1] = name
        world:schedule(client, 0.5, function()
            client.inspected = name
            client:fire("INSPECT_READY", "Player-" .. name)
        end)
    end
    env.ClearInspectPlayer = function()
        client.inspected = nil
    end
    -- inspectItemLevels: { [name] = level } of inspected members; itemLevel:
    -- the player's own (opts.itemLevel).
    env.C_PaperDollInfo = {
        GetInspectItemLevel = function(unit)
            local name = unitName(unit)
            return name and name == client.inspected and client.inspectItemLevels[name] or 0
        end,
    }
    env.GetAverageItemLevel = function()
        local level = client.itemLevel or 0
        return level + 3, level, level + 3
    end
    env.C_AddOns = {
        IsAddOnLoaded = function(name)
            return client.oldAddon ~= nil and name == "DungeonQueue"
        end,
        DisableAddOn = function(name)
            client.disabledAddOns[#client.disabledAddOns + 1] = name
        end,
        GetAddOnMetadata = function(name, field)
            if name == ADDON and field == "Version" then
                return client.version or tocVersion()
            end
        end,
    }
    env.C_ChatInfo = {
        GetChannelRosterInfo = function(i, j)
            local entry = client.displayChannels()[i]
            local state = entry and world:channel(entry.name, client.shard)
            local member = state and state.members[j]
            if member then
                return member.name, state.owner == member.name, state.moderators[member.name] == true,
                    "Player-1-" .. j
            end
        end,
        RegisterAddonMessagePrefix = function()
            return 0
        end,
        SendAddonMessage = function(prefix, text, chatType, target)
            local forced = table.remove(client.sendResults, 1)
            if forced then
                return forced
            end
            world:route(client, prefix, text, chatType, target)
            client.sent[#client.sent + 1] = text
            return 0
        end,
        InChatMessagingLockdown = function()
            return client.lockdown == true
        end,
        SendChatMessage = function(text, chatType, _, target)
            local hidden = false
            if chatType == "WHISPER" then
                for _, filter in ipairs(client.chatFilters.CHAT_MSG_WHISPER_INFORM or {}) do
                    hidden = hidden or filter(env.ChatFrame1, "CHAT_MSG_WHISPER_INFORM", text, target) == true
                end
            end
            client.whispers[#client.whispers + 1] = { chatType = chatType, target = target, text = text,
                hidden = hidden }
        end,
    }
    env.C_PartyInfo = {
        ConvertToRaid = function()
            client.raidConversions = (client.raidConversions or 0) + 1
            world:schedule(client, 1, function()
                client.inRaid = true
                client:fire("GROUP_ROSTER_UPDATE")
            end)
        end,
        LeaveParty = function()
            client.party = {}
            client.leftParty = true
        end,
        InviteUnit = function(name)
            -- An invite holds a party place until it is answered or expires
            -- (inviteLifetime, 60 s) after the server got it (0.2 s after it
            -- was sent); a party with no place left refuses it.
            local joined, held = {}, 0
            for _, member in ipairs(client.party) do
                joined[member] = true
            end
            for invited, at in pairs(client.heldInvites) do
                if joined[invited] or world.time - at >= (client.inviteLifetime or 60)
                    or client.answeredInvites[invited] then
                    client.heldInvites[invited] = nil
                else
                    held = held + 1
                end
            end
            if not client.inRaid and not client.heldInvites[name] and #client.party + held >= 4 then
                client.refusedInvites[#client.refusedInvites + 1] = name
                world:schedule(client, 0.1, function()
                    client:fire("CHAT_MSG_SYSTEM", env.ERR_GROUP_FULL)
                end)
                return
            end
            local sentAt = world.time + 0.2
            client.heldInvites[name] = sentAt
            -- client.inviteMakesParty: as in WoW, the first invite makes a
            -- party of one with the player as its leader.
            if client.inviteMakesParty and #client.party == 0 then
                client.inGroup, client.isLeader = true, true
            end
            client.invites[#client.invites + 1] = name
            -- WoW confirms an invite that went out, and reports one left
            -- unanswered as declined when it expires (/fgp invitewatch);
            -- silentExpiry: not always (seen in game, the place held about
            -- 120 s).
            world:schedule(client, 0.1, function()
                client:fire("CHAT_MSG_SYSTEM", string.format(env.ERR_INVITE_PLAYER_S, name))
            end)
            world:schedule(client, (client.inviteLifetime or 60) + 0.2, function()
                local member = false
                for _, other in ipairs(client.party) do
                    member = member or other == name
                end
                if client.heldInvites[name] == sentAt and not client.answeredInvites[name] and not member
                    and not client.silentExpiry then
                    client:system(string.format(env.ERR_DECLINE_GROUP_S, name))
                end
            end)
            local target = world:findClient(name)
            if target then
                world.inbox[#world.inbox + 1] = { to = target, event = "PARTY_INVITE_REQUEST",
                    args = { client.name, n = 1 } }
            end
        end,
    }
    -- Loot: the group's method (3 group loot, 2 master looter: the master
    -- looter's raid index), the open loot window's slots { link, quality }
    -- (client.lootSlots) and what the master looter gave.
    client.lootMethod, client.lootThreshold, client.given = 3, 2, {}
    env.C_PartyInfo.GetLootMethod = function()
        return client.lootMethod, nil, client.masterLooterIndex
    end
    env.C_PartyInfo.SetLootMethod = function(method, name)
        client.lootMethodsSet = client.lootMethodsSet or {}
        client.lootMethodsSet[#client.lootMethodsSet + 1] = { method = method, name = name }
        client.lootMethod = method
        client.masterLooterIndex = method == 2 and 1 or nil
    end
    env.GetLootThreshold = function()
        return client.lootThreshold
    end
    env.GetNumLootItems = function()
        return #(client.lootSlots or {})
    end
    env.GetLootSlotLink = function(slot)
        local item = (client.lootSlots or {})[slot]
        return item and item.link
    end
    env.GetLootSlotInfo = function(slot)
        local item = (client.lootSlots or {})[slot]
        if item then
            return 134400, item.link, 1, nil, item.quality
        end
    end
    env.GetMasterLootCandidate = function(_, index)
        if index == 1 then
            return client.name
        end
        return client.party[index - 1]
    end
    env.GiveMasterLoot = function(slot, index)
        client.given[#client.given + 1] = { slot = slot, index = index }
    end
    env.RandomRoll = function(low, high)
        client.randomRolls = client.randomRolls or {}
        client.randomRolls[#client.randomRolls + 1] = { low = low, high = high }
    end
    env.DoReadyCheck = function()
        client.readyChecks = (client.readyChecks or 0) + 1
    end
    client.groupFinderRoles = { tank = false, healer = false, dps = true }
    env.C_LFGListRoles = {
        GetRoles = function()
            local roles = client.groupFinderRoles
            return { tank = roles.tank, healer = roles.healer, dps = roles.dps }
        end,
        SetRoles = function(roles)
            client.groupFinderRoles = { tank = roles.tank, healer = roles.healer, dps = roles.dps }
        end,
    }
    env.IsTrialAccount = function()
        return client.trial == true
    end
    env.IsVeteranTrialAccount = function()
        return false
    end
    env.C_LFGList = {
        Search = function(category, _, _, languages, _, advanced, activities)
            -- WoW allows one search per input event; a second one is blocked.
            if not client.inClick or client.clickSearched then
                client.blockedSearches = client.blockedSearches + 1
                client:fire("ADDON_ACTION_BLOCKED", "ForeverGroups", "UNKNOWN()")
                return
            end
            if activities and client.rejectFilter then
                error("bad argument #7 to 'Search'")
            end
            client.clickSearched = true
            client.searches = client.searches + 1
            client.searchCategories[#client.searchCategories + 1] = category
            client.searchActivities[#client.searchActivities + 1] = activities or {}
            -- The server's own limit: about 2 searches per 5 s; a refused
            -- search does not count.
            local recent = {}
            for _, at in ipairs(client.serverSearches or {}) do
                if world.time - at < 5 then
                    recent[#recent + 1] = at
                end
            end
            client.serverSearches = recent
            local overLimit = #recent >= 2
            if not overLimit then
                recent[#recent + 1] = world.time
            end
            if overLimit or (client.throttle and client.throttle > 0) then
                if not overLimit then
                    client.throttle = client.throttle - 1
                end
                world:schedule(client, 0.2, function()
                    client:fire("LFG_LIST_SEARCH_FAILED", "throttled")
                end)
                return
            end
            -- Only a search the server takes changes the result list.
            client.searchLanguages = languages
            client.advancedFilter = advanced
            client.searchFilter = nil
            client.resultsCleared = false
            if activities then
                client.searchFilter = {}
                for _, id in ipairs(activities) do
                    client.searchFilter[id] = true
                end
            end
            -- A search while another is unanswered ends that one: WoW
            -- answers it at once, empty, and never with its results
            -- (seen in the debug log, 2026-12-08).
            if client.searchOut then
                world:schedule(client, 0, function()
                    client.answeringEmpty = true
                    client:fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
                    client.answeringEmpty = false
                end)
            end
            local search = {}
            client.searchOut = search
            world:schedule(client, 0.5, function()
                if client.searchOut == search then
                    client.searchOut = nil
                    client:fire("LFG_LIST_SEARCH_RESULTS_RECEIVED")
                end
            end)
        end,
        ClearSearchResults = function()
            client.resultsCleared = true
        end,
        HasActiveEntryInfo = function()
            return client.listed == true
        end,
        RemoveListing = function()
            assert(client.inClick, "RemoveListing outside a click")
            client.listed = false
        end,
        CreateListing = function(...)
            assert(client.inClick, "CreateListing outside a click")
            local first = ...
            if client.listingShape and client.listingShape ~= (type(first) == "table" and first.activityIDs
                and "table" or "positional") then
                error("bad argument #1 to 'CreateListing'")
            end
            client.listed = true
            client.listingArgs = { ... }
            client:fire("LFG_LIST_ACTIVE_ENTRY_UPDATE")
        end,
        GetAvailableLanguageSearchFilter = function()
            return { "enUS", "deDE", "frFR" }
        end,
        GetApplicants = function()
            local ids = {}
            for id in ipairs(client.applicants) do
                ids[#ids + 1] = id
            end
            return ids
        end,
        GetApplicantInfo = function(id)
            return { applicantID = id, applicationStatus = client.applicants[id].status, numMembers = 1 }
        end,
        GetApplicantMemberInfo = function(id)
            local a = client.applicants[id]
            return a.name, a.class or "WARRIOR", "Warrior", a.level, 100, 0, a.tank, a.healer, a.damage
        end,
        InviteApplicant = function(id)
            assert(client.inClick, "InviteApplicant outside a click")
            client.applicants[id].status = "invited"
            client.applicantInvites[#client.applicantInvites + 1] = client.applicants[id].name
        end,
        GetAvailableCategories = function()
            local categories = { 2, 116 }
            for _, raid in pairs(world.raidActivities or {}) do
                if raid.category ~= 2 and categories[3] ~= raid.category then
                    categories[3] = raid.category
                end
            end
            return categories
        end,
        GetLfgCategoryInfo = function(id)
            return { name = id == 116 and "Quests & Zones" or id == 2 and "Dungeons" or "Raids" }
        end,
        GetAvailableActivities = function(category)
            local ids = {}
            if category == 116 and not client.zonesLate then
                for id in pairs(World.ZONE_ACTIVITIES) do
                    ids[#ids + 1] = id
                end
                table.sort(ids)
            elseif category == 118 then
                for id, activity in pairs(world.battlegroundActivities or World.BATTLEGROUND_ACTIVITIES) do
                    if client.level >= activity.levels[1] and client.level <= activity.levels[2] then
                        ids[#ids + 1] = id
                    end
                end
                table.sort(ids)
            end
            for id, raid in pairs(world.raidActivities or {}) do
                if raid.category == category then
                    ids[#ids + 1] = id
                end
            end
            if category == 2 then
                for id in pairs(world.dungeonActivities or {}) do
                    ids[#ids + 1] = id
                end
            end
            return ids
        end,
        GetActivityInfoTable = function(activity)
            local dungeon = (world.dungeonActivities or {})[activity]
            if dungeon then
                return { fullName = dungeon.name, categoryID = 2, mapID = dungeon.map,
                    minLevelSuggestion = dungeon.levels[1], maxLevelSuggestion = dungeon.levels[2],
                    groupFinderActivityGroupID = 1000 + activity }
            end
            local raid = (world.raidActivities or {})[activity]
            if raid then
                return { fullName = raid.name, maxNumPlayers = raid.size, categoryID = raid.category,
                    minLevelSuggestion = 60, maxLevelSuggestion = 60, groupFinderActivityGroupID = 400 }
            end
            if World.ZONE_ACTIVITIES[activity] then
                local range = World.ZONE_LEVELS[activity]
                return { fullName = World.ZONE_ACTIVITIES[activity], minLevelSuggestion = range[1],
                    maxLevelSuggestion = range[2] }
            end
            local battleground = (world.battlegroundActivities or World.BATTLEGROUND_ACTIVITIES)[activity]
            if battleground and client.activitiesLate then
                return { groupFinderActivityGroupID = 300 }
            elseif battleground then
                return { categoryID = 118, mapID = battleground.map, minLevelSuggestion = battleground.levels[1],
                    maxLevelSuggestion = battleground.levels[2], groupFinderActivityGroupID = 300 }
            end
            local levels = client.activityLevels[activity]
            if levels then
                return { minLevelSuggestion = levels[1], maxLevelSuggestion = levels[2],
                    groupFinderActivityGroupID = 1000 + activity }
            end
            return { groupFinderActivityGroupID = 1000 + activity }
        end,
        GetAdvancedFilter = function()
            return client.savedAdvancedFilter or { activities = { 285 }, needsTank = false, needsHealer = false,
                needsDamage = false, needsMyClass = false, hasTank = false, hasHealer = false, minimumRating = 0,
                generalPlaystyle1 = false }
        end,
        GetSearchResultMemberCounts = function(id)
            if world.listings[id].counts then
                return world.listings[id].counts
            end
            local r = world.listings[id].remaining
            if r then
                return { TANK = 1 - r.T, HEALER = 1 - r.H, DAMAGER = 3 - r.D }
            end
        end,
        GetSearchResults = function()
            local ids = {}
            local needs = client.advancedFilter
            local needed = needs and ((needs.needsTank and "T") or (needs.needsHealer and "H")
                or (needs.needsDamage and "D"))
            -- A listing with a language comes only for a search in that
            -- language; no languages is the player's own.
            local languages = client.searchLanguages or { [client.locale or "enUS"] = true }
            for _, listing in ipairs((client.resultsCleared or client.answeringEmpty) and {} or world.listings) do
                -- listing.stray: returned whatever activities were asked for.
                local wanted = not client.searchFilter or listing.stray == true
                for _, activity in ipairs(listing.activityIDs) do
                    wanted = wanted or client.searchFilter[activity]
                end
                if needed and listing.remaining and (listing.remaining[needed] or 0) == 0 then
                    wanted = false
                end
                if listing.language and languages[listing.language] ~= true then
                    wanted = false
                end
                -- WoW returns at most 100 results.
                if wanted and #ids < 100 then
                    ids[#ids + 1] = listing.id
                end
            end
            return #ids, ids
        end,
        GetSearchResultInfo = function(id)
            local l = world.listings[id]
            local info = { leaderName = l.leaderName, numMembers = l.numMembers, activityIDs = l.activityIDs,
                age = l.age, isDelisted = l.isDelisted == true, hasSelf = l.hasSelf == true,
                generalPlaystyle = l.generalPlaystyle or 0, comment = l.comment or "" }
            return client.lockdown and secretCopy(info) or info
        end,
        -- Member 1 is the leader; a group's others come from listing.memberList
        -- ({ { class, role, level } }), when the test gives them.
        GetSearchResultPlayerInfo = function(id, index)
            local l = world.listings[id]
            local member = (l.memberList or {})[index - 1]
            if index == 1 then
                member = { class = l.class or "PALADIN", role = l.assignedRole or "NONE", level = l.level,
                    area = l.area }
            end
            if not member then
                return nil
            end
            local info = { classFilename = member.class, assignedRole = member.role, level = member.level,
                areaName = member.area }
            return client.lockdown and secretCopy(info) or info
        end,
        GetSearchResultLeaderInfo = function(id)
            local l = world.listings[id]
            local info = { name = l.leaderName, level = l.level, lfgRoles = l.lfgRoles,
                classFilename = l.class or "PALADIN",
                assignedRole = l.assignedRole or "NONE", areaName = l.area }
            return client.lockdown and secretCopy(info) or info
        end,
    }
    env.ERR_DECLINE_GROUP_S = "%s declines your group invitation."
    env.ERR_INVITE_PLAYER_S = "You have invited %s to join your group."
    env.RANDOM_ROLL_RESULT = "%s rolls %d (%d-%d)"
    env.LOOT_ITEM = "%s receives loot: %s."
    env.LOOT_ITEM_MULTIPLE = "%s receives loot: %sx%d."
    env.LOOT_ITEM_SELF = "You receive loot: %s."
    env.LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
    env.ERR_QUEST_PUSH_TOO_FAR_S = "%s is too far away to receive your quest"
    env.ERR_QUEST_PUSH_BUSY_S = "%s is busy"
    env.ERR_GROUP_FULL = "Your party is full."
    env.GameFontNormalSmall = env.GameFontNormalSmall or { name = "GameFontNormalSmall" }
    env.ERR_ALREADY_IN_GROUP_S = "%s is already in a group."
    env.ERR_BAD_PLAYER_NAME_S = "Cannot find player '%s'."
    -- client.joinRefused: a code ("BANNED", ...) the server answers every
    -- join with, or true for no answer at all; client.refusalEvent: the event
    -- that brings it (CHAT_MSG_CHANNEL_NOTICE by default).
    env.JoinTemporaryChannel = function(name, password)
        client.joinAttempts = (client.joinAttempts or 0) + 1
        local state = world:channel(name, client.shard)
        if client.channels[name] then
            return 0
        end
        local refused = client.joinRefused or (state.bans[client.name] and "BANNED")
            or (#state.members > 0 and state.password ~= nil and state.password ~= password and "WRONG_PASSWORD")
        if refused then
            if refused ~= true then
                world:channelNotice({ client }, client.refusalEvent or "CHAT_MSG_CHANNEL_NOTICE", name, refused)
            end
            return 0
        end
        if not world.channelIds[name] then
            world.lastChannelId = (world.lastChannelId or 5) + 1
            world.channelIds[name] = world.lastChannelId
        end
        client.channels[name] = world.channelIds[name]
        if #state.members == 0 then
            state.owner = client.name
            state.password = password ~= "" and password or nil
        end
        state.members[#state.members + 1] = client
        world:channelNotice({ client }, "CHAT_MSG_CHANNEL_NOTICE", name, "YOU_CHANGED")
        return 0
    end
    -- WoW's own channels (LookingForGroup): joined by name, no owner or
    -- password; client.removedChannels: what ChatFrame_RemoveChannel took
    -- out of the chat tabs.
    env.JoinChannelByName = function(name)
        client.worldJoins = (client.worldJoins or 0) + 1
        if not client.channels[name] then
            world.lastChannelId = (world.lastChannelId or 5) + 1
            client.channels[name] = world.lastChannelId
        end
    end
    env.JoinPermanentChannel = function(name)
        env.JoinChannelByName(name)
    end
    env.GetChannelList = function()
        local list = {}
        for name, id in pairs(client.channels) do
            list[#list + 1] = id
            list[#list + 1] = name
            list[#list + 1] = false
        end
        return unpack(list)
    end
    env.EnumerateServerChannels = function()
        return "General", "LocalDefense", "LookingForGroup"
    end
    -- As WoW: id, name, instance id, communities channel; 0 and nil when not in it.
    env.GetChannelName = function(name)
        if client.channels[name] then
            return client.channels[name], name, 0, false
        end
        return 0, nil, 0, false
    end
    env.LeaveChannelByName = function(name)
        client.channels[name] = nil
        local state = world:channel(name, client.shard)
        for i, member in ipairs(state.members) do
            if member == client then
                table.remove(state.members, i)
            end
        end
        if #state.members == 0 then
            world.channelStates[string.lower(name) .. "@" .. tostring(client.shard or "")] = nil
        elseif state.owner == client.name then
            state.owner = not world.ownerStays and state.members[1].name or nil
            if state.owner then
                world:channelNotice(state.members, "CHAT_MSG_CHANNEL_NOTICE_USER", name, "OWNER_CHANGED", state.owner)
            end
        end
    end
    env.SetChannelPassword = function(name, password)
        local state = world:channel(name, client.shard)
        client.passwordSets = (client.passwordSets or 0) + 1
        if state.owner ~= client.name then
            world:channelNotice({ client }, "CHAT_MSG_CHANNEL_NOTICE_USER", name, "NOT_OWNER")
            return
        end
        state.password = password ~= "" and password or nil
        local by = client.firstNameNotices and string.match(client.name, "^(%S+)") or client.name
        world:channelNotice(state.members, "CHAT_MSG_CHANNEL_NOTICE_USER", name, "PASSWORD_CHANGED", by)
    end
    env.ChannelUnban = function(name, target)
        client.channelCalls = client.channelCalls or {}
        client.channelCalls[#client.channelCalls + 1] = "unban " .. tostring(target)
        if world:channel(name, client.shard).owner == client.name then
            world:channel(name, client.shard).bans[target] = nil
        end
    end
    env.ChannelUnmoderator = function(name, target)
        client.channelCalls = client.channelCalls or {}
        client.channelCalls[#client.channelCalls + 1] = "unmoderator " .. tostring(target)
        if world:channel(name, client.shard).owner == client.name then
            world:channel(name, client.shard).moderators[target] = nil
        end
    end
    -- The channels the client is in, by id, as WoW's channel list shows them.
    function client.displayChannels()
        local list = {}
        for name, id in pairs(client.channels) do
            list[#list + 1] = { name = name, id = id }
        end
        table.sort(list, function(a, b)
            return a.id < b.id
        end)
        return list
    end
    env.GetNumDisplayChannels = function()
        return #client.displayChannels()
    end
    env.GetChannelDisplayInfo = function(i)
        local entry = client.displayChannels()[i]
        if entry then
            return entry.name, false, false, entry.id, #world:channel(entry.name, client.shard).members, true,
                "CHANNEL_CATEGORY_CUSTOM", 1
        end
    end
    env.SetSelectedDisplayChannel = function() end
    -- client.rosterEmpty: how many more reads find the roster not loaded yet.
    env.GetNumChannelMembers = function(i)
        if (client.rosterEmpty or 0) > 0 then
            client.rosterEmpty = client.rosterEmpty - 1
            return 0
        end
        local entry = client.displayChannels()[i]
        return entry and #world:channel(entry.name, client.shard).members or 0
    end
    env.NUM_CHAT_WINDOWS = 1
    env.ChatFrame1 = {}
    client.removedChannels = {}
    env.ChatFrame_RemoveChannel = function(_, name)
        client.removedChannels[name] = true
    end
    env.ChatFrame_AddMessageEventFilter = function(event, filter)
        client.chatFilters[event] = client.chatFilters[event] or {}
        table.insert(client.chatFilters[event], filter)
    end
    env.PlaySound = function() end
    env.FlashClientIcon = function()
        client.flashes = (client.flashes or 0) + 1
    end
    env.SOUNDKIT = { READY_CHECK = 8960 }
    env.ACCEPT, env.DECLINE = "Accept", "Decline"
    env.SlashCmdList = {}
    env.issecretvalue = function(value)
        return rawequal(value, World.SECRET)
    end
    env.canaccessvalue = function(value)
        return not rawequal(value, World.SECRET)
    end
    return env
end

function World:addClient(name, opts)
    opts = opts or {}
    local client = setmetatable({
        name = name, level = opts.level or 18, inGroup = false, online = true,
        frames = {}, chat = {}, sent = {}, whispers = {}, invites = {}, channels = {}, sendResults = {},
        heldInvites = {}, answeredInvites = {}, refusedInvites = {}, guids = {},
        widgets = {}, party = {}, partyClasses = {}, offline = {}, isLeader = false, class = opts.class,
        searches = 0, searchCategories = {}, searchActivities = {}, blockedSearches = 0, roles = {}, roleSets = {},
        notices = {},
        applicants = {}, applicantInvites = {},
        noEyeTemplate = opts.noEyeTemplate, noDropdownButton = opts.noDropdownButton, chatFilters = {},
        version = opts.version, talents = opts.talents, trial = opts.trial, locale = opts.locale,
        inCombat = opts.inCombat,
        restrictions = {},
        questLog = opts.questLog or {}, positions = {}, mapInfo = {}, visible = {}, popups = {}, pushed = {},
        unitQuests = {},
        inspectTalents = {}, inspectItemLevels = {}, itemLevel = opts.itemLevel, inspects = {}, farAway = {},
        activityLevels = opts.activityLevels or World.ACTIVITY_LEVELS, journalEntrances = opts.journalEntrances or {},
        journalBosses = opts.journalBosses or {}, journalMaps = opts.journalMaps or {},
        withInset = opts.withInset,
        atlases = opts.atlases or {
            ["groupfinder-icon-role-large-tank"] = true, ["UI-LFG-RoleIcon-Tank"] = true,
        },
    }, Client)
    client.env = buildEnv(self, client)
    -- A client has used Forever Groups before, unless the test makes a fresh
    -- install (fresh = true: no saved variables at all), and has seen this
    -- version's What's new, unless it just updated (update = true).
    if opts.saved then
        client.env.ForeverGroupsDB = opts.saved.db
        client.env.ForeverGroupsCharDB = opts.saved.charDb
    elseif not opts.fresh and not opts.oldAddon then
        -- Most listed players are Paladins here: preferring other classes
        -- (on by default) is left to the tests that ask for it.
        client.env.ForeverGroupsDB = { noClassVariety = not opts.classVariety or nil,
            whatsNewSeen = not opts.update and tocVersion() or nil }
    end
    client.disabledAddOns, client.oldAddon = {}, opts.oldAddon
    if opts.oldAddon then
        client.env.DungeonQueueDB = opts.oldAddon.db
        client.env.DungeonQueueCharDB = opts.oldAddon.charDb
    end
    client.ns = {}
    for _, path in ipairs(tocFiles()) do
        local chunk = assert(loadfile(path))
        setfenv(chunk, client.env)
        chunk(ADDON, client.ns)
    end
    -- A joining player with no group to ask builds at once, unless the test
    -- is about waiting for groups listed later (waitForGroups = true).
    client.ns.Config.WAIT_FOR_NEW_GROUPS = opts.waitForGroups or false
    self.clients[#self.clients + 1] = client
    if opts.beforeLogin then
        opts.beforeLogin(client)
    end
    client:fire("ADDON_LOADED", ADDON)
    client:fire("PLAYER_LOGIN")
    -- opts.loading: the test fires PLAYER_ENTERING_WORLD itself, after what
    -- WoW reports while still loading.
    if not opts.loading then
        client:fire("PLAYER_ENTERING_WORLD")
    end
    return client
end

return World
