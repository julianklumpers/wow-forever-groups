local _, ns = ...

local L = ns.L

local W = ns.WindowParts
local Widgets = ns.Widgets
local Dungeons = ns.Dungeons
local Party = ns.Party
local ui = W.ui
local dungeonCells = W.dungeonCells

-- The Dungeons tab's list in the middle column, as the design draws it: a
-- title with how many are ticked, All / None and a search box, "For your
-- level", then a card per dungeon (its picture, tick, name, level range and
-- how it suits the player, quests, groups, who looks, the button that folds
-- its quests open), and the other dungeons under a header that folds open.
W.ROW_X = ns.DS.space.l
-- The rows end short of the scroll bar (its arrows are about 14 wide in the
-- right margin) by a gap.
W.ROW_W = W.WIDTH - W.ROW_X - W.MARGIN - ns.DS.space.m
W.ROW_H = 58
W.ROW_GAP = 2
local CARD_GAP = ns.DS.space.s
W.CARD_GAP = CARD_GAP
local OTHERS_H = 40
local FOLD_BOX = 28
W.FOLD_BOX = FOLD_BOX
local CHECK = 19
W.CELL_SIZE = CHECK
-- The cell (the tick box) sits this far into its row, centred; the rest of
-- the row is laid out from the cell's left edge.
W.CELL_X = ns.DS.space.m
-- A dungeon card's tick sits further in than a quest's or battleground's.
local CARD_X = 14
W.DUNGEON_CELL_X = CARD_X
local CELL_Y = (W.ROW_H - CHECK) / 2
local NAME_LEFT = 46
W.NAME_LEFT = NAME_LEFT
-- How bright a card's picture shows; a ticked card's warm, as on the Raids
-- tab.
local ART_LIGHT = { 0.5, 0.5, 0.5 }
local ART_CHOSEN = { 0.8, 0.55, 0.3 }
local LEVEL_WORDS = ns.Locale.mark({ levelOk = "Your level", levelAlmost = "Nearly your level", levelHard = "Hard",
    levelHigh = "Too high", levelLow = "Too low" })
-- Where a battleground's row has its fold arrow.
W.ARROW_X = 36
-- The section header (its title's line and the design's 14 under it) and the
-- table header (8 20 round an 11 label).
local HEADER_HEIGHT = 20 + 14
local BAND_HEIGHT = 8 + 13 + 8
W.LIST_HEADER_HEIGHT, W.BAND_HEIGHT = HEADER_HEIGHT, BAND_HEIGHT

-- x in the row to x from the cell's left edge.
local function inCell(x)
    return x - W.CELL_X
end
W.inCell = inCell

local function inCard(x)
    return x - CARD_X
end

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
    ui.otherToggle.count:SetText(string.format(L["%d outside your level"], others))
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
            local suits = DS:LevelColorName(playerLevel, dungeon.min, dungeon.max)
            cell.level:SetStyle(suits)
            cell.level:SetText(Dungeons.rangeText(dungeon))
            cell.level:SetShown(dungeon.min ~= nil)
            cell.suits:SetText(LEVEL_WORDS[suits] and L[LEVEL_WORDS[suits]] or "")
            cell.card.box:SetEdge(checked and "gold" or "line")
            cell.card.box:SetSurface(checked and "open" or "band")
            if cell.artFor ~= dungeon.id then
                cell.artFor, cell.artHeight = dungeon.id, nil
            end
            local light = checked and ART_CHOSEN or ART_LIGHT
            cell.card.art:SetVertexColor(light[1], light[2], light[3])
            W.paintRowCounts(cell.counts, known and ns.QueueWindow.lookingCounts({ [dungeon.id] = true }))
            local summary = ns.QuestPrep.summary(dungeon.id)
            cell.inLog = #ns.Quests.forDungeon(dungeon.id)
            cell.toGetCount = summary.get
            local quests = summary.get + summary.log
            local any = quests > 0
            cell.fold:SetShown(any)
            W.paintFold(cell.fold, W.questsOpen(dungeon.id))
            cell.toGet:SetShown(any)
            cell.noQuests:SetShown(not any)
            if any then
                cell.toGet:SetText(ns.Locale.count(quests, "%d quest", "%d quests"))
                cell.toGet:SetWidth(math.ceil(cell.toGet.label:GetStringWidth() or 60) + 4)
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
        W.placeInList(cell, W.ROW_X + CARD_X, y - CELL_Y)
        local below = W.layoutQuestBlock(cell, y - W.ROW_H)
        local height = y - below
        cell.card:SetHeight(height)
        if cell.artHeight ~= height then
            cell.artHeight = height
            local file, crop = Dungeons.art(cell.artFor, W.ROW_W / height)
            cell.card.art:SetShown(file ~= nil)
            if file then
                cell.card.art:CoverFile(file, crop, W.ROW_W - 2, height - 2)
                cell.card.art:Fade("deep", 0.15, 0.97)
            end
        end
        y = below - CARD_GAP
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
    ui.dungeonBand.label:SetShown(levelCount > 0)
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
        y = y - ns.DS.space.m
        W.placeInList(ui.otherToggle, W.ROW_X, y)
        y = W.layoutCells(y - OTHERS_H - CARD_GAP, levelCount + 1, otherCount)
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
        cell.greyed = greyed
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

local function fold(self)
    local owner = self.owner or self:GetParent()
    if owner.dungeon then
        W.toggleQuests(owner.dungeon.id)
    end
end

-- A card's light under the mouse: the tick box is the button, the card
-- only its back, so the card lights up from the box's own enter and leave.
function W.hoverCard(cell)
    local DS = ns.DS
    local light = DS:Round(cell.card, "white", DS.hover.faint, nil, 0, DS.radius.card)
    for _, texture in ipairs(light.fills) do
        texture:SetDrawLayer("BORDER")
        texture:SetBlendMode("ADD")
        texture:Hide()
    end
    local function show(on)
        for _, texture in ipairs(light.fills) do
            texture:SetShown(on)
        end
    end
    cell:HookScript("OnEnter", function()
        show(true)
    end)
    cell:HookScript("OnLeave", function()
        show(false)
    end)
end

local function buildCell()
    local DS = ns.DS
    local cell = CreateFrame("CheckButton", nil, W.listContent)
    cell:SetSize(CHECK, CHECK)
    cell.checkBox = cell:CreateTexture(nil, "ARTWORK")
    cell.checkBox:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
    cell.checkBox:SetSize(CHECK + 8, CHECK + 8)
    cell.checkBox:SetPoint("CENTER")
    cell.mark = cell:CreateTexture(nil, "OVERLAY")
    cell.mark:SetTexture(DS.assets.check)
    cell.mark:SetAllPoints(cell.checkBox)
    cell:SetCheckedTexture(cell.mark)
    if cell.SetDisabledCheckedTexture then
        local greyed = cell:CreateTexture(nil, "OVERLAY")
        greyed:SetTexture(DS.assets.check)
        greyed:SetAllPoints(cell.checkBox)
        greyed:SetDesaturated(true)
        greyed:SetAlpha(0.6)
        cell:SetDisabledCheckedTexture(greyed)
        cell.greyed = greyed
    end
    -- The whole card's first line ticks the dungeon.
    cell:SetHitRectInsets(-CARD_X, -(W.ROW_W - CARD_X - CHECK), -CELL_Y, -CELL_Y)
    cell.card = CreateFrame("Frame", nil, cell)
    cell.card:SetPoint("TOPLEFT", cell, "TOPLEFT", -CARD_X, CELL_Y)
    cell.card:SetSize(W.ROW_W, W.ROW_H)
    cell.card:SetFrameLevel(math.max(0, (cell:GetFrameLevel() or 1) - 1))
    cell.card.box = DS:Box(cell.card, "band", "line", "card")
    cell.card.art = DS:CreateRoundedArt(cell.card, 1, DS.radius.card - 1, 1)
    W.hoverCard(cell)

    cell.label = DS:Text(cell, "cardTitle", "")
    cell.label:SetJustifyH("LEFT")
    cell.label:SetPoint("BOTTOMLEFT", cell, "LEFT", inCard(NAME_LEFT), 1)
    cell.level = DS:CreatePill(cell, "", "levelOk")
    cell.level:SetPoint("TOPLEFT", cell, "LEFT", inCard(NAME_LEFT), -3)
    cell.suits = DS:Text(cell, "small", "")
    cell.suits:SetPoint("LEFT", cell.level, "RIGHT", DS.space.m, 0)

    cell.fold = CreateFrame("Button", nil, cell)
    cell.fold:SetSize(FOLD_BOX, FOLD_BOX)
    cell.fold:SetPoint("LEFT", cell, "LEFT", inCard(W.ROW_W - DS.space.l - FOLD_BOX), 0)
    DS:Box(cell.fold, "field", "line", "medium")
    DS:Hover(cell.fold, "control", "medium")
    cell.fold.arrow = cell.fold:CreateTexture(nil, "ARTWORK")
    cell.fold.arrow:SetPoint("CENTER")
    cell.fold.arrow:SetSize(13, 13)
    cell.fold.arrow:SetTexture(DS.assets.chevronRight)
    cell.fold.arrow:SetVertexColor(DS:Color("text"))
    cell.fold.iconLabel = "Dungeon quests"
    cell.fold:SetScript("OnClick", fold)
    Widgets.tooltip(cell.fold, "Dungeon quests", "Show or hide the quests for this dungeon.")

    cell.counts = W.buildRowCounts(cell)
    cell.counts:SetPoint("RIGHT", cell.fold, "LEFT", -DS.space.xl, 0)
    cell.groups = DS:Text(cell, "smallBold", "")
    cell.groups:SetJustifyH("LEFT")
    cell.groups:SetWidth(100)
    cell.groups:SetPoint("LEFT", cell.counts, "LEFT", -120, 0)
    -- "5 quests" (to pick up and in the log), which folds the card open; a
    -- dash without any.
    cell.toGet = CreateFrame("Button", nil, cell)
    cell.toGet:SetHeight(DS.size.pillHeight)
    cell.toGet:SetPoint("LEFT", cell.groups, "LEFT", -110, 0)
    cell.toGet.label = DS:Text(cell.toGet, "smallBold", "")
    DS:SetTextColor(cell.toGet.label, "gold")
    cell.toGet.label:SetPoint("LEFT")
    cell.toGet:SetFontString(cell.toGet.label)
    cell.toGet:SetScript("OnClick", fold)
    Widgets.tooltip(cell.toGet, "Quests to pick up",
        "Quests for this dungeon you can still pick up. Click to see where their quest givers are.")
    cell.noQuests = DS:Text(cell, "smallBold", "—")
    DS:SetTextColor(cell.noQuests, "textDim")
    cell.noQuests:SetPoint("LEFT", cell.toGet, "LEFT", 0, 0)
    cell.label:SetPoint("RIGHT", cell.toGet, "LEFT", -DS.space.l, 0)
    cell:SetScript("OnClick", function(self)
        if self.dungeon then
            local selected = W.selectedDungeons()
            W.tickDungeon(selected, self.dungeon.id, self:GetChecked() and true or nil)
            W.keepDungeons(selected)
        end
        W.setHint("")
        ns.LfgList.searchTicked()
        ns.Window.refresh()
    end)
    return cell
end

-- A section's title and a count on a band that folds it open, as the Raids
-- tab's sections ("Other dungeons", "Not in your quest log"). onClick gets
-- the header.
function W.buildFoldBand(title, onClick)
    local DS = ns.DS
    local header = CreateFrame("Button", nil, W.listContent)
    header:SetSize(W.ROW_W, OTHERS_H)
    DS:Box(header, "band", "line", "card")
    DS:Hover(header, "faint", "card")
    header.chevron = header:CreateTexture(nil, "OVERLAY")
    header.chevron:SetSize(12, 12)
    header.chevron:SetPoint("LEFT", DS.space.xl, 0)
    header.chevron:SetVertexColor(DS:Color("goldMuted"))
    header.label = DS:Text(header, "cardTitle", L[title])
    header.label:SetPoint("LEFT", header.chevron, "RIGHT", DS.space.l, 0)
    header:SetFontString(header.label)
    header.count = DS:Text(header, "caption", "")
    header.count:SetPoint("LEFT", header.label, "RIGHT", DS.space.l, 0)
    function header.SetExpanded(self, on)
        self.expanded = on and true or false
        self.chevron:SetTexture(self.expanded and DS.assets.chevronDown or DS.assets.chevronRight)
    end
    header:SetScript("OnClick", onClick)
    header:SetExpanded(false)
    return header
end
W.FOLD_BAND_H = OTHERS_H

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
    tools.dot = dot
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
    ui.dungeonBand = CreateFrame("Frame", nil, W.content)
    ui.dungeonBand:SetHeight(BAND_HEIGHT)
    ui.dungeonBand.label = DS:Text(ui.dungeonBand, "label", ns.Locale.upper(L["For your level · pick one or more"]))
    ui.dungeonBand.label:SetPoint("BOTTOMLEFT", ui.dungeonBand, "BOTTOMLEFT", W.ROW_X + 2, 2)

    ui.otherToggle = W.buildFoldBand(ns.Locale.mark("Other dungeons"), function(self)
        W.showOthers = not self.expanded
        ns.LfgList.searchIfStale(5)
        ns.Window.refresh()
    end)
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
