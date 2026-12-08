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
-- title with how many are chosen, a search box, column titles, then a row
-- per quest (a round choice, one quest at a time, the arrow that folds its objectives
-- open, title with its tag, zone and progress, level, group size, groups,
-- who looks).
-- A quest's card as a dungeon's (dungeonlist.lua): the choice CARD_X in,
-- on the first line the quest mark and title with its tag, on the second
-- its level, zone and progress; then the group size, the groups that need
-- the player, who looks and the fold button, right to left from the card's
-- right edge as on a dungeon card.
local CARD_X = W.DUNGEON_CELL_X
local CARD_ROW = W.ROW_H
local CELL_Y = (CARD_ROW - W.CELL_SIZE) / 2
local MARK_X = W.NAME_LEFT
local TITLE_X = MARK_X + ns.DS.size.questMark + 7
local FOLD_X = W.ROW_W - ns.DS.space.l - W.FOLD_BOX
local COUNTS_W = 3 * 36 - 8
local COUNTS_X = FOLD_X - ns.DS.space.xl - COUNTS_W
local GROUPS_X = COUNTS_X - 120
local PLAYERS_X = GROUPS_X - 110
local function inCard(x)
    return x - CARD_X
end
-- The folded-open part under a quest: its objectives, then its zone with
-- Waypoint and Share quest.
-- The design's padding of a folded-open dungeon or quest: 2 16 12 46.
local BLOCK_LEFT = 46
local BLOCK_X = BLOCK_LEFT - CARD_X
local BLOCK_WIDTH = W.ROW_W - BLOCK_LEFT - 16
local RADIO = 17
local RADIO_DOT = 9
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

-- The one quest chosen in the Quests tab, kept by quest id: the key's
-- group size follows what others queue with (W.otherQuests), so it can
-- change while the choice stays.
function W.isQuestChosen(quest)
    return quest ~= nil and quest.questID ~= nil and tostring(quest.questID) == ns.charDb.questChosen
end

-- Chooses the quest, the one chosen before let go; on false lets it go.
function W.chooseQuest(quest, on)
    if on and quest and quest.questID then
        ns.charDb.questChosen = tostring(quest.questID)
    elseif W.isQuestChosen(quest) then
        ns.charDb.questChosen = nil
    end
end

-- The group size others queue each quest with, by quest id.
local function queuedSizes()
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
    return sizes
end

-- The group and elite quests not in the quest log, for "Not in your quest
-- log": near the player's level (core/groupquests.lua), those others wait
-- for first, then the nearest in level. Choosing one leaves the order as it
-- is; a chosen one the list would cut off takes the last place. Each under
-- the key others queue it with, else its own group size.
function W.otherQuests()
    local player = ns.QuestPrep.player()
    local sizes = queuedSizes()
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
    local chosen
    for i = W.MAX_OTHER_QUESTS + 1, #list do
        chosen = chosen or (W.isQuestChosen(list[i]) and list[i])
    end
    for i = #list, W.MAX_OTHER_QUESTS + 1, -1 do
        list[i] = nil
    end
    if chosen then
        list[#list] = chosen
    end
    return list
end

-- Of these quest ids, the quests the tab can queue: rows of the quest log's,
-- else near the player's level in the group quest data.
function W.questsOf(ids)
    local wanted = {}
    for _, id in ipairs(ids) do
        wanted[tostring(id)] = true
    end
    local list = {}
    for i, quest in ipairs(ns.Quests.groupQuests()) do
        if i <= MAX_QUEST_ROWS and wanted[tostring(quest.questID)] then
            list[#list + 1] = quest
            wanted[tostring(quest.questID)] = nil
        end
    end
    local sizes = queuedSizes()
    for _, known in ipairs(ns.GroupQuests.nearby(ns.QuestPrep.player())) do
        if wanted[tostring(known.id)] then
            list[#list + 1] = ns.Quests.fromData(known, sizes[tostring(known.id)])
        end
    end
    return list
end

-- The quest keys the Quests tab queues: the chosen quest's, or none. Only
-- a quest the tab has a row for, so nothing is queued that the player
-- cannot see or let go.
function W.tickedQuestKeys()
    for i, quest in ipairs(ns.Quests.groupQuests()) do
        if i <= MAX_QUEST_ROWS and W.isQuestChosen(quest) then
            return { quest.key }
        end
    end
    if ns.charDb.questChosen then
        for _, quest in ipairs(W.otherQuests()) do
            if W.isQuestChosen(quest) then
                return { quest.key }
            end
        end
    end
    return {}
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

-- "Not in your quest log" folded open: as the player left it, else folded
-- in.
local function othersOpen()
    return ns.charDb.questOthersOpen == true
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
    local room = PLAYERS_X - TITLE_X - ns.DS.space.l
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
    local checked = W.isQuestChosen(quest)
    cell:SetEnabled(not locked)
    cell.checkBox:SetDesaturated(locked == true)
    cell.mark:SetDesaturated(locked == true)
    cell.checkBox:SetAlpha(locked and 0.5 or 1)
    cell.mark:SetAlpha(locked and 0.6 or 1)
    paintTitle(cell, quest)
    DS:SetTextColor(cell.label, checked and "gold" or "text")
    cell.card.box:SetEdge(checked and "gold" or "line")
    cell.card.box:SetSurface(checked and "open" or "band")
    local progress = not quest.notInLog and quest.questID and ns.QuestGroup.progressOf(quest.questID)
    DS:SetQuestMark(cell.questMark, not progress and "get" or progress.complete and "complete" or "log")
    local where = quest.zone and (quest.zone .. "  ·  ") or ""
    cell.detail:SetText(where .. (quest.notInLog and DS:Colored("textDim", L["Not in your log"]) or progressOf(quest)))
    local level = quest.level
    cell.level:SetShown(level ~= nil)
    cell.detail:ClearAllPoints()
    if level then
        cell.level:SetStyle(DS:QuestLevelColorName(ns.Party.playerLevel() or 1, level))
        cell.level:SetText(tostring(level))
        cell.detail:SetPoint("LEFT", cell.level, "RIGHT", DS.space.m, 0)
    else
        cell.detail:SetPoint("TOPLEFT", cell, "LEFT", inCard(MARK_X), -5)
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
    block:SetPoint("TOPLEFT", cell, "TOPLEFT", BLOCK_X, -(CARD_ROW + W.CELL_SIZE) / 2)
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
            W.placeInList(cell, W.ROW_X + CARD_X, y - CELL_Y)
            cell:Show()
            local below = layoutBlock(cell, y - CARD_ROW)
            cell.card:SetHeight(y - below)
            y = below - W.CARD_GAP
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
        ui.questOthers.count:SetText(ns.Locale.count(#others, "%d quest", "%d quests"))
        ui.questOthers:SetExpanded(open)
        y = y - ns.DS.space.m
        W.placeInList(ui.questOthers, W.ROW_X, y)
        y = y - W.FOLD_BAND_H - W.CARD_GAP
        -- Folded in, the chosen one stays, as the other dungeons do.
        local shown = others
        if not open then
            shown = {}
            for _, quest in ipairs(others) do
                if W.isQuestChosen(quest) then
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
    local noteLacking = not queued and ticked > 0 and W.noteLacksQuest()
    local ready = queued or (W.selectedRoles() ~= nil and ticked > 0 and not noteLacking)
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
        ui.ready:SetText(noteLacking and W.selectedRoles() and L["Type your quest in the note first."]
            or L["Choose a role and a quest."])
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
    if W.noteLacksQuest() then
        W.setHint("Type your quest in the note first.")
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
    local cell = W.buildTickCell(CARD_ROW)
    -- A card as a dungeon's: a gold edge when chosen, lit under the mouse;
    -- its first line chooses the quest.
    cell.panel:Hide()
    cell.hover:SetAlpha(0)
    cell:SetHitRectInsets(-CARD_X, -(W.ROW_W - CARD_X - W.CELL_SIZE), -CELL_Y, -CELL_Y)
    cell.card = CreateFrame("Frame", nil, cell)
    cell.card:SetPoint("TOPLEFT", cell, "TOPLEFT", -CARD_X, CELL_Y)
    cell.card:SetSize(W.ROW_W, CARD_ROW)
    cell.card:SetFrameLevel(math.max(0, (cell:GetFrameLevel() or 1) - 1))
    cell.card.box = DS:Box(cell.card, "band", "line", "card")
    W.hoverCard(cell)
    -- One quest at a time: a round choice instead of a tick box.
    cell.checkBox:SetTexture(DS.assets.circleRing)
    cell.checkBox:SetSize(RADIO, RADIO)
    cell.checkBox:SetVertexColor(DS:Color("goldMuted"))
    cell.mark:SetTexture(DS.assets.circleFill)
    cell.mark:ClearAllPoints()
    cell.mark:SetPoint("CENTER", cell.checkBox, "CENTER")
    cell.mark:SetSize(RADIO_DOT, RADIO_DOT)
    cell.mark:SetVertexColor(DS:Color("gold"))
    if cell.greyed then
        cell.greyed:SetTexture(DS.assets.circleFill)
        cell.greyed:ClearAllPoints()
        cell.greyed:SetPoint("CENTER", cell.checkBox, "CENTER")
        cell.greyed:SetSize(RADIO_DOT, RADIO_DOT)
    end
    cell.label = DS:Text(cell, "cardTitle", "")
    cell.label:SetJustifyH("LEFT")
    cell.label:SetPoint("BOTTOMLEFT", cell, "LEFT", inCard(TITLE_X), 1)
    cell.questMark = DS:QuestMark(cell)
    cell.questMark:SetPoint("RIGHT", cell.label, "LEFT", -7, 0)
    cell.tag = DS:CreateTag(cell, "", "gold")
    cell.tag:SetPoint("LEFT", cell.label, "RIGHT", 8, 0)
    cell.level = DS:CreatePill(cell, "", "levelOk")
    cell.level:SetPoint("TOPLEFT", cell, "LEFT", inCard(MARK_X), -3)
    cell.detail = DS:Text(cell, "small", "")
    DS:SetTextColor(cell.detail, "textMuted")
    cell.detail:SetWidth(PLAYERS_X - MARK_X - 40)
    cell.detail:SetPoint("LEFT", cell.level, "RIGHT", DS.space.m, 0)

    cell.fold = CreateFrame("Button", nil, cell)
    cell.fold:SetSize(W.FOLD_BOX, W.FOLD_BOX)
    cell.fold:SetPoint("LEFT", cell, "LEFT", inCard(FOLD_X), 0)
    DS:Box(cell.fold, "field", "line", "medium")
    DS:Hover(cell.fold, "control", "medium")
    cell.fold.arrow = cell.fold:CreateTexture(nil, "ARTWORK")
    cell.fold.arrow:SetPoint("CENTER")
    cell.fold.arrow:SetSize(13, 13)
    cell.fold.arrow:SetTexture(DS.assets.chevronRight)
    cell.fold.arrow:SetVertexColor(DS:Color("text"))
    cell.fold:SetScript("OnClick", function()
        if cell.key then
            openSet()[cell.key] = not openSet()[cell.key] or nil
            ns.Window.refresh()
        end
    end)
    Widgets.tooltip(cell.fold, "Objectives", "Show or hide this quest's objectives.")
    cell.counts = W.buildRowCounts(cell)
    cell.counts:SetPoint("LEFT", cell, "LEFT", inCard(COUNTS_X), 0)
    cell.groups = DS:Text(cell, "smallBold", "")
    cell.groups:SetJustifyH("LEFT")
    cell.groups:SetWidth(100)
    cell.groups:SetPoint("LEFT", cell, "LEFT", inCard(GROUPS_X), 0)
    cell.playersIcon = cell:CreateTexture(nil, "ARTWORK")
    cell.playersIcon:SetTexture(DS.assets.users)
    cell.playersIcon:SetSize(DS.size.countBadgeIcon, DS.size.countBadgeIcon)
    cell.playersIcon:SetPoint("LEFT", cell, "LEFT", inCard(PLAYERS_X), 0)
    cell.playersIcon:SetVertexColor(DS:Color("goldMuted"))
    cell.players = DS:Text(cell, "smallBold", "")
    DS:SetTextColor(cell.players, "text")
    cell.players:SetPoint("LEFT", cell.playersIcon, "RIGHT", DS.space.s, 0)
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
        if self.key then
            W.chooseQuest(self.quest, self:GetChecked())
            if not ns.Input.run() then
                ns.QueueWindow.searchIfStale(10, "quests")
            end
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
    end)
    ui.questTools.all:Hide()
    ui.questTools.none:Hide()
    ui.questTools.dot:Hide()
    ui.questTools:Hide()
    ui.questBand = CreateFrame("Frame", nil, W.content)
    ui.questBand:SetHeight(W.BAND_HEIGHT)
    ui.questBand.label = DS:Text(ui.questBand, "label", ns.Locale.upper(L["Your quest log · pick one"]))
    ui.questBand.label:SetPoint("BOTTOMLEFT", ui.questBand, "BOTTOMLEFT", W.ROW_X + 2, 2)
    ui.questBand:Hide()
    ui.questEmptyBox = buildEmptyBox()
    ui.questEmpty = Widgets.text(W.content, "GameFontDisableSmall")
    ui.questEmpty:SetWidth(W.CONTENT)
    for i = 1, MAX_QUEST_ROWS do
        questRows[i] = buildCell()
        questRows[i]:Hide()
    end
    ui.questOthers = W.buildFoldBand(ns.Locale.mark("Not in your quest log"), function(self)
        ns.charDb.questOthersOpen = not self.expanded
        ns.Window.refresh()
    end)
    ui.questOthers:SetWidth(W.ROW_W)
    ui.questOthers:Hide()
    for i = 1, W.MAX_OTHER_QUESTS do
        otherRows[i] = buildCell()
        otherRows[i]:Hide()
    end
end
