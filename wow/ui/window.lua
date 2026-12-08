local _, ns = ...

local W = ns.WindowParts
local Widgets = ns.Widgets
local Party = ns.Party
local ui = W.ui
local L = ns.L

-- The main window: the connection in the title bar, three tabs (Dungeons,
-- Quests, Battlegrounds), and one screen per tab that stays the same while
-- choosing, searching and in a group: the roles, what the queue or group is
-- doing with the group's places, and the list to tick (or, in a group, its
-- actions). Its parts live in wow/ui/window/ (shared, card, setup, compose,
-- levels, quests, battlegrounds, tabs); this file puts them together.
local Window = {}

function Window.selectedBattlegroundIds()
    if not ns.charDb then
        return {}
    end
    return W.tickedBattlegroundIds()
end

function Window.selectedDungeonIds()
    if not ns.charDb then
        return {}
    end
    return W.selectedVisibleIds()
end

-- The footer's dungeons as tags with their short names (RFC, DM), right
-- to left from the footer's tags frame; past MAX_TAGS the rest as "+2".
-- Returns whether any shows.
local MAX_TAGS, TAG_GAP = 5, 4
local function paintFooterTags(ids)
    local tags = ui.footerTags
    local texts = {}
    for i, id in ipairs(ids) do
        if i > MAX_TAGS then
            texts[#texts + 1] = "+" .. (#ids - MAX_TAGS)
            break
        end
        local dungeon = ns.Dungeons.get(id)
        texts[#texts + 1] = dungeon and dungeon.short or tostring(id)
    end
    local width = 0
    for i = 1, math.max(#texts, #tags.pills) do
        local pill = tags.pills[i]
        if texts[i] then
            if not pill then
                pill = ns.DS:CreateTag(tags, "", "goldMuted", ns.DS.size.pillHeight)
                tags.pills[i] = pill
            end
            pill:SetText(texts[i])
            pill:ClearAllPoints()
            pill:SetPoint("LEFT", tags, "LEFT", width, 0)
            pill:Show()
            width = width + (pill:GetWidth() or 0) + TAG_GAP
        elseif pill then
            pill:Hide()
        end
    end
    tags:SetWidth(math.max(1, width - TAG_GAP))
    return #texts > 0
end

-- The middle column's content ends at y; the footer's buttons line up
-- from the right: the main button, then whichever others show, and the
-- summary left of them.
function W.fitHeight(y)
    W.scroll:SetContentHeight(-y + W.SPACE.xl)
    local previous
    for _, button in ipairs({ ui.join, ui.leaveRaid, ui.readyCheck, ui.nextDungeon, ui.endRun, ui.fill, ui.takeLead,
        ui.delist }) do
        if button:IsShown() then
            button:ClearAllPoints()
            if previous then
                button:SetPoint("RIGHT", previous, "LEFT", -W.SPACE.m, 0)
            else
                button:SetPoint("RIGHT", W.frame.footer, "RIGHT", -ns.DS.space.xxl, 2)
            end
            previous = button
        end
    end
    local tags = ui.footerTags
    tags:ClearAllPoints()
    if previous then
        tags:SetPoint("BOTTOMRIGHT", previous, "LEFT", -ns.DS.space.xl, 0)
    else
        tags:SetPoint("BOTTOMRIGHT", W.frame.footer, "RIGHT", -ns.DS.space.xxl, 2)
    end
    local shown = paintFooterTags(ui.joinSummary:IsShown() and ui.footerDungeons or {})
    ui.joinSummary:ClearAllPoints()
    ui.joinSummary:SetPoint("RIGHT", tags, shown and "LEFT" or "RIGHT", shown and -ns.DS.space.m or 0, 0)
    local hint = (ui.hint:GetText() or "") ~= ""
    ui.ready:SetShown(ui.ready:IsShown() and not hint)
end

local function dungeonSummary()
    local parts = { Widgets.describeRoles(W.selectedRoles()) }
    if ns.Playstyle.mine() ~= ns.Playstyles.ANY then
        parts[#parts + 1] = ns.Playstyle.word(ns.Playstyle.mine())
    end
    parts[#parts + 1] = W.leadWord("dungeons")
    return table.concat(parts, "  ·  ")
end

-- The footer's summary with its first part (the roles) in gold.
function W.goldRoles(summary)
    local first, rest = string.match(summary, "^(.-)(  ·  .*)$")
    if not first then
        return summary ~= "" and ns.DS:Colored("gold", summary) or summary
    elseif first == "" then
        return summary
    end
    return ns.DS:Colored("gold", first) .. rest
end

-- Under the summary while searching: "Searching · 0:42 · joining X's
-- group" or "forming a new group (4/5)", green with a dot.
-- Not searching, the group Forever Groups follows: "Group complete · 5/5 ·
-- ready to go", or in a group someone else fills "In a group · 3/5 · the
-- leader completes it".
function W.paintSearchLine(entry, view)
    local seek = ns.SeekStatus.current()
    local group = not entry and seek and ((view and (seek.kind == "complete" or seek.kind == "joined"
        or seek.kind == "replacing")) or seek.kind == "party") and seek or nil
    local shown = (entry or group) and (ui.hint:GetText() or "") == ""
    ui.searchLine:SetShown(shown and true or false)
    ui.searchDot:SetShown(shown and true or false)
    if not shown then
        return
    end
    local DS = ns.DS
    local left = group and group.kind == "replacing"
    ui.searchDot:SetVertexColor(DS:Color(left and "danger" or "success"))
    DS:SetTextColor(ui.searchLine, left and "dangerText" or "successText")
    if left then
        -- "3 open  ·  healer, 2 DPS  ·  run in progress"
        local open = ns.GroupView.composition().open
        local roles = {}
        for _, role in ipairs({ "T", "H", "D" }) do
            local _, count = string.gsub(open, role, role)
            if count > 0 then
                roles[#roles + 1] = (count > 1 and (count .. " ") or "") .. Widgets.roleName(role)
            end
        end
        local parts = { string.format(L["%d open"], #open), table.concat(roles, ", ") }
        local run = ns.Run.current()
        if run and run.dungeon == group.dungeon then
            parts[#parts + 1] = L["run in progress"]
        end
        ui.searchLine:SetText(table.concat(parts, "  ·  "))
        return
    end
    if not entry and group.kind == "party" then
        local status = group.queued and ns.Status.current("dungeons")
        ui.searchLine:SetText(status and status.text
            or (L["In a party"] .. "  ·  " .. string.format("%d/%d", group.found, group.total)))
        return
    end
    if not entry then
        local complete = group.kind == "complete"
        ui.searchLine:SetText(table.concat({ L[complete and "Group complete" or "In a group"],
            string.format("%d/%d", group.found, group.total),
            L[complete and "ready to go" or "the leader completes it"] }, "  ·  "))
        return
    end
    local parts = { L["Searching"], Widgets.formatTime(GetServerTime() - entry.joinedAt) }
    if seek and seek.kind == "joining" then
        parts[#parts + 1] = string.format(L["joining %s's group"], seek.leader)
    elseif seek and seek.kind == "replacing" then
        parts[#parts + 1] = string.format(L["finding replacements (%d/%d)"], seek.found, seek.total)
    elseif seek then
        parts[#parts + 1] = string.format(L["forming a new group (%d/%d)"], seek.found, seek.total)
    end
    ui.searchLine:SetText(table.concat(parts, "  ·  "))
end

-- End run beside the main button while a followed run goes on.
local function fitJoin(ending)
    ui.endRun:SetShown(ending)
end

-- The middle of the Dungeons tab while it shows no group panel: the status
-- with its places, the class choices, the level limit, the group's actions
-- and the dungeon list, as the state calls for. o: { listed, lockedSearch,
-- complete, busy, canLead, searching, open }. Returns the new y.
local function layoutMiddle(y, state, o)
    -- Leading, the class choices stay in sight while searching, locked.
    local composing = (o.listed or o.lockedSearch) and ns.PartyCompose.isBuilder()
    -- Composing, "Your party" with its places says it all: no status above.
    if o.complete or composing or (o.lockedSearch and state == "solo") then
        W.hideStatus()
    else
        y = W.layoutStatus(y, "dungeons", state, { places = not composing,
            roleInfo = state == "leader" and not o.searching, chooseReplacements = o.open ~= "",
            rightRoom = nil })
    end
    if composing then
        y = W.layoutCompose(y, o.lockedSearch)
    else
        W.hideCompose()
    end
    -- While composing the limit sits on the party's title line.
    if o.canLead and not o.busy and not composing then
        y = W.layoutLevels(y, "dungeons", W.selectedVisibleIds())
    elseif not composing then
        W.hideLevels()
    end
    if o.complete or o.lockedSearch then
        W.hideActions()
    else
        y = W.layoutActions(y)
    end
    if o.listed or o.lockedSearch or o.complete then
        y = W.layoutDungeonList(y - 11, o.lockedSearch or o.complete)
    else
        W.hideDungeonList()
        if o.searching and o.canLead then
            W.layoutLookingAfterStatus("dungeons")
        else
            W.hideHeaderLooking()
        end
    end
    return y
end

-- The Dungeons tab from y down; returns the new y. The roles (locked while
-- searching: Stop to change them), the queue's or group's status with its
-- places, the class choices while choosing, the level limit, then the
-- dungeons to tick while choosing, or the group's actions once Forever
-- Groups follows a group.
local function refreshDungeonsTab(y, state)
    local engine = ns.engine
    local entry = engine and engine.myEntry
    local searching = entry ~= nil or ns.Filler.isActive()
    local canLead = state == "solo" or state == "leader"
    if W.pickingNext and (state ~= "leader" or searching or ns.GroupView.isTracking()) then
        W.pickingNext = nil
    end
    local composition = ns.GroupView.composition()
    local full = state ~= "solo" and #composition.members >= 5 and not W.raidChoice() and not W.pickingNext
    -- In a run Forever Groups follows, an open place calls for a
    -- replacement, not for ticking dungeons.
    local following = ns.GroupView.isActive()
    local listed = canLead and not full and not following and not searching
    local locked = W.locked("dungeons")
    local open = following and state == "leader" and not searching and composition.open or ""
    -- In a formed group nothing is chosen: the choices make way. While
    -- searching alone or as leader they stay, locked until Stop, with the
    -- dungeon list; what goes on is in Who is looking and the footer.
    local busy = full or following
    -- Searching alone or as leader, also for a group already followed (its
    -- open places): the choices stay, locked; Who is looking says the rest.
    local lockedSearch = searching and canLead and not full
    local view = ns.GroupView.status()
    local complete = view ~= nil and view.complete == true and not searching
    -- Finding the best match, forming a new group or the group complete: the
    -- middle shows the group (W.layoutGroupPanel) in place of the status,
    -- the class choices and the dungeon list.
    local seek = ns.SeekStatus.current()
    local panel = seek and W.groupPanelKinds()[seek.kind] and seek or nil
    -- In a complete group or a run the choices stay in sight, locked; so
    -- they do for a member of any party.
    local member = state == "member"
    if canLead or busy or member then
        W.refreshRoles(locked or busy or member)
        y = W.layoutChoices(y, true, busy or member)
    else
        W.hideChoices()
        y = y - 10
    end
    if panel then
        W.hideStatus()
        W.hideCompose()
        W.hideLevels()
        W.hideActions()
        W.hideDungeonList()
        W.hideHeaderLooking()
        y = W.layoutGroupPanel(y, panel, entry and entry.joinedAt)
    else
        W.hideGroupPanel()
        y = layoutMiddle(y, state, { listed = listed, lockedSearch = lockedSearch, complete = complete,
            busy = busy, canLead = canLead, searching = searching, open = open })
    end

    local replace = open ~= ""
    fitJoin((following or complete) and not searching)
    ui.nextDungeon:SetShown((following or complete) and not searching and state == "leader")
    ui.join:SetText(L[searching and "Stop searching" or not engine and "Connecting..."
        or (replace and (#open > 1 and "Find replacements" or "Find replacement"))
        or (W.goesAsItIs() and "Go")
        or (W.leads("dungeons") and "Create group" or "Find group")])
    ui.join:SetQuiet(searching)
    ui.join:SetShown(searching or listed or replace)
    local ready = searching or replace or (W.selectedRoles() ~= nil and #W.selectedVisibleIds() > 0)
    local summary
    if searching and entry then
        local styles = entry.playstyle and entry.playstyle ~= ns.Playstyles.ANY
            and ns.Playstyle.describe({ entry.playstyle, unpack(ns.Playstyles.partners(entry.playstyle)) },
                " " .. L["or"] .. " ")
        local leading = state == "leader" or entry.lead
        summary = W.searchSummary(entry.members[1].roles,
            { styles or nil,
                L[leading and "Leading" or "Joining"] })
    elseif panel and panel.kind == "party" then
        summary = W.searchSummary(W.selectedRoles(), { L["In a party"] })
    elseif complete or replace or (panel and panel.kind == "joined") then
        summary = W.searchSummary(W.selectedRoles(), { L[state == "leader" and "Leading" or "Joining"] })
    elseif listed and ready then
        summary = dungeonSummary()
    end
    ui.joinSummary:SetText(W.goldRoles(summary or ""))
    ui.joinSummary:SetShown(summary ~= nil)
    ui.footerDungeons = (searching and entry and entry.dungeons) or W.selectedVisibleIds()
    W.paintSearchLine(searching and entry, view)
    Widgets.setEnabled(ui.join, engine ~= nil and ready)
    -- WoW can't take an invite back: after Stop, whoever still accepts one
    -- joins the party.
    local stillOpen = not searching and ui.join:IsShown() and ns.Invites.held("filler") or 0
    local noHint = (ui.hint:GetText() or "") == ""
    local DS = ns.DS
    local needing = listed and ready and not searching and #ns.QueueWindow.groupsNeedingMe(
        ns.QueueWindow.wantedDungeons()) or 0
    DS:SetTextColor(ui.ready, "textMuted")
    if stillOpen > 0 then
        ui.ready:SetText(string.format(
            L["Invites still open in WoW: %d. They can't be taken back; whoever accepts joins your party."], stillOpen))
    elseif needing > 0 then
        ui.ready:SetText(ns.Locale.count(needing, "%d group in your selection needs you",
            "%d groups in your selection need you"))
        DS:SetTextColor(ui.ready, "goldSoft")
    else
        ui.ready:SetText(L["Choose a role and at least one dungeon."])
    end
    ui.ready:SetShown(noHint and (stillOpen > 0 or needing > 0 or (listed and not searching and not ready)))
    ui.delist:SetShown(not ui.join:IsShown() and ns.GroupView.isListed()
        and (Party.inGroup() or ns.GroupView.isTracking()) and state ~= "member" and state ~= "raid")
    local leader = not full and ns.TakeLead.leader()
    ui.takeLead:SetShown(leader and true or false)
    if leader then
        local asked = ns.TakeLead.isAsked()
        ui.takeLead:SetText(L[asked and "Asked to lead" or "Make me leader"])
        Widgets.setEnabled(ui.takeLead, not asked)
    end
    return y
end

local function refreshMain()
    if not W.frame or not W.frame:IsShown() then
        return
    end
    W.followGroupTab()
    local state = Party.state()
    W.paintTabs()
    W.refreshConnection()
    local y = -W.SECTION_TOP
    local tab = W.currentTab()
    if tab ~= "dungeons" then
        ui.footerDungeons = nil
        W.hideDungeonList()
        W.hideActions()
        ui.takeLead:Hide()
        ui.fill:Hide()
        ui.delist:Hide()
        ui.nextDungeon:Hide()
        fitJoin(false)
        W.paintSearchLine(nil)
        W.hideGroupPanel()
    end
    if tab ~= "raids" then
        W.hideRaidWidgets()
    end
    if tab == "quests" then
        W.hideBattlegroundWidgets()
        W.fitHeight(W.refreshQuestsTab(y, state))
        return
    end
    if tab == "battlegrounds" then
        W.hideQuestWidgets()
        W.fitHeight(W.refreshBattlegroundsTab(y, state))
        return
    end
    if tab == "raids" then
        W.hideQuestWidgets()
        W.hideBattlegroundWidgets()
        W.fitHeight(W.refreshRaidsTab(y, state))
        return
    end
    W.hideQuestWidgets()
    W.hideBattlegroundWidgets()
    ui.fill:Hide()
    W.fitHeight(refreshDungeonsTab(y, state))
end

-- The Who is looking drawer shows what the main window chooses (tab,
-- roles, dungeons), so it follows every change.
-- Each redraw hides the window's parts and shows them again, and WoW drops
-- a click whose button was hidden between press and release: no redraw
-- while a mouse button is held (the click's own, or the next second's,
-- follows). A button held to turn the camera clicks nothing.
local function mouseHeld()
    local down, looking = IsMouseButtonDown, IsMouselooking
    if type(looking) == "function" and looking() then
        return false
    end
    return type(down) == "function" and (down("LeftButton") or down("RightButton")) == true
end

function Window.refresh()
    if mouseHeld() then
        return
    end
    refreshMain()
    ns.BossPanel.refresh()
    ns.QueueWindow.refresh()
    ns.ProgressWindow.refresh()
    if W.frame and W.frame:IsShown() then
        W.refreshConnection()
    end
end

-- Stop for the dungeon search, from the window or the quick tracker: out of
-- the queue, no more filling, asking or building.
function Window.stopDungeonSearch()
    local engine = ns.engine
    if engine and engine.myEntry then
        engine:leave()
    end
    ns.Filler.stop()
    ns.GroupView.stopBuilding()
    ns.Apply.stopSeeking()
    ns.Listing.tick()
    ns.Input.run()
    W.setHint("")
    Window.refresh()
end

function Window.onJoinClicked()
    if ns.Demo.isOn() then
        return
    end
    if W.currentTab() == "quests" then
        W.onQuestJoinClicked()
        return
    end
    if W.currentTab() == "battlegrounds" then
        W.onBattlegroundJoinClicked()
        return
    end
    if W.currentTab() == "raids" then
        W.onRaidJoinClicked()
        return
    end
    local engine = ns.engine
    if not engine then
        return
    end
    if not engine.myEntry and not ns.Filler.isActive() and ns.GroupView.isActive() then
        ns.Run.findReplacement(true)
        W.setHint("")
        Window.refresh()
        return
    end
    if engine.myEntry or ns.Filler.isActive() then
        Window.stopDungeonSearch()
        return
    end
    if W.goesAsItIs() then
        local ids = W.selectedVisibleIds()
        if #ids > 1 then
            W.setHint(L["Choose one dungeon for your group."])
            return
        end
        W.pickingNext = nil
        W.setHint("")
        ns.Run.startOver()
        ns.GroupView.goOn(ids[1])
        Window.refresh()
        return
    end
    local members, err = W.collectMembers()
    if not members then
        W.setHint(err)
        return
    end
    local ids = W.selectedVisibleIds()
    if #ids == 0 then
        W.setHint(L["Choose at least one dungeon."])
        return
    end
    W.pickingNext = nil
    if W.fillsOnly(members) then
        Window.startFill()
        return
    end
    ns.PartyLevels.noteStart("dungeons")
    ns.Run.startOver()
    local ok, joinErr = ns.join(members, ids)
    W.setHint(ok and "" or string.format(L["Could not join: %s"], L[tostring(joinErr)]))
    if ok then
        ns.LfgList.search()
    end
    Window.refresh()
end

-- Must run from a click or typed command: it starts a Group Finder search.
function Window.startFill()
    if ns.Demo.isOn() then
        return
    end
    if not W.frame then
        W.build()
    end
    if not ns.Features.groupFinder() then
        W.setHint(L["WoW's Group Finder is turned off in the settings (/fg settings)."])
        return
    end
    if ns.Filler.isActive() then
        ns.Filler.searchAgain()
        return
    end
    local entry = ns.engine and ns.engine.myEntry
    local members, err
    if entry then
        members = entry.members
    else
        members, err = W.collectMembers()
    end
    if not members then
        W.setHint(err)
        return
    end
    local missing, assignment = ns.Filler.missingFor(members)
    if not missing or missing == "" then
        W.setHint(L["Your group is already complete."])
        return
    end
    local ids = entry and entry.dungeons or W.selectedVisibleIds()
    if #ids == 0 then
        W.setHint(L["Choose at least one dungeon."])
        return
    end
    if not entry then
        ns.PartyLevels.noteStart("dungeons")
        ns.Run.startOver()
    end
    for i, member in ipairs(members) do
        ns.RoleSync.expect(member.name, assignment[i])
    end
    local names = {}
    for _, member in ipairs(members) do
        names[#names + 1] = member.name
    end
    W.setHint("")
    ns.LfgList.search()
    ns.Filler.start({ dungeons = ids, missing = missing, members = names })
    Window.refresh()
end

-- The window of the design: a header with the title, tabs, connection,
-- gear and close button; three columns; a footer with what Find group will
-- do and the buttons.
function W.build()
    local DS = ns.DS
    local size = DS.size
    local frame = DS:CreateWindow("ForeverGroupsFrame", size.width, size.height, "Forever Groups")
    W.frame = frame
    frame.CloseButton = frame.header.close
    frame:Hide()
    frame:SetScript("OnShow", Window.refresh)
    -- The quick tracker shows inside a dungeon while this window is closed.
    frame:HookScript("OnHide", function()
        ns.ProgressWindow.refresh()
    end)
    ns.KeySearch.watch(frame)
    W.left = DS:CreateColumn(frame.body, "left")
    W.left:SetPoint("TOPLEFT")
    W.left:SetPoint("BOTTOMLEFT")
    W.left:SetWidth(size.columnLeft)
    W.right = DS:CreateColumn(frame.body, "right")
    W.right:SetPoint("TOPRIGHT")
    W.right:SetPoint("BOTTOMRIGHT")
    W.right:SetWidth(size.columnRight)
    W.middle = DS:CreateColumn(frame.body, "plain")
    W.middle:SetPoint("TOPLEFT", W.left, "TOPRIGHT")
    W.middle:SetPoint("BOTTOMRIGHT", W.right, "BOTTOMLEFT")
    DS:Fill(W.middle, "window", 1, "BACKGROUND", -8)
    W.scroll = DS:CreateScrollArea(W.middle)
    W.scroll:SetPoint("TOPLEFT")
    W.scroll:SetPoint("BOTTOMRIGHT", -W.SCROLLBAR, 0)
    W.scroll:SetWidth(W.WIDTH)
    W.content = W.scroll.content
    W.content:SetWidth(W.WIDTH)
    ns.QueueWindow.attach(frame)
    ns.BossPanel.attach(W.right)
    ns.LootPanel.attach(W.right)
    W.buildTabs()
    W.buildStatus()
    W.buildRoles()
    W.buildCompose()
    W.buildQuestCompose()
    W.buildBgCompose()
    W.buildLevels()
    W.buildPlaystyle()
    W.buildNote()
    W.buildDungeons()
    W.buildQuests()
    W.buildBattlegrounds()
    W.buildRaids()
    W.buildGroupPanel()
    W.buildQuestPanel()
    local footer = frame.footer
    ui.footerTags = CreateFrame("Frame", nil, footer)
    ui.footerTags:SetSize(1, DS.size.pillHeight)
    ui.footerTags:SetPoint("BOTTOMRIGHT", footer, "RIGHT", -DS.space.xxl, 2)
    ui.footerTags.pills = {}
    ui.joinSummary = DS:Text(footer, "bodyLarge", "")
    ui.joinSummary:SetPoint("RIGHT", ui.footerTags, "RIGHT", 0, 0)
    ui.joinSummary:SetJustifyH("RIGHT")
    ui.hint = DS:Text(footer, "small", "")
    ui.hint:SetPoint("TOPRIGHT", ui.footerTags, "BOTTOMRIGHT", 0, -4)
    ui.hint:SetWidth(size.width / 2)
    ui.hint:SetJustifyH("RIGHT")
    DS:SetTextColor(ui.hint, "dangerText")
    ui.ready = DS:Text(footer, "small", "")
    ui.ready:SetPoint("TOPRIGHT", ui.footerTags, "BOTTOMRIGHT", 0, -4)
    ui.ready:SetJustifyH("RIGHT")
    ui.ready:SetText(L["Choose a role and at least one dungeon."])
    -- While searching: a green dot, how long, and what Forever Groups is doing.
    ui.searchLine = DS:Text(footer, "small", "")
    ui.searchLine:SetPoint("TOPRIGHT", ui.footerTags, "BOTTOMRIGHT", 0, -4)
    ui.searchLine:SetJustifyH("RIGHT")
    DS:SetTextColor(ui.searchLine, "successText")
    ui.searchDot = footer:CreateTexture(nil, "ARTWORK")
    ui.searchDot:SetTexture(DS.assets.circleMask)
    ui.searchDot:SetSize(8, 8)
    ui.searchDot:SetVertexColor(DS:Color("success"))
    ui.searchDot:SetPoint("RIGHT", ui.searchLine, "LEFT", -7, 0)
    ui.searchLine:Hide()
    ui.searchDot:Hide()
    ui.join = DS:CreateMainButton(footer, "Find group", DS.size.mainButtonWidth)
    ui.join:SetScript("OnClick", Window.onJoinClicked)
    DS:Tooltip(ui.join, "Find group", "Matches you with other Forever Groups players and fills the rest "
        .. "from WoW's Group Finder, whichever is first.")
    -- End run: the run is over, no more replacements; the player stays in
    -- WoW's group, free to go again or choose another dungeon.
    ui.endRun = DS:CreateButton(footer, "End run", "secondary")
    ui.endRun:SetScript("OnClick", function()
        ns.Run.endFollowing()
        Window.refresh()
    end)
    DS:Tooltip(ui.endRun, "End run", "The run is over: Forever Groups stops looking for replacements. You stay in "
        .. "your group.")
    ui.endRun:Hide()
    -- Next dungeon: the group stays together for another dungeon (or the
    -- same again); the list comes back to pick it.
    ui.nextDungeon = DS:CreateButton(footer, "Next dungeon", "secondary")
    ui.nextDungeon:SetScript("OnClick", function()
        ns.Run.endFollowing()
        W.pickingNext = true
        W.setHint("")
        Window.refresh()
    end)
    DS:Tooltip(ui.nextDungeon, "Next dungeon", "Choose the next dungeon for this group, or the same one again. A "
        .. "full group goes as it is; open places are filled.")
    ui.nextDungeon:Hide()
    ui.fill = DS:CreateButton(footer, "Fill from Group Finder", "secondary")
    ui.fill:SetScript("OnClick", Window.startFill)
    DS:Tooltip(ui.fill, "Fill from Group Finder", "Invites players listed in WoW's Group Finder for the "
        .. "roles your group still needs.")
    ui.delist = DS:CreateButton(footer, "Remove LFG listing", "secondary")
    DS:Tooltip(ui.delist, "Remove LFG listing", "Removes your own listing from WoW's Group Finder, now "
        .. "that your group is formed.")
    ui.delist:SetScript("OnClick", function()
        ns.GroupView.removeListing()
        Window.refresh()
    end)
    W.buildRaidRun()
    W.buildSizeGrip()
    frame:HookScript("OnShow", W.snapToPixels)
    frame.header:HookScript("OnDragStop", W.snapToPixels)
    W.fitScale()
end

-- WoW's own menu (SetupMenu) opened from the window, as small as the window
-- is drawn. The menu has no parent, so its scale is the whole scale on the
-- screen: the window's effective one, not its own.
function W.scaleMenu(root)
    if not (root and type(root.AddMenuAcquiredCallback) == "function") then
        return
    end
    root:AddMenuAcquiredCallback(function(menu)
        if menu and menu.SetScale and W.frame and W.frame.GetEffectiveScale then
            menu:SetScale(W.frame:GetEffectiveScale())
        end
    end)
end

-- How big the window is drawn: WoW's own size (scale 1 on UIParent, like
-- WoW's panels, so it follows the UI scale on every screen) times the size
-- the player dragged it to with the grip in its corner, remembered per
-- screen resolution; smaller only when it doesn't fit.
W.MIN_SIZE, W.MAX_SIZE = 0.6, 1.4

local function screenKey()
    if type(GetPhysicalScreenSize) == "function" then
        local width, height = GetPhysicalScreenSize()
        if type(width) == "number" and type(height) == "number" and width > 0 and height > 0 then
            return math.floor(width + 0.5) .. "x" .. math.floor(height + 0.5)
        end
    end
    return "default"
end

-- In steps of 1 %.
local function clampSize(size)
    size = math.max(W.MIN_SIZE, math.min(W.MAX_SIZE, tonumber(size) or 1))
    return math.floor(size * 100 + 0.5) / 100
end

-- The biggest scale at which the window still fits on the screen.
local function fitting()
    local width, height = UIParent:GetWidth(), UIParent:GetHeight()
    if type(width) ~= "number" or type(height) ~= "number" or width <= 0 or height <= 0 then
        return nil
    end
    local design = ns.DS.size
    return math.min((width - 40) / design.width, (height - 40) / design.height)
end

function W.windowSize()
    local sizes = ns.db and ns.db.windowSizes
    return clampSize(sizes and sizes[screenKey()] or 1)
end

function W.setWindowSize(size)
    ns.db.windowSizes = ns.db.windowSizes or {}
    ns.db.windowSizes[screenKey()] = clampSize(size)
    W.fitScale()
end

-- The window's top left on a whole screen pixel, so every thin line in it
-- sits on whole pixels and doesn't jump or fade when the window moves.
function W.snapToPixels()
    local frame = W.frame
    if not frame then
        return
    end
    local left, top, scale = frame:GetLeft(), frame:GetTop(), frame:GetEffectiveScale()
    if type(left) ~= "number" or type(top) ~= "number" or type(scale) ~= "number" or scale <= 0 then
        return
    end
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", math.floor(left * scale + 0.5) / scale,
        math.floor(top * scale + 0.5) / scale)
end

-- Its top left corner stays where it is.
function W.fitScale()
    local frame, fits = W.frame, fitting()
    if not (frame and fits) then
        return
    end
    local old = frame:GetScale() or 1
    local left, top = frame:GetLeft(), frame:GetTop()
    local scale = math.min(W.windowSize(), fits)
    frame:SetScale(scale)
    if type(left) == "number" and type(top) == "number" then
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * old / scale, top * old / scale)
    end
    W.snapToPixels()
end

-- While the grip is dragged: the scale at which the window's bottom right
-- corner lands under the cursor (where it was grabbed), its top left corner
-- staying put. In UIParent's units.
local function dragScale(drag)
    local x, y = GetCursorPosition()
    local unit = UIParent:GetEffectiveScale() or 1
    local design = ns.DS.size
    local wide = (x / unit + drag.dx - drag.left) / design.width
    local tall = (drag.top - (y / unit + drag.dy)) / design.height
    local scale = math.max(W.MIN_SIZE, math.min(W.MAX_SIZE, (wide + tall) / 2))
    return math.min(scale, fitting() or scale)
end

-- The grip in the window's bottom right corner: its corner follows the
-- cursor, the size shown at it; saved (and put on whole pixels) when let go.
function W.buildSizeGrip()
    local frame = W.frame
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    grip:SetFrameLevel((frame:GetFrameLevel() or 0) + 20)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    local drag
    grip:SetScript("OnMouseDown", function()
        local scale, left, top = frame:GetScale() or 1, frame:GetLeft(), frame:GetTop()
        if type(left) ~= "number" or type(top) ~= "number" then
            return
        end
        local x, y = GetCursorPosition()
        local unit = UIParent:GetEffectiveScale() or 1
        local design = ns.DS.size
        drag = { left = left * scale, top = top * scale }
        drag.dx = drag.left + design.width * scale - x / unit
        drag.dy = drag.top - design.height * scale - y / unit
        GameTooltip:SetOwner(grip, "ANCHOR_CURSOR")
    end)
    grip:SetScript("OnMouseUp", function()
        if drag then
            drag = nil
            GameTooltip:Hide()
            W.setWindowSize(frame:GetScale())
        end
    end)
    grip:SetScript("OnUpdate", function()
        if not drag then
            return
        end
        local scale = dragScale(drag)
        if math.abs(scale - (frame:GetScale() or 1)) > 0.0005 then
            frame:SetScale(scale)
            frame:ClearAllPoints()
            frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", drag.left / scale, drag.top / scale)
        end
        GameTooltip:SetText(math.floor(scale * 100 + 0.5) .. " %", 1, 0.82, 0)
        GameTooltip:Show()
    end)
    Widgets.tooltip(grip, "Window size", "Drag to make the window bigger or smaller. Remembered for this "
        .. "screen size.")
    W.ui.sizeGrip = grip
    return grip
end

-- Another resolution or UI scale changes what fits.
ns.on("DISPLAY_SIZE_CHANGED", W.fitScale)
ns.on("UI_SCALE_CHANGED", W.fitScale)

-- Called from clicks and typed commands, so opening may search the Group
-- Finder for what the open tab shows: the ticked dungeons, the zones of the
-- quests or the battlegrounds.
function Window.toggle()
    if not W.frame then
        W.build()
    end
    W.frame:SetShown(not W.frame:IsShown())
    if W.frame:IsShown() then
        ns.QueueWindow.searchIfStale(30, W.currentTab())
        ns.Demo.maybeStart()
    end
end

function Window.show()
    if not W.frame then
        W.build()
    end
    W.frame:Show()
    ns.Demo.maybeStart()
end

-- The window steps aside while a group proposal asks for an answer, and
-- comes back once it is answered (if it was open).
function Window.stepAside()
    if W.frame and W.frame:IsShown() then
        W.frame:Hide()
        W.steppedAside = true
    end
end

function Window.comeBack()
    if W.steppedAside then
        W.steppedAside = nil
        Window.show()
    end
end

function Window.isShown()
    return W.frame ~= nil and W.frame:IsShown()
end

ns.Window = Window
