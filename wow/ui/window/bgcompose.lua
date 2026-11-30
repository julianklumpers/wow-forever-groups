local _, ns = ...

local L = ns.L

local W = ns.WindowParts
local Widgets = ns.Widgets
local Compose = ns.Compose
local BgCompose = ns.BgCompose
local ui = W.ui

-- The leader's places on the Battlegrounds tab (wow/bgcompose.lua): "Your
-- party" with the group's size and its tanks, healers and DPS, then the
-- places in rows of five, one row per raid group, smaller than the dungeon
-- composer's: the player and the group, players invited, and the open
-- places, each a dropdown with the place's role and its classes. Past ten
-- (a battleground of fifteen a side) a place starts closed: "Add a place".
local CARD_GAP = W.SPACE.ml
local ROW_GAP = W.SPACE.m
local PER_ROW = 5
local cards = {}
W.bgComposeCards = cards

local SOURCE = {
    masks = function()
        local masks = {}
        for place = 1, Compose.BG_PLACES do
            masks[place] = BgCompose.mask(place)
        end
        return masks
    end,
    classes = function(place)
        return Compose.classesFor(BgCompose.role(place))
    end,
    role = function(place)
        return BgCompose.role(place)
    end,
    setRole = function(place, role)
        BgCompose.setRole(place, role)
        ns.Window.refresh()
    end,
    isClosed = function(place)
        return BgCompose.isClosed(place)
    end,
    canClose = function(place)
        return BgCompose.canClose(place)
    end,
    setClosed = function(place, on)
        BgCompose.setClosed(place, on)
        ns.Window.refresh()
    end,
}

local function changed(place, classes)
    BgCompose.setClasses(place, classes)
    ns.Window.refresh()
end

local function newCard(place)
    -- Only the places past ten can be closed, so only they offer "Not
    -- needed".
    local source = SOURCE
    if place <= 10 then
        source = {}
        for key, value in pairs(SOURCE) do
            if key ~= "setClosed" then
                source[key] = value
            end
        end
    end
    local card = W.newClassCard(W.content, function(self)
        return self.open and self.place or nil
    end, changed, true, source)
    card.place = place
    card:HookScript("OnEnter", function(self)
        if GameTooltip and self.closed and self:IsEnabled() then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(L["Add a place"])
            GameTooltip:AddLine(L["Click and choose a role and classes: the group gets one player more."], 1, 1, 1,
                true)
            GameTooltip:Show()
        end
    end)
    card:HookScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    return card
end

function W.buildBgCompose()
    local DS = ns.DS
    ui.bgComposeTitle = DS:CreateSectionHeader(W.content, "Your party", "")
    ui.bgComposeTitle:SetSize(W.CONTENT, 23)
    ui.bgComposeTitle:EnableMouse(true)
    local note = ui.bgComposeTitle.subtitle
    note:SetFontObject(DS:GetFont("caption"))
    note:ClearAllPoints()
    note:SetPoint("LEFT", ui.bgComposeTitle.title, "RIGHT", DS.space.l, 0)
    Widgets.tooltip(ui.bgComposeTitle, "Choose the roles and classes in my group", "Each place is a DPS for any "
        .. "class until you choose: click a place for Tank or Healer and the classes you want. Forever Groups then "
        .. "only puts players who fit a free place in your group, from its queue and from WoW's Group Finder.")
    ui.bgComposeReset = DS:CreateButton(W.content, "Reset", "ghost", nil, DS.size.smallButton)
    ui.bgComposeReset.label:SetFontObject(DS:GetFont("smallBold"))
    DS:SetTextColor(ui.bgComposeReset.label, "goldMuted")
    ui.bgComposeReset:SetScript("OnClick", function()
        BgCompose.reset()
        ns.ClassMenu.hide()
        ns.Window.refresh()
    end)
    for place = 1, Compose.BG_PLACES do
        cards[place] = newCard(place)
    end
    W.hideBgCompose()
end

function W.hideBgCompose()
    if not ui.bgComposeTitle then
        return
    end
    ui.bgComposeTitle:Hide()
    ui.bgComposeReset:Hide()
    for _, card in ipairs(cards) do
        card:Hide()
        W.closeClassCard(card)
    end
end

-- "10 players · 1 tank · 2 healers · 7 DPS".
local function titleText(size)
    local counts = BgCompose.roleCounts()
    local parts = { ns.Locale.count(size, "%d player", "%d players") }
    if counts.T > 0 then
        parts[#parts + 1] = ns.Locale.count(counts.T, "%d tank", "%d tanks")
    end
    if counts.H > 0 then
        parts[#parts + 1] = ns.Locale.count(counts.H, "%d healer", "%d healers")
    end
    parts[#parts + 1] = string.format(L["%d DPS"], counts.D)
    return table.concat(parts, "  ·  ")
end

local function paintPerson(card, person, role, width)
    return W.paintPortrait(card, { role = role, kind = "member",
        member = { name = person.name, self = person.self, classToken = person.class, role = role,
            specIndex = person.self and (ns.Spec.current() or {}).index or ns.Spec.indexOf(person.name) },
        title = person.self and L["You"] or person.name, titleColor = { ns.DS:ClassColor(person.class) } }, width)
end

local function paintComing(card, coming, role, width)
    local class = coming.class
    local look = { role = role, kind = "invite", title = coming.name or L["Invited"],
        titleColor = class and { ns.DS:ClassColor(class) } or "textMuted", sub = L["Invited"], subColor = "gold" }
    if class then
        local r, g, b = ns.DS:ClassColor(class)
        look.fill = { r * 0.45, g * 0.45, b * 0.45, 1 }
    end
    return W.paintPortrait(card, look, width)
end

local function paintOpen(card, place, width)
    local role = BgCompose.role(place)
    local classes = Compose.classesOf(BgCompose.mask(place))
    local look = { role = role, arrow = true, sub = Widgets.roleName(role), subColor = "textMuted" }
    if BgCompose.isClosed(place) then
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
    return W.paintPortrait(card, look, width)
end

-- Places the block from y down while the player leads on the tab; returns
-- the new y. locked: while searching, the places show the choices but can't
-- change them.
function W.layoutBgCompose(y, locked)
    if not BgCompose.isBuilder() then
        W.hideBgCompose()
        return y
    end
    local DS = ns.DS
    local seat = BgCompose.seating()
    local people, coming = BgCompose.people(), ns.BgFinder.coming()
    local byPlace = {}
    for i, slot in pairs(seat.seats) do
        byPlace[seat.places[slot].place] = { person = people[i], role = seat.places[slot].role }
    end
    for i, slot in pairs(seat.coming) do
        byPlace[seat.places[slot].place] = { coming = coming[i], role = seat.places[slot].role }
    end
    local title = ui.bgComposeTitle
    title:Show()
    W.place(title, W.PAD, y - 2)
    title.subtitle:SetText(titleText(BgCompose.size()))
    title:SetWidth(math.ceil(19 + (title.title:GetStringWidth() or 0) + DS.space.l
        + (title.subtitle:GetStringWidth() or 0)))
    ui.bgComposeReset:SetShown(BgCompose.hasChoices())
    Widgets.setEnabled(ui.bgComposeReset, not locked)
    ui.bgComposeReset:ClearAllPoints()
    ui.bgComposeReset:SetPoint("TOPRIGHT", W.content, "TOPRIGHT", W.RIGHT_OFFSET, y + 2)
    y = y - 23 - W.SPACE.l
    local limit = BgCompose.limit()
    local columns = W.columns(PER_ROW, CARD_GAP)
    local rowHeight = 0
    for place = 1, Compose.BG_PLACES do
        local card = cards[place]
        if place > limit then
            card:Hide()
            W.closeClassCard(card)
        else
            local column = columns[(place - 1) % PER_ROW + 1]
            card.sizeWidth = columns[#columns].width
            card.portraitSize = DS.size.portraitCompact
            local at = byPlace[place]
            local height
            card.open = at == nil
            card.closed = at == nil and BgCompose.isClosed(place)
            if at and at.person then
                height = paintPerson(card, at.person, at.role, column.width)
            elseif at then
                height = paintComing(card, at.coming, at.role, column.width)
            else
                height = paintOpen(card, place, column.width)
            end
            rowHeight = math.max(rowHeight, height)
            Widgets.setEnabled(card, card.open and not locked)
            if locked or not card.open then
                card.arrow:Hide()
                W.closeClassCard(card)
            end
            card:SetAlpha((locked and DS.alpha.locked or 1) * (card.closed and 0.7 or 1))
            W.place(card, column.x, y)
            card:Show()
            if place % PER_ROW == 0 or place == limit then
                y = y - rowHeight - ROW_GAP
                rowHeight = 0
            end
        end
    end
    return y - W.SPACE.l
end
