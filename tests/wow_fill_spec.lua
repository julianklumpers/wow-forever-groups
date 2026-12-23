local World = require("tests.helpers.wowmock")
local Config = require("core.config")

local CONNECT = 8

local function invitedOnly(client, names)
    local set = {}
    for _, name in ipairs(client.invites) do
        set[name] = true
    end
    for _, name in ipairs(names) do
        assert.is_true(set[name] == true, "expected invite for " .. name)
    end
end

describe("Filling from WoW's Group Finder", function()
    it("does not invite a tank-only or healer-only lister as DPS", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        local heal = world:addClient("Heal Er", { level = 20 })
        local dps1 = world:addClient("Dps One", { level = 20 })
        world:list("Only Tank", "T", 799, 20, 400)
        world:list("Only Heal", "H", 799, 20, 400)
        world:list("Real Dps", "D", 799, 20, 100)
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        heal:slash("/dq join heal dm")
        dps1:slash("/dq join dps dm")
        world:advance(Config.PARTIAL_AFTER + 10)
        assert.are.equal("DD", tank:openPlaces())
        tank:acceptPopup()
        heal:acceptPopup()
        dps1:acceptPopup()
        world:advance(3)
        local invited = {}
        for _, name in ipairs(tank.invites) do
            invited[name] = true
        end
        assert.is_true(invited["Real Dps"])
        assert.is_nil(invited["Only Tank"])
        assert.is_nil(invited["Only Heal"])
    end)

    it("fills a partial queue group: search on Accept, whisper and invite, replace a decliner", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        local dps1 = world:addClient("Dps One", { level = 20 })
        local dps2 = world:addClient("Dps Two", { level = 20 })
        world:list("Old Heal", "H", 799, 20, 400)
        world:list("Low Dps", "D", 799, 10, 900)
        world:list("Good Dps", "D", 799, 21, 300)
        world:list("Next Dps", "D", 799, 22, 100)
        world:list("Other Dungeon", "D", 800, 20, 999)
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        dps1:slash("/dq join dps dm")
        dps2:slash("/dq join dps dm")
        world:advance(Config.PARTIAL_AFTER + 10)

        assert.is_true(tank:proposalShown())
        assert.are.equal("HD", tank:openPlaces())
        local searches = tank.searches
        tank:acceptPopup()
        assert.are.equal(searches + 1, tank.searches)
        dps1:acceptPopup()
        dps2:acceptPopup()
        world:advance(3)

        invitedOnly(tank, { "Dps One", "Dps Two", "Old Heal", "Good Dps" })
        assert.are.equal(0, tank.blockedSearches)
        local whispered = {}
        for _, w in ipairs(tank.whispers) do
            whispered[w.target] = w.text
        end
        assert.truthy(whispered["Old Heal"]:find("needs a healer", 1, true))

        tank:joins("Old Heal")
        tank:system("Good Dps declines your group invitation.")
        assert.is_true(tank:logged("Good Dps did not join"))
        assert.is_true(tank:logged("WoW said: Good Dps declines your group invitation%."))
        world:advance(2)
        invitedOnly(tank, { "Next Dps" })
        tank:joins("Next Dps")
        assert.is_true(tank:logged("Group complete!"))
        assert.are.equal("HEALER", tank.roles["Old Heal"])
        assert.are.equal("DAMAGER", tank.roles["Next Dps"])
        assert.are.equal("TANK", tank.roles["Tanky Mctank"])
        for _, name in ipairs(tank.invites) do
            assert.are_not.equal("Low Dps", name)
            assert.are_not.equal("Other Dungeon", name)
        end
    end)

    local function invitedNames(client)
        local set = {}
        for _, name in ipairs(client.invites) do
            set[name] = true
        end
        return set
    end

    local function freedForAddon()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        local addon = world:addClient("Addon Dps", { level = 20 })
        world:list("Listed Heal", "H", 799, 20, 300)
        for _, name in ipairs({ "Dps A", "Dps B", "Dps C", "Dps D" }) do
            world:list(name, "D", 799, 20, 200)
        end
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        tank:slash("/dq fill")
        world:advance(2)
        assert.are.equal(4, #tank.invites)
        tank:joins("Listed Heal")
        addon:slash("/dq join dps dm")
        world:advance(2)
        local declined = tank.invites[#tank.invites]
        tank:system(declined .. " declines your group invitation.")
        world:advance(1)
        assert.are.equal(4, #tank.invites)
        assert.is_true(tank:logged("Leaving DPS to Forever Groups players in the queue"))
        world:advance(8)
        assert.is_true(addon:proposalShown())
        assert.is_true(tank:proposalShown())
        return world, tank, addon
    end

    it("gives a freed role to a Forever Groups player in the queue for one round, and while it is proposed",
        function()
        local world, tank, addon = freedForAddon()
        world:advance(15)
        assert.are.equal(4, #tank.invites)
        tank:acceptPopup()
        addon:acceptPopup()
        world:advance(3)
        assert.is_true(invitedNames(tank)["Addon Dps"])
    end)

    it("keeps a freed role for a Forever Groups player while it invites from the Group Finder for another", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        local addon = world:addClient("Addon Dps", { level = 20 })
        world:list("Listed Heal", "H", 799, 20, 300)
        for _, name in ipairs({ "Dps A", "Dps B", "Dps C" }) do
            world:list(name, "D", 799, 20, 200)
        end
        world:list("Heal Two", "H", 799, 20, 100)
        world:list("Dps Late", "D", 799, 20, 100)
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        tank:slash("/dq fill")
        world:advance(2)
        assert.are.equal(4, #tank.invites)
        addon:slash("/dq join dps dm")
        world:advance(2)
        tank:system("Dps C declines your group invitation.")
        tank:system("Listed Heal declines your group invitation.")
        world:advance(3)
        assert.is_true(tank:logged("Leaving DPS to Forever Groups players in the queue"))
        assert.is_true(invitedNames(tank)["Heal Two"])
        assert.is_nil(invitedNames(tank)["Dps Late"])
    end)

    it("logs what WoW counts in the group and the invites on record when it says the party is full", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        tank.inviteLifetime = 120
        tank.ns.db.noListing = true
        world:list("Away Heal", "H", 799, 20, 300)
        for _, name in ipairs({ "Dps A", "Dps B", "Dps C" }) do
            world:list(name, "D", 799, 20, 200)
        end
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        tank:slash("/dq fill")
        world:advance(2)
        for _, name in ipairs({ "Dps A", "Dps B", "Dps C" }) do
            tank:joins(name)
        end
        tank:system("Away Heal declines your group invitation.")
        tank.heldInvites["Menu Friend"] = world.time
        world:list("Late Heal", "H", 799, 20, 10)
        world:advance(70)
        tank:press("W")
        world:advance(5)
        assert.are.same({ "Late Heal" }, tank.refusedInvites)
        assert.is_true(tank:logged("party full: 4 in the group, invites on record: Late Heal 0 s"))
    end)

    it("fills the role from the Group Finder after one round when the matchmaker can't group them", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        local addon = world:addClient("Addon Dps", { level = 20 })
        world:list("Listed Heal", "H", 799, 20, 300)
        for _, name in ipairs({ "Dps A", "Dps B", "Dps C", "Dps D" }) do
            world:list(name, "D", 799, 20, 200)
        end
        world:advance(CONNECT)
        for _, client in ipairs({ tank, addon }) do
            local real = client.ns.engine.matcher
            client.ns.engine.matcher = setmetatable({
                findGroups = function()
                    return {}
                end,
                findPartialGroup = function()
                    return nil
                end,
            }, { __index = real })
        end
        tank:slash("/dq join tank dm")
        tank:slash("/dq fill")
        world:advance(2)
        tank:joins("Listed Heal")
        addon:slash("/dq join dps dm")
        world:advance(2)
        tank:system(tank.invites[#tank.invites] .. " declines your group invitation.")
        world:advance(1)
        assert.are.equal(4, #tank.invites)
        world:advance(10)
        assert.is_false(addon:proposalShown())
        assert.are.equal(5, #tank.invites)
    end)

    it("fills the role from the Group Finder once the Forever Groups player declines", function()
        local world, tank, addon = freedForAddon()
        tank:acceptPopup()
        addon:declinePopup()
        world:advance(6)
        assert.are.equal(5, #tank.invites)
        assert.is_nil(invitedNames(tank)["Addon Dps"])
    end)

    it("does not wait for a Forever Groups player who is building a group of their own", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        local builder = world:addClient("Builder Dps", { level = 20 })
        world:list("Listed Heal", "H", 799, 20, 300)
        for _, name in ipairs({ "Dps A", "Dps B", "Dps C", "Dps D" }) do
            world:list(name, "D", 799, 20, 200)
        end
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        tank:slash("/dq fill")
        world:advance(2)
        tank:joins("Listed Heal")
        builder:slash("/dq join dps dm")
        builder.ns.engine:updateEntry(builder.ns.engine.myEntry.members, "HD")
        world:advance(2)
        tank:system(tank.invites[#tank.invites] .. " declines your group invitation.")
        world:advance(2)
        assert.are.equal(5, #tank.invites)
    end)

    it("does not wait for Forever Groups players when the own group is not queued", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        local addon = world:addClient("Addon Dps", { level = 20 })
        world:list("Listed Heal", "H", 799, 20, 300)
        for _, name in ipairs({ "Dps A", "Dps B", "Dps C" }) do
            world:list(name, "D", 799, 20, 200)
        end
        world:advance(CONNECT)
        addon:slash("/dq join dps dm")
        world:advance(2)
        tank:slash("/dq")
        tank:click("CheckButton", "Tank")
        tank:slash("/dq fill")
        world:advance(2)
        assert.is_nil(tank.ns.engine.myEntry)
        assert.are.equal(4, #tank.invites)
    end)

    it("fills a role from the Group Finder after all when the Forever Groups player is not grouped", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        local addon = world:addClient("Addon Dps", { level = 20 })
        world:list("Listed Heal", "H", 799, 20, 300)
        for _, name in ipairs({ "Dps A", "Dps B", "Dps C", "Dps D" }) do
            world:list(name, "D", 799, 20, 200)
        end
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        tank:slash("/dq fill")
        world:advance(2)
        tank:joins("Listed Heal")
        addon:slash("/dq join dps dm")
        world:advance(2)
        for _, client in ipairs({ tank, addon }) do
            client.ns.engine.matcher = { findGroups = function() return {} end, findPartialGroup = function() end }
        end
        local declined = tank.invites[#tank.invites]
        tank:system(declined .. " declines your group invitation.")
        world:advance(25)
        assert.are.equal(5, #tank.invites)
        assert.are.equal("Dps D", tank.invites[5])
    end)

    it("keeps replacing from results up to 5 minutes old without a new search", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Listed Heal", "H", 799, 20, 300)
        for i = 1, 7 do
            world:list("Dps " .. i, "D", 799, 20, 400 - i)
        end
        world:advance(CONNECT)
        tank:slash("/dq")
        tank:click("CheckButton", "Tank")
        tank:slash("/dq fill")
        world:advance(2)
        local searches = tank.searches
        tank:joins("Listed Heal")
        tank:joins("Dps 1")
        tank:joins("Dps 2")
        world:advance(130)
        assert.are.equal(searches, tank.searches)
        invitedOnly(tank, { "Dps 5" })
        for _, name in ipairs(tank.invites) do
            assert.are_not.equal("Dps 6", name)
        end
    end)

    it("keeps the results fresh on key presses while filling, also when every role is invited", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        tank.ns.db.noListing = true
        world:list("Listed Heal", "H", 799, 20, 300)
        for i = 1, 5 do
            world:list("Dps " .. i, "D", 799, 20, 300 - i)
        end
        world:advance(CONNECT)
        tank:slash("/dq")
        tank:click("CheckButton", "Tank")
        tank:slash("/dq fill")
        tank.ns.Window.toggle()
        assert.is_false(tank.ns.Window.isShown())
        world:advance(2)
        tank:joins("Listed Heal")
        tank:joins("Dps 1")
        tank:joins("Dps 2")
        local searches = tank.searches
        world:advance(20)
        tank:press("W")
        assert.are.equal(searches, tank.searches)
        world:advance(44)
        invitedOnly(tank, { "Dps 4" })
        assert.are.equal("", tank.ns.Filler.stillNeeded())
        tank:press("W")
        assert.are.equal(searches + 1, tank.searches)
    end)

    it("replaces a listed player who ignores the invite", function()
        local world = World.new()
        local client = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Slow Heal", "H", 799, 20, 500)
        world:list("Quick Heal", "H", 799, 20, 100)
        world:list("Dps A", "D", 799)
        world:list("Dps B", "D", 799)
        world:list("Dps C", "D", 799)
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:slash("/dq fill")
        world:advance(2)
        invitedOnly(client, { "Slow Heal", "Dps A", "Dps B", "Dps C" })
        client:joins("Dps A")
        assert.are.equal("DAMAGER", client.roles["Dps A"])
        assert.are.equal("TANK", client.roles["Tanky Mctank"])
        world:advance(55)
        assert.is_false(client:logged("Slow Heal did not answer"))
        for _, name in ipairs(client.invites) do
            assert.are_not.equal("Quick Heal", name)
        end
        world:advance(8)
        assert.is_true(client:logged("Slow Heal did not answer"))
        world:advance(2)
        invitedOnly(client, { "Quick Heal" })
    end)

    it("passes over a player whose whisper gets an away reply, before inviting", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Listed Heal", "H", 799, 20, 300)
        world:list("Away Dps", "D", 799, 20, 290)
        for _, name in ipairs({ "Dps A", "Dps B", "Dps C" }) do
            world:list(name, "D", 799, 20, 100)
        end
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        tank:slash("/dq fill")
        world:advance(1)
        tank:fire("CHAT_MSG_AFK", "Away from keyboard", "Away Dps")
        world:advance(2)
        for _, name in ipairs(tank.invites) do
            assert.are_not.equal("Away Dps", name)
        end
        assert.is_true(tank:logged("Away Dps is away"))
        invitedOnly(tank, { "Listed Heal", "Dps A", "Dps B", "Dps C" })
    end)

    it("takes WoW's decline when an invite expires as no answer, and asks once more when still listed later",
        function()
        local world = World.new()
        local tank = world:addClient("Solo Tank", { level = 20 })
        world:list("Dps 1", "D", 799, 20, 300)
        world:advance(30)
        tank:slash("/dq join tank dm")
        world:advance(59)
        assert.is_false(tank:logged("Dps 1 did not answer"))
        world:advance(5)
        assert.is_true(tank:logged("Dps 1 did not answer the invite; trying someone else"))
        assert.are.equal("noanswer", tank.ns.Filler.saved().outcomes["Dps 1"].kind)
        for _, invite in ipairs(tank.ns.Filler.invites()) do
            assert.are_not.equal("Dps 1", invite.name)
        end
        world:advance(300)
        world.listings[1].age = 300 + world.time - 30
        tank.inClick, tank.clickSearched = true, false
        tank.ns.Filler.searchAgain()
        tank.inClick = false
        world:advance(10)
        local count = 0
        for _, name in ipairs(tank.invites) do
            count = count + (name == "Dps 1" and 1 or 0)
        end
        assert.are.equal(2, count)
    end)

    it("takes a decline within the invite's minute as a decline", function()
        local world = World.new()
        local tank = world:addClient("Solo Tank", { level = 20 })
        world:list("Dps 1", "D", 799, 20, 300)
        world:advance(30)
        tank:slash("/dq join tank dm")
        world:advance(20)
        tank:system("Dps 1 declines your group invitation.")
        assert.is_true(tank:logged("Dps 1 did not join; trying someone else"))
        assert.are.equal("declined", tank.ns.Filler.saved().outcomes["Dps 1"].kind)
    end)

    it("shows the invited players in their places until the invite expires", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Listed Heal", "H", 799, 20, 300)
        for _, name in ipairs({ "Dps A", "Dps B", "Dps C" }) do
            world:list(name, "D", 799, 20, 100)
        end
        world:advance(CONNECT)
        tank:slash("/dq")
        tank:click("CheckButton", "Tank")
        tank:slash("/dq fill")
        world:advance(2)
        tank:joins("Listed Heal")
        world:advance(1)
        local function placed(name)
            for _, place in ipairs(tank.ns.SeekStatus.current().places) do
                if place.name == name then
                    return true
                end
            end
            return false
        end
        assert.is_true(placed("Dps A"))
        assert.is_true(placed("Listed Heal"))
        world:advance(57)
        assert.is_true(placed("Dps A"))
        world:advance(3)
        assert.is_false(placed("Dps A"))
    end)

    local function fullAfterInvites()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Listed Heal", "H", 799, 20, 300)
        world:list("Dps A", "D", 799, 20, 200)
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        tank:slash("/dq fill")
        world:advance(2)
        local invites = #tank.invites
        tank:system(tank.env.ERR_GROUP_FULL)
        assert.is_true(tank:logged("WoW says the party is full"))
        world:advance(20)
        assert.are.equal(invites, #tank.invites)
        return world, tank, invites
    end

    -- WoW's "party is full" answers the invite sent last; both went out in the same moment.
    it("after WoW says the party is full, invites again as soon as a decline frees a place", function()
        local world, tank, invites = fullAfterInvites()
        local refused = tank.invites[invites]
        tank:system("Someone Else declines your group invitation.")
        world:advance(2)
        assert.are.equal(invites + 1, #tank.invites)
        assert.are.equal(refused, tank.invites[#tank.invites])
    end)

    it("after WoW says the party is full, invites again when the group changes", function()
        local world, tank, invites = fullAfterInvites()
        local refused = tank.invites[invites]
        tank:joins(tank.invites[invites - 1])
        world:advance(2)
        assert.are.equal(invites + 1, #tank.invites)
        assert.are.equal(refused, tank.invites[#tank.invites])
    end)

    it("after WoW says the party is full, invites again once its own invite ran out, also without WoW's message",
        function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        tank.inviteLifetime = 120
        world:list("Listed Heal", "H", 799, 20, 300)
        world:list("Dps A", "D", 799, 20, 200)
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        tank:slash("/dq fill")
        world:advance(2)
        local invites = #tank.invites
        tank:system(tank.env.ERR_GROUP_FULL)
        world:advance(55)
        assert.are.equal(invites, #tank.invites)
        world:advance(10)
        assert.is_true(#tank.invites > invites)
    end)

    it("keeps the place of an invite WoW sends no decline for until WoW lets it go, then invites the next", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20, class = "WARRIOR" })
        tank.inviteLifetime, tank.silentExpiry = 120, true
        for name, class in pairs({ Heal = "PRIEST", ["Dps Mage"] = "MAGE", ["Dps Hunter"] = "HUNTER",
            ["Dps Rogue"] = "ROGUE" }) do
            world:list(name, name == "Heal" and "H" or "D", 799, 20, 300)
            world.listings[#world.listings].class = class
        end
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        tank:slash("/dq fill")
        world:advance(2)
        for name, class in pairs({ Heal = "PRIEST", ["Dps Mage"] = "MAGE", ["Dps Hunter"] = "HUNTER" }) do
            tank.partyClasses[name] = class
            tank:joins(name)
        end
        world:advance(20)
        world:list("Dps Lock", "D", 799, 20, 10)
        world.listings[#world.listings].class = "WARLOCK"
        tank.inClick, tank.clickSearched = true, false
        tank.ns.Filler.searchAgain()
        tank.inClick = false
        world:advance(50)
        assert.is_true(tank:logged("Dps Rogue did not answer the invite"))
        assert.are.same({}, tank.refusedInvites)
        assert.is_false(tank:logged("WoW says the party is full"))
        local held = tank.ns.Filler.invites()[1]
        assert.are.equal("Dps Rogue", held.name)
        assert.is_true(held.held)
        assert.is_true(held.left > 40)
        local saved = tank.ns.Filler.saved()
        local invites = #tank.invites
        world:advance(40)
        assert.are.equal(invites, #tank.invites)
        world:advance(15)
        assert.are.equal(invites + 1, #tank.invites)
        assert.are.same({}, tank.refusedInvites)
        local Filler = tank.ns.Filler
        Filler.stop(true)
        assert.is_true(Filler.restore(saved, 5))
        local restored = Filler.invites()[1]
        assert.are.equal("Dps Rogue", restored.name)
        assert.is_true(math.abs(restored.left - (held.left - 5)) < 1)
    end)

    it("keeps the place of an invite that runs out during a /reload's loading screen", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20, class = "WARRIOR" })
        tank.inviteLifetime, tank.silentExpiry = 120, true
        for name, class in pairs({ Heal = "PRIEST", ["Dps Mage"] = "MAGE", ["Dps Hunter"] = "HUNTER",
            ["Dps Rogue"] = "ROGUE" }) do
            world:list(name, name == "Heal" and "H" or "D", 799, 20, 300)
            world.listings[#world.listings].class = class
        end
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        tank:slash("/dq fill")
        world:advance(2)
        for name, class in pairs({ Heal = "PRIEST", ["Dps Mage"] = "MAGE", ["Dps Hunter"] = "HUNTER" }) do
            tank.partyClasses[name] = class
            tank:joins(name)
        end
        world:advance(53)
        local Filler = tank.ns.Filler
        assert.are.equal("Dps Rogue", Filler.invites()[1].name)
        local saved = Filler.saved()
        Filler.stop(true)
        world:advance(10)
        assert.is_true(Filler.restore(saved, 10))
        local held = Filler.invites()[1]
        assert.are.equal("Dps Rogue", held and held.name)
        assert.are.equal(0, Filler.room())
    end)

    it("invites again once a silent invite of another part that filled the party has lapsed", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20, class = "WARRIOR" })
        tank.inviteLifetime, tank.silentExpiry = 120, true
        for name, class in pairs({ Heal = "PRIEST", ["Dps Mage"] = "MAGE", ["Dps Hunter"] = "HUNTER" }) do
            world:list(name, name == "Heal" and "H" or "D", 799, 20, 300)
            world.listings[#world.listings].class = class
        end
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        tank:slash("/dq fill")
        world:advance(2)
        for name, class in pairs({ Heal = "PRIEST", ["Dps Mage"] = "MAGE", ["Dps Hunter"] = "HUNTER" }) do
            tank.partyClasses[name] = class
            tank:joins(name)
        end
        world:advance(2)
        tank.ns.Invites.send("Some Stranger", "group")
        world:advance(65)
        world:list("Dps Rogue", "D", 799, 20, 10)
        world.listings[#world.listings].class = "ROGUE"
        tank.inClick, tank.clickSearched = true, false
        tank.ns.Filler.searchAgain()
        tank.inClick = false
        world:advance(5)
        assert.is_true(tank:logged("WoW says the party is full"))
        local before = #tank.invites
        world:advance(200)
        tank.inClick, tank.clickSearched = true, false
        tank.ns.Filler.searchAgain()
        tank.inClick = false
        world:advance(30)
        assert.is_true(#tank.invites > before)
    end)

    it("never invites into the place of its own invite turning silent, and goes on once it is free", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20, class = "WARRIOR" })
        tank.inviteLifetime, tank.silentExpiry = 120, true
        world:list("Heal One", "H", 799, 20, 500)
        world:list("Heal Two", "H", 799, 20, 100)
        world:list("Dps A", "D", 799, 20, 900)
        world:list("Dps B", "D", 799, 20, 800)
        world:list("Dps One", "D", 799, 20, 700)
        world:list("Dps Two", "D", 799, 20, 100)
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        tank:slash("/dq fill")
        world:advance(3)
        tank:joins("Dps A")
        tank:joins("Dps B")
        world:advance(5)
        tank:system("Dps One declines your group invitation.")
        world:advance(203)
        assert.are.same({}, tank.refusedInvites)
        local invitedHealTwo = false
        for _, name in ipairs(tank.invites) do
            invitedHealTwo = invitedHealTwo or name == "Heal Two"
        end
        assert.is_true(invitedHealTwo)
    end)

    it("queues and fills on after a /reload in whose loading screen an invited player joined", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Listed Heal", "H", 799, 20, 300)
        world:list("Dps A", "D", 799, 20, 200)
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        tank:slash("/dq fill")
        world:advance(3)
        local again = world:addClient("Tanky Mctank", { level = 20, saved = tank:logout(), loading = true })
        again.party, again.isLeader = { "Listed Heal" }, true
        again:fire("PLAYER_ENTERING_WORLD")
        again:fire("GROUP_ROSTER_UPDATE")
        world:advance(CONNECT + 5)
        assert.is_true(again.ns.Filler.isActive())
        assert.are.equal(2, #again.ns.engine.myEntry.members)
    end)

    it("fills on after a /reload when it filled without the queue", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Listed Heal", "H", 799, 20, 300)
        world:list("Dps A", "D", 799, 20, 200)
        world:advance(CONNECT)
        tank:slash("/dq")
        tank:click("CheckButton", "Tank")
        tank:click("Button", "None")
        tank:click("CheckButton", "The Deadmines")
        tank:slash("/dq fill")
        world:advance(3)
        assert.is_nil(tank.ns.engine.myEntry)
        local again = world:addClient("Tanky Mctank", { level = 20, saved = tank:logout() })
        world:advance(CONNECT + 3)
        assert.is_true(again.ns.Filler.isActive())
        assert.are.equal("H", again.ns.Filler.roleOf("Listed Heal"))
    end)

    it("invites a player after a /reload who was picked just before it but not invited yet", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Listed Heal", "H", 799, 20, 300)
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        tank:slash("/dq fill")
        world:advance(0.5)
        assert.are.same({}, tank.invites)
        local again = world:addClient("Tanky Mctank", { level = 20, saved = tank:logout() })
        world:advance(CONNECT + 5)
        assert.is_true(again.ns.Filler.isActive())
        assert.is_nil(again.ns.Filler.excluded()["Listed Heal"])
        again.inClick, again.clickSearched = true, false
        again.ns.Filler.searchAgain()
        again.inClick = false
        world:advance(5)
        assert.are.same({ "Listed Heal" }, again.invites)
    end)

    it("names the role in the player's language when a late invitee finds their place taken", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20, locale = "deDE" })
        tank.inviteLifetime, tank.silentExpiry = 120, true
        world:list("Heal One", "H", 799, 20, 500)
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        tank:slash("/dq fill")
        world:advance(65)
        tank:joins("Heal Two")
        world:advance(2)
        tank:joins("Heal One")
        world:advance(2)
        assert.is_true(tank:said("der Platz als Heiler ging an jemand anderen"))
    end)

    it("after WoW says the party is full, invites again when an invite holding a place expires", function()
        local world, tank, invites = fullAfterInvites()
        world:advance(30)
        assert.are.equal(invites, #tank.invites)
        world:advance(15)
        assert.are.equal(invites + 1, #tank.invites)
    end)

    it("invites one listed player per open role, and notes the roles nobody is listed for", function()
        local world = World.new()
        local client = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Heal", "H", 799)
        world:list("Dps A", "D", 799)
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:slash("/dq fill")
        world:advance(2)
        table.sort(client.invites)
        assert.are.same({ "Dps A", "Heal" }, client.invites)
        assert.are.equal("H", client.ns.Filler.roleOf("Heal"))
        assert.are.equal("D", client.ns.Filler.roleOf("Dps A"))
        assert.is_true(client:logged("Nobody listed for: DPS, DPS"))
    end)

    it("invites the pick that had no place as soon as a held place frees", function()
        local world = World.new()
        local tank = world:addClient("Solo Tank", { level = 20 })
        world:list("Tank A", "T", 799, 20, 900)
        world:list("Tank B", "T", 799, 20, 800)
        world:list("Heal A", "H", 799, 20, 900)
        world:list("Heal B", "H", 799, 20, 800)
        world:list("Heal C", "H", 799, 20, 700)
        for i = 1, 6 do
            world:list("Dps " .. i, "D", 799, 20, 900 - i)
        end
        world:advance(30)
        tank.ns.charDb.wantsLead = true
        tank:slash("/dq join dps dm")
        world:advance(3)
        tank:system("Heal A declines your group invitation.")
        world:advance(4)
        local at = {}
        for t = 1, 100 do
            world:advance(1)
            for _, name in ipairs(tank.invites) do
                at[name] = at[name] or t
            end
        end
        assert.is_not_nil(at["Tank B"])
        assert.is_true(at["Dps 4"] - at["Tank B"] <= 3)
    end)

    it("says in the log why the players listed for an open role were not invited", function()
        local world = World.new()
        local client = world:addClient("Tanky Mctank", { level = 20 })
        world:list("High Heal", "H", 799, 40)
        world:list("Heal Too", "H", 799, 41)
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:slash("/dq fill")
        world:advance(2)
        assert.are.same({}, client.invites)
        assert.is_true(client:logged("Healer: 2 listed %(2 outside the dungeon's levels%)"))
    end)

    it("asks for another search when nobody fits, and searches only on clicks", function()
        local world = World.new()
        local client = world:addClient("Tanky Mctank", { level = 20 })
        world:advance(CONNECT)
        client:slash("/dq")
        local opened = client.searches
        client:click("CheckButton", "Tank")
        client:slash("/dq fill")
        world:advance(2)
        assert.is_true(client:logged("Nobody listed for: Healer, DPS, DPS, DPS"))
        world:list("Late Heal", "H", 799)
        world:advance(4)
        client:slash("/dq fill")
        world:advance(2)
        invitedOnly(client, { "Late Heal" })
        assert.are.equal(opened + 2, client.searches)
        assert.are.equal(0, client.blockedSearches)
        client:slash("/dq fill stop")
        assert.is_true(client:logged("Stopped filling"))
    end)

    it("waits for the server to apply a role instead of inviting a second healer", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Listed Heal", "H", 799, 20, 300)
        world:list("Spare Heal", "H", 799, 20, 200)
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        tank:slash("/dq fill")
        world:advance(2)
        invitedOnly(tank, { "Listed Heal" })
        tank.roleDelay = 1.5
        tank.roles["Listed Heal"] = "DAMAGER"
        tank:joins("Listed Heal")
        for _ = 1, 4 do
            tank:fire("GROUP_ROSTER_UPDATE")
        end
        world:advance(6)
        assert.are.equal("HEALER", tank.roles["Listed Heal"])
        for _, name in ipairs(tank.invites) do
            assert.are_not.equal("Spare Heal", name)
        end
    end)

    it("fills from the Group Finder while queued, reserving the invited roles", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        local other = world:addClient("Other Player", { level = 20 })
        world:list("Listed Heal", "H", 799, 20, 300)
        world:advance(CONNECT)
        tank:slash("/dq")
        tank:click("CheckButton", "Tank")
        tank:click("Button", "None")
        tank:click("CheckButton", "The Deadmines")
        tank:click("CheckButton", "Wailing Caverns")
        tank:click("Button", "FIND GROUP")
        local joinedAt = tank.ns.engine.myEntry.joinedAt
        tank:slash("/dq fill")
        world:advance(2)

        invitedOnly(tank, { "Listed Heal" })
        local seen = other.ns.engine.queue:get("Tanky Mctank")
        assert.are.equal("H", seen.reserved)
        assert.are.same({ "5" }, seen.dungeons)

        tank:joins("Listed Heal")
        world:advance(1)
        local entry = tank.ns.engine.myEntry
        assert.are.equal(joinedAt, entry.joinedAt)
        assert.are.equal(2, #entry.members)
        assert.are.equal("H", entry.members[2].roles)
        assert.are.equal("", entry.reserved)
    end)

    it("pauses while a queue proposal is open and stops when the queue fills the group", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        local others = {}
        for i, p in ipairs({ { "Heally Mcheal", "healer" }, { "Dps One", "dps" }, { "Dps Two", "dps" },
            { "Dps Three", "dps" } }) do
            others[i] = world:addClient(p[1], { level = 20 })
            others[i].role = p[2]
        end
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        tank:slash("/dq fill")
        world:advance(2)
        assert.are.same({}, tank.invites)

        for _, client in ipairs(others) do
            client:slash("/dq join " .. client.role .. " dm")
        end
        world:advance(Config.MATCH_INTERVAL + 2)
        assert.is_true(tank:proposalShown())
        world:list("Listed Dps", "D", 799)
        tank:slash("/dq fill")
        world:advance(2)
        assert.are.same({}, tank.invites)

        tank:acceptPopup()
        for _, client in ipairs(others) do
            client:acceptPopup()
        end
        world:advance(3)
        for _, name in ipairs(tank.invites) do
            assert.are_not.equal("Listed Dps", name)
        end
        assert.is_true(tank:logged("Group complete!"))
    end)

    it("lets addon players fill the rest and keeps inviting only for reserved roles", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        local dps = {}
        for i, name in ipairs({ "Dps One", "Dps Two", "Dps Three" }) do
            dps[i] = world:addClient(name, { level = 20 })
        end
        world:list("Listed Heal", "H", 799, 20, 300)
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        tank:slash("/dq fill")
        world:advance(2)
        invitedOnly(tank, { "Listed Heal" })
        for _, client in ipairs(dps) do
            client:slash("/dq join dps dm")
        end
        world:advance(Config.MATCH_INTERVAL + 2)

        assert.is_true(tank:proposalShown())
        assert.are.equal("H", tank:openPlaces())
        for _, client in ipairs({ tank, dps[1], dps[2], dps[3] }) do
            client:acceptPopup()
        end
        world:advance(3)
        invitedOnly(tank, { "Dps One", "Dps Two", "Dps Three" })
        local listed = 0
        for _, name in ipairs(tank.invites) do
            if name == "Listed Heal" then
                listed = listed + 1
            end
        end
        assert.are.equal(1, listed)
        tank:joins("Listed Heal")
        assert.is_true(tank:logged("Listed Heal joined as Healer"))
    end)
end)

describe("An invite WoW refuses as party full", function()
    it("does not whisper the same player 'Inviting you now' twice", function()
        local world = World.new()
        local tank = world:addClient("Solo Tank", { level = 20 })
        world:list("Dps 1", "D", 799, 20, 900)
        world:advance(30)
        tank.ns.charDb.wantsLead = true
        for i = 1, 4 do
            tank.heldInvites["Ghost " .. i] = world.time
        end
        tank:slash("/dq join tank dm")
        world:advance(135)
        local texts = {}
        for _, w in ipairs(tank.whispers) do
            if w.target == "Dps 1" then
                texts[#texts + 1] = w.text
            end
        end
        assert.are.equal(1, #texts)
        assert.is_true(#tank.refusedInvites + #tank.invites >= 2)
    end)
end)

describe("A queued player whose invites took every place", function()
    it("is back in the queue with the places the remaining invites hold when one declines", function()
        local world = World.new()
        local tank = world:addClient("Solo Tank", { level = 20 })
        for i, p in ipairs({ { "Heal", "H" }, { "Dps A", "D" }, { "Dps B", "D" }, { "Dps C", "D" } }) do
            world:list(p[1], p[2], 799, 20, 100 + i)
        end
        world:advance(30)
        tank.ns.charDb.wantsLead = true
        tank:slash("/dq join tank dm")
        world:advance(5)
        assert.are.equal(4, #tank.invites)
        assert.is_nil(tank.ns.engine.myEntry)
        tank:system(string.format(tank.env.ERR_DECLINE_GROUP_S, "Dps C"))
        world:advance(1)
        assert.is_not_nil(tank.ns.engine.myEntry)
        assert.are.equal("HDD", tank.ns.engine.myEntry.reserved)
        assert.is_true(tank:logged("A spot opened up again"))
        assert.is_false(tank:said("A spot opened up again"))
        assert.is_false(tank:said("filling the last spots"))
    end)
end)

describe("A group filled to five", function()
    it("is announced once, shown as complete, and offers to remove the own listing", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        leader.listed = true
        for i, p in ipairs({ { "Heal", "H" }, { "Dps A", "D" }, { "Dps B", "D" }, { "Dps C", "D" } }) do
            world:list(p[1], p[2], 799, 20, 100 + i)
        end
        world:advance(CONNECT)
        leader:slash("/dq")
        leader:click("CheckButton", "Tank")
        leader:click("Button", "None")
        leader:click("CheckButton", "The Deadmines")
        leader:slash("/dq fill")
        world:advance(2)
        for _, name in ipairs({ "Heal", "Dps A", "Dps B" }) do
            leader:joins(name)
        end
        world:advance(1)
        assert.are.equal(4, leader.ns.SeekStatus.current().found)
        leader:joins("Dps C")
        world:advance(1)
        assert.are.same({ "Group complete! The Deadmines" }, leader.notices)
        local said = {}
        for _, w in ipairs(leader.whispers) do
            if w.chatType == "PARTY" then
                said[#said + 1] = w.text
            end
        end
        assert.are.same({ "[Forever Groups] Group complete for The Deadmines! Meet at the entrance." }, said)
        assert.is_true(leader:logged("Said in party chat: %[Forever Groups%] Group complete"))
        assert.is_not_nil(leader:findText("^Your group$"))
        assert.is_not_nil(leader:findText("^5 of 5$"))
        for _, name in ipairs({ "You", "Heal", "Dps A", "Dps B", "Dps C" }) do
            assert.is_not_nil(leader:findName(name), name)
        end
        assert.is_nil(leader:findText("^open$"))
        assert.is_true(leader:said("still listed in WoW's Group Finder"))
        leader:click("Button", "Remove LFG listing")
        assert.is_false(leader.listed)
        world:advance(5)
        assert.are.equal(1, #leader.notices)

        world:list("Dps E", "D", 799, 20, 50)
        leader:leaves("Dps C")
        world:advance(1)
        leader:acceptStaticPopup()
        world:advance(3)
        assert.are.equal("Dps E", leader.invites[#leader.invites])
        leader:joins("Dps E")
        world:advance(2)
        assert.are.equal(2, #leader.notices)
        said = {}
        for _, w in ipairs(leader.whispers) do
            if w.chatType == "PARTY" and w.text:find("Meet at the entrance", 1, true) then
                said[#said + 1] = w.text
            end
        end
        assert.are.equal(1, #said)
    end)
end)

describe("A player who switches roles after joining", function()
    it("is set back to the role they were taken for, however often, until the leader changes it", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Listed Heal", "HD", 799, 20, 300)
        world:list("Dps A", "D", 799, 20, 200)
        world:list("Dps B", "D", 799, 20, 100)
        world:advance(CONNECT)
        leader:slash("/dq")
        leader:click("CheckButton", "Tank")
        leader:click("Button", "None")
        leader:click("CheckButton", "The Deadmines")
        leader:slash("/dq fill")
        world:advance(2)
        leader:joins("Listed Heal")
        world:advance(6)
        assert.are.equal("HEALER", leader.roles["Listed Heal"])
        for _ = 1, 4 do
            leader.roles["Listed Heal"] = "DAMAGER"
            leader:fire("ROLE_CHANGED_INFORM")
            world:advance(6)
            assert.are.equal("HEALER", leader.roles["Listed Heal"])
        end

        world:list("Second Heal", "H", 799, 20, 50)
        local unit = "party" .. #leader.party
        assert.are.equal("Listed Heal", leader.party[#leader.party])
        leader.env.UnitSetRole(unit, "DAMAGER")
        leader:fire("ROLE_CHANGED_INFORM")
        world:advance(6)
        assert.are.equal("DAMAGER", leader.roles["Listed Heal"])
        assert.are.equal("D", leader.ns.RoleSync.expected("Listed Heal"))
        assert.is_true(leader:logged("Roles changed; now looking for: Healer"))
        leader:slash("/dq fill")
        world:advance(2)
        invitedOnly(leader, { "Second Heal" })
        world:advance(10)
        assert.are.equal("DAMAGER", leader.roles["Listed Heal"])
    end)

    local function joinedHealer()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Listed Heal", "HD", 799, 20, 300)
        world:advance(CONNECT)
        leader:slash("/dq")
        leader:click("CheckButton", "Tank")
        leader:click("Button", "None")
        leader:click("CheckButton", "The Deadmines")
        leader:slash("/dq fill")
        world:advance(2)
        leader:joins("Listed Heal")
        world:advance(6)
        assert.are.equal("HEALER", leader.roles["Listed Heal"])
        return world, leader
    end

    it("takes the leader's change WoW reports, also when it came past UnitSetRole", function()
        local world, leader = joinedHealer()
        leader.roles["Listed Heal"] = "DAMAGER"
        leader:fire("ROLE_CHANGED_INFORM", "Listed", "Tanky", "HEALER", "DAMAGER")
        leader:fire("PLAYER_ROLES_ASSIGNED")
        world:advance(6)
        assert.are.equal("DAMAGER", leader.roles["Listed Heal"])
        assert.are.equal("D", leader.ns.RoleSync.expected("Listed Heal"))
    end)

    it("takes the leader's change WoW reports after setting it back, and not its own set-back", function()
        local world, leader = joinedHealer()
        leader.roles["Listed Heal"] = "DAMAGER"
        leader:fire("PLAYER_ROLES_ASSIGNED")
        assert.are.equal("HEALER", leader.roles["Listed Heal"])
        leader:fire("ROLE_CHANGED_INFORM", "Listed Heal", "Tanky Mctank", "HEALER", "DAMAGER")
        assert.are.equal("DAMAGER", leader.roles["Listed Heal"])
        leader:fire("ROLE_CHANGED_INFORM", "Listed Heal", "Tanky Mctank", "DAMAGER", "HEALER")
        world:advance(6)
        assert.are.equal("DAMAGER", leader.roles["Listed Heal"])
        assert.are.equal("D", leader.ns.RoleSync.expected("Listed Heal"))
    end)

    it("takes the leader's change to a role it set itself long before, when WoW never reported that set", function()
        local world, leader = joinedHealer()
        leader.roles["Listed Heal"] = "DAMAGER"
        leader:fire("PLAYER_ROLES_ASSIGNED")
        assert.are.equal("HEALER", leader.roles["Listed Heal"])
        world:advance(10)
        leader.roles["Listed Heal"] = "DAMAGER"
        leader:fire("ROLE_CHANGED_INFORM", "Listed Heal", "Tanky Mctank", "HEALER", "DAMAGER")
        world:advance(10)
        leader.roles["Listed Heal"] = "HEALER"
        leader:fire("ROLE_CHANGED_INFORM", "Listed Heal", "Tanky Mctank", "DAMAGER", "HEALER")
        leader:fire("PLAYER_ROLES_ASSIGNED")
        world:advance(6)
        assert.are.equal("H", leader.ns.RoleSync.expected("Listed Heal"))
        assert.are.equal("HEALER", leader.roles["Listed Heal"])
    end)

    it("still sets back a member who changes their own role", function()
        local world, leader = joinedHealer()
        leader.roles["Listed Heal"] = "DAMAGER"
        leader:fire("ROLE_CHANGED_INFORM", "Listed", "Listed", "HEALER", "DAMAGER")
        leader:fire("PLAYER_ROLES_ASSIGNED")
        world:advance(6)
        assert.are.equal("HEALER", leader.roles["Listed Heal"])
        assert.are.equal("H", leader.ns.RoleSync.expected("Listed Heal"))
    end)

    it("is kept when WoW does not take it, whatever role WoW shows", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Feral Heal", "H", 799, 20, 300)
        world:advance(CONNECT)
        leader:slash("/dq")
        leader:click("CheckButton", "Tank")
        leader:click("Button", "None")
        leader:click("CheckButton", "The Deadmines")
        leader:slash("/dq fill")
        world:advance(2)
        leader.rolesIgnored = { ["Feral Heal"] = true }
        leader.roles["Feral Heal"] = "DAMAGER"
        leader.env.UnitAffectingCombat = function()
            return false
        end
        leader:joins("Feral Heal")
        leader:fire("UI_ERROR_MESSAGE", 51, "You can't do that right now")
        leader:fire("CHAT_MSG_SYSTEM", "Feral Heal is busy", "")
        world:advance(10)
        leader:fire("UI_ERROR_MESSAGE", 51, "Too late to count")
        assert.are.equal("H", leader.ns.RoleSync.expected("Feral Heal"))
        assert.is_true(leader:logged("set role of Feral Heal to HEALER %(try 1%): ok %(WoW has DAMAGER; in combat no, "
            .. "online yes.*; you in combat no"))
        assert.is_true(leader:logged("after setting Feral Heal's role, WoW said: You can't do that right now"))
        assert.is_true(leader:logged("after setting Feral Heal's role, WoW said: Feral Heal is busy"))
        assert.is_false(leader:logged("Too late to count"))
        assert.is_true(leader:logged("WoW never took HEALER for Feral Heal in 3 tries %(WoW has DAMAGER; in combat no"))
        assert.is_true(leader:logged("keeping HEALER, the role they were taken for"))
    end)

    it("keeps a tank whom WoW shows as DPS a tank when a DPS leaves, and looks for a DPS", function()
        local world = World.new()
        local leader = world:addClient("Heally Mcheal", { level = 20 })
        world:list("Tank Pal", "T", 799, 20, 300)
        world:list("Dps A", "D", 799, 20, 200)
        world:list("Dps B", "D", 799, 20, 200)
        world:list("Dps C", "D", 799, 20, 200)
        world:advance(CONNECT)
        leader:slash("/dq")
        leader:click("CheckButton", "Healer")
        leader:click("Button", "None")
        leader:click("CheckButton", "The Deadmines")
        leader:slash("/dq fill")
        world:advance(2)
        leader.rolesIgnored = { ["Tank Pal"] = true }
        leader.roles["Tank Pal"] = "DAMAGER"
        for _, name in ipairs({ "Tank Pal", "Dps A", "Dps B", "Dps C" }) do
            leader:joins(name)
        end
        world:advance(60)
        assert.are.equal("T", leader.ns.RoleSync.expected("Tank Pal"))
        world:list("Tank X", "T", 799, 20, 50)
        leader:leaves("Dps C")
        world:advance(1)
        leader:acceptStaticPopup()
        world:advance(20)
        assert.are.equal("T", leader.ns.RoleSync.expected("Tank Pal"))
        assert.are.equal("D", leader.ns.GroupView.composition().open)
        for _, name in ipairs(leader.invites) do
            assert.are_not.equal("Tank X", name)
        end
        for _, set in ipairs(leader.roleSets) do
            assert.are_not.equal("Tank Pal=DAMAGER", set)
        end
    end)

    it("sets the role of a member who is fighting at once", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Feral Heal", "H", 799, 20, 300)
        world:advance(CONNECT)
        leader:slash("/dq")
        leader:click("CheckButton", "Tank")
        leader:click("Button", "None")
        leader:click("CheckButton", "The Deadmines")
        leader:slash("/dq fill")
        world:advance(2)
        leader.roles["Feral Heal"] = "DAMAGER"
        leader.env.UnitAffectingCombat = function(unit)
            return unit ~= "player"
        end
        leader:joins("Feral Heal")
        world:advance(1)
        assert.are.equal("HEALER", leader.roles["Feral Heal"])
    end)

    it("waits as long as the leader fights, takes nothing over meanwhile, and sets the role after", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Feral Heal", "H", 799, 20, 300)
        world:advance(CONNECT)
        leader:slash("/dq")
        leader:click("CheckButton", "Tank")
        leader:click("Button", "None")
        leader:click("CheckButton", "The Deadmines")
        leader:slash("/dq fill")
        world:advance(2)
        leader.roles["Feral Heal"] = "DAMAGER"
        leader.inCombat = true
        leader:joins("Feral Heal")
        world:advance(120)
        assert.are.equal("H", leader.ns.RoleSync.expected("Feral Heal"))
        assert.are.equal(0, #leader.roleSets)
        assert.is_true(leader:logged("roles wait until you are out of combat"))
        local shown
        for _, member in ipairs(leader.ns.GroupView.members()) do
            if member.name == "Feral Heal" then
                shown = member.role
            end
        end
        assert.are.equal("H", shown)

        leader.inCombat = false
        leader:fire("PLAYER_REGEN_ENABLED")
        assert.are.equal("HEALER", leader.roles["Feral Heal"])
    end)

    it("waits out a boss encounter's restriction too", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Feral Heal", "H", 799, 20, 300)
        world:advance(CONNECT)
        leader:slash("/dq")
        leader:click("CheckButton", "Tank")
        leader:click("Button", "None")
        leader:click("CheckButton", "The Deadmines")
        leader:slash("/dq fill")
        world:advance(2)
        leader.roles["Feral Heal"] = "DAMAGER"
        leader.restrictions[leader.env.Enum.AddOnRestrictionType.Encounter] = true
        leader:joins("Feral Heal")
        world:advance(30)
        assert.are.equal(0, #leader.roleSets)

        leader.restrictions = {}
        leader:fire("ADDON_RESTRICTION_STATE_CHANGED")
        assert.are.equal("HEALER", leader.roles["Feral Heal"])
    end)

    it("does not count a try WoW blocked, and tries again later", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Feral Heal", "H", 799, 20, 300)
        world:advance(CONNECT)
        leader:slash("/dq")
        leader:click("CheckButton", "Tank")
        leader:click("Button", "None")
        leader:click("CheckButton", "The Deadmines")
        leader:slash("/dq fill")
        world:advance(2)
        leader.roles["Feral Heal"] = "DAMAGER"
        leader.env.C_RestrictedActions = nil
        leader.restrictions = { [99] = true }
        leader:joins("Feral Heal")
        world:advance(10)
        assert.are.equal("H", leader.ns.RoleSync.expected("Feral Heal"))
        assert.is_true(leader:logged("WoW blocked setting Feral Heal's role to HEALER"))
        assert.is_false(leader:logged("set role of Feral Heal"))

        leader.restrictions = {}
        world:advance(20)
        assert.are.equal("HEALER", leader.roles["Feral Heal"])
    end)

    it("keeps the role when the group has no room for the one WoW gives, and tries again", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Feral Heal", "H", 799, 20, 300)
        world:list("Dps A", "D", 799, 20, 200)
        world:list("Dps B", "D", 799, 20, 200)
        world:list("Dps C", "D", 799, 20, 200)
        world:advance(CONNECT)
        leader:slash("/dq")
        leader:click("CheckButton", "Tank")
        leader:click("Button", "None")
        leader:click("CheckButton", "The Deadmines")
        leader:slash("/dq fill")
        world:advance(2)
        leader:joins("Dps A")
        leader:joins("Dps B")
        leader:joins("Dps C")
        world:advance(1)
        leader.rolesIgnored = { ["Feral Heal"] = true }
        leader.roles["Feral Heal"] = "DAMAGER"
        leader:joins("Feral Heal")
        world:advance(10)
        assert.are.equal("H", leader.ns.RoleSync.expected("Feral Heal"))
        assert.is_true(leader:logged("keeping HEALER, the role they were taken for"))

        leader.rolesIgnored = nil
        world:advance(20)
        assert.are.equal("HEALER", leader.roles["Feral Heal"])
        assert.are.equal("H", leader.ns.RoleSync.expected("Feral Heal"))
    end)

    it("counts a DPS role WoW reported as set while it keeps showing the spec's tank role", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Prot Dps", "D", 799, 20, 300)
        world:advance(CONNECT)
        leader:slash("/dq")
        leader:click("CheckButton", "Tank")
        leader:click("Button", "None")
        leader:click("CheckButton", "The Deadmines")
        leader:slash("/dq fill")
        world:advance(2)
        leader.specRoles = { ["Prot Dps"] = "TANK" }
        leader.roles["Prot Dps"] = "TANK"
        leader:joins("Prot Dps")
        world:advance(120)
        assert.are.equal("D", leader.ns.RoleSync.expected("Prot Dps"))
        local sets = 0
        for _, set in ipairs(leader.roleSets) do
            if set:find("^Prot Dps=") then
                sets = sets + 1
            end
        end
        assert.are.equal(1, sets)
        assert.is_true(leader:logged("WoW took DAMAGER for Prot Dps but shows TANK"))
        assert.is_false(leader:logged("WoW never took"))

        leader.roles["Prot Dps"] = "HEALER"
        leader:fire("ROLE_CHANGED_INFORM", "Prot", "Prot", "DAMAGER", "HEALER")
        world:advance(5)
        assert.are.equal("DAMAGER", leader.roles["Prot Dps"])
    end)

    it("is set back when WoW gives a role from the spec, also after their /reloads and twice in a row", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Feral Heal", "H", 799, 20, 300)
        world:list("Dps A", "D", 799, 20, 200)
        world:advance(CONNECT)
        leader:slash("/dq")
        leader:click("CheckButton", "Tank")
        leader:click("Button", "None")
        leader:click("CheckButton", "The Deadmines")
        leader:slash("/dq fill")
        world:advance(2)
        leader:joins("Feral Heal")
        world:advance(6)
        assert.are.equal("HEALER", leader.roles["Feral Heal"])
        for _ = 1, 4 do
            leader.roles["Feral Heal"] = "TANK"
            leader:fire("ROLE_CHANGED_INFORM")
            world:advance(6)
            assert.are.equal("HEALER", leader.roles["Feral Heal"])
        end
        assert.are.equal("H", leader.ns.RoleSync.expected("Feral Heal"))

        leader.roles["Feral Heal"] = "DAMAGER"
        leader:fire("ROLE_CHANGED_INFORM")
        world:advance(0.2)
        assert.are.equal("HEALER", leader.roles["Feral Heal"])
        leader.roles["Feral Heal"] = "TANK"
        leader:fire("ROLE_CHANGED_INFORM")
        world:advance(0.2)
        assert.are.equal("HEALER", leader.roles["Feral Heal"])
    end)

    it("keeps the agreed roles over a /reload while WoW reports no group for a moment", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Feral Heal", "H", 799, 20, 300)
        world:list("Dps A", "D", 799, 20, 200)
        world:advance(CONNECT)
        leader:slash("/dq")
        leader:click("CheckButton", "Tank")
        leader:click("Button", "None")
        leader:click("CheckButton", "The Deadmines")
        leader:slash("/dq fill")
        world:advance(2)
        leader:joins("Feral Heal")
        world:advance(6)
        local roles = leader.roles
        local saved = leader:logout()
        local again = world:addClient("Tanky Mctank", { level = 20, saved = saved, loading = true })
        again:fire("GROUP_ROSTER_UPDATE")
        again.party, again.isLeader, again.roles = { "Feral Heal" }, true, roles
        again:fire("PLAYER_ENTERING_WORLD")
        again:fire("GROUP_ROSTER_UPDATE")
        world:advance(2)
        assert.are.equal("H", again.ns.RoleSync.expected("Feral Heal"))
    end)

    it("pauses only when something keeps changing a role back, in a loop", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Feral Heal", "H", 799, 20, 300)
        world:list("Dps A", "D", 799, 20, 200)
        world:advance(CONNECT)
        leader:slash("/dq")
        leader:click("CheckButton", "Tank")
        leader:click("Button", "None")
        leader:click("CheckButton", "The Deadmines")
        leader:slash("/dq fill")
        world:advance(2)
        leader:joins("Feral Heal")
        world:advance(6)
        for _ = 1, 6 do
            leader.roles["Feral Heal"] = "TANK"
            leader:fire("ROLE_CHANGED_INFORM")
            world:advance(0.2)
            assert.are.equal("HEALER", leader.roles["Feral Heal"])
        end
        leader.roles["Feral Heal"] = "TANK"
        leader:fire("ROLE_CHANGED_INFORM")
        world:advance(0.2)
        assert.are.equal("TANK", leader.roles["Feral Heal"])
        assert.is_true(leader:logged("Feral Heal's role keeps changing; pausing %d+ s"))
        world:advance(11)
        assert.are.equal("HEALER", leader.roles["Feral Heal"])
    end)
end)

describe("A member's own role", function()
    it("keeps the roles /fg fill agreed for the party", function()
        local world = World.new()
        world:list("Listed Dps", "D", 799, 20, 300)
        local client = world:addClient("Lead Player", { level = 20, class = "WARRIOR" })
        world:advance(CONNECT)
        client.party = { "Flex Druid" }
        client.partyClasses["Flex Druid"] = "DRUID"
        client.isLeader = true
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(1)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:click("CheckButton", "The Deadmines")
        client:slash("/dq fill")
        world:advance(1)
        assert.is_true(client.ns.Filler.isActive())
        assert.are.equal("T", client.ns.RoleSync.expected("Lead Player"))
        assert.are.equal("H", client.ns.RoleSync.expected("Flex Druid"))
    end)

    it("follows what the party leader sets in WoW, not what their boss mod sets", function()
        local world = World.new()
        world:addClient("Tanky Mctank", { level = 20 }).isLeader = true
        local member = world:addClient("Heally Mcheal", { level = 20, class = "DRUID" })
        world:advance(CONNECT)
        member.party, member.isLeader = { "Tanky Mctank" }, false
        member.ns.charDb.lastRoles = "H"
        member.ns.GroupView.track("5")
        member.ns.RoleSync.expect("Heally Mcheal", "H")
        member:fire("GROUP_ROSTER_UPDATE")
        world:advance(2)
        assert.are.equal("HEALER", member.roles["Heally Mcheal"])
        member.roles["Heally Mcheal"] = "TANK"
        member:fire("ROLE_CHANGED_INFORM", "Heally", "Heally", "HEALER", "TANK")
        world:advance(1)
        assert.are.equal("HEALER", member.roles["Heally Mcheal"])
        member.roles["Heally Mcheal"] = "DAMAGER"
        member:fire("ROLE_CHANGED_INFORM", "Heally", "Tanky", "HEALER", "DAMAGER")
        world:advance(3)
        assert.are.equal("DAMAGER", member.roles["Heally Mcheal"])
        assert.are.equal("D", member.ns.RoleSync.expected("Heally Mcheal"))
    end)

    it("is not set from the ticked role in a raid", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20, class = "PALADIN" })
        world:advance(CONNECT)
        client.ns.charDb.lastRoles = "H"
        client.party, client.inRaid, client.isLeader = { "Raid Lead" }, true, false
        client.roles["Solo Player"] = "DAMAGER"
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(3)
        assert.are.equal("DAMAGER", client.roles["Solo Player"])
    end)

    it("follows the leader in a friend's party over the one role ticked", function()
        local world = World.new()
        world:addClient("Tanky Mctank", { level = 20 }).isLeader = true
        local member = world:addClient("Heally Mcheal", { level = 20, class = "DRUID" })
        world:advance(CONNECT)
        member.party, member.isLeader = { "Tanky Mctank" }, false
        member.ns.charDb.lastRoles = "H"
        member:fire("GROUP_ROSTER_UPDATE")
        world:advance(2)
        assert.are.equal("HEALER", member.roles["Heally Mcheal"])
        member.roles["Heally Mcheal"] = "TANK"
        member:fire("ROLE_CHANGED_INFORM", "Heally", "Tanky", "HEALER", "TANK")
        world:advance(3)
        member:fire("GROUP_ROSTER_UPDATE")
        world:advance(3)
        assert.are.equal("TANK", member.roles["Heally Mcheal"])
    end)

    local function friendsParty()
        local world = World.new()
        world:addClient("Tanky Mctank", { level = 20 }).isLeader = true
        local member = world:addClient("Heally Mcheal", { level = 20, class = "DRUID" })
        world:advance(CONNECT)
        member.party, member.isLeader = { "Tanky Mctank" }, false
        member.ns.charDb.lastRoles = "H"
        member:fire("GROUP_ROSTER_UPDATE")
        world:advance(2)
        assert.are.equal("HEALER", member.roles["Heally Mcheal"])
        return world, member
    end

    local function reload(world, member)
        local roles = member.roles
        local saved = member:logout()
        local again = world:addClient("Heally Mcheal", { level = 20, class = "DRUID", saved = saved,
            beforeLogin = function(c)
                c.party, c.isLeader = { "Tanky Mctank" }, false
                c.roles = roles
            end })
        again:fire("PLAYER_ENTERING_WORLD")
        again:fire("GROUP_ROSTER_UPDATE")
        world:advance(2)
        return again
    end

    it("moves with the tick in a friend's party also after a /reload", function()
        local world, member = friendsParty()
        local again = reload(world, member)
        assert.are.equal("HEALER", again.roles["Heally Mcheal"])
        again.ns.charDb.lastRoles = "D"
        again.ns.RoleSync.ticked()
        world:advance(3)
        assert.are.equal("DAMAGER", again.roles["Heally Mcheal"])
    end)

    it("is let go when a friend's party becomes a raid also after a /reload", function()
        local world, member = friendsParty()
        local again = reload(world, member)
        again.inRaid = true
        again:fire("GROUP_ROSTER_UPDATE")
        again.roles["Heally Mcheal"] = "DAMAGER"
        again:fire("ROLE_CHANGED_INFORM", "Heally", "Heally", "HEALER", "DAMAGER")
        world:advance(3)
        assert.are.equal("DAMAGER", again.roles["Heally Mcheal"])
    end)

    it("follows the leader when WoW tells the change before its role data shows it", function()
        local world, member = friendsParty()
        member:fire("ROLE_CHANGED_INFORM", "Heally", "Tanky", "HEALER", "DAMAGER")
        member.roles["Heally Mcheal"] = "DAMAGER"
        member:fire("PLAYER_ROLES_ASSIGNED")
        member:fire("GROUP_ROSTER_UPDATE")
        world:advance(3)
        assert.are.equal("DAMAGER", member.roles["Heally Mcheal"])
    end)

    it("follows the leader when WoW tells the change after its role data shows it", function()
        local world, member = friendsParty()
        member.roles["Heally Mcheal"] = "DAMAGER"
        member:fire("PLAYER_ROLES_ASSIGNED")
        member:fire("ROLE_CHANGED_INFORM", "Heally", "Tanky", "HEALER", "DAMAGER")
        world:advance(3)
        assert.are.equal("DAMAGER", member.roles["Heally Mcheal"])
    end)

    it("keeps a role agreed in a group formed later, whatever is ticked after", function()
        local world, member = friendsParty()
        member.ns.RoleSync.expect("Heally Mcheal", "D")
        member.ns.RoleSync.apply()
        world:advance(3)
        assert.are.equal("DAMAGER", member.roles["Heally Mcheal"])
        member.ns.charDb.lastRoles = "T"
        member.ns.RoleSync.ticked()
        world:advance(3)
        assert.are.equal("DAMAGER", member.roles["Heally Mcheal"])
    end)

    it("lets go of the ticked role when the party becomes a raid", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20, class = "PALADIN" })
        world:advance(CONNECT)
        client.ns.charDb.lastRoles = "H"
        client.party, client.isLeader = { "Raid Lead" }, false
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(2)
        assert.are.equal("HEALER", client.roles["Solo Player"])
        client.inRaid = true
        client:fire("GROUP_ROSTER_UPDATE")
        client.roles["Solo Player"] = "DAMAGER"
        client:fire("ROLE_CHANGED_INFORM", "Solo", "Solo", "HEALER", "DAMAGER")
        world:advance(3)
        assert.are.equal("DAMAGER", client.roles["Solo Player"])
    end)
end)

describe("A role change while an invitee is joining", function()
    it("does not count the joining invitee twice, so a decline is replaced at once", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Listed Heal", "H", 799, 20, 300)
        for _, name in ipairs({ "Dps A", "Dps B", "Dps C", "Dps D", "Dps E" }) do
            world:list(name, "D", 799, 20, 200)
        end
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        tank:slash("/dq fill")
        world:advance(2)
        assert.are.equal(4, #tank.invites)
        tank.party[#tank.party + 1] = tank.invites[1]
        tank.isLeader = true
        tank:fire("ROLE_CHANGED_INFORM")
        tank:fire("GROUP_ROSTER_UPDATE")
        tank:system(tank.invites[3] .. " declines your group invitation.")
        world:advance(2)
        assert.are.equal(5, #tank.invites)
    end)
end)

describe("The player's own role", function()
    local function healerLeader(ticks)
        local world = World.new()
        local leader = world:addClient("Heally Mcheal", { level = 20, class = "DRUID" })
        world:list("Listed Tank", "T", 799, 20, 300)
        world:advance(CONNECT)
        leader:slash("/dq")
        for _, role in ipairs(ticks) do
            leader:click("CheckButton", role)
        end
        leader:click("Button", "None")
        leader:click("CheckButton", "The Deadmines")
        leader:slash("/dq fill")
        world:advance(2)
        leader:joins("Listed Tank")
        world:advance(6)
        return world, leader
    end

    it("stays the one role the player chose, also when WoW sets another from the spec", function()
        local world, leader = healerLeader({ "Healer" })
        assert.are.equal("HEALER", leader.roles["Heally Mcheal"])
        leader.roles["Heally Mcheal"] = "TANK"
        leader:fire("ROLE_CHANGED_INFORM")
        world:advance(3)
        assert.are.equal("HEALER", leader.roles["Heally Mcheal"])
        assert.is_false(leader:logged("Roles changed"))
        leader.roles["Heally Mcheal"] = "TANK"
        leader:fire("ROLE_CHANGED_INFORM")
        world:advance(6)
        assert.are.equal("HEALER", leader.roles["Heally Mcheal"])
    end)

    it("is not set back in combat, when WoW would block it, but once the fight is over", function()
        local world, leader = healerLeader({ "Healer" })
        local sets = #leader.roleSets
        leader.inCombat = true
        leader.env.UnitSetRole("player", "TANK")
        assert.are.same({ "Heally Mcheal=TANK" }, { unpack(leader.roleSets, sets + 1) })
        leader.inCombat = false
        leader.roles["Heally Mcheal"] = "TANK"
        leader:fire("PLAYER_REGEN_ENABLED")
        world:advance(1)
        assert.are.equal("HEALER", leader.roles["Heally Mcheal"])
    end)

    it("is set back at once when another addon sets it from the spec", function()
        local world, leader = healerLeader({ "Healer" })
        local sets = #leader.roleSets
        leader.env.UnitSetRole("player", "TANK")
        assert.are.equal("HEALER", leader.roles["Heally Mcheal"])
        assert.are.same({ "Heally Mcheal=TANK", "Heally Mcheal=HEALER" }, { unpack(leader.roleSets, sets + 1) })
        world:advance(3)
        assert.are.equal("HEALER", leader.roles["Heally Mcheal"])
    end)

    it("keeps Deadly Boss Mods from setting it from the spec, and leaves DBM alone otherwise", function()
        local world = World.new()
        local client = world:addClient("Heally Mcheal", { level = 20, class = "DRUID", beforeLogin = function(c)
            c.env.DBM = { RoleCheck = function()
                c.env.UnitSetRole("player", "TANK")
            end }
        end })
        world:advance(CONNECT)
        client.party, client.isLeader = { "Some Tank" }, true
        client.env.DBM:RoleCheck(false)
        assert.are.equal("TANK", client.roles["Heally Mcheal"])

        client:slash("/dq")
        client:click("CheckButton", "Healer")
        client.roles["Heally Mcheal"] = "HEALER"
        client.ns.GroupView.track("5")
        client:fire("GROUP_ROSTER_UPDATE")
        local sets = #client.roleSets
        client.env.DBM:RoleCheck(false)
        assert.are.equal("HEALER", client.roles["Heally Mcheal"])
        assert.are.equal(sets, #client.roleSets)
    end)

    it("calls off the role check Deadly Boss Mods planned before the addon loaded", function()
        local world, leader = healerLeader({ "Healer" })
        local saved = leader:logout()
        local cancelled = {}
        local again = world:addClient("Heally Mcheal", { level = 20, class = "DRUID", saved = saved,
            beforeLogin = function(c)
                local dbm = {}
                function dbm.RoleCheck()
                    c.env.UnitSetRole("player", "TANK")
                end
                function dbm.Unschedule(_, f)
                    cancelled[#cancelled + 1] = f
                end
                c.env.DBM = dbm
            end })
        assert.are.equal(again.env.DBM.foreverGroupsRoleCheck, cancelled[1])
    end)

    it("may change between the roles the player chose", function()
        local world, leader = healerLeader({ "Healer", "DPS" })
        local mine = leader.roles["Heally Mcheal"]
        local other = mine == "HEALER" and "DAMAGER" or "HEALER"
        leader.roles["Heally Mcheal"] = other
        leader:fire("ROLE_CHANGED_INFORM")
        world:advance(3)
        assert.are.equal(other, leader.roles["Heally Mcheal"])
    end)

    it("is the ticked one in a group Forever Groups follows, also when nothing was agreed for it", function()
        local world = World.new()
        local client = world:addClient("Heally Mcheal", { level = 20, class = "DRUID" })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Healer")
        client.party, client.isLeader = { "Some Tank" }, true
        client.roles["Heally Mcheal"] = "TANK"
        client.ns.GroupView.track("5")
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(3)
        assert.are.equal("HEALER", client.roles["Heally Mcheal"])
    end)

    it("is left alone in a group Forever Groups does not follow while several roles are ticked", function()
        local world = World.new()
        local client = world:addClient("Heally Mcheal", { level = 20, class = "DRUID" })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Healer")
        if not client:find("CheckButton", "DPS").checked then
            client:click("CheckButton", "DPS")
        end
        client.party, client.isLeader = { "Some Tank" }, true
        client.roles["Heally Mcheal"] = "TANK"
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(3)
        assert.are.equal("TANK", client.roles["Heally Mcheal"])
    end)

    it("still holds after a /reload, without anything else happening in the group", function()
        local world, leader = healerLeader({ "Healer" })
        local saved = leader:logout()
        saved.charDb.roleSync = nil
        local again = world:addClient("Heally Mcheal", { level = 20, class = "DRUID", saved = saved })
        again.party, again.isLeader = { "Listed Tank" }, true
        again.roles["Heally Mcheal"] = "TANK"
        world:advance(CONNECT)
        assert.are.equal("HEALER", again.roles["Heally Mcheal"])
    end)
end)

describe("The group card's places", function()
    it("show every member in their own role, two tanks as two tanks, and what the group still lacks", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        world:advance(CONNECT)
        leader.party, leader.isLeader = { "Second Tank", "Some Dps" }, true
        leader.roles = { ["Tanky Mctank"] = "TANK", ["Second Tank"] = "TANK", ["Some Dps"] = "DAMAGER" }
        leader:fire("GROUP_ROSTER_UPDATE")
        local composition = leader.ns.GroupView.composition()
        local shown = {}
        for i, slot in ipairs(composition.slots) do
            shown[i] = slot.role .. "=" .. (slot.name or "open")
        end
        assert.are.same({ "T=Tanky Mctank", "T=Second Tank", "H=open", "D=Some Dps", "D=open" }, shown)
        assert.are.equal("HD", composition.open)
    end)

    it("keep the order tank, healer, DPS when only DPS are in the group yet", function()
        local world = World.new()
        local leader = world:addClient("Dps Leader", { level = 20 })
        world:advance(CONNECT)
        leader.party, leader.isLeader = { "Some Dps" }, true
        leader.roles = { ["Dps Leader"] = "DAMAGER", ["Some Dps"] = "DAMAGER" }
        leader:fire("GROUP_ROSTER_UPDATE")
        local shown = {}
        for i, slot in ipairs(leader.ns.GroupView.composition().slots) do
            shown[i] = slot.role .. "=" .. (slot.name or "open")
        end
        assert.are.same({ "T=open", "H=open", "D=Dps Leader", "D=Some Dps", "D=open" }, shown)
    end)

end)

describe("Filling with classes the group lacks first", function()
    local function listClass(world, name, roles, class, age)
        world:list(name, roles, 799, 20, age)
        world.listings[#world.listings].class = class
    end

    local function invited(client, name)
        for _, other in ipairs(client.invites) do
            if other == name then
                return true
            end
        end
        return false
    end

    it("holds a second of a class in one role and a third of a class for 5 minutes", function()
        local world = World.new()
        local client = world:addClient("Tanky Mctank", { level = 20, class = "PALADIN", classVariety = true })
        listClass(world, "Heal", "H", "PALADIN", 900)
        listClass(world, "Dps Pala", "D", "PALADIN", 800)
        listClass(world, "Dps War", "D", "WARRIOR", 700)
        listClass(world, "Dps War Two", "D", "WARRIOR", 600)
        listClass(world, "Dps Mage", "D", "MAGE", 100)
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:slash("/dq fill")
        world:advance(2)
        table.sort(client.invites)
        assert.are.same({ "Dps Mage", "Dps War", "Heal" }, client.invites)
        assert.is_true(client:logged("2 of a class your group has in that role or twice"))
        for name, class in pairs({ Heal = "PALADIN", ["Dps Mage"] = "MAGE", ["Dps War"] = "WARRIOR" }) do
            client.partyClasses[name] = class
            client:joins(name)
        end
        world:advance(270)
        assert.is_false(invited(client, "Dps Pala"))
        assert.is_false(invited(client, "Dps War Two"))
        world:advance(40)
        assert.is_true(invited(client, "Dps Pala"))
    end)

    local function twoPriests()
        local world = World.new()
        local client = world:addClient("Hunter Lead", { level = 20, class = "HUNTER", classVariety = true })
        world:advance(CONNECT)
        for _, name in ipairs({ "Dps Priest", "Dps Priest Two" }) do
            client.partyClasses[name], client.roles[name] = "PRIEST", "DAMAGER"
            client:joins(name)
        end
        client:slash("/dq")
        client:click("CheckButton", "DPS")
        return world, client
    end

    it("holds a listed tank or healer of a class the group has enough of for 1 minute only", function()
        local world, client = twoPriests()
        client:slash("/dq fill")
        listClass(world, "Heal Priest", "H", "PRIEST", 100)
        listClass(world, "Dps Priest Three", "D", "PRIEST", 100)
        world:advance(50)
        assert.is_false(invited(client, "Heal Priest"))
        assert.is_true(client:logged("Healer: 1 listed %(1 of a class your group has in that role or twice, "
            .. "for 59 s more%)"))
        world:advance(15)
        assert.is_true(invited(client, "Heal Priest"))
        assert.is_false(invited(client, "Dps Priest Three"))
    end)

    it("still takes a listed healer of another class first once that 1 minute is over", function()
        local world, client = twoPriests()
        client:slash("/dq fill")
        world:advance(65)
        listClass(world, "Heal Priest", "H", "PRIEST", 900)
        listClass(world, "Heal Druid", "H", "DRUID", 100)
        client:press("W")
        world:advance(3)
        client:press("W")
        world:advance(3)
        assert.is_true(invited(client, "Heal Druid"))
        assert.is_false(invited(client, "Heal Priest"))
    end)

    it("holds a whispering healer of a class the group has enough of for 1 minute only", function()
        local world, client = twoPriests()
        client:slash("/dq fill")
        world:advance(2)
        client:whisperFrom("Whisper Priest", "heal inv?", "PRIEST")
        world:advance(40)
        assert.is_false(invited(client, "Whisper Priest"))
        world:advance(20)
        assert.is_true(invited(client, "Whisper Priest"))
    end)

    it("logs the wait for a held class once, not again every second it counts down", function()
        local world = World.new()
        local client = world:addClient("Tanky Mctank", { level = 20, class = "PALADIN", classVariety = true })
        listClass(world, "Heal", "H", "PALADIN", 900)
        listClass(world, "Dps Pala", "D", "PALADIN", 800)
        listClass(world, "Dps War", "D", "WARRIOR", 700)
        listClass(world, "Dps War Two", "D", "WARRIOR", 600)
        listClass(world, "Dps Mage", "D", "MAGE", 100)
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:slash("/dq fill")
        world:advance(2)
        for name, class in pairs({ Heal = "PALADIN", ["Dps Mage"] = "MAGE", ["Dps War"] = "WARRIOR" }) do
            client.partyClasses[name] = class
            client:joins(name)
        end
        local function waits()
            local count = 0
            for _, line in ipairs(client.ns.db.log or {}) do
                if line:find("Nobody listed for", 1, true) then
                    count = count + 1
                end
            end
            return count
        end
        world:advance(5)
        local before = waits()
        world:advance(30)
        assert.are.equal(before, waits())
    end)

    it("counts the players a queue group brought who have not joined yet", function()
        local world = World.new()
        local tank = world:addClient("Tanky Mctank", { level = 20, class = "PALADIN", classVariety = true })
        local mage = world:addClient("Addon Mage", { level = 20, class = "MAGE", classVariety = true })
        listClass(world, "Gf Mage", "D", "MAGE", 900)
        listClass(world, "Gf Warrior", "D", "WARRIOR", 100)
        listClass(world, "Gf Rogue", "D", "ROGUE", 50)
        listClass(world, "Gf Priest", "H", "PRIEST", 900)
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        mage:slash("/dq join dps dm")
        world:advance(Config.PARTIAL_AFTER + 10)
        tank:acceptPopup()
        mage:acceptPopup()
        world:advance(3)
        assert.is_true(invited(tank, "Addon Mage"))
        assert.is_false(invited(tank, "Gf Mage"))
        assert.is_true(invited(tank, "Gf Rogue"))
        assert.is_true(invited(tank, "Gf Warrior"))
    end)

    it("holds a whisperer of a class the group has in that role until the 5 minutes are over", function()
        local world = World.new()
        local client = world:addClient("Tanky Mctank", { level = 20, class = "WARRIOR", classVariety = true })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:slash("/dq fill")
        world:advance(2)
        client:whisperFrom("Whisper War", "dps inv?", "WARRIOR")
        client:whisperFrom("Whisper Mage", "dps inv?", "MAGE")
        world:advance(2)
        client:whisperFrom("Whisper Mage Two", "dps inv?", "MAGE")
        world:advance(2)
        assert.is_true(invited(client, "Whisper War"))
        assert.is_true(invited(client, "Whisper Mage"))
        assert.is_false(invited(client, "Whisper Mage Two"))
        for name, class in pairs({ ["Whisper War"] = "WARRIOR", ["Whisper Mage"] = "MAGE" }) do
            client.partyClasses[name] = class
            client:joins(name)
        end
        world:advance(240)
        assert.is_false(invited(client, "Whisper Mage Two"))
        world:advance(60)
        assert.is_true(invited(client, "Whisper Mage Two"))
    end)

    it("after 5 minutes still invites another class first, without waiting for one", function()
        local world = World.new()
        local client = world:addClient("Tanky Mctank", { level = 20, class = "WARRIOR", classVariety = true })
        client.ns.db.noListing = true
        listClass(world, "Heal", "H", "PRIEST", 900)
        listClass(world, "Dps Mage", "D", "MAGE", 900)
        listClass(world, "Dps Hunter", "D", "HUNTER", 900)
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:slash("/dq fill")
        client.ns.Window.toggle()
        world:advance(2)
        for name, class in pairs({ Heal = "PRIEST", ["Dps Mage"] = "MAGE", ["Dps Hunter"] = "HUNTER" }) do
            client.partyClasses[name] = class
            client:joins(name)
        end
        world:advance(310)
        listClass(world, "Mage Two", "D", "MAGE", 900)
        listClass(world, "Rogue", "D", "ROGUE", 10)
        client:press("W")
        world:advance(2)
        assert.is_true(invited(client, "Rogue"))
        assert.is_false(invited(client, "Mage Two"))
        assert.is_true(client:logged("Passed over Mage Two %(Mage%) for a DPS place"))
    end)

    it("after 5 minutes invites a class the group has when no other is listed", function()
        local world = World.new()
        local client = world:addClient("Tanky Mctank", { level = 20, class = "WARRIOR", classVariety = true })
        client.ns.db.noListing = true
        listClass(world, "Heal", "H", "PRIEST", 900)
        listClass(world, "Dps Mage", "D", "MAGE", 900)
        listClass(world, "Dps Hunter", "D", "HUNTER", 900)
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:slash("/dq fill")
        client.ns.Window.toggle()
        world:advance(2)
        for name, class in pairs({ Heal = "PRIEST", ["Dps Mage"] = "MAGE", ["Dps Hunter"] = "HUNTER" }) do
            client.partyClasses[name] = class
            client:joins(name)
        end
        world:advance(310)
        listClass(world, "Mage Two", "D", "MAGE", 900)
        client:press("W")
        world:advance(2)
        assert.is_true(invited(client, "Mage Two"))
    end)

    it("invites the listed players closest to the group's level first", function()
        local world = World.new()
        local client = world:addClient("Tanky Mctank", { level = 20, class = "WARRIOR" })
        world:list("Heal", "H", 799, 20, 900)
        world:list("Low One", "D", 799, 17, 900)
        world:list("Low Two", "D", 799, 17, 890)
        world:list("Low Three", "D", 799, 17, 880)
        world:list("Close", "D", 799, 20, 10)
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:slash("/dq fill")
        world:advance(2)
        assert.is_true(invited(client, "Close"))
        assert.is_false(invited(client, "Low Three"))
    end)

    it("never holds back a replacement, nor with class choices", function()
        local world = World.new()
        local client = world:addClient("Tanky Mctank", { level = 20, class = "WARRIOR", classVariety = true })
        world:advance(CONNECT)
        local Filler = client.ns.Filler
        Filler.start({ dungeon = "5", missing = "D", members = {} })
        assert.are.equal(1, Filler.avoidClasses().WARRIOR.count)
        client.ns.db.noClassVariety = true
        assert.is_nil(Filler.avoidClasses())
        client.ns.db.noClassVariety = nil
        for place = 3, 5 do
            client.ns.PartyCompose.setClasses(place, { "MAGE" })
        end
        client.ns.charDb.wantsLead = true
        client.ns.PartyLevels.noteStart("dungeons")
        assert.is_nil(Filler.avoidClasses())
        Filler.stop(true)
        Filler.start({ dungeon = "5", missing = "D", members = {}, replacement = true })
        assert.is_nil(Filler.avoidClasses())
    end)

    local function replacing(world, listed)
        local client = world:addClient("Tanky Mctank", { level = 20, class = "WARRIOR", classVariety = true })
        client.ns.db.noListing = true
        listClass(world, "Heal", "H", "PRIEST", 900)
        listClass(world, "Dps Mage", "D", "MAGE", 900)
        listClass(world, "Dps Hunter", "D", "HUNTER", 900)
        listClass(world, "Dps Rogue", "D", "ROGUE", 900)
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:slash("/dq fill")
        world:advance(2)
        for name, class in pairs({ Heal = "PRIEST", ["Dps Mage"] = "MAGE", ["Dps Hunter"] = "HUNTER",
            ["Dps Rogue"] = "ROGUE" }) do
            client.partyClasses[name] = class
            client:joins(name)
        end
        world:advance(65)
        client:leaves("Dps Rogue")
        for _, entry in ipairs(listed) do
            listClass(world, entry[1], "D", entry[2], entry[3])
        end
        world:advance(1)
        client:click("Button", "FIND REPLACEMENT")
        world:advance(2)
        client:press("W")
        world:advance(5)
        return client
    end

    it("lets a replacement of another class go first, without waiting for one", function()
        local world = World.new()
        local client = replacing(world, { { "Mage Two", "MAGE", 900 }, { "Warlock", "WARLOCK", 10 } })
        assert.is_true(invited(client, "Warlock"))
        assert.is_false(invited(client, "Mage Two"))

        world = World.new()
        client = replacing(world, { { "Mage Two", "MAGE", 900 } })
        assert.is_true(invited(client, "Mage Two"))
    end)
end)

describe("A player who did not join", function()
    local function filling(world)
        local tank = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Good Heal", "H", 799, 20, 300)
        world:advance(30)
        tank:slash("/dq join tank dm")
        world:advance(5)
        return tank
    end

    local function invites(tank, name)
        local count = 0
        for _, other in ipairs(tank.invites) do
            count = count + (other == name and 1 or 0)
        end
        return count
    end

    local function relist(world, tank, name)
        world:advance(20)
        for _, listing in ipairs(world.listings) do
            if listing.leaderName == name then
                listing.age = 5
            end
        end
        tank:slash("/dq fill")
        world:advance(2)
    end

    local function shown(tank)
        tank.ns.QueueWindow.refresh()
        local window = tank:frame("ForeverGroupsQueueFrame")
        for _, widget in ipairs(tank.widgets) do
            if widget.kind == "FontString" and widget.text == "Good Heal" and widget.shown then
                local node, inside, visible = widget, false, true
                while node do
                    visible = visible and node.shown ~= false
                    inside = inside or node == window
                    node = node.parent
                end
                if inside and visible then
                    return true
                end
            end
        end
        return false
    end

    it("leaves Who is looking while passed over, and is back and invited again once listed again", function()
        local world = World.new()
        local tank = filling(world)
        tank:slash("/dq")
        tank.ns.db.queueFold = { players = false, groups = false }
        assert.are.equal(1, invites(tank, "Good Heal"))
        assert.is_true(shown(tank))
        tank:system("Good Heal is already in a group.")
        assert.is_false(shown(tank))
        tank:slash("/dq fill")
        world:advance(2)
        assert.are.equal(1, invites(tank, "Good Heal"))
        relist(world, tank, "Good Heal")
        assert.is_true(shown(tank))
        assert.are.equal(2, invites(tank, "Good Heal"))
        assert.is_true(tank:logged("Good Heal is looking again"))
    end)

    it("is back in Who is looking once a newer search still lists them, without being invited again", function()
        local world = World.new()
        local tank = filling(world)
        tank:slash("/dq")
        tank.ns.db.queueFold = { players = false, groups = false }
        tank:system("Good Heal is already in a group.")
        assert.is_false(shown(tank))
        world:advance(10)
        tank:slash("/dq fill")
        world:advance(2)
        assert.is_true(shown(tank))
        assert.are.equal(1, invites(tank, "Good Heal"))
    end)

    it("who started a group of their own shows as that group, and is not invited as a solo player", function()
        local world = World.new()
        local tank = filling(world)
        tank:slash("/dq")
        tank.ns.db.queueFold = { players = false, groups = false }
        tank:system("Good Heal is already in a group.")
        for _, listing in ipairs(world.listings) do
            if listing.leaderName == "Good Heal" then
                listing.numMembers, listing.remaining, listing.age = 2, { T = 1, H = 0, D = 2 }, 5
            end
        end
        world:advance(10)
        tank:slash("/dq fill")
        world:advance(2)
        tank.ns.QueueWindow.showTab("players")
        assert.is_false(shown(tank))
        tank.ns.QueueWindow.showTab("groups")
        assert.are.equal("+1", tank:findText("^Good Heal$").parent.extra.text.text)
        assert.are.equal(1, invites(tank, "Good Heal"))
    end)

    it("stays in Who is looking after declining; in a group, is left out until a newer search lists them", function()
        local world = World.new()
        local tank = filling(world)
        tank:slash("/dq")
        tank.ns.db.queueFold = { players = false, groups = false }
        tank:system("Good Heal declines your group invitation.")
        assert.is_true(shown(tank))
        relist(world, tank, "Good Heal")
        assert.are.equal(2, invites(tank, "Good Heal"))
        tank:system("Good Heal is already in a group.")
        assert.is_false(shown(tank))
        world:advance(360)
        assert.is_false(shown(tank))
        tank:slash("/dq fill")
        world:advance(2)
        assert.is_true(shown(tank))
        relist(world, tank, "Good Heal")
        assert.are.equal(3, invites(tank, "Good Heal"))
        tank:system("Good Heal is already in a group.")
        assert.is_false(shown(tank))
        tank:slash("/dq leave")
        world:advance(1)
        assert.is_true(shown(tank))
    end)

    it("shows in Who is looking who declined or did not answer, until a new group is built", function()
        local world = World.new()
        local tank = filling(world)
        tank:system("Good Heal declines your group invitation.")
        tank:slash("/dq")
        tank.ns.QueueWindow.showTab("players")
        tank.ns.Window.refresh()
        assert.is_not_nil(tank:findText("^Declined$"))
        local row = tank:findText("^Good Heal$").parent
        row.scripts.OnEnter(row)
        local tip = table.concat(tank.env.GameTooltip.lines, "\n")
        assert.is_truthy(tip:find("Declined your invite 0:0%d ago%."))
        assert.is_truthy(tip:find("Not invited again unless they list again or whisper you.", 1, true))
        tank:slash("/dq leave")
        world:advance(2)
        tank:slash("/dq join tank dm")
        world:advance(2)
        tank.ns.Window.refresh()
        assert.is_not_nil(tank:findText("^Good Heal$"))
        assert.is_nil(tank:findText("^Declined$"))

        world = World.new()
        tank = filling(world)
        world:advance(65)
        tank:slash("/dq")
        tank.ns.QueueWindow.showTab("players")
        tank.ns.Window.refresh()
        assert.is_not_nil(tank:findText("^No answer$"))
        assert.is_nil(tank:findText("^Declined$"))

        world = World.new()
        tank = filling(world)
        tank:system("Good Heal declines your group invitation.")
        relist(world, tank, "Good Heal")
        assert.are.equal(2, invites(tank, "Good Heal"))
        tank:slash("/dq")
        tank.ns.QueueWindow.showTab("players")
        tank.ns.Window.refresh()
        assert.is_not_nil(tank:findText("^Good Heal$"))
        assert.is_nil(tank:findText("^Declined$"))
    end)

    it("who declined is invited once more after listing again, not after a second no", function()
        local world = World.new()
        local tank = filling(world)
        tank:system("Good Heal declines your group invitation.")
        tank:slash("/dq fill")
        world:advance(2)
        assert.are.equal(1, invites(tank, "Good Heal"))
        relist(world, tank, "Good Heal")
        assert.are.equal(2, invites(tank, "Good Heal"))
        tank:system("Good Heal declines your group invitation.")
        relist(world, tank, "Good Heal")
        assert.are.equal(2, invites(tank, "Good Heal"))
    end)

    it("who did not answer is invited once more when still listed five minutes later", function()
        local world = World.new()
        local tank = filling(world)
        world:advance(65)
        assert.is_true(tank:logged("Good Heal did not answer"))
        tank:slash("/dq fill")
        world:advance(2)
        assert.are.equal(1, invites(tank, "Good Heal"))
        world:advance(300)
        tank:slash("/dq fill")
        world:advance(2)
        assert.are.equal(2, invites(tank, "Good Heal"))
        world:advance(65)
        world:advance(300)
        tank:slash("/dq fill")
        world:advance(2)
        assert.are.equal(2, invites(tank, "Good Heal"))
    end)
end)

describe("Players closer to the dungeon", function()
    local function zoneMap(client)
        client.ns.ZoneMap.setGraph({
            near = { [1] = { [2] = true }, [2] = { [1] = true, [3] = true }, [3] = { [2] = true, [4] = true },
                [4] = { [3] = true } },
            names = { Westfall = 1, Duskwood = 2, ["Redridge Mountains"] = 3, ["Swamp of Sorrows"] = 4, Durotar = 9 },
            starts = { ["5"] = { 1 } },
        })
    end

    local function listIn(world, name, roles, area, age)
        world:list(name, roles, 799, 20, age)
        world.listings[#world.listings].area = area
    end

    local function invited(client, name)
        for _, other in ipairs(client.invites) do
            if other == name then
                return true
            end
        end
        return false
    end

    it("invites the closest first and lets one further away wait 15 s a step for someone closer", function()
        local world = World.new()
        local tank = world:addClient("Solo Tank", { level = 20 })
        tank.ns.db.noListing = true
        zoneMap(tank)
        listIn(world, "Heal", "H", "Westfall", 300)
        listIn(world, "Near Dps", "D", "Duskwood", 10)
        listIn(world, "Mid Dps", "D", "Redridge Mountains", 600)
        listIn(world, "Far Dps", "D", "Swamp of Sorrows", 900)
        world:advance(30)
        tank:slash("/dq join tank dm")
        world:advance(3)
        assert.is_true(invited(tank, "Near Dps"))
        assert.is_false(invited(tank, "Mid Dps"))
        assert.is_false(invited(tank, "Far Dps"))
        assert.is_true(tank:logged("further from the dungeon, waiting a little for someone closer "
            .. "%[Redridge Mountains, 2 zones away, for %d+ s more%]"))
        assert.is_true(tank:logged("Invited Heal from the Group Finder as Healer "
            .. "%(Westfall, the dungeon's own zone%)%."))
        assert.is_true(tank:logged("Invited Near Dps from the Group Finder as DPS "
            .. "%(Duskwood, 1 zone from the dungeon%)%."))
        listIn(world, "Close Dps", "D", "Westfall", 1)
        world:advance(8)
        tank:press("W")
        world:advance(2)
        assert.is_true(invited(tank, "Close Dps"))
        assert.is_false(invited(tank, "Mid Dps"))
        world:advance(5)
        assert.is_true(invited(tank, "Mid Dps"))
        world:advance(40)
        assert.is_false(invited(tank, "Far Dps"))
    end)

    it("invites only players up to 1 zone away with Nearby only, however long it takes", function()
        local world = World.new()
        local tank = world:addClient("Solo Tank", { level = 20 })
        tank.ns.db.noListing = true
        tank.ns.charDb.wantsLead = true
        tank.ns.charDb.nearOnly = true
        zoneMap(tank)
        listIn(world, "Heal", "H", "Westfall", 300)
        listIn(world, "Near Dps", "D", "Duskwood", 10)
        listIn(world, "Mid Dps", "D", "Redridge Mountains", 600)
        listIn(world, "Away Dps", "D", "Durotar", 600)
        listIn(world, "Lost Dps", "D", nil, 600)
        world:advance(30)
        tank:slash("/dq join tank dm")
        world:advance(3)
        assert.is_true(invited(tank, "Heal"))
        assert.is_true(invited(tank, "Near Dps"))
        world:advance(300)
        tank:press("W")
        world:advance(2)
        assert.is_false(invited(tank, "Mid Dps"))
        assert.is_false(invited(tank, "Away Dps"))
        assert.is_false(invited(tank, "Lost Dps"))
        assert.is_true(tank:logged("3 further than 1 zone from the dungeon or zone not known %(Nearby "
            .. "only%)"))
        assert.is_nil(tank.ns.Filler.held()["Mid Dps"])
        local far = tank.ns.Filler.tooFarListed()
        assert.are.equal(2, far["Mid Dps"].steps)
        assert.is_not_nil(far["Away Dps"])
        assert.is_not_nil(far["Lost Dps"])

        tank.ns.charDb.nearOnly = nil
        world:advance(12)
        tank:press("W")
        world:advance(3)
        assert.is_true(invited(tank, "Mid Dps"))
    end)

    it("has Nearby only beside the level limit when leading, and shows who is too far", function()
        local world = World.new()
        local tank = world:addClient("Solo Tank", { level = 20 })
        tank.ns.db.noListing = true
        zoneMap(tank)
        listIn(world, "Heal", "H", "Westfall", 300)
        listIn(world, "Far Dps", "D", "Swamp of Sorrows", 900)
        world:advance(30)
        tank:slash("/dq")
        assert.is_nil(tank:findText("^Nearby only$"))
        tank:click("Button", "Lead")
        tank:click("CheckButton", "Nearby only")
        assert.is_true(tank.ns.charDb.nearOnly)
        tank:slash("/dq join tank dm")
        world:advance(3)
        assert.is_false(invited(tank, "Far Dps"))
        tank.ns.QueueWindow.showTab("players")
        tank.ns.Window.refresh()
        assert.is_not_nil(tank:findText("^Too far$"))
        assert.is_nil(tank:findText("^Far · "))
        assert.is_nil(tank:findText("far away\ninviting in"))
        local row = tank:findText("^Far Dps$").parent
        row.scripts.OnEnter(row)
        local tip = table.concat(tank.env.GameTooltip.lines, "\n")
        assert.is_truthy(tip:find("More than 1 zone from The Deadmines, or the zone isn't known: not invited", 1, true))
    end)

    it("leaves Nearby only out when joining a group", function()
        local world = World.new()
        local tank = world:addClient("Solo Tank", { level = 20 })
        tank.ns.db.noListing = true
        tank.ns.charDb.nearOnly = true
        zoneMap(tank)
        listIn(world, "Heal", "H", "Westfall", 300)
        listIn(world, "Far Dps", "D", "Swamp of Sorrows", 900)
        world:advance(30)
        tank:slash("/dq join tank dm")
        world:advance(3)
        assert.is_nil(tank.ns.Filler.tooFarListed()["Far Dps"])
        assert.is_not_nil(tank.ns.Filler.held()["Far Dps"])
    end)

    it("shows who waits for being far away, on the open places and in Who is looking", function()
        local world = World.new()
        local tank = world:addClient("Solo Tank", { level = 20 })
        tank.ns.db.noListing = true
        zoneMap(tank)
        listIn(world, "Heal", "H", "Westfall", 300)
        listIn(world, "Far Dps", "D", "Swamp of Sorrows", 900)
        world:advance(30)
        tank:slash("/dq join tank dm")
        world:advance(3)
        assert.is_false(invited(tank, "Far Dps"))
        local held = tank.ns.Filler.held()["Far Dps"]
        assert.are.equal("D", held.role)
        assert.are.equal(3, held.steps)
        assert.is_true(held.left > 0)
        tank:slash("/dq")
        tank.ns.QueueWindow.showTab("players")
        tank.ns.Window.refresh()
        assert.is_not_nil(tank:findText("^Far · 0:%d%d$"))
        assert.is_not_nil(tank:findText("^1 fits, far away\ninviting in 0:%d%d$"))
        local row = tank:findText("^Far Dps$").parent
        row.scripts.OnEnter(row)
        local tip = table.concat(tank.env.GameTooltip.lines, "\n")
        assert.is_truthy(tip:find("3 zones from The Deadmines: Forever Groups waits", 1, true))
        world:advance(40)
        assert.is_true(invited(tank, "Far Dps"))
        tank.ns.Window.refresh()
        assert.is_nil(tank:findText("^Far · "))
    end)

    it("shows in Who is looking how far each player and group leader is from the ticked dungeon", function()
        local world = World.new()
        local client = world:addClient("Some Player", { level = 20 })
        zoneMap(client)
        listIn(world, "Here Heal", "H", "Westfall", 300)
        listIn(world, "Near Dps", "D", "Duskwood", 300)
        listIn(world, "Far Dps", "D", "Swamp of Sorrows", 300)
        listIn(world, "Away Dps", "D", "Durotar", 300)
        listIn(world, "Lost Dps", "D", "Nowhere", 300)
        world:listGroup("Near Lead", 799, { T = 0, H = 1, D = 1 }, 300)
        world.listings[#world.listings].area = "Duskwood"
        world:advance(30)
        client.ns.charDb.lastDungeons = { ["5"] = true }
        client:slash("/dq")
        world:advance(3)
        client.ns.QueueWindow.showTab("players")
        client.ns.Window.refresh()
        local here = client:findText("^Here Heal$").parent
        assert.is_true(here.whereDot.shown)
        assert.is_false(here.where.shown)
        assert.is_not_nil(client:findText("^1$"))
        assert.is_not_nil(client:findText("^3$"))
        assert.is_not_nil(client:findText("^far$"))
        local lost = client:findText("^Lost Dps$").parent
        assert.is_false(lost.where.shown)
        local row = client:findText("^Near Dps$").parent
        row.scripts.OnEnter(row)
        local tip = table.concat(client.env.GameTooltip.lines, "\n")
        assert.is_truthy(tip:find("Duskwood · 1 zone from The Deadmines", 1, true))
        client.ns.QueueWindow.showTab("groups")
        client.ns.Window.refresh()
        local card = client:findText("^Near Lead$").parent
        assert.are.equal("Duskwood", card.where.text)
        assert.is_true(card.where.shown)
        card.scripts.OnEnter(card)
        tip = table.concat(client.env.GameTooltip.lines, "\n")
        assert.is_truthy(tip:find("Duskwood · 1 zone from The Deadmines", 1, true))
    end)

    it("shows how far a Forever Groups player in the queue is, by the zone they send", function()
        local world = World.new()
        local client = world:addClient("Some Player", { level = 20 })
        local queued = world:addClient("Queued Dps", { level = 20 })
        zoneMap(client)
        zoneMap(queued)
        world:advance(30)
        queued.ns.engine:setZone(3)
        queued:slash("/dq join dps dm")
        world:advance(3)
        client.ns.charDb.lastDungeons = { ["5"] = true }
        client:slash("/dq")
        world:advance(3)
        client.ns.QueueWindow.showTab("players")
        client.ns.Window.refresh()
        local row = client:findText("^Queued Dps$").parent
        assert.are.equal("2", row.where.text)
        row.scripts.OnEnter(row)
        local tip = table.concat(client.env.GameTooltip.lines, "\n")
        assert.is_truthy(tip:find("Redridge Mountains · 2 zones from The Deadmines", 1, true))
    end)

    it("invites a player further away once nobody closer came, and one on another continent last", function()
        local world = World.new()
        local tank = world:addClient("Solo Tank", { level = 20 })
        zoneMap(tank)
        listIn(world, "Heal", "H", "Westfall", 300)
        listIn(world, "Far Dps", "D", "Swamp of Sorrows", 900)
        listIn(world, "Away Dps", "D", "Orgrimmar", 900)
        world:advance(30)
        tank:slash("/dq join tank dm")
        world:advance(25)
        assert.is_false(invited(tank, "Far Dps"))
        world:advance(10)
        assert.is_true(invited(tank, "Far Dps"))
        assert.is_false(invited(tank, "Away Dps"))
        world:advance(15)
        assert.is_true(invited(tank, "Away Dps"))
    end)

    it("invites a far player who lists late at once when the search already ran longer than their wait", function()
        local world = World.new()
        local tank = world:addClient("Solo Tank", { level = 20 })
        tank.ns.db.noListing = true
        zoneMap(tank)
        listIn(world, "Heal", "H", "Westfall", 300)
        world:advance(30)
        tank:slash("/dq join tank dm")
        world:advance(40)
        listIn(world, "Far Dps", "D", "Swamp of Sorrows", 1)
        world:advance(8)
        tank:press("W")
        world:advance(2)
        assert.is_true(invited(tank, "Far Dps"))
    end)

    it("holds nobody back when the zones are not known", function()
        local world = World.new()
        local tank = world:addClient("Solo Tank", { level = 20 })
        tank.ns.ZoneMap.setGraph(nil)
        listIn(world, "Heal", "H", "Westfall", 300)
        listIn(world, "Far Dps", "D", "Swamp of Sorrows", 900)
        world:advance(30)
        tank:slash("/dq join tank dm")
        world:advance(3)
        assert.is_true(invited(tank, "Far Dps"))
    end)

    it("counts a listed group as far away as its furthest member", function()
        local world = World.new()
        local dps = world:addClient("Solo Dps", { level = 20 })
        zoneMap(dps)
        local steps = dps.ns.Apply.groupSteps({ memberInfo = { { area = "Westfall" }, { area = "Swamp of Sorrows" },
            { area = nil } } }, "5")
        assert.are.equal(3, steps)
        assert.are.equal(1, dps.ns.Apply.groupSteps({ area = "Duskwood" }, "5"))
        assert.are.equal(1, dps.ns.Apply.groupSteps({ area = "Duskwood", memberInfo = {} }, "5"))
        assert.are.equal(4, dps.ns.Apply.groupSteps({ area = "Orgrimmar" }, "5"))
        assert.is_nil(dps.ns.Apply.groupSteps({}, "5"))
    end)

    local function askedLeaders(client)
        local asked = {}
        for _, w in ipairs(client.whispers) do
            if w.text:find("could you invite me") then
                asked[#asked + 1] = w.target
            end
        end
        return asked
    end

    it("asks the listed group closest to the dungeon first when joining one", function()
        local world = World.new()
        local dps = world:addClient("Solo Dps", { level = 20 })
        zoneMap(dps)
        world:listGroup("Far Lead", 799, { T = 0, H = 1, D = 1 }, 300)
        world.listings[#world.listings].area = "Swamp of Sorrows"
        world:listGroup("Near Lead", 799, { T = 0, H = 1, D = 1 }, 300)
        world.listings[#world.listings].area = "Westfall"
        world:advance(30)
        dps:slash("/dq join dps dm")
        world:advance(3)
        assert.are.same({ "Near Lead" }, askedLeaders(dps))
    end)

    it("asks a group the player completes before a closer one that would still miss a healer", function()
        local world = World.new()
        local dps = world:addClient("Solo Dps", { level = 20 })
        zoneMap(dps)
        world:listGroup("Far Lead", 799, { T = 0, H = 0, D = 1 }, 300)
        world.listings[#world.listings].area = "Swamp of Sorrows"
        world:listGroup("Near Lead", 799, { T = 0, H = 1, D = 1 }, 300)
        world.listings[#world.listings].area = "Westfall"
        world:advance(30)
        dps:slash("/dq join dps dm")
        world:advance(3)
        assert.are.same({ "Far Lead" }, askedLeaders(dps))
    end)

    describe("choosing between dungeons", function()
        local function twoDungeons(client)
            client.ns.ZoneMap.setGraph({
                near = { [1] = { [2] = true }, [2] = { [1] = true, [3] = true }, [3] = { [2] = true, [4] = true },
                    [4] = { [3] = true } },
                names = { Westfall = 1, Duskwood = 2, ["Redridge Mountains"] = 3, ["Swamp of Sorrows"] = 4 },
                starts = { ["5"] = { 1 }, ["6"] = { 4 } },
            })
            for zone = 1, 4 do
                client.mapInfo[zone] = { mapType = 3 }
            end
        end

        local function listFor(world, activity, prefix, area)
            for _, entry in ipairs({ { "Heal", "H" }, { "Dps A", "D" }, { "Dps B", "D" }, { "Dps C", "D" } }) do
                world:list(prefix .. " " .. entry[1], entry[2], activity, 20, 300)
                world.listings[#world.listings].area = area
            end
        end

        it("goes to the dungeon closest to the player when both fill alike", function()
            local world = World.new()
            local tank = world:addClient("Solo Tank", { level = 24 })
            tank.ns.db.noListing = true
            twoDungeons(tank)
            listFor(world, 799, "DM", "Westfall")
            listFor(world, 800, "SFK", "Swamp of Sorrows")
            tank.positions.player = { 4, 0.5, 0.5 }
            world:advance(30)
            tank:slash("/dq join tank dm, sfk")
            world:advance(3)
            assert.are.equal("6", tank.ns.Filler.dungeon())
            assert.is_true(tank:logged("Chose Shadowfang Keep: 4 of 4 places filled now, the furthest player 0 zones "
                .. "away, levels 4.2 from its middle."))
        end)

        it("asks the listed group whose dungeon is closest to the player when joining", function()
            local world = World.new()
            local dps = world:addClient("Solo Dps", { level = 20 })
            twoDungeons(dps)
            world:listGroup("Deadmines Lead", 799, { T = 0, H = 0, D = 1 }, 300)
            world.listings[#world.listings].area = "Westfall"
            world:listGroup("Keep Lead", 800, { T = 0, H = 0, D = 1 }, 300)
            world.listings[#world.listings].area = "Swamp of Sorrows"
            dps.positions.player = { 4, 0.5, 0.5 }
            world:advance(30)
            dps:slash("/dq join dps dm, sfk")
            world:advance(3)
            assert.are.same({ "Keep Lead" }, askedLeaders(dps))
        end)

        it("leaves the player's zone out while WoW keeps their map secret", function()
            local world = World.new()
            local tank = world:addClient("Solo Tank", { level = 20 })
            twoDungeons(tank)
            world:advance(30)
            tank.positions.player = { World.SECRET, 0.5, 0.5 }
            assert.is_nil(tank.ns.ZoneMap.myZone())
            tank.positions.party1 = { World.SECRET, 0.5, 0.5 }
            assert.is_nil(tank.ns.ZoneMap.unitZone("party1"))
        end)

        it("counts where the party members are", function()
            local world = World.new()
            local tank = world:addClient("Party Tank", { level = 20 })
            tank.ns.db.noListing = true
            tank.party, tank.isLeader = { "Friend Dps" }, true
            tank.partyLevels = { ["Friend Dps"] = 28 }
            twoDungeons(tank)
            listFor(world, 799, "DM", "Westfall")
            listFor(world, 800, "SFK", "Swamp of Sorrows")
            tank.positions.player = { 2, 0.5, 0.5 }
            tank.positions.party1 = { 4, 0.5, 0.5 }
            world:advance(30)
            tank:slash("/dq")
            tank:click("CheckButton", "Tank")
            tank:click("Button", "CREATE GROUP")
            world:advance(3)
            assert.are.equal("6", tank.ns.Filler.dungeon())
            assert.is_true(tank:logged("Chose Shadowfang Keep: 3 of 3 places filled now, the furthest player 2 zones "
                .. "away, levels 4.6 from its middle."))
        end)
    end)
end)
