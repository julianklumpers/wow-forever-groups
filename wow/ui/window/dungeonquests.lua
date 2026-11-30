local _, ns = ...

local L = ns.L

local W = ns.WindowParts
local DungeonQuests = ns.DungeonQuests

-- A dungeon row folds open to the dungeon's quests: those to get, each with
-- its quest giver, zone and a Waypoint button (a chain's open step on a line
-- under it), then those in the quest log. The block grows with its quests;
-- the window's scroll bar scrolls the list. What is open stays open
-- (charDb.openQuests).
W.FOLD_WIDTH = 15
-- The quests start this far into the row (under the name), and end a
-- little before its right edge.
-- The design's padding of a folded-open dungeon or quest: 2 16 12 46.
local BLOCK_LEFT = 46
local BLOCK_X = BLOCK_LEFT - W.CELL_X
local BLOCK_WIDTH = W.ROW_W - BLOCK_LEFT - 16
local HEADER = 2
local LINE = 35
local BOTTOM = 12
local NAME_X = 20
local GIVER_X = BLOCK_WIDTH - 280
local BUTTON_WIDTH = 84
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
    fold.arrow:SetTexture(open and ns.DS.assets.chevronDown or ns.DS.assets.chevronRight)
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
    if quest.level and not item.leadsTo then
        GameTooltip:AddLine(string.format(L["Level %d, from level %d"], quest.level, quest.requires or 1), 1, 1, 1)
    end
    local place = (item.status == "get" or item.leadsTo) and DungeonQuests.place(item.entry) or quest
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
    local button = ns.DS:CreateButton(parent, "Waypoint", "secondary", nil, ns.DS.size.smallButton)
    button:SetScript("OnClick", function(self)
        ns.QuestPrep.setWaypoint(self:GetParent().item)
    end)
    return button
end

local function buildRow(block, i)
    local row = CreateFrame("Button", nil, block)
    row:SetSize(BLOCK_WIDTH, LINE)
    row:SetPoint("TOPLEFT", block, "TOPLEFT", 0, -HEADER - (i - 1) * LINE)
    local DS = ns.DS
    row.icon = DS:QuestMark(row)
    row.icon:SetPoint("LEFT", row, "LEFT", 0, 0)
    row.name = DS:Text(row, "rowText", "")
    row.giver = DS:Text(row, "small", "")
    row.giver:SetPoint("LEFT", row, "LEFT", GIVER_X, 0)
    row.giver:SetWidth(280 - BUTTON_WIDTH - 11)
    row.waypoint = waypointButton(row)
    row.waypoint:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.note = DS:Text(row, "small", "")
    row.note:SetJustifyH("RIGHT")
    row.note:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    DS:SetTextColor(row.note, "textDim")
    local line = row:CreateTexture(nil, "BORDER")
    line:SetHeight(1)
    line:SetColorTexture(DS:Color("lineInner"))
    line:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    line:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, 0)
    DS:Hover(row, "row")
    row:SetScript("OnEnter", showTooltip)
    row:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    block.rows[i] = row
    return row
end

-- "Get from Nalpak · The Barrens", or "Starts from Glowing Shard · …" for a
-- quest an item or object starts.
local function place(item, zone)
    if not item.giver then
        return zone or ""
    end
    local who = string.format(L[item.fromItem and "Starts from %s" or "Get from %s"], item.giver)
    return zone and string.format("%s · %s", who, zone) or who
end

-- Each quest takes two lines: its name ("Leaders of the Fang - Do first:
-- Hamuul Runetotem (quest)" when a step comes first), then where to get it
-- or that step ("Get from Tonga Runetotem · The Barrens") with Waypoint, or
-- "In quest log", "Complete", "In dungeon".
local function paintRow(row, shown)
    local item = shown.item
    row.item = item
    row.name:ClearAllPoints()
    row.note:SetText("")
    row.waypoint:Hide()
    row.giver:SetText("")
    local DS = ns.DS
    if shown.kind == "place" then
        row.icon:Hide()
        row.name:SetFontObject(DS:GetFont("small"))
        row.name:SetPoint("LEFT", row, "LEFT", NAME_X + 11, 0)
        row.name:SetWidth(BLOCK_WIDTH - NAME_X - 11 - BUTTON_WIDTH - 11)
        row.name:SetText(place(item, item.zone))
        if item.complete then
            row.note:SetText(ns.DS:Colored("success", L["Complete"]))
        elseif item.status == "log" then
            row.note:SetText(L["In quest log"])
        elseif item.map then
            row.waypoint:Show()
        elseif item.inside then
            row.note:SetText(L["In dungeon"])
        end
        return
    end
    DS:SetQuestMark(row.icon, item.status == "get" and "get" or item.complete and "complete" or "log")
    row.icon:Show()
    row.name:SetFontObject(DS:GetFont("rowText"))
    row.name:SetPoint("LEFT", row, "LEFT", NAME_X, 0)
    row.name:SetWidth(BLOCK_WIDTH - NAME_X - 8)
    if item.stepName then
        row.name:SetText(item.name .. "  " .. DS:Colored("textMuted", "- "
            .. string.format(L["Do first: %s (quest)"], item.stepName)))
    elseif item.leadsTo then
        row.name:SetText(item.name .. "  " .. DS:Colored("textMuted", "- "
            .. string.format(L["Leads to: %s (quest)"], item.leadsTo)))
    else
        row.name:SetText(item.name)
    end
end

local function flatten(lines)
    local list = {}
    for _, item in ipairs(lines) do
        list[#list + 1] = { kind = "quest", item = item }
        list[#list + 1] = { kind = "place", item = item }
    end
    return list
end

local function buildBlock(cell)
    local block = CreateFrame("Frame", nil, cell)
    block:SetSize(BLOCK_WIDTH, HEADER)
    block.rows = {}
    block.title = ns.DS:Text(block, "label", "")
    block.title:SetPoint("TOPLEFT", block, "TOPLEFT", 0, -10)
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
    block.title:SetText("")
    local list = flatten(lines)
    local visible = #list
    for i = 1, math.max(visible, #block.rows) do
        local row = block.rows[i] or (i <= visible and buildRow(block, i))
        if row then
            local shown = list[i]
            if shown then
                paintRow(row, shown)
                row:Show()
            else
                row:Hide()
            end
        end
    end
    local height = HEADER + visible * LINE + BOTTOM
    block:SetHeight(height)
    block:ClearAllPoints()
    block:SetPoint("TOPLEFT", cell, "TOPLEFT", BLOCK_X, -(W.ROW_H + W.CELL_SIZE) / 2)
    block:Show()
    return y - height
end
