local _, ns = ...

local L = ns.L

local W = ns.WindowParts
local Widgets = ns.Widgets
local DungeonQuests = ns.DungeonQuests
local DETAIL_HEIGHT = W.DETAIL_HEIGHT

-- A dungeon row folds open to the dungeon's quests: those to get, each with
-- its quest giver, zone and a Waypoint button (a chain's open step on a line
-- under it), then those in the quest log. At most MAX_LINES lines; the mouse
-- wheel scrolls the rest. What is open stays open (charDb.openQuests).
W.FOLD_X = 23
W.FOLD_WIDTH = 14
local BLOCK_X = W.FOLD_X + W.FOLD_WIDTH
local BLOCK_WIDTH = W.ROW_WIDTH - BLOCK_X
local HEADER = 22
local LINE = 22
local MAX_LINES = 6
local FOOTER = 16
local GAP = 6
local NAME_X, GIVER_X = 18, 214
local BUTTON_WIDTH = 80
local ICONS = { get = "Interface\\GossipFrame\\AvailableQuestIcon", log = "Interface\\GossipFrame\\ActiveQuestIcon" }
local DONE_ICON = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t"
local OPEN_ICON = "|TInterface\\RaidFrame\\ReadyCheck-Waiting:12|t"

local function openSet()
    if type(ns.charDb.openQuests) ~= "table" then
        ns.charDb.openQuests = {}
    end
    return ns.charDb.openQuests
end

function W.questsOpen(dungeon)
    return openSet()[dungeon] == true
end

-- The arrow before a dungeon's name: right while folded, down while open.
function W.paintFold(fold, open)
    fold.open = open
    fold.arrow:SetRotation(open and -math.pi / 2 or 0)
end

function W.toggleQuests(dungeon)
    openSet()[dungeon] = not W.questsOpen(dungeon) or nil
    ns.Window.refresh()
end

local function showTooltip(row)
    local item = row.item
    if not item or not GameTooltip then
        return
    end
    local quest = item.entry.quest
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(item.name, 1, 0.82, 0)
    if item.complete then
        GameTooltip:AddLine(L["Complete: ready to turn in."], 0.4, 1, 0.4)
    elseif item.status == "log" then
        GameTooltip:AddLine(L["In your quest log"], 0.4, 1, 0.4)
    end
    if quest.level then
        GameTooltip:AddLine(string.format(L["Level %d, from level %d"], quest.level, quest.requires or 1), 1, 1, 1)
    end
    local place = item.status == "get" and DungeonQuests.place(item.entry) or quest
    if place.starter then
        GameTooltip:AddLine(string.format(L["Starts from %s"], place.starter), 1, 1, 1, true)
    end
    if quest.chain then
        GameTooltip:AddLine(L["Quests to do first:"], 1, 0.82, 0)
        local player = ns.QuestPrep.player()
        for _, stepId in ipairs(quest.chain) do
            local step = DungeonQuests.step(stepId) or {}
            GameTooltip:AddLine(string.format("%s %s", player.done(stepId) and DONE_ICON or OPEN_ICON,
                ns.QuestPrep.title(stepId, step.name)), 1, 1, 1)
        end
    end
    if item.map then
        GameTooltip:AddLine(L["Click Waypoint for the arrow to the quest giver."], 0.6, 0.6, 0.6, true)
    end
    GameTooltip:Show()
end

local function waypointButton(parent)
    local button = Widgets.backdropFrame("Button", parent)
    button:SetSize(BUTTON_WIDTH, LINE - 4)
    Widgets.addOutline(button)
    Widgets.paintOutline(button, { 1, 1, 1, 0.04 }, { 1, 0.82, 0, 0.5 })
    local text = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    text:SetPoint("CENTER")
    button:SetFontString(text)
    button.label = text
    button:SetText(L["Waypoint"])
    button:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    button:SetScript("OnClick", function(self)
        ns.QuestPrep.setWaypoint(self:GetParent().item)
    end)
    return button
end

local function buildRow(block, i)
    local row = CreateFrame("Button", nil, block)
    row:SetSize(BLOCK_WIDTH, LINE)
    row:SetPoint("TOPLEFT", block, "TOPLEFT", 0, -HEADER - (i - 1) * LINE)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(14, 14)
    row.icon:SetPoint("LEFT", row, "LEFT", 0, 0)
    row.name = Widgets.text(row, "GameFontHighlightSmall")
    row.name:SetWordWrap(false)
    row.giver = Widgets.text(row, "GameFontDisableSmall")
    row.giver:SetPoint("LEFT", row, "LEFT", GIVER_X, 0)
    row.giver:SetWidth(BLOCK_WIDTH - GIVER_X - BUTTON_WIDTH - 8)
    row.giver:SetWordWrap(false)
    row.waypoint = waypointButton(row)
    row.waypoint:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.note = Widgets.text(row, "GameFontDisableSmall")
    row.note:SetPoint("CENTER", row.waypoint, "CENTER", 0, 0)
    local line = row:CreateTexture(nil, "BACKGROUND")
    line:SetHeight(1)
    line:SetColorTexture(1, 1, 1, 0.06)
    line:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    line:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
    local hover = row:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 1, 1, 0.05)
    row:SetScript("OnEnter", showTooltip)
    row:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    block.rows[i] = row
    return row
end

local function place(item, zone)
    if not item.giver then
        return zone or ""
    end
    return zone and string.format("%s |cff808080·|r |cffd9b866%s|r", item.giver, zone) or item.giver
end

-- One line: a quest (to get or in the log), or a chain's open step under it.
local function paintRow(row, shown)
    local item = shown.item
    row.item = item
    row.name:ClearAllPoints()
    row.note:SetText("")
    row.waypoint:Hide()
    if shown.kind == "step" then
        row.icon:Hide()
        row.name:SetFontObject(GameFontDisableSmall)
        row.name:SetPoint("LEFT", row, "LEFT", NAME_X + 12, 0)
        row.name:SetWidth(GIVER_X - NAME_X - 18)
        row.name:SetText(string.format(L["first: %s"], item.stepName))
        row.giver:SetText(place(item, item.zone))
    else
        row.icon:SetTexture(ICONS[item.status])
        row.icon:Show()
        row.name:SetFontObject(GameFontHighlightSmall)
        row.name:SetPoint("LEFT", row, "LEFT", NAME_X, 0)
        row.name:SetWidth(GIVER_X - NAME_X - 6)
        row.name:SetText(item.name)
        row.giver:SetText(item.stepName and "" or place(item, item.zone))
    end
    local hasStep = shown.kind == "quest" and item.stepName ~= nil
    if item.complete then
        row.note:SetText(string.format("|cff4dff4d%s|r", L["Complete"]))
    elseif item.status == "log" then
        row.note:SetText(L["In quest log"])
    elseif not hasStep then
        if item.map then
            row.waypoint:Show()
        elseif item.inside then
            row.note:SetText(L["In dungeon"])
        end
    end
end

local function flatten(lines)
    local list = {}
    for _, item in ipairs(lines) do
        list[#list + 1] = { kind = "quest", item = item }
        if item.stepName then
            list[#list + 1] = { kind = "step", item = item }
        end
    end
    return list
end

local function buildBlock(cell)
    local block = CreateFrame("Frame", nil, cell)
    block:SetSize(BLOCK_WIDTH, HEADER)
    block.rows = {}
    block.offset = 0
    block.title = Widgets.text(block, "GameFontNormalSmall")
    block.title:SetPoint("TOPLEFT", block, "TOPLEFT", 0, -4)
    local line = block:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetColorTexture(1, 1, 1, 0.15)
    line:SetPoint("TOPLEFT", block, "TOPLEFT", 0, -HEADER + 1)
    line:SetPoint("TOPRIGHT", block, "TOPRIGHT", 0, -HEADER + 1)
    block.more = Widgets.text(block, "GameFontDisableSmall")
    block:EnableMouseWheel(true)
    block:SetScript("OnMouseWheel", function(self, delta)
        self.offset = math.max(0, math.min(self.offset - delta * 2, self.count - MAX_LINES))
        ns.Window.refresh()
    end)
    cell.questBlock = block
    return block
end

function W.hideQuestBlock(cell)
    if cell.questBlock then
        cell.questBlock:Hide()
    end
end

-- Under a detailed row placed at y: its quests when folded open. Returns
-- the y below it.
function W.layoutQuestBlock(cell, y)
    local dungeon = cell.dungeon
    if not (dungeon and cell.fold:IsShown() and W.questsOpen(dungeon.id)) then
        W.hideQuestBlock(cell)
        return y
    end
    local block = cell.questBlock or buildBlock(cell)
    local lines = ns.QuestPrep.lines(dungeon.id)
    local toGet, inLog = 0, 0
    for _, item in ipairs(lines) do
        if item.status == "get" then
            toGet = toGet + 1
        else
            inLog = inLog + 1
        end
    end
    local title = string.format("%s  ·  %s", L["Dungeon quests"], string.format(L["%d to get"], toGet))
    if inLog > 0 then
        title = string.format("%s  ·  %s", title, string.format(L["%d in your quest log"], inLog))
    end
    block.title:SetText(title)
    local list = flatten(lines)
    block.count = #list
    block.offset = math.max(0, math.min(block.offset, #list - MAX_LINES))
    local visible = math.min(MAX_LINES, #list)
    for i = 1, math.max(visible, #block.rows) do
        local row = block.rows[i] or (i <= visible and buildRow(block, i))
        if row then
            local shown = i <= visible and list[block.offset + i]
            if shown then
                paintRow(row, shown)
                row:Show()
            else
                row:Hide()
            end
        end
    end
    local height = HEADER + visible * LINE
    local scrolls = #list > MAX_LINES
    block.more:SetShown(scrolls)
    if scrolls then
        block.more:ClearAllPoints()
        block.more:SetPoint("TOPLEFT", block, "TOPLEFT", NAME_X, -height - 3)
        block.more:SetText(string.format(L["%d-%d of %d, scroll for more"], block.offset + 1,
            block.offset + visible, #list))
        height = height + FOOTER
    end
    block:SetHeight(height)
    block:ClearAllPoints()
    block:SetPoint("TOPLEFT", cell, "TOPLEFT", BLOCK_X, -DETAIL_HEIGHT + 2)
    block:Show()
    return y - height - GAP
end
