local _, ns = ...

-- The design system's helpers: colours, fonts, fills, borders, gradients.
-- Each falls back to something plainer when the client lacks a feature
-- (gradients, masks, a font file), so the window always builds.
local DS = ns.DS

local colorCache = {}

local function hexToRGB(hex)
    hex = string.gsub(hex, "#", "")
    return tonumber(string.sub(hex, 1, 2), 16) / 255, tonumber(string.sub(hex, 3, 4), 16) / 255,
        tonumber(string.sub(hex, 5, 6), 16) / 255
end

-- DS:Color("gold"), DS:Color("#ffd100") or DS:Color("gold", 0.5): r, g, b, a.
function DS:Color(name, alpha)
    local color = colorCache[name]
    if not color then
        color = { hexToRGB(self.colors[name] or name) }
        colorCache[name] = color
    end
    return color[1], color[2], color[3], alpha or 1
end

function DS:Hex(name)
    local r, g, b = self:Color(name)
    return string.format("%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5),
        math.floor(b * 255 + 0.5))
end

-- "|cffffd100text|r" in a token's colour.
function DS:Colored(name, text)
    return string.format("|cff%s%s|r", self:Hex(name), tostring(text))
end

function DS:ColorObj(name, alpha)
    if not CreateColor then
        return nil
    end
    return CreateColor(self:Color(name, alpha))
end

local CLASS_FALLBACK = {
    WARRIOR = { 0.78, 0.61, 0.43 }, PALADIN = { 0.96, 0.55, 0.73 }, HUNTER = { 0.67, 0.83, 0.45 },
    ROGUE = { 1, 0.96, 0.41 }, PRIEST = { 1, 1, 1 }, SHAMAN = { 0, 0.44, 0.87 }, MAGE = { 0.25, 0.78, 0.92 },
    WARLOCK = { 0.53, 0.53, 0.93 }, DRUID = { 1, 0.49, 0.04 },
}

function DS:ClassColor(classFile)
    local colors = RAID_CLASS_COLORS
    local color = colors and classFile and colors[classFile]
    if color then
        return color.r, color.g, color.b, 1
    end
    local fallback = classFile and CLASS_FALLBACK[classFile]
    if fallback then
        return fallback[1], fallback[2], fallback[3], 1
    end
    return self:Color("text")
end

-- How hard a dungeon is for a player level: "levelOk" inside the range,
-- "levelAlmost" 1-2 below it, "levelHard" 3-4 below, "levelHigh" further
-- below, "levelLow" above it.
function DS:LevelColorName(playerLevel, minLevel, maxLevel)
    if not (playerLevel and minLevel and maxLevel) then
        return "textMuted"
    end
    if playerLevel > maxLevel then
        return "levelLow"
    end
    if playerLevel >= minLevel then
        return "levelOk"
    end
    local below = minLevel - playerLevel
    if below <= 2 then
        return "levelAlmost"
    elseif below <= 4 then
        return "levelHard"
    end
    return "levelHigh"
end

-- How hard a quest is, as WoW colours it: "levelHigh" (red) 5 or more levels
-- over the player, "levelHard" (orange) 3-4 over, "levelAlmost" (yellow)
-- from 2 under to 2 over, "levelOk" (green) lower while it still gives
-- experience, "levelLow" (grey) further under (WoW's green range).
function DS:QuestLevelColorName(playerLevel, questLevel)
    if not (playerLevel and questLevel) then
        return "textMuted"
    end
    local over = questLevel - playerLevel
    if over >= 5 then
        return "levelHigh"
    elseif over >= 3 then
        return "levelHard"
    elseif over >= -2 then
        return "levelAlmost"
    end
    local green
    if playerLevel <= 5 then
        green = 5
    elseif playerLevel <= 39 then
        green = math.floor(playerLevel / 10) + 5
    elseif playerLevel <= 59 then
        green = math.floor(playerLevel / 5) + 1
    else
        green = 9
    end
    return -over > green and "levelLow" or "levelOk"
end

-- WoW's own quest mark, everywhere a quest is listed: the yellow ! for a
-- quest to get ("get"), the ? for one in the quest log ("log", grey) and
-- one that can be turned in ("complete", yellow).
function DS:QuestMark(parent)
    local texture = parent:CreateTexture(nil, "ARTWORK")
    texture:SetSize(self.size.questMark, self.size.questMark)
    return texture
end

function DS:SetQuestMark(texture, state)
    texture:SetTexture(self.assets[state == "get" and "questAvailable" or "questActive"])
    texture:SetDesaturated(state == "log")
end

local fontObjects = {}


function DS:GetFont(style)
    if fontObjects[style] then
        return fontObjects[style]
    end
    local spec = self.fonts[style] or self.fonts.body
    local font = CreateFont("ForeverGroupsFont_" .. style)
    local ok = pcall(font.SetFont, font, self:FontFile(spec[1]), spec[2], spec[3])
    if not ok or not font:GetFont() then
        font:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", spec[2], spec[3])
    end
    if ns.Log then
        ns.Log.debug("font %s: %s", style, tostring((font:GetFont())))
    end
    font:SetTextColor(self:Color(spec[4]))
    font:SetShadowColor(0, 0, 0, 0.9)
    font:SetShadowOffset(1, -1)
    fontObjects[style] = font
    return font
end

-- A size on the type scale (DS.TYPE_STEPS): the nearest step not above it,
-- the smallest under it; bigger than the top step (a "+" glyph) stays.
function DS:TypeStep(size)
    local steps = self.TYPE_STEPS
    if size > steps[#steps] then
        return size
    end
    local chosen = steps[1]
    for _, step in ipairs(steps) do
        if step <= size then
            chosen = step
        end
    end
    return chosen
end

-- One of WoW's font objects (GameFontNormal, ...) in the addon's letter: its
-- size on the type scale and its shadow kept, its colour the design's, the
-- gold ones in the bolder cut. Nil where
-- the client can't copy a font object; the caller keeps WoW's own then.
local likeObjects = {}

function DS:FontLike(template)
    if likeObjects[template] ~= nil then
        return likeObjects[template] or nil
    end
    likeObjects[template] = false
    local base = _G[template]
    if type(base) ~= "table" or type(base.GetFont) ~= "function" then
        return nil
    end
    local _, size, flags = base:GetFont()
    size = size and self:TypeStep(size)
    local font = CreateFont("ForeverGroupsFontLike_" .. template)
    if not size or type(font.CopyFontObject) ~= "function" or not pcall(font.CopyFontObject, font, base) then
        return nil
    end
    local bold = template:find("^GameFontNormal") ~= nil
    if not pcall(font.SetFont, font, self:FontFile(bold and "bodyBold" or "body"), size, flags or "")
        or not font:GetFont() then
        return nil
    end
    -- In the design's colours: white text is its warm text, WoW's grey its dim.
    if template:find("Highlight") then
        font:SetTextColor(self:Color("text"))
    elseif template:find("Disable") then
        font:SetTextColor(self:Color("textDim"))
    elseif bold then
        font:SetTextColor(self:Color("gold"))
    end
    likeObjects[template] = font
    return font
end

-- DS:Text(parent, "label", "ROLE"): a font string in a style.
function DS:Text(parent, style, text, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    fs:SetFontObject(self:GetFont(style))
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    fs.dsStyle = style
    if text then
        fs:SetText(text)
    end
    return fs
end

-- A soft glow behind a title, as the design's text-shadow: WoW can't blur
-- text, so a blurred oval (media\ui\glow-soft) lights up the space
-- behind it.
function DS:Glow(fs, color, alpha)
    local parent = fs:GetParent()
    local halo = parent:CreateTexture(nil, "BACKGROUND", nil, 7)
    halo:SetTexture(self.assets.glow)
    halo:SetBlendMode("ADD")
    halo:SetVertexColor(self:Color(color or "gold", alpha or 0.22))
    halo:SetPoint("TOPLEFT", fs, "TOPLEFT", -15, 10)
    halo:SetPoint("BOTTOMRIGHT", fs, "BOTTOMRIGHT", 15, -10)
    fs:SetShadowColor(0, 0, 0, 0.35)
    fs.halo = halo
end

function DS:SetTextColor(fs, name, alpha)
    fs:SetTextColor(self:Color(name, alpha))
end

function DS:Fill(frame, color, alpha, layer, sublevel)
    local texture = frame:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel or 0)
    texture:SetColorTexture(self:Color(color, alpha))
    texture:SetAllPoints(frame)
    return texture
end

-- Paints a texture with a gradient: "VERTICAL" goes from bottom to top,
-- "HORIZONTAL" from left to right. Without gradients, the middle colour.
function DS:PaintGradient(texture, orientation, fromColor, fromAlpha, toColor, toAlpha)
    texture:SetColorTexture(1, 1, 1, 1)
    local from, to = self:ColorObj(fromColor, fromAlpha), self:ColorObj(toColor, toAlpha)
    if from and to and texture.SetGradient and pcall(texture.SetGradient, texture, orientation, from, to) then
        return
    end
    local r1, g1, b1, a1 = self:Color(fromColor, fromAlpha)
    local r2, g2, b2, a2 = self:Color(toColor, toAlpha)
    texture:SetColorTexture((r1 + r2) / 2, (g1 + g2) / 2, (b1 + b2) / 2, (a1 + a2) / 2)
end

function DS:Gradient(frame, orientation, fromColor, fromAlpha, toColor, toAlpha, layer, sublevel)
    local texture = frame:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel or 0)
    self:PaintGradient(texture, orientation, fromColor, fromAlpha, toColor, toAlpha)
    texture:SetAllPoints(frame)
    return texture
end

-- A rounded box, as the design draws it. WoW has no rounded corners, so the
-- box is pieced together: the fill (straight parts and a quarter disc per
-- corner, media\ui\corner-fill) under the frame's own textures and text,
-- and the 1 px edge (lines and a quarter ring per corner,
-- media\ui\corner-ring-<r>) on a frame above everything in it, so nothing
-- covers the corners. Returns { SetColor, SetFill, SetShown }.
local CORNERS = {
    { "TOPLEFT", 0, 1, 0, 1 }, { "TOPRIGHT", 1, 0, 0, 1 },
    { "BOTTOMLEFT", 0, 1, 1, 0 }, { "BOTTOMRIGHT", 1, 0, 1, 0 },
}

function DS:Round(frame, fill, fillAlpha, edge, edgeAlpha, radius)
    local r = radius or self.radius.medium
    local fills, lines = {}, {}
    local function piece(owner, list, layer, sublevel)
        local texture = owner:CreateTexture(nil, layer, nil, sublevel)
        list[#list + 1] = texture
        return texture
    end
    local center = piece(frame, fills, "BACKGROUND", -8)
    center:SetPoint("TOPLEFT", r, 0)
    center:SetPoint("BOTTOMRIGHT", -r, 0)
    for _, side in ipairs({ "LEFT", "RIGHT" }) do
        local strip = piece(frame, fills, "BACKGROUND", -8)
        strip:SetPoint("TOP" .. side, 0, -r)
        strip:SetPoint("BOTTOM" .. side, 0, r)
        strip:SetWidth(r)
    end
    local front = CreateFrame("Frame", nil, frame)
    front:SetAllPoints(frame)
    local level = frame.GetFrameLevel and frame:GetFrameLevel()
    if type(level) == "number" then
        front:SetFrameLevel(level + 12)
    end
    if front.EnableMouse then
        front:EnableMouse(false)
    end
    -- With WoW's UI scale below 1 a line of 1 is less than a screen pixel and
    -- shows or vanishes by where it falls: at least one pixel (PixelUtil).
    local function thin(texture, set)
        local pixel = PixelUtil and PixelUtil["Set" .. set]
        if not (pixel and pcall(pixel, texture, 1, 1)) then
            texture["Set" .. set](texture, 1)
        end
    end
    local top = piece(front, lines, "OVERLAY", 7)
    top:SetPoint("TOPLEFT", r, 0)
    top:SetPoint("TOPRIGHT", -r, 0)
    thin(top, "Height")
    local bottom = piece(front, lines, "OVERLAY", 7)
    bottom:SetPoint("BOTTOMLEFT", r, 0)
    bottom:SetPoint("BOTTOMRIGHT", -r, 0)
    thin(bottom, "Height")
    local left = piece(front, lines, "OVERLAY", 7)
    left:SetPoint("TOPLEFT", 0, -r)
    left:SetPoint("BOTTOMLEFT", 0, r)
    thin(left, "Width")
    local right = piece(front, lines, "OVERLAY", 7)
    right:SetPoint("TOPRIGHT", 0, -r)
    right:SetPoint("BOTTOMRIGHT", 0, r)
    thin(right, "Width")
    local fillCorners, ringCorners = {}, {}
    for _, corner in ipairs(CORNERS) do
        local disc = piece(frame, fills, "BACKGROUND", -8)
        disc:SetSize(r, r)
        disc:SetPoint(corner[1])
        fillCorners[#fillCorners + 1] = { disc, corner }
        local ring = piece(front, lines, "OVERLAY", 7)
        ring:SetSize(r, r)
        ring:SetPoint(corner[1])
        ringCorners[#ringCorners + 1] = { ring, corner }
    end
    local fillColor, edgeColor = { fill or "window", fill and fillAlpha or 0 }, { edge or "line", edgeAlpha or 1 }
    local shown = true
    local function tint(texture, cornerFile, corner, color, alpha)
        local red, green, blue, a = self:Color(color, alpha)
        if cornerFile then
            texture:SetTexture(cornerFile)
            texture:SetTexCoord(corner[2], corner[3], corner[4], corner[5])
            texture:SetVertexColor(red, green, blue, a)
        else
            texture:SetColorTexture(red, green, blue, a)
        end
    end
    local function paint()
        for i = 1, 3 do
            tint(fills[i], nil, nil, fillColor[1], fillColor[2])
        end
        for _, entry in ipairs(fillCorners) do
            tint(entry[1], self.assets.cornerFill, entry[2], fillColor[1], fillColor[2])
        end
        local alpha = shown and edgeColor[2] or 0
        for i = 1, 4 do
            tint(lines[i], nil, nil, edgeColor[1], alpha)
        end
        for _, entry in ipairs(ringCorners) do
            tint(entry[1], self.assets.cornerRing .. r, entry[2], edgeColor[1], alpha)
        end
    end
    local box = { edge = front, radius = r, fills = fills }
    function box.SetColor(_, name, alpha)
        edgeColor = { name, alpha or 1 }
        paint()
    end
    function box.SetFill(_, name, alpha)
        fillColor = { name, alpha or 1 }
        paint()
    end
    function box.SetShown(_, on)
        shown = on and true or false
        paint()
    end
    paint()
    return box
end

-- A surface or edge by name, or a { colour, alpha } of one's own (a pill in
-- a role's colour).
function DS:Surface(name)
    return type(name) == "table" and name or self.surfaces[name] or self.surfaces.none
end

function DS:Edge(name)
    return type(name) == "table" and name or self.edges[name] or self.edges.none
end

-- A rounded box from the design system's names: DS:Box(frame, "field",
-- "line", "medium"). Returns the box with :SetSurface(name) and
-- :SetEdge(name), and :SetShown(on) for its edge.
function DS:Box(frame, surface, edge, radius)
    local fill, line = self:Surface(surface), self:Edge(edge)
    local r = type(radius) == "number" and radius or self.radius[radius or "medium"]
    local box = self:Round(frame, fill[1], fill[2], line[1], line[2], r)
    function box.SetSurface(_, name)
        local value = DS:Surface(name)
        box:SetFill(value[1], value[2])
    end
    function box.SetEdge(_, name)
        local value = DS:Edge(name)
        box:SetColor(value[1], value[2])
    end
    return box
end

-- Paints a box in a state of DS.states: kind "choice" or "segment",
-- selected or not. label and glow are optional; tint is the item's own
-- colour for a state that asks for it.
function DS:PaintState(box, kind, selected, label, glow, tint)
    local state = self.states[kind][selected and "selected" or "normal"]
    box:SetSurface(state.tint and tint and { tint, self.alpha.chosenRow } or state.surface)
    box:SetEdge(state.edge)
    if label then
        self:SetTextColor(label, state.text)
    end
    if glow then
        glow:SetShown(state.glow == true)
    end
end

-- A soft glow outside a box with corners of radius 8, fading out over 12
-- pixels: nine pieces (media\ui\glow-corner, glow-edge; their sizes match
-- tools/uitextures.py) on a frame under the box. Returns that frame; show
-- or hide it.
local GLOW_MARGIN, GLOW_RADIUS = 12, 8

function DS:GlowBox(frame, color, alpha)
    local tile = GLOW_MARGIN + GLOW_RADIUS
    local glow = CreateFrame("Frame", nil, frame)
    glow:SetPoint("TOPLEFT", -GLOW_MARGIN, GLOW_MARGIN)
    glow:SetPoint("BOTTOMRIGHT", GLOW_MARGIN, -GLOW_MARGIN)
    local level = frame.GetFrameLevel and frame:GetFrameLevel()
    if type(level) == "number" then
        glow:SetFrameLevel(math.max(0, level - 1))
    end
    if glow.EnableMouse then
        glow:EnableMouse(false)
    end
    local r, g, b = self:Color(color or "gold")
    local pieces = {}
    local function piece(file, coords)
        local texture = glow:CreateTexture(nil, "BACKGROUND")
        texture:SetTexture(file)
        texture:SetTexCoord(unpack(coords))
        texture:SetVertexColor(r, g, b, alpha or 0.15)
        texture:SetBlendMode("BLEND")
        pieces[#pieces + 1] = texture
        return texture
    end
    -- Another colour later (a card that turns green).
    function glow.SetColor(_, name, value)
        local red, green, blue = DS:Color(name)
        for _, texture in ipairs(pieces) do
            texture:SetVertexColor(red, green, blue, value or alpha or 0.15)
        end
    end
    for _, corner in ipairs(CORNERS) do
        local texture = piece(self.assets.glowCorner, { corner[2], corner[3], corner[4], corner[5] })
        texture:SetSize(tile, tile)
        texture:SetPoint(corner[1])
    end
    local left = piece(self.assets.glowEdge, { 0, 1, 0, 1 })
    left:SetPoint("TOPLEFT", 0, -tile)
    left:SetPoint("BOTTOMLEFT", 0, tile)
    left:SetWidth(tile)
    local right = piece(self.assets.glowEdge, { 1, 0, 0, 1 })
    right:SetPoint("TOPRIGHT", 0, -tile)
    right:SetPoint("BOTTOMRIGHT", 0, tile)
    right:SetWidth(tile)
    local top = piece(self.assets.glowEdge, { 0, 0, 1, 0, 0, 1, 1, 1 })
    top:SetPoint("TOPLEFT", tile, 0)
    top:SetPoint("TOPRIGHT", -tile, 0)
    top:SetHeight(tile)
    local bottom = piece(self.assets.glowEdge, { 1, 0, 0, 0, 1, 1, 0, 1 })
    bottom:SetPoint("BOTTOMLEFT", tile, 0)
    bottom:SetPoint("BOTTOMRIGHT", -tile, 0)
    bottom:SetHeight(tile)
    glow:Hide()
    return glow
end

-- Where the dashes go between from and to, centred so both ends look alike.
local DASH, DASH_GAP = 4, 4

local function dashesBetween(from, to)
    local step = DASH + DASH_GAP
    local count = math.max(0, math.floor((to - from + DASH_GAP) / step))
    local first = from + math.floor((to - from - (count * step - DASH_GAP)) / 2)
    local list = {}
    for i = 0, count - 1 do
        list[#list + 1] = first + i * step
    end
    return list
end

-- A 1 px edge drawn in pieces on the frame itself, solid or dashed, with
-- rounded corners: for a box whose edge is dashed (an open or invited place).
-- pieces: the frame's list to keep them in (painted again, not added to).
-- opts: { width, height, inset, radius, color = { r, g, b, a }, dashed }.
function DS:PaintEdge(frame, pieces, opts)
    for _, piece in ipairs(pieces) do
        piece:Hide()
    end
    local color, radius, inset = opts.color, opts.radius or 0, opts.inset or 0
    local used = 0
    local function piece(x, y, w, h)
        used = used + 1
        local texture = pieces[used]
        if not texture then
            texture = frame:CreateTexture(nil, "BORDER")
            pieces[used] = texture
        end
        texture:SetColorTexture(color[1], color[2], color[3], color[4])
        texture:ClearAllPoints()
        texture:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -y)
        texture:SetSize(w, h)
        texture:Show()
    end
    local left, right = inset, math.floor(opts.width) - inset - 1
    local top, bottom = inset, math.floor(opts.height) - inset - 1
    if radius > 0 then
        local seen = {}
        for i = 0, radius * 2 do
            local angle = (i / (radius * 2)) * math.pi / 2
            local dx = math.floor(radius - radius * math.cos(angle) + 0.5)
            local dy = math.floor(radius - radius * math.sin(angle) + 0.5)
            local key = dx * 100 + dy
            if not seen[key] then
                seen[key] = true
                piece(left + dx, top + dy, 1, 1)
                piece(right - dx, top + dy, 1, 1)
                piece(left + dx, bottom - dy, 1, 1)
                piece(right - dx, bottom - dy, 1, 1)
            end
        end
    end
    if not opts.dashed then
        local across, down = right - left - 2 * radius - 1, bottom - top - 2 * radius - 1
        piece(left + radius + 1, top, across, 1)
        piece(left + radius + 1, bottom, across, 1)
        piece(left, top + radius + 1, 1, down)
        piece(right, top + radius + 1, 1, down)
        return
    end
    local gap = radius > 0 and DASH_GAP or 0
    for _, x in ipairs(dashesBetween(left + radius + gap, right - radius - gap + 1)) do
        piece(x, top, DASH, 1)
        piece(x, bottom, DASH, 1)
    end
    local away = radius > 0 and radius + gap or DASH + DASH_GAP
    for _, y in ipairs(dashesBetween(top + away, bottom - away + 1)) do
        piece(left, y, 1, DASH)
        piece(right, y, 1, DASH)
    end
end

-- A horizontal hairline: "line", or "gold" fading out at both ends.
function DS:Divider(parent, style)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetHeight(1)
    if style == "gold" then
        local left = frame:CreateTexture(nil, "ARTWORK")
        left:SetPoint("TOPLEFT")
        left:SetPoint("BOTTOMRIGHT", frame, "BOTTOM")
        self:PaintGradient(left, "HORIZONTAL", "borderBright", 0, "gold", 1)
        local right = frame:CreateTexture(nil, "ARTWORK")
        right:SetPoint("TOPLEFT", frame, "TOP")
        right:SetPoint("BOTTOMRIGHT")
        self:PaintGradient(right, "HORIZONTAL", "gold", 1, "borderBright", 0)
    else
        self:Fill(frame, "line", 1, "ARTWORK")
    end
    return frame
end

-- The small gold diamond in front of section titles.
function DS:Diamond(parent, size)
    local texture = parent:CreateTexture(nil, "ARTWORK")
    texture:SetSize(size or 7, size or 7)
    self:PaintGradient(texture, "VERTICAL", "borderBright", 1, "goldLight", 1)
    if texture.SetRotation then
        texture:SetRotation(math.rad(45))
    end
    return texture
end

-- The diamond centred on the title's capitals, gap pixels left of it: a
-- line of text is centred lower than its capitals (room for descenders).
function DS:BeforeTitle(diamond, title, gap)
    diamond:ClearAllPoints()
    diamond:SetPoint("CENTER", title, "LEFT", -gap, self.size.capitalsLift)
end

function DS:AtlasExists(atlas)
    if not (atlas and C_Texture and C_Texture.GetAtlasInfo) then
        return false
    end
    local ok, info = pcall(C_Texture.GetAtlasInfo, atlas)
    return ok and info ~= nil
end

-- An atlas when the client has it, else the file (with texture coordinates).
function DS:SetIcon(texture, atlas, file, left, right, top, bottom)
    if self:AtlasExists(atlas) then
        texture:SetAtlas(atlas)
        texture:SetTexCoord(0, 1, 0, 1)
    elseif file then
        texture:SetTexture(file)
        if left then
            texture:SetTexCoord(left, right, top, bottom)
        else
            texture:SetTexCoord(0, 1, 0, 1)
        end
    end
end

-- A round mask over a texture (square without masks). area: the region the
-- circle fills (the texture by default; a bigger one cuts a round corner out
-- of the texture). TempPortraitAlphaMask has a sharp edge in this client;
-- Interface\Masks\CircleMaskScalable loads but draws blurred (/fgp circle,
-- 2026-11-27).
function DS:RoundMask(frame, texture, area)
    if not frame.CreateMaskTexture then
        return nil
    end
    local ok, mask = pcall(frame.CreateMaskTexture, frame)
    if not ok or not mask then
        return nil
    end
    mask:SetTexture(self.assets.circleMask, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(area or texture)
    texture:AddMaskTexture(mask)
    return mask
end

-- The part of a picture (area { left, right, top, bottom } in its file,
-- aspect: its own width / height) that fills a place of width / height
-- wanted from its middle: left, right, top, bottom.
function DS:CoverCrop(area, aspect, wanted)
    local l, r, t, b = area[1], area[2], area[3], area[4]
    if wanted >= aspect then
        local part = (b - t) * aspect / wanted
        t = t + ((b - t) - part) / 2
        return l, r, t, t + part
    end
    local part = (r - l) * wanted / aspect
    l = l + ((r - l) - part) / 2
    return l, l + part, t, b
end

-- A picture cut to a box with round corners (WoW has no rounded mask): a
-- middle band, a strip above and below it, and four corners each under a
-- round mask. inset: from the frame's edge; radius: the corners'; square:
-- corners left square ({ BOTTOMLEFT = true, ... }). Returns
-- { Cover(atlas, width, height), CoverFile(file, crop, width, height),
-- SetShown, SetDesaturated, SetVertexColor, Fade(color, leftAlpha,
-- rightAlpha) }.
function DS:CreateRoundedArt(frame, inset, radius, sublevel, square)
    local art = { pieces = {}, shades = {} }
    local function piece(level)
        local texture = frame:CreateTexture(nil, "BACKGROUND", nil, level)
        texture:Hide()
        return texture
    end
    -- { x, y, w, h } as shares of the area, and the corner each one masks.
    local parts = {}
    local corners = { TOPLEFT = { 0, 0 }, TOPRIGHT = { 1, 0 }, BOTTOMLEFT = { 0, 1 }, BOTTOMRIGHT = { 1, 1 } }
    for _, name in ipairs({ "middle", "top", "bottom", "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }) do
        local entry = { name = name, art = piece(sublevel), shade = piece(sublevel + 1) }
        if corners[name] and frame.CreateMaskTexture and not (square and square[name]) then
            local area = CreateFrame("Frame", nil, frame)
            area:SetSize(2 * radius, 2 * radius)
            area:SetPoint(name, frame, name, (corners[name][1] == 0 and inset or -inset),
                (corners[name][2] == 0 and -inset or inset))
            self:RoundMask(frame, entry.art, area)
            self:RoundMask(frame, entry.shade, area)
        end
        parts[#parts + 1] = entry
        art.pieces[#art.pieces + 1] = entry.art
        art.shades[#art.shades + 1] = entry.shade
    end
    -- Each part's rectangle in the area of width w and height h.
    local function rect(name, w, h)
        local r = radius
        if name == "middle" then
            return 0, r, w, h - 2 * r
        elseif name == "top" then
            return r, 0, w - 2 * r, r
        elseif name == "bottom" then
            return r, h - r, w - 2 * r, r
        end
        return corners[name][1] == 0 and 0 or w - r, corners[name][2] == 0 and 0 or h - r, r, r
    end
    function art.Cover(_, atlas, width, height)
        local get = C_Texture and C_Texture.GetAtlasInfo
        local info = atlas and get and get(atlas)
        if not info then
            return false
        end
        art.atlas = atlas
        -- Without its coordinates: the whole atlas on one piece, square.
        if not (info.file and info.leftTexCoord and (info.height or 0) > 0 and height > 0) then
            for i, entry in ipairs(parts) do
                entry.single = i == 1
                if i == 1 then
                    entry.art:ClearAllPoints()
                    entry.art:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, -inset)
                    entry.art:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, inset)
                    entry.shade:SetAllPoints(entry.art)
                    entry.art:SetAtlas(atlas)
                end
            end
            return true
        end
        local l, r, t, b = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
        local wanted, own = width / height, info.width / info.height
        if wanted > own then
            local part = (b - t) * own / wanted
            t = t + ((b - t) - part) * 0.3
            b = t + part
        else
            local part = (r - l) * wanted / own
            l = l + ((r - l) - part) / 2
            r = l + part
        end
        art.place(info.file, l, r, t, b, width, height)
        return true
    end
    -- A texture (a path or file id) cut to crop ({ left, right, top, bottom }).
    function art.CoverFile(_, file, crop, width, height)
        art.atlas = nil
        art.place(file, crop[1], crop[2], crop[3], crop[4], width, height)
    end
    function art.place(file, l, r, t, b, width, height)
        for _, entry in ipairs(parts) do
            local x, y, w, h = rect(entry.name, width, height)
            for _, texture in ipairs({ entry.art, entry.shade }) do
                texture:ClearAllPoints()
                texture:SetPoint("TOPLEFT", frame, "TOPLEFT", inset + x, -(inset + y))
                texture:SetSize(w, h)
            end
            entry.art:SetTexture(file)
            entry.art:SetTexCoord(l + (r - l) * x / width, l + (r - l) * (x + w) / width,
                t + (b - t) * y / height, t + (b - t) * (y + h) / height)
            entry.x, entry.w, entry.width, entry.single = x, w, width, nil
        end
    end
    -- A dark gradient over the picture, left to right.
    function art.Fade(_, color, leftAlpha, rightAlpha)
        for _, entry in ipairs(parts) do
            local width = entry.width or 1
            local from = leftAlpha + (rightAlpha - leftAlpha) * (entry.x or 0) / width
            local to = leftAlpha + (rightAlpha - leftAlpha) * ((entry.x or 0) + (entry.w or width)) / width
            DS:PaintGradient(entry.shade, "HORIZONTAL", color, from, color, to)
        end
    end
    function art.SetShown(_, on)
        art.shown = on and true or false
        for i, entry in ipairs(parts) do
            local used = on and (entry.single == nil or i == 1)
            entry.art:SetShown(used)
            entry.shade:SetShown(used)
        end
    end
    function art.SetDesaturated(_, on)
        art.desaturated = on and true or false
        for _, texture in ipairs(art.pieces) do
            texture:SetDesaturated(on)
        end
    end
    function art.SetVertexColor(_, ...)
        for _, texture in ipairs(art.pieces) do
            texture:SetVertexColor(...)
        end
    end
    return art
end

-- level: a name in DS.hover ("row", "control", ...).
-- radius: a name in DS.radius for a frame with round corners (DS:HoverRound).
function DS:Hover(frame, level, radius)
    if radius then
        return self:HoverRound(frame, level, radius)
    end
    local texture = frame:CreateTexture(nil, "HIGHLIGHT")
    texture:SetColorTexture(1, 1, 1, self.hover[level] or self.hover.row)
    texture:SetAllPoints(frame)
    texture:SetBlendMode("ADD")
    return texture
end

-- The same light under the mouse in the shape of a rounded box (radius: a
-- name in DS.radius).
function DS:HoverRound(frame, level, radius)
    local box = self:Round(frame, "white", self.hover[level] or self.hover.row, nil, 0,
        self.radius[radius or "medium"])
    for _, texture in ipairs(box.fills) do
        texture:SetDrawLayer("HIGHLIGHT")
        texture:SetBlendMode("ADD")
    end
    return box
end

-- A tooltip like WoW's: a gold title and white text.
function DS:Tooltip(frame, title, text, anchor)
    frame:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, anchor or "ANCHOR_RIGHT")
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
