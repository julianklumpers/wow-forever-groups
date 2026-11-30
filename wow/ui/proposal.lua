local _, ns = ...

local L = ns.L

local Widgets = ns.Widgets

local Popup = {}

local frame
local ui = {}
local rows = {}
local current
local currentEngine
local endTime

local function statusOf(answer)
    if answer == "Y" then
        return "yes"
    elseif answer == "N" or answer == "C" then
        return "no"
    end
    return "waiting"
end

local function myAnswer(view)
    for _, member in ipairs(view.members) do
        if member.owner == ns.selfName then
            return member.answer
        end
    end
end

-- The design's popup: the dungeon's picture as a banner (round at the top)
-- with "Group found", the playstyle, the dungeon's name, its levels and
-- your role; a row per place (round portrait with the role on it, crown,
-- class icon and name, spec and class, the answer in a circle on the
-- right); who accepted and the time left, then Decline and Accept.
local WIDTH = 336
local BANNER_HEIGHT, PLAIN_HEIGHT = 136, 96
local BANNER_PAD = 12
local ROW_GAP_TOP, ROW_HEIGHT, ROW_INSET = 5, 44, 8
local PORTRAIT, PORTRAIT_LEFT, RING, BADGE = 34, 8, 2, 14
local RING_DIM = 0.55
local TEXT_LEFT = 52
local ICON, CROWN, ICON_GAP = 15, 12, 4
local STATUS, STATUS_RIGHT = 20, 10
local SIDE = 16
local SEGMENT_GAP, SEGMENT_HEIGHT, TIME_HEIGHT = 4, 3, 2
local BUTTON_HEIGHT, BUTTON_GAP, BOTTOM = 32, 8, 14
local ROLE_ORDER = { T = 1, H = 2, D = 3 }
local LOOKS = {
    yes = { ring = "success", fill = "success" },
    no = { ring = "danger", fill = "danger" },
    waiting = { fill = "gold" },
}

-- Tank, healer, then DPS; within a role the order of the proposal.
local function ordered(members)
    local list = {}
    for i, member in ipairs(members) do
        list[i] = { member = member, index = i }
    end
    table.sort(list, function(a, b)
        local ra, rb = ROLE_ORDER[a.member.role] or 4, ROLE_ORDER[b.member.role] or 4
        if ra ~= rb then
            return ra < rb
        end
        if (a.member.open or false) ~= (b.member.open or false) then
            return not a.member.open
        end
        return a.index < b.index
    end)
    for i, item in ipairs(list) do
        list[i] = item.member
    end
    return list
end

local function classOf(member)
    if member.name == ns.selfName then
        return ns.Party.playerClass()
    end
    return (ns.Specs.decode(member.spec))
end

-- "Restoration Druid": the spec in the text's colour, the class muted.
local function specText(label)
    local DS = ns.DS
    local spec, class = string.match(label, "^(.*) (%S+)$")
    if not spec then
        return DS:Colored("textMuted", label)
    end
    return DS:Colored("text", spec) .. " " .. DS:Colored("textMuted", class)
end

local function paintPortrait(row, member, class, role)
    local DS = ns.DS
    local portrait = row.portrait
    Widgets.setRoleIcon(portrait.badge, role)
    portrait.badge:SetAlpha(member and 1 or 0.5)
    portrait.ring:SetShown(member ~= nil)
    portrait.edge:SetShown(member ~= nil)
    portrait.vignette:SetShown(member ~= nil)
    portrait.dashed:SetShown(member == nil)
    if not member then
        Widgets.hideArt(portrait)
        return
    end
    -- The class colour, darker at the bottom, as the party's places; the
    -- circle texture stays (a colour texture would make it square).
    local r, g, b = DS:ClassColor(class)
    portrait.ring:SetVertexColor(1, 1, 1, 1)
    if not (CreateColor and portrait.ring.SetGradient and pcall(portrait.ring.SetGradient, portrait.ring, "VERTICAL",
        CreateColor(r * RING_DIM, g * RING_DIM, b * RING_DIM, 1), CreateColor(r, g, b, 1))) then
        portrait.ring:SetVertexColor(r, g, b, 1)
    end
    local token, index = ns.Specs.decode(member.spec or (member.name == ns.selfName and ns.Spec.code()) or nil)
    Widgets.paintArt(portrait, { name = member.name, classToken = class, role = role,
        specIndex = token == class and index or nil }, PORTRAIT, PORTRAIT)
end

local function paintStatus(row, state)
    local DS = ns.DS
    local look = LOOKS[state]
    local status = row.status
    status.fill:SetVertexColor(DS:Color(look.fill, state == "waiting" and 0.16 or 0.12))
    status.ring:SetShown(look.ring ~= nil)
    if look.ring then
        status.ring:SetVertexColor(DS:Color(look.ring, 0.75))
    end
    status.check:SetShown(state == "yes")
    status.check:SetVertexColor(DS:Color("success"))
    status.cross:SetShown(state == "no")
    status.cross:SetVertexColor(DS:Color("dangerText"))
    status.mark:SetShown(state == "waiting")
end

-- The crown, the class icon and the name side by side.
local function placeName(row, crown, class)
    local x = TEXT_LEFT
    row.crown:SetShown(crown)
    if crown then
        row.crown:ClearAllPoints()
        row.crown:SetPoint("LEFT", row, "LEFT", x, 8)
        x = x + CROWN + ICON_GAP
    end
    row.classIcon:SetShown(class ~= nil)
    if class then
        row.classIcon:SetClass(class)
        row.classIcon:ClearAllPoints()
        row.classIcon:SetPoint("LEFT", row, "LEFT", x, 8)
        x = x + ICON + ICON_GAP
    end
    row.name:ClearAllPoints()
    row.name:SetPoint("LEFT", row, "LEFT", x, 8)
end

-- A place the leader fills from WoW's Group Finder after everyone accepted.
local function paintOpenRow(row, role)
    local DS = ns.DS
    row.openRole = role
    paintPortrait(row, nil, nil, role)
    row.name:SetText(L["Open"])
    DS:SetTextColor(row.name, "textMuted")
    row.detail:SetText(DS:Colored("textDim", L["from the Group Finder"]))
    placeName(row, false, nil)
    row.you:Hide()
    row.status:Hide()
end

local function paintRow(row, member, leader)
    local DS = ns.DS
    local mine = member.name == ns.selfName
    local class = classOf(member)
    row.openRole = nil
    paintPortrait(row, member, class, member.role)
    row.name:SetText(mine and L["You"] or member.name)
    if class then
        row.name:SetTextColor(DS:ClassColor(class))
    else
        DS:SetTextColor(row.name, "text")
    end
    local spec = ns.Spec.labelInRole(member.spec or (mine and ns.Spec.code()) or nil, member.role)
        or (mine and ns.Spec.myLabel(member.role)) or nil
    local detail = spec and specText(spec) or ""
    if member.fake then
        detail = (detail ~= "" and (detail .. DS:Colored("textDim", "  ·  ")) or "") .. DS:Colored("textDim", L["fake"])
    end
    row.detail:SetText(detail)
    placeName(row, member.name == leader, class)
    row.you:SetShown(mine)
    if mine then
        local r, g, b = DS:Color("success")
        if class then
            r, g, b = DS:ClassColor(class)
        end
        row.you.accent:SetColorTexture(r, g, b, 0.9)
        row.you.fill:SetColorTexture(1, 1, 1, 1)
        local painted = CreateColor and row.you.fill.SetGradient and pcall(row.you.fill.SetGradient, row.you.fill,
            "HORIZONTAL", CreateColor(r, g, b, 0.12), CreateColor(r, g, b, 0))
        if not painted then
            row.you.fill:SetColorTexture(r, g, b, 0.06)
        end
    end
    row.status:Show()
    paintStatus(row, statusOf(member.answer))
end

-- The picture with its shade, or none (a questing or battleground group):
-- then the banner is shorter and only the window's own fill shows.
local function paintBanner(view, role)
    local DS = ns.DS
    local art, crop
    if view.queue == nil then
        art, crop = ns.Dungeons.art(view.dungeon)
    end
    local height = art and BANNER_HEIGHT or PLAIN_HEIGHT
    ui.art:SetShown(art ~= nil)
    ui.shade:SetShown(art ~= nil)
    if art then
        ui.art:CoverFile(art, crop, WIDTH - 2, BANNER_HEIGHT - 1)
    end
    ui.line:ClearAllPoints()
    ui.line:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -height)
    ui.line:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -height)
    local styles = ns.Playstyle.describe(view.playstyles)
    ui.style:SetShown(styles ~= nil)
    ui.style:SetText(styles or "")
    ui.dungeon:SetText(ns.Quests.nameOf(view.dungeon))
    local dungeon = view.queue == nil and ns.Dungeons.get(view.dungeon) or nil
    local range = dungeon and dungeon.min and ns.Dungeons.rangeText(dungeon)
    ui.level:SetShown(range ~= nil)
    ui.youPlay:ClearAllPoints()
    if range then
        ui.level:SetText(string.format(L["Lvl %s"], range))
        ui.level:SetStyle(DS:LevelColorName(ns.Party.playerLevel() or 1, dungeon.min, dungeon.max))
        ui.level:ClearAllPoints()
        ui.level:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", BANNER_PAD + 2, -(height - BANNER_PAD))
        ui.youPlay:SetPoint("LEFT", ui.level, "RIGHT", 12, 0)
    else
        ui.youPlay:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", BANNER_PAD + 2, -(height - BANNER_PAD) + 2)
    end
    ui.dungeon:ClearAllPoints()
    ui.dungeon:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", BANNER_PAD + 2, -(height - BANNER_PAD - 26))
    ui.youPlay:SetShown(role ~= nil)
    ui.youIcon:SetShown(role ~= nil)
    ui.youRole:SetShown(role ~= nil)
    if role then
        Widgets.setRoleIcon(ui.youIcon, role)
        ui.youRole:SetText(Widgets.roleName(role))
    end
    return height
end

-- Who answered: a segment per player, green once they accepted.
local function paintSegments(places, top)
    local DS = ns.DS
    local players = {}
    for _, member in ipairs(places) do
        if not member.open then
            players[#players + 1] = member
        end
    end
    local width = (WIDTH - 2 * SIDE - (#players - 1) * SEGMENT_GAP) / math.max(1, #players)
    for i, segment in ipairs(ui.segments) do
        local member = players[i]
        segment:SetShown(member ~= nil)
        if member then
            local state = statusOf(member.answer)
            local color = state == "yes" and "success" or state == "no" and "danger" or "goldMuted"
            segment:SetColorTexture(DS:Color(color, state == "waiting" and 0.35 or 0.85))
            segment:ClearAllPoints()
            segment:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE + (i - 1) * (width + SEGMENT_GAP), -top)
            segment:SetSize(width, SEGMENT_HEIGHT)
        end
    end
end

local function render(view)
    local DS = ns.DS
    local members = view.members
    local role
    local accepted = 0
    for _, member in ipairs(members) do
        if member.name == ns.selfName then
            role = member.role
        end
        if member.answer == "Y" then
            accepted = accepted + 1
        end
    end
    local top = paintBanner(view, role) + ROW_GAP_TOP
    local places = {}
    for i, member in ipairs(members) do
        places[i] = member
    end
    for letter in string.gmatch(view.missing or "", ".") do
        places[#places + 1] = { role = letter, open = true }
    end
    places = ordered(places)
    for i, row in ipairs(rows) do
        local member = places[i]
        if member then
            if member.open then
                paintOpenRow(row, member.role)
            else
                paintRow(row, member, view.leader)
            end
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", ROW_INSET, -top - (i - 1) * ROW_HEIGHT)
            row:Show()
        else
            row:Hide()
        end
    end
    local y = top + math.min(#places, #rows) * ROW_HEIGHT
    ui.count:SetText(DS:Colored("gold", string.format("%d/%d", accepted, #members)) .. " "
        .. DS:Colored("text", (string.gsub(string.format(L["%d/%d accepted"], accepted, #members), "^%d+/%d+%s*", ""))))
    ui.count:ClearAllPoints()
    ui.count:SetPoint("LEFT", frame, "TOPLEFT", SIDE, -(y + 19))
    ui.timer:ClearAllPoints()
    ui.timer:SetPoint("RIGHT", frame, "TOPRIGHT", -SIDE, -(y + 19))
    paintSegments(places, y + 31)
    ui.timeBack:ClearAllPoints()
    ui.timeBack:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDE, -(y + 40))
    ui.timeBack:SetSize(WIDTH - 2 * SIDE, TIME_HEIGHT)
    ui.divider:ClearAllPoints()
    ui.divider:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -(y + 54))
    ui.divider:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -(y + 54))
    local answered = myAnswer(view) == "Y"
    ui.accept:SetShown(not answered)
    ui.decline:SetShown(not answered)
    ui.waiting:SetShown(answered)
    frame:SetHeight(y + 65 + BUTTON_HEIGHT + BOTTOM)
end

local function onUpdate()
    if not endTime then
        return
    end
    local left = math.max(0, endTime - GetTime())
    ui.timer:SetText(string.format("%d s", math.ceil(left)))
    local share = ui.seconds and ui.seconds > 0 and left / ui.seconds or 0
    ui.time:SetWidth(math.max(0.01, (WIDTH - 2 * SIDE) * share))
end

local function buildBanner()
    local DS = ns.DS
    ui.art = DS:CreateRoundedArt(frame, 1, DS.radius.card - 1, 1, { BOTTOMLEFT = true, BOTTOMRIGHT = true })
    -- Dark towards the bottom, where the name and the notes are.
    ui.shade = frame:CreateTexture(nil, "BACKGROUND", nil, 3)
    ui.shade:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -(BANNER_HEIGHT - 90))
    ui.shade:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -1, -BANNER_HEIGHT)
    DS:PaintGradient(ui.shade, "VERTICAL", "black", 0.85, "black", 0)
    ui.line = DS:Divider(frame, "gold")
    ui.found = DS:CreatePill(frame, nil, "success")
    ui.found.border:SetSurface({ "black", 0.55 })
    ui.found.border:SetEdge({ "success", 0.55 })
    ui.found.dot = ui.found:CreateTexture(nil, "OVERLAY")
    ui.found.dot:SetTexture(DS.assets.circleMask)
    ui.found.dot:SetSize(5, 5)
    ui.found.dot:SetPoint("LEFT", 9, 0)
    ui.found.dot:SetVertexColor(DS:Color("success"))
    DS:SetTextColor(ui.found.label, "successText")
    ui.found:SetText(ns.Locale.upper(L["Group found"]))
    ui.found:SetWidth(math.ceil(ui.found.label:GetStringWidth() or 80) + 30)
    ui.found.label:ClearAllPoints()
    ui.found.label:SetPoint("LEFT", ui.found.dot, "RIGHT", 5, 0)
    ui.found:SetPoint("TOPLEFT", BANNER_PAD, -BANNER_PAD)
    ui.style = DS:CreatePill(frame, nil, "text", "tag")
    ui.style:SetPoint("TOPRIGHT", -BANNER_PAD, -BANNER_PAD)
    ui.dungeon = DS:Text(frame, "windowTitle", "")
    ui.dungeon:SetWidth(WIDTH - 2 * BANNER_PAD - 4)
    ui.dungeon:SetWordWrap(false)
    ui.level = DS:CreatePill(frame, nil, "levelOk")
    ui.youPlay = DS:Text(frame, "body", L["You play"])
    ui.youIcon = DS:CreateRoleIcon(frame, "D", 15)
    ui.youIcon:SetPoint("LEFT", ui.youPlay, "RIGHT", 6, 0)
    ui.youRole = DS:Text(frame, "bodyBold", "")
    ui.youRole:SetPoint("LEFT", ui.youIcon, "RIGHT", 4, 0)
end

local function buildPortrait(row)
    local DS = ns.DS
    local portrait = CreateFrame("Frame", nil, row)
    portrait:SetSize(PORTRAIT, PORTRAIT)
    portrait:SetPoint("LEFT", PORTRAIT_LEFT, 0)
    portrait.ring = portrait:CreateTexture(nil, "BACKGROUND", nil, 1)
    portrait.ring:SetAllPoints()
    portrait.ring:SetTexture(DS.assets.circleFill)
    portrait.edge = portrait:CreateTexture(nil, "BACKGROUND", nil, 2)
    portrait.edge:SetPoint("TOPLEFT", RING, -RING)
    portrait.edge:SetPoint("BOTTOMRIGHT", -RING, RING)
    portrait.edge:SetTexture(DS.assets.circleFill)
    portrait.edge:SetVertexColor(0, 0, 0, 0.9)
    portrait.art = portrait:CreateTexture(nil, "BORDER", nil, 0)
    portrait.artInset = RING + 1
    portrait.art:SetPoint("TOPLEFT", portrait.artInset, -portrait.artInset)
    portrait.art:SetPoint("BOTTOMRIGHT", -portrait.artInset, portrait.artInset)
    DS:RoundMask(portrait, portrait.art)
    portrait.shade = portrait:CreateTexture(nil, "BORDER", nil, 1)
    portrait.shade:SetAllPoints(portrait.art)
    portrait.shade:SetColorTexture(0, 0, 0, 0.12)
    DS:RoundMask(portrait, portrait.shade)
    portrait.vignette = portrait:CreateTexture(nil, "BORDER", nil, 2)
    portrait.vignette:SetAllPoints(portrait.art)
    portrait.vignette:SetTexture(DS.assets.portraitVignette)
    portrait.vignette:SetVertexColor(0, 0, 0, 0.5)
    portrait.dashed = portrait:CreateTexture(nil, "ARTWORK")
    portrait.dashed:SetAllPoints()
    portrait.dashed:SetTexture(DS.assets.portraitDashed)
    portrait.dashed:SetVertexColor(DS:Color("border", 0.75))
    local holder = CreateFrame("Frame", nil, portrait)
    holder:SetAllPoints()
    holder:SetFrameLevel((portrait:GetFrameLevel() or 0) + 2)
    portrait.badge = Widgets.roleIcon(holder, "D", BADGE)
    portrait.badge:SetPoint("CENTER", portrait, "BOTTOM", 0, 1)
    row.portrait = portrait
end

local function buildStatus(row)
    local DS = ns.DS
    local status = CreateFrame("Frame", nil, row)
    status:SetSize(STATUS, STATUS)
    status:SetPoint("RIGHT", -STATUS_RIGHT, 0)
    status.fill = status:CreateTexture(nil, "BACKGROUND")
    status.fill:SetAllPoints()
    status.fill:SetTexture(DS.assets.circleFill)
    status.ring = status:CreateTexture(nil, "BORDER")
    status.ring:SetAllPoints()
    status.ring:SetTexture(DS.assets.circleRing)
    status.check = status:CreateTexture(nil, "ARTWORK")
    status.check:SetSize(12, 12)
    status.check:SetPoint("CENTER")
    status.check:SetTexture(DS.assets.checkMark)
    status.cross = status:CreateTexture(nil, "ARTWORK")
    status.cross:SetSize(8, 8)
    status.cross:SetPoint("CENTER")
    status.cross:SetTexture(DS.assets.close)
    status.mark = DS:Text(status, "smallBold", "?")
    status.mark:SetPoint("CENTER", 0, 0)
    DS:SetTextColor(status.mark, "gold")
    row.status = status
end

local function buildRow()
    local DS = ns.DS
    local row = CreateFrame("Frame", nil, frame)
    row:SetSize(WIDTH - 2 * ROW_INSET, ROW_HEIGHT)
    -- Your own row: your class colour along its left edge, fading out.
    -- On the row itself, under its text: a frame of its own would draw over it.
    row.you = { fill = row:CreateTexture(nil, "BACKGROUND", nil, -2) }
    row.you.fill:SetAllPoints()
    row.you.accent = row:CreateTexture(nil, "BACKGROUND", nil, -1)
    function row.you.SetShown(self, on)
        self.fill:SetShown(on)
        self.accent:SetShown(on)
    end
    function row.you.Hide(self)
        self:SetShown(false)
    end
    row.you.accent:SetPoint("TOPLEFT")
    row.you.accent:SetPoint("BOTTOMLEFT")
    row.you.accent:SetWidth(2)
    buildPortrait(row)
    row.crown = row:CreateTexture(nil, "ARTWORK")
    row.crown:SetSize(CROWN, CROWN)
    row.crown:SetTexture(DS.assets.leader)
    row.crown.iconLabel = "Leader"
    row.classIcon = DS:CreateClassIcon(row, "WARRIOR", ICON)
    row.name = DS:Text(row, "rowName", "")
    row.name:SetWordWrap(false)
    row.detail = DS:Text(row, "small", "")
    row.detail:SetPoint("LEFT", row, "LEFT", TEXT_LEFT, -9)
    row.detail:SetWordWrap(false)
    buildStatus(row)
    return row
end

local function buildFooter()
    local DS = ns.DS
    ui.count = DS:Text(frame, "body", "")
    ui.timer = DS:Text(frame, "bodyBold", "")
    DS:SetTextColor(ui.timer, "gold")
    ui.clock = frame:CreateTexture(nil, "ARTWORK")
    ui.clock:SetSize(12, 12)
    ui.clock:SetTexture(DS.assets.clock)
    ui.clock:SetVertexColor(DS:Color("gold"))
    ui.clock:SetPoint("RIGHT", ui.timer, "LEFT", -5, 0)
    ui.segments = {}
    for i = 1, 5 do
        ui.segments[i] = frame:CreateTexture(nil, "ARTWORK")
    end
    ui.timeBack = frame:CreateTexture(nil, "ARTWORK")
    ui.timeBack:SetColorTexture(DS:Color("black", 0.45))
    ui.time = frame:CreateTexture(nil, "ARTWORK", nil, 1)
    ui.time:SetPoint("TOPLEFT", ui.timeBack, "TOPLEFT")
    ui.time:SetHeight(TIME_HEIGHT)
    ui.time:SetColorTexture(DS:Color("gold", 0.9))
    ui.divider = DS:Divider(frame)
    local half = (WIDTH - 2 * SIDE - BUTTON_GAP) / 2
    ui.decline = DS:CreateButton(frame, nil, "secondary", half, BUTTON_HEIGHT)
    ui.decline:SetText(DECLINE or "Decline")
    DS:SetTextColor(ui.decline.label, "text")
    ui.decline:SetPoint("BOTTOMLEFT", SIDE, BOTTOM)
    ui.decline:SetScript("OnClick", function()
        if currentEngine then
            currentEngine:respond(false)
        end
    end)
    ui.accept = DS:CreateButton(frame, nil, "primary", half, BUTTON_HEIGHT)
    ui.accept:SetText(ACCEPT or "Accept")
    ui.accept:SetPoint("BOTTOMRIGHT", -SIDE, BOTTOM)
    ui.accept:SetScript("OnClick", function()
        if currentEngine then
            currentEngine:respond(true)
        end
        if current and current.missing ~= "" and current.leader == ns.selfName then
            ns.LfgList.search()
        end
    end)
    ui.waiting = DS:Text(frame, "bodyBold", L["Accepted. Waiting for the others..."])
    DS:SetTextColor(ui.waiting, "gold")
    ui.waiting:SetPoint("BOTTOM", 0, BOTTOM + 9)
end

local function build()
    local DS = ns.DS
    frame = CreateFrame("Frame", "ForeverGroupsProposalFrame", UIParent)
    frame:SetSize(WIDTH, 472)
    -- Above everything: it waits for an answer.
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetPoint("TOP", 0, -140)
    frame.box = DS:Box(frame, "window", "border", "card")
    buildBanner()
    for i = 1, 5 do
        rows[i] = buildRow()
    end
    buildFooter()
    frame:SetScript("OnUpdate", onUpdate)
    frame:Hide()
end

-- engine: the queue the proposal came from (the dungeon queue when nil).
function Popup.show(view, engine)
    if not frame then
        build()
    end
    ns.Spec.remember(view)
    current = view
    currentEngine = engine or ns.engine
    local seconds = math.max(1, view.deadline - GetServerTime())
    endTime = GetTime() + seconds
    ui.seconds = seconds
    -- As big as the main window: its size (the grip's) and its shrinking to
    -- fit the screen.
    local W = ns.WindowParts
    local main = W.frame
    frame:SetScale(main and main:GetScale() or W.windowSize())
    render(view)
    ns.Window.stepAside()
    frame:Show()
    onUpdate()
    ns.Notify.attention()
end

function Popup.update(view)
    if current and frame and view.key == current.key then
        current = view
        render(view)
    end
end

-- engine: only hide when the popup shows that queue's proposal.
function Popup.hide(engine)
    if engine and currentEngine and engine ~= currentEngine then
        return
    end
    current = nil
    currentEngine = nil
    endTime = nil
    if frame then
        frame:Hide()
    end
    ns.Window.comeBack()
end

function Popup.isShown()
    return frame ~= nil and frame:IsShown()
end

-- The popup, its member rows and its parts, for the demo to point at.
function Popup.parts()
    return frame, rows, ui
end

ns.Popup = Popup
