local _, ns = ...

-- What Forever Groups is doing for a player who searches for a dungeon
-- group, for the window: joining a group that fits (asking its leader for an
-- invite, or a proposal led by a party) or forming a new one (building from
-- the Group Finder, or a group of players from the queue).
local SeekStatus = {}

local function inDungeons(dungeon)
    return not (dungeon and ns.QuestMatch.parse(dungeon))
end

local function openProposal(engine)
    local proposal = engine.myProposalKey and engine.proposals[engine.myProposalKey]
    if proposal and not proposal.outcome then
        return proposal
    end
end

local function classOf(name)
    if name == ns.selfName then
        return ns.Party.playerClass()
    end
    local entry = ns.engine and ns.engine.queue:get(name)
    for _, member in ipairs(entry and entry.members or {}) do
        if member.name == name and member.class then
            return member.class
        end
    end
    return entry and entry.spec and (ns.Specs.decode(entry.spec)) or nil
end

-- The group's places (five, or ten) in role order, filled with who is there or on the way,
-- each with its status ("leader", "joined", "invited", "waiting"); the
-- places left open are "looking". found: the places filled.
local function placesFrom(players)
    local places = {}
    for i, role in ipairs(ns.PartyCompose.roles()) do
        places[i] = { role = role, status = "looking" }
    end
    -- Their own role's place first; a player whose role is unknown or taken
    -- takes any place left.
    local function seat(player, anyRole)
        for _, place in ipairs(places) do
            if (anyRole or place.role == player.role) and not place.name then
                place.name, place.class, place.status = player.name, player.class, player.status
                place.self = player.name == ns.selfName
                return true
            end
        end
        return false
    end
    local unseated = {}
    for _, player in ipairs(players) do
        if not seat(player, false) then
            unseated[#unseated + 1] = player
        end
    end
    for _, player in ipairs(unseated) do
        seat(player, true)
    end
    local found = 0
    for _, place in ipairs(places) do
        if place.name then
            found = found + 1
        end
    end
    return places, found
end

-- A proposal's players: its leader, those who accepted, the others still
-- asked.
local function proposalPlayers(proposal)
    local players = {}
    for _, member in ipairs(proposal.members or {}) do
        local status = member.name == proposal.leader and "leader"
            or (proposal.answers and proposal.answers[member.name] == "Y") and "joined" or "invited"
        players[#players + 1] = { name = member.name, role = member.role, class = classOf(member.name),
            status = status }
    end
    return players
end

-- The party (or the queue entry while solo), the player inviting, and the
-- players on their way.
local function buildingPlayers()
    local players = {}
    local composition = ns.WindowParts.composition()
    for _, slot in ipairs(composition and composition.slots or {}) do
        if slot.name then
            players[#players + 1] = { name = slot.name, role = slot.role,
                class = slot.classToken or classOf(slot.name),
                status = slot.name == ns.selfName and "leader" or "joined" }
        end
    end
    for _, player in ipairs(ns.PartyCompose.comingPlayers()) do
        players[#players + 1] = { name = player.name, role = player.role, class = player.class,
            status = "invited" }
    end
    return players
end

-- The role asked for, else the first the player queues for.
-- The player alone in their place, the others open: while only queued or
-- asking a group for an invite.
local function alone(role)
    local places = placesFrom({ { name = ns.selfName, role = role, class = ns.Party.playerClass() } })
    for _, place in ipairs(places) do
        place.status = not place.name and "open" or nil
    end
    return places
end

local function joining(leader, role, dungeon)
    local entry = ns.engine.myEntry
    local queued = entry and entry.members[1] and entry.members[1].roles
    role = role or (queued and string.sub(queued, 1, 1)) or "D"
    return { kind = "joining", leader = leader, role = role, dungeon = dungeon, places = alone(role), found = 1,
        total = #ns.PartyCompose.roles() }
end

-- Forming shows who is found without a word under them; the open places
-- dimmed and dashed. leader: who invites (the crown over their place).
-- found: those in the group, not those still invited.
local function forming(players)
    local places, found = placesFrom(players)
    for _, place in ipairs(places) do
        place.leader = place.status == "leader"
        place.invited = place.status == "invited"
        if place.invited then
            found = found - 1
        end
        place.status = not place.name and "open" or nil
    end
    local dungeon = ns.Filler.dungeon() or ns.GroupView.trackedDungeon()
    return { kind = "forming", places = places, found = found, total = #places, dungeon = dungeon }
end

-- Leading: forming as well, the party (or the player alone) seated around
-- the class choices as the cards show them; lead says the player leads.
local function leading()
    local seating = ns.PartyCompose.seating()
    local places, found = {}, 0
    local flexPlace, flexRoles = ns.PartyCompose.flexPlace(), ns.PartyCompose.flexRoles()
    for i, role in ipairs(ns.PartyCompose.roles()) do
        local person = seating[i]
        local place = { role = role, status = "open", roles = i == flexPlace and #flexRoles > 1 and flexRoles or nil }
        if person then
            place.name, place.class, place.self = person.name, person.class, person.self
            place.leader, place.status, place.invited = person.self == true, nil, person.coming == true
            if not place.invited then
                found = found + 1
            end
        end
        places[i] = place
    end
    local entry = ns.engine.myEntry
    local dungeons = entry and entry.dungeons or ns.Filler.dungeonIds()
    return { kind = "forming", lead = true, places = places, found = found, total = #places,
        dungeon = ns.Filler.dungeon() or ns.GroupView.trackedDungeon() or (#dungeons == 1 and dungeons[1] or nil) }
end

-- The places of the group Forever Groups follows, its leader marked; leader:
-- the leader's name.
local function followedPlaces(view)
    local places, found, leaderName = {}, 0, nil
    for i, slot in ipairs(view.slots or {}) do
        local self = (slot.name ~= nil and slot.name == ns.selfName) or slot.unit == "player"
        local ok, leads = false, false
        if slot.unit and type(UnitIsGroupLeader) == "function" then
            ok, leads = pcall(UnitIsGroupLeader, slot.unit)
        end
        local leader = ok and leads == true
        places[i] = { role = slot.role, name = slot.name, class = slot.classToken, self = self, leader = leader,
            status = not slot.name and "open" or nil }
        if slot.name then
            found = found + 1
        end
        if leader then
            leaderName = slot.name
        end
    end
    return places, found, leaderName
end

-- In the group someone else leads and fills.
local function joined(view)
    local places, found, leader = followedPlaces(view)
    return { kind = "joined", places = places, found = found, total = #places, dungeon = view.dungeon,
        leader = leader }
end

-- A party Forever Groups doesn't follow, the player a member (someone
-- invited them): its places as the party has them; no dungeon. queued:
-- what its leader's Forever Groups search tells (ns.PartyStatus), if any.
local function party()
    local places, found, leader = followedPlaces({ slots = ns.GroupView.composition().slots })
    local queued = ns.PartyStatus.current()
    return { kind = "party", places = places, found = found, total = #places,
        leader = leader or (queued and queued.leader), queued = queued }
end

-- The group Forever Groups follows, complete.
local function complete(view)
    local places, found = followedPlaces(view)
    return { kind = "complete", places = places, found = found, total = #places, dungeon = view.dungeon }
end

-- The group the player leads lost players: its members in their places, a
-- player invited for an open place marked, the open places for the window
-- to fill. searching: Find replacement goes on.
local function replacing(view, searching)
    local places, found, leader = followedPlaces(view)
    local invites = ns.Filler.invites()
    for _, place in ipairs(places) do
        if not place.name then
            for n, invite in ipairs(invites) do
                if invite.role == place.role then
                    place.name, place.invited, place.status = invite.name, true, nil
                    place.class = invite.class
                    table.remove(invites, n)
                    break
                end
            end
        end
    end
    return { kind = "replacing", places = places, found = found, total = #places, dungeon = view.dungeon,
        leader = leader, lead = true, searching = searching, neverFull = not ns.GroupView.wasFull() }
end

-- While only queued for several dungeons, the one to show the way and the
-- quests for: the one the player has the most quests for, else the first.
local function likelyDungeon(ids)
    local best, most = ids[1], -1
    for _, id in ipairs(ids) do
        local count = 0
        for _ in pairs(ns.QuestShare.mineFor(id)) do
            count = count + 1
        end
        if count > most then
            best, most = id, count
        end
    end
    return best
end

-- { kind = "complete", places, found, total, dungeon } once the group is
-- complete; { kind = "replacing", places, found, total, dungeon, leader,
-- lead, searching } when players left the group the player leads;
-- { kind = "joined", places, found, total, dungeon, leader } in a group
-- someone else leads and fills; { kind = "party", places, found, total,
-- leader } in a party nobody follows for a dungeon; while waiting { kind = "joining",
-- leader, role, dungeon, places, found, total },
-- { kind = "forming", places, found, total, dungeon, lead (the player
-- leads) } or { kind = "finding", places, found, total, dungeon } (in the
-- queue, nothing found yet); nil when none of these goes on.
function SeekStatus.current()
    -- A group Forever Groups follows needs no connection: it shows while
    -- connecting too.
    local engine = ns.engine
    local view = ns.GroupView.status()
    if view and view.complete and inDungeons(view.dungeon) then
        return complete(view)
    end
    local entry = engine and engine.myEntry
    local state = ns.Party.state()
    -- Someone left the group the player leads: finding replacements, before
    -- and while searching.
    if view and state == "leader" and ns.GroupView.wasComplete() and ns.GroupView.isActive()
        and inDungeons(view.dungeon) then
        return replacing(view, entry ~= nil or ns.Filler.isActive())
    end
    local inGroupOf = view and state == "member" and inDungeons(view.dungeon)
    -- A member of a party nobody followed for a dungeon: no search of its own.
    local inParty = state == "member" and not inGroupOf and not view
    if not engine then
        return (inGroupOf and joined(view)) or (inParty and party()) or nil
    end
    -- Leading: queued as the leader, or filling the party from the Group
    -- Finder (/fg fill) without a queue entry.
    local filling = ns.Filler.isActive()
    if (entry and (state == "leader" or (state == "solo" and entry.lead)) and inDungeons(entry.dungeons[1]))
        or (filling and state == "leader") then
        return leading()
    end
    local group = ns.Group.status()
    if group and inDungeons(group.dungeon) then
        if group.role == "member" then
            return joining(group.leader, ns.RoleSync.expected(ns.selfName), group.dungeon)
        end
        return forming(buildingPlayers())
    end
    -- In a group someone else leads, not complete yet: the leader fills it.
    if inGroupOf then
        return joined(view)
    end
    if inParty then
        return party()
    end
    local proposal = openProposal(engine)
    if proposal then
        local lead = proposal.entries and proposal.entries[1]
        if proposal.leader ~= ns.selfName and lead and #(lead.members or {}) > 1 then
            local role
            for _, member in ipairs(proposal.members or {}) do
                if member.name == ns.selfName then
                    role = member.role
                end
            end
            return joining(proposal.leader, role, proposal.dungeon)
        end
        return forming(proposalPlayers(proposal))
    end
    if ns.Party.state() == "solo" and engine.myEntry then
        local ask = ns.Apply.current()
        if ask then
            return joining(ask.leader, ask.role, ask.dungeon)
        end
    end
    if filling then
        return forming(buildingPlayers())
    end
    -- Only in the queue: the player's own place, the others still open.
    if engine.myEntry then
        local roles = engine.myEntry.members[1] and engine.myEntry.members[1].roles or "D"
        local places = alone(string.sub(roles, 1, 1))
        return { kind = "finding", places = places, found = 1, total = #places,
            dungeon = likelyDungeon(engine.myEntry.dungeons or {}) }
    end
    return nil
end

ns.SeekStatus = SeekStatus
return SeekStatus
