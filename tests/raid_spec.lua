local World = require("tests.helpers.wowmock")

local CONNECT = 8
local UBRS = 837

local function leader(world, opts)
    local client = world:addClient("Raid Lead", { level = 60 })
    world:advance(CONNECT)
    client:slash("/dq")
    client:click("CheckButton", (opts and opts.role) or "Tank")
    client:click("CheckButton", "Upper Blackrock Spire")
    client:click("Button", "Lead")
    return client
end

local function joinAll(client)
    local inParty = {}
    for _, name in ipairs(client.party) do
        inParty[name] = true
    end
    for _, name in ipairs(client.invites) do
        if not inParty[name] then
            inParty[name] = true
            client:joins(name)
        end
    end
end

local function invited(client)
    local set = {}
    for _, name in ipairs(client.invites) do
        set[name] = true
    end
    return set
end

describe("Upper Blackrock Spire, a group of ten", function()
    it("is searched on its own: ticking it unticks the other dungeons, and All leaves it out", function()
        local world = World.new()
        local client = world:addClient("Raid Lead", { level = 60 })
        world:advance(CONNECT)
        client:slash("/dq")
        assert.is_true(client:find("CheckButton", "Lower Blackrock Spire").checked)
        assert.is_false(client:find("CheckButton", "Upper Blackrock Spire").checked)
        assert.is_not_nil(client:findText("^10 players · searched on its own$"))
        client:click("CheckButton", "Upper Blackrock Spire")
        assert.are.same({ ["29"] = true }, client.ns.charDb.lastDungeons)
        client:click("CheckButton", "Lower Blackrock Spire")
        assert.are.same({ ["28"] = true }, client.ns.charDb.lastDungeons)
        client:click("Button", "All")
        assert.is_nil(client.ns.charDb.lastDungeons["29"])
        assert.is_true(client.ns.charDb.lastDungeons["28"])
    end)

    it("is left out of ticks an older version saved with other dungeons, so that group stays five", function()
        local world = World.new()
        world:list("Tank Two", "T", 812, 60, 300)
        for _, name in ipairs({ "Heal One", "Dps One", "Dps Two", "Dps Three", "Dps Four" }) do
            world:list(name, name == "Heal One" and "H" or "D", 812, 60, 300)
        end
        local client = world:addClient("Raid Lead", { level = 60 })
        world:advance(CONNECT)
        client.ns.charDb.lastDungeons = { ["28"] = true, ["29"] = true }
        assert.are.equal(5, client.ns.Raid.size())
        client:slash("/dq")
        assert.are.same({ ["28"] = true }, client.ns.charDb.lastDungeons)
        client:click("CheckButton", "Tank")
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
        for _ = 1, 4 do
            world:advance(5)
            joinAll(client)
        end
        assert.are.equal(4, #client.invites)
        assert.is_falsy(client.inRaid)
    end)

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

    it("fills from the Group Finder up to ten, turning the party into a raid", function()
        local world = World.new()
        world:list("Tank Two", "T", UBRS, 60, 300)
        world:list("Heal One", "H", UBRS, 60, 300)
        world:list("Heal Two", "H", UBRS, 60, 300)
        world:list("Heal Three", "H", UBRS, 60, 300)
        for _, name in ipairs({ "Dps One", "Dps Two", "Dps Three", "Dps Four", "Dps Five" }) do
            world:list(name, "D", UBRS, 60, 300)
        end
        world:list("Lbrs Dps", "D", 812, 60, 300)
        local client = leader(world)
        client:click("Button", "CREATE GROUP")
        world:advance(14)
        assert.are.equal(4, #client.invites)
        joinAll(client)
        world:advance(8)
        assert.is_true(client.inRaid)
        assert.are.equal("leader", client.ns.Party.state())
        world:advance(5)
        local set = invited(client)
        for _, name in ipairs({ "Tank Two", "Heal One", "Heal Two", "Heal Three", "Dps One", "Dps Two",
            "Dps Three", "Dps Four", "Dps Five" }) do
            assert.is_true(set[name] == true, "not invited: " .. name)
        end
        assert.is_nil(set["Lbrs Dps"])
        joinAll(client)
        world:advance(3)
        assert.are.equal(9, #client.party)
        assert.is_true(client:logged("Group complete!"))
        local said
        for _, w in ipairs(client.whispers) do
            if w.text:find("Meet at the entrance", 1, true) then
                said = w.chatType
            end
        end
        assert.are.equal("RAID", said)
        local cards = 0
        for _, card in ipairs(client.ns.WindowParts.ui.groupPanel.cards) do
            cards = cards + (card.shown and 1 or 0)
        end
        assert.are.equal(10, cards)
        assert.is_false(client.ns.WindowParts.ui.groupPanel.next.shown == true)
    end)

    local function roleCounts(client)
        local healers, dps = 0, 0
        for name in pairs(invited(client)) do
            healers = healers + (name:find("^Heal") and 1 or 0)
            dps = dps + (name:find("^Dps") and 1 or 0)
        end
        return healers, dps
    end

    local function fillTen(world, client)
        client:click("Button", "CREATE GROUP")
        world:advance(10)
        for _ = 1, 6 do
            world:advance(5)
            joinAll(client)
        end
        world:advance(5)
        assert.are.equal(9, #client.party)
        assert.is_true(client:logged("Group complete!"))
    end

    local function listRaid(world, healers, dps)
        world:list("Tank Two", "T", UBRS, 60, 300)
        for i = 1, healers do
            world:list("Heal " .. i, "H", UBRS, 60, 300)
        end
        for i = 1, dps do
            world:list("Dps " .. i, "D", UBRS, 60, 300)
        end
    end

    it("lets the leader tick DPS instead of Healer for the third healer place", function()
        local world = World.new()
        listRaid(world, 3, 6)
        local client = leader(world)
        local cards = client.ns.WindowParts.composeCards
        assert.are.equal("H", cards[5].role)
        for _, item in ipairs(client:dropdownItems(cards[4])) do
            assert.are_not.equal("DPS", item.text)
        end
        local ticks = {}
        for _, item in ipairs(client:dropdownItems(cards[5])) do
            if item.text == "Healer" or item.text == "DPS" then
                ticks[item.text] = item.check and item.selected
            end
        end
        assert.are.same({ Healer = true, DPS = false }, ticks)
        client:pickMenu(cards[5], "DPS")
        assert.are.equal("HD", client.ns.PartyCompose.flexRoles())
        assert.are.equal("Healer/DPS", cards[5].roleText)
        local one, two = cards[5].badge, cards[5].badge2
        assert.is_true(two.shown)
        local function look(icon)
            return icon.atlas or table.concat(icon.texCoord or {}, ",")
        end
        assert.are.equal(look(cards[3].badge.icon), look(one.icon))
        assert.are.equal(look(cards[6].badge.icon), look(two.icon))
        local middle = cards[5].disc.point[4]
        assert.are.equal(middle - one.point[4], two.point[4] - middle)
        assert.are.equal(one.point[5], two.point[5])
        local r = cards[5].disc.width / 2
        local dx, dy = two.point[4] - middle, cards[5].disc.point[5] - two.point[5]
        assert.is_true(math.abs(dx * dx + dy * dy - r * r) < 0.01)
        assert.is_false(cards[4].badge2.shown == true)
        client:pickMenu(cards[5], "Healer")
        assert.are.equal("D", client.ns.PartyCompose.flexRoles())
        assert.are.equal("D", cards[5].role)
        client:pickMenu(cards[5], "DPS")
        assert.are.equal("D", client.ns.PartyCompose.flexRoles())
        fillTen(world, client)
        local healers, dps = roleCounts(client)
        assert.are.equal(2, healers)
        assert.are.equal(6, dps)
    end)

    it("with Healer and DPS ticked, takes a DPS there when no third healer is listed", function()
        local world = World.new()
        listRaid(world, 2, 6)
        local client = leader(world)
        client:pickMenu(client.ns.WindowParts.composeCards[5], "DPS")
        fillTen(world, client)
        local healers, dps = roleCounts(client)
        assert.are.equal(2, healers)
        assert.are.equal(6, dps)
        assert.is_true(client:logged("A DPS is listed sooner than a healer"))
    end)

    it("with Healer and DPS ticked, takes a healer there when a third one is listed", function()
        local world = World.new()
        listRaid(world, 3, 6)
        local client = leader(world)
        client:pickMenu(client.ns.WindowParts.composeCards[5], "DPS")
        fillTen(world, client)
        local healers, dps = roleCounts(client)
        assert.are.equal(3, healers)
        assert.are.equal(5, dps)
    end)

    it("fills a group the queue formed up to ten from the Group Finder", function()
        local world = World.new()
        world:list("Heal One", "H", UBRS, 60, 300)
        world:list("Dps One", "D", UBRS, 60, 300)
        local tank = world:addClient("Tanky Mctank", { level = 60 })
        local dps = world:addClient("Dps Friend", { level = 60 })
        world:advance(CONNECT)
        tank:slash("/dq join tank ubrs")
        dps:slash("/dq join dps ubrs")
        world:advance(12)
        assert.is_true(tank:proposalShown())
        tank:acceptPopup()
        dps:acceptPopup()
        world:advance(3)
        assert.is_true(tank:logged(
            "Looking in the Group Finder for: Tank, Healer, Healer, Healer, DPS, DPS, DPS, DPS%."))
        assert.is_true(invited(tank)["Heal One"])
        assert.is_true(invited(tank)["Dps One"])
    end)
    it("asks a listed group of ten for a place by who is in it, not by WoW's party-sized places left", function()
        local world = World.new()
        local id = world:listGroup("Raid Owner", UBRS, { T = 0, H = 0, D = 1 })
        local listing = world.listings[id]
        listing.level, listing.numMembers = 60, 4
        listing.counts = { TANK = 1, HEALER = 1, DAMAGER = 2, TANK_REMAINING = 0, HEALER_REMAINING = 0,
            DAMAGER_REMAINING = 1 }
        local client = world:addClient("Solo Heal", { level = 60 })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Healer")
        client:click("CheckButton", "Upper Blackrock Spire")
        client:click("Button", "FIND GROUP")
        world:advance(3)
        local asked = client.whispers[#client.whispers]
        assert.are.equal("Raid Owner", asked and asked.target)
        assert.are.same({ T = 1, H = 2, D = 3 }, client.ns.LfgList.groups()[1].remaining)
    end)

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

    it("leaves the queue for now when invites for two tanks no longer fit the queue's party of five", function()
        local world = World.new()
        world:list("Gf Tank One", "T", UBRS, 60, 300)
        world:list("Gf Tank Two", "T", UBRS, 60, 300)
        local solo = world:addClient("Solo Dps", { level = 60 })
        local tank = world:addClient("Fg Tank", { level = 60 })
        world:advance(30)
        solo:slash("/dq join dps ubrs")
        world:advance(5)
        assert.are.equal("TT", solo.ns.Filler.reservedRoles())
        assert.is_nil(solo.ns.engine.myEntry)
        tank:slash("/dq join tank ubrs")
        world:advance(15)
        assert.is_false(solo:proposalShown())
        solo:system(string.format(solo.env.ERR_DECLINE_GROUP_S, "Gf Tank Two"))
        world:advance(2)
        assert.is_not_nil(solo.ns.engine.myEntry)
        assert.are.equal("T", solo.ns.engine.myEntry.reserved)
    end)

    it("lets a party of three with two tanks look for a group of ten", function()
        local world = World.new()
        local client = world:addClient("Raid Lead", { level = 60, class = "WARRIOR" })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client.party, client.isLeader = { "Tank Friend", "Heal Friend" }, true
        client.partyClasses["Tank Friend"] = "WARRIOR"
        client.partyClasses["Heal Friend"] = "PRIEST"
        client.roles["Tank Friend"] = "TANK"
        client.roles["Heal Friend"] = "HEALER"
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(1)
        client:click("CheckButton", "Upper Blackrock Spire")
        client:click("Button", client:find("Button", "CREATE GROUP") and "CREATE GROUP" or "FIND GROUP")
        world:advance(3)
        assert.is_nil(client:findText("cannot make one group"))
        assert.is_true(client.ns.Filler.isActive())
    end)

    it("shows a listed group of ten with more than five players in it as needing you", function()
        local world = World.new()
        local id = world:listGroup("Raid Owner", UBRS, { T = 0, H = 0, D = 1 })
        local listing = world.listings[id]
        listing.level, listing.numMembers = 60, 6
        listing.counts = { TANK = 2, HEALER = 1, DAMAGER = 3, TANK_REMAINING = 0, HEALER_REMAINING = 0,
            DAMAGER_REMAINING = 0 }
        local client = world:addClient("Solo Heal", { level = 60 })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Healer")
        client:click("CheckButton", "Upper Blackrock Spire")
        world:advance(3)
        local QueueWindow = client.ns.QueueWindow
        assert.are.equal(1, #QueueWindow.groupFinderGroups("dungeons"))
        assert.are.equal(1, #QueueWindow.groupsNeedingMe(QueueWindow.wantedDungeons(), "dungeons"))
    end)

    it("counts a followed group of ten out of ten on its card", function()
        local world = World.new()
        local client = world:addClient("Raid Lead", { level = 60 })
        world:advance(CONNECT)
        client.ns.Status.current = function()
            return { text = "", group = { dungeon = "29", count = 7, size = 10, openText = "Healer", playstyles = {} } }
        end
        client:slash("/dq")
        assert.is_not_nil(client:findText("^7/10, open: Healer"))
    end)

    it("shows the leader ten places in two rows of five: two tanks, three healers, five DPS", function()
        local world = World.new()
        local client = leader(world)
        local shown = {}
        for _, card in ipairs(client.ns.WindowParts.composeCards) do
            if card.shown then
                shown[#shown + 1] = card
            end
        end
        assert.are.equal(10, #shown)
        local roles = {}
        for i, card in ipairs(shown) do
            roles[i] = card.role
        end
        assert.are.same({ "T", "T", "H", "H", "H", "D", "D", "D", "D", "D" }, roles)
        assert.are.equal(shown[1].point[5], shown[5].point[5])
        assert.is_true(shown[6].point[5] < shown[1].point[5])
        assert.are.equal(shown[1].point[4], shown[6].point[4])
    end)
    it("never seats the leader on the healer-or-DPS place, so its roles stay to choose", function()
        local world = World.new()
        local client = leader(world, { role = "DPS" })
        local cards = client.ns.WindowParts.composeCards
        client:pickMenu(cards[5], "DPS")
        client:pickMenu(cards[5], "Healer")
        assert.are.equal("D", cards[5].role)
        assert.is_nil(cards[5].person)
        assert.is_true(cards[6].person and cards[6].person.self)
        local entries = {}
        for _, item in ipairs(client:dropdownItems(cards[5])) do
            entries[item.text or ""] = true
        end
        assert.is_true(entries.Healer and entries.DPS)
    end)
    it("turns the party into a raid only once someone joined, not while the leader is alone with invites out",
        function()
        local world = World.new()
        listRaid(world, 2, 5)
        local client = leader(world)
        client.inviteMakesParty = true
        client:click("Button", "CREATE GROUP")
        world:advance(20)
        assert.are.equal(4, #client.invites)
        assert.is_nil(client.raidConversions)
        assert.is_false(client.inRaid == true)
        client:joins(client.invites[1])
        world:advance(8)
        assert.are.equal(1, client.raidConversions)
        assert.is_true(client.inRaid)
    end)
    it("lets a party of five look for a group of ten and fills it from the Group Finder", function()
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
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(1)
        assert.is_nil(client:find("CheckButton", "Lower Blackrock Spire"))
        client:click("CheckButton", "Upper Blackrock Spire")
        local button = client:find("Button", "CREATE GROUP") and "CREATE GROUP" or "FIND GROUP"
        client:click("Button", button)
        world:advance(3)
        assert.is_true(client.ns.Filler.isActive())
        assert.is_nil(client.ns.engine.myEntry)
        assert.are.equal(1, client.raidConversions)
        world:advance(3)
        assert.is_true(client.inRaid)
        local set = invited(client)
        for _, name in ipairs({ "Tank Two", "Heal 1", "Heal 2" }) do
            assert.is_true(set[name] == true, "not invited: " .. name)
        end
        assert.are.equal(5, #client.invites)
        joinAll(client)
        world:advance(3)
        assert.are.equal(9, #client.party)
        assert.is_true(client:logged("Group complete!"))
    end)

    it("offers a complete party of five after Lower Blackrock Spire to fill up to ten for Upper", function()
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
        assert.are.same({ ["29"] = true }, client.ns.charDb.lastDungeons)
        assert.is_true(client.ns.Filler.isActive())
        assert.are.equal("29", client.ns.Filler.dungeon())
        assert.is_true(client.inRaid)
        assert.is_true(invited(client)["Tank Two"])
        assert.is_false(nextBox.shown == true)
    end)
end)

describe("Reset on the places of a group of ten", function()
    it("clears the ten places' class wishes", function()
        local world = World.new()
        local client = world:addClient("Raid Lead", { level = 60 })
        world:advance(8)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:click("CheckButton", "Upper Blackrock Spire")
        client:click("Button", "Lead")
        assert.is_true(client.ns.Raid.isOn())
        client.ns.PartyCompose.setClasses(3, { "PRIEST" })
        client.ns.Window.refresh()
        assert.is_true(client.ns.PartyCompose.hasWishes())
        client:click("Button", "Reset")
        assert.is_false(client.ns.PartyCompose.hasWishes())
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

    it("fills a full group up to ten when it picks Upper Blackrock Spire next", function()
        local world = World.new()
        local client = party(world, { "Heal Friend", "Mage Friend", "Rogue Friend", "Lock Friend" }, 60)
        client:click("Button", "Next dungeon")
        client:click("Button", "None")
        client:click("CheckButton", "Upper Blackrock Spire")
        assert.is_nil(client:find("Button", "GO"))
        local button = client:find("Button", "CREATE GROUP") and "CREATE GROUP" or "FIND GROUP"
        client:click("Button", button)
        world:advance(2)
        assert.is_true(client.ns.Filler.isActive())
        assert.are.equal("29", client.ns.Filler.dungeon())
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

    it("lets a full group of ten go on to Upper Blackrock Spire again as it is", function()
        local world = World.new()
        local client = raidOfTen(world)
        client:click("CheckButton", "Upper Blackrock Spire")
        client:click("Button", "GO")
        world:advance(2)
        assert.are.equal("29", client.ns.GroupView.trackedDungeon())
        assert.is_false(client.ns.Filler.isActive())
        local said
        for _, w in ipairs(client.whispers) do
            if w.text:find("Next: Upper Blackrock Spire! Meet at the entrance.", 1, true) then
                said = w.chatType
            end
        end
        assert.are.equal("RAID", said)
    end)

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

    it("that the player leads, of up to ten, may look for a group of ten whatever was ticked", function()
        local world = World.new()
        local client = world:addClient("Raid Lead", { level = 60, class = "WARRIOR" })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        inRaid(client, { "Heal Friend", "Mage Friend", "Rogue Friend", "Lock Friend", "Hunt Friend" }, true)
        world:advance(1)
        assert.are.equal("leader", client.ns.Party.state())
        assert.is_not_nil(client:find("CheckButton", "Upper Blackrock Spire"))
        client:click("CheckButton", "Upper Blackrock Spire")
        client:click("CheckButton", "Upper Blackrock Spire")
        world:advance(1)
        assert.are.equal("leader", client.ns.Party.state())
        assert.is_not_nil(client:find("CheckButton", "Upper Blackrock Spire"))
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
