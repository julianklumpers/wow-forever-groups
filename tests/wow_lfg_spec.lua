local World = require("tests.helpers.wowmock")

local CONNECT = 30

local function setup()
    local world = World.new()
    local solo = world:addClient("Solo Dps", { level = 20 })
    world:advance(CONNECT)
    return world, solo
end

local function asked(client)
    local names = {}
    for _, w in ipairs(client.whispers) do
        if w.text:find("could you invite me") then
            names[#names + 1] = w.target
        end
    end
    return names
end

describe("asking groups in WoW's Group Finder to invite you", function()
    it("whispers the leader of a listed group that needs your role, without a key press", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 0, H = 1, D = 1 })
        solo:slash("/dq join dps dm")
        world:advance(2)
        assert.are.same({ "Group Lead" }, asked(solo))
        assert.is_truthy(solo.whispers[1].text:find("Level 20 DPS here, could you invite me for The Deadmines"))
        world:advance(30)
        assert.is_false(solo.ns.Filler.isActive())
        assert.are.same({}, solo.invites)
        assert.is_nil(solo:findText("Asking groups"))
        assert.is_false(solo:said("Asked Group Lead"))
        assert.is_true(solo:logged("Asked Group Lead to invite you"))
        assert.is_true(solo:logged("Whispered Group Lead: .*could you invite me for The Deadmines"))
        assert.is_true(solo:logged("No invite or answer from Group Lead within 20 s; asking another group%."))
        solo:slash("/dq debug on")
        world:advance(1)
        assert.is_nil(solo:findText("asked"))
    end)

    it("keeps an asked leader's answers out of the chat and answers their question unseen", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 0, H = 1, D = 1 })
        solo:slash("/dq join dps dm")
        world:advance(2)
        solo:whisperFrom("Group Lead", "what spec?")
        local answer = solo.whispers[#solo.whispers]
        assert.are.equal("Group Lead", answer.target)
        assert.is_truthy(answer.text:find("^Level 20.-, DPS%."))
        assert.is_true(answer.hidden)
        solo:whisperFrom("Group Lead", "sure, inv")
        solo:whisperFrom("A Friend", "hey, want to quest?")
        assert.is_true(solo.incoming[1].hidden)
        assert.is_true(solo.incoming[2].hidden)
        assert.is_false(solo.incoming[3].hidden)
        assert.is_false(solo:said("Group Lead"))
        assert.is_true(solo:logged('Group Lead answered: "sure, inv" %(yes%)'))
        solo:slash("/dq debug on")
        solo:whisperFrom("Group Lead", "sec")
        assert.is_false(solo.incoming[4].hidden)
    end)

    it("shows the whispers of an asked leader again once you are in their group", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 0, H = 1, D = 1 })
        solo:slash("/dq join dps dm")
        world:advance(2)
        solo:invitedBy("Group Lead")
        world:advance(2)
        solo:whisperFrom("Group Lead", "come to the entrance")
        assert.is_false(solo.incoming[#solo.incoming].hidden)
    end)

    it("leaves the copy of its own whispers out of the player's chat, unless switched off", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 0, H = 1, D = 1 })
        world:listGroup("Other Lead", 799, { T = 0, H = 1, D = 1 })
        solo:slash("/dq join dps dm")
        world:advance(2)
        assert.is_true(solo.whispers[1].hidden)
        solo.ns.db.showSentWhispers = true
        solo:whisperFrom(solo.whispers[1].target, "sorry, full")
        world:advance(3)
        assert.are.equal(2, #solo.whispers)
        assert.is_false(solo.whispers[2].hidden)
    end)

    it("asks no groups when the player would like to lead, and builds the group instead", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 0, H = 1, D = 1 })
        world:list("Listed Tank", "T", 799, 20)
        solo:slash("/dq")
        solo:click("Button", "Lead")
        assert.is_true(solo.ns.charDb.wantsLead)
        solo:slash("/dq join dps dm")
        assert.is_true(solo.ns.engine.myEntry.lead)
        world:advance(5)
        assert.are.same({}, asked(solo))
        assert.is_true(solo.ns.Filler.isActive())
        assert.are.same({ "Listed Tank" }, solo.invites)
    end)

    it("asks one group at a time, the nearest to full first, the next after 20 seconds without an invite", function()
        local world, solo = setup()
        world:listGroup("Four Of Five", 799, { T = 0, H = 0, D = 1 })
        world:listGroup("Two Of Five", 799, { T = 1, H = 1, D = 1 })
        world:listGroup("Three Of Five", 799, { T = 0, H = 1, D = 1 })
        world:listGroup("Also Two", 799, { T = 1, H = 1, D = 1 })
        solo:slash("/dq join dps dm")
        world:advance(1)
        assert.are.same({ "Four Of Five" }, asked(solo))
        world:advance(15)
        assert.are.same({ "Four Of Five" }, asked(solo))
        world:advance(6)
        assert.are.same({ "Four Of Five", "Three Of Five" }, asked(solo))
        world:advance(20)
        assert.are.same(3, #asked(solo))
    end)

    it("asks the next group at once when the leader whispers no", function()
        local world, solo = setup()
        world:listGroup("Four Of Five", 799, { T = 0, H = 0, D = 1 })
        world:listGroup("Three Of Five", 799, { T = 0, H = 1, D = 1 })
        solo:slash("/dq join dps dm")
        world:advance(1)
        assert.are.same({ "Four Of Five" }, asked(solo))
        solo:whisperFrom("Four Of Five", "sorry, full")
        world:advance(3)
        assert.are.same({ "Four Of Five", "Three Of Five" }, asked(solo))
    end)

    it("builds its own group at once when the only group's leader says no, also with a realm on the name", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 0, H = 1, D = 1 })
        world:list("Listed Heal", "H", 799, 20, 300)
        solo:slash("/dq join dps dm")
        world:advance(2)
        assert.are.same({ "Group Lead" }, asked(solo))
        solo:whisperFrom("Group Lead-Realm", "sorry, full")
        world:advance(4)
        assert.is_true(solo.ns.Filler.isActive())
    end)

    it("keeps waiting for an asked group whose listing can't be read for a moment", function()
        local world, solo = setup()
        world:listGroup("Four Of Five", 799, { T = 0, H = 0, D = 1 })
        world:listGroup("Three Of Five", 799, { T = 0, H = 1, D = 1 })
        solo:slash("/dq join dps dm")
        world:advance(1)
        world.listings[1].leaderName = nil
        world:advance(10)
        solo:press("W")
        world:advance(3)
        assert.are.same({ "Four Of Five" }, asked(solo))
    end)

    it("waits for a leader who whispers yes, also past the time to build a group", function()
        local world, solo = setup()
        world:listGroup("Four Of Five", 799, { T = 0, H = 0, D = 1 })
        world:listGroup("Three Of Five", 799, { T = 0, H = 1, D = 1 })
        world:list("Listed Tank", "T", 799, 20)
        solo:slash("/dq join dps dm")
        world:advance(1)
        world:advance(110)
        solo:whisperFrom("Three Of Five", "sure, sec")
        world:advance(15)
        assert.are.same({ "Four Of Five", "Three Of Five" }, asked(solo))
        assert.is_false(solo.ns.Filler.isActive())
        world:advance(20)
        assert.is_true(solo.ns.Filler.isActive())
    end)

    it("asks the next group once the asked one is no longer listed", function()
        local world, solo = setup()
        world:listGroup("Four Of Five", 799, { T = 0, H = 0, D = 1 })
        world:listGroup("Three Of Five", 799, { T = 0, H = 1, D = 1 })
        solo:slash("/dq join dps dm")
        world:advance(1)
        assert.are.same({ "Four Of Five" }, asked(solo))
        world.listings[1].isDelisted = true
        world:advance(10)
        solo:press("W")
        world:advance(3)
        assert.are.same({ "Four Of Five", "Three Of Five" }, asked(solo))
    end)

    it("skips groups that do not need your role and builds a group right away", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 1, H = 0, D = 0 })
        world:list("Listed Heal", "H", 799, 20, 300)
        solo:slash("/dq join dps dm")
        world:advance(3)
        assert.are.same({}, asked(solo))
        assert.is_true(solo.ns.Filler.isActive())
        assert.are.same({ "Listed Heal" }, solo.invites)
    end)

    it("leaves the queue when you join the group that invited you", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 0, H = 0, D = 2 })
        solo:slash("/dq join dps dm")
        world:advance(50)

        solo.ns.db.noAutoAcceptAsked = true
        solo:invitedBy("Group Lead")
        assert.is_truthy(solo.ns.Status.current().text:find("Accept the invite from Group Lead", 1, true))
        world:advance(20)
        assert.is_false(solo.ns.Filler.isActive())

        solo:joinGroupOf("Group Lead")
        world:advance(2)
        assert.is_nil(solo.ns.engine.myEntry)
        assert.is_false(solo.ns.Filler.isActive())
        assert.are.same({}, solo.invites)
        assert.is_true(solo.ns.GroupView.isTracking())

        solo.listed = true
        solo.ns.Window.show()
        solo.ns.Window.refresh()
        assert.is_nil(solo:find("Button", "Remove LFG listing"))
    end)

    it("ignores invites from players it did not ask", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 0, H = 0, D = 2 })
        solo:slash("/dq join dps dm")
        world:advance(2)
        solo:invitedBy("Someone Else")
        assert.is_nil(solo:findText("Accept the invite from"))
        assert.is_nil(solo.acceptedFrom)
    end)

    it("joins the group of an asked leader who invites, and leaves the queue", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 0, H = 0, D = 2 })
        solo:slash("/dq join dps dm")
        world:advance(2)
        solo:invitedBy("Group Lead")
        assert.are.equal("Group Lead", solo.acceptedFrom)
        world:advance(2)
        assert.is_nil(solo.ns.engine.myEntry)
        assert.is_true(solo:said("You joined a group, so you left the queue%."))
        assert.is_false(solo:said("no longer the party leader"))
        assert.is_false(solo.ns.Filler.isActive())
    end)

    it("logs an invite from someone it did not ask, and leaves it to the player", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 0, H = 0, D = 2 })
        solo:slash("/dq join dps dm")
        world:advance(2)
        solo:invitedBy("Group Member")
        assert.is_nil(solo.acceptedFrom)
        assert.is_true(solo:logged("party invite from Group Member %(asks tank false, healer false, DPS false%)"))
        assert.is_true(solo:logged("the invite is from none of the leaders you asked %(Group Lead%)"))
    end)

    it("joins as the role the group still needs and closes WoW's role window", function()
        local world, solo = setup()
        world:listGroup("Needs Tank", 799, { T = 1, H = 0, D = 0 })
        solo:slash("/dq join tank,dps dm")
        world:advance(2)
        assert.are.same({ "Needs Tank" }, asked(solo))
        local popup = { shown = true }
        function popup.IsShown(self)
            return self.shown
        end
        function popup.Hide(self)
            self.shown = false
        end
        solo.env.LFGInvitePopup = popup
        solo:invitedBy("Needs Tank")
        assert.are.equal("Needs Tank", solo.acceptedFrom)
        assert.is_false(popup.shown)
        world:advance(2)
        assert.is_truthy(table.concat(solo.roleSets, ","):find("Solo Dps=TANK", 1, true))
    end)

    it("offers one role, the scarcest the group needs, and joins with it", function()
        local world, solo = setup()
        world:listGroup("Needs Two", 799, { T = 0, H = 1, D = 1 })
        solo:slash("/dq join healer,dps dm")
        world:advance(2)
        assert.are.same({ "Needs Two" }, asked(solo))
        local text = solo.whispers[#solo.whispers].text
        assert.is_truthy(text:find("Level 20 Healer here", 1, true), text)
        solo:invitedBy("Needs Two")
        world:advance(2)
        assert.is_truthy(table.concat(solo.roleSets, ","):find("Solo Dps=HEALER", 1, true))
    end)

    it("does not ask a leader who did not answer again for five minutes, also in a new queue", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 0, H = 0, D = 2 })
        solo:slash("/dq join dps dm")
        world:advance(2)
        assert.are.same({ "Group Lead" }, asked(solo))
        solo:slash("/dq leave")
        world:advance(2)
        solo:slash("/dq join dps dm")
        world:advance(5)
        assert.are.same({ "Group Lead" }, asked(solo))
        solo:slash("/dq leave")
        world:advance(5 * 60)
        solo:slash("/dq join dps dm")
        world:advance(5)
        assert.are.same({ "Group Lead", "Group Lead" }, asked(solo))
    end)

    it("does not ask a leader who said no again for a quarter of an hour", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 0, H = 0, D = 2 })
        solo:slash("/dq join dps dm")
        world:advance(2)
        solo:whisperFrom("Group Lead", "no sorry, full")
        world:advance(2)
        solo:slash("/dq leave")
        world:advance(5 * 60)
        solo:slash("/dq join dps dm")
        world:advance(5)
        assert.are.same({ "Group Lead" }, asked(solo))
        solo:slash("/dq leave")
        world:advance(10 * 60)
        solo:slash("/dq join dps dm")
        world:advance(5)
        assert.are.same({ "Group Lead", "Group Lead" }, asked(solo))
    end)

    it("waits for a group listed later as DPS, asks it, and builds after two minutes without one", function()
        local world = World.new()
        local solo = world:addClient("Solo Dps", { level = 20, waitForGroups = true })
        world:advance(CONNECT)
        world:list("Listed Heal", "H", 799, 20, 300)
        solo:slash("/dq join dps dm")
        world:advance(40)
        assert.is_false(solo.ns.Filler.isActive())
        assert.are.same({}, solo.invites)
        world:listGroup("Late Lead", 799, { T = 0, H = 0, D = 1 })
        solo:press("W")
        world:advance(3)
        assert.are.same({ "Late Lead" }, asked(solo))
        solo:whisperFrom("Late Lead", "no sorry, full")
        world:advance(60)
        assert.is_false(solo.ns.Filler.isActive())
        world:advance(20)
        assert.is_true(solo.ns.Filler.isActive())
        world:advance(5)
        assert.are.same({ "Listed Heal" }, solo.invites)
    end)

    it("builds after a minute as a tank with no group to join, and logs why", function()
        local world = World.new()
        local solo = world:addClient("Solo Tank", { level = 20, waitForGroups = true })
        world:advance(CONNECT)
        world:list("Listed Heal", "H", 799, 20, 300)
        solo:slash("/dq join tank dm")
        world:advance(50)
        assert.is_false(solo.ns.Filler.isActive())
        world:advance(14)
        assert.is_true(solo.ns.Filler.isActive())
        assert.are.same({ "Listed Heal" }, solo.invites)
        assert.is_true(solo:logged("No group to join within 60 s; building your own group now."))
    end)

    it("builds its own group as DPS when no invite comes within two minutes", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 0, H = 0, D = 1 })
        world:list("Listed Heal", "H", 799, 20, 300)
        solo:slash("/dq join dps dm")
        world:advance(110)
        assert.is_false(solo.ns.Filler.isActive())
        world:advance(14)
        assert.is_true(solo.ns.Filler.isActive())
        assert.are.same({ "Listed Heal" }, solo.invites)
        assert.is_true(solo:logged("building your own group now"))
    end)

    it("builds its own group as a tank when no invite comes within a minute", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 1, H = 0, D = 0 })
        world:list("Listed Heal", "H", 799, 20, 300)
        solo:slash("/dq join tank dm")
        world:advance(50)
        assert.is_false(solo.ns.Filler.isActive())
        assert.are.same({ "Group Lead" }, asked(solo))
        world:advance(14)
        assert.is_true(solo.ns.Filler.isActive())
        assert.are.same({ "Listed Heal" }, solo.invites)
    end)

    it("builds its own group without the class choices and level limit a player joining never saw", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 0, H = 0, D = 1 })
        world:list("Listed Heal", "H", 799, 20, 300)
        world.listings[#world.listings].class = "PALADIN"
        solo.ns.charDb.wantsLead = nil
        solo.ns.charDb.compose = { masks = { 256, 304, 0, 64, 0 } }
        solo.ns.charDb.levelsOn = true
        solo.ns.charDb.levelLimit = { dungeons = { min = 30, max = 31 } }
        solo:slash("/dq join dps dm")
        world:advance(124)
        assert.are.same({ "Listed Heal" }, solo.invites)
        solo.party, solo.isLeader = { "Listed Heal" }, true
        solo:fire("GROUP_ROSTER_UPDATE")
        world:list("Listed Tank", "T", 799, 20, 300)
        world.listings[#world.listings].class = "WARRIOR"
        solo:slash("/dq fill")
        world:advance(5)
        assert.are.same({ "Listed Heal", "Listed Tank" }, solo.invites)
        assert.is_nil(solo.ns.engine.compose)
        assert.is_nil(solo.ns.engine.levels)
    end)

    local function hiddenWishes(client)
        client.ns.charDb.compose = { masks = { 0, 16, 0, 0, 0 } }
        client.ns.charDb.wantsLead = nil
        client.ns.charDb.wishesHidden = { dungeons = true }
    end

    it("keeps the unseen class choices out of a replacement search the addon starts itself", function()
        local world = World.new()
        local client = world:addClient("Lead Player", { level = 20, class = "WARRIOR" })
        world:advance(CONNECT)
        hiddenWishes(client)
        client.partyClasses = { ["Other Guy"] = "ROGUE" }
        client:joins("Other Guy")
        assert.is_true(client.ns.join({ { name = client.ns.selfName, roles = "T", level = 20 },
            { name = "Other Guy", roles = "D", level = 20 } }, { "5" }))
        assert.is_nil(client.ns.engine.compose)
        assert.are.same({ dungeons = true }, client.ns.charDb.wishesHidden)
    end)

    it("keeps the unseen class choices out of a queue restored after minutes away", function()
        local world = World.new()
        local client = world:addClient("Lead Player", { level = 20, class = "WARRIOR" })
        world:advance(CONNECT)
        hiddenWishes(client)
        local saved = client:logout()
        world:advance(300)
        saved.charDb.queue = {
            members = { { name = "Lead Player", roles = "T", level = 20 },
                { name = "Other Guy", roles = "D", level = 20 } },
            dungeons = { "5" }, joinedAt = world:serverTime() - 400, invited = {}, savedAt = world:serverTime() - 300,
        }
        local again = world:addClient("Lead Player", { level = 20, class = "WARRIOR", saved = saved,
            beforeLogin = function(c)
                c.party, c.isLeader = { "Other Guy" }, true
                c.partyClasses = { ["Other Guy"] = "ROGUE" }
            end })
        world:advance(40)
        local entry = again.ns.engine.myEntry
        assert.is_not_nil(entry)
        assert.is_nil(entry.compose)
    end)

    local function listFour(world)
        local players = {
            { "Solo Tank", "T", "WARRIOR" }, { "Solo Heal", "H", "PRIEST" }, { "Dps A", "D", "MAGE" },
            { "Dps B", "D", "ROGUE" },
        }
        for _, player in ipairs(players) do
            world:list(player[1], player[2], 799, 20, 300)
            world.listings[#world.listings].class = player[3]
        end
    end

    it("builds its own group at once when that suits better than any listed group", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 796, { T = 0, H = 1, D = 1 })
        listFour(world)
        solo:slash("/dq join dps dm, wc")
        world:advance(3)
        assert.are.same({}, asked(solo))
        assert.are.equal("5", solo.ns.Filler.dungeon())
        assert.is_true(solo:logged("Building your own group: it suits better than asking Group Lead %(4 of 4 places "
            .. "filled now, levels 1.5 from its middle"))
        assert.is_true(solo:logged("asking: 0 of 1 places filled now, levels 0.5 from its middle"))
    end)

    it("compares again with the players listed since, after a leader says no", function()
        local world, solo = setup()
        world:listGroup("First Lead", 799, { T = 0, H = 0, D = 1 })
        solo:slash("/dq join dps dm, wc")
        world:advance(3)
        assert.are.same({ "First Lead" }, asked(solo))
        listFour(world)
        world:listGroup("Second Lead", 796, { T = 0, H = 1, D = 1 })
        world:advance(8)
        solo:press("W")
        world:advance(1)
        solo:whisperFrom("First Lead", "no sorry, full")
        world:advance(3)
        assert.are.same({ "First Lead" }, asked(solo))
        assert.is_true(solo.ns.Filler.isActive())
    end)

    it("asks the listed group when building would only suit better by levels", function()
        local world, solo = setup()
        local id = world:listGroup("Low Group", 799, { T = 0, H = 0, D = 2 })
        world.listings[id].memberList = { { class = "MAGE", role = "DAMAGER", level = 17 },
            { class = "PRIEST", role = "HEALER", level = 17 } }
        listFour(world)
        solo:slash("/dq join dps dm")
        world:advance(3)
        assert.are.same({ "Low Group" }, asked(solo))
        assert.is_false(solo.ns.Filler.isActive())
    end)

    it("asks the listed group when building would turn out no better", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 0, H = 0, D = 1 })
        listFour(world)
        solo:slash("/dq join dps dm")
        world:advance(3)
        assert.are.same({ "Group Lead" }, asked(solo))
    end)

    describe("comparing listed groups with who is available now", function()
        local function rogue()
            local world = World.new()
            local solo = world:addClient("Solo Rogue", { level = 20, class = "ROGUE" })
            world:advance(CONNECT)
            return world, solo
        end

        local function group(world, leader, activity, age, members)
            local id = world:listGroup(leader, activity, { T = 0, H = 0, D = 2 }, age)
            world.listings[id].memberList = members
        end

        local function solo(world, name, roles, activity, class)
            world:list(name, roles, activity, 20, 300)
            world.listings[#world.listings].class = class
        end

        it("counts the classes of a group's members", function()
            local world, player = rogue()
            group(world, "Mage Group", 799, 10, { { class = "MAGE", role = "DAMAGER", level = 20 },
                { class = "PRIEST", role = "HEALER", level = 20 } })
            group(world, "Warrior Group", 799, 300, { { class = "WARRIOR", role = "DAMAGER", level = 20 },
                { class = "PRIEST", role = "HEALER", level = 20 } })
            solo(world, "Solo Mage", "D", 799, "MAGE")
            player:slash("/dq join dps dm")
            world:advance(3)
            assert.are.same({ "Warrior Group" }, asked(player))
        end)

        it("counts the levels of a group's members", function()
            local world, player = rogue()
            group(world, "Low Group", 799, 10, { { class = "MAGE", role = "DAMAGER", level = 17 },
                { class = "PRIEST", role = "HEALER", level = 17 } })
            group(world, "Even Group", 799, 300, { { class = "MAGE", role = "DAMAGER", level = 22 },
                { class = "PRIEST", role = "HEALER", level = 22 } })
            player:slash("/dq join dps dm")
            world:advance(3)
            assert.are.same({ "Even Group" }, asked(player))
        end)

        it("counts the player's own class in a group", function()
            local world, player = rogue()
            for _, entry in ipairs({ { "Deadmines Group", 799 }, { "Caverns Group", 796 } }) do
                group(world, entry[1], entry[2], 300, { { class = "PRIEST", role = "HEALER", level = 21 },
                    { class = "WARRIOR", role = "TANK", level = 21 } })
                world.listings[#world.listings].level = 21
            end
            solo(world, "Solo Rogue Two", "D", 799, "ROGUE")
            world.listings[#world.listings].level = 21
            solo(world, "Solo Mage", "D", 796, "MAGE")
            world.listings[#world.listings].level = 21
            player:slash("/dq join dps dm, wc")
            world:advance(3)
            assert.are.same({ "Caverns Group" }, asked(player))
        end)

        it("counts the player's own class when building", function()
            local world, player = rogue()
            group(world, "Caverns Group", 796, 300, { { class = "PRIEST", role = "HEALER", level = 20 },
                { class = "WARRIOR", role = "TANK", level = 20 } })
            solo(world, "Solo Tank", "T", 799, "WARRIOR")
            solo(world, "Solo Heal", "H", 799, "PRIEST")
            solo(world, "Solo Rogue Two", "D", 799, "ROGUE")
            solo(world, "Solo Mage", "D", 799, "MAGE")
            player:slash("/dq join dps dm, wc")
            world:advance(3)
            assert.are.same({ "Caverns Group" }, asked(player))
        end)
    end)

    it("never asks the same leader twice", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 0, H = 0, D = 1 })
        solo:slash("/dq join dps dm")
        world:advance(2)
        solo:slash("/dq leave")
        solo:slash("/dq join dps dm")
        world:advance(5)
        assert.are.same({ "Group Lead" }, asked(solo))
    end)

    it("can be turned off in the settings", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 0, H = 1, D = 1 })
        solo.ns.db.noApply = true
        solo:slash("/dq join dps dm")
        world:advance(2)
        assert.are.same({}, asked(solo))
        assert.is_true(solo.ns.Filler.isActive())
    end)

    it("keeps asking groups after the first minute while inviting listed players is off", function()
        local world, solo = setup()
        solo.ns.db.noFill = true
        solo:slash("/dq join dps dm")
        world:advance(90)
        world:listGroup("Late Lead", 799, { T = 0, H = 1, D = 1 })
        for _ = 1, 4 do
            solo:press("W")
            world:advance(12)
        end
        assert.are.same({ "Late Lead" }, asked(solo))
    end)

    it("builds its own group at once when the asking message is turned off", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 0, H = 1, D = 1 })
        solo.ns.Messages.setOn("applyAsk", false)
        solo:slash("/dq join dps dm")
        world:advance(2)
        assert.is_false(solo.ns.Apply.wasAsked("Group Lead"))
        assert.is_true(solo.ns.Filler.isActive())
    end)
end)

describe("Group Finder searches", function()
    it("include the own language, and the languages ticked in the settings", function()
        local world, solo = setup()
        solo:slash("/dq join dps dm")
        assert.are.same({ enUS = true }, solo.searchLanguages)
        solo:slash("/fg settings")
        solo:click("Button", "Languages")
        solo:click("CheckButton", "German")
        world:advance(12)
        solo:press("W")
        assert.are.same({ enUS = true, deDE = true }, solo.searchLanguages)
        world:advance(1)
        solo:press("W")
        assert.is_true(solo.listed)
    end)
end)

describe("listing your own group in WoW's Group Finder", function()
    it("still knows its listing as its own after a /reload, and removes it once filling stops", function()
        local world = World.new()
        local tank = world:addClient("Solo Tank", { level = 20 })
        world:list("Listed Heal", "H", 799, 20, 300)
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        world:advance(2)
        tank:press("W")
        assert.is_true(tank.listed)
        local again = world:addClient("Solo Tank", { level = 20, saved = tank:logout() })
        again.listed = true
        world:advance(35)
        assert.is_true(again.ns.Listing.isOurs())
        again:slash("/dq leave")
        again:slash("/dq fill stop")
        world:advance(5)
        for _ = 1, 4 do
            world:advance(3)
            again:press("W")
        end
        assert.is_falsy(again.listed)
    end)

    it("leaves a listing alone after a /reload that it did not make", function()
        local world = World.new()
        local tank = world:addClient("Solo Tank", { level = 20 })
        world:advance(CONNECT)
        local again = world:addClient("Solo Tank", { level = 20, saved = tank:logout() })
        again.listed = true
        world:advance(20)
        assert.is_false(again.ns.Listing.isOurs())
        for _ = 1, 4 do
            world:advance(3)
            again:press("W")
        end
        assert.is_true(again.listed)
    end)

    local function filling()
        local world = World.new()
        local tank = world:addClient("Solo Tank", { level = 20 })
        world:list("Listed Heal", "H", 799, 20, 300)
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        world:advance(2)
        assert.is_true(tank.ns.Filler.isActive())
        return world, tank
    end

    it("lists the group on your next key press while it still needs players", function()
        local world, tank = filling()
        assert.is_falsy(tank.listed)
        tank:press("W")
        assert.is_true(tank.listed)
        assert.are.same({ 799 }, tank.listingArgs[1].activityIDs)
        world:advance(5)
        tank:press("W")
        assert.is_true(tank.listed)
    end)

    it("falls back to the other CreateListing argument shapes", function()
        local _, tank = filling()
        tank.listingShape = "positional"
        tank:press("W")
        assert.is_true(tank.listed)
        assert.are.same({ 799 }, tank.listingArgs[1])
    end)

    it("invites applicants with a role the group still needs", function()
        local world, tank = filling()
        tank:press("W")
        tank:applicant("Applying Tank", "T")
        tank:applicant("Applying Dps", "D")
        world:advance(1)
        tank:press("W")
        assert.are.same({ "Applying Dps" }, tank.applicantInvites)
        assert.are.equal("D", tank.ns.Filler.roleOf("Applying Dps"))
        tank:press("W")
        assert.are.same({ "Applying Dps" }, tank.applicantInvites)
    end)

    it("names the applicant's role in the player's language", function()
        local world = World.new()
        local tank = world:addClient("Solo Tank", { level = 20, locale = "deDE" })
        world:list("Listed Heal", "H", 799, 20, 300)
        world:advance(CONNECT)
        tank:slash("/dq join tank dm")
        world:advance(2)
        tank:press("W")
        tank:applicant("Applying Dps", "D")
        world:advance(1)
        tank:press("W")
        assert.are.same({ "Applying Dps" }, tank.applicantInvites)
        assert.is_true(tank:said("als Schaden eingeladen"))
    end)

    it("invites an applicant while the group is still listed for several dungeons, which settles the dungeon",
        function()
        local world = World.new()
        local tank = world:addClient("Solo Tank", { level = 20 })
        world:advance(CONNECT)
        tank:slash("/dq join tank dm, sfk")
        world:advance(2)
        assert.is_nil(tank.ns.Filler.dungeon())
        tank:press("W")
        assert.are.same({ 799, 800 }, tank.listingArgs[1].activityIDs)
        tank:applicant("Applying Dps", "D")
        world:advance(1)
        tank:press("W")
        assert.are.same({ "Applying Dps" }, tank.applicantInvites)
        assert.are.equal("5", tank.ns.Filler.dungeon())
        assert.is_true(tank:logged("Chose The Deadmines: 1 of 4 places filled now"))
    end)

    it("removes the listing when you stop", function()
        local world, tank = filling()
        tank:press("W")
        tank:slash("/dq leave")
        world:advance(1)
        tank:press("W")
        assert.is_false(tank.listed)
    end)

    it("is not listed when that is turned off", function()
        local world, tank = filling()
        tank.ns.db.noListing = true
        world:advance(1)
        tank:press("W")
        assert.is_falsy(tank.listed)
    end)
end)

describe("taking the lead from a leader without Forever Groups", function()
    local function joined()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 0, H = 1, D = 1 })
        world:list("Listed Heal", "H", 799, 20)
        solo:slash("/dq join dps dm")
        world:advance(2)
        solo:invitedBy("Group Lead")
        world:advance(2)
        solo.leaderName = "Group Lead"
        solo.ns.Window.show()
        solo.ns.Window.refresh()
        return world, solo
    end

    it("asks the leader to make you leader, and fills the group once you lead", function()
        local world, solo = joined()
        local before = #solo.whispers
        solo:click("Button", "Make me leader")
        assert.are.equal(before + 1, #solo.whispers)
        local whisper = solo.whispers[#solo.whispers]
        assert.are.equal("Group Lead", whisper.target)
        assert.is_truthy(whisper.text:find("Could you make me leader?", 1, true))
        assert.is_true(solo:said("Asked Group Lead to make you leader"))
        assert.is_nil(solo:find("Button", "Make me leader"))
        assert.is_not_nil(solo:find("Button", "Asked to lead"))

        local searches = solo.searches
        solo.leaderName, solo.isLeader = nil, true
        solo:fire("PARTY_LEADER_CHANGED")
        world:advance(2)
        assert.is_true(solo:said("You lead now; looking for"))
        assert.is_true(solo.ns.Filler.isActive())
        assert.are.equal(searches, solo.searches)
        assert.is_nil(solo:find("Button", "Asked to lead"))
    end)

    it("does not offer it when the leader has Forever Groups", function()
        local _, solo = joined()
        solo.ns.Presence.seen("Group Lead")
        solo.ns.Window.refresh()
        assert.is_nil(solo:find("Button", "Make me leader"))
    end)
end)

describe("searching WoW's Group Finder", function()
    it("searches the ticked dungeons on their own, and the rest of the level just after", function()
        local world, solo = setup()
        world:list("Dm Dps", "D", 799)
        world:list("Wc Dps", "D", 796)
        solo:slash("/dq")
        solo:click("Button", "None")
        solo:click("CheckButton", "The Deadmines")
        world:advance(11)
        solo:press("W")
        world:advance(1)
        assert.is_true(solo.searchFilter[799])
        assert.is_nil(solo.searchFilter[796])
        world:advance(3)
        solo:press("W")
        world:advance(1)
        assert.is_true(solo.searchFilter[796])
        assert.is_nil(solo.searchFilter[799])
        local names = {}
        for _, listing in ipairs(solo.ns.LfgList.listings()) do
            names[#names + 1] = listing.name
        end
        table.sort(names)
        assert.are.same({ "Dm Dps", "Wc Dps" }, names)
    end)

    it("covers every dungeon of the level in its first search, so all numbers show at once", function()
        local world, solo = setup()
        solo.ns.charDb.lastDungeons = { ["5"] = true }
        solo:slash("/dq")
        solo:press("W")
        world:advance(1)
        assert.is_true(solo.searchFilter[799])
        assert.is_true(solo.searchFilter[796])
        assert.is_true(solo.ns.LfgList.isSearched("4"))
        local searches = solo.searches
        world:advance(3)
        solo:press("W")
        world:advance(1)
        assert.are.equal(searches, solo.searches)
    end)

    it("searches the main part on its own after a first search cut at 100 results", function()
        local world, solo = setup()
        for i = 1, 100 do
            world:list("Wc Dps " .. i, "D", 796)
        end
        solo.ns.charDb.lastDungeons = { ["5"] = true }
        solo:slash("/dq")
        solo:press("W")
        world:advance(1)
        assert.is_true(solo.searchFilter[796])
        world:advance(3)
        solo:press("W")
        world:advance(1)
        assert.is_true(solo.searchFilter[799])
        assert.is_nil(solo.searchFilter[796])
    end)

    it("forgets listings of a part that is no longer searched after two minutes", function()
        local world, solo = setup()
        world:list("Dm Dps", "D", 799)
        world:list("Wc Dps", "D", 796)
        solo.ns.charDb.lastDungeons = { ["5"] = true }
        solo:slash("/dq")
        world:advance(1)
        local function listed(name)
            for _, listing in ipairs(solo.ns.LfgList.listings()) do
                if listing.name == name then
                    return true
                end
            end
            return false
        end
        assert.is_true(listed("Wc Dps"))
        solo:slash("/dq join dps dm")
        world:advance(125)
        solo.inClick, solo.clickSearched = true, false
        solo.ns.LfgList.search()
        solo.inClick = false
        world:advance(1)
        assert.is_true(listed("Dm Dps"))
        assert.is_false(listed("Wc Dps"))
    end)

    it("counts a player listed for dungeons of both parts once", function()
        local world, solo = setup()
        world:list("Both Dps", "D", 799)
        world.listings[#world.listings].activityIDs = { 799, 796 }
        solo.ns.charDb.lastDungeons = { ["5"] = true }
        solo:slash("/dq")
        world:advance(4)
        solo:press("W")
        world:advance(4)
        solo:press("W")
        world:advance(1)
        assert.is_true(solo.searchFilter[796])
        local count = 0
        for _, listing in ipairs(solo.ns.LfgList.listings()) do
            count = count + (listing.name == "Both Dps" and 1 or 0)
        end
        assert.are.equal(1, count)
    end)

    it("sends at most two searches in five seconds, and a held back one on a later input", function()
        local world, solo = setup()
        for i = 1, 100 do
            world:list("Wc Dps " .. i, "D", 796)
        end
        solo.ns.charDb.lastDungeons = { ["5"] = true }
        solo:slash("/dq")
        local first = solo.searches
        world:advance(2)
        solo:press("W")
        world:advance(2)
        assert.are.equal(first + 1, solo.searches)
        solo:press("W")
        world:advance(1)
        assert.are.equal(first + 1, solo.searches)
        assert.is_true(solo:logged("search held back, 2 searches in the last 5%.5 s"))
        world:advance(2)
        solo:press("W")
        world:advance(1)
        assert.are.equal(first + 2, solo.searches)
        assert.is_true(solo.searchFilter[796])
        assert.are.equal(0, solo.blockedSearches)
    end)

    it("refreshes when the mouse moves onto the window", function()
        local world, solo = setup()
        solo:slash("/dq")
        world:advance(31)
        local searches = solo.searches
        solo:hover(solo.ns.WindowParts.frame)
        assert.are.equal(searches + 1, solo.searches)
        solo:hover(solo.ns.WindowParts.frame)
        assert.are.equal(searches + 1, solo.searches)
    end)

    it("tries a refused search again on input a little later, not at once", function()
        local world, solo = setup()
        world:list("Dm Dps", "D", 799)
        solo.ns.charDb.lastDungeons = { ["5"] = true }
        solo.throttle = 1
        solo:slash("/dq")
        world:advance(1)
        local searches = solo.searches
        assert.is_false(solo.ns.LfgList.isSearched("5"))
        solo:press("W")
        world:advance(1)
        assert.are.equal(searches, solo.searches)
        world:advance(2)
        solo:press("W")
        world:advance(1)
        assert.are.equal(searches + 1, solo.searches)
        assert.is_true(solo.ns.LfgList.isSearched("5"))
        assert.are.equal(1, #solo.ns.LfgList.listings())
    end)

    it("asks the server only for groups with a place for the one role looked for", function()
        local world, solo = setup()
        world:listGroup("Needs Heal", 799, { T = 0, H = 1, D = 0 })
        world:listGroup("Needs Dps", 799, { T = 0, H = 0, D = 1 })
        solo.savedAdvancedFilter = { activities = { 285 }, needsTank = true, hasTank = true, difficultyHeroic = true,
            minimumRating = 1500 }
        solo:slash("/dq join healer dm")
        world:advance(2)
        assert.is_true(solo.advancedFilter.needsHealer)
        assert.is_false(solo.advancedFilter.needsDamage)
        assert.is_false(solo.advancedFilter.needsTank)
        assert.is_false(solo.advancedFilter.hasTank)
        assert.is_false(solo.advancedFilter.difficultyHeroic)
        assert.are.equal(0, solo.advancedFilter.minimumRating)
        assert.are.same({ 1799 }, solo.advancedFilter.activities)
        assert.are.same({ "Needs Heal" }, asked(solo))
        solo:slash("/dq leave")
        solo:slash("/dq join healer,dps dm")
        world:advance(2)
        assert.is_nil(solo.advancedFilter)
    end)
end)

describe("WoW's Group Finder roles", function()
    it("follow the roles ticked in the window", function()
        local world, solo = setup()
        solo:slash("/dq")
        solo:click("CheckButton", "Healer")
        assert.are.same({ tank = false, healer = true, dps = false }, solo.groupFinderRoles)
        solo:click("CheckButton", "DPS")
        assert.are.same({ tank = false, healer = true, dps = true }, solo.groupFinderRoles)
        assert.is_not_nil(world)
    end)
end)

describe("a trial account", function()
    it("is told the queue can't see it, once at login", function()
        local world = World.new()
        local trial = world:addClient("Trial Player", { level = 10, trial = true })
        local normal = world:addClient("Normal Player", { level = 10 })
        world:advance(CONNECT)
        assert.is_true(trial:said("On a trial account WoW doesn't let addons talk to each other"))
        assert.is_false(normal:said("On a trial account"))
    end)
end)
