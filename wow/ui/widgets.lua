local addonName, ns = ...

local Widgets = {}

-- English, for whispers and party messages; Widgets.roleName for the player.
Widgets.ROLE_NAMES = ns.Locale.mark({ T = "Tank", H = "Healer", D = "DPS" })
Widgets.ROLES = { "T", "H", "D" }

function Widgets.roleName(letter)
    return Widgets.ROLE_NAMES[letter] and ns.L[Widgets.ROLE_NAMES[letter]] or nil
end

local function describe(roles, name)
    local names = {}
    for _, role in ipairs(Widgets.ROLES) do
        if roles and string.find(roles, role, 1, true) then
            names[#names + 1] = name(role)
        end
    end
    return table.concat(names, "/")
end

-- "Healer/DPS" in the player's language.
function Widgets.describeRoles(roles)
    return describe(roles, Widgets.roleName)
end

-- "Healer/DPS" in English, for whispers and party messages.
function Widgets.describeRolesEnglish(roles)
    return describe(roles, function(role)
        return Widgets.ROLE_NAMES[role]
    end)
end

-- Adds or removes one role; returns nil when no role is left.
function Widgets.toggleRole(roles, role, on)
    local result = ""
    for _, r in ipairs(Widgets.ROLES) do
        local has = roles ~= nil and string.find(roles, r, 1, true) ~= nil
        if (r == role and on) or (r ~= role and has) then
            result = result .. r
        end
    end
    return result ~= "" and result or nil
end

local ROLE_TEXTURE = "Interface\\LFGFrame\\UI-LFG-ICON-ROLES"
local ROLE_COORDS = {
    T = { 0, 19 / 64, 22 / 64, 41 / 64 },
    H = { 20 / 64, 39 / 64, 1 / 64, 20 / 64 },
    D = { 20 / 64, 39 / 64, 22 / 64, 41 / 64 },
}
-- Role icon styles, best first; "sheet" is the classic round icons file.
Widgets.ROLE_STYLES = {
    { key = "large", label = "Flat", atlas = { T = "groupfinder-icon-role-large-tank",
        H = "groupfinder-icon-role-large-heal", D = "groupfinder-icon-role-large-dps" } },
    { key = "round", label = "Round (atlas)", atlas = { T = "UI-LFG-RoleIcon-Tank", H = "UI-LFG-RoleIcon-Healer",
        D = "UI-LFG-RoleIcon-DPS" } },
    { key = "sheet", label = "Round (classic file)" },
    { key = "tiny", label = "Tiny", atlas = { T = "roleicon-tiny-tank", H = "roleicon-tiny-healer",
        D = "roleicon-tiny-dps" } },
}
local WOW_ROLES = { T = "TANK", H = "HEALER", D = "DAMAGER" }
local shownIcons = setmetatable({}, { __mode = "k" })

local function atlasExists(atlas)
    return C_Texture ~= nil and C_Texture.GetAtlasInfo ~= nil and C_Texture.GetAtlasInfo(atlas) ~= nil
end

Widgets.atlasExists = atlasExists

function Widgets.roleStyleAvailable(style)
    return style.atlas == nil or atlasExists(style.atlas.T)
end

local function currentStyle()
    for _, style in ipairs(Widgets.ROLE_STYLES) do
        if style.key == (ns.db and ns.db.roleIcons) and Widgets.roleStyleAvailable(style) then
            return style
        end
    end
    for _, style in ipairs(Widgets.ROLE_STYLES) do
        if Widgets.roleStyleAvailable(style) then
            return style
        end
    end
end

function Widgets.paintRoleIcon(icon, role, style)
    if style.atlas then
        icon:SetAtlas(style.atlas[role])
        return
    end
    icon:SetTexture(ROLE_TEXTURE)
    if GetTexCoordsForRole then
        icon:SetTexCoord(GetTexCoordsForRole(WOW_ROLES[role]))
    else
        icon:SetTexCoord(unpack(ROLE_COORDS[role]))
    end
end

function Widgets.setRoleIcon(icon, role)
    shownIcons[icon] = role
    Widgets.paintRoleIcon(icon, role, currentStyle())
end

function Widgets.roleStyleKey()
    return currentStyle().key
end

function Widgets.setRoleStyle(key)
    ns.db.roleIcons = key
    for icon, role in pairs(shownIcons) do
        Widgets.paintRoleIcon(icon, role, currentStyle())
    end
end

-- The role icon in the current style as text markup, for menus.
function Widgets.roleMarkup(role, size)
    local style = currentStyle()
    if style.atlas then
        return string.format("|A:%s:%d:%d|a", style.atlas[role], size, size)
    end
    local c = ROLE_COORDS[role]
    if GetTexCoordsForRole then
        c = { GetTexCoordsForRole(WOW_ROLES[role]) }
    end
    return string.format("|T%s:%d:%d:0:0:256:256:%d:%d:%d:%d|t", ROLE_TEXTURE, size, size, math.floor(c[1] * 256),
        math.floor(c[2] * 256), math.floor(c[3] * 256), math.floor(c[4] * 256))
end

function Widgets.roleIcon(parent, role, size)
    local icon = parent:CreateTexture(nil, "ARTWORK")
    icon:SetSize(size, size)
    Widgets.setRoleIcon(icon, role)
    return icon
end

-- Falls back to a plain dark frame if the template is missing in this client.
-- escapable = false keeps Escape from closing it. The window is held by its
-- top edge, also after dragging, so a change in height never moves its top.
-- Which frame each window got ("gold" or "plain"), for /fg selftest.
Widgets.frameStyles = {}

-- A small round icon at the left of the title bar, on a frame above the
-- template's border so the border does not cover it.
-- The addon's own icon (media/icon.tga: round, the party in a gold ring).
Widgets.ICON = "Interface\\AddOns\\" .. tostring(addonName) .. "\\media\\icon"

function Widgets.roundIcon(parent, icon, size)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(size, size)
    local texture = holder:CreateTexture(nil, "ARTWORK")
    texture:SetAllPoints()
    texture:SetTexture(icon)
    local mask = type(holder.CreateMaskTexture) == "function" and holder:CreateMaskTexture()
    if type(mask) == "table" then
        mask:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE",
            "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(texture)
        texture:AddMaskTexture(mask)
    end
    return holder
end

local function addTitleIcon(frame, icon)
    local holder = Widgets.roundIcon(frame, icon, 18)
    holder:SetPoint("TOPLEFT", 8, -3)
    local level = frame:GetFrameLevel()
    if type(level) == "number" then
        holder:SetFrameLevel(level + 10)
    end
    frame.icon = holder
end

-- plain: the dark frame with a slim title bar (for small windows); otherwise
-- WoW's panel frame with the gold metal border, like most Blizzard windows
-- (without its big portrait). icon: a small round icon in the title bar.
function Widgets.window(name, title, width, height, escapable, plain, icon)
    title = title and ns.L[title]
    local ok, frame, gold = false, nil, false
    if not plain then
        ok, frame = pcall(CreateFrame, "Frame", name, UIParent, "ButtonFrameTemplate")
        gold = ok and frame ~= nil
        if gold then
            for _, hide in ipairs({ "ButtonFrameTemplate_HideButtonBar", "ButtonFrameTemplate_HidePortrait" }) do
                if type(_G[hide]) == "function" then
                    pcall(_G[hide], frame)
                end
            end
        end
    end
    if not gold then
        ok, frame = pcall(CreateFrame, "Frame", name, UIParent, "BasicFrameTemplateWithInset")
    end
    Widgets.frameStyles[name] = gold and "gold" or "plain"
    if ns.Log then
        ns.Log.debug("window %s: %s", tostring(name), gold and "gold panel frame" or "plain frame")
    end
    if not ok or not frame then
        frame = CreateFrame("Frame", name, UIParent)
        local background = frame:CreateTexture(nil, "BACKGROUND")
        background:SetAllPoints()
        background:SetColorTexture(0.05, 0.05, 0.08, 0.92)
        local closeOk, close = pcall(CreateFrame, "Button", nil, frame, "UIPanelCloseButton")
        if closeOk and close then
            close:SetPoint("TOPRIGHT", 0, 0)
            frame.CloseButton = close
        end
    end
    -- The template's button closes through HideUIPanel, which WoW refuses in
    -- combat for an addon frame; Escape and this hide the frame directly.
    if frame.CloseButton then
        frame.CloseButton:SetScript("OnClick", function()
            frame:Hide()
        end)
    end
    if icon then
        addTitleIcon(frame, icon)
    end
    frame:SetSize(width, height)
    frame:SetPoint("TOP", UIParent, "TOP", 0, -120)
    -- The strata of WoW's map and panels on Forever (MEDIUM, seen in game): a
    -- click on either window brings it to the front (toplevel), instead of the
    -- addon always covering them.
    frame:SetFrameStrata("MEDIUM")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local left, top = self:GetLeft(), self:GetTop()
        if left and top then
            self:ClearAllPoints()
            self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
        end
    end)
    local container = type(frame.TitleContainer) == "table" and frame.TitleContainer or frame
    local templateTitle = gold and type(container.TitleText) == "table" and container.TitleText or nil
    if templateTitle then
        templateTitle:SetText(title)
        frame.title = templateTitle
    else
        local titleText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        titleText:SetPoint("TOP", 0, -5)
        titleText:SetText(title)
        frame.title = titleText
    end
    frame:Hide()
    if UISpecialFrames and escapable ~= false then
        table.insert(UISpecialFrames, name)
    end
    return frame
end

-- WoW's font object by name, in the addon's letter where the client allows.
function Widgets.font(template)
    return ns.DS and ns.DS:FontLike(template) or _G[template]
end

local function useAddonFont(fontString, template)
    local like = ns.DS and ns.DS:FontLike(template)
    if like then
        fontString:SetFontObject(like)
    end
end

function Widgets.text(parent, font, justify)
    font = font or "GameFontHighlight"
    local text = parent:CreateFontString(nil, "OVERLAY", font)
    useAddonFont(text, font)
    text:SetJustifyH(justify or "LEFT")
    return text
end

function Widgets.button(parent, label, width)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width or 100, 22)
    if ns.DS and ns.DS:FontLike("GameFontNormal") then
        button:SetNormalFontObject(Widgets.font("GameFontNormal"))
        button:SetHighlightFontObject(Widgets.font("GameFontHighlight"))
        button:SetDisabledFontObject(Widgets.font("GameFontDisable"))
    end
    button:SetText(ns.L[label])
    return button
end

-- Stretches a check box's click area over its label (and an optional second
-- text after it), and no further.
function Widgets.fitClickArea(check, extra)
    local width = (check.label:GetStringWidth() or 0) + 3
    if extra and extra:IsShown() and (extra:GetText() or "") ~= "" then
        width = width + 6 + (extra:GetStringWidth() or 0)
    end
    check:SetHitRectInsets(0, -math.ceil(width), 0, 0)
end

function Widgets.check(parent, label, onClick)
    local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    check:SetSize(22, 22)
    local text = check:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    useAddonFont(text, "GameFontHighlightSmall")
    text:SetPoint("LEFT", check, "RIGHT", 1, 0)
    text:SetText(label and ns.L[label] or "")
    check.label = text
    Widgets.fitClickArea(check)
    if onClick then
        check:SetScript("OnClick", onClick)
    end
    check:SetScript("OnEnter", function(self)
        if self.reason and GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(ns.L[self.reason])
            GameTooltip:Show()
        end
    end)
    check:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    return check
end

-- A tooltip like WoW's own: a short gold title and the explanation in white,
-- wrapped to the tooltip's normal width.
function Widgets.tooltip(frame, title, text)
    frame:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(ns.L[title], 1, 0.82, 0)
            if text then
                GameTooltip:AddLine(ns.L[text], 1, 1, 1, true)
            end
            GameTooltip:Show()
        end
    end)
    frame:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
end

function Widgets.setEnabled(widget, enabled)
    if enabled then
        widget:Enable()
    else
        widget:Disable()
    end
    if widget.label then
        widget.label:SetAlpha(enabled and 1 or 0.5)
    end
end

function Widgets.classColor(classToken)
    local color = RAID_CLASS_COLORS and classToken and RAID_CLASS_COLORS[classToken]
    if color then
        return color.r, color.g, color.b
    end
    return 1, 1, 1
end

-- A gold section title with a thin line under it.
-- gap: room between the text and the line under it (3 px by default).
function Widgets.header(parent, text, right, gap)
    local label = Widgets.text(parent, "GameFontNormal")
    label:SetText(ns.L[text])
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetColorTexture(1, 0.82, 0, 0.25)
    line:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -(gap or 3))
    line:SetPoint("RIGHT", parent, "RIGHT", -(right or 16), 0)
    label.line = line
    return label
end

-- The tooltip border: rounded corners, tinted per state.
local ROUNDED = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 14,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

-- Gives a frame (made with "BackdropTemplate") a rounded outline and fill;
-- without backdrops, a plain fill and four (three with openBottom) lines.
local function addOutline(frame, openBottom)
    if type(frame.SetBackdrop) == "function" and pcall(frame.SetBackdrop, frame, ROUNDED) then
        frame.rounded = true
        return
    end
    frame.background = frame:CreateTexture(nil, "BACKGROUND")
    frame.background:SetAllPoints()
    frame.border = {}
    local sides = { { "TOPLEFT", "TOPRIGHT", true }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }
    if not openBottom then
        sides[#sides + 1] = { "BOTTOMLEFT", "BOTTOMRIGHT", true }
    end
    for i, side in ipairs(sides) do
        local line = frame:CreateTexture(nil, "BORDER")
        line:SetPoint(side[1])
        line:SetPoint(side[2])
        if side[3] then
            line:SetHeight(1)
        else
            line:SetWidth(1)
        end
        frame.border[i] = line
    end
end

local function paintOutline(frame, background, border)
    if frame.rounded then
        frame:SetBackdropColor(background[1], background[2], background[3], background[4])
        frame:SetBackdropBorderColor(border[1], border[2], border[3], border[4])
        return
    end
    frame.background:SetColorTexture(background[1], background[2], background[3], background[4])
    for _, line in ipairs(frame.border) do
        line:SetColorTexture(border[1], border[2], border[3], border[4])
    end
end

local function backdropFrame(kind, parent)
    local ok, frame = pcall(CreateFrame, kind, nil, parent, "BackdropTemplate")
    if ok and frame then
        return frame
    end
    return CreateFrame(kind, nil, parent)
end

Widgets.addOutline = addOutline
Widgets.paintOutline = paintOutline
Widgets.backdropFrame = backdropFrame

-- Art in a rounded box runs up to its border and follows the round corners
-- through a mask (Interface\Common\common-iconmask, a rounded square).
-- Without masks it stays further in, so its square corners do not stick out.
local MASKED_INSET, UNMASKED_INSET = 2, 5

-- Places art inside a rounded box and returns how far in it starts.
-- Returns the inset and the mask (nil on a client without masks), for more
-- textures in the same rounded shape.
function Widgets.roundArt(box, texture, shade)
    local inset, made = UNMASKED_INSET, nil
    if type(box.CreateMaskTexture) == "function" then
        local ok, mask = pcall(box.CreateMaskTexture, box)
        if ok and mask and pcall(mask.SetTexture, mask, "Interface\\Common\\common-iconmask",
            "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE") then
            inset = MASKED_INSET
            mask:SetPoint("TOPLEFT", inset, -inset)
            mask:SetPoint("BOTTOMRIGHT", -inset, inset)
            texture:AddMaskTexture(mask)
            if shade then
                shade:AddMaskTexture(mask)
            end
            made = mask
        end
    end
    texture:SetPoint("TOPLEFT", inset, -inset)
    texture:SetPoint("BOTTOMRIGHT", -inset, inset)
    return inset, made
end

-- Fills a texture of width x height with an atlas, cut to that shape: the
-- full width and the upper middle when the shape is wider than the picture
-- (where spec art has its figure), else the middle. Returns false when the
-- client lacks the atlas.
function Widgets.coverAtlas(texture, atlas, width, height)
    local get = C_Texture and C_Texture.GetAtlasInfo
    local info = atlas and get and get(atlas)
    if not info then
        return false
    end
    if not (info.file and info.leftTexCoord and type(width) == "number" and type(height) == "number" and height > 0
        and (info.height or 0) > 0) then
        texture:SetAtlas(atlas)
        return true
    end
    local l, r, t, b = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
    local wanted, own = width / height, info.width / info.height
    if wanted > own then
        local part = (b - t) * own / wanted
        local top = t + ((b - t) - part) * 0.3
        t, b = top, top + part
    else
        local part = (r - l) * wanted / own
        l = l + ((r - l) - part) / 2
        r = l + part
    end
    texture:SetTexture(info.file)
    texture:SetTexCoord(l, r, t, b)
    return true
end

-- A small round status dot: WoW's white circle mask, coloured per state.
function Widgets.dot(parent, size)
    local dot = parent:CreateTexture(nil, "ARTWORK")
    dot:SetSize(size or 9, size or 9)
    dot:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    return dot
end

function Widgets.paintDot(dot, color)
    dot:SetVertexColor(color[1], color[2], color[3], 1)
end

-- A tab of a tab row: the chosen one is drawn as a folder tab (a frame on
-- the top and sides, open at the bottom), the others as plain text.
-- The chosen tab's outline: 1 px lines on its top and sides, exactly on its
-- edges so the tab row's base line meets them, with small round corners
-- (two pixels each) and an open bottom.
-- Each piece: { anchor, x, y [, anchor2, x2, y2] } with a 1 px size; the
-- lines run between two anchors, the corner pixels sit at one.
local TAB_OUTLINE = {
    { "TOPLEFT", 3, 0, "TOPRIGHT", -3, 0 },
    { "TOPLEFT", 0, -3, "BOTTOMLEFT", 0, 3 },
    { "TOPRIGHT", 0, -3, "BOTTOMRIGHT", 0, 3 },
    { "TOPLEFT", 1, -2 },
    { "TOPLEFT", 2, -1 },
    { "TOPRIGHT", -1, -2 },
    { "TOPRIGHT", -2, -1 },
}

function Widgets.tab(parent, label, width, onClick)
    local tab = CreateFrame("Button", nil, parent)
    tab:SetSize(width, 28)
    tab.fill = tab:CreateTexture(nil, "BACKGROUND")
    tab.fill:SetPoint("TOPLEFT", 1, -1)
    tab.fill:SetPoint("BOTTOMRIGHT", -1, 0)
    tab.art = tab:CreateTexture(nil, "BACKGROUND", nil, 1)
    tab.art:SetAllPoints(tab.fill)
    tab.art:Hide()
    tab.outline = {}
    for i, piece in ipairs(TAB_OUTLINE) do
        local line = tab:CreateTexture(nil, "BORDER")
        line:SetSize(1, 1)
        line:SetPoint(piece[1], tab, piece[1], piece[2], piece[3])
        if piece[4] then
            line:SetPoint(piece[4], tab, piece[4], piece[5], piece[6])
        end
        tab.outline[i] = line
    end
    local text = tab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    useAddonFont(text, "GameFontNormal")
    text:SetPoint("CENTER", 0, -1)
    tab:SetFontString(text)
    tab:SetPushedTextOffset(0, 0)
    tab:SetText(ns.L[label])
    tab.label = text
    tab.dot = Widgets.dot(tab)
    tab.dot:SetPoint("LEFT", text, "RIGHT", 7, 0)
    tab.status = Widgets.text(tab, "GameFontHighlightSmall")
    tab.status:SetPoint("LEFT", tab.dot, "RIGHT", 4, 0)
    Widgets.setTabStatus(tab, nil)
    tab:SetScript("OnClick", onClick)
    tab:SetScript("OnEnter", function(self)
        self.hovered = true
        Widgets.paintTab(self, self.chosen)
    end)
    tab:SetScript("OnLeave", function(self)
        self.hovered = false
        Widgets.paintTab(self, self.chosen)
    end)
    return tab
end

local TAB_STATUS_COLORS = { queued = { 1, 0.82, 0 }, found = { 0.3, 1, 0.3 }, paused = { 0.6, 0.6, 0.6 } }

-- kind: "queued", "found", "paused" or nil (nothing going on); text: a
-- short status next to the dot ("2:15", "!").
function Widgets.setTabStatus(tab, kind, text)
    local color = TAB_STATUS_COLORS[kind]
    tab.statusKind = kind
    tab.dot:SetShown(color ~= nil)
    tab.status:SetShown(color ~= nil)
    if color then
        Widgets.paintDot(tab.dot, color)
        tab.status:SetText(text or "")
        tab.status:SetTextColor(color[1], color[2], color[3])
    end
    local width = color and (8 + 7 + 4 + math.ceil(tab.status:GetStringWidth() or 0)) or 0
    tab.label:ClearAllPoints()
    tab.label:SetPoint("CENTER", -math.floor(width / 2), -1)
end

-- The chosen tab has a gold outline; a tab under the mouse shows the same
-- outline in faint grey, so it reads as a tab you can open. The name stays
-- gold.
function Widgets.paintTab(tab, chosen)
    tab.chosen = chosen
    local shown = chosen or tab.hovered == true
    tab.fill:SetColorTexture(1, 1, 1, chosen and 0.06 or 0.03)
    tab.fill:SetShown(shown)
    for _, line in ipairs(tab.outline) do
        if chosen then
            line:SetColorTexture(1, 0.82, 0, 0.6)
        else
            line:SetColorTexture(1, 1, 1, 0.22)
        end
        line:SetShown(shown)
    end
    tab.label:SetTextColor(1, 0.82, 0)
end

local HEADER_SPACE = 4
local headerReported = false

-- A small header in a WoW menu that ticks or clears everything under it: a
-- check (a plain menu button did nothing in Forever's client) with its box
-- (leftTexture1) and tick (leftTexture2, only while ticked) hidden, a little
-- space above it. What the client offers for that is logged once.
local function smallHeader(root, text, isSelected, toggle)
    local spaced = type(root.CreateSpacer) == "function"
    if spaced then
        root:CreateSpacer(HEADER_SPACE)
    end
    local header = root:CreateCheckbox(text, isSelected, toggle)
    if header and type(header.AddInitializer) == "function" then
        header:AddInitializer(function(frame)
            local label = frame and frame.fontString
            local box = frame and frame.leftTexture1
            if not headerReported then
                headerReported = true
                ns.Log.debug("menu header: spacer %s, font string %s, box %s", tostring(spaced),
                    tostring(label ~= nil), tostring(box ~= nil))
            end
            if label and type(label.SetFontObject) == "function" then
                label:SetFontObject(GameFontNormalSmall)
                label:SetTextColor(1, 0.82, 0)
            end
            if frame and frame.leftTexture2 then
                frame.leftTexture2:Hide()
            end
            if box then
                box:Hide()
                if label then
                    label:ClearAllPoints()
                    label:SetPoint("LEFT", frame, "LEFT", 0, 0)
                end
            end
        end)
    end
end

-- Adds the classes to a WoW menu under a small header per armour they wear at
-- the player's level (plate first); check(root, class) adds one class. A
-- header is ticked while all its classes are (allOf(classes)); a click ticks
-- them all, or clears them all when they were (setAll(classes, on); returns
-- the menu's response).
function Widgets.classesByArmor(root, classes, check, allOf, setAll)
    local names = { Plate = ns.L["Plate"], Mail = ns.L["Mail"], Leather = ns.L["Leather"], Cloth = ns.L["Cloth"] }
    for _, group in ipairs(ns.Classes.byArmor(classes, ns.Party.playerLevel())) do
        smallHeader(root, names[group.armor], function()
            return allOf(group.classes)
        end, function()
            return setAll(group.classes, not allOf(group.classes))
        end)
        for _, class in ipairs(group.classes) do
            check(root, class)
        end
    end
end

-- A small gold text link, white on hover; the click area is the text.
-- A dropdown box like WoW's own: its choice on the left and WoW's dropdown
-- button on the right (the plain yellow arrow on a client without that
-- atlas), the frame turning gold on hover. setup(button) fills WoW's own
-- menu (DropdownButton/SetupMenu); on a client without one, onClick opens
-- our own list instead. The box has label (the choice) and measure (to size
-- it) and native (WoW's menu is used).
Widgets.DROPDOWN_HEIGHT, Widgets.DROPDOWN_PAD, Widgets.DROPDOWN_ARROW = 22, 8, 15

function Widgets.link(parent, label, onClick)
    local link = CreateFrame("Button", nil, parent)
    local text = link:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    link:SetFontString(text)
    link.label = text
    link:SetNormalFontObject(Widgets.font("GameFontNormalSmall"))
    link:SetHighlightFontObject(Widgets.font("GameFontHighlightSmall"))
    link:SetText(ns.L[label])
    link:SetSize(math.ceil(text:GetStringWidth() or 40) + 2, 16)
    link:SetScript("OnClick", onClick)
    return link
end

-- Three role icons with a number each: { T = n, H = n, D = n }, or a dash
-- for each while the numbers are not known yet.
-- step: from one icon to the next (size + 32 by default).
function Widgets.roleCounts(parent, size, step)
    step = step or (size + 32)
    local counts = CreateFrame("Frame", nil, parent)
    counts:SetSize(3 * step - 8, size)
    counts.icons, counts.texts = {}, {}
    for i, role in ipairs(Widgets.ROLES) do
        local icon = Widgets.roleIcon(counts, role, size)
        icon:SetPoint("LEFT", (i - 1) * step, 0)
        local text = Widgets.text(counts, "GameFontHighlightSmall")
        text:SetPoint("LEFT", icon, "RIGHT", 4, 0)
        counts.icons[role], counts.texts[role] = icon, text
    end
    return counts
end

function Widgets.setRoleCounts(counts, values)
    for _, role in ipairs(Widgets.ROLES) do
        local n = values and values[role] or 0
        counts.texts[role]:SetText(values and tostring(n) or "-")
        counts.texts[role]:SetTextColor(n > 0 and 1 or 0.5, n > 0 and 1 or 0.5, n > 0 and 1 or 0.5)
        counts.icons[role]:SetAlpha(n > 0 and 1 or 0.4)
    end
end

-- A member's spec art, or their class's emblem while the spec is not known,
-- under a shade that keeps the text readable (Widgets.paintArt).
function Widgets.addArt(frame)
    frame.art = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    frame.art:Hide()
    frame.shade = frame:CreateTexture(nil, "BACKGROUND", nil, 2)
    frame.artInset, frame.artMask = Widgets.roundArt(frame, frame.art, frame.shade)
    frame.shade:SetAllPoints(frame.art)
    if not (type(CreateColor) == "function" and pcall(frame.shade.SetColorTexture, frame.shade, 1, 1, 1, 1)
        and pcall(frame.shade.SetGradient, frame.shade, "VERTICAL", CreateColor(0, 0, 0, 0.85),
            CreateColor(0, 0, 0, 0.35))) then
        frame.shade:SetColorTexture(0, 0, 0, 0.55)
    end
    frame.shade:Hide()
end

-- How a member looks in their place: their own spec's art whenever it is
-- known; else the tree their class plays the place's role with (a druid
-- healing is Restoration), or nothing when there are several (the class
-- shows). Returns the art's atlas and the tree's name.
local function placeLook(data)
    if not (data.name and data.classToken) then
        return nil, nil
    end
    local tree = data.specIndex and ns.Specs.tree(data.classToken, data.specIndex)
    if tree then
        return ns.Specs.artFor(data.classToken, data.specIndex, data.role), tree.name
    end
    local look = data.role and ns.Specs.forRole(data.classToken, data.role, data.specIndex)
    if look then
        return look.name and look.atlas, look.name
    end
    return nil, nil
end

-- data: { name, classToken, role, specIndex }; on a frame given
-- Widgets.addArt. The look above as art when there is one, else the class's
-- emblem, dimmed; both fill the frame. Returns the spec's name, or nil.
function Widgets.paintArt(frame, data, width, height)
    local inner, innerHeight = width - 2 * frame.artInset, height - 2 * frame.artInset
    local atlas, specName = placeLook(data)
    local art = atlas and Widgets.coverAtlas(frame.art, atlas, inner, innerHeight) or false
    local emblem = false
    if not art and data.name and data.classToken then
        emblem = Widgets.coverAtlas(frame.art, "classicon-" .. string.lower(data.classToken), inner, innerHeight)
    end
    frame.art:SetShown(art or emblem)
    frame.art:SetAlpha(art and 1 or 0.45)
    frame.shade:SetShown(art or emblem)
    frame.emblem = emblem
    return specName
end

-- Flat art for a design-system box: no rounded mask (its soft edge looks
-- sunk in), just inside the box's edge.
function Widgets.flatArt(frame, inset)
    if frame.artMask then
        for _, texture in ipairs({ frame.art, frame.shade }) do
            if texture.RemoveMaskTexture then
                pcall(texture.RemoveMaskTexture, texture, frame.artMask)
            end
        end
        frame.artMask = nil
    end
    frame.artInset = inset
    frame.art:ClearAllPoints()
    frame.art:SetPoint("TOPLEFT", inset, -inset)
    frame.art:SetPoint("BOTTOMRIGHT", -inset, inset)
end

function Widgets.hideArt(frame)
    frame.art:Hide()
    frame.shade:Hide()
    frame.emblem = false
end

local NEAR = 1000
-- tone: the design system's colour for the same (a status pill's).
local DISTANCE_COLORS = { here = { 0.3, 1, 0.3, tone = "success" }, near = { 1, 0.82, 0, tone = "gold" },
    far = { 0.55, 0.55, 0.55, tone = "textDim" }, offline = { 1, 0.3, 0.3, tone = "danger" } }

-- "inside", "at entrance", "620 yd", "far away" or "unknown", and the dot's
-- colour. yards: a number, "in" (inside), false (far away), "?" (unknown)
-- or "none" (nothing to say).
function Widgets.describeDistance(yards)
    if yards == "offline" then
        return ns.L["offline"], DISTANCE_COLORS.offline
    elseif yards == "in" then
        return ns.L["inside"], DISTANCE_COLORS.here
    elseif yards == "?" then
        return ns.L["unknown"], DISTANCE_COLORS.far
    elseif yards == "none" then
        return "", DISTANCE_COLORS.far
    elseif yards == false or yards == nil then
        return ns.L["far away"], DISTANCE_COLORS.far
    elseif yards <= 40 then
        return ns.L["at entrance"], DISTANCE_COLORS.here
    elseif yards < NEAR then
        return string.format(ns.L["%d yd"], math.floor(yards / 10 + 0.5) * 10), DISTANCE_COLORS.near
    end
    return string.format(ns.L["%.1fk yd"], yards / 1000), DISTANCE_COLORS.far
end

-- A member's quests for the group's dungeon: a count or "?"; "" for nil and
-- for "none" (a member without the addon: their quests aren't known).
function Widgets.describeQuests(quests)
    if quests == nil or quests == "none" then
        return ""
    elseif quests == "?" then
        return "?"
    end
    return ns.Locale.count(quests, "%d quest", "%d quests")
end

function Widgets.formatTime(seconds)
    seconds = math.max(0, math.floor(seconds))
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

ns.Widgets = Widgets
