local _, ns = ...

local L = ns.L

local W = ns.WindowParts
local Widgets = ns.Widgets
local Raids = ns.Raids
local ui = W.ui

-- The Raids tab (beta), as the design draws it: a title with the level, the
-- weekly reset, the raids by size in sections that fold open one at a time
-- (each with how many raids, their names while folded and the groups
-- looking), a row per raid (where, bosses, this week's lockout, the groups
-- with room for the player, who looks per role and a button that folds it
-- open; one chosen at a time, "Attunement needed" while it is). The chosen
-- raid's row folds open as soon as it is chosen, its picture behind all of
-- it: leading, the raid's plan and loot rules (wow/ui/window/raidcompose.lua),
-- then its bosses with where its entrance is.
local SECTION_H = 44
local SECTION_GAP = ns.DS.space.m
local ROW_H = 66
local ROW_INSET = 4
local ROW_W = W.CONTENT - 2 * ROW_INSET
local FOLD_BOX = 28
W.RAID_ROW_W, W.RAID_INSET = ROW_W, ROW_INSET
local LOCK_W = 110
local BOSS_ROW = 37
local BOSS_COLUMNS = 3
local MAX_BOSSES = 16
local RADIO = 16
-- How bright a row's picture shows: dark enough for its white text; the
-- chosen row's warm, as the design tints it.
local ART_LIGHT = { 0.24, 0.24, 0.24 }
local ART_CHOSEN = { 0.42, 0.28, 0.14 }

local ABOUT = ns.Locale.mark({ barrow = "Beneath Mount Hyjal", hyjal = "Summit of Mount Hyjal",
    onyxia = "Dustwallow Marsh", ubrs = "Blackrock Mountain" })

-- More about a raid where the design has it: a line beside its name in the
-- box below the cards (%s: its key item's or attunement item's name), what
-- its key item does,
-- and the ways in.
local INFO = ns.Locale.mark({
    barrow = {
        note = "The prison wing needs the %s.",
        key = "Opens the Vord'anaar Prison (last 3 bosses). Built from shards dropped by the first 5 bosses.",
        doors = "Three doors: Mount Hyjal, Winterspring and the end of Blackmaw Hold",
    },
    onyxia = {
        note = "Every raider needs a %s in their bags.",
        doors = "The Wyrmbog, southern Dustwallow Marsh",
    },
    ubrs = {
        note = "10-player wing of Blackrock Spire. Drakkisath drops the blood for the Onyxia attunement.",
        doors = "Blackrock Mountain, between Searing Gorge and Burning Steppes",
    },
})
local KEY_BADGE = 28
local KEY_MIN_H = 52

local sections = {}
local raidRows = {}
W.raidSections, W.raidRows = sections, raidRows
local bosses = {}

function W.chosenRaid()
    local id = ns.charDb and ns.charDb.raid
    return Raids.get(id) and id or nil
end

local function looking()
    return ns.RaidFinder.isActive()
end

-- Whether the player builds the raid group: alone with Lead, or leading a
-- party or raid.
local function leads(state)
    if looking() then
        return ns.RaidFinder.isLeading()
    end
    if state == "solo" then
        return W.wantsLead("raids")
    end
    return state == "leader" or (state == "raid" and UnitIsGroupLeader("player") == true)
end

local function choose(id)
    if W.locked("raids") then
        return
    end
    ns.charDb.raid = id
    ns.charDb.raidFolded = nil
    W.setHint("")
    if not ns.Input.run() then
        ns.QueueWindow.searchIfStale(10, "raids")
    end
    ns.Window.refresh()
end

-- The section of this size is open: the one the player opened, else the
-- chosen raid's, else the smallest; 0 when the player folded them all.
local function openSize()
    local size = tonumber(ns.charDb.raidSection)
    if size then
        return size
    end
    local raid = Raids.get(W.chosenRaid())
    return raid and raid.size or Raids.list[1].size
end

local function toggle(self)
    ns.charDb.raidSection = openSize() == self.size and 0 or self.size
    ns.Window.refresh()
end

local function buildSection(group)
    local DS = ns.DS
    local section = CreateFrame("Button", nil, W.content)
    section:SetSize(W.CONTENT, SECTION_H)
    section.box = DS:Box(section, "band", "line", "card")
    DS:Hover(section, "faint", "card")
    section.chevron = section:CreateTexture(nil, "OVERLAY")
    section.chevron:SetSize(10, 10)
    section.chevron:SetPoint("LEFT", DS.space.xl, 0)
    section.title = DS:Text(section, "sectionTitle", string.format(L["%d Players"], group.size))
    DS:SetTextColor(section.title, "text")
    section.title:SetPoint("LEFT", section.chevron, "RIGHT", DS.space.l, 0)
    section.count = DS:Text(section, "caption", ns.Locale.count(#group.raids, "%d raid", "%d raids"))
    section.count:SetPoint("LEFT", section.title, "RIGHT", DS.space.l, 0)
    section.names = DS:Text(section, "small", "")
    DS:SetTextColor(section.names, "textMuted")
    section.names:SetPoint("LEFT", section.count, "RIGHT", DS.space.l, 0)
    section.status = DS:Text(section, "smallBold", "")
    section.status:SetPoint("RIGHT", -DS.space.xl, 0)
    section.size, section.raids = group.size, group.raids
    section:SetScript("OnClick", toggle)
    return section
end

-- The chosen raid's row is folded open unless the player folded it.
local function unfolded(id)
    return id ~= nil and id == W.chosenRaid() and not ns.charDb.raidFolded
end

local function onFold(self)
    local id = self:GetParent().id
    if id == W.chosenRaid() then
        ns.charDb.raidFolded = not ns.charDb.raidFolded or nil
        ns.Window.refresh()
    else
        choose(id)
    end
end

-- The row's picture over its whole height, folded open or not.
local function coverArt(row, height)
    if not row.art or row.artHeight == height then
        return
    end
    row.artHeight = height
    local file, crop = Raids.art(row.id, ROW_W / height)
    row.art:CoverFile(file, crop, ROW_W - 2, height - 2)
end

local function buildRow(raid)
    local DS = ns.DS
    local row = CreateFrame("Button", nil, W.content)
    row:SetSize(ROW_W, ROW_H)
    row.id = raid.id
    -- The card behind the row grows round what the row folds open; the
    -- row itself stays the line that chooses the raid.
    row.card = CreateFrame("Frame", nil, row)
    row.card:SetPoint("TOPLEFT")
    row.card:SetSize(ROW_W, ROW_H)
    row.card:SetFrameLevel(math.max(0, (row:GetFrameLevel() or 1) - 1))
    row.box = DS:Box(row.card, "band", "line", "card")
    if Raids.art(raid.id, ROW_W / ROW_H) then
        row.art = DS:CreateRoundedArt(row.card, 1, DS.radius.card - 1, 1)
        coverArt(row, ROW_H)
        row.art:SetShown(true)
    end
    DS:Hover(row, "faint", "card")
    row.fold = CreateFrame("Button", nil, row)
    row.fold:SetSize(FOLD_BOX, FOLD_BOX)
    row.fold:SetPoint("RIGHT", -DS.space.l, 0)
    DS:Box(row.fold, "field", "line", "medium")
    DS:Hover(row.fold, "control", "medium")
    row.fold.arrow = row.fold:CreateTexture(nil, "ARTWORK")
    row.fold.arrow:SetPoint("CENTER")
    row.fold.arrow:SetSize(13, 13)
    row.fold.arrow:SetVertexColor(DS:Color("text"))
    row.fold.iconLabel = "Raid details"
    row.fold:SetScript("OnClick", onFold)
    Widgets.tooltip(row.fold, "Raid details", "Show or hide this raid's plan, bosses and entrance.")
    row.radio = CreateFrame("Frame", nil, row)
    row.radio:SetSize(RADIO, RADIO)
    row.radio:SetPoint("LEFT", DS.space.xl, 0)
    row.radio.ring = DS:Box(row.radio, "field", "bright", RADIO / 2)
    row.radio.dot = CreateFrame("Frame", nil, row.radio)
    row.radio.dot:SetSize(8, 8)
    row.radio.dot:SetPoint("CENTER")
    DS:Box(row.radio.dot, { "gold", 1 }, "none", 4)
    row.name = DS:Text(row, "cardTitle", "")
    row.name:SetPoint("BOTTOMLEFT", row.radio, "RIGHT", DS.space.xl, 1)
    row.about = DS:Text(row, "small", "")
    row.about:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
    -- From the right, as the design spaces them: who looks (a count of two
    -- digits reaches past the counts' own width), the groups, the lockout.
    row.counts = W.buildRowCounts(row)
    row.counts:SetPoint("RIGHT", row.fold, "LEFT", -DS.space.xl, 0)
    row.groups = DS:Text(row, "smallBold", "")
    row.groups:SetWidth(84)
    row.groups:SetJustifyH("LEFT")
    row.groups:SetPoint("LEFT", row.counts, "LEFT", -100, 0)
    row.lockLabel = DS:Text(row, "small", "")
    row.lockLabel:SetText(L["Lockout"])
    row.lockLabel:SetPoint("LEFT", row.groups, "LEFT", -DS.space.xl - LOCK_W, 0)
    row.lock = DS:Text(row, "smallBold", "")
    row.lock:SetPoint("RIGHT", row.groups, "LEFT", -DS.space.xl, 0)
    row.bar = row:CreateTexture(nil, "ARTWORK")
    row.bar:SetColorTexture(DS:Color("line"))
    row.bar:SetHeight(2)
    row.bar:SetPoint("TOPLEFT", row.lockLabel, "BOTTOMLEFT", 0, -6)
    row.bar:SetWidth(LOCK_W)
    -- The place and bosses end before the lockout, cut short rather than run
    -- into it.
    row.about:SetJustifyH("LEFT")
    row.about:SetWordWrap(false)
    row.about:SetPoint("RIGHT", row.lockLabel, "LEFT", -DS.space.l, 0)
    row.fill = row:CreateTexture(nil, "OVERLAY")
    row.fill:SetColorTexture(DS:Color("gold"))
    row.fill:SetHeight(2)
    row.fill:SetPoint("TOPLEFT", row.bar, "TOPLEFT")
    -- Beside the name, above the edge's own frame (DS:Round, 12 levels up);
    -- an opaque back keeps the art from showing through the pill's tint.
    row.attune = CreateFrame("Frame", nil, row)
    row.attune:SetFrameLevel(row:GetFrameLevel() + 14)
    local pill = DS:CreatePill(row.attune, "Attunement needed", "danger")
    pill:SetPoint("CENTER")
    row.attune:SetSize(pill:GetWidth() or 0, DS.size.pillHeight)
    DS:Box(row.attune, "window", "none", math.floor(DS.size.pillHeight / 2))
    row.attune:SetPoint("LEFT", row.name, "RIGHT", DS.space.l, 0)
    row:SetScript("OnClick", function(self)
        choose(self.id)
    end)
    row:SetScript("OnEnter", function(self)
        if not (GameTooltip and self.attuneTip) then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(Raids.name(self.id), 1, 0.82, 0)
        GameTooltip:AddLine(self.attuneTip, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    return row
end

local function buildBoss(parent)
    local DS = ns.DS
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(BOSS_ROW)
    row.ring = CreateFrame("Frame", nil, row)
    row.ring:SetSize(22, 22)
    row.ring:SetPoint("LEFT", 0, 0)
    DS:Box(row.ring, "field", "strong", 11)
    row.number = DS:Text(row.ring, "tiny", "")
    row.number:SetPoint("CENTER", 0, 0)
    row.name = DS:Text(row, "rowText", "")
    row.name:SetPoint("LEFT", row.ring, "RIGHT", DS.space.m, 0)
    row.line = row:CreateTexture(nil, "ARTWORK")
    row.line:SetColorTexture(DS:Color("line"))
    row.line:SetHeight(1)
    row.line:SetPoint("BOTTOMLEFT")
    row.line:SetPoint("BOTTOMRIGHT", -DS.space.l, 0)
    return row
end

-- WoW's own tooltip of frame.item under the mouse; nameOf: the name to
-- show when WoW can't.
function W.itemTooltip(frame, nameOf)
    frame:EnableMouse(true)
    frame:SetScript("OnEnter", function(self)
        if not (GameTooltip and self.item) then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if not (GameTooltip.SetItemByID and pcall(GameTooltip.SetItemByID, GameTooltip, self.item)) then
            GameTooltip:SetText(nameOf() or "", 1, 0.82, 0)
        end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
end

local function buildKey(parent)
    local DS = ns.DS
    local key = CreateFrame("Frame", nil, parent)
    key:SetHeight(KEY_MIN_H)
    DS:Box(key, "field", "line", "large")
    key.badge = CreateFrame("Frame", nil, key)
    key.badge:SetSize(KEY_BADGE, KEY_BADGE)
    key.badge:SetPoint("LEFT", DS.space.l, 0)
    key.badge.frame = DS:Box(key.badge, "field", "line", "small")
    key.icon = key.badge:CreateTexture(nil, "ARTWORK")
    key.icon:SetPoint("TOPLEFT", 1, -1)
    key.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    key.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    key.state = DS:Text(key, "smallBold", "")
    key.state:SetPoint("RIGHT", -DS.space.xl, 0)
    key.name = DS:Text(key, "smallBold", "")
    key.name:SetPoint("TOPLEFT", key.badge, "RIGHT", DS.space.l, 0)
    key.about = DS:Text(key, "small", "")
    key.about:SetJustifyH("LEFT")
    key.about:SetWordWrap(true)
    W.itemTooltip(key, function()
        return key.name:GetText()
    end)
    return key
end

function W.buildRaids()
    local DS = ns.DS
    ui.raidHeader = DS:CreateSectionHeader(W.content, "Raids", "")
    ui.raidHeader:SetWidth(W.CONTENT)
    ui.raidHeader:SetHeight(23)
    ui.raidHeader.subtitle:SetFontObject(DS:GetFont("caption"))
    ui.raidHeader.subtitle:ClearAllPoints()
    ui.raidHeader.subtitle:SetPoint("LEFT", ui.raidHeader.title, "RIGHT", DS.space.l, 0)
    ui.raidReset = DS:CreatePill(W.content, "", "goldMuted", "soft")
    for i, group in ipairs(Raids.bySize()) do
        sections[i] = buildSection(group)
    end
    for _, raid in ipairs(Raids.list) do
        raidRows[raid.id] = buildRow(raid)
    end
    local detail = W.newRaidPart()
    detail.subtitle = DS:Text(detail, "body", "")
    DS:SetTextColor(detail.subtitle, "textMuted")
    detail.subtitle:SetJustifyH("LEFT")
    detail.subtitle:SetWordWrap(true)
    detail.subtitle:SetPoint("TOPLEFT", DS.space.xl, -DS.space.xl)
    detail.subtitle:SetWidth(ROW_W - 2 * DS.space.xl)
    detail.where = DS:Text(detail, "small", "")
    detail.where:SetJustifyH("LEFT")
    detail.waypoint = DS:CreateButton(detail, "Waypoint", "secondary", nil, DS.size.smallButton)
    detail.waypoint:SetScript("OnClick", function()
        local raid = Raids.get(W.chosenRaid())
        local spot = raid and raid.entrance
        if spot and ns.Entrances.setWaypointAt(spot.map, spot.x, spot.y) then
            ns.Log.info("Waypoint set to the entrance of %s.", Raids.name(raid.id))
        end
    end)
    for i = 1, MAX_BOSSES do
        bosses[i] = buildBoss(detail)
    end
    detail.key = buildKey(detail)
    detail.attune = W.buildAttunement(detail)
    detail.rule = detail:CreateTexture(nil, "ARTWORK")
    detail.rule:SetColorTexture(DS:Color("line"))
    detail.rule:SetHeight(1)
    detail.typicalLabel = DS:Text(detail, "small", "")
    detail.typicalLabel:SetText(L["Typical raid"])
    detail.typical = W.buildRowCounts(detail)
    ui.raidDetail = detail
    ui.raidNote = DS:Text(W.content, "small", "")
    ui.raidNote:SetWidth(W.CONTENT)
    ui.raidNote:SetJustifyH("LEFT")
    ui.raidNote:SetWordWrap(true)
    ui.raidOpensPart = W.newRaidPart()
    ui.raidOpens = DS:Text(ui.raidOpensPart, "body", "")
    ui.raidOpens:SetPoint("TOPLEFT", DS.space.xl, -DS.space.l)
    ui.raidOpens:SetWidth(ROW_W - 2 * DS.space.xl)
    ui.raidOpens:SetJustifyH("LEFT")
    ui.raidOpens:SetWordWrap(true)
    W.buildRaidCompose()
    W.hideRaidWidgets()
end

-- keepPlan: not the leader's plan, which the tab shows again at once (a
-- dropdown of it would close); keepRun: not the raid the player is in.
function W.hideRaidWidgets(keepPlan, keepRun)
    for _, widget in ipairs({ ui.raidHeader, ui.raidReset, ui.raidDetail, ui.raidNote, ui.raidOpensPart }) do
        if widget then
            widget:Hide()
        end
    end
    for _, section in ipairs(sections) do
        section:Hide()
    end
    for _, row in pairs(raidRows) do
        row:Hide()
    end
    if W.hideRaidCompose and not keepPlan then
        W.hideRaidCompose()
    end
    if W.hideRaidRun and not keepRun then
        W.hideRaidRun()
    end
end

-- Whether WoW's Group Finder lists the raid (Forever's own raids open on
-- 2026-12-09; Upper Blackrock Spire it always does); without one, any of the
-- raids WoW lists as raids.
local function listed(id)
    if id then
        return ns.LfgList.raidActivity(id) ~= nil
    end
    for _, raid in ipairs(Raids.list) do
        if not raid.dungeon and ns.LfgList.raidActivity(raid.id) then
            return true
        end
    end
    return false
end

-- The listed groups for the raid with room for the player (leading, with
-- room for anyone: the leader looks for no group), or nil while not known.
local function groupsFor(id)
    if not (ns.RaidFinder.searched(id) and listed(id)) then
        return nil
    end
    if leads(ns.Party.state()) then
        return #ns.RaidFinder.groupsWithRoom(id, "THD")
    end
    return #ns.QueueWindow.groupsNeedingMe({ [id] = true }, "raids")
end

local function paintRow(row, chosen, locked)
    local DS = ns.DS
    local raid = Raids.get(row.id)
    local on = row.id == chosen
    row.box:SetEdge(on and "gold" or "line")
    row.box:SetSurface(on and "open" or "band")
    row.radio.dot:SetShown(on)
    if row.art then
        local light = on and ART_CHOSEN or ART_LIGHT
        row.art:SetVertexColor(light[1], light[2], light[3])
    end
    row.radio.ring:SetEdge(on and "gold" or "bright")
    row:SetEnabled(not locked)
    row:SetAlpha(locked and not on and DS.alpha.lockedText or 1)
    row.name:SetText(Raids.name(raid.id))
    DS:SetTextColor(row.name, on and "gold" or "text")
    row.about:SetText(L[ABOUT[raid.id]] .. " · " .. ns.Locale.count(#raid.bosses, "%d boss", "%d bosses"))
    local lock = ns.RaidFinder.lockout(raid.id)
    local killed, total = lock and lock.killed or 0, lock and lock.total or #raid.bosses
    row.lock:SetText(string.format("%d/%d", killed, total))
    row.fill:SetWidth(math.max(0.01, LOCK_W * (total > 0 and killed / total or 0)))
    -- A raid kept among the dungeons (UBRS) had no lockout in Classic: show
    -- one only once WoW reports it.
    local shown = lock ~= nil or not raid.dungeon
    row.lockLabel:SetShown(shown)
    row.lock:SetShown(shown)
    row.bar:SetShown(shown)
    row.fill:SetShown(shown and killed > 0)
    local groups = groupsFor(raid.id)
    if groups and groups > 0 then
        row.groups:SetText(ns.Locale.count(groups, "%d group", "%d groups"))
        DS:SetTextColor(row.groups, "gold")
    else
        row.groups:SetText("—")
        DS:SetTextColor(row.groups, "textDim")
    end
    W.paintRowCounts(row.counts, groups and ns.QueueWindow.lookingCounts({ [raid.id] = true }, "raids") or nil)
    row.fold.arrow:SetTexture(unfolded(raid.id) and DS.assets.chevronDown or DS.assets.chevronRight)
    local attuned = ns.RaidFinder.attuned(raid.id)
    row.attune:SetShown(not attuned)
    row.attuneTip = not attuned and L["You need the attunement quest done to enter this raid."] or nil
end

local function paintSection(section, open)
    local DS = ns.DS
    section.chevron:SetTexture(open and DS.assets.chevronDown or DS.assets.chevronRight)
    section.chevron:SetVertexColor(DS:Color(open and "text" or "textMuted"))
    local names, groups, known = {}, 0, false
    for i, raid in ipairs(section.raids) do
        names[i] = Raids.name(raid.id)
        local count = groupsFor(raid.id)
        known = known or count ~= nil
        groups = groups + (count or 0)
    end
    section.names:SetText(open and "" or table.concat(names, ", "))
    if groups > 0 then
        section.status:SetText(ns.Locale.count(groups, "%d group looking", "%d groups looking"))
        DS:SetTextColor(section.status, "gold")
    else
        section.status:SetText(L["No groups yet"])
        DS:SetTextColor(section.status, "textDim")
    end
    section.status:SetShown(known or groups > 0)
end

-- The chosen raid's key item: its name, what it does and whether the
-- player has it. Returns the box's height.
local function paintKey(raid, info, top)
    local DS = ns.DS
    local key = ui.raidDetail.key
    key.item = raid.key.item
    key:ClearAllPoints()
    key:SetPoint("TOPLEFT", ui.raidDetail, "TOPLEFT", DS.space.xl, top)
    key:SetWidth(ROW_W - 2 * DS.space.xl)
    key.name:SetText(ns.RaidFinder.keyName(raid.id))
    local color = ns.RaidFinder.itemColor(raid.key.item, raid.key.quality)
    DS:SetTextColor(key.name, color)
    key.badge.frame:SetEdge({ color, 1 })
    key.icon:SetTexture(ns.RaidFinder.itemIcon(raid.key.item) or "Interface\\Icons\\INV_Misc_QuestionMark")
    local has = ns.RaidFinder.hasKey(raid.id)
    key.state:SetText(has == nil and "" or (has and "1/1" or "0/1"))
    DS:SetTextColor(key.state, has and "successText" or "dangerText")
    key.about:SetText(info.key and L[info.key] or "")
    key.about:ClearAllPoints()
    key.about:SetPoint("TOPLEFT", key.name, "BOTTOMLEFT", 0, -3)
    key.about:SetPoint("RIGHT", key.state, "LEFT", -DS.space.l, 0)
    local text = (tonumber(key.name:GetStringHeight()) or 12) + 3 + (tonumber(key.about:GetStringHeight()) or 12)
    local height = math.max(KEY_MIN_H, math.ceil(text) + 2 * DS.space.l)
    key.name:ClearAllPoints()
    key.name:SetPoint("TOPLEFT", key, "TOPLEFT", DS.space.l + KEY_BADGE + DS.space.l, -(height - text) / 2)
    key:SetHeight(height)
    key:Show()
    return height
end

-- The chosen raid's bosses in three columns, its key item, then a line with
-- the raid group it usually takes and the way in. Returns the box's height.
-- While the player still needs the chosen raid's attunement, its row
-- folds open to that alone, joining or leading.
function W.raidAttuning(raid)
    return raid.attunement ~= nil and not ns.RaidFinder.attuned(raid.id)
end

local function paintDetail(raid)
    local DS = ns.DS
    local detail = ui.raidDetail
    local info = INFO[raid.id] or {}
    local item = ns.RaidFinder.keyName(raid.id)
        or (raid.attunement and ns.RaidFinder.itemName(raid.attunement.item, raid.attunement.itemName)) or ""
    detail.subtitle:SetText(info.note and string.format(L[info.note], item)
        or string.format(L["%d players · level %d"], raid.size, raid.level))
    local attuning = W.raidAttuning(raid)
    for _, part in ipairs({ detail.subtitle, detail.rule, detail.where }) do
        part:SetShown(not attuning)
    end
    local columnWidth = math.floor((ROW_W - 2 * DS.space.xl) / BOSS_COLUMNS)
    local top = -DS.space.xl - math.ceil(tonumber(detail.subtitle:GetStringHeight()) or 14) - DS.space.l
    local rows = attuning and 0 or math.ceil(#raid.bosses / BOSS_COLUMNS)
    for i, row in ipairs(bosses) do
        local name = not attuning and raid.bosses[i] or nil
        row:SetShown(name ~= nil)
        if name then
            local column, line = (i - 1) % BOSS_COLUMNS, math.floor((i - 1) / BOSS_COLUMNS)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", detail, "TOPLEFT", DS.space.xl + column * columnWidth, top - line * BOSS_ROW)
            row:SetWidth(columnWidth)
            row.number:SetText(tostring(i))
            row.name:SetText(name)
            row.line:SetShown(line < rows - 1)
        end
    end
    local bottom = top - rows * BOSS_ROW - DS.space.l
    detail.attune:SetShown(attuning)
    if attuning then
        for _, part in ipairs({ detail.key, detail.typicalLabel, detail.typical, detail.waypoint }) do
            part:Hide()
        end
        detail.attune:ClearAllPoints()
        detail.attune:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, 0)
        return (W.paintAttunement(detail.attune, raid, ROW_W) or 0) + DS.space.l
    end
    detail.key:SetShown(raid.key ~= nil)
    if raid.key then
        bottom = bottom - paintKey(raid, info, bottom) - DS.space.l
    end
    detail.rule:ClearAllPoints()
    detail.rule:SetPoint("TOPLEFT", detail, "TOPLEFT", DS.space.xl, bottom)
    detail.rule:SetPoint("RIGHT", detail, "RIGHT", -DS.space.xl, 0)
    local middle = bottom - 24
    detail.typicalLabel:SetShown(raid.typical ~= nil)
    detail.typical:SetShown(raid.typical ~= nil)
    if raid.typical then
        detail.typicalLabel:ClearAllPoints()
        detail.typicalLabel:SetPoint("LEFT", detail, "TOPLEFT", DS.space.xl, middle)
        W.paintRowCounts(detail.typical, raid.typical)
        detail.typical:ClearAllPoints()
        detail.typical:SetPoint("LEFT", detail.typicalLabel, "RIGHT", DS.space.l, 0)
    end
    detail.waypoint:SetShown(raid.entrance ~= nil)
    detail.waypoint:ClearAllPoints()
    detail.waypoint:SetPoint("RIGHT", detail, "TOPRIGHT", -DS.space.xl, middle)
    detail.where:ClearAllPoints()
    if raid.typical then
        detail.where:SetPoint("LEFT", detail.typical, "RIGHT", DS.space.ml, 0)
    else
        detail.where:SetPoint("LEFT", detail, "TOPLEFT", DS.space.xl, middle)
    end
    detail.where:SetPoint("RIGHT", detail, "RIGHT", -DS.space.xl - (raid.entrance and 110 or 0), 0)
    detail.where:SetWordWrap(true)
    if info.doors then
        detail.where:SetText(L[info.doors])
    elseif raid.entrance then
        detail.where:SetText(string.format(L["Entrance: %s"], L[ABOUT[raid.id]]))
    else
        detail.where:SetText(L["Entrance not known yet; it follows once the raid is open."])
    end
    return -middle + 24
end

-- A part of the folded-open row: no box of its own, a line on top.
function W.newRaidPart()
    local DS = ns.DS
    local part = CreateFrame("Frame", nil, W.content)
    part:SetWidth(ROW_W)
    part:SetFrameLevel((W.content:GetFrameLevel() or 0) + 20)
    part.topLine = part:CreateTexture(nil, "ARTWORK")
    part.topLine:SetColorTexture(DS:Color("line"))
    part.topLine:SetHeight(1)
    part.topLine:SetPoint("TOPLEFT", DS.space.xl, 0)
    part.topLine:SetPoint("TOPRIGHT", -DS.space.xl, 0)
    return part
end

-- What the chosen raid's row folds open, from y down: the note that it opens
-- on 9 December, leading the raid's plan and loot rules, then its details.
-- Returns the height.
local function layoutParts(y, raid, leading)
    local DS = ns.DS
    local top = y
    local x = W.PAD + ROW_INSET
    local attuning = W.raidAttuning(raid)
    -- Forever's own raids open on 2026-12-09; WoW's Group Finder lists them
    -- from then.
    if not listed(raid.id) and not attuning then
        ui.raidOpens:SetText(L["This raid opens on 9 December. Find group works once WoW's Group Finder lists it."])
        local height = math.ceil(tonumber(ui.raidOpens:GetStringHeight()) or 14) + 2 * DS.space.l
        ui.raidOpensPart:SetHeight(height)
        W.place(ui.raidOpensPart, x, y)
        ui.raidOpensPart:Show()
        y = y - height
    end
    if leading and not attuning then
        y = W.layoutRaidCompose(y, raid.id, x)
    else
        W.hideRaidCompose()
    end
    local height = paintDetail(raid)
    ui.raidDetail:SetHeight(height)
    W.place(ui.raidDetail, x, y)
    ui.raidDetail:Show()
    return top - (y - height)
end

local function layout(y, state)
    local DS = ns.DS
    W.hideRaidWidgets(true)
    W.hideCompose()
    W.hideHeaderLooking()
    W.hideBgCompose()
    W.hideLevels()
    W.listScroll:Hide()
    local locked = W.locked("raids")
    W.refreshRoles(locked)
    W.layoutChoices(y, true)
    ui.raidHeader.subtitle:SetText(string.format(L["Level %d · pick one raid"], Raids.list[1].level))
    ui.raidHeader:Show()
    W.place(ui.raidHeader, W.PAD, y - 2)
    ui.raidReset:SetText(L["Weekly reset · Wed"])
    ui.raidReset:ClearAllPoints()
    ui.raidReset:SetPoint("TOPRIGHT", W.content, "TOPRIGHT", W.RIGHT_OFFSET, y + 1)
    ui.raidReset:Show()
    y = y - 40
    local note
    local leading = leads(state)
    local chosen = W.chosenRaid()
    if state ~= "solo" and not looking() and not leading then
        note = L["Joining a raid is for a player on their own for now; leave your group first."]
    end
    if note then
        ui.raidNote:SetText(note)
        W.place(ui.raidNote, W.PAD, y)
        ui.raidNote:Show()
        y = y - math.max(26, (tonumber(ui.raidNote:GetStringHeight()) or 14) + 12)
    end
    y = y - 12
    local open = openSize()
    local raid = Raids.get(ns.RaidFinder.raid() or chosen)
    local shownIn
    for _, section in ipairs(sections) do
        local isOpen = section.size == open
        paintSection(section, isOpen)
        W.place(section, W.PAD, y)
        section:Show()
        y = y - SECTION_H - SECTION_GAP
        for _, entry in ipairs(section.raids) do
            local row = raidRows[entry.id]
            row:SetShown(isOpen)
            if isOpen then
                paintRow(row, chosen, locked)
                W.place(row, W.PAD + ROW_INSET, y)
                local height = ROW_H
                if raid and raid.id == entry.id and unfolded(entry.id) then
                    shownIn = row
                    height = height + layoutParts(y - ROW_H, raid, leading)
                end
                row.card:SetHeight(height)
                coverArt(row, height)
                y = y - height - SECTION_GAP
            end
        end
    end
    if not shownIn then
        W.hideRaidCompose()
    end
    return y - DS.space.l + SECTION_GAP
end

-- "Find group" on this tab: joining the chosen raid through WoW's Group
-- Finder; while it looks, the button stops it.
function W.onRaidJoinClicked()
    if looking() then
        ns.RaidFinder.stop()
        W.setHint("")
        ns.Window.refresh()
        return
    end
    local roles, raid = W.selectedRoles(), W.chosenRaid()
    if not roles or not raid then
        W.setHint("Choose a role and a raid.")
        return
    end
    local ok, err = ns.RaidFinder.start({ raid = raid, roles = roles, lead = leads(ns.Party.state()) })
    W.setHint(ok and "" or string.format(L["Could not start: %s"], L[tostring(err)]))
    ns.Window.refresh()
end

function W.refreshRaidsTab(y, state)
    if ns.RaidRun.showing() then
        return W.layoutRaidRun(y)
    end
    y = layout(y, state)
    local DS = ns.DS
    local active = looking()
    local raid = W.chosenRaid()
    local roles = W.selectedRoles()
    local leading = leads(state)
    local ready = roles ~= nil and raid ~= nil and listed(raid) and (state == "solo" or leading)
    ui.join:SetText(L[active and "Stop searching" or (leading and "Create group" or "Find group")])
    ui.join:SetQuiet(active)
    ui.join:SetShown(active or state == "solo" or leading)
    Widgets.setEnabled(ui.join, active or ready)
    local shownRaid = ns.RaidFinder.raid() or raid
    local summary
    if shownRaid and roles then
        summary = table.concat({ Widgets.describeRoles(roles), Raids.name(shownRaid),
            L[leading and "Leading" or "Joining"] }, "  ·  ")
    end
    ui.joinSummary:SetText(W.goldRoles(summary or ""))
    ui.joinSummary:SetShown(summary ~= nil)
    local groups = 0
    if shownRaid and roles and listed(shownRaid) then
        groups = #ns.QueueWindow.groupsNeedingMe({ [shownRaid] = true }, "raids")
    end
    local found = active and ns.RaidFinder.summary()
    if found and found.lead then
        ui.ready:SetText(string.format(L["%d of %d players in your raid"], found.members, found.size)
            .. (found.invited > 0 and "  ·  " .. ns.Locale.count(found.invited, "%d invited", "%d invited") or ""))
        DS:SetTextColor(ui.ready, "successText")
    elseif active then
        ui.ready:SetText(found and found.asked > 0 and L["Asked a raid leader to invite you; waiting for an answer."]
            or ns.Locale.count(groups, "%d raid group has room for you", "%d raid groups have room for you"))
        DS:SetTextColor(ui.ready, "successText")
    elseif groups > 0 and not leading then
        ui.ready:SetText(ns.Locale.count(groups, "%d raid group has room for you", "%d raid groups have room for you"))
        DS:SetTextColor(ui.ready, "goldSoft")
    else
        ui.ready:SetText(L["Choose a role and a raid."])
        DS:SetTextColor(ui.ready, "textMuted")
    end
    ui.ready:SetShown((active or (groups > 0 and not leading) or not (roles and raid))
        and (ui.hint:GetText() or "") == "")
    return y
end
