local _, ns = ...

local L = ns.L

local W = ns.WindowParts
local Widgets = ns.Widgets
local Party = ns.Party
local ui = W.ui
local roleToggles = W.roleToggles

-- The left column: the player's character, the roles (shared by the
-- tabs), join or lead, and the playstyle (dungeons) or the group size
-- (battlegrounds), and the note on the group's listing. While a search
-- runs they make way for a notice that they are locked.
local SEGMENT_GAP = 2
-- The design's padding: the character's block 20 20 18 round a 42 icon, the
-- sections (Role, I want to, Playstyle) 18 20; a label's line (11 in
-- capitals) and the gap from a label to what it labels.
local CHARACTER_TOP, CHARACTER_ICON, CHARACTER_BOTTOM = 20, 42, 18
local CHARACTER_HEIGHT = CHARACTER_TOP + CHARACTER_ICON + CHARACTER_BOTTOM
local SECTION_PAD, LABEL_LINE = 18, 14
local LABEL_GAP = ns.DS.space.ml
-- Join / Lead: its 32 halves in a track 3 wider on each side.
local TRACK_HEIGHT = ns.DS.size.segment + 6
W.LEFT_LABEL_LINE, W.LEFT_LABEL_GAP, W.SEGMENT_TRACK = LABEL_LINE, LABEL_GAP, TRACK_HEIGHT
W.SEGMENT_GAP = SEGMENT_GAP

-- Places a widget in the left column, x from its left edge, y down from
-- its top.
function W.placeLeft(widget, x, y)
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT", W.left, "TOPLEFT", x, y)
end

local function inner()
    return ns.DS.size.columnLeft - 2 * ns.DS.space.xxl
end
W.leftInner = inner

-- The character on top: class icon, class and level, the spec.
local function refreshCharacter()
    local DS = ns.DS
    local class = Party.playerClass()
    local name = class and ns.Spec.className(class) or ""
    ui.characterIcon:SetClass(class)
    local r, g, b = DS:ClassColor(class)
    ui.characterName:SetText(string.format("|cff%02x%02x%02x%s|r  ·  %s", math.floor(r * 255), math.floor(g * 255),
        math.floor(b * 255), tostring(name), string.format(L["Lvl %d"], Party.playerLevel() or 1)))
    local spec = ns.Spec.current()
    ui.characterSpec:SetText(spec and spec.name and L[spec.name] or "")
end

-- Join or lead as two halves of one control; a party always leads its
-- group, so it gets no choice.
local function paintSegment(button, chosen, locked)
    button.chosen = chosen
    ns.DS:PaintState(button.ring, "segment", chosen, button.label)
    Widgets.setEnabled(button, not locked)
    button.label:SetAlpha(locked and ns.DS.alpha.lockedText or 1)
end
W.paintSegment = paintSegment

-- The roles, shared by the tabs, then join or lead, then the playstyle
-- (withPlaystyle, dungeons) or the group size (battlegrounds). Lays out
-- the left column; returns y unchanged for the middle column.
-- locked: shown but not to change (in a complete group or run), besides
-- while the tab searches.
function W.layoutChoices(y, withPlaystyle, lockedHere)
    local forced = lockedHere == true
    local DS = ns.DS
    local S = DS.space
    local x = S.xxl
    refreshCharacter()
    local searching = W.searching(W.currentTab())
    ui.lockNote:SetShown(searching or forced)
    ui.lockNote:SetText(searching
        and ns.Locale.mark("Settings are locked while searching. Stop searching to change them.")
        or ns.Locale.mark("Settings are locked while you are in a group. Leave the group to change them."))
    -- Locked, the titles of the parts dim with them.
    local labelAlpha = (forced or W.locked(W.currentTab())) and DS.alpha.lockedText or 1
    for _, label in ipairs({ ui.roleLabel, ui.modeLabel, ui.playstyleLabel, ui.battlegroundSizeLabel }) do
        label:SetAlpha(labelAlpha)
    end
    ui.roleLabel:Show()
    W.placeLeft(ui.roleLabel, x, -CHARACTER_HEIGHT - SECTION_PAD)
    local needed, neededTip
    -- Building the group the player's place follows what it needs, so no
    -- "Needed most" (PartyCompose.ownRole); nor in a group (complete, a run,
    -- a member of a party), where the roles are locked and nothing is to
    -- choose.
    if withPlaystyle and not forced and not (ns.engine and ns.engine.myEntry) and not ns.PartyCompose.isBuilder() then
        needed, neededTip = W.neededRole()
    end
    local top = -CHARACTER_HEIGHT - SECTION_PAD - LABEL_LINE - LABEL_GAP
    -- Only the roles the class can play (a hunter: DPS alone).
    local myClass, rows = Party.playerClass(), 0
    for _, role in ipairs(Widgets.ROLES) do
        local toggle = roleToggles[role]
        local playable = ns.Classes.canPlay(myClass, role)
        toggle:SetShown(playable)
        if playable then
            toggle:SetWidth(inner())
            W.placeLeft(toggle, x, top - rows * (DS.size.roleRow + S.s))
            rows = rows + 1
        end
        toggle.neededTip = role == needed and neededTip or nil
        toggle.needed:SetShown(toggle.neededTip ~= nil)
    end
    local below = top - rows * DS.size.roleRow - math.max(rows - 1, 0) * S.s - SECTION_PAD
    ui.leftDivider:Show()
    ui.leftDivider:ClearAllPoints()
    ui.leftDivider:SetPoint("TOPLEFT", W.left, "TOPLEFT", 0, below)
    ui.leftDivider:SetPoint("TOPRIGHT", W.left, "TOPRIGHT", 0, below)
    below = below - SECTION_PAD
    -- Join or lead stays in sight in a group too, locked: a party always
    -- leads (its leader), a member joined. A group Forever Groups built for
    -- the player's search shows what they chose: one who joined may end up
    -- its leader when no group took them.
    local state = Party.state()
    local solo = state == "solo"
    for _, part in ipairs({ ui.modeLabel, ui.modeTrack, ui.joinChoice, ui.leadChoice }) do
        part:Show()
    end
    W.placeLeft(ui.modeLabel, x, below)
    W.placeLeft(ui.modeTrack, x, below - LABEL_LINE - LABEL_GAP)
    ui.modeTrack:SetWidth(inner())
    local half = (inner() - 6 - SEGMENT_GAP) / 2
    ui.joinChoice:SetWidth(half)
    ui.leadChoice:SetWidth(half)
    local lead
    -- Leading a group built for a search the player joined shows Join; one
    -- followed since before that was known (led nil) shows Lead.
    local joined = state == "leader" and ns.GroupView.isTracking() and ns.GroupView.ledSearch() == false
    if solo then
        lead = W.wantsLead(W.currentTab()) == true
    else
        lead = state == "leader" and not joined
    end
    local modeLocked = forced or W.locked(W.currentTab()) or not solo
    paintSegment(ui.joinChoice, not lead, modeLocked)
    paintSegment(ui.leadChoice, lead, modeLocked)
    ui.modeLabel:SetAlpha(modeLocked and DS.alpha.lockedText or 1)
    below = below - LABEL_LINE - LABEL_GAP - TRACK_HEIGHT - SECTION_PAD
    ui.playstyleButton:SetShown(withPlaystyle)
    ui.playstyleLabel:SetShown(withPlaystyle)
    if withPlaystyle then
        W.placeLeft(ui.playstyleLabel, x, below)
        local button = ui.playstyleButton
        button.label:SetText(ns.Playstyle.word(ns.Playstyle.mine()))
        button:SetSize(inner(), 36)
        button.boxWidth = inner()
        local locked = forced or W.locked(W.currentTab() == "raids" and "raids" or "dungeons")
        Widgets.setEnabled(button, not locked)
        button.label:SetAlpha(locked and DS.alpha.lockedText or 1)
        W.placeLeft(button, x, below - LABEL_LINE - LABEL_GAP)
    else
        W.hidePlaystyleMenu()
    end
    W.placeBattlegroundSize(x, below)
    local tab = W.currentTab()
    W.placeNote(x, withPlaystyle and below - LABEL_LINE - LABEL_GAP - 36 - SECTION_PAD or below, tab,
        forced or W.locked(tab))
    ui.roleHint:Hide()
    return y
end

-- Hides the choices; while the tab's queue searches, a note says they are
-- locked until Stop.
function W.hideChoices()
    for _, role in ipairs(Widgets.ROLES) do
        roleToggles[role]:Hide()
    end
    ui.roleLabel:Hide()
    ui.leftDivider:Hide()
    ui.modeLabel:Hide()
    ui.modeTrack:Hide()
    ui.roleHint:Hide()
    ui.joinChoice:Hide()
    ui.leadChoice:Hide()
    ui.playstyleButton:Hide()
    ui.playstyleLabel:Hide()
    W.hidePlaystyleMenu()
    W.hideBattlegroundSize()
    W.hideNote()
    W.hideCompose()
    W.hideLevels()
    refreshCharacter()
    ui.lockNote:SetShown(W.searching(W.currentTab()))
end

-- The role rows: chosen, the class's spec for the role under the name (or
-- why the class can't play it), dimmed while locked.
function W.refreshRoles(locked)
    local DS = ns.DS
    local myClass = Party.playerClass()
    local before = ns.charDb.lastRoles
    ns.charDb.lastRoles = ns.Classes.filter(W.selectedRoles(), myClass)
    if ns.charDb.lastRoles ~= before then
        ns.RoleSync.ticked()
    end
    local current = ns.Spec.current()
    local shown = W.shownRoles(W.currentTab())
    for role, toggle in pairs(roleToggles) do
        local allowed = ns.Classes.canPlay(myClass, role)
        toggle.reason = not allowed and W.CLASS_REASON or nil
        local look = allowed and ns.Specs.forRole(myClass, role, current and current.index) or nil
        toggle.look = look
        toggle:SetSub(allowed and look and look.name and L[look.name] or nil)
        local checked = allowed and W.hasRole(shown, role)
        toggle:SetSelected(checked)
        toggle:SetArt(look and look.atlas or nil)
        toggle:SetChecked(checked)
        toggle:SetState(allowed, locked)
        DS:SetTextColor(toggle.sub, allowed and "goldSoft" or "textDim")
    end
end

function W.buildRoles()
    local DS = ns.DS
    local column = W.left
    ui.characterIcon = DS:CreateClassIcon(column, Party.playerClass() or "WARRIOR", CHARACTER_ICON)
    ui.characterIcon:SetPoint("TOPLEFT", column, "TOPLEFT", DS.space.xxl, -CHARACTER_TOP)
    ui.characterName = DS:Text(column, "bodyLarge", "")
    ui.characterName:SetPoint("BOTTOMLEFT", ui.characterIcon, "RIGHT", DS.space.l, 1)
    ui.characterSpec = DS:Text(column, "placeSpec", "")
    ui.characterSpec:SetPoint("TOPLEFT", ui.characterName, "BOTTOMLEFT", 0, -2)
    local line = DS:Divider(column)
    line:SetPoint("TOPLEFT", column, "TOPLEFT", 0, -CHARACTER_HEIGHT)
    line:SetPoint("TOPRIGHT", column, "TOPRIGHT", 0, -CHARACTER_HEIGHT)
    ui.roleLabel = DS:CreateFieldLabel(column, "Role")
    ui.leftDivider = DS:Divider(column)
    ui.modeLabel = DS:CreateFieldLabel(column, "I want to")
    ui.playstyleLabel = DS:CreateFieldLabel(column, "Playstyle")
    ui.roleHint = DS:Text(column, "small", "")
    ui.roleHint:Hide()
    ui.lockNote = DS:CreateNotice(column, DS.assets.lock,
        "Settings are locked while searching. Stop searching to change them.",
        DS.size.columnLeft - 2 * DS.space.xxl)
    ui.lockNote:SetPoint("BOTTOMLEFT", column, "BOTTOMLEFT", DS.space.xxl, DS.space.xxl)
    ui.lockNote:Hide()

    -- Join or lead: the halves of a segmented control.
    local track = CreateFrame("Frame", nil, column)
    track:SetHeight(TRACK_HEIGHT)
    DS:Box(track, "field", "line", "large")
    ui.modeTrack = track
    local function choice(label, lead, tipTitle, tip)
        local button = CreateFrame("Button", nil, track)
        button:SetHeight(DS.size.segment)
        button.ring = DS:Box(button, "segment", "border")
        button.label = DS:Text(button, "bodyBold", "")
        button.label:SetPoint("CENTER")
        button:SetFontString(button.label)
        button:SetText(L[label])
        button.lead = lead
        DS:Hover(button, "row", "medium")
        button:SetScript("OnClick", function()
            W.setWantsLead(lead)
        end)
        Widgets.tooltip(button, tipTitle, tip)
        button:Hide()
        return button
    end
    local Locale = ns.Locale
    ui.joinChoice = choice(Locale.mark("Join"), false, Locale.mark("Join a group"), Locale.mark("Forever "
        .. "Groups finds a group for you: with other Forever Groups players, or a group in WoW's Group Finder that "
        .. "takes you."))
    ui.leadChoice = choice(Locale.mark("Lead"), true,
        Locale.mark("Lead a group"), Locale.mark("You become the group's leader when a group forms with you, unless a "
        .. "party already has a leader. Forever Groups won't ask listed groups to invite you: it builds the group "
        .. "for you, with you as its leader."))
    ui.joinChoice:SetPoint("LEFT", track, "LEFT", 3, 0)
    ui.leadChoice:SetPoint("LEFT", ui.joinChoice, "RIGHT", SEGMENT_GAP, 0)

    for _, role in ipairs(Widgets.ROLES) do
        local toggle = DS:CreateRoleToggle(column, role, function(self, on)
            ns.charDb.lastRoles = Widgets.toggleRole(W.selectedRoles(), role, on)
            ns.LfgList.syncRoles(ns.charDb.lastRoles)
            ns.RoleSync.ticked()
            W.setHint("")
            self:SetSelected(on)
            ns.Window.refresh()
        end)
        toggle.label:SetText(Widgets.roleName(role))
        -- Solid: it sits on the spec's art, which a tinted pill disappears into.
        -- On the role's art: a dark pill with a green edge and light green
        -- letters, so it reads over any picture.
        toggle.needed = DS:CreatePill(toggle, "Needed most", "success")
        toggle.needed.border:SetSurface({ "window", 0.85 })
        toggle.needed.border:SetEdge({ "success", 0.7 })
        DS:SetTextColor(toggle.needed.label, "successText")
        toggle.needed:SetPoint("RIGHT", toggle, "RIGHT", -DS.space.s, 0)
        toggle.needed:Hide()
        toggle:SetScript("OnEnter", function(self)
            if GameTooltip then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(Widgets.roleName(role), 1, 0.82, 0)
                GameTooltip:AddLine(L[self.reason or "Tick every role you can play; Forever Groups picks the one a "
                    .. "group needs most."], 1, 1, 1, true)
                if self.neededTip then
                    GameTooltip:AddLine(self.neededTip, 0.4, 1, 0.4, true)
                end
                GameTooltip:Show()
            end
        end)
        toggle:SetScript("OnLeave", function()
            if GameTooltip then
                GameTooltip:Hide()
            end
        end)
        toggle:Hide()
        roleToggles[role] = toggle
    end
end
