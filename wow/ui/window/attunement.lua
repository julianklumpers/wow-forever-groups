local _, ns = ...

local L = ns.L

local W = ns.WindowParts
local ui = W.ui
local Raids = ns.Raids

-- A raid's attunement on the Raids tab, while the player still needs it (so
-- far Onyxia's Lair): the faction's quest chain as the design draws it. A
-- head with the amulet and how far the player is, for the player's own
-- faction; where it starts (WoW's quest mark) with a waypoint to whoever starts it
-- (until a quest of it is done or taken); then its steps on a line, each
-- with how many of its quests are done, what to do and where, the one to do
-- now in gold with its quests listed and those done ticked; at the bottom
-- what the amulet does.
local PAD = ns.DS.space.xl
local MAX_STEPS = 5
local MAX_PLACES = 2
local RING = 24
local TEXT_X = 46
local START_H = 92
local MARK = 32
local CHIP_H = 22
local STEP_GAP = 16
local MAX_QUESTS = 7
local QUEST_ROW = 26
local QUEST_ICON = 16
local LIST_PAD = 8

-- What each step asks, per faction, in the order of core/raids.lua.
local STEPS = ns.Locale.mark({
    Alliance = {
        "Talk to Helendis Riverhorn, then follow The True Masters: six quests between Morgan's Vigil, Lakeshire "
            .. "and Stormwind about the Black Dragonflight.",
        "Marshal Maxwell sends you into Blackrock Depths: Abandoned Hope, A Shred of Hope and Jail Break! Get "
            .. "Windsor's notes from Argelmach and Angerforge and help him escape.",
        "Stormwind Rendezvous at the city gate, then The Great Masquerade with Reginald Windsor up to the keep "
            .. "and The Dragon's Eye from Highlord Bolvar Fordragon.",
        "Kill General Drakkisath in Upper Blackrock Spire and take his blood to Haleh at Mazthoril in Winterspring "
            .. "for the Drakefire Amulet.",
    },
    Horde = {
        "Talk to Warlord Goretooth in Kargath, then Warlord's Command in Lower Blackrock Spire.",
        "Report to Eitrigg and Thrall in Orgrimmar, then bring Warchief Rend Blackhand's head from Upper "
            .. "Blackrock Spire.",
        "Find Rexxar, take his testament to Myranda the Hag and bring her the Black Dragonspawn Eyes from Upper "
            .. "Blackrock Spire in Oculus Illusions.",
        "Use the Amulet of Draconic Subversion to find Emberstrife, bring him the skulls of Scryer, Somnus, "
            .. "Chronalis and Axtroz, and get the Dull Drakefire Amulet.",
        "Kill General Drakkisath in Upper Blackrock Spire, take his blood back to Rexxar in Desolace and receive "
            .. "the Drakefire Amulet.",
    },
})
local function faction()
    return ns.RaidFinder.faction()
end

local function buildChip(parent)
    local DS = ns.DS
    local chip = CreateFrame("Frame", nil, parent)
    chip:SetHeight(CHIP_H)
    DS:Box(chip, "field", "line", CHIP_H / 2)
    chip.pin = chip:CreateTexture(nil, "OVERLAY")
    chip.pin:SetSize(10, 10)
    chip.pin:SetPoint("LEFT", DS.space.ml, 0)
    chip.pin:SetTexture(DS.assets.pin)
    chip.pin:SetVertexColor(DS:Color("goldMuted"))
    chip.text = DS:Text(chip, "small", "")
    chip.text:SetPoint("LEFT", chip.pin, "RIGHT", DS.space.s, 0)
    DS:SetTextColor(chip.text, "goldSoft")
    chip.tag = DS:CreatePill(parent, "Dungeon", "beta", nil, CHIP_H)
    return chip
end

-- Whether the tab's queue already searches, or a group is followed: then a
-- step's button only opens the tab.
local function busy(tab)
    if tab == "quests" then
        return ns.QuestQueue.isQueued()
    elseif tab == "raids" then
        return ns.RaidFinder.isActive()
    end
    local engine = ns.engine
    return (engine and engine.myEntry ~= nil) or ns.Filler.isActive() or ns.GroupView.isActive()
end

-- Ticks only what a step needs on its tab and finds a group there at once.
local function searchFor(tab, tickOnly)
    local free = not busy(tab) and not ns.Demo.isOn()
    if free then
        tickOnly()
    end
    W.openTab(tab)
    if free and ui.join:IsEnabled() then
        ns.Window.onJoinClicked()
    end
end

local function onAction(button)
    local action = button.action
    if not action then
        return
    end
    if action.raid then
        searchFor("raids", function()
            ns.charDb.raid = action.raid
        end)
    elseif action.dungeon then
        searchFor("dungeons", function()
            ns.charDb.lastDungeons = { [action.dungeon] = true }
        end)
    elseif #action.quests == 0 then
        W.openTab("quests")
    else
        searchFor("quests", function()
            W.chooseQuest(action.quests[1], true)
        end)
    end
end

-- The step's square button: a group for its dungeon, or for its elite quests.
local function buildAction(parent)
    local DS = ns.DS
    local button = CreateFrame("Button", nil, parent)
    button:SetHeight(CHIP_H)
    DS:Box(button, { "gold", 0.1 }, { "gold", 0.55 }, "small")
    button.icon = button:CreateTexture(nil, "OVERLAY")
    button.icon:SetSize(12, 12)
    button.icon:SetPoint("LEFT", DS.space.ml, 0)
    button.icon:SetTexture(DS.assets.users)
    button.icon:SetVertexColor(DS:Color("gold"))
    button.label = DS:Text(button, "smallBold", "")
    button.label:SetPoint("LEFT", button.icon, "RIGHT", DS.space.s, 0)
    DS:SetTextColor(button.label, "gold")
    button:SetFontString(button.label)
    button.chevron = button:CreateTexture(nil, "OVERLAY")
    button.chevron:SetSize(8, 8)
    button.chevron:SetPoint("LEFT", button.label, "RIGHT", DS.space.s, 0)
    button.chevron:SetTexture(DS.assets.chevronRight)
    button.chevron:SetVertexColor(DS:Color("gold"))
    DS:Hover(button, "control", "small")
    button:SetScript("OnClick", onAction)
    return button
end

local function buildQuestRow(list)
    local DS = ns.DS
    local row = CreateFrame("Frame", nil, list)
    row:SetHeight(QUEST_ROW)
    row.ring = CreateFrame("Frame", nil, row)
    row.ring:SetSize(QUEST_ICON, QUEST_ICON)
    row.ring:SetPoint("LEFT", 0, 0)
    DS:Box(row.ring, { "successDeep", 1 }, "success", QUEST_ICON / 2)
    row.check = row.ring:CreateTexture(nil, "OVERLAY")
    row.check:SetSize(10, 10)
    row.check:SetPoint("CENTER")
    row.check:SetTexture(DS.assets.checkMark)
    row.check:SetVertexColor(DS:Color("successText"))
    row.mark = DS:QuestMark(row)
    row.mark:SetSize(QUEST_ICON, QUEST_ICON)
    row.mark:SetPoint("LEFT", 0, 0)
    row.state = DS:Text(row, "small", "")
    row.state:SetPoint("RIGHT", 0, 0)
    row.name = DS:Text(row, "small", "")
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.name:SetPoint("LEFT", QUEST_ICON + DS.space.m, 0)
    row.name:SetPoint("RIGHT", row.state, "LEFT", -DS.space.m, 0)
    row.strike = row:CreateTexture(nil, "OVERLAY")
    row.strike:SetHeight(1)
    row.strike:SetColorTexture(DS:Color("textDim", 1))
    row.strike:SetPoint("LEFT", row.name, "LEFT", 0, 0)
    return row
end

local function buildQuestList(step)
    local DS = ns.DS
    local list = CreateFrame("Frame", nil, step)
    DS:Box(list, "field", "line", "large")
    list:SetPoint("TOPLEFT", step.about, "BOTTOMLEFT", 0, -DS.space.m)
    list.rows = {}
    for i = 1, MAX_QUESTS do
        list.rows[i] = buildQuestRow(list)
    end
    return list
end

local function buildStep(parent)
    local DS = ns.DS
    local step = CreateFrame("Frame", nil, parent)
    step.line = parent:CreateTexture(nil, "ARTWORK")
    step.line:SetColorTexture(DS:Color("line"))
    step.line:SetWidth(1)
    step.ring = CreateFrame("Frame", nil, step)
    step.ring:SetSize(RING, RING)
    step.ring:SetPoint("TOPLEFT", 0, 0)
    step.ring.box = DS:Box(step.ring, "field", "strong", RING / 2)
    step.number = DS:Text(step.ring, "tiny", "")
    step.number:SetPoint("CENTER", 0, 0)
    step.check = step.ring:CreateTexture(nil, "OVERLAY")
    step.check:SetSize(12, 12)
    step.check:SetPoint("CENTER")
    step.check:SetTexture(DS.assets.checkMark)
    step.title = DS:Text(step, "bodyBold", "")
    step.title:SetPoint("TOPLEFT", TEXT_X, -4)
    step.count = DS:Text(step, "smallBold", "")
    step.count:SetPoint("LEFT", step.title, "RIGHT", DS.space.m, 0)
    step.now = DS:Text(step, "tiny", "")
    step.now:SetPoint("LEFT", step.count, "RIGHT", DS.space.m, 0)
    DS:SetTextColor(step.now, "gold")
    step.about = DS:Text(step, "small", "")
    step.about:SetJustifyH("LEFT")
    step.about:SetWordWrap(true)
    step.about:SetPoint("TOPLEFT", step.title, "BOTTOMLEFT", 0, -DS.space.s)
    step.above = step.about
    step.list = buildQuestList(step)
    step.chips = {}
    for i = 1, MAX_PLACES do
        step.chips[i] = buildChip(step)
    end
    step.elite = DS:CreatePill(step, "Elite", "beta", nil, CHIP_H)
    step.action = buildAction(step)
    step.looking = DS:Text(step, "small", "")
    DS:SetTextColor(step.looking, "textMuted")
    return step
end

function W.buildAttunement(parent)
    local DS = ns.DS
    local box = CreateFrame("Frame", nil, parent)
    box.head = DS:Text(box, "label", "")
    box.head:SetPoint("TOPLEFT", PAD, -PAD - 8)
    box.state = DS:Text(box, "smallBold", "")
    box.state:SetPoint("TOPRIGHT", -PAD, -PAD - 8)
    DS:SetTextColor(box.state, "textMuted")

    local start = CreateFrame("Frame", nil, box)
    start:SetHeight(START_H)
    DS:Box(start, "open", "cardChosen", "large")
    start.mark = DS:QuestMark(start)
    start.mark:SetSize(MARK, MARK)
    start.mark:SetPoint("LEFT", PAD, 0)
    DS:SetQuestMark(start.mark, "get")
    start.label = DS:Text(start, "tiny", "")
    start.label:SetText(ns.Locale.upper(L["Start here"]))
    DS:SetTextColor(start.label, "gold")
    start.label:SetPoint("TOPLEFT", start.mark, "TOPRIGHT", DS.space.l, 10)
    start.title = DS:Text(start, "sectionTitle", "")
    DS:SetTextColor(start.title, "text")
    start.title:SetPoint("TOPLEFT", start.label, "BOTTOMLEFT", 0, -DS.space.xs)
    start.about = DS:Text(start, "small", "")
    start.about:SetJustifyH("LEFT")
    start.about:SetWordWrap(true)
    start.about:SetPoint("TOPLEFT", start.title, "BOTTOMLEFT", 0, -DS.space.xs)
    start.waypoint = DS:CreateButton(start, "", "primary", nil, DS.size.buttonHeight - 4)
    start.waypoint:SetPoint("RIGHT", -PAD, 0)
    start.waypoint:SetScript("OnClick", function()
        local raid = Raids.get(W.chosenRaid())
        local chain = raid and raid.attunement and raid.attunement[faction()]
        local spot = chain and chain.start
        if spot and ns.Entrances.setWaypointAt(spot.map, spot.x, spot.y) then
            ns.Log.info("Waypoint set to %s.", spot.npc)
        end
    end)
    start.about:SetPoint("RIGHT", start.waypoint, "LEFT", -DS.space.xl, 0)
    box.start = start

    box.steps = {}
    for i = 1, MAX_STEPS do
        box.steps[i] = buildStep(box)
    end

    box.amulet = CreateFrame("Frame", nil, box)
    box.amulet:SetSize(RING, RING)
    box.amulet.frame = DS:Box(box.amulet, "field", "line", "small")
    box.icon = box.amulet:CreateTexture(nil, "ARTWORK")
    box.icon:SetPoint("TOPLEFT", 1, -1)
    box.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    box.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    box.amuletText = DS:Text(box, "small", "")
    box.amuletText:SetJustifyH("LEFT")
    box.amuletText:SetWordWrap(true)
    box.amuletHit = CreateFrame("Frame", nil, box)
    box.amuletHit:SetPoint("TOPLEFT", box.amulet, "TOPLEFT")
    box.amuletHit:SetPoint("BOTTOMRIGHT", box.amuletText, "BOTTOMRIGHT")
    W.itemTooltip(box.amuletHit, function()
        return box.amuletName
    end)
    box:Hide()
    return box
end

local function placeName(place)
    if place.dungeon then
        return ns.Dungeons.name(place.dungeon)
    end
    local name = ns.RaidFinder.mapName(place.map, place.name)
    if place.to then
        name = name .. " → " .. ns.RaidFinder.mapName(place.to.map, place.to.name)
    end
    return name
end

local function widthOf(frame, text)
    local width = frame:GetWidth()
    return tonumber(width) or ((text:GetStringWidth() or 0) + 2 * ns.DS.space.m)
end

-- The step's places in a row; returns the last one and the row's width.
local function paintChips(step, places, elite)
    local DS = ns.DS
    local previous
    local used = 0
    for i, chip in ipairs(step.chips) do
        local place = places[i]
        chip:SetShown(place ~= nil)
        chip.tag:SetShown(place ~= nil and place.dungeon ~= nil)
        if place and place.dungeon then
            chip.tag:SetText(L[Raids.byDungeon[place.dungeon] and "Raid" or "Dungeon"])
        end
        if place then
            chip.text:SetText(placeName(place))
            local width = DS.space.ml + 10 + DS.space.s + (chip.text:GetStringWidth() or 60) + DS.space.ml
            chip:SetWidth(width)
            chip:ClearAllPoints()
            if previous then
                chip:SetPoint("LEFT", previous, "RIGHT", DS.space.m, 0)
                used = used + DS.space.m
            else
                chip:SetPoint("TOPLEFT", step.above, "BOTTOMLEFT", 0, -DS.space.m)
            end
            previous, used = chip, used + width
            if place.dungeon then
                chip.tag:ClearAllPoints()
                chip.tag:SetPoint("LEFT", chip, "RIGHT", DS.space.s, 0)
                previous, used = chip.tag, used + DS.space.s + widthOf(chip.tag, chip.tag.label)
            end
        end
    end
    step.elite:SetShown(elite == true and previous ~= nil)
    if elite and previous then
        step.elite:ClearAllPoints()
        step.elite:SetPoint("LEFT", previous, "RIGHT", DS.space.s, 0)
        previous, used = step.elite, used + DS.space.s + widthOf(step.elite, step.elite.label)
    end
    return previous, used
end

-- What the step's button finds a group for: its dungeon, else its elite
-- quests the Quests tab can queue (none: it only opens that tab); nil for
-- neither or a step done.
local function actionOf(def, done)
    if done then
        return nil
    end
    for _, place in ipairs(def.places or {}) do
        if place.dungeon then
            local raid = Raids.byDungeon[place.dungeon]
            return { dungeon = place.dungeon, raid = raid and raid.id }
        end
    end
    if def.elite then
        return { quests = W.questsOf(def.quests) }
    end
    return nil
end

local function lookingOf(action)
    if action.raid then
        if not ns.RaidFinder.searched(action.raid) then
            return nil
        end
        return ns.QueueWindow.playersLooking({ [action.raid] = true }, "raids")
    end
    if action.dungeon then
        if not ns.LfgList.isSearched(action.dungeon) then
            return nil
        end
        return ns.QueueWindow.playersLooking({ [action.dungeon] = true })
    end
    if #action.quests == 0 then
        return nil
    end
    local wanted = {}
    for _, quest in ipairs(action.quests) do
        if not ns.QueueWindow.questCountsKnown(quest.zone) then
            return nil
        end
        wanted[quest.key] = true
    end
    return ns.QueueWindow.playersLooking(wanted, "quest")
end

-- What the buttons of the attunement on the Raids tab count players for:
-- their dungeons (ids) and their quests' zones, for its Group Finder searches.
function W.attunementSearch()
    local dungeons, zones = {}, {}
    local raid = W.currentTab() == "raids" and Raids.get(W.chosenRaid())
    local chain = raid and raid.attunement and raid.attunement[faction()]
    if not chain or ns.RaidFinder.attuned(raid.id) then
        return dungeons, zones
    end
    local progress = ns.RaidFinder.attunement(raid.id, faction()) or { done = {} }
    for i, def in ipairs(chain.steps) do
        local action = actionOf(def, progress.done[i])
        if action and action.dungeon then
            dungeons[#dungeons + 1] = action.dungeon
        elseif action then
            for _, quest in ipairs(action.quests) do
                zones[#zones + 1] = quest.zone
            end
        end
    end
    return dungeons, zones
end

-- The step's button and who looks, after its places when they fit on that
-- row, else on a row under them. Returns the height of the rows.
local function paintAction(step, def, done, previous, used, width)
    local DS = ns.DS
    local action = actionOf(def, done)
    step.action.action = action
    step.action:SetShown(action ~= nil)
    step.looking:SetShown(false)
    if not action then
        return previous and CHIP_H or 0
    end
    step.action:SetText((action.dungeon and not action.raid) and L["Queue up"] or L["Find group"])
    local buttonWidth = DS.space.ml + 12 + DS.space.s + (step.action.label:GetStringWidth() or 60) + DS.space.s
        + 8 + DS.space.ml
    step.action:SetWidth(buttonWidth)
    local count = lookingOf(action)
    step.looking:SetShown(count ~= nil)
    step.looking:SetText(count and string.format(L["%d looking"], count) or "")
    local need = buttonWidth + (count and DS.space.m + (step.looking:GetStringWidth() or 0) or 0)
    step.action:ClearAllPoints()
    step.looking:ClearAllPoints()
    step.looking:SetPoint("LEFT", step.action, "RIGHT", DS.space.m, 0)
    local rows = CHIP_H
    if not previous then
        step.action:SetPoint("TOPLEFT", step.above, "BOTTOMLEFT", 0, -DS.space.m)
    elseif used + DS.space.m + need <= width - TEXT_X then
        step.action:SetPoint("LEFT", previous, "RIGHT", DS.space.m, 0)
    else
        step.action:SetPoint("TOPLEFT", step.above, "BOTTOMLEFT", 0, -DS.space.m - CHIP_H - DS.space.s)
        rows = 2 * CHIP_H + DS.space.s
    end
    return rows
end

-- The step's quests in a box, each turned in or not and the first not yet
-- the next; returns the box's height, 0 when not shown.
local function paintQuests(step, quests, shown, width)
    local DS = ns.DS
    local list = step.list
    list:SetShown(shown and #quests > 0)
    if not list:IsShown() then
        return 0
    end
    list:SetWidth(width)
    local nextQuest
    for _, state in ipairs(quests) do
        if not state.done then
            nextQuest = state
            break
        end
    end
    local y = -LIST_PAD
    for i, row in ipairs(list.rows) do
        local state = quests[i]
        row:SetShown(state ~= nil)
        if state then
            local now = state == nextQuest
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", LIST_PAD + 4, y)
            row:SetPoint("TOPRIGHT", -LIST_PAD - 4, y)
            row.ring:SetShown(state.done)
            row.mark:SetShown(not state.done)
            DS:SetQuestMark(row.mark, state.on and "log" or "get")
            row.mark:SetAlpha((now or state.on) and 1 or 0.35)
            row.name:SetFontObject(DS:GetFont(now and "smallBold" or "small"))
            row.name:SetText(ns.RaidFinder.questName(state.quest))
            DS:SetTextColor(row.name, state.done and "textDim" or now and "gold" or state.on and "text"
                or "textMuted")
            row.strike:SetShown(state.done)
            row.strike:SetWidth(tonumber(row.name:GetStringWidth()) or 0)
            row.state:SetFontObject(DS:GetFont(now and "smallBold" or "small"))
            row.state:SetText(state.done and L["Turned in"] or now and L["Next"] or "")
            DS:SetTextColor(row.state, state.done and "successText" or "gold")
            y = y - QUEST_ROW
        end
    end
    local height = math.min(#quests, MAX_QUESTS) * QUEST_ROW + 2 * LIST_PAD
    list:SetHeight(height)
    return height
end

-- One step at y (from the box's top); returns its height.
local function paintStep(step, i, def, progress, width, y)
    local DS = ns.DS
    local done, now = progress.done[i], progress.current == i
    step:ClearAllPoints()
    step:SetPoint("TOPLEFT", PAD, y)
    step:SetWidth(width)
    step.ring.box:SetSurface(done and { "success", 0.2 } or now and { "gold", 1 } or "field")
    step.ring.box:SetEdge(done and "successSoft" or now and "gold" or "strong")
    step.check:SetShown(done)
    step.number:SetShown(not done)
    step.number:SetText(tostring(i))
    DS:SetTextColor(step.number, now and "textOnGold" or "textMuted")
    step.check:SetVertexColor(DS:Color("successText"))
    step.title:SetText(ns.RaidFinder.questName(def.title, true))
    DS:SetTextColor(step.title, now and "gold" or done and "textMuted" or "text")
    local total = #(def.quests or {})
    step.count:SetText(string.format("%d/%d", (progress.count or {})[i] or 0, total))
    step.count:SetShown(total > 0)
    DS:SetTextColor(step.count, now and "gold" or "textMuted")
    step.now:SetShown(now)
    step.now:SetText(ns.Locale.upper(progress.started and L["You are here"] or L["Start"]))
    local steps = STEPS[faction()] or {}
    step.about:SetText(steps[i] and L[steps[i]] or "")
    step.about:SetWidth(width - TEXT_X)
    local listHeight = paintQuests(step, (progress.quests or {})[i] or {}, now, width - TEXT_X)
    step.above = listHeight > 0 and step.list or step.about
    local previous, used = paintChips(step, def.places or {}, def.elite)
    local rows = paintAction(step, def, done, previous, used, width)
    local height = 4 + 16 + DS.space.s + (tonumber(step.about:GetStringHeight()) or 14)
    if listHeight > 0 then
        height = height + DS.space.m + listHeight
    end
    if rows > 0 then
        height = height + DS.space.m + rows
    end
    step:SetHeight(height)
    step:Show()
    return height
end

-- Paints the attunement of this raid for the player's faction into box, width
-- wide; returns its height, or nil (and hides it) without one.
function W.paintAttunement(box, raid, width)
    local DS = ns.DS
    local attunement = raid.attunement
    local chain = attunement and attunement[faction()]
    if not chain then
        box:Hide()
        return nil
    end
    box:SetWidth(width)
    local inner = width - 2 * PAD
    local amulet = ns.RaidFinder.itemName(attunement.item, attunement.itemName)
    box.amuletHit.item, box.amuletName = attunement.item, amulet
    local color = ns.RaidFinder.itemColor(attunement.item, attunement.quality)
    box.amulet.frame:SetEdge({ color, 1 })
    box.icon:SetTexture(ns.RaidFinder.itemIcon(attunement.item) or "Interface\\Icons\\INV_Misc_QuestionMark")
    box.head:SetText(ns.Locale.upper(L["Attunement"] .. " · " .. amulet))
    local progress = ns.RaidFinder.attunement(raid.id, faction())
        or { done = {}, current = 1, started = false }
    if progress.started then
        box.state:SetText(string.format(L["Step %d of %d"], math.min(progress.current, #chain.steps), #chain.steps))
    else
        box.state:SetText(L["Not started"])
    end
    local y = -PAD - 8 - 14 - DS.space.l
    local start = box.start
    start:SetShown(not progress.started)
    if not progress.started then
        local spot = chain.start
        start:ClearAllPoints()
        start:SetPoint("TOPLEFT", PAD, y)
        start:SetWidth(inner)
        start.title:SetText(string.format(L["Talk to %s"], spot.npc))
        start.about:SetText(string.format(L["%s · quest “%s” · from level %d"],
            ns.RaidFinder.mapName(spot.map, spot.zone), ns.RaidFinder.questName(spot.quest), spot.level))
        start.waypoint:SetText(string.format(L["Waypoint to %s"], spot.short))
        y = y - START_H - DS.space.xl
    end
    local tops = {}
    for i, step in ipairs(box.steps) do
        local def = chain.steps[i]
        step.line:Hide()
        if def then
            tops[i] = y
            y = y - paintStep(step, i, def, progress, inner, y) - STEP_GAP
        else
            step:Hide()
        end
    end
    for i = 1, #chain.steps do
        local line = box.steps[i].line
        line:ClearAllPoints()
        line:SetPoint("TOP", box, "TOPLEFT", PAD + RING / 2, tops[i] - RING - 2)
        line:SetPoint("BOTTOM", box, "TOPLEFT", PAD + RING / 2, (tops[i + 1] or y) + 2)
        line:Show()
    end
    box.amulet:ClearAllPoints()
    box.amulet:SetPoint("TOPLEFT", PAD, y)
    box.amuletText:ClearAllPoints()
    box.amuletText:SetPoint("TOPLEFT", box.amulet, "TOPRIGHT", TEXT_X - RING, -2)
    box.amuletText:SetWidth(inner - TEXT_X)
    box.amuletText:SetText(string.format(L["%s in your bags opens %s. Every raider needs their own; it doesn't "
        .. "have to be equipped."], DS:Colored(color, amulet), Raids.name(raid.id)))
    y = y - math.max(RING, (tonumber(box.amuletText:GetStringHeight()) or 14) + 2) - PAD
    box:SetHeight(-y)
    box:Show()
    return -y
end
