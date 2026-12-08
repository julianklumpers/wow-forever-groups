local _, ns = ...

-- The design system's building blocks: window, columns, headers, buttons,
-- tabs, inputs, pills, icons. Every constructor returns a normal WoW frame
-- with a few extra methods.
local DS = ns.DS
local S, Z = DS.space, DS.size

-- Where the window's picture sits in its file { left, right, top, bottom },
-- and that part's own width / height (OneForAll's tool measured them).
local BACKGROUND_AREA = { 0, 1, 0.1591, 0.8385 }
local BACKGROUND_ASPECT = 2.615

-- A window with a header (title, status, gear, close), gold lines under
-- the header and over the footer, a body and a footer.
function DS:CreateWindow(name, width, height, title)
    local window = CreateFrame("Frame", name, UIParent)
    window:SetSize(width, height)
    window:SetPoint("CENTER")
    window:SetFrameStrata("MEDIUM")
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:EnableMouse(true)
    window:SetToplevel(true)
    if name and UISpecialFrames then
        table.insert(UISpecialFrames, name)
    end
    window.box = self:Box(window, "window", "border", "card")
    -- The header, body and footer stay inside the round corners.
    local edge = 4

    local header = CreateFrame("Frame", nil, window)
    header:SetPoint("TOPLEFT", edge, -edge)
    header:SetPoint("TOPRIGHT", -edge, -edge)
    header:SetHeight(Z.headerHeight)
    self:Gradient(header, "VERTICAL", "headerBottom", 1, "headerTop", 1, "BACKGROUND", 1)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function()
        window:StartMoving()
    end)
    header:SetScript("OnDragStop", function()
        window:StopMovingOrSizing()
    end)
    window.header = header
    header.title = self:Text(header, "windowTitle", title and ns.L[title])
    header.title:SetPoint("LEFT", S.xxl, 0)
    self:Glow(header.title)
    local ornament = self:Divider(window, "gold")
    ornament:SetPoint("TOPLEFT", header, "BOTTOMLEFT")
    ornament:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT")

    header.close = self:CreateCloseButton(header, function()
        window:Hide()
    end)
    header.close:SetPoint("RIGHT", -S.l, 0)

    local footer = CreateFrame("Frame", nil, window)
    footer:SetPoint("BOTTOMLEFT", edge, edge)
    footer:SetPoint("BOTTOMRIGHT", -edge, edge)
    footer:SetHeight(Z.footerHeight)
    self:Gradient(footer, "VERTICAL", "footerBottom", 1, "footerTop", 1, "BACKGROUND", 1)
    local footerLine = self:Divider(window, "gold")
    footerLine:SetPoint("BOTTOMLEFT", footer, "TOPLEFT")
    footerLine:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT")
    window.footer, window.footerLine = footer, footerLine

    local body = CreateFrame("Frame", nil, window)
    body:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -1)
    body:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", 0, 1)
    window.body = body
    local art = body:CreateTexture(nil, "BACKGROUND", nil, -7)
    art:SetAllPoints(body)
    art:SetTexture(self.assets.background)
    local function fitArt()
        local w, h = body:GetWidth(), body:GetHeight()
        if (tonumber(w) or 0) > 0 and (tonumber(h) or 0) > 0 then
            art:SetTexCoord(DS:CoverCrop(BACKGROUND_AREA, BACKGROUND_ASPECT, w / h))
        end
    end
    body:SetScript("OnSizeChanged", fitArt)
    fitArt()
    local veil = body:CreateTexture(nil, "BACKGROUND", nil, -6)
    veil:SetAllPoints(body)
    veil:SetColorTexture(self:Color("window", 1))
    window.art, window.artVeil = art, veil

    -- 0 (no art) .. 1 (the art at full strength).
    function window.SetArtStrength(_, strength)
        art:SetShown(strength > 0)
        veil:SetAlpha(1 - strength)
    end

    function window.SetFooterShown(_, shown)
        footer:SetShown(shown)
        footerLine:SetShown(shown)
        body:ClearAllPoints()
        body:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -1)
        if shown then
            body:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", 0, 1)
        else
            body:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -edge, edge)
        end
    end
    window:SetArtStrength(0.14)
    return window
end

-- A column of the window's body: "left", "right" or "plain"; a hairline on
-- its right edge unless it is the right column.
function DS:CreateColumn(parent, variant, divider)
    local column = CreateFrame("Frame", nil, parent)
    if variant == "left" then
        self:Gradient(column, "VERTICAL", "columnBottom", 0.7, "columnTop", 0.55)
    elseif variant == "right" then
        self:Gradient(column, "VERTICAL", "rightBottom", 0.75, "rightTop", 0.55)
    end
    if divider ~= false and variant ~= "right" then
        local line = column:CreateTexture(nil, "BORDER")
        line:SetColorTexture(self:Color("line"))
        line:SetPoint("TOPRIGHT")
        line:SetPoint("BOTTOMRIGHT")
        line:SetWidth(1)
    end
    return column
end

-- A title with the gold diamond and an optional subtitle under it.
function DS:CreateSectionHeader(parent, title, subtitle)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetHeight(subtitle and 39 or 23)
    frame.title = self:Text(frame, "sectionTitle", title and ns.L[title])
    frame.title:SetPoint("TOPLEFT", 19, 0)
    frame.diamond = self:Diamond(frame, 7)
    self:BeforeTitle(frame.diamond, frame.title, 13.5)
    self:Glow(frame.title, "gold", 0.12)
    frame.subtitle = self:Text(frame, "small", subtitle)
    frame.subtitle:SetPoint("TOPLEFT", frame.title, "BOTTOMLEFT", 0, -4)
    return frame
end

-- The small upper-case label over a field ("ROLE", "PLAYSTYLE").
function DS:CreateFieldLabel(parent, text)
    return self:Text(parent, "label", string.upper(ns.L[text]))
end

local function pressOffset(button, label)
    button:HookScript("OnMouseDown", function(self)
        if self:IsEnabled() and label.AdjustPointsOffset then
            label:AdjustPointsOffset(0, -1)
        end
    end)
    button:HookScript("OnMouseUp", function(self)
        if self:IsEnabled() and label.AdjustPointsOffset then
            label:AdjustPointsOffset(0, 1)
        end
    end)
end

-- The red body of WoW's primary buttons: a gold rim, a lit top and a shaded
-- bottom.
local function buildRedBody(button, edge, body)
    body = body or "red"
    local parts = {}
    local function add(texture)
        parts[#parts + 1] = texture
        return texture
    end
    local glow = add(button:CreateTexture(nil, "BACKGROUND", nil, 1))
    glow:SetPoint("TOPLEFT", 2, -2)
    glow:SetPoint("TOPRIGHT", -2, -2)
    glow:SetPoint("BOTTOM", button, "CENTER")
    DS:PaintGradient(glow, "VERTICAL", "redGlow", 0, "redGlow", 0.35)
    local shade = add(button:CreateTexture(nil, "BACKGROUND", nil, 1))
    shade:SetPoint("BOTTOMLEFT", 2, 2)
    shade:SetPoint("BOTTOMRIGHT", -2, 2)
    shade:SetPoint("TOP", button, "CENTER")
    DS:PaintGradient(shade, "VERTICAL", "redLedge", 0.75, "redLedge", 0)
    local light = add(button:CreateTexture(nil, "ARTWORK", nil, 1))
    light:SetColorTexture(DS:Color("redLight", 0.45))
    light:SetPoint("TOPLEFT", 6, -2)
    light:SetPoint("TOPRIGHT", -6, -2)
    light:SetHeight(1)
    local rim = DS:Box(button, { body, 1 }, edge)
    -- The design's dark edge just inside the gold rim.
    local inside = CreateFrame("Frame", nil, button)
    inside:SetPoint("TOPLEFT", 1, -1)
    inside:SetPoint("BOTTOMRIGHT", -1, 1)
    local inner = DS:Box(inside, "none", { "redInner", 1 }, DS.radius.medium - 1)
    local rings = { rim, inner }
    function rim.SetShown(_, on)
        rim:SetSurface(on and { body, 1 } or { "redOff", 1 })
        rim:SetEdge(on and "red" or "line")
    end
    return parts, rings
end

-- The design's padding either side of a button's label: a small one (Waypoint,
-- Done), a secondary one (Leave group), a text-only one (All / None).
local BUTTON_PAD = { small = S.l, secondary = 18, ghost = S.ml }

-- variant: "primary" (red), "secondary" (gold outline), "ghost" (text only)
-- or "danger" (red outline). The label is translated. Without a width the
-- button is as wide as its label and the design's padding (button:Fit() again
-- after changing the label's font).
function DS:CreateButton(parent, text, variant, width, height)
    variant = variant or "secondary"
    local button = CreateFrame("Button", nil, parent)
    height = height or (variant == "primary" and Z.primaryHeight or Z.buttonHeight)
    button:SetSize(width or 160, height)
    local pad = variant == "ghost" and BUTTON_PAD.ghost
        or height <= Z.smallButton and BUTTON_PAD.small or BUTTON_PAD.secondary
    if button.SetMotionScriptsWhileDisabled then
        button:SetMotionScriptsWhileDisabled(true)
    end
    local label
    if variant == "primary" then
        label = self:Text(button, "buttonLarge", "")
        button.bodyParts, button.rings = buildRedBody(button, "red")
        button.offBody = button:CreateTexture(nil, "BACKGROUND", nil, -1)
        button.offBody:Hide()
        button.offBorder = { SetShown = function() end }
    else
        -- A small button's label is 12, any other's 13 (the design's).
        label = self:Text(button, height <= Z.smallButton and "smallBold" or "bodyBold", "")
        if variant == "secondary" then
            button.border = self:Box(button, "button", "border")
            self:SetTextColor(label, "gold")
        elseif variant == "danger" then
            button.border = self:Box(button, "danger", "danger")
            self:SetTextColor(label, "dangerText")
        else
            self:SetTextColor(label, "goldMuted")
        end
    end
    label:SetPoint("CENTER", 0, variant == "primary" and 1 or 0)
    label:SetJustifyH("CENTER")
    button.label = label
    button:SetFontString(label)
    function button.Fit(self)
        if not width then
            self:SetWidth(math.ceil(label:GetStringWidth() or 0) + 2 * pad)
        end
    end
    local setText = button.SetText
    function button.SetText(self, value)
        setText(self, value)
        self:Fit()
    end
    button:SetText(text and ns.L[text] or "")
    self:Hover(button, "control", "medium")
    pressOffset(button, label)
    button.variant = variant

    function button.SetLabel(self, value)
        self:SetText(value)
    end

    local function paint(self, enabled)
        if variant == "primary" then
            local red = enabled and not self.quiet
            for _, texture in ipairs(self.bodyParts) do
                texture:SetShown(red)
            end
            for _, ring in ipairs(self.rings) do
                ring:SetShown(red)
            end
            if self.quiet then
                self.rings[1]:SetSurface("window")
                self.rings[1]:SetEdge("border")
            end
            self.offBody:SetShown(not enabled)
            self.offBorder:SetShown(not enabled)
            DS:SetTextColor(label, self.quiet and "text" or enabled and "goldLight" or "textDim")
            label:SetAlpha((self.quiet and not enabled) and 0.45 or 1)
        else
            label:SetAlpha(enabled and 1 or 0.45)
        end
    end
    button:HookScript("OnDisable", function(self)
        paint(self, false)
    end)
    button:HookScript("OnEnable", function(self)
        paint(self, true)
    end)
    -- A primary button that stops what it started: dark, a thin gold edge,
    -- light text in place of the red.
    function button.SetQuiet(self, on)
        self.quiet = on and true or nil
        paint(self, self:IsEnabled())
    end
    return button
end

-- The window's main button: primary, its words in capitals in Barlow Semi
-- Condensed Bold.
function DS:CreateMainButton(parent, text, width)
    local button = self:CreateButton(parent, nil, "primary", width)
    button.label:SetFontObject(self:GetFont("mainButton"))
    button.label.dsStyle = "mainButton"
    local setText = button.SetText
    function button.SetText(self, value)
        setText(self, ns.Locale.upper(value or ""))
    end
    button:SetText(ns.L[text])
    return button
end

-- A small square button with a thin border and an icon (settings, refresh).
function DS:CreateIconButton(parent, atlas, file, tooltipTitle, tooltipText)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(Z.iconButton, Z.iconButton)
    button.box = self:Box(button, "control", "strong")
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetSize(19, 19)
    button.icon:SetPoint("CENTER")
    self:SetIcon(button.icon, atlas, file)
    button.icon:SetVertexColor(self:Color("goldMuted"))
    self:Hover(button, "control", "medium")
    button.iconLabel = tooltipTitle
    if tooltipTitle then
        self:Tooltip(button, tooltipTitle, tooltipText, "ANCHOR_BOTTOM")
    end
    return button
end

-- The red close button with a gold cross.
function DS:CreateCloseButton(parent, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(Z.iconButton, Z.iconButton)
    buildRedBody(button, "close", "closeRed")
    button.icon = button:CreateTexture(nil, "OVERLAY")
    button.icon:SetSize(16, 16)
    button.icon:SetPoint("CENTER")
    button.icon:SetTexture(self.assets.close)
    button.icon:SetVertexColor(self:Color("gold"))
    self:Hover(button, "strong", "medium")
    button.iconLabel = "Close"
    button:SetScript("OnClick", onClick)
    return button
end

-- Tabs with a gold underline. items: { "Dungeons", { text = "Battlegrounds",
-- badge = "Beta" } }; opts: { height, gap, selected, onSelect(index) }.
function DS:CreateTabs(parent, items, opts)
    opts = opts or {}
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetSize(opts.width or 300, opts.height or Z.headerHeight)
    bar.tabs = {}
    local previous
    for i, item in ipairs(items) do
        local text = type(item) == "table" and item.text or item
        local tab = CreateFrame("Button", nil, bar)
        tab.label = self:Text(tab, "tab", ns.L[text])
        tab.label:SetPoint("LEFT", 15, 0)
        tab:SetFontString(tab.label)
        local width = (tab.label:GetStringWidth() or 60) + 28
        if type(item) == "table" and item.badge then
            tab.badge = self:CreatePill(tab, item.badge, "levelHard")
            tab.badge:SetPoint("LEFT", tab.label, "RIGHT", 7, 0)
            width = width + (tab.badge:GetWidth() or 30) + 7
        end
        tab:SetSize(width, bar:GetHeight())
        tab.underline = tab:CreateTexture(nil, "OVERLAY")
        tab.underline:SetColorTexture(self:Color("gold"))
        -- As wide as the name.
        tab.underline:SetPoint("BOTTOMLEFT", 15, 0)
        tab.underline:SetPoint("BOTTOMRIGHT", -15, 0)
        tab.underline:SetHeight(2)
        if previous then
            tab:SetPoint("LEFT", previous, "RIGHT", opts.gap or 4, 0)
        else
            tab:SetPoint("LEFT")
        end
        tab:SetScript("OnClick", function()
            bar:Select(i, true)
        end)
        self:Hover(tab, "faint")
        bar.tabs[i] = tab
        previous = tab
    end
    function bar.Select(self, index, fromClick)
        for i, tab in ipairs(self.tabs) do
            local on = i == index
            DS:SetTextColor(tab.label, on and "gold" or tab.off and "textDim" or "textMuted")
            tab.underline:SetShown(on)
        end
        self.selected = index
        if fromClick and opts.onSelect then
            opts.onSelect(index)
        end
    end
    -- The tab as wide as its name and pills, the gold line under all of them.
    local function fit(tab)
        local width = tab.label:GetStringWidth() or 60
        -- Not ipairs over { badge, count }: a tab without a badge has a nil
        -- first, which would end the loop before the count.
        for _, key in ipairs({ "badge", "count" }) do
            local pill = tab[key]
            if pill and pill:IsShown() then
                width = width + (pill:GetWidth() or 20) + 7
            end
        end
        tab:SetWidth(width + 28)
        tab.underline:ClearAllPoints()
        tab.underline:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 15, 0)
        tab.underline:SetWidth(width)
    end
    function bar.SetTabText(self, index, text)
        local tab = self.tabs[index]
        tab:SetText(text)
        fit(tab)
    end
    -- A tab that can't be chosen now: dimmed, its tooltip says why (or nil
    -- for none). The tooltip shows on hover while it is off.
    function bar.SetTabEnabled(self, index, on, tipTitle, tip)
        local tab = self.tabs[index]
        tab.off = not on or nil
        tab:SetEnabled(on)
        if tab.SetMotionScriptsWhileDisabled then
            tab:SetMotionScriptsWhileDisabled(true)
        end
        if tab.count then
            tab.count:SetAlpha(on and 1 or 0.5)
        end
        tab.tipTitle, tab.tip = tipTitle, tip
        if not tab.tipHooked then
            tab.tipHooked = true
            tab:HookScript("OnEnter", function(button)
                if button.off and button.tip and GameTooltip then
                    GameTooltip:SetOwner(button, "ANCHOR_BOTTOM")
                    GameTooltip:SetText(ns.L[button.tipTitle], 1, 0.82, 0)
                    GameTooltip:AddLine(ns.L[button.tip], 1, 1, 1, true)
                    GameTooltip:Show()
                end
            end)
            tab:HookScript("OnLeave", function()
                if GameTooltip then
                    GameTooltip:Hide()
                end
            end)
        end
        self:Select(self.selected)
    end
    -- A count in a small pill after the name, as "Other dungeons" has.
    function bar.SetTabCount(self, index, count)
        local tab = self.tabs[index]
        if not tab.count then
            tab.count = DS:CreatePill(tab, "", "goldMuted", "tag")
            tab.count:SetPoint("LEFT", tab.label, "RIGHT", 7, 0)
        end
        tab.count:SetText(tostring(count))
        tab.count:SetShown(count ~= nil)
        fit(tab)
    end
    bar:Select(opts.selected or 1)
    return bar
end

-- role: "T", "H" or "D".
function DS:SetRoleIcon(texture, role)
    local names = { T = "TANK", H = "HEALER", D = "DAMAGER" }
    local left, right, top, bottom
    if GetTexCoordsForRole then
        left, right, top, bottom = GetTexCoordsForRole(names[role])
    end
    self:SetIcon(texture, self.assets.roleAtlas[role], self.assets.roleFile, left, right, top, bottom)
end

function DS:CreateRoleIcon(parent, role, size)
    local texture = parent:CreateTexture(nil, "ARTWORK")
    texture:SetSize(size or 16, size or 16)
    self:SetRoleIcon(texture, role)
    texture.role = role
    return texture
end

function DS:SetClassIcon(texture, classFile)
    local coords = CLASS_ICON_TCOORDS and classFile and CLASS_ICON_TCOORDS[classFile]
    local atlas = classFile and ("classicon-" .. string.lower(classFile))
    if coords then
        self:SetIcon(texture, atlas, self.assets.classFile, coords[1], coords[2], coords[3], coords[4])
    else
        self:SetIcon(texture, atlas, self.assets.classFile)
    end
end

-- A round class icon with a thin ring in the class colour.
function DS:CreateClassIcon(parent, classFile, size)
    size = size or 24
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetSize(size, size)
    frame.ring = frame:CreateTexture(nil, "ARTWORK", nil, 0)
    frame.ring:SetAllPoints()
    frame.ring:SetColorTexture(1, 1, 1, 1)
    self:RoundMask(frame, frame.ring)
    frame.icon = frame:CreateTexture(nil, "ARTWORK", nil, 1)
    frame.icon:SetPoint("TOPLEFT", 1.5, -1.5)
    frame.icon:SetPoint("BOTTOMRIGHT", -1.5, 1.5)
    self:RoundMask(frame, frame.icon)
    function frame.SetClass(self, class)
        self.classFile = class
        DS:SetClassIcon(self.icon, class)
        self.ring:SetVertexColor(DS:ClassColor(class))
    end
    frame:SetClass(classFile)
    return frame
end

-- A pill, fully round (a status, a level range, a count): "soft" (tinted,
-- the default) or "solid" (filled). height: DS.size.pillHeight by default;
-- its corners are half of it, so it is set here, not later. radius: other
-- corners (a tag's, DS:CreateTag).
function DS:CreatePill(parent, text, color, variant, height, radius)
    local pill = CreateFrame("Frame", nil, parent)
    height = height or Z.pillHeight
    pill:SetHeight(height)
    local tint = color or "gold"
    pill.border = self:Box(pill, { tint, DS.alpha.tintFill }, { tint, DS.alpha.tintEdge },
        radius or math.floor(height / 2))
    pill.label = self:Text(pill, "tiny", "")
    pill.label:SetPoint("CENTER", 0, 0)
    -- kind: "solid", "tag" (the design's dark fill of labels and counts, the
    -- text in the colour) or the soft tint; kept for later calls.
    function pill.SetStyle(self, name, kind)
        self.color = name
        kind = kind or self.kind
        self.kind = kind
        if kind == "tag" then
            self.border:SetSurface({ "tag", 1 })
            self.border:SetEdge("none")
            DS:SetTextColor(self.label, name)
        elseif kind == "solid" then
            self.border:SetSurface({ name, 1 })
            self.border:SetEdge({ name, 1 })
            DS:SetTextColor(self.label, "window")
            self.label:SetShadowOffset(0, 0)
        else
            self.border:SetSurface({ name, DS.alpha.tintFill })
            self.border:SetEdge({ name, DS.alpha.tintEdge })
            DS:SetTextColor(self.label, name)
        end
    end
    -- The design's padding: 8 either side, 7 in a small tag.
    function pill.SetText(self, value)
        self.label:SetText(value)
        local pad = radius and 7 or S.m
        self:SetWidth(math.max((self.label:GetStringWidth() or 0) + 2 * pad, Z.pillHeight))
    end
    function pill.GetText(self)
        return self.label:GetText()
    end
    pill:SetStyle(color or "gold", variant)
    pill:SetText(text and ns.L[text] or "")
    return pill
end

-- A small tag with square-ish corners and the dark tag fill (a listing's
-- dungeons, Elite, BETA).
function DS:CreateTag(parent, text, color, height)
    return self:CreatePill(parent, text, color, "tag", height or Z.tagHeight, self.radius.small)
end

function DS:CreateCheckbox(parent, onChange)
    local check = CreateFrame("CheckButton", nil, parent)
    check:SetSize(Z.checkbox, Z.checkbox)
    check.ring = self:Box(check, "field", "bright", "small")
    local mark = check:CreateTexture(nil, "ARTWORK")
    mark:SetTexture(self.assets.check)
    mark:SetVertexColor(self:Color("gold"))
    mark:SetSize(Z.checkbox + 7, Z.checkbox + 7)
    mark:SetPoint("CENTER", 1, 1)
    check:SetCheckedTexture(mark)
    self:Hover(check, "strong", "small")
    if onChange then
        check:SetScript("OnClick", function(self)
            onChange(self:GetChecked())
        end)
    end
    check:HookScript("OnDisable", function(self)
        self:SetAlpha(0.45)
    end)
    check:HookScript("OnEnable", function(self)
        self:SetAlpha(1)
    end)
    return check
end

-- How far a role row's art sits inside its edge.
local ART_INSET = 2

-- A big role row of the left column: icon, name, a line under it (the
-- spec, or why the class can't play it); chosen, a gold edge and glow.
function DS:CreateRoleToggle(parent, role, onToggle)
    local info = self.roles[role]
    local button = CreateFrame("CheckButton", nil, parent)
    button:SetHeight(Z.roleRow)
    button.role = role
    -- The spec's art two pixels in, its corners as round as the edge's inside,
    -- faded to the left so the name reads.
    button.art = self:CreateRoundedArt(button, ART_INSET, self.radius.large - ART_INSET, 0)
    button.ring = self:Box(button, "row", "line", "large")
    -- Chosen: a soft gold glow outside the edge.
    button.glow = self:GlowBox(button, "gold", DS.alpha.glow)
    button.icon = self:CreateRoleIcon(button, role, Z.roleRowIcon)
    button.icon:SetPoint("LEFT", S.s, 0)
    button.label = self:Text(button, "bodyLarge", ns.L[info.label])
    button.sub = self:Text(button, "placeSpec", "")
    button.spec = button.sub
    self:SetTextColor(button.sub, "goldSoft")
    self:Hover(button, "row", "large")

    function button.SetSub(self, text)
        self.sub:SetText(text or "")
        self.label:ClearAllPoints()
        self.sub:ClearAllPoints()
        if text and text ~= "" then
            self.label:SetPoint("BOTTOMLEFT", self.icon, "RIGHT", Z.roleRowGap, 1)
            self.sub:SetPoint("TOPLEFT", self.label, "BOTTOMLEFT", 0, -2)
            self.sub:SetPoint("RIGHT", self, "RIGHT", -S.s, 0)
        else
            self.label:SetPoint("LEFT", self.icon, "RIGHT", Z.roleRowGap, 0)
        end
        self.label:SetPoint("RIGHT", self, "RIGHT", -S.s, 0)
    end

    -- Spec art behind the row (an atlas, cut to the row's shape), faded to
    -- the left so the name stays readable; nil for none.
    function button.SetArt(self, atlas)
        local shown = atlas ~= nil and self.art:Cover(atlas, (self:GetWidth() or 216) - 2 * ART_INSET,
            (self:GetHeight() or Z.roleRow) - 2 * ART_INSET)
        self.hasArt = shown and true or false
        if self.hasArt then
            self.art:Fade("deep", 0.95, 0.05)
        end
        self.art:SetShown(self.hasArt)
        self:SetSelected(self.selected)
    end

    function button.SetSelected(self, on)
        self.selected = on and true or false
        if self.hasArt then
            self.art:SetDesaturated(not self.selected)
            local shade = self.selected and 1 or 0.55
            self.art:SetVertexColor(shade, shade, shade)
        end
        DS:PaintState(self.ring, "choice", self.selected, self.label, self.glow,
            not self.hasArt and info.color or nil)
    end

    -- Greyed out with the reason under the name (a class that can't play
    -- the role); locked keeps the look but takes no clicks.
    function button.SetState(self, available, locked)
        self.available = available
        self:SetEnabled(available and not locked)
        self:SetAlpha(available and locked and DS.alpha.locked or 1)
        local faded = available and 1 or 0.4
        for _, part in ipairs({ self.icon, self.label, self.sub }) do
            part:SetAlpha(faded)
        end
    end

    button:SetScript("OnClick", function(self)
        if onToggle then
            onToggle(self, not self.selected)
        end
    end)
    button:SetSub(nil)
    button:SetSelected(false)
    return button
end

-- "Other dungeons  32  ───": a round +/- and a count; onToggle(expanded).
function DS:CreateCollapsibleHeader(parent, text, onToggle)
    local button = CreateFrame("Button", nil, parent)
    button:SetHeight(40)
    -- The design's chevron: right while folded, down while open.
    button.chevron = button:CreateTexture(nil, "ARTWORK")
    button.chevron:SetSize(15, 15)
    button.chevron:SetPoint("LEFT", S.m, 0)
    button.chevron:SetVertexColor(self:Color("gold"))
    button.label = self:Text(button, "cardTitle", ns.L[text])
    self:SetTextColor(button.label, "gold")
    button.label:SetPoint("LEFT", button.chevron, "RIGHT", S.m + 2, 0)
    button:SetFontString(button.label)
    button.count = self:CreatePill(button, "0", "goldMuted", "tag")
    button.count:SetPoint("LEFT", button.label, "RIGHT", S.m, 0)
    local line = button:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("LEFT", button.count, "RIGHT", S.m, 0)
    line:SetPoint("RIGHT", -S.m, 0)
    self:PaintGradient(line, "HORIZONTAL", "lineStrong", 1, "lineStrong", 0)
    self:Hover(button, "faint")
    function button.SetExpanded(self, on)
        self.expanded = on and true or false
        self.chevron:SetTexture(self.expanded and DS.assets.chevronDown or DS.assets.chevronRight)
    end
    function button.SetCount(self, count)
        self.count:SetText(tostring(count))
    end
    button:SetScript("OnClick", function(self)
        if onToggle then
            onToggle(not self.expanded)
        end
    end)
    button:SetExpanded(false)
    return button
end

-- Something going on (Forever Groups asking a group for an invite): a box
-- with a soft glow, a dot, a title and a line or two. SetContent(title,
-- text, look) lays it out and returns its height; look: a name in
-- DS.statusLooks.
local STATUS_PAD = 15

function DS:CreateStatusBanner(parent, width)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetWidth(width)
    frame.box = self:Box(frame, "open", "border", "card")
    frame.glow = self:GlowBox(frame, "gold", self.alpha.glow)
    frame.glow:Show()
    frame.halo = frame:CreateTexture(nil, "ARTWORK")
    frame.halo:SetTexture(self.assets.circleMask)
    frame.halo:SetSize(16, 16)
    frame.halo:SetPoint("TOPLEFT", STATUS_PAD, -STATUS_PAD - 1)
    frame.dot = frame:CreateTexture(nil, "OVERLAY")
    frame.dot:SetTexture(self.assets.circleMask)
    frame.dot:SetSize(9, 9)
    frame.dot:SetPoint("CENTER", frame.halo, "CENTER")
    local textLeft = STATUS_PAD + 16 + S.m
    frame.title = self:Text(frame, "bodyBold", "")
    frame.title:SetPoint("TOPLEFT", textLeft, -STATUS_PAD)
    frame.text = self:Text(frame, "small", "")
    self:SetTextColor(frame.text, "text")
    frame.text:SetPoint("TOPLEFT", frame.title, "BOTTOMLEFT", 0, -4)
    frame.text:SetWidth(width - textLeft - STATUS_PAD)
    frame.text:SetJustifyH("LEFT")
    frame.text:SetWordWrap(true)

    function frame.SetContent(self, title, text, lookName)
        local look = DS.statusLooks[lookName or "gold"]
        self.box:SetSurface(look.surface)
        self.box:SetEdge(look.edge)
        self.glow:SetColor(look.glow, DS.alpha[look.glowAlpha])
        self.halo:SetVertexColor(DS:Color(look.dot, 0.3))
        self.dot:SetVertexColor(DS:Color(look.dot))
        DS:SetTextColor(self.title, look.title)
        self.title:SetText(title or "")
        self.text:SetText(text or "")
        local height = STATUS_PAD + (self.title:GetStringHeight() or 14) + 4
            + (self.text:GetStringHeight() or 14) + STATUS_PAD
        self:SetHeight(height)
        return height
    end
    return frame
end

-- A quiet note with an icon before it ("Settings are locked while
-- searching"): a dark rounded box, the icon in muted gold, the text wrapped.
-- width: the box's; it grows to fit the text.
function DS:CreateNotice(parent, icon, text, width)
    local pad, size = S.l + 2, 16
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetWidth(width)
    frame.box = self:Box(frame, "row", "line", "card")
    frame.icon = frame:CreateTexture(nil, "ARTWORK")
    frame.icon:SetTexture(icon)
    frame.icon:SetSize(size, size)
    frame.icon:SetVertexColor(self:Color("goldMuted"))
    frame.icon:SetPoint("LEFT", pad, 0)
    frame.text = self:Text(frame, "small", text and ns.L[text])
    self:SetTextColor(frame.text, "textMuted")
    frame.text:SetJustifyH("LEFT")
    frame.text:SetWordWrap(true)
    frame.text:SetWidth(width - 2 * pad - size - S.l)
    frame.text:SetPoint("LEFT", frame.icon, "RIGHT", S.l, 0)
    function frame.SetText(self, value)
        self.text:SetText(ns.L[value])
        self:SetHeight(math.ceil(self.text:GetStringHeight() or 30) + 2 * pad)
    end
    frame:SetHeight(math.ceil(frame.text:GetStringHeight() or 30) + 2 * pad)
    return frame
end

-- A scrolling area: content in a child frame that grows with what is laid
-- out in it; the mouse wheel and WoW's minimal scroll bar move it.
function DS:CreateScrollArea(parent)
    local scroll = CreateFrame("ScrollFrame", nil, parent)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(1, 1)
    scroll:SetScrollChild(content)
    scroll.content = content
    scroll.offset = 0
    local ok, bar = pcall(CreateFrame, "EventFrame", nil, parent, "MinimalScrollBar")
    if ok and bar and type(bar.SetScrollPercentage) == "function" and type(bar.RegisterCallback) == "function" then
        scroll.bar = bar
        bar:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", -4, -4)
        bar:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", -4, 4)
        -- Room between the arrows and the track: its own anchors moved in.
        local track = bar.Track
        if type(track) == "table" and track.GetNumPoints and track.GetPoint then
            local points = {}
            for i = 1, track:GetNumPoints() do
                points[i] = { track:GetPoint(i) }
            end
            track:ClearAllPoints()
            for _, p in ipairs(points) do
                local y = p[5] or 0
                if type(p[1]) == "string" and p[1]:find("TOP") then
                    y = y - S.xs
                elseif type(p[1]) == "string" and p[1]:find("BOTTOM") then
                    y = y + S.xs
                end
                track:SetPoint(p[1], p[2], p[3], p[4] or 0, y)
            end
        end
        local events = _G.BaseScrollBoxEvents
        bar:RegisterCallback((events and events.OnScroll) or "OnScroll", function(_, percentage)
            if scroll.painting then
                return
            end
            scroll:SetOffset((tonumber(percentage) or 0) * scroll:Range())
        end, scroll)
        bar:Hide()
    elseif ok and bar then
        bar:Hide()
    end
    function scroll.Range(self)
        local height = self:GetHeight() or 0
        return math.max(0, (self.contentHeight or 0) - height)
    end
    function scroll.SetOffset(self, offset)
        self.offset = math.max(0, math.min(offset, self:Range()))
        self:SetVerticalScroll(self.offset)
        if self.bar then
            local range = self:Range()
            self.painting = true
            self.bar:SetShown(range > 0)
            if range > 0 then
                local height = self:GetHeight() or 1
                self.bar:SetVisibleExtentPercentage(height / (height + range))
                self.bar:SetPanExtentPercentage(math.min(1, 30 / range))
                self.bar:SetScrollPercentage(self.offset / range)
            end
            self.painting = false
        end
    end
    -- How tall the content is after a layout.
    function scroll.SetContentHeight(self, height)
        self.contentHeight = height
        content:SetHeight(math.max(1, height))
        local width = self:GetWidth()
        if type(width) == "number" and width > 1 then
            content:SetWidth(width)
        end
        -- WoW draws a scroll child only within the area it last measured.
        if self.UpdateScrollChildRect then
            self:UpdateScrollChildRect()
        end
        self:SetOffset(self.offset)
    end
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        self:SetOffset(self.offset - delta * 30)
    end)
    -- Its width is known only once WoW has laid the window out.
    scroll:SetScript("OnSizeChanged", function(self, width)
        if type(width) == "number" and width > 1 then
            content:SetWidth(width)
        end
        if self.UpdateScrollChildRect then
            self:UpdateScrollChildRect()
        end
    end)
    return scroll
end
