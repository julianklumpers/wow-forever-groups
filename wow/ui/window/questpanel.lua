local _, ns = ...

local L = ns.L

local W = ns.WindowParts
local Widgets = ns.Widgets
local ui = W.ui

-- A questing group in the middle of the Quests tab, as the dungeon group's
-- panel (W.layoutGroupPanel) and with its portrait cards: "Your group" with
-- the quest, Forming / Complete / Done with "3 of 4", a line saying what
-- goes on, a place per player the quest asks for (whether they have the
-- quest and how far they are with it, in its zone or far away), and under
-- them who still lacks the quest with Share quest.
local CARD_GAP = W.SPACE.ml
local LACKING_HEIGHT = 56
local ZONE_MAP = 3
local FORMING = ns.Locale.mark({ state = "Forming",
    line = "Players are joining. Forever Groups shares the quest with whoever lacks it." })
local COMPLETE = ns.Locale.mark({ state = "Complete",
    line = "Your group is complete. Do the quest together and turn it in when it's ready." })
local DONE = ns.Locale.mark({ state = "Done", line = "Your shared quests are done." })
local LACKS = ns.Locale.mark({ one = "%s lacks the quest.", more = "%s lack the quest." })

local function call(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, value = pcall(fn, ...)
    if ok and not ns.isSecret(value) then
        return value
    end
    return nil
end

-- The zone a unit is in: its map, up to the zone a cave or town lies in.
local function zoneOf(unit)
    local map = C_Map and call(C_Map.GetBestMapForUnit, unit)
    local info = map and call(C_Map.GetMapInfo, map)
    for _ = 1, 4 do
        if not (type(info) == "table" and info.mapType and info.mapType > ZONE_MAP and info.parentMapID) then
            break
        end
        info = call(C_Map.GetMapInfo, info.parentMapID)
    end
    return type(info) == "table" and info.name or nil
end

-- The quest as the quest log lists it ({ title, zone, level }), or nil
-- once it is gone from the log.
local function questEntry(questId)
    for _, quest in ipairs(ns.Quests.groupQuests()) do
        if quest.questID == questId then
            return quest
        end
    end
    return nil
end

local function unitOnQuest(unit, questId)
    local value = C_QuestLog and call(C_QuestLog.IsUnitOnQuest, unit, questId)
    return value == true
end

-- A member's quest: their report (members with Forever Groups), else
-- whether WoW sees them on it; false: they lack it, nil: not known (WoW
-- can't see a player far away on a quest).
local function memberQuest(member, questId)
    local report = ns.QuestGroup.reportOf(member.name)
    if report then
        return report[questId] or false
    end
    if unitOnQuest(member.unit, questId) then
        return { done = 0, total = 0 }
    end
    if call(UnitIsVisible, member.unit) == true then
        return false
    end
    return nil
end

-- The places: the player first, then the party, then the open ones up to
-- the quest's size. Each { name, class, unit, self, leader, quest }.
function W.questGroupPlaces(group)
    local questId = group.core and group.core[1] or group.quests[1]
    local mine = group.turnedIn[questId] and { turnedIn = true } or ns.QuestGroup.progressOf(questId)
    local places = { { name = ns.selfName, class = ns.Party.playerClass(), unit = "player", self = true,
        leader = call(UnitIsGroupLeader, "player") == true, quest = mine or false } }
    for _, member in ipairs(ns.Party.members() or {}) do
        places[#places + 1] = { name = member.name, class = member.classToken, unit = member.unit,
            role = member.wowRole, leader = call(UnitIsGroupLeader, member.unit) == true,
            quest = memberQuest(member, questId) }
    end
    local found = #places
    local total = math.min(5, math.max(group.size or 5, found))
    return places, found, total, questId
end

-- What the place says about the quest: a note and its colour.
local function questNote(quest)
    if quest == nil then
        return nil
    elseif quest == false then
        return { text = L["Needs the quest"], color = "levelHard" }
    elseif quest.turnedIn then
        return { text = L["Turned in"], color = "successText" }
    elseif quest.complete then
        return { text = L["Complete"], color = "successText" }
    elseif (quest.total or 0) > 0 then
        return { text = string.format(L["%d of %d done"], quest.done, quest.total), color = "goldSoft" }
    end
    return { text = L["Has the quest"], color = "goldSoft" }
end

local function paintMember(card, place, zone, width)
    local DS = ns.DS
    local specIndex
    if place.self then
        local current = ns.Spec.current()
        specIndex = current and current.index
    else
        specIndex = ns.Spec.indexOf(place.name)
    end
    local status
    local where = zone and zoneOf(place.unit)
    if where then
        status = where == zone and { text = L["In zone"], color = "success" }
            or { text = L["Far away"], color = "levelHard" }
    end
    local note = questNote(place.quest)
    return W.paintPortrait(card, { role = place.role or "D", kind = "member", panel = true,
        member = { role = place.role or "D", name = place.name, self = place.self, classToken = place.class,
            specIndex = specIndex },
        title = place.self and L["You"] or place.name, titleColor = { DS:ClassColor(place.class) },
        titleIcon = place.class, crown = place.leader, statusRoom = true, status = status,
        notes = note and { note } or nil }, width)
end

local function paintOpen(card, width)
    return W.paintPortrait(card, { role = "D", kind = "open", plus = true, statusRoom = true,
        title = L["Open place"], sub = L["Any class"], subColor = "textDim" }, width)
end

-- "Mira", "Mira and Grom", "Mira, Grom and Kael".
local function nameList(names)
    if #names == 1 then
        return names[1]
    end
    return table.concat(names, ", ", 1, #names - 1) .. " " .. L["and"] .. " " .. names[#names]
end

function W.hideQuestPanel()
    local panel = ui.groupPanel
    if panel and panel.lacking then
        panel.lacking:Hide()
    end
end

-- Lays the panel out from y for the questing group; returns the new y.
function W.layoutQuestPanel(y, group)
    local DS = ns.DS
    local panel = ui.groupPanel
    local places, found, total, questId = W.questGroupPlaces(group)
    local done = ns.QuestGroup.isDone()
    local texts = (done and DONE) or (found >= total and COMPLETE) or FORMING
    local look = DS.statusLooks[(done or found >= total) and "success" or "gold"]
    panel.header.title:SetText(L["Your group"])
    W.place(panel.header, W.PAD, y - 2)
    panel.header:SetWidth(math.ceil(19 + (panel.header.title:GetStringWidth() or 121)))
    panel.header:Show()
    local entry = questEntry(questId)
    panel.dungeon:SetStyle(entry and entry.level and DS:QuestLevelColorName(ns.Party.playerLevel() or 1, entry.level)
        or "gold")
    panel.dungeon:SetText(entry and entry.title or ns.Quests.titleOf(questId) or "")
    panel.dungeon:ClearAllPoints()
    panel.dungeon:SetPoint("LEFT", panel.header, "RIGHT", DS.space.m, 2)
    panel.dungeon:Show()
    local state = L[texts.state]
    if texts == FORMING and group.startedAt then
        state = state .. "  ·  " .. Widgets.formatTime(GetServerTime() - group.startedAt)
    end
    panel.state.text:SetText(state)
    DS:SetTextColor(panel.state.text, look.title)
    panel.state.dot:SetVertexColor(DS:Color(look.dot))
    panel.state.box:SetSurface({ look.dot, DS.alpha.tintFill })
    panel.state:SetWidth(math.ceil(panel.state.text:GetStringWidth() or 59) + 35)
    panel.count.text:SetText(string.format(L["%d of %d"], math.min(found, total), total))
    panel.count:ClearAllPoints()
    panel.count:SetPoint("TOPRIGHT", W.content, "TOPRIGHT", W.RIGHT_OFFSET, y + 1)
    panel.count:Show()
    panel.state:ClearAllPoints()
    panel.state:SetPoint("RIGHT", panel.count, "LEFT", -DS.space.s, 0)
    panel.state:Show()
    y = y - 36
    panel.line:SetText(L[texts.line])
    W.place(panel.line, W.PAD, y)
    panel.line:Show()
    y = y - 31

    local zone = entry and entry.zone
    local columns = W.columns(W.PLACES_PER_ROW, CARD_GAP)
    local height = 0
    for i, card in ipairs(panel.cards) do
        W.closeClassCard(card)
        card.wishSlot = nil
        if i <= total then
            card.sizeWidth = columns[#columns].width
            card.portraitSize = DS.size.portraitGroup
            local place = places[i]
            local cardHeight = place and paintMember(card, place, zone, columns[i].width)
                or paintOpen(card, columns[i].width)
            Widgets.setEnabled(card, false)
            card:EnableMouse(false)
            height = math.max(height, cardHeight)
            W.place(card, columns[i].x, y)
            card:Show()
        else
            card:Hide()
        end
    end
    y = y - height - W.SPACE.l

    local lacking = {}
    for _, place in ipairs(places) do
        if not place.self and place.quest == false then
            lacking[#lacking + 1] = place.name
        end
    end
    local box = panel.lacking
    box:SetShown(#lacking > 0 and not done)
    if box:IsShown() then
        box:SetSize(W.CONTENT, LACKING_HEIGHT)
        W.place(box, W.PAD, y)
        box.questId = questId
        box.text:SetText(string.format(L[#lacking == 1 and LACKS.one or LACKS.more],
            nameList(lacking)))
        box.text:SetPoint("RIGHT", box.share, "LEFT", -DS.space.l, 0)
        Widgets.setEnabled(box.share, ns.QuestShare.canShare(questId))
        y = y - LACKING_HEIGHT - W.SPACE.l
    end
    return y
end

-- Builds the lacking row; after W.buildGroupPanel.
function W.buildQuestPanel()
    local DS = ns.DS
    local box = CreateFrame("Frame", nil, W.content)
    DS:Box(box, "row", "line", "card")
    box.icon = DS:QuestMark(box)
    DS:SetQuestMark(box.icon, "get")
    box.icon:SetPoint("LEFT", 16, 0)
    box.text = DS:Text(box, "body", "")
    box.text:SetPoint("LEFT", box.icon, "RIGHT", DS.space.m, 0)
    box.text:SetJustifyH("LEFT")
    box.text:SetWordWrap(false)
    box.share = DS:CreateButton(box, "Share quest", "secondary", nil, DS.size.smallButton)
    box.share.label:SetFontObject(DS:GetFont("smallBold"))
    DS:SetTextColor(box.share.label, "gold")
    box.share:SetPoint("RIGHT", -16, 0)
    box.share:SetScript("OnClick", function()
        if box.questId then
            ns.QuestShare.share(box.questId)
        end
    end)
    Widgets.tooltip(box.share, "Share quest", "Offers this quest to your party. Only in a party.")
    box:Hide()
    ui.groupPanel.lacking = box
end
