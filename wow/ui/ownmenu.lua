local _, ns = ...

local Widgets = ns.Widgets

-- With WoW's Gamepad UI on, any WoW menu an addon opens taints Blizzard's
-- gamepad manager: closing it then raises ADDON_ACTION_FORBIDDEN
-- 'SetPreferredGamepadInteractTarget()' and the controller's interact button
-- stays blocked until a reload. So while the Gamepad UI is on, the same menu
-- generators fill this list of ours instead (the parts of WoW's menu
-- description the addon uses: titles, buttons with a submenu, checks, radios,
-- dividers, spacers, tooltips). No Escape: UISpecialFrames is read by the
-- Gamepad UI's own closing of windows.
local OwnMenu = {}

local ITEM_HEIGHT, PAD, ITEM_PAD, CHECK = 20, 6, 10, 14
local MIN_WIDTH, SUBMENU_ARROW = 120, 16

local OPEN, REFRESH, CLOSE = 1, 2, 3

local panels = {}
local state

function OwnMenu.active()
    if type(InputUtil) ~= "table" or type(InputUtil.IsGamepadUIEnabled) ~= "function" then
        return false
    end
    local ok, on = pcall(InputUtil.IsGamepadUIEnabled)
    return ok and on == true
end

local function response(value)
    if type(MenuResponse) == "table" then
        if value == MenuResponse.Refresh then
            return REFRESH
        elseif value == MenuResponse.Close or value == MenuResponse.CloseAll then
            return CLOSE
        elseif value == MenuResponse.Open then
            return OPEN
        end
    end
    return nil
end

-- A description that records what the generator adds, in order.
local function newDescription(entry)
    local description = entry or {}
    description.entries = {}
    local function add(kind, fields)
        local child = newDescription(fields)
        child.kind = kind
        description.entries[#description.entries + 1] = child
        return child
    end
    function description.CreateTitle(_, text)
        return add("title", { text = text })
    end
    function description.CreateButton(_, text, callback, data)
        return add("button", { text = text, callback = callback, data = data })
    end
    function description.CreateCheckbox(_, text, isSelected, setSelected, data)
        return add("check", { text = text, isSelected = isSelected, callback = setSelected, data = data })
    end
    function description.CreateRadio(_, text, isSelected, setSelected, data)
        return add("radio", { text = text, isSelected = isSelected, callback = setSelected, data = data })
    end
    function description.CreateDivider()
        return add("divider", {})
    end
    function description.CreateSpacer(_, extent)
        return add("spacer", { extent = extent })
    end
    function description.SetTooltip(_, fn)
        description.tooltip = fn
    end
    function description.SetEnabled(_, enabled)
        description.enabled = enabled
    end
    function description.AddInitializer(_, fn)
        description.initializers = description.initializers or {}
        description.initializers[#description.initializers + 1] = fn
    end
    function description.AddMenuAcquiredCallback() end
    return description
end

local function isEnabled(entry)
    if type(entry.enabled) == "function" then
        return entry.enabled(entry) and true or false
    end
    return entry.enabled ~= false
end

local function isTicked(entry)
    return entry.isSelected ~= nil and entry.isSelected(entry.data) and true or false
end

local hideFrom

local function onGlobalMouseDown()
    if not state then
        return
    end
    for depth = 1, #panels do
        if panels[depth]:IsShown() and panels[depth]:IsMouseOver() then
            return
        end
    end
    if state.owner and state.owner.IsMouseOver and state.owner:IsMouseOver() then
        return
    end
    OwnMenu.hide()
end

local function panel(depth)
    if panels[depth] then
        return panels[depth]
    end
    local frame = CreateFrame("Frame", depth == 1 and "ForeverGroupsOwnMenu" or nil, UIParent)
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    ns.DS:Box(frame, "popover", "border", "card")
    frame.items = {}
    if depth == 1 then
        pcall(frame.RegisterEvent, frame, "GLOBAL_MOUSE_DOWN")
        frame:SetScript("OnEvent", onGlobalMouseDown)
        frame:SetScript("OnUpdate", function()
            local owner = state and state.owner
            if owner and owner.IsVisible and not owner:IsVisible() then
                OwnMenu.hide()
            end
        end)
    end
    frame:Hide()
    panels[depth] = frame
    return frame
end

local function item(frame, i)
    local button = frame.items[i]
    if button then
        return button
    end
    button = CreateFrame("Button", nil, frame)
    button:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    button.check = button:CreateTexture(nil, "ARTWORK")
    button.check:SetSize(CHECK, CHECK)
    button.check:SetPoint("LEFT", ITEM_PAD, 0)
    button.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    button.fontString = Widgets.text(button, "GameFontHighlightSmall")
    button.label = button.fontString
    button.arrow = Widgets.text(button, "GameFontHighlightSmall")
    button.arrow:SetPoint("RIGHT", -ITEM_PAD, 0)
    button.arrow:SetText(">")
    button.line = button:CreateTexture(nil, "ARTWORK")
    button.line:SetPoint("LEFT", ITEM_PAD, 0)
    button.line:SetPoint("RIGHT", -ITEM_PAD, 0)
    button.line:SetHeight(1)
    button.line:SetColorTexture(1, 1, 1, 0.15)
    button:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    frame.items[i] = button
    return button
end

local function hasEntries(entry)
    return entry.entries and #entry.entries > 0
end

local paint

local function act(entry, depth)
    if entry.kind == "button" and hasEntries(entry) then
        paint(entry, depth + 1, state.items[depth][entry])
        return
    end
    local result = entry.callback and entry.callback(entry.data)
    local next = response(result)
    if next == nil then
        next = entry.kind == "check" and REFRESH or CLOSE
    end
    if not state then
        return
    end
    if next == CLOSE then
        OwnMenu.hide()
    elseif next == REFRESH then
        OwnMenu.refresh()
    end
end

local function styleItem(button, entry, depth, enabled)
    local font = entry.kind == "title" and "GameFontNormalSmall" or "GameFontHighlightSmall"
    button.fontString:SetFontObject(Widgets.font and Widgets.font(font) or font)
    if entry.kind == "title" then
        button.fontString:SetTextColor(1, 0.82, 0)
    elseif enabled then
        button.fontString:SetTextColor(1, 1, 1)
    else
        button.fontString:SetTextColor(0.5, 0.5, 0.5)
    end
    local tickable = entry.kind == "check" or entry.kind == "radio"
    button.check:SetShown(tickable and isTicked(entry))
    button.leftTexture1 = button.check
    button.fontString:ClearAllPoints()
    button.fontString:SetPoint("LEFT", tickable and (ITEM_PAD + CHECK + 4) or ITEM_PAD, 0)
    button.fontString:SetText(entry.text or "")
    button.fontString:SetShown(entry.text ~= nil)
    button.arrow:SetShown(entry.kind == "button" and hasEntries(entry))
    button.line:SetShown(entry.kind == "divider")
    for _, fn in ipairs(entry.initializers or {}) do
        pcall(fn, button, entry, panels[depth])
    end
end

-- Draws entry's list as panel depth, beside anchor (the item it hangs
-- under) or under the owner.
function paint(entry, depth, anchor)
    hideFrom(depth)
    local frame = panel(depth)
    state.items[depth] = {}
    local y, width = PAD, MIN_WIDTH
    for i, child in ipairs(entry.entries) do
        local button = item(frame, i)
        local enabled = isEnabled(child)
        local height = ITEM_HEIGHT
        if child.kind == "spacer" then
            height = tonumber(child.extent) or 6
        elseif child.kind == "divider" then
            height = 9
        end
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", PAD, -y)
        button:SetHeight(height)
        styleItem(button, child, depth, enabled)
        local clickable = enabled and (child.kind == "button" or child.kind == "check" or child.kind == "radio")
        button:EnableMouse(child.kind ~= "spacer" and child.kind ~= "divider")
        button:SetScript("OnClick", clickable and function()
            act(child, depth)
        end or nil)
        button:SetScript("OnEnter", function(self)
            if child.kind == "button" and hasEntries(child) and enabled then
                paint(child, depth + 1, self)
            elseif panels[depth + 1] and panels[depth + 1]:IsShown() then
                hideFrom(depth + 1)
            end
            if child.tooltip and GameTooltip then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                pcall(child.tooltip, GameTooltip, child)
                GameTooltip:Show()
            end
        end)
        button:Show()
        state.items[depth][child] = button
        local textWidth = child.text and button.fontString:GetStringWidth() or 0
        local extra = (child.kind == "check" or child.kind == "radio") and (CHECK + 4) or 0
        if child.kind == "button" and hasEntries(child) then
            extra = SUBMENU_ARROW
        end
        width = math.max(width, math.ceil(textWidth or 0) + extra + 2 * ITEM_PAD)
        y = y + height
    end
    for i = #entry.entries + 1, #frame.items do
        frame.items[i]:Hide()
    end
    for i = 1, #entry.entries do
        frame.items[i]:SetWidth(width)
    end
    frame:SetSize(width + 2 * PAD, y + PAD)
    frame:SetScale(state.scale)
    frame:SetFrameLevel((panels[depth - 1] and panels[depth - 1]:GetFrameLevel() or 1) + 10)
    frame:ClearAllPoints()
    if anchor then
        frame:SetPoint("TOPLEFT", anchor, "TOPRIGHT", PAD, PAD)
    else
        frame:SetPoint("TOPLEFT", state.owner, "BOTTOMLEFT", 0, -2)
    end
    frame:Show()
    state.open[depth] = entry
end

function hideFrom(depth)
    for i = depth, #panels do
        panels[i]:Hide()
        if state then
            state.open[i] = nil
            state.items[i] = nil
        end
    end
end

local function generate()
    local root = newDescription()
    local ok, err = pcall(state.generator, state.owner, root)
    if not ok and ns.Log then
        ns.Log.debug("own menu: %s", tostring(err))
    end
    return root
end

local function ownerScale(owner)
    local scale = owner and owner.GetEffectiveScale and owner:GetEffectiveScale()
    local base = UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()
    if type(scale) == "number" and type(base) == "number" and base > 0 then
        return scale / base
    end
    return 1
end

-- Opens generator(owner, root)'s menu under owner, or closes it when it is
-- already open there.
function OwnMenu.toggle(owner, generator)
    if state and state.owner == owner and panels[1] and panels[1]:IsShown() then
        OwnMenu.hide()
        return
    end
    OwnMenu.open(owner, generator)
end

function OwnMenu.open(owner, generator)
    OwnMenu.hide()
    state = { owner = owner, generator = generator, scale = ownerScale(owner), open = {}, items = {} }
    paint(generate(), 1)
end

-- Builds the menu again (a choice changed what it shows), keeping its open
-- submenus open.
function OwnMenu.refresh()
    if not state then
        return
    end
    local path = {}
    for depth = 2, #panels do
        local parent, open = state.open[depth - 1], state.open[depth]
        if not (parent and open) then
            break
        end
        for i, child in ipairs(parent.entries) do
            if child == open then
                path[#path + 1] = i
            end
        end
    end
    local entry = generate()
    paint(entry, 1)
    for depth, index in ipairs(path) do
        local child = entry.entries[index]
        if not (child and hasEntries(child)) then
            break
        end
        paint(child, depth + 1, state.items[depth][child])
        entry = child
    end
end

function OwnMenu.hide()
    local was = state
    state = nil
    for i = 1, #panels do
        panels[i]:Hide()
    end
    if was and GameTooltip and GameTooltip.Hide then
        GameTooltip:Hide()
    end
end

function OwnMenu.isOpen(owner)
    return state ~= nil and (owner == nil or state.owner == owner) and panels[1] ~= nil and panels[1]:IsShown()
end

-- WoW's dropdown button with generator as its menu, opening our list
-- instead while the Gamepad UI is on. Its mouse down opens WoW's menu
-- through SetMenuOpen (Blizzard_Menu/DropdownButton.lua), so that is where
-- the list takes over.
function OwnMenu.setup(button, generator)
    button:SetupMenu(generator)
    button.ownMenuGenerator = generator
    local native = button.SetMenuOpen
    button.SetMenuOpen = function(self, open, ...)
        if OwnMenu.active() then
            if open then
                OwnMenu.toggle(self, generator)
            elseif OwnMenu.isOpen(self) then
                OwnMenu.hide()
            end
            return
        end
        if native then
            return native(self, open, ...)
        end
    end
end

-- Opens button's menu again: our list while the Gamepad UI is on, else WoW's.
function OwnMenu.reopen(button)
    if OwnMenu.active() then
        if button.ownMenuGenerator then
            OwnMenu.open(button, button.ownMenuGenerator)
        end
    elseif type(button.OpenMenu) == "function" then
        pcall(button.OpenMenu, button)
    end
end

-- Closes button's menu, ours or WoW's. WoW's only while it is open: closing
-- it from here otherwise still runs its close (and the gamepad manager's).
function OwnMenu.close(button)
    if OwnMenu.isOpen(button) then
        OwnMenu.hide()
    end
    if type(button.CloseMenu) ~= "function" then
        return
    end
    if type(button.IsMenuOpen) == "function" then
        local ok, open = pcall(button.IsMenuOpen, button)
        if ok and not open then
            return
        end
    end
    pcall(button.CloseMenu, button)
end

-- A menu at owner, as WoW's context menus (MenuUtil.CreateContextMenu):
-- false when neither ours (Gamepad UI) nor WoW's could open.
function OwnMenu.context(owner, generator)
    if OwnMenu.active() then
        OwnMenu.toggle(owner, generator)
        return true
    end
    if type(MenuUtil) == "table" and type(MenuUtil.CreateContextMenu) == "function" then
        return (pcall(MenuUtil.CreateContextMenu, owner, generator))
    end
    return false
end

ns.OwnMenu = OwnMenu
