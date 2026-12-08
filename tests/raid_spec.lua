local World = require("tests.helpers.wowmock")

local CONNECT = 8
local UBRS = 837

local function invited(client)
    local set = {}
    for _, name in ipairs(client.invites) do
        set[name] = true
    end
    return set
end

describe("Upper Blackrock Spire, a group of ten", function()
    it("is left out of /fg join for all dungeons of the level", function()
        local world = World.new()
        local client = world:addClient("Tanky Mctank", { level = 60 })
        world:advance(CONNECT)
        client:slash("/dq join tank")
        local dungeons = client.ns.engine.myEntry.dungeons
        assert.is_true(#dungeons > 1)
        for _, id in ipairs(dungeons) do
            assert.are_not.equal("29", id)
        end
        assert.is_true(client:logged("Queued as Tank for: .*LBRS"))
        assert.is_false(client:logged("UBRS"))
        client.ns.engine:leave()
        client.ns.join({ { name = client.ns.selfName, roles = "T", level = 60 } }, { "28", "29" })
        assert.are.same({ "28" }, client.ns.engine.myEntry.dungeons)
    end)

    local function listRaid(world, healers, dps)
        world:list("Tank Two", "T", UBRS, 60, 300)
        for i = 1, healers do
            world:list("Heal " .. i, "H", UBRS, 60, 300)
        end
        for i = 1, dps do
            world:list("Dps " .. i, "D", UBRS, 60, 300)
        end
    end

    it("reads a party listed for Lower and Upper Blackrock Spire by WoW's places left, and asks it as DPS", function()
        local world = World.new()
        local id = world:listGroup("Group Lead", 812, { T = 0, H = 0, D = 1 })
        local listing = world.listings[id]
        listing.activityIDs, listing.level = { 812, UBRS }, 58
        listing.counts = { TANK = 1, HEALER = 1, DAMAGER = 2, TANK_REMAINING = 0, HEALER_REMAINING = 0,
            DAMAGER_REMAINING = 1 }
        local client = world:addClient("Solo Tank", { level = 58, class = "WARRIOR" })
        world:advance(CONNECT)
        client:slash("/dq join tank,dps lbrs")
        world:advance(3)
        assert.are.same({ T = 0, H = 0, D = 1 }, client.ns.LfgList.groups()[1].remaining)
        local asked = client.whispers[#client.whispers]
        assert.are.equal("Group Lead", asked and asked.target)
        assert.is_truthy(asked.text:find("%(DPS%)"))
    end)

    it("offers a complete party of five after Lower Blackrock Spire to lead Upper on the Raids tab", function()
        local world = World.new()
        listRaid(world, 2, 3)
        local client = world:addClient("Raid Lead", { level = 60, class = "WARRIOR" })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client.party, client.isLeader = { "Heal Friend", "Mage Friend", "Rogue Friend", "Lock Friend" }, true
        client.partyClasses["Heal Friend"] = "PRIEST"
        client.partyClasses["Mage Friend"] = "MAGE"
        client.partyClasses["Rogue Friend"] = "ROGUE"
        client.partyClasses["Lock Friend"] = "WARLOCK"
        client.ns.GroupView.track("28")
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(2)
        local nextBox = client.ns.WindowParts.ui.groupPanel.next
        assert.is_true(nextBox.shown)
        assert.are.equal("29", nextBox.dungeon)
        assert.are.equal("NEXT: UPPER BLACKROCK SPIRE · 10 PLAYERS", nextBox.title.text)
        client:click("Button", "Fill to ten")
        world:advance(3)
        assert.are.equal("raids", client.ns.charDb.tab)
        assert.are.equal("ubrs", client.ns.charDb.raid)
        assert.is_true(client.ns.RaidFinder.isLeading())
        assert.is_false(client.ns.Filler.isActive())
        client:press("W")
        world:advance(3)
        assert.is_true(client.inRaid)
        assert.is_true(invited(client)["Tank Two"])
        assert.is_false(nextBox.shown == true)
    end)
end)

describe("going on with the same group", function()
    local function party(world, names, level)
        local client = world:addClient("Lead Player", { level = level or 20, class = "WARRIOR" })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client.party, client.isLeader = names, true
        local classes = { "PRIEST", "MAGE", "ROGUE", "WARLOCK" }
        for index, name in ipairs(names) do
            client.partyClasses[name] = classes[index]
        end
        client.ns.GroupView.track("5")
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(2)
        return client
    end

    it("lets a full group pick its next dungeon and go there as it is", function()
        local world = World.new()
        local client = party(world, { "Heal Friend", "Mage Friend", "Rogue Friend", "Lock Friend" })
        assert.is_true(client.ns.GroupView.status().complete)
        client:click("Button", "Next dungeon")
        assert.is_nil(client.ns.GroupView.trackedDungeon())
        client:click("Button", "None")
        client:click("CheckButton", "Shadowfang Keep")
        client:click("Button", "GO")
        world:advance(2)
        assert.are.equal("6", client.ns.GroupView.trackedDungeon())
        assert.is_nil(client.ns.engine.myEntry)
        assert.is_false(client.ns.Filler.isActive())
        local said
        for _, w in ipairs(client.whispers) do
            if w.text:find("Next: Shadowfang Keep! Meet at the entrance.", 1, true) then
                said = w.chatType
            end
        end
        assert.are.equal("PARTY", said)
        assert.is_true(client:logged("Your group goes on to Shadowfang Keep%."))
    end)

    it("asks a full group to choose one dungeon to go on to", function()
        local world = World.new()
        local client = party(world, { "Heal Friend", "Mage Friend", "Rogue Friend", "Lock Friend" })
        client:click("Button", "Next dungeon")
        client:click("Button", "None")
        client:click("CheckButton", "Shadowfang Keep")
        client:click("CheckButton", "The Deadmines")
        client:click("Button", "GO")
        assert.is_nil(client.ns.GroupView.trackedDungeon())
        assert.is_not_nil(client:findText("^Choose one dungeon for your group%.$"))
    end)

    it("fills the open places of a group that goes on with one player less", function()
        local world = World.new()
        local client = party(world, { "Heal Friend", "Mage Friend", "Rogue Friend", "Lock Friend" })
        client.party = { "Heal Friend", "Mage Friend", "Rogue Friend" }
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(1)
        client:click("Button", "Next dungeon")
        client:click("Button", "None")
        client:click("CheckButton", "Shadowfang Keep")
        assert.is_nil(client:find("Button", "GO"))
        local button = client:find("Button", "CREATE GROUP") and "CREATE GROUP" or "FIND GROUP"
        client:click("Button", button)
        world:advance(1)
        assert.is_not_nil(client.ns.engine.myEntry)
        assert.are.same({ "6" }, client.ns.engine.myEntry.dungeons)
    end)

    local function raidOfTen(world)
        local client = world:addClient("Lead Player", { level = 60, class = "WARRIOR" })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        local names = { "Tank Two", "Heal One", "Heal Two", "Heal Three", "Dps One", "Dps Two", "Dps Three",
            "Dps Four", "Dps Five" }
        local classes = { "WARRIOR", "PRIEST", "PRIEST", "DRUID", "MAGE", "ROGUE", "WARLOCK", "HUNTER", "MAGE" }
        client.party, client.isLeader, client.inRaid = names, true, true
        for index, name in ipairs(names) do
            client.partyClasses[name] = classes[index]
        end
        client.ns.GroupView.track("29")
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(2)
        assert.is_true(client.ns.GroupView.status().complete)
        client:click("Button", "Next dungeon")
        client:click("Button", "None")
        return client
    end

    it("does not send a group of ten as it is to a dungeon of five", function()
        local world = World.new()
        local client = raidOfTen(world)
        client:click("CheckButton", "Lower Blackrock Spire")
        assert.is_nil(client:find("Button", "GO"))
        assert.are.equal("leader", client.ns.Party.state())
        assert.is_nil(client.ns.GroupView.trackedDungeon())
    end)
end)

describe("a raid the player is in", function()
    local function inRaid(client, others, leads)
        client.party, client.isLeader, client.inRaid = others, leads, true
        client:fire("GROUP_ROSTER_UPDATE")
    end

    it("that the player leads, of up to ten, stays its leader; Upper Blackrock Spire is on the Raids tab", function()
        local world = World.new()
        local client = world:addClient("Raid Lead", { level = 60, class = "WARRIOR" })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        inRaid(client, { "Heal Friend", "Mage Friend", "Rogue Friend", "Lock Friend", "Hunt Friend" }, true)
        world:advance(1)
        assert.are.equal("leader", client.ns.Party.state())
        assert.is_nil(client:find("CheckButton", "Upper Blackrock Spire"))
    end)

    it("of more than ten, or in a battleground, stays a raid, also after ticking Upper Blackrock Spire", function()
        local world = World.new()
        local client = world:addClient("Raid Member", { level = 60, class = "WARRIOR" })
        world:advance(CONNECT)
        client.ns.charDb.lastDungeons = { ["29"] = true }
        local others = {}
        for i = 1, 14 do
            others[i] = "Other " .. string.char(64 + i) .. "x"
        end
        inRaid(client, others, false)
        world:advance(1)
        assert.are.equal("raid", client.ns.Party.state())
        inRaid(client, { "Aa Bb", "Cc Dd", "Ee Ff", "Gg Hh", "Ii Jj", "Kk Ll", "Mm Nn", "Oo Pp", "Qq Rr" }, true)
        client.inInstance, client.instanceType = true, "pvp"
        world:advance(1)
        assert.are.equal("raid", client.ns.Party.state())
    end)
end)
