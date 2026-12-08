local _, ns = ...

local L = ns.L

-- The main window's right column once the group is complete: the dungeon's
-- bosses in their order in place of Who is looking. Each boss has a card
-- (its portrait, drawn by WoW from the boss's model, with its number or a
-- tick in the corner, else the number alone; name, level, the player's
-- quests that ask for it);
-- the rare and optional bosses small under them, not counted.
local BossPanel = {}

local PAD = 20
local CARD_PAD = 11
local CARD_GAP = 8
local NAME_GAP = 4
-- Room for the scroll bar right of the cards, only when the list scrolls.
local BAR_ROOM = 16
local PILL_GAP = 7
local RARE_ROW = 23

local frame
local panel = {}

local function paintBadge(badge, number, killed)
    local DS = ns.DS
    badge.fill:SetVertexColor(DS:Color(killed and "successDeep" or "inset", killed and 1 or 0.6))
    badge.ring:SetVertexColor(DS:Color(killed and "window" or "border", killed and 1 or DS.alpha.bossRing))
    badge.number:SetText(killed and "" or tostring(number))
    badge.check:SetShown(killed)
end

local function newBadge(parent, size, font)
    local DS = ns.DS
    local badge = CreateFrame("Frame", nil, parent)
    badge:SetSize(size, size)
    badge.fill = badge:CreateTexture(nil, "ARTWORK", nil, 0)
    badge.fill:SetTexture(DS.assets.circleFill)
    badge.fill:SetAllPoints()
    badge.ring = badge:CreateTexture(nil, "ARTWORK", nil, 1)
    badge.ring:SetTexture(DS.assets.circleRing)
    badge.ring:SetAllPoints()
    badge.number = DS:Text(badge, font or "bodyBold", "")
    DS:SetTextColor(badge.number, "goldMuted")
    badge.number:SetPoint("CENTER", 0, 0)
    badge.check = badge:CreateTexture(nil, "OVERLAY")
    badge.check:SetTexture(DS.assets.checkMark)
    badge.check:SetVertexColor(1, 1, 1, 1)
    badge.check:SetPoint("TOPLEFT", 1, -1)
    badge.check:SetPoint("BOTTOMRIGHT", -1, 1)
    return badge
end

-- The boss's portrait in a ring, its number small at the bottom right.
local function newPortrait(card)
    local DS = ns.DS
    local portrait = CreateFrame("Frame", nil, card)
    portrait:SetSize(DS.size.bossPortrait, DS.size.bossPortrait)
    portrait:SetPoint("TOPLEFT", CARD_PAD, -CARD_PAD)
    portrait.art = portrait:CreateTexture(nil, "ARTWORK", nil, 0)
    portrait.art:SetPoint("TOPLEFT", 1, -1)
    portrait.art:SetPoint("BOTTOMRIGHT", -1, 1)
    portrait.ring = portrait:CreateTexture(nil, "ARTWORK", nil, 1)
    portrait.ring:SetTexture(DS.assets.circleRing)
    portrait.ring:SetAllPoints()
    portrait.badge = newBadge(portrait, DS.size.bossNumber, "tiny")
    portrait.badge:SetPoint("CENTER", portrait, "BOTTOMRIGHT", -4, 4)
    portrait.badge:SetFrameLevel((portrait:GetFrameLevel() or 0) + 2)
    return portrait
end

-- Draws the portrait once per model (WoW renders it; drawing it at every
-- refresh would make it render again). False when this client can't.
local function paintPortrait(portrait, display, number, killed)
    local draw = rawget(_G, "SetPortraitTextureFromCreatureDisplayID")
    if type(draw) ~= "function" or type(display) ~= "number" then
        return false
    end
    if portrait.display ~= display then
        if not pcall(draw, portrait.art, display) then
            return false
        end
        portrait.display = display
    end
    local DS = ns.DS
    portrait.art:SetDesaturated(killed)
    portrait.art:SetAlpha(killed and DS.alpha.lockedText or 1)
    portrait.ring:SetVertexColor(DS:Color(killed and "success" or "border", killed and 1 or DS.alpha.bossRing))
    paintBadge(portrait.badge, number, killed)
    return true
end

local function newCard(parent)
    local DS = ns.DS
    local card = CreateFrame("Frame", nil, parent)
    card.box = DS:Box(card, "row", "line", "large")
    card.badge = newBadge(card, DS.size.bossBadge)
    card.badge:SetPoint("TOPLEFT", CARD_PAD, -CARD_PAD)
    card.portrait = newPortrait(card)
    card.name = DS:Text(card, "cardTitle", "")
    card.name:SetJustifyH("LEFT")
    card.name:SetWordWrap(false)
    card.strike = card:CreateTexture(nil, "OVERLAY")
    card.strike:SetHeight(1)
    card.killed = DS:Text(card, "caption", L["Killed"])
    DS:SetTextColor(card.killed, "textMuted")
    card.killed:SetPoint("TOPRIGHT", -CARD_PAD, -CARD_PAD - 2)
    card.level = DS:Text(card, "small", "")
    DS:SetTextColor(card.level, "textMuted")
    card.level:SetJustifyH("LEFT")
    card.pills = {}
    return card
end

local function questPill(card, i)
    local DS = ns.DS
    local pill = card.pills[i]
    if not pill then
        pill = DS:CreatePill(card, "", "gold", nil, DS.size.questPill)
        pill.label:SetFontObject(DS:GetFont("smallBold"))
        DS:SetTextColor(pill.label, "gold")
        card.pills[i] = pill
    end
    return pill
end

-- The level line: "Lvl 16 elite", "Elite" without a known level.
local function levelText(boss)
    if boss.level then
        return string.format(L["Lvl %s elite"], tostring(boss.level))
    end
    return L["Elite"]
end

-- The player's own quests for the dungeon, by the boss they ask for.
local function questsByBoss(dungeon)
    local byBoss = {}
    for questId in pairs(ns.QuestShare.mineFor(dungeon)) do
        for _, name in ipairs(ns.DungeonBosses.forQuest(questId)) do
            byBoss[name] = byBoss[name] or {}
            table.insert(byBoss[name], questId)
        end
    end
    for _, ids in pairs(byBoss) do
        table.sort(ids)
    end
    return byBoss
end

-- Lays a card out at y in the list; returns its height.
local function paintCard(card, boss, number, quests, width, y)
    local DS = ns.DS
    card:SetWidth(width)
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, y)
    card.box:SetSurface(boss.killed and "rowDone" or "row")
    local portrait = paintPortrait(card.portrait, boss.display, number, boss.killed)
    card.portrait:SetShown(portrait)
    card.badge:SetShown(not portrait)
    paintBadge(card.badge, number, boss.killed)
    local picture = portrait and DS.size.bossPortrait or DS.size.bossBadge
    local textLeft = CARD_PAD + picture + 11
    local textWidth = width - textLeft - CARD_PAD - (boss.killed and 50 or 0)
    card.name:ClearAllPoints()
    card.name:SetPoint("TOPLEFT", textLeft, -CARD_PAD)
    card.name:SetWidth(textWidth)
    card.name:SetText(boss.name)
    DS:SetTextColor(card.name, boss.killed and "textDim" or "text")
    card.strike:SetShown(boss.killed)
    if boss.killed then
        card.strike:SetColorTexture(DS:Color("textDim", 1))
        card.strike:ClearAllPoints()
        card.strike:SetPoint("LEFT", card.name, "LEFT", 0, 0)
        card.strike:SetWidth(math.min(textWidth, card.name:GetStringWidth() or textWidth))
    end
    card.killed:SetShown(boss.killed)
    card.level:SetText(levelText(boss))
    card.level:ClearAllPoints()
    card.level:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -NAME_GAP)
    local height = CARD_PAD + 16 + NAME_GAP + 15
    -- The quests, side by side, on a new line when one doesn't fit.
    local x, row = 0, 0
    local inner = width - textLeft - CARD_PAD
    for i, questId in ipairs(quests or {}) do
        local pill = questPill(card, i)
        pill:SetText("! " .. ns.QuestShare.titleOf(questId))
        local pillWidth = math.min(pill:GetWidth() or 0, inner)
        pill:SetWidth(pillWidth)
        if x > 0 and x + pillWidth > inner then
            x, row = 0, row + 1
        end
        pill:ClearAllPoints()
        pill:SetPoint("TOPLEFT", card.level, "BOTTOMLEFT", x, -8 - row * (DS.size.questPill + PILL_GAP))
        pill:Show()
        x = x + pillWidth + PILL_GAP
    end
    for i = #(quests or {}) + 1, #card.pills do
        card.pills[i]:Hide()
    end
    if quests and #quests > 0 then
        height = height + 8 + (row + 1) * DS.size.questPill + row * PILL_GAP
    end
    height = math.max(height, CARD_PAD + picture) + CARD_PAD
    card:SetHeight(height)
    card:Show()
    return height
end

local function rareRow(i)
    local DS = ns.DS
    local row = panel.rares[i]
    if not row then
        row = CreateFrame("Frame", nil, panel.content)
        row:SetHeight(RARE_ROW)
        row.badge = newBadge(row, 15)
        row.badge.number:Hide()
        row.badge:SetPoint("LEFT", 2, 0)
        row.name = DS:Text(row, "small", "")
        row.name:SetPoint("LEFT", row.badge, "RIGHT", 8, 0)
        row.level = DS:Text(row, "caption", "")
        DS:SetTextColor(row.level, "textMuted")
        row.level:SetPoint("RIGHT", -4, 0)
        panel.rares[i] = row
    end
    return row
end

local function layout(dungeon, width)
    local DS = ns.DS
    local bosses = ns.Run.bosses(dungeon)
    local quests = questsByBoss(dungeon)
    local main, small, killed = {}, {}, 0
    for _, boss in ipairs(bosses) do
        if boss.small then
            small[#small + 1] = boss
        else
            main[#main + 1] = boss
            if boss.killed then
                killed = killed + 1
            end
        end
    end
    panel.count:SetText(string.format(L["%d of %d killed"], killed, #main))
    -- A bar per boss, green once it is down.
    -- Under the title, as wide as it, also while the cards make room for the
    -- scroll bar.
    local gap = 4
    local full = DS.size.columnRight - 2 * PAD
    local segmentWidth = (full - gap * math.max(0, #main - 1)) / math.max(1, #main)
    for i = 1, math.max(#main, #panel.segments) do
        local segment = panel.segments[i]
        if i <= #main then
            if not segment then
                segment = frame:CreateTexture(nil, "ARTWORK")
                segment:SetHeight(4)
                panel.segments[i] = segment
            end
            segment:SetWidth(segmentWidth)
            segment:ClearAllPoints()
            segment:SetPoint("TOPLEFT", panel.header, "BOTTOMLEFT", (i - 1) * (segmentWidth + gap), -15)
            segment:SetColorTexture(DS:Color(main[i].killed and "success" or "textDim",
                main[i].killed and 1 or DS.alpha.emptyBar))
            segment:Show()
        elseif segment then
            segment:Hide()
        end
    end
    local y = 0
    for i = 1, math.max(#main, #panel.cards) do
        local card = panel.cards[i]
        if i <= #main then
            card = card or newCard(panel.content)
            panel.cards[i] = card
            y = y - paintCard(card, main[i], i, quests[main[i].name], width, y) - CARD_GAP
        elseif card then
            card:Hide()
        end
    end
    panel.rareTitle:SetShown(#small > 0)
    if #small > 0 then
        panel.rareTitle:ClearAllPoints()
        panel.rareTitle:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 2, y - 7)
        y = y - 7 - 19
    end
    for i = 1, math.max(#small, #panel.rares) do
        if i <= #small then
            local row = rareRow(i)
            local boss = small[i]
            row:SetWidth(width)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, y)
            paintBadge(row.badge, i, boss.killed)
            row.name:SetText(boss.name)
            DS:SetTextColor(row.name, boss.killed and "textDim" or "textMuted")
            row.level:SetText(boss.level and string.format(L["Lvl %s"], tostring(boss.level)) or "")
            row:Show()
            y = y - RARE_ROW
        elseif panel.rares[i] then
            panel.rares[i]:Hide()
        end
    end
    panel.scroll:SetContentHeight(-y + 8)
    return -y + 8
end

local function build(column)
    local DS = ns.DS
    local S = DS.space
    frame = CreateFrame("Frame", "ForeverGroupsBossFrame", column)
    frame:SetAllPoints(column)
    frame:Hide()
    panel.header = DS:CreateSectionHeader(frame, "Bosses")
    panel.header:SetPoint("TOPLEFT", frame, "TOPLEFT", S.xxl, -19)
    panel.header:SetPoint("RIGHT", frame, "RIGHT", -S.xxl, 0)
    panel.count = DS:Text(frame, "small", "")
    DS:SetTextColor(panel.count, "textMuted")
    panel.count:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -S.xxl, -21)
    panel.segments = {}
    panel.scroll = DS:CreateScrollArea(frame)
    panel.scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -72)
    panel.scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD, 8)
    panel.content = panel.scroll.content
    panel.cards, panel.rares = {}, {}
    panel.rareTitle = DS:CreateFieldLabel(panel.content, "Rare and optional bosses")
end

function BossPanel.frame()
    return frame
end

-- Built in the main window's right column, beside Who is looking.
function BossPanel.attach(column)
    build(column)
end

-- The dungeon whose bosses show: the complete group's, on the Dungeons tab,
-- when its bosses are known; else nil.
function BossPanel.dungeon()
    if ns.WindowParts.currentTab() ~= "dungeons" then
        return nil
    end
    local seek = ns.SeekStatus.current()
    local dungeon = seek and seek.kind == "complete" and seek.dungeon
    return dungeon and #ns.DungeonBosses.list(dungeon) > 0 and dungeon or nil
end

-- Shows the bosses in place of Who is looking, or Who is looking again.
function BossPanel.refresh()
    if not frame then
        return
    end
    local dungeon = BossPanel.dungeon()
    panel.dungeon = dungeon
    local loot = ns.LootPanel.refresh()
    ns.QueueWindow.setVisible(dungeon == nil and not loot)
    frame:SetShown(dungeon ~= nil)
    if dungeon then
        local width = ns.DS.size.columnRight - 2 * PAD
        local height = layout(dungeon, width)
        local room = panel.scroll:GetHeight()
        if type(room) ~= "number" or room <= 0 or height > room then
            layout(dungeon, width - BAR_ROOM)
        end
    end
end

ns.BossPanel = BossPanel
return BossPanel
