local World = require("tests.helpers.wowmock")
local BgMatch = require("core.bgmatch")
local Battlegrounds = require("core.battlegrounds")

local CONNECT = 30

local function entry(id, joinedAt, roles, keys, extra)
    local members = { { name = id, roles = roles, level = 25 } }
    for i, name in ipairs(extra or {}) do
        members[i + 1] = { name = name, roles = "D", level = 25 }
    end
    return { id = id, joinedAt = joinedAt, dungeons = keys, members = members }
end

local function names(group)
    local list = {}
    for _, member in ipairs(group.members) do
        list[#list + 1] = member.name .. ":" .. member.role
    end
    table.sort(list)
    return list
end

describe("battleground keys", function()
    it("join a battleground and its level bracket", function()
        assert.are.equal("wsg-20", Battlegrounds.key("wsg", 25))
        assert.are.equal("ab-20", Battlegrounds.key("ab", 20))
        assert.is_nil(Battlegrounds.key("ab", 9))
        assert.are.same({ "dsi", 30 }, { Battlegrounds.parseKey("dsi-30") })
        assert.is_nil(Battlegrounds.parseKey("dsi-20"))
        assert.is_nil(Battlegrounds.parseKey("xyz-20"))
    end)

    it("open Arathi Basin at 20 and Darkspear Islands at 30", function()
        local function ids(level)
            local list = {}
            for i, battleground in ipairs(Battlegrounds.forLevel(level)) do
                list[i] = battleground.id
            end
            return list
        end
        assert.are.same({ "wsg" }, ids(19))
        assert.are.same({ "wsg", "ab" }, ids(29))
        assert.are.same({ "wsg", "ab", "dsi" }, ids(30))
    end)
end)

describe("battleground groups", function()
    it("form from two players waiting for the same battleground and bracket", function()
        assert.are.same({}, BgMatch.findGroups({ entry("A", 1, "D", { "wsg-20" }) }))
        assert.are.same({}, BgMatch.findGroups({ entry("A", 1, "D", { "wsg-20" }), entry("B", 2, "D", { "wsg-10" }) }))
        local groups = BgMatch.findGroups({ entry("A", 1, "D", { "wsg-20" }), entry("B", 2, "HD", { "wsg-20" }) })
        assert.are.equal(1, #groups)
        assert.are.equal("wsg-20", groups[1].dungeon)
        assert.are.same({ "A:D", "B:H" }, names(groups[1]))
    end)

    it("take up to five players, one healer and DPS where they can", function()
        local list = {}
        for i, id in ipairs({ "A", "B", "C", "D", "E", "F" }) do
            list[i] = entry(id, i, i <= 2 and "HD" or "D", { "ab-20" })
        end
        local groups = BgMatch.findGroups(list)
        assert.are.equal(1, #groups)
        assert.are.same({ "A:H", "B:D", "C:D", "D:D", "E:D" }, names(groups[1]))
    end)

    it("never merge two parties, and a party leads", function()
        local parties = BgMatch.findGroups({
            entry("A", 1, "D", { "wsg-20" }, { "A2" }), entry("B", 2, "D", { "wsg-20" }, { "B2" }),
        })
        assert.are.same({}, parties)
        local groups = BgMatch.findGroups({
            entry("A", 1, "D", { "wsg-20" }), entry("B", 2, "D", { "wsg-20" }, { "B2" }),
        })
        assert.are.equal("B", groups[1].leader)
    end)

    it("never place a player twice when a party member still has a solo entry", function()
        local groups = BgMatch.findGroups({
            entry("P", 1, "D", { "wsg-20" }, { "X" }), entry("X", 2, "D", { "wsg-20" }),
            entry("Y", 3, "D", { "wsg-20" }),
        })
        assert.are.equal(1, #groups)
        assert.are.same({ "P:D", "X:D", "Y:D" }, names(groups[1]))
    end)

    it("are led by the player who would like to lead", function()
        local wants = entry("B", 2, "D", { "wsg-20" })
        wants.lead = true
        local groups = BgMatch.findGroups({ entry("A", 1, "D", { "wsg-20" }), wants })
        assert.are.equal("B", groups[1].leader)
    end)
end)

describe("the battleground queue", function()
    local function ready(world, client, roles, untick)
        client:slash("/dq")
        client:click("Button", "Battlegrounds")
        for _, role in ipairs(roles) do
            client:click("CheckButton", role)
        end
        for _, name in ipairs(untick or {}) do
            client:click("CheckButton", name)
        end
        world:advance(1)
    end

    local function leaderOf(clients)
        for _, client in ipairs(clients) do
            if #client.invites > 0 then
                return client
            end
        end
    end

    it("puts Forever Groups players together and the leader invites", function()
        local world = World.new()
        world.battlegroundActivities = { [920] = World.BATTLEGROUND_ACTIVITIES[920] }
        local a = world:addClient("Aaa Player", { level = 25 })
        local b = world:addClient("Bbb Player", { level = 27 })
        world:advance(CONNECT)
        ready(world, a, { "DPS" }, { "Warsong Gulch" })
        ready(world, b, { "Healer" }, { "Warsong Gulch" })
        assert.is_true(a.ns.QueueWindow.isShown())
        a:click("Button", "FIND GROUP")
        b:click("Button", "FIND GROUP")
        assert.is_true(a.ns.QueueWindow.isShown())
        assert.is_false(a.ns.BgFinder.isActive())
        assert.are.same({ "ab-20" }, a.ns.BgQueue.entry().dungeons)
        assert.is_not_nil(a:findText("^Looking for a Arathi Basin group$"))
        world:advance(15)
        for _, client in ipairs({ a, b }) do
            assert.is_true(client:proposalShown(), client.name)
            assert.is_not_nil(client:findText("^Arathi Basin$"), client.name)
            client:acceptPopup()
        end
        world:advance(1)
        local leader = leaderOf({ a, b })
        assert.is_not_nil(leader)
        assert.are.equal(1, #leader.invites)
        assert.is_true(leader:said("Group formed for Arathi Basin"))
        assert.is_true(leader:said("Sign your Arathi Basin group up at a battlemaster"))
        assert.is_false(leader.ns.GroupView.isTracking())
        for _, client in ipairs({ a, b }) do
            assert.is_nil(client.ns.bgEngine.myEntry)
        end
    end)

    it("keeps the group for a member who joins the leader's party before the leader's Yes arrives", function()
        local world = World.new()
        world.battlegroundActivities = { [920] = World.BATTLEGROUND_ACTIVITIES[920] }
        local a = world:addClient("Aaa Player", { level = 25 })
        local b = world:addClient("Bbb Player", { level = 27 })
        world:advance(CONNECT)
        ready(world, a, { "DPS" }, { "Warsong Gulch" })
        ready(world, b, { "Healer" }, { "Warsong Gulch" })
        a:click("Button", "FIND GROUP")
        b:click("Button", "FIND GROUP")
        world:advance(15)
        local engine = a.ns.bgEngine
        local leader = engine.proposals[engine.myProposalKey].leader == a.name and a or b
        local member = leader == a and b or a
        member:acceptPopup()
        world:advance(1)
        leader.lockdown = true
        leader:acceptPopup()
        world:advance(2)
        for _, text in ipairs(member.sent) do
            assert.is_nil(text:find("|A|.*|N$"))
        end
        leader.lockdown = false
        world:advance(10)
        assert.is_nil(member.ns.bgEngine.myEntry)
        assert.is_nil(leader.ns.bgEngine.myEntry)
    end)

    it("sends its own messages, and Who is looking counts its players", function()
        local world = World.new()
        local a = world:addClient("Aaa Player", { level = 25 })
        local b = world:addClient("Bbb Player", { level = 25 })
        world:advance(CONNECT)
        ready(world, a, { "Healer" }, { "Warsong Gulch" })
        a:click("Button", "FIND GROUP")
        world:advance(2)
        local sent = 0
        for _, text in ipairs(a.sent) do
            if text:find("^b1|") then
                sent = sent + 1
            end
        end
        assert.is_true(sent > 0)
        assert.is_nil(b.ns.engine.queue:get("Aaa Player"))
        assert.is_nil(b.ns.questEngine.queue:get("Aaa Player"))
        assert.is_not_nil(b.ns.bgEngine.queue:get("Aaa Player"))
        local counts = b.ns.QueueWindow.lookingCounts({ ab = true }, "battlegrounds")
        assert.are.equal(1, counts.H)
    end)

    it("lets the leader fill the group from the Group Finder", function()
        local world = World.new()
        for i = 1, 8 do
            world:list("Bg Player" .. i, i == 1 and "H" or "D", 920, 22)
        end
        local a = world:addClient("Aaa Player", { level = 25 })
        local b = world:addClient("Bbb Player", { level = 25 })
        world:advance(CONNECT)
        ready(world, a, { "DPS" }, { "Arathi Basin" })
        ready(world, b, { "DPS" }, { "Arathi Basin" })
        a:click("Button", "Lead")
        a.ns.BgCompose.setRole(5, "H")
        world:advance(6)
        a:click("Button", "CREATE GROUP")
        b:click("Button", "FIND GROUP")
        world:advance(15)
        a:acceptPopup()
        b:acceptPopup()
        world:advance(1)
        assert.is_true(a:said("Group formed for Warsong Gulch"))
        local invited = table.concat(a.invites, ",")
        assert.is_truthy(invited:find("Bbb Player", 1, true), invited)
        assert.is_true(a.ns.BgFinder.isActive())
        assert.are.equal("build", a.ns.BgFinder.summary().phase)
        assert.is_false(b.ns.BgFinder.isActive())
        assert.are.equal(4, #a.invites)
        assert.is_truthy(invited:find("Bg Player1", 1, true), invited)
    end)

    it("is a tab away while in the dungeon queue, and both queues wait at once", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 25 })
        world:advance(CONNECT)
        client:slash("/dq join dps dm")
        client:slash("/dq")
        world:advance(1)
        client:click("Button", "Battlegrounds")
        assert.are.equal("battlegrounds", client.ns.charDb.tab)
        client:click("CheckButton", "DPS")
        client:click("CheckButton", "Warsong Gulch")
        client:click("Button", "FIND GROUP")
        world:advance(1)
        assert.is_not_nil(client.ns.bgEngine.myEntry)
        assert.is_not_nil(client.ns.engine.myEntry)
        assert.is_not_nil(client:find("Button", "Dungeons"))
    end)

    it("is left when a dungeon group forms", function()
        local world = World.new()
        local both = world:addClient("Both Queues", { level = 25 })
        local other = world:addClient("Bg Only", { level = 25 })
        local dungeoners = {}
        for i, name in ipairs({ "Heal Er", "Dps One", "Dps Two", "Dps Three" }) do
            dungeoners[i] = world:addClient(name, { level = 20 })
        end
        world:advance(CONNECT)
        ready(world, both, { "Tank" }, { "Warsong Gulch" })
        both:click("Button", "FIND GROUP")
        world:advance(1)
        assert.is_not_nil(other.ns.bgEngine.queue:get("Both Queues"))
        both:slash("/dq join tank dm")
        for i, role in ipairs({ "healer", "dps", "dps", "dps" }) do
            dungeoners[i]:slash("/dq join " .. role .. " dm")
        end
        world:advance(15)
        assert.is_true(both:proposalShown())
        assert.is_nil(other.ns.bgEngine.queue:get("Both Queues"))
        both:acceptPopup()
        for _, client in ipairs(dungeoners) do
            client:acceptPopup()
        end
        world:advance(5)
        assert.is_nil(both.ns.bgEngine.myEntry)
        assert.is_true(both:said("A dungeon group formed, so you left the battleground queue"))
    end)
end)

describe("Find group for a battleground and the dungeon filler at once", function()
    local function listBoth(world)
        for i = 1, 4 do
            world:list("Bg Player" .. i, "D", 920, 22)
        end
        world:list("Dm Heal", "H", 799, 25, 300)
        for i = 1, 3 do
            world:list("Dm Dps" .. i, "D", 799, 25, 300)
        end
    end

    local function findBgGroup(client)
        client:slash("/dq")
        client:click("Button", "Battlegrounds")
        client:click("CheckButton", "Tank")
        client:click("Button", "Party (5)")
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
    end

    local function invitedFrom(client, prefix)
        local list = {}
        for _, name in ipairs(client.invites) do
            if string.find(name, "^" .. prefix) then
                list[#list + 1] = name
            end
        end
        return list
    end

    it("stops the dungeon filler once a battleground recruit joins", function()
        local world = World.new()
        listBoth(world)
        local client = world:addClient("Solo Player", { level = 25 })
        world:advance(CONNECT)
        findBgGroup(client)
        world:advance(2)
        assert.are.equal(4, #client.invites)
        client.ns.charDb.wantsLead = true
        client:slash("/dq join tank dm")
        world:advance(20)
        assert.is_true(client.ns.Filler.isActive())
        client:joins(client.invites[1])
        world:advance(1)
        assert.is_false(client.ns.Filler.isActive())
        for i = 2, 4 do
            client:system(client.invites[i] .. " declines your group invitation.")
        end
        for _ = 1, 4 do
            client:press("W")
            world:advance(4)
        end
        assert.are.same({}, invitedFrom(client, "Dm "))
    end)

    it("stops Find group for a battleground once a dungeon recruit joins", function()
        local world = World.new()
        listBoth(world)
        local client = world:addClient("Solo Player", { level = 25 })
        world:advance(CONNECT)
        client.ns.charDb.wantsLead = true
        client:slash("/dq join tank dm")
        world:advance(20)
        assert.are.equal(4, #client.invites)
        findBgGroup(client)
        world:advance(2)
        assert.is_true(client.ns.BgFinder.isActive())
        client:joins("Dm Heal")
        world:advance(2)
        assert.is_false(client.ns.BgFinder.isActive())
        for i = 1, 3 do
            client:system("Dm Dps" .. i .. " declines your group invitation.")
        end
        for _ = 1, 4 do
            client:press("W")
            world:advance(4)
        end
        assert.are.same({}, invitedFrom(client, "Bg "))
    end)
end)

describe("the battleground queue after a /reload", function()
    it("keeps the place", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 25 })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("Button", "Battlegrounds")
        client:click("CheckButton", "DPS")
        client:click("CheckButton", "Warsong Gulch")
        client:click("Button", "FIND GROUP")
        local joinedAt = client.ns.bgEngine.myEntry.joinedAt
        world:advance(150)
        local saved = client:logout()
        local again = world:addClient("Solo Player", { level = 25, saved = saved })
        world:advance(12)
        assert.are.equal(joinedAt, again.ns.bgEngine.myEntry.joinedAt)
        assert.are.same({ "ab-20" }, again.ns.bgEngine.myEntry.dungeons)
        assert.is_true(again:said("Back in the battleground queue; your place was kept"))
    end)

    it("goes on filling a premade from the Group Finder", function()
        local world = World.new()
        for i = 1, 3 do
            world:list("Bg Player" .. i, "D", 920, 22)
        end
        local client = world:addClient("Solo Player", { level = 25 })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("Button", "Battlegrounds")
        client:click("CheckButton", "DPS")
        world:advance(1)
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        for _, name in ipairs(client.invites) do
            client:joins(name)
        end
        world:advance(5)
        assert.are.equal(3, #client.invites)
        local party = client.party
        local again = world:addClient("Solo Player", { level = 25, saved = client:logout() })
        again.party, again.isLeader, again.inGroup = party, true, true
        world:advance(15)
        assert.is_true(again.ns.BgFinder.isActive())
        world:list("Late Dps", "D", 920, 22)
        again.inClick, again.clickSearched = true, false
        again.ns.LfgList.searchBattlegrounds()
        again.inClick = false
        world:advance(5)
        assert.are.same({ "Late Dps" }, again.invites)
    end)

    it("keeps the place over a second /reload before the channel is back", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 25 })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("Button", "Battlegrounds")
        client:click("CheckButton", "DPS")
        client:click("CheckButton", "Warsong Gulch")
        client:click("Button", "FIND GROUP")
        local joinedAt = client.ns.bgEngine.myEntry.joinedAt
        world:advance(30)
        local first = world:addClient("Solo Player", { level = 25, saved = client:logout() })
        world:advance(2)
        assert.is_nil(first.ns.bgEngine)
        local second = world:addClient("Solo Player", { level = 25, saved = first:logout() })
        world:advance(12)
        assert.are.equal(joinedAt, second.ns.bgEngine.myEntry.joinedAt)
    end)
end)
