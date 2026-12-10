local _, ns = ...

local L = ns.L

local W = ns.WindowParts
local Widgets = ns.Widgets
local RaidCompose = ns.RaidCompose
local ui = W.ui

-- Leading on the Raids tab, as the design draws it: "Your raid" with how
-- many spots are planned and Any class or Choose classes, then the raid's
-- groups of five spots (wow/raidcompose.lua). Any class shows the typical
-- layout under a note; Choose classes lets the leader choose a spot's role
-- and classes in the dropdown of a dungeon place (W.newClassCard), or open
-- it (×), with Start from typical and Clear all.
-- Under it the loot rules, which the raid's loot follows once it is
-- complete (wow/raidrun.lua).
local SPOT_H = 42
local GROUP_HEAD = 36
local MAX_GROUPS = 8
local ICON = 24
-- WoW's role icons have an empty edge of their own: a little bigger, they
-- look as big as a class icon.
local ROLE_AS_CLASS = 28
-- A spot of several classes shows an icon for each, each STACK further on,
-- under the one before (the first on top).
local MAX_STACK, STACK = #ns.Compose.CLASSES, 8
-- The role icon after a spot's name: as big as Who is looking's.
local ROLE_ICON = 23
local SEGMENT_H = 26
local RULE_H = 140
local LOOT_HEAD = 34
local LOOT_SEGMENT = 26
local RESERVE_W = 32
local ROLES = { "T", "H", "D" }
local ANY_ROLE = ns.Locale.mark({ T = "Any tank", H = "Any healer", D = "Any DPS" })
local KINDS = ns.Locale.mark({ Tanks = "Tanks", Healers = "Healers", Casters = "Casters", Melee = "Melee",
    Ranged = "Ranged", Open = "Open" })
local ROLE_WORDS = ns.Locale.mark({ T = { "tank", "tanks" }, H = { "healer", "healers" }, D = { "DPS", "DPS" } })

local LOOT = ns.Locale.mark({
    { title = "Need / Greed", about = "Everyone rolls in the game window. No extra rules.", on = false },
    { title = "MS > OS", about = "Main spec beats off spec. Rolls 100 vs 99.", on = true },
    { title = "Soft reserve", about = "Players reserve items before the pull; only they roll.", on = true,
        perPlayer = true },
    { title = "+1 per item", about = "Each win adds +1; lower counts go first.", on = true },
})
for i, key in ipairs({ "needGreed", "msOs", "softReserve", "plusOne" }) do
    LOOT[i].key = key
end

local function raidSize(raid)
    local entry = ns.Raids.get(raid)
    return entry and entry.size or 0
end

-- "Warrior · Protection" (short: the class alone), "Druid / Paladin /
-- Warrior", or "Any healer"; several classes as "3 classes" where their
-- names don't fit in room (the name's width).
local function spotName(spot, short, row, room)
    local classes = RaidCompose.classesOf(spot)
    if #classes == 0 then
        return L[ANY_ROLE[spot.role]]
    elseif #classes > 1 then
        local names = {}
        for i, class in ipairs(classes) do
            names[i] = ns.Spec.className(class)
        end
        row.name:SetText(table.concat(names, " / "))
        local width = row.name:GetStringWidth()
        if (tonumber(width) or 0) > room then
            return string.format(L["%d classes"], #classes)
        end
        return table.concat(names, " / ")
    end
    local name = ns.Spec.className(classes[1])
    local spec = not short and RaidCompose.specName(classes[1], spot.role)
    return spec and (name .. " · " .. spec) or name
end

local function chosen(place)
    local raid = W.chosenRaid()
    return raid and RaidCompose.spots(raid)[place] or false
end

-- Where the dropdown reads and keeps a spot's role and classes.
local SOURCE = {
    masks = function()
        local raid, masks = W.chosenRaid(), {}
        for i, spot in ipairs(raid and RaidCompose.spots(raid) or {}) do
            masks[i] = spot and spot.mask or 0
        end
        return masks
    end,
    classes = function(place)
        local spot = chosen(place)
        return ns.Compose.classesFor(spot and spot.role or "D")
    end,
    role = function(place)
        local spot = chosen(place)
        return spot and spot.role or "D"
    end,
    setRole = function(place, role)
        local raid = W.chosenRaid()
        if raid and RaidCompose.setRole(raid, place, role) then
            ns.Window.refresh()
        end
    end,
}

local function changed(place, classes)
    local raid = W.chosenRaid()
    if raid and RaidCompose.setClasses(raid, place, classes) then
        ns.Window.refresh()
    end
end

local function newSpot(parent)
    local DS = ns.DS
    local row = W.newClassCard(parent, function(self)
        local raid = W.chosenRaid()
        return raid and not RaidCompose.anyClass(raid) and self.index or nil
    end, changed, true, SOURCE)
    row:SetHeight(SPOT_H)
    DS:Hover(row, "faint", "small")
    row.classIcons = {}
    for i = 1, MAX_STACK do
        local icon = DS:CreateClassIcon(row, "WARRIOR", ICON)
        icon:SetPoint("LEFT", (i - 1) * STACK, 0)
        local level = row.GetFrameLevel and row:GetFrameLevel()
        if type(level) == "number" then
            icon:SetFrameLevel(level + MAX_STACK + 1 - i)
        end
        row.classIcons[i] = icon
    end
    row.classIcon = row.classIcons[1]
    row.anyRole = DS:CreateRoleIcon(row, "D", ROLE_AS_CLASS)
    row.anyRole:SetPoint("CENTER", row, "LEFT", ICON / 2, 0)
    row.ring = CreateFrame("Frame", nil, row)
    row.ring:SetSize(ICON, ICON)
    row.ring:SetPoint("LEFT", 0, 0)
    row.ring.line = row.ring:CreateTexture(nil, "ARTWORK")
    row.ring.line:SetAllPoints()
    row.ring.line:SetTexture(DS.assets.circleDashed)
    row.ring.line:SetVertexColor(DS:Color("goldMuted"))
    -- Two lines, not a "+" of the font, whose glyph sits off the middle.
    for _, size in ipairs({ { 9, 1 }, { 1, 9 } }) do
        local line = row.ring:CreateTexture(nil, "OVERLAY")
        line:SetColorTexture(DS:Color("goldMuted"))
        line:SetSize(size[1], size[2])
        line:SetPoint("CENTER")
    end
    row.clear = CreateFrame("Button", nil, row)
    row.clear:SetSize(16, 16)
    row.clear:SetPoint("RIGHT", 0, 0)
    row.clear.label = DS:Text(row.clear, "smallBold", "×")
    row.clear.label:SetPoint("CENTER")
    DS:SetTextColor(row.clear.label, "textDim")
    row.clear:SetFontString(row.clear.label)
    row.clear:SetScript("OnClick", function(self)
        local raid = W.chosenRaid()
        if raid and RaidCompose.setSpot(raid, self:GetParent().index, nil) then
            ns.Window.refresh()
        end
    end)
    row.role = DS:CreateRoleIcon(row, "D", ROLE_ICON)
    row.level = DS:Text(row, "smallBold", "")
    DS:SetTextColor(row.level, "textDim")
    row.level:SetPoint("RIGHT", row.role, "LEFT", -DS.space.m, 0)
    row.name = DS:Text(row, "smallBold", "")
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    row.name:SetPoint("LEFT", row.classIcon, "RIGHT", DS.space.ml, 0)
    row.name:SetPoint("RIGHT", row.role, "LEFT", -DS.space.s, 0)
    row:SetScript("OnEnter", function(self)
        if self.member then
            W.memberTooltip(self, self.member)
        end
    end)
    row:SetScript("OnLeave", function(self)
        if self.member and GameTooltip then
            GameTooltip:Hide()
        end
    end)
    return row
end

local function newGroup(parent)
    local DS = ns.DS
    local group = CreateFrame("Frame", nil, parent)
    DS:Box(group, "band", "line", "large")
    group.title = DS:Text(group, "bodyBold", "")
    group.title:SetPoint("TOPLEFT", DS.space.l, -DS.space.l)
    group.kind = DS:Text(group, "caption", "")
    group.kind:SetPoint("LEFT", group.title, "RIGHT", DS.space.m, 0)
    group.line = group:CreateTexture(nil, "ARTWORK")
    group.line:SetColorTexture(DS:Color("line"))
    group.line:SetHeight(1)
    group.line:SetPoint("TOPLEFT", DS.space.l, -GROUP_HEAD)
    group.line:SetPoint("TOPRIGHT", -DS.space.l, -GROUP_HEAD)
    group.spots = {}
    for i = 1, RaidCompose.GROUP do
        local row = newSpot(group)
        row:SetPoint("TOPLEFT", DS.space.l, -GROUP_HEAD - (i - 1) * SPOT_H)
        row:SetPoint("RIGHT", group, "RIGHT", -DS.space.l, 0)
        group.spots[i] = row
    end
    return group
end

local function newSegment(track, label, any)
    local DS = ns.DS
    local button = CreateFrame("Button", nil, track)
    button:SetHeight(SEGMENT_H)
    button.ring = DS:Box(button, "segment", "border")
    button.label = DS:Text(button, "smallBold", "")
    button.label:SetPoint("CENTER")
    button:SetFontString(button.label)
    button:SetText(L[label])
    button:SetWidth((button.label:GetStringWidth() or 80) + 2 * DS.space.l)
    button:SetScript("OnClick", function()
        local raid = W.chosenRaid()
        if raid then
            RaidCompose.setAnyClass(raid, any)
            ns.Window.refresh()
        end
    end)
    return button
end

local function lootOn(rule)
    local saved = ns.charDb.lootRules
    if type(saved) == "table" and saved[rule.key] ~= nil then
        return saved[rule.key]
    end
    return rule.on
end

local function reservePerPlayer()
    return ns.charDb.lootReserve == 2 and 2 or 1
end

local function paintRule(card)
    local on = lootOn(card.rule)
    card.check:SetChecked(on)
    card.box:SetSurface(on and "open" or "field")
    card.box:SetEdge(on and "cardChosen" or "line")
    ns.DS:SetTextColor(card.title, on and "gold" or "text")
    if card.choices then
        for count, button in pairs(card.choices) do
            ns.DS:PaintState(button.ring, "segment", reservePerPlayer() == count, button.label)
        end
    end
end

local function newChoice(track, count, card)
    local DS = ns.DS
    local button = CreateFrame("Button", nil, track)
    button:SetSize(RESERVE_W, LOOT_SEGMENT)
    button.ring = DS:Box(button, "segment", "border")
    button.label = DS:Text(button, "bodyBold", tostring(count))
    button.label:SetPoint("CENTER")
    button:SetFontString(button.label)
    button:SetScript("OnClick", function()
        ns.charDb.lootReserve = count
        paintRule(card)
    end)
    return button
end

local function newRule(parent, rule)
    local DS = ns.DS
    local card = CreateFrame("Frame", nil, parent)
    card.rule = rule
    card:SetHeight(RULE_H)
    card.box = DS:Box(card, "field", "line", "large")
    card.check = CreateFrame("CheckButton", nil, card, "UICheckButtonTemplate")
    card.check:SetSize(26, 26)
    card.check:SetPoint("TOPLEFT", DS.space.s, -DS.space.s)
    card.check:SetScript("OnClick", function(self)
        if type(ns.charDb.lootRules) ~= "table" then
            ns.charDb.lootRules = {}
        end
        ns.charDb.lootRules[rule.key] = self:GetChecked() and true or false
        paintRule(card)
    end)
    card.title = DS:Text(card, "bodyLarge", L[rule.title])
    card.title:SetPoint("LEFT", card.check, "RIGHT", DS.space.xs, 0)
    card.about = DS:Text(card, "body", L[rule.about])
    DS:SetTextColor(card.about, "textMuted")
    card.about:SetJustifyH("LEFT")
    card.about:SetJustifyV("TOP")
    card.about:SetWordWrap(true)
    card.about:SetPoint("TOPLEFT", DS.space.l, -DS.space.s - 26 - DS.space.s)
    card.about:SetPoint("RIGHT", card, "RIGHT", -DS.space.l, 0)
    if rule.perPlayer then
        card.track = CreateFrame("Frame", nil, card)
        card.track:SetSize(2 * RESERVE_W + 8, LOOT_SEGMENT + 6)
        DS:Box(card.track, "field", "line", "large")
        card.track:SetPoint("BOTTOMRIGHT", -DS.space.l, DS.space.l)
        card.choices = { newChoice(card.track, 1, card), newChoice(card.track, 2, card) }
        card.choices[1]:SetPoint("LEFT", card.track, "LEFT", 3, 0)
        card.choices[2]:SetPoint("LEFT", card.choices[1], "RIGHT", 2, 0)
        card.label = DS:Text(card, "body", L["Per player"])
        DS:SetTextColor(card.label, "goldMuted")
        card.label:SetPoint("LEFT", card, "LEFT", DS.space.l, 0)
        card.label:SetPoint("TOP", card.track, "TOP", 0, 0)
        card.label:SetPoint("BOTTOM", card.track, "BOTTOM", 0, 0)
        card.line = card:CreateTexture(nil, "ARTWORK")
        card.line:SetColorTexture(DS:Color("line"))
        card.line:SetHeight(1)
        card.line:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", DS.space.l, DS.space.l + LOOT_SEGMENT + 6 + DS.space.l)
        card.line:SetPoint("RIGHT", card, "RIGHT", -DS.space.l, 0)
        card.about:SetPoint("BOTTOM", card.line, "TOP", 0, DS.space.s)
    end
    paintRule(card)
    return card
end

local function newCount(parent, role)
    local DS = ns.DS
    local count = CreateFrame("Frame", nil, parent)
    count:SetSize(90, 20)
    count.icon = DS:CreateRoleIcon(count, role, 16)
    count.icon:SetPoint("LEFT")
    count.number = DS:Text(count, "smallBold", "")
    count.number:SetPoint("LEFT", count.icon, "RIGHT", DS.space.m, 0)
    count.word = DS:Text(count, "small", "")
    count.word:SetPoint("LEFT", count.number, "RIGHT", DS.space.s, 0)
    return count
end

local function lootHeight()
    return 2 * ns.DS.space.xl + LOOT_HEAD + RULE_H
end

local function buildLoot()
    local DS = ns.DS
    local loot = W.newRaidPart()
    loot:SetHeight(lootHeight())
    loot.head = DS:Text(loot, "label", ns.Locale.upper(L["Loot rules"]))
    loot.head:SetPoint("TOPLEFT", DS.space.xl, -DS.space.xl - 2)
    loot.about = DS:Text(loot, "body", L["Shown to players before they join · the addon runs them in the raid"])
    loot.about:SetPoint("LEFT", loot.head, "RIGHT", DS.space.m, 0)
    loot.master = DS:Text(loot, "body", "")
    loot.master:SetPoint("TOPRIGHT", -DS.space.xl, -DS.space.xl)
    loot.master:SetText(L["Loot master:"] .. " " .. DS:Colored("successText", L["You"]))
    loot.rules = {}
    local gap = DS.space.l
    local width = math.floor((W.RAID_ROW_W - 2 * DS.space.xl - (#LOOT - 1) * gap) / #LOOT)
    for i, rule in ipairs(LOOT) do
        local card = newRule(loot, rule)
        card:SetWidth(width)
        card:SetPoint("TOPLEFT", DS.space.xl + (i - 1) * (width + gap), -DS.space.xl - LOOT_HEAD)
        loot.rules[i] = card
    end
    return loot
end

function W.buildRaidCompose()
    local DS = ns.DS
    local box = W.newRaidPart()
    box.head = DS:Text(box, "label", ns.Locale.upper(L["Your raid"]))
    box.head:SetPoint("TOPLEFT", DS.space.xl, -DS.space.xl - 6)
    box.planned = DS:Text(box, "smallBold", "")
    box.planned:SetPoint("LEFT", box.head, "RIGHT", DS.space.l, 0)
    box.inRaid = DS:Text(box, "small", "")
    DS:SetTextColor(box.inRaid, "textMuted")
    box.inRaid:SetPoint("LEFT", box.planned, "RIGHT", DS.space.s, 0)
    box.track = CreateFrame("Frame", nil, box)
    box.track:SetHeight(SEGMENT_H + 6)
    DS:Box(box.track, "field", "line", "large")
    box.anyChoice = newSegment(box.track, "Any class", true)
    box.chooseChoice = newSegment(box.track, "Choose classes", false)
    box.anyChoice:SetPoint("LEFT", box.track, "LEFT", 3, 0)
    box.chooseChoice:SetPoint("LEFT", box.anyChoice, "RIGHT", 2, 0)
    box.track:SetWidth((box.anyChoice:GetWidth() or 90) + (box.chooseChoice:GetWidth() or 130)
        + 8)
    box.track:SetPoint("TOPRIGHT", -DS.space.xl, -DS.space.xl + 4)

    box.note = CreateFrame("Frame", nil, box)
    box.note:SetHeight(52)
    DS:Box(box.note, { "gold", 0.06 }, { "gold", 0.35 }, "large")
    box.note.pill = DS:CreatePill(box.note, "", "gold", "soft")
    box.note.pill:SetPoint("LEFT", DS.space.l, 0)
    box.note.text = DS:Text(box.note, "small", L["Any class can join. The addon fills spots in this order and lets "
        .. "other classes in while spots are open."])
    box.note.text:SetJustifyH("LEFT")
    box.note.text:SetWordWrap(true)
    DS:SetTextColor(box.note.text, "text")
    box.note.text:SetPoint("LEFT", box.note.pill, "RIGHT", DS.space.l, 0)
    box.note.text:SetPoint("RIGHT", box.note, "RIGHT", -DS.space.l, 0)

    box.groupsLabel = DS:Text(box, "label", ns.Locale.upper(L["Groups"]))
    box.groupsHint = DS:Text(box, "small", L["click a spot to pick a class · open spots stay open for any class"])
    box.groupsHint:SetPoint("LEFT", box.groupsLabel, "RIGHT", DS.space.m, 0)

    box.groups = {}
    for g = 1, MAX_GROUPS do
        box.groups[g] = newGroup(box)
    end

    box.counts = {}
    for i, role in ipairs(ROLES) do
        box.counts[role] = newCount(box, role)
        if i > 1 then
            box.counts[role]:SetPoint("LEFT", box.counts[ROLES[i - 1]], "RIGHT", DS.space.l, 0)
        end
    end
    box.footNote = DS:Text(box, "small", "")
    box.clearAll = DS:CreateButton(box, "Clear all", "secondary", nil, DS.size.smallButton)
    box.clearAll:SetScript("OnClick", function()
        local raid = W.chosenRaid()
        if raid then
            RaidCompose.clearAll(raid)
            ns.Window.refresh()
        end
    end)
    box.typical = DS:CreateButton(box, "Start from typical", "secondary", nil, DS.size.smallButton)
    box.typical:SetScript("OnClick", function()
        local raid = W.chosenRaid()
        if raid then
            RaidCompose.startFromTypical(raid)
            ns.Window.refresh()
        end
    end)
    ui.raidCompose = box
    ui.raidLoot = buildLoot()
    W.hideRaidCompose()
end

function W.hideRaidCompose()
    if ui.raidCompose then
        ui.raidCompose:Hide()
        ui.raidLoot:Hide()
    end
end

-- A player seated on the spot: their class, name and item level, the
-- spot's role. person: { name, class, self }.
local function paintSeated(row, spot, person)
    local DS = ns.DS
    for i, icon in ipairs(row.classIcons) do
        icon:SetShown(i == 1 and person.class ~= nil)
    end
    if person.class then
        row.classIcon:SetClass(person.class)
    end
    row.anyRole:Hide()
    row.ring:Hide()
    local name = person.self and ns.selfName or person.name
    local level = ns.ItemLevel.of(name)
    row.level:SetText(level and tostring(level) or "–")
    row.name:ClearAllPoints()
    row.name:SetPoint("LEFT", row, "LEFT", ICON + DS.space.ml, 0)
    row.name:SetPoint("RIGHT", row.level, "LEFT", -DS.space.s, 0)
    row.name:SetText(person.self and L["You"] or person.name)
    if person.class then
        row.name:SetTextColor(DS:ClassColor(person.class))
    else
        DS:SetTextColor(row.name, "text")
    end
    row.role:SetShown(spot ~= false and spot ~= nil)
    if spot then
        DS:SetRoleIcon(row.role, spot.role)
    end
end

-- width: the spot's own. person: who sits on it now (in a party or raid),
-- or nil.
local function paintSpot(row, spot, index, any, short, width, person)
    local DS = ns.DS
    row.index = index
    row.member = person and { name = person.self and ns.selfName or person.name, class = person.class,
        self = person.self } or nil
    row.level:SetText("")
    local classes = RaidCompose.classesOf(spot)
    local first = classes[1]
    local stacked = math.min(#classes, MAX_STACK)
    for i, icon in ipairs(row.classIcons) do
        icon:SetShown(i <= stacked)
        if i <= stacked then
            icon:SetClass(classes[i])
        end
    end
    row.name:ClearAllPoints()
    row.name:SetPoint("LEFT", row, "LEFT", ICON + math.max(0, stacked - 1) * STACK + DS.space.ml, 0)
    row.name:SetPoint("RIGHT", row.role, "LEFT", -DS.space.s, 0)
    row.anyRole:SetShown(spot ~= false and first == nil)
    row.ring:SetShown(spot == false)
    row.role:SetShown(spot ~= false)
    row.clear:SetShown(not any and spot ~= false)
    row.role:ClearAllPoints()
    row.role:SetPoint("RIGHT", row, "RIGHT", any and 0 or -22, 0)
    Widgets.setEnabled(row, not any)
    if any then
        W.closeClassCard(row)
    end
    if spot then
        DS:SetRoleIcon(row.role, spot.role)
        local DSS = DS.space
        local room = width - ICON - math.max(0, stacked - 1) * STACK - DSS.ml - DSS.s - ROLE_ICON
            - (any and 0 or 22)
        row.name:SetText(spotName(spot, short, row, room))
        if not first then
            DS:SetRoleIcon(row.anyRole, spot.role)
        end
        if RaidCompose.onlyClass(spot) then
            row.name:SetTextColor(DS:ClassColor(first))
        else
            DS:SetTextColor(row.name, "text")
        end
    else
        row.name:SetText(L["Open · any class"])
        DS:SetTextColor(row.name, "textDim")
    end
    if person then
        paintSeated(row, spot, person)
    end
end

-- The groups of spots from top (in the box); returns the new top.
local function layoutGroups(box, spots, size, any, top, width, seated)
    local DS = ns.DS
    local groups = math.ceil(size / RaidCompose.GROUP)
    local columns = groups > 4 and 4 or 2
    local gap = DS.space.m
    local groupWidth = math.floor((width - (columns - 1) * gap) / columns)
    local groupHeight = GROUP_HEAD + RaidCompose.GROUP * SPOT_H + DS.space.s
    for g, group in ipairs(box.groups) do
        group:SetShown(g <= groups)
        if g <= groups then
            local column, row = (g - 1) % columns, math.floor((g - 1) / columns)
            group:ClearAllPoints()
            group:SetPoint("TOPLEFT", box, "TOPLEFT", DS.space.xl + column * (groupWidth + gap),
                top - row * (groupHeight + gap))
            group:SetSize(groupWidth, groupHeight)
            group.title:SetText(string.format(L["Group %d"], g))
            group.kind:SetText(L[KINDS[RaidCompose.groupKind(spots, g) or "Open"]])
            for k, spotRow in ipairs(group.spots) do
                local index = (g - 1) * RaidCompose.GROUP + k
                paintSpot(spotRow, spots[index] or false, index, any, columns > 2, groupWidth - 2 * DS.space.l,
                    seated[index])
            end
        end
    end
    return top - math.ceil(groups / columns) * (groupHeight + gap) - DS.space.s
end

-- The tanks, healers and DPS planned and, choosing classes, how many spots
-- are open with Start from typical and Clear all, on the line at y.
local function layoutFooter(box, planned, open, any, y)
    local DS = ns.DS
    for _, role in ipairs(ROLES) do
        local count = box.counts[role]
        count.number:SetText(tostring(planned[role]))
        count.word:SetText(L[ROLE_WORDS[role][planned[role] == 1 and 1 or 2]])
        count:SetWidth(16 + DS.space.m + (count.number:GetStringWidth() or 10) + DS.space.s
            + (count.word:GetStringWidth() or 40))
    end
    box.counts.T:ClearAllPoints()
    box.counts.T:SetPoint("LEFT", box, "TOPLEFT", DS.space.xl, y)
    box.typical:SetShown(not any)
    box.clearAll:SetShown(not any)
    box.footNote:ClearAllPoints()
    if any then
        box.footNote:SetText(L["Groups follow the usual buff setup"])
        DS:SetTextColor(box.footNote, "textMuted")
        box.footNote:SetPoint("RIGHT", box, "TOPRIGHT", -DS.space.xl, y)
        return
    end
    box.clearAll:ClearAllPoints()
    box.clearAll:SetPoint("RIGHT", box, "TOPRIGHT", -DS.space.xl, y)
    box.typical:ClearAllPoints()
    box.typical:SetPoint("RIGHT", box.clearAll, "LEFT", -DS.space.m, 0)
    box.footNote:SetPoint("RIGHT", box.typical, "LEFT", -DS.space.l, 0)
    if open == 0 then
        box.footNote:SetText(L["Every spot planned"])
        DS:SetTextColor(box.footNote, "successText")
    else
        box.footNote:SetText(string.format(L["%d open for any class"], open))
        DS:SetTextColor(box.footNote, "gold")
    end
end

-- The composer and the loot rules from y down at x while the player leads
-- the chosen raid, in its folded-open row; returns the new y.
function W.layoutRaidCompose(y, raid, x)
    local DS = ns.DS
    local box = ui.raidCompose
    local any = RaidCompose.anyClass(raid)
    local spots = RaidCompose.spots(raid)
    local planned = RaidCompose.planned(raid)
    local size = raidSize(raid)
    local open = size - planned.total
    if any then
        box.planned:SetText(string.format(L["%d spots · any class"], size))
        DS:SetTextColor(box.planned, "successText")
    else
        box.planned:SetText(string.format(L["%d of %d spots planned"], planned.total, size))
        DS:SetTextColor(box.planned, open == 0 and "successText" or "gold")
    end
    W.paintSegment(box.anyChoice, any, false)
    W.paintSegment(box.chooseChoice, not any, false)
    local top = -DS.space.xl - 6 - 14 - DS.space.xl
    local width = W.RAID_ROW_W - 2 * DS.space.xl
    box.note:SetShown(any)
    box.groupsLabel:SetShown(not any)
    box.groupsHint:SetShown(not any)
    if any then
        box.note.pill:SetText(string.format(L["Typical %d-player raid"], size))
        box.note:ClearAllPoints()
        box.note:SetPoint("TOPLEFT", box, "TOPLEFT", DS.space.xl, top)
        box.note:SetWidth(width)
        top = top - 52 - DS.space.l
    else
        box.groupsLabel:ClearAllPoints()
        box.groupsLabel:SetPoint("TOPLEFT", box, "TOPLEFT", DS.space.xl, top)
        top = top - 14 - DS.space.l
    end
    local seated, names = {}, {}
    if IsInGroup() then
        local seating = RaidCompose.seating(raid)
        local people = RaidCompose.people()
        for i, slot in pairs(seating.seats) do
            if people[i] then
                seated[slot] = people[i]
                names[#names + 1] = people[i].name
            end
        end
    end
    local average, known = ns.ItemLevel.average(names)
    box.inRaid:SetShown(#names > 0)
    if #names > 0 then
        local text = "· " .. string.format(L["%d in the group"], #names)
        if average then
            text = text .. " · " .. (known < #names
                and string.format(L["Average ilvl %d · %d of %d known"], average, known, #names)
                or string.format(L["Average ilvl %d"], average))
        end
        box.inRaid:SetText(text)
    end
    top = layoutGroups(box, spots, size, any, top, width, seated)
    layoutFooter(box, planned, open, any, top - 14)
    local height = -top + 28 + DS.space.l
    box:SetHeight(height)
    W.place(box, x, y)
    box:Show()
    y = y - height
    W.place(ui.raidLoot, x, y)
    for _, card in ipairs(ui.raidLoot.rules) do
        paintRule(card)
    end
    ui.raidLoot:Show()
    return y - lootHeight()
end
