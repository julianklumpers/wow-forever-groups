local _, ns = ...

local W = ns.WindowParts
local Widgets = ns.Widgets
local ui = W.ui

-- The Dungeons, Quests and Battlegrounds tabs, with each queue's status dot.

-- What a queue is doing, for its tab: kind and short text, or nil.
function W.queueStatus(engine)
    if not engine or not engine.myEntry then
        return nil
    end
    local proposal = engine.myProposalKey and engine.proposals[engine.myProposalKey]
    if proposal and not proposal.outcome then
        return "found", "!"
    end
    if engine.held then
        return "paused", ns.L["paused"]
    end
    return "queued", Widgets.formatTime(GetServerTime() - engine.myEntry.joinedAt)
end

local TAB_ORDER = { "dungeons", "raids", "quests", "battlegrounds" }
local TAB_LABELS = ns.Locale.mark({ dungeons = "Dungeons", raids = "Raids", quests = "Quests",
    battlegrounds = "Battlegrounds" })
local STATUS_COLORS = { queued = "success", found = "gold", paused = "goldMuted" }

function W.openTab(key)
    ns.charDb.tab = key
    W.setHint("")
    if not ns.Input.run() then
        ns.QueueWindow.searchIfStale(0, key)
    end
    ns.Window.refresh()
end

-- A tab's queue status after its name: a dot and a short text.
local function setStatus(tab, kind, text)
    local DS = ns.DS
    local color = STATUS_COLORS[kind]
    tab.statusKind = kind
    tab.dot:SetShown(color ~= nil)
    tab.status:SetShown(color ~= nil)
    if color then
        tab.dot:SetVertexColor(DS:Color(color))
        tab.status:SetText(text or "")
        DS:SetTextColor(tab.status, color)
    end
    local width = (tab.label:GetStringWidth() or 60) + 28
    if color then
        width = width + 7 + 4 + 4 + math.ceil(tab.status:GetStringWidth() or 0)
    end
    if tab.badge then
        width = width + (tab.badge:GetWidth() or 30) + 7
    end
    tab:SetWidth(width)
end

-- The tabs in the header after the title, the chosen one gold with a gold
-- line under it. Returns whether they show: not in a group Forever Groups
-- follows.
function W.paintTabs()
    local shown = W.groupTab() == nil
    ui.tabBar:SetShown(shown)
    if not shown then
        return false
    end
    local DS = ns.DS
    local current = W.currentTab()
    for key, tab in pairs(ui.tabs) do
        local on = key == current
        tab.chosen = on
        DS:SetTextColor(tab.label, on and "gold" or "textMuted")
        tab.underline:SetShown(on)
    end
    local kind, text = W.queueStatus(ns.engine)
    if not kind and ns.Filler.isActive() then
        kind, text = "queued", ns.L["filling"]
    end
    setStatus(ui.tabs.dungeons, kind, text)
    setStatus(ui.tabs.quests, W.queueStatus(ns.questEngine))
    kind, text = W.queueStatus(ns.bgEngine)
    if not kind and ns.BgFinder.isActive() then
        kind, text = "queued", ns.L["finding"]
    end
    setStatus(ui.tabs.battlegrounds, kind, text)
    if ns.RaidFinder.isActive() then
        setStatus(ui.tabs.raids, "queued", ns.L["finding"])
    else
        setStatus(ui.tabs.raids, nil)
    end
    return true
end

function W.buildTabs()
    local DS = ns.DS
    local header = W.frame.header
    local bar = CreateFrame("Frame", nil, header)
    bar:SetSize(500, DS.size.headerHeight)
    -- The first tab's name starts where the middle column's content does
    -- (the "◆ Dungeons" title); the header sits 4 in from the window's edge,
    -- a tab's name 14 into the tab.
    bar:SetPoint("LEFT", header, "LEFT", DS.size.columnLeft - 4 + W.PAD - 15, 0)
    ui.tabBar = bar
    ui.tabs = {}
    local previous
    for _, key in ipairs(TAB_ORDER) do
        local tab = CreateFrame("Button", nil, bar)
        tab:SetHeight(DS.size.headerHeight)
        tab.label = DS:Text(tab, "tab", "")
        tab.label:SetPoint("LEFT", 15, 0)
        tab:SetFontString(tab.label)
        tab:SetText(ns.L[TAB_LABELS[key]])
        tab.dot = Widgets.dot(tab, 7)
        tab.status = DS:Text(tab, "small", "")
        tab.underline = tab:CreateTexture(nil, "OVERLAY")
        tab.underline:SetColorTexture(DS:Color("gold"))
        tab.underline:SetPoint("BOTTOMLEFT")
        tab.underline:SetPoint("BOTTOMRIGHT")
        tab.underline:SetHeight(2)
        DS:Hover(tab, "faint")
        if previous then
            tab:SetPoint("LEFT", previous, "RIGHT", 4, 0)
        else
            tab:SetPoint("LEFT", bar, "LEFT", 0, 0)
        end
        tab:SetScript("OnClick", function()
            W.openTab(key)
        end)
        ui.tabs[key] = tab
        previous = tab
    end
    -- Raids open on 2026-12-09 and are not yet tried in the game with a full
    -- raid: a small orange "Beta" after the name, and a tooltip.
    local raids = ui.tabs.raids
    raids.badge = DS:CreateTag(raids, "Beta", "beta")
    raids.badge:SetText(ns.Locale.upper(ns.L["Beta"]))
    raids.badge:SetPoint("LEFT", raids.label, "RIGHT", 7, 0)
    raids.beta = raids.badge.label
    raids:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:SetText(ns.L["Raids"] .. " (" .. ns.L["Beta"] .. ")", 1, 0.82, 0)
            GameTooltip:AddLine(ns.L["Join or lead a raid group through WoW's Group Finder. "
                .. "Something odd? /fg bugreport opens a report to copy and send."], 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    raids:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    for _, tab in pairs(ui.tabs) do
        tab.dot:SetPoint("LEFT", tab.badge or tab.label, "RIGHT", 7, 0)
        tab.status:SetPoint("LEFT", tab.dot, "RIGHT", 4, 0)
        setStatus(tab, nil)
    end
end
