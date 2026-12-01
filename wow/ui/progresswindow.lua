local _, ns = ...

local L = ns.L

-- The quick tracker: a small panel of its own (under the minimap at first;
-- drag to move it). Inside the dungeon of a run, while the main window is
-- closed: "In group", while not everyone is inside the group (each member's
-- class icon, green once inside, the player's gold; "2 of 5 inside the
-- dungeon" and Waypoint, which says the entrance in party chat), the bosses
-- in two columns (killed ticked, "!" where the player's quests need one)
-- and the player's quests (open ones with their objectives, then the ready
-- ones with where to turn them in). Outside, only the quests, when unfolded:
-- /fg progress or the window's "Quest progress" fold it out or in; it folds
-- out by itself when a group with quests forms. Inside it shows unless
-- folded in by hand. The header's chevron folds all of it in, a part's
-- title that part (db.trackerFold); inside, the quests start folded in.
local ProgressWindow = {}

local WIDTH = 300
local PAD = 15
local HEADER = 23
local BOSS_ROW = 20
local OBJECTIVE_ROW = 19
local ICON = 10
local MEMBER_ICON = 26
local SLOT_ICON = 30
local REFRESH = 2

local panel
local pools = {}

local function pool(kind, make)
    pools[kind] = pools[kind] or { list = {}, used = 0 }
    local p = pools[kind]
    p.used = p.used + 1
    local item = p.list[p.used]
    if not item then
        item = make()
        p.list[p.used] = item
    end
    return item
end

local function resetPools()
    for _, p in pairs(pools) do
        p.used = 0
    end
end

local function hideUnused()
    for _, p in pairs(pools) do
        for i = p.used + 1, #p.list do
            local item = p.list[i]
            if item.frame then
                item.frame:Hide()
            else
                item:Hide()
            end
        end
    end
end

-- Unfolded by hand or by a new group (true), folded in by hand (false), or
-- never set (nil).
local function unfolded()
    return ns.db and ns.db.progressExpanded
end

local function folds()
    ns.db.trackerFold = ns.db.trackerFold or {}
    return ns.db.trackerFold
end

local function place()
    panel:ClearAllPoints()
    local position = ns.db and ns.db.progressPosition
    if position then
        panel:SetPoint(position.point, UIParent, position.relativePoint, position.x, position.y)
    elseif Minimap then
        panel:SetPoint("TOP", Minimap, "BOTTOM", 0, -24)
    else
        panel:SetPoint("TOP", UIParent, "TOP", 0, -200)
    end
end

local function chevron(parent)
    local texture = parent:CreateTexture(nil, "ARTWORK")
    texture:SetSize(11, 11)
    texture:SetVertexColor(ns.DS:Color("goldMuted"))
    return texture
end

local function build()
    local DS = ns.DS
    panel = CreateFrame("Frame", "ForeverGroupsProgressFrame", UIParent)
    panel:SetSize(WIDTH, 40)
    panel:SetFrameStrata("MEDIUM")
    panel:SetClampedToScreen(true)
    panel:SetMovable(true)
    panel:EnableMouse(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", panel.StartMoving)
    panel:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relativePoint, x, y = self:GetPoint(1)
        ns.db.progressPosition = { point = point, relativePoint = relativePoint, x = x, y = y }
    end)
    place()
    panel.box = DS:Box(panel, "window", "border", "card")
    panel.box:SetFill("window", DS.alpha.trackerFill)
    panel.title = DS:Text(panel, "trackerTitle", L["Forever Groups"])
    panel.title:SetPoint("TOPLEFT", PAD + 16, -PAD - 1)
    panel.diamond = DS:Diamond(panel, 7)
    DS:BeforeTitle(panel.diamond, panel.title, 12.5)
    -- A cross that closes it for good (until /fg progress), the chevron that
    -- folds all of it in, and "In group" in a green pill.
    panel.close = CreateFrame("Button", nil, panel)
    panel.close:SetSize(20, 20)
    panel.close:SetPoint("TOPRIGHT", -PAD + 4, -PAD)
    panel.close.icon = panel.close:CreateTexture(nil, "ARTWORK")
    panel.close.icon:SetSize(10, 10)
    panel.close.icon:SetPoint("CENTER")
    panel.close.icon:SetTexture(DS.assets.close)
    panel.close.icon:SetVertexColor(DS:Color("goldMuted"))
    panel.close:SetScript("OnEnter", function(self)
        self.icon:SetVertexColor(DS:Color("gold"))
    end)
    panel.close:SetScript("OnLeave", function(self)
        self.icon:SetVertexColor(DS:Color("goldMuted"))
    end)
    panel.close:SetScript("OnClick", function()
        ProgressWindow.close()
    end)
    panel.fold = CreateFrame("Button", nil, panel)
    panel.fold:SetSize(20, 20)
    panel.fold:SetPoint("RIGHT", panel.close, "LEFT", 0, 0)
    panel.fold.icon = chevron(panel.fold)
    panel.fold.icon:SetPoint("CENTER")
    panel.fold:SetScript("OnClick", function()
        folds().all = not folds().all or nil
        ProgressWindow.refresh()
    end)
    panel.state = DS:CreatePill(panel, "", "success", nil, 20)
    panel.state.label:SetFontObject(DS:GetFont("smallBold"))
    DS:SetTextColor(panel.state.label, "successText")
    panel.state.dot = panel.state:CreateTexture(nil, "OVERLAY")
    panel.state.dot:SetTexture(DS.assets.circleMask)
    panel.state.dot:SetSize(7, 7)
    panel.state.dot:SetVertexColor(DS:Color("success"))
    panel.state.dot:SetPoint("LEFT", 9, 0)
    panel.state.label:ClearAllPoints()
    panel.state.label:SetPoint("LEFT", panel.state.dot, "RIGHT", 7, 0)
    panel.state:SetPoint("RIGHT", panel.fold, "LEFT", -4, 0)
    -- Under the header the main window's gold line, from edge to edge.
    panel.rule = DS:Divider(panel, "gold")
    panel.rule:SetPoint("TOPLEFT", 1, -PAD - HEADER - 8)
    panel.rule:SetPoint("TOPRIGHT", -1, -PAD - HEADER - 8)
    panel:Hide()
    if C_Timer and C_Timer.NewTicker then
        C_Timer.NewTicker(REFRESH, function()
            ProgressWindow.refresh()
        end)
    end
end

local function text(kind, style)
    return pool(kind, function()
        local fs = ns.DS:Text(panel, style, "")
        fs:SetJustifyH("LEFT")
        return fs
    end)
end

local function texture(kind, layer)
    return pool(kind, function()
        return panel:CreateTexture(nil, layer or "ARTWORK")
    end)
end

-- A line between two parts, from edge to edge.
local function divider(y)
    local line = texture("divider")
    line:SetHeight(1)
    line:SetColorTexture(ns.DS:Color("line", 1))
    line:ClearAllPoints()
    line:SetPoint("TOPLEFT", 1, y)
    line:SetPoint("TOPRIGHT", -1, y)
    line:Show()
end

-- A part's title line: "BOSSES" at the left, "3 of 8 killed" and a chevron
-- at the right; a click folds the part in or out (kept). foldedFirst:
-- folded in until the player unfolds it. Returns the next y and whether it
-- is folded in.
local function section(key, label, right, y, foldedFirst)
    local DS = ns.DS
    local item = pool("section", function()
        local button = CreateFrame("Button", nil, panel)
        button:SetHeight(19)
        button.label = DS:Text(button, "trackerLabel", "")
        button.label:SetPoint("LEFT", 0, 0)
        button.chevron = chevron(button)
        button.chevron:SetPoint("RIGHT", 0, 0)
        button.right = DS:Text(button, "trackerHint", "")
        button:SetScript("OnClick", function(self)
            if self.key then
                folds()[self.key] = not self.folded
                ProgressWindow.refresh()
            end
        end)
        return button
    end)
    item.label:SetText(string.upper(label))
    item.right:SetText(right or "")
    local folded = false
    if key then
        folded = folds()[key]
        if folded == nil then
            folded = foldedFirst == true
        end
    end
    item.key, item.folded = key, folded
    item.chevron:SetShown(key ~= nil)
    if key then
        item.chevron:SetTexture(DS.assets[folded and "chevronRight" or "chevronDown"])
    end
    item.right:ClearAllPoints()
    if key then
        item.right:SetPoint("RIGHT", item.chevron, "LEFT", -8, 0)
    else
        item.right:SetPoint("RIGHT", 0, 0)
    end
    item:ClearAllPoints()
    item:SetPoint("TOPLEFT", PAD, y)
    item:SetPoint("RIGHT", -PAD, 0)
    item:Show()
    return y - 19 - 10, folded
end

-- The party in the dungeon's places order: { name, unit, class, self }.
local function groupMembers()
    local list = {}
    for _, slot in ipairs(ns.GroupView.composition().slots) do
        if slot.name then
            list[#list + 1] = { name = slot.name, unit = slot.unit, class = slot.classToken,
                self = slot.name == ns.selfName or slot.unit == "player" }
        end
    end
    return list
end

local function layoutGroup(dungeon, members, inside, y)
    local DS = ns.DS
    y = section(nil, L["Group"], ns.Dungeons.name(dungeon), y)
    for i, member in ipairs(members) do
        local icon = pool("memberIcon", function()
            return DS:CreateClassIcon(panel, "WARRIOR", MEMBER_ICON)
        end)
        icon:SetClass(member.class or "WARRIOR")
        local ring = (member.self and "gold") or (inside[member.name] and "success") or "border"
        icon.ring:SetVertexColor(DS:Color(ring, 1))
        local inset = member.self and 2.5 or 1.5
        icon.icon:ClearAllPoints()
        icon.icon:SetPoint("TOPLEFT", inset, -inset)
        icon.icon:SetPoint("BOTTOMRIGHT", -inset, inset)
        icon:ClearAllPoints()
        icon:SetPoint("TOPLEFT", PAD + (i - 1) * (MEMBER_ICON + 7), y)
        icon:Show()
    end
    y = y - MEMBER_ICON - 10
    local count = 0
    for _ in pairs(inside) do
        count = count + 1
    end
    local line = text("groupInside", "trackerText")
    line:SetText(string.format(L["%d of %d inside the dungeon"], count, #members))
    line:ClearAllPoints()
    line:SetPoint("TOPLEFT", PAD, y - 6)
    line:Show()
    local button = pool("waypoint", function()
        local b = DS:CreateButton(panel, "Waypoint", "secondary", nil, DS.size.smallButton)
        b.label:SetFontObject(DS:GetFont("smallBold"))
        DS:SetTextColor(b.label, "gold")
        b:Fit()
        b:SetScript("OnClick", function(self)
            ns.Entrances.shareWithParty(self.dungeon)
        end)
        DS:Tooltip(b, "Waypoint", "Says the entrance in party chat, for those not inside yet.")
        return b
    end)
    button.dungeon = dungeon
    button:ClearAllPoints()
    button:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, y)
    button:Show()
    return y - 24 - 11
end

-- One of the five places while searching: the player and those found as
-- their class icon (the player's ring gold, an invited one dimmed with the
-- invite's time left), an open place as its role, dimmed.
local function paintSlot(cell, spot)
    local DS = ns.DS
    cell.icon:SetShown(spot.name ~= nil)
    cell.role:SetShown(spot.name == nil)
    cell.box:SetSurface(spot.name and "none" or "slot")
    local label = ""
    if spot.name then
        cell.icon:SetClass(spot.class or "WARRIOR")
        if spot.self then
            cell.icon.ring:SetVertexColor(DS:Color("gold", 1))
            label = L["You"]
        end
        cell.icon:SetAlpha(spot.invited and DS.alpha.lockedText or 1)
        if spot.invited then
            for _, invite in ipairs(ns.Filler.invites()) do
                if invite.name == spot.name and invite.left then
                    label = ns.Widgets.formatTime(invite.left)
                end
            end
        end
    else
        ns.Widgets.setRoleIcon(cell.role, spot.role)
    end
    cell.label:SetText(label)
end

-- While searching, or in a group outside the dungeon: what the window's
-- group panel says (its title and line, the state in the header), the five
-- places, how many look for the dungeons now, Open window and Stop.
local function layoutQueue(seek, texts, y)
    local DS = ns.DS
    y = section(nil, texts.title, seek.dungeon and ns.Dungeons.name(seek.dungeon) or "", y)
    local inner = WIDTH - 2 * PAD
    local gap = 8
    local width = (inner - gap * 4) / 5
    for i, spot in ipairs(seek.places or {}) do
        local cell = pool("queueSlot", function()
            local frame = CreateFrame("Frame", nil, panel)
            local c = { frame = frame }
            c.box = DS:Box(frame, "slot", "none", "large")
            c.icon = DS:CreateClassIcon(frame, "WARRIOR", SLOT_ICON)
            c.icon:SetPoint("CENTER", frame, "TOP", 0, -SLOT_ICON / 2 - 4)
            c.role = frame:CreateTexture(nil, "ARTWORK")
            c.role:SetSize(20, 20)
            c.role:SetAlpha(DS.alpha.lockedText)
            c.role:SetPoint("CENTER", c.icon, "CENTER")
            c.label = DS:Text(frame, "trackerHint", "")
            c.label:SetJustifyH("CENTER")
            c.label:SetPoint("TOP", c.icon, "BOTTOM", 0, -2)
            return c
        end)
        cell.frame:SetSize(width, SLOT_ICON + 8)
        cell.frame:ClearAllPoints()
        cell.frame:SetPoint("TOPLEFT", PAD + (i - 1) * (width + gap), y)
        cell.label:SetWidth(width + gap)
        paintSlot(cell, spot)
        cell.frame:Show()
    end
    y = y - SLOT_ICON - 8 - 19
    local line = text("queueLine", "trackerHint")
    line:SetWordWrap(true)
    line:SetWidth(inner)
    line:SetText(texts.line)
    DS:SetTextColor(line, "textMuted")
    line:ClearAllPoints()
    line:SetPoint("TOPLEFT", PAD, y)
    line:Show()
    local height = line:GetStringHeight()
    y = y - math.max(16, (type(height) == "number" and height or 0)) - 11
    -- Who is looking for the player's dungeons now, while searching.
    local entry = ns.engine and ns.engine.myEntry
    if entry then
        local wanted = {}
        for _, id in ipairs(entry.dungeons or {}) do
            wanted[id] = true
        end
        local counts = ns.QueueWindow.lookingCounts(wanted) or {}
        local label = text("lookingLabel", "trackerLabel")
        label:SetText(string.upper(L["Looking now"]))
        label:ClearAllPoints()
        label:SetPoint("TOPLEFT", PAD, y - 2)
        label:Show()
        local x = -PAD
        for i = 3, 1, -1 do
            local role = ns.Widgets.ROLES[i]
            local number = text("lookingCount", "smallBold")
            number:SetText(tostring(counts[role] or 0))
            number:SetJustifyH("RIGHT")
            number:ClearAllPoints()
            number:SetPoint("TOPRIGHT", panel, "TOPRIGHT", x, y - 2)
            number:Show()
            local icon = texture("lookingIcon", "OVERLAY")
            icon:SetSize(16, 16)
            ns.Widgets.setRoleIcon(icon, role)
            icon:ClearAllPoints()
            icon:SetPoint("RIGHT", number, "LEFT", -4, 0)
            icon:Show()
            x = x - 44
        end
        y = y - 23
    end
    -- Open the window, and Stop while the search goes on.
    local searching = entry ~= nil or ns.Filler.isActive()
    local open = pool("openButton", function()
        local b = DS:CreateButton(panel, "Open window", "secondary", nil, DS.size.smallButton)
        b.label:SetFontObject(DS:GetFont("smallBold"))
        DS:SetTextColor(b.label, "gold")
        b:Fit()
        b:SetScript("OnClick", function()
            ns.Window.show()
        end)
        return b
    end)
    open:ClearAllPoints()
    open:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, y - 4)
    open:Show()
    if searching then
        local stop = pool("stopButton", function()
            local b = DS:CreateButton(panel, "Stop", "secondary", nil, DS.size.smallButton)
            b.label:SetFontObject(DS:GetFont("smallBold"))
            DS:SetTextColor(b.label, "gold")
            b:Fit()
            b:SetScript("OnClick", function()
                ns.Window.stopDungeonSearch()
            end)
            return b
        end)
        stop:ClearAllPoints()
        stop:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, y - 4)
        stop:Show()
        open:ClearAllPoints()
        open:SetPoint("RIGHT", stop, "LEFT", -DS.space.m, 0)
    end
    return y - 4 - 26 - 8
end

-- The player's own quests for the dungeon, by the boss they ask for.
local function questsByBoss(dungeon)
    local byBoss = {}
    for questId in pairs(ns.QuestShare.mineFor(dungeon)) do
        for _, name in ipairs(ns.DungeonBosses.forQuest(questId)) do
            byBoss[name] = true
        end
    end
    return byBoss
end

local function layoutBosses(dungeon, y)
    local DS = ns.DS
    local main, killed = {}, 0
    for _, boss in ipairs(ns.Run.bosses(dungeon)) do
        if not boss.small then
            main[#main + 1] = boss
            killed = killed + (boss.killed and 1 or 0)
        end
    end
    if #main == 0 then
        return y
    end
    local folded
    y, folded = section("bosses", L["Bosses"], string.format(L["%d of %d killed"], killed, #main), y)
    if folded then
        return y
    end
    local inner = WIDTH - 2 * PAD
    local gap = 4
    local width = (inner - gap * (#main - 1)) / #main
    for i, boss in ipairs(main) do
        local bar = texture("segment")
        bar:SetSize(width, 4)
        bar:SetColorTexture(DS:Color(boss.killed and "success" or "textDim", boss.killed and 1 or DS.alpha.emptyBar))
        bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT", PAD + (i - 1) * (width + gap), y)
        bar:Show()
    end
    y = y - 4 - 10
    -- Two columns, in the dungeon's order row by row.
    local quests = questsByBoss(dungeon)
    local column = (inner - 11) / 2
    for i, boss in ipairs(main) do
        local x = PAD + ((i - 1) % 2) * (column + 11)
        local rowY = y - math.floor((i - 1) / 2) * BOSS_ROW
        local icon = texture("bossIcon", "OVERLAY")
        icon:SetSize(ICON, ICON)
        icon:SetTexture(DS.assets[boss.killed and "checkMark" or "circleRing"])
        icon:SetVertexColor(DS:Color(boss.killed and "success" or "textMuted", 1))
        icon:ClearAllPoints()
        icon:SetPoint("TOPLEFT", x, rowY - (BOSS_ROW - ICON) / 2)
        icon:Show()
        local quest = quests[boss.name] and not boss.killed
        local name = text("bossName", "trackerText")
        name:SetText(boss.name)
        DS:SetTextColor(name, boss.killed and "textDim" or "text")
        name:SetWidth(column - ICON - 8 - (quest and 11 or 0))
        name:SetWordWrap(false)
        name:ClearAllPoints()
        name:SetPoint("LEFT", icon, "RIGHT", 7, 0)
        name:Show()
        local strike = texture("strike", "OVERLAY")
        strike:SetShown(boss.killed)
        if boss.killed then
            strike:SetColorTexture(DS:Color("textDim", 1))
            strike:SetHeight(1)
            strike:SetWidth(math.min(name:GetWidth() or 100, name:GetStringWidth() or 100))
            strike:ClearAllPoints()
            strike:SetPoint("LEFT", name, "LEFT", 0, 0)
        end
        if quest then
            -- One of the player's quests needs this boss.
            local mark = texture("bossQuest", "OVERLAY")
            mark:SetSize(DS.size.questMark, DS.size.questMark)
            DS:SetQuestMark(mark, "get")
            mark:ClearAllPoints()
            mark:SetPoint("LEFT", icon, "LEFT", column - 10, 0)
            mark:Show()
        end
    end
    return y - math.ceil(#main / 2) * BOSS_ROW - 8
end

-- The quest's objectives in WoW's own words: { text, done, total, finished }.
local function objectivesOf(questId)
    local list = {}
    for _, objective in ipairs(ns.QuestGroup.objectives(questId)) do
        if type(objective.text) == "string" then
            local fine, words = pcall(function()
                return (objective.text:gsub("^%d+/%d+%s*", ""):gsub(":%s*%d+/%d+$", ""))
            end)
            if fine and words ~= "" then
                list[#list + 1] = { text = words, done = tonumber(objective.numFulfilled),
                    total = tonumber(objective.numRequired), finished = objective.finished == true }
            end
        end
    end
    return list
end

-- "Turn in at Nalpak, The Barrens"; nil when the NPC isn't known.
local function turnInOf(questId)
    local quest = ns.DungeonQuests.quest(questId)
    if not (quest and quest.turnin) then
        return nil
    end
    local where = quest.turnin
    if quest.turninMap and C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, quest.turninMap)
        if ok and type(info) == "table" and type(info.name) == "string" then
            where = where .. ", " .. info.name
        end
    end
    return string.format(L["Turn in at %s"], where)
end

-- "A, B and C".
local function namesText(names)
    if #names <= 1 then
        return names[1] or ""
    end
    return table.concat(names, ", ", 1, #names - 1) .. " " .. L["and"] .. " " .. names[#names]
end

local function layoutQuests(rows, without, y, withBosses)
    local DS = ns.DS
    local inner = WIDTH - 2 * PAD
    local open, ready = {}, {}
    -- Only the player's own quests still in the log: one turned in (or
    -- dropped) since the group formed is gone, not ready.
    for _, row in ipairs(rows) do
        local mine = row.players[1] and row.players[1].progress
        if mine and not mine.turnedIn then
            if mine.complete then
                ready[#ready + 1] = row
            else
                open[#open + 1] = row
            end
        end
    end
    local folded
    y, folded = section(withBosses and "questsInside" or "quests", L["Quests"],
        string.format(L["%d active  ·  %d ready"], #open, #ready), y, withBosses)
    if folded then
        return y
    end
    local markRoom = DS.size.questMark + 7
    for _, row in ipairs(open) do
        local mark = texture("questMark", "ARTWORK")
        mark:SetSize(DS.size.questMark, DS.size.questMark)
        DS:SetQuestMark(mark, "log")
        mark:ClearAllPoints()
        mark:SetPoint("TOPLEFT", PAD, y - 1)
        mark:Show()
        local title = text("questTitle", "trackerName")
        title:SetText(row.title)
        DS:SetTextColor(title, "gold")
        title:SetWidth(inner - markRoom)
        title:SetWordWrap(false)
        title:ClearAllPoints()
        title:SetPoint("TOPLEFT", PAD + markRoom, y)
        title:Show()
        y = y - 20
        for _, objective in ipairs(objectivesOf(row.id)) do
            local bullet = pool("bullet", function()
                return DS:Diamond(panel, 6)
            end)
            bullet:ClearAllPoints()
            bullet:SetPoint("TOPLEFT", PAD + 2, y - 7)
            bullet:Show()
            local line = text("objective", "trackerText")
            line:SetText(objective.text)
            DS:SetTextColor(line, objective.finished and "textDim" or "text")
            line:SetWidth(inner - 16 - 44)
            line:SetWordWrap(false)
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", PAD + 16, y)
            line:Show()
            local count = text("objectiveCount", "smallBold")
            count:SetJustifyH("RIGHT")
            count:SetText(objective.total and ((objective.done or 0) .. "/" .. objective.total) or "")
            DS:SetTextColor(count, objective.finished and "successText" or "text")
            count:ClearAllPoints()
            count:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, y - 1)
            count:Show()
            y = y - OBJECTIVE_ROW
        end
        local bosses = ns.DungeonBosses.forQuest(row.id)
        if #bosses > 0 then
            local hint = text("questHint", "trackerHint")
            hint:SetText(string.format(L["From %s"], table.concat(bosses, ", ")))
            DS:SetTextColor(hint, "textMuted")
            hint:SetWidth(inner - 16)
            hint:SetWordWrap(false)
            hint:ClearAllPoints()
            hint:SetPoint("TOPLEFT", PAD + 16, y)
            hint:Show()
            y = y - 16
        end
        y = y - 8
    end
    if #ready > 0 then
        local label = text("readyLabel", "trackerLabel")
        label:SetText(string.upper(L["Ready to turn in"]))
        DS:SetTextColor(label, "successText")
        label:ClearAllPoints()
        label:SetPoint("TOPLEFT", PAD, y)
        label:Show()
        y = y - 23
        for _, row in ipairs(ready) do
            local check = texture("readyCheck", "OVERLAY")
            check:SetVertexColor(1, 1, 1, 1)
            check:SetSize(DS.size.questMark, DS.size.questMark)
            DS:SetQuestMark(check, "complete")
            check:ClearAllPoints()
            check:SetPoint("TOPLEFT", PAD + 2, y - 1)
            check:Show()
            local title = text("readyTitle", "trackerName")
            title:SetText(row.title)
            DS:SetTextColor(title, "successText")
            title:SetWidth(inner - 23)
            title:SetWordWrap(false)
            title:ClearAllPoints()
            title:SetPoint("TOPLEFT", PAD + 23, y)
            title:Show()
            y = y - 19
            local turnIn = turnInOf(row.id)
            if turnIn then
                local line = text("readyTurnIn", "trackerHint")
                line:SetText(turnIn)
                DS:SetTextColor(line, "textMuted")
                line:SetWidth(inner - 23)
                line:SetWordWrap(false)
                line:ClearAllPoints()
                line:SetPoint("TOPLEFT", PAD + 23, y)
                line:Show()
                y = y - 16
            end
            y = y - 7
        end
    end
    if #without > 0 then
        local note = text("without", "trackerHint")
        note:SetWordWrap(true)
        note:SetWidth(inner)
        local key = #without == 1 and "%s doesn't use Forever Groups, so their progress isn't shown."
            or "%s don't use Forever Groups, so their progress isn't shown."
        note:SetText(string.format(L[key], namesText(without)))
        DS:SetTextColor(note, "textDim")
        note:ClearAllPoints()
        note:SetPoint("TOPLEFT", PAD, y - 2)
        note:Show()
        local height = note:GetStringHeight()
        y = y - 2 - math.max(16, (type(height) == "number" and height or 0) + 4)
    end
    return y
end

-- Inside the dungeon of the run (its id), or nil.
local function runDungeon()
    local run = ns.Run.current()
    return run and ns.Run.isInside() and run.dungeon or nil
end

-- What the tracker follows now: the dungeon run, else the group, else the
-- search. Its cross closes it for that one only; the next brings it back.
local function scope()
    local run = ns.Run.current()
    if run then
        return "run " .. tostring(run.dungeon) .. " " .. tostring(run.startedAt)
    end
    local context = ns.charDb and ns.charDb.groupContext
    if context and context.dungeon then
        return "group " .. tostring(context.dungeon) .. " " .. tostring(context.startedAt)
    end
    local entry = ns.engine and ns.engine.myEntry
    return entry and ("search " .. tostring(entry.joinedAt)) or "none"
end

local function windowOpen()
    local frame = ns.WindowParts and ns.WindowParts.frame
    return frame ~= nil and frame:IsShown() == true
end

-- Who of the party is inside the dungeon, by name.
local function insideOf(dungeon, members)
    local inside = {}
    for _, member in ipairs(members) do
        local where = member.self and (ns.Run.isInside() and "in")
            or ns.GroupPlaces.of(member.name, member.unit, dungeon)
        if where == "in" then
            inside[member.name] = true
        end
    end
    return inside
end

function ProgressWindow.refresh()
    if not ns.db then
        return
    end
    if not panel then
        build()
    end
    local dungeon = runDungeon()
    local rows, without = ns.QuestGroup.trackerRows()
    -- Inside, the main window says it all while open; outside, the search or
    -- the group (the window's group panel in small), and the quests when
    -- unfolded, as they did before the tracker.
    local off = ns.db.trackerOff == scope()
    local trackInside = dungeon ~= nil and not windowOpen() and not off
    local seek = dungeon == nil and not windowOpen() and not off and ns.SeekStatus.current() or nil
    -- Not for any party the player is in: only while its leader searches.
    if seek and (not ns.WindowParts.groupPanelKinds()[seek.kind] or (seek.kind == "party" and not seek.queued)) then
        seek = nil
    end
    local mine = 0
    for _, row in ipairs(rows) do
        local progress = row.players[1] and row.players[1].progress
        if progress and not progress.turnedIn then
            mine = mine + 1
        end
    end
    local showQuests = mine > 0 and not off
        and (trackInside or seek ~= nil or (dungeon == nil and unfolded() == true))
    if not trackInside and not seek and not showQuests then
        panel:Hide()
        return
    end
    resetPools()
    local DS = ns.DS
    local all = folds().all == true
    panel.fold.icon:SetTexture(DS.assets[all and "chevronRight" or "chevronDown"])
    -- The header's state: the search's (gold, green once complete, red when
    -- players left), else "In group".
    local texts = seek and ns.WindowParts.groupPanelTexts(seek, ns.engine and ns.engine.myEntry
        and ns.engine.myEntry.joinedAt)
    local look = DS.statusLooks[texts and texts.look or "success"]
    panel.state:SetStyle(look.dot)
    DS:SetTextColor(panel.state.label, look.title)
    panel.state.dot:SetVertexColor(DS:Color(look.dot))
    panel.state:SetText(texts and texts.state or L["In group"])
    panel.state:SetShown(texts ~= nil or ns.Party.inGroup())
    panel.state:SetWidth(math.ceil(panel.state.label:GetStringWidth() or 50) + 30)
    panel.rule:SetShown(not all)
    local y = -PAD - HEADER - 8
    if not all then
        y = y - 15
        local parts = 0
        local function nextPart()
            if parts > 0 then
                divider(y + 7)
                y = y - 8
            end
            parts = parts + 1
        end
        if trackInside then
            local members = groupMembers()
            local inside = insideOf(dungeon, members)
            local count = 0
            for _ in pairs(inside) do
                count = count + 1
            end
            -- Who is not inside yet; gone once everyone is.
            if count < #members then
                nextPart()
                y = layoutGroup(dungeon, members, inside, y)
            end
            nextPart()
            y = layoutBosses(dungeon, y)
        end
        if seek then
            nextPart()
            y = layoutQueue(seek, texts, y)
        end
        if showQuests then
            nextPart()
            y = layoutQuests(rows, without, y, trackInside or seek ~= nil)
        end
    end
    hideUnused()
    panel:SetHeight(-y + (all and 7 or 4))
    panel:Show()
end

-- auto: a new group opened it, not the player; then nothing is said, and
-- a tracker closed with its cross stays closed.
function ProgressWindow.show(auto)
    if ns.db then
        if not auto then
            ns.db.trackerOff = nil
        end
        ns.db.progressExpanded = true
    end
    ProgressWindow.refresh()
    if auto or ProgressWindow.isShown() then
        return
    end
    -- Asked for but nothing shows: say why.
    if windowOpen() and (runDungeon() or ns.SeekStatus.current()) then
        ns.Log.info("The quick tracker shows when the main window is closed.")
    else
        ns.Log.info("Nothing to track right now: the quick tracker shows while you search for a group, in a group "
            .. "and in a dungeon.")
    end
end

-- The quests outside a dungeon fold in (a group's quests are over); the
-- tracker inside a dungeon or while searching stays.
function ProgressWindow.hide()
    if ns.db then
        ns.db.progressExpanded = false
    end
    ProgressWindow.refresh()
end

-- The cross: closed for this run (or group, or search) until /fg progress
-- (or the window's Quest progress) shows it again; the next one shows it.
function ProgressWindow.close()
    if ns.db then
        ns.db.trackerOff = scope()
    end
    ProgressWindow.refresh()
    ns.Log.info("Quick tracker closed for this run. /fg progress shows it again.")
end

-- /fg progress and the window's Quest progress: off as the cross does
-- (without saying so), or on again.
function ProgressWindow.toggle()
    if ProgressWindow.isShown() then
        if ns.db then
            ns.db.trackerOff = scope()
            ns.db.progressExpanded = false
        end
        ProgressWindow.refresh()
    else
        ProgressWindow.show()
    end
end

function ProgressWindow.isShown()
    return panel ~= nil and panel:IsShown() == true
end

function ProgressWindow.panel()
    return panel
end

ns.ProgressWindow = ProgressWindow
return ProgressWindow
