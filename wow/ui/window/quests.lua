local _, ns = ...

local L = ns.L

local W = ns.WindowParts
local Widgets = ns.Widgets
local MAX_QUEST_ROWS = W.MAX_QUEST_ROWS
local ui = W.ui
local questRows = W.questRows
local otherRows = {}
W.MAX_OTHER_QUESTS = 8

-- The Quests tab: the group and elite quests in the quest log, as the
-- design lists them in the middle column, like the Dungeons tab's list: a
-- title with how many are ticked, All / None and a search box, column
-- titles, then a row per quest (tick, the arrow that folds its objectives
-- open, title with its tag, zone and progress, level, group size, groups,
-- who looks).
-- The columns by proportion as in the dungeon list, the level narrower (a
-- quest has one level, a dungeon a range), so the title has more room.
local COLUMN_SHARES = { looking = 0.22, groups = 0.13, quests = 0.14, level = 0.07 }
local COLUMN_X = {}
do
    local right = W.ROW_W - 8
    for _, name in ipairs({ "looking", "groups", "quests", "level" }) do
        COLUMN_X[name] = right - math.floor(W.ROW_W * COLUMN_SHARES[name])
        right = COLUMN_X[name]
    end
end
local inCell = W.inCell
-- The quest mark at the name's place, the title right after it.
local MARK_X = W.NAME_X
local TITLE_X = W.NAME_X + ns.DS.size.questMark + 7
-- The folded-open part under a quest: its objectives, then its zone with
-- Waypoint and Share quest.
-- The design's padding of a folded-open dungeon or quest: 2 16 12 46.
local BLOCK_LEFT = 46
local BLOCK_X = BLOCK_LEFT - W.CELL_X
local BLOCK_WIDTH = W.ROW_W - BLOCK_LEFT - 16
-- A quest's row: the design's taller row of the quests list.
local QUEST_ROW = ns.DS.size.rowTall
local OBJECTIVE_LINE = 28
local FOOT_LINE = 36
local BLOCK_PAD = 7
local EMPTY_HEIGHT = 64

-- Opens the quest in WoW's quest log: on the map's quest details as WoW's
-- own tracker does, else the quest log selected on it.
local function openInQuestLog(questID)
    if type(QuestMapFrame_OpenToQuestDetails) == "function" and pcall(QuestMapFrame_OpenToQuestDetails, questID) then
        ns.Log.debug("quest %d opened on the map's quest details", questID)
        return
    end
    if C_QuestLog and C_QuestLog.SetSelectedQuest then
        pcall(C_QuestLog.SetSelectedQuest, questID)
    end
    if type(ToggleQuestLog) == "function" then
        pcall(ToggleQuestLog)
    end
    ns.Log.debug("quest %d: no map quest details, opened the quest log", questID)
end

-- The quest's objectives as WoW words them ("Hogger slain: 0/1"), finished
-- ones in green, into the tooltip.
local function addObjectives(questID)
    for _, objective in ipairs(questID and ns.QuestGroup.objectives(questID) or {}) do
        if type(objective.text) == "string" and objective.text ~= "" then
            if objective.finished then
                GameTooltip:AddLine("- " .. objective.text, 0.4, 0.9, 0.4, true)
            else
                GameTooltip:AddLine("- " .. objective.text, 1, 1, 1, true)
            end
        end
    end
end

function W.questUnticked()
    ns.charDb.questUnticked = ns.charDb.questUnticked or {}
    return ns.charDb.questUnticked
end

-- A quest not in the quest log is ticked only when the player ticks it.
function W.questOtherTicked()
    ns.charDb.questOtherTicked = ns.charDb.questOtherTicked or {}
    return ns.charDb.questOtherTicked
end

-- Kept by quest id: the key's group size follows what others queue with
-- (W.otherQuests), so it can change while the tick stays. A tick saved
-- under the old key still counts.
function W.isOtherTicked(quest)
    local ticked = W.questOtherTicked()
    return ticked[tostring(quest.questID)] == true or ticked[quest.key] == true
end

function W.setOtherTicked(quest, on)
    local ticked = W.questOtherTicked()
    ticked[quest.key] = nil
    ticked[tostring(quest.questID)] = on and true or nil
end

-- The group and elite quests not in the quest log, for "Not in your quest
-- log": near the player's level (core/groupquests.lua), those others wait
-- for first, then the nearest in level. Each under the key others queue it
-- with, else its own group size.
function W.otherQuests()
    local player = ns.QuestPrep.player()
    local sizes = {}
    local quests = ns.questEngine
    for _, entry in ipairs(quests and quests.queue:list() or {}) do
        for _, key in ipairs(entry.dungeons) do
            local id, size = ns.QuestMatch.parse(key)
            if id and not sizes[id] then
                sizes[id] = size
            end
        end
    end
    local list = {}
    for _, known in ipairs(ns.GroupQuests.nearby(player)) do
        local quest = ns.Quests.fromData(known, sizes[tostring(known.id)])
        quest.waiting = ns.QuestQueue.waitingFor(quest.key)
        list[#list + 1] = quest
    end
    table.sort(list, function(a, b)
        if a.waiting ~= b.waiting then
            return a.waiting > b.waiting
        end
        local nearA, nearB = math.abs(a.level - player.level), math.abs(b.level - player.level)
        if nearA ~= nearB then
            return nearA < nearB
        end
        return a.questID < b.questID
    end)
    for i = #list, W.MAX_OTHER_QUESTS + 1, -1 do
        list[i] = nil
    end
    return list
end

-- The quest keys ticked in the Quests tab; every group quest in the log is
-- ticked until the player unticks it, one not in the log once ticked.
-- Only the quests the tab has rows for, so nothing is queued that the
-- player cannot see or untick.
function W.tickedQuestKeys()
    local keys = {}
    for i, quest in ipairs(ns.Quests.groupQuests()) do
        if i <= MAX_QUEST_ROWS and not W.questUnticked()[quest.key] then
            keys[#keys + 1] = quest.key
        end
    end
    if next(W.questOtherTicked()) then
        for _, quest in ipairs(W.otherQuests()) do
            if W.isOtherTicked(quest) then
                keys[#keys + 1] = quest.key
            end
        end
    end
    return keys
end

local function openSet()
    if type(ns.charDb.openGroupQuests) ~= "table" then
        ns.charDb.openGroupQuests = {}
    end
    return ns.charDb.openGroupQuests
end

local function matchesSearch(quest)
    local text = W.questSearch
    if not text or text == "" then
        return true
    end
    local needle = string.lower(text)
    return string.find(string.lower(quest.title or ""), needle, 1, true) ~= nil
        or string.find(string.lower(quest.zone or ""), needle, 1, true) ~= nil
end

-- The quests the list shows: those it has rows for, the search leaving out
-- what does not match.
local function shownQuests()
    local list = {}
    for i, quest in ipairs(ns.Quests.groupQuests()) do
        if i <= MAX_QUEST_ROWS and matchesSearch(quest) then
            list[#list + 1] = quest
        end
    end
    return list
end

local function shownOthers()
    local list = {}
    for _, quest in ipairs(W.otherQuests()) do
        if matchesSearch(quest) then
            list[#list + 1] = quest
        end
    end
    return list
end

-- "Not in your quest log" folded open: as the player left it, else open
-- when the quest log has no group quests.
local function othersOpen()
    local open = ns.charDb.questOthersOpen
    if open == nil then
        return #ns.Quests.groupQuests() == 0
    end
    return open
end

-- An objective as the row shows it: WoW's words without their count, and
-- the count ("0/1") apart.
local function splitObjective(objective)
    local text = type(objective.text) == "string" and objective.text or ""
    local need, have = tonumber(objective.numRequired), tonumber(objective.numFulfilled)
    local name = string.match(text, "^(.-):%s*%d+%s*/%s*%d+$") or string.match(text, "^%d+%s*/%s*%d+%s+(.+)$")
        or text
    local count = need and need > 0 and string.format("%d/%d", math.min(have or 0, need), need) or nil
    return name, count
end

-- How far the player is: "Not started", "4 of 7 done", or ready to turn in.
local function progressOf(quest)
    local DS = ns.DS
    if quest.questID and C_QuestLog and C_QuestLog.IsComplete then
        local ok, complete = pcall(C_QuestLog.IsComplete, quest.questID)
        if ok and complete then
            return DS:Colored("successText", L["Complete"])
        end
    end
    local done, total = 0, 0
    for _, objective in ipairs(quest.questID and ns.QuestGroup.objectives(quest.questID) or {}) do
        local need = tonumber(objective.numRequired)
        if need and need > 0 then
            total = total + need
            done = done + math.min(tonumber(objective.numFulfilled) or 0, need)
        else
            total = total + 1
            done = done + (objective.finished and 1 or 0)
        end
    end
    if done == 0 then
        return L["Not started"]
    end
    return DS:Colored("goldSoft", string.format(L["%d of %d done"], done, total))
end

function W.hideQuestBlocks()
    for _, cell in ipairs(questRows) do
        if cell.block then
            cell.block:Hide()
        end
    end
end

-- keepCompose: the tab lays itself out again; hiding the places would close
-- an open class menu after every tick.
function W.hideQuestWidgets(keepCompose)
    if not keepCompose then
        W.hideQuestCompose()
    end
    for _, widget in ipairs({ ui.questHeader, ui.questTools, ui.questBand, ui.questEmptyBox, ui.questEmpty,
        ui.questOthers }) do
        if widget then
            widget:Hide()
        end
    end
    for _, rows in ipairs({ questRows, otherRows }) do
        for _, cell in ipairs(rows) do
            cell:Hide()
            if cell.block then
                cell.block:Hide()
            end
        end
    end
end

-- Sets the title, its width kept to what is left before the level column,
-- and the tag pill right after it.
local function paintTitle(cell, quest)
    local room = COLUMN_X.level - TITLE_X - 12
    local tag = quest.label and ns.Locale.upper(L[quest.label]) or ""
    cell.tag:SetShown(tag ~= "")
    if tag ~= "" then
        cell.tag:SetText(tag)
        room = room - (cell.tag:GetWidth() or 0) - 8
    end
    cell.label:SetText(quest.title or ns.Quests.nameOf(quest.key))
    cell.label:SetWidth(math.min(room, math.ceil(cell.label:GetStringWidth() or room) + 2))
end

local function paintCell(cell, quest, locked)
    local DS = ns.DS
    local key = quest.key
    local _, size = ns.QuestMatch.parse(key)
    cell.key = key
    cell.quest = quest
    cell.questID = quest.questID
    cell.zoneName = quest.zone
    cell.waitingCount = ns.QuestQueue.waitingFor(key)
    local checked
    if quest.notInLog then
        checked = W.isOtherTicked(quest)
    else
        checked = not W.questUnticked()[key]
    end
    cell:SetEnabled(not locked)
    cell.checkBox:SetDesaturated(locked == true)
    cell.mark:SetDesaturated(locked == true)
    cell.checkBox:SetAlpha(locked and 0.5 or 1)
    cell.mark:SetAlpha(locked and 0.6 or 1)
    paintTitle(cell, quest)
    DS:SetTextColor(cell.label, checked and "gold" or "text")
    local progress = not quest.notInLog and quest.questID and ns.QuestGroup.progressOf(quest.questID)
    DS:SetQuestMark(cell.questMark, not progress and "get" or progress.complete and "complete" or "log")
    local where = quest.zone and (quest.zone .. "   ") or ""
    cell.detail:SetText(where .. (quest.notInLog and DS:Colored("textDim", L["Not in your log"]) or progressOf(quest)))
    local level = quest.level
    cell.level:SetShown(level ~= nil)
    cell.noLevel:SetShown(level == nil)
    if level then
        cell.level:SetStyle(DS:QuestLevelColorName(ns.Party.playerLevel() or 1, level))
        cell.level:SetText(tostring(level))
    end
    cell.players:SetText(string.format(L["%d players"], size or 0))
    local wanted = { [key] = true }
    W.paintRowCounts(cell.counts, ns.QueueWindow.questCountsKnown(quest.zone)
        and ns.QueueWindow.lookingCounts(wanted, "quest"))
    local groups = #ns.QueueWindow.groupsNeedingMe(wanted, "quest")
    if groups > 0 then
        cell.groups:SetText(ns.Locale.count(groups, "%d group", "%d groups"))
        DS:SetTextColor(cell.groups, "gold")
    else
        cell.groups:SetText("—")
        DS:SetTextColor(cell.groups, "textDim")
    end
    W.paintFold(cell.fold, openSet()[key] == true)
    cell:SetChecked(checked)
end

local function buildObjective(block, i)
    local DS = ns.DS
    local line = CreateFrame("Frame", nil, block)
    line:SetSize(BLOCK_WIDTH, OBJECTIVE_LINE)
    line:SetPoint("TOPLEFT", block, "TOPLEFT", 0, -BLOCK_PAD - (i - 1) * OBJECTIVE_LINE)
    line.diamond = DS:Diamond(line, 7)
    line.diamond:SetPoint("LEFT", line, "LEFT", 4, 0)
    line.name = DS:Text(line, "rowText", "")
    line.name:SetPoint("LEFT", line, "LEFT", 20, 0)
    line.name:SetWidth(BLOCK_WIDTH - 20 - 59)
    line.count = DS:Text(line, "smallBold", "")
    line.count:SetJustifyH("RIGHT")
    line.count:SetPoint("RIGHT", line, "RIGHT", -8, 0)
    block.lines[i] = line
    return line
end

local function linkButton(parent, text, onClick)
    local DS = ns.DS
    local button = DS:CreateButton(parent, text, "ghost", nil, DS.size.smallButton)
    button.label:SetFontObject(DS:GetFont("smallBold"))
    DS:SetTextColor(button.label, "gold")
    button:SetScript("OnClick", onClick)
    return button
end

-- WoW's own arrow to the quest: the quest super-tracked, as clicking it in
-- WoW's tracker does.
local function canPointAt()
    return C_SuperTrack ~= nil and type(C_SuperTrack.SetSuperTrackedQuestID) == "function"
end

local function pointAt(questID)
    local ok, err = pcall(C_SuperTrack.SetSuperTrackedQuestID, questID)
    ns.Log.debug("quest %d waypoint: %s", questID, ok and "super-tracked" or tostring(err))
end

local function buildBlock(cell)
    local DS = ns.DS
    local block = CreateFrame("Frame", nil, cell)
    block:SetSize(BLOCK_WIDTH, BLOCK_PAD)
    block.lines = {}
    block.foot = CreateFrame("Frame", nil, block)
    block.foot:SetSize(BLOCK_WIDTH, FOOT_LINE)
    block.zone = DS:Text(block.foot, "small", "")
    DS:SetTextColor(block.zone, "textMuted")
    block.zone:SetPoint("LEFT", block.foot, "LEFT", 4, 0)
    block.share = linkButton(block.foot, "Share quest", function()
        if cell.questID then
            ns.QuestShare.share(cell.questID)
        end
    end)
    block.share:SetPoint("RIGHT", block.foot, "RIGHT", 0, 0)
    Widgets.tooltip(block.share, "Share quest", "Offers this quest to your party. Only in a party.")
    block.waypoint = linkButton(block.foot, "Waypoint", function()
        if cell.quest and cell.quest.notInLog then
            ns.QuestPrep.setWaypoint(cell.quest)
        elseif cell.questID then
            pointAt(cell.questID)
        end
    end)
    block.waypoint:SetPoint("RIGHT", block.share, "LEFT", -4, 0)
    Widgets.tooltip(block.waypoint, "Waypoint", "Shows WoW's arrow to this quest.")
    local line = block.foot:CreateTexture(nil, "BORDER")
    line:SetHeight(1)
    line:SetColorTexture(DS:Color("lineInner"))
    line:SetPoint("TOPLEFT", block.foot, "TOPLEFT", 0, 0)
    line:SetPoint("TOPRIGHT", block.foot, "TOPRIGHT", 0, 0)
    cell.block = block
    return block
end

-- Under a row placed at y: its objectives when folded open. Returns the y
-- below it.
local function layoutBlock(cell, y)
    local quest = cell.quest
    if not (quest and openSet()[quest.key]) then
        if cell.block then
            cell.block:Hide()
        end
        return y
    end
    local block = cell.block or buildBlock(cell)
    local objectives = not quest.notInLog and quest.questID and ns.QuestGroup.objectives(quest.questID) or {}
    local shown = 0
    for _, objective in ipairs(objectives) do
        local name, count = splitObjective(objective)
        if name ~= "" then
            shown = shown + 1
            local line = block.lines[shown] or buildObjective(block, shown)
            line.name:SetText(name)
            line.count:SetText(count or "")
            ns.DS:SetTextColor(line.name, objective.finished and "successText" or "text")
            ns.DS:SetTextColor(line.count, objective.finished and "successText" or "textMuted")
            line:Show()
        end
    end
    for i = shown + 1, #block.lines do
        block.lines[i]:Hide()
    end
    block.foot:ClearAllPoints()
    block.foot:SetPoint("TOPLEFT", block, "TOPLEFT", 0, -BLOCK_PAD - shown * OBJECTIVE_LINE)
    if quest.notInLog then
        -- Where to pick it up: "Get from Orgnil Soulscar · Durotar".
        local from = quest.giver and string.format(L["Get from %s"], quest.giver)
        block.zone:SetText(from and quest.zone and (from .. " · " .. quest.zone) or from or quest.zone or "")
        block.waypoint:SetShown(quest.map ~= nil)
        block.share:Hide()
    else
        block.zone:SetText(quest.zone or "")
        block.waypoint:SetShown(canPointAt() and quest.questID ~= nil)
        block.share:Show()
        Widgets.setEnabled(block.share, quest.questID ~= nil and ns.QuestShare.canShare(quest.questID))
    end
    local height = BLOCK_PAD + shown * OBJECTIVE_LINE + FOOT_LINE + BLOCK_PAD
    block:SetHeight(height)
    block:ClearAllPoints()
    block:SetPoint("TOPLEFT", cell, "TOPLEFT", BLOCK_X, -(QUEST_ROW + W.CELL_SIZE) / 2)
    block:Show()
    return y - height
end

-- Paints and places the rows for these quests from y down, each with its
-- folded-open part; hides the rest. Returns the y below them.
local function placeRows(rows, quests, y, locked)
    for i, cell in ipairs(rows) do
        local quest = quests[i]
        if quest then
            paintCell(cell, quest, locked)
            W.placeInList(cell, W.ROW_X + W.CELL_X, y - (QUEST_ROW - W.CELL_SIZE) / 2)
            cell:Show()
            local below = layoutBlock(cell, y - QUEST_ROW)
            local open = below ~= y - QUEST_ROW
            cell.panel:SetShown(open)
            cell.panel:SetHeight(y - below)
            y = below - W.ROW_GAP
        else
            cell.quest = nil
            cell:Hide()
            if cell.block then
                cell.block:Hide()
            end
        end
    end
    return y
end

-- The list's title, tools and column titles at y; the rows scroll under
-- them (W.listScroll, shared with the Dungeons tab). locked: while
-- searching, nothing can be ticked (the folds still open). Returns the y
-- under the column titles.
local function layoutList(y, locked)
    local quests = shownQuests()
    local total = #ns.Quests.groupQuests()
    ui.questHeader.subtitle:SetText(string.format(L["%d selected"], #W.tickedQuestKeys()))
    Widgets.setEnabled(ui.questTools.all, not locked and total > 0)
    Widgets.setEnabled(ui.questTools.none, not locked and total > 0)
    for _, widget in ipairs({ ui.questHeader, ui.questTools, ui.questBand }) do
        widget:Show()
    end
    W.place(ui.questHeader, W.PAD, y - 2)
    ui.questTools:ClearAllPoints()
    ui.questTools:SetPoint("TOPRIGHT", W.content, "TOPRIGHT", W.RIGHT_OFFSET, y + 2)
    W.place(ui.questBand, 0, y - W.LIST_HEADER_HEIGHT)
    ui.questBand:SetWidth(W.WIDTH)
    local top = y - W.LIST_HEADER_HEIGHT - W.BAND_HEIGHT
    W.listScroll:ClearAllPoints()
    W.listScroll:SetPoint("TOPLEFT", W.middle, "TOPLEFT", 0, top)
    W.listScroll:SetPoint("BOTTOMRIGHT", W.middle, "BOTTOMRIGHT", -W.SCROLLBAR, 0)
    W.listScroll:Show()
    y = -8
    local others = shownOthers()
    if total == 0 then
        ui.questEmptyBox.text:SetText(L["Pick up a group or elite quest and it shows up here."]
            .. (#others > 0 and (" " .. L["Below are group quests near your level you could pick up."]) or ""))
        W.placeInList(ui.questEmptyBox, W.ROW_X, y)
        ui.questEmptyBox:Show()
        y = y - EMPTY_HEIGHT - W.ROW_GAP
    end
    y = placeRows(questRows, quests, y, locked)
    ui.questOthers:SetShown(#others > 0)
    if #others > 0 then
        local open = othersOpen()
        ui.questOthers:SetCount(#others)
        ui.questOthers:SetExpanded(open)
        W.placeInList(ui.questOthers, W.ROW_X, y - 2)
        y = y - 44
        -- Folded in, the ticked ones stay, as the other dungeons do.
        local shown = others
        if not open then
            shown = {}
            for _, quest in ipairs(others) do
                if W.isOtherTicked(quest) then
                    shown[#shown + 1] = quest
                end
            end
        end
        y = placeRows(otherRows, shown, y, locked)
    else
        placeRows(otherRows, {}, y, locked)
    end
    W.listScroll:SetContentHeight(-y + W.SPACE.xl)
    return top
end

-- The Quests tab from y down; returns the new y. While searching the roles
-- and the list stay, locked (Stop to change them).
function W.layoutQuests(y, state)
    W.hideQuestWidgets(true)
    W.hideCompose()
    if state ~= "solo" and state ~= "leader" and not ns.QuestGroup.isQuesting() then
        W.hideQuestCompose()
        W.hideChoices()
        W.hideHeaderLooking()
        W.listScroll:Hide()
        y = W.layoutStatus(y - 10, "quests", state)
        ui.questEmpty:SetText(L["Your party leader looks for questing groups."])
        W.place(ui.questEmpty, W.PAD, y)
        ui.questEmpty:Show()
        return y - 30
    end
    W.hideHeaderLooking()
    if ns.QuestGroup.isQuesting() then
        -- The choices stay in sight, locked, as in a dungeon group.
        W.hideQuestCompose()
        W.hideLevels()
        W.listScroll:Hide()
        W.hideStatus()
        W.refreshRoles(true)
        W.layoutChoices(y, false, true)
        return W.layoutQuestPanel(y, ns.QuestGroup.current())
    end
    if ns.QuestGroup.current() ~= nil then
        W.hideQuestCompose()
        W.hideChoices()
        W.hideLevels()
        W.listScroll:Hide()
        return W.layoutStatus(y - 10, "quests", state)
    end
    local queued = ns.QuestQueue.isQueued()
    W.refreshRoles(W.locked("quests"))
    y = W.layoutChoices(y, false)
    y = W.layoutStatus(y, "quests", state)
    -- Leading, the level limit sits on the party's title line.
    if ns.QuestCompose.isBuilder() then
        W.hideLevels()
    elseif queued then
        W.hideLevels()
    else
        y = W.layoutLevels(y, "quests")
    end
    y = W.layoutQuestCompose(y, W.locked("quests"))
    return layoutList(y - 11, W.locked("quests"))
end

function W.refreshQuestsTab(y, state)
    y = W.layoutQuests(y, state)
    local entry = ns.QuestQueue.entry()
    local queued = entry ~= nil
    local setup = not queued and (state == "solo" or state == "leader")
    local ticked = #W.tickedQuestKeys()
    local ready = queued or (W.selectedRoles() ~= nil and ticked > 0)
    local leading = W.wantsLead("quests") and state == "solo" or state == "leader"
    if ns.QuestGroup.isQuesting() and not queued then
        local _, found, total = W.questGroupPlaces(ns.QuestGroup.current())
        ui.join:Hide()
        ui.ready:Hide()
        ui.joinSummary:SetText(table.concat({ L[found >= total and "Group complete" or "In a group"],
            string.format("%d/%d", math.min(found, total), total) }, "  ·  "))
        ui.joinSummary:SetShown(true)
        return y
    end
    ui.join:SetQuiet(queued)
    ui.join:SetText(L[queued and "Stop searching" or not ns.questEngine and "Connecting..."
        or (W.leads("quests") and "Create group" or "Find group")])
    ui.join:SetShown(queued or setup)
    local summary
    if queued then
        summary = W.searchSummary(entry.members[1].roles,
            { ns.Locale.count(#entry.dungeons, "%d quest", "%d quests"), L[leading and "Leading" or "Joining"] },
            entry.joinedAt)
    elseif setup and W.selectedRoles() then
        summary = table.concat({ Widgets.describeRoles(W.selectedRoles()),
            ticked > 0 and ns.Locale.count(ticked, "%d quest", "%d quests") or L["no quest selected"],
            L[leading and "Leading" or "Joining"] }, "  ·  ")
    end
    ui.joinSummary:SetText(W.goldRoles(summary or ""))
    ui.joinSummary:SetShown(summary ~= nil)
    Widgets.setEnabled(ui.join, ns.questEngine ~= nil and ready)
    local DS = ns.DS
    local needing = 0
    if setup and ready then
        local wanted = {}
        for _, key in ipairs(W.tickedQuestKeys()) do
            wanted[key] = true
        end
        needing = #ns.QueueWindow.groupsNeedingMe(wanted, "quest")
    end
    if needing > 0 then
        ui.ready:SetText(ns.Locale.count(needing, "%d group in your selection needs you",
            "%d groups in your selection need you"))
        DS:SetTextColor(ui.ready, "goldSoft")
    else
        ui.ready:SetText(L["Choose a role and at least one quest."])
        DS:SetTextColor(ui.ready, "textMuted")
    end
    ui.ready:SetShown(setup and (needing > 0 or not ready) and (ui.hint:GetText() or "") == "")
    return y
end

-- "Find group": queue for Forever Groups players and, with the same click,
-- search WoW's Group Finder; filling from it starts by itself when needed.
-- While searching the button stops everything.
function W.onQuestJoinClicked()
    if ns.QuestQueue.isQueued() then
        ns.QuestQueue.leave()
        W.setHint("")
        ns.Window.refresh()
        return
    end
    local roles = W.selectedRoles()
    if not roles then
        W.setHint("Choose a role first.")
        return
    end
    local members, membersErr = ns.QuestQueue.members(roles)
    if not members then
        W.setHint(string.format(L["Could not join: %s"], L[membersErr]))
        return
    end
    ns.PartyLevels.noteStart("quests")
    local ok, err = ns.QuestQueue.join(W.tickedQuestKeys(), members)
    W.setHint(ok and "" or string.format(L["Could not join: %s"], L[tostring(err)]))
    if ok then
        ns.QuestFinder.searchNow()
    end
    ns.Window.refresh()
end

-- Ticks or unticks every quest the list shows.
local function tickShown(on)
    for _, quest in ipairs(shownQuests()) do
        W.questUnticked()[quest.key] = not on or nil
    end
    W.setHint("")
    ns.Window.refresh()
end

local function showTooltip(cell)
    if not (GameTooltip and cell.key) then
        return
    end
    GameTooltip:SetOwner(cell, "ANCHOR_RIGHT")
    GameTooltip:SetText(cell.label:GetText() or "")
    if cell.zoneName then
        GameTooltip:AddLine(cell.zoneName, 1, 1, 1)
    end
    addObjectives(cell.questID)
    if (cell.waitingCount or 0) > 0 then
        GameTooltip:AddLine(string.format(L["%d waiting with Forever Groups"], cell.waitingCount), 1, 0.82, 0)
    end
    if cell.questID then
        GameTooltip:AddLine(L["Right-click: open in your quest log"], 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end

local function buildCell()
    local DS = ns.DS
    local cell = W.buildTickCell(QUEST_ROW)
    cell.questMark = DS:QuestMark(cell)
    cell.questMark:SetPoint("LEFT", cell, "LEFT", inCell(MARK_X), 8)
    cell.label = DS:Text(cell, "rowName", "")
    cell.label:SetPoint("LEFT", cell, "LEFT", inCell(TITLE_X), 8)
    cell.tag = DS:CreateTag(cell, "", "gold")
    cell.tag:SetPoint("LEFT", cell.label, "RIGHT", 8, 0)
    cell.detail = DS:Text(cell, "small", "")
    DS:SetTextColor(cell.detail, "textMuted")
    cell.detail:SetPoint("LEFT", cell, "LEFT", inCell(TITLE_X), -9)
    cell.detail:SetWidth(COLUMN_X.level - TITLE_X - 11)
    cell.fold = CreateFrame("Button", nil, cell)
    cell.fold:SetSize(W.FOLD_WIDTH, W.FOLD_WIDTH)
    cell.fold:SetPoint("LEFT", cell, "LEFT", inCell(W.ARROW_X), 0)
    cell.fold.arrow = cell.fold:CreateTexture(nil, "ARTWORK")
    cell.fold.arrow:SetPoint("CENTER")
    cell.fold.arrow:SetSize(15, 15)
    cell.fold.arrow:SetTexture(DS.assets.chevronRight)
    cell.fold.arrow:SetVertexColor(DS:Color("goldMuted"))
    cell.fold:SetScript("OnClick", function()
        if cell.key then
            openSet()[cell.key] = not openSet()[cell.key] or nil
            ns.Window.refresh()
        end
    end)
    Widgets.tooltip(cell.fold, "Objectives", "Show or hide this quest's objectives.")
    cell.level = DS:CreatePill(cell, "", "levelOk")
    cell.level:SetPoint("LEFT", cell, "LEFT", inCell(COLUMN_X.level), 0)
    cell.noLevel = DS:Text(cell, "small", "—")
    DS:SetTextColor(cell.noLevel, "textDim")
    cell.noLevel:SetPoint("LEFT", cell, "LEFT", inCell(COLUMN_X.level), 0)
    cell.playersIcon = cell:CreateTexture(nil, "ARTWORK")
    cell.playersIcon:SetTexture(DS.assets.users)
    cell.playersIcon:SetSize(DS.size.countBadgeIcon, DS.size.countBadgeIcon)
    cell.playersIcon:SetPoint("LEFT", cell, "LEFT", inCell(COLUMN_X.quests), 0)
    cell.playersIcon:SetVertexColor(DS:Color("goldMuted"))
    cell.players = DS:Text(cell, "small", "")
    DS:SetTextColor(cell.players, "text")
    cell.players:SetPoint("LEFT", cell.playersIcon, "RIGHT", DS.space.s, 0)
    cell.groups = DS:Text(cell, "smallBold", "")
    cell.groups:SetPoint("LEFT", cell, "LEFT", inCell(COLUMN_X.groups), 0)
    cell.counts = W.buildRowCounts(cell)
    cell.counts:SetPoint("LEFT", cell, "LEFT", inCell(COLUMN_X.looking), 0)
    if cell.RegisterForClicks then
        cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    end
    cell:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            -- WoW ticks a check box on any click it takes; a right click
            -- only opens the quest.
            self:SetChecked(not self:GetChecked())
            if self.questID and not (self.quest and self.quest.notInLog) then
                openInQuestLog(self.questID)
            end
            return
        end
        if self.key and self.quest and self.quest.notInLog then
            W.setOtherTicked(self.quest, self:GetChecked())
        elseif self.key then
            W.questUnticked()[self.key] = not self:GetChecked() or nil
        end
        W.setHint("")
        ns.Window.refresh()
    end)
    cell:HookScript("OnEnter", showTooltip)
    cell:HookScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    return cell
end

-- No group quests in the log: a "!" in a ring, a title and a line on how
-- they show up.
local function buildEmptyBox()
    local DS = ns.DS
    local box = CreateFrame("Frame", nil, W.listContent)
    box:SetSize(W.ROW_W, EMPTY_HEIGHT)
    DS:Box(box, "card", "line")
    local ring = box:CreateTexture(nil, "ARTWORK")
    ring:SetSize(30, 30)
    ring:SetPoint("LEFT", box, "LEFT", 16, 0)
    ring:SetTexture(DS.assets.circleRing)
    ring:SetVertexColor(DS:Color("gold"))
    local mark = DS:Text(box, "bodyBold", "!")
    DS:SetTextColor(mark, "gold")
    mark:SetPoint("CENTER", ring, "CENTER", 0, 0)
    local title = DS:Text(box, "bodyBold", L["No group quests in your quest log"])
    title:SetPoint("TOPLEFT", box, "TOPLEFT", 59, -15)
    local text = DS:Text(box, "small", L["Pick up a group or elite quest and it shows up here."])
    text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    text:SetWidth(W.ROW_W - 75)
    text:SetWordWrap(true)
    box.title, box.text = title, text
    box:Hide()
    return box
end

function W.buildQuests()
    local DS = ns.DS
    ui.questHeader = DS:CreateSectionHeader(W.content, "Group quests", "")
    ui.questHeader:SetWidth(W.CONTENT)
    ui.questHeader:SetHeight(23)
    ui.questHeader.subtitle:SetFontObject(DS:GetFont("caption"))
    ui.questHeader.subtitle:ClearAllPoints()
    ui.questHeader.subtitle:SetPoint("LEFT", ui.questHeader.title, "RIGHT", DS.space.l, 0)
    ui.questHeader:Hide()
    ui.questTools = W.buildListTools(function(text)
        W.questSearch = text
    end, function()
        tickShown(true)
    end, function()
        tickShown(false)
    end)
    ui.questTools:Hide()
    ui.questBand = W.buildBand({ { "Quest", 42 }, { "Level", COLUMN_X.level }, { "Group", COLUMN_X.quests },
        { "Groups", COLUMN_X.groups }, { "Looking", COLUMN_X.looking } })
    ui.questBand:Hide()
    ui.questEmptyBox = buildEmptyBox()
    ui.questEmpty = Widgets.text(W.content, "GameFontDisableSmall")
    ui.questEmpty:SetWidth(W.CONTENT)
    for i = 1, MAX_QUEST_ROWS do
        questRows[i] = buildCell()
        questRows[i]:Hide()
    end
    ui.questOthers = DS:CreateCollapsibleHeader(W.listContent, "Not in your quest log", function(expanded)
        ns.charDb.questOthersOpen = expanded
        ns.Window.refresh()
    end)
    ui.questOthers:SetWidth(W.ROW_W)
    ui.questOthers:Hide()
    for i = 1, W.MAX_OTHER_QUESTS do
        otherRows[i] = buildCell()
        otherRows[i]:Hide()
    end
end
