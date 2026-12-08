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
    local saved = ns.charDb.lastDungeons
    if saved then
        local ids = {}
        for id, ticked in pairs(saved) do
            if ticked then
                ids[#ids + 1] = id
            end
        end
        if #ns.GroupSize.apart(ids) < #ids then
            for id in pairs(saved) do
                if W.isRaidDungeon(id) then
                    saved[id] = nil
                end
            end
        end
        return saved
    end
    local defaults = {}
    for _, dungeon in ipairs(Dungeons.forLevel(Party.playerLevel())) do
        if not W.isRaidDungeon(dungeon.id) then
            defaults[dungeon.id] = true
        end
    end
    return defaults
end

-- A dungeon for a group of ten (core/groupsize.lua): searched on its own.
function W.isRaidDungeon(id)
    return ns.GroupSize.forDungeon(id) == ns.GroupSize.RAID
end

-- Ticks or unticks a dungeon. A group of ten is searched on its own:
-- ticking one unticks the rest, ticking any other unticks it.
function W.tickDungeon(selected, id, value)
    if value then
        local raid = W.isRaidDungeon(id)
        for other in pairs(selected) do
            if W.isRaidDungeon(other) ~= raid then
                selected[other] = nil
            end
        end
    end
    selected[id] = value or nil
end

function W.keepDungeons(selected)
    ns.charDb.lastDungeons = selected
end

-- Three lists: the dungeons for the player's level, the others below the
-- "Other dungeons" toggle (all of them when it is open, else only the ticked
-- ones, so a choice made there stays in sight), and the dungeons for a group
-- of ten under their own title (shown as the others, and always at their
-- level). Also how many others exist.
-- Below level 10 WoW's Group Finder is closed to the player and no dungeon
-- fits yet, so "Other dungeons" stays away until then.
W.DUNGEON_LEVEL = 10

-- A party of five to nine is full for a dungeon of five but can still look
-- for a group of ten: then only those are offered.
function W.raidOnly()
    local count = #ns.GroupView.composition().members
    return not W.pickingNext and Party.state() == "leader" and count >= ns.GroupSize.PARTY.size
        and count < ns.GroupSize.RAID.size
end

-- After Next dungeon: the leader of a group that stays together picks its
-- next dungeon (or the same again) from the whole list; a full party goes
-- there as it is (Go), one with open places finds players for them.
W.pickingNext = nil

-- Go instead of a search: the leader picks the next dungeon for a group
-- already full for it (a group of ten for Upper Blackrock Spire, never for a
-- dungeon of five).
function W.goesAsItIs()
    local ids = W.selectedVisibleIds()
    if not W.pickingNext or #ids == 0 then
        return false
    end
    return #ns.GroupView.composition().members == ns.GroupSize.forDungeons(ids).size
end

function W.dungeonSections()
    if (Party.playerLevel() or 0) < W.DUNGEON_LEVEL then
        return {}, {}, 0, {}
    end
    local forLevel, selected = {}, W.selectedDungeons()
    for _, dungeon in ipairs(Dungeons.forLevel(Party.playerLevel())) do
        forLevel[dungeon.id] = true
    end
    local levelList, otherList, others, raidList = {}, {}, 0, {}
    -- Upper Blackrock Spire is on the Raids tab.
    for _, dungeon in ipairs(Dungeons.list) do
        if ns.Raids.byDungeon[dungeon.id] then
            forLevel[dungeon.id] = nil
        elseif W.isRaidDungeon(dungeon.id) then
            if forLevel[dungeon.id] or W.showOthers or selected[dungeon.id] then
                raidList[#raidList + 1] = dungeon
            end
        elseif forLevel[dungeon.id] then
            levelList[#levelList + 1] = dungeon
        else
            others = others + 1
            if W.showOthers or selected[dungeon.id] then
                otherList[#otherList + 1] = dungeon
            end
        end
    end
    if W.raidOnly() then
        return {}, {}, 0, raidList
    end
    return levelList, otherList, others, raidList
end

-- Whether a party too big for a dungeon of five has a group of ten to look
-- for in the list.
function W.raidChoice()
    if not W.raidOnly() then
        return false
    end
    local _, _, _, raidList = W.dungeonSections()
    return #raidList > 0
end

function W.visibleDungeons()
    local levelList, otherList, _, raidList = W.dungeonSections()
    local list = {}
    for _, part in ipairs({ levelList, otherList, raidList }) do
        for _, dungeon in ipairs(part) do
            list[#list + 1] = dungeon
        end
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
            local ratio = counts[role] / ns.Raid.layout().slots[role]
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

-- Too big for the queue (its parties hold at most four, one tank, one
-- healer), a party looking for a group of ten fills the rest from the
-- Group Finder only.
function W.fillsOnly(members)
    return ns.Raid.isOn() and (#members > ns.Config.MAX_PREMADE or not Protocol.validateParty(members))
end

function W.collectMembers()
    local roles = W.selectedRoles()
    if not roles then
        return nil, ns.Locale.mark("Choose at least one role.")
    end
    local members = { { name = ns.selfName, roles = roles, level = Party.playerLevel() } }
    local state = Party.state()
    if state == "member" or state == "raid" then
        return nil, ns.Locale.mark("Only your party leader can queue the party.")
    end
    if state == "leader" then
        local party = Party.members()
        if not party then
            return nil, ns.Locale.mark("Party member names are still loading; try again in a moment.")
        end
        for _, member in ipairs(party) do
            members[#members + 1] = { name = member.name, roles = ns.PartyRoles.rolesOf(member), level = member.level,
                class = member.classToken }
        end
    end
    if W.fillsOnly(members) then
        if not ns.Filler.missingFor(members, ns.GroupSize.RAID) then
            return nil, ERRORS["roles do not fit a group of ten"]
        end
        return members
    end
    local ok, err = Protocol.validateParty(members)
    if not ok then
        return nil, ERRORS[err] or err
    end
    return members
end

-- All ticks the parties' dungeons only; None unticks every one.
function W.selectVisible(value)
    local selected = W.selectedDungeons()
    for _, dungeon in ipairs(W.visibleDungeons()) do
        if not (value and W.isRaidDungeon(dungeon.id)) then
            W.tickDungeon(selected, dungeon.id, value)
        end
    end
    W.keepDungeons(selected)
    ns.LfgList.searchTicked()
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
    ns.OwnMenu.setup(button, function(_, root)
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
    if button and button.native then
        ns.OwnMenu.close(button)
    end
    ns.PlaystyleMenu.hide()
end
