local _, ns = ...

local L = ns.L

local W = ns.WindowParts
local Widgets = ns.Widgets
local Dungeons = ns.Dungeons
local Party = ns.Party
local Protocol = ns.Protocol
local Classes = ns.Classes
local ROLE_COUNTS = W.ROLE_COUNTS
local ERRORS = W.ERRORS
local ui = W.ui

-- Choosing roles, playstyle and dungeons; while searching the choices stay
-- in sight, locked, and the list makes way.

-- The ticked dungeons; until the player ticks one, those for their level
-- (kept once changed, W.keepDungeons).
function W.selectedDungeons()
    if ns.charDb.lastDungeons then
        return ns.charDb.lastDungeons
    end
    local defaults = {}
    for _, dungeon in ipairs(Dungeons.forLevel(Party.playerLevel())) do
        defaults[dungeon.id] = true
    end
    return defaults
end

function W.keepDungeons(selected)
    ns.charDb.lastDungeons = selected
end

-- Two lists: the dungeons for the player's level, and the others below the
-- "Other dungeons" toggle: all of them when it is open, else only the ticked
-- ones, so a choice made there stays in sight. Also how many others exist.
-- Below level 10 WoW's Group Finder is closed to the player and no dungeon
-- fits yet, so "Other dungeons" stays away until then.
W.DUNGEON_LEVEL = 10

function W.dungeonSections()
    if (Party.playerLevel() or 0) < W.DUNGEON_LEVEL then
        return {}, {}, 0
    end
    local forLevel, selected = {}, W.selectedDungeons()
    for _, dungeon in ipairs(Dungeons.forLevel(Party.playerLevel())) do
        forLevel[dungeon.id] = true
    end
    local levelList, otherList, others = {}, {}, 0
    for _, dungeon in ipairs(Dungeons.list) do
        if forLevel[dungeon.id] then
            levelList[#levelList + 1] = dungeon
        else
            others = others + 1
            if W.showOthers or selected[dungeon.id] then
                otherList[#otherList + 1] = dungeon
            end
        end
    end
    return levelList, otherList, others
end

function W.visibleDungeons()
    local levelList, otherList = W.dungeonSections()
    local list = {}
    for _, dungeon in ipairs(levelList) do
        list[#list + 1] = dungeon
    end
    for _, dungeon in ipairs(otherList) do
        list[#list + 1] = dungeon
    end
    return list
end

function W.selectedVisibleIds()
    local ids, selected = {}, W.selectedDungeons()
    for _, dungeon in ipairs(W.visibleDungeons()) do
        if selected[dungeon.id] then
            ids[#ids + 1] = dungeon.id
        end
    end
    return ids
end

-- The role with the fewest players looking per place in a group, among
-- the roles the player's class can play, for the ticked dungeons; nil on a
-- tie or with nobody looking. Also returns a tooltip line.
function W.neededRole()
    if not ns.Features.countsKnown() then
        return nil
    end
    local counts = ns.QueueWindow.lookingCounts(ns.QueueWindow.wantedDungeons())
    if counts.T + counts.H + counts.D == 0 then
        return nil
    end
    local myClass = Party.playerClass()
    local best, bestRatio, tie, playable = nil, nil, false, 0
    for _, role in ipairs(Widgets.ROLES) do
        if Classes.canPlay(myClass, role) then
            playable = playable + 1
            local ratio = counts[role] / ns.Config.SLOTS[role]
            if not best or ratio < bestRatio then
                best, bestRatio, tie = role, ratio, false
            elseif ratio == bestRatio then
                tie = true
            end
        end
    end
    -- With one role there is nothing to choose: that role is not "needed
    -- most" just because it is the only one.
    if not best or tie or playable < 2 then
        return nil
    end
    local parts = {}
    for _, role in ipairs(Widgets.ROLES) do
        local words = ROLE_COUNTS[role]
        parts[#parts + 1] = ns.Locale.count(counts[role], words[1], words[2])
    end
    return best, string.format(L["Needed most right now: %s looking for your dungeons."], table.concat(parts, ", "))
end

function W.hideHeaderLooking()
    ui.headerLookingDot:Hide()
    ui.headerLooking:Hide()
    ui.headerLookingGroups:Hide()
end

-- "· 🛡 n ✚ n ⚔ n · 2 groups need you" after a list header's text: who is
-- looking for what the tab has ticked. subject: "dungeons", "quests" or
-- "battlegrounds".
function W.layoutHeaderLooking(header, subject)
    local dot, counts, groups = ui.headerLookingDot, ui.headerLooking, ui.headerLookingGroups
    dot:ClearAllPoints()
    dot:SetPoint("LEFT", header, "RIGHT", 8, 0)
    counts:ClearAllPoints()
    counts:SetPoint("LEFT", dot, "RIGHT", 8, 0)
    local wanted, known
    if subject == "quests" then
        wanted, known = ns.QueueWindow.wantedQuests(), ns.QueueWindow.questCountsKnown()
    elseif subject == "battlegrounds" then
        wanted, known = ns.QueueWindow.wantedBattlegrounds(), ns.LfgList.battlegroundsSearched()
    else
        wanted, known = ns.QueueWindow.wantedDungeons(), ns.Features.countsKnown()
    end
    Widgets.setRoleCounts(counts, known and ns.QueueWindow.lookingCounts(wanted, subject))
    local needing = #ns.QueueWindow.groupsNeedingMe(wanted, subject)
    groups:ClearAllPoints()
    groups:SetPoint("LEFT", counts, "RIGHT", 7, 0)
    groups:SetText(needing > 0 and ("·  " .. ns.Locale.count(needing, "%d group needs you", "%d groups need you"))
        or "")
    for _, widget in ipairs({ dot, counts, groups }) do
        widget:Show()
    end
end

function W.collectMembers()
    local roles = W.selectedRoles()
    if not roles then
        return nil, "Choose at least one role."
    end
    local members = { { name = ns.selfName, roles = roles, level = Party.playerLevel() } }
    local state = Party.state()
    if state == "member" or state == "raid" then
        return nil, "Only your party leader can queue the party."
    end
    if state == "leader" then
        local party = Party.members()
        if not party then
            return nil, "Party member names are still loading; try again in a moment."
        end
        for _, member in ipairs(party) do
            members[#members + 1] = { name = member.name, roles = ns.PartyRoles.rolesOf(member), level = member.level,
                class = member.classToken }
        end
    end
    local ok, err = Protocol.validateParty(members)
    if not ok then
        return nil, ERRORS[err] or err
    end
    return members
end

function W.selectVisible(value)
    local selected = W.selectedDungeons()
    for _, dungeon in ipairs(W.visibleDungeons()) do
        selected[dungeon.id] = value or nil
    end
    W.keepDungeons(selected)
    ns.LfgList.searchIfMissing()
    ns.Window.refresh()
end

local function pickPlaystyle(id)
    ns.Playstyle.set(id)
    W.setHint("")
    ns.Window.refresh()
end

-- WoW's own menu (the one of its Group Finder's playstyle dropdown): a radio
-- per playstyle, with who you are grouped with in its tooltip.
local function setupMenu(button)
    button:SetupMenu(function(_, root)
        W.scaleMenu(root)
        for _, id in ipairs(ns.Playstyle.ORDER) do
            local radio = root:CreateRadio(ns.Playstyle.word(id), function(value)
                return ns.Playstyle.mine() == value
            end, function(value)
                pickPlaystyle(value)
                return MenuResponse and MenuResponse.Close
            end, id)
            if radio and radio.SetTooltip then
                radio:SetTooltip(function(tooltip)
                    tooltip:SetText(ns.Playstyle.word(id), 1, 0.82, 0)
                    tooltip:AddLine(L[ns.Playstyle.DESCRIPTIONS[id]], 1, 1, 1, true)
                    tooltip:AddLine(ns.Playstyle.partnersText(id), 0.8, 0.8, 0.8, true)
                end)
            end
        end
    end)
end

-- The playstyle on the roles header: the choice and WoW's yellow arrow, no
-- frame around them; it opens WoW's own menu, or our list on a client
-- without one (wow/ui/playstylemenu.lua).
-- The playstyle box of the design: dark, rounded, the choice and a small
-- arrow; WoW's own menu, or our list on a client without it.
function W.buildPlaystyle()
    local DS = ns.DS
    local ok, button = pcall(CreateFrame, "DropdownButton", nil, W.left)
    local native = ok and button and type(button.SetupMenu) == "function"
    if not native then
        if ok and button then
            button:Hide()
        end
        button = CreateFrame("Button", nil, W.left)
        button:SetScript("OnClick", function(self)
            ns.PlaystyleMenu.toggle(self, pickPlaystyle)
        end)
    end
    button.native = native
    -- The design's dropdown: 38 high, padded 0 36 0 12, the arrow in the
    -- right padding.
    button:SetHeight(DS.size.dropdown)
    button.box = DS:Box(button, "field", "line", "large")
    button.label = DS:Text(button, "body", "")
    button.label:SetPoint("LEFT", DS.space.l, 0)
    button.measure = DS:Text(button, "body", "")
    button.measure:Hide()
    button.arrow = button:CreateTexture(nil, "ARTWORK")
    button.arrow:SetSize(15, 15)
    button.arrow:SetPoint("RIGHT", -DS.space.l, 0)
    button.arrow:SetTexture(DS.assets.chevronDown)
    button.arrow:SetVertexColor(DS:Color("goldMuted"))
    DS:Hover(button, "row", "large")
    if native then
        setupMenu(button)
    end
    ui.playstyleButton = button
end

function W.hidePlaystyleMenu()
    local button = ui.playstyleButton
    if button and button.native and type(button.CloseMenu) == "function" then
        pcall(button.CloseMenu, button)
    end
    ns.PlaystyleMenu.hide()
end
