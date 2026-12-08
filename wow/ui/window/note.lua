local _, ns = ...

local L = ns.L

local W = ns.WindowParts
local ui = W.ui

-- The note on our Group Finder listing, in the left column. Addons cannot
-- write a listing's note: WoW reads it from its own note box
-- (LFGListingComment, SetSecurityDisableSetText and SetSecurityDisablePaste)
-- when CreateListing runs, also ours. So that box itself moves into this
-- column for the player to type in, and goes back to WoW's Create Listing
-- tab whenever that shows, and when our window closes. Its text is read for
-- the counter, never written.
local FINDER_ADDON = "Blizzard_GroupFinder_VanillaStyle"
local DUNGEON_CATEGORY = 2
local BOX_HEIGHT = 72
local PAD_Y = ns.DS.space.ml
local PAD_X = ns.DS.space.l
local COUNTER_FORMAT = "%d/%d"

-- What crashed the client (2026-12-05, EXC_BAD_ACCESS around WoW's Create
-- Listing tab; not with Forever Groups off): moving the box (SetParent)
-- while WoW shows the window it goes into or out of, and the box with its
-- fonts and enabled state changed. So the box moves only from a timer, and
-- only its place, width and frame textures change; locked, a frame of ours
-- over it takes the clicks.
local box, home, owned, hooked, returning, pending, warned
local WARN_GAP = ns.DS.space.s
local TYPE_ONE = ns.Locale.mark("Type %s in your note: players in the Group Finder only see your zone.")

local function wowBox()
    if box then
        return box
    end
    local frame = _G.LFGListingFrame
    if type(frame) ~= "table" then
        local load = (C_AddOns and C_AddOns.LoadAddOn) or _G.LoadAddOn
        if type(load) ~= "function" or not pcall(load, FINDER_ADDON) then
            return nil
        end
        frame = _G.LFGListingFrame
    end
    local view = type(frame) == "table" and frame.ActivityView
    local comment = view and view.Comment
    if type(comment) ~= "table" or type(comment.EditBox) ~= "table" then
        return nil
    end
    box = comment
    return box
end

local function authenticated()
    local check = C_LFGList and C_LFGList.IsPlayerAuthenticatedForLFG
    if type(check) ~= "function" then
        return true
    end
    local ok, yes = pcall(check, DUNGEON_CATEGORY)
    return not ok or yes ~= false
end

-- The quest the note should name on the Quests tab: the one queued for
-- (the one being built for), else the one chosen; nil without.
local function questTitle()
    local current = ns.QuestQueue.entry()
    local key = current and (ns.QuestFinder.focus() or current.dungeons[1]) or W.tickedQuestKeys()[1]
    local quest = key and ns.Quests.forKey(key)
    return quest and quest.title or nil
end

-- The warning under the note on the Quests tab when it names none of the
-- quests, else nil. The note is read, never written (WoW's box).
local function warning(tab)
    if tab ~= "quests" or not (box and box.EditBox) then
        return nil
    end
    local title = questTitle()
    if not title or ns.Quests.noteNames(box.EditBox:GetText(), title) then
        return nil
    end
    return string.format(L[TYPE_ONE], ns.DS:Colored("gold", title))
end

-- Whether the Quests tab's note, shown in our window, names none of the
-- quests: Find group / Create group wait for it (a note is required there).
function W.noteLacksQuest()
    return owned and not returning and ui.noteHolder ~= nil and authenticated() and warning("quests") ~= nil
end

local function refreshCounter()
    local edit = box and box.EditBox
    if not edit or not owned or returning then
        return
    end
    local count = edit.GetNumLetters and edit:GetNumLetters() or 0
    local max = edit.GetMaxLetters and edit:GetMaxLetters() or 0
    ui.noteCounter:SetText(max > 0 and string.format(COUNTER_FORMAT, count, max) or "")
    -- The warning coming or going moves what is under it: a new layout.
    if ui.noteHolder:IsShown() and (warning(W.currentTab()) ~= nil) ~= (warned ~= nil)
        and ns.Window and ns.Window.refresh then
        ns.Window.refresh()
    end
end

-- Back to WoW's tab. shownByWow: that tab's OnShow has anchored the box to
-- its parent of that moment (ours) and set its height; the box goes back on
-- that same anchor. Else (our window closed) on the anchors it had.
local function giveBack(shownByWow)
    returning = false
    if not owned then
        return
    end
    owned = false
    local edit = box.EditBox
    local point, _, relativePoint, x, y = box:GetPoint(1)
    box:SetParent(home.parent)
    box:ClearAllPoints()
    if shownByWow and point then
        box:SetPoint(point, home.parent, relativePoint, x, y)
    else
        for _, anchor in ipairs(home.points) do
            box:SetPoint(anchor[1], anchor[2], anchor[3], anchor[4], anchor[5])
        end
        if home.height and home.height > 0 then
            box:SetHeight(home.height)
        end
    end
    for region, alpha in pairs(home.alphas) do
        region:SetAlpha(alpha)
    end
    if home.editWidth and home.editWidth > 0 then
        edit:SetWidth(home.editWidth)
    end
    ui.noteBlocker:Hide()
end

local function giveBackLater(shownByWow)
    if owned and not returning then
        returning = true
        C_Timer.After(0, function()
            giveBack(shownByWow)
        end)
    end
end

local function hook()
    if hooked then
        return
    end
    hooked = true
    box.EditBox:HookScript("OnTextChanged", refreshCounter)
    box:GetParent():HookScript("OnShow", function()
        giveBackLater(true)
    end)
end

local function remember()
    home = { parent = box:GetParent(), points = {}, height = box:GetHeight(), alphas = {},
        editWidth = box.EditBox:GetWidth() }
    for i = 1, box:GetNumPoints() do
        home.points[i] = { box:GetPoint(i) }
    end
    for _, region in ipairs({ box:GetRegions() }) do
        if region.GetObjectType and region:GetObjectType() == "Texture" then
            home.alphas[region] = region:GetAlpha()
        end
    end
    if box.ScrollBar then
        home.alphas[box.ScrollBar] = box.ScrollBar:GetAlpha()
    end
end

local function claim()
    if owned then
        return true
    end
    -- Typing in WoW's own tab: the box stays there.
    if box:GetParent():IsVisible() or not W.frame:IsVisible() then
        return false
    end
    remember()
    hook()
    owned = true
    box:SetParent(ui.noteHolder)
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", ui.noteHolder, "TOPLEFT", PAD_X, -PAD_Y)
    box:SetPoint("BOTTOMRIGHT", ui.noteHolder, "BOTTOMRIGHT", -PAD_X, PAD_Y)
    for region in pairs(home.alphas) do
        region:SetAlpha(0)
    end
    box.EditBox:SetWidth(W.leftInner() - 2 * PAD_X)
    ui.noteBlocker:SetFrameLevel(box:GetFrameLevel() + 10)
    refreshCounter()
    return true
end

local function example(tab)
    if tab == "raids" then
        return L["e.g. MS > OS, reserved: Onyxia's head"]
    elseif tab == "quests" then
        return L["e.g. the quest you are doing"]
    end
    return L["e.g. Only need the last boss"]
end

function W.hideNote()
    if not ui.noteLabel then
        return
    end
    ui.noteLabel:Hide()
    ui.noteOptional:Hide()
    ui.noteCounter:Hide()
    ui.noteHolder:Hide()
    ui.noteWarning:Hide()
    warned = nil
end

-- The note from y down in the left column, for the tabs whose groups
-- Forever Groups lists in WoW's Group Finder; returns the y below it.
-- Locked like the other choices: a listing up keeps the note it went up with.
local function settle()
    pending = false
    if owned or returning or not W.frame:IsVisible() or not wowBox() then
        return
    end
    if claim() and ns.Window and ns.Window.refresh then
        ns.Window.refresh()
    end
end

function W.placeNote(x, y, tab, locked)
    if tab == "battlegrounds" or not authenticated() then
        W.hideNote()
        return y
    end
    if not owned or returning then
        W.hideNote()
        if not pending and not returning then
            pending = true
            C_Timer.After(0, settle)
        end
        return y
    end
    local DS = ns.DS
    local alpha = locked and DS.alpha.lockedText or 1
    W.placeLeft(ui.noteLabel, x, y)
    ui.noteLabel:SetAlpha(alpha)
    ui.noteLabel:Show()
    ui.noteOptional:SetText("· " .. (tab == "quests" and L["required"] or L["optional"]))
    ui.noteOptional:Show()
    ui.noteCounter:ClearAllPoints()
    ui.noteCounter:SetPoint("TOPRIGHT", W.left, "TOPLEFT", x + W.leftInner(), y)
    ui.noteCounter:Show()
    local holder = ui.noteHolder
    holder:SetWidth(W.leftInner())
    W.placeLeft(holder, x, y - W.LEFT_LABEL_LINE - W.LEFT_LABEL_GAP)
    holder:SetAlpha(alpha)
    holder:Show()
    local edit = box.EditBox
    if locked and edit:HasFocus() then
        edit:ClearFocus()
    end
    ui.noteBlocker:SetShown(locked)
    if edit.Instructions then
        edit.Instructions:SetText(example(tab))
    end
    y = y - W.LEFT_LABEL_LINE - W.LEFT_LABEL_GAP - BOX_HEIGHT
    warned = warning(tab)
    local line = ui.noteWarning
    line:SetShown(warned ~= nil)
    if warned then
        line:SetWidth(W.leftInner())
        line:SetText(warned)
        line:SetAlpha(alpha)
        W.placeLeft(line, x, y - WARN_GAP)
        y = y - WARN_GAP - math.ceil(line:GetStringHeight() or 0)
    end
    refreshCounter()
    return y
end

function W.buildNote()
    local DS = ns.DS
    local column = W.left
    ui.noteLabel = DS:CreateFieldLabel(column, "Note")
    ui.noteOptional = DS:Text(column, "placeSpec", "· " .. L["optional"])
    ui.noteOptional:SetPoint("LEFT", ui.noteLabel, "RIGHT", DS.space.xs, 0)
    ui.noteCounter = DS:Text(column, "placeSpec", "")
    ui.noteCounter:SetJustifyH("RIGHT")
    local holder = CreateFrame("Frame", nil, column)
    holder:SetHeight(BOX_HEIGHT)
    holder.box = DS:Box(holder, "field", "line", "large")
    ui.noteHolder = holder
    local blocker = CreateFrame("Frame", nil, holder)
    blocker:SetAllPoints(holder)
    blocker:EnableMouse(true)
    blocker:Hide()
    ui.noteBlocker = blocker
    ui.noteWarning = DS:Text(column, "placeSpec", "")
    ui.noteWarning:SetJustifyH("LEFT")
    ui.noteWarning:SetWordWrap(true)
    DS:SetTextColor(ui.noteWarning, "levelHard")
    W.frame:HookScript("OnHide", function()
        giveBackLater(false)
    end)
    W.hideNote()
end
