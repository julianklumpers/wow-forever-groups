local _, ns = ...

local Widgets = ns.Widgets

-- The list under the playstyle dropdown: each playstyle with its words, the
-- chosen one ticked. Closes on a choice, Escape or a click elsewhere.
local PlaystyleMenu = {}

local WIDTH = 260
local ITEM_HEIGHT = 35
-- Padded as the design's popovers: 6, options 0 10.
local PAD, ITEM_PAD = ns.DS.space.s, ns.DS.space.ml

local menu

local function build()
    menu = CreateFrame("Frame", "ForeverGroupsPlaystyleMenu", UIParent)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    ns.DS:Box(menu, "popover", "border", "card")
    menu.items = {}
    for i, id in ipairs(ns.Playstyle.ORDER) do
        local item = CreateFrame("Button", nil, menu)
        item:SetSize(WIDTH - 2 * PAD, ITEM_HEIGHT)
        item:SetPoint("TOPLEFT", PAD, -PAD - (i - 1) * ITEM_HEIGHT)
        item:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        item.check = item:CreateTexture(nil, "ARTWORK")
        item.check:SetSize(15, 15)
        item.check:SetPoint("TOPLEFT", ITEM_PAD, -4)
        item.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
        item.label = Widgets.text(item, "GameFontHighlightSmall")
        item.label:SetPoint("TOPLEFT", ITEM_PAD + 15 + ns.DS.space.s, -4)
        item.label:SetText(ns.Playstyle.word(id))
        item.note = Widgets.text(item, "GameFontDisableSmall")
        item.note:SetPoint("TOPLEFT", ITEM_PAD + 15 + ns.DS.space.s, -19)
        item.note:SetWidth(WIDTH - 2 * PAD - 2 * ITEM_PAD - 15 - ns.DS.space.s)
        item.note:SetWordWrap(false)
        item.note:SetText(ns.Playstyle.partnersText(id))
        item.playstyle = id
        menu.items[i] = item
    end
    menu:SetSize(WIDTH, 2 * PAD + #ns.Playstyle.ORDER * ITEM_HEIGHT)
    table.insert(UISpecialFrames, "ForeverGroupsPlaystyleMenu")
    pcall(menu.RegisterEvent, menu, "GLOBAL_MOUSE_DOWN")
    menu:SetScript("OnEvent", function(self)
        if self:IsShown() and not self:IsMouseOver() and not (self.owner and self.owner:IsMouseOver()) then
            self:Hide()
        end
    end)
    menu:Hide()
end

-- owner: the dropdown button; onPick(id) runs with the chosen playstyle.
function PlaystyleMenu.toggle(owner, onPick)
    if not menu then
        build()
    end
    if menu:IsShown() then
        menu:Hide()
        return
    end
    local mine = ns.Playstyle.mine()
    for _, item in ipairs(menu.items) do
        item.check:SetShown(item.playstyle == mine)
        item:SetScript("OnClick", function(self)
            menu:Hide()
            onPick(self.playstyle)
        end)
    end
    menu.owner = owner
    menu:ClearAllPoints()
    menu:SetPoint("TOPRIGHT", owner, "BOTTOMRIGHT", 0, -2)
    menu:Show()
end

function PlaystyleMenu.hide()
    if menu then
        menu:Hide()
    end
end

ns.PlaystyleMenu = PlaystyleMenu
