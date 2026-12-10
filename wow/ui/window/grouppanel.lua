local _, ns = ...

local L = ns.L

local W = ns.WindowParts
local Widgets = ns.Widgets
local Dungeons = ns.Dungeons
local ui = W.ui

-- The group being made or made, in the middle of the Dungeons tab while
-- Forever Groups finds the best match, forms a new group or the group is
-- complete (ns.SeekStatus): a title with the dungeon, the state and "4 of 5",
-- a line saying what goes on, the five places as round portraits
-- (W.paintPortrait: the role in a disc at the bottom, the leader's crown on
-- the ring), and under them Getting there (the
-- entrance, who is at it, Waypoint) and Quests (the dungeon's quests and who
-- has them, Share and Ask).
local CARD_GAP = W.SPACE.ml
local PANEL_HEIGHT = 244
local QUEST_ROWS = 5
local QUEST_ROW = 28
local HOLDER_ICON = 19
local MAX_HOLDERS = 4
local BUTTON_HEIGHT = ns.DS.size.buttonHeight
local LEFT_ROWS = 3
local LEFT_ROW = 53
local LEFT_ICON = 28
local NEXT_HEIGHT = 92
local FORMING = { title = ns.Locale.mark("Your new group"), state = ns.Locale.mark("Forming"),
    line = ns.Locale.mark("No open group fitted, so Forever Groups is putting one together for you."), look = "gold" }

-- Only queued (finding) looks the same as forming, the player alone in it;
-- its line says a group is still being looked for.
local TEXTS = {
    finding = { title = FORMING.title, state = FORMING.state, look = FORMING.look,
        line = ns.Locale.mark("Forever Groups is looking for a group that fits you, or puts one together itself.") },
    -- Asking a group for an invite: Who is looking shows that group.
    joining = { title = FORMING.title, state = ns.Locale.mark("Joining"), look = "gold",
        line = ns.Locale.mark("Forever Groups is asking %s's group for your invite. Waiting for the leader.") },
    -- In that group, not complete: its leader fills it, nothing for the player to do.
    joined = { title = ns.Locale.mark("Your group"), state = ns.Locale.mark("Joined"), look = "gold",
        line = ns.Locale.mark("You are in %s's group. The leader completes it; there is nothing for you to do.") },
    forming = FORMING,
    -- A member of a party Forever Groups doesn't follow (someone invited
    -- them): no dungeon, so no Getting there or Quests.
    party = { title = ns.Locale.mark("Your party"), state = ns.Locale.mark("In a party"), look = "gold",
        line = ns.Locale.mark("You are in %s's party. The leader decides what the group does.") },
    complete = { title = ns.Locale.mark("Your group"), state = ns.Locale.mark("Complete"),
        line = ns.Locale.mark("Your group is complete. Meet at the entrance and share your quests."),
        look = "success" },
    -- Players left the group the player leads; the state says how many.
    replacing = { title = ns.Locale.mark("Your group"), look = "danger",
        line = ns.Locale.mark("Choose which classes may fill each open spot, then find replacements. Your progress "
            .. "is kept.") },
}

-- A party whose leader searches with Forever Groups.
local PARTY_QUEUED = { state = ns.Locale.mark("Searching"), proposalState = ns.Locale.mark("Group found"),
    line = ns.Locale.mark("%s leads your party and searches; you don't need to do anything."),
    proposalLine = ns.Locale.mark("%s is answering a group proposal") }

-- Replacing while Find replacement searches.
local REPLACING_SEARCH = { state = ns.Locale.mark("Finding replacements"), look = "gold",
    line = ns.Locale.mark("Forever Groups is looking for players who fit the open spots. Your progress is kept.") }

-- Forming while the player leads (Lead, or a party's leader).
local LEAD_LINE = ns.Locale.mark("You lead this group: Forever Groups invites players who fit your party.")

function W.groupPanelKinds()
    return TEXTS
end

local function panelBox(parent, title)
    local DS = ns.DS
    local box = CreateFrame("Frame", nil, parent)
    box.dsBox = DS:Box(box, "row", "line", "card")
    box.title = DS:CreateFieldLabel(box, title)
    box.title:SetPoint("TOPLEFT", 16, -16)
    return box
end

function W.buildGroupPanel()
    local DS = ns.DS
    local parent = W.content
    local panel = {}
    ui.groupPanel = panel
    panel.header = DS:CreateSectionHeader(parent, "Your new group")
    panel.header:SetSize(220, 23)
    panel.dungeon = DS:CreatePill(parent, "", "levelOk")
    panel.state = CreateFrame("Frame", nil, parent)
    panel.state:SetHeight(24)
    panel.state.box = DS:Box(panel.state, "open", "none", 12)
    panel.state.dot = panel.state:CreateTexture(nil, "ARTWORK")
    panel.state.dot:SetTexture(DS.assets.circleMask)
    panel.state.dot:SetSize(8, 8)
    panel.state.dot:SetPoint("LEFT", 10, 0)
    panel.state.text = DS:Text(panel.state, "smallBold", "")
    panel.state.text:SetPoint("LEFT", panel.state.dot, "RIGHT", 7, 0)
    panel.count = CreateFrame("Frame", nil, parent)
    panel.count:SetSize(56, 24)
    panel.count.box = DS:Box(panel.count, "field", "line", 12)
    panel.count.text = DS:Text(panel.count, "smallBold", "")
    panel.count.text:SetPoint("CENTER")
    panel.line = DS:Text(parent, "small", "")
    panel.cards = {}
    for i = 1, W.MAX_PLACES do
        local card = W.newClassCard(parent, function(self)
            return self.wishSlot
        end, function(slot, classes)
            ns.PartyCompose.setClasses(slot, classes)
            ns.PartyLevels.noteStart("dungeons")
            ns.Window.refresh()
        end, true)
        card.role = W.SLOT_ROLES[i] or "D"
        panel.cards[i] = card
    end

    -- Getting there: the dungeon, its entrance, who is at it, Waypoint.
    local there = panelBox(parent, "Getting there")
    there.name = DS:Text(there, "cardTitle", "")
    there.name:SetPoint("TOPLEFT", there.title, "BOTTOMLEFT", 0, -11)
    there.entrance = DS:Text(there, "small", "")
    there.entrance:SetPoint("TOPLEFT", there.name, "BOTTOMLEFT", 0, -7)
    there.entrance:SetJustifyH("LEFT")
    there.entrance:SetWordWrap(true)
    there.at = DS:Text(there, "body", L["At the entrance"])
    there.atCount = DS:Text(there, "smallBold", "")
    DS:SetTextColor(there.atCount, "successText")
    there.bars = {}
    for i = 1, W.MAX_PLACES do
        there.bars[i] = there:CreateTexture(nil, "ARTWORK")
        there.bars[i]:SetHeight(4)
    end
    there.waypoint = DS:CreateButton(there, "Waypoint to entrance", "secondary", 200, BUTTON_HEIGHT)
    there.waypoint.label:SetFontObject(DS:GetFont("smallBold"))
    DS:SetTextColor(there.waypoint.label, "gold")
    there.waypoint:SetScript("OnClick", function()
        local dungeon = panel.dungeonId
        if dungeon and not ns.Entrances.setWaypoint(dungeon) then
            ns.Log.info("The entrance of %s is not known yet.", Dungeons.name(dungeon))
        end
    end)
    panel.there = there

    -- Quests: the dungeon's quests anyone in the group has, and who has them.
    local quests = panelBox(parent, "Quests")
    quests.count = DS:Text(quests, "small", "")
    quests.count:SetPoint("TOPRIGHT", -16, -16)
    quests.rows = {}
    for i = 1, QUEST_ROWS do
        local row = CreateFrame("Frame", nil, quests)
        row:SetHeight(QUEST_ROW)
        row.mark = DS:QuestMark(row)
        row.mark:SetPoint("LEFT", 0, 0)
        row.title = DS:Text(row, "rowText", "")
        row.title:SetPoint("LEFT", 19, 0)
        row.title:SetJustifyH("LEFT")
        row.title:SetWordWrap(false)
        -- The player's own progress ("6/20", "Ready"), before the icons.
        row.progress = DS:Text(row, "smallBold", "")
        row.progress:SetJustifyH("RIGHT")
        row.holders = {}
        for j = 1, MAX_HOLDERS do
            row.holders[j] = DS:CreateClassIcon(row, "WARRIOR", HOLDER_ICON)
        end
        row.line = DS:Divider(row)
        row.line:SetPoint("BOTTOMLEFT")
        row.line:SetPoint("BOTTOMRIGHT")
        quests.rows[i] = row
    end
    quests.none = DS:Text(quests, "small", L["Nobody in the group has quests for this dungeon."])
    DS:SetTextColor(quests.none, "textDim")
    quests.share = DS:CreateButton(quests, "Share my quests", "secondary", 160, BUTTON_HEIGHT)
    quests.ask = DS:CreateButton(quests, "Ask for quests", "secondary", 160, BUTTON_HEIGHT)
    for _, button in ipairs({ quests.share, quests.ask }) do
        button.label:SetFontObject(DS:GetFont("smallBold"))
        DS:SetTextColor(button.label, "gold")
    end
    quests.share:SetScript("OnClick", function()
        ns.QuestShare.shareMine(panel.dungeonId)
    end)
    quests.ask:SetScript("OnClick", function()
        ns.QuestShare.askNow(panel.dungeonId)
    end)
    panel.quests = quests

    -- Run progress: the bosses down, and the entrance to share for the
    -- players who come.
    local progress = panelBox(parent, "Run progress")
    progress.label = DS:Text(progress, "body", L["Bosses killed"])
    progress.label:SetPoint("TOPLEFT", progress.title, "BOTTOMLEFT", 0, -15)
    progress.count = DS:Text(progress, "smallBold", "")
    DS:SetTextColor(progress.count, "successText")
    progress.count:SetPoint("TOP", progress.label, "TOP", 0, 0)
    progress.count:SetPoint("RIGHT", progress, "RIGHT", -16, 0)
    progress.bars = {}
    progress.text = DS:Text(progress, "small", L["New players start outside. Share the entrance so they can find "
        .. "you quickly."])
    progress.text:SetJustifyH("LEFT")
    progress.text:SetWordWrap(true)
    progress.share = DS:CreateButton(progress, "Share entrance waypoint", "secondary", 200, BUTTON_HEIGHT)
    progress.share.label:SetFontObject(DS:GetFont("smallBold"))
    DS:SetTextColor(progress.share.label, "gold")
    progress.share:SetScript("OnClick", function()
        ns.Entrances.shareWithParty(panel.dungeonId)
    end)
    panel.progress = progress

    -- Left the group: who left during this run, each with Invite back.
    local left = panelBox(parent, "Left the group")
    left.count = DS:Text(left, "small", "")
    left.count:SetPoint("TOPRIGHT", -16, -16)
    left.rows = {}
    for i = 1, LEFT_ROWS do
        local row = CreateFrame("Frame", nil, left)
        row:SetHeight(LEFT_ROW)
        row.icon = DS:CreateClassIcon(row, "WARRIOR", LEFT_ICON)
        row.icon:SetPoint("LEFT", 0, 0)
        row.name = DS:Text(row, "rowName", "")
        row.name:SetPoint("TOPLEFT", row, "LEFT", LEFT_ICON + 10, 9)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.when = DS:Text(row, "small", "")
        DS:SetTextColor(row.when, "textDim")
        row.when:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
        row.invite = DS:CreateButton(row, "Invite back", "secondary", nil, DS.size.smallButton)
        row.invite.label:SetFontObject(DS:GetFont("smallBold"))
        DS:SetTextColor(row.invite.label, "gold")
        row.invite:SetPoint("RIGHT", 0, 0)
        row.invite:SetScript("OnClick", function(self)
            local name = self:GetParent().leaver
            if name and ns.Invites.send(name, "group") then
                ns.Log.info("Invited %s back to the group.", name)
            end
            ns.Window.refresh()
        end)
        row.line = DS:Divider(row)
        row.line:SetPoint("BOTTOMLEFT")
        row.line:SetPoint("BOTTOMRIGHT")
        left.rows[i] = row
    end
    left.none = DS:Text(left, "small", L["Nobody left during this run."])
    DS:SetTextColor(left.none, "textDim")
    left.none:SetPoint("TOPLEFT", left, "TOPLEFT", 16, -44)
    panel.left = left

    -- Next: a complete party of five to nine can go on to a dungeon of ten
    -- (Lower Blackrock Spire, then Upper with the same entrance).
    local nextBox = panelBox(parent, "Next")
    nextBox.text = DS:Text(nextBox, "small", L["Fill your group up to ten from WoW's Group Finder."])
    DS:SetTextColor(nextBox.text, "textMuted")
    nextBox.text:SetPoint("TOPLEFT", nextBox.title, "BOTTOMLEFT", 0, -9)
    nextBox.button = DS:CreateButton(nextBox, "Fill to ten", "secondary", 160, BUTTON_HEIGHT)
    nextBox.button.label:SetFontObject(DS:GetFont("smallBold"))
    DS:SetTextColor(nextBox.button.label, "gold")
    nextBox.button:SetPoint("BOTTOMRIGHT", nextBox, "BOTTOMRIGHT", -16, 16)
    nextBox.button:SetScript("OnClick", function()
        W.goOnToRaid(nextBox.dungeon)
    end)
    panel.next = nextBox
    W.hideGroupPanel()
end

-- The dungeon of ten a complete group can go on to: its leader, a group
-- complete for a dungeon of five (so five to nine players), nothing
-- searching, a dungeon of ten at the player's level; nil otherwise.
function W.nextRaid(seek)
    if seek.kind ~= "complete" or ns.Party.state() ~= "leader" or ns.Filler.isActive()
        or (ns.engine and ns.engine.myEntry) then
        return nil
    end
    if #ns.GroupView.members() >= ns.GroupSize.RAID.size or (seek.dungeon and W.isRaidDungeon(seek.dungeon)) then
        return nil
    end
    for _, dungeon in ipairs(Dungeons.forLevel(ns.Party.playerLevel())) do
        if W.isRaidDungeon(dungeon.id) then
            return dungeon.id
        end
    end
    return nil
end

-- From a click: the run is over, the dungeon of ten is ticked alone, and
-- the Group Finder fills the group up to ten.
function W.goOnToRaid(id)
    if not id then
        return
    end
    local raid = ns.Raids.byDungeon[id]
    if raid then
        ns.Run.endFollowing()
        ns.charDb.raid = raid.id
        W.openTab("raids")
        if ui.join:IsEnabled() then
            ns.Window.onJoinClicked()
        end
        return
    end
    ns.Run.endFollowing()
    W.keepDungeons({ [id] = true })
    ns.Window.startFill()
    ns.Window.refresh()
end

function W.hideGroupPanel()
    local panel = ui.groupPanel
    if not panel then
        return
    end
    for _, widget in ipairs({ panel.header, panel.dungeon, panel.state, panel.count, panel.line, panel.there,
        panel.quests, panel.progress, panel.left, panel.next }) do
        widget:Hide()
    end
    for i = 1, #panel.cards do
        panel.cards[i]:Hide()
        W.closeClassCard(panel.cards[i])
    end
    W.hideQuestPanel()
end

-- The places' distance and quests from the window's own rows, by name.
local function extrasByName()
    local composition = W.composition()
    local byName, layout, facts = {}, { distance = false, quests = false }, nil
    if composition then
        local rows
        rows, layout, facts = W.placeRows(composition, false, false)
        for _, row in ipairs(rows) do
            if row.name then
                byName[row.name] = row
            end
        end
    end
    return byName, layout, facts
end

-- "Priest or Druid", "Mage, Rogue or Warlock"; more than three: "5 classes".
local function wishNames(classes)
    if #classes > 3 then
        return string.format(L["%d classes"], #classes)
    end
    local names = {}
    for i, class in ipairs(classes) do
        names[i] = ns.Spec.className(class)
    end
    if #names == 1 then
        return names[1]
    end
    return table.concat(names, ", ", 1, #names - 1) .. " " .. L["or"] .. " " .. names[#names]
end

-- A status's text with its first letter a capital ("At entrance").
local function capital(text)
    local first, rest = string.match(text or "", "^([%z\1-\127\194-\244][\128-\191]*)(.*)$")
    return first and (ns.Locale.upper(first) .. rest) or ""
end

-- leaderFills: in a group someone else leads, the player can't invite.
-- classes: the classes the player wished for this place (their icons in
-- it, their names under it). Who fits but waits further away: "1 fits, far
-- away", "inviting in 0:20".
-- Room over every portrait in the row for a status, so they line up; left
-- out while no card in the row has one (W.layoutGroupPanel).
local rowStatusRoom = true

local function paintOpen(card, place, width, leaderFills, classes)
    local wishes = classes and #classes > 0
    local notes = {}
    if leaderFills then
        notes[1] = { text = L["The leader fills this spot."] }
    end
    local count, soonest = 0, nil
    for _, held in pairs(leaderFills and {} or ns.Filler.held()) do
        if held.role == place.role then
            count = count + 1
            soonest = math.min(soonest or held.left, held.left)
        end
    end
    if count > 0 then
        notes[#notes + 1] = { text = ns.Locale.count(count, "%d fits, far away", "%d fit, far away") .. "\n"
            .. string.format(L["inviting in %s"], Widgets.formatTime(soonest)), color = "levelHard" }
    end
    local look = { role = place.role, roles = place.roles, kind = "open", classes = wishes and classes or nil,
        statusRoom = rowStatusRoom, status = not leaderFills and { text = L["Searching"], color = "gold" } or nil,
        title = string.format(L["%s wanted"], place.roles and Widgets.describeRoles(place.roles)
            or Widgets.roleName(place.role)), notes = notes }
    if not wishes then
        look.sub, look.subColor = L["Any class"], "textDim"
    elseif #classes == 1 then
        look.sub, look.subColor = ns.Spec.className(classes[1]), { ns.DS:ClassColor(classes[1]) }
    else
        look.sub, look.subColor = wishNames(classes), "goldMuted"
    end
    return W.paintPortrait(card, look, width)
end

-- The player's spec when known: their own, one heard from them, or the one
-- in their Forever Groups queue entry; nil leaves the place's role art.
local function specOf(place, row)
    if place.self then
        local current = ns.Spec.current()
        return current and current.index
    end
    local index = (row and row.specIndex) or ns.Spec.indexOf(place.name)
    if index then
        return index
    end
    local entry = ns.engine and ns.engine.queue:get(place.name)
    local _, fromQueue = ns.Specs.decode(entry and entry.spec)
    return fromQueue
end

-- Someone invited who has not joined yet: "Invited · 0:42" (the invite's
-- time left) over the portrait, filled faintly in their class colour once
-- known, their name and class under it.
local function paintInvited(card, place, width)
    local invite = { class = place.class }
    for _, out in ipairs(ns.Filler.invites()) do
        if out.name == place.name then
            invite.left, invite.held = out.left, out.held
            invite.class = invite.class or out.class
        end
    end
    local word = capital(L[invite.held and "frees in" or "invited"])
    local class = invite.class
    local look = { role = place.role, kind = "invite", panel = true, title = place.name,
        titleIcon = class, statusRoom = rowStatusRoom, statusLeft = true,
        status = { text = invite.left and (word .. " · " .. Widgets.formatTime(invite.left)) or word, color = "gold" },
        titleColor = class and { ns.DS:ClassColor(class) } or "textMuted",
        sub = class and ns.Spec.className(class) or nil }
    if class then
        local r, g, b = ns.DS:ClassColor(class)
        look.fill = { r * 0.45, g * 0.45, b * 0.45, 1 }
    end
    return W.paintPortrait(card, look, width)
end

-- A member: their art in a ring of their class colour, name and spec, and in
-- a group where they are and their quests.
-- dungeon: the panel's; the player's own place says where they are for it
-- also before the group is followed for it (searching alone, a group still
-- forming), when the group's own distances aren't there yet.
local function paintFilled(card, place, extras, layout, width, dungeon)
    local data = { role = place.role, name = place.name, self = place.self, classToken = place.class }
    local row = extras[place.name]
    data.specIndex = specOf(place, row)
    local distance
    if row and layout.distance and row.distance ~= "none" then
        distance = row.distance
    elseif place.self and dungeon and ns.GroupView.trackedDungeon() ~= dungeon then
        distance = ns.GroupPlaces.mine(dungeon)
    end
    local status
    if distance ~= nil then
        local text, color = Widgets.describeDistance(distance)
        if text ~= "" then
            status = { text = capital(text), color = color.tone }
        end
    end
    local quests = row and layout.quests and Widgets.describeQuests(row.quests) or ""
    return W.paintPortrait(card, { role = place.role, kind = "member", member = data, panel = true,
        title = place.self and L["You"] or place.name, titleColor = { ns.DS:ClassColor(place.class) },
        titleIcon = place.class, crown = place.leader == true, statusRoom = rowStatusRoom, status = status,
        statusLeft = true, level = W.itemLevelText(place.self and ns.selfName or place.name),
        notes = quests ~= "" and { { text = quests } } or nil }, width)
end

-- Every quest for the dungeon someone in the group has: { id, title,
-- holders = { class } }, the player's own first.
local function groupQuests(dungeon)
    local summary = ns.QuestShare.summary(dungeon)
    local list, byId = {}, {}
    local function add(id, class)
        local entry = byId[id]
        if not entry then
            entry = { id = id, title = ns.QuestShare.titleOf(id), holders = {} }
            byId[id] = entry
            list[#list + 1] = entry
        end
        entry.holders[#entry.holders + 1] = class
    end
    local mine = summary and summary.mineIds or ns.QuestShare.mineFor(dungeon)
    for id in pairs(mine or {}) do
        add(id, ns.Party.playerClass())
    end
    local classes = {}
    for _, member in ipairs(ns.Party.members() or {}) do
        classes[member.name] = member.classToken
    end
    for _, member in ipairs(summary and summary.members or {}) do
        for id in pairs(member.quests or {}) do
            add(id, classes[member.name])
        end
    end
    table.sort(list, function(a, b)
        return a.title < b.title
    end)
    return list
end

local function paintThere(there, dungeon, places, extras, x, y, width)
    local DS = ns.DS
    there:SetSize(width, PANEL_HEIGHT)
    W.place(there, x, y)
    there.name:SetText(Dungeons.name(dungeon))
    local entrance = ns.Entrances.get(dungeon)
    local detail = entrance and entrance.detail
    there.entrance:SetWidth(width - 31)
    there.entrance:SetText(detail and string.format(L["Entrance: %s"], detail) or "")
    local players, at = {}, 0
    for _, place in ipairs(places) do
        if place.name and not place.invited then
            local row = extras[place.name]
            local near = row ~= nil and (row.distance == "in"
                or (type(row.distance) == "number" and ns.Entrances.isAt(row.distance)))
            players[#players + 1] = near == true
            if near then
                at = at + 1
            end
        end
    end
    there.at:ClearAllPoints()
    there.at:SetPoint("TOPLEFT", there.entrance, "BOTTOMLEFT", 0, -19)
    there.atCount:SetText(string.format(L["%d of %d"], at, #players))
    there.atCount:ClearAllPoints()
    there.atCount:SetPoint("RIGHT", there, "RIGHT", -16, 0)
    there.atCount:SetPoint("TOP", there.at, "TOP", 0, 0)
    local gap = 4
    local barWidth = (width - 31 - (#players - 1) * gap) / math.max(1, #players)
    for i, bar in ipairs(there.bars) do
        bar:SetShown(i <= #players)
        if i <= #players then
            bar:SetWidth(barWidth)
            bar:ClearAllPoints()
            bar:SetPoint("TOPLEFT", there.at, "BOTTOMLEFT", (i - 1) * (barWidth + gap), -8)
            bar:SetColorTexture(DS:Color(players[i] and "success" or "border", players[i] and 1 or 0.8))
        end
    end
    there.waypoint:SetWidth(width - 2 * 16)
    there.waypoint:ClearAllPoints()
    there.waypoint:SetPoint("BOTTOMLEFT", there, "BOTTOMLEFT", 16, 16)
    Widgets.setEnabled(there.waypoint, entrance ~= nil and not IsInInstance())
    there:Show()
end

local function paintQuests(quests, dungeon, x, y, width)
    local DS = ns.DS
    quests:SetSize(width, PANEL_HEIGHT)
    W.place(quests, x, y)
    local list = groupQuests(dungeon)
    quests.count:SetText(ns.Locale.count(#list, "%d quest for this dungeon", "%d quests for this dungeon"))
    for i, row in ipairs(quests.rows) do
        local entry = list[i]
        row:SetShown(entry ~= nil)
        if entry then
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", quests, "TOPLEFT", 16, -(39 + (i - 1) * QUEST_ROW))
            row:SetPoint("RIGHT", quests, "RIGHT", -16, 0)
            row.title:SetText(entry.title)
            local count = math.min(#entry.holders, MAX_HOLDERS)
            for j, icon in ipairs(row.holders) do
                local class = j <= count and entry.holders[j]
                icon:SetShown(class ~= nil and class ~= false)
                if class then
                    icon:SetClass(class)
                    icon:ClearAllPoints()
                    icon:SetPoint("RIGHT", row, "RIGHT", -(count - j) * (HOLDER_ICON + 2), 0)
                end
            end
            local iconsRight = -(count * (HOLDER_ICON + 2) + 7)
            local progress = ns.QuestGroup.progressOf(entry.id)
            -- Another member's quest the player can get shared: !.
            DS:SetQuestMark(row.mark, not progress and "get" or progress.complete and "complete" or "log")
            local text = ""
            if progress and progress.complete then
                text = L["Ready"]
                DS:SetTextColor(row.progress, "successText")
            elseif progress and progress.total > 0 then
                text = progress.done .. "/" .. progress.total
                DS:SetTextColor(row.progress, "textMuted")
            end
            row.progress:SetText(text)
            row.progress:ClearAllPoints()
            row.progress:SetPoint("RIGHT", row, "RIGHT", iconsRight, 0)
            local progressWidth = text ~= "" and math.ceil(row.progress:GetStringWidth() or 30) + 8 or 0
            row.title:SetPoint("RIGHT", row, "RIGHT", iconsRight - progressWidth, 0)
        end
    end
    quests.none:SetShown(#list == 0)
    quests.none:ClearAllPoints()
    quests.none:SetPoint("TOPLEFT", quests, "TOPLEFT", 16, -44)
    local gap = W.SPACE.m
    local half = (width - 2 * 16 - gap) / 2
    quests.share:SetWidth(half)
    quests.ask:SetWidth(half)
    quests.share:ClearAllPoints()
    quests.share:SetPoint("BOTTOMLEFT", quests, "BOTTOMLEFT", 16, 16)
    quests.ask:ClearAllPoints()
    quests.ask:SetPoint("LEFT", quests.share, "RIGHT", gap, 0)
    local summary = ns.QuestShare.summary(dungeon)
    Widgets.setEnabled(quests.share, summary ~= nil and summary.mine > 0)
    Widgets.setEnabled(quests.ask, IsInGroup())
    quests:Show()
end

-- "2 min ago", "just now".
local function agoText(seconds)
    local minutes = math.floor(seconds / 60)
    if minutes < 1 then
        return L["just now"]
    end
    return string.format(L["%d min ago"], minutes)
end

local function paintProgress(progress, dungeon, x, y, width)
    local DS = ns.DS
    progress:SetSize(width, PANEL_HEIGHT)
    W.place(progress, x, y)
    local killed, total = 0, 0
    for _, boss in ipairs(ns.Run.bosses(dungeon)) do
        if not boss.small then
            total = total + 1
            killed = killed + (boss.killed and 1 or 0)
        end
    end
    if total == 0 then
        local info = ns.Run.current()
        killed = info and info.dungeon == dungeon and info.kills or 0
        total = ns.Run.bossTotal(dungeon) or killed
    end
    progress.count:SetText(string.format(L["%d of %d"], math.min(killed, total), total))
    local gap = 4
    local barWidth = (width - 31 - (total - 1) * gap) / math.max(1, total)
    for i = 1, math.max(total, #progress.bars) do
        local bar = progress.bars[i]
        if i <= total then
            if not bar then
                bar = progress:CreateTexture(nil, "ARTWORK")
                bar:SetHeight(4)
                progress.bars[i] = bar
            end
            bar:SetWidth(barWidth)
            bar:ClearAllPoints()
            bar:SetPoint("TOPLEFT", progress.label, "BOTTOMLEFT", (i - 1) * (barWidth + gap), -8)
            bar:SetColorTexture(DS:Color(i <= killed and "success" or "border", i <= killed and 1 or 0.8))
            bar:Show()
        elseif bar then
            bar:Hide()
        end
    end
    progress.text:SetWidth(width - 31)
    progress.text:ClearAllPoints()
    progress.text:SetPoint("TOPLEFT", progress.label, "BOTTOMLEFT", 0, -26)
    progress.share:SetWidth(width - 2 * 16)
    progress.share:ClearAllPoints()
    progress.share:SetPoint("BOTTOMLEFT", progress, "BOTTOMLEFT", 16, 16)
    Widgets.setEnabled(progress.share, ns.Entrances.get(dungeon) ~= nil and IsInGroup())
    progress:Show()
end

local function paintLeft(left, leavers, x, y, width)
    local DS = ns.DS
    left:SetSize(width, PANEL_HEIGHT)
    W.place(left, x, y)
    left.count:SetText(ns.Locale.count(#leavers, "%d left this run", "%d left this run"))
    local now = GetServerTime()
    local shown = math.min(#leavers, LEFT_ROWS)
    for i, row in ipairs(left.rows) do
        local leaver = leavers[i]
        row:SetShown(leaver ~= nil)
        if leaver then
            row.leaver = leaver.name
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", left, "TOPLEFT", 16, -(39 + (i - 1) * LEFT_ROW))
            row:SetPoint("RIGHT", left, "RIGHT", -16, 0)
            row.icon:SetShown(leaver.class ~= nil)
            if leaver.class then
                row.icon:SetClass(leaver.class)
            end
            row.name:SetText(leaver.name)
            row.name:SetTextColor(DS:ClassColor(leaver.class))
            row.name:SetPoint("RIGHT", row.invite, "LEFT", -8, 0)
            row.when:SetText(L[leaver.offline and "Disconnected" or "Left the group"] .. "  ·  "
                .. agoText(now - leaver.at))
            Widgets.setEnabled(row.invite, not ns.Invites.isOpen(leaver.name))
            row.line:SetShown(i < shown)
        end
    end
    left.none:SetShown(#leavers == 0)
    left:Show()
end

-- Who left each open place: a leaver of the place's role, else anyone left.
local function leftByPlace(places, leavers)
    local free, byPlace = {}, {}
    for i, leaver in ipairs(leavers) do
        free[i] = leaver
    end
    for pass = 1, 2 do
        for i, place in ipairs(places) do
            if not place.name and not byPlace[i] then
                for n, leaver in ipairs(free) do
                    if pass == 2 or leaver.role == place.role then
                        byPlace[i] = table.remove(free, n)
                        break
                    end
                end
            end
        end
    end
    return byPlace
end

-- An open place someone left: the class choices for it (a dropdown while
-- not searching) and who left it under them. neverFull: the group went in
-- before it was full, so nobody left it.
local function paintLeftPlace(card, row, leaver, width, searching, neverFull)
    local classes = row.classes or {}
    card.wishSlot = row.wishSlot
    local editable = row.wishSlot ~= nil and not searching
    local look = { role = card.role, kind = "left", classes = classes, plus = #classes == 0 and editable,
        arrow = editable, sub = Widgets.roleName(card.role),
        statusRoom = rowStatusRoom,
        status = not (neverFull and not leaver) and { text = L["Left the group"], color = "danger" } or nil,
        notes = leaver and { { text = string.format(L["%s left"], leaver.name) } } or nil }
    if #classes == 0 then
        look.title, look.titleColor = L["Any class"], "textMuted"
    elseif #classes == 1 then
        look.title, look.titleColor = ns.Spec.className(classes[1]), { ns.DS:ClassColor(classes[1]) }
    else
        look.title = string.format(L["%d classes"], #classes)
    end
    local height = W.paintPortrait(card, look, width)
    -- The same card showed a player before (mouse off): give it back.
    card:EnableMouse(true)
    Widgets.setEnabled(card, editable)
    return height
end

-- What the panel says for seek: { title, state (with the time searched),
-- line, look (a DS.statusLooks name) }; also the quick tracker's.
function W.groupPanelTexts(seek, joinedAt)
    local texts = TEXTS[seek.kind]
    local replacing = seek.kind == "replacing"
    if replacing and seek.searching then
        -- Nobody left a group that went in before it was full: no replacements.
        texts = { title = texts.title, state = not seek.neverFull and REPLACING_SEARCH.state or nil,
            line = REPLACING_SEARCH.line, look = REPLACING_SEARCH.look }
    elseif seek.kind == "party" and seek.queued then
        -- The party's leader searches with Forever Groups.
        local proposal = seek.queued.phase == "proposal"
        texts = { title = texts.title, look = "gold",
            state = proposal and PARTY_QUEUED.proposalState or PARTY_QUEUED.state,
            line = proposal and PARTY_QUEUED.proposalLine or PARTY_QUEUED.line }
        joinedAt = seek.queued.joinedAt
    end
    -- A group that went in before it was ever full: its places are open,
    -- nobody left them.
    local open = seek.total - seek.found
    local state = texts.state and L[texts.state]
        or (seek.neverFull and string.format(L["%d open"], open))
        or ns.Locale.count(open, "%d player left", "%d players left")
    if joinedAt and seek.kind ~= "complete" then
        state = state .. "  ·  " .. Widgets.formatTime(GetServerTime() - joinedAt)
    end
    local line = L[(seek.lead and not replacing) and LEAD_LINE or texts.line]
    if string.find(line, "%s", 1, true) then
        line = string.format(line, seek.leader or L["the leader"])
    end
    return { title = L[texts.title], state = state, line = line, look = texts.look }
end

-- Lays the panel out from y for seek (ns.SeekStatus.current(): finding,
-- forming or complete); returns the new y.
function W.layoutGroupPanel(y, seek, joinedAt)
    local DS = ns.DS
    local panel = ui.groupPanel
    local replacing = seek.kind == "replacing"
    W.hideQuestPanel()
    local texts = W.groupPanelTexts(seek, joinedAt)
    local look = DS.statusLooks[texts.look]
    panel.header.title:SetText(texts.title)
    W.place(panel.header, W.PAD, y - 2)
    panel.header:SetWidth(math.ceil(19 + (panel.header.title:GetStringWidth() or 121)))
    panel.header:Show()
    local dungeon = seek.dungeon and Dungeons.get(seek.dungeon) and seek.dungeon or nil
    panel.dungeonId = dungeon
    panel.dungeon:SetShown(dungeon ~= nil)
    if dungeon then
        local info = Dungeons.get(dungeon)
        panel.dungeon:SetStyle(DS:LevelColorName(ns.Party.playerLevel(), info.min, info.max))
        panel.dungeon:SetText(Dungeons.name(dungeon) .. "  " .. Dungeons.rangeText(info))
        panel.dungeon:ClearAllPoints()
        panel.dungeon:SetPoint("LEFT", panel.header, "RIGHT", DS.space.m, 2)
    end
    panel.state.text:SetText(texts.state)
    DS:SetTextColor(panel.state.text, look.title)
    panel.state.dot:SetVertexColor(DS:Color(look.dot))
    panel.state.box:SetSurface({ look.dot, DS.alpha.tintFill })
    panel.state:SetWidth(math.ceil(panel.state.text:GetStringWidth() or 59) + 35)
    panel.count.text:SetText(string.format(L["%d of %d"], seek.found, seek.total))
    panel.count:ClearAllPoints()
    panel.count:SetPoint("TOPRIGHT", W.content, "TOPRIGHT", W.RIGHT_OFFSET, y + 1)
    panel.count:Show()
    panel.state:ClearAllPoints()
    panel.state:SetPoint("RIGHT", panel.count, "LEFT", -DS.space.s, 0)
    panel.state:Show()
    y = y - 36
    panel.line:SetText(texts.line)
    W.place(panel.line, W.PAD, y)
    panel.line:Show()
    y = y - 31

    local columns = W.placeColumns(math.min(#seek.places, #panel.cards), CARD_GAP)
    for i = #columns + 1, #panel.cards do
        panel.cards[i]:Hide()
        W.closeClassCard(panel.cards[i])
    end
    local extras, layout = extrasByName()
    local leavers = replacing and ns.Run.leavers() or {}
    local leftBy = replacing and leftByPlace(seek.places, leavers) or {}
    local wishRows = replacing and W.composition() and W.placeRows(W.composition(), false, true) or {}
    local function paintRow()
        -- The classes wished for each open place, by role in order.
        local wishesByRole = {}
        for _, free in ipairs(not replacing and ns.PartyCompose.freePlaces() or {}) do
            wishesByRole[free.role] = wishesByRole[free.role] or {}
            table.insert(wishesByRole[free.role], free.mask ~= 0 and ns.Compose.classesOf(free.mask) or {})
        end
        local anyStatus, rowHeight = false, {}
        for i, column in ipairs(columns) do
            local place = seek.places[i] or { role = W.SLOT_ROLES[i] }
            local card = panel.cards[i]
            card.sizeWidth = columns[#columns].width
            card.portraitSize = #columns > W.PLACES_PER_ROW and ns.DS.size.portraitCompact
                or ns.DS.size.portraitGroup
            card.role = place.role
            card.wishSlot = nil
            local cardHeight
            if replacing and not place.name then
                cardHeight = paintLeftPlace(card, wishRows[i] or {}, leftBy[i], column.width, seek.searching,
                    seek.neverFull)
            else
                W.closeClassCard(card)
                if place.name and place.invited then
                    cardHeight = paintInvited(card, place, column.width)
                elseif place.name then
                    cardHeight = paintFilled(card, place, extras, layout, column.width, dungeon)
                else
                    cardHeight = paintOpen(card, place, column.width, seek.kind == "joined" or seek.kind == "party",
                        table.remove(wishesByRole[place.role] or {}, 1))
                end
                Widgets.setEnabled(card, false)
                card:EnableMouse(false)
            end
            W.setMemberHover(card, place.name and not place.invited and not (replacing and not place.name)
                and { name = place.name, class = place.class, self = place.self } or nil)
            rowHeight[column.row] = math.max(rowHeight[column.row] or 0, cardHeight)
            anyStatus = anyStatus or card.status:IsShown() or card.levelPill:IsShown()
        end
        local rowTop, top = {}, 0
        for row = 0, #columns > 0 and columns[#columns].row or 0 do
            rowTop[row] = top
            top = top + (rowHeight[row] or 0) + W.SPACE.m
        end
        for i, column in ipairs(columns) do
            W.place(panel.cards[i], column.x, y - rowTop[column.row])
            panel.cards[i]:Show()
        end
        return math.max(0, top - W.SPACE.m), anyStatus
    end
    rowStatusRoom = true
    local height, anyStatus = paintRow()
    if not anyStatus then
        rowStatusRoom = false
        height = paintRow()
    end
    y = y - height - W.SPACE.l

    local nextRaid = W.nextRaid(seek)
    panel.next:SetShown(nextRaid ~= nil)
    if nextRaid then
        local nextBox = panel.next
        nextBox.dungeon = nextRaid
        nextBox.title:SetText(ns.Locale.upper(string.format(L["Next: %s · %d players"], Dungeons.name(nextRaid),
            ns.GroupSize.RAID.size)))
        nextBox:SetSize(W.CONTENT, NEXT_HEIGHT)
        W.place(nextBox, W.PAD, y)
        y = y - NEXT_HEIGHT - W.SPACE.l
    end

    panel.there:Hide()
    panel.quests:Hide()
    panel.progress:Hide()
    panel.left:Hide()
    if dungeon then
        local halves = W.columns(2, W.SPACE.l)
        if replacing then
            paintProgress(panel.progress, dungeon, halves[1].x, y, halves[1].width)
            paintLeft(panel.left, leavers, halves[2].x, y, halves[2].width)
        else
            paintThere(panel.there, dungeon, seek.places, extras, halves[1].x, y, halves[1].width)
            paintQuests(panel.quests, dungeon, halves[2].x, y, halves[2].width)
        end
        y = y - PANEL_HEIGHT - W.SPACE.l
    end
    return y
end
