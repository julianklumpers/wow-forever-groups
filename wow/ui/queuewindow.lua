local _, ns = ...

local L = ns.L

local Widgets = ns.Widgets
local Dungeons = ns.Dungeons
local Playstyles = ns.Playstyles

-- Who is looking right now: Forever Groups players in the queue, and the solo
-- players listed in WoW's Group Finder for the dungeons you are looking for.
local QueueWindow = {}

local WIDTH = ns.DS.size.columnRight

local frame
local sections = {}
local wheelSearching = false
local wheelBlocked = false
-- "dungeons" or "quests": the main window's tab when the window opened.
local mode = "dungeons"
local setMode
local paintFilterButton
local openPlaces

-- The group quests this player is looking for: the questing queue's, else
-- the ones ticked on the Quests tab; as a set of quest keys.
function QueueWindow.wantedQuests()
    local entry = ns.questEngine and ns.questEngine.myEntry
    local keys = entry and entry.dungeons or (ns.WindowParts.tickedQuestKeys and ns.WindowParts.tickedQuestKeys()) or {}
    local wanted = {}
    for _, key in ipairs(keys) do
        wanted[key] = true
    end
    return wanted
end

-- The zones of those quests (zone name => true) and as a list. With
-- forLevel and no such quest, every zone the Group Finder suggests for the
-- player's level instead, so the window shows questing there; with a quest
-- ticked only its zone, as the Group Finder cannot tell who does which quest.
local function zonesOf(wanted, forLevel)
    local set, list = {}, {}
    local function add(zone)
        zone = ns.LfgList.zoneName(zone)
        if zone and not set[zone] then
            set[zone] = true
            list[#list + 1] = zone
        end
    end
    -- In the quest log's order, then the others.
    for _, quest in ipairs(ns.Quests.groupQuests()) do
        if wanted[quest.key] then
            add(quest.zone)
        end
    end
    local others = {}
    for key in pairs(wanted) do
        others[#others + 1] = key
    end
    table.sort(others)
    for _, key in ipairs(others) do
        local quest = ns.Quests.forKey(key)
        add(quest and quest.zone)
    end
    if forLevel and #list == 0 then
        for _, zone in ipairs(ns.LfgList.zonesForLevel(ns.Party.playerLevel() or 1)) do
            add(zone)
        end
    end
    return set, list
end

-- The raid's attunement on the Raids tab counts the players looking for its
-- dungeons and quests: their Group Finder searches, when older than `age`
-- seconds or not covering them. Its dungeons go into the dungeon search
-- (LfgList's searchParts), its zones along with the Quests tab's.
-- A dungeon search for the Raids tab: never while one is on its way (its
-- answer would be thrown away), nor again within RAID_DUNGEON_AGE s of the
-- last when that covered these dungeons, whatever `age` (0 from a tab click).
local RAID_DUNGEON_AGE = 10

local function searchDungeons(dungeons, age)
    if #dungeons == 0 or ns.LfgList.isSearching() then
        return false
    end
    local stale = ns.LfgList.secondsSinceSearch() >= math.max(age, RAID_DUNGEON_AGE)
    for _, id in ipairs(dungeons) do
        stale = stale or not ns.LfgList.isSearched(id)
    end
    return stale and ns.LfgList.search() or false
end

local function searchAttunementDungeons(age)
    return searchDungeons((ns.WindowParts.attunementSearch()), age)
end

-- The raid looked for or chosen, when WoW keeps it among the dungeons
-- (Upper Blackrock Spire): its dungeon, in a list.
local function chosenRaidDungeons()
    local raid = ns.Raids.get(ns.RaidFinder.raid() or ns.WindowParts.chosenRaid())
    return raid and raid.dungeon and { raid.dungeon } or {}
end

local function searchAttunementZones(age)
    local _, zones = ns.WindowParts.attunementSearch()
    local stale = #zones > 0 and ns.LfgList.secondsSinceZoneSearch() >= age
    for _, zone in ipairs(zones) do
        stale = stale or not QueueWindow.questCountsKnown(zone)
    end
    if not stale then
        return false
    end
    local set, list = zonesOf(QueueWindow.wantedQuests(), true)
    for _, name in ipairs(zones) do
        local zone = ns.LfgList.zoneName(name)
        if not set[zone] then
            set[zone], list[#list + 1] = true, zone
        end
    end
    return ns.LfgList.searchZones(list)
end

-- Searches the Group Finder for what the window shows when its results are
-- older than `age` seconds; only from player input.
-- subject: "dungeons", "quests" or "battlegrounds"; the window's own by
-- default.
function QueueWindow.searchIfStale(age, subject)
    subject = subject or mode
    if subject == "raids" then
        -- Not attuned yet, the attunement's dungeons come before the raids;
        -- so does a chosen raid WoW keeps among the dungeons.
        if searchAttunementDungeons(age) or searchDungeons(chosenRaidDungeons(), age) then
            return true
        end
        if ns.LfgList.secondsSinceRaidSearch() >= age and ns.LfgList.searchRaids() then
            return true
        end
        return searchDungeons(ns.RaidFinder.dungeonIds(), age) or searchAttunementZones(age)
    end
    if subject == "battlegrounds" then
        if ns.LfgList.secondsSinceBattlegroundSearch() < age then
            return false
        end
        return ns.LfgList.searchBattlegrounds()
    end
    if subject ~= "quests" then
        return ns.LfgList.searchIfStale(age)
    end
    local _, zones = zonesOf(QueueWindow.wantedQuests(), true)
    return ns.LfgList.zonesStale(zones, age) and ns.LfgList.searchZones(zones)
end

-- Every click or scroll in this window is player input, so it can refresh
-- the Group Finder results when they are older than `age` seconds.
local function onInput(age)
    if not ns.Input.run() then
        QueueWindow.searchIfStale(age)
    end
end

-- "RoL, WC, DM", or the first few and "+N" for a long list, so a row stays
-- one line.
local MAX_NAMES = 3

local function shortNames(ids)
    local names = {}
    for i, id in ipairs(ids) do
        if i > MAX_NAMES and #ids > MAX_NAMES + 1 then
            names[#names + 1] = "+" .. (#ids - MAX_NAMES)
            break
        end
        local dungeon = Dungeons.get(id)
        names[#names + 1] = dungeon and dungeon.short or id
    end
    return table.concat(names, ", ")
end

-- "Hogger", or "Hogger +2" for more quests, so a row stays one line.
local function shortQuests(keys)
    if #keys == 0 then
        return ""
    end
    local first = ns.Quests.nameOf(keys[1])
    return #keys > 1 and string.format("%s +%d", first, #keys - 1) or first
end

-- The Dungeons column: dungeons, for quests the quests (Forever Groups) or
-- the zones (WoW's Group Finder), for battlegrounds their short names.
local function areaText(ids, zones, battlegrounds, raids)
    if mode == "raids" then
        local names = {}
        for i, id in ipairs(raids or {}) do
            local raid = ns.Raids.get(id)
            names[i] = raid and raid.short or tostring(id)
        end
        return table.concat(names, ", ")
    end
    if mode == "battlegrounds" then
        local names = {}
        for i, id in ipairs(battlegrounds or ids or {}) do
            local battleground = ns.Battlegrounds.get(ns.Battlegrounds.parseKey(id) or id)
            names[i] = battleground and battleground.short or tostring(id)
        end
        return table.concat(names, ", ")
    end
    if mode ~= "quests" then
        return shortNames(ids or {})
    end
    if zones then
        return table.concat(zones, ", ")
    end
    return shortQuests(ids or {})
end

-- The same, written out in full, for a tooltip: "The Deadmines, Wailing
-- Caverns".
local function areaFull(areas)
    local ids, zones, battlegrounds = areas.ids or {}, areas.zones, areas.battlegrounds
    local names = {}
    if mode == "raids" then
        for _, id in ipairs(areas.raids or {}) do
            names[#names + 1] = ns.Raids.name(id)
        end
    elseif mode == "battlegrounds" then
        for _, id in ipairs(battlegrounds or ids) do
            names[#names + 1] = ns.Battlegrounds.name(ns.Battlegrounds.parseKey(id) or id) or tostring(id)
        end
    elseif mode == "quests" and zones then
        names = zones
    else
        for _, id in ipairs(ids) do
            names[#names + 1] = mode == "quests" and ns.Quests.nameOf(id) or Dungeons.name(id)
        end
    end
    return table.concat(names, ", ")
end

local function sharesDungeon(ids, wanted)
    for _, id in ipairs(ids or {}) do
        if wanted[id] then
            return true
        end
    end
    return false
end

-- What the Group Finder lists for the window's subject: the dungeon
-- listings for the wanted dungeons, or the zone listings ("Quests & Zones")
-- in the zones of the wanted quests. Returns the listings and a match test.
local function sameBracket(listing)
    return ns.Battlegrounds.sameBracket(listing.level, ns.Party.playerLevel())
end

local function finderSource(subject)
    if subject == "raids" then
        local wanted = QueueWindow.wantedRaids()
        return ns.LfgChat.merge((ns.LfgList.raidListings()), "raids"), function(listing)
            return sharesDungeon(listing.raids, wanted)
        end
    end
    if subject == "battlegrounds" then
        local wanted = QueueWindow.wantedBattlegrounds()
        return (ns.LfgList.battlegroundListings()), function(listing)
            return sharesDungeon(listing.battlegrounds, wanted) and sameBracket(listing)
        end
    end
    if subject == "quests" then
        local zones = zonesOf(QueueWindow.wantedQuests(), true)
        return ns.LfgChat.merge((ns.LfgList.zoneListings()), "zones"), function(listing)
            return sharesDungeon(listing.zones, zones)
        end
    end
    local wanted = QueueWindow.wantedDungeons()
    return ns.LfgChat.merge((ns.LfgList.listings()), "dungeons"), function(listing)
        return sharesDungeon(listing.dungeons, wanted)
    end
end

-- The dungeons this player is looking for: the queue entry's, else the ones
-- ticked in the main window.
function QueueWindow.wantedDungeons()
    local entry = ns.engine and ns.engine.myEntry
    local ids = entry and entry.dungeons or ns.Window.selectedDungeonIds()
    local wanted = {}
    for _, id in ipairs(ids) do
        wanted[id] = true
    end
    return wanted
end

-- The raid chosen in the main window (or searched for).
function QueueWindow.wantedRaids()
    local raid = ns.RaidFinder.raid() or ns.WindowParts.chosenRaid()
    return raid and { [raid] = true } or {}
end

-- The battlegrounds ticked in the main window.
function QueueWindow.wantedBattlegrounds()
    local wanted = {}
    for _, id in ipairs(ns.Window.selectedBattlegroundIds()) do
        wanted[id] = true
    end
    return wanted
end

local function isQuests(subject)
    return subject == "quests" or subject == "quest"
end

-- Playstyles are for dungeons only; quest and battleground listings are
-- never filtered on it.
local function styleFits(listing, subject)
    return isQuests(subject) or subject == "battlegrounds" or ns.Playstyle.fits(listing.playstyle, ns.Playstyle.mine())
end

-- Whether a listed group has room left: ten for a group of ten.
local function hasRoom(listing)
    local size = listing.dungeons and ns.GroupSize.forDungeons(listing.dungeons).size or 5
    return (listing.members or 1) < size
end

-- Listed groups (not solo, not full) for the wanted dungeons (or, with
-- subject "quests", in the zones of the wanted quests).
function QueueWindow.groupFinderGroups(subject)
    local listings, matches = finderSource(subject)
    local result = {}
    if not ns.Features.groupFinder() then
        return result
    end
    for _, listing in ipairs(listings) do
        local room
        if subject == "battlegrounds" or subject == "raids" then
            room = (listing.open or 0) > 0
        else
            room = hasRoom(listing)
        end
        if not listing.solo and room and listing.leader ~= ns.selfName
            and matches(listing) and styleFits(listing, subject) then
            result[#result + 1] = listing
        end
    end
    return result
end

-- Listed groups for the given dungeons ({ [id] = true }) that still need one
-- of the player's roles; empty without roles, with the Group Finder off, or
-- when the player would like to lead (then they build their own group).
-- subject "quests": wanted is a set of quest keys, matched by their zones.
local function needingMe(wanted, subject, roles)
    local result = {}
    if subject == "raids" then
        for raid in pairs(wanted) do
            for _, listing in ipairs(ns.RaidFinder.groupsWithRoom(raid, roles)) do
                result[#result + 1] = listing
            end
        end
        return result
    end
    if subject == "battlegrounds" then
        for _, listing in ipairs((ns.LfgList.battlegroundListings())) do
            if not listing.solo and (listing.open or 0) > 0 and listing.leader ~= ns.selfName and sameBracket(listing)
                and sharesDungeon(listing.battlegrounds, wanted) then
                result[#result + 1] = listing
            end
        end
        return result
    end
    local listings, field = ns.LfgChat.merge((ns.LfgList.listings()), "dungeons", true), "dungeons"
    if isQuests(subject) then
        listings, field, wanted = ns.LfgChat.merge((ns.LfgList.zoneListings()), "zones", true), "zones",
            (zonesOf(wanted, subject == "quests"))
    end
    for _, listing in ipairs(listings) do
        local needs = false
        for role in string.gmatch(roles, ".") do
            needs = needs or (listing.remaining and (listing.remaining[role] or 0) > 0)
        end
        if needs and not listing.solo and hasRoom(listing) and listing.leader ~= ns.selfName
            and sharesDungeon(listing[field], wanted) and styleFits(listing, subject) then
            result[#result + 1] = listing
        end
    end
    return result
end

local EMPTY = {}
local cachedResult

local function wantedKey(wanted)
    local ids = {}
    for id in pairs(wanted) do
        ids[#ids + 1] = id
    end
    table.sort(ids)
    return table.concat(ids, ",")
end


-- A party leads its own group: it never joins another one (asking listed
-- groups is only for a player alone, on every tab), so no listed group
-- "needs" its players.
local function partyLeads()
    return ns.Party.inGroup()
end

function QueueWindow.groupsNeedingMe(wanted, subject)
    if partyLeads() then
        return EMPTY
    end
    local roles = ns.charDb and ns.charDb.lastRoles
    local leading = ns.charDb[(isQuests(subject) and "wantsLeadQuests")
        or (subject == "battlegrounds" and "wantsLeadBattlegrounds") or (subject == "raids" and "wantsLeadRaids")
        or "wantsLead"]
    -- A battleground group takes any role.
    if subject == "battlegrounds" then
        roles = roles or ""
    end
    if not roles or not ns.Features.groupFinder() or not ns.Features.apply() or leading then
        return EMPTY
    end
    return cachedResult("needing:" .. (subject or "dungeons") .. ":" .. roles, wanted, function()
        return needingMe(wanted, subject, roles)
    end)
end

-- Solo Group Finder listings for the wanted dungeons (or quest zones),
-- longest listed first.
function QueueWindow.groupFinderPlayers(subject)
    local listings, matches = finderSource(subject)
    local result = {}
    if not ns.Features.groupFinder() then
        return result
    end
    for _, listing in ipairs(listings) do
        if listing.solo and listing.name ~= ns.selfName and matches(listing) and styleFits(listing, subject) then
            result[#result + 1] = listing
        end
    end
    table.sort(result, function(a, b)
        return (a.age or 0) > (b.age or 0)
    end)
    return result
end

-- Counts are kept until the Group Finder results, the queue or the
-- player's playstyle change: the window asks for them every second, per row.
local countCache, countToken = {}, nil

-- A result kept per kind and wanted set until anything it depends on changes.
function cachedResult(kind, wanted, compute)
    local engine = ns.engine
    local _, zonesAt = ns.LfgList.zoneListings()
    local token = string.format("%d:%d:%d:%d:%d:%d:%s:%s:%d:%s", ns.LfgList.version(), ns.LfgChat.version(),
        engine and engine.queue.version or -1, ns.questEngine and ns.questEngine.queue.version or -1,
        ns.bgEngine and ns.bgEngine.queue.version or -1, ns.Playstyle.mine(),
        tostring(ns.Features.groupFinder()), tostring(zonesAt), ns.Party.playerLevel() or 0,
        tostring(ns.MatchLanguages.wireText()))
    if token ~= countToken then
        countCache, countToken = {}, token
    end
    local key = kind .. ":" .. wantedKey(wanted)
    if not countCache[key] then
        countCache[key] = compute()
    end
    return countCache[key]
end

local function countLooking(wanted, subject)
    local counts = { T = 0, H = 0, D = 0 }
    local total = 0
    local function add(roles)
        total = total + 1
        for role in pairs(counts) do
            if string.find(roles, role, 1, true) then
                counts[role] = counts[role] + 1
            end
        end
    end
    if subject == "raids" then
        for _, listing in ipairs(ns.LfgChat.merge(ns.Features.groupFinder() and (ns.LfgList.raidListings()) or {},
            "raids")) do
            if listing.solo and listing.name ~= ns.selfName and sharesDungeon(listing.raids, wanted) then
                add(listing.roles)
            end
        end
        return counts, total
    end
    if subject == "battlegrounds" then
        for _, listing in ipairs(ns.Features.groupFinder() and (ns.LfgList.battlegroundListings()) or {}) do
            if listing.solo and listing.name ~= ns.selfName and sameBracket(listing)
                and sharesDungeon(listing.battlegrounds, wanted) then
                add(listing.roles)
            end
        end
        local keys = {}
        for id in pairs(wanted) do
            local key = ns.Battlegrounds.key(id, ns.Party.playerLevel())
            if key then
                keys[key] = true
            end
        end
        for _, entry in ipairs(ns.bgEngine and ns.bgEngine.queue:list() or {}) do
            if entry.id ~= ns.selfName and sharesDungeon(entry.dungeons, keys)
                and ns.bgEngine:sharesLanguage(entry) then
                for _, member in ipairs(entry.members) do
                    add(member.roles)
                end
            end
        end
        return counts, total
    end
    local quests = subject == "quests" or subject == "quest"
    local engine = quests and ns.questEngine or ns.engine
    local style = ns.Playstyle.mine()
    local listings, field, areas = ns.LfgList.listings(), "dungeons", wanted
    if quests then
        listings, field, areas = (ns.LfgList.zoneListings()), "zones", (zonesOf(wanted, subject == "quests"))
    end
    listings = ns.LfgChat.merge(ns.Features.groupFinder() and listings or {}, field)
    if engine then
        for _, entry in ipairs(engine.queue:list()) do
            local mine = engine.myEntry and entry.id == engine.myEntry.id
            if not mine and sharesDungeon(entry.dungeons, wanted)
                and Playstyles.compatible(entry.playstyle, style) and engine:sharesLanguage(entry) then
                for _, member in ipairs(entry.members) do
                    add(member.roles)
                end
            end
        end
    end
    for _, listing in ipairs(listings) do
        if listing.solo and listing.name ~= ns.selfName and sharesDungeon(listing[field], areas)
            and styleFits(listing, subject) then
            add(listing.roles)
        end
    end
    return counts, total
end

-- Other players looking for any of the wanted dungeons (a set of ids), in
-- the Forever Groups queue and solo in WoW's Group Finder. A player who can
-- play several roles counts for each. The result is shared: read it only.
-- subject "quests": wanted is a set of quest keys (the questing queue, and
-- solo players listed in those quests' zones).
function QueueWindow.lookingCounts(wanted, subject)
    return cachedResult("looking:" .. (subject or "dungeons"), wanted, function()
        return countLooking(wanted, subject)
    end)
end

-- How many other players look for any of the wanted (as lookingCounts), each
-- once whatever their roles.
function QueueWindow.playersLooking(wanted, subject)
    return cachedResult("playersLooking:" .. (subject or "dungeons"), wanted, function()
        local _, total = countLooking(wanted, subject)
        return total
    end)
end

-- Whether the counts for quests can be told: WoW's Group Finder is off (only
-- Forever Groups counts) or the quests' zones were searched. With a zone:
-- whether that zone was (a zone the Group Finder has no activity for can
-- only count Forever Groups players).
function QueueWindow.questCountsKnown(zone)
    if not ns.Features.groupFinder() then
        return true
    end
    if zone then
        return not ns.LfgList.zoneActivity(zone) or ns.LfgList.zoneSearched(zone)
    end
    local _, zonesAt = ns.LfgList.zoneListings()
    return zonesAt ~= nil
end

-- The column: the title with the last search and Refresh, a bar with how
-- many tanks, healers and DPS look, tabs for Groups and Players, then the
-- chosen list: a card per group, two lines per player.
local PAD = 20
local INNER = WIDTH - 2 * PAD
-- The role icons' column: where it ends, from a player row's right edge
-- (after it the level and time, then where they come from).
local ROLE_ICON = 23
-- From one role icon to the next: their pictures have a clear edge, so they
-- overlap a little to sit close.
local ROLE_STEP = ROLE_ICON - 3
local ROLES_RIGHT = 80
local SUMMARY_TOP = -58
local SUMMARY_HEIGHT = ns.DS.size.field
local TABS_TOP = SUMMARY_TOP - SUMMARY_HEIGHT - 8
local TABS_HEIGHT = ns.DS.size.field
local LIST_TOP = TABS_TOP - TABS_HEIGHT - 8
local PLAYER_HEIGHT = 47
local CARD_HEIGHT = 151
-- The Needs row's share of a card: left out for a group that says nothing
-- about the roles it needs (a questing group in WoW's Group Finder).
local NEED_ROW = 26
local NEED_ICON = 21
local NOTE_ROW = 26
local NOTE_ICON = 12
-- The location pin before how far a player or group leader is, in the
-- colour of how far.
local PIN = 11
-- A player row's third line, with their Group Finder note.
local NOTE_LINE = 18
-- The design's padding of a group's card.
local CARD_PAD = 14
local CARD_GAP = 11
local MAX_PILLS = 3
-- Where a row comes from, an icon at its far right: Forever Groups' queue or
-- WoW's Group Finder.
local SOURCES = {
    addon = { texture = Widgets.ICON },
    -- The eye has empty room around it in its frame of the texture; cut in so
    -- it shows as large as the addon's icon.
    finder = { texture = "Interface\\LFGFrame\\LFG-Eye", coords = { 0.016, 0.109, 0.031, 0.219 } },
    chat = { texture = "Interface\\GossipFrame\\GossipGossipIcon" },
}
local EXPECTED = { T = 1, H = 1, D = 3 }

-- Group Finder notes on cards and rows. WoW draws a note (a protected
-- |K...|k string) only while its listing is in WoW's latest search results,
-- and the next search (the other dungeons, zones, raids) replaces those: set
-- again after that, it shows as "Unknown". A font string keeps what it drew
-- as long as its text isn't set again, so each leader's note gets one of its
-- own (on a holder frame, moved to the card or row showing them), set only
-- while the note can be read. Should WoW still redraw it as "Unknown", its
-- width gives it away and it goes. That word is measured on the holder
-- itself: the window has a scale of its own, and widths differ by scale.
local NOTE_HEIGHT = 14
local keptNotes = { card = {}, row = {} }
local freeNotes = { card = {}, row = {} }

local function looksUnknown(holder)
    local width = holder.text:GetStringWidth() or 0
    for _, text in ipairs({ _G.UNKNOWNOBJECT or "Unknown", _G.UNKNOWN or "Unknown" }) do
        holder.measure:SetText(text)
        if math.abs(width - (holder.measure:GetStringWidth() or -1)) < 0.5 then
            return true
        end
    end
    return false
end

-- A note kept belongs to that listing (a leader's later listing or chat
-- post is another), and a result id alone may be another leader's after a
-- new search.
local function noteKey(listing)
    return listing and listing.name and listing.id ~= nil and (listing.name .. "#" .. tostring(listing.id)) or nil
end

local function releaseNote(kind, key)
    local holder = keptNotes[kind][key]
    if holder then
        keptNotes[kind][key] = nil
        holder.owner = nil
        holder:Hide()
        freeNotes[kind][#freeNotes[kind] + 1] = holder
    end
end

-- The holder of this listing's note, its text set afresh when WoW can read
-- it now; nil when there is no note to show.
local function noteHolder(kind, listing, width)
    local key = noteKey(listing)
    if not key then
        return nil
    end
    local holder = keptNotes[kind][key]
    if ns.LfgList.isCurrent(listing) then
        local note = ns.LfgList.noteOf(listing)
        if not note then
            releaseNote(kind, key)
            return nil
        end
        if not holder then
            holder = table.remove(freeNotes[kind])
            if not holder then
                holder = CreateFrame("Frame", nil, UIParent)
                holder:SetSize(width, NOTE_HEIGHT)
                holder.text = ns.DS:Text(holder, "note", "")
                holder.text:SetPoint("LEFT")
                holder.text:SetWidth(width)
                holder.text:SetJustifyH("LEFT")
                holder.text:SetWordWrap(false)
                holder.measure = ns.DS:Text(holder, "note", "")
                holder.measure:Hide()
            end
            keptNotes[kind][key] = holder
        end
        holder.text:SetText(note)
    elseif holder and looksUnknown(holder) then
        releaseNote(kind, key)
        return nil
    end
    return holder
end

-- Shows that holder on owner (a card or row) at the anchor given, and takes
-- away the one owner showed before.
local function placeNote(owner, holder, point, relative, relativePoint, x, y)
    local before = owner.noteHolder
    if before and before ~= holder and before.owner == owner then
        before.owner = nil
        before:Hide()
    end
    owner.noteHolder = holder
    if holder then
        holder.owner = owner
        holder:SetParent(owner)
        holder:ClearAllPoints()
        holder:SetPoint(point, relative, relativePoint, x, y)
        holder:Show()
    end
end

-- Notes of listings no longer in the list painted go.
local function forgetNotes(kind, items)
    local listed = {}
    for _, item in ipairs(items) do
        local key = noteKey(item.group or item.listing)
        if key then
            listed[key] = true
        end
    end
    for key in pairs(keptNotes[kind]) do
        if not listed[key] then
            releaseNote(kind, key)
        end
    end
end

-- How a table is sorted: each table keeps its own column and order, until
-- the game is closed or reloaded.
local sorts = {}

local function sortOf(key)
    local chosen = sorts[key]
    return chosen and chosen.key or "role", chosen and chosen.reverse or false
end

-- Under the player's class wishes (dungeons) or level limit (dungeons,
-- quests): a solo player outside the limit, or whose class has no free place
-- for a role they play, shows faded.
-- Returns why, for the row's tooltip, or nil when the player fits.
local function limitText(limit)
    if limit.min > 0 and limit.max > 0 then
        return string.format("%d-%d", limit.min, limit.max)
    elseif limit.min > 0 then
        return string.format(L["from %d"], limit.min)
    end
    return string.format(L["up to %d"], limit.max)
end

-- The level limit and free places are the same for every row of one
-- refresh: worked out once (limits), not per row.
local function limits()
    return {
        level = (mode == "dungeons" or mode == "quests") and ns.PartyLevels.rules(mode) or nil,
        places = mode == "dungeons" and ns.Filler.freePlaces() or nil,
    }
end

local function unwanted(roles, class, level, rules)
    local limit = rules.level
    if limit and not ns.Levels.fits(limit, level) then
        return string.format(L["Outside your level limit (%s)."], limitText(limit))
    end
    local places = rules.places
    if not places or ns.Compose.fitsPlaces(places, { { roles = roles or "", class = class } }) then
        return nil
    end
    return L["Your party has no place left for this class."]
end

local function hideTooltip()
    if GameTooltip then
        GameTooltip:Hide()
    end
end

-- The dungeons (or zones, battlegrounds) of a row as short names, its tags
-- ("[you]") left out.
local function areaNames(item)
    local text = string.gsub(item.dungeonText or "", "^%[.-%]%s*", "")
    local names = {}
    for name in string.gmatch(text, "[^,]+") do
        name = string.gsub(string.gsub(name, "^%s+", ""), "%s+$", "")
        if name ~= "" then
            names[#names + 1] = name
        end
    end
    return names
end

-- Where a player (a group's leader) is, measured to the closest of their
-- dungeons the player ticked: { area, steps, dungeon, tone }, or nil when
-- their zone is not known (a post in the LookingForGroup channel).
local function whereabouts(item)
    if mode ~= "dungeons" then
        return nil
    end
    local listing = item.group or item.listing
    local area = listing and listing.area
    local zone = item.zone
    if area then
        zone = ns.ZoneMap.zoneOfArea(area)
    else
        area = ns.ZoneMap.zoneName(zone)
    end
    if not zone or not area then
        return nil
    end
    local wanted = QueueWindow.wantedDungeons()
    local best
    for _, id in ipairs((listing and listing.dungeons) or (item.areas and item.areas.ids) or {}) do
        local steps, most = ns.ZoneMap.distance(id, zone)
        local rank = most ~= nil and wanted[id] and ns.Zones.rank(steps, most)
        if rank and (not best or rank < best.rank) then
            best = { rank = rank, steps = steps, dungeon = id }
        end
    end
    if not best then
        return nil
    end
    local steps = best.steps
    best.area = area
    best.tone = (steps == 0 and "success") or (steps and steps <= 2 and "gold") or "levelHard"
    return best
end

-- Zones to the dungeon, "far" on another continent; nothing in its own zone,
-- where the green dot says enough.
local function stepsText(where)
    if where.steps == 0 then
        return ""
    end
    return where.steps and tostring(where.steps) or L["far"]
end

local function addWhereLine(item)
    local where = whereabouts(item)
    if not where then
        return
    end
    local name, steps = Dungeons.name(where.dungeon), where.steps
    local text = (steps == 0 and string.format(L["%s · the zone of %s"], where.area, name))
        or (steps == 1 and string.format(L["%s · 1 zone from %s"], where.area, name))
        or (steps and string.format(L["%s · %d zones from %s"], where.area, steps, name))
        or string.format(L["%s · far from %s"], where.area, name)
    local r, g, b = ns.DS:Color(where.tone)
    GameTooltip:AddLine(text, r, g, b, true)
end

local function buildPlayerRow(list, i)
    local DS = ns.DS
    local row = CreateFrame("Frame", nil, list)
    row:SetSize(INNER, PLAYER_HEIGHT)
    row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -(i - 1) * PLAYER_HEIGHT)
    DS:Hover(row, "row")
    -- The name and class lines keep their place when a note makes the row
    -- taller.
    row.top = CreateFrame("Frame", nil, row)
    row.top:SetPoint("TOPLEFT")
    row.top:SetPoint("TOPRIGHT")
    row.top:SetHeight(PLAYER_HEIGHT)
    row.classIcon = DS:CreateClassIcon(row, "WARRIOR", 28)
    row.classIcon:SetPoint("LEFT", row.top, "LEFT", 4, 0)
    row.crown = row:CreateTexture(nil, "ARTWORK")
    row.crown:SetTexture(DS.assets.leader)
    row.crown:SetSize(19, 19)
    row.crown:SetPoint("CENTER", row.classIcon, "CENTER")
    row.name = DS:Text(row, "rowName", "")
    row.name:SetPoint("TOPLEFT", row.classIcon, "TOPRIGHT", DS.space.m, 1)
    -- The roles they can play in a column of their own left of the level,
    -- side by side and lined up at its right.
    row.roleIcons = {}
    for _, role in ipairs(Widgets.ROLES) do
        row.roleIcons[role] = DS:CreateRoleIcon(row, role, ROLE_ICON)
    end
    row.sub = DS:Text(row, "caption", "")
    row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
    row.pills = {}
    -- Fits an open place but waits, further from the dungeon: "Far · 0:20";
    -- "Too far" when never invited (Nearby only).
    row.heldPill = DS:CreateTag(row, "", "levelHard")
    row.heldPill:Hide()
    row.declinedPill = DS:CreateTag(row, "", "danger")
    row.declinedPill:Hide()
    row.noAnswerPill = DS:CreateTag(row, "", "textMuted")
    row.noAnswerPill:Hide()
    -- How far from the dungeon: a pin and "2", "far" or nothing (in its zone).
    row.whereDot = row:CreateTexture(nil, "ARTWORK")
    row.whereDot:SetTexture(DS.assets.location)
    row.whereDot:SetSize(PIN, PIN)
    row.whereDot:SetPoint("LEFT", row.sub, "RIGHT", 6, 0)
    row.where = DS:Text(row, "smallBold", "")
    row.where:SetPoint("LEFT", row.whereDot, "RIGHT", 3, 0)
    -- At the right: "Lvl 14" over the time waited, then where they come from.
    row.source = row:CreateTexture(nil, "ARTWORK")
    row.source:SetSize(20, 20)
    row.source:SetPoint("RIGHT", row.top, "RIGHT", 0, 0)
    row.level = DS:Text(row, "smallBold", "")
    row.level:SetJustifyH("RIGHT")
    row.level:SetPoint("BOTTOMRIGHT", row.top, "RIGHT", -28, 1)
    row.time = DS:Text(row, "small", "")
    DS:SetTextColor(row.time, "textDim")
    row.time:SetJustifyH("RIGHT")
    row.time:SetPoint("TOPRIGHT", row.top, "RIGHT", -28, -2)
    row:EnableMouse(true)
    -- The wheel over a row scrolls the list.
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel", function(_, delta)
        list:GetScript("OnMouseWheel")(list, delta)
    end)
    row:SetScript("OnEnter", function(self)
        QueueWindow.showRowTooltip(self, self.item)
    end)
    row:SetScript("OnLeave", hideTooltip)
    row:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" and self.item and self.item.player then
            QueueWindow.openMenu(self, self.item)
        end
    end)
    return row
end

local PILL_GAP = 6

local function pillAt(owner, i, text, color)
    local pill = owner.pills[i] or ns.DS:CreateTag(owner, "", color or "goldMuted")
    owner.pills[i] = pill
    pill:SetText(text)
    return pill
end

-- The names as pills after `after`, as many as fit in `room` pixels (at
-- most MAX_PILLS), the rest as "+2".
local function paintPills(owner, after, names, color, room)
    local used, count = 0, 0
    for i = 1, math.min(#names, MAX_PILLS) do
        local width = PILL_GAP + (pillAt(owner, i, names[i], color):GetWidth() or 30)
        -- Room for the "+N" after it while more are left.
        local rest = i < #names and (PILL_GAP + (pillAt(owner, i + 1, "+" .. (#names - i), color):GetWidth() or 24))
            or 0
        if room and used + width + rest > room then
            break
        end
        used, count = used + width, i
    end
    local previous = after
    for i = 1, math.max(count + 1, #owner.pills) do
        local text = (i <= count and names[i]) or (i == count + 1 and #names > count and ("+" .. (#names - count)))
        local pill = owner.pills[i]
        if text then
            pill = pillAt(owner, i, text, color)
            pill:ClearAllPoints()
            pill:SetPoint("LEFT", previous, "RIGHT", PILL_GAP, 0)
            pill:Show()
            previous = pill
        elseif pill then
            pill:Hide()
        end
    end
end

local ROW_NOTE_WIDTH = INNER - 4 - 28 - ns.DS.space.m - 28
local CARD_NOTE_WIDTH = INNER - 10 - CARD_PAD - NOTE_ICON - 6 - 15

local function playerNote(item)
    return noteHolder("row", item.group or item.listing, ROW_NOTE_WIDTH)
end

local function playerRowHeight(item)
    return PLAYER_HEIGHT + (playerNote(item) and NOTE_LINE or 0)
end

-- A player: the roles they can play, class icon, name in the class colour,
-- the class and their dungeons under it, a third line with their note, level
-- and time waiting.
local function paintPlayerRow(row, item)
    row.item = item
    row:SetAlpha(item.unwanted and 0.4 or item.turnedDown and 0.6 or 1)
    local roles = {}
    for _, role in ipairs(Widgets.ROLES) do
        local plays = string.find(item.roles or "", role, 1, true) ~= nil
        row.roleIcons[role]:SetShown(plays)
        if plays then
            roles[#roles + 1] = role
        end
    end
    for i, role in ipairs(roles) do
        local icon = row.roleIcons[role]
        icon:ClearAllPoints()
        icon:SetPoint("RIGHT", row.top, "RIGHT", -(ROLES_RIGHT + (#roles - i) * ROLE_STEP), 0)
    end
    local class = item.classes and item.classes[1]
    local party = item.party ~= nil
    row.classIcon:SetShown(class ~= nil and not party)
    row.crown:SetShown(party)
    if class and not party then
        row.classIcon:SetClass(class)
    end
    row.name:SetText(item.name)
    row.name:SetTextColor(item.color[1], item.color[2], item.color[3])
    row.name:SetWidth(math.min(math.ceil(row.name:GetStringWidth() or 121) + 2,
        INNER - 45 - ROLES_RIGHT - 3 * ROLE_STEP - 9))
    local className = class and ns.Spec.className(class) or ""
    row.sub:SetText(party and L["Party"] or className)
    -- Up to the role icons: from the class line's end to theirs, with a gap.
    local left = 4 + 28 + ns.DS.space.m + math.ceil(row.sub:GetStringWidth() or 0)
    local right = INNER - ROLES_RIGHT - #roles * ROLE_STEP - ns.DS.space.m
    local after = row.sub
    local where = whereabouts(item)
    local steps = where and stepsText(where)
    row.whereDot:SetShown(where ~= nil)
    row.where:SetShown(steps ~= nil and steps ~= "")
    if where then
        row.whereDot:SetVertexColor(ns.DS:Color(where.tone))
        left, after = left + 6 + PIN, row.whereDot
    end
    if steps and steps ~= "" then
        row.where:SetText(steps)
        ns.DS:SetTextColor(row.where, where.tone)
        left, after = left + 3 + math.ceil(row.where:GetStringWidth() or 0), row.where
    end
    local held = item.held or item.tooFar
    row.heldPill:SetShown(held ~= nil)
    if held then
        row.heldPill:SetText(item.tooFar and L["Too far"] or string.format(L["Far · %s"],
            Widgets.formatTime(held.left)))
        row.heldPill:ClearAllPoints()
        row.heldPill:SetPoint("LEFT", after, "RIGHT", 6, 0)
        left = left + 6 + (row.heldPill:GetWidth() or 0)
        after = row.heldPill
    end
    local turnedDown = item.turnedDown
    row.declinedPill:SetShown(turnedDown ~= nil and turnedDown.kind == "declined")
    row.noAnswerPill:SetShown(turnedDown ~= nil and turnedDown.kind == "noanswer")
    if turnedDown then
        local pill = turnedDown.kind == "declined" and row.declinedPill or row.noAnswerPill
        pill:SetText(turnedDown.kind == "declined" and L["Declined"] or L["No answer"])
        pill:ClearAllPoints()
        pill:SetPoint("LEFT", after, "RIGHT", 6, 0)
        left = left + 6 + (pill:GetWidth() or 0)
        after = pill
    end
    paintPills(row, after, areaNames(item), nil, right - left)
    local level = item.levelText or (item.level and tostring(item.level))
    row.level:SetText(level and string.format(L["Lvl %s"], level) or "")
    row.time:SetText(item.time or "")
    local note = playerNote(item)
    placeNote(row, note, "TOPLEFT", row.sub, "BOTTOMLEFT", 0, -4)
    row:SetHeight(PLAYER_HEIGHT + (note and NOTE_LINE or 0))
    local source = SOURCES[item.source]
    row.source:SetShown(source ~= nil)
    if source then
        row.source:SetTexture(source.texture)
        row.source:SetTexCoord(unpack(source.coords or { 0, 1, 0, 1 }))
    end
    row:Show()
end

local function buildGroupCard(list)
    local DS = ns.DS
    local S = DS.space
    local card = CreateFrame("Frame", nil, list)
    card:SetSize(INNER - 10, CARD_HEIGHT)
    card.box = DS:Box(card, "card", "bright", "card")
    card.glow = DS:GlowBox(card, "gold", DS.alpha.glow)
    card.crown = card:CreateTexture(nil, "ARTWORK")
    card.crown:SetTexture(DS.assets.leader)
    card.crown:SetSize(16, 16)
    card.crown:SetPoint("TOPLEFT", CARD_PAD, -CARD_PAD)
    card.leader = DS:Text(card, "rowName", "")
    card.leader:SetPoint("LEFT", card.crown, "RIGHT", S.m, 0)
    -- How many more are in the group: a badge with the users icon.
    card.extra = CreateFrame("Frame", nil, card)
    card.extra:SetHeight(DS.size.countBadge)
    card.extra.box = DS:Box(card.extra, "control", "strong", "large")
    card.extra.icon = card.extra:CreateTexture(nil, "ARTWORK")
    card.extra.icon:SetTexture(DS.assets.users)
    card.extra.icon:SetSize(DS.size.countBadgeIcon, DS.size.countBadgeIcon)
    card.extra.icon:SetPoint("LEFT", S.m, 0)
    card.extra.icon:SetVertexColor(DS:Color("goldMuted"))
    card.extra.text = DS:Text(card.extra, "smallBold", "")
    DS:SetTextColor(card.extra.text, "text")
    card.extra.text:SetPoint("LEFT", card.extra.icon, "RIGHT", S.s, 0)
    card.extra:SetPoint("LEFT", card.leader, "RIGHT", S.m, 0)
    card.needsYou = DS:CreatePill(card, "Needs you", "gold")
    card.needsYou:SetText(string.upper(L["Needs you"]))
    card.dungeon = DS:Text(card, "cardTitle", "")
    DS:SetTextColor(card.dungeon, "gold")
    card.dungeon:SetPoint("TOPLEFT", card.crown, "BOTTOMLEFT", 0, -15)
    card.range = DS:CreatePill(card, "", "levelOk")
    card.range:SetPoint("LEFT", card.dungeon, "RIGHT", S.m, 0)
    card.hasLabel = DS:Text(card, "tiny", string.upper(L["Has"]))
    DS:SetTextColor(card.hasLabel, "textDim")
    card.hasLabel:SetPoint("TOPLEFT", card.dungeon, "BOTTOMLEFT", 0, -15)
    card.needLabel = DS:Text(card, "tiny", string.upper(L["Needs"]))
    DS:SetTextColor(card.needLabel, "textDim")
    card.needLabel:SetPoint("TOPLEFT", card.hasLabel, "BOTTOMLEFT", 0, -15)
    card.hasItems, card.needItems = {}, {}
    -- A Group Finder listing's note: a protected string that only WoW can
    -- read, so it is shown as it is, on one line (whole in the tooltip).
    card.noteIcon = card:CreateTexture(nil, "ARTWORK")
    card.noteIcon:SetTexture(DS.assets.note)
    card.noteIcon:SetSize(NOTE_ICON, NOTE_ICON)
    card.noteIcon:SetVertexColor(DS:Color("goldMuted"))
    local line = card:CreateTexture(nil, "BORDER")
    line:SetColorTexture(DS:Color("line"))
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT", 15, 36)
    line:SetPoint("BOTTOMRIGHT", -15, 36)
    card.footer = DS:Text(card, "small", "")
    card.footer:SetPoint("BOTTOMLEFT", 15, 15)
    -- Where the leader is: a pin in the colour of how far, and the zone.
    card.whereDot = card:CreateTexture(nil, "ARTWORK")
    card.whereDot:SetTexture(DS.assets.location)
    card.whereDot:SetSize(PIN, PIN)
    card.whereDot:SetPoint("LEFT", card.footer, "RIGHT", 6, 0)
    card.where = DS:Text(card, "small", "")
    card.where:SetPoint("LEFT", card.whereDot, "RIGHT", 4, 0)
    card.where:SetJustifyH("LEFT")
    card.where:SetWordWrap(false)
    card.needsYou:SetPoint("RIGHT", card, "TOPRIGHT", -15, -CARD_PAD - 8)
    card.source = card:CreateTexture(nil, "ARTWORK")
    card.source:SetSize(10, 10)
    card.source:SetPoint("BOTTOMRIGHT", -15, 16)
    card:EnableMouse(true)
    -- The wheel over a card scrolls the cards.
    card:EnableMouseWheel(true)
    card:SetScript("OnMouseWheel", function(_, delta)
        local area = sections.cardScroll
        area:GetScript("OnMouseWheel")(area, delta)
    end)
    card:SetScript("OnEnter", function(self)
        QueueWindow.showRowTooltip(self, self.item)
    end)
    card:SetScript("OnLeave", hideTooltip)
    card:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" and self.item and self.item.player then
            QueueWindow.openMenu(self, self.item)
        end
    end)
    return card
end

local function cardItem(card, items, i)
    local item = items[i]
    if item then
        return item
    end
    local DS = ns.DS
    item = CreateFrame("Frame", nil, card)
    item:SetSize(91, 19)
    item.icon = item:CreateTexture(nil, "ARTWORK")
    item.icon:SetSize(19, 19)
    item.icon:SetPoint("LEFT")
    item.text = DS:Text(item, "small", "")
    item.text:SetPoint("LEFT", item.icon, "RIGHT", 6, 0)
    items[i] = item
    return item
end

-- A class the group has: its round icon with a ring in the class colour,
-- and its name.
local function hasItem(card, i)
    local item = card.hasItems[i]
    if item then
        return item
    end
    local DS = ns.DS
    item = CreateFrame("Frame", nil, card)
    item:SetSize(91, 19)
    item.icon = DS:CreateClassIcon(item, "WARRIOR", 19)
    item.icon:SetPoint("LEFT")
    item.text = DS:Text(item, "small", "")
    item.text:SetPoint("LEFT", item.icon, "RIGHT", 6, 0)
    card.hasItems[i] = item
    return item
end

-- The dungeon a group is for, by name: the first of them the player looks
-- for, else its first one.
local function groupDungeon(item)
    local ids = (item.group and item.group.dungeons) or (item.party and item.party.dungeons) or {}
    local wanted = mode == "dungeons" and QueueWindow.wantedDungeons() or {}
    local id = ids[1]
    for _, candidate in ipairs(ids) do
        if wanted[candidate] then
            id = candidate
            break
        end
    end
    local dungeon = id and Dungeons.get(id)
    return dungeon, dungeon and Dungeons.name(id) or (areaNames(item)[1] or "")
end

-- A group: leader, the dungeon and its levels, the classes it has, the
-- roles it needs (the player's own in gold, "Needs you"), level and time.
local function paintGroupCard(card, item, mine)
    local DS = ns.DS
    card.item = item
    card:SetAlpha(item.unwanted and 0.4 or 1)
    -- The leader, and how many more are in the group in a quieter colour.
    local leader, extra = string.match(item.name or "", "^(.-)%s+(%+%d+)$")
    card.leader:SetText(leader or item.name or "")
    card.leader:SetTextColor(item.color[1], item.color[2], item.color[3])
    card.extra.text:SetText(extra or "")
    card.extra:SetWidth(DS.space.m + DS.size.countBadgeIcon + DS.space.s
        + math.ceil(card.extra.text:GetStringWidth() or 0) + DS.space.m + 2)
    card.extra:SetShown(extra ~= nil)
    local dungeon, name = groupDungeon(item)
    card.dungeon:SetText(name)
    card.range:SetShown(dungeon ~= nil)
    if dungeon then
        card.range:SetStyle(DS:LevelColorName(ns.Party.playerLevel(), dungeon.min, dungeon.max))
        card.range:SetText(Dungeons.rangeText(dungeon))
    end
    -- One after the other, a little room between them.
    local classes = item.classes or {}
    local previous
    for i = 1, math.max(#classes, #card.hasItems) do
        local class = classes[i]
        if class and i <= 3 then
            local entry = hasItem(card, i)
            entry:ClearAllPoints()
            if previous then
                entry:SetPoint("LEFT", previous.text, "RIGHT", 11, 0)
            else
                entry:SetPoint("LEFT", card.hasLabel, "LEFT", 48, 0)
            end
            entry.icon:SetClass(class)
            entry.text:SetText(ns.Spec.className(class))
            entry.text:SetTextColor(DS:ClassColor(class))
            entry:Show()
            previous = entry
        elseif card.hasItems[i] then
            card.hasItems[i]:Hide()
        end
    end
    local needsYou, shown = false, 0
    -- A party's wished classes first, each with its class icon.
    for _, wish in ipairs(item.wishes or {}) do
        if wish.class and shown < 3 then
            shown = shown + 1
            local entry = cardItem(card, card.needItems, shown)
            entry:ClearAllPoints()
            if shown > 1 then
                entry:SetPoint("LEFT", card.needItems[shown - 1].text, "RIGHT", 11, 0)
            else
                entry:SetPoint("LEFT", card.needLabel, "LEFT", 48, 0)
            end
            DS:SetClassIcon(entry.icon, wish.class)
            entry.icon:SetSize(19, 19)
            entry.text:SetText(ns.Spec.className(wish.class))
            entry.text:SetTextColor(DS:ClassColor(wish.class))
            entry.wish = wish.class
            entry:Show()
        end
    end
    for _, role in ipairs(Widgets.ROLES) do
        local count = item.needCounts and item.needCounts[role] or 0
        for _, wish in ipairs(item.wishes or {}) do
            if wish.class and wish.role == role then
                count = count - 1
            end
        end
        if string.find(item.needs or "", role, 1, true) and count > 0 and shown < 3 then
            shown = shown + 1
            local entry = cardItem(card, card.needItems, shown)
            entry:ClearAllPoints()
            if shown > 1 then
                entry:SetPoint("LEFT", card.needItems[shown - 1].text, "RIGHT", 11, 0)
            else
                entry:SetPoint("LEFT", card.needLabel, "LEFT", 48, 0)
            end
            Widgets.setRoleIcon(entry.icon, role)
            -- WoW's role art has room around the figure: drawn larger, it
            -- looks as big as the round class icons.
            entry.icon:SetSize(NEED_ICON, NEED_ICON)
            entry.wish = nil
            entry.text:SetText(Widgets.roleName(role) .. (count > 1 and (" ×" .. count) or ""))
            local isMine = mine and string.find(mine, role, 1, true) ~= nil
            DS:SetTextColor(entry.text, isMine and "gold" or "text")
            needsYou = needsYou or isMine
            entry:Show()
        end
    end
    for i = shown + 1, #card.needItems do
        card.needItems[i]:Hide()
    end
    card.needLabel:SetShown(shown > 0)
    local note = noteHolder("card", item.group or item.listing, CARD_NOTE_WIDTH)
    card.noteIcon:ClearAllPoints()
    card.noteIcon:SetPoint("TOPLEFT", shown > 0 and card.needLabel or card.hasLabel, "BOTTOMLEFT", 0, -15)
    card.noteIcon:SetShown(note ~= nil)
    placeNote(card, note, "LEFT", card.noteIcon, "RIGHT", 6, 0)
    card:SetHeight(CARD_HEIGHT - (shown > 0 and 0 or NEED_ROW) + (note and NOTE_ROW or 0))
    card.needsYou:SetShown(needsYou)
    local level = item.levelText or (item.level and tostring(item.level))
    local where = whereabouts(item)
    card.footer:SetText((level and string.format(L["Lvl %s · waiting %s"], level, item.time or "")
        or string.format(L["waiting %s"], item.time or "")) .. (where and " ·" or ""))
    card.whereDot:SetShown(where ~= nil)
    card.where:SetShown(where ~= nil)
    if where then
        card.whereDot:SetVertexColor(DS:Color(where.tone))
        DS:SetTextColor(card.where, where.tone)
        card.where:SetWidth(0)
        card.where:SetText(where.area)
        local room = (card:GetWidth() or INNER) - 15 - 6 - PIN - 4 - math.ceil(card.footer:GetStringWidth() or 0) - 15
        if (card.where:GetStringWidth() or 0) > room then
            card.where:SetWidth(math.max(20, room))
        end
    end
    -- A group with a place for you has a gold edge; the one Forever Groups
    -- is asking for your invite glows gold too, as the banner above.
    local joining = sections.joining and sections.joining == (leader or item.name)
    card.box:SetEdge((joining or needsYou) and "cardChosen" or "bright")
    card.glow:SetColor("gold", DS.alpha.glowSuccess)
    card.glow:SetShown(joining and true or false)
    local source = SOURCES[item.source]
    card.source:SetShown(false)
    if source then
        card.source:SetTexture(source.texture)
        card.source:SetTexCoord(unpack(source.coords or { 0, 1, 0, 1 }))
    end
    card:Show()
end

local ROLE_ORDER = { T = 1, H = 2, D = 3 }
local function roleRank(item)
    return ROLE_ORDER[string.sub(item.roles, 1, 1)] or 4
end

local function needsRank(item)
    return ROLE_ORDER[string.sub(item.needs or "", 1, 1)] or 4
end

-- role: tanks, healers, DPS (a player with several roles counts for the
-- scarcest); waiting: longest first; name: A-Z; level: highest first. Ties
-- fall back to waiting, then name.
local COMPARE = {
    role = function(a, b)
        if roleRank(a) ~= roleRank(b) then
            return roleRank(a) < roleRank(b)
        end
    end,
    needs = function(a, b)
        if needsRank(a) ~= needsRank(b) then
            return needsRank(a) < needsRank(b)
        end
    end,
    waiting = function(a, b)
        if a.waited ~= b.waited then
            return a.waited > b.waited
        end
    end,
    name = function(a, b)
        if a.name ~= b.name then
            return a.name < b.name
        end
    end,
    level = function(a, b)
        if (a.level or 0) ~= (b.level or 0) then
            return (a.level or 0) > (b.level or 0)
        end
    end,
}

-- The Filter menu's choices (db.whoFilter): for the players their roles,
-- classes and a level near the player's; for the groups the roles they need,
-- a place open to the player's class and a level near the player's.
local NEAR_LEVELS = 3
local FILTER_KEYS = { players = { "roles", "classes", "near" }, groups = { "needs", "myClass", "near" } }

-- The filters, kept in db.whoFilter once the player changes one.
local unsaved

local function filters()
    local db = ns.db
    if not db.whoFilter and db.queueRoles then
        db.whoFilter = { players = { roles = db.queueRoles }, groups = { needs = db.queueRoles } }
        db.queueRoles = nil
    end
    if db.whoFilter then
        return db.whoFilter
    end
    unsaved = unsaved or { players = {}, groups = {} }
    return unsaved
end

local function sectionFilter(sectionKey)
    local all = filters()
    all[sectionKey] = all[sectionKey] or {}
    return all[sectionKey]
end

-- How many filters are on: of one table, or of both.
local function filterCount(sectionKey)
    if not sectionKey then
        return filterCount("players") + filterCount("groups")
    end
    local filter, count = sectionFilter(sectionKey), 0
    for _, key in ipairs(FILTER_KEYS[sectionKey]) do
        local value = filter[key]
        if value and (type(value) ~= "table" or next(value)) then
            count = count + 1
        end
    end
    return count
end

local function sharesLetter(letters, wanted)
    for letter in string.gmatch(letters or "", ".") do
        if string.find(wanted, letter, 1, true) then
            return true
        end
    end
    return false
end

local function nearMe(level)
    local mine = ns.Party.playerLevel()
    return type(level) == "number" and type(mine) == "number" and math.abs(level - mine) <= NEAR_LEVELS
end

-- A group's level: the average of its members' where known, else its
-- leader's.
local function groupLevel(item)
    local members = (item.group and item.group.memberInfo) or (item.party and item.party.members) or {}
    local sum, count = 0, 0
    for _, member in ipairs(members) do
        if type(member.level) == "number" then
            sum, count = sum + member.level, count + 1
        end
    end
    return count > 0 and math.floor(sum / count + 0.5) or item.level
end

-- Whether a group has an open place a player of this class can take: one
-- of a role the class plays, wished for that class or for any class.
local function openToClass(item, class)
    if (item.needs or "") == "" then
        return true
    end
    local places = item.party and openPlaces(item.party.compose, item.needs)
    for letter in string.gmatch(item.needs, ".") do
        if ns.Classes.canPlay(class, letter) then
            if not places then
                return true
            end
            for _, mask in ipairs(places[letter] or {}) do
                if mask == 0 or ns.Compose.allows(mask, class) then
                    return true
                end
            end
        end
    end
    return false
end

local function playerShown(item, filter)
    if filter.roles and not sharesLetter(item.roles, filter.roles) then
        return false
    end
    if filter.classes and next(filter.classes) then
        local any = false
        for _, class in ipairs(item.classes or {}) do
            any = any or filter.classes[class] == true
        end
        if not any then
            return false
        end
    end
    return not filter.near or nearMe(item.level)
end

-- A group is shown for the places it still has open (quest and battleground
-- groups have none: for the roles in it).
local function groupShown(item, filter)
    local letters = (item.needs or "") ~= "" and item.needs or item.roles
    if filter.needs and not sharesLetter(letters, filter.needs) then
        return false
    end
    local class = filter.myClass and ns.Party.playerClass()
    if class and not openToClass(item, class) then
        return false
    end
    return not filter.near or nearMe(groupLevel(item))
end

local function filtered(items, sectionKey)
    if not sections.filterNative or filterCount(sectionKey) == 0 then
        return items
    end
    local filter, shown = sectionFilter(sectionKey), sectionKey == "groups" and groupShown or playerShown
    local result = {}
    for _, item in ipairs(items) do
        if shown(item, filter) then
            result[#result + 1] = item
        end
    end
    return result
end

-- Ties go to Forever Groups' queue, then the longest waiting.
local function sorted(items, sectionKey)
    items = filtered(items, sectionKey)
    local key, reverse = sortOf(sectionKey)
    table.sort(items, function(a, b)
        local result = COMPARE[key](a, b)
        if result == nil and a.source ~= b.source then
            return a.source == "addon"
        end
        if result == nil then
            result = COMPARE.waiting(a, b)
        end
        if result == nil then
            result = a.name < b.name
            return result
        end
        if reverse then
            return not result
        end
        return result
    end)
    return items
end

local function letterCounts(letters)
    local counts = { T = 0, H = 0, D = 0 }
    for letter in string.gmatch(letters or "", ".") do
        counts[letter] = (counts[letter] or 0) + 1
    end
    return counts
end

-- A queued party's open places with the classes its leader wishes for:
-- { { class } or { role } } tank, healer, DPS, a class once per role; nil
-- without wishes. needs: its open places ("HDD"). The wishes are per place;
-- a place a member holds wishes for nothing (0), so of each role the places
-- with a wish are open, and the role's other open places take any class.
-- The open places of a queued party, per role the masks wished for (0: any
-- class); nil without wishes.
function openPlaces(compose, needs)
    local rules = compose and ns.Compose.active(compose, GetServerTime())
    if not rules or needs == "" then
        return nil
    end
    local places = {}
    for _, role in ipairs(Widgets.ROLES) do
        local open = select(2, string.gsub(needs, role, ""))
        local masks = {}
        for slot, slotRole in ipairs(ns.Compose.SLOT_ROLES) do
            local mask = rules.masks[slot] or 0
            if slotRole == role and mask ~= 0 and #masks < open then
                masks[#masks + 1] = mask
            end
        end
        for _ = #masks + 1, open do
            masks[#masks + 1] = 0
        end
        places[role] = masks
    end
    return places
end

local function wishesOf(compose, needs)
    local places = openPlaces(compose, needs)
    if not places then
        return nil
    end
    local list, any = {}, false
    for _, role in ipairs(Widgets.ROLES) do
        local seen, anyClass = {}, false
        for _, mask in ipairs(places[role]) do
            if mask == 0 then
                anyClass = true
            end
            for _, class in ipairs(mask ~= 0 and ns.Compose.classesOf(mask) or {}) do
                if not seen[class] and Widgets.atlasExists("classicon-" .. string.lower(class)) then
                    seen[class] = true
                    list[#list + 1] = { class = class, role = role }
                    any = true
                end
            end
        end
        if anyClass then
            list[#list + 1] = { role = role }
        end
    end
    return any and list or nil
end

-- A queued player's or party's classes, tank, healer, DPS: the leader's from
-- its spec, the members' as the leader sent them (left out of a message that
-- would be too long).
local function queuedClasses(entry)
    local leader = (ns.Specs.decode(entry.spec))
    local places = {}
    for i, member in ipairs(entry.members) do
        local class = member.name == entry.id and leader or member.class
        if class then
            places[#places + 1] = { class = class, order = ROLE_ORDER[string.sub(member.roles, 1, 1)] or 4, index = i }
        end
    end
    table.sort(places, function(x, y)
        if x.order ~= y.order then
            return x.order < y.order
        end
        return x.index < y.index
    end)
    local classes = {}
    for i, place in ipairs(places) do
        classes[i] = place.class
    end
    return classes
end

local function queueItems(rules)
    local items = {}
    local engine = (mode == "quests" and ns.questEngine) or (mode == "dungeons" and ns.engine)
        or (mode == "battlegrounds" and ns.bgEngine) or nil
    if not engine then
        return items
    end
    local snap = engine:snapshot()
    local now = GetServerTime()
    local shown = {}
    for _, entry in ipairs(snap.entries) do
        if entry.id == ns.selfName or engine:sharesLanguage(entry) then
            shown[#shown + 1] = entry
        end
    end
    for _, entry in ipairs(shown) do
        local roles
        for _, member in ipairs(entry.members) do
            for letter in string.gmatch(member.roles, ".") do
                roles = Widgets.toggleRole(roles, letter, true)
            end
        end
        roles = roles or ""
        local tags = {}
        if entry.id == ns.selfName then
            tags[#tags + 1] = L["you"]
        end
        if snap.fakes[entry.id] then
            tags[#tags + 1] = L["fake"]
        end
        if engine:isReserved(entry.id) then
            tags[#tags + 1] = L["in a proposal"]
        end
        local name = entry.id .. (#entry.members > 1 and string.format(" +%d", #entry.members - 1) or "")
        local dungeonText = (#tags > 0 and ("[" .. table.concat(tags, ", ") .. "]  ") or "")
            .. areaText(entry.dungeons)
        local menu = entry.id ~= ns.selfName and not snap.fakes[entry.id]
        local needs, roleCounts = "", nil
        if #entry.members > 1 then
            -- Quest and battleground groups have no fixed roles, so only a
            -- dungeon party has places of a role still open.
            needs = mode == "dungeons" and ns.Filler.missingFor(ns.Roles.withReserved(entry.members, entry.reserved),
                ns.GroupSize.forDungeons(entry.dungeons)) or ""
            roleCounts = { T = 0, H = 0, D = 0 }
            for _, member in ipairs(entry.members) do
                for letter in string.gmatch(member.roles, ".") do
                    roleCounts[letter] = roleCounts[letter] + 1
                end
            end
        end
        items[#items + 1] = { roles = roles, needs = needs, roleCounts = roleCounts, needCounts = letterCounts(needs),
            name = name, dungeonText = dungeonText, areas = { ids = entry.dungeons }, source = "addon",
            zone = entry.zone,
            wishes = #entry.members > 1 and mode == "dungeons" and wishesOf(entry.compose, needs) or nil,
            compose = entry.compose,
            player = menu and entry.id or nil, party = #entry.members > 1 and entry or nil,
            time = Widgets.formatTime(now - entry.joinedAt), waited = now - entry.joinedAt,
            level = entry.members[1].level,
            unwanted = #entry.members == 1 and entry.id ~= ns.selfName
                and unwanted(roles, (ns.Specs.decode(entry.spec)), entry.members[1].level, rules),
            classes = queuedClasses(entry),
            color = entry.id == ns.selfName and { ns.DS:Color("gold") }
                or { Widgets.classColor(ns.Specs.decode(entry.spec)) } }
    end
    return items
end

-- Queued solo players and queued parties.
local function queueLists(rules)
    local solo, parties = {}, {}
    for _, item in ipairs(queueItems(rules)) do
        local list = item.party and parties or solo
        list[#list + 1] = item
    end
    return solo, parties
end

-- A listed group's roles already in it and its open places, e.g. "HD" and
-- "T", with how many of each.
local function groupRoles(listing)
    local present, needs = "", ""
    local presentCounts, needCounts = {}, {}
    for _, role in ipairs(Widgets.ROLES) do
        local left = listing.remaining and listing.remaining[role] or 0
        needCounts[role] = left
        presentCounts[role] = math.max(0, EXPECTED[role] - left)
        if left > 0 then
            needs = needs .. role
        end
        if left < EXPECTED[role] then
            present = present .. role
        end
    end
    return present, needs, presentCounts, needCounts
end


local function groupFinderItems(rules)
    local items = {}
    for _, listing in ipairs(QueueWindow.groupFinderPlayers(mode)) do
        -- One the group's filling passed over is left out for a while
        -- (Filler.hidden); how a group comes about stays out of sight.
        if not (mode == "dungeons" and ns.Filler.hidden(listing)) then
            items[#items + 1] = { roles = listing.roles, needs = "", name = listing.name, listing = listing,
                source = listing.chat and "chat" or "finder",
                areas = { ids = listing.dungeons, zones = listing.zones, battlegrounds = listing.battlegrounds,
                    raids = listing.raids },
                dungeonText = areaText(listing.dungeons, listing.zones, listing.battlegrounds, listing.raids),
                player = listing.name,
                time = Widgets.formatTime(listing.age or 0), waited = listing.age or 0,
                level = listing.level, unwanted = unwanted(listing.roles, listing.classToken, listing.level, rules),
                classes = { listing.classToken }, color = { Widgets.classColor(listing.classToken) } }
        end
    end
    return items
end

-- A listed group's members tank, healer, DPS (in WoW's order within a role):
-- { { member, leader, index } }.
local function membersByRole(listing)
    local members = {}
    for i, member in ipairs(listing.memberInfo or {}) do
        members[i] = { member = member, leader = member.leader == true, index = i }
    end
    table.sort(members, function(x, y)
        local a, b = ROLE_ORDER[x.member.role] or 4, ROLE_ORDER[y.member.role] or 4
        if a ~= b then
            return a < b
        end
        return x.index < y.index
    end)
    return members
end

-- A listed group's classes, tank, healer, DPS: everyone's when WoW told
-- them, else the leader's.
local function classesOf(listing)
    local classes = {}
    for _, place in ipairs(membersByRole(listing)) do
        classes[#classes + 1] = place.member.classToken
    end
    if #classes == 0 then
        classes[1] = listing.classToken
    end
    return classes
end

local function groupFinderGroupItems()
    local items = {}
    for _, listing in ipairs(QueueWindow.groupFinderGroups(mode)) do
        local present, needs, presentCounts, needCounts = groupRoles(listing)
        -- A post says what a group needs, not who is in it.
        if listing.chat then
            present, presentCounts = "", { T = 0, H = 0, D = 0 }
        end
        items[#items + 1] = { roles = present, needs = needs, roleCounts = presentCounts, needCounts = needCounts,
            name = (listing.members or 1) > 1 and string.format("%s +%d", listing.leader, listing.members - 1)
                or listing.leader,
            dungeonText = areaText(listing.dungeons, listing.zones, listing.battlegrounds, listing.raids),
            player = listing.leader,
            group = listing, classes = classesOf(listing), source = listing.chat and "chat" or "finder",
            time = Widgets.formatTime(listing.age or 0), waited = listing.age or 0,
            level = listing.level,
            color = { Widgets.classColor(listing.classToken) } }
    end
    return items
end

-- "Healer, 2 DPS" from the letters and, when given, how many of each.
local function describe(letters, counts)
    local names = {}
    for letter in string.gmatch(letters or "", ".") do
        local count = counts and counts[letter] or 1
        names[#names + 1] = (count >= 2 and (count .. " ") or "") .. Widgets.roleName(letter)
    end
    return table.concat(names, ", ")
end

-- A hint at the bottom of a tooltip, in a smaller font. GameTooltip reuses
-- its lines, so the font goes back once the tooltip is cleared.
local shrunk = {}

local function addHint(text)
    GameTooltip:AddLine(text, 0.6, 0.6, 0.6)
    local count = type(GameTooltip.NumLines) == "function" and GameTooltip:NumLines()
    local name = type(GameTooltip.GetName) == "function" and GameTooltip:GetName()
    local line = count and name and _G[name .. "TextLeft" .. count]
    if not line or not GameTooltipTextSmall then
        return
    end
    if not shrunk.hooked then
        shrunk.hooked = true
        GameTooltip:HookScript("OnTooltipCleared", function()
            for small in pairs(shrunk.lines or {}) do
                small:SetFontObject(GameTooltipText)
            end
            shrunk.lines = nil
        end)
    end
    line:SetFontObject(GameTooltipTextSmall)
    shrunk.lines = shrunk.lines or {}
    shrunk.lines[line] = true
end

local function addSourceLine(item)
    if item.source == "addon" then
        GameTooltip:AddLine(L["In the Forever Groups queue: matched for you by itself."], 0.6, 0.6, 0.6, true)
    elseif item.source == "chat" then
        local listing = item.group or item.listing
        GameTooltip:AddLine("\"" .. listing.post .. "\"", 1, 1, 1, true)
        GameTooltip:AddLine(string.format(L["Posted in the LookingForGroup channel %s ago."],
            Widgets.formatTime(GetTime() - listing.at)), 0.6, 0.6, 0.6, true)
    end
end

-- Hovering a row: a party's or group's members and what it still needs, a
-- player's note and why they are faded; and where the row comes from.
function QueueWindow.showRowTooltip(row, item)
    local listing = item and (item.group or item.listing)
    local comment = listing and ns.LfgList.noteOf(listing)
    if not GameTooltip or not item then
        return
    end
    -- Left of the card or row: the column sits at the window's right edge,
    -- where a tooltip on the right would be pushed back over it.
    GameTooltip:SetOwner(row, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    GameTooltip:SetPoint("TOPRIGHT", row, "TOPLEFT", -8, 0)
    if not item.party and not item.group then
        GameTooltip:SetText(item.name, unpack(item.color))
        local areas = item.areas and areaFull(item.areas) or ""
        if areas ~= "" then
            GameTooltip:AddLine(areas, 1, 0.82, 0, true)
        end
        addWhereLine(item)
        local held = item.held
        if held then
            local wait = Widgets.formatTime(held.left)
            local name = Dungeons.name(held.dungeon)
            GameTooltip:AddLine(held.steps and string.format(L["%d zones from %s: Forever Groups waits %s more for "
                .. "someone closer, then invites them."], held.steps, name, wait)
                or string.format(L["Far from %s: Forever Groups waits %s more for someone closer, then invites "
                .. "them."], name, wait), 1, 0.55, 0.24, true)
        end
        local tooFar = item.tooFar
        if tooFar then
            GameTooltip:AddLine(string.format(L["More than 1 zone from %s, or the zone isn't known: not invited "
                .. "(Nearby only)."], Dungeons.name(tooFar.dungeon)), 1, 0.55, 0.24, true)
        end
        local turnedDown = item.turnedDown
        if turnedDown then
            local ago = Widgets.formatTime(GetTime() - turnedDown.at)
            GameTooltip:AddLine(string.format(turnedDown.kind == "declined" and L["Declined your invite %s ago."]
                or L["Didn't answer your invite (%s ago)."], ago), 1, 0.48, 0.36, true)
            GameTooltip:AddLine(turnedDown.kind == "declined"
                and L["Not invited again unless they list again or whisper you."]
                or L["Invited once more if they're still listed in 5 minutes, or when they whisper you."],
                0.8, 0.8, 0.8, true)
        end
        if comment then
            GameTooltip:AddLine("\"" .. comment .. "\"", 1, 1, 1, true)
        end
        if item.unwanted then
            GameTooltip:AddLine(item.unwanted, 1, 0.6, 0.2, true)
            GameTooltip:AddLine(L["Forever Groups won't invite them for you; you still can."], 0.8, 0.8, 0.8, true)
        end
        addSourceLine(item)
        if item.player then
            addHint(L["Right-click: whisper or invite"])
        end
        GameTooltip:Show()
        return
    end
    local needs = (item.needs or "") ~= "" and string.format(L["needs %s"], describe(item.needs, item.needCounts))
        or L["full"]
    if item.party then
        local entry = item.party
        GameTooltip:SetText(string.format(L["Party of %d  ·  %s"], #entry.members, needs), 1, 0.82, 0)
        for i, member in ipairs(entry.members) do
            local spec = i == 1 and ns.Spec.labelInRole(entry.spec)
            local r, g, b = 1, 1, 1
            if i == 1 then
                r, g, b = Widgets.classColor(ns.Specs.decode(entry.spec))
            end
            local leader = i == 1 and (" (" .. L["leader"] .. ")") or ""
            GameTooltip:AddLine(string.format("%s%s  ·  %s%s", member.name, leader,
                spec and (spec .. ", ") or "", Widgets.describeRoles(member.roles)), r, g, b)
        end
        if item.wishes then
            local byRole, order = {}, {}
            for _, wish in ipairs(item.wishes) do
                if wish.class then
                    if not byRole[wish.role] then
                        byRole[wish.role] = {}
                        order[#order + 1] = wish.role
                    end
                    local names = byRole[wish.role]
                    names[#names + 1] = ns.Spec.className(wish.class)
                end
            end
            local parts = {}
            for _, role in ipairs(order) do
                parts[#parts + 1] = Widgets.roleName(role) .. ": " .. table.concat(byRole[role], ", ")
            end
            GameTooltip:AddLine(string.format(L["Wants: %s"], table.concat(parts, "  ·  ")), 0.85, 0.85, 0.85, true)
        end
    else
        GameTooltip:SetText(string.format(L["Group of %d  ·  %s"], listing.members or 1, needs), 1, 0.82, 0)
        if listing.memberInfo and #listing.memberInfo > 0 then
            -- One line per member, tank, healer, DPS: class icon and class
            -- (the leader with a crown and their name) on the left, role and
            -- level on the right.
            for _, place in ipairs(membersByRole(listing)) do
                local member = place.member
                local atlas = "classicon-" .. string.lower(member.classToken)
                local left = ns.Spec.className(member.classToken)
                if Widgets.atlasExists(atlas) then
                    left = "|A:" .. atlas .. ":14:14|a " .. left
                end
                if place.leader then
                    left = left .. "   |TInterface\\GroupFrame\\UI-Group-LeaderIcon:12:12|t " .. listing.leader
                end
                local right = {}
                if member.role then
                    right[1] = Widgets.roleName(member.role)
                end
                if member.level then
                    right[#right + 1] = L["Lvl"] .. " " .. member.level
                end
                local r, g, b = Widgets.classColor(member.classToken)
                GameTooltip:AddDoubleLine(left, table.concat(right, "  ·  "), r, g, b, 0.85, 0.85, 0.85)
            end
        else
            local r, g, b = Widgets.classColor(listing.classToken)
            GameTooltip:AddLine(listing.leader .. " (" .. L["leader"] .. ")", r, g, b)
        end
        if comment then
            GameTooltip:AddLine("\"" .. comment .. "\"", 1, 1, 1, true)
        end
        local membersListed = listing.memberInfo and #listing.memberInfo > 0
        if item.roles ~= "" and not membersListed then
            GameTooltip:AddLine(string.format(L["Has: %s"], describe(item.roles, item.roleCounts)), 0.85, 0.85, 0.85)
        end
        local names = {}
        for _, id in ipairs(listing.dungeons or {}) do
            names[#names + 1] = Dungeons.name(id)
        end
        for _, zone in ipairs(listing.zones or {}) do
            names[#names + 1] = zone
        end
        GameTooltip:AddLine(table.concat(names, ", ") .. "  ·  " .. string.format(L["listed %s"], item.time), 0.85,
            0.85, 0.85, true)
    end
    addWhereLine(item)
    addSourceLine(item)
    if item.player then
        addHint(item.group and L["Right-click: request to join, or whisper the leader"]
            or L["Right-click: whisper the leader"])
    end
    GameTooltip:Show()
end

-- The roles to ask a group for: the ones ticked in the window, else the
-- spec's, else DPS.
local function myRoles()
    local spec = ns.Spec.current()
    return ns.charDb.lastRoles or (spec and spec.roles) or "D"
end

local function firstWanted(ids)
    local wanted = QueueWindow.wantedDungeons()
    for _, id in ipairs(ids) do
        if wanted[id] then
            return id
        end
    end
    return ids[1]
end

-- The right-click menu: whisper or invite a player; for a group, ask its
-- leader to invite you (only while you are not in a group yourself).
function QueueWindow.openMenu(row, item)
    if ns.Demo.isOn() then
        return
    end
    if not item.group then
        ns.PlayerMenu.open(row, item.player)
        return
    end
    local request
    if not IsInGroup() then
        request = { label = "Request to join", run = function()
            if item.group.raids then
                ns.RaidFinder.request(item.group)
            elseif item.group.battlegrounds then
                ns.BgFinder.request(item.group)
            elseif item.group.dungeons then
                ns.Apply.request(item.group, myRoles(), firstWanted(item.group.dungeons))
            else
                ns.QuestFinder.request(item.group, myRoles(), QueueWindow.wantedQuests())
            end
        end }
    end
    ns.PlayerMenu.open(row, item.player, { first = request, whisperLabel = "Whisper leader", noInvite = true })
end

local function combined(addon, finder, nameOf)
    local list, seen = {}, {}
    for _, item in ipairs(addon) do
        list[#list + 1] = item
        seen[nameOf(item)] = true
    end
    for _, item in ipairs(finder) do
        if not seen[nameOf(item)] then
            list[#list + 1] = item
        end
    end
    return list
end

-- Shows the subject of the main window's page, also when that page changed
-- by itself (a group formed, a queue was left).
function setMode(tab)
    tab = (tab == "quests" or tab == "battlegrounds" or tab == "raids") and tab or "dungeons"
    if tab == mode then
        return
    end
    mode = tab
    for _, section in pairs(sections) do
        if type(section) == "table" and section.offset then
            section.offset = 0
        end
    end
end

-- The list of the tab shown, from its scroll offset; returns nothing.
-- Groups: every card in a scrolling area, the last ones cut off where the
-- column ends, so it shows there are more.
local function paintCards(items)
    local area = sections.cardScroll
    local mine = not partyLeads() and myRoles and myRoles() or nil
    local y = 10
    for i = 1, math.max(#items, #sections.cards) do
        local item = items[i]
        if item then
            local card = sections.cards[i] or buildGroupCard(area.content)
            sections.cards[i] = card
            paintGroupCard(card, item, mine)
            card:ClearAllPoints()
            card:SetPoint("TOPLEFT", area.content, "TOPLEFT", 10, -y)
            y = y + (card:GetHeight() or CARD_HEIGHT) + CARD_GAP
        elseif sections.cards[i] then
            sections.cards[i]:Hide()
        end
    end
    area:SetContentHeight(#items > 0 and (y - CARD_GAP + 10) or 1)
end

local function paintList(items, empty)
    local list = sections.list
    local groups = sections.tab == "groups"
    forgetNotes(groups and "card" or "row", items)
    sections.cardScroll:SetShown(groups)
    -- Only the list shown takes the mouse wheel.
    list:EnableMouseWheel(not groups)
    if sections.cardScroll.bar and not groups then
        sections.cardScroll.bar:Hide()
    end
    if groups then
        paintCards(items)
        for _, row in ipairs(sections.rows) do
            row:Hide()
        end
        if sections.bar then
            sections.bar:Hide()
        end
        sections.more:Hide()
        sections.items, sections.most = items, 0
        sections.empty:SetShown(#items == 0)
        sections.empty:SetText(L[empty])
        return
    end
    -- Rows with a note are taller: the list scrolls by the item, as far as
    -- the last ones still fill it.
    local height = list:GetHeight() or 440
    local most, used = #items, 0
    while most > 0 and used + playerRowHeight(items[most]) <= height do
        used = used + playerRowHeight(items[most])
        most = most - 1
    end
    most = math.min(most, math.max(0, #items - 1))
    sections.most = most
    sections.items = items
    sections.offset = math.max(0, math.min(sections.offset, most))
    local visible, y, full = 0, 0, false
    for i = 1, math.max(#items - sections.offset, #sections.rows) do
        local item = items[sections.offset + i]
        local rowHeight = item and playerRowHeight(item)
        full = full or not item or (visible > 0 and y + rowHeight > height)
        if full and i > #sections.rows then
            break
        end
        if not full then
            local row = sections.rows[i] or buildPlayerRow(list, i)
            sections.rows[i] = row
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -y)
            paintPlayerRow(row, item)
            visible, y = visible + 1, y + rowHeight
        elseif sections.rows[i] then
            sections.rows[i]:Hide()
        end
    end
    sections.empty:SetShown(#items == 0)
    sections.empty:SetText(L[empty])
    local scrolls = most > 0
    sections.more:SetShown(scrolls)
    if scrolls then
        sections.more:SetText(string.format(L["%d-%d of %d, scroll for more"], sections.offset + 1,
            sections.offset + visible, #items))
    end
    local bar = sections.bar
    if bar then
        bar:SetShown(scrolls)
        if scrolls then
            sections.painting = true
            bar:SetVisibleExtentPercentage(visible / #items)
            bar:SetPanExtentPercentage(1 / most)
            bar:SetScrollPercentage(sections.offset / most)
            sections.painting = false
        end
    end
end

-- "4 tanks", "0 healers", "9 DPS": who of the players listed can play what;
-- a role nobody can play is shown in red.
local function paintSummary(players)
    local DS = ns.DS
    local counts = { T = 0, H = 0, D = 0 }
    for _, item in ipairs(players) do
        for _, role in ipairs(Widgets.ROLES) do
            if string.find(item.roles or "", role, 1, true) then
                counts[role] = counts[role] + 1
            end
        end
    end
    local words = ns.WindowParts.ROLE_COUNTS
    for _, role in ipairs(Widgets.ROLES) do
        local cell = sections.summary.cells[role]
        local count = counts[role]
        local text = ns.Locale.count(count, words[role][1], words[role][2])
        local number, rest = string.match(text, "^(%d+)%s*(.*)$")
        cell.number:SetText(number or text)
        cell.word:SetText(number and rest or "")
        DS:SetTextColor(cell.number, "text")
        DS:SetTextColor(cell.word, "textMuted")
        cell.box:SetSurface({ DS.roles[role].color, DS.alpha.roleCell })
        -- Icon, number and word centred in the cell together.
        local width = 20 + 7 + (cell.number:GetStringWidth() or 8) + 4 + (cell.word:GetStringWidth() or 30)
        cell.icon:ClearAllPoints()
        cell.icon:SetPoint("LEFT", cell, "CENTER", -width / 2, 0)
    end
end

-- The banner under the title while Forever Groups asks a group to invite the
-- player (ns.SeekStatus "joining"); the rest shows in the window's middle.
local function paintBanner()
    local seek = mode == "dungeons" and ns.SeekStatus.current() or nil
    local banner = sections.banner
    local joining = seek and seek.kind == "joining" and seek or nil
    sections.joining = joining and joining.leader or nil
    if not joining then
        banner:Hide()
        QueueWindow.moveBody(0)
        sections.seekKind = nil
        return
    end
    local height = banner:SetContent(L["Joining a group"],
        string.format(L["%s's group needs a %s. Forever Groups is asking for your invite. Waiting for the "
            .. "leader."], joining.leader, Widgets.roleName(joining.role)), "gold")
    banner:Show()
    QueueWindow.moveBody(height + 15)
    -- The Groups tab once, when joining starts: the group being joined is there.
    if sections.seekKind ~= "joining" then
        sections.tab = "groups"
        sections.offset = 0
    end
    sections.seekKind = "joining"
end

-- Nothing ticked on the Dungeons or Quests tab: "It's quiet here" in place
-- of the counts, tabs and lists, whoever is around (the column shows who
-- looks for what the player wants to do), with Lead a group for a solo
-- player who would join. Returns whether it shows.
local function paintQuiet()
    local W = ns.WindowParts
    local state = ns.Party.state()
    local quests = mode == "quests"
    local ticked = next(quests and QueueWindow.wantedQuests() or QueueWindow.wantedDungeons()) ~= nil
    local quiet = (mode == "dungeons" or quests) and not ticked and not sections.joining
        and not W.searching(mode) and (state == "solo" or state == "leader")
    for _, widget in ipairs({ sections.summary, sections.tabs, sections.tabsLine, sections.list }) do
        widget:SetShown(not quiet)
    end
    if sections.filter then
        sections.filter:SetShown(not quiet)
    end
    sections.quiet:SetShown(quiet)
    if not quiet then
        return false
    end
    sections.cardScroll:Hide()
    sections.empty:Hide()
    sections.more:Hide()
    if sections.bar then
        sections.bar:Hide()
    end
    sections.quiet.text:SetText(L[quests and "Tick one or more quests to see who is looking for them."
        or "Tick one or more dungeons to see who is looking for them."])
    sections.quiet.lead:SetShown(state == "solo" and not W.wantsLead(mode))
    sections.total = 0
    return true
end

function QueueWindow.refresh()
    if not frame or not frame:IsVisible() then
        return
    end
    setMode(ns.WindowParts.currentTab())
    paintBanner()
    local quests = mode == "quests"
    local battlegrounds = mode == "battlegrounds"
    local raids = mode == "raids"
    -- With WoW's Group Finder turned off only Forever Groups players are shown.
    local useFinder = ns.Features.groupFinder()
    sections.refresh:SetShown(useFinder)
    sections.note:SetShown(useFinder)
    local rules = limits()
    local solo, parties = queueLists(rules)
    local finder, groups = {}, {}
    if useFinder then
        finder, groups = groupFinderItems(rules), groupFinderGroupItems()
        local _, updatedAt = ns.LfgList.listings()
        if quests then
            updatedAt = select(2, ns.LfgList.zoneListings())
        elseif mode == "battlegrounds" then
            updatedAt = select(2, ns.LfgList.battlegroundListings())
        elseif raids then
            updatedAt = select(2, ns.LfgList.raidListings())
        end
        if mode == "dungeons" and ns.LfgList.isSearching() then
            sections.note:SetText(L["searching..."])
        elseif updatedAt then
            sections.note:SetText(string.format(L["%s ago"], Widgets.formatTime(GetTime() - updatedAt)))
        else
            sections.note:SetText(L["not searched yet"])
        end
    end
    local function leader(item)
        return item.player or item.name
    end
    local allGroups = sorted(combined(parties, groups, leader), "groups")
    -- The group Forever Groups is joining first, whatever the order.
    for i, item in ipairs(allGroups) do
        if sections.joining and leader(item) == sections.joining then
            table.insert(allGroups, 1, table.remove(allGroups, i))
            break
        end
    end
    local allPlayers = sorted(combined(solo, finder, leader), "players")
    local held = mode == "dungeons" and ns.Filler.held() or {}
    local tooFar = mode == "dungeons" and ns.Filler.tooFarListed() or {}
    local turnedDown = mode == "dungeons" and ns.Filler.turnedDown() or {}
    for _, item in ipairs(allPlayers) do
        item.held = item.source == "finder" and held[item.player or item.name] or nil
        item.tooFar = item.source == "finder" and tooFar[item.player or item.name] or nil
        item.turnedDown = item.source == "finder" and turnedDown[item.player or item.name] or nil
    end
    if paintQuiet() then
        return
    end
    paintSummary(allPlayers)
    sections.total = #allPlayers + #allGroups
    sections.tabs:SetTabCount(1, #allGroups)
    sections.tabs:SetTabCount(2, #allPlayers)
    local leads = partyLeads()
    sections.tabs:SetTabEnabled(1, not leads, "Groups",
        "Your party leads its own group: it doesn't join other groups. Players shows who could fill your open places.")
    if leads and sections.tab == "groups" then
        sections.tab = "players"
        sections.offset = 0
    end
    sections.tabs:Select(sections.tab == "groups" and 1 or 2)
    paintFilterButton()
    local groupsFiltered, playersFiltered = filterCount("groups") > 0, filterCount("players") > 0
    if sections.tab == "groups" then
        paintList(allGroups, ns.Locale.mark((groupsFiltered and "No group matches your filters.")
            or (not useFinder and "No Forever Groups party is queued right now.")
            or (quests and "No groups listed in the zones of your quests.")
            or (battlegrounds and "No groups listed for your battlegrounds.")
            or (raids and "No raid groups listed for your raid.")
            or "No groups listed for your dungeons."))
    else
        paintList(allPlayers, ns.Locale.mark((playersFiltered and "Nobody matches your filters.")
            or (not useFinder and (quests and "Nobody is looking for a questing group right now."
                or "Nobody is in the Forever Groups queue right now."))
            or (quests and "Nobody listed in the zones of your quests.")
            or (battlegrounds and "Nobody listed for your battlegrounds.")
            or (raids and "Nobody listed for your raid.")
            or "Nobody listed for your dungeons."))
    end
end

local function classLabel(class)
    local r, g, b = Widgets.classColor(class)
    local atlas = "classicon-" .. string.lower(class)
    return (Widgets.atlasExists(atlas) and ("|A:" .. atlas .. ":14:14|a ") or "")
        .. string.format("|cff%02x%02x%02x%s|r", math.floor(r * 255), math.floor(g * 255), math.floor(b * 255),
            ns.Spec.className(class))
end

local function classMarkup(class)
    local atlas = "classicon-" .. string.lower(class)
    return Widgets.atlasExists(atlas) and ("|A:" .. atlas .. ":14:14|a") or ""
end

local function allClasses()
    local seen, list = {}, {}
    for _, role in ipairs(Widgets.ROLES) do
        for _, class in ipairs(ns.Compose.classesFor(role)) do
            if not seen[class] then
                seen[class] = true
                list[#list + 1] = class
            end
        end
    end
    table.sort(list, function(a, b)
        return ns.Spec.className(a) < ns.Spec.className(b)
    end)
    return list
end

local function nearRange()
    local level = ns.Party.playerLevel() or 1
    return math.max(1, level - NEAR_LEVELS), level + NEAR_LEVELS
end

-- The filter boxes on the window's top line, left to right, each WoW's own
-- menu with one filter: the players' roles and classes, what the groups need
-- (and room for the player's class), and the level of both. A box with a
-- filter on shows it in gold: the roles and classes as icons, the level range
-- as numbers.
local MAX_BOX_ICONS = 3

-- The box's text, and whether a filter in it is on: "All roles" without one,
-- "Roles: Tank/Healer" with one.
local function boxText(kind)
    local players, groups = sectionFilter("players"), sectionFilter("groups")
    if kind == "roles" then
        if not players.roles then
            return L["All roles"], false
        end
        return string.format("%s: %s", L["Roles"], Widgets.describeRoles(players.roles)), true
    elseif kind == "classes" then
        if not players.classes then
            return L["All classes"], false
        end
        local icons, count = {}, 0
        for _, class in ipairs(allClasses()) do
            if players.classes[class] then
                count = count + 1
                if count <= MAX_BOX_ICONS then
                    icons[#icons + 1] = classMarkup(class)
                end
            end
        end
        local more = count > MAX_BOX_ICONS and (" +" .. (count - MAX_BOX_ICONS)) or ""
        return string.format("%s: %s%s", L["Classes"], table.concat(icons), more), true
    elseif kind == "needs" then
        local mine = groups.myClass and ns.Party.playerClass()
        if not groups.needs and not mine then
            return L["All groups"], false
        end
        local parts = {}
        if groups.needs then
            parts[1] = Widgets.describeRoles(groups.needs)
        end
        if mine then
            parts[#parts + 1] = classMarkup(mine)
        end
        return string.format("%s: %s", L["Needs"], table.concat(parts, " ")), true
    end
    if not players.near and not groups.near then
        return L["All levels"], false
    end
    return string.format("%s: %d-%d", L["Level"], nearRange()), true
end

-- The filter button's text: "Filter", with how many filters are on.
function paintFilterButton()
    local button = sections.filter
    if not button then
        return
    end
    local count = filterCount(sections.tab)
    button:SetText(count > 0 and string.format(L["Filter · %d"], count) or L["Filter"])
    ns.DS:SetTextColor(button.label, count > 0 and "gold" or "goldMuted")
    button:SetWidth(math.ceil(button.label:GetStringWidth() or 40) + 20)
end

local function filterChanged()
    ns.db.whoFilter = filters()
    unsaved = nil
    onInput(10)
    QueueWindow.refresh()
end

local function keepOpen()
    return MenuResponse and MenuResponse.Refresh
end

local function roleChecks(root, filter, key)
    for _, role in ipairs(Widgets.ROLES) do
        root:CreateCheckbox(Widgets.roleMarkup(role, 16) .. " " .. Widgets.roleName(role), function()
            return filter[key] ~= nil and string.find(filter[key], role, 1, true) ~= nil
        end, function()
            local on = not (filter[key] and string.find(filter[key], role, 1, true))
            local roles = Widgets.toggleRole(filter[key], role, on)
            filter[key] = roles ~= "THD" and roles or nil
            filterChanged()
            return keepOpen()
        end)
    end
end

local function toggleCheck(root, text, filter, key)
    root:CreateCheckbox(text, function()
        return filter[key] == true
    end, function()
        filter[key] = not filter[key] or nil
        filterChanged()
        return keepOpen()
    end)
end

-- "All roles" and the like at the top of a box's menu: ticked while the box
-- filters nothing; a click turns its filters off.
local function allCheck(root, kind, text, keys)
    root:CreateCheckbox(text, function()
        return not select(2, boxText(kind))
    end, function()
        for _, key in ipairs(keys) do
            sectionFilter(key[1])[key[2]] = nil
        end
        filterChanged()
        return keepOpen()
    end)
end

local MENUS = {
    roles = function(root)
        allCheck(root, "roles", L["All roles"], { { "players", "roles" } })
        roleChecks(root, sectionFilter("players"), "roles")
    end,
    classes = function(root)
        local players = sectionFilter("players")
        allCheck(root, "classes", L["All classes"], { { "players", "classes" } })
        Widgets.classesByArmor(root, allClasses(), function(menu, class)
            menu:CreateCheckbox(classLabel(class), function()
                return players.classes ~= nil and players.classes[class] == true
            end, function()
                players.classes = players.classes or {}
                players.classes[class] = not players.classes[class] or nil
                if not next(players.classes) then
                    players.classes = nil
                end
                filterChanged()
                return keepOpen()
            end)
        end, function(classes)
            for _, class in ipairs(classes) do
                if not (players.classes and players.classes[class]) then
                    return false
                end
            end
            return true
        end, function(classes, on)
            players.classes = players.classes or {}
            for _, class in ipairs(classes) do
                players.classes[class] = on or nil
            end
            if not next(players.classes) then
                players.classes = nil
            end
            filterChanged()
            return keepOpen()
        end)
    end,
    needs = function(root)
        local groups = sectionFilter("groups")
        allCheck(root, "needs", L["All groups"], { { "groups", "needs" }, { "groups", "myClass" } })
        roleChecks(root, groups, "needs")
        local mine = ns.Party.playerClass()
        if mine then
            root:CreateDivider()
            toggleCheck(root, string.format(L["Room for my class (%s)"], classLabel(mine)), groups, "myClass")
        end
    end,
    level = function(root)
        local low, high = nearRange()
        allCheck(root, "level", L["All levels"], { { "players", "near" }, { "groups", "near" } })
        toggleCheck(root, string.format(L["Players near my level (%d-%d)"], low, high), sectionFilter("players"),
            "near")
        toggleCheck(root, string.format(L["Groups near my level (%d-%d)"], low, high), sectionFilter("groups"),
            "near")
    end,
}

local FILTER_MENUS = { { "roles", ns.Locale.mark("Roles") }, { "classes", ns.Locale.mark("Classes") },
    { "needs", ns.Locale.mark("Groups") }, { "level", ns.Locale.mark("Levels") } }

-- One button for the filters: WoW's menu with a submenu per filter.
local function buildFilter(parent)
    local DS = ns.DS
    local ok, button = pcall(CreateFrame, "DropdownButton", nil, parent)
    local native = ok and button and type(button.SetupMenu) == "function"
    if not native then
        if ok and button then
            button:Hide()
        end
        return nil
    end
    button:SetHeight(DS.size.iconButton)
    button.label = DS:Text(button, "smallBold", "")
    DS:SetTextColor(button.label, "goldMuted")
    button.label:SetPoint("CENTER")
    button:SetFontString(button.label)
    DS:Hover(button, "control", "medium")
    ns.OwnMenu.setup(button, function(_, root)
        ns.WindowParts.scaleMenu(root)
        for _, entry in ipairs(FILTER_MENUS) do
            local sub = root:CreateButton(L[entry[2]] .. ": " .. (boxText(entry[1])))
            MENUS[entry[1]](sub)
        end
    end)
    button.native = true
    return button
end

-- Everything under the banner a height lower (0: no banner).
-- Hidden while the bosses take the column (ns.BossPanel).
function QueueWindow.setVisible(shown)
    if frame then
        frame:SetShown(shown)
    end
end

function QueueWindow.moveBody(shift)
    local body = sections.body
    body:ClearAllPoints()
    body:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -shift)
    body:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -shift)
end

local function build(column)
    local DS = ns.DS
    local S = DS.space
    frame = CreateFrame("Frame", "ForeverGroupsQueueFrame", column)
    frame:SetAllPoints(column)
    frame:SetScript("OnShow", QueueWindow.refresh)
    frame:HookScript("OnHide", function()
        ns.PlayerMenu.hide()
    end)
    local title = DS:CreateSectionHeader(frame, "Who is looking")
    title:SetPoint("TOPLEFT", frame, "TOPLEFT", S.xxl, -19)
    title:SetPoint("RIGHT", frame, "RIGHT", -S.xxl, 0)
    sections.title = title
    -- WoW's own refresh icon (its Group Finder's) at the title's right, the
    -- time of the last search before it.
    local refresh = DS:CreateIconButton(frame, nil, DS.assets.refreshIcon)
    refresh.box:SetEdge("border")
    refresh:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -S.xxl, -19 + (DS.size.iconButton - 20) / 2)
    refresh.iconLabel = "Refresh"
    sections.refresh = refresh
    Widgets.tooltip(sections.refresh, "Refresh", "Searches WoW's Group Finder again. The list also refreshes "
        .. "when you scroll it, click in this window, or press keys while playing (at most every 10 seconds).")
    sections.refresh:SetScript("OnClick", function()
        onInput(3)
        QueueWindow.refresh()
    end)
    ns.on("ADDON_ACTION_BLOCKED", function(addon)
        if wheelSearching and addon == ns.addonName then
            wheelBlocked = true
            ns.Log.debug("scrolling may not search the Group Finder; only clicks and keys will")
        end
    end)
    sections.note = DS:Text(frame, "small", "")
    sections.note:SetJustifyH("RIGHT")
    sections.note:SetPoint("RIGHT", sections.refresh, "LEFT", -S.m, 0)

    -- What Forever Groups is doing for you (joining a group, forming one)
    -- under the title; everything under it moves down by its height: their
    -- tops hang from body.
    sections.banner = DS:CreateStatusBanner(frame, INNER)
    sections.banner:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, SUMMARY_TOP)
    sections.banner:Hide()
    local body = CreateFrame("Frame", nil, frame)
    body:SetHeight(1)
    sections.body = body
    QueueWindow.moveBody(0)

    -- Tanks, healers and DPS looking, a cell each.
    local summary = CreateFrame("Frame", nil, frame)
    summary:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, SUMMARY_TOP)
    summary:SetSize(INNER, SUMMARY_HEIGHT)
    DS:Box(summary, "none", "line")
    summary.cells = {}
    -- One bar in three: the cells touch, each tinted in its role's colour.
    local cellWidth = (INNER - 2) / 3
    for i, role in ipairs(Widgets.ROLES) do
        local cell = CreateFrame("Frame", nil, summary)
        cell:SetSize(cellWidth, SUMMARY_HEIGHT - 2)
        cell:SetPoint("LEFT", summary, "LEFT", 1 + (i - 1) * cellWidth, 0)
        cell.box = DS:Box(cell, { DS.roles[role].color, DS.alpha.roleCell }, "none", "small")
        cell.number = DS:Text(cell, "smallBold", "")
        cell.word = DS:Text(cell, "small", "")
        cell.icon = Widgets.roleIcon(cell, role, 22)
        cell.number:SetPoint("LEFT", cell.icon, "RIGHT", 7, 0)
        cell.word:SetPoint("LEFT", cell.number, "RIGHT", 4, 0)
        summary.cells[role] = cell
    end
    sections.summary = summary

    sections.tab = "players"
    sections.tabs = DS:CreateTabs(frame, { "Groups", "Players" }, { height = TABS_HEIGHT, gap = 6, selected = 2,
        width = INNER - 72,
        onSelect = function(index)
            sections.tab = index == 1 and "groups" or "players"
            sections.offset = 0
            QueueWindow.refresh()
        end })
    sections.tabs:SetPoint("TOPLEFT", body, "TOPLEFT", PAD - 15, TABS_TOP)
    local line = DS:Divider(frame)
    line:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, TABS_TOP - TABS_HEIGHT)
    line:SetPoint("TOPRIGHT", body, "TOPRIGHT", -PAD, TABS_TOP - TABS_HEIGHT)
    sections.tabsLine = line
    sections.filter = buildFilter(frame)
    sections.filterNative = sections.filter ~= nil
    if sections.filter then
        sections.filter:SetPoint("RIGHT", body, "TOPRIGHT", -PAD, TABS_TOP - TABS_HEIGHT / 2)
        sections.filter.iconLabel = "Filter"
    end

    local list = CreateFrame("Frame", nil, frame)
    list:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, LIST_TOP)
    list:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD - 7, 30)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
        local most = sections.most or 0
        local step = sections.tab == "groups" and 1 or 3
        sections.offset = math.min(most, math.max(0, sections.offset - delta * step))
        if not wheelBlocked then
            wheelSearching = true
            QueueWindow.searchIfStale(10)
            wheelSearching = false
        end
        QueueWindow.refresh()
    end)
    sections.list = list
    sections.rows, sections.cards, sections.offset = {}, {}, 0
    -- The groups' cards scroll by the pixel; they need room around them for
    -- their glow, so the area reaches to the column's edges.
    sections.cardScroll = DS:CreateScrollArea(frame)
    sections.cardScroll:SetPoint("TOPLEFT", body, "TOPLEFT", PAD - 10, LIST_TOP + 10)
    sections.cardScroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -2, 4)
    sections.cardScroll:Hide()
    local ok, bar = pcall(CreateFrame, "EventFrame", nil, list, "MinimalScrollBar")
    if ok and bar and type(bar.SetScrollPercentage) == "function" and type(bar.RegisterCallback) == "function" then
        sections.bar = bar
        -- At the column's right edge, clear of the rows.
        bar:SetPoint("TOP", list, "TOP", 0, 0)
        bar:SetPoint("BOTTOM", list, "BOTTOM", 0, 0)
        bar:SetPoint("RIGHT", frame, "RIGHT", -4, 0)
        bar:Hide()
        local events = _G.BaseScrollBoxEvents
        bar:RegisterCallback((events and events.OnScroll) or "OnScroll", function(_, percentage)
            if sections.painting then
                return
            end
            local most = sections.most or 0
            local offset = math.floor((tonumber(percentage) or 0) * most + 0.5)
            if offset ~= sections.offset then
                sections.offset = offset
                QueueWindow.refresh()
            end
        end, list)
    elseif ok and bar then
        bar:Hide()
    end
    sections.empty = DS:Text(frame, "small", "")
    sections.empty:SetPoint("TOP", list, "TOP", 0, -40)
    sections.empty:SetWidth(260)
    sections.empty:SetWordWrap(true)
    sections.empty:SetJustifyH("CENTER")
    sections.more = DS:Text(frame, "small", "")
    sections.more:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", PAD, 10)

    -- Nobody to show: a title, a line on what to do, and Lead a group.
    local quiet = CreateFrame("Frame", nil, frame)
    quiet:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, SUMMARY_TOP)
    quiet:SetPoint("RIGHT", frame, "RIGHT", -PAD, 0)
    quiet:SetHeight(300)
    quiet.title = DS:Text(quiet, "cardTitle", L["It's quiet here"])
    DS:SetTextColor(quiet.title, "gold")
    quiet.title:SetPoint("TOP", quiet, "TOP", 0, -111)
    quiet.text = DS:Text(quiet, "body", "")
    DS:SetTextColor(quiet.text, "textMuted")
    quiet.text:SetPoint("TOP", quiet.title, "BOTTOM", 0, -S.l)
    quiet.text:SetWidth(INNER - 2 * PAD - 20)
    quiet.text:SetWordWrap(true)
    quiet.text:SetJustifyH("CENTER")
    quiet.lead = DS:CreateButton(quiet, "Lead a group", "secondary")
    quiet.lead:SetPoint("TOP", quiet.text, "BOTTOM", 0, -S.xl)
    quiet.lead:SetScript("OnClick", function()
        ns.WindowParts.setWantsLead(true)
    end)
    quiet:Hide()
    sections.quiet = quiet
end

-- Who is looking is the main window's right column: built with it, shown
-- with it.
function QueueWindow.attach(main)
    build(ns.WindowParts.right)
    setMode(ns.WindowParts.currentTab())
    ns.LfgList.onUpdate(ns.Window.refresh)
    main:HookScript("OnShow", function()
        QueueWindow.refresh()
    end)
end

-- Opens the main window, which shows Who is looking in its right column;
-- from a click or typed command, so it may search WoW's Group Finder.
function QueueWindow.toggle()
    ns.Window.show()
    QueueWindow.searchIfStale(10)
end

function QueueWindow.show()
    ns.Window.show()
    QueueWindow.searchIfStale(10)
end

function QueueWindow.setShown(shown)
    if shown then
        ns.Window.show()
    end
end

-- Shows the Groups ("groups") or Players ("players") tab.
function QueueWindow.showTab(tab)
    sections.tab = tab == "groups" and "groups" or "players"
    sections.offset = 0
    QueueWindow.refresh()
end

-- What a filter is set to ("All roles", "Roles: Tank"), for its menu entry.
function QueueWindow.filterText(kind)
    return (boxText(kind))
end

-- How many players and groups the column lists, for the header's status.
function QueueWindow.lookingTotal()
    return sections.total or 0
end

function QueueWindow.banner()
    return sections.banner
end

function QueueWindow.summary()
    return sections.summary
end

function QueueWindow.filterButton()
    return sections.filter
end

function QueueWindow.subject()
    return mode
end

function QueueWindow.isShown()
    return frame ~= nil and frame:IsVisible()
end

function QueueWindow.frame()
    return frame
end

ns.QueueWindow = QueueWindow
