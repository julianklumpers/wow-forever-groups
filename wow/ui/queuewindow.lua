local _, ns = ...

local L = ns.L

local Widgets = ns.Widgets
local Dungeons = ns.Dungeons
local Playstyles = ns.Playstyles

-- Who is looking right now: Forever Groups players in the queue, and the solo
-- players listed in WoW's Group Finder for the dungeons you are looking for.
local QueueWindow = {}

local WIDTH = 560
local ROW_HEIGHT = 18

local frame
local sections = {}
local wheelSearching = false
local wheelBlocked = false
-- "dungeons" or "quests": the main window's tab when the window opened.
local mode = "dungeons"
local setMode
local paintFilterBoxes
local openPlaces

-- The group quests this player is looking for: the questing queue's, else
-- the ones ticked on the Quests tab; as a set of quest keys.
function QueueWindow.wantedQuests()
    local entry = ns.questEngine and ns.questEngine.myEntry
    local keys = entry and entry.dungeons or (ns.WindowParts.tickedQuestKeys and ns.WindowParts.tickedQuestKeys()) or {}
    local wanted = {}
    for _, key in ipairs(keys) do
        wanted[key] = true
    end
    return wanted
end

-- The zones of those quests (zone name => true) and as a list. With
-- forLevel and no such quest, every zone the Group Finder suggests for the
-- player's level instead, so the window shows questing there; with a quest
-- ticked only its zone, as the Group Finder cannot tell who does which quest.
local function zonesOf(wanted, forLevel)
    local set, list = {}, {}
    local function add(zone)
        if zone and not set[zone] then
            set[zone] = true
            list[#list + 1] = zone
        end
    end
    for _, quest in ipairs(ns.Quests.groupQuests()) do
        if wanted[quest.key] then
            add(quest.zone)
        end
    end
    if forLevel and #list == 0 then
        for _, zone in ipairs(ns.LfgList.zonesForLevel(ns.Party.playerLevel() or 1)) do
            add(zone)
        end
    end
    return set, list
end

-- Searches the Group Finder for what the window shows when its results are
-- older than `age` seconds; only from player input.
-- subject: "dungeons", "quests" or "battlegrounds"; the window's own by
-- default.
function QueueWindow.searchIfStale(age, subject)
    subject = subject or mode
    if subject == "battlegrounds" then
        if ns.LfgList.secondsSinceBattlegroundSearch() < age then
            return false
        end
        return ns.LfgList.searchBattlegrounds()
    end
    if subject ~= "quests" then
        return ns.LfgList.searchIfStale(age)
    end
    if ns.LfgList.secondsSinceZoneSearch() < age then
        return false
    end
    local _, zones = zonesOf(QueueWindow.wantedQuests(), true)
    return ns.LfgList.searchZones(zones)
end

-- Every click or scroll in this window is player input, so it can refresh
-- the Group Finder results when they are older than `age` seconds.
local function onInput(age)
    if not ns.Input.run() then
        QueueWindow.searchIfStale(age)
    end
end

-- "RoL, WC, DM", or the first few and "+N" for a long list, so a row stays
-- one line.
local MAX_NAMES = 3

local function shortNames(ids)
    local names = {}
    for i, id in ipairs(ids) do
        if i > MAX_NAMES and #ids > MAX_NAMES + 1 then
            names[#names + 1] = "+" .. (#ids - MAX_NAMES)
            break
        end
        local dungeon = Dungeons.get(id)
        names[#names + 1] = dungeon and dungeon.short or id
    end
    return table.concat(names, ", ")
end

-- "Hogger", or "Hogger +2" for more quests, so a row stays one line.
local function shortQuests(keys)
    if #keys == 0 then
        return ""
    end
    local first = ns.Quests.nameOf(keys[1])
    return #keys > 1 and string.format("%s +%d", first, #keys - 1) or first
end

-- The Dungeons column: dungeons, for quests the quests (Forever Groups) or
-- the zones (WoW's Group Finder), for battlegrounds their short names.
local function areaText(ids, zones, battlegrounds)
    if mode == "battlegrounds" then
        local names = {}
        for i, id in ipairs(battlegrounds or ids or {}) do
            local battleground = ns.Battlegrounds.get(ns.Battlegrounds.parseKey(id) or id)
            names[i] = battleground and battleground.short or tostring(id)
        end
        return table.concat(names, ", ")
    end
    if mode ~= "quests" then
        return shortNames(ids or {})
    end
    if zones then
        return table.concat(zones, ", ")
    end
    return shortQuests(ids or {})
end

local function sharesDungeon(ids, wanted)
    for _, id in ipairs(ids or {}) do
        if wanted[id] then
            return true
        end
    end
    return false
end

-- What the Group Finder lists for the window's subject: the dungeon
-- listings for the wanted dungeons, or the zone listings ("Quests & Zones")
-- in the zones of the wanted quests. Returns the listings and a match test.
local function sameBracket(listing)
    return ns.Battlegrounds.sameBracket(listing.level, ns.Party.playerLevel())
end

local function finderSource(subject)
    if subject == "battlegrounds" then
        local wanted = QueueWindow.wantedBattlegrounds()
        return (ns.LfgList.battlegroundListings()), function(listing)
            return sharesDungeon(listing.battlegrounds, wanted) and sameBracket(listing)
        end
    end
    if subject == "quests" then
        local zones = zonesOf(QueueWindow.wantedQuests(), true)
        return (ns.LfgList.zoneListings()), function(listing)
            return sharesDungeon(listing.zones, zones)
        end
    end
    local wanted = QueueWindow.wantedDungeons()
    return (ns.LfgList.listings()), function(listing)
        return sharesDungeon(listing.dungeons, wanted)
    end
end

-- The dungeons this player is looking for: the queue entry's, else the ones
-- ticked in the main window.
function QueueWindow.wantedDungeons()
    local entry = ns.engine and ns.engine.myEntry
    local ids = entry and entry.dungeons or ns.Window.selectedDungeonIds()
    local wanted = {}
    for _, id in ipairs(ids) do
        wanted[id] = true
    end
    return wanted
end

-- The battlegrounds ticked in the main window.
function QueueWindow.wantedBattlegrounds()
    local wanted = {}
    for _, id in ipairs(ns.Window.selectedBattlegroundIds()) do
        wanted[id] = true
    end
    return wanted
end

local function isQuests(subject)
    return subject == "quests" or subject == "quest"
end

-- Playstyles are for dungeons only; quest and battleground listings are
-- never filtered on it.
local function styleFits(listing, subject)
    return isQuests(subject) or subject == "battlegrounds" or ns.Playstyle.fits(listing.playstyle, ns.Playstyle.mine())
end

-- Listed groups (not solo, not full) for the wanted dungeons (or, with
-- subject "quests", in the zones of the wanted quests).
function QueueWindow.groupFinderGroups(subject)
    local listings, matches = finderSource(subject)
    local result = {}
    if not ns.Features.groupFinder() then
        return result
    end
    for _, listing in ipairs(listings) do
        local room
        if subject == "battlegrounds" then
            room = (listing.open or 0) > 0
        else
            room = (listing.members or 1) < 5
        end
        if not listing.solo and room and listing.leader ~= ns.selfName
            and matches(listing) and styleFits(listing, subject) then
            result[#result + 1] = listing
        end
    end
    return result
end

-- Listed groups for the given dungeons ({ [id] = true }) that still need one
-- of the player's roles; empty without roles, with the Group Finder off, or
-- when the player would like to lead (then they build their own group).
-- subject "quests": wanted is a set of quest keys, matched by their zones.
local function needingMe(wanted, subject, roles)
    local result = {}
    if subject == "battlegrounds" then
        for _, listing in ipairs((ns.LfgList.battlegroundListings())) do
            if not listing.solo and (listing.open or 0) > 0 and listing.leader ~= ns.selfName and sameBracket(listing)
                and sharesDungeon(listing.battlegrounds, wanted) then
                result[#result + 1] = listing
            end
        end
        return result
    end
    local listings, field = ns.LfgList.listings(), "dungeons"
    if isQuests(subject) then
        listings, field, wanted = (ns.LfgList.zoneListings()), "zones", (zonesOf(wanted, subject == "quests"))
    end
    for _, listing in ipairs(listings) do
        local needs = false
        for role in string.gmatch(roles, ".") do
            needs = needs or (listing.remaining and (listing.remaining[role] or 0) > 0)
        end
        if needs and not listing.solo and (listing.members or 1) < 5 and listing.leader ~= ns.selfName
            and sharesDungeon(listing[field], wanted) and styleFits(listing, subject) then
            result[#result + 1] = listing
        end
    end
    return result
end

local EMPTY = {}
local cachedResult

local function wantedKey(wanted)
    local ids = {}
    for id in pairs(wanted) do
        ids[#ids + 1] = id
    end
    table.sort(ids)
    return table.concat(ids, ",")
end


function QueueWindow.groupsNeedingMe(wanted, subject)
    local roles = ns.charDb and ns.charDb.lastRoles
    local leading = ns.charDb[(isQuests(subject) and "wantsLeadQuests")
        or (subject == "battlegrounds" and "wantsLeadBattlegrounds") or "wantsLead"]
    -- A battleground group takes any role.
    if subject == "battlegrounds" then
        roles = roles or ""
    end
    if not roles or not ns.Features.groupFinder() or not ns.Features.apply() or leading then
        return EMPTY
    end
    return cachedResult("needing:" .. (subject or "dungeons") .. ":" .. roles, wanted, function()
        return needingMe(wanted, subject, roles)
    end)
end

-- Solo Group Finder listings for the wanted dungeons (or quest zones),
-- longest listed first.
function QueueWindow.groupFinderPlayers(subject)
    local listings, matches = finderSource(subject)
    local result = {}
    if not ns.Features.groupFinder() then
        return result
    end
    for _, listing in ipairs(listings) do
        if listing.solo and listing.name ~= ns.selfName and matches(listing) and styleFits(listing, subject) then
            result[#result + 1] = listing
        end
    end
    table.sort(result, function(a, b)
        return (a.age or 0) > (b.age or 0)
    end)
    return result
end

-- Counts are kept until the Group Finder results, the queue or the
-- player's playstyle change: the window asks for them every second, per row.
local countCache, countToken = {}, nil

-- A result kept per kind and wanted set until anything it depends on changes.
function cachedResult(kind, wanted, compute)
    local engine = ns.engine
    local _, zonesAt = ns.LfgList.zoneListings()
    local token = string.format("%d:%d:%d:%d:%d:%s:%s:%d:%s", ns.LfgList.version(),
        engine and engine.queue.version or -1, ns.questEngine and ns.questEngine.queue.version or -1,
        ns.bgEngine and ns.bgEngine.queue.version or -1, ns.Playstyle.mine(),
        tostring(ns.Features.groupFinder()), tostring(zonesAt), ns.Party.playerLevel() or 0,
        tostring(ns.MatchLanguages.wireText()))
    if token ~= countToken then
        countCache, countToken = {}, token
    end
    local key = kind .. ":" .. wantedKey(wanted)
    if not countCache[key] then
        countCache[key] = compute()
    end
    return countCache[key]
end

local function countLooking(wanted, subject)
    local counts = { T = 0, H = 0, D = 0 }
    local function add(roles)
        for role in pairs(counts) do
            if string.find(roles, role, 1, true) then
                counts[role] = counts[role] + 1
            end
        end
    end
    if subject == "battlegrounds" then
        for _, listing in ipairs(ns.Features.groupFinder() and (ns.LfgList.battlegroundListings()) or {}) do
            if listing.solo and listing.name ~= ns.selfName and sameBracket(listing)
                and sharesDungeon(listing.battlegrounds, wanted) then
                add(listing.roles)
            end
        end
        local keys = {}
        for id in pairs(wanted) do
            local key = ns.Battlegrounds.key(id, ns.Party.playerLevel())
            if key then
                keys[key] = true
            end
        end
        for _, entry in ipairs(ns.bgEngine and ns.bgEngine.queue:list() or {}) do
            if entry.id ~= ns.selfName and sharesDungeon(entry.dungeons, keys)
                and ns.bgEngine:sharesLanguage(entry) then
                for _, member in ipairs(entry.members) do
                    add(member.roles)
                end
            end
        end
        return counts
    end
    local quests = subject == "quests" or subject == "quest"
    local engine = quests and ns.questEngine or ns.engine
    local style = ns.Playstyle.mine()
    local listings, field, areas = ns.LfgList.listings(), "dungeons", wanted
    if quests then
        listings, field, areas = (ns.LfgList.zoneListings()), "zones", (zonesOf(wanted, subject == "quests"))
    end
    if engine then
        for _, entry in ipairs(engine.queue:list()) do
            local mine = engine.myEntry and entry.id == engine.myEntry.id
            if not mine and sharesDungeon(entry.dungeons, wanted)
                and Playstyles.compatible(entry.playstyle, style) and engine:sharesLanguage(entry) then
                for _, member in ipairs(entry.members) do
                    add(member.roles)
                end
            end
        end
    end
    for _, listing in ipairs(ns.Features.groupFinder() and listings or {}) do
        if listing.solo and listing.name ~= ns.selfName and sharesDungeon(listing[field], areas)
            and styleFits(listing, subject) then
            add(listing.roles)
        end
    end
    return counts
end

-- Other players looking for any of the wanted dungeons (a set of ids), in
-- the Forever Groups queue and solo in WoW's Group Finder. A player who can
-- play several roles counts for each. The result is shared: read it only.
-- subject "quests": wanted is a set of quest keys (the questing queue, and
-- solo players listed in those quests' zones).
function QueueWindow.lookingCounts(wanted, subject)
    return cachedResult("looking:" .. (subject or "dungeons"), wanted, function()
        return countLooking(wanted, subject)
    end)
end

-- Whether the counts for quests can be told: WoW's Group Finder is off (only
-- Forever Groups counts) or the quests' zones were searched. With a zone:
-- whether that zone was (a zone the Group Finder has no activity for can
-- only count Forever Groups players).
function QueueWindow.questCountsKnown(zone)
    if not ns.Features.groupFinder() then
        return true
    end
    if zone then
        return not ns.LfgList.zoneActivity(zone) or ns.LfgList.zoneSearched(zone)
    end
    local _, zonesAt = ns.LfgList.zoneListings()
    return zonesAt ~= nil
end

-- The table's columns, x within a row (rows start 22 px in from the frame).
-- A column with a sort key sorts the list when its header is clicked.
-- Role: what the players can play (a party or group: the roles in it);
-- Needs: the places a party or group still has open, empty for a solo player.
local ROW_LEFT = 25
local ROW_WIDTH = WIDTH - 46
local NAME_X, CLASSES_X, NEEDS_X, LEVEL_X, DUNGEONS_X, TIME_WIDTH = 54, 184, 252, 310, 348, 48
local BADGE_SIZE = 12
local WISH_ICON, WISH_STEP, MAX_WISH_ICONS = 12, 13, 4
-- Where a row comes from, an icon at its far right: Forever Groups' queue or
-- WoW's Group Finder.
local SOURCE_WIDTH = 16
local SOURCES = {
    addon = { texture = Widgets.ICON },
    finder = { texture = "Interface\\LFGFrame\\LFG-Eye", coords = { 0, 0.125, 0, 0.25 } },
}
local CLASS_ICON, CLASS_STEP, MAX_CLASSES = 12, 13, 5
local COLUMNS = {
    { label = "Roles", x = 0, width = 46, sort = "role" },
    { label = "Name", x = NAME_X, width = CLASSES_X - NAME_X - 4, sort = "name" },
    { label = "Classes", x = CLASSES_X, width = NEEDS_X - CLASSES_X - 4 },
    { label = "Needs", x = NEEDS_X, width = LEVEL_X - NEEDS_X - 4, sort = "needs" },
    { label = "Lvl", x = LEVEL_X, width = 38, sort = "level", descending = true },
    { label = "Dungeons", x = DUNGEONS_X, width = 120 },
    { label = "Time", right = true, width = TIME_WIDTH, sort = "waiting", descending = true },
}
local TOP = 0
local EXPECTED = { T = 1, H = 1, D = 3 }

-- How a table is sorted: each table keeps its own column and order, until
-- the game is closed or reloaded.
local sorts = {}

local function sortOf(key)
    local chosen = sorts[key]
    return chosen and chosen.key or "role", chosen and chosen.reverse or false
end

-- A row of column headers right above a list's cells; clicking one sorts
-- that list by it, clicking it again reverses the order.
local function buildHeaders(section)
    section.columns = {}
    for _, column in ipairs(COLUMNS) do
        local header = CreateFrame("Button", nil, frame)
        header:SetSize(column.width, 16)
        header.column = column
        header.label = Widgets.text(header, "GameFontNormalSmall", column.right and "RIGHT" or "LEFT")
        header.label:SetAllPoints()
        header.label:SetText(L[column.label])
        header.arrow = header:CreateTexture(nil, "ARTWORK")
        header.arrow:SetSize(12, 12)
        header.arrow:Hide()
        header.sort = column.sort
        if column.sort then
            header:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
            header:SetScript("OnClick", function()
                local key, reverse = sortOf(section.key)
                sorts[section.key] = { key = column.sort, reverse = key == column.sort and not reverse }
                onInput(10)
                QueueWindow.refresh()
            end)
            header:SetScript("OnEnter", function(self)
                if GameTooltip then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:SetText(string.format(L["Sort by %s"], self.label:GetText() or ""), 1, 0.82, 0)
                    GameTooltip:AddLine(L["Click again to reverse the order."], 1, 1, 1, true)
                    GameTooltip:Show()
                end
            end)
            header:SetScript("OnLeave", function()
                if GameTooltip then
                    GameTooltip:Hide()
                end
            end)
        end
        section.columns[#section.columns + 1] = header
    end
    section.line = frame:CreateTexture(nil, "ARTWORK")
    section.line:SetHeight(1)
    section.line:SetColorTexture(1, 1, 1, 0.15)
end

-- Tables fold to their caption and a summary. By default the half that
-- fits what you do is open: players when you'd like to lead (you build a
-- group), groups when you don't (you look for a place in one). A table you
-- fold or open yourself stays so, separately for leading and not leading.
-- Both tables are open until folded by hand; a fold stays, also when the
-- player switches between joining and leading. (A fold saved per join/lead
-- before is dropped.)
local function folds()
    local saved = ns.db.queueFold
    if type(saved) ~= "table" or type(saved.join) == "table" or type(saved.lead) == "table" then
        saved = {}
        ns.db.queueFold = saved
    end
    return saved
end

local function isFolded(section)
    return folds()[section.key] == true
end

local function toggleFold(section)
    folds()[section.key] = not isFolded(section)
    QueueWindow.refresh()
end

local function buildSection(title, rows, key, kind)
    local section = { rows = {}, offset = 0, items = {}, maxRows = rows, key = key, kind = kind }
    -- The list's caption (a fold button), then its column headers, then its rows.
    section.caption = CreateFrame("Button", nil, frame)
    section.caption:SetSize(WIDTH - 60, 16)
    section.caption.icon = section.caption:CreateTexture(nil, "ARTWORK")
    section.caption.icon:SetSize(12, 12)
    section.caption.icon:SetPoint("LEFT", 0, 0)
    section.caption:SetScript("OnClick", function()
        if #section.items > 0 then
            toggleFold(section)
        end
    end)
    section.header = Widgets.text(section.caption, "GameFontNormalSmall")
    section.header:SetText(L[title])
    section.header:SetPoint("LEFT", section.caption.icon, "RIGHT", 5, 0)
    section.header:SetWordWrap(false)
    section.summary = Widgets.text(section.caption, "GameFontDisableSmall")
    section.summary:SetPoint("LEFT", section.header, "RIGHT", 6, 0)
    section.summary:SetWordWrap(false)
    buildHeaders(section)
    section.area = CreateFrame("Frame", nil, frame)
    section.area:SetSize(WIDTH - 36, rows * ROW_HEIGHT)
    section.area:EnableMouseWheel(true)
    section.area:SetScript("OnMouseWheel", function(_, delta)
        local most = math.max(0, #section.items - section.maxRows)
        section.offset = math.min(most, math.max(0, section.offset - delta * 3))
        if not wheelBlocked then
            wheelSearching = true
            QueueWindow.searchIfStale(10)
            wheelSearching = false
        end
        QueueWindow.refresh()
    end)
    section.track = section.area:CreateTexture(nil, "BACKGROUND")
    section.track:SetWidth(4)
    section.track:SetColorTexture(1, 1, 1, 0.08)
    section.thumb = section.area:CreateTexture(nil, "ARTWORK")
    section.thumb:SetWidth(4)
    section.thumb:SetColorTexture(1, 0.82, 0, 0.6)
    -- WoW's own scroll bar (MinimalScrollBar, seen working with /fgp
    -- scrollbar): drag its thumb or click its arrows. The thin track above
    -- stands in on a client without it.
    local ok, bar = pcall(CreateFrame, "EventFrame", nil, section.area, "MinimalScrollBar")
    if ok and bar and type(bar.SetScrollPercentage) == "function" and type(bar.RegisterCallback) == "function" then
        section.bar = bar
        bar:Hide()
        local events = _G.BaseScrollBoxEvents
        bar:RegisterCallback((events and events.OnScroll) or "OnScroll", function(_, percentage)
            if section.painting then
                return
            end
            local most = math.max(0, #section.items - section.maxRows)
            local offset = math.floor((tonumber(percentage) or 0) * most + 0.5)
            if offset ~= section.offset then
                section.offset = offset
                QueueWindow.refresh()
            end
        end, section)
    elseif ok and bar then
        bar:Hide()
    end
    for i = 1, rows do
        local row = CreateFrame("Frame", nil, section.area)
        row:SetSize(WIDTH - 46, ROW_HEIGHT)
        row:SetPoint("TOPLEFT", section.area, "TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
        row.icons, row.needs = {}, {}
        for j, role in ipairs(Widgets.ROLES) do
            row.icons[j] = Widgets.roleIcon(row, role, 14)
            row.icons[j]:SetPoint("LEFT", (j - 1) * 15, 0)
            row.needs[j] = Widgets.roleIcon(row, role, 14)
            row.needs[j]:SetPoint("LEFT", NEEDS_X + (j - 1) * 15, 0)
            -- How many of that role, on the icon's top right corner, from 2 up.
            for _, icon in ipairs({ row.icons[j], row.needs[j] }) do
                icon.count = Widgets.text(row, "GameFontHighlightSmall")
                local font = GameFontHighlightSmall and GameFontHighlightSmall.GetFont
                    and GameFontHighlightSmall:GetFont()
                if font and icon.count.SetFont then
                    icon.count:SetFont(font, 8, "OUTLINE")
                end
                icon.count:SetPoint("TOPRIGHT", icon, "TOPRIGHT", 3, 2)
            end
        end
        -- A party's wished classes in the Needs column (paintNeeds).
        -- Per place a class icon and a role icon of its own: a role icon
        -- follows the role icon style, a class icon must not.
        row.wishIcons, row.wishRoles = {}, {}
        for j = 1, MAX_WISH_ICONS do
            local icon = row:CreateTexture(nil, "ARTWORK")
            icon:SetSize(WISH_ICON, WISH_ICON)
            icon:SetPoint("LEFT", NEEDS_X + (j - 1) * WISH_STEP, 0)
            icon:Hide()
            row.wishIcons[j] = icon
            local role = Widgets.roleIcon(row, "D", WISH_ICON)
            role:SetPoint("LEFT", NEEDS_X + (j - 1) * WISH_STEP, 0)
            role:Hide()
            row.wishRoles[j] = role
        end
        row.wishMore = Widgets.text(row, "GameFontDisableSmall")
        -- Right-click: whisper or invite the player.
        row:EnableMouse(true)
        row.hover = row:CreateTexture(nil, "BACKGROUND")
        row.hover:SetAllPoints()
        row.hover:SetColorTexture(1, 1, 1, 0.06)
        row.hover:Hide()
        row:SetScript("OnEnter", function(self)
            self.hover:SetShown(self.item ~= nil and self.item.player ~= nil)
            QueueWindow.showRowTooltip(self, self.item)
        end)
        row:SetScript("OnLeave", function(self)
            self.hover:Hide()
            if GameTooltip then
                GameTooltip:Hide()
            end
        end)
        row:SetScript("OnMouseUp", function(self, button)
            if button == "RightButton" and self.item and self.item.player then
                QueueWindow.openMenu(self, self.item)
            end
        end)
        -- Fixed columns: roles, needs, name, level, dungeons, time.
        row.name = Widgets.text(row, "GameFontHighlightSmall")
        row.name:SetPoint("LEFT", NAME_X, 0)
        row.name:SetWidth(CLASSES_X - NAME_X - 4)
        row.badge = row:CreateTexture(nil, "ARTWORK")
        row.badge:SetSize(BADGE_SIZE, BADGE_SIZE)
        row.badge:SetPoint("LEFT", NAME_X, 0)
        row.badge:Hide()
        row.classIcons = {}
        for j = 1, MAX_CLASSES do
            local icon = row:CreateTexture(nil, "ARTWORK")
            icon:SetSize(CLASS_ICON, CLASS_ICON)
            icon:SetPoint("LEFT", CLASSES_X + (j - 1) * CLASS_STEP, 0)
            icon:Hide()
            row.classIcons[j] = icon
        end
        row.name:SetWordWrap(false)
        row.level = Widgets.text(row, "GameFontHighlightSmall")
        row.level:SetPoint("LEFT", LEVEL_X, 0)
        row.level:SetWidth(DUNGEONS_X - LEVEL_X - 4)
        row.dungeons = Widgets.text(row, "GameFontHighlightSmall")
        row.dungeons:SetPoint("LEFT", DUNGEONS_X, 0)
        row.dungeons:SetWidth(ROW_WIDTH - DUNGEONS_X - TIME_WIDTH - SOURCE_WIDTH - 6)
        row.dungeons:SetWordWrap(false)
        row.time = Widgets.text(row, "GameFontHighlightSmall", "RIGHT")
        row.time:SetPoint("RIGHT", -4 - SOURCE_WIDTH, 0)
        row.source = row:CreateTexture(nil, "ARTWORK")
        row.source:SetSize(12, 12)
        row.source:SetPoint("RIGHT", -2, 0)
        row.time:SetWidth(TIME_WIDTH)
        for _, column in ipairs({ row.level, row.dungeons, row.time }) do
            column:SetTextColor(0.75, 0.75, 0.75)
        end
        section.rows[i] = row
    end
    section.more = Widgets.text(frame, "GameFontDisableSmall")
    return section
end

-- counts (optional): { T = n, H = n, D = n }; a number shows from 2 up.
-- The Needs column when a party wishes for classes: per open place of a role
-- the classes wished for, else the role (open to any class); four icons,
-- else three and "+n".
local function paintNeeds(row, wishes)
    local shown = 0
    local room = #wishes > MAX_WISH_ICONS and MAX_WISH_ICONS - 1 or #wishes
    for j, wish in ipairs(wishes) do
        if j > room then
            break
        end
        if wish.class then
            row.wishIcons[j]:SetAtlas("classicon-" .. string.lower(wish.class))
        else
            Widgets.setRoleIcon(row.wishRoles[j], wish.role)
        end
        row.wishIcons[j]:SetShown(wish.class ~= nil)
        row.wishRoles[j]:SetShown(wish.class == nil)
        shown = j
    end
    for j = shown + 1, MAX_WISH_ICONS do
        row.wishIcons[j]:Hide()
        row.wishRoles[j]:Hide()
    end
    row.wishMore:SetShown(#wishes > room)
    if #wishes > room then
        row.wishMore:SetText("+" .. (#wishes - room))
        row.wishMore:ClearAllPoints()
        row.wishMore:SetPoint("LEFT", NEEDS_X + room * WISH_STEP, 0)
    end
end

local function paintIcons(icons, roles, counts)
    local shown = 0
    for _, role in ipairs(Widgets.ROLES) do
        if string.find(roles, role, 1, true) then
            shown = shown + 1
            Widgets.setRoleIcon(icons[shown], role)
            icons[shown]:Show()
            local count = counts and counts[role] or 0
            icons[shown].count:SetText(count >= 2 and tostring(count) or "")
            icons[shown].count:Show()
        end
    end
    for j = shown + 1, 3 do
        icons[j]:Hide()
        icons[j].count:Hide()
    end
end

-- Under the player's class wishes (dungeons) or level limit (dungeons,
-- quests): a solo player outside the limit, or whose class has no free place
-- for a role they play, shows faded.
-- Returns why, for the row's tooltip, or nil when the player fits.
local function limitText(limit)
    if limit.min > 0 and limit.max > 0 then
        return string.format("%d-%d", limit.min, limit.max)
    elseif limit.min > 0 then
        return string.format(L["from %d"], limit.min)
    end
    return string.format(L["up to %d"], limit.max)
end

-- The level limit and free places are the same for every row of one
-- refresh: worked out once (limits), not per row.
local function limits()
    return {
        level = (mode == "dungeons" or mode == "quests") and ns.PartyLevels.rules(mode) or nil,
        places = mode == "dungeons" and ns.Filler.freePlaces() or nil,
    }
end

local function unwanted(roles, class, level, rules)
    local limit = rules.level
    if limit and not ns.Levels.fits(limit, level) then
        return string.format(L["Outside your level limit (%s)."], limitText(limit))
    end
    local places = rules.places
    if not places or ns.Compose.fitsPlaces(places, { { roles = roles or "", class = class } }) then
        return nil
    end
    return L["Your party has no place left for this class."]
end

local function paintRow(row, item)
    row.item = item
    row:SetAlpha(item.unwanted and 0.4 or 1)
    local name, color = item.name, item.color
    paintIcons(row.icons, item.roles)
    if item.wishes then
        paintIcons(row.needs, "")
        paintNeeds(row, item.wishes)
    else
        paintIcons(row.needs, item.needs or "", item.needCounts)
        paintNeeds(row, {})
    end
    row.name:SetText(name)
    row.name:SetTextColor(color[1], color[2], color[3])
    -- Before the name: a crown for a group (its row is its leader's name, its
    -- members' classes in the Classes column), a player's class icon.
    local group = item.group ~= nil or item.party ~= nil
    local playerAtlas = not group and item.classes and item.classes[1]
        and "classicon-" .. string.lower(item.classes[1])
    local badge = group or (playerAtlas and Widgets.atlasExists(playerAtlas))
    if group then
        row.badge:SetTexture("Interface\\GroupFrame\\UI-Group-LeaderIcon")
    elseif badge then
        row.badge:SetAtlas(playerAtlas)
    end
    row.badge:SetShown(badge and true or false)
    local indent = badge and BADGE_SIZE + 3 or 0
    row.name:ClearAllPoints()
    row.name:SetPoint("LEFT", NAME_X + indent, 0)
    row.name:SetWidth(CLASSES_X - NAME_X - 4 - indent)
    local shown = 0
    for _, class in ipairs(group and item.classes or {}) do
        local atlas = "classicon-" .. string.lower(class)
        if shown < MAX_CLASSES and Widgets.atlasExists(atlas) then
            shown = shown + 1
            row.classIcons[shown]:SetAtlas(atlas)
            row.classIcons[shown]:Show()
        end
    end
    for j = shown + 1, MAX_CLASSES do
        row.classIcons[j]:Hide()
    end
    row.level:SetText(item.levelText or (item.level and tostring(item.level)) or "")
    row.dungeons:SetText(item.dungeonText)
    row.time:SetText(item.time)
    local source = SOURCES[item.source]
    row.source:SetShown(source ~= nil)
    if source then
        row.source:SetTexture(source.texture)
        row.source:SetTexCoord(unpack(source.coords or { 0, 1, 0, 1 }))
    end
    row:Show()
end

-- Shows a window of the section's rows starting at its scroll offset;
-- the mouse wheel scrolls. Returns the new y.
-- "5 tanks, 2 healers, 16 DPS" for players; "2 need a tank, 12 need DPS"
-- for groups: what a folded table holds.
local function summarize(section, items)
    local counts = { T = 0, H = 0, D = 0 }
    for _, item in ipairs(items) do
        local letters = section.kind == "groups" and (item.needs or "") or item.roles
        for _, role in ipairs(Widgets.ROLES) do
            if string.find(letters, role, 1, true) then
                counts[role] = counts[role] + 1
            end
        end
    end
    local words = ns.WindowParts.ROLE_COUNTS
    if section.kind == "groups" then
        words = ns.Locale.mark({ T = { "%d need a tank", "%d need a tank" },
            H = { "%d need a healer", "%d need a healer" }, D = { "%d need DPS", "%d need DPS" } })
    end
    local parts = {}
    for _, role in ipairs(Widgets.ROLES) do
        if counts[role] > 0 then
            parts[#parts + 1] = ns.Locale.count(counts[role], words[role][1], words[role][2])
        end
    end
    return #parts > 0 and ("·  " .. table.concat(parts, ", ")) or ""
end

local function fillSection(section, y, items, empty)
    section.items = items
    local ROWS = section.maxRows
    section.offset = math.min(section.offset, math.max(0, #items - ROWS))
    section.caption:ClearAllPoints()
    section.caption:SetPoint("TOPLEFT", frame, "TOPLEFT", ROW_LEFT, y - 2)
    local folded = #items > 0 and isFolded(section)
    section.caption.icon:SetShown(#items > 0)
    section.caption.icon:SetTexture(folded and "Interface\\Buttons\\UI-PlusButton-Up"
        or "Interface\\Buttons\\UI-MinusButton-Up")
    local faded = false
    for _, item in ipairs(items) do
        faded = faded or (item.unwanted and true or false)
    end
    section.summary:SetText(folded and summarize(section, items)
        or (faded and ("·  " .. L["faded: outside your limits"])) or "")
    local room = section.caption:GetWidth()
    if type(room) == "number" then
        section.summary:SetWidth(math.max(1, room - 23 - math.ceil(section.header:GetStringWidth() or 0)))
    end
    if folded then
        section.line:Hide()
        section.area:Hide()
        section.more:Hide()
        for _, header in ipairs(section.columns) do
            header:Hide()
        end
        return y - 26
    end
    section.area:Show()
    section.more:Show()
    y = y - 20
    -- "Needs" only heads a table that holds a party or group; its space
    -- stays, so the columns of all tables line up.
    local anyNeeds = false
    for _, item in ipairs(items) do
        anyNeeds = anyNeeds or (item.needs or "") ~= ""
    end
    -- An empty table is just its caption and a line of text.
    local listed = #items > 0 and section.area:IsShown()
    section.line:SetShown(listed)
    for _, header in ipairs(section.columns) do
        header:SetShown(listed and not header.unused and (header.column.sort ~= "needs" or anyNeeds))
        header:ClearAllPoints()
        if header.column.right then
            header:SetPoint("TOPRIGHT", frame, "TOPLEFT", ROW_LEFT + ROW_WIDTH - 4 - SOURCE_WIDTH, y)
        else
            header:SetPoint("TOPLEFT", frame, "TOPLEFT", ROW_LEFT + header.column.x, y)
        end
    end
    section.line:ClearAllPoints()
    section.line:SetPoint("TOPLEFT", frame, "TOPLEFT", ROW_LEFT, y - 17)
    section.line:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -(WIDTH - ROW_LEFT - ROW_WIDTH) + 2, y - 17)
    if listed then
        y = y - 21
    end
    local visible = math.min(#items, ROWS)
    section.area:ClearAllPoints()
    section.area:SetPoint("TOPLEFT", frame, "TOPLEFT", ROW_LEFT, y)
    section.area:SetHeight(math.max(1, visible) * ROW_HEIGHT)
    for i, row in ipairs(section.rows) do
        local item = items[section.offset + i]
        if item and i <= visible then
            paintRow(row, item)
        else
            row:Hide()
        end
    end
    local scrolls = #items > ROWS
    local bar = section.bar
    section.track:SetShown(scrolls and not bar)
    section.thumb:SetShown(scrolls and not bar)
    if bar then
        bar:SetShown(scrolls)
    end
    if scrolls and bar then
        local most = #items - ROWS
        bar:ClearAllPoints()
        bar:SetPoint("TOPRIGHT", section.area, "TOPRIGHT", 0, 0)
        bar:SetHeight(visible * ROW_HEIGHT)
        -- Setting it calls back with the same place: not a scroll.
        section.painting = true
        bar:SetVisibleExtentPercentage(ROWS / #items)
        bar:SetPanExtentPercentage(1 / most)
        bar:SetScrollPercentage(section.offset / most)
        section.painting = false
    elseif scrolls then
        local height = visible * ROW_HEIGHT
        local thumb = math.max(12, height * ROWS / #items)
        section.track:ClearAllPoints()
        section.track:SetPoint("TOPRIGHT", section.area, "TOPRIGHT", 0, 0)
        section.track:SetHeight(height)
        section.thumb:ClearAllPoints()
        section.thumb:SetPoint("TOPRIGHT", section.area, "TOPRIGHT", 0,
            -(height - thumb) * section.offset / (#items - ROWS))
        section.thumb:SetHeight(thumb)
    end
    y = y - visible * ROW_HEIGHT
    section.more:ClearAllPoints()
    section.more:SetPoint("TOPLEFT", frame, "TOPLEFT", ROW_LEFT, y - 2)
    if #items == 0 then
        section.more:SetText(L[empty])
    elseif scrolls then
        section.more:SetText(string.format(L["%d-%d of %d, scroll for more"], section.offset + 1,
            section.offset + visible, #items))
    else
        section.more:SetText("")
    end
    if section.more:GetText() ~= "" then
        y = y - 18
    end
    return y - 10
end

local ROLE_ORDER = { T = 1, H = 2, D = 3 }
local function roleRank(item)
    return ROLE_ORDER[string.sub(item.roles, 1, 1)] or 4
end

local function needsRank(item)
    return ROLE_ORDER[string.sub(item.needs or "", 1, 1)] or 4
end

-- role: tanks, healers, DPS (a player with several roles counts for the
-- scarcest); waiting: longest first; name: A-Z; level: highest first. Ties
-- fall back to waiting, then name.
local COMPARE = {
    role = function(a, b)
        if roleRank(a) ~= roleRank(b) then
            return roleRank(a) < roleRank(b)
        end
    end,
    needs = function(a, b)
        if needsRank(a) ~= needsRank(b) then
            return needsRank(a) < needsRank(b)
        end
    end,
    waiting = function(a, b)
        if a.waited ~= b.waited then
            return a.waited > b.waited
        end
    end,
    name = function(a, b)
        if a.name ~= b.name then
            return a.name < b.name
        end
    end,
    level = function(a, b)
        if (a.level or 0) ~= (b.level or 0) then
            return (a.level or 0) > (b.level or 0)
        end
    end,
}

-- The Filter menu's choices (db.whoFilter): for the players their roles,
-- classes and a level near the player's; for the groups the roles they need,
-- a place open to the player's class and a level near the player's.
local NEAR_LEVELS = 3
local FILTER_KEYS = { players = { "roles", "classes", "near" }, groups = { "needs", "myClass", "near" } }

local function filters()
    local db = ns.db
    if not db.whoFilter then
        db.whoFilter = { players = { roles = db.queueRoles }, groups = { needs = db.queueRoles } }
        db.queueRoles = nil
    end
    return db.whoFilter
end

local function sectionFilter(sectionKey)
    local all = filters()
    all[sectionKey] = all[sectionKey] or {}
    return all[sectionKey]
end

-- How many filters are on: of one table, or of both.
local function filterCount(sectionKey)
    if not sectionKey then
        return filterCount("players") + filterCount("groups")
    end
    local filter, count = sectionFilter(sectionKey), 0
    for _, key in ipairs(FILTER_KEYS[sectionKey]) do
        local value = filter[key]
        if value and (type(value) ~= "table" or next(value)) then
            count = count + 1
        end
    end
    return count
end

local function sharesLetter(letters, wanted)
    for letter in string.gmatch(letters or "", ".") do
        if string.find(wanted, letter, 1, true) then
            return true
        end
    end
    return false
end

local function nearMe(level)
    local mine = ns.Party.playerLevel()
    return type(level) == "number" and type(mine) == "number" and math.abs(level - mine) <= NEAR_LEVELS
end

-- A group's level: the average of its members' where known, else its
-- leader's.
local function groupLevel(item)
    local members = (item.group and item.group.memberInfo) or (item.party and item.party.members) or {}
    local sum, count = 0, 0
    for _, member in ipairs(members) do
        if type(member.level) == "number" then
            sum, count = sum + member.level, count + 1
        end
    end
    return count > 0 and math.floor(sum / count + 0.5) or item.level
end

-- Whether a group has an open place a player of this class can take: one
-- of a role the class plays, wished for that class or for any class.
local function openToClass(item, class)
    if (item.needs or "") == "" then
        return true
    end
    local places = item.party and openPlaces(item.party.compose, item.needs)
    for letter in string.gmatch(item.needs, ".") do
        if ns.Classes.canPlay(class, letter) then
            if not places then
                return true
            end
            for _, mask in ipairs(places[letter] or {}) do
                if mask == 0 or ns.Compose.allows(mask, class) then
                    return true
                end
            end
        end
    end
    return false
end

local function playerShown(item, filter)
    if filter.roles and not sharesLetter(item.roles, filter.roles) then
        return false
    end
    if filter.classes and next(filter.classes) then
        local any = false
        for _, class in ipairs(item.classes or {}) do
            any = any or filter.classes[class] == true
        end
        if not any then
            return false
        end
    end
    return not filter.near or nearMe(item.level)
end

-- A group is shown for the places it still has open (quest and battleground
-- groups have none: for the roles in it).
local function groupShown(item, filter)
    local letters = (item.needs or "") ~= "" and item.needs or item.roles
    if filter.needs and not sharesLetter(letters, filter.needs) then
        return false
    end
    local class = filter.myClass and ns.Party.playerClass()
    if class and not openToClass(item, class) then
        return false
    end
    return not filter.near or nearMe(groupLevel(item))
end

local function filtered(items, sectionKey)
    if not sections.filterNative or filterCount(sectionKey) == 0 then
        return items
    end
    local filter, shown = sectionFilter(sectionKey), sectionKey == "groups" and groupShown or playerShown
    local result = {}
    for _, item in ipairs(items) do
        if shown(item, filter) then
            result[#result + 1] = item
        end
    end
    return result
end

-- Ties go to Forever Groups' queue, then the longest waiting.
local function sorted(items, sectionKey)
    items = filtered(items, sectionKey)
    local key, reverse = sortOf(sectionKey)
    table.sort(items, function(a, b)
        local result = COMPARE[key](a, b)
        if result == nil and a.source ~= b.source then
            return a.source == "addon"
        end
        if result == nil then
            result = COMPARE.waiting(a, b)
        end
        if result == nil then
            result = a.name < b.name
            return result
        end
        if reverse then
            return not result
        end
        return result
    end)
    return items
end

local function letterCounts(letters)
    local counts = { T = 0, H = 0, D = 0 }
    for letter in string.gmatch(letters or "", ".") do
        counts[letter] = (counts[letter] or 0) + 1
    end
    return counts
end

-- A queued party's open places with the classes its leader wishes for:
-- { { class } or { role } } tank, healer, DPS, a class once per role; nil
-- without wishes. needs: its open places ("HDD"). The wishes are per place;
-- a place a member holds wishes for nothing (0), so of each role the places
-- with a wish are open, and the role's other open places take any class.
-- The open places of a queued party, per role the masks wished for (0: any
-- class); nil without wishes.
function openPlaces(compose, needs)
    local rules = compose and ns.Compose.active(compose, GetServerTime())
    if not rules or needs == "" then
        return nil
    end
    local places = {}
    for _, role in ipairs(Widgets.ROLES) do
        local open = select(2, string.gsub(needs, role, ""))
        local masks = {}
        for slot, slotRole in ipairs(ns.Compose.SLOT_ROLES) do
            local mask = rules.masks[slot] or 0
            if slotRole == role and mask ~= 0 and #masks < open then
                masks[#masks + 1] = mask
            end
        end
        for _ = #masks + 1, open do
            masks[#masks + 1] = 0
        end
        places[role] = masks
    end
    return places
end

local function wishesOf(compose, needs)
    local places = openPlaces(compose, needs)
    if not places then
        return nil
    end
    local list, any = {}, false
    for _, role in ipairs(Widgets.ROLES) do
        local seen, anyClass = {}, false
        for _, mask in ipairs(places[role]) do
            if mask == 0 then
                anyClass = true
            end
            for _, class in ipairs(mask ~= 0 and ns.Compose.classesOf(mask) or {}) do
                if not seen[class] and Widgets.atlasExists("classicon-" .. string.lower(class)) then
                    seen[class] = true
                    list[#list + 1] = { class = class, role = role }
                    any = true
                end
            end
        end
        if anyClass then
            list[#list + 1] = { role = role }
        end
    end
    return any and list or nil
end

-- A queued player's or party's classes, tank, healer, DPS: the leader's from
-- its spec, the members' as the leader sent them (left out of a message that
-- would be too long).
local function queuedClasses(entry)
    local leader = (ns.Specs.decode(entry.spec))
    local places = {}
    for i, member in ipairs(entry.members) do
        local class = member.name == entry.id and leader or member.class
        if class then
            places[#places + 1] = { class = class, order = ROLE_ORDER[string.sub(member.roles, 1, 1)] or 4, index = i }
        end
    end
    table.sort(places, function(x, y)
        if x.order ~= y.order then
            return x.order < y.order
        end
        return x.index < y.index
    end)
    local classes = {}
    for i, place in ipairs(places) do
        classes[i] = place.class
    end
    return classes
end

local function queueItems(rules)
    local items = {}
    local engine = (mode == "quests" and ns.questEngine) or (mode == "dungeons" and ns.engine)
        or (mode == "battlegrounds" and ns.bgEngine) or nil
    if not engine then
        return items
    end
    local snap = engine:snapshot()
    local now = GetServerTime()
    local shown = {}
    for _, entry in ipairs(snap.entries) do
        if entry.id == ns.selfName or engine:sharesLanguage(entry) then
            shown[#shown + 1] = entry
        end
    end
    for _, entry in ipairs(shown) do
        local roles
        for _, member in ipairs(entry.members) do
            for letter in string.gmatch(member.roles, ".") do
                roles = Widgets.toggleRole(roles, letter, true)
            end
        end
        roles = roles or ""
        local tags = {}
        if entry.id == ns.selfName then
            tags[#tags + 1] = L["you"]
        end
        if snap.fakes[entry.id] then
            tags[#tags + 1] = L["fake"]
        end
        if engine:isReserved(entry.id) then
            tags[#tags + 1] = L["in a proposal"]
        end
        local name = entry.id .. (#entry.members > 1 and string.format(" +%d", #entry.members - 1) or "")
        local dungeonText = (#tags > 0 and ("[" .. table.concat(tags, ", ") .. "]  ") or "")
            .. areaText(entry.dungeons)
        local menu = entry.id ~= ns.selfName and not snap.fakes[entry.id]
        local needs, roleCounts = "", nil
        if #entry.members > 1 then
            -- Quest and battleground groups have no fixed roles, so only a
            -- dungeon party has places of a role still open.
            needs = mode == "dungeons" and ns.Filler.missingFor(ns.Roles.withReserved(entry.members, entry.reserved))
                or ""
            roleCounts = { T = 0, H = 0, D = 0 }
            for _, member in ipairs(entry.members) do
                for letter in string.gmatch(member.roles, ".") do
                    roleCounts[letter] = roleCounts[letter] + 1
                end
            end
        end
        items[#items + 1] = { roles = roles, needs = needs, roleCounts = roleCounts, needCounts = letterCounts(needs),
            name = name, dungeonText = dungeonText, source = "addon",
            wishes = #entry.members > 1 and mode == "dungeons" and wishesOf(entry.compose, needs) or nil,
            compose = entry.compose,
            player = menu and entry.id or nil, party = #entry.members > 1 and entry or nil,
            time = Widgets.formatTime(now - entry.joinedAt), waited = now - entry.joinedAt,
            level = entry.members[1].level,
            unwanted = #entry.members == 1 and entry.id ~= ns.selfName
                and unwanted(roles, (ns.Specs.decode(entry.spec)), entry.members[1].level, rules),
            classes = queuedClasses(entry),
            color = entry.id == ns.selfName and { 1, 0.82, 0 } or { Widgets.classColor(ns.Specs.decode(entry.spec)) } }
    end
    return items
end

-- Queued solo players and queued parties.
local function queueLists(rules)
    local solo, parties = {}, {}
    for _, item in ipairs(queueItems(rules)) do
        local list = item.party and parties or solo
        list[#list + 1] = item
    end
    return solo, parties
end

-- A listed group's roles already in it and its open places, e.g. "HD" and
-- "T", with how many of each.
local function groupRoles(listing)
    local present, needs = "", ""
    local presentCounts, needCounts = {}, {}
    for _, role in ipairs(Widgets.ROLES) do
        local left = listing.remaining and listing.remaining[role] or 0
        needCounts[role] = left
        presentCounts[role] = math.max(0, EXPECTED[role] - left)
        if left > 0 then
            needs = needs .. role
        end
        if left < EXPECTED[role] then
            present = present .. role
        end
    end
    return present, needs, presentCounts, needCounts
end


local function groupFinderItems(rules)
    local items = {}
    for _, listing in ipairs(QueueWindow.groupFinderPlayers(mode)) do
        -- One the group's filling passed over is left out for a while
        -- (Filler.hidden); how a group comes about stays out of sight.
        if not (mode == "dungeons" and ns.Filler.hidden(listing)) then
            items[#items + 1] = { roles = listing.roles, needs = "", name = listing.name, listing = listing,
                source = "finder",
                dungeonText = areaText(listing.dungeons, listing.zones, listing.battlegrounds), player = listing.name,
                time = Widgets.formatTime(listing.age or 0), waited = listing.age or 0,
                level = listing.level, unwanted = unwanted(listing.roles, listing.classToken, listing.level, rules),
                classes = { listing.classToken }, color = { Widgets.classColor(listing.classToken) } }
        end
    end
    return items
end

-- A listed group's members tank, healer, DPS (in WoW's order within a role):
-- { { member, leader, index } }.
local function membersByRole(listing)
    local members = {}
    for i, member in ipairs(listing.memberInfo or {}) do
        members[i] = { member = member, leader = member.leader == true, index = i }
    end
    table.sort(members, function(x, y)
        local a, b = ROLE_ORDER[x.member.role] or 4, ROLE_ORDER[y.member.role] or 4
        if a ~= b then
            return a < b
        end
        return x.index < y.index
    end)
    return members
end

-- A listed group's classes, tank, healer, DPS: everyone's when WoW told
-- them, else the leader's.
local function classesOf(listing)
    local classes = {}
    for _, place in ipairs(membersByRole(listing)) do
        classes[#classes + 1] = place.member.classToken
    end
    if #classes == 0 then
        classes[1] = listing.classToken
    end
    return classes
end

local function groupFinderGroupItems()
    local items = {}
    for _, listing in ipairs(QueueWindow.groupFinderGroups(mode)) do
        local present, needs, presentCounts, needCounts = groupRoles(listing)
        items[#items + 1] = { roles = present, needs = needs, roleCounts = presentCounts, needCounts = needCounts,
            name = string.format("%s +%d", listing.leader, (listing.members or 1) - 1),
            dungeonText = areaText(listing.dungeons, listing.zones, listing.battlegrounds), player = listing.leader,
            group = listing, classes = classesOf(listing), source = "finder",
            time = Widgets.formatTime(listing.age or 0), waited = listing.age or 0,
            level = listing.level,
            color = { Widgets.classColor(listing.classToken) } }
    end
    return items
end

-- "Healer, 2 DPS" from the letters and, when given, how many of each.
local function describe(letters, counts)
    local names = {}
    for letter in string.gmatch(letters or "", ".") do
        local count = counts and counts[letter] or 1
        names[#names + 1] = (count >= 2 and (count .. " ") or "") .. Widgets.roleName(letter)
    end
    return table.concat(names, ", ")
end

-- A hint at the bottom of a tooltip, in a smaller font. GameTooltip reuses
-- its lines, so the font goes back once the tooltip is cleared.
local shrunk = {}

local function addHint(text)
    GameTooltip:AddLine(text, 0.6, 0.6, 0.6)
    local count = type(GameTooltip.NumLines) == "function" and GameTooltip:NumLines()
    local name = type(GameTooltip.GetName) == "function" and GameTooltip:GetName()
    local line = count and name and _G[name .. "TextLeft" .. count]
    if not line or not GameTooltipTextSmall then
        return
    end
    if not shrunk.hooked then
        shrunk.hooked = true
        GameTooltip:HookScript("OnTooltipCleared", function()
            for small in pairs(shrunk.lines or {}) do
                small:SetFontObject(GameTooltipText)
            end
            shrunk.lines = nil
        end)
    end
    line:SetFontObject(GameTooltipTextSmall)
    shrunk.lines = shrunk.lines or {}
    shrunk.lines[line] = true
end

local function addSourceLine(item)
    if item.source == "addon" then
        GameTooltip:AddLine(L["In the Forever Groups queue: matched for you by itself."], 0.6, 0.6, 0.6, true)
    end
end

-- Hovering a row: a party's or group's members and what it still needs, a
-- player's note and why they are faded; and where the row comes from.
function QueueWindow.showRowTooltip(row, item)
    local listing = item and (item.group or item.listing)
    local comment = listing and listing.comment
    if not GameTooltip or not item then
        return
    end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if not item.party and not item.group then
        GameTooltip:SetText(item.name, unpack(item.color))
        if comment then
            GameTooltip:AddLine("\"" .. comment .. "\"", 1, 1, 1, true)
        end
        if item.unwanted then
            GameTooltip:AddLine(item.unwanted, 1, 0.6, 0.2, true)
            GameTooltip:AddLine(L["Forever Groups won't invite them for you; you still can."], 0.8, 0.8, 0.8, true)
        end
        addSourceLine(item)
        if item.player then
            addHint(L["Right-click: whisper or invite"])
        end
        GameTooltip:Show()
        return
    end
    local needs = (item.needs or "") ~= "" and string.format(L["needs %s"], describe(item.needs, item.needCounts))
        or L["full"]
    if item.party then
        local entry = item.party
        GameTooltip:SetText(string.format(L["Party of %d  ·  %s"], #entry.members, needs), 1, 0.82, 0)
        for i, member in ipairs(entry.members) do
            local spec = i == 1 and ns.Spec.labelInRole(entry.spec)
            local r, g, b = 1, 1, 1
            if i == 1 then
                r, g, b = Widgets.classColor(ns.Specs.decode(entry.spec))
            end
            local leader = i == 1 and (" (" .. L["leader"] .. ")") or ""
            GameTooltip:AddLine(string.format("%s%s  ·  %s%s", member.name, leader,
                spec and (spec .. ", ") or "", Widgets.describeRoles(member.roles)), r, g, b)
        end
        if item.wishes then
            local byRole, order = {}, {}
            for _, wish in ipairs(item.wishes) do
                if wish.class then
                    if not byRole[wish.role] then
                        byRole[wish.role] = {}
                        order[#order + 1] = wish.role
                    end
                    local names = byRole[wish.role]
                    names[#names + 1] = ns.Spec.className(wish.class)
                end
            end
            local parts = {}
            for _, role in ipairs(order) do
                parts[#parts + 1] = Widgets.roleName(role) .. ": " .. table.concat(byRole[role], ", ")
            end
            GameTooltip:AddLine(string.format(L["Wants: %s"], table.concat(parts, "  ·  ")), 0.85, 0.85, 0.85, true)
        end
    else
        GameTooltip:SetText(string.format(L["Group of %d  ·  %s"], listing.members or 1, needs), 1, 0.82, 0)
        if listing.memberInfo and #listing.memberInfo > 0 then
            -- One line per member, tank, healer, DPS: class icon and class
            -- (the leader with a crown and their name) on the left, role and
            -- level on the right.
            for _, place in ipairs(membersByRole(listing)) do
                local member = place.member
                local atlas = "classicon-" .. string.lower(member.classToken)
                local left = ns.Spec.className(member.classToken)
                if Widgets.atlasExists(atlas) then
                    left = "|A:" .. atlas .. ":14:14|a " .. left
                end
                if place.leader then
                    left = left .. "   |TInterface\\GroupFrame\\UI-Group-LeaderIcon:12:12|t " .. listing.leader
                end
                local right = {}
                if member.role then
                    right[1] = Widgets.roleName(member.role)
                end
                if member.level then
                    right[#right + 1] = L["Lvl"] .. " " .. member.level
                end
                local r, g, b = Widgets.classColor(member.classToken)
                GameTooltip:AddDoubleLine(left, table.concat(right, "  ·  "), r, g, b, 0.85, 0.85, 0.85)
            end
        else
            local r, g, b = Widgets.classColor(listing.classToken)
            GameTooltip:AddLine(listing.leader .. " (" .. L["leader"] .. ")", r, g, b)
        end
        if comment then
            GameTooltip:AddLine("\"" .. comment .. "\"", 1, 1, 1, true)
        end
        local membersListed = listing.memberInfo and #listing.memberInfo > 0
        if item.roles ~= "" and not membersListed then
            GameTooltip:AddLine(string.format(L["Has: %s"], describe(item.roles, item.roleCounts)), 0.85, 0.85, 0.85)
        end
        local names = {}
        for _, id in ipairs(listing.dungeons or {}) do
            names[#names + 1] = Dungeons.name(id)
        end
        for _, zone in ipairs(listing.zones or {}) do
            names[#names + 1] = zone
        end
        GameTooltip:AddLine(table.concat(names, ", ") .. "  ·  " .. string.format(L["listed %s"], item.time), 0.85,
            0.85, 0.85, true)
    end
    addSourceLine(item)
    if item.player then
        addHint(item.group and L["Right-click: request to join, or whisper the leader"]
            or L["Right-click: whisper the leader"])
    end
    GameTooltip:Show()
end

-- The roles to ask a group for: the ones ticked in the window, else the
-- spec's, else DPS.
local function myRoles()
    local spec = ns.Spec.current()
    return ns.charDb.lastRoles or (spec and spec.roles) or "D"
end

local function firstWanted(ids)
    local wanted = QueueWindow.wantedDungeons()
    for _, id in ipairs(ids) do
        if wanted[id] then
            return id
        end
    end
    return ids[1]
end

-- The right-click menu: whisper or invite a player; for a group, ask its
-- leader to invite you (only while you are not in a group yourself).
function QueueWindow.openMenu(row, item)
    if ns.Demo.isOn() then
        return
    end
    if not item.group then
        ns.PlayerMenu.open(row, item.player)
        return
    end
    local request
    if not IsInGroup() then
        request = { label = "Request to join", run = function()
            if item.group.battlegrounds then
                ns.BgFinder.request(item.group)
            elseif item.group.dungeons then
                ns.Apply.request(item.group, myRoles(), firstWanted(item.group.dungeons))
            else
                ns.QuestFinder.request(item.group, myRoles(), QueueWindow.wantedQuests())
            end
        end }
    end
    ns.PlayerMenu.open(row, item.player, { first = request, whisperLabel = "Whisper leader", noInvite = true })
end

local function refreshSortBar()
    for _, section in ipairs({ sections.groups, sections.players }) do
        local key, reverse = sortOf(section.key)
        for _, header in ipairs(section.columns) do
            local active = header.sort ~= nil and header.sort == key
            if active then
                header.label:SetTextColor(1, 0.82, 0)
                local down = (header.column.descending or false) ~= reverse
                header.arrow:SetTexture(down and "Interface\\Buttons\\Arrow-Down-Up"
                    or "Interface\\Buttons\\Arrow-Up-Up")
                header.arrow.down = down
                local offset = (header.label:GetStringWidth() or 0) + 1
                header.arrow:ClearAllPoints()
                if header.column.right then
                    header.arrow:SetPoint("RIGHT", header, "RIGHT", -offset, 0)
                else
                    header.arrow:SetPoint("LEFT", header, "LEFT", offset, 0)
                end
            else
                header.label:SetTextColor(0.85, 0.85, 0.85)
            end
            header.arrow:SetShown(active)
        end
    end
end

-- "Players (27)", with how many of them are in Forever Groups' queue when the
-- Group Finder's are there too.
local function caption(word, count, fromAddon, withFinder)
    local addon = withFinder and fromAddon > 0 and ("  ·  " .. string.format(L["%d in Forever Groups"], fromAddon))
        or ""
    return string.format("%s (%d%s)", L[word], count, addon)
end

-- Forever Groups' and the Group Finder's rows in one list; a player in both
-- shows once, from Forever Groups.
local function combined(addon, finder, nameOf)
    local list, seen = {}, {}
    for _, item in ipairs(addon) do
        list[#list + 1] = item
        seen[nameOf(item)] = true
    end
    for _, item in ipairs(finder) do
        if not seen[nameOf(item)] then
            list[#list + 1] = item
        end
    end
    return list
end

local function countAddon(items)
    local count = 0
    for _, item in ipairs(items) do
        if item.source == "addon" then
            count = count + 1
        end
    end
    return count
end

-- Shows the subject of the main window's page, also when that page changed
-- by itself (a group formed, a queue was left).
function setMode(tab)
    tab = (tab == "quests" or tab == "battlegrounds") and tab or "dungeons"
    if tab == mode then
        return
    end
    mode = tab
    for _, section in pairs(sections) do
        if type(section) == "table" and section.offset then
            section.offset = 0
        end
    end
end

function QueueWindow.refresh()
    if not frame or not frame:IsShown() then
        return
    end
    setMode(ns.WindowParts.currentTab())
    refreshSortBar()
    local quests = mode == "quests"
    local battlegrounds = mode == "battlegrounds"
    -- With WoW's Group Finder turned off only Forever Groups players are shown.
    local useFinder = ns.Features.groupFinder()
    for _, section in ipairs({ sections.groups, sections.players }) do
        for _, header in ipairs(section.columns) do
            if header.column.label == "Dungeons" then
                header.label:SetText(L[(mode == "battlegrounds" and "Battleground")
                    or (not quests and "Dungeons") or (useFinder and "Zone" or "Quests")])
            elseif header.column.label == "Classes" then
                header.unused = section == sections.players
            end
        end
    end
    sections.refresh:SetShown(useFinder)
    sections.note:SetShown(useFinder)
    local rules = limits()
    local solo, parties = queueLists(rules)
    local finder, groups = {}, {}
    if useFinder then
        finder, groups = groupFinderItems(rules), groupFinderGroupItems()
        local _, updatedAt = ns.LfgList.listings()
        if quests then
            updatedAt = select(2, ns.LfgList.zoneListings())
        elseif mode == "battlegrounds" then
            updatedAt = select(2, ns.LfgList.battlegroundListings())
        end
        if mode == "dungeons" and ns.LfgList.isSearching() then
            sections.note:SetText(L["searching..."])
        elseif updatedAt then
            sections.note:SetText(string.format(L["searched %s ago"], Widgets.formatTime(GetTime() - updatedAt)))
        else
            sections.note:SetText(L["not searched yet"])
        end
    end
    local function leader(item)
        return item.player or item.name
    end
    local allGroups = sorted(combined(parties, groups, leader), sections.groups.key)
    local allPlayers = sorted(combined(solo, finder, leader), sections.players.key)
    local y = -64 - TOP
    sections.groups.header:SetText(caption("Groups", #allGroups, countAddon(allGroups), useFinder))
    local groupsFiltered, playersFiltered = filterCount("groups") > 0, filterCount("players") > 0
    y = fillSection(sections.groups, y, allGroups, ns.Locale.mark(
        (groupsFiltered and "No group matches your filters.")
        or (not useFinder and "No Forever Groups party is queued right now.")
        or (quests and "No groups listed in the zones of your quests.")
        or (battlegrounds and "No groups listed for your battlegrounds.")
        or "No groups listed for your dungeons."))
    sections.players.header:SetText(caption("Players", #allPlayers, countAddon(allPlayers), useFinder))
    y = fillSection(sections.players, y, allPlayers, ns.Locale.mark(
        (playersFiltered and "Nobody matches your filters.")
        or (not useFinder and (quests and "Nobody is looking for a questing group right now."
            or "Nobody is in the Forever Groups queue right now."))
        or (quests and "Nobody listed in the zones of your quests.")
        or (battlegrounds and "Nobody listed for your battlegrounds.")
        or "Nobody listed for your dungeons."))
    paintFilterBoxes()
    frame:SetHeight(-y + 10)
end

local function classLabel(class)
    local r, g, b = Widgets.classColor(class)
    local atlas = "classicon-" .. string.lower(class)
    return (Widgets.atlasExists(atlas) and ("|A:" .. atlas .. ":14:14|a ") or "")
        .. string.format("|cff%02x%02x%02x%s|r", math.floor(r * 255), math.floor(g * 255), math.floor(b * 255),
            ns.Spec.className(class))
end

local function classMarkup(class)
    local atlas = "classicon-" .. string.lower(class)
    return Widgets.atlasExists(atlas) and ("|A:" .. atlas .. ":14:14|a") or ""
end

local function allClasses()
    local seen, list = {}, {}
    for _, role in ipairs(Widgets.ROLES) do
        for _, class in ipairs(ns.Compose.classesFor(role)) do
            if not seen[class] then
                seen[class] = true
                list[#list + 1] = class
            end
        end
    end
    table.sort(list, function(a, b)
        return ns.Spec.className(a) < ns.Spec.className(b)
    end)
    return list
end

local function nearRange()
    local level = ns.Party.playerLevel() or 1
    return math.max(1, level - NEAR_LEVELS), level + NEAR_LEVELS
end

-- The filter boxes on the window's top line, left to right, each WoW's own
-- menu with one filter: the players' roles and classes, what the groups need
-- (and room for the player's class), and the level of both. A box with a
-- filter on shows it in gold: the roles and classes as icons, the level range
-- as numbers.
local BOXES = { "roles", "classes", "needs", "level" }
local BOX_GAP = 5
local MAX_BOX_ICONS = 3

-- The box's text, and whether a filter in it is on: "All roles" without one,
-- "Roles: Tank/Healer" with one.
local function boxText(kind)
    local players, groups = sectionFilter("players"), sectionFilter("groups")
    if kind == "roles" then
        if not players.roles then
            return L["All roles"], false
        end
        return string.format("%s: %s", L["Roles"], Widgets.describeRoles(players.roles)), true
    elseif kind == "classes" then
        if not players.classes then
            return L["All classes"], false
        end
        local icons, count = {}, 0
        for _, class in ipairs(allClasses()) do
            if players.classes[class] then
                count = count + 1
                if count <= MAX_BOX_ICONS then
                    icons[#icons + 1] = classMarkup(class)
                end
            end
        end
        local more = count > MAX_BOX_ICONS and (" +" .. (count - MAX_BOX_ICONS)) or ""
        return string.format("%s: %s%s", L["Classes"], table.concat(icons), more), true
    elseif kind == "needs" then
        local mine = groups.myClass and ns.Party.playerClass()
        if not groups.needs and not mine then
            return L["All groups"], false
        end
        local parts = {}
        if groups.needs then
            parts[1] = Widgets.describeRoles(groups.needs)
        end
        if mine then
            parts[#parts + 1] = classMarkup(mine)
        end
        return string.format("%s: %s", L["Needs"], table.concat(parts, " ")), true
    end
    if not players.near and not groups.near then
        return L["All levels"], false
    end
    return string.format("%s: %d-%d", L["Level"], nearRange()), true
end

function paintFilterBoxes()
    for _, kind in ipairs(BOXES) do
        local box = sections.boxes and sections.boxes[kind]
        if box then
            local text, on = boxText(kind)
            box.label:SetText(text)
            box.label:SetTextColor(1, on and 0.82 or 1, on and 0 or 1)
            box.measure:SetText(text)
            box:SetWidth(math.ceil(box.measure:GetStringWidth() or 0) + Widgets.DROPDOWN_PAD
                + Widgets.DROPDOWN_ARROW + 4)
        end
    end
end

local function filterChanged()
    onInput(10)
    QueueWindow.refresh()
end

local function keepOpen()
    return MenuResponse and MenuResponse.Refresh
end

local function roleChecks(root, filter, key)
    for _, role in ipairs(Widgets.ROLES) do
        root:CreateCheckbox(Widgets.roleMarkup(role, 16) .. " " .. Widgets.roleName(role), function()
            return filter[key] ~= nil and string.find(filter[key], role, 1, true) ~= nil
        end, function()
            local on = not (filter[key] and string.find(filter[key], role, 1, true))
            local roles = Widgets.toggleRole(filter[key], role, on)
            filter[key] = roles ~= "THD" and roles or nil
            filterChanged()
            return keepOpen()
        end)
    end
end

local function toggleCheck(root, text, filter, key)
    root:CreateCheckbox(text, function()
        return filter[key] == true
    end, function()
        filter[key] = not filter[key] or nil
        filterChanged()
        return keepOpen()
    end)
end

-- "All roles" and the like at the top of a box's menu: ticked while the box
-- filters nothing; a click turns its filters off.
local function allCheck(root, kind, text, keys)
    root:CreateCheckbox(text, function()
        return not select(2, boxText(kind))
    end, function()
        for _, key in ipairs(keys) do
            sectionFilter(key[1])[key[2]] = nil
        end
        filterChanged()
        return keepOpen()
    end)
end

local MENUS = {
    roles = function(root)
        allCheck(root, "roles", L["All roles"], { { "players", "roles" } })
        roleChecks(root, sectionFilter("players"), "roles")
    end,
    classes = function(root)
        local players = sectionFilter("players")
        allCheck(root, "classes", L["All classes"], { { "players", "classes" } })
        Widgets.classesByArmor(root, allClasses(), function(menu, class)
            menu:CreateCheckbox(classLabel(class), function()
                return players.classes ~= nil and players.classes[class] == true
            end, function()
                players.classes = players.classes or {}
                players.classes[class] = not players.classes[class] or nil
                if not next(players.classes) then
                    players.classes = nil
                end
                filterChanged()
                return keepOpen()
            end)
        end, function(classes)
            for _, class in ipairs(classes) do
                if not (players.classes and players.classes[class]) then
                    return false
                end
            end
            return true
        end, function(classes, on)
            players.classes = players.classes or {}
            for _, class in ipairs(classes) do
                players.classes[class] = on or nil
            end
            if not next(players.classes) then
                players.classes = nil
            end
            filterChanged()
            return keepOpen()
        end)
    end,
    needs = function(root)
        local groups = sectionFilter("groups")
        allCheck(root, "needs", L["All groups"], { { "groups", "needs" }, { "groups", "myClass" } })
        roleChecks(root, groups, "needs")
        local mine = ns.Party.playerClass()
        if mine then
            root:CreateDivider()
            toggleCheck(root, string.format(L["Room for my class (%s)"], classLabel(mine)), groups, "myClass")
        end
    end,
    level = function(root)
        local low, high = nearRange()
        allCheck(root, "level", L["All levels"], { { "players", "near" }, { "groups", "near" } })
        toggleCheck(root, string.format(L["Players near my level (%d-%d)"], low, high), sectionFilter("players"),
            "near")
        toggleCheck(root, string.format(L["Groups near my level (%d-%d)"], low, high), sectionFilter("groups"),
            "near")
    end,
}

local function build()
    frame = Widgets.window("ForeverGroupsQueueFrame", "Who is looking", WIDTH, 300)
    frame:SetScript("OnShow", QueueWindow.refresh)
    ns.KeySearch.watch(frame)
    frame:HookScript("OnHide", function()
        ns.PlayerMenu.hide()
    end)
    -- In line with the headings and rows below. Only with WoW's own menu.
    sections.boxes = {}
    local previous
    for _, kind in ipairs(BOXES) do
        local box = Widgets.dropdown(frame, function(self)
            self:SetupMenu(function(_, root)
                MENUS[kind](root)
            end)
        end)
        box.filterBox = kind
        if previous then
            box:SetPoint("LEFT", previous, "RIGHT", BOX_GAP, 0)
        else
            box:SetPoint("TOPLEFT", ROW_LEFT, -31 - TOP)
        end
        box:SetShown(box.native)
        sections.filterNative = box.native
        sections.boxes[kind] = box
        previous = box
    end
    -- Refresh in the title bar, left of the close button: WoW's own refresh
    -- icon (its Group Finder's), drawn on the close button's level so the
    -- panel's border stays below it.
    local refresh = CreateFrame("Button", nil, frame)
    refresh:SetSize(18, 18)
    local close = frame.CloseButton
    if close then
        refresh:SetPoint("RIGHT", close, "LEFT", -2, 0)
        local level = close:GetFrameLevel()
        if type(level) == "number" then
            refresh:SetFrameLevel(level)
        end
    else
        refresh:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -30, -3)
    end
    local icon = refresh:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexture("Interface\\Buttons\\UI-RefreshButton")
    refresh:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    refresh.iconLabel = "Refresh"
    sections.refresh = refresh
    Widgets.tooltip(sections.refresh, "Refresh", "Searches WoW's Group Finder again. The list also refreshes "
        .. "when you scroll it, click in this window, or press keys while playing (at most every 10 seconds).")
    sections.refresh:SetScript("OnClick", function()
        onInput(3)
        QueueWindow.refresh()
    end)
    ns.on("ADDON_ACTION_BLOCKED", function(addon)
        if wheelSearching and addon == ns.addonName then
            wheelBlocked = true
            ns.Log.debug("scrolling may not search the Group Finder; only clicks and keys will")
        end
    end)
    -- When WoW's Group Finder was last searched, in the title bar left of
    -- Refresh (on its level, above the panel's border).
    sections.note = Widgets.text(sections.refresh, "GameFontDisableSmall", "RIGHT")
    sections.note:SetPoint("RIGHT", sections.refresh, "LEFT", -4, 0)
    sections.groups = buildSection("Groups", 10, "groups", "groups")
    sections.players = buildSection("Players", 10, "players", "players")
end

-- Who is looking is a drawer of the main window: a tab on the main window's
-- edge opens and closes it; it is open unless the player closed it
-- (db.whoClosed), and opens with the main window.
local HANDLE_WIDTH, HANDLE_HEIGHT, HANDLE_TOP = 24, 92, 60
local handle
local onLeft = false
local collapsing = false

local function paintHandle()
    if not handle then
        return
    end
    local open = frame ~= nil and frame:IsShown()
    -- The arrow points the way the drawer moves: away from the main window
    -- to open, back to it to close.
    local outward = not onLeft
    if open then
        outward = not outward
    end
    if outward then
        handle.arrow:SetTexCoord(0, 1, 0, 1)
    else
        handle.arrow:SetTexCoord(1, 0, 0, 1)
    end
end

-- Sticks to the main window's right edge (its left edge when the screen has
-- no room on the right), with the tab between them, so they move as one.
local function dock()
    local main = ns.WindowParts.frame
    if not main then
        return
    end
    local right, screen = main:GetRight(), UIParent:GetRight()
    -- The main window may be scaled down (small screens); compare in
    -- UIParent's units.
    if type(right) == "number" and main.GetEffectiveScale and UIParent.GetEffectiveScale then
        local scale, uiScale = main:GetEffectiveScale(), UIParent:GetEffectiveScale()
        if type(scale) == "number" and type(uiScale) == "number" and uiScale > 0 then
            right = right * scale / uiScale
        end
    end
    onLeft = type(right) == "number" and type(screen) == "number" and right + HANDLE_WIDTH + WIDTH > screen
    if handle then
        handle:ClearAllPoints()
        if onLeft then
            handle:SetPoint("TOPRIGHT", main, "TOPLEFT", 3, -HANDLE_TOP)
        else
            handle:SetPoint("TOPLEFT", main, "TOPRIGHT", -3, -HANDLE_TOP)
        end
    end
    if frame then
        frame:ClearAllPoints()
        if onLeft then
            frame:SetPoint("TOPRIGHT", main, "TOPLEFT", -(HANDLE_WIDTH - 4), 0)
        else
            frame:SetPoint("TOPLEFT", main, "TOPRIGHT", HANDLE_WIDTH - 4, 0)
        end
    end
    paintHandle()
end

-- Whether the drawer sits on the main window's left.
function QueueWindow.onLeft()
    return onLeft == true
end

-- fromInput: a click or typed command, which may search WoW's Group Finder
-- (opening along with the main window may not: that can come from code).
local function open(fromInput)
    if not frame then
        build()
        -- Closed by the player (its close button or Escape) while the main
        -- window stays: it stays closed next time too.
        frame:HookScript("OnHide", function()
            -- IsVisible, not IsShown: hiding the whole UI (Alt+Z, a
            -- cinematic) hides both without the player closing anything.
            local main = ns.WindowParts.frame
            if main and main:IsVisible() and not collapsing then
                ns.db.whoClosed = true
            end
            paintHandle()
        end)
    end
    ns.db.whoClosed = nil
    setMode(ns.WindowParts.currentTab())
    dock()
    frame:Show()
    paintHandle()
    if fromInput then
        QueueWindow.searchIfStale(10)
    end
end

-- Called from clicks and typed commands, so opening refreshes the Group
-- Finder. Opens the main window too, with this one docked to it.
function QueueWindow.toggle()
    if frame and frame:IsShown() then
        frame:Hide()
        return
    end
    ns.Window.show()
    open(true)
end

-- Opens it (and the main window), e.g. from a typed command.
function QueueWindow.show()
    ns.Window.show()
    open(true)
end

-- Opens or closes it along the main window, without searching.
function QueueWindow.setShown(shown)
    if shown and not QueueWindow.isShown() then
        ns.Window.show()
        open()
    elseif not shown and QueueWindow.isShown() then
        frame:Hide()
    end
end

-- Closes it when a search starts. Unlike the player closing it, this is not
-- remembered: it opens with the main window next time.
function QueueWindow.collapse()
    if QueueWindow.isShown() then
        collapsing = true
        frame:Hide()
        collapsing = false
    end
end

-- The tab with the eye on the main window's edge (for the tour).
function QueueWindow.handle()
    return handle
end

-- The main window and this drawer move as one, so they come to the front as
-- one too: WoW raises only the window clicked.
local mapLogged = false

local function raiseTogether()
    -- WoW loads its map when first opened: its strata, logged once it is.
    local map = WorldMapFrame
    if not mapLogged and type(map) == "table" and map.IsShown and map:IsShown() then
        mapLogged = true
        ns.Log.debug("world map strata: %s, toplevel: %s", tostring(map:GetFrameStrata()),
            tostring(map.IsToplevel and map:IsToplevel()))
    end
    local main = ns.WindowParts.frame
    if not main or not main:IsShown() then
        return
    end
    local drawer = frame and frame:IsShown() and frame or nil
    if not (main:IsMouseOver() or (drawer and drawer:IsMouseOver())) then
        return
    end
    main:Raise()
    if drawer then
        drawer:Raise()
    end
end

-- The tab on the main window's edge, made with the main window.
function QueueWindow.attach(main)
    local watcher = CreateFrame("Frame")
    if pcall(watcher.RegisterEvent, watcher, "GLOBAL_MOUSE_DOWN") then
        watcher:SetScript("OnEvent", raiseTogether)
    end
    handle = Widgets.backdropFrame("Button", main)
    handle:SetSize(HANDLE_WIDTH, HANDLE_HEIGHT)
    handle:SetFrameLevel((main:GetFrameLevel() or 0) + 5)
    Widgets.addOutline(handle)
    Widgets.paintOutline(handle, { 0.06, 0.06, 0.07, 0.95 }, { 1, 0.82, 0, 0.6 })
    handle.eye = handle:CreateTexture(nil, "ARTWORK")
    handle.eye:SetSize(20, 20)
    handle.eye:SetPoint("TOP", 0, -12)
    handle.eye:SetTexture("Interface\\LFGFrame\\LFG-Eye")
    handle.eye:SetTexCoord(0, 0.125, 0, 0.25)
    handle.arrow = handle:CreateTexture(nil, "ARTWORK")
    handle.arrow:SetSize(14, 14)
    handle.arrow:SetPoint("BOTTOM", 0, 14)
    handle.arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    handle:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    handle:SetScript("OnClick", QueueWindow.toggle)
    Widgets.tooltip(handle, "Who is looking", "Everyone looking for your dungeons or group quests right now: "
        .. "players and groups from Forever Groups and WoW's Group Finder. Right-click a player to whisper or "
        .. "invite, a group to ask to join. Click to show or hide.")
    main:HookScript("OnShow", function()
        if ns.db.whoClosed then
            dock()
        else
            open()
        end
    end)
    main:HookScript("OnHide", function()
        if frame then
            frame:Hide()
        end
    end)
    -- New results show at once, not at the next second's refresh.
    ns.LfgList.onUpdate(ns.Window.refresh)
    dock()
end


function QueueWindow.tab()
    return handle
end

function QueueWindow.subject()
    return mode
end

function QueueWindow.isShown()
    return frame ~= nil and frame:IsShown()
end

function QueueWindow.frame()
    return frame
end

ns.QueueWindow = QueueWindow
