local _, ns = ...

local L = ns.L

local W = ns.WindowParts
local Widgets = ns.Widgets
local Compose = ns.Compose
local QuestCompose = ns.QuestCompose
local ui = W.ui

-- The leader's places on the Quests tab, as the dungeon composer draws them
-- (wow/ui/window/compose.lua): "Your party" with the group's size and what
-- the ticked quests suggest, then five places side by side: the player and
-- the party, players invited, and the open places, each a dropdown with "Any
-- class", the classes and "Not needed" (closed: it stays empty). Only while
-- the player builds the group (wow/questcompose.lua).
local CARD_GAP = W.SPACE.ml
local PLACES = 5
local cards = {}
W.questComposeCards = cards

local SOURCE = {
    masks = function()
        return QuestCompose.masks()
    end,
    classes = function()
        return { unpack(Compose.CLASSES) }
    end,
    isClosed = function(place)
        return QuestCompose.closed()[place] == true
    end,
    canClose = function(place)
        return QuestCompose.canClose(place)
    end,
    setClosed = function(place, on)
        QuestCompose.setClosed(place, on)
        ns.Window.refresh()
    end,
}

local function changed(place, classes)
    QuestCompose.setClasses(place, classes)
    ns.Window.refresh()
end

function W.buildQuestCompose()
    local DS = ns.DS
    ui.questComposeTitle = DS:CreateSectionHeader(W.content, "Your party", "")
    ui.questComposeTitle:SetSize(W.CONTENT, 23)
    ui.questComposeTitle:EnableMouse(true)
    local note = ui.questComposeTitle.subtitle
    note:SetFontObject(DS:GetFont("caption"))
    note:ClearAllPoints()
    note:SetPoint("LEFT", ui.questComposeTitle.title, "RIGHT", DS.space.l, 0)
    Widgets.tooltip(ui.questComposeTitle, "Choose the classes in my party", "Choose the classes you want for each "
        .. "open place, or Not needed for a place you want to leave empty. Forever Groups then only puts players "
        .. "of those classes in your group, from its queue and from WoW's Group Finder.")
    ui.questComposeReset = DS:CreateButton(W.content, "Reset", "ghost", nil, DS.size.smallButton)
    ui.questComposeReset.label:SetFontObject(DS:GetFont("smallBold"))
    DS:SetTextColor(ui.questComposeReset.label, "goldMuted")
    ui.questComposeReset:SetScript("OnClick", function()
        QuestCompose.reset()
        ns.ClassMenu.hide()
        ns.Window.refresh()
    end)
    for place = 1, PLACES do
        local card = W.newClassCard(W.content, function(self)
            return self.open and self.place or nil
        end, changed, true, SOURCE)
        card.place = place
        card:HookScript("OnEnter", function(self)
            if GameTooltip and self.closed and self:IsEnabled() then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(L["Add a place"])
                GameTooltip:AddLine(L["Click and choose Any class or the classes you want: the group gets one player "
                    .. "more."], 1, 1, 1, true)
                GameTooltip:Show()
            end
        end)
        card:HookScript("OnLeave", function()
            if GameTooltip then
                GameTooltip:Hide()
            end
        end)
        cards[place] = card
    end
    W.hideQuestCompose()
end

function W.hideQuestCompose()
    if not ui.questComposeTitle then
        return
    end
    ui.questComposeTitle:Hide()
    ui.questComposeReset:Hide()
    for _, card in ipairs(cards) do
        card:Hide()
        W.closeClassCard(card)
    end
end

-- "Your quests suggest 3 players", "... 3-5 players", or nil.
local function suggestion()
    local low, high = QuestCompose.suggested(W.tickedQuestKeys())
    if not low then
        return nil
    elseif low == high then
        return string.format(L["Your quests suggest %d players"], low)
    end
    return string.format(L["Your quests suggest %d-%d players"], low, high)
end

local function paintPerson(card, person, width)
    return W.paintPortrait(card, { role = "D", kind = "member",
        member = { name = person.name, self = person.self, classToken = person.class, role = "D",
            specIndex = person.self and (ns.Spec.current() or {}).index or ns.Spec.indexOf(person.name) },
        title = person.self and L["You"] or person.name, titleColor = { ns.DS:ClassColor(person.class) },
        titleIcon = person.class }, width)
end

local function paintComing(card, coming, width)
    local class = coming.class
    local look = { role = "D", kind = "invite", title = coming.name or L["Invited"], titleIcon = class,
        titleColor = class and { ns.DS:ClassColor(class) } or "textMuted",
        sub = L["Invited"], subColor = "gold" }
    if class then
        local r, g, b = ns.DS:ClassColor(class)
        look.fill = { r * 0.45, g * 0.45, b * 0.45, 1 }
    end
    return W.paintPortrait(card, look, width)
end

local function paintOpen(card, place, width)
    local closed = QuestCompose.closed()[place]
    local classes = Compose.classesOf(QuestCompose.masks()[place] or 0)
    local look = { role = "D", arrow = true }
    if closed then
        -- Inviting a click: a "+" and "Add a place", what it is now under it.
        look.kind, look.plus = "open", true
        look.title, look.titleColor = L["Add a place"], "goldMuted"
        look.sub, look.subColor = L["Not needed"], "textDim"
    elseif #classes == 0 then
        look.kind, look.plus = "open", true
        look.title, look.titleColor = L["Any class"], "textMuted"
    else
        look.kind, look.classes = "wished", classes
        if #classes == 1 then
            look.title, look.titleColor = ns.Spec.className(classes[1]), { ns.DS:ClassColor(classes[1]) }
        else
            look.title = string.format(L["%d classes"], #classes)
        end
    end
    return W.paintPortrait(card, look, width), closed
end

-- Places the block from y down while the player builds the group; returns
-- the new y. locked: while searching, the places show the choices but
-- can't change them.
function W.layoutQuestCompose(y, locked)
    if not QuestCompose.isBuilder() then
        W.hideQuestCompose()
        return y
    end
    local DS = ns.DS
    local seat = QuestCompose.seating()
    local people, coming = QuestCompose.people(), ns.QuestFinder.coming()
    local bySlot = {}
    for i, slot in pairs(seat.seats) do
        bySlot[slot] = { person = people[i] }
    end
    for i, slot in pairs(seat.coming) do
        bySlot[slot] = { coming = coming[i] }
    end
    local title = ui.questComposeTitle
    title:Show()
    W.place(title, W.PAD, y - 2)
    local parts = { ns.Locale.count(seat.size, "%d player", "%d players") }
    parts[#parts + 1] = suggestion()
    title.subtitle:SetText(table.concat(parts, "  ·  "))
    title:SetWidth(math.ceil(19 + (title.title:GetStringWidth() or 0) + DS.space.l
        + (title.subtitle:GetStringWidth() or 0)))
    -- The level limit on the title's line at its right, Reset before it, as
    -- the dungeon composer has them.
    local right = W.layoutLevelsInline(y, "quests")
    ui.questComposeReset:SetShown(QuestCompose.hasChoices())
    Widgets.setEnabled(ui.questComposeReset, not locked)
    ui.questComposeReset:ClearAllPoints()
    ui.questComposeReset:SetPoint("RIGHT", right, "LEFT", -11, 0)
    y = y - 23 - W.SPACE.l
    local columns = W.columns(PLACES, CARD_GAP)
    local height = 0
    for place, column in ipairs(columns) do
        local card = cards[place]
        card.sizeWidth = columns[#columns].width
        card.portraitSize = DS.size.portraitParty
        local at, closed = bySlot[place], false
        local cardHeight
        card.open = at == nil
        if at and at.person then
            cardHeight = paintPerson(card, at.person, column.width)
        elseif at then
            cardHeight = paintComing(card, at.coming, column.width)
        else
            cardHeight, closed = paintOpen(card, place, column.width)
        end
        card.closed = closed
        height = math.max(height, cardHeight)
        Widgets.setEnabled(card, card.open and not locked)
        if locked or not card.open then
            card.arrow:Hide()
            W.closeClassCard(card)
        end
        card:SetAlpha((locked and DS.alpha.locked or 1) * (closed and 0.7 or 1))
        W.place(card, column.x, y)
        card:Show()
    end
    return y - height - W.SPACE.xl
end
