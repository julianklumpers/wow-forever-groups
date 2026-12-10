local _, ns = ...

local L = ns.L

local W = ns.WindowParts
local ui = W.ui

-- The Raids tab while the player is in the raid (ns.RaidRun.showing), as
-- the design draws it: in the left column the raid's picture with how long
-- it runs and its name, then its bosses (down with the time after the
-- start, the next one marked); in the middle "Your raid" with the raid
-- groups and who is in them; in the footer Ready check and Leave raid. The
-- loot is in the right column (wow/ui/lootpanel.lua).
local ART_H = 150
local BOSS_H = 30
local MAX_BOSSES = 20
local SEGMENT_GAP = 3
local GROUP_HEAD = 38
local MEMBER_H = 30
local GROUP_GAP = 14
local MAX_GROUPS = 8
local ICON = 22

local left = {}
local groups = {}

local function inner()
    return ns.DS.size.columnLeft - 2 * ns.DS.space.xxl
end

local function colored(class, text)
    local r, g, b = ns.DS:ClassColor(class)
    return string.format("|cff%02x%02x%02x%s|r", math.floor(r * 255), math.floor(g * 255), math.floor(b * 255),
        text)
end
W.classColored = colored

local function buildBoss(column)
    local DS = ns.DS
    local row = CreateFrame("Frame", nil, column)
    row:SetSize(inner() + 2 * DS.space.m, BOSS_H)
    row.box = DS:Box(row, "open", "gold", "medium")
    row.badge = CreateFrame("Frame", nil, row)
    row.badge:SetSize(20, 20)
    row.badge:SetPoint("LEFT", DS.space.m, 0)
    row.badge.ring = DS:Box(row.badge, "field", "strong", 10)
    row.number = DS:Text(row.badge, "tiny", "")
    row.number:SetPoint("CENTER")
    row.check = row.badge:CreateTexture(nil, "OVERLAY")
    row.check:SetTexture(DS.assets.checkMark)
    row.check:SetPoint("TOPLEFT", 3, -3)
    row.check:SetPoint("BOTTOMRIGHT", -3, 3)
    row.name = DS:Text(row, "rowText", "")
    row.name:SetPoint("LEFT", row.badge, "RIGHT", DS.space.ml, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.right = DS:Text(row, "smallBold", "")
    row.right:SetPoint("RIGHT", -DS.space.m, 0)
    row.name:SetPoint("RIGHT", row.right, "LEFT", -DS.space.s, 0)
    return row
end

local function buildLeft()
    local DS = ns.DS
    local column = W.left
    left.art = column:CreateTexture(nil, "BACKGROUND", nil, 2)
    left.art:SetPoint("TOPLEFT")
    left.art:SetSize(ns.DS.size.columnLeft, ART_H)
    left.shade = column:CreateTexture(nil, "BACKGROUND", nil, 3)
    left.shade:SetAllPoints(left.art)
    DS:PaintGradient(left.shade, "VERTICAL", "window", 1, "window", 0.1)
    left.dot = column:CreateTexture(nil, "ARTWORK")
    left.dot:SetTexture(DS.assets.circleMask)
    left.dot:SetSize(8, 8)
    left.dot:SetVertexColor(DS:Color("success"))
    left.state = DS:Text(column, "status", "")
    DS:SetTextColor(left.state, "successText")
    left.state:SetPoint("LEFT", left.dot, "RIGHT", 6, 0)
    left.name = DS:Text(column, "windowTitle", "")
    left.name:SetJustifyH("LEFT")
    left.name:SetWidth(inner())
    left.label = DS:CreateFieldLabel(column, "Bosses")
    left.count = DS:Text(column, "smallBold", "")
    left.segments = {}
    left.bosses = {}
    for i = 1, MAX_BOSSES do
        left.bosses[i] = buildBoss(column)
    end
end

local function buildGroup()
    local DS = ns.DS
    local card = CreateFrame("Frame", nil, W.content)
    card.box = DS:Box(card, "row", "line", "card")
    card.title = DS:Text(card, "cardTitle", "")
    DS:SetTextColor(card.title, "goldSoft")
    card.title:SetPoint("TOPLEFT", DS.space.xl, -DS.space.l)
    card.kind = DS:Text(card, "small", "")
    card.kind:SetPoint("LEFT", card.title, "RIGHT", DS.space.m, 0)
    card.level = DS:Text(card, "small", "")
    DS:SetTextColor(card.level, "goldSoft")
    card.level:SetPoint("TOPRIGHT", -DS.space.xl, -DS.space.l - 2)
    card.rule = card:CreateTexture(nil, "ARTWORK")
    card.rule:SetColorTexture(DS:Color("line"))
    card.rule:SetHeight(1)
    card.rule:SetPoint("TOPLEFT", DS.space.xl, -GROUP_HEAD + 4)
    card.rule:SetPoint("TOPRIGHT", -DS.space.xl, -GROUP_HEAD + 4)
    card.rows = {}
    for i = 1, ns.RaidCompose.GROUP do
        local row = CreateFrame("Frame", nil, card)
        row:SetHeight(MEMBER_H)
        row:SetPoint("TOPLEFT", DS.space.l, -GROUP_HEAD - (i - 1) * MEMBER_H)
        row:SetPoint("TOPRIGHT", -DS.space.l, -GROUP_HEAD - (i - 1) * MEMBER_H)
        row.mine = DS:Box(row, "open", "none", "medium")
        row.icon = DS:CreateClassIcon(row, "WARRIOR", ICON)
        row.icon:SetPoint("LEFT", DS.space.xs, 0)
        row.name = DS:Text(row, "rowName", "")
        row.name:SetPoint("LEFT", row.icon, "RIGHT", DS.space.ml, 0)
        row.role = DS:CreateRoleIcon(row, "D", 14)
        row.role:SetPoint("RIGHT", -DS.space.s, 0)
        row.level = DS:Text(row, "smallBold", "")
        DS:SetTextColor(row.level, "textDim")
        row.level:SetPoint("RIGHT", row.role, "LEFT", -DS.space.m, 0)
        row.name:SetPoint("RIGHT", row.level, "LEFT", -DS.space.s, 0)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row:EnableMouse(true)
        row:SetScript("OnEnter", function(self)
            W.memberTooltip(self, self.member)
        end)
        row:SetScript("OnLeave", function()
            if GameTooltip then
                GameTooltip:Hide()
            end
        end)
        card.rows[i] = row
    end
    return card
end

function W.buildRaidRun()
    local DS = ns.DS
    buildLeft()
    ui.runTitle = DS:Text(W.content, "sectionTitle", L["Your raid"])
    ui.runNext = DS:Text(W.content, "small", "")
    ui.runLevel = DS:Text(W.content, "small", "")
    for i = 1, MAX_GROUPS do
        groups[i] = buildGroup()
    end
    ui.readyCheck = DS:CreateButton(W.frame.footer, "Ready check", "secondary")
    ui.readyCheck:SetScript("OnClick", function()
        if type(DoReadyCheck) == "function" then
            DoReadyCheck()
        end
    end)
    DS:Tooltip(ui.readyCheck, "Ready check", "Asks everyone in the raid whether they are ready.")
    ui.readyCheck:Hide()
    ui.leaveRaid = DS:CreateButton(W.frame.footer, "Leave raid", "secondary")
    ui.leaveRaid:SetScript("OnClick", function()
        local leave = (C_PartyInfo and C_PartyInfo.LeaveParty) or _G.LeaveParty
        if type(leave) == "function" then
            leave()
        end
    end)
    ui.leaveRaid:Hide()
    W.hideRaidRun()
end

local function setCharacterShown(shown)
    for _, part in ipairs({ ui.characterIcon, ui.characterName, ui.characterSpec }) do
        if part then
            part:SetShown(shown)
        end
    end
end

function W.hideRaidRun()
    if not left.art then
        return
    end
    for _, part in ipairs({ left.art, left.shade, left.dot, left.state, left.name, left.label, left.count }) do
        part:Hide()
    end
    for _, segment in ipairs(left.segments) do
        segment:Hide()
    end
    for _, row in ipairs(left.bosses) do
        row:Hide()
    end
    for _, card in ipairs(groups) do
        card:Hide()
    end
    for _, part in ipairs({ ui.runTitle, ui.runNext, ui.runLevel, ui.readyCheck, ui.leaveRaid }) do
        part:Hide()
    end
    setCharacterShown(true)
end

local function clock(seconds)
    seconds = math.max(0, math.floor(seconds or 0))
    if seconds >= 3600 then
        return string.format("%d:%02d:%02d", math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60)
    end
    return ns.Widgets.formatTime(seconds)
end
W.raidClock = clock

local function segment(i)
    local DS = ns.DS
    local bar = left.segments[i]
    if not bar then
        bar = W.left:CreateTexture(nil, "ARTWORK")
        bar:SetHeight(4)
        bar:SetTexture(DS.assets.white)
        left.segments[i] = bar
    end
    return bar
end

-- The boss rows: a check for one down (with the time after the start), its
-- number else; the next one in a gold box with "Next".
local function paintBosses(raid, top)
    local DS = ns.DS
    local x = DS.space.xxl
    local kills, unplaced = ns.RaidRun.kills()
    local nextBoss = ns.RaidRun.nextBoss()
    local down = 0
    local rows = {}
    for i, name in ipairs(raid.bosses) do
        local at = kills[i] or kills[tostring(i)]
        down = down + (at and 1 or 0)
        rows[#rows + 1] = { number = i, name = name, at = at, next = i == nextBoss }
    end
    for _, kill in ipairs(unplaced) do
        rows[#rows + 1] = { name = kill.name, at = kill.at }
        down = down + 1
    end
    local total = math.max(#raid.bosses, down)
    left.count:SetText(string.format(L["%d of %d"], math.min(down, total), total))
    left.count:ClearAllPoints()
    left.count:SetPoint("TOPRIGHT", W.left, "TOPRIGHT", -x, top)
    W.placeLeft(left.label, x, top)
    left.label:Show()
    left.count:Show()
    local width = (inner() - (total - 1) * SEGMENT_GAP) / math.max(total, 1)
    for i = 1, math.max(total, #left.segments) do
        local bar = segment(i)
        bar:SetShown(i <= total)
        if i <= total then
            local row = rows[i]
            local color = (row and row.at) and "success" or (row and row.next) and "gold" or "lineStrong"
            bar:SetVertexColor(DS:Color(color))
            bar:SetWidth(math.max(1, width))
            W.placeLeft(bar, x + (i - 1) * (width + SEGMENT_GAP), top - 22)
        end
    end
    local y = top - 40
    for i, row in ipairs(left.bosses) do
        local boss = rows[i]
        row:SetShown(boss ~= nil)
        if boss then
            W.placeLeft(row, x - DS.space.m, y)
            row.box:SetShown(boss.next == true)
            row.check:SetShown(boss.at ~= nil)
            row.number:SetText(boss.at and "" or tostring(boss.number or ""))
            row.badge.ring:SetSurface(boss.at and { "successDeep", 1 } or (boss.next and { "gold", 1 } or "field"))
            row.badge.ring:SetEdge(boss.at and "success" or (boss.next and "gold" or "strong"))
            DS:SetTextColor(row.number, boss.next and "textOnGold" or "goldMuted")
            row.name:SetText(boss.name)
            DS:SetTextColor(row.name, boss.next and "gold" or (boss.at and "textMuted" or "text"))
            if boss.at then
                row.right:SetText(clock(boss.at))
                DS:SetTextColor(row.right, "textMuted")
            elseif boss.next then
                row.right:SetText(L["Next"])
                DS:SetTextColor(row.right, "gold")
            else
                row.right:SetText("")
            end
            y = y - BOSS_H - 2
        end
    end
end

local function paintLeft(raid, run)
    local DS = ns.DS
    local x = DS.space.xxl
    setCharacterShown(false)
    local file, crop = ns.Raids.art(raid.id, ns.DS.size.columnLeft / ART_H)
    left.art:SetShown(file ~= nil)
    left.shade:SetShown(file ~= nil)
    if file then
        left.art:SetTexture(file)
        left.art:SetTexCoord(crop[1], crop[2], crop[3], crop[4])
        left.art:SetVertexColor(0.55, 0.55, 0.55)
    end
    left.dot:Show()
    W.placeLeft(left.dot, x, -ART_H + 52)
    left.state:SetText(ns.Locale.upper(L["In progress"]) .. "  ·  " .. clock(GetServerTime() - run.startedAt))
    left.state:Show()
    left.name:SetText(ns.Raids.name(raid.id))
    W.placeLeft(left.name, x, -ART_H + 38)
    left.name:Show()
    paintBosses(raid, -ART_H - ns.DS.space.xl)
end

-- The raid groups in two columns, as many as the raid has places (or more
-- when WoW put someone further down).
local function paintGroups(raid, y)
    local DS = ns.DS
    local members = ns.RaidRun.members()
    local byGroup, last = {}, math.ceil(raid.size / ns.RaidCompose.GROUP)
    for _, member in ipairs(members) do
        local group = math.max(1, math.min(MAX_GROUPS, member.group or 1))
        byGroup[group] = byGroup[group] or {}
        table.insert(byGroup[group], member)
        last = math.max(last, group)
    end
    local spots = ns.RaidCompose.spots(raid.id)
    local width = math.floor((W.CONTENT - GROUP_GAP) / 2)
    local height = GROUP_HEAD + ns.RaidCompose.GROUP * MEMBER_H + DS.space.l
    for i, card in ipairs(groups) do
        card:SetShown(i <= last)
        if i <= last then
            local column, line = (i - 1) % 2, math.floor((i - 1) / 2)
            card:SetSize(width, height)
            W.place(card, W.PAD + column * (width + GROUP_GAP), y - line * (height + GROUP_GAP))
            card.title:SetText(string.format(L["Group %d"], i))
            local kind = ns.RaidCompose.groupKind(spots, i)
            card.kind:SetText(kind and L[kind] or "")
            local list = byGroup[i] or {}
            local names = {}
            for j, row in ipairs(card.rows) do
                local member = list[j]
                local name = member and (member.self and ns.selfName or member.name)
                local level = name and ns.ItemLevel.of(name)
                row.member = member
                row.icon:SetShown(member ~= nil)
                row.role:SetShown(member ~= nil and member.role ~= nil)
                row.mine:SetShown(member ~= nil and member.self == true)
                row.level:SetText(member and (level and tostring(level) or "–") or "")
                if member then
                    names[#names + 1] = name
                    row.icon:SetClass(member.class or "WARRIOR")
                    row.name:SetText(colored(member.class, member.self and L["You"] or member.name))
                    if member.role then
                        DS:SetRoleIcon(row.role, member.role)
                    end
                else
                    row.name:SetText(DS:Colored("textDim", L["Open"]))
                end
            end
            local average = ns.ItemLevel.average(names)
            card.level:SetText(average and string.format(L["ilvl %d"], average) or "")
        end
    end
    return y - math.ceil(last / 2) * (height + GROUP_GAP)
end

-- The tab while the player is in the raid; returns the new y.
function W.layoutRaidRun(y)
    local DS = ns.DS
    local run, raid = ns.RaidRun.current(), ns.RaidRun.raid()
    W.hideRaidWidgets(false, true)
    W.hideChoices()
    W.hideHeaderLooking()
    W.hideBgCompose()
    W.hideLevels()
    W.listScroll:Hide()
    paintLeft(raid, run)
    ui.runTitle:Show()
    W.place(ui.runTitle, W.PAD, y - 2)
    local nextBoss = ns.RaidRun.nextBoss()
    ui.runNext:SetShown(nextBoss ~= nil)
    if nextBoss then
        ui.runNext:SetText(L["Next pull:"] .. " " .. DS:Colored("gold", raid.bosses[nextBoss]))
        ui.runNext:ClearAllPoints()
        ui.runNext:SetPoint("TOPRIGHT", W.content, "TOPRIGHT", W.RIGHT_OFFSET, y - 4)
    end
    y = paintGroups(raid, y - 40)
    local names = {}
    for _, member in ipairs(ns.RaidRun.members()) do
        names[#names + 1] = member.self and ns.selfName or member.name
    end
    local average, known = ns.ItemLevel.average(names)
    ui.runLevel:SetShown(average ~= nil)
    if average then
        ui.runLevel:SetText(known < #names
            and string.format(L["Average ilvl %d · %d of %d known"], average, known, #names)
            or string.format(L["Average ilvl %d"], average))
        ui.runLevel:ClearAllPoints()
        ui.runLevel:SetPoint("LEFT", ui.runTitle, "RIGHT", DS.space.l, 0)
    end
    ui.join:Hide()
    ui.ready:Hide()
    local leader = UnitIsGroupLeader("player") == true
    local assist = type(UnitIsGroupAssistant) == "function" and UnitIsGroupAssistant("player") == true
    ui.readyCheck:SetShown(leader or assist)
    ui.leaveRaid:Show()
    local count = #ns.RaidRun.members()
    ui.joinSummary:SetText(DS:Colored("successText", L["In raid"]) .. "  ·  " .. ns.Raids.name(raid.id)
        .. "  ·  " .. string.format("%d/%d", count, raid.size))
    ui.joinSummary:Show()
    return y
end
