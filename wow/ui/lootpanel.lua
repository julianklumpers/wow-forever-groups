local _, ns = ...

local L = ns.L

-- The main window's right column while the player is in a raid (the Raids
-- tab, ns.RaidRun.showing): its loot, as the design draws it, in four tabs.
-- Now rolling: the item rolled for (who may roll, rolling, the winner), who
-- rolled in the order they get it, why when the highest roll did not win,
-- Roll again and Give to for the master looter, the roll buttons for the
-- others; with nothing rolled for, the loot window's items to roll for. Loot
-- log: who got what, how and from which boss. Reserves: the player's own
-- (Reserve an item, the leader's count) and every reserved item with who
-- reserved it and what became of it. Items won: how many each player got,
-- fewest first while +1 per item counts.
local LootPanel = {}

local PAD = 20
local TOP = 19
local TABS_Y = -56
local BODY_Y = -100
local ROW_GAP = 6
local MAX_ROWS = 40
local ITEM_ICON = 44
local TABS = ns.Locale.mark({ "Now rolling", "Loot log", "Reserves", "Items won" })
local QUALITY = { [2] = "itemUncommon", [3] = "itemRare", [4] = "itemEpic" }
local WHY_ITEMS = ns.Locale.mark("%s rolled higher (%d), but already won %d item(s) this raid. %s has fewer, "
    .. "and fewer items goes first.")

local frame
local panel = {}

local function width()
    return ns.DS.size.columnRight - 2 * PAD
end

local function tab()
    local chosen = tonumber(ns.charDb and ns.charDb.lootTab) or 1
    return math.max(1, math.min(#TABS, chosen))
end

local function itemInfo(id)
    local get = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
    if type(get) ~= "function" or not id then
        return nil
    end
    local ok, name, link, quality, _, _, kind, subKind, _, slot, icon = pcall(get, id)
    if not ok or type(name) ~= "string" then
        return nil
    end
    return { name = name, link = link, quality = quality, kind = kind, subKind = subKind, slot = slot, icon = icon }
end

local function itemName(id, link, fallback)
    local info = itemInfo(id)
    local name = (info and info.name) or (type(link) == "string" and string.match(link, "%[(.-)%]")) or fallback
    return name or ("item " .. tostring(id))
end

local function qualityColor(id, quality)
    local info = itemInfo(id)
    return QUALITY[(info and info.quality) or quality] or "itemEpic"
end

local function classOf(name)
    for _, member in ipairs(ns.RaidRun.members()) do
        if member.name == name then
            return member.class
        end
    end
    return nil
end

local function nameText(name)
    local shown = name == ns.selfName and L["You"] or name
    local class = classOf(name)
    if class then
        return ns.WindowParts.classColored(class, shown)
    end
    return shown
end

local function firstName(name)
    return name == ns.selfName and L["You"] or (string.match(name or "", "^(%S+)") or name)
end

-- A row of the body: a box, an icon (class or item), a title, a line
-- under it, a text on the right and up to three pills; built once, reused.
local function row(i)
    local DS = ns.DS
    local item = panel.rows[i]
    if item then
        return item
    end
    item = CreateFrame("Frame", nil, panel.content)
    item.box = DS:Box(item, "row", "line", "large")
    item.number = DS:Text(item, "cardTitle", "")
    DS:SetTextColor(item.number, "textMuted")
    item.class = DS:CreateClassIcon(item, "WARRIOR", 20)
    item.title = DS:Text(item, "bodyBold", "")
    item.title:SetJustifyH("LEFT")
    item.title:SetWordWrap(false)
    item.sub = DS:Text(item, "small", "")
    item.sub:SetJustifyH("LEFT")
    item.right = DS:Text(item, "smallBold", "")
    item.right:SetJustifyH("RIGHT")
    item.big = DS:Text(item, "sectionTitle", "")
    item.pills = {}
    for p = 1, 3 do
        item.pills[p] = DS:CreatePill(item, "", "goldMuted", "tag")
    end
    item.button = DS:CreateButton(item, "Roll", "secondary", nil, DS.size.smallButton)
    panel.rows[i] = item
    return item
end

local function resetRow(item)
    for _, part in ipairs({ item.number, item.class, item.sub, item.right, item.big, item.button }) do
        part:Hide()
    end
    for _, pill in ipairs(item.pills) do
        pill:Hide()
    end
    item.box:SetShown(true)
    item.box:SetSurface("row")
    item.box:SetEdge("line")
    item.title:ClearAllPoints()
    item.title:Show()
    item.button:SetScript("OnClick", nil)
end

-- Lays out a row of `height` at y with the title (and sub line) from x.
local function placeRow(i, y, height, x)
    local DS = ns.DS
    local item = row(i)
    resetRow(item)
    item:ClearAllPoints()
    item:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, y)
    item:SetSize(width(), height)
    item.title:SetPoint("TOPLEFT", x or DS.space.l, -(item.sub:IsShown() and 8 or (height - 14) / 2))
    item.title:SetPoint("RIGHT", item.right, "LEFT", -DS.space.s, 0)
    item:Show()
    return item
end

local function pillsAfter(item, anchor, texts)
    local DS = ns.DS
    local previous = anchor
    for p, pill in ipairs(item.pills) do
        local text = texts[p]
        pill:SetShown(text ~= nil)
        if text then
            pill:SetText(text[1])
            pill:SetStyle(text[2] or "goldMuted", "tag")
            pill:ClearAllPoints()
            if p == 1 then
                pill:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -4)
            else
                pill:SetPoint("LEFT", previous, "RIGHT", DS.space.xs, 0)
            end
            previous = pill
        end
    end
end

local used = 0
local function nextRow()
    used = used + 1
    return used
end

local function text(i)
    local DS = ns.DS
    local line = panel.texts[i]
    if not line then
        line = DS:Text(panel.content, "small", "")
        line:SetJustifyH("LEFT")
        line:SetWordWrap(true)
        panel.texts[i] = line
    end
    return line
end

local texts = 0
local function say(y, value, color)
    texts = texts + 1
    local line = text(texts)
    line:SetWidth(width())
    line:SetText(value)
    ns.DS:SetTextColor(line, color or "textMuted")
    line:ClearAllPoints()
    line:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, y)
    line:Show()
    return y - math.ceil(tonumber(line:GetStringHeight()) or 14) - ns.DS.space.m
end

local function pillTexts(entry, rules, closed, first)
    local list = {}
    if entry.reserved then
        list[#list + 1] = { L["Reserved it"], "goldSoft" }
    end
    if rules.msOs then
        local off = entry.spec == "OS"
        list[#list + 1] = { off and L["Off spec"] or L["Main spec"], off and "textMuted" or "successText" }
    end
    if rules.plusOne then
        list[#list + 1] = { entry.wins == 0 and L["No items yet"]
            or ns.Locale.count(entry.wins, "%d item won", "%d items won"), "textMuted" }
    end
    return list, closed and first
end

-- The item rolled for, the steps, who rolled and the buttons.
local function paintRoll(y, roll)
    local DS = ns.DS
    local rules = ns.RaidRun.rules()
    local decision = ns.RaidRun.decision()
    local leader = ns.RaidRun.isMasterLooter() or UnitIsGroupLeader("player") == true
    local item = placeRow(nextRow(), y, ITEM_ICON + 2 * DS.space.l, ITEM_ICON + 2 * DS.space.l)
    item.box:SetEdge({ qualityColor(roll.id), 0.6 })
    local info = itemInfo(roll.id)
    item.title:SetText(DS:Colored(qualityColor(roll.id), itemName(roll.id, roll.link)))
    local parts = {}
    for _, part in ipairs({ info and info.slot and _G[info.slot] or nil, info and info.subKind or nil,
        ns.RaidRun.current().lastBoss }) do
        if type(part) == "string" and part ~= "" then
            parts[#parts + 1] = part
        end
    end
    item.sub:SetText(table.concat(parts, "  ·  "))
    item.sub:Show()
    item.sub:ClearAllPoints()
    item.sub:SetPoint("TOPLEFT", item.title, "BOTTOMLEFT", 0, -4)
    panel.icon:ClearAllPoints()
    panel.icon:SetPoint("LEFT", item, "LEFT", DS.space.l, 0)
    panel.icon:SetTexture((info and info.icon) or "Interface\\Icons\\INV_Misc_QuestionMark")
    panel.icon:Show()
    y = y - ITEM_ICON - 2 * DS.space.l - DS.space.l
    -- The steps: who may roll is set once it starts; rolling until the
    -- time is up; the winner then, done once given.
    local left = math.max(0, math.ceil((roll.endsAt or 0) - GetTime()))
    local steps = {
        { L["Who can roll"], true },
        { roll.closed and L["Rolling"] or string.format(L["Rolling · %d s"], left), roll.closed },
        { L["Winner"], roll.given ~= nil },
    }
    local stepWidth = math.floor((width() - 2 * DS.space.s) / 3)
    for i, step in ipairs(steps) do
        local box = panel.steps[i]
        box:ClearAllPoints()
        box:SetPoint("TOPLEFT", panel.content, "TOPLEFT", (i - 1) * (stepWidth + DS.space.s), y)
        box:SetSize(stepWidth, 30)
        box.label:SetText(step[1])
        local current = (i == 2 and not roll.closed) or (i == 3 and roll.closed and not roll.given)
        box.box:SetEdge(current and "gold" or "line")
        box.box:SetSurface(current and "open" or "row")
        box.check:SetShown(step[2] == true)
        box.number:SetText(step[2] and "" or tostring(i))
        DS:SetTextColor(box.label, current and "gold" or (step[2] and "text" or "textMuted"))
        box:Show()
    end
    y = y - 30 - DS.space.xl
    panel.whoLabel:ClearAllPoints()
    panel.whoLabel:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, y)
    panel.whoLabel:Show()
    panel.whoCount:SetText(ns.Locale.count(#roll.rolls, "%d player rolled", "%d players rolled"))
    panel.whoCount:ClearAllPoints()
    panel.whoCount:SetPoint("TOPRIGHT", panel.content, "TOPRIGHT", 0, y)
    panel.whoCount:Show()
    y = y - 22
    for i, entry in ipairs(decision.ranked) do
        if i > 10 then
            break
        end
        local line = placeRow(nextRow(), y, 50, 64)
        local first = i == 1 and roll.closed
        line.box:SetEdge(first and "gold" or "line")
        line.box:SetSurface(first and "open" or "row")
        line.number:SetText(tostring(i))
        line.number:ClearAllPoints()
        line.number:SetPoint("LEFT", DS.space.l, 0)
        DS:SetTextColor(line.number, first and "gold" or "textMuted")
        line.number:Show()
        line.class:SetClass(classOf(entry.name) or "WARRIOR")
        line.class:ClearAllPoints()
        line.class:SetPoint("LEFT", 32, 0)
        line.class:Show()
        line.title:SetText(nameText(entry.name) .. (first and ("  " .. DS:Colored("gold", L["WINS"])) or ""))
        line.big:SetText(tostring(entry.roll))
        line.big:ClearAllPoints()
        line.big:SetPoint("RIGHT", -DS.space.l, 0)
        line.big:Show()
        local list = pillTexts(entry, rules)
        pillsAfter(line, line.title, list)
        y = y - 50 - ROW_GAP
    end
    if decision.why then
        local other, winner = decision.why.other, decision.winner
        local because = decision.why.kind == "spec"
            and string.format(L["%s rolled higher (%d), but for off spec. Main spec goes first."],
                firstName(other.name), other.roll)
            or string.format(L[WHY_ITEMS], firstName(other.name), other.roll, other.wins, firstName(winner.name))
        y = say(y - DS.space.s, because, "goldSoft")
    end
    local cant = {}
    for _, name in ipairs(decision.cantRoll) do
        cant[#cant + 1] = string.format(L["%s (didn't reserve it)"], firstName(name))
    end
    local mine = ns.RaidRun.reservers(roll.id)
    if decision.reservedOnly and not mine[ns.selfName] then
        local listed = false
        for _, name in ipairs(decision.cantRoll) do
            listed = listed or name == ns.selfName
        end
        if not listed then
            cant[#cant + 1] = string.format(L["%s (didn't reserve it)"], L["you"])
        end
    end
    if #cant > 0 then
        y = say(y, L["Can't roll:"] .. " " .. table.concat(cant, ", "))
    end
    -- The buttons, right-aligned under it all.
    local giveShown = leader and roll.closed and decision.winner ~= nil and not roll.given
    panel.give:SetShown(giveShown)
    panel.again:SetShown(leader)
    panel.rollMain:SetShown(not leader and not roll.closed)
    panel.rollOff:SetShown(not leader and not roll.closed and rules.msOs)
    local canRoll = not decision.reservedOnly or mine[ns.selfName] == true
    ns.Widgets.setEnabled(panel.rollMain, canRoll)
    ns.Widgets.setEnabled(panel.rollOff, canRoll)
    if giveShown then
        panel.give:SetText(string.format(L["Give to %s"], firstName(decision.winner.name)))
        panel.give:SetWidth(math.max(120, (panel.give:GetFontString() and panel.give:GetFontString():GetStringWidth()
            or 80) + 40))
        ns.Widgets.setEnabled(panel.give, ns.RaidRun.lootWindow() ~= nil and roll.slot ~= nil)
    end
    local previous
    for _, button in ipairs({ panel.give, panel.again, panel.rollOff, panel.rollMain }) do
        if button:IsShown() then
            button:ClearAllPoints()
            if previous then
                button:SetPoint("RIGHT", previous, "LEFT", -DS.space.m, 0)
            else
                button:SetPoint("TOPRIGHT", panel.content, "TOPRIGHT", 0, y - DS.space.s)
            end
            previous = button
        end
    end
    if previous then
        y = y - DS.size.buttonHeight - DS.space.l
    end
    if roll.given then
        y = say(y, string.format(L["Given to %s."], firstName(roll.given)), "successText")
    end
    return y
end

-- The loot window's items for the master looter, each to roll for.
local function paintLootWindow(y, items)
    local DS = ns.DS
    y = say(y, L["In the loot window:"])
    for _, entry in ipairs(items) do
        local line = placeRow(nextRow(), y, 40)
        line.title:SetText(DS:Colored(qualityColor(entry.id, entry.quality), itemName(entry.id, entry.link)))
        line.button:SetText(L["Roll"])
        line.button:ClearAllPoints()
        line.button:SetPoint("RIGHT", -DS.space.s, 0)
        line.button:Show()
        line.button:SetScript("OnClick", function()
            ns.RaidRun.startRoll(entry)
        end)
        line.title:SetPoint("RIGHT", line.button, "LEFT", -DS.space.s, 0)
        y = y - 40 - ROW_GAP
    end
    return y
end

local function paintNowRolling(y)
    local roll = ns.RaidRun.roll()
    local items = ns.RaidRun.lootWindow()
    if roll then
        y = paintRoll(y, roll)
    end
    if items and #items > 0 and (not roll or roll.given or roll.closed) then
        y = paintLootWindow(y - ns.DS.space.m, items)
    end
    if not roll and not (items and #items > 0) then
        local rules = ns.RaidRun.rules()
        local master = ns.RaidRun.isMasterLooter()
        y = say(y, L[rules.needGreed and "Need / Greed: everyone rolls in WoW's own loot window."
            or (master and "Open a boss's loot to roll for its items here."
                or "Nothing to roll for right now. The leader starts a roll here once a boss's loot is open.")])
    end
    return y
end

local function paintLog(y)
    local DS = ns.DS
    local log = ns.RaidRun.current().log
    if #log == 0 then
        return say(y, L["No loot yet. Rare and epic items anyone gets show here."])
    end
    for i = #log, math.max(1, #log - MAX_ROWS + 1), -1 do
        local entry = log[i]
        local line = placeRow(nextRow(), y, 46)
        line.box:SetShown(false)
        line.title:SetText(DS:Colored(qualityColor(entry.id), itemName(entry.id, entry.link)))
        line.right:SetText(entry.boss or "")
        DS:SetTextColor(line.right, "textMuted")
        line.right:ClearAllPoints()
        line.right:SetPoint("TOPRIGHT", -DS.space.xs, -8)
        line.right:Show()
        local how = ({ R = L["reserved"], MS = L["main spec"], OS = L["off spec"] })[entry.how]
        local parts = { nameText(entry.name) }
        if how then
            parts[#parts + 1] = how
        end
        if entry.roll then
            parts[#parts + 1] = string.format(L["rolled %d"], entry.roll)
        end
        line.sub:SetText(table.concat(parts, "  ·  "))
        line.sub:Show()
        line.sub:ClearAllPoints()
        line.sub:SetPoint("TOPLEFT", line.title, "BOTTOMLEFT", 0, -4)
        line.title:SetPoint("TOPLEFT", DS.space.xs, -8)
        y = y - 46
    end
    return y
end

local function paintReserves(y)
    local DS = ns.DS
    local rules = ns.RaidRun.rules()
    if not rules.softReserve then
        panel.reserve:Hide()
        return say(y, L["This raid has no soft reserves."])
    end
    local mine = ns.RaidRun.myReserves()
    local locked = ns.RaidRun.reservesLocked()
    panel.reserve:ClearAllPoints()
    panel.reserve:SetPoint("TOPRIGHT", panel.content, "TOPRIGHT", 0, y)
    panel.reserve:SetShown(not locked)
    panel.mine:SetText(string.format(L["Your reserves: %d of %d"], #mine, rules.reserves))
    panel.mine:ClearAllPoints()
    panel.mine:SetPoint("LEFT", panel.content, "TOPLEFT", 0, y - DS.size.smallButton / 2)
    panel.mine:Show()
    y = y - DS.size.smallButton - DS.space.l
    y = say(y, locked and L["Reserves are locked: the first boss is down."]
        or L["Reserves lock once the first boss is down."])
    local run = ns.RaidRun.current()
    local items, order = {}, {}
    local function add(id, name)
        if not items[id] then
            items[id] = {}
            order[#order + 1] = id
        end
        items[id][#items[id] + 1] = name
    end
    for _, id in ipairs(mine) do
        add(id, ns.selfName)
    end
    for name, ids in pairs(run.reserves) do
        for _, id in ipairs(ids) do
            add(id, name)
        end
    end
    local rolling = ns.RaidRun.roll()
    for _, id in ipairs(order) do
        local line = placeRow(nextRow(), y, 58)
        line.title:SetText(DS:Colored(qualityColor(id), itemName(id)))
        local given
        for _, entry in ipairs(run.log) do
            if entry.id == id then
                given = entry.name
            end
        end
        local deciding = rolling and rolling.id == id and not rolling.given
        line.box:SetEdge(deciding and "cardChosen" or "line")
        line.right:SetText(deciding and L["Deciding"] or (given and string.format(L["Given to %s"], firstName(given)))
            or L["Not dropped yet"])
        DS:SetTextColor(line.right, deciding and "gold" or (given and "successText" or "textMuted"))
        line.right:ClearAllPoints()
        line.right:SetPoint("TOPRIGHT", -DS.space.l, -8)
        line.right:Show()
        line.title:SetPoint("TOPLEFT", DS.space.l, -8)
        local names = {}
        for i, name in ipairs(items[id]) do
            if i <= 3 then
                names[i] = { firstName(name), "goldSoft" }
            end
        end
        pillsAfter(line, line.title, names)
        y = y - 58 - ROW_GAP
    end
    local none = {}
    for _, member in ipairs(ns.RaidRun.members()) do
        local has = member.self and #mine > 0 or (run.reserves[member.name] and #run.reserves[member.name] > 0)
        if not has then
            none[#none + 1] = firstName(member.name)
        end
    end
    if #order == 0 then
        y = say(y, locked and L["Nobody reserved anything."]
            or L["Nobody reserved anything yet. Players with Forever Groups reserve items here."])
    elseif #none > 0 and not locked then
        local waiting = ns.Locale.mark({ "%d player hasn't reserved anything yet: %s",
            "%d players haven't reserved anything yet: %s" })
        y = say(y, string.format(L[waiting[#none == 1 and 1 or 2]], #none, table.concat(none, ", ")))
    end
    return y
end

local function paintWins(y)
    local DS = ns.DS
    local rules = ns.RaidRun.rules()
    local wins = ns.RaidRun.wins()
    local list = {}
    for _, member in ipairs(ns.RaidRun.members()) do
        list[#list + 1] = { name = member.name, class = member.class, wins = wins[member.name] or 0 }
    end
    table.sort(list, function(a, b)
        if a.wins ~= b.wins then
            return a.wins < b.wins
        end
        return a.name < b.name
    end)
    if rules.plusOne then
        y = say(y, L["Higher in the list goes first."])
    end
    for _, entry in ipairs(list) do
        local line = placeRow(nextRow(), y, 34, 34)
        line.box:SetShown(false)
        line.class:SetClass(entry.class or "WARRIOR")
        line.class:ClearAllPoints()
        line.class:SetPoint("LEFT", DS.space.xs, 0)
        line.class:Show()
        line.title:SetText(nameText(entry.name))
        line.right:SetText(entry.wins == 0 and L["none yet"] or ns.Locale.count(entry.wins, "%d item", "%d items"))
        DS:SetTextColor(line.right, entry.wins == 0 and "successText" or "text")
        line.right:ClearAllPoints()
        line.right:SetPoint("RIGHT", -DS.space.xs, 0)
        line.right:Show()
        y = y - 34
    end
    return y
end

local function hideBody()
    for _, item in ipairs(panel.rows) do
        item:Hide()
    end
    for _, line in ipairs(panel.texts) do
        line:Hide()
    end
    for _, step in ipairs(panel.steps) do
        step:Hide()
    end
    for _, part in ipairs({ panel.icon, panel.whoLabel, panel.whoCount, panel.give, panel.again, panel.rollMain,
        panel.rollOff, panel.reserve, panel.mine }) do
        part:Hide()
    end
end

local function paint()
    used, texts = 0, 0
    hideBody()
    local DS = ns.DS
    local master = ns.RaidRun.isMasterLooter()
    local rules = ns.RaidRun.rules()
    local leader
    for _, member in ipairs(ns.RaidRun.members()) do
        if member.leader then
            leader = member.name
        end
    end
    panel.subtitle:SetText(rules.needGreed and L["Need / Greed"] or (master and L["you hand it out"])
        or string.format(L["%s hands it out"], firstName(leader or "")))
    panel.tabs:Select(tab())
    local y = 0
    local chosen = tab()
    if chosen == 1 then
        y = paintNowRolling(y)
    elseif chosen == 2 then
        y = paintLog(y)
    elseif chosen == 3 then
        y = paintReserves(y)
    else
        y = paintWins(y)
    end
    panel.scroll:SetContentHeight(-y + DS.space.l)
end

-- What may be reserved here: WoW's menu with the bosses' items, a tick on
-- the player's own.
local function reserveMenu(_, root)
    local mine = {}
    for _, id in ipairs(ns.RaidRun.myReserves()) do
        mine[id] = true
    end
    local list = ns.RaidRun.reservable()
    if #list == 0 then
        root:CreateTitle(L["No items known yet: they show once they drop."])
        return
    end
    for _, boss in ipairs(list) do
        root:CreateTitle(boss.boss)
        for _, item in ipairs(boss.items) do
            root:CreateCheckbox(ns.DS:Colored(qualityColor(item.id, item.quality), itemName(item.id, nil, item.name)),
                function()
                    return mine[item.id] == true
                end, function()
                    if ns.RaidRun.reservesLocked() then
                        ns.Log.info("Reserves are locked: the first boss is down.")
                    elseif not ns.RaidRun.toggleReserve(item.id) then
                        ns.Log.info("You reserved as many items as this raid allows; take one off first.")
                    end
                    ns.Window.refresh()
                end)
        end
    end
end

local function newStep(parent)
    local DS = ns.DS
    local step = CreateFrame("Frame", nil, parent)
    step.box = DS:Box(step, "row", "line", "medium")
    step.badge = CreateFrame("Frame", nil, step)
    step.badge:SetSize(16, 16)
    step.badge:SetPoint("LEFT", DS.space.s, 0)
    DS:Box(step.badge, { "success", 1 }, "none", 8)
    step.number = DS:Text(step.badge, "tiny", "")
    DS:SetTextColor(step.number, "textOnGold")
    step.number:SetPoint("CENTER")
    step.check = step.badge:CreateTexture(nil, "OVERLAY")
    step.check:SetTexture(DS.assets.checkMark)
    step.check:SetPoint("TOPLEFT", 2, -2)
    step.check:SetPoint("BOTTOMRIGHT", -2, 2)
    step.label = DS:Text(step, "smallBold", "")
    step.label:SetPoint("LEFT", step.badge, "RIGHT", DS.space.s, 0)
    return step
end

local function build(column)
    local DS = ns.DS
    frame = CreateFrame("Frame", "ForeverGroupsLootFrame", column)
    frame:SetAllPoints(column)
    frame:Hide()
    panel.title = DS:Text(frame, "windowTitle", L["Loot"])
    panel.title:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -TOP)
    panel.subtitle = DS:Text(frame, "body", "")
    DS:SetTextColor(panel.subtitle, "textMuted")
    panel.subtitle:SetPoint("BOTTOMLEFT", panel.title, "BOTTOMRIGHT", DS.space.m, 1)
    panel.help = CreateFrame("Button", nil, frame)
    panel.help:SetSize(26, 26)
    panel.help:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -TOP + 4)
    DS:Box(panel.help, "field", "border", 13)
    panel.help.label = DS:Text(panel.help, "bodyBold", "?")
    DS:SetTextColor(panel.help.label, "gold")
    panel.help.label:SetPoint("CENTER")
    DS:Tooltip(panel.help, "Loot", "Main spec: /roll (1-100), off spec: /roll 99. With soft reserves only the "
        .. "players who reserved an item roll for it (anyone when nobody did). With +1 per item, fewer items "
        .. "won this raid goes first, then main spec before off spec, then the highest roll.")
    panel.tabs = DS:CreateTabs(frame, TABS, { width = width(), height = 34, gap = 0, onSelect = function(index)
        ns.charDb.lootTab = index
        ns.Window.refresh()
    end })
    panel.tabs:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD - 15, TABS_Y)
    panel.rule = frame:CreateTexture(nil, "ARTWORK")
    panel.rule:SetColorTexture(DS:Color("line"))
    panel.rule:SetHeight(1)
    panel.rule:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, TABS_Y - 34)
    panel.rule:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, TABS_Y - 34)
    panel.scroll = DS:CreateScrollArea(frame)
    panel.scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, BODY_Y)
    panel.scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD, 8)
    panel.content = panel.scroll.content
    panel.content:SetWidth(width())
    panel.rows, panel.texts, panel.steps = {}, {}, {}
    for i = 1, 3 do
        panel.steps[i] = newStep(panel.content)
    end
    panel.icon = panel.content:CreateTexture(nil, "OVERLAY")
    panel.icon:SetSize(ITEM_ICON, ITEM_ICON)
    panel.whoLabel = DS:CreateFieldLabel(panel.content, "Who gets it")
    panel.whoCount = DS:Text(panel.content, "small", "")
    panel.give = DS:CreateButton(panel.content, "Give", "primary")
    panel.give:SetScript("OnClick", function()
        local ok, why = ns.RaidRun.give()
        if not ok and why then
            ns.Log.info("Can't give the item: %s.", L[why])
        end
    end)
    panel.again = DS:CreateButton(panel.content, "Roll again", "secondary")
    panel.again:SetScript("OnClick", function()
        ns.RaidRun.rollAgain()
    end)
    panel.rollMain = DS:CreateButton(panel.content, "Roll", "primary")
    panel.rollMain:SetScript("OnClick", function()
        ns.RaidRun.rollMine(false)
    end)
    DS:Tooltip(panel.rollMain, "Roll", "Rolls 1-100 for your main spec.")
    panel.rollOff = DS:CreateButton(panel.content, "Off spec", "secondary")
    panel.rollOff:SetScript("OnClick", function()
        ns.RaidRun.rollMine(true)
    end)
    DS:Tooltip(panel.rollOff, "Off spec", "Rolls 1-99: a main spec roll goes first.")
    panel.mine = DS:Text(panel.content, "smallBold", "")
    local ok, reserve = pcall(CreateFrame, "DropdownButton", nil, panel.content)
    if ok and reserve and type(reserve.SetupMenu) == "function" then
        reserve:SetSize(150, DS.size.smallButton)
        DS:Box(reserve, "field", "border", "medium")
        DS:Hover(reserve, "control", "medium")
        reserve.label = DS:Text(reserve, "smallBold", L["Reserve an item"])
        DS:SetTextColor(reserve.label, "gold")
        reserve.label:SetPoint("CENTER")
        ns.OwnMenu.setup(reserve, function(owner, root)
            ns.WindowParts.scaleMenu(root)
            reserveMenu(owner, root)
        end)
    else
        reserve = CreateFrame("Frame", nil, panel.content)
        reserve:SetSize(1, 1)
    end
    panel.reserve = reserve
    hideBody()
end

function LootPanel.attach(column)
    build(column)
end

function LootPanel.frame()
    return frame
end

function LootPanel.reserveButton()
    return panel.reserve
end

-- Shows the loot in the right column while the player is in a raid on the
-- Raids tab; returns whether it shows.
function LootPanel.refresh()
    if not frame then
        return false
    end
    local shown = ns.WindowParts.currentTab() == "raids" and ns.RaidRun.showing()
    frame:SetShown(shown)
    if shown then
        paint()
    end
    return shown
end

ns.LootPanel = LootPanel
