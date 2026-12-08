local World = require("tests.helpers.wowmock")

local function search(client, zones)
    client.inClick, client.clickSearched = true, false
    if zones then
        client.ns.QuestFinder.searchNow()
    else
        client.ns.LfgList.search()
    end
    client.inClick = false
end

describe("chat-messaging lockdown", function()
    it("reads no Group Finder results while they are secret, and reads them again after", function()
        local world = World.new()
        world:list("Listed Heal", "H", 799, 20, 300, "FunRelaxed")
        local client = world:addClient("Solo Player", { level = 20 })
        world:advance(30)
        client:slash("/dq")
        client.lockdown = true
        search(client)
        world:advance(1)
        assert.are.equal(0, #client.ns.LfgList.listings())
        client.ns.Window.refresh()
        client.lockdown = false
        world:advance(11)
        search(client)
        world:advance(1)
        assert.are.equal(1, #client.ns.LfgList.listings())
    end)

    it("reads no zone results while they are secret", function()
        local world = World.new()
        world:list("Zone Tank", "T", 9001, 20, 300)
        local client = world:addClient("Solo Quester", { level = 20, questLog = {
            { "Elwynn Forest", true }, { "Hogger", false, 176, 1 },
        } })
        world:advance(30)
        client:slash("/dq")
        client:click("Button", "Quests")
        client:click("CheckButton", "Hogger")
        client:click("CheckButton", "DPS")
        client.lockdown = true
        client:click("Button", "FIND GROUP")
        world:advance(2)
        assert.are.equal(0, #client.ns.LfgList.zoneListings())
        assert.are.same({}, client.invites)
    end)

    it("holds the queue's messages and sends them once it ends", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20 })
        world:advance(12)
        client:slash("/dq join dps dm")
        world:advance(2)
        client.lockdown = true
        local before = #client.sent
        world:advance(60)
        assert.are.equal(before, #client.sent)
        assert.are.equal("paused", client.ns.Comm.connection().state)
        client.lockdown = false
        world:advance(8)
        local queued = false
        for i = before + 1, #client.sent do
            queued = queued or client.sent[i]:find("^v2|Q|") ~= nil
        end
        assert.is_true(queued)
    end)

    it("forms no group as matchmaker while it cannot send, and says nothing about one", function()
        local world = World.new()
        local matchmaker = world:addClient("Tanky Mctank")
        world:advance(3)
        local others = {}
        for i, name in ipairs({ "Heally Mcheal", "Dps One", "Dps Two", "Dps Three" }) do
            others[i] = world:addClient(name)
        end
        world:advance(10)
        matchmaker:slash("/dq join tank auto")
        matchmaker.lockdown = true
        others[1]:slash("/dq join healer auto")
        for i = 2, 4 do
            others[i]:slash("/dq join dps auto")
        end
        local shown = false
        for _ = 1, 60 do
            world:advance(1)
            shown = shown or matchmaker:proposalShown()
        end
        assert.is_true(matchmaker.ns.engine:isMatchmaker())
        assert.is_false(shown)
        assert.is_false(matchmaker:said("Not everyone accepted"))
    end)

    it("lets members who join the leader's party before the leader's Yes arrives keep the group", function()
        local world = World.new()
        local clients = {}
        local players = { { "Tanky Mctank", "tank" }, { "Heally Mcheal", "healer" }, { "Dps One", "dps" },
            { "Dps Two", "dps" }, { "Dps Three", "dps" } }
        for i, p in ipairs(players) do
            clients[i] = world:addClient(p[1])
        end
        world:advance(8)
        for i, p in ipairs(players) do
            clients[i]:slash("/dq join " .. p[2] .. " auto")
        end
        world:advance(20)
        for i = 2, 5 do
            clients[i]:acceptPopup()
        end
        world:advance(1)
        clients[1].lockdown = true
        clients[1]:acceptPopup()
        world:advance(2)
        for i = 2, 5 do
            for _, text in ipairs(clients[i].sent) do
                assert.is_nil(text:find("^v2|A|.*|N$"), clients[i].name)
            end
        end
        clients[1].lockdown = false
        world:advance(10)
        for i = 2, 5 do
            assert.is_not_nil(clients[i].ns.Group.status(), clients[i].name)
            assert.is_nil(clients[i].ns.engine.myEntry, clients[i].name)
        end
    end)

    it("leaves the queue in the leader's party once that group's proposal fails after all", function()
        local world = World.new()
        local clients = {}
        local players = { { "Tanky Mctank", "tank" }, { "Heally Mcheal", "healer" }, { "Dps One", "dps" },
            { "Dps Two", "dps" }, { "Dps Three", "dps" } }
        for i, p in ipairs(players) do
            clients[i] = world:addClient(p[1])
        end
        world:advance(8)
        for i, p in ipairs(players) do
            clients[i]:slash("/dq join " .. p[2] .. " auto")
        end
        world:advance(20)
        for i = 2, 5 do
            clients[i]:acceptPopup()
        end
        world:advance(1)
        clients[1].lockdown = true
        clients[1]:acceptPopup()
        world:advance(60)
        assert.is_nil(clients[2].ns.engine.myEntry)
        assert.is_true(clients[2]:said("You joined a group, so you left the queue"))
    end)

    it("says nothing about an unreachable channel after a /reload in a long boss fight", function()
        local world = World.new()
        world:addClient("Other Player")
        world:advance(12)
        local client = world:addClient("Boss Fighter")
        client.lockdown = true
        world:advance(120)
        assert.is_false(client:said("lost its channel"))
        assert.is_false(client:logged("dead %("))
        assert.are_not.equal("failed", client.ns.Comm.connection().state)
        client.lockdown = false
        world:advance(15)
        assert.are.equal("Boss Fighter", client.ns.Comm.selfName)
        assert.are.equal("connected", client.ns.Comm.connection().state)
    end)

    it("ignores addon messages it cannot read", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20 })
        world:advance(12)
        client:fire("CHAT_MSG_ADDON", "ForeverGroups", World.SECRET, "CHANNEL", "Some One", "", 0, 6,
            client.ns.Comm.CHANNEL)
        client:fire("CHAT_MSG_ADDON", "ForeverGroups", "v2|L", "CHANNEL", World.SECRET, "", 0, 6,
            client.ns.Comm.CHANNEL)
        client:fire("CHAT_MSG_ADDON", "ForeverGroups", World.SECRET, "PARTY", "Some One")
    end)

    it("ignores chat text and names it cannot read during a boss fight", function()
        local world = World.new()
        local client = world:addClient("Tanky Mctank", { level = 20 })
        world:advance(12)
        client:slash("/dq fill")
        for _, event in ipairs({ "CHAT_MSG_SYSTEM", "CHAT_MSG_WHISPER", "PARTY_INVITE_REQUEST",
            "ADDON_ACTION_BLOCKED", "CHAT_MSG_CHANNEL_NOTICE", "ROLE_CHANGED_INFORM" }) do
            client:fire(event, World.SECRET, World.SECRET, World.SECRET, World.SECRET, World.SECRET,
                World.SECRET, World.SECRET, World.SECRET, World.SECRET)
        end
        client:fire("ENCOUNTER_END", World.SECRET, World.SECRET, 1, 5, World.SECRET)
    end)

    it("leaves out a secret playstyle or talent position", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20, class = "SHAMAN",
            talents = { { World.SECRET, 5 }, { 5000, 3 } } })
        world:advance(12)
        assert.is_nil(client.ns.Playstyle.fromWoW(World.SECRET))
        assert.are.same({ 0, 3, 0 }, client.ns.Spec.points())
    end)
end)
