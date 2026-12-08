local _, ns = ...

local Log = ns.Log
local RaidLoot = ns.RaidLoot
local Raids = ns.Raids

-- The raid the player is in, once it is complete or joined: when it started,
-- the bosses down (ENCOUNTER_END), its loot and how the leader hands it out.
-- With the leader's rules other than Need / Greed the leader becomes master
-- looter; an item from the loot window is rolled for (/roll for main spec,
-- /roll 99 for off spec), RaidLoot.decide says who gets it and why, and Give
-- hands it over (GiveMasterLoot). Players with Forever Groups reserve items
-- and see the rolls; everyone's loot shows from WoW's loot lines. Kept over
-- a /reload in charDb.raidRun.
local RaidRun = {}

local PREFIX = "v1|RL|"
local ROLL_TIME = 20
local RULES_GAP = 10
local MASTER_GAP = 30
local MASTER_TRIES = 3
-- A raid joined or led this long ago is still the one the player is in.
local REMEMBER = 6 * 3600
local GIVE_CHECK = 1.5
local MASTER_LOOTER = 2
-- Right after a login WoW may not know the group yet: out of any group this
-- long before the raid counts as left.
local UNGROUPED_WAIT = 10

local run
local loot
local masterTriedAt
local rulesSentAt, rulesSent
local reservesWanted, reservesSentAt
local ungroupedSince
local giving

local function now()
    return GetTime()
end

local function isSecret(value)
    return ns.isSecret and ns.isSecret(value)
end

local function send(text)
    return ns.Comm.sendParty(PREFIX .. text)
end

local function save()
    ns.charDb.raidRun = run
end

-- The raid the player is in: Forever Groups found or built it (the Raids
-- tab), else the raid instance they are in.
local function knownRaid()
    local _, instanceType = IsInInstance()
    if instanceType == "pvp" or ns.BgFinder.isActive() or ns.BgQueue.isQueued() then
        return nil
    end
    local joined = ns.charDb.raidJoined
    if type(joined) == "table" and Raids.get(joined.raid) and GetServerTime() - (joined.at or 0) < REMEMBER then
        return joined.raid
    end
    local name, kind = GetInstanceInfo()
    if kind == "raid" and type(name) == "string" and not isSecret(name) then
        for _, raid in ipairs(Raids.list) do
            if name == raid.name or name == Raids.name(raid.id) then
                return raid.id
            end
        end
    end
    return nil
end

-- Remembers the raid Forever Groups found or built for the player.
function RaidRun.remember(id)
    ns.charDb.raidJoined = { raid = id, at = GetServerTime() }
end

local function members()
    local list = {}
    if not (IsInRaid and IsInRaid()) then
        return list
    end
    local roster = _G.GetRaidRosterInfo
    for i = 1, GetNumGroupMembers() or 0 do
        local unit = "raid" .. i
        local name = ns.Party.unitName(unit)
        if name then
            local _, class = UnitClass(unit)
            local group = 1
            if type(roster) == "function" then
                local ok, _, _, subgroup = pcall(roster, i)
                group = ok and tonumber(subgroup) or group
            end
            local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit)
            list[#list + 1] = { name = name, class = class, group = group, index = i,
                role = ({ TANK = "T", HEALER = "H", DAMAGER = "D" })[role], self = name == ns.selfName,
                leader = UnitIsGroupLeader(unit) == true }
        end
    end
    return list
end
RaidRun.members = members

local function inRaid(name)
    for _, member in ipairs(members()) do
        if member.name == name then
            return member
        end
    end
    return nil
end

local function isLeader()
    return IsInRaid and IsInRaid() and UnitIsGroupLeader("player") == true
end

local function lootMethod()
    local get = C_PartyInfo and C_PartyInfo.GetLootMethod
    if type(get) ~= "function" then
        return nil
    end
    local ok, method, partyIndex, raidIndex = pcall(get)
    if not ok or isSecret(method) then
        return nil
    end
    return method, partyIndex, raidIndex
end

-- Whether the player hands out the loot: master looter themselves.
function RaidRun.isMasterLooter()
    local method, partyIndex, raidIndex = lootMethod()
    if method ~= MASTER_LOOTER then
        return false
    end
    if type(raidIndex) == "number" and IsInRaid and IsInRaid() then
        return UnitIsUnit("raid" .. raidIndex, "player") == true
    end
    if type(partyIndex) == "number" then
        return partyIndex == 0
    end
    return isLeader()
end

-- The rules the raid's loot follows: the leader's own choice, or what the
-- leader's Forever Groups said.
local function myRules()
    return RaidLoot.rules(ns.charDb.lootRules, ns.charDb.lootReserve)
end

local function start(id)
    run = { raid = id, startedAt = GetServerTime(), kills = {}, unplaced = {}, log = {}, reserves = {},
        mine = {}, rules = isLeader() and myRules() or nil }
    local saved = ns.charDb.raidReserves
    if type(saved) == "table" and saved.raid == id and type(saved.items) == "table" then
        run.mine = saved.items
    end
    masterTriedAt, rulesSentAt, rulesSent = nil, nil, nil
    save()
    Log.debug("raid run: %s", Raids.englishName(id))
    send("Q")
end

local function stop()
    if run then
        Log.debug("raid run over: %s", Raids.englishName(run.raid))
    end
    run, loot, giving = nil, nil, nil
    ns.charDb.raidRun, ns.charDb.raidJoined = nil, nil
end

function RaidRun.current()
    return run
end

function RaidRun.raid()
    return run and Raids.get(run.raid)
end

-- Whether the window shows the raid: in it, not still building it.
function RaidRun.showing()
    return run ~= nil and IsInRaid ~= nil and IsInRaid() == true and not ns.RaidFinder.isActive()
end

function RaidRun.rules()
    return (run and run.rules) or RaidLoot.rules(nil, nil)
end

-- How many items each player got this raid.
function RaidRun.wins()
    local wins = {}
    for _, entry in ipairs(run and run.log or {}) do
        wins[entry.name] = (wins[entry.name] or 0) + 1
    end
    return wins
end

-- The players in the raid who reserved an item.
function RaidRun.reservers(id)
    local names = {}
    if not run then
        return names
    end
    local present = {}
    for _, member in ipairs(members()) do
        present[member.name] = true
    end
    for name, items in pairs(run.reserves) do
        for _, item in ipairs(items) do
            if item == id and present[name] then
                names[name] = true
            end
        end
    end
    for _, item in ipairs(run.mine) do
        if item == id and ns.selfName then
            names[ns.selfName] = true
        end
    end
    return names
end

-- Reserves lock once the first boss is down (seen here, or the leader says
-- so): nobody picks an item after seeing what drops.
function RaidRun.reservesLocked()
    if not run then
        return false
    end
    return run.locked == true or next(run.kills) ~= nil or #run.unplaced > 0
end

function RaidRun.myReserves()
    return run and run.mine or {}
end

local function sendReserves()
    if not run then
        return
    end
    local ids = {}
    for _, id in ipairs(run.mine) do
        ids[#ids + 1] = tostring(id)
    end
    reservesWanted, reservesSentAt = nil, now()
    send("R|" .. (#ids > 0 and table.concat(ids, ",") or "-"))
end

-- Reserves an item, or lets go of it; at most the rules' count.
function RaidRun.toggleReserve(id)
    if not run or RaidRun.reservesLocked() then
        return false
    end
    for i, item in ipairs(run.mine) do
        if item == id then
            table.remove(run.mine, i)
            ns.charDb.raidReserves = { raid = run.raid, items = run.mine }
            sendReserves()
            return true
        end
    end
    if #run.mine >= RaidRun.rules().reserves then
        return false
    end
    run.mine[#run.mine + 1] = id
    ns.charDb.raidReserves = { raid = run.raid, items = run.mine }
    save()
    sendReserves()
    return true
end

-- Every item a player may reserve here, per boss.
function RaidRun.reservable()
    local raid = RaidRun.raid()
    local seen = ns.db.raidLootSeen and raid and ns.db.raidLootSeen[raid.id]
    return RaidLoot.items(raid, seen)
end

-- The bosses down: { [index] = seconds after the start }, and kills WoW
-- named a boss the list doesn't know.
function RaidRun.kills()
    return run and run.kills or {}, run and run.unplaced or {}
end

-- The first boss not down yet: its index, or nil.
function RaidRun.nextBoss()
    local raid = RaidRun.raid()
    if not raid then
        return nil
    end
    for i = 1, #raid.bosses do
        if not run.kills[i] and not run.kills[tostring(i)] then
            return i
        end
    end
    return nil
end

-- The boss of the raid a kill was, also when WoW names it in the client's
-- language: by its encounter id where the dungeon data has it, and a raid of
-- one boss is that boss.
local function killedBoss(raid, encounterId, name)
    local index = RaidLoot.bossIndex(raid, name)
    if index or not raid then
        return index
    end
    if raid.dungeon and type(encounterId) == "number" and not isSecret(encounterId) then
        local kill = { [tostring(encounterId)] = name or true }
        for _, boss in ipairs(ns.DungeonBosses.list(raid.dungeon)) do
            if ns.DungeonBosses.isKilled(boss, kill) then
                return RaidLoot.bossIndex(raid, boss.name)
            end
        end
    end
    if #(raid.bosses or {}) == 1 then
        return 1
    end
    return nil
end

local function onEncounterEnd(encounterId, name, _, _, success)
    if not run or isSecret(success) or success ~= 1 then
        return
    end
    name = not isSecret(name) and type(name) == "string" and name or nil
    local raid = RaidRun.raid()
    local index = killedBoss(raid, encounterId, name)
    local at = GetServerTime() - run.startedAt
    if index then
        run.kills[index] = run.kills[index] or at
    elseif name then
        run.unplaced[#run.unplaced + 1] = { name = name, at = at }
    end
    run.lastBoss = (index and raid.bosses[index]) or name or run.lastBoss
    save()
    Log.debug("raid boss down: %s", tostring(name))
    ns.Window.refresh()
end

-- The loot window's items the master looter hands out: { slot, link, id,
-- quality }, the oldest first; nil while it is shut.
function RaidRun.lootWindow()
    return loot
end

local function readLoot()
    loot = nil
    if not run or not RaidRun.isMasterLooter() then
        return
    end
    local threshold = tonumber(GetLootThreshold and GetLootThreshold()) or 2
    local items = {}
    for slot = 1, tonumber(GetNumLootItems and GetNumLootItems()) or 0 do
        local link = GetLootSlotLink(slot)
        local _, _, _, _, quality = GetLootSlotInfo(slot)
        local id = RaidLoot.itemId(link)
        if id and not isSecret(link) and (tonumber(quality) or 0) >= threshold then
            items[#items + 1] = { slot = slot, link = link, id = id, quality = tonumber(quality) }
        end
    end
    loot = items
    ns.Window.refresh()
end

local function onSlotCleared(slot)
    if not loot then
        return
    end
    for i, item in ipairs(loot) do
        if item.slot == slot then
            table.remove(loot, i)
            break
        end
    end
    if run and run.roll and run.roll.slot == slot then
        run.roll.slot = nil
    end
    ns.Window.refresh()
end

local function rollTemplate()
    return _G.RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)"
end

-- The roll going on (or just over): { id, link, endsAt, rolls, closed,
-- given }, nil without one.
function RaidRun.roll()
    return run and run.roll
end

-- Who gets the item rolled for, by the raid's rules.
function RaidRun.decision()
    local roll = run and run.roll
    if not roll then
        return nil
    end
    return RaidLoot.decide(roll.rolls, { reservers = RaidRun.reservers(roll.id), wins = RaidRun.wins(),
        rules = RaidRun.rules() })
end

local function reserversText(id)
    local names = {}
    for name in pairs(RaidRun.reservers(id)) do
        names[#names + 1] = name
    end
    table.sort(names)
    return names
end

local function raidChat(text)
    if text then
        ns.Whispers.sayParty(text)
    end
end

-- From a click: the raid rolls for an item of the loot window (or again for
-- the one rolled for).
function RaidRun.startRoll(item)
    if not run or not item or not item.id then
        return false
    end
    run.roll = { id = item.id, link = item.link, slot = item.slot, endsAt = now() + ROLL_TIME, rolls = {},
        mine = true }
    local rules = RaidRun.rules()
    local names = reserversText(item.id)
    local text = ns.Messages.text("raidRoll", { item = item.link or ("item:" .. item.id),
        reserved = (#names > 0 and rules.softReserve) and table.concat(names, ", ") or nil,
        how = rules.msOs and "100 for main spec, /roll 99 for off spec" or "100" })
    raidChat(text)
    send("S|" .. item.id .. "|" .. ROLL_TIME)
    Log.info("Rolling for %s.", item.link or tostring(item.id))
    ns.Window.refresh()
    return true
end

function RaidRun.rollAgain()
    local roll = run and run.roll
    if roll then
        return RaidRun.startRoll({ id = roll.id, link = roll.link, slot = roll.slot })
    end
    return false
end

local function closeRoll()
    local roll = run and run.roll
    if not roll or roll.closed or now() < roll.endsAt then
        return
    end
    roll.closed = true
    local decision = RaidRun.decision()
    if decision and decision.winner and roll.mine then
        local winner = decision.winner
        raidChat(ns.Messages.text("raidRollWinner", { name = winner.name, item = roll.link or "",
            roll = winner.roll }))
        send(string.format("W|%d|%s|%d|%s", roll.id, winner.name, winner.roll,
            winner.reserved and "R" or winner.spec))
    end
    save()
    ns.Window.refresh()
end

-- How a winner got the item, for the loot log.
local function noteWinner(id, name, roll, how)
    if run then
        run.lastWinner = { id = id, name = name, roll = roll, how = how }
    end
end

-- The candidate number WoW gives this player for the loot slot.
local function candidate(slot, name)
    local get = _G.GetMasterLootCandidate
    if type(get) ~= "function" then
        return nil
    end
    for i = 1, 40 do
        local ok, found = pcall(get, slot, i)
        if ok and type(found) == "string" and not isSecret(found) then
            if found == name or ns.Whispers.find({ [name] = true }, found) then
                return i
            end
            local first = string.match(name, "^(%S+)")
            if found == first then
                return i
            end
        end
    end
    return nil
end

-- From a click: hands the item rolled for to the winner. Returns true, or
-- false and why (an English text).
function RaidRun.give()
    local roll = run and run.roll
    local decision = RaidRun.decision()
    local winner = decision and decision.winner
    if not (roll and roll.closed and winner) then
        return false, ns.Locale.mark("nobody won it yet")
    end
    if not roll.slot or not loot then
        return false, ns.Locale.mark("open the loot window to hand it out")
    end
    local index = candidate(roll.slot, winner.name)
    if not index then
        return false, ns.Locale.mark("WoW won't give this item to that player")
    end
    local ok = pcall(GiveMasterLoot, roll.slot, index)
    noteWinner(roll.id, winner.name, winner.roll, winner.reserved and "R" or winner.spec)
    roll.given = winner.name
    giving = { slot = roll.slot, id = roll.id, name = winner.name, at = now() }
    if ok then
        Log.info("Gave %s to %s.", roll.link or tostring(roll.id), winner.name)
    else
        Log.info("WoW refused to give %s to %s.", roll.link or tostring(roll.id), winner.name)
    end
    save()
    ns.Window.refresh()
    return ok
end

-- From a click, a player in the raid rolls (main spec 100, off spec 99).
function RaidRun.rollMine(offSpec)
    if type(RandomRoll) == "function" then
        RandomRoll(1, offSpec and 99 or 100)
    end
end

local function onSystem(text)
    if not run or isSecret(text) or type(text) ~= "string" then
        return
    end
    local roll = run.roll
    if not roll or roll.closed then
        return
    end
    local name, value, low, high = RaidLoot.parseRoll(text, rollTemplate())
    if not name then
        return
    end
    local member = inRaid(name)
    if not member and name == UnitName("player") then
        member = { name = ns.selfName }
    end
    if not member then
        for _, other in ipairs(members()) do
            if string.match(other.name, "^(%S+)") == name then
                member = other
            end
        end
    end
    if member then
        roll.rolls[#roll.rolls + 1] = { name = member.name, roll = value, low = low, high = high }
        save()
        ns.Window.refresh()
    end
end

local function qualityOf(id, link)
    local get = C_Item and C_Item.GetItemQualityByID
    if type(get) == "function" then
        local ok, quality = pcall(get, id)
        if ok and type(quality) == "number" then
            return quality
        end
    end
    local colors = { a335ee = 4, ["0070dd"] = 3, ff8000 = 5, ["1eff00"] = 2 }
    local color = type(link) == "string" and string.match(link, "|cff(%x%x%x%x%x%x)")
    return color and colors[string.lower(color)] or nil
end

local function learn(id, link, boss, quality)
    if not (run and boss) then
        return
    end
    ns.db.raidLootSeen = ns.db.raidLootSeen or {}
    local raid = ns.db.raidLootSeen[run.raid] or {}
    ns.db.raidLootSeen[run.raid] = raid
    raid[boss] = raid[boss] or {}
    if not raid[boss][id] then
        raid[boss][id] = { name = type(link) == "string" and string.match(link, "%[(.-)%]") or nil,
            quality = quality }
    end
end

local function onLoot(text)
    if not run or isSecret(text) or type(text) ~= "string" then
        return
    end
    local name, link = RaidLoot.parseLoot(text, { other = _G.LOOT_ITEM, otherMany = _G.LOOT_ITEM_MULTIPLE,
        self = _G.LOOT_ITEM_SELF, selfMany = _G.LOOT_ITEM_SELF_MULTIPLE }, ns.selfName)
    local id = RaidLoot.itemId(link)
    if not (name and id) then
        return
    end
    local quality = qualityOf(id, link)
    local inside = IsInInstance and IsInInstance()
    if not inside or (quality or 0) < 3 then
        return
    end
    local member = inRaid(name)
    name = member and member.name or name
    local entry = { id = id, link = link, name = name, boss = run.lastBoss, at = GetServerTime() - run.startedAt }
    local won = run.lastWinner
    if won and won.id == id and won.name == name then
        entry.how, entry.roll = won.how, won.roll
        run.lastWinner = nil
    end
    run.log[#run.log + 1] = entry
    learn(id, link, run.lastBoss, quality)
    if giving and giving.id == id then
        giving = nil
    end
    save()
    ns.Window.refresh()
end

-- The leader becomes master looter with rules other than Need / Greed,
-- out of combat, a few tries apart; once master loot is on, the leader's
-- own changes in WoW (another looter, another method) stay.
local function wantMasterLoot()
    if not run or run.masterSet or not isLeader() or RaidRun.rules().needGreed or InCombatLockdown() then
        return
    end
    local method = lootMethod()
    if method == MASTER_LOOTER then
        run.masterSet = true
        save()
        return
    end
    if method == nil then
        return
    end
    run.masterTries = run.masterTries or 0
    if run.masterTries >= MASTER_TRIES or (masterTriedAt and now() - masterTriedAt < MASTER_GAP) then
        return
    end
    masterTriedAt = now()
    run.masterTries = run.masterTries + 1
    if pcall(C_PartyInfo.SetLootMethod, MASTER_LOOTER, ns.selfName) then
        Log.info("Loot: you hand it out (master looter).")
    else
        Log.info("Loot: WoW didn't make you master looter.")
    end
    save()
end

-- The leader's rules to the raid when they change (or someone asks).
local function sendRules(force)
    if not run or not isLeader() then
        return
    end
    run.rules = myRules()
    local text = RaidLoot.encodeRules(run.rules) .. (RaidRun.reservesLocked() and "|L" or "")
    if not force and (text == rulesSent or (rulesSentAt and now() - rulesSentAt < RULES_GAP)) then
        return
    end
    rulesSentAt, rulesSent = now(), text
    send("U|" .. text)
end

function RaidRun.onMessage(sender, text)
    if type(text) ~= "string" or string.sub(text, 1, #PREFIX) ~= PREFIX then
        return false
    end
    if not run then
        return true
    end
    local body = string.sub(text, #PREFIX + 1)
    local kind, rest = string.match(body, "^(%a)|?(.*)$")
    local member = inRaid(sender)
    local leader = member and member.leader
    local method, _, looterIndex = lootMethod()
    local handsOut = leader or (member ~= nil and method == MASTER_LOOTER and looterIndex == member.index)
    if kind == "Q" then
        -- Answered from the tick, a gap apart: a whole raid asks at once.
        rulesSent = nil
        reservesWanted = #run.mine > 0 or nil
    elseif kind == "U" and leader then
        local rules, locked = string.match(rest or "", "^([^|]*)(.*)$")
        run.rules = RaidLoot.decodeRules(rules) or run.rules
        run.locked = run.locked or locked == "|L" or nil
        save()
    elseif kind == "R" and not RaidRun.reservesLocked() then
        local ids = {}
        for id in string.gmatch(rest or "", "%d+") do
            ids[#ids + 1] = tonumber(id)
        end
        run.reserves[sender] = ids
        save()
    elseif kind == "S" and handsOut then
        local id, seconds = string.match(rest or "", "^(%d+)|(%d+)$")
        id = tonumber(id)
        if id then
            local get, link = (C_Item and C_Item.GetItemInfo) or GetItemInfo, nil
            if type(get) == "function" then
                local ok, _, found = pcall(get, id)
                link = ok and found or nil
            end
            run.roll = { id = id, link = link, endsAt = now() + (tonumber(seconds) or ROLL_TIME), rolls = {} }
        end
    elseif kind == "W" and handsOut then
        local id, name, roll, how = string.match(rest or "", "^(%d+)|([^|]+)|(%d+)|(%a+)$")
        if id then
            noteWinner(tonumber(id), name, tonumber(roll), how)
        end
    end
    ns.Window.refresh()
    return true
end

-- Every second: start or end the run with the raid, the leader's rules
-- and master loot, the roll's end, a hand-out WoW said nothing about.
function RaidRun.tick()
    local inRaidNow = IsInRaid and IsInRaid()
    if not inRaidNow then
        if IsInGroup() then
            ungroupedSince = nil
            return
        end
        ungroupedSince = ungroupedSince or now()
        if now() - ungroupedSince >= UNGROUPED_WAIT
            and (run or (ns.charDb.raidJoined and not ns.RaidFinder.isActive())) then
            stop()
            ns.Window.refresh()
        end
        return
    end
    ungroupedSince = nil
    if not run then
        local saved = ns.charDb.raidRun
        local id = knownRaid()
        if type(saved) == "table" and Raids.get(saved.raid) and (not id or saved.raid == id) then
            run = saved
            run.kills = run.kills or {}
            run.unplaced, run.log, run.reserves, run.mine = run.unplaced or {}, run.log or {}, run.reserves or {},
                run.mine or {}
            send("Q")
        elseif id then
            start(id)
        end
        if not run then
            return
        end
    end
    if ns.RaidFinder.isActive() then
        return
    end
    sendRules(false)
    if reservesWanted and not (reservesSentAt and now() - reservesSentAt < RULES_GAP) then
        sendReserves()
    end
    wantMasterLoot()
    closeRoll()
    if giving and now() - giving.at > GIVE_CHECK then
        local still = loot and giving.slot and GetLootSlotLink(giving.slot)
        if still and RaidLoot.itemId(still) == giving.id then
            Log.info("%s didn't get the item: WoW kept it in the loot window (full bags?).", giving.name)
            if run.roll then
                run.roll.given = nil
            end
        end
        giving = nil
    end
end

function RaidRun.init()
    run = type(ns.charDb.raidRun) == "table" and ns.charDb.raidRun or nil
    if run then
        run.kills = run.kills or {}
        run.unplaced, run.log, run.reserves, run.mine = run.unplaced or {}, run.log or {}, run.reserves or {},
            run.mine or {}
        if run.roll and not run.roll.closed then
            run.roll.closed = true
        end
    end
    ns.on("ENCOUNTER_END", onEncounterEnd)
    ns.on("CHAT_MSG_SYSTEM", onSystem)
    ns.on("CHAT_MSG_LOOT", onLoot)
    ns.on("LOOT_READY", readLoot)
    ns.on("LOOT_OPENED", readLoot)
    ns.on("LOOT_CLOSED", function()
        loot = nil
        ns.Window.refresh()
    end)
    ns.on("LOOT_SLOT_CLEARED", onSlotCleared)
end

ns.RaidRun = RaidRun
