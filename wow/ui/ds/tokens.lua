local addonName, ns = ...
ns = ns or {}

-- The design system's tokens: every colour, space, size and font of the UI,
-- as the design has them. Change a value here and every component follows.
local DS = {}
ns.DS = DS

DS.MEDIA = "Interface\\AddOns\\" .. tostring(addonName or "ForeverGroups") .. "\\media\\"

DS.colors = {
    -- backgrounds
    window = "#14110d",
    headerTop = "#211b13",
    headerBottom = "#16130e",
    footerTop = "#16120d",
    footerBottom = "#1e1811",
    columnTop = "#1a1610",
    columnBottom = "#12100c",
    rightTop = "#13100c",
    rightBottom = "#0d0b08",
    -- cards, the class picker, popovers; a group's card in Who is looking
    surface = "#17130e",
    surfaceRaised = "#241c12",
    surfaceRaisedBottom = "#16120d",
    -- inputs, dropdowns, the search box, segmented controls; the chosen half
    inset = "#0d0b08",
    segment = "#2e2415",
    -- small labels and counts ("WC", "! 3"); a hovered row
    tag = "#221c13",
    rowHover = "#17140f",
    -- lines and edges
    line = "#2a2318",
    lineInner = "#221c13",
    lineStrong = "#3a2f1d",
    separator = "#4a3c22",
    border = "#6b5426",
    borderBright = "#8a6d2f",
    -- buttons
    red = "#a81f15",
    redBorder = "#f0c860",
    redLedge = "#5a0d06",
    redInner = "#3a0703",
    redOff = "#1c1812",
    -- the red button's light on top
    redGlow = "#ff9670",
    redLight = "#ffbe96",
    closeRed = "#9a1c12",
    closeEdge = "#e0b44f",
    tick = "#d9a400",
    -- portraits: the dark in an open one
    deep = "#0c0a08",
    -- text
    gold = "#ffd100",
    goldLight = "#ffe27a",
    text = "#ece4d4",
    goldSoft = "#e8d9a8",
    goldMuted = "#c9a85a",
    textMuted = "#9c9180",
    textDim = "#7a7060",
    textOnGold = "#14110d",
    -- status: gold busy, green complete, red someone left
    success = "#4fd06a",
    successText = "#8ff0a6",
    -- a killed boss's badge: deep enough for its check to stand out
    successDeep = "#2a8f42",
    dangerText = "#ff9a85",
    -- players who left the group: the state's dot, the open places' bars
    danger = "#ff7a5c",
    beta = "#ff9a5c",
    -- WoW's colour of an uncommon (green) item: a raid's key on the Raids tab
    itemUncommon = "#1eff00",
    -- a rare (blue) and an epic (purple) item, as WoW colours their names
    itemRare = "#0070dd",
    itemEpic = "#a335ee",
    -- roles
    tank = "#5aa2ff",
    heal = "#4fd06a",
    dps = "#ff5a4a",
    -- a dungeon's level range against the player's level
    levelOk = "#4fd06a",
    levelAlmost = "#ffe14d",
    levelHard = "#ff8a3d",
    levelHigh = "#ff4a3d",
    levelLow = "#9a9a9a",
    black = "#000000",
    white = "#ffffff",
}

-- The look of a choice, normal and selected: its surface, edge, text colour
-- and whether it glows. A surface "tint" is the item's own colour at
-- DS.alpha.chosenRow (a role row without spec art).
DS.states = {
    -- the role rows
    choice = {
        normal = { surface = "row", edge = "line", text = "textMuted" },
        selected = { surface = "row", edge = "gold", text = "text", glow = true, tint = true },
    },
    -- a place of the party (who is on it, an invited player, an open place,
    -- one with classes wished for)
    place = {
        member = { surface = "row", edge = "line" },
        invite = { surface = "row", edge = "line" },
        open = { surface = "slot", edge = "none", dashed = "dashed" },
        -- as a dungeon row folded open
        wished = { surface = "open", edge = "border" },
    },
    -- a half of a segmented control (Join / Lead)
    segment = {
        normal = { surface = "none", edge = "none", text = "textMuted" },
        selected = { surface = "segment", edge = "border", text = "gold" },
    },
}

-- The banner of Who is looking (DS:CreateStatusBanner): green while joining
-- or forming a group, gold while recruiting for the player's own.
DS.statusLooks = {
    success = { surface = "success", edge = "successSoft", glow = "success", glowAlpha = "glowSuccess",
        dot = "success", title = "successText" },
    gold = { surface = "open", edge = "border", glow = "gold", glowAlpha = "glow", dot = "gold", title = "gold" },
    danger = { surface = "danger", edge = "line", glow = "danger", glowAlpha = "glow", dot = "danger",
        title = "dangerText" },
}

-- How much a box lights up under the mouse.
DS.hover = { faint = 0.03, row = 0.04, control = 0.06, strong = 0.08 }

-- Surfaces: the fill of a box, a colour and how opaque it is. Use these
-- names (DS:Box) rather than a colour and a number. The design's tints: gold
-- 7-16 %, green 12 %, red 10-14 %, blue 8 %, black 35-90 %.
DS.surfaces = {
    none = { "window", 0 },
    window = { "window", 1 },
    -- inputs: tick boxes, the search box, dropdowns, segmented controls
    field = { "inset", 0.8 },
    -- small square buttons (settings, refresh, filter)
    control = { "window", 0.4 },
    -- buttons with a gold edge
    button = { "window", 0.35 },
    danger = { "dps", 0.12 },
    segment = { "segment", 1 },
    -- the role rows in the left column
    row = { "surface", 0.85 },
    -- a boss already killed
    rowDone = { "surface", 0.45 },
    -- a group's card in Who is looking
    card = { "surfaceRaised", 0.9 },
    -- the class picker and other popovers
    popover = { "surface", 0.97 },
    -- a dungeon row folded open
    open = { "gold", 0.07 },
    tick = { "tick", 1 },
    -- a party place with nothing chosen yet
    slot = { "black", 0.35 },
    -- the dark band behind column titles
    band = { "black", 0.35 },
    -- a box about something going on (joining a group, forming one)
    success = { "success", 0.12 },
}

-- Edges: the 1 px line around a box.
DS.edges = {
    none = { "window", 0 },
    line = { "line", 1 },
    strong = { "lineStrong", 1 },
    border = { "border", 1 },
    bright = { "borderBright", 1 },
    gold = { "gold", 1 },
    success = { "success", 1 },
    red = { "redBorder", 1 },
    close = { "closeEdge", 1 },
    redSoft = { "redBorder", 0.75 },
    danger = { "dps", 0.45 },
    -- a group's card with a place for you
    cardChosen = { "gold", 0.55 },
    -- the dashed edge of a party place with nothing chosen yet
    dashed = { "border", 0.45 },
    -- a box about something going on; the group card you are joining
    successSoft = { "success", 0.7 },
}

-- Corner radii; each has its corner pieces in media\ui (tools/uitextures.py).
-- small: check boxes; medium: small buttons, segments, icon buttons; large:
-- inputs, rows, main buttons, role rows; card: cards, the window, popovers;
-- panel: the box behind a portrait; small also a tag (DS:CreateTag: a
-- listing's dungeons, Elite, BETA). A pill's corners are half its height
-- (DS:CreatePill), so every pill is fully round.
DS.radius = { small = 4, medium = 6, large = 8, card = 10, panel = 12 }

-- How strongly a colour tints a box made from it (pills, banners, the role
-- cells of Who is looking, a chosen role row without art).
DS.alpha = {
    tintFill = 0.14,
    tintEdge = 0.35,
    bannerEdge = 0.45,
    roleCell = 0.08,
    chosenRow = 0.12,
    glow = 0.15,
    -- the green glow of something going on: stronger, as green looks darker
    glowSuccess = 0.3,
    -- the left column's choices while searching: a role row, a control's text
    locked = 0.47,
    lockedText = 0.42,
    -- a bar not filled yet (a boss alive), the ring round a boss's number
    emptyBar = 0.35,
    bossRing = 0.8,
    -- the quick tracker's fill
    trackerFill = 0.92,
}

-- Gaps and margins. ml (10) between the five portraits, between table
-- columns, and between a label and what it labels.
DS.space = { xxs = 2, xs = 4, s = 6, m = 8, ml = 10, l = 12, xl = 16, xxl = 20, xxxl = 24 }

DS.size = {
    width = 1400,
    height = 875,
    headerHeight = 56,
    footerHeight = 72,
    columnLeft = 264,
    columnRight = 384,
    -- a row of the dungeon list; of the quests and battlegrounds lists
    rowHeight = 44,
    rowTall = 52,
    roleRow = 58,
    -- main (Find group) and secondary buttons; small ones (Waypoint, Done,
    -- All / None)
    buttonHeight = 40,
    primaryHeight = 40,
    mainButtonWidth = 190,
    smallButton = 28,
    dropdown = 38,
    -- the search box, the Groups / Players tabs, the class picker's options,
    -- the role counts
    field = 34,
    -- settings and close; the halves of Join / Lead
    iconButton = 32,
    segment = 32,
    levelBox = 26,
    checkbox = 18,
    pillHeight = 18,
    -- a small tag (a listing's dungeons, Elite, BETA): 1 6-7 round a 10 label
    tagHeight = 14,
    -- a portrait in the group panel; when choosing the party
    portraitGroup = 92,
    portraitParty = 96,
    -- places in rows of five: a battleground leader's (up to fifteen), a group
    -- of ten's
    portraitCompact = 62,
    -- the quick tracker, smaller than the window: it stays on screen while playing
    trackerScale = 0.85,
    bossBadge = 26,
    -- a boss's portrait and the number in its corner
    bossPortrait = 40,
    bossNumber = 20,
    capitalsLift = 1,
    questPill = 22,
    questMark = 15,
    -- a role row's icon (its picture has a margin of its own: the round
    -- part is about as tall as the role and spec beside it) and the gap to
    -- them
    roleRowIcon = 40,
    roleRowGap = 2,
    -- the leader's crown in a place card's top left corner, and its inset
    cardCrown = 19,
    cardCrownInset = 8,
    -- the "+1" badge beside a group's leader, and its users icon
    countBadge = 22,
    countBadgeIcon = 13,
}

-- Barlow Semi Condensed for titles, headings and the main button, Inter
-- Tight (400, 600, and 700 for pills and tags) for all other text (media/fonts, SIL Open Font License). Barlow has
-- no Cyrillic letters, so Russian takes Inter Tight there too. Not WoW's
-- Fonts\FRIZQT__.TTF: that is the Latin-only Friz, Cyrillic shows as blocks.
local FONTS = DS.MEDIA .. "fonts\\"
DS.fontFiles = {
    display = FONTS .. "BarlowSemiCondensed-SemiBold.ttf",
    mainButton = FONTS .. "BarlowSemiCondensed-Bold.ttf",
    body = FONTS .. "InterTight-Regular.ttf",
    bodyBold = FONTS .. "InterTight-SemiBold.ttf",
    -- pills and tags: their 10 needs the heavier cut to read
    bodyHeavy = FONTS .. "InterTight-Bold.ttf",
    bodyItalic = FONTS .. "InterTight-Italic.ttf",
}

function DS:FontFile(key)
    if (key == "display" or key == "mainButton") and ns.Locale and ns.Locale.code() == "ruRU" then
        return key == "mainButton" and self.fontFiles.bodyHeavy or self.fontFiles.bodyBold
    end
    return self.fontFiles[key]
end

-- name = { font, size, flags, colour }; the design's sizes (Barlow Semi
-- Condensed for titles, Inter Tight for the rest): 19 the window's name, 16
-- section titles, 15 card titles, 14 names in lists, role rows and the main
-- button, 13 text, tabs, Join / Lead, names under portraits and inputs, 12
-- secondary text, hints, times and small buttons, 11 labels in capitals,
-- spec names and table heads, 10 pills and tags. The quick tracker has its
-- own: 13 its title and quest names, 12 messages and objectives, 11 states
-- and hints, 10 section labels. DS.TYPE_STEPS puts WoW's fonts on them.
DS.fonts = {
    windowTitle = { "display", 19, "", "gold" },
    sectionTitle = { "display", 16, "", "gold" },
    cardTitle = { "display", 15, "", "text" },
    mainButton = { "mainButton", 14, "", "goldLight" },
    rowName = { "bodyBold", 14, "", "text" },
    bodyLarge = { "bodyBold", 14, "", "text" },
    body = { "body", 13, "", "text" },
    bodyBold = { "bodyBold", 13, "", "text" },
    tab = { "bodyBold", 13, "", "textMuted" },
    buttonLarge = { "bodyBold", 13, "", "goldLight" },
    placeName = { "bodyBold", 13, "", "text" },
    rowText = { "body", 13, "", "text" },
    small = { "body", 12, "", "textMuted" },
    smallBold = { "bodyBold", 12, "", "text" },
    -- a note beside a title ("2 selected")
    caption = { "body", 12, "", "textMuted" },
    -- a Group Finder listing's note in Who is looking
    note = { "bodyItalic", 11, "", "text" },
    label = { "bodyBold", 11, "", "goldMuted" },
    placeSpec = { "body", 11, "", "textMuted" },
    -- pills and tags; a status over a portrait a step bigger
    tiny = { "bodyHeavy", 10, "", "goldMuted" },
    status = { "bodyHeavy", 11, "", "gold" },
    -- the quick tracker
    trackerTitle = { "display", 13, "", "gold" },
    trackerName = { "bodyBold", 13, "", "text" },
    trackerText = { "body", 12, "", "text" },
    trackerHint = { "body", 11, "", "textMuted" },
    trackerLabel = { "bodyBold", 10, "", "goldMuted" },
}
DS.TYPE_STEPS = { 10, 11, 12, 13, 14, 15, 16, 19 }

-- Atlases are tried first, then the file.
DS.assets = {
    white = "Interface\\Buttons\\WHITE8x8",
    check = "Interface\\Buttons\\UI-CheckBox-Check",
    circleMask = "Interface\\CharacterFrame\\TempPortraitAlphaMask",
    leader = "Interface\\GroupFrame\\UI-Group-LeaderIcon",
    roleAtlas = { T = "UI-LFG-RoleIcon-Tank", H = "UI-LFG-RoleIcon-Healer", D = "UI-LFG-RoleIcon-DPS" },
    roleFile = "Interface\\LFGFrame\\UI-LFG-ICON-ROLES",
    classFile = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES",
    -- The window's faint picture: Forever's loading screen of the Excavation
    -- Site in the Wetlands, in the client (the picture sits between bars).
    background = 7963777,
    chevronDown = DS.MEDIA .. "ui\\chevron-down",
    search = DS.MEDIA .. "ui\\icon-search",
    circleRing = DS.MEDIA .. "ui\\circle-ring",
    circleDashed = DS.MEDIA .. "ui\\circle-dashed",
    circleFill = DS.MEDIA .. "ui\\circle-fill",
    checkMark = DS.MEDIA .. "ui\\icon-check",
    clock = DS.MEDIA .. "ui\\icon-clock",
    users = DS.MEDIA .. "ui\\icon-users",
    -- WoW's own quest marks: the yellow ! (to get) and ? (in the log; grey,
    -- desaturated, until it can be turned in).
    questAvailable = "Interface\\GossipFrame\\AvailableQuestIcon",
    questActive = "Interface\\GossipFrame\\ActiveQuestIcon",
    chevronRight = DS.MEDIA .. "ui\\chevron-right",
    cornerFill = DS.MEDIA .. "ui\\corner-fill",
    cornerRing = DS.MEDIA .. "ui\\corner-ring-",
    gear = DS.MEDIA .. "ui\\icon-settings",
    close = DS.MEDIA .. "ui\\icon-close",
    refreshIcon = DS.MEDIA .. "ui\\icon-refresh",
    plus = DS.MEDIA .. "ui\\icon-plus",
    lock = DS.MEDIA .. "ui\\icon-lock",
    pin = DS.MEDIA .. "ui\\icon-pin",
    location = DS.MEDIA .. "ui\\icon-location",
    note = DS.MEDIA .. "ui\\icon-note",
    glow = DS.MEDIA .. "ui\\glow-soft",
    glowCorner = DS.MEDIA .. "ui\\glow-corner",
    glowEdge = DS.MEDIA .. "ui\\glow-edge",
    glowRound = DS.MEDIA .. "ui\\glow-round",
    portraitRing = DS.MEDIA .. "ui\\portrait-ring",
    portraitDashed = DS.MEDIA .. "ui\\portrait-dashed",
    portraitVignette = DS.MEDIA .. "ui\\portrait-vignette",
}

-- The addon's role letters (T, H, D) with their colour token.
DS.roles = {
    T = { label = "Tank", color = "tank" },
    H = { label = "Healer", color = "heal" },
    D = { label = "DPS", color = "dps" },
}

return DS
