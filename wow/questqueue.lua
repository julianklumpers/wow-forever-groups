local _, ns = ...

local Log = ns.Log

-- The questing queue: a second engine next to the dungeon one, with its own
-- messages (Protocol.QUESTS) and matchmaker (core/questmatch.lua); how it
-- goes along with the other queues is in wow/queues.lua.
local QuestQueue = {}

local LEVELS_DROPPED = "Your level limit does not fit in the queue message with this many quests; you queue "
    .. "without it."
local LANGUAGE_DROPPED = "Your languages do not fit in the queue message with this many quests; you queue "
    .. "without them and are grouped with players of any language."
local DROPS = {
    { field = "levels", set = "setLevels", message = LEVELS_DROPPED },
    { field = "language", set = "setLanguage", message = LANGUAGE_DROPPED },
}

local function engine()
    return ns.questEngine
end

local handlers = {
    proposal = function(view)
        view.queue = "quests"
        ns.Popup.show(view, engine())
    end,
    proposalUpdated = function(view)
        ns.Popup.update(view)
    end,
    proposalEnded = function(data)
        ns.Popup.hide(engine())
        if data.result == "removed" and data.reason == "declined" then
            Log.info("You declined and left the questing queue.")
        elseif data.result == "removed" and data.reason == "timeout" then
            Log.info("You did not accept in time and left the questing queue.")
        elseif data.result == "requeued" or data.result == "superseded" then
            Log.info("Not everyone accepted. You keep your place in the questing queue.")
        end
    end,
    groupFormed = function(view)
        view.queue = "quests"
        ns.Filler.stop(true)
        ns.QuestGroup.start(view)
        ns.Group.formed(view)
    end,
    queueLeft = function(data)
        if data.reason == "left" then
            Log.info("You left the questing queue.")
        end
    end,
    error = function(data)
        Log.warn(data.message)
    end,
}

local PERSISTED = { queueJoined = true, queueLeft = true, groupFormed = true }

-- Saved per character so a /reload keeps the place in the questing queue.
function QuestQueue.persist()
    if not engine() then
        return
    end
    local entry = QuestQueue.entry()
    if entry then
        local members = {}
        for i, member in ipairs(entry.members) do
            members[i] = { name = member.name, roles = member.roles, level = member.level }
        end
        ns.charDb.questQueue = { members = members, keys = entry.dungeons, joinedAt = entry.joinedAt,
            savedAt = GetServerTime() }
    else
        ns.charDb.questQueue = nil
    end
end

local function onEvent(event, data)
    Log.debug("quest event %s", event)
    if handlers[event] then
        handlers[event](data)
    end
    ns.Queues.onEvent(engine(), event, data)
    if PERSISTED[event] then
        QuestQueue.persist()
    end
    ns.Window.refresh()
    ns.Status.refresh()
end

function QuestQueue.start(selfName)
    ns.questEngine = ns.Engine.new({
        name = selfName,
        clock = GetServerTime,
        send = ns.Comm.send,
        emit = onEvent,
        random = math.random,
        spec = ns.Spec.code(),
        lead = ns.charDb.wantsLeadQuests,
        language = ns.MatchLanguages.wireText(),
        lastSent = ns.Comm.lastSent,
        canSend = ns.Comm.canSend,
        trusts = ns.Version.atLeastMine,
        space = ns.Protocol.QUESTS,
        matchmaker = ns.QuestMatch,
        config = { PARTIAL_GROUPS = false },
    })
    ns.questEngine:start(false)
end

function QuestQueue.isQueued()
    return engine() ~= nil and engine().myEntry ~= nil
end

-- A party whose Group Finder invites fill it: out of the queue (an entry
-- holds at most Config.MAX_PREMADE players and places), kept here until the
-- invitees join or an invite runs out. { members, key, joinedAt }
local parked

-- The queue entry, or while parked one like it (not on the channel).
function QuestQueue.entry()
    local quests = engine()
    if quests and quests.myEntry then
        return quests.myEntry
    end
    if parked then
        return { id = ns.selfName, members = parked.members, dungeons = { parked.key }, joinedAt = parked.joinedAt,
            reserved = ns.QuestFinder.pendingRoles(), parked = true }
    end
end

-- The player and, for a party leader, the party with each member's roles;
-- nil and a reason when the party cannot be queued.
function QuestQueue.members(roles)
    local members = { { name = ns.selfName, roles = roles, level = ns.Party.playerLevel() } }
    local state = ns.Party.state()
    if state == "member" or state == "raid" then
        return nil, ns.Locale.mark("only your party leader can queue the party")
    end
    if state == "leader" then
        local party = ns.Party.members()
        if not party then
            return nil, ns.Locale.mark("party member names are still loading; try again in a moment")
        end
        for _, member in ipairs(party) do
            members[#members + 1] = { name = member.name, roles = ns.PartyRoles.rolesOf(member), level = member.level }
        end
    end
    return members
end

-- The quest keys a party of this size still needs players for.
function QuestQueue.keysFor(keys, partySize)
    local fitting = {}
    for _, key in ipairs(keys) do
        local _, size = ns.QuestMatch.parse(key)
        if size and size > partySize then
            fitting[#fitting + 1] = key
        end
    end
    return fitting
end

-- The keys of quests the player does not have in the quest log (a set), or
-- nil: a group for one of them needs someone who has it.
function QuestQueue.lackingOf(keys)
    local lacking
    for _, key in ipairs(keys) do
        local questId = ns.QuestMatch.parse(key)
        if questId and not ns.Quests.has(tonumber(questId)) then
            lacking = lacking or {}
            lacking[key] = true
        end
    end
    return lacking
end

local function sameSet(a, b)
    for key in pairs(a or {}) do
        if not (b and b[key]) then
            return false
        end
    end
    for key in pairs(b or {}) do
        if not (a and a[key]) then
            return false
        end
    end
    return true
end

-- A quest picked up while queued: the entry says the player has it now.
local function refreshLacking()
    local quests = engine()
    local current = quests and quests.myEntry
    if not current then
        return
    end
    local lacking = QuestQueue.lackingOf(current.dungeons)
    if not sameSet(lacking, current.lacking) then
        quests:setLacking(lacking)
        Log.debug("questing entry: lacking %s", lacking and table.concat(QuestQueue.keysOf(lacking), ",") or "none")
    end
end

function QuestQueue.keysOf(set)
    local list = {}
    for key in pairs(set) do
        list[#list + 1] = key
    end
    table.sort(list)
    return list
end

-- keys: quest keys ("176-3"); joinedAt (optional) keeps an earlier place.
function QuestQueue.join(keys, members, joinedAt)
    local quests = engine()
    if not quests then
        return false, ns.Locale.mark("not connected to the channel yet, try again in a few seconds")
    end
    if #keys == 0 then
        return false, ns.Locale.mark("choose at least one quest")
    end
    -- Building the group: the leader's size in the keys, their class wishes
    -- in the entry (wow/questcompose.lua).
    local builder = ns.QuestCompose.isBuilder()
    if builder then
        keys = ns.QuestCompose.keysFor(keys)
    end
    keys = QuestQueue.keysFor(keys, #members)
    if #keys == 0 then
        return false, ns.Locale.mark("your party is already big enough for these quests")
    end
    quests:setLevels(ns.PartyLevels.wireText("quests"))
    quests:setCompose(builder and ns.QuestCompose.wireText() or nil)
    quests:setLanguage(ns.MatchLanguages.wireText())
    quests:setLacking(QuestQueue.lackingOf(keys))
    local ok, err = quests:join(members, keys, joinedAt)
    -- Queueing matters more than the level limit and the languages: without
    -- them the entry still fits, and is grouped with anyone.
    local dropped = {}
    for _, drop in ipairs(DROPS) do
        local value = quests[drop.field]
        if not ok and err == "message too long" and value then
            dropped[#dropped + 1] = { drop = drop, value = value }
            quests[drop.set](quests, nil)
            ok, err = quests:join(members, keys, joinedAt)
        end
    end
    for _, item in ipairs(dropped) do
        if ok then
            quests:reportTooLong(item.drop.field .. "Dropped", item.value, item.drop.message)
        else
            quests[item.drop.set](quests, item.value)
        end
    end
    if ok and not joinedAt then
        -- The party queuing with the player knows the quest already.
        ns.QuestWelcome.markParty()
        Log.info("Looking for a questing group for: %s.", QuestQueue.describe(keys))
        ns.Spec.checkRoles(members[1].roles)
    end
    return ok, err
end

local RESTORE_TRIES, RESTORE_RETRY = 4, 3

-- After a /reload or disconnect: back in the queue if the party is still the
-- same; at the old place only after a short break.
-- While party member names are still loading it tries again shortly.
function QuestQueue.restore(attempt)
    attempt = attempt or 1
    local saved = ns.charDb.questQueue
    local away = saved and GetServerTime() - (saved.savedAt or 0)
    if not saved or not saved.members or away > ns.Config.RESTORE_WINDOW then
        ns.charDb.questQueue = nil
        return
    end
    saved.members[1].name = ns.selfName
    local now = QuestQueue.members(saved.members[1].roles)
    if not now and ns.Party.state() == "leader" and attempt < RESTORE_TRIES then
        C_Timer.After(RESTORE_RETRY, function()
            QuestQueue.restore(attempt + 1)
        end)
        return
    end
    ns.charDb.questQueue = nil
    if not now or #now ~= #saved.members then
        return
    end
    ns.QuestFinder.restore()
    local names = {}
    for _, member in ipairs(now) do
        names[member.name] = true
    end
    for _, member in ipairs(saved.members) do
        if not names[member.name] then
            return
        end
    end
    if away > ns.Config.ENTRY_TIMEOUT then
        QuestQueue.join(saved.keys, saved.members)
    elseif QuestQueue.join(saved.keys, saved.members, saved.joinedAt) then
        Log.info("Back in the questing queue; your place was kept.")
    end
    -- Invites still out from before the reload keep their places.
    if engine().myEntry and ns.QuestFinder.pendingRoles() ~= "" then
        QuestQueue.sync(engine().myEntry.members, engine().myEntry.dungeons)
    end
end

local function partyChanged()
    parked = nil
    if engine().myEntry then
        engine():leave("auto")
    end
    QuestQueue.persist()
    Log.info("Your party changed, so you left the questing queue.")
end

local function complete(key)
    parked = nil
    if engine().myEntry then
        engine():leave("auto")
    end
    QuestQueue.persist()
    ns.Filler.stop(true)
    Log.info("Your group for %s is complete.", ns.Quests.nameOf(key))
    ns.QuestGroup.start({ dungeon = key })
end

-- Puts the party and the invites out into the queue: complete at the
-- quest's group size; out of the queue while the invites fill the party,
-- back in at the old place once one runs out; else the entry updated.
-- keys: the quests to queue for, nil to keep them.
function QuestQueue.sync(members, keys)
    local quests = engine()
    if not quests then
        return
    end
    local key = ns.QuestFinder.focus()
    local _, size = ns.QuestMatch.parse(key or "")
    if size and #members >= size then
        complete(key)
        return
    end
    local reserved = ns.QuestFinder.pendingRoles()
    if #members + #reserved > ns.Config.MAX_PREMADE then
        if quests.myEntry then
            parked = { members = members, key = key or quests.myEntry.dungeons[1], joinedAt = quests.myEntry.joinedAt }
            quests:leave("auto")
            Log.detail("The Group Finder invites fill the party; out of the questing queue until they join.")
        elseif parked then
            parked.members = members
        end
        return
    end
    if parked then
        local saved = parked
        parked = nil
        if QuestQueue.join(keys or { saved.key }, members, saved.joinedAt) then
            Log.detail("An invite ran out; back in the questing queue at the old place.")
            if reserved ~= "" then
                quests:updateEntry(members, reserved, nil)
            end
        end
        return
    end
    if not quests.myEntry then
        return
    end
    -- The players who joined take their places: the wishes left go out.
    if ns.QuestCompose.isBuilder() then
        quests:setCompose(ns.QuestCompose.wireText())
    end
    local ok, err = quests:updateEntry(members, reserved, keys)
    if not ok and err == "proposal open" then
        -- The proposal was made for the old party; step out of it so the
        -- group is not formed with someone who left.
        quests:withdrawFromProposal()
        ok, err = quests:updateEntry(members, reserved, keys)
    end
    if not ok then
        Log.debug("questing queue entry not updated: %s", tostring(err))
    end
end

-- Keeps the queue entry in step with the party: players invited from the
-- Group Finder who joined become members, and a party that reached the
-- quest's group size is complete. A stranger joining, or the player no longer
-- leading, ends the questing queue.
local function onRosterUpdate()
    local entry = QuestQueue.entry()
    if not entry or ns.BgFinder.isRecruiting() then
        return
    end
    local state = ns.Party.state()
    if state == "member" and ns.Queues.joining(engine()) then
        C_Timer.After(1, onRosterUpdate)
        return
    end
    if state == "member" or state == "raid" then
        partyChanged()
        return
    end
    local party = ns.Party.members()
    if not party then
        return
    end
    local joined = ns.QuestFinder.takeJoined()
    local known = {}
    for _, member in ipairs(entry.members) do
        known[member.name] = member
    end
    local members, changed = { entry.members[1] }, #party ~= #entry.members - 1
    for _, member in ipairs(party) do
        local was = known[member.name]
        if was then
            if member.level and member.level > 0 and member.level ~= was.level then
                was = { name = was.name, roles = was.roles, level = member.level }
                changed = true
            end
            members[#members + 1] = was
        elseif joined[member.name] then
            members[#members + 1] = { name = member.name, roles = joined[member.name], level = member.level }
            changed = true
        else
            partyChanged()
            return
        end
    end
    if not changed then
        return
    end
    local key = ns.QuestFinder.focus()
    QuestQueue.sync(members, key and { key } or nil)
end

function QuestQueue.init()
    ns.on("GROUP_ROSTER_UPDATE", onRosterUpdate)
    -- A moment later: the quest log's own cache (wow/quests.lua) is fresh by then.
    ns.on("QUEST_LOG_UPDATE", function()
        C_Timer.After(0.2, refreshLacking)
    end)
end

function QuestQueue.leave()
    local quests = engine()
    if parked then
        parked = nil
        ns.charDb.questQueue = nil
        Log.info("You left the questing queue.")
    end
    if quests and quests.myEntry then
        quests:leave()
    end
end

-- How many other players wait for this quest key.
function QuestQueue.waitingFor(key)
    local quests = engine()
    local count = 0
    for _, entry in ipairs(quests and quests.queue:list() or {}) do
        if entry.id ~= ns.selfName and quests:sharesLanguage(entry) then
            for _, wanted in ipairs(entry.dungeons) do
                if wanted == key then
                    count = count + #entry.members
                end
            end
        end
    end
    return count
end

function QuestQueue.describe(keys)
    local names = {}
    for i, key in ipairs(keys) do
        names[i] = ns.Quests.nameOf(key)
    end
    return table.concat(names, ", ")
end

function QuestQueue.tick()
    if engine() then
        engine():tick()
    end
    ns.QuestFinder.tick()
end

ns.QuestQueue = QuestQueue
