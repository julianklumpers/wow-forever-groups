local _, ns = ...

local L = ns.L

local W = ns.WindowParts
local Widgets = ns.Widgets

-- One card for a place in a group, wherever the window shows the group's
-- five places: the class choices of "Choose the classes in my party"
-- (compose.lua) and the group's places while searching and in a group
-- (card.lua). In the window's quiet style: a thin rounded edge, the role
-- small in the top-left corner; a member's spec art (or dimmed class emblem)
-- fills the card, with their class icon and name and their spec under it at
-- the bottom; an invited player is dimmed with the time left; an open place
-- has a dashed edge, or a gold edge with the icons of the classes wished
-- for it (by name in their class colour, two and "+n more", on a client
-- without the icons). In a group, lines for the distance to the entrance
-- and the dungeon quests come in a row under it (where left, quests right).
-- Every card has the same height, room for that row included, in each view.
W.PLACE_HEIGHT = 103
local SPEC_GAP = 15
local BOTTOM_INSET = 9
local SIDE_INSET = 8
-- Name and spec (12 px and a line under it) in the middle of the card.
local NAME_TOP = math.floor((W.PLACE_HEIGHT - (11 + SPEC_GAP)) / 2)
local NAME_LINES = 2
local ROLE_ICON = 20
local ICON_GAP = 2
local NAME_ICON, NAME_ICON_GAP = 15, 2
-- opts.large: the party composer's cards, name and spec bigger.
local LARGE_ICON, LARGE_NAME, LARGE_GAP = 24, 16, 20
-- The cards draw their own edge, a thin line with rounded corners: the
-- rounded tooltip border shows its soft outer edge only when bright, so a gold
-- card looked bigger than a grey or dashed one.
local ROUNDED_INSET, RADIUS = 2, 5
local TEXT_INSET = ROUNDED_INSET + 2

-- The card's edge, solid or dashed, in one colour; rounded like the other
-- rounded frames when the card has their fill.
local function paintEdge(card, color, dashed)
    card.edge, card.dashed = card.edge or {}, dashed == true
    local inset = card.rounded and ROUNDED_INSET or 0
    local radius = card.rounded and RADIUS or 0
    -- On the design system's box the edge follows its fill, so the field
    -- stays inside the dashes.
    if card.dsBox then
        inset, radius = 0, ns.DS.radius.large
    end
    ns.DS:PaintEdge(card, card.edge, { width = card.placeWidth, height = card.placeHeight, inset = inset,
        radius = radius, color = color, dashed = dashed })
end

local function iconAtlas(class)
    return "classicon-" .. string.lower(class)
end

-- The design system's round class icon, with a ring in the class colour.
local function classIcon(card, i)
    local icon = card.classIcons[i]
    if not icon then
        icon = ns.DS:CreateClassIcon(card, "WARRIOR", 20)
        card.classIcons[i] = icon
    end
    return icon
end

local function classOfAtlas(atlas)
    local class = atlas and string.match(atlas, "^classicon%-(.+)$")
    return class and string.upper(class) or nil
end

-- The wished classes' icons as a grid in the middle of the card: one row up
-- to three, two by two for four, then rows of three.
local function placeClassIcons(card, classes)
    local count = #classes
    local columns = count <= 3 and count or (count == 4 and 2 or 3)
    local size = 20
    local rows = math.ceil(count / columns)
    local top = math.floor((card.placeHeight - (rows * size + (rows - 1) * ICON_GAP)) / 2)
    for i, class in ipairs(classes) do
        local row, column = math.floor((i - 1) / columns), (i - 1) % columns
        local inRow = math.min(columns, count - row * columns)
        local left = math.floor((card.placeWidth - (inRow * size + (inRow - 1) * ICON_GAP)) / 2)
        local icon = classIcon(card, i)
        icon:SetClass(class)
        icon:SetSize(size, size)
        icon:ClearAllPoints()
        icon:SetPoint("TOPLEFT", card, "TOPLEFT", left + column * (size + ICON_GAP), -(top + row * (size + ICON_GAP)))
        icon:Show()
    end
end

-- A line of small text across the card, centred; cut off with "..." when
-- too long.
local function placeLine(card, line, top, font)
    -- A font object brings its own colour; the line keeps the one it was given.
    local r, g, b, a
    if line.GetTextColor then
        r, g, b, a = line:GetTextColor()
    end
    line:SetFontObject(ns.DS:GetFont(font or "body"))
    if r then
        line:SetTextColor(r, g, b, a)
    end
    if line.shrunk then
        line:SetFont(line.shrunk[1], line.shrunk[2], line.shrunk[3])
        line.shrunk = nil
    end
    line:SetWordWrap(false)
    line:SetJustifyH("CENTER")
    line:SetWidth(card.placeWidth - 2 * TEXT_INSET)
    line:ClearAllPoints()
    line:SetPoint("TOP", card, "TOP", 0, -top)
end

-- The name on one line in the small font, the class's round icon (atlas;
-- nil for none) right before it, the two centred together.
local function placeName(card, atlas, top)
    local line = card.lines[1]
    placeLine(card, line, top, card.nameFont or (card.large and "placeName" or nil))
    if not atlas then
        if card.nameIcon then
            card.nameIcon:Hide()
        end
        return
    end
    if not card.nameIcon then
        card.nameIcon = classIcon(card, "name")
    end
    local size = card.large and LARGE_ICON or NAME_ICON
    local gap = card.large and 2 * NAME_ICON_GAP or NAME_ICON_GAP
    local room = card.placeWidth - 2 * TEXT_INSET - size - gap
    local text = math.min(math.ceil(line:GetStringWidth() or room), room)
    local left = math.floor((card.placeWidth - (text + size + gap)) / 2)
    line:SetJustifyH("LEFT")
    line:SetWidth(text + 1)
    line:ClearAllPoints()
    line:SetPoint("TOPLEFT", card, "TOPLEFT", left + size + gap, -top)
    card.nameIcon:SetClass(classOfAtlas(atlas) or "WARRIOR")
    card.nameIcon:SetSize(size, size)
    card.nameIcon:ClearAllPoints()
    card.nameIcon:SetPoint("TOPLEFT", card, "TOPLEFT", left, -(top - (card.large and 4 or 2)))
    card.nameIcon:Show()
end

-- Adds a place card's parts to a frame made with Widgets.backdropFrame (or
-- the BackdropTemplate).
function W.addPlaceParts(card)
    card:SetHeight(W.PLACE_HEIGHT)
    Widgets.addOutline(card)
    Widgets.addArt(card)
    card.lines = {}
    for i = 1, NAME_LINES do
        card.lines[i] = ns.DS:Text(card, "body", "")
        card.lines[i]:SetJustifyH("CENTER")
    end
    card.name = card.lines[1]
    card.classIcons = {}
    -- The role in the top left corner, as on the role tiles; on a frame of
    -- its own, so the card's edge and art never cover it.
    card.badge = CreateFrame("Frame", nil, card)
    card.badge:SetSize(ROLE_ICON, ROLE_ICON)
    card.badge:SetPoint("TOPLEFT", card, "TOPLEFT", 4, -4)
    card.badge:SetFrameLevel((card:GetFrameLevel() or 0) + 5)
    card.icon = Widgets.roleIcon(card.badge, "D", ROLE_ICON)
    card.icon:SetAllPoints()
    card.plus = Widgets.text(card, "GameFontNormalHuge", "CENTER")
    card.plus:SetPoint("CENTER", 0, 8)
    card.plus:SetText("+")
    card.plus:SetTextColor(ns.DS:Color("textDim"))
    card.text = ns.DS:Text(card, "small", "")
    card.text:SetJustifyH("CENTER")
    card.text:SetPoint("BOTTOM", 0, 9)
    card.distance = ns.DS:Text(card, "small", "")
    ns.DS:SetTextColor(card.distance, "textDim")
    card.distanceDot = Widgets.dot(card, 7)
    card.distanceDot:SetPoint("RIGHT", card.distance, "LEFT", -2, 0)
    card.quests = ns.DS:Text(card, "small", "")
    ns.DS:SetTextColor(card.quests, "textDim")
end

-- The lines under the spec in a group: where the member is and their
-- quests, the same lines on every card of the row.
local function paintExtras(card, data, layout, member)
    local text, color = Widgets.describeDistance(data.distance)
    local showDistance = member and layout.distance and data.distance ~= "none"
    card.distance:SetShown(showDistance and true or false)
    card.distanceDot:SetShown(showDistance and true or false)
    if showDistance then
        card.distance:SetText(text)
        card.distance:SetTextColor(color[1], color[2], color[3])
        Widgets.paintDot(card.distanceDot, color)
    end
    local quests = member and layout.quests and Widgets.describeQuests(data.quests) or ""
    card.quests:SetShown(quests ~= "")
    card.quests:SetText(quests)
end

-- The lines a member or invite card shows: name and spec in the middle, and
-- in a group where they are at the bottom left and their quests at the
-- bottom right.
-- The line under the name (spec, role, "invited 0:24") a size smaller than
-- the name; the font is shrunk rather than swapped for one this client may
-- not have.
local SPEC_FONT_SHRINK = 1
-- Where they are and their quests: smaller still.
local ROW_FONT_SHRINK = 2

-- From the font object's own size: a font set by hand stays on the line
-- through SetFontObject, so shrinking the line's current size would shrink
-- it again at every refresh.
local function shrinkFont(line, by)
    local base = ns.DS:GetFont("body")
    if type(base) ~= "table" or type(base.GetFont) ~= "function" then
        return
    end
    local font, size, flags = base:GetFont()
    by = by or SPEC_FONT_SHRINK
    if type(font) == "string" and type(size) == "number" and size - by > 0 then
        line:SetFont(font, size - by, flags)
        line.shrunk = { font, size, flags }
    end
end

local function placeText(card, nameAtlas)
    local spec = (card.lines[2]:GetText() or "") ~= ""
    local nameHeight = card.large and LARGE_NAME or 12
    local specGap = card.large and LARGE_GAP or SPEC_GAP
    local top = math.floor((card.placeHeight - (nameHeight + (spec and specGap or 0))) / 2)
    placeName(card, nameAtlas, top)
    if spec and card.large then
        placeLine(card, card.lines[2], top + specGap, "placeSpec")
    elseif spec then
        placeLine(card, card.lines[2], top + SPEC_GAP)
        shrinkFont(card.lines[2])
    end
    -- Each a half of the bottom row in the spec's smaller font, cut off
    -- with "..." rather than running into the other.
    local half = math.floor(card.placeWidth / 2) - SIDE_INSET
    if card.distance:IsShown() then
        local line = card.distance
        shrinkFont(line, ROW_FONT_SHRINK)
        line:SetWordWrap(false)
        line:SetJustifyH("LEFT")
        line:SetWidth(half - 10)
        line:ClearAllPoints()
        line:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", SIDE_INSET + 10, BOTTOM_INSET)
    end
    if card.quests:IsShown() then
        local line = card.quests
        line:SetFontObject(ns.DS:GetFont("body"))
        shrinkFont(line, ROW_FONT_SHRINK)
        line:SetWordWrap(false)
        line:SetJustifyH("RIGHT")
        line:SetWidth(half)
        line:ClearAllPoints()
        line:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -SIDE_INSET, BOTTOM_INSET)
    end
end

-- A stacked card (opts.stacked, the group panel's): the class icon on top,
-- the name under it on one or two lines, the spec under that, the whole in
-- the middle of the card.
local STACK_ICON, STACK_GAP, STACK_LINE, STACK_SPEC = 28, 8, 18, 15

local function stackedText(card, atlas)
    local first, rest, spec = card.lines[1], card.lastName, card.lines[2]
    local hasRest = rest ~= nil and (rest:GetText() or "") ~= ""
    local hasSpec = (spec:GetText() or "") ~= ""
    local block = (atlas and STACK_ICON + STACK_GAP or 0) + STACK_LINE + (hasRest and STACK_LINE or 0)
        + (hasSpec and STACK_GAP / 2 + STACK_SPEC or 0)
    local top = math.floor((card.placeHeight - block) / 2)
    if atlas then
        if not card.nameIcon then
            card.nameIcon = classIcon(card, "name")
        end
        card.nameIcon:SetClass(classOfAtlas(atlas) or "WARRIOR")
        card.nameIcon:SetSize(STACK_ICON, STACK_ICON)
        card.nameIcon:ClearAllPoints()
        card.nameIcon:SetPoint("TOP", card, "TOP", 0, -top)
        card.nameIcon:Show()
        top = top + STACK_ICON + STACK_GAP
    elseif card.nameIcon then
        card.nameIcon:Hide()
    end
    local font = card.nameFont or "placeName"
    placeLine(card, first, top, font)
    top = top + STACK_LINE
    if hasRest then
        placeLine(card, rest, top, font)
        top = top + STACK_LINE
    end
    if hasSpec then
        placeLine(card, spec, top + STACK_GAP / 2, "placeSpec")
    end
end

-- data: { role, name, self (shown as "You"), classToken, specIndex,
-- invite ({ name, held, left }), classes (the classes an open place is
-- wished for) }, and in a group distance and quests (Widgets.describeDistance,
-- Widgets.describeQuests). opts: { width, layout ({ distance, quests }, the
-- extra lines of the row), editable (an open place offers "Any class"; else
-- it says "open"), large (name and spec bigger), height (W.PLACE_HEIGHT if
-- not given) }.
-- The leader's crown in the card's top left corner.
function W.setLeaderCrown(card, on)
    if not card.leaderCrown then
        if not on then
            return
        end
        local DS = ns.DS
        card.leaderCrown = card:CreateTexture(nil, "OVERLAY", nil, 7)
        card.leaderCrown:SetTexture(DS.assets.leader)
        card.leaderCrown:SetSize(DS.size.cardCrown, DS.size.cardCrown)
        card.leaderCrown:SetPoint("TOPLEFT", card, "TOPLEFT", DS.size.cardCrownInset, -DS.size.cardCrownInset)
    end
    card.leaderCrown:SetShown(on)
end

-- What a member's card says under their name: the trees they put points in
-- when known ("Shadow/Holy" for a hybrid); else their known spec (also one
-- that doesn't play the place's role), the tree that plays the place
-- (specName, from Widgets.paintArt), or the place's role.
function W.memberSpec(data, specName)
    local trees = data.name and ns.Spec.treesOf(data.self and ns.selfName or data.name)
    if trees then
        local names = {}
        for i, tree in ipairs(trees) do
            names[i] = L[tree]
        end
        return table.concat(names, "/")
    end
    return (specName and L[specName]) or (data.role and Widgets.roleName(data.role))
end

function W.paintPlace(card, data, opts)
    -- The design system's rounded box, its art flat inside the edge; made
    -- before the art is painted, which reads the inset.
    if not card.flatArt then
        card.flatArt = true
        Widgets.flatArt(card, 2)
    end
    local layout = opts.layout or {}
    card.placeWidth, card.placeHeight = opts.width, opts.height or W.PLACE_HEIGHT
    card.large = opts.large == true
    card.nameFont = opts.nameFont
    card.stacked = opts.stacked == true
    card:SetWidth(card.placeWidth)
    card:SetHeight(card.placeHeight)
    card.role = data.role
    Widgets.setRoleIcon(card.icon, data.role)
    for _, line in ipairs(card.lines) do
        line:SetText("")
    end
    if card.lastName then
        card.lastName:SetText("")
    end
    for _, icon in ipairs(card.classIcons) do
        icon:Hide()
    end
    placeName(card, nil, NAME_TOP)
    placeLine(card, card.lines[2], NAME_TOP + SPEC_GAP)
    local member = data.name ~= nil and not data.invite
    local invite = not member and data.invite
    local classes = not member and not invite and data.classes or {}
    local icons = Widgets.atlasExists(iconAtlas("WARRIOR"))
    card.icon:SetAlpha(1)
    if member then
        local specName = Widgets.paintArt(card, data, card.placeWidth, card.placeHeight)
        local art = card.art:IsShown()
        card.lines[1]:SetText(data.self and L["You"] or data.name)
        card.lines[1]:SetTextColor(Widgets.classColor(data.classToken))
        -- Forever's names have a space: on a stacked card each part on a
        -- line of its own.
        local first, rest = string.match(data.name or "", "^(%S+)%s+(.+)$")
        if card.stacked and not data.self and first then
            card.lastName = card.lastName or ns.DS:Text(card, "body", "")
            card.lines[1]:SetText(first)
            card.lastName:SetText(rest)
            card.lastName:SetTextColor(Widgets.classColor(data.classToken))
        end
        local class = data.classToken and ns.Spec.className(data.classToken) or ""
        local withIcon = data.classToken ~= nil and Widgets.atlasExists(iconAtlas(data.classToken))
        local spec = W.memberSpec(data, specName)
        if withIcon then
            card.lines[2]:SetText(spec or "")
            card.lines[2]:SetTextColor(ns.DS:Color("goldSoft"))
        else
            card.lines[2]:SetText(spec and (class .. " " .. ns.DS:Colored("goldSoft", spec)) or class)
            if art then
                card.lines[2]:SetTextColor(ns.DS:Color("text"))
            else
                card.lines[2]:SetTextColor(ns.DS:Color("textDim"))
            end
        end
        card.nameAtlas = withIcon and iconAtlas(data.classToken) or nil
    else
        Widgets.hideArt(card)
    end
    if invite then
        card.lines[1]:SetText(invite.name or "")
        -- In their class colour once their class is known (the Group
        -- Finder's listing tells it), else grey.
        local class = invite.class or data.classToken
        if class then
            card.lines[1]:SetTextColor(Widgets.classColor(class))
        else
            card.lines[1]:SetTextColor(ns.DS:Color("textMuted"))
        end
        local word = L[invite.held and "frees in" or "invited"]
        card.lines[2]:SetText(invite.left and (word .. " " .. Widgets.formatTime(invite.left)) or word)
        card.lines[2]:SetTextColor(ns.DS:Color("textDim"))
    elseif #classes > 0 and icons then
        placeClassIcons(card, classes)
    elseif #classes > 0 then
        for i = 1, math.min(#classes, NAME_LINES) do
            card.lines[i]:SetText(ns.Spec.className(classes[i]))
            card.lines[i]:SetTextColor(Widgets.classColor(classes[i]))
        end
        placeLine(card, card.lines[1], 20)
        placeLine(card, card.lines[2], 26 + SPEC_GAP)
    end
    local open = not member and not invite and #classes == 0
    card.plus:SetShown(open and opts.editable == true)
    if open then
        card.text:SetText(L[opts.editable and "Any class" or "open"])
    elseif #classes > NAME_LINES and not icons then
        card.text:SetText(string.format(L["+%d more"], #classes - NAME_LINES))
    else
        card.text:SetText("")
    end
    card.text:SetTextColor(ns.DS:Color("textDim"))
    -- "+" and "Any class" together in the middle, "open" alone in the middle,
    -- "+n more" under the class names.
    card.text:ClearAllPoints()
    if open and opts.editable then
        card.text:SetPoint("TOP", card.plus, "BOTTOM", 0, -1)
    elseif open then
        card.text:SetPoint("CENTER", 0, 0)
    else
        card.text:SetPoint("BOTTOM", 0, 9)
    end
    paintExtras(card, data, layout, member)
    if member and card.stacked then
        stackedText(card, card.nameAtlas)
    elseif member or invite then
        placeText(card, member and card.nameAtlas or nil)
    end
    -- The design system's rounded box in the place's state (DS.states.place);
    -- the old outline and edge stay clear.
    local DS = ns.DS
    card.dsBox = card.dsBox or DS:Box(card, "row", "line", "large")
    local states = DS.states.place
    local state = (member and states.member) or (invite and states.invite) or (open and states.open)
        or states.wished
    card.dsBox:SetSurface(state.surface)
    card.dsBox:SetEdge(state.edge)
    Widgets.paintOutline(card, { 0, 0, 0, 0 }, { 0, 0, 0, 0 })
    paintEdge(card, { 0, 0, 0, 0 })
end

W.paintPlaceEdge = paintEdge

-- A place as a round portrait (the party composer's places and the group
-- panel's): a soft dark shade behind it, a ring, the role in a small disc
-- over its bottom, and lines centred under it. Drawn on a card made with
-- W.newClassCard(…, true), which leaves the parts above out.
local PORTRAIT_SHARE, PORTRAIT_MIN, PORTRAIT_MAX = 0.82, 56, 128
local SHADE_ROOM, SHADE_SIZE, SHADE_ALPHA = 0, 1.4, 0.3
-- A member's card: a box in their class colour with round corners behind
-- it, fading out downwards (its alpha at the top).
local LIGHT_ALPHA = 0.1
-- A member's ring in their class colour (a share of the portrait), from
-- full at the top to RING_DIM of it at the bottom, and the dark edge inside
-- it.
local RING_SHARE, RING_MIN, RING_DIM, EDGE, EDGE_ALPHA = 0.045, 4, 0.55, 2, 0.85
-- An empty place: the gap from the dashed ring to the dark ring inside it
-- (a share of the portrait, at least INSET_MIN), the dark ring's and the
-- shadow's strength.
local INSET_SHARE, INSET_MIN, RIM_ALPHA, SHADOW_ALPHA = 0.05, 4, 0.85, 0.75
-- The role disc sits on the portrait's bottom edge, half over the ring.
local BADGE_SHARE, BADGE_MIN, BADGE_ICON = 0.32, 24, 1
-- Two role badges (a place for either role) sit on the circle this far
-- apart, either side of its lowest point.
local BADGE_GAP = 2
local TITLE_GAP, TITLE_LINE, SUB_LINE, NOTE_GAP, NOTE_LINE = 8, 20, 18, 2, 15
local PORTRAIT_ICON, PORTRAIT_ICON_GAP, ARROW_GAP, CHEVRON = 15, 4, 4, 10
local CROWN, CROWN_GAP = 13, 4
-- The status over a group panel's portrait ("Searching", "At the entrance").
-- As the design's status over a portrait: 16 high with 11 letters, 16 above
-- the portrait.
local STATUS_GAP, STATUS_DOT, STATUS_HEIGHT, STATUS_PAD = 16, 5, 16, 8
-- Room inside a card around what is in it (the box behind a member's card).
-- A status's dark fill; its words in a lighter tone where the state's own
-- colour is too dark to read on it.
local STATUS_FILL = 0.35
local STATUS_TEXT = { textDim = "textMuted", danger = "dangerText" }
-- The design's padding of a portrait's column: top, sides, bottom.
local CARD_TOP, CARD_SIDE, CARD_BOTTOM = 10, 6, 12
local ART_INSET = 2
local MAX_NOTES = 2
-- The ring and the disc's fill per kind: { texture, colour, alpha, fill,
-- fill alpha }; a member's ring is in their class colour. An empty place
-- has no fill: it is see-through.
local RINGS = {
    member = { "portraitRing", nil, 1, "deep", 1 },
    wished = { "portraitDashed", "border", 0.75, "deep", 0 },
    open = { "portraitDashed", "border", 0.75, "deep", 0 },
    invite = { "portraitRing", "borderBright", 0.8, "deep", 1 },
    left = { "portraitDashed", "danger", 0.8, "deep", 0 },
}

-- The portrait's size, the room above it for the shade, the role disc's
-- size, and where the title goes.
-- statusRoom: room for a status over it.
-- fixed: the design's size for the row (DS.size.portraitGroup / Party), never
-- wider than the card.
local function geometry(width, statusRoom, fixed)
    local size = fixed and math.min(fixed, width - 2 * CARD_SIDE)
        or math.max(PORTRAIT_MIN, math.min(PORTRAIT_MAX, math.floor(width * PORTRAIT_SHARE)))
    local top = CARD_TOP + math.floor(size * SHADE_ROOM) + (statusRoom and STATUS_HEIGHT + STATUS_GAP or 0)
    local badge = math.max(BADGE_MIN, math.floor(size * BADGE_SHARE))
    return size, top, badge, top + size + math.ceil(badge / 2) + TITLE_GAP
end

-- A small dark disc with a thin ring (the role disc, "+2").
local function smallDisc(parent)
    local DS = ns.DS
    local disc = CreateFrame("Frame", nil, parent)
    disc.fill = disc:CreateTexture(nil, "BACKGROUND")
    disc.fill:SetAllPoints()
    disc.fill:SetTexture(DS.assets.circleFill)
    disc.fill:SetVertexColor(DS:Color("window"))
    disc.ring = disc:CreateTexture(nil, "BORDER")
    disc.ring:SetAllPoints()
    disc.ring:SetTexture(DS.assets.circleRing)
    disc.ring:SetVertexColor(DS:Color("border"))
    return disc
end

local function portraitParts(card)
    if card.disc then
        return
    end
    local DS = ns.DS
    card.shadow = card:CreateTexture(nil, "BACKGROUND", nil, -7)
    card.shadow:SetTexture(DS.assets.glowRound)
    card.shadow:SetVertexColor(0, 0, 0, SHADE_ALPHA)
    -- The player's own card: a light box, round at the top corners (a
    -- circle mask bigger than the corner cuts it), fading out downwards.
    local r = DS.radius.panel
    card.lightBox = {}
    for _, corner in ipairs({ "TOPLEFT", "TOPRIGHT" }) do
        local piece = card:CreateTexture(nil, "BACKGROUND", nil, -6)
        piece:SetSize(r, r)
        piece:SetPoint(corner, card, corner, 0, 0)
        local area = CreateFrame("Frame", nil, card)
        area:SetSize(2 * r, 2 * r)
        area:SetPoint(corner, card, corner, 0, 0)
        DS:RoundMask(card, piece, area)
        card.lightBox[#card.lightBox + 1] = piece
    end
    local strip = card:CreateTexture(nil, "BACKGROUND", nil, -6)
    strip:SetPoint("TOPLEFT", card, "TOPLEFT", r, 0)
    strip:SetPoint("TOPRIGHT", card, "TOPRIGHT", -r, 0)
    strip:SetHeight(r)
    card.lightBox[#card.lightBox + 1] = strip
    local body = card:CreateTexture(nil, "BACKGROUND", nil, -6)
    body:SetPoint("TOPLEFT", card, "TOPLEFT", 0, -r)
    body:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", 0, 0)
    card.lightBox[#card.lightBox + 1] = body
    card.lightBody = body
    -- A member's ring in their class colour, lighter at the top, and a dark
    -- edge inside it around the art: round colour textures.
    card.classRing = card:CreateTexture(nil, "BACKGROUND", nil, 2)
    DS:RoundMask(card, card.classRing)
    card.edge = card:CreateTexture(nil, "BACKGROUND", nil, 3)
    card.edge:SetColorTexture(0, 0, 0, EDGE_ALPHA)
    DS:RoundMask(card, card.edge)
    card.disc = card:CreateTexture(nil, "BACKGROUND", nil, 1)
    card.disc:SetTexture(DS.assets.circleFill)
    card.art = card:CreateTexture(nil, "BORDER", nil, 0)
    card.art:SetPoint("TOPLEFT", card.disc, "TOPLEFT", ART_INSET, -ART_INSET)
    card.art:SetPoint("BOTTOMRIGHT", card.disc, "BOTTOMRIGHT", -ART_INSET, ART_INSET)
    DS:RoundMask(card, card.art)
    card.shade = card:CreateTexture(nil, "BORDER", nil, 1)
    card.shade:SetAllPoints(card.art)
    card.shade:SetColorTexture(0, 0, 0, 0.12)
    DS:RoundMask(card, card.shade)
    card.artInset = ART_INSET
    -- Dark towards the edge, over a member's art.
    card.vignette = card:CreateTexture(nil, "BORDER", nil, 2)
    card.vignette:SetAllPoints(card.disc)
    card.vignette:SetTexture(DS.assets.portraitVignette)
    card.vignette:SetVertexColor(0, 0, 0, 0.55)
    -- An empty place, pressed in: a few pixels inside the dashed ring a dark
    -- ring, and under it a shadow fading out towards the middle, which stays
    -- see-through.
    card.rim = card:CreateTexture(nil, "BORDER", nil, 3)
    card.rim:SetTexture(DS.assets.portraitRing)
    card.rim:SetVertexColor(0, 0, 0, RIM_ALPHA)
    card.well = card:CreateTexture(nil, "BORDER", nil, 2)
    card.well:SetTexture(DS.assets.portraitVignette)
    card.well:SetVertexColor(0, 0, 0, SHADOW_ALPHA)
    card.ring = card:CreateTexture(nil, "ARTWORK")
    card.ring:SetAllPoints(card.disc)
    card.light = card:CreateTexture(nil, "HIGHLIGHT")
    card.light:SetAllPoints(card.disc)
    card.light:SetTexture(DS.assets.circleFill)
    card.light:SetBlendMode("ADD")
    card.light:SetVertexColor(1, 1, 1, DS.hover.strong)
    card.plusIcon = card:CreateTexture(nil, "OVERLAY")
    card.plusIcon:SetTexture(DS.assets.plus)
    card.plusIcon:SetPoint("CENTER", card.disc, "CENTER", 0, 0)
    card.big = DS:CreateClassIcon(card, "WARRIOR", 30)
    card.small = {}
    for i = 1, 4 do
        card.small[i] = DS:CreateClassIcon(card, "WARRIOR", 20)
    end
    -- "+2": a gold disc, no ring.
    card.more = smallDisc(card)
    card.more.fill:SetVertexColor(DS:Color("gold", 0.18))
    card.more.ring:Hide()
    card.more.text = DS:Text(card.more, "label", "")
    DS:SetTextColor(card.more.text, "gold")
    card.more.text:SetPoint("CENTER", 0, 0)
    -- Over the portrait and the icons in it.
    card.badge = smallDisc(card)
    card.badge.ring:Hide()
    card.badge.fill:Hide()
    card.badge:SetFrameLevel((card:GetFrameLevel() or 0) + 5)
    card.badge.icon = Widgets.roleIcon(card.badge, "D", 15)
    card.badge.icon:SetPoint("CENTER", 0, 0)
    card.badge2 = smallDisc(card)
    card.badge2.ring:Hide()
    card.badge2.fill:Hide()
    card.badge2:SetFrameLevel((card:GetFrameLevel() or 0) + 5)
    card.badge2.icon = Widgets.roleIcon(card.badge2, "D", 15)
    card.badge2.icon:SetPoint("CENTER", 0, 0)
    card.leaderCrown = card:CreateTexture(nil, "OVERLAY")
    card.leaderCrown:SetTexture(DS.assets.leader)
    card.leaderCrown:SetSize(CROWN, CROWN)
    -- A pill with a dot over the portrait.
    card.status = DS:CreatePill(card, "", "gold", nil, STATUS_HEIGHT)
    card.status.dot = card.status:CreateTexture(nil, "OVERLAY")
    card.status.dot:SetTexture(DS.assets.circleMask)
    card.status.label:SetFontObject(DS:GetFont("status"))
    card.status.dot:SetSize(STATUS_DOT, STATUS_DOT)
    card.status.dot:SetPoint("LEFT", STATUS_PAD, 0)
    card.status.label:ClearAllPoints()
    card.status.label:SetPoint("LEFT", card.status.dot, "RIGHT", 5, 0)
    -- The item level in the top right corner, beside the status.
    card.levelPill = DS:CreatePill(card, "", "textDim", nil, STATUS_HEIGHT)
    card.levelPill.label:SetFontObject(DS:GetFont("status"))
    card.levelPill.label:ClearAllPoints()
    card.levelPill.label:SetPoint("CENTER")
    card.nameIcon = DS:CreateClassIcon(card, "WARRIOR", PORTRAIT_ICON)
    card.title = DS:Text(card, "label", "")
    card.title:SetWordWrap(false)
    card.sub = DS:Text(card, "caption", "")
    card.sub:SetWordWrap(false)
    card.sub:SetJustifyH("CENTER")
    card.notes = {}
    for i = 1, MAX_NOTES do
        card.notes[i] = DS:Text(card, "caption", "")
        card.notes[i]:SetJustifyH("CENTER")
        card.notes[i]:SetWordWrap(true)
    end
    card.arrow = card:CreateTexture(nil, "ARTWORK")
    card.arrow:SetSize(CHEVRON, CHEVRON)
    card.arrow:SetTexture(DS.assets.chevronDown)
end

local function iconAt(icon, card, size, x, y)
    icon:SetSize(size, size)
    icon:ClearAllPoints()
    icon:SetPoint("CENTER", card, "TOPLEFT", x, -y)
    icon:Show()
end

-- One class: its icon big in the middle. Two side by side. More: two by two,
-- the last a "+n" when they don't fit.
local function portraitIcons(card, classes, size, x, y)
    local count = #classes
    if count == 1 then
        card.big:SetClass(classes[1])
        iconAt(card.big, card, math.floor(size * 0.37), x, y)
        return
    end
    if count == 0 then
        return
    end
    local small = math.floor(size * (count == 2 and 0.28 or 0.26))
    local step = (small + 2) / 2
    local spots = count == 2 and { { -step, 0 }, { step, 0 } }
        or { { -step, -step }, { step, -step }, { count == 3 and 0 or -step, step }, { step, step } }
    for i = 1, math.min(count, 4) do
        local spot = spots[i]
        if i == 4 and count > 4 then
            card.more.text:SetText("+" .. (count - 3))
            iconAt(card.more, card, small, x + spot[1], y + spot[2])
        else
            card.small[i]:SetClass(classes[i])
            iconAt(card.small[i], card, small, x + spot[1], y + spot[2])
        end
    end
end

-- The first line under the portrait: a class icon before it (icon), the
-- dropdown's arrow after it (arrow), the whole in the middle; cut off with
-- "..." when too long.
local function portraitTitle(card, width, top, icon, arrow, crown)
    local title = card.title
    local crownRoom = crown and CROWN + CROWN_GAP or 0
    local before = crownRoom + (icon and PORTRAIT_ICON + PORTRAIT_ICON_GAP or 0)
    local after = arrow and ARROW_GAP + CHEVRON or 0
    local room = width - 2 * CARD_SIDE - before - after
    local text = math.min(math.ceil(title:GetStringWidth() or room), room)
    local left = math.floor((width - (before + text + after)) / 2)
    title:SetJustifyH("LEFT")
    title:SetWidth(text + 1)
    title:ClearAllPoints()
    title:SetPoint("TOPLEFT", card, "TOPLEFT", left + before, -top)
    card.leaderCrown:SetShown(crown == true)
    card.leaderCrown:ClearAllPoints()
    card.leaderCrown:SetPoint("TOPLEFT", card, "TOPLEFT", left, -top)
    card.nameIcon:SetShown(icon ~= nil)
    if icon then
        card.nameIcon:SetClass(icon)
        card.nameIcon:ClearAllPoints()
        card.nameIcon:SetPoint("TOPLEFT", card, "TOPLEFT", left + crownRoom, -(top - 1))
    end
    card.arrow:SetShown(arrow == true)
    card.arrow:ClearAllPoints()
    card.arrow:SetPoint("LEFT", title, "RIGHT", ARROW_GAP - 1, 0)
end

local function tint(text, color)
    if type(color) == "table" then
        text:SetTextColor(color[1], color[2], color[3])
    else
        ns.DS:SetTextColor(text, color or "textMuted")
    end
end

-- look: { role, kind (a RINGS name), member (Widgets.paintArt's data: their
-- art, ring in their class colour, the spec under the title unless sub is
-- given), classes (their icons in it), plus (a "+" in it), faintClass (a
-- class's icon dimmed in it), title,
-- titleColor ({ r, g, b } or a colour's name), titleIcon (a class), arrow,
-- sub, subColor, notes ({ text, color } each, wrapped), crown (before the
-- name), fill ({ r, g, b, a }: the disc's own fill), status ({ text, color },
-- a pill with a dot over it), statusRoom (room for one, so a row's portraits
-- line up), level (the item level's text, in a pill in the top right corner;
-- the status then goes to the top left), panel (a faint box behind the whole
-- place) }. The portrait's
-- size follows card.sizeWidth when set (the row's narrowest card), so a
-- row's cards are as tall as each other. Returns the card's height.
-- The item level's text on a member's card ("ilvl 31"), or nil while not
-- known.
function W.itemLevelText(name)
    local level = ns.ItemLevel.of(name)
    return level and string.format(L["ilvl %d"], level) or nil
end

-- A tooltip with a member's name and item level, while the mouse is over
-- owner. member: { name, class, self }.
function W.memberTooltip(owner, member)
    if not GameTooltip or not member or not member.name then
        return
    end
    local name = member.self and ns.selfName or member.name
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if member.class then
        GameTooltip:SetText(name, ns.DS:ClassColor(member.class))
    else
        GameTooltip:SetText(name, 1, 0.82, 0)
    end
    local level = ns.ItemLevel.of(name)
    if level then
        GameTooltip:AddLine(string.format(L["Item level %d"], level), 1, 1, 1)
    else
        GameTooltip:AddLine(L["Item level not known yet"], 1, 1, 1)
        GameTooltip:AddLine(L["Known once they are close by and out of combat, or when they use Forever Groups."],
            0.7, 0.7, 0.7, true)
    end
    GameTooltip:Show()
end

-- A frame over a card that shows member's tooltip; hidden for anyone else.
function W.setMemberHover(card, member)
    if not card.memberHover then
        if not member then
            return
        end
        card.memberHover = CreateFrame("Frame", nil, card)
        card.memberHover:SetAllPoints(card)
        card.memberHover:SetFrameLevel((card:GetFrameLevel() or 0) + 8)
        card.memberHover:EnableMouse(true)
        card.memberHover:SetScript("OnEnter", function(self)
            W.memberTooltip(self, self.member)
        end)
        card.memberHover:SetScript("OnLeave", function()
            if GameTooltip then
                GameTooltip:Hide()
            end
        end)
    end
    card.memberHover.member = member
    card.memberHover:SetShown(member ~= nil)
end

function W.paintPortrait(card, look, width)
    local DS = ns.DS
    portraitParts(card)
    local size, top, badge, titleTop = geometry(card.sizeWidth or width,
        look.statusRoom or look.status ~= nil or look.level ~= nil, card.portraitSize)
    local bottom = top + size
    local x, y = width / 2, top + size / 2
    card:SetWidth(width)
    card.disc:SetSize(size, size)
    card.disc:ClearAllPoints()
    card.disc:SetPoint("CENTER", card, "TOPLEFT", x, -y)
    local shade = math.floor(size * SHADE_SIZE)
    card.shadow:SetSize(shade, shade)
    card.shadow:ClearAllPoints()
    card.shadow:SetPoint("CENTER", card.disc, "CENTER", 0, 0)
    card.shadow:SetShown(look.member ~= nil or look.fill ~= nil)
    -- Everyone in the group (and one invited into it): the box in their
    -- class colour, a soft light one while their class isn't known.
    local lit = look.member ~= nil or look.panel == true
    for _, piece in ipairs(card.lightBox) do
        piece:SetShown(lit)
    end
    if lit then
        local class = look.member and look.member.classToken or look.titleIcon
        local cr, cg, cb
        if class then
            cr, cg, cb = DS:ClassColor(class)
        else
            cr, cg, cb = DS:Color("text")
        end
        for _, piece in ipairs(card.lightBox) do
            piece:SetColorTexture(cr, cg, cb, LIGHT_ALPHA)
        end
        local body = card.lightBody
        if CreateColor and body.SetGradient then
            body:SetColorTexture(1, 1, 1, 1)
            body:SetGradient("VERTICAL", CreateColor(cr, cg, cb, 0), CreateColor(cr, cg, cb, LIGHT_ALPHA))
        end
    end
    -- A member: the class colour's disc, the dark edge on it, the art inside
    -- that; any other portrait has the thin ring texture.
    local ringWidth = math.max(RING_MIN, math.floor(size * RING_SHARE + 0.5))
    card.classRing:SetShown(look.member ~= nil)
    card.edge:SetShown(look.member ~= nil)
    if look.member then
        local cr, cg, cb = DS:ClassColor(look.member.classToken)
        card.classRing:SetColorTexture(1, 1, 1, 1)
        if CreateColor and card.classRing.SetGradient then
            card.classRing:SetGradient("VERTICAL", CreateColor(cr * RING_DIM, cg * RING_DIM, cb * RING_DIM, 1),
                CreateColor(cr, cg, cb, 1))
        else
            card.classRing:SetColorTexture(cr, cg, cb, 1)
        end
    end
    if look.member then
        card.classRing:SetAllPoints(card.disc)
        card.edge:ClearAllPoints()
        card.edge:SetPoint("TOPLEFT", card.disc, "TOPLEFT", ringWidth, -ringWidth)
        card.edge:SetPoint("BOTTOMRIGHT", card.disc, "BOTTOMRIGHT", -ringWidth, ringWidth)
    end
    local inset = look.member and ringWidth + EDGE or ART_INSET
    card.artInset = inset
    card.art:ClearAllPoints()
    card.art:SetPoint("TOPLEFT", card.disc, "TOPLEFT", inset, -inset)
    card.art:SetPoint("BOTTOMRIGHT", card.disc, "BOTTOMRIGHT", -inset, inset)
    card.vignette:ClearAllPoints()
    card.vignette:SetAllPoints(look.member and card.art or card.disc)
    -- look.roles ("HD"): a place for either role shows both badges on the
    -- circle, side by side around its lowest point.
    local roles = look.roles and #look.roles > 1 and look.roles or nil
    local badgeIcon = math.floor(badge * BADGE_ICON)
    card.badge2:SetShown(roles ~= nil)
    if roles then
        local r = size / 2
        local dx = math.min(r, (badge + BADGE_GAP) / 2)
        local dy = math.sqrt(r * r - dx * dx)
        for i, part in ipairs({ card.badge, card.badge2 }) do
            part:SetSize(badge, badge)
            part:ClearAllPoints()
            part:SetPoint("CENTER", card, "TOPLEFT", x + (i == 1 and -dx or dx), -(y + dy))
            Widgets.setRoleIcon(part.icon, string.sub(roles, i, i))
            part.icon:SetSize(badgeIcon, badgeIcon)
        end
    else
        card.badge:SetSize(badge, badge)
        card.badge:ClearAllPoints()
        card.badge:SetPoint("CENTER", card, "TOPLEFT", x, -bottom)
        Widgets.setRoleIcon(card.badge.icon, look.role)
        card.badge.icon:SetSize(badgeIcon, badgeIcon)
    end
    local statusBottom = -(top - math.floor(size * SHADE_ROOM) - STATUS_GAP)
    card.levelPill:SetShown(look.level ~= nil)
    local levelRoom = 0
    if look.level then
        card.levelPill:SetStyle("textDim")
        card.levelPill.border:SetSurface({ "black", STATUS_FILL })
        card.levelPill.border:SetEdge("none")
        DS:SetTextColor(card.levelPill.label, "goldSoft")
        card.levelPill.label:SetText(look.level)
        local levelWidth = math.ceil(card.levelPill.label:GetStringWidth() or 30) + 2 * STATUS_PAD
        card.levelPill:SetWidth(levelWidth)
        card.levelPill:ClearAllPoints()
        card.levelPill:SetPoint("BOTTOMRIGHT", card, "TOPLEFT", width - CARD_SIDE, statusBottom)
        levelRoom = levelWidth + STATUS_GAP / 4
    end
    card.status:SetShown(look.status ~= nil)
    if look.status then
        -- The design's status: a dark pill without an edge, its dot and
        -- words in the state's colour, cut with "..." to the card's width.
        local tone = look.status.color or "gold"
        card.status:SetStyle(tone)
        card.status.border:SetSurface({ "black", STATUS_FILL })
        card.status.border:SetEdge("none")
        DS:SetTextColor(card.status.label, STATUS_TEXT[tone] or tone)
        card.status.label:SetWordWrap(false)
        card.status.label:SetWidth(0)
        card.status.label:SetText(look.status.text)
        local around = 2 * STATUS_PAD + STATUS_DOT + 5
        local words = math.min(math.ceil(card.status.label:GetStringWidth() or 54),
            width - 2 * CARD_SIDE - around - levelRoom)
        card.status.label:SetWidth(words)
        card.status:SetWidth(words + around)
        card.status.dot:SetVertexColor(DS:Color(tone))
        card.status:ClearAllPoints()
        if look.statusLeft then
            card.status:SetPoint("BOTTOMLEFT", card, "TOPLEFT", CARD_SIDE, statusBottom)
        else
            card.status:SetPoint("BOTTOM", card, "TOPLEFT", x, statusBottom)
        end
    end
    local ring = RINGS[look.kind] or RINGS.open
    card.ring:SetTexture(DS.assets[ring[1]])
    card.ring:SetShown(look.member == nil)
    if ring[2] then
        card.ring:SetVertexColor(DS:Color(ring[2], ring[3]))
    end
    card.disc:SetShown(look.member == nil)
    if look.fill then
        card.disc:SetVertexColor(look.fill[1], look.fill[2], look.fill[3], look.fill[4] or 1)
    else
        card.disc:SetVertexColor(DS:Color(ring[4], ring[5]))
    end
    local empty = look.member == nil and look.fill == nil
    card.vignette:SetShown(not empty)
    card.vignette:SetAlpha(look.member and 0.6 or 1)
    card.rim:SetShown(empty)
    card.well:SetShown(empty)
    if empty then
        local inner = size - 2 * math.max(INSET_MIN, math.floor(size * INSET_SHARE + 0.5))
        for _, texture in ipairs({ card.rim, card.well }) do
            texture:SetSize(inner, inner)
            texture:ClearAllPoints()
            texture:SetPoint("CENTER", card.disc, "CENTER", 0, 0)
        end
    end
    card.plusIcon:SetShown(look.plus == true)
    card.plusIcon:SetSize(math.floor(size * 0.24), math.floor(size * 0.24))
    card.plusIcon:SetVertexColor(DS:Color("goldMuted"))
    card.big:Hide()
    card.big:SetAlpha(1)
    card.more:Hide()
    for _, icon in ipairs(card.small) do
        icon:Hide()
    end
    if look.faintClass then
        portraitIcons(card, { look.faintClass }, size, x, y)
        card.big:SetAlpha(0.5)
    else
        portraitIcons(card, look.classes or {}, size, x, y)
    end
    local sub = look.sub
    if look.member then
        local specName = Widgets.paintArt(card, look.member, size, size)
        sub = sub or W.memberSpec(look.member, specName)
    else
        Widgets.hideArt(card)
    end
    card.title:SetFontObject(DS:GetFont("placeName"))
    card.title:SetText(look.title or "")
    tint(card.title, look.titleColor or "text")
    portraitTitle(card, width, titleTop, look.titleIcon, look.arrow == true, look.crown == true)
    card.arrow:SetVertexColor(DS:Color("goldMuted"))
    local below = titleTop + TITLE_LINE
    card.sub:SetFontObject(DS:GetFont("placeSpec"))
    card.sub:SetText(sub or "")
    tint(card.sub, look.subColor)
    card.sub:SetWidth(width - 2 * CARD_SIDE)
    card.sub:ClearAllPoints()
    card.sub:SetPoint("TOP", card, "TOPLEFT", x, -below)
    if (sub or "") ~= "" then
        below = below + SUB_LINE
    end
    for i, note in ipairs(card.notes) do
        local entry = look.notes and look.notes[i]
        note:SetShown(entry ~= nil)
        note:SetText(entry and entry.text or "")
        if entry then
            tint(note, entry.color or "textDim")
            note:SetWidth(width - 2 * CARD_SIDE)
            note:ClearAllPoints()
            note:SetPoint("TOP", card, "TOPLEFT", x, -(below + NOTE_GAP))
            below = below + NOTE_GAP + math.max(NOTE_LINE, math.ceil(note:GetStringHeight() or NOTE_LINE))
        end
    end
    below = below + CARD_BOTTOM
    card:SetHeight(below)
    return below
end
