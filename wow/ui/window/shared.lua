local _, ns = ...

local L = ns.L
local Widgets = ns.Widgets

-- What the main window's parts share: sizes, the widgets made once, and
-- small helpers. The parts (card, setup, compose, levels, quests,
-- battlegrounds, tabs) and window.lua add their functions to this table.
local W = {}
ns.WindowParts = W

W.CLASS_REASON = ns.Locale.mark("Your class cannot play this role.")

-- The main window (DS.size, 1400 x 875, 16:10): a left column with the roles,
-- the middle column scrolling what a tab chooses, and Who is looking on the
-- right. The parts lay out in the middle column's content, which is WIDTH
-- wide: PAD is its left margin, RIGHT the right one, CONTENT the width
-- between; rows of tiles or cards are cut with W.columns so they fill it
-- to the pixel.
W.COLUMNS, W.MAX_ROWS = 2, 18
-- The scroll bar sits inside the middle column's right margin.
W.SCROLLBAR = 0
W.MIDDLE = ns.DS.size.width - ns.DS.size.columnLeft - ns.DS.size.columnRight
W.WIDTH = W.MIDDLE - W.SCROLLBAR
W.SPACE = ns.DS.space
W.MARGIN = ns.DS.space.xxl
-- The design's padding of a section header in the middle: 18 20 14.
W.SECTION_TOP, W.SECTION_BOTTOM = 18, 14
W.PAD = W.MARGIN
W.RIGHT = W.WIDTH - W.MARGIN
W.CONTENT = W.RIGHT - W.PAD
-- How far a right-aligned widget's TOPRIGHT anchor sits from the content's.
W.RIGHT_OFFSET = W.RIGHT - W.WIDTH

-- count columns over width (the content box by default) with gap between
-- them: { { x, width } } from the left edge `left` (PAD), the pixels left
-- over from dividing going one each to the first columns, so the row ends
-- exactly at the right edge.
function W.columns(count, gap, width, left)
    width, left = width or W.CONTENT, left or W.PAD
    local base = math.floor((width - (count - 1) * gap) / count)
    local extra = width - (count - 1) * gap - base * count
    local list, x = {}, left
    for i = 1, count do
        local w = base + (i <= extra and 1 or 0)
        list[i] = { x = x, width = w }
        x = x + w + gap
    end
    return list
end

-- count places in rows of five, each row over the content box like
-- W.columns: { { x, width, row } }, row counted from 0.
function W.placeColumns(count, gap, width, left)
    local perRow = math.max(1, math.min(count, W.PLACES_PER_ROW))
    local columns = W.columns(perRow, gap, width, left)
    local list = {}
    for i = 1, count do
        local column = columns[(i - 1) % perRow + 1]
        list[i] = { x = column.x, width = column.width, row = math.floor((i - 1) / perRow) }
    end
    return list
end
W.CHECK_INSET = 2
W.CELL_WIDTH, W.CELL_HEIGHT = W.CONTENT / 2, 23
W.DETAIL_LIMIT, W.DETAIL_HEIGHT = 10, 24
W.ROW_WIDTH = W.CONTENT + W.CHECK_INSET
W.COUNT_SIZE = 13
W.RANGE_X = 200
W.COUNTS_X = W.ROW_WIDTH - (3 * (W.COUNT_SIZE + 24) - 6)
W.ROLE_COUNTS = ns.Locale.mark({ T = { "%d tank", "%d tanks" }, H = { "%d healer", "%d healers" },
    D = { "%d DPS", "%d DPS" } })
W.TILE_GAP = W.SPACE.s
W.TILE_WIDTH = math.floor((W.CONTENT - 2 * W.TILE_GAP) / 3)
-- The main window's section headers: room under the text for the controls
-- on the header line (playstyle, I'd like to lead, All / None) before the
-- line, and the step from a header to what follows it.
W.HEADER_GAP = 8
W.HEADER_STEP = 30
W.GREEN = { ns.DS:Color("success") }
W.GOLD = { ns.DS:Color("gold") }
W.CONNECTION_COLORS = {
    connected = W.GREEN, connecting = W.GOLD, paused = W.GOLD, sending = W.GOLD, failed = { ns.DS:Color("dangerText") },
}

W.ui = {}
W.roleToggles = {}
W.dungeonCells = {}
W.questRows = {}
W.MAX_QUEST_ROWS = 10
W.TAB_WIDTH = 151
W.SLOT_ROLES = { "T", "H", "D", "D", "D" }
-- A group of ten shows its places in rows of five (one row per raid group).
W.MAX_PLACES = 10
W.PLACES_PER_ROW = 5
W.slots = {}
W.showOthers = false

W.ERRORS = ns.Locale.mark({
    ["role composition does not fit a group"] =
        "These roles cannot make one group (1 tank, 1 healer, 3 DPS). Add a role or change one.",
    ["too many members"] = "A party of five is already a full group.",
    ["roles do not fit a group of ten"] =
        "These roles cannot make one group of ten (2 tanks, 2 healers, 5 DPS and a healer or DPS). Change a role.",
})

function W.selectedRoles()
    if ns.charDb.lastRole and not ns.charDb.lastRoles then
        ns.charDb.lastRoles = ns.charDb.lastRole
    end
    ns.charDb.lastRole = nil
    return ns.charDb.lastRoles
end

-- The roles the tiles show on a tab: those its queue entry searches with,
-- else the ones last chosen.
function W.shownRoles(tab)
    local entry
    if tab == "quests" then
        entry = ns.QuestQueue.entry()
    elseif tab == "battlegrounds" then
        entry = ns.BgQueue.entry()
    elseif tab == "raids" then
        entry = nil
    else
        entry = ns.engine and ns.engine.myEntry
    end
    return entry and entry.members[1].roles or W.selectedRoles()
end

function W.hasRole(roles, role)
    return roles ~= nil and string.find(roles, role, 1, true) ~= nil
end

-- Typed commands (/fg fill) can fail while the window is closed: then the
-- reason goes to chat as well.
function W.setHint(text)
    W.ui.hint:SetText(text and L[text] or "")
    if text and text ~= "" and not W.frame:IsShown() then
        ns.Log.info(text)
    end
end

-- The wish to lead, separately per tab: dungeons (charDb.wantsLead), group
-- quests (wantsLeadQuests) and battlegrounds (wantsLeadBattlegrounds).
local LEAD_KEYS = { quests = "wantsLeadQuests", battlegrounds = "wantsLeadBattlegrounds", raids = "wantsLeadRaids" }

function W.wantsLead(tab)
    return ns.charDb[LEAD_KEYS[tab] or "wantsLead"] == true
end

-- Sets the wish for the tab shown, and that queue's entry with it.
function W.setWantsLead(wants)
    local tab = W.currentTab()
    local value = wants and true or nil
    ns.charDb[LEAD_KEYS[tab] or "wantsLead"] = value
    local engine = (tab == "quests" and ns.questEngine) or (tab == "dungeons" and ns.engine)
        or (tab == "battlegrounds" and ns.bgEngine) or nil
    if engine then
        engine:setLead(value)
    end
    if tab == "dungeons" then
        ns.PartyCompose.apply()
    end
    ns.PartyLevels.apply()
    W.setHint("")
    ns.Window.refresh()
end

-- Whether the player's search builds a group with them as its leader: a
-- solo player who chose Lead, or a party's leader (a party always leads).
function W.leads(tab)
    local state = ns.Party.state()
    return state == "leader" or (state == "solo" and W.wantsLead(tab or W.currentTab()))
end

-- "lead" for the Find group summary when a solo player wants to lead.
function W.leadWord(tab)
    return W.wantsLead(tab or W.currentTab()) and ns.Party.state() == "solo" and L["lead"] or nil
end

function W.place(widget, x, y)
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT", W.content, "TOPLEFT", x, y)
end

-- The tab of a group Forever Groups follows while it is busy: dungeons for
-- a run, quests for a questing group; nil otherwise.
local function groupTab()
    if not ns.Party.inGroup() then
        return nil
    elseif ns.RaidRun.showing() then
        return "raids"
    elseif ns.QuestGroup.isQuesting() then
        return not ns.QuestGroup.isDone() and "quests" or nil
    elseif ns.GroupView.isActive() then
        return "dungeons"
    end
    return nil
end

W.groupTab = groupTab

-- When such a group starts, the window turns to its tab once; the tabs make
-- way while it lasts, as a group leaves the other queues.
function W.followGroupTab()
    local tab = groupTab()
    if tab ~= W.lastGroupTab then
        W.lastGroupTab = tab
        if tab and ns.charDb then
            ns.charDb.tab = tab
        end
    end
end

-- Whether the tab's queue is searching: its queue entry, or WoW's Group
-- Finder filling or building the group.
function W.searching(tab)
    if tab == "quests" then
        return ns.QuestQueue.isQueued()
    elseif tab == "battlegrounds" then
        return ns.BgQueue.isQueued() or ns.BgFinder.isActive()
    elseif tab == "raids" then
        return ns.RaidFinder.isActive()
    end
    return (ns.engine ~= nil and ns.engine.myEntry ~= nil) or ns.Filler.isActive()
end

-- The choices can't be changed while the tab's queue searches (Stop first)
-- or a group proposal waits for an answer; they show what is searched for.
function W.locked(tab)
    if tab == "raids" then
        return W.searching(tab)
    end
    local engine = (tab == "quests" and ns.questEngine) or (tab == "battlegrounds" and ns.bgEngine) or ns.engine
    return W.searching(tab) or (engine ~= nil and ns.Queues.proposalOpen(engine))
end

-- What the Stop button sums up on its right: the roles, texts (nil ones
-- left out) and the time in the queue.
function W.searchSummary(roles, texts, joinedAt)
    local parts = {}
    if roles then
        parts[#parts + 1] = Widgets.describeRoles(roles)
    end
    for i = 1, table.maxn(texts) do
        if texts[i] then
            parts[#parts + 1] = texts[i]
        end
    end
    if joinedAt then
        parts[#parts + 1] = Widgets.formatTime(GetServerTime() - joinedAt)
    end
    return table.concat(parts, "  ·  ")
end

function W.currentTab()
    local tab = ns.charDb and ns.charDb.tab
    return (tab == "quests" or tab == "battlegrounds" or tab == "raids") and tab or "dungeons"
end
