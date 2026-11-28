local _, ns = ...

local L = ns.L

local W = ns.WindowParts
local Widgets = ns.Widgets
local Compose = ns.Compose
local PartyCompose = ns.PartyCompose
local PAD = W.PAD
local ui = W.ui

-- Choosing the classes in the party, on the Dungeons tab under "Lead a
-- group": a title and the group's five places side by side, each a round
-- portrait on a soft shade with the place's role in a small disc at its
-- bottom and two lines under it: the classes wished for as their round icons
-- in it ("Mage" or "3 classes" under it); the player's and the party's places
-- show who is there (their spec's art, a ring in their class colour, their
-- name and spec); a place open to any class has a dashed ring, a "+" and
-- "Any class". Each place is a dropdown
-- like the playstyle's: WoW's own menu with "Any class" and a check per class
-- that can play the place's role, in its class colour (our own list,
-- wow/ui/classmenu.lua, on a client without it). Only while the player builds
-- the group (wow/partycompose.lua).
local CARD_GAP = W.SPACE.ml
local ARROW_SIZE, ARROW_BOTTOM = 11, 8
local cards = {}
W.composeCards = cards

local function hasWishes(masks)
    local count = 0
    for _, mask in ipairs(masks) do
        if mask ~= 0 then
            count = count + 1
        end
    end
    return count
end

local function colored(class)
    local r, g, b = Widgets.classColor(class)
    return string.format("|cff%02x%02x%02x%s|r", math.floor(r * 255), math.floor(g * 255), math.floor(b * 255),
        ns.Spec.className(class))
end

local function chosenIn(place)
    return Compose.classesOf(PartyCompose.masks()[place] or 0)
end

-- WoW's own menu: "Any class" and a check per class in its colour; it stays
-- open while ticking.
local function classMenu(placeOf, change)
    return function(card)
        card:SetupMenu(function(_, root)
            W.scaleMenu(root)
            local place = placeOf(card)
            if not place then
                return
            end
            local keep = MenuResponse and MenuResponse.Refresh
            root:CreateCheckbox(L["Any class"], function()
                return #chosenIn(place) == 0
            end, function()
                change(place, {})
                return keep
            end)
            local classes = Compose.classesFor(Compose.SLOT_ROLES[place])
            table.sort(classes, function(a, b)
                return ns.Spec.className(a) < ns.Spec.className(b)
            end)
            Widgets.classesByArmor(root, classes, function(menu, class)
                menu:CreateCheckbox(colored(class), function()
                    local mask = PartyCompose.masks()[place] or 0
                    return mask ~= 0 and Compose.allows(mask, class)
                end, function()
                    local list, found = {}, false
                    for _, other in ipairs(chosenIn(place)) do
                        if other == class then
                            found = true
                        else
                            list[#list + 1] = other
                        end
                    end
                    if not found then
                        list[#list + 1] = class
                    end
                    change(place, list)
                    return keep
                end)
            end, function(group)
                local mask = PartyCompose.masks()[place] or 0
                for _, class in ipairs(group) do
                    if mask == 0 or not Compose.allows(mask, class) then
                        return false
                    end
                end
                return true
            end, function(group, on)
                local inGroup, list = {}, {}
                for _, class in ipairs(group) do
                    inGroup[class] = true
                end
                for _, other in ipairs(chosenIn(place)) do
                    if not inGroup[other] then
                        list[#list + 1] = other
                    end
                end
                if on then
                    for _, class in ipairs(group) do
                        list[#list + 1] = class
                    end
                end
                change(place, list)
                return keep
            end)
        end)
    end
end

-- A place card that opens WoW's own dropdown menu of the classes for a party
-- place, or a plain button that opens our list on a client without one.
-- placeOf(card) names the place it chooses for (nil: none), change(place,
-- classes) keeps the choice. Also the open places of a run (card.lua).
-- portrait: without the place card's parts; the party composer draws its
-- round portrait on it.
function W.newClassCard(parent, placeOf, change, portrait)
    local ok, card = pcall(CreateFrame, "DropdownButton", nil, parent, "BackdropTemplate")
    if not ok or not card then
        ok, card = pcall(CreateFrame, "DropdownButton", nil, parent)
    end
    local native = ok and card and type(card.SetupMenu) == "function"
    if not native then
        if ok and card then
            card:Hide()
        end
        card = Widgets.backdropFrame("Button", parent)
        card:SetScript("OnClick", function(self)
            local place = placeOf(self)
            if place then
                ns.ClassMenu.toggle(self, Compose.classesFor(Compose.SLOT_ROLES[place]), chosenIn(place),
                    function(list)
                        change(place, list)
                    end)
            end
        end)
    else
        classMenu(placeOf, change)(card)
    end
    card.native = native
    if portrait then
        return card
    end
    W.addPlaceParts(card)
    card.hover = ns.DS:HoverRound(card, "control", "large")
    card.arrow = card:CreateTexture(nil, "ARTWORK")
    card.arrow:SetSize(ARROW_SIZE, ARROW_SIZE)
    card.arrow:SetPoint("BOTTOMRIGHT", -ARROW_BOTTOM, ARROW_BOTTOM)
    card.arrow:SetTexture(ns.DS.assets.chevronDown)
    card.arrow:SetVertexColor(ns.DS:Color("goldMuted"))
    return card
end

function W.closeClassCard(card)
    if card.native and type(card.CloseMenu) == "function" then
        pcall(card.CloseMenu, card)
    end
end

local function changed(slot, classes)
    PartyCompose.setClasses(slot, classes)
    ns.Window.refresh()
end

function W.buildCompose()
    -- Titled as the other sections ("◆ Party"), what to do as a note beside it.
    local DS = ns.DS
    ui.composeTitle = DS:CreateSectionHeader(W.content, "Your party", "")
    ui.composeTitle:SetSize(W.CONTENT, 23)
    ui.composeTitle:EnableMouse(true)
    local note = ui.composeTitle.subtitle
    note:SetFontObject(DS:GetFont("caption"))
    note:ClearAllPoints()
    note:SetPoint("LEFT", ui.composeTitle.title, "RIGHT", DS.space.l, 0)
    note:SetText(L["Choose the classes in my party"])
    ui.composeTitle.label = note
    Widgets.tooltip(ui.composeTitle, "Choose the classes in my party", "Choose the classes you want for each "
        .. "open place. Forever Groups then only puts players of those classes in your group, from its queue and "
        .. "from WoW's Group Finder.")
    ui.composeReset = DS:CreateButton(W.content, "Reset", "ghost", nil, DS.size.smallButton)
    ui.composeReset.label:SetFontObject(DS:GetFont("smallBold"))
    DS:SetTextColor(ui.composeReset.label, "goldMuted")
    ui.composeReset:SetScript("OnClick", function()
        PartyCompose.reset()
        ns.ClassMenu.hide()
        ns.Window.refresh()
    end)
    for slot, role in ipairs(Compose.SLOT_ROLES) do
        local card = W.newClassCard(W.content, function()
            return slot
        end, changed, true)
        card.slot, card.role, card.classes = slot, role, {}
        card:HookScript("OnEnter", W.showRoleInfo)
        card:HookScript("OnLeave", function()
            if GameTooltip then
                GameTooltip:Hide()
            end
        end)
        cards[slot] = card
    end
    W.hideCompose()
end

function W.hideCompose()
    if not ui.composeTitle then
        return
    end
    ui.composeTitle:Hide()
    ui.composeReset:Hide()
    for _, card in ipairs(cards) do
        card:Hide()
        W.closeClassCard(card)
    end
    ns.ClassMenu.hide()
end

-- Who is on a fixed place (person), or the classes wished for, or "Any
-- class" on an open place; only an open place opens the dropdown. Returns
-- the card's height.
local function paintPortrait(card, person, classes, width)
    card.person, card.classes = person, classes
    card.roleName = person and person.name
    card.roleInfo = person and not person.self and W.memberRoleInfo(person.name) or nil
    local look = { role = card.role }
    if person then
        look.kind = "member"
        look.member = { name = person.name, self = person.self, classToken = person.class, role = card.role,
            specIndex = ns.Spec.indexOf(person.name) }
        look.title = person.self and L["You"] or person.name
        look.titleColor = { ns.DS:ClassColor(person.class) }
        look.titleIcon = person.class
    else
        look.arrow = true
        look.sub = Widgets.roleName(card.role)
        if #classes == 0 then
            look.kind, look.plus = "open", true
            look.title, look.titleColor = L["Any class"], "textMuted"
        else
            look.kind, look.classes = "wished", classes
            if #classes == 1 then
                look.title = ns.Spec.className(classes[1])
                look.titleColor = { ns.DS:ClassColor(classes[1]) }
            else
                look.title = string.format(L["%d classes"], #classes)
            end
        end
    end
    local height = W.paintPortrait(card, look, width)
    Widgets.setEnabled(card, person == nil)
    return height
end

-- Places the block from y down while the player builds the group; returns
-- the new y.
-- locked: while searching; the cards and Reset show the choices but can't
-- change them.
function W.layoutCompose(y, locked)
    if not PartyCompose.isBuilder() then
        W.hideCompose()
        return y
    end
    local masks, fixed = PartyCompose.chosenMasks(), PartyCompose.fixed()
    ui.composeTitle:Show()
    W.place(ui.composeTitle, PAD, y - 2)
    -- "3 of 4 slots chosen": the open places with classes wished for.
    local open, chosen = 0, 0
    for slot = 1, #cards do
        if not fixed[slot] then
            open = open + 1
            if (masks[slot] or 0) ~= 0 then
                chosen = chosen + 1
            end
        end
    end
    ui.composeTitle.label:SetText(string.format(L["%d of %d slots chosen"], chosen, open))
    -- Only as wide as its words: it takes the mouse for its tooltip, and
    -- Reset and the level limit lie on the same line.
    local title = ui.composeTitle
    title:SetWidth(math.ceil(19 + (title.title:GetStringWidth() or 0) + ns.DS.space.l
        + (title.label:GetStringWidth() or 0)))
    -- Reset and the level limit on the title's line, at its right.
    local right = W.layoutLevelsInline(y)
    ui.composeReset:SetShown(hasWishes(masks) > 0)
    Widgets.setEnabled(ui.composeReset, not locked)
    ui.composeReset:ClearAllPoints()
    ui.composeReset:SetPoint("RIGHT", right, "LEFT", -11, 0)
    y = y - 23 - W.SPACE.l
    local columns = W.columns(#cards, CARD_GAP)
    local height = 0
    for slot, column in ipairs(columns) do
        local card = cards[slot]
        card.sizeWidth = columns[#columns].width
        card.portraitSize = ns.DS.size.portraitParty
        height = math.max(height, paintPortrait(card, fixed[slot], Compose.classesOf(masks[slot] or 0), column.width))
        if locked then
            Widgets.setEnabled(card, false)
            card.arrow:Hide()
        end
        card:SetAlpha(locked and ns.DS.alpha.locked or 1)
        W.place(card, column.x, y)
        card:Show()
    end
    y = y - height - W.SPACE.xl
    return W.layoutLevelsWarning(y, "dungeons", W.selectedVisibleIds())
end
