local _, ns = ...

local L = ns.L

local W = ns.WindowParts
local Widgets = ns.Widgets
local PartyLevels = ns.PartyLevels
local PAD = W.PAD
local ui = W.ui

-- "Limit levels" under "Lead a group" (Dungeons and Quests tabs): a switch
-- with the lowest and highest level (a default in grey, a typed level in
-- white), and a warning per ticked dungeon the limit leaves no level of
-- (wow/partylevels.lua).
local BOX_WIDTH, BOX_HEIGHT = 44, ns.DS.size.levelBox

local function levelBox(side)
    local DS = ns.DS
    local box = CreateFrame("EditBox", nil, W.content, "InputBoxTemplate")
    box:SetSize(BOX_WIDTH, BOX_HEIGHT)
    -- A dark rounded field of the design instead of WoW's input box.
    for _, key in ipairs({ "Left", "Middle", "Right" }) do
        if type(box[key]) == "table" and box[key].Hide then
            box[key]:Hide()
        end
    end
    DS:Box(box, "field", "line")
    if box.SetFontObject then
        box:SetFontObject(DS:GetFont("body"))
    end
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(2)
    box:SetJustifyH("CENTER")
    local function save(self)
        if self:GetText() == self.shownText then
            return
        end
        PartyLevels.set(side, self:GetText())
        ns.Window.refresh()
    end
    box:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
    end)
    box:SetScript("OnEditFocusLost", save)
    box:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    return box
end

function W.buildLevels()
    ui.levelsToggle = Widgets.check(W.content, "Limit levels", function(self)
        PartyLevels.setOn(self:GetChecked())
        ns.Window.refresh()
    end)
    ui.levelsToggle:SetSize(23, 23)
    Widgets.tooltip(ui.levelsToggle, "Limit levels", "Only players from the lowest to the highest level join your "
        .. "group, for every dungeon or quest you ticked: from Forever Groups' queue and from WoW's Group Finder. "
        .. "At first the levels of the dungeons you ticked (on the Quests tab your level, 3 either way, in grey); "
        .. "a level you type stays. Empty a box to go back.")
    ui.levelsFrom = Widgets.text(W.content, "GameFontHighlightSmall")
    ui.levelsFrom:SetText(L["from"])
    ui.levelsMin = levelBox("min")
    ui.levelsTo = Widgets.text(W.content, "GameFontHighlightSmall")
    ui.levelsTo:SetText(L["to"])
    ui.levelsMax = levelBox("max")
    ui.levelsWarning = Widgets.text(W.content, "GameFontNormalSmall")
    ui.levelsWarning:SetTextColor(ns.DS:Color("levelHard"))
    ui.levelsWarning:SetWidth(W.CONTENT - 23)
    ui.levelsWarning:SetJustifyH("LEFT")
    -- The party title line's right edge, and the thin line before the limit.
    ui.levelsAnchor = CreateFrame("Frame", nil, W.content)
    ui.levelsAnchor:SetSize(1, 1)
    ui.levelsDivider = W.content:CreateTexture(nil, "ARTWORK")
    ui.levelsDivider:SetSize(1, 19)
    ui.levelsDivider:SetColorTexture(ns.DS:Color("lineStrong"))
    ui.levelsDivider:Hide()
    -- "Nearby only" on the same line, Dungeons tab only (wow/filler.lua's
    -- Filler.tooFar), after a thin line of its own.
    ui.nearToggle = Widgets.check(W.content, "Nearby only", function(self)
        ns.charDb.nearOnly = self:GetChecked() and true or nil
        ns.Window.refresh()
    end)
    ui.nearToggle:SetSize(23, 23)
    ui.nearDivider = W.content:CreateTexture(nil, "ARTWORK")
    ui.nearDivider:SetSize(1, 19)
    ui.nearDivider:SetColorTexture(ns.DS:Color("lineStrong"))
    Widgets.tooltip(ui.nearToggle, "Nearby only", "Only players in the dungeon's zone or a zone "
        .. "bordering it are invited from WoW's Group Finder: nobody further away, on another continent or whose "
        .. "zone WoW doesn't show, and it doesn't widen to zones further away over time. Players who whisper you "
        .. "or apply to your group are still invited. Your group may take longer to fill.")
    W.hideLevels()
end

-- The level limit and "Nearby only" go together: shown while the player
-- builds the group.
function W.hideLevels()
    if not ui.levelsToggle then
        return
    end
    for _, widget in ipairs({ ui.levelsToggle, ui.levelsFrom, ui.levelsMin, ui.levelsTo, ui.levelsMax,
        ui.levelsWarning, ui.levelsDivider, ui.nearToggle, ui.nearDivider }) do
        widget:Hide()
    end
end

local function paintNear(tab)
    local shown = tab == "dungeons"
    ui.nearToggle:SetShown(shown)
    ui.nearDivider:SetShown(shown)
    if shown then
        ui.nearToggle:SetChecked(ns.charDb.nearOnly == true)
        Widgets.setEnabled(ui.nearToggle, not W.locked(tab))
    end
    return shown
end

local function boxText(level)
    return level and level > 0 and tostring(level) or ""
end

local function paintBoxes(tab)
    local limit, typed = PartyLevels.limit(tab)
    for side, box in pairs({ min = ui.levelsMin, max = ui.levelsMax }) do
        if not box:HasFocus() then
            box.shownText = boxText(limit[side])
            box:SetText(box.shownText)
        end
        if typed[side] then
            box:SetTextColor(ns.DS:Color("text"))
        else
            box:SetTextColor(ns.DS:Color("textDim"))
        end
    end
end

-- On the party's title line, at its right: [x] Limit levels [13] to [18].
-- Returns the leftmost part, for what goes before it.
function W.layoutLevelsInline(y, tab)
    tab = tab or "dungeons"
    if not PartyLevels.isBuilder(tab) then
        W.hideLevels()
        return ui.levelsAnchor
    end
    local on = PartyLevels.isOn()
    local locked = W.locked(tab)
    ui.levelsToggle:Show()
    ui.levelsToggle:SetChecked(on)
    for _, widget in ipairs({ ui.levelsToggle, ui.levelsMin, ui.levelsMax }) do
        Widgets.setEnabled(widget, not locked)
    end
    ui.levelsFrom:Hide()
    ui.levelsWarning:Hide()
    for _, widget in ipairs({ ui.levelsMin, ui.levelsTo, ui.levelsMax }) do
        widget:SetShown(on)
    end
    local middle = y - 13
    ui.levelsAnchor:ClearAllPoints()
    ui.levelsAnchor:SetPoint("RIGHT", W.content, "TOPRIGHT", W.RIGHT_OFFSET, middle)
    local after = ui.levelsAnchor
    if paintNear(tab) then
        ui.nearToggle:ClearAllPoints()
        ui.nearToggle:SetPoint("RIGHT", ui.levelsAnchor, "RIGHT",
            -(math.ceil(ui.nearToggle.label:GetStringWidth() or 60) + 1), 0)
        ui.nearDivider:ClearAllPoints()
        ui.nearDivider:SetPoint("RIGHT", ui.nearToggle, "LEFT", -10, 0)
        after = ui.nearDivider
    end
    if on then
        paintBoxes(tab)
        ui.levelsMax:ClearAllPoints()
        ui.levelsMax:SetPoint("RIGHT", after, after == ui.levelsAnchor and "RIGHT" or "LEFT",
            after == ui.levelsAnchor and 0 or -10, 0)
        ui.levelsTo:ClearAllPoints()
        ui.levelsTo:SetPoint("RIGHT", ui.levelsMax, "LEFT", -8, 0)
        ui.levelsMin:ClearAllPoints()
        ui.levelsMin:SetPoint("RIGHT", ui.levelsTo, "LEFT", -8, 0)
        after = ui.levelsMin
    end
    local label = math.ceil(ui.levelsToggle.label:GetStringWidth() or 60)
    ui.levelsToggle:ClearAllPoints()
    ui.levelsToggle:SetPoint("RIGHT", after, after == ui.levelsAnchor and "RIGHT" or "LEFT",
        -(label + 1 + 10), 0)
    ui.levelsDivider:ClearAllPoints()
    ui.levelsDivider:SetPoint("RIGHT", ui.levelsToggle, "LEFT", -10, 0)
    ui.levelsDivider:Show()
    return ui.levelsDivider
end

-- Under the party: why a ticked dungeon has nobody in the level limit.
function W.layoutLevelsWarning(y, tab, dungeonIds)
    if not (PartyLevels.isBuilder(tab) and PartyLevels.isOn()) then
        return y
    end
    local outside = PartyLevels.outside(dungeonIds)
    if #outside == 0 then
        return y
    end
    local names = {}
    for i, dungeon in ipairs(outside) do
        names[i] = string.format("%s (%d-%d)", dungeon.name, dungeon.min, dungeon.max)
    end
    ui.levelsWarning:SetText(string.format(L["Nobody fits your level limit for: %s"], table.concat(names, ", ")))
    W.place(ui.levelsWarning, PAD, y)
    ui.levelsWarning:Show()
    return y - math.ceil(ui.levelsWarning:GetStringHeight() or 14) - 8
end

-- tab: "dungeons" or "quests"; dungeonIds: the ticked dungeons, for the
-- warning. Returns the new y.
function W.layoutLevels(y, tab, dungeonIds)
    if not PartyLevels.isBuilder(tab) then
        W.hideLevels()
        return y
    end
    local on = PartyLevels.isOn()
    local locked = W.locked(tab)
    ui.levelsToggle:Show()
    ui.levelsToggle:SetChecked(on)
    for _, widget in ipairs({ ui.levelsToggle, ui.levelsMin, ui.levelsMax }) do
        Widgets.setEnabled(widget, not locked)
    end
    W.place(ui.levelsToggle, PAD - W.CHECK_INSET, y)
    for _, widget in ipairs({ ui.levelsFrom, ui.levelsMin, ui.levelsTo, ui.levelsMax }) do
        widget:SetShown(on)
    end
    ui.levelsWarning:Hide()
    if paintNear(tab) then
        ui.nearDivider:ClearAllPoints()
        if on then
            ui.nearDivider:SetPoint("LEFT", ui.levelsMax, "RIGHT", 10, 0)
        else
            ui.nearDivider:SetPoint("LEFT", ui.levelsToggle.label, "RIGHT", 10, 0)
        end
        ui.nearToggle:ClearAllPoints()
        ui.nearToggle:SetPoint("LEFT", ui.nearDivider, "RIGHT", 10, 0)
    end
    if not on then
        return y - 26
    end
    local limit, typed = PartyLevels.limit(tab)
    for side, box in pairs({ min = ui.levelsMin, max = ui.levelsMax }) do
        if not box:HasFocus() then
            box.shownText = boxText(limit[side])
            box:SetText(box.shownText)
        end
        if typed[side] then
            box:SetTextColor(ns.DS:Color("text"))
        else
            box:SetTextColor(ns.DS:Color("textDim"))
        end
    end
    ui.levelsFrom:ClearAllPoints()
    ui.levelsFrom:SetPoint("LEFT", ui.levelsToggle.label, "RIGHT", 11, 0)
    ui.levelsMin:ClearAllPoints()
    ui.levelsMin:SetPoint("LEFT", ui.levelsFrom, "RIGHT", 10, 0)
    ui.levelsTo:ClearAllPoints()
    ui.levelsTo:SetPoint("LEFT", ui.levelsMin, "RIGHT", 8, 0)
    ui.levelsMax:ClearAllPoints()
    ui.levelsMax:SetPoint("LEFT", ui.levelsTo, "RIGHT", 10, 0)
    y = y - 26
    local outside = tab == "dungeons" and PartyLevels.outside(dungeonIds) or {}
    if #outside > 0 then
        local names = {}
        for i, dungeon in ipairs(outside) do
            names[i] = string.format("%s (%d-%d)", dungeon.name, dungeon.min, dungeon.max)
        end
        ui.levelsWarning:SetText(string.format(L["Nobody fits your level limit for: %s"], table.concat(names, ", ")))
        W.place(ui.levelsWarning, PAD + 22, y + 2)
        ui.levelsWarning:Show()
        y = y - math.ceil(ui.levelsWarning:GetStringHeight() or 14) - 6
    end
    return y
end
