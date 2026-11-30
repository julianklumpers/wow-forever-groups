local _, ns = ...

local L = ns.L

local W = ns.WindowParts
local Widgets = ns.Widgets
local Dungeons = ns.Dungeons
local Party = ns.Party
local ui = W.ui
local dungeonCells = W.dungeonCells

-- The Dungeons tab's list in the middle column, as the design draws it: a
-- title with the level and how many are ticked, All / None and a search
-- box, column titles, then a row per dungeon (tick, the arrow that folds
-- its quests open, name, level range, quests, groups, who looks), and the
-- other dungeons under a header that folds open.
W.ROW_X = ns.DS.space.l
-- The rows end short of the scroll bar (its arrows are about 14 wide in the
-- right margin) by a gap.
W.ROW_W = W.WIDTH - W.ROW_X - W.MARGIN - ns.DS.space.m
W.ROW_H = ns.DS.size.rowHeight
W.ROW_GAP = 2
local CHECK = 19
W.CELL_SIZE = CHECK
-- The cell (the tick box) sits this far into its row, centred; the rest of
-- the row is laid out from the cell's left edge.
W.CELL_X = ns.DS.space.m
local CELL_Y = (W.ROW_H - CHECK) / 2
-- The columns share the row by proportion, so they spread out with the
-- window's width: the name takes what is left (about 46 %).
local COLUMN_SHARES = { looking = 0.22, groups = 0.1, quests = 0.1, level = 0.12 }
local COLUMN_WIDTHS = {}
-- Each column's left edge within the row: measured from the row's right.
local COLUMN_X = {}
do
    local right = W.ROW_W - 8
    for _, name in ipairs({ "looking", "groups", "quests", "level" }) do
        COLUMN_WIDTHS[name] = math.floor(W.ROW_W * COLUMN_SHARES[name])
        COLUMN_X[name] = right - COLUMN_WIDTHS[name]
        right = COLUMN_X[name]
    end
end
W.COLUMN_X = COLUMN_X
local ARROW_X, NAME_X = 36, 56
W.ARROW_X, W.NAME_X = ARROW_X, NAME_X
-- WoW's quest icons in the quests pill: to pick up, in the log.
local QUEST_TO_GET = "|T" .. ns.DS.assets.questAvailable .. ":12:12|t"
local QUEST_IN_LOG = "|T" .. ns.DS.assets.questActive .. ":12:12|t"
-- The section header (its title's line and the design's 14 under it) and the
-- table header (8 20 round an 11 label).
local HEADER_HEIGHT = 20 + 14
local BAND_HEIGHT = 8 + 13 + 8
W.LIST_HEADER_HEIGHT, W.BAND_HEIGHT, W.CELL_Y = HEADER_HEIGHT, BAND_HEIGHT, CELL_Y

-- x in the row to x from the cell's left edge.
local function inCell(x)
    return x - W.CELL_X
end
W.inCell = inCell

local function matchesSearch(dungeon)
    local text = W.dungeonSearch
    if not text or text == "" then
        return true
    end
    local needle = string.lower(text)
    return string.find(string.lower(Dungeons.name(dungeon.id)), needle, 1, true) ~= nil
        or string.find(string.lower(dungeon.short or ""), needle, 1, true) ~= nil
end

-- Fills the cells, the level's dungeons first, then the others shown; the
-- search leaves out what does not match. Returns how many of each list.
function W.refreshDungeons(locked)
    local DS = ns.DS
    local levelList, otherList, others, raidList = W.dungeonSections()
    local level, other, raid = {}, {}, {}
    local list = {}
    for _, part in ipairs({ { levelList, level }, { otherList, other }, { raidList, raid } }) do
        for _, dungeon in ipairs(part[1]) do
            if matchesSearch(dungeon) then
                part[2][#part[2] + 1] = dungeon
            end
        end
    end
    for _, part in ipairs({ level, other, raid }) do
        for _, dungeon in ipairs(part) do
            list[#list + 1] = dungeon
        end
    end
    local selected = W.selectedDungeons()
    ui.dungeonHeader.subtitle:SetText(string.format(L["%d selected"], #W.selectedVisibleIds()))
    ui.otherToggle:SetCount(others)
    ui.otherToggle:SetExpanded(W.showOthers)
    ui.otherToggle:SetShown(others > 0)
    local known = ns.Features.countsKnown()
    local playerLevel = Party.playerLevel() or 1
    for i, cell in ipairs(dungeonCells) do
        local dungeon = list[i]
        cell.dungeon = dungeon
        if dungeon then
            local checked = selected[dungeon.id] == true
            -- While searching: WoW's greyed check box, the row no longer ticks.
            cell:SetEnabled(not locked)
            cell.checkBox:SetDesaturated(locked == true)
            cell.mark:SetDesaturated(locked == true)
            cell.checkBox:SetAlpha(locked and 0.5 or 1)
            cell.mark:SetAlpha(locked and 0.6 or 1)
            cell.label:SetText(Dungeons.name(dungeon.id))
            DS:SetTextColor(cell.label, checked and "gold" or "text")
            cell.level:SetStyle(DS:LevelColorName(playerLevel, dungeon.min, dungeon.max))
            cell.level:SetText(Dungeons.rangeText(dungeon))
            W.paintRowCounts(cell.counts, known and ns.QueueWindow.lookingCounts({ [dungeon.id] = true }))
            local summary = ns.QuestPrep.summary(dungeon.id)
            cell.inLog = #ns.Quests.forDungeon(dungeon.id)
            cell.toGetCount = summary.get
            local any = summary.get + summary.log > 0
            cell.fold:SetShown(any)
            W.paintFold(cell.fold, W.questsOpen(dungeon.id))
            cell.toGet:SetShown(any)
            cell.noQuests:SetShown(not any)
            if any then
                local pill = summary.get > 0 and (QUEST_TO_GET .. " " .. summary.get)
                    or (QUEST_IN_LOG .. " " .. summary.log)
                cell.toGet:SetText(pill)
                cell.toGet.box:SetSurface(summary.get > 0 and { "gold", DS.alpha.tintFill } or "open")
                cell.toGet:SetWidth(math.max(DS.size.pillHeight,
                    math.ceil(cell.toGet.label:GetStringWidth() or 20) + 2 * DS.space.m))
            end
            -- How many listed groups have a place for the player.
            local needing = #ns.QueueWindow.groupsNeedingMe({ [dungeon.id] = true })
            if needing > 0 then
                cell.groups:SetText(ns.Locale.count(needing, "%d group", "%d groups"))
                DS:SetTextColor(cell.groups, "gold")
            else
                cell.groups:SetText("—")
                DS:SetTextColor(cell.groups, "textDim")
            end
            cell:SetChecked(checked)
            cell:Show()
        else
            cell:Hide()
            W.hideQuestBlock(cell)
        end
    end
    ui.empty:SetShown(#levelList == 0)
    if (Party.playerLevel() or 0) < W.DUNGEON_LEVEL then
        ui.empty:SetText(string.format(L["Dungeons open up at level %d."], W.DUNGEON_LEVEL))
    else
        ui.empty:SetText(L["No dungeons fit your level. Open 'Other dungeons' to pick one anyway."])
    end
    return #level, #other, #raid
end

-- Places cells first .. first + count - 1 from y down, each with its
-- quests under it when folded open; returns the new y.
function W.layoutCells(y, first, count)
    for i = 1, count do
        local cell = dungeonCells[first + i - 1]
        W.placeInList(cell, W.ROW_X + W.CELL_X, y - CELL_Y)
        local below = W.layoutQuestBlock(cell, y - W.ROW_H)
        local open = below ~= y - W.ROW_H
        cell.panel:SetShown(open)
        cell.panel:SetHeight(y - below)
        y = below - W.ROW_GAP
    end
    return y
end

function W.placeInList(widget, x, y)
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT", W.listContent, "TOPLEFT", x, y)
end

-- The list's title, tools and column titles stay put; the rows under them
-- scroll on their own (W.listScroll) down to the window's bottom. Returns
-- the y under the column titles. locked: while searching, nothing can be
-- ticked (the folds still open).
function W.layoutDungeonList(y, locked)
    local levelCount, otherCount, raidCount = W.refreshDungeons(locked)
    Widgets.setEnabled(ui.selectAll, not locked)
    Widgets.setEnabled(ui.selectNone, not locked)
    for _, widget in ipairs({ ui.dungeonHeader, ui.dungeonTools, ui.dungeonBand }) do
        widget:Show()
    end
    W.place(ui.dungeonHeader, W.PAD, y - 2)
    ui.dungeonTools:ClearAllPoints()
    ui.dungeonTools:SetPoint("TOPRIGHT", W.content, "TOPRIGHT", W.RIGHT_OFFSET, y + 2)
    W.place(ui.dungeonBand, 0, y - HEADER_HEIGHT)
    ui.dungeonBand:SetWidth(W.WIDTH)
    W.hideHeaderLooking()
    local top = y - HEADER_HEIGHT - BAND_HEIGHT
    W.listScroll:ClearAllPoints()
    W.listScroll:SetPoint("TOPLEFT", W.middle, "TOPLEFT", 0, top)
    W.listScroll:SetPoint("BOTTOMRIGHT", W.middle, "BOTTOMRIGHT", -W.SCROLLBAR, 0)
    W.listScroll:Show()
    y = -8
    W.placeInList(ui.empty, W.PAD, y - 4)
    y = levelCount > 0 and W.layoutCells(y, 1, levelCount) or (y - W.ROW_H)
    if ui.otherToggle:IsShown() then
        W.placeInList(ui.otherToggle, W.ROW_X, y - 2)
        y = W.layoutCells(y - W.ROW_H, levelCount + 1, otherCount)
    end
    ui.raidTitle:SetShown(raidCount > 0)
    if raidCount > 0 then
        W.placeInList(ui.raidTitle, W.ROW_X + W.CELL_X, y - W.SPACE.m)
        y = W.layoutCells(y - W.SPACE.m - W.ROW_H, levelCount + otherCount + 1, raidCount)
    end
    W.listScroll:SetContentHeight(-y + W.SPACE.xl)
    return top
end

function W.hideDungeonList()
    W.listScroll:Hide()
    if W.listScroll.bar then
        W.listScroll.bar:Hide()
    end
    for _, cell in ipairs(dungeonCells) do
        W.hideQuestBlock(cell)
        cell:Hide()
    end
    for _, widget in ipairs({ ui.dungeonHeader, ui.dungeonTools, ui.dungeonBand, ui.otherToggle, ui.raidTitle,
        ui.empty }) do
        widget:Hide()
    end
end

-- Who is looking, per role, in a list row: the role's icon and its number,
-- bold and white as the design writes them, a zero dimmed.
function W.buildRowCounts(parent)
    local DS = ns.DS
    local counts = Widgets.roleCounts(parent, 19, 36)
    for role, text in pairs(counts.texts) do
        text:SetFontObject(DS:GetFont("smallBold"))
        text:ClearAllPoints()
        text:SetPoint("LEFT", counts.icons[role], "RIGHT", 2, 0)
    end
    return counts
end

function W.paintRowCounts(counts, looking)
    Widgets.setRoleCounts(counts, looking)
    for role, text in pairs(counts.texts) do
        ns.DS:SetTextColor(text, looking and (looking[role] or 0) > 0 and "text" or "textDim")
    end
end

-- A list row's tick box, as the design draws it: WoW's check box with its
-- tick, the whole row clickable, a hover over the row, and a faint gold panel
-- for when the row folds open.
-- rowHeight: the row's height (the dungeon list's by default).
function W.buildTickCell(rowHeight)
    local DS = ns.DS
    rowHeight = rowHeight or W.ROW_H
    local cellY = (rowHeight - CHECK) / 2
    local cell = CreateFrame("CheckButton", nil, W.listContent)
    cell:SetSize(CHECK, CHECK)
    -- WoW's own check box and tick.
    cell.checkBox = cell:CreateTexture(nil, "ARTWORK")
    cell.checkBox:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
    cell.checkBox:SetSize(CHECK + 8, CHECK + 8)
    cell.checkBox:SetPoint("CENTER")
    local mark = cell:CreateTexture(nil, "OVERLAY")
    mark:SetTexture(DS.assets.check)
    mark:SetAllPoints(cell.checkBox)
    cell:SetCheckedTexture(mark)
    cell.mark = mark
    -- A disabled CheckButton shows this one instead of the checked texture.
    if cell.SetDisabledCheckedTexture then
        local greyed = cell:CreateTexture(nil, "OVERLAY")
        greyed:SetTexture(DS.assets.check)
        greyed:SetAllPoints(cell.checkBox)
        greyed:SetDesaturated(true)
        greyed:SetAlpha(0.6)
        cell:SetDisabledCheckedTexture(greyed)
    end
    -- The whole row ticks the dungeon.
    cell:SetHitRectInsets(-W.CELL_X, -(W.ROW_W - W.CELL_X - CHECK), -cellY, -cellY)
    cell.hover = cell:CreateTexture(nil, "HIGHLIGHT")
    cell.hover:SetColorTexture(1, 1, 1, DS.hover.row)
    cell.hover:SetPoint("TOPLEFT", cell, "TOPLEFT", -W.CELL_X, cellY)
    cell.hover:SetSize(W.ROW_W, rowHeight)
    -- Folded open: the row and its quests on a faint gold panel.
    cell.panel = CreateFrame("Frame", nil, cell)
    cell.panel:SetPoint("TOPLEFT", cell, "TOPLEFT", -W.CELL_X, cellY)
    cell.panel:SetSize(W.ROW_W, rowHeight)
    cell.panel:SetFrameLevel(math.max(0, (cell:GetFrameLevel() or 1) - 1))
    DS:Box(cell.panel, "open", "border")
    cell.panel:Hide()
    return cell
end

local function buildCell()
    local DS = ns.DS
    local cell = W.buildTickCell()
    cell.label = DS:Text(cell, "rowName", "")
    cell.label:SetPoint("LEFT", cell, "LEFT", inCell(NAME_X), 0)
    cell.label:SetWidth(COLUMN_X.level - NAME_X - 8)
    local function fold(self)
        local owner = self.owner or self:GetParent()
        if owner.dungeon then
            W.toggleQuests(owner.dungeon.id)
        end
    end
    cell.fold = CreateFrame("Button", nil, cell)
    cell.fold:SetSize(W.FOLD_WIDTH, W.FOLD_WIDTH)
    cell.fold:SetPoint("LEFT", cell, "LEFT", inCell(ARROW_X), 0)
    cell.fold.arrow = cell.fold:CreateTexture(nil, "ARTWORK")
    cell.fold.arrow:SetPoint("CENTER")
    cell.fold.arrow:SetSize(15, 15)
    cell.fold.arrow:SetTexture(DS.assets.chevronRight)
    cell.fold.arrow:SetVertexColor(DS:Color("goldMuted"))
    cell.fold.iconLabel = "Dungeon quests"
    cell.fold:SetScript("OnClick", fold)
    Widgets.tooltip(cell.fold, "Dungeon quests", "Show or hide the quests for this dungeon.")
    cell.level = DS:CreatePill(cell, "", "levelOk")
    cell.level:SetPoint("LEFT", cell, "LEFT", inCell(COLUMN_X.level), 0)
    -- The quests: "! 5" to pick up (or "? 2" in the log), a pill that folds
    -- the row open; a dash without any.
    cell.toGet = CreateFrame("Button", nil, cell)
    cell.toGet:SetHeight(DS.size.pillHeight)
    cell.toGet:SetPoint("LEFT", cell, "LEFT", inCell(COLUMN_X.quests), 0)
    -- A pill: fully round, as every pill (DS:CreatePill).
    cell.toGet.box = DS:Box(cell.toGet, { "gold", DS.alpha.tintFill }, { "gold", DS.alpha.tintEdge },
        math.floor(DS.size.pillHeight / 2))
    cell.toGet.label = DS:Text(cell.toGet, "tiny", "")
    DS:SetTextColor(cell.toGet.label, "gold")
    cell.toGet.label:SetPoint("CENTER")
    cell.toGet:SetFontString(cell.toGet.label)
    cell.toGet:SetScript("OnClick", fold)
    Widgets.tooltip(cell.toGet, "Quests to pick up",
        "Quests for this dungeon you can still pick up. Click to see where their quest givers are.")
    cell.noQuests = DS:Text(cell, "small", "—")
    DS:SetTextColor(cell.noQuests, "textDim")
    cell.noQuests:SetPoint("LEFT", cell, "LEFT", inCell(COLUMN_X.quests), 0)
    cell.groups = DS:Text(cell, "smallBold", "")
    cell.groups:SetPoint("LEFT", cell, "LEFT", inCell(COLUMN_X.groups), 0)
    cell.groups:SetWidth(COLUMN_WIDTHS.groups - 4)
    cell.counts = W.buildRowCounts(cell)
    cell.counts:SetPoint("LEFT", cell, "LEFT", inCell(COLUMN_X.looking), 0)
    cell:SetScript("OnClick", function(self)
        if self.dungeon then
            local selected = W.selectedDungeons()
            W.tickDungeon(selected, self.dungeon.id, self:GetChecked() and true or nil)
            W.keepDungeons(selected)
        end
        W.setHint("")
        if self:GetChecked() and not ns.LfgList.searchIfMissing() then
            ns.LfgList.searchIfStale(5)
        end
        ns.Window.refresh()
    end)
    return cell
end

-- All, None and a search box for a list's title line, at its right.
-- onSearch(text) keeps the text; the window refreshes after each.
function W.buildListTools(onSearch, onAll, onNone)
    local DS = ns.DS
    local tools = CreateFrame("Frame", nil, W.content)
    tools:SetSize(300, 28)
    local ok, search = pcall(CreateFrame, "EditBox", nil, tools, "SearchBoxTemplate")
    if not ok or not search then
        search = CreateFrame("EditBox", nil, tools)
    end
    search:SetSize(180, DS.size.field)
    search:SetAutoFocus(false)
    for _, key in ipairs({ "Left", "Middle", "Right" }) do
        if type(search[key]) == "table" and search[key].Hide then
            search[key]:Hide()
        end
    end
    DS:Box(search, "field", "line")
    if search.SetTextInsets then
        search:SetTextInsets(30, ns.DS.space.ml, 0, 0)
    end
    if search.SetFontObject then
        search:SetFontObject(DS:GetFont("body"))
    end
    -- The design's magnifier, and "Search" in the body font while empty.
    local icon = type(search.searchIcon) == "table" and search.searchIcon or search:CreateTexture(nil, "OVERLAY")
    icon:ClearAllPoints()
    icon:SetPoint("LEFT", search, "LEFT", 11, 0)
    icon:SetSize(15, 15)
    icon:SetTexture(DS.assets.search)
    icon:SetTexCoord(0, 1, 0, 1)
    icon:SetVertexColor(DS:Color("textMuted"))
    local hint = type(search.Instructions) == "table" and search.Instructions
    if hint and hint.SetFontObject then
        hint:SetFontObject(DS:GetFont("body"))
        DS:SetTextColor(hint, "textDim")
        hint:ClearAllPoints()
        hint:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    end
    search:SetPoint("RIGHT", tools, "RIGHT", 0, 0)
    search:HookScript("OnTextChanged", function(self)
        onSearch(self:GetText())
        ns.Window.refresh()
    end)
    tools.search = search
    tools.none = DS:CreateButton(tools, "None", "ghost", nil, DS.size.smallButton)
    tools.none:SetPoint("RIGHT", search, "LEFT", -DS.space.xl, 0)
    tools.none.label:SetFontObject(DS:GetFont("smallBold"))
    DS:SetTextColor(tools.none.label, "goldMuted")
    tools.none:SetScript("OnClick", onNone)
    local dot = DS:Text(tools, "small", "·")
    DS:SetTextColor(dot, "separator")
    dot:SetPoint("RIGHT", tools.none, "LEFT", -2, 0)
    tools.all = DS:CreateButton(tools, "All", "ghost", nil, DS.size.smallButton)
    tools.all.label:SetFontObject(DS:GetFont("smallBold"))
    DS:SetTextColor(tools.all.label, "goldMuted")
    tools.all:SetPoint("RIGHT", dot, "LEFT", -2, 0)
    tools.all:SetScript("OnClick", onAll)
    return tools
end

-- The column titles on a dark band: { { "Level", x }, ... }, x within a row.
function W.buildBand(titles)
    local DS = ns.DS
    local band = CreateFrame("Frame", nil, W.content)
    band:SetHeight(BAND_HEIGHT)
    local bandFill = DS:Surface("band")
    DS:Fill(band, bandFill[1], bandFill[2])
    for _, column in ipairs(titles) do
        local label = DS:CreateFieldLabel(band, ns.Locale.mark(column[1]))
        DS:SetTextColor(label, "textDim")
        label:SetPoint("LEFT", band, "LEFT", W.ROW_X + column[2], 0)
    end
    return band
end

function W.buildDungeons()
    local DS = ns.DS
    W.listScroll = DS:CreateScrollArea(W.middle)
    W.listScroll:SetFrameLevel(W.scroll:GetFrameLevel() + 10)
    if W.listScroll.bar then
        W.listScroll.bar:SetFrameLevel(W.listScroll:GetFrameLevel() + 10)
    end
    W.listScroll:SetWidth(W.WIDTH)
    W.listContent = W.listScroll.content
    W.listContent:SetWidth(W.WIDTH)
    W.listScroll:Hide()
    ui.dungeonHeader = DS:CreateSectionHeader(W.content, "Dungeons", "")
    ui.dungeonHeader:SetWidth(W.CONTENT)
    ui.dungeonHeader:SetHeight(23)
    -- How many are ticked, on the title's line.
    ui.dungeonHeader.subtitle:SetFontObject(DS:GetFont("caption"))
    ui.dungeonHeader.subtitle:ClearAllPoints()
    ui.dungeonHeader.subtitle:SetPoint("LEFT", ui.dungeonHeader.title, "RIGHT", DS.space.l, 0)
    -- The counts of who is looking on a list's header line (Quests and
    -- Battlegrounds tabs).
    ui.headerLookingDot = Widgets.text(W.content, "GameFontNormal")
    ui.headerLookingDot:SetText("·")
    ui.headerLookingDot:SetTextColor(ns.DS:Color("separator"))
    ui.headerLooking = Widgets.roleCounts(W.content, 15, 47)
    ui.headerLooking:EnableMouse(true)
    Widgets.tooltip(ui.headerLooking, "Looking now", "Tanks, healers and DPS looking for your dungeons: other "
        .. "Forever Groups players and solo players in WoW's Group Finder. Someone who can play more roles counts "
        .. "for each.")
    ui.headerLookingGroups = Widgets.text(W.content, "GameFontNormalSmall")

    local tools = W.buildListTools(function(text)
        W.dungeonSearch = text
    end, function()
        W.selectVisible(true)
    end, function()
        W.selectVisible(false)
    end)
    ui.dungeonTools = tools
    ui.dungeonSearch = tools.search
    ui.selectAll, ui.selectNone = tools.all, tools.none
    ui.dungeonLinks = tools
    ui.dungeonBand = W.buildBand({ { "Dungeon", 42 }, { "Level", COLUMN_X.level }, { "Quests", COLUMN_X.quests },
        { "Groups", COLUMN_X.groups }, { "Looking", COLUMN_X.looking } })

    ui.otherToggle = DS:CreateCollapsibleHeader(W.listContent, "Other dungeons", function(expanded)
        W.showOthers = expanded
        ns.LfgList.searchIfStale(5)
        ns.Window.refresh()
    end)
    ui.otherToggle:SetWidth(W.ROW_W)
    ui.raidTitle = DS:Text(W.listContent, "smallBold", L["10 players · searched on its own"])
    DS:SetTextColor(ui.raidTitle, "goldMuted")
    for i = 1, W.COLUMNS * W.MAX_ROWS do
        dungeonCells[i] = buildCell()
    end
    ui.empty = DS:Text(W.listContent, "small", "")
    ui.empty:SetWidth(W.CONTENT)
    ui.empty:SetWordWrap(true)
    ui.empty:SetText(L["No dungeons fit your level. Open 'Other dungeons' to pick one anyway."])
end
