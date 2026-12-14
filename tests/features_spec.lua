local World = require("tests.helpers.wowmock")

describe("getting the player's attention", function()
    it("flashes the taskbar icon when an asked leader invites, unless turned off", function()
        local world = World.new()
        local solo = world:addClient("Solo Dps", { level = 20 })
        world:advance(30)
        world:listGroup("Group Lead", 799, { T = 0, H = 0, D = 2 })
        world:listGroup("Other Lead", 799, { T = 0, H = 0, D = 2 })
        solo.ns.db.noAutoAcceptAsked = true
        solo:slash("/dq join dps dm")
        world:advance(4)
        local before = solo.flashes or 0
        solo:invitedBy("Group Lead")
        assert.are.equal(before + 1, solo.flashes)
        solo.ns.db.noFlash = true
        solo:invitedBy("Other Lead")
        assert.are.equal(before + 1, solo.flashes)
    end)
end)

describe("dungeon quests", function()
    it("counts the quests in the quest log for each dungeon", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20, questLog = {
            { "Westfall", true }, { "The Defias Brotherhood" },
            { "The Deadmines", true }, { "Red Silk Bandanas" }, { "Oh Brother..." },
            { "Wailing Caverns", true }, { "Deviate Hides" },
            { "Scarlet Monastery", true }, { "In the Name of the Light" },
        } })
        world:advance(12)
        assert.are.same({ "Red Silk Bandanas", "Oh Brother..." }, client.ns.Quests.forDungeon("5"))
        assert.are.equal(1, #client.ns.Quests.forDungeon("13"))
        assert.are.equal(1, #client.ns.Quests.forDungeon("17"))
        client:slash("/dq")
        assert.are.equal(2, client:find("CheckButton", "The Deadmines").inLog)
        assert.are.equal(1, client:find("CheckButton", "Wailing Caverns").inLog)
        assert.are.equal(0, client:find("CheckButton", "Ruins of Lordaeron").inLog)
    end)

    it("counts a quest the quest data ties to a dungeon under any header, also a step of its chain", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 33, class = "SHAMAN", questLog = {
            { "Shaman", true }, { "Elemental Aid", nil, 79360 },
            { "Thunder Bluff", true }, { "Going, Going, Guano!", nil, 1109 }, { "Call of Water", nil, 1530 },
        } })
        world:advance(12)
        assert.are.same({ "Elemental Aid", "Going, Going, Guano!" }, client.ns.Quests.forDungeon("12"))
        assert.are.same({ [79360] = true, [1109] = true }, client.ns.QuestShare.mineFor("12"))
    end)
end)

describe("dungeon entrances", function()
    it("learns an entrance when a player walks in, and shares it on the channel", function()
        local world = World.new()
        local walker = world:addClient("Walker Player", { level = 20 })
        local other = world:addClient("Other Player", { level = 20 })
        for _, client in ipairs({ walker, other }) do
            client.ns.Dungeons.knownEntrance = function() end
        end
        world:advance(12)
        walker.positions.player = { 1413, 0.4612, 0.3655 }
        world:advance(1)
        walker.inInstance, walker.instanceName = true, "Wailing Caverns"
        walker:fire("PLAYER_ENTERING_WORLD")
        world:advance(1)
        local learned = walker.ns.Entrances.get("4")
        assert.is_true(learned.learned)
        assert.are.equal(1413, learned.map)
        local shared = other.ns.Entrances.get("4")
        assert.is_true(shared.learned)
        assert.are.equal(0.461, shared.x)
    end)

    it("answers another player's question for an entrance", function()
        local world = World.new()
        local knows = world:addClient("Knows Way", { level = 20 })
        local asks = world:addClient("Asks Way", { level = 20 })
        for _, client in ipairs({ knows, asks }) do
            client.ns.Dungeons.knownEntrance = function() end
        end
        world:advance(12)
        knows.ns.db.entrances = { ["2"] = { map = 1429, x = 0.5, y = 0.25 } }
        assert.is_nil(asks.ns.Entrances.get("2"))
        asks.ns.Entrances.request("2")
        world:advance(6)
        assert.are.same({ map = 1429, x = 0.5, y = 0.25, learned = true }, asks.ns.Entrances.get("2"))
    end)

    it("sets a waypoint when the group is complete and shows how far everyone is", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20, journalEntrances = {
            [1436] = { { name = "The Deadmines", position = { GetXY = function()
                return 0.425, 0.717
            end }, journalInstanceID = 63 } },
        } })
        world:list("Heal", "H", 799, 20, 300)
        world:list("Dps A", "D", 799, 20, 300)
        world:list("Dps B", "D", 799, 20, 300)
        world:list("Dps C", "D", 799, 20, 300)
        world:advance(30)
        leader.positions.player = { 1436, 0.426, 0.700 }
        leader.positions.party1 = { 1436, 0.425, 0.717 }
        leader:slash("/dq join tank dm")
        world:advance(2)
        for _, name in ipairs({ "Heal", "Dps A", "Dps B", "Dps C" }) do
            leader:joins(name)
        end
        world:advance(2)
        assert.is_nil(leader.waypoint)
        assert.is_false(leader:said("Waypoint set to the entrance"))
        leader:slash("/dq")
        assert.is_true(leader.ns.WindowParts.ui.groupPanel.there.shown)
        assert.is_not_nil(leader:findText("^18%d? yd$") or leader:findText("^20 yd$")
            or leader:findText("^At entrance$"))
        assert.is_not_nil(leader:findText("^Far away$"))
        assert.is_not_nil(leader:findText("^%d of 5$"))
        assert.is_true(leader:find("Button", "Waypoint to entrance").enabled)
        leader:click("Button", "Waypoint to entrance")
        assert.are.same({ map = 1436, x = 0.425, y = 0.717 }, leader.waypoint)
        assert.is_true(leader:said("Waypoint set to the entrance of The Deadmines%."))
        local W = leader.ns.WindowParts
        assert.is_true(W.ui.playstyleButton.shown)
        assert.is_false(W.ui.playstyleButton.enabled)
        assert.is_false(W.ui.levelsToggle.shown)
    end)

    it("stops searching the Group Finder for the window once the group is complete and shows its bosses", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        world:list("Heal", "H", 799, 20, 300)
        world:list("Dps A", "D", 799, 20, 300)
        world:list("Dps B", "D", 799, 20, 300)
        world:list("Dps C", "D", 799, 20, 300)
        world:advance(30)
        leader:slash("/dq join tank dm")
        world:advance(2)
        for _, name in ipairs({ "Heal", "Dps A", "Dps B", "Dps C" }) do
            leader:joins(name)
        end
        world:advance(2)
        leader:slash("/dq")
        assert.is_not_nil(leader.ns.BossPanel.dungeon())
        local searches = leader.searches
        for _ = 1, 4 do
            world:advance(40)
            leader:press("W")
        end
        assert.are.equal(searches, leader.searches)
    end)

    it("shows the player's own distance over their portrait while the group is still forming", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20, journalEntrances = {
            [1436] = { { name = "The Deadmines", position = { GetXY = function()
                return 0.425, 0.717
            end }, journalInstanceID = 63 } },
        } })
        world:list("Heal", "H", 799, 20, 300)
        world:advance(30)
        leader.positions.player = { 1436, 0.426, 0.700 }
        leader:slash("/dq join tank dm")
        world:advance(2)
        assert.is_nil(leader.ns.GroupView.trackedDungeon())
        leader:slash("/dq")
        local own
        for _, card in ipairs(leader.ns.WindowParts.ui.groupPanel.cards) do
            if card.shown and card.title.text == "You" then
                own = card
            end
        end
        assert.is_not_nil(own)
        assert.is_true(own.status.shown)
        local text = own.status.label.text
        assert.is_truthy(text:find("^%d+ yd$") or text == "At entrance")
    end)
end)

describe("finding a replacement", function()
    local function inDungeon()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        for _, listing in ipairs({ { "Heal", "H" }, { "Dps A", "D" }, { "Dps B", "D" }, { "Dps C", "D" },
            { "Dps D", "D" } }) do
            world:list(listing[1], listing[2], 799, 20, 300)
        end
        world:advance(30)
        leader:slash("/dq join tank dm")
        world:advance(2)
        for _, name in ipairs({ "Heal", "Dps A", "Dps B", "Dps C" }) do
            leader:joins(name)
        end
        world:advance(2)
        assert.is_false(leader.ns.Filler.isActive())
        leader.inInstance, leader.instanceName = true, "The Deadmines"
        leader:fire("PLAYER_ENTERING_WORLD")
        world:advance(1)
        return world, leader
    end

    it("keeps the group's places and its quest buttons inside", function()
        local world, leader = inDungeon()
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        world:advance(1)
        leader:slash("/dq")
        assert.is_nil(leader:find("Button", "Dungeons", leader:frame("ForeverGroupsFrame")))
        assert.is_not_nil(leader:findText("^Your group$"))
        assert.is_not_nil(leader:find("Button", "Share my quests"))
        assert.is_not_nil(leader:find("Button", "Ask for quests"))
        assert.is_false(leader:find("Button", "Waypoint to entrance").enabled)
        assert.is_nil(leader:findText("^Your party is complete"))
    end)

    it("shows the group in the middle with its bosses beside it, and the roles locked", function()
        local _, leader = inDungeon()
        leader:slash("/dq")
        local W = leader.ns.WindowParts
        assert.is_true(W.ui.groupPanel.header.shown)
        assert.is_true(leader:frame("ForeverGroupsBossFrame").shown)
        assert.is_false(leader:frame("ForeverGroupsQueueFrame").shown)
        assert.is_not_nil(leader:findText("^You$"))
        assert.is_not_nil(leader:findName("Dps A"))
        assert.is_true(W.roleToggles.T.shown)
        assert.is_false(W.roleToggles.T.enabled)
        assert.is_true(W.ui.lockNote.shown)
        assert.is_truthy(W.ui.lockNote.text.text:find("while you are in a group", 1, true))
        assert.is_false(W.slots[1].shown == true)
        assert.is_nil(leader:findText("^%d+ selected$"))
        assert.is_nil(leader:find("Button", "FIND GROUP"))
        assert.is_not_nil(leader:find("Button", "End run"))
        assert.are.equal("Group complete  ·  5/5  ·  ready to go", W.ui.searchLine.text)
        local before = #leader.whispers
        leader:click("Button", "Ask for quests")
        local asked = leader.whispers[before + 1]
        assert.are.equal("PARTY", asked and asked.chatType)
        leader.ns.Window.refresh()
        assert.is_false(W.composeCards[1].shown)
    end)

    it("starts over for a new group, and after the same boss is killed again", function()
        local world, leader = inDungeon()
        for i = 1, 8 do
            leader:fire("ENCOUNTER_END", i, "Boss " .. i, 1, 5, 1)
        end
        leader.party = {}
        leader:fire("GROUP_ROSTER_UPDATE")
        leader.inInstance = false
        leader:fire("PLAYER_ENTERING_WORLD")
        world:advance(1)
        assert.is_nil(leader.ns.Run.current())
        assert.are.equal(8, leader.ns.db.bossCounts["5"])

        leader.party = { "Other Heal" }
        leader.inInstance = true
        leader:fire("PLAYER_ENTERING_WORLD")
        assert.are.equal(0, leader.ns.Run.current().kills)
        leader:fire("ENCOUNTER_END", 1, "Boss 1", 1, 5, 1)
        leader:fire("ENCOUNTER_END", 2, "Boss 2", 1, 5, 1)
        leader:fire("ENCOUNTER_END", 1, "Boss 1", 1, 5, 1)
        assert.are.equal(1, leader.ns.Run.current().kills)
    end)

    it("leaves kills in other instances out of the run", function()
        local world, leader = inDungeon()
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        leader.instanceName, leader.instanceType = "Some Delve", "scenario"
        leader:fire("PLAYER_ENTERING_WORLD")
        for i = 2, 14 do
            leader:fire("ENCOUNTER_END", i, "Delve Boss", 1, 5, 1)
        end
        leader.party = {}
        leader.inInstance = false
        leader:fire("GROUP_ROSTER_UPDATE")
        world:advance(1)
        assert.are.equal(1, leader.ns.db.bossCounts["5"])
        assert.are.equal(8, leader.ns.Run.bossTotal("5"))
    end)

    it("leaves rare bosses out of the count, also by their German name", function()
        local world, leader = inDungeon()
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        leader:fire("ENCOUNTER_END", 20, "Miner Johnson", 1, 5, 1)
        leader:fire("ENCOUNTER_END", 21, "Minenarbeiter Johnson", 1, 5, 1)
        assert.are.equal(1, leader.ns.Run.current().kills)
        for i = 2, 8 do
            leader:fire("ENCOUNTER_END", i, "Boss " .. i, 1, 5, 1)
        end
        leader.party = {}
        leader.inInstance = false
        leader:fire("GROUP_ROSTER_UPDATE")
        world:advance(1)
        assert.are.equal(8, leader.ns.db.bossCounts["5"])
        assert.is_true(leader:logged("rare boss down, not counted: Miner Johnson"))
    end)

    it("turns to the Dungeons tab for the group, without the other tabs until the run is over", function()
        local world, leader = inDungeon()
        leader.ns.charDb.tab = "quests"
        leader.ns.Window.show()
        assert.are.equal("dungeons", leader.ns.WindowParts.currentTab())
        assert.is_nil(leader:find("Button", "Quests", leader:frame("ForeverGroupsFrame")))
        leader.inInstance = false
        leader:fire("PLAYER_ENTERING_WORLD")
        world:advance(1)
        leader.ns.Window.refresh()
        assert.is_not_nil(leader:find("Button", "Quests", leader:frame("ForeverGroupsFrame")))
    end)

    local function relogInside(leader, world)
        local saved = leader:logout()
        local again = world:addClient("Tanky Mctank", { level = 20, saved = saved, loading = true })
        again.inInstance, again.instanceName = true, "The Deadmines"
        again:fire("PLAYER_ENTERING_WORLD")
        return again
    end

    it("keeps the bosses down over a relog that knows the party only a moment later", function()
        local world, leader = inDungeon()
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        leader:fire("ENCOUNTER_END", 2, "Sneed", 1, 5, 1)
        local again = relogInside(leader, world)
        again.party, again.isLeader = { "Heal", "Dps A", "Dps B", "Dps C" }, true
        again:fire("GROUP_ROSTER_UPDATE")
        world:advance(2)
        assert.are.equal(2, again.ns.Run.current().kills)
        again:fire("ENCOUNTER_END", 3, "Gilnid", 1, 5, 1)
        assert.are.equal(3, again.ns.Run.current().kills)
    end)

    it("keeps the bosses down when WoW reports no group and no instance while loading", function()
        local world, leader = inDungeon()
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        leader:fire("ENCOUNTER_END", 2, "Sneed", 1, 5, 1)
        local saved = leader:logout()
        local again = world:addClient("Tanky Mctank", { level = 20, saved = saved, loading = true })
        again:fire("GROUP_ROSTER_UPDATE")
        again.inInstance, again.instanceName = true, "The Deadmines"
        again.party, again.isLeader = { "Heal", "Dps A", "Dps B", "Dps C" }, true
        again:fire("PLAYER_ENTERING_WORLD")
        world:advance(2)
        assert.are.equal(2, again.ns.Run.current().kills)
    end)

    it("keeps following the group over a /reload while WoW reports no group for a moment", function()
        local world, leader = inDungeon()
        local saved = leader:logout()
        local again = world:addClient("Tanky Mctank", { level = 20, saved = saved, loading = true,
            beforeLogin = function(c)
                c.party, c.isLeader = { "Heal", "Dps A", "Dps B", "Dps C" }, true
                c.inInstance, c.instanceName = true, "The Deadmines"
            end })
        local party = again.party
        again.party = {}
        again:fire("GROUP_ROSTER_UPDATE")
        again.party = party
        again:fire("PLAYER_ENTERING_WORLD")
        again:fire("GROUP_ROSTER_UPDATE")
        world:advance(12)
        assert.is_true(again.ns.GroupView.isTracking())
        assert.are.equal("5", again.ns.GroupView.trackedDungeon())
    end)

    it("keeps the bosses down over a relog for a group formed while the player was inside alone", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        world:advance(30)
        leader.inInstance, leader.instanceName = true, "The Deadmines"
        leader:fire("PLAYER_ENTERING_WORLD")
        world:advance(1)
        leader.party, leader.isLeader = { "Heal", "Dps A", "Dps B", "Dps C" }, true
        leader:fire("GROUP_ROSTER_UPDATE")
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        local saved = leader:logout()
        local again = world:addClient("Tanky Mctank", { level = 20, saved = saved, beforeLogin = function(c)
            c.party, c.isLeader = { "Heal", "Dps A", "Dps B", "Dps C" }, true
            c.inInstance, c.instanceName = true, "The Deadmines"
        end })
        world:advance(2)
        assert.are.equal(1, again.ns.Run.current().kills)
    end)

    it("keeps the bosses down over a relog while a party name takes longer than 10 s to load", function()
        local world, leader = inDungeon()
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        local again = relogInside(leader, world)
        again.party, again.isLeader = { "Heal", "" }, true
        again:fire("GROUP_ROSTER_UPDATE")
        world:advance(15)
        again.party = { "Heal", "Dps A", "Dps B", "Dps C" }
        again:fire("GROUP_ROSTER_UPDATE")
        world:advance(1)
        assert.are.equal(1, again.ns.Run.current().kills)
    end)

    it("starts over after a relog when the party, known a little later, is another one without a roster update",
        function()
        local world, leader = inDungeon()
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        local again = relogInside(leader, world)
        again.party, again.isLeader = { "Heal", "" }, true
        again:fire("GROUP_ROSTER_UPDATE")
        again.party = { "Someone Else", "Another One" }
        world:advance(12)
        assert.are.equal(0, again.ns.Run.current().kills)
    end)

    it("decides a run kept over a relog only inside the dungeon", function()
        local world, leader = inDungeon()
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        local again = relogInside(leader, world)
        again.party, again.isLeader = { "Heal", "" }, true
        again:fire("GROUP_ROSTER_UPDATE")
        again.inInstance = false
        again:fire("PLAYER_ENTERING_WORLD")
        again.party = { "Someone Else", "Another One" }
        again:fire("GROUP_ROSTER_UPDATE")
        world:advance(15)
        assert.are.equal(1, again.ns.Run.current().kills)
    end)

    it("starts over after a relog when the party stays empty, as for a player now alone", function()
        local world, leader = inDungeon()
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        local again = relogInside(leader, world)
        world:advance(15)
        assert.are.equal(0, again.ns.Run.current().kills)
    end)

    it("starts over after a relog once the party known later is another one", function()
        local world, leader = inDungeon()
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        local again = relogInside(leader, world)
        again.party, again.isLeader = { "Someone Else", "Another One" }, true
        again:fire("GROUP_ROSTER_UPDATE")
        world:advance(2)
        assert.are.equal(0, again.ns.Run.current().kills)
    end)

    it("counts a boss whose name WoW keeps secret", function()
        local world, leader = inDungeon()
        leader:fire("ENCOUNTER_END", 1, World.SECRET, 1, 5, 1)
        world:advance(1)
        assert.are.equal(1, leader.ns.Run.current().kills)
        assert.is_true(leader.ns.charDb.run.kills["1"] == true)
    end)

    it("asks the leader when someone leaves before every boss is down", function()
        local world, leader = inDungeon()
        leader.partyClasses["Heal"] = "PRIEST"
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        leader:fire("ENCOUNTER_END", 2, "Sneed", 1, 5, 1)
        leader:fire("ENCOUNTER_END", 3, "Gilnid", 1, 5, 0)
        leader:leaves("Dps A")
        world:advance(1)
        assert.are.equal(1, #leader.popups)
        local text = leader.env.StaticPopupDialogs[leader.popups[1]].text
        assert.are.equal("Dps A left the group. 2/8 bosses down. Queue the group to find a replacement DPS?", text)

        local before = #leader.sent
        leader:acceptStaticPopup()
        local healSent = false
        for i = before + 1, #leader.sent do
            healSent = healSent or (leader.sent[i]:find("|Q|", 1, true) and leader.sent[i]:find("Heal:H:20:5", 1, true))
                ~= nil
        end
        assert.is_true(healSent)
        world:advance(2)
        assert.is_true(leader.ns.Filler.isActive())
        assert.are.equal("Dps D", leader.invites[#leader.invites])
        assert.is_true(leader:said("Looking for a replacement DPS for The Deadmines"))
        assert.is_true(leader:logged("filling the last spots, so you left the queue for now"))
        leader:system(string.format(leader.env.ERR_DECLINE_GROUP_S, "Dps D"))
        world:advance(6)
        assert.is_not_nil(leader.ns.engine.myEntry)
        assert.are.equal(4, #leader.ns.engine.myEntry.members)
    end)

    it("says nothing in party chat when a replacement completes the group again", function()
        local world, leader = inDungeon()
        local function completeLines()
            local count = 0
            for _, w in ipairs(leader.whispers) do
                if w.chatType == "PARTY" and w.text:find("Meet at the entrance", 1, true) then
                    count = count + 1
                end
            end
            return count
        end
        local before = completeLines()
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        leader:leaves("Dps A")
        world:advance(1)
        leader:acceptStaticPopup()
        world:advance(2)
        assert.are.equal("Dps D", leader.invites[#leader.invites])
        leader:joins("Dps D")
        world:advance(2)
        local completes = 0
        for _, line in ipairs(leader.ns.db.log) do
            completes = completes + (line:find("Your group for The Deadmines is complete", 1, true) and 1 or 0)
        end
        assert.are.equal(2, completes)
        assert.are.equal(before, completeLines())
        assert.is_true(leader:logged("no party chat for the complete group: a replacement joined"))
    end)

    it("shows a Find replacement button, not the dungeon list, while the run goes on", function()
        local world, leader = inDungeon()
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        leader:leaves("Dps A")
        world:advance(1)
        leader:slash("/dq")
        assert.is_false(leader.ns.WindowParts.roleToggles.T.enabled)
        assert.is_nil(leader:findText("^%d+ selected$"))
        assert.are.equal("1 open  ·  DPS  ·  run in progress", leader.ns.WindowParts.ui.searchLine.text)
        leader:click("Button", "FIND REPLACEMENT")
        local searched = {}
        for id in pairs(leader.searchFilter or {}) do
            searched[#searched + 1] = id
        end
        assert.are.same({ 799 }, searched)
        world:advance(2)
        assert.is_true(leader.ns.Filler.isActive())
        assert.are.equal("Dps D", leader.invites[#leader.invites])
        assert.is_not_nil(leader:find("Button", "STOP SEARCHING"))
    end)

    it("tells a replacement how far the run is in the invite whisper", function()
        local world, leader = inDungeon()
        leader.journalMaps[291], leader.journalBosses[63] = 63, 6
        leader.positions.player = { 291, 0.5, 0.5 }
        leader:fire("PLAYER_ENTERING_WORLD")
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        leader:leaves("Dps A")
        world:advance(1)
        leader:slash("/dq")
        leader:click("Button", "FIND REPLACEMENT")
        world:advance(3)
        local text
        for _, w in ipairs(leader.whispers) do
            if w.target == "Dps D" then
                text = w.text
            end
        end
        assert.are.equal("[Forever Groups] Hi! Our The Deadmines run needs a dps (1/6 bosses down). "
            .. "Inviting you now.", text)
    end)

    it("says the group is inside only when every member is", function()
        local world, leader = inDungeon()
        leader.journalMaps[291], leader.journalBosses[63] = 63, 6
        leader.positions.player = { 291, 0.5, 0.5 }
        leader:fire("PLAYER_ENTERING_WORLD")
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        leader:leaves("Dps A")
        world:advance(1)
        for i = 1, 3 do
            leader.visible["party" .. i] = true
        end
        assert.are.equal("1/6 bosses down, group is inside", leader.ns.Run.replacementProgress("5"))
        leader.visible.party2 = false
        assert.are.equal("1/6 bosses down", leader.ns.Run.replacementProgress("5"))
        leader.visible.party2 = true
        for _, name in ipairs({ "Heal", "Dps B", "Dps C" }) do
            leader.ns.GroupPlaces.onMessage(name, "v1|GP|5|in")
        end
        leader.inInstance = false
        assert.are.equal("1/6 bosses down", leader.ns.Run.replacementProgress("5"))
    end)

    it("invites with the usual whisper while no boss is down", function()
        local world, leader = inDungeon()
        leader:leaves("Dps A")
        world:advance(1)
        leader:slash("/dq")
        leader:click("Button", "FIND REPLACEMENT")
        world:advance(3)
        local text
        for _, w in ipairs(leader.whispers) do
            if w.target == "Dps D" then
                text = w.text
            end
        end
        assert.are.equal("[Forever Groups] Hi! Our group for The Deadmines needs a dps. Inviting you now.", text)
    end)

    it("lets the leader choose the classes for an open place before finding a replacement", function()
        local world, leader = inDungeon()
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        leader:leaves("Dps A")
        world:advance(1)
        leader:slash("/dq")
        local open
        for _, card in ipairs(leader.ns.WindowParts.ui.groupPanel.cards) do
            if card.shown and card.wishSlot then
                open = card
            end
        end
        assert.is_not_nil(open)
        assert.is_true(open.arrow.shown)
        assert.is_true(open.enabled)
        leader.ns.charDb.compose = { masks = { 0, 16, 0, 0, 0 } }
        for _, item in ipairs(leader:dropdownItems(open)) do
            if item.text == "Mage" then
                item.pick()
            end
        end
        local PartyCompose = leader.ns.PartyCompose
        assert.are.same({ "MAGE" }, leader.ns.Compose.classesOf(PartyCompose.settings().masks[open.wishSlot]))
        assert.are.equal(16, PartyCompose.settings().masks[2])
        leader:click("Button", "FIND REPLACEMENT")
        world:advance(1)
        assert.is_not_nil(leader.ns.engine.myEntry.compose)
    end)

    it("stops looking for a replacement with Stop, and offers it again", function()
        local world, leader = inDungeon()
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        leader:leaves("Dps A")
        world:advance(1)
        leader:slash("/dq")
        leader:click("Button", "FIND REPLACEMENT")
        world:advance(1)
        local invites = #leader.invites
        leader:click("Button", "STOP SEARCHING")
        world:advance(60)
        assert.is_nil(leader.ns.engine.myEntry)
        assert.is_false(leader.ns.Filler.isActive())
        assert.are.equal(invites, #leader.invites)
        assert.is_not_nil(leader:find("Button", "FIND REPLACEMENT"))
        assert.is_not_nil(leader:findText("^1 player left$"))
    end)

    local function stoppedWhileInviting()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        for _, listing in ipairs({ { "Heal", "H" }, { "Dps A", "D" }, { "Dps B", "D" }, { "Dps C", "D" },
            { "Dps D", "D" } }) do
            world:list(listing[1], listing[2], 799, 20, 300)
        end
        world:advance(30)
        leader:slash("/dq join tank dm")
        world:advance(10)
        assert.are.equal(4, #leader.invites)
        leader:slash("/dq")
        leader:click("Button", "STOP SEARCHING")
        return world, leader
    end

    it("lets go of a group never complete on Stop, while the invites sent before it are still accepted", function()
        local world, leader = stoppedWhileInviting()
        assert.is_false(leader.ns.GroupView.isTracking())
        leader:joins("Heal")
        leader:joins("Dps A")
        world:advance(2)
        assert.is_nil(leader:find("Button", "FIND REPLACEMENT"))
        assert.is_nil(leader.ns.engine.myEntry)
        leader:joins("Dps B")
        leader:joins("Dps C")
        world:advance(2)
        assert.is_false(leader:logged("is complete%."))
        assert.is_false(leader:said("Group complete"))
        assert.is_false(leader.ns.GroupView.isTracking())
    end)

    local function outAfterRun()
        local world, leader = inDungeon()
        world:list("Heal Two", "H", 799, 20, 300)
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        world:advance(60)
        leader.inInstance, leader.instanceName = false, nil
        leader:fire("PLAYER_ENTERING_WORLD")
        world:advance(1)
        for _, name in ipairs({ "Heal", "Dps B", "Dps C" }) do
            leader:leaves(name)
            world:advance(1)
        end
        world:advance(600)
        leader:slash("/dq")
        leader:click("CheckButton", "Tank")
        leader:click("Button", "None")
        leader:click("CheckButton", "The Deadmines")
        return world, leader
    end

    it("takes a new search after a run of the same dungeon for a new group, not a replacement", function()
        local world, leader = outAfterRun()
        local sent = #leader.whispers
        leader:click("Button", "CREATE GROUP")
        world:advance(3)
        for i = sent + 1, #leader.whispers do
            assert.is_nil(leader.whispers[i].text:find("bosses down", 1, true))
        end
        assert.is_true(leader:logged("run ended: a new search for a group"))
        leader:joins("Heal Two")
        world:advance(2)
        leader:click("Button", "STOP SEARCHING")
        world:advance(2)
        assert.is_false(leader.ns.GroupView.isTracking())
        assert.is_nil(leader:find("Button", "FIND REPLACEMENT"))
        assert.is_false(leader:said("Looking for a replacement"))
    end)

    it("takes /dq fill after a run of the same dungeon for a new group too", function()
        local world, leader = outAfterRun()
        leader:slash("/dq fill")
        world:advance(3)
        assert.is_true(leader:logged("run ended: a new search for a group"))
        assert.is_true(leader:logged("no longer following the earlier group"))
    end)

    it("tells after Stop how many invites WoW still holds open, until they are answered or expire", function()
        local world, leader = stoppedWhileInviting()
        assert.is_not_nil(leader:findText("^Invites still open in WoW: 4%."))
        leader:joins("Heal")
        leader:system(string.format(leader.env.ERR_DECLINE_GROUP_S, "Dps A"))
        world:advance(1)
        assert.is_not_nil(leader:findText("^Invites still open in WoW: 2%."))
        world:advance(62)
        assert.is_nil(leader:findText("^Invites still open in WoW"))
    end)

    it("keeps following a group that was complete when Stop ends its replacement search outside", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        for _, listing in ipairs({ { "Heal", "H" }, { "Dps A", "D" }, { "Dps B", "D" }, { "Dps C", "D" },
            { "Dps D", "D" } }) do
            world:list(listing[1], listing[2], 799, 20, 300)
        end
        world:advance(30)
        leader:slash("/dq join tank dm")
        world:advance(2)
        for _, name in ipairs({ "Heal", "Dps A", "Dps B", "Dps C" }) do
            leader:joins(name)
        end
        world:advance(2)
        leader:leaves("Dps A")
        world:advance(1)
        leader:slash("/dq")
        leader:click("Button", "FIND REPLACEMENT")
        world:advance(1)
        leader:click("Button", "STOP SEARCHING")
        world:advance(1)
        assert.is_true(leader.ns.GroupView.isTracking())
        assert.is_not_nil(leader:find("Button", "FIND REPLACEMENT"))
    end)

    it("ends the run on request: the choices come back in the group and nobody is asked for again", function()
        local world, leader = inDungeon()
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        leader:leaves("Dps A")
        world:advance(1)
        leader:slash("/dq")
        assert.is_not_nil(leader:find("Button", "FIND REPLACEMENT"))
        leader:click("Button", "End run")
        assert.is_false(leader.ns.GroupView.isActive())
        assert.is_nil(leader:find("Button", "End run"))
        assert.is_nil(leader:find("Button", "FIND REPLACEMENT"))
        assert.is_true(leader.ns.WindowParts.roleToggles.T.shown)
        local popups = #leader.popups
        leader:joins("Dps D")
        world:advance(1)
        leader:fire("PLAYER_ENTERING_WORLD")
        leader:leaves("Dps D")
        world:advance(5)
        assert.are.equal(popups, #leader.popups)
        assert.is_false(leader.ns.Filler.isActive())
    end)

    it("finds a replacement without asking when the leader chose that, without searching on its own", function()
        local world, leader = inDungeon()
        leader.ns.db.autoReplace = true
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        local searches = leader.searches
        leader:leaves("Dps A")
        world:advance(3)
        assert.are.equal(0, #leader.popups)
        assert.is_true(leader.ns.Filler.isActive())
        assert.are.equal("Dps D", leader.invites[#leader.invites])
        assert.is_true(leader:said("Looking for a replacement DPS for The Deadmines"))
        assert.are.equal(searches, leader.searches)
    end)

    it("invites none of the players who left the run again, also the second one to leave", function()
        local world, leader = inDungeon()
        local function invited(name)
            for _, other in ipairs(leader.invites) do
                if other == name then
                    return true
                end
            end
            return false
        end
        leader:leaves("Dps A")
        world:advance(1)
        leader:leaves("Dps B")
        world:advance(1)
        leader:acceptStaticPopup()
        world:advance(30)
        assert.is_true(invited("Dps D"))
        assert.is_false(invited("Dps A"))
        assert.is_false(invited("Dps B"))
        leader:whisperFrom("Dps B", "inv dps", "MAGE")
        world:advance(2)
        assert.is_false(invited("Dps B"))
        assert.is_true(leader:logged("whisper from Dps B left alone: they left this group"))
        assert.are.equal("Dps B,Dps A", leader.ns.engine.myEntry.avoid)
        leader.ns.Run.startOver()
        assert.is_false(leader.ns.Run.hasLeft("Dps A"))
        assert.is_nil(leader.ns.engine.myEntry and leader.ns.engine.myEntry.avoid)
    end)

    it("is not grouped by the queue with a player who left the run and queues again", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        local leaver = world:addClient("Dps Addon", { level = 20 })
        local other = world:addClient("Dps Other", { level = 20 })
        for _, listing in ipairs({ { "Heal", "H" }, { "Dps B", "D" }, { "Dps C", "D" } }) do
            world:list(listing[1], listing[2], 799, 20, 300)
        end
        world:advance(30)
        leader:slash("/dq join tank dm")
        world:advance(2)
        for _, name in ipairs({ "Heal", "Dps Addon", "Dps B", "Dps C" }) do
            leader:joins(name)
        end
        world:advance(2)
        leader.inInstance, leader.instanceName = true, "The Deadmines"
        leader:fire("PLAYER_ENTERING_WORLD")
        world:advance(1)
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        for i = #world.listings, 1, -1 do
            world.listings[i] = nil
        end
        leader:leaves("Dps Addon")
        world:advance(1)
        leader:acceptStaticPopup()
        world:advance(5)
        leaver:slash("/dq join dps dm")
        for _ = 1, 20 do
            world:advance(1)
            for _, client in ipairs({ leader, leaver }) do
                if client:proposalShown() then
                    client:acceptPopup()
                end
            end
        end
        assert.are.same({}, leader.invites)
        other:slash("/dq join dps dm")
        for _ = 1, 20 do
            world:advance(1)
            for _, client in ipairs({ leader, other }) do
                if client:proposalShown() then
                    client:acceptPopup()
                end
            end
        end
        assert.are.same({ "Dps Other" }, leader.invites)
    end)

    it("counts the bosses against the Adventure Guide's list, found by the map inside", function()
        local world, leader = inDungeon()
        leader.journalMaps[291], leader.journalBosses[63] = 63, 6
        leader.positions.player = { 291, 0.5, 0.5 }
        leader:fire("PLAYER_ENTERING_WORLD")
        leader:fire("ENCOUNTER_END", 1, "Rhahk'Zor", 1, 5, 1)
        leader:leaves("Heal")
        world:advance(1)
        local text = leader.env.StaticPopupDialogs[leader.popups[1]].text
        assert.truthy(text:find("1/6 bosses down", 1, true))
        leader.inInstance = false
        assert.are.equal(6, leader.ns.Run.bossTotal("5"))
        assert.truthy(text:find("replacement Healer", 1, true))
    end)

    it("does not ask once every boss is down", function()
        local world, leader = inDungeon()
        for i = 1, 8 do
            leader:fire("ENCOUNTER_END", i, "Boss " .. i, 1, 5, 1)
        end
        leader:leaves("Dps B")
        world:advance(1)
        assert.are.equal(0, #leader.popups)
        assert.is_true(leader:said("every boss is down"))
    end)

    it("learns how many bosses a dungeon has when the run is over", function()
        local world, leader = inDungeon()
        for i = 1, 4 do
            leader:fire("ENCOUNTER_END", i, "Boss " .. i, 1, 5, 1)
        end
        leader.inInstance = false
        leader.party = {}
        leader:fire("GROUP_ROSTER_UPDATE")
        world:advance(1)
        assert.are.equal(4, leader.ns.db.bossCounts["5"])
    end)
end)

describe("dungeon level ranges", function()
    it("come from WoW's Group Finder when the addon loads", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20,
            activityLevels = { [1984] = { 15, 21 }, [799] = { 18, 23 } } })
        world:advance(12)
        assert.are.equal("15-21", client.ns.Dungeons.rangeText(client.ns.Dungeons.get("2")))
        assert.are.equal("18-23", client.ns.Dungeons.rangeText(client.ns.Dungeons.get("5")))
        assert.are.equal("?", client.ns.Dungeons.rangeText(client.ns.Dungeons.get("3")))
    end)
end)

describe("data from WoW itself", function()
    local function vector(x, y)
        return { GetXY = function()
            return x, y
        end }
    end

    it("takes dungeon entrances and boss lists from WoW", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20,
            journalEntrances = {
                [1436] = { { name = "The Deadmines", position = vector(0.43, 0.70), journalInstanceID = 63 } },
            },
            journalBosses = { [63] = 6 } })
        world:advance(12)
        local entrance = client.ns.Entrances.get("5")
        assert.are.equal(0.43, entrance.x)
        assert.are.equal("Under Moonbrook", entrance.detail)
        assert.are.equal(6, client.ns.Run.bossTotal("5"))
        local builtIn = client.ns.Entrances.get("4")
        assert.are.equal(0.46, builtIn.x)
        assert.are.equal("A cave at Lushwater Oasis", builtIn.detail)
        assert.are.equal(8, client.ns.Run.bossTotal("4"))
        client.ns.db.bossCounts = { ["4"] = 9 }
        assert.are.equal(9, client.ns.Run.bossTotal("4"))
    end)
end)

describe("sharing dungeon quests in a new group", function()
    local function party(auto, healQuests)
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20, questLog = {
            { "The Deadmines", true }, { "Red Silk Bandanas", false, 101 }, { "Oh Brother...", false, 102 },
            { "Secret Quest", false, 999 },
        } })
        local heal = world:addClient("Heally Mcheal", { level = 20, questLog = healQuests or {
            { "The Deadmines", true }, { "The Defias Brotherhood", false, 103 },
        } })
        for _, client in ipairs({ leader, heal }) do
            client.ns.db.noAutoShareQuests = not auto
        end
        world:advance(12)
        leader.party, leader.isLeader = { "Heally Mcheal", "No Addon" }, true
        heal.party = { "Tanky Mctank", "No Addon" }
        leader.ns.GroupView.track("5")
        leader:fire("GROUP_ROSTER_UPDATE")
        heal:fire("GROUP_ROSTER_UPDATE")
        world:advance(3)
        return world, leader, heal
    end

    it("shows who has which quests for the dungeon", function()
        local _, leader = party()
        local summary = leader.ns.QuestShare.summary("5")
        assert.are.equal(3, summary.mine)
        local counts = {}
        for _, member in ipairs(summary.members) do
            counts[member.name] = member.count or "?"
        end
        assert.are.same({ ["Heally Mcheal"] = 1, ["No Addon"] = "?" }, counts)
        assert.are.same({ "The Defias Brotherhood" }, summary.theyHave)
        leader:slash("/dq")
        assert.is_not_nil(leader:findText("^3 quests$"))
        assert.is_not_nil(leader:findText("^1 quest$"))
        assert.is_nil(leader:findText("^no addon$"))
    end)

    it("asks the party for their quest lists again after a /reload", function()
        local world, leader = party()
        local saved = leader:logout()
        local again = world:addClient("Tanky Mctank", { level = 20, saved = saved, questLog = leader.questLog,
            beforeLogin = function(c)
                c.party, c.isLeader = { "Heally Mcheal", "No Addon" }, true
            end })
        again:fire("PLAYER_ENTERING_WORLD")
        world:advance(20)
        local counts = {}
        for _, member in ipairs(again.ns.QuestShare.summary("5").members) do
            counts[member.name] = member.count or "?"
        end
        assert.are.equal(1, counts["Heally Mcheal"])
    end)

    it("shows the line under a member's name a size smaller, however often the window refreshes", function()
        local _, leader = party()
        leader:slash("/dq")
        for _ = 1, 10 do
            leader.ns.Window.refresh()
        end
        local card = leader.ns.WindowParts.slots[1]
        local _, nameSize = leader.ns.DS:GetFont("body"):GetFont()
        assert.is_true(card.shown)
        assert.are.equal(nameSize - 1, card.lines[2].fontSize)
        assert.is_nil(card.lines[1].fontSize)
    end)

    it("says in red where the distance goes when a member is offline", function()
        local _, leader = party()
        leader.offline["Heally Mcheal"] = true
        leader:slash("/dq")
        leader.ns.Window.refresh()
        local W = leader.ns.WindowParts
        local card
        for _, slot in ipairs(W.slots) do
            if slot.name.text == "Heally Mcheal" then
                card = slot
            end
        end
        assert.are.equal("offline", card.distance.text)
        assert.is_true(card.distance.shown)
        for _, slot in ipairs(W.slots) do
            if slot ~= card and slot.name.text == "Tanky Mctank" then
                assert.are_not.equal("offline", slot.distance.text)
            end
        end
    end)

    it("shows the group card before the addon knows the player's own name", function()
        local _, leader = party()
        leader.ns.selfName = nil
        leader:slash("/dq")
        assert.is_true(leader.ns.Window.isShown())
    end)

    it("shares from the window and folds the quest progress out in its own panel", function()
        local world, leader = party()
        leader:slash("/dq")
        leader:click("Button", "Share my quests")
        world:advance(5)
        assert.are.same({ 101, 102 }, leader.pushed)
        assert.is_true(leader.ns.ProgressWindow.isShown())
        local quests = leader:findText("^QUESTS$").parent
        quests.scripts.OnClick(quests)
        assert.is_not_nil(leader:findText("^Red Silk Bandanas$"))
        leader:click("Button", "Quest progress")
        assert.is_nil(leader:findText("^Red Silk Bandanas$"))
    end)

    it("shares every shareable quest with one click, one at a time", function()
        local world, leader = party()
        leader:slash("/dq")
        leader:click("Button", "Share my quests")
        world:advance(5)
        assert.are.same({ 101, 102 }, leader.pushed)
        assert.is_true(leader:said("Sharing 2 quests for The Deadmines with your group"))
    end)

    it("shares by itself the quests a member lacks, once", function()
        local world, leader, heal = party(true)
        heal.ns.GroupView.track("5")
        heal:fire("GROUP_ROSTER_UPDATE")
        world:advance(12)
        assert.are.same({ 101, 102 }, leader.pushed)
        assert.are.same({ 103 }, heal.pushed)
        leader:fire("GROUP_ROSTER_UPDATE")
        world:advance(12)
        assert.are.same({ 101, 102 }, leader.pushed)
    end)

    it("leaves a quest to one holder, and shares nothing everyone has", function()
        local world, leader, heal = party(true, {
            { "The Deadmines", true }, { "Red Silk Bandanas", false, 101 },
        })
        leader.unitQuests["No Addon"] = { [101] = true, [102] = true }
        heal.unitQuests["No Addon"] = { [101] = true }
        heal.ns.GroupView.track("5")
        heal:fire("GROUP_ROSTER_UPDATE")
        world:advance(12)
        assert.are.same({ 102 }, leader.pushed)
        assert.are.same({}, heal.pushed)
    end)

    it("shares a quest itself once the member who held it first has left", function()
        local world, leader, heal = party(true, {
            { "The Deadmines", true }, { "Red Silk Bandanas", false, 101 },
        })
        leader.unitQuests["No Addon"] = { [101] = true, [102] = true }
        heal.unitQuests["No Addon"] = { [101] = true }
        heal.ns.GroupView.track("5")
        heal:fire("GROUP_ROSTER_UPDATE")
        world:advance(12)
        assert.are.same({ 102 }, leader.pushed)
        leader.party = { "No Addon", "New Member" }
        leader.unitQuests["New Member"] = {}
        leader:fire("GROUP_ROSTER_UPDATE")
        world:advance(12)
        assert.are.same({ 102, 101, 102 }, leader.pushed)
    end)

    local function fill(world, leader, heal)
        leader.party = { "Heally Mcheal", "No Addon", "Ann Addonless", "Bo Addonless" }
        heal.party = { "Tanky Mctank", "No Addon", "Ann Addonless", "Bo Addonless" }
        leader:fire("GROUP_ROSTER_UPDATE")
        heal:fire("GROUP_ROSTER_UPDATE")
        world:advance(12)
    end

    it("asks the party once to share, when someone has no Forever Groups, by one player only", function()
        local world, leader, heal = party(true)
        heal.ns.GroupView.track("5")
        heal:fire("GROUP_ROSTER_UPDATE")
        world:advance(12)
        local function asks(client)
            local n = 0
            for _, w in ipairs(client.whispers) do
                if w.chatType == "PARTY" and w.text:find("Anyone have quests for The Deadmines", 1, true) then
                    n = n + 1
                end
            end
            return n
        end
        assert.are.equal(0, asks(heal) + asks(leader))
        fill(world, leader, heal)
        assert.are.equal(1, asks(heal) + asks(leader))
        heal:fire("GROUP_ROSTER_UPDATE")
        leader:fire("GROUP_ROSTER_UPDATE")
        world:advance(12)
        assert.are.equal(1, asks(heal) + asks(leader))
    end)

    local function askedIn(client)
        local n = 0
        for _, w in ipairs(client.whispers) do
            if w.chatType == "PARTY" and w.text:find("Anyone have quests", 1, true) then
                n = n + 1
            end
        end
        return n
    end

    it("neither asks nor shares again after a /reload while WoW reports no group for a moment", function()
        local world, leader, heal = party(true)
        fill(world, leader, heal)
        assert.are.equal(1, askedIn(heal) + askedIn(leader))
        local pushed = #leader.pushed
        assert.is_true(pushed > 0)
        local saved = leader:logout()
        local again = world:addClient("Tanky Mctank", { level = 20, saved = saved, questLog = leader.questLog,
            loading = true })
        again:fire("GROUP_ROSTER_UPDATE")
        again.party, again.isLeader = { "Heally Mcheal", "No Addon", "Ann Addonless", "Bo Addonless" }, true
        again:fire("PLAYER_ENTERING_WORLD")
        again.ns.GroupView.track("5")
        again:fire("GROUP_ROSTER_UPDATE")
        world:advance(20)
        assert.are.same({}, again.pushed)
        assert.are.equal(0, askedIn(again))
    end)

    it("does not ask after seeing a boss die, nor share again after a /reload", function()
        local world, leader, heal = party(true)
        heal.ns.Run.current = function()
            return { dungeon = "5", kills = 1 }
        end
        heal.ns.GroupView.track("5")
        heal:fire("GROUP_ROSTER_UPDATE")
        world:advance(12)
        assert.are.equal(0, askedIn(heal))
        assert.are.same({ 101, 102 }, leader.pushed)
        local saved = leader:logout()
        local again = world:addClient("Tanky Mctank", { level = 20, saved = saved, questLog = leader.questLog,
            beforeLogin = function(c)
                c.party, c.isLeader = { "Heally Mcheal", "No Addon" }, true
            end })
        world:advance(12)
        again.ns.GroupView.track("5")
        again:fire("GROUP_ROSTER_UPDATE")
        world:advance(12)
        assert.are.same({}, again.pushed)
        assert.are.equal(0, askedIn(again))
    end)

    it("lets a player who joins a run under way ask for quests too", function()
        local world, leader, heal = party(true)
        fill(world, leader, heal)
        assert.are.equal(1, askedIn(leader))
        leader.ns.Run.current = function()
            return { dungeon = "5", kills = 1 }
        end
        local new = world:addClient("Aaa Newcomer", { level = 20, questLog = {} })
        world:advance(12)
        leader.party = { "Heally Mcheal", "No Addon", "Ann Addonless", "Aaa Newcomer" }
        new.party = { "Tanky Mctank", "Heally Mcheal", "No Addon", "Ann Addonless" }
        leader:fire("GROUP_ROSTER_UPDATE")
        new.ns.GroupView.track("5")
        new:fire("GROUP_ROSTER_UPDATE")
        world:advance(15)
        assert.are.equal(1, askedIn(new))
        assert.are.equal(1, askedIn(leader))
        assert.are.equal(0, askedIn(heal))
    end)

    it("shares again with a player who was too far away, once they come closer", function()
        local world, leader = party(true)
        for _ = 1, 40 do
            if #leader.pushed > 0 then
                break
            end
            world:advance(0.25)
        end
        assert.are.same({ 101 }, leader.pushed)
        leader:system(string.format(leader.env.ERR_QUEST_PUSH_TOO_FAR_S, "No Addon"))
        world:advance(5)
        assert.are.same({ 101, 102 }, leader.pushed)
        world:advance(16)
        assert.are.same({ 101, 102, 101 }, leader.pushed)
    end)

    local function laterQuest(world, leader)
        world:advance(12)
        assert.are.same({ 101, 102 }, leader.pushed)
        table.insert(leader.questLog, 2, { "Undying Laborer", false, 104 })
        leader:fire("QUEST_LOG_UPDATE")
        world:advance(40)
    end

    it("shares nothing by itself when someone leaves and WoW says a member without the addon lacks a quest", function()
        local world, leader, heal = party(true)
        laterQuest(world, leader)
        leader.party, heal.party = { "No Addon" }, {}
        leader:fire("GROUP_ROSTER_UPDATE")
        heal:fire("GROUP_ROSTER_UPDATE")
        world:advance(12)
        assert.are.same({ 101, 102 }, leader.pushed)
    end)

    it("shares nothing by itself when someone leaves and a Forever Groups member's list lacks a quest", function()
        local world, leader = party(true)
        laterQuest(world, leader)
        leader.party = { "Heally Mcheal" }
        leader:fire("GROUP_ROSTER_UPDATE")
        world:advance(12)
        assert.are.same({ 101, 102 }, leader.pushed)
    end)

    it("shares again with a player who joins later", function()
        local world, leader = party(true)
        world:advance(12)
        assert.are.same({ 101, 102 }, leader.pushed)
        leader.party = { "Heally Mcheal", "No Addon", "New Dps" }
        leader:fire("GROUP_ROSTER_UPDATE")
        world:advance(12)
        assert.are.same({ 101, 102, 101, 102 }, leader.pushed)
    end)
end)

describe("the group card", function()
    it("shows the spec of members without the addon by inspecting them out of combat, near ones first", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        world:advance(12)
        leader.party, leader.isLeader = { "Vaielia Poisonblade", "Far Mage" }, true
        leader.partyClasses = { ["Vaielia Poisonblade"] = "ROGUE", ["Far Mage"] = "MAGE" }
        leader.inspectTalents["Vaielia Poisonblade"] = { { 1000, 4 }, { 5000, 8 } }
        leader.inspectTalents["Far Mage"] = { { 5000, 6 } }
        leader.farAway["Far Mage"] = true
        leader.inCombat = true
        leader.ns.GroupView.track("5")
        leader:fire("GROUP_ROSTER_UPDATE")
        world:advance(5)
        assert.are.same({}, leader.inspects)
        leader.inCombat = false
        world:advance(5)
        assert.are.same({ "Vaielia Poisonblade", "Far Mage" }, leader.inspects)
        leader:slash("/dq")
        assert.is_not_nil(leader:findText("Combat/Assassination$"))
        assert.is_true(leader:logged("inspected Vaielia Poisonblade: ROGUE2 %(%d+ trees, %d+ nodes, 12 ranks%)"))
        assert.are.same({ "Fire" }, leader.ns.Spec.treesOf("Far Mage"))
        world:advance(30)
        assert.are.same({ "Vaielia Poisonblade", "Far Mage" }, leader.inspects)
    end)

    it("inspects a member once more after a /reload, also one whose spec it kept", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        world:advance(12)
        leader.ns.Spec.learn("Vaielia Poisonblade", "ROGUE", { 4, 8, 0 })
        local saved = leader:logout()
        local again = world:addClient("Tanky Mctank", { level = 20, saved = saved })
        again.party, again.isLeader = { "Vaielia Poisonblade" }, true
        again.partyClasses = { ["Vaielia Poisonblade"] = "ROGUE" }
        again.inspectTalents["Vaielia Poisonblade"] = { { 9000, 12 } }
        world:advance(12)
        again.ns.GroupView.track("5")
        again:fire("GROUP_ROSTER_UPDATE")
        world:advance(5)
        assert.are.same({ "Vaielia Poisonblade" }, again.inspects)
        assert.are.same({ "Subtlety" }, again.ns.Spec.treesOf("Vaielia Poisonblade"))
    end)

    it("does not inspect a member who told their points and item level over the party channel", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        world:advance(12)
        leader.party, leader.isLeader = { "Swole Mcg" }, true
        leader.partyClasses = { ["Swole Mcg"] = "WARRIOR" }
        leader.inspectTalents["Swole Mcg"] = { { 9000, 12 } }
        leader.ns.Spec.onMessage("Swole Mcg", "v1|SP|WARRIOR|0/12/0")
        leader.ns.ItemLevel.onMessage("Swole Mcg", "v1|IL|27")
        leader.ns.GroupView.track("5")
        leader:fire("GROUP_ROSTER_UPDATE")
        world:advance(5)
        assert.are.same({}, leader.inspects)
        assert.are.same({ "Fury" }, leader.ns.Spec.treesOf("Swole Mcg"))
    end)

    it("shows each member's item level at the top right, where they are at the top left, and in the tooltip",
        function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20, itemLevel = 24 })
        world:advance(12)
        leader.party, leader.isLeader = { "Vaielia Poisonblade", "Swole Mcg", "Far Mage", "Heally Mcheal" }, true
        leader.partyClasses = { ["Vaielia Poisonblade"] = "ROGUE", ["Swole Mcg"] = "WARRIOR", ["Far Mage"] = "MAGE",
            ["Heally Mcheal"] = "PRIEST" }
        leader.ns.ItemLevel.onMessage("Heally Mcheal", "v1|IL|22")
        leader.inspectTalents["Vaielia Poisonblade"] = { { 1000, 4 } }
        leader.inspectItemLevels["Vaielia Poisonblade"] = 31
        leader.inspectTalents["Swole Mcg"] = { { 9000, 12 } }
        leader.inspectItemLevels["Swole Mcg"] = 40
        leader.farAway["Far Mage"] = true
        leader.ns.Spec.onMessage("Swole Mcg", "v1|SP|WARRIOR|0/12/0")
        leader.ns.GroupView.track("5")
        leader:fire("GROUP_ROSTER_UPDATE")
        world:advance(12)
        assert.are.same({ "Vaielia Poisonblade", "Swole Mcg", "Heally Mcheal", "Far Mage" }, leader.inspects)
        leader:slash("/dq")
        local level = leader:findText("^ilvl 31$")
        assert.is_not_nil(level)
        assert.is_not_nil(leader:findText("^ilvl 40$"))
        assert.is_not_nil(leader:findText("^ilvl 24$"))
        local card = level.parent.parent
        assert.are.equal("BOTTOMRIGHT", card.levelPill.point[1])
        assert.is_true(card.status.shown)
        assert.are.equal("BOTTOMLEFT", card.status.point[1])
        local hover = card.memberHover
        hover.scripts.OnEnter(hover)
        assert.are.equal("Vaielia Poisonblade", leader.env.GameTooltip.text)
        assert.are.same({ "Item level 31" }, leader.env.GameTooltip.lines)
        local far
        for _, other in ipairs(leader.ns.WindowParts.ui.groupPanel.cards) do
            if other.memberHover and other.memberHover.member and other.memberHover.member.name == "Far Mage" then
                far = other
            end
        end
        assert.is_false(far.levelPill.shown)
        far.memberHover.scripts.OnEnter(far.memberHover)
        assert.are.equal("Item level not known yet", leader.env.GameTooltip.lines[1])
    end)

    it("tells the party its item level, and learns a member's from theirs", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20, itemLevel = 24 })
        world:advance(12)
        leader.party, leader.isLeader = { "Swole Mcg" }, true
        leader.inCombat = true
        leader:fire("GROUP_ROSTER_UPDATE")
        world:advance(4)
        local told
        for _, sent in ipairs(leader.sent) do
            if sent == "v1|IL|24" then
                told = sent
            end
        end
        assert.is_not_nil(told)
        assert.is_true(leader.ns.ItemLevel.onMessage("Swole Mcg", "v1|IL|38"))
        assert.are.equal(38, leader.ns.ItemLevel.of("Swole Mcg"))
        assert.is_true(leader.ns.ItemLevel.onMessage("Swole Mcg", "v1|IL|lots"))
        assert.are.equal(38, leader.ns.ItemLevel.of("Swole Mcg"))
    end)

    it("shows where the others are once you are inside", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        local member = world:addClient("Heally Mcheal", { level = 20 })
        world:advance(12)
        leader.party, leader.isLeader = { "Heally Mcheal", "No Addon" }, true
        member.party = { "Tanky Mctank", "No Addon" }
        leader.ns.GroupView.track("5")
        member.ns.GroupView.track("5")
        member.positions.player = { 1436, 0.426, 0.900 }
        leader:fire("GROUP_ROSTER_UPDATE")
        member:fire("GROUP_ROSTER_UPDATE")
        leader.inInstance, leader.instanceName = true, "The Deadmines"
        leader:fire("PLAYER_ENTERING_WORLD")
        world:advance(10)
        leader:slash("/dq")
        assert.is_not_nil(leader:findText("^Inside$"))
        assert.is_not_nil(leader:findText("^%d+ yd$"))
        assert.is_nil(leader:findText("^no addon$"))
        assert.is_nil(leader:findText("^unknown$"))

        member.inInstance, member.instanceName = true, "The Deadmines"
        member:fire("PLAYER_ENTERING_WORLD")
        world:advance(10)
        assert.is_nil(leader:findText("^%d+ yd$"))
        assert.is_not_nil(leader:findText("^Inside$"))

        leader.visible.party2 = true
        world:advance(1)
        assert.is_nil(leader:findText("^Inside$"))
        leader.visible.party2 = nil
        leader.positions.player, leader.positions.party2 = { 310, 0.5, 0.5 }, { 310, 0.6, 0.4 }
        world:advance(1)
        assert.is_nil(leader:findText("^Inside$"))
    end)

    it("shows the group with the leader's crown and its actions", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20, class = "WARRIOR",
            talents = { { 9500, 5 } } })
        for _, listing in ipairs({ { "Heal", "H" }, { "Dps A", "D" }, { "Dps B", "D" }, { "Dps C", "D" } }) do
            world:list(listing[1], listing[2], 799, 20, 300)
        end
        world:advance(30)
        leader.positions.player = { 1436, 0.426, 0.700 }
        leader:slash("/dq join tank dm")
        world:advance(2)
        for _, name in ipairs({ "Heal", "Dps A", "Dps B", "Dps C" }) do
            leader:joins(name)
        end
        world:advance(2)
        leader:slash("/dq")
        assert.is_nil(leader:find("Button", "Dungeons", leader:frame("ForeverGroupsFrame")))
        assert.is_nil(leader:find("Button", "Quests", leader:frame("ForeverGroupsFrame")))
        assert.is_false(leader.ns.WindowParts.roleToggles.T.enabled)
        assert.are.equal("connected", leader.ns.WindowParts.ui.connectionBar.info.state)
        assert.is_truthy(leader.ns.WindowParts.ui.connectionBar.label.text:find("^%d+ looking$"))
        assert.is_not_nil(leader:findText("^Your group$"))
        local panel = leader.ns.WindowParts.ui.groupPanel
        local crowns = 0
        for _, card in ipairs(panel.cards) do
            crowns = crowns + (card.leaderCrown and card.leaderCrown.shown and 1 or 0)
        end
        assert.are.equal(1, crowns)
        assert.is_true(leader:find("Button", "Waypoint to entrance").enabled)
        assert.is_false(leader:find("Button", "Share my quests").enabled)
        assert.is_true(leader:find("Button", "Ask for quests").enabled)
    end)
end)

describe("the tab on WoW's Group Finder", function()
    local function finder(client)
        local env = client.env
        local parent = env.CreateFrame("Frame", "LFGParentFrame", env.UIParent)
        parent.WhoListingTab = env.CreateFrame("Frame", nil, parent)
        env.HideUIPanel = function(frame)
            client.hiddenPanel = frame
        end
        return parent
    end

    it("appears once WoW's Group Finder loads, under its tabs, and opens the Forever Groups window", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20 })
        world:advance(30)
        local parent = finder(client)
        client:fire("ADDON_LOADED", "Blizzard_GroupFinder_VanillaStyle")
        local tab = client.ns.FinderTab.tab()
        assert.is_not_nil(tab)
        assert.are.equal(parent, tab.parent)
        assert.are.equal("LargeSideTabButtonTemplate", tab.template)
        assert.are.same({ "TOPLEFT", parent.WhoListingTab, "BOTTOMLEFT", 0, -2 }, tab.point)
        tab.mouseUpHandler(tab, "LeftButton", true)
        assert.is_true(client:frame("ForeverGroupsFrame").shown)
        assert.are.equal(parent, client.hiddenPanel)
    end)

    it("goes under LFGForever's tab when that one is there", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20 })
        world:advance(30)
        local parent = finder(client)
        local other = client.env.CreateFrame("Frame", "LFGForeverBlizzardTab", parent)
        client:fire("ADDON_LOADED", "Blizzard_GroupFinder_VanillaStyle")
        assert.are.same({ "TOPLEFT", other, "BOTTOMLEFT", 0, -2 }, client.ns.FinderTab.tab().point)
    end)
end)
