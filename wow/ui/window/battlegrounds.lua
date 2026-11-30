local _, ns = ...

local L = ns.L

local W = ns.WindowParts
local Widgets = ns.Widgets
local Battlegrounds = ns.Battlegrounds
local ui = W.ui

local GOLD = W.GOLD

-- The Battlegrounds tab, as the design lists it in the middle column like
-- the Dungeons and Quests tabs: a title with the player's bracket and how
-- many are ticked, All / None, column titles, then a row per battleground
-- (tick, name with what it is played for and how busy it is, bracket, size,
-- groups, who looks), and those not open at the player's level under a
-- header that folds open. The group size sits in the left column under join
-- or lead; a leader's places (wow/ui/window/bgcompose.lua) above the list.
local ROW = ns.DS.size.rowTall
local COLUMN_SHARES = { looking = 0.2, groups = 0.12, size = 0.14, bracket = 0.11 }
local COLUMN_X = {}
do
    local right = W.ROW_W - 8
    for _, name in ipairs({ "looking", "groups", "size", "bracket" }) do
        COLUMN_X[name] = right - math.floor(W.ROW_W * COLUMN_SHARES[name])
        right = COLUMN_X[name]
    end
end
local NAME_X = W.ARROW_X + 6
local inCell = W.inCell
local DOT = 6
-- A battleground counts as busy from this many looking for it (or a listed
-- group with room for the player).
local BUSY_LOOKING = 5

local MODES = ns.Locale.mark({ wsg = "Capture the flag", ab = "Resource race" })
local ACTIVITY = ns.Locale.mark({ busy = "Busy", active = "Active", quiet = "Quiet" })
local ACTIVITY_COLORS = { busy = { "success", "successText" }, active = { "gold", "gold" },
    quiet = { "textDim", "textDim" } }

local rows = {}

-- Looking through the Group Finder, the Forever Groups queue, or both.
local function looking()
    return ns.BgFinder.isActive() or ns.BgQueue.isQueued()
end

local function names(ids)
    local list = {}
    for i, id in ipairs(ids) do
        list[i] = Battlegrounds.name(Battlegrounds.parseKey(id) or id)
    end
    return table.concat(list, ", ")
end

-- A battleground premade is a raid, so its leader leads here too.
local function leads(state)
    return state == "solo" or state == "leader" or (state == "raid" and UnitIsGroupLeader("player"))
end

function W.battlegroundUnticked()
    ns.charDb.battlegroundUnticked = ns.charDb.battlegroundUnticked or {}
    return ns.charDb.battlegroundUnticked
end

-- The battlegrounds ticked in the tab; every one is ticked until the player
-- unticks it.
function W.tickedBattlegroundIds()
    local ids = {}
    for _, battleground in ipairs(Battlegrounds.forLevel(ns.Party.playerLevel())) do
        if not W.battlegroundUnticked()[battleground.id] then
            ids[#ids + 1] = battleground.id
        end
    end
    return ids
end

-- The battlegrounds not open at the player's level yet.
local function notOpen()
    local list, level = {}, ns.Party.playerLevel() or 0
    for _, battleground in ipairs(Battlegrounds.list) do
        if level < battleground.minLevel then
            list[#list + 1] = battleground
        end
    end
    return list
end

local GREEN = W.GREEN
local SIZES = { 5, 10 }
local PREMADE_LABEL = ns.Locale.mark("Premade (%d)")

function W.battlegroundSize()
    return ns.BgFinder.chosenSize()
end

-- "Party (5)", or "Premade (10)" with as many as the leader's places.
local function sizeLabel(size)
    if size == 5 then
        return L["Party (5)"]
    end
    return string.format(L[PREMADE_LABEL], ns.BgCompose.size())
end

local function queueText(queue)
    if queue.status == "confirm" then
        return string.format(L["%s is ready: enter now!"], queue.name or L["The battleground"]), GREEN
    elseif queue.status == "active" then
        return string.format(L["In %s"], queue.name or L["the battleground"]), GREEN
    end
    local title = string.format(L["Signed up for %s"], queue.name or L["a battleground"])
    if queue.wait then
        title = title .. ", " .. string.format(L["about %s"], Widgets.formatTime(queue.wait))
    end
    return title, GOLD
end

function W.battlegroundStatus(state)
    local queue = ns.BgFinder.queueStatus()
    if queue then
        local title, color = queueText(queue)
        return { title = title, color = color, lead = (state ~= "solo" and leads(state)) or nil }
    end
    local finding = ns.BgFinder.summary()
    local entry = ns.BgQueue.entry()
    local waiting = 0
    for _, key in ipairs(entry and entry.dungeons or {}) do
        waiting = waiting + ns.BgQueue.waitingFor(key)
    end
    local others = entry and (waiting > 0
        and ns.Locale.count(waiting, "%d Forever Groups player waiting with you.",
            "%d Forever Groups players waiting with you.")
        or L["Waiting for Forever Groups players too."])
    if finding then
        local name = Battlegrounds.name(finding.battleground)
        if finding.phase == "ask" then
            return { title = string.format(L["Looking for a %s group"], name), subtitle = others, color = GOLD }
        end
        local short = finding.short or {}
        local still = ((short.H or 0) > 0
                and ns.Locale.count(short.H, "Still looking for %d healer.", "Still looking for %d healers."))
            or ((short.T or 0) > 0 and ns.Locale.count(short.T, "Still looking for %d tank.",
                "Still looking for %d tanks."))
        return { title = string.format(L["Building your %s group: %d/%d"], name, finding.members, finding.size),
            subtitle = still or others,
            color = GOLD, lead = true }
    end
    if entry then
        return { title = string.format(L["Looking for a %s group"], names(entry.dungeons)), subtitle = others,
            color = GOLD,
            lead = state ~= "solo" and leads(state) or nil }
    end
    if state == "solo" then
        return { color = GOLD }
    end
    return { title = string.format(L["Your group: %d players"], math.max(1, GetNumGroupMembers() or 1)),
        subtitle = "To play, the leader talks to a battlemaster and chooses to join as a group.", color = GOLD,
        lead = state ~= "solo" and leads(state) }
end

function W.hideBattlegroundSize()
    for _, widget in ipairs({ ui.battlegroundSizeLabel, ui.battlegroundSizeTrack, ui.battlegroundSizeNote }) do
        widget:Hide()
    end
end

-- The group size in the left column under join or lead: its label, Party
-- (5) and Premade (10 or 15) as the halves of one control like join or lead, and
-- a line on what the chosen one does; locked while looking, as the Group
-- Finder builds a group of the size chosen at the start. x, y: where it
-- starts.
function W.placeBattlegroundSize(x, y)
    if W.currentTab() ~= "battlegrounds" then
        W.hideBattlegroundSize()
        return
    end
    local DS = ns.DS
    local locked = W.locked("battlegrounds")
    local width = W.leftInner()
    ui.battlegroundSizeLabel:Show()
    W.placeLeft(ui.battlegroundSizeLabel, x, y)
    local top = y - W.LEFT_LABEL_LINE - W.LEFT_LABEL_GAP
    local track = ui.battlegroundSizeTrack
    track:SetWidth(width)
    W.placeLeft(track, x, top)
    track:Show()
    local half = (width - 6 - W.SEGMENT_GAP) / 2
    local chosen = W.battlegroundSize()
    for _, size in ipairs(SIZES) do
        local button = ui.battlegroundSizes[size]
        button:SetWidth(half)
        button:SetText(sizeLabel(size))
        W.paintSegment(button, chosen == size, locked)
    end
    local note = ui.battlegroundSizeNote
    note:SetText(chosen == 5 and L["A party of five signs up together at the battlemaster."]
        or string.format(L["Build a raid of up to %d and queue as one premade."], ns.BgCompose.limit()))
    note:SetWidth(width)
    note:SetAlpha(locked and DS.alpha.lockedText or 1)
    W.placeLeft(note, x, top - W.SEGMENT_TRACK - DS.space.m)
    note:Show()
end

-- "Find group" on this tab: at once in the Forever Groups queue (all ticked
-- battlegrounds) and through the Group Finder (the first ticked one it
-- lists), whichever finds a group first; while either runs the button stops
-- both.
function W.onBattlegroundJoinClicked()
    if looking() then
        ns.BgQueue.leave(ns.BgFinder.isActive() and "auto" or nil)
        ns.BgFinder.stop()
        W.setHint("")
        ns.Window.refresh()
        return
    end
    local roles = W.selectedRoles()
    local ids = W.tickedBattlegroundIds()
    if not roles or #ids == 0 then
        W.setHint("Choose a role and a battleground.")
        return
    end
    local queued, err = false
    local members, why = ns.BgQueue.members(roles, ns.BgFinder.joinedRoles())
    if members then
        queued, err = ns.BgQueue.join(ids, members)
    else
        err = why
    end
    local listed
    for _, id in ipairs(ids) do
        listed = listed or (ns.LfgList.battlegroundActivity(id) and id)
    end
    local found = false
    if listed then
        local findErr
        found, findErr = ns.BgFinder.start({ battleground = listed, size = ns.BgCompose.size(), roles = roles,
            lead = W.wantsLead("battlegrounds") })
        err = err or findErr
    elseif queued then
        ns.Log.info("Looking for a %s group.", names(ids))
    end
    W.setHint((queued or found) and "" or string.format(L["Could not start: %s"], L[tostring(err)]))
    ns.Window.refresh()
end

-- keepCompose: the tab is laid out again, and the leader's places hide
-- themselves when not shown (hiding them would close an open class menu).
function W.hideBattlegroundWidgets(keepCompose)
    for _, widget in ipairs({ ui.battlegroundHeader, ui.battlegroundTools, ui.battlegroundBand, ui.battlegroundEmpty,
        ui.battlegroundOthers, ui.battlegroundNote }) do
        if widget then
            widget:Hide()
        end
    end
    for _, row in ipairs(rows) do
        row:Hide()
    end
    if not keepCompose then
        W.hideBgCompose()
    end
end

-- How busy a battleground is in the player's bracket: busy with a listed
-- group that has room for the player or many looking, active with anyone
-- looking, quiet with nobody; nil while not known.
function W.battlegroundActivity(groups, counts)
    if groups > 0 then
        return "busy"
    elseif not counts then
        return nil
    end
    local total = (counts.T or 0) + (counts.H or 0) + (counts.D or 0)
    return (total >= BUSY_LOOKING and "busy") or (total > 0 and "active") or "quiet"
end

-- The line under the name: what it is played for, then how busy it is (a
-- dot and a word) or when it opens.
local function paintDetail(row, battleground, activity, opensAt)
    local DS = ns.DS
    local mode = MODES[battleground.id] and L[MODES[battleground.id]] or nil
    row.mode:SetText(mode or "")
    row.dot:ClearAllPoints()
    if mode then
        row.dot:SetPoint("LEFT", row.mode, "RIGHT", DS.space.m, 0)
    else
        row.dot:SetPoint("LEFT", row, "LEFT", inCell(NAME_X) + 1, -9)
    end
    if opensAt then
        row.dot:Hide()
        row.activity:SetText(string.format(L["Opens at level %d"], opensAt))
        DS:SetTextColor(row.activity, "textDim")
        row.activity:ClearAllPoints()
        if mode then
            row.activity:SetPoint("LEFT", row.mode, "RIGHT", DS.space.m, 0)
        else
            row.activity:SetPoint("LEFT", row, "LEFT", inCell(NAME_X), -9)
        end
        row.activity:Show()
        return
    end
    row.activity:ClearAllPoints()
    row.activity:SetPoint("LEFT", row.dot, "RIGHT", DS.space.xs, 0)
    row.dot:SetShown(activity ~= nil)
    row.activity:SetShown(activity ~= nil)
    if activity then
        local colors = ACTIVITY_COLORS[activity]
        row.dot:SetVertexColor(DS:Color(colors[1]))
        row.activity:SetText(L[ACTIVITY[activity]])
        DS:SetTextColor(row.activity, colors[2])
    end
end

-- A row for a battleground; open: the player's level can join it (else it
-- shows greyed with the level it opens at). locked: while looking.
local function paintRow(row, battleground, open, locked)
    local DS = ns.DS
    local level = ns.Party.playerLevel()
    row.id = battleground.id
    local checked = open and not W.battlegroundUnticked()[battleground.id]
    local off = locked or not open
    row:SetEnabled(not off)
    row.checkBox:SetDesaturated(off)
    row.mark:SetDesaturated(off)
    row.checkBox:SetAlpha(off and 0.5 or 1)
    row.mark:SetAlpha(off and 0.6 or 1)
    row.label:SetText(Battlegrounds.name(battleground.id))
    DS:SetTextColor(row.label, (not open and "textDim") or (checked and "gold") or "text")
    row.players:SetText(string.format(L["%d players"], battleground.size))
    local wanted = { [battleground.id] = true }
    if open then
        row.bracket:SetStyle("levelOk")
        row.bracket:SetText(Battlegrounds.bracketText(level))
        local known = ns.LfgList.battlegroundsSearched()
        local counts = known and ns.QueueWindow.lookingCounts(wanted, "battlegrounds") or nil
        W.paintRowCounts(row.counts, counts)
        local groups = #ns.QueueWindow.groupsNeedingMe(wanted, "battlegrounds")
        if groups > 0 then
            row.groups:SetText(ns.Locale.count(groups, "%d group", "%d groups"))
            DS:SetTextColor(row.groups, "gold")
        else
            row.groups:SetText("—")
            DS:SetTextColor(row.groups, "textDim")
        end
        paintDetail(row, battleground, W.battlegroundActivity(groups, counts))
    else
        row.bracket:SetStyle("levelHigh")
        row.bracket:SetText(battleground.minLevel .. "+")
        W.paintRowCounts(row.counts, nil)
        row.groups:SetText("—")
        DS:SetTextColor(row.groups, "textDim")
        paintDetail(row, battleground, nil, battleground.minLevel)
    end
    row:SetChecked(checked)
    row.open = open
end

-- Places the rows from y down: the bracket's battlegrounds, then the
-- others under their folding header. Returns the y below them.
local function placeRows(y, locked)
    local mine, others = Battlegrounds.forLevel(ns.Party.playerLevel()), notOpen()
    local used = 0
    local function place(battleground, open)
        used = used + 1
        local row = rows[used]
        paintRow(row, battleground, open, locked)
        W.placeInList(row, W.ROW_X + W.CELL_X, y - (ROW - W.CELL_SIZE) / 2)
        row:Show()
        y = y - ROW - W.ROW_GAP
    end
    ui.battlegroundEmpty:SetShown(#mine == 0)
    if #mine == 0 then
        ui.battlegroundEmpty:SetText(string.format(L["Battlegrounds open at level %d."],
            Battlegrounds.list[1].minLevel))
        W.placeInList(ui.battlegroundEmpty, W.PAD, y - 4)
        y = y - 26
    end
    for _, battleground in ipairs(mine) do
        place(battleground, true)
    end
    ui.battlegroundOthers:SetShown(#others > 0)
    if #others > 0 then
        local expanded = ns.charDb.bgOthersOpen == true
        ui.battlegroundOthers:SetCount(#others)
        ui.battlegroundOthers:SetExpanded(expanded)
        W.placeInList(ui.battlegroundOthers, W.ROW_X, y - 2)
        y = y - 44
        if expanded then
            for _, battleground in ipairs(others) do
                place(battleground, false)
            end
        end
    end
    for i = used + 1, #rows do
        rows[i]:Hide()
    end
    return y
end

-- The list's title, tools and column titles at y; the rows scroll under
-- them (W.listScroll, shared with the other tabs). Returns the y under the
-- column titles.
local function layoutList(y, locked)
    local DS = ns.DS
    local level = ns.Party.playerLevel()
    local open = #Battlegrounds.forLevel(level) > 0
    local parts = {}
    if open then
        parts[1] = string.format(L["Level %s bracket"], Battlegrounds.bracketText(level))
    end
    parts[#parts + 1] = string.format(L["%d selected"], #W.tickedBattlegroundIds())
    ui.battlegroundHeader.subtitle:SetText(table.concat(parts, "  ·  "))
    Widgets.setEnabled(ui.battlegroundTools.all, not locked and open)
    Widgets.setEnabled(ui.battlegroundTools.none, not locked and open)
    for _, widget in ipairs({ ui.battlegroundHeader, ui.battlegroundTools, ui.battlegroundBand }) do
        widget:Show()
    end
    W.place(ui.battlegroundHeader, W.PAD, y - 2)
    ui.battlegroundTools:ClearAllPoints()
    ui.battlegroundTools:SetPoint("TOPRIGHT", W.content, "TOPRIGHT", W.RIGHT_OFFSET, y + 2)
    W.place(ui.battlegroundBand, 0, y - W.LIST_HEADER_HEIGHT)
    ui.battlegroundBand:SetWidth(W.WIDTH)
    local top = y - W.LIST_HEADER_HEIGHT - W.BAND_HEIGHT
    W.listScroll:ClearAllPoints()
    W.listScroll:SetPoint("TOPLEFT", W.middle, "TOPLEFT", 0, top)
    W.listScroll:SetPoint("BOTTOMRIGHT", W.middle, "BOTTOMRIGHT", -W.SCROLLBAR, 0)
    W.listScroll:Show()
    local bottom = placeRows(-8, locked)
    W.listScroll:SetContentHeight(-bottom + DS.space.xl)
    return top
end

-- The tab from y down; returns the new y. While looking the roles, the
-- size and the list stay, locked (Stop to change them).
local function layout(y, state)
    W.hideBattlegroundWidgets(true)
    W.hideCompose()
    W.hideHeaderLooking()
    if not leads(state) then
        W.hideBgCompose()
        W.hideChoices()
        W.listScroll:Hide()
        y = W.layoutStatus(y - 10, "battlegrounds", state)
        ui.battlegroundNote:SetText(L["Your group's leader signs the group up at a battlemaster."])
        W.place(ui.battlegroundNote, W.PAD, y)
        ui.battlegroundNote:Show()
        return y - 30
    end
    W.hideLevels()
    W.refreshRoles(W.locked("battlegrounds"))
    y = W.layoutChoices(y, false)
    y = W.layoutStatus(y, "battlegrounds", state)
    y = W.layoutBgCompose(y, W.locked("battlegrounds"))
    return layoutList(y - 11, W.locked("battlegrounds"))
end

function W.refreshBattlegroundsTab(y, state)
    y = layout(y, state)
    local DS = ns.DS
    local active = looking()
    local setup = not active and leads(state)
    local ticked = W.tickedBattlegroundIds()
    local ready = W.selectedRoles() ~= nil and #ticked > 0
    local leading = W.leads("battlegrounds")
    ui.join:SetText(L[active and "Stop searching" or (leading and "Create group" or "Find group")])
    ui.join:SetQuiet(active)
    ui.join:SetShown(active or setup)
    local summary
    if active then
        local entry = ns.BgQueue.entry()
        local ids = entry and entry.dungeons or ticked
        summary = W.searchSummary(entry and entry.members[1].roles or W.selectedRoles(),
            { sizeLabel(W.battlegroundSize()), #ids == 1 and names(ids)
                or string.format(L["%d battlegrounds"], #ids),
                L[leading and "Leading" or "Joining"] }, entry and entry.joinedAt)
    elseif setup and ready then
        summary = table.concat({ Widgets.describeRoles(W.selectedRoles()), sizeLabel(W.battlegroundSize()),
            #ticked == 1 and names(ticked) or string.format(L["%d battlegrounds"], #ticked),
            L[leading and "Leading" or "Joining"] }, "  ·  ")
    end
    ui.joinSummary:SetText(W.goldRoles(summary or ""))
    ui.joinSummary:SetShown(summary ~= nil)
    Widgets.setEnabled(ui.join, active or ready)
    local needing = 0
    if setup and ready then
        local wanted = {}
        for _, id in ipairs(ticked) do
            wanted[id] = true
        end
        needing = #ns.QueueWindow.groupsNeedingMe(wanted, "battlegrounds")
    end
    if needing > 0 then
        ui.ready:SetText(ns.Locale.count(needing, "%d group in your selection needs you",
            "%d groups in your selection need you"))
        DS:SetTextColor(ui.ready, "goldSoft")
    else
        ui.ready:SetText(L["Choose a role and a battleground."])
        DS:SetTextColor(ui.ready, "textMuted")
    end
    ui.ready:SetShown(setup and (needing > 0 or not ready) and (ui.hint:GetText() or "") == "")
    return y
end

-- Ticks or unticks every battleground of the player's bracket.
local function tickAll(on)
    for _, battleground in ipairs(Battlegrounds.forLevel(ns.Party.playerLevel())) do
        W.battlegroundUnticked()[battleground.id] = not on or nil
    end
    W.setHint("")
    if on and not ns.Input.run() then
        ns.QueueWindow.searchIfStale(10, "battlegrounds")
    end
    ns.Window.refresh()
end

local function showTooltip(row)
    local battleground = row.id and Battlegrounds.get(row.id)
    if not (GameTooltip and battleground) then
        return
    end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(Battlegrounds.name(battleground.id))
    if row.open then
        GameTooltip:AddLine(string.format(L["Level bracket %s, %d players a side"],
            Battlegrounds.bracketText(ns.Party.playerLevel()), battleground.size), 1, 1, 1)
    else
        GameTooltip:AddLine(string.format(L["Opens at level %d"], battleground.minLevel), 1, 1, 1)
    end
    GameTooltip:AddLine(L["Sign up at a battlemaster; a group leader can sign the whole group up."], 1, 1, 1, true)
    GameTooltip:Show()
end

local function buildRow()
    local DS = ns.DS
    local row = W.buildTickCell(ROW)
    row.label = DS:Text(row, "rowName", "")
    row.label:SetPoint("LEFT", row, "LEFT", inCell(NAME_X), 8)
    row.label:SetWidth(COLUMN_X.bracket - NAME_X - 12)
    row.mode = DS:Text(row, "small", "")
    DS:SetTextColor(row.mode, "textMuted")
    row.mode:SetPoint("LEFT", row, "LEFT", inCell(NAME_X), -9)
    row.dot = row:CreateTexture(nil, "ARTWORK")
    row.dot:SetTexture(DS.assets.circleMask)
    row.dot:SetSize(DOT, DOT)
    row.activity = DS:Text(row, "small", "")
    row.bracket = DS:CreatePill(row, "", "levelOk")
    row.bracket:SetPoint("LEFT", row, "LEFT", inCell(COLUMN_X.bracket), 0)
    row.playersIcon = row:CreateTexture(nil, "ARTWORK")
    row.playersIcon:SetTexture(DS.assets.users)
    row.playersIcon:SetSize(DS.size.countBadgeIcon, DS.size.countBadgeIcon)
    row.playersIcon:SetPoint("LEFT", row, "LEFT", inCell(COLUMN_X.size), 0)
    row.playersIcon:SetVertexColor(DS:Color("goldMuted"))
    row.players = DS:Text(row, "small", "")
    DS:SetTextColor(row.players, "text")
    row.players:SetPoint("LEFT", row.playersIcon, "RIGHT", DS.space.s, 0)
    row.groups = DS:Text(row, "smallBold", "")
    row.groups:SetPoint("LEFT", row, "LEFT", inCell(COLUMN_X.groups), 0)
    row.counts = W.buildRowCounts(row)
    row.counts:SetPoint("LEFT", row, "LEFT", inCell(COLUMN_X.looking), 0)
    row:SetScript("OnClick", function(self)
        if self.id and self.open then
            W.battlegroundUnticked()[self.id] = not self:GetChecked() or nil
        end
        W.setHint("")
        if self:GetChecked() and not ns.Input.run() then
            ns.QueueWindow.searchIfStale(10, "battlegrounds")
        end
        ns.Window.refresh()
    end)
    row:HookScript("OnEnter", showTooltip)
    row:HookScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    row:Hide()
    return row
end

-- Party (5) / Premade (10 or 15) as the halves of one control, as join or
-- lead.
local function buildSize()
    local DS = ns.DS
    ui.battlegroundSizeLabel = DS:CreateFieldLabel(W.left, "Group size")
    local track = CreateFrame("Frame", nil, W.left)
    track:SetHeight(W.SEGMENT_TRACK)
    DS:Box(track, "field", "line", "large")
    ui.battlegroundSizeTrack = track
    ui.battlegroundSizes = {}
    local previous
    for _, size in ipairs(SIZES) do
        local button = CreateFrame("Button", nil, track)
        button:SetHeight(DS.size.segment)
        button.ring = DS:Box(button, "segment", "border")
        button.label = DS:Text(button, "bodyBold", "")
        button.label:SetPoint("CENTER")
        button:SetFontString(button.label)
        button:SetText(sizeLabel(size))
        DS:Hover(button, "row", "medium")
        if previous then
            button:SetPoint("LEFT", previous, "RIGHT", W.SEGMENT_GAP, 0)
        else
            button:SetPoint("LEFT", track, "LEFT", 3, 0)
        end
        button:SetScript("OnClick", function()
            ns.charDb.bgSize = size
            ns.Window.refresh()
        end)
        Widgets.tooltip(button, size == 5 and "Party (5)" or "Premade", size == 5
            and "A party of five: signs up together at the battlemaster."
            or "A premade of ten, or up to fifteen for Arathi Basin and Darkspear Islands: past five players the "
                .. "group becomes a raid.")
        ui.battlegroundSizes[size] = button
        previous = button
    end
    ui.battlegroundSizeNote = DS:Text(W.left, "small", "")
    DS:SetTextColor(ui.battlegroundSizeNote, "textMuted")
    ui.battlegroundSizeNote:SetWordWrap(true)
    W.hideBattlegroundSize()
end

function W.buildBattlegrounds()
    local DS = ns.DS
    buildSize()
    ui.battlegroundHeader = DS:CreateSectionHeader(W.content, "Battlegrounds", "")
    ui.battlegroundHeader:SetWidth(W.CONTENT)
    ui.battlegroundHeader:SetHeight(23)
    ui.battlegroundHeader.subtitle:SetFontObject(DS:GetFont("caption"))
    ui.battlegroundHeader.subtitle:ClearAllPoints()
    ui.battlegroundHeader.subtitle:SetPoint("LEFT", ui.battlegroundHeader.title, "RIGHT", DS.space.l, 0)
    -- All / None without a search box: the list is short.
    local tools = W.buildListTools(function() end, function()
        tickAll(true)
    end, function()
        tickAll(false)
    end)
    tools.search:Hide()
    tools.none:ClearAllPoints()
    tools.none:SetPoint("RIGHT", tools, "RIGHT", 0, 0)
    ui.battlegroundTools = tools
    ui.battlegroundBand = W.buildBand({ { "Battleground", NAME_X }, { "Bracket", COLUMN_X.bracket },
        { "Size", COLUMN_X.size }, { "Groups", COLUMN_X.groups }, { "Looking", COLUMN_X.looking } })
    ui.battlegroundEmpty = DS:Text(W.listContent, "small", "")
    ui.battlegroundEmpty:SetWidth(W.CONTENT)
    ui.battlegroundNote = Widgets.text(W.content, "GameFontDisableSmall")
    ui.battlegroundNote:SetWidth(W.CONTENT)
    ui.battlegroundOthers = DS:CreateCollapsibleHeader(W.listContent, "Other battlegrounds", function(expanded)
        ns.charDb.bgOthersOpen = expanded or nil
        ns.Window.refresh()
    end)
    ui.battlegroundOthers:SetWidth(W.ROW_W)
    for i = 1, #Battlegrounds.list do
        rows[i] = buildRow()
    end
    W.hideBattlegroundWidgets()
end
