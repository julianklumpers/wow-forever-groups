local _, ns = ...

local L = ns.L

local WhatsNew = {}

-- This version's top changes, in English: a title and a line each (up to
-- three new, three improved and three fixed). covers: the versions whose
-- points it counts; most players skip versions, so a small one keeps the
-- highlights of the ones before it. A test checks that version is the .toc's
-- and changes the number of points in those RELEASES.md sections, so a
-- release can't go out with last version's.
WhatsNew.NOTES = {
    version = "0.39.0",
    covers = { "0.39.0", "0.38.3", "0.38.2", "0.38.1", "0.38.0" },
    date = "December 24, 2026",
    changes = 15,
    new = {
        { "Nearby only", "Leading a dungeon group, tick it next to Limit levels to invite only players in the "
            .. "dungeon's zone or a zone next to it." },
        { "Item levels", "See the item level of everyone in your party and raid, and the raid's average. Leading "
            .. "a raid, the planner shows who joined on their spot." },
        { "LookingForGroup chat", "Groups and players posting in WoW's LookingForGroup channel show in Who is "
            .. "looking, and joining asks groups whose post wants your role. Your chat stays clean." },
    },
    improved = {
        { "Who declined", "While your group fills, Who is looking shows who declined your invite or didn't "
            .. "answer it. A new group starts with a clean slate." },
        { "Joining a group", "Forever Groups looks for an existing group for 1 minute with every role before it "
            .. "starts its own." },
        { "Waypoints only when you want them", "A complete group no longer replaces your waypoint, and nobody is "
            .. "asked to share the entrance in party chat. Click Waypoint to entrance when you want it." },
    },
    fixed = {
        { "Tanks stay tanks", "When someone leaves, your tank is no longer turned into a DPS while Forever Groups "
            .. "invites another tank." },
        { "The Stockade for the Alliance", "It shows its levels and finds groups in WoW's Group Finder, like "
            .. "every other dungeon." },
        { "Notes stay", "A group's or player's note in Who is looking no longer disappears when the list "
            .. "refreshes by itself." },
    },
}

local URL = "https://www.curseforge.com/wow/addons/forever-groups/files"
local SHOW_DELAY = 6

local WIDTH, HEIGHT = 460, 560
-- Room on the right for the scroll bar, so the cards end before it.
local SCROLLBAR = 16
local PAD, HEADER, FOOTER = 18, 74, 62
local LOGO = 48
local CARD_GAP, CARD_PAD, ITEM_GAP = 8, 12, 14

local frame
local ui = {}
local pending = false

local function section(parent, text, color, y)
    local DS = ns.DS
    local pill = DS:CreatePill(parent, nil, color, "tag")
    pill.border:SetEdge({ color, 0.6 })
    pill:SetText(ns.Locale.upper(text))
    pill:SetPoint("TOPLEFT", PAD, -y)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(DS:Color("line"))
    line:SetHeight(1)
    line:SetPoint("LEFT", pill, "RIGHT", 8, 0)
    line:SetPoint("RIGHT", parent, "RIGHT", -PAD, 0)
    return y + DS.size.pillHeight + 10
end

-- A title in bold and a muted line under it; returns its height.
local function item(parent, entry, x, y, width, diamondColor)
    local DS = ns.DS
    local diamond = DS:Diamond(parent, 8)
    if diamondColor then
        DS:PaintGradient(diamond, "VERTICAL", diamondColor, 0.7, diamondColor, 1)
    end
    diamond:SetPoint("TOPLEFT", parent, "TOPLEFT", x + 2, -(y + 5))
    local title = DS:Text(parent, "rowName", entry[1])
    title:SetPoint("TOPLEFT", parent, "TOPLEFT", x + 22, -y)
    title:SetWidth(width - 22)
    title:SetJustifyH("LEFT")
    local text = DS:Text(parent, "small", entry[2])
    text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    text:SetWidth(width - 22)
    text:SetJustifyH("LEFT")
    text:SetWordWrap(true)
    return 18 + 4 + math.ceil(text:GetStringHeight() or 15)
end

local function buildContent(content, width)
    local DS = ns.DS
    local notes = WhatsNew.NOTES
    local y = 16
    if #notes.new > 0 then
        y = section(content, L["New"], "gold", y)
    end
    for _, entry in ipairs(notes.new) do
        local card = CreateFrame("Frame", nil, content)
        card:SetPoint("TOPLEFT", PAD, -y)
        card:SetWidth(width - 2 * PAD)
        DS:Box(card, "card", "line", "large")
        local height = item(card, entry, CARD_PAD, CARD_PAD, width - 2 * PAD - 2 * CARD_PAD)
        card:SetHeight(height + 2 * CARD_PAD)
        y = y + height + 2 * CARD_PAD + CARD_GAP
    end
    -- Improved and Fixed: plain rows with a line between them.
    for _, part in ipairs({ { notes.improved, L["Improved"], "success" }, { notes.fixed, L["Fixed"], "tank" } }) do
        local list, color = part[1] or {}, part[3]
        if #list > 0 then
            y = section(content, part[2], color, y + 8)
            for i, entry in ipairs(list) do
                if i > 1 then
                    local line = content:CreateTexture(nil, "ARTWORK")
                    line:SetColorTexture(DS:Color("line"))
                    line:SetHeight(1)
                    line:SetPoint("TOPLEFT", PAD, -(y - ITEM_GAP / 2))
                    line:SetPoint("TOPRIGHT", content, "TOPLEFT", width - PAD, -(y - ITEM_GAP / 2))
                end
                y = y + item(content, entry, PAD + CARD_PAD, y, width - 2 * PAD - CARD_PAD, color) + ITEM_GAP
            end
        end
    end
    -- WoW can't open a web page: the address in a box to copy.
    local label = DS:Text(content, "label", ns.Locale.upper(L["Full changelog on CurseForge"]))
    label:SetPoint("TOPLEFT", PAD, -(y + 6))
    local box = CreateFrame("EditBox", nil, content)
    box:SetPoint("TOPLEFT", PAD, -(y + 24))
    box:SetSize(width - 2 * PAD, 28)
    box:SetAutoFocus(false)
    DS:Box(box, "field", "line")
    if box.SetTextInsets then
        box:SetTextInsets(10, 10, 0, 0)
    end
    box:SetFontObject(DS:GetFont("small"))
    box:SetText(URL)
    box:SetScript("OnEditFocusGained", function(self)
        self:HighlightText()
    end)
    box:SetScript("OnTextChanged", function(self, user)
        if user then
            self:SetText(URL)
            self:HighlightText()
        end
    end)
    box:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    ui.link = box
    local hint = DS:Text(content, "small", L["Click it and press Ctrl+C to copy."])
    DS:SetTextColor(hint, "textDim")
    hint:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -6)
    local height = y + 24 + 28 + 30
    content:SetSize(width, height)
    return height
end

local function build()
    local DS = ns.DS
    local notes = WhatsNew.NOTES
    frame = CreateFrame("Frame", "ForeverGroupsWhatsNewFrame", UIParent)
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetPoint("CENTER", 0, 40)
    frame.box = DS:Box(frame, "window", "border", "card")
    if type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, "ForeverGroupsWhatsNewFrame")
    end
    local ring = frame:CreateTexture(nil, "ARTWORK")
    ring:SetTexture(DS.assets.circleRing)
    ring:SetVertexColor(DS:Color("gold", 0.8))
    ring:SetSize(LOGO, LOGO)
    ring:SetPoint("TOPLEFT", PAD, -14)
    local logo = ns.Widgets.roundIcon(frame, ns.Widgets.ICON, LOGO - 4)
    logo:SetPoint("CENTER", ring, "CENTER", 0, 0)
    ui.kicker = DS:Text(frame, "label", ns.Locale.upper(L["What's new"]))
    ui.kicker:SetPoint("TOPLEFT", PAD + LOGO + 16, -17)
    ui.title = DS:Text(frame, "windowTitle", "Forever Groups " .. notes.version)
    ui.title:SetPoint("TOPLEFT", ui.kicker, "BOTTOMLEFT", 0, -4)
    ui.date = DS:Text(frame, "small", notes.date .. "  ·  " .. string.format(L["%d changes"], notes.changes))
    ui.date:SetPoint("TOPLEFT", ui.title, "BOTTOMLEFT", 0, -4)
    ui.close = DS:CreateCloseButton(frame, function()
        frame:Hide()
    end)
    ui.close:SetSize(26, 26)
    ui.close:SetPoint("TOPRIGHT", -12, -12)
    local top = DS:Divider(frame, "gold")
    top:SetPoint("TOPLEFT", 1, -HEADER)
    top:SetPoint("TOPRIGHT", -1, -HEADER)
    local scroll = DS:CreateScrollArea(frame)
    scroll:SetPoint("TOPLEFT", 1, -(HEADER + 1))
    scroll:SetPoint("BOTTOMRIGHT", -1, FOOTER)
    scroll:SetContentHeight(buildContent(scroll.content, WIDTH - 2 - SCROLLBAR))
    local bottom = DS:Divider(frame)
    bottom:SetPoint("BOTTOMLEFT", 1, FOOTER)
    bottom:SetPoint("BOTTOMRIGHT", -1, FOOTER)
    ui.once = DS:Text(frame, "small", string.format(L["Shown once per update  ·  %s to open it again"],
        DS:Colored("gold", "/fg changelog")))
    DS:SetTextColor(ui.once, "textDim")
    ui.once:SetPoint("BOTTOMLEFT", PAD, 23)
    ui.ok = DS:CreateButton(frame, nil, "primary", 96, 32)
    ui.ok:SetText(L["Got it"])
    ui.ok:SetPoint("BOTTOMRIGHT", -PAD, 15)
    ui.ok:SetScript("OnClick", function()
        frame:Hide()
    end)
    frame:Hide()
end

function WhatsNew.show()
    if not frame then
        build()
    end
    local W = ns.WindowParts
    frame:SetScale(W.frame and W.frame:GetScale() or W.windowSize())
    frame:Show()
    if ns.db then
        ns.db.whatsNewSeen = WhatsNew.NOTES.version
    end
end

function WhatsNew.isShown()
    return frame ~= nil and frame:IsShown()
end

-- A new player has nothing to compare with (the demo welcomes them): this
-- version counts as seen.
function WhatsNew.loaded(fresh)
    if fresh then
        ns.db.whatsNewSeen = WhatsNew.NOTES.version
    end
end

local function due()
    return ns.db and ns.db.whatsNewSeen ~= WhatsNew.NOTES.version and ns.Version.mine() == WhatsNew.NOTES.version
end

local function tryShow()
    pending = false
    if not due() then
        return
    end
    if InCombatLockdown() or (ns.Demo and ns.Demo.isOn()) or (ns.Popup and ns.Popup.isShown()) then
        pending = true
        C_Timer.After(SHOW_DELAY, tryShow)
        return
    end
    WhatsNew.show()
end

-- Once per new version, a few seconds after logging in, when nothing else
-- asks for the player's attention.
function WhatsNew.atLogin()
    if due() and not pending then
        pending = true
        C_Timer.After(SHOW_DELAY, tryShow)
    end
end

ns.WhatsNew = WhatsNew
