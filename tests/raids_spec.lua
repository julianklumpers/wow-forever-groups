local World = require("tests.helpers.wowmock")
local Raids = require("core.raids")

local CONNECT = 30

local function plain(text)
    return (string.gsub(string.gsub(text, "|c%x%x%x%x%x%x%x%x", ""), "|r", ""))
end

describe("the raids", function()
    it("follow Onyxia's attunement step by step, a step done once its last quest is", function()
        local done = {}
        local function isDone(quest)
            return done[quest] == true
        end
        local progress = Raids.attunementProgress("onyxia", "Alliance", isDone)
        assert.are.equal(1, progress.current)
        assert.is_false(progress.started)
        done[4182] = true
        progress = Raids.attunementProgress("onyxia", "Alliance", isDone)
        assert.are.equal(1, progress.current)
        assert.is_true(progress.started)
        done[4224] = true
        progress = Raids.attunementProgress("onyxia", "Alliance", isDone)
        assert.are.equal(2, progress.current)
        assert.is_true(progress.done[1])
        progress = Raids.attunementProgress("onyxia", "Horde", isDone, function(quest)
            return quest == 4903
        end)
        assert.are.equal(1, progress.current)
        assert.is_true(progress.started)
        assert.are.equal(5, #progress.steps)
        assert.is_nil(Raids.attunementProgress("hyjal", "Horde", isDone))
    end)

    it("count each attunement step's quests done, all of a step done once its last quest is", function()
        local done = { [4182] = true, [4183] = true }
        local function isDone(quest)
            return done[quest] == true
        end
        local progress = Raids.attunementProgress("onyxia", "Alliance", isDone, function(quest)
            return quest == 4184
        end)
        assert.are.same({ 2, 0, 0, 0 }, progress.count)
        assert.are.same({ quest = 4183, done = true, on = false }, progress.quests[1][2])
        assert.are.same({ quest = 4184, done = false, on = true }, progress.quests[1][3])
        done = { [4322] = true }
        progress = Raids.attunementProgress("onyxia", "Alliance", isDone)
        assert.are.same({ 0, 5, 0, 0 }, progress.count)
        assert.is_true(progress.quests[2][1].done)
    end)

    it("cut their picture to a card's shape from its middle", function()
        local file, crop = Raids.art("hyjal", 2.415)
        assert.are.equal(131847, file)
        assert.are.same({ 0.02, 0.98, 0.27, 0.80 }, crop)
        file, crop = Raids.art("onyxia", 2 * 2.089)
        assert.are.equal(131863, file)
        assert.are.same({ 0.03, 0.97, 0.35, 0.65 }, { crop[1], crop[2], tonumber(string.format("%.2f", crop[3])),
            tonumber(string.format("%.2f", crop[4])) })
        file, crop = Raids.art("onyxia", 2.089 / 2)
        assert.are.equal(131863, file)
        assert.are.same({ 0.265, 0.735 }, { tonumber(string.format("%.3f", crop[1])),
            tonumber(string.format("%.3f", crop[2])) })
        assert.is_nil(Raids.art("hyjal", 0))
    end)

    it("ask for Onyxia's attunement by faction, and for none elsewhere", function()
        local done = { [6602] = true }
        local function isDone(quest)
            return done[quest] == true
        end
        assert.is_true(Raids.attuned("onyxia", "Horde", isDone))
        assert.is_false(Raids.attuned("onyxia", "Alliance", isDone))
        assert.is_true(Raids.attuned("hyjal", "Alliance", isDone))
        assert.is_nil(Raids.attuned("onyxia", nil, isDone))
    end)
end)

describe("the Raids tab", function()
    local function open(world, opts)
        local client = world:addClient("Solo Player", opts or { level = 60 })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("Button", "Raids")
        world:advance(1)
        return client
    end

    local function raidWorld()
        local world = World.new()
        world.raidActivities = World.RAID_ACTIVITIES
        return world
    end

    local function ready(client, raid)
        client.ns.charDb.raid = raid
        client:click("CheckButton", "DPS")
        client.ns.Window.refresh()
    end

    it("says the raids are not open while WoW's Group Finder does not list them", function()
        local world = World.new()
        local client = open(world)
        assert.are.equal("raids", client.ns.charDb.tab)
        assert.is_not_nil(client:findText("^Hyjal Summit$"))
        assert.is_nil(client:findText("open on 9 December"))
        assert.is_nil(client:findText("opens on 9 December"))
        ready(client, "hyjal")
        assert.is_not_nil(client:findText("^This raid opens on 9 December%."))
        ready(client, "ubrs")
        assert.is_nil(client:findText("opens on 9 December"))
        ready(client, "hyjal")
        assert.is_false(client.ns.WindowParts.ui.join.enabled)
        local ok, why = client.ns.RaidFinder.start({ raid = "hyjal", roles = "D" })
        assert.is_false(ok)
        assert.are.equal("WoW's Group Finder does not list this raid yet", why)
    end)

    it("finds the raids among the Group Finder's activities and reads who lists for them", function()
        local world = raidWorld()
        world:list("Hs Heal", "H", 1987, 60)
        world:list("Ony Dps", "D", 838, 60)
        local id = world:listGroup("Hs Lead", 1987, { T = 0, H = 0, D = 0 })
        world.listings[id].numMembers = 12
        world.listings[id].level = 60
        local client = open(world)
        ready(client, "hyjal")
        assert.are.equal(1987, client.ns.LfgList.raidActivity("hyjal"))
        assert.are.equal("The Barrow Deeps", client.ns.Raids.name("barrow"))
        local found = {}
        for _, listing in ipairs(client.ns.LfgList.raidListings()) do
            found[listing.name] = listing.raids[1]
        end
        assert.are.same({ ["Hs Heal"] = "hyjal", ["Ony Dps"] = "onyxia", ["Hs Lead"] = "hyjal" }, found)
        local groups = client.ns.QueueWindow.groupFinderGroups("raids")
        assert.are.equal(1, #groups)
        assert.are.equal(8, groups[1].open)
        local players = client.ns.QueueWindow.groupFinderPlayers("raids")
        assert.are.equal(1, #players)
        assert.are.equal("Hs Heal", players[1].name)
        assert.is_true(client.ns.WindowParts.ui.join.enabled)
        assert.are.equal("DPS  ·  Hyjal Summit  ·  Joining", plain(client.ns.WindowParts.ui.joinSummary.text))
        assert.is_not_nil(client:findText("^1 raid group has room for you$"))
    end)

    it("lists the player for the raid, asks the fullest group's leader and joins when invited", function()
        local world = raidWorld()
        local small = world:listGroup("Small Lead", 1987, { T = 0, H = 0, D = 0 })
        world.listings[small].numMembers = 6
        local big = world:listGroup("Big Lead", 1987, { T = 0, H = 0, D = 0 })
        world.listings[big].numMembers = 15
        local client = open(world)
        ready(client, "hyjal")
        client:click("Button", "FIND GROUP")
        world:advance(2)
        assert.is_true(client.ns.RaidFinder.isActive())
        local asked = client.whispers[#client.whispers]
        assert.are.equal("Big Lead", asked.target)
        assert.is_truthy(asked.text:find("could you invite me for Hyjal Summit", 1, true), asked.text)
        client:press("W")
        assert.is_true(client.listed)
        assert.are.same({ 1987 }, client.listingArgs[1].activityIDs)
        client:invitedBy("Big Lead")
        world:advance(1)
        assert.are.same({ "Big Lead" }, client.party)
        assert.is_false(client.ns.RaidFinder.isActive())
        assert.is_true(client:said("Joined Big Lead's raid"))
    end)

    it("does not ask a raid leader who said no again for a quarter of an hour", function()
        local world = raidWorld()
        world:listGroup("Big Lead", 1987, { T = 0, H = 0, D = 0 })
        world.listings[#world.listings].numMembers = 15
        local client = open(world)
        ready(client, "hyjal")
        client:click("Button", "FIND GROUP")
        world:advance(2)
        assert.are.equal("Big Lead", client.whispers[#client.whispers].target)
        client:whisperFrom("Big Lead", "no sorry, full")
        world:advance(6 * 60)
        assert.is_true(client.ns.Apply.recentlyAsked("Big Lead"))
    end)

    it("asks the leader of a raid that posted in the LookingForGroup channel for the player's role", function()
        local world = raidWorld()
        local client = open(world)
        ready(client, "hyjal")
        client.guids["Player-1-Raid Poster"] = "WARRIOR"
        client:fire("CHAT_MSG_CHANNEL", "LFM Hyjal 12/20 need dps", "Raid Poster", "", "4. LookingForGroup 31", "",
            "", 26, 4, "LookingForGroup 31", 0, 1, "Player-1-Raid Poster")
        local groups = client.ns.QueueWindow.groupFinderGroups("raids")
        assert.are.equal(1, #groups)
        assert.are.equal(8, groups[1].open)
        client:click("Button", "FIND GROUP")
        world:advance(2)
        local asked = client.whispers[#client.whispers]
        assert.are.equal("Raid Poster", asked.target)
        assert.is_truthy(asked.text:find("could you invite me for Hyjal Summit", 1, true), asked.text)
    end)

    it("joins a listed raid's leader who invites without being asked, but no stranger", function()
        local world = raidWorld()
        local id = world:listGroup("Hs Lead", 1987, { T = 0, H = 0, D = 0 })
        world.listings[id].numMembers = 20
        local other = world:listGroup("Other Lead", 1987, { T = 0, H = 0, D = 0 })
        world.listings[other].numMembers = 10
        local client = open(world)
        ready(client, "hyjal")
        client:click("Button", "FIND GROUP")
        world:advance(2)
        client:invitedBy("Some Stranger")
        world:advance(1)
        assert.are.same({}, client.party)
        assert.is_true(client.ns.RaidFinder.isActive())
        client:invitedBy("Hs Lead")
        world:advance(1)
        assert.are.same({ "Hs Lead" }, client.party)
        assert.is_false(client.ns.RaidFinder.isActive())
    end)

    it("does not ask a group whose places per role have none for the player's role", function()
        local world = raidWorld()
        local id = world:listGroup("Healer Lead", 838, { T = 0, H = 2, D = 0 })
        world.listings[id].numMembers = 30
        world.listings[id].counts = { TANK = 3, HEALER = 5, DAMAGER = 22, TANK_REMAINING = 0, HEALER_REMAINING = 2,
            DAMAGER_REMAINING = 0 }
        local client = open(world)
        ready(client, "onyxia")
        client:click("Button", "FIND GROUP")
        world:advance(2)
        assert.are.equal(0, #client.whispers)
        assert.are.equal(0, #client.ns.RaidFinder.groupsWithRoom("onyxia", "D"))
        assert.are.equal(1, #client.ns.RaidFinder.groupsWithRoom("onyxia", "H"))
    end)

    it("count a group without WoW's places per role as having room for any role", function()
        local world = raidWorld()
        local id = world:listGroup("Hs Lead", 1987, { T = 0, H = 0, D = 0 })
        world.listings[id].numMembers = 8
        world.listings[id].level = 60
        world.listings[id].counts = { TANK = 2, HEALER = 0, DAMAGER = 6 }
        local client = open(world)
        ready(client, "hyjal")
        client:click("Button", "FIND GROUP")
        world:advance(2)
        assert.are.equal(12, client.ns.LfgList.raidListings()[1].open)
        assert.are.equal(1, #client.ns.RaidFinder.groupsWithRoom("hyjal", "D"))
    end)

    it("shows Onyxia's Lair as needing its attunement until its quest is done", function()
        local world = raidWorld()
        local client = open(world)
        client.env.UnitFactionGroup = function()
            return "Horde"
        end
        client.env.C_QuestLog.IsQuestFlaggedCompleted = function()
            return false
        end
        client.ns.charDb.raid = "onyxia"
        client.ns.Window.refresh()
        assert.is_not_nil(client:findText("^Attunement needed$"))
        assert.is_false(client.ns.RaidFinder.attuned("onyxia"))
        client.env.C_QuestLog.IsQuestFlaggedCompleted = function(quest)
            return quest == 6602
        end
        assert.is_true(client.ns.RaidFinder.attuned("onyxia"))
    end)

    it("shows Barrow Deeps' key item, whether the player has it, and its typical raid", function()
        local world = World.new()
        local client = open(world)
        local held = 0
        client.env.C_Item = {
            GetItemCount = function(item, bank)
                return (item == 277136 and bank) and held or 0
            end,
        }
        ready(client, "barrow")
        assert.is_not_nil(client:findText("^The prison wing needs the Brooch of the Wardens%.$"))
        assert.is_not_nil(client:findText("^Opens the Vord'anaar Prison"))
        local key = client.ns.WindowParts.ui.raidDetail.key
        assert.are.equal("0/1", key.state.text)
        assert.is_not_nil(client:findText("^Typical raid$"))
        assert.is_not_nil(client:findText("^Three doors: Mount Hyjal"))
        held = 1
        client.ns.Window.refresh()
        assert.are.equal("1/1", key.state.text)
        client.ns.charDb.raid = "hyjal"
        client.ns.Window.refresh()
        assert.is_false(key.shown)
        assert.is_not_nil(client:findText("^Typical raid$"))
    end)

    it("shows Onyxia's attunement while it is still to do: where it starts, the steps and how far", function()
        local world = World.new()
        local client = open(world)
        client.env.UnitFactionGroup = function()
            return "Alliance"
        end
        client.completedQuests = {}
        ready(client, "onyxia")
        assert.is_not_nil(client:findText("^Talk to Helendis Riverhorn$"))
        assert.is_not_nil(client:findText("^Not started$"))
        assert.is_not_nil(client:findText("^Dragonkin Menace$"))
        assert.is_not_nil(client:findText("^Marshal Windsor$"))
        assert.is_not_nil(client:findText("^Blackrock Depths$"))
        assert.is_nil(client:findText("^Onyxia$"))
        local W = client.ns.WindowParts
        assert.is_nil(client:findText("^This raid opens on 9 December"))
        assert.are.same({ false, false, false }, { W.ui.raidDetail.subtitle.shown, W.ui.raidDetail.where.shown,
            W.ui.raidDetail.waypoint.shown })
        client:click("Button", "Lead")
        assert.is_false(W.ui.raidCompose.shown)
        assert.is_false(W.ui.raidLoot.shown)
        assert.is_true(W.ui.raidDetail.attune.shown)
        client:click("Button", "Join")
        assert.is_not_nil(client:findText("^0/7$"))
        assert.is_not_nil(client:findText("^START$"))
        assert.is_true(W.ui.raidDetail.attune.steps[1].list.shown)
        assert.is_false(W.ui.raidDetail.attune.steps[2].list.shown)
        client.completedQuests = { [4182] = true }
        client.ns.Window.refresh()
        assert.is_not_nil(client:findText("^1/7$"))
        assert.is_not_nil(client:findText("^YOU ARE HERE$"))
        assert.is_not_nil(client:findText("^Turned in$"))
        assert.is_not_nil(client:findText("^Next$"))
        client.completedQuests = { [4182] = true, [4224] = true }
        client.ns.Window.refresh()
        assert.is_not_nil(client:findText("^Step 2 of 4$"))
        assert.is_not_nil(client:findText("^7/7$"))
        assert.is_true(W.ui.raidDetail.attune.steps[2].list.shown)
        assert.is_nil(client:findText("^Talk to Helendis Riverhorn$"))
        client.env.UnitFactionGroup = function()
            return "Horde"
        end
        client.ns.Window.refresh()
        assert.is_not_nil(client:findText("^Talk to Warlord Goretooth$"))
        assert.is_not_nil(client:findText("^The Test of Skulls$"))
        assert.is_not_nil(client:findText("^Elite$"))
        assert.is_not_nil(client:findText("^Lower Blackrock Spire$"))
        assert.is_not_nil(client:findText("^Desolace → Western Plaguelands$"))
        assert.is_not_nil(client:findText("^Not started$"))
        client.env.UnitFactionGroup = function()
            return "Alliance"
        end
        client.completedQuests[6502] = true
        client.ns.Window.refresh()
        assert.is_nil(client:findText("^Dragonkin Menace$"))
        assert.is_not_nil(client:findText("^Onyxia$"))
        assert.is_true(W.ui.raidDetail.subtitle.shown)
        assert.is_not_nil(client:findText("^This raid opens on 9 December"))
    end)

    it("queues for an attunement step's dungeon at once, that dungeon alone", function()
        local world = World.new()
        world:list("Lbrs Tank", "TD", 812, 58)
        world:list("Lbrs Dps", "D", 812, 58)
        world:list("Brd Dps", "D", 811, 52)
        local client = open(world)
        client.env.UnitFactionGroup = function()
            return "Horde"
        end
        client.completedQuests = {}
        ready(client, "onyxia")
        assert.is_not_nil(client:findText("^2 looking$"))
        client:click("Button", "Queue up")
        world:advance(1)
        assert.are.equal("dungeons", client.ns.charDb.tab)
        assert.are.same({ "28" }, client.ns.engine.myEntry.dungeons)
        client:click("Button", "Raids")
        client:click("Button", "Queue up")
        assert.are.equal("dungeons", client.ns.charDb.tab)
        assert.are.same({ "28" }, client.ns.engine.myEntry.dungeons)
    end)

    it("finds a group for an elite attunement step's quests on the Quests tab, those alone", function()
        local world = World.new()
        local client = open(world)
        client.env.UnitFactionGroup = function()
            return "Horde"
        end
        client.completedQuests = {}
        ready(client, "onyxia")
        client:click("Button", "Find group", client.ns.WindowParts.ui.raidDetail.attune.steps[4])
        world:advance(1)
        assert.are.equal("quests", client.ns.charDb.tab)
        assert.is_true(client.ns.QuestQueue.isQueued())
        assert.are.same({ client.ns.QuestMatch.key(6570, client.ns.GroupQuests.size({ id = 6570 })) },
            client.ns.WindowParts.tickedQuestKeys())
    end)

    it("counts who looks for an attunement step's dungeon with the window opened on the Raids tab", function()
        local world = World.new()
        world:list("Lbrs Dps", "D", 812, 58)
        local client = world:addClient("Solo Player", { level = 30 })
        world:advance(CONNECT)
        client.env.UnitFactionGroup = function()
            return "Horde"
        end
        client.completedQuests = {}
        client.ns.charDb.tab, client.ns.charDb.raid = "raids", "onyxia"
        client:slash("/dq")
        world:advance(1)
        client.ns.Window.refresh()
        assert.is_not_nil(client:findText("^1 looking$"))
    end)

    it("search the attunement's dungeons before the raids, only while a chosen raid's still has one to do", function()
        local function firstSearch(raid, done)
            local world = raidWorld()
            local client = world:addClient("Solo Player", { level = 30 })
            world:advance(CONNECT)
            client.env.UnitFactionGroup = function()
                return "Horde"
            end
            client.completedQuests = done or {}
            client.ns.charDb.tab, client.ns.charDb.raid = "raids", raid
            client.searchCategories = {}
            client:slash("/dq")
            world:advance(1)
            return client.searchCategories[1]
        end
        assert.are.equal(2, firstSearch("onyxia"))
        assert.are.equal(114, firstSearch("hyjal"))
        assert.are.equal(114, firstSearch("onyxia", { [6602] = true }))
        assert.are.equal(114, firstSearch(nil))
    end)

    it("opens the Quests tab from an elite attunement step with none of its quests to queue", function()
        local world = World.new()
        local client = open(world)
        client.env.UnitFactionGroup = function()
            return "Horde"
        end
        client.completedQuests = { [6570] = true }
        ready(client, "onyxia")
        client:click("Button", "Find group", client.ns.WindowParts.ui.raidDetail.attune.steps[4])
        world:advance(1)
        assert.are.equal("quests", client.ns.charDb.tab)
        assert.is_false(client.ns.QuestQueue.isQueued())
    end)

    it("plan a leader's raid in groups of five spots, from the typical layout, per class when chosen", function()
        local world = raidWorld()
        local client = open(world)
        local Compose = client.ns.RaidCompose
        local mask = client.ns.Compose.maskOf
        assert.is_true(Compose.anyClass("onyxia"))
        assert.are.same({ total = 35, T = 3, H = 9, D = 23 }, Compose.planned("onyxia"))
        local spots = Compose.spots("onyxia")
        local kinds = {}
        for g = 1, 8 do
            kinds[g] = Compose.groupKind(spots, g) or "Open"
        end
        assert.are.same({ "Tanks", "Melee", "Melee", "Melee", "Open", "Casters", "Casters", "Ranged" }, kinds)
        local places = Compose.places("onyxia")
        assert.are.equal(40, #places)
        assert.are.same({ role = "T", mask = 0, prefer = "WARRIOR" }, places[1])
        assert.are.same({ role = "*", mask = 0 }, places[21])
        assert.is_false(Compose.setSpot("hyjal", 16, "T", { "WARRIOR" }))
        Compose.setAnyClass("hyjal", false)
        assert.are.same({ total = 15, T = 3, H = 4, D = 8 }, Compose.planned("hyjal"))
        assert.is_true(Compose.setSpot("hyjal", 16, "T", { "WARRIOR", "PALADIN" }))
        assert.is_false(Compose.setSpot("hyjal", 17, "T", { "MAGE" }))
        assert.is_true(Compose.setSpot("hyjal", 17, "H", {}))
        assert.is_true(Compose.setSpot("hyjal", 1, nil))
        assert.is_true(Compose.setRole("hyjal", 16, "H"))
        assert.is_true(Compose.setClasses("hyjal", 18, { "ROGUE" }))
        assert.is_true(Compose.setSpot("hyjal", 19, "T", client.ns.Compose.classesFor("T")))
        assert.are.same({ role = "T", mask = 0 }, Compose.spots("hyjal")[19])
        places = Compose.places("hyjal")
        assert.are.same({ role = "*", mask = 0 }, places[1])
        assert.are.same({ role = "H", mask = mask({ "PALADIN" }) }, places[16])
        assert.are.same({ role = "H", mask = 0 }, places[17])
        assert.are.same({ role = "D", mask = mask({ "ROGUE" }) }, places[18])
        Compose.clearAll("hyjal")
        assert.are.equal(0, Compose.planned("hyjal").total)
        Compose.startFromTypical("hyjal")
        assert.are.equal(15, Compose.planned("hyjal").total)
        assert.are.equal("Protection", Compose.specName("WARRIOR", "T"))
        assert.is_nil(Compose.specName("WARRIOR", "D"))
    end)

    it("show who is in the party on their spot, with their item level and the group's average", function()
        local world = raidWorld()
        local client = open(world, { level = 60, class = "WARRIOR", itemLevel = 61 })
        client.ns.ItemLevel.onMessage("Selune Brightleaf", "v1|IL|57")
        client.inCombat = true
        client.party, client.inGroup, client.isLeader = { "Selune Brightleaf", "Nyssa Blackthorn" }, true, true
        client.partyClasses = { ["Selune Brightleaf"] = "PRIEST", ["Nyssa Blackthorn"] = "MAGE" }
        client:fire("GROUP_ROSTER_UPDATE")
        client.ns.charDb.raid = "barrow"
        client.ns.Window.refresh()
        assert.is_not_nil(client:findText("^You$"))
        assert.is_not_nil(client:findText("^61$"))
        assert.is_not_nil(client:findText("^Selune Brightleaf$"))
        assert.is_not_nil(client:findText("^57$"))
        assert.is_not_nil(client:findText("^Nyssa Blackthorn$"))
        assert.is_not_nil(client:findText("^–$"))
        assert.is_not_nil(client:findText("^· 3 in the group · Average ilvl 59 · 2 of 3 known$"))
        local row = client:findText("^57$").parent
        row.scripts.OnEnter(row)
        assert.are.same({ "Item level 57" }, client.env.GameTooltip.lines)
    end)

    it("show the typical layout with Any class and the leader's own spots with Choose classes", function()
        local world = raidWorld()
        local client = open(world)
        ready(client, "barrow")
        client:click("Button", "Lead")
        assert.is_not_nil(client:findText("^10 spots · any class$"))
        assert.is_not_nil(client:findText("^Typical 10%-player raid$"))
        assert.is_not_nil(client:findText("^Warrior · Protection$"))
        assert.is_not_nil(client:findText("^Groups follow the usual buff setup$"))
        client:click("Button", "Choose classes")
        assert.is_not_nil(client:findText("^10 of 10 spots planned$"))
        assert.is_not_nil(client:findText("^Every spot planned$"))
        local row = client.ns.WindowParts.ui.raidCompose.groups[1].spots[1]
        client:click("Button", "×", row)
        assert.is_not_nil(client:findText("^9 of 10 spots planned$"))
        assert.is_not_nil(client:findText("^1 open for any class$"))
        assert.is_not_nil(client:findText("^Open · any class$"))
        assert.is_false(row.role.shown)
        assert.is_false(row.anyRole.shown)
        assert.is_true(row.ring.shown)
        client:pickMenu(row, "Healer")
        assert.is_not_nil(client:findText("^Any healer$"))
        assert.is_true(row.role.shown)
        assert.is_true(row.anyRole.shown)
        assert.is_false(row.ring.shown)
        client:pickMenu(row, "Priest")
        client:pickMenu(row, "Paladin")
        assert.is_not_nil(client:findText("^Paladin / Priest$") or client:findText("^Priest / Paladin$"))
        client:pickMenu(row, "Any class")
        assert.is_not_nil(client:findText("^Any healer$"))
        client.ns.RaidCompose.setClasses("barrow", 5, { "ROGUE", "WARRIOR" })
        client.ns.RaidCompose.setClasses("barrow", 4, { "MAGE", "WARLOCK", "HUNTER", "ROGUE", "WARRIOR", "PRIEST" })
        client.ns.Window.refresh()
        assert.is_not_nil(client:findText("^Rogue / Warrior$") or client:findText("^Warrior / Rogue$"))
        assert.is_not_nil(client:findText("^6 classes$"))
        local function icons(spot)
            local shown = 0
            for _, icon in ipairs(client.ns.WindowParts.ui.raidCompose.groups[1].spots[spot].classIcons) do
                shown = shown + (icon.shown and 1 or 0)
            end
            return shown
        end
        assert.are.same({ 6, 2, 0 }, { icons(4), icons(5), icons(1) })
        local box, hidden = client.ns.WindowParts.ui.raidCompose, 0
        local hide = box.Hide
        box.Hide = function(self)
            hidden = hidden + 1
            return hide(self)
        end
        client.ns.Window.refresh()
        assert.are.equal(0, hidden)
        client:click("Button", "Clear all")
        assert.is_not_nil(client:findText("^0 of 10 spots planned$"))
        client:click("Button", "Start from typical")
        assert.is_not_nil(client:findText("^10 of 10 spots planned$"))
    end)

    it("show the loot rules with WoW's tick boxes and keep what the leader ticks", function()
        local world = raidWorld()
        local client = open(world)
        ready(client, "barrow")
        client:click("Button", "Lead")
        local rules = client.ns.WindowParts.ui.raidLoot.rules
        assert.are.same({ false, true, true, true }, {
            rules[1].check:GetChecked(), rules[2].check:GetChecked(), rules[3].check:GetChecked(),
            rules[4].check:GetChecked() })
        rules[1].check:SetChecked(true)
        rules[1].check.scripts.OnClick(rules[1].check)
        rules[2].check:SetChecked(false)
        rules[2].check.scripts.OnClick(rules[2].check)
        client:click("Button", "2", rules[3])
        client.ns.Window.refresh()
        assert.is_true(rules[1].check:GetChecked())
        assert.is_false(rules[2].check:GetChecked())
        assert.are.equal(2, client.env.ForeverGroupsCharDB.lootReserve)
        assert.is_true(client.env.ForeverGroupsCharDB.lootRules.needGreed)
        assert.is_false(client.env.ForeverGroupsCharDB.lootRules.msOs)
    end)

    it("invite with Any class a player of the layout's class for a role first", function()
        local world = raidWorld()
        world:list("Hunter Dps", "D", 1987, 60, 900)
        world.listings[#world.listings].class = "HUNTER"
        world:list("Mage Dps", "D", 1987, 60, 100)
        world.listings[#world.listings].class = "MAGE"
        local client = open(world, { level = 60, class = "PRIEST" })
        client:click("CheckButton", "Healer")
        ready(client, "hyjal")
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        assert.are.same({ "Mage Dps", "Hunter Dps" }, client.invites)
    end)

    it("move the raid's players into the raid group of their spot", function()
        local world = raidWorld()
        local client = open(world, { level = 60, class = "WARRIOR" })
        client:click("CheckButton", "Tank")
        ready(client, "barrow")
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
        world:advance(1)
        local roster = {
            { "Solo Player", 1 }, { "Hunt Friend", 1 }, { "Mage Friend", 1 }, { "Lock Friend", 1 },
            { "Rogue Friend", 1 }, { "Druid Friend", 2 },
        }
        client.partyClasses = { ["Hunt Friend"] = "HUNTER", ["Mage Friend"] = "MAGE", ["Lock Friend"] = "WARLOCK",
            ["Rogue Friend"] = "ROGUE", ["Druid Friend"] = "DRUID" }
        local moves = {}
        client.env.GetRaidRosterInfo = function(i)
            local member = roster[i]
            if member then
                return member[1], 0, member[2]
            end
        end
        client.env.SetRaidSubgroup = function(i, group)
            moves[#moves + 1] = roster[i][1] .. ">" .. group
            roster[i][2] = group
        end
        client.env.SwapRaidSubgroup = function() end
        client.party, client.isLeader, client.inRaid = { "Hunt Friend", "Mage Friend", "Lock Friend",
            "Rogue Friend", "Druid Friend" }, true, true
        client:fire("GROUP_ROSTER_UPDATE")
        for _ = 1, 8 do
            world:advance(1.1)
        end
        assert.are.same({ "Hunt Friend>2", "Mage Friend>2", "Lock Friend>2", "Druid Friend>1" }, moves)
        for _ = 1, 3 do
            world:advance(1.1)
        end
        assert.are.equal(4, #moves)
    end)

    it("move the raid's players also when WoW's raid roster names them by their first name only", function()
        local world = raidWorld()
        local client = open(world, { level = 60, class = "WARRIOR" })
        client:click("CheckButton", "Tank")
        ready(client, "barrow")
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
        world:advance(1)
        local roster = { { "Solo", 1 }, { "Hunt", 1 }, { "Mage", 1 }, { "Lock", 1 }, { "Rogue", 1 }, { "Druid", 2 } }
        client.partyClasses = { ["Hunt Friend"] = "HUNTER", ["Mage Friend"] = "MAGE", ["Lock Friend"] = "WARLOCK",
            ["Rogue Friend"] = "ROGUE", ["Druid Friend"] = "DRUID" }
        local moves = 0
        client.env.GetRaidRosterInfo = function(i)
            local member = roster[i]
            if member then
                return member[1], 0, member[2]
            end
        end
        client.env.SetRaidSubgroup = function(i, group)
            moves = moves + 1
            roster[i][2] = group
        end
        client.env.SwapRaidSubgroup = function() end
        client.party, client.isLeader, client.inRaid = { "Hunt Friend", "Mage Friend", "Lock Friend",
            "Rogue Friend", "Druid Friend" }, true, true
        client:fire("GROUP_ROSTER_UPDATE")
        for _ = 1, 8 do
            world:advance(1.1)
        end
        assert.are.equal(4, moves)
    end)

    it("move the raid's players into the raid group of their spot also once the raid is full", function()
        local world = raidWorld()
        local client = open(world, { level = 60, class = "WARRIOR" })
        client:click("CheckButton", "Tank")
        ready(client, "barrow")
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
        world:advance(1)
        local roster = {
            { "Solo Player", 1 }, { "Hunt Friend", 1 }, { "Mage Friend", 1 }, { "Lock Friend", 1 },
            { "Shaman Friend", 1 }, { "Druid Friend", 2 }, { "Priest Friend", 2 }, { "Rogue Friend", 2 },
            { "War Friend", 2 }, { "Resto Friend", 2 },
        }
        client.partyClasses = { ["Hunt Friend"] = "HUNTER", ["Mage Friend"] = "MAGE", ["Lock Friend"] = "WARLOCK",
            ["Shaman Friend"] = "SHAMAN", ["Druid Friend"] = "DRUID", ["Priest Friend"] = "PRIEST",
            ["Rogue Friend"] = "ROGUE", ["War Friend"] = "WARRIOR", ["Resto Friend"] = "DRUID" }
        client.roles = { ["Druid Friend"] = "TANK", ["Priest Friend"] = "HEALER", ["Resto Friend"] = "HEALER",
            ["Shaman Friend"] = "HEALER" }
        local moves = 0
        client.env.GetRaidRosterInfo = function(i)
            local member = roster[i]
            if member then
                return member[1], 0, member[2]
            end
        end
        client.env.SetRaidSubgroup = function(i, group)
            moves = moves + 1
            roster[i][2] = group
        end
        client.env.SwapRaidSubgroup = function(a, b)
            moves = moves + 1
            roster[a][2], roster[b][2] = roster[b][2], roster[a][2]
        end
        local party = {}
        for i = 2, #roster do
            party[#party + 1] = roster[i][1]
        end
        client.party, client.isLeader, client.inRaid = party, true, true
        client:fire("GROUP_ROSTER_UPDATE")
        assert.is_false(client.ns.RaidFinder.isLeading())
        for _ = 1, 15 do
            world:advance(1.1)
        end
        assert.is_true(moves > 0)
    end)

    it("leads a raid: lists it and invites only listed players who fit a free place of the plan", function()
        local world = raidWorld()
        local function lister(name, roles, class, age)
            world:list(name, roles, 1987, 60, age)
            world.listings[#world.listings].class = class
        end
        lister("War Tank", "T", "WARRIOR", 500)
        lister("Pal Tank", "T", "PALADIN", 400)
        lister("Priest Heal", "H", "PRIEST", 300)
        lister("Rogue Dps", "D", "ROGUE", 200)
        lister("Mage Dps", "D", "MAGE", 100)
        local client = open(world, { level = 60, class = "MAGE" })
        ready(client, "hyjal")
        local Compose = client.ns.RaidCompose
        Compose.setAnyClass("hyjal", false)
        Compose.setSpot("hyjal", 1, "T", { "WARRIOR" })
        Compose.setSpot("hyjal", 2, "H", { "PRIEST" })
        for i = 3, 20 do
            Compose.setSpot("hyjal", i, "D", { "MAGE" })
        end
        client:click("Button", "Lead")
        assert.is_not_nil(client:findText("^20 of 20 spots planned$"))
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        assert.is_true(client.ns.RaidFinder.isLeading())
        assert.are.same({ "War Tank", "Priest Heal", "Mage Dps" }, client.invites)
        client:press("W")
        assert.is_true(client.listed)
        assert.are.same({ 1987 }, client.listingArgs[1].activityIDs)
        for _, applicant in ipairs({ { "War Apply", "T", "WARRIOR" }, { "Rogue Apply", "D", "ROGUE" },
            { "Mage Apply", "D", "MAGE" } }) do
            local id = client:applicant(applicant[1], applicant[2], 60)
            client.applicants[id].class = applicant[3]
            client:fire("LFG_LIST_APPLICANT_LIST_UPDATED")
        end
        client:press("W")
        assert.are.same({ "Mage Apply" }, client.applicantInvites)
        for i = 1, 4 do
            lister("More Mage" .. i, "D", "MAGE", 50)
        end
        client.partyClasses = { ["War Tank"] = "WARRIOR", ["Priest Heal"] = "PRIEST", ["Mage Dps"] = "MAGE" }
        for _, name in ipairs({ "War Tank", "Priest Heal", "Mage Dps" }) do
            client:joins(name)
        end
        for _ = 1, 4 do
            world:advance(12)
            client:press("W")
        end
        world:advance(2)
        assert.is_true((client.raidConversions or 0) >= 1)
        local more = {}
        for i = 4, #client.invites do
            more[#more + 1] = client.invites[i]
        end
        table.sort(more)
        assert.are.same({ "More Mage1", "More Mage2", "More Mage3", "More Mage4" }, more)
        assert.is_true(client.ns.RaidFinder.isLeading())
    end)

    it("invite no applicant while the party's five places are taken by invites on their way", function()
        local world = raidWorld()
        for i = 1, 4 do
            world:list("Mage Dps" .. i, "D", 1987, 60, 100 + i)
            world.listings[#world.listings].class = "MAGE"
        end
        local client = open(world, { level = 60, class = "PRIEST" })
        client:click("CheckButton", "Healer")
        ready(client, "hyjal")
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        assert.are.equal(4, #client.invites)
        client:press("W")
        local id = client:applicant("Rogue Apply", "D", 60)
        client.applicants[id].class = "ROGUE"
        client:fire("LFG_LIST_APPLICANT_LIST_UPDATED")
        client:press("W")
        assert.are.same({}, client.applicantInvites)
    end)

    it("count Upper Blackrock Spire after one search when the window opens on it, without searching again", function()
        local world = World.new()
        world:list("Ubrs Heal", "H", 837, 60)
        local client = world:addClient("Solo Player", { level = 60 })
        world:advance(CONNECT)
        client.ns.charDb.tab, client.ns.charDb.raid = "raids", "ubrs"
        client.searchActivities = {}
        client:slash("/dq")
        client:click("Button", "Raids")
        world:advance(2)
        client:click("Button", "Raids")
        world:advance(2)
        assert.are.equal(1, #client.searchActivities)
        local searched = {}
        for _, activity in ipairs(client.searchActivities[1]) do
            searched[activity] = true
        end
        assert.is_true(searched[837])
        assert.are.same({ T = 0, H = 1, D = 0 }, client.ns.QueueWindow.lookingCounts({ ubrs = true }, "raids"))
        for _ = 1, 3 do
            world:advance(12)
            client:press("W")
        end
        for _, activities in ipairs(client.searchActivities) do
            assert.are.same({ 837 }, activities)
        end
    end)

    it("fold open one size of raids at a time, the chosen raid's first", function()
        local world = World.new()
        local client = open(world)
        local W = client.ns.WindowParts
        local sections = W.raidSections
        assert.are.same({ 10, 20, 40 }, { sections[1].size, sections[2].size, sections[3].size })
        assert.is_true(W.raidRows.ubrs.shown)
        assert.is_true(W.raidRows.barrow.shown)
        assert.is_false(W.raidRows.hyjal.shown)
        assert.are.equal("Hyjal Summit", sections[2].names.text)
        assert.are.equal("", sections[1].names.text)
        ready(client, "onyxia")
        assert.is_true(W.raidRows.onyxia.shown)
        assert.is_false(W.raidRows.ubrs.shown)
        sections[2].scripts.OnClick(sections[2])
        assert.is_true(W.raidRows.hyjal.shown)
        assert.is_false(W.raidRows.onyxia.shown)
        sections[2].scripts.OnClick(sections[2])
        for _, row in pairs(W.raidRows) do
            assert.is_false(row.shown)
        end
    end)

    it("fold the chosen raid's row open round its details, and shut from its button", function()
        local world = World.new()
        local client = open(world)
        local W = client.ns.WindowParts
        local ubrs, barrow = W.raidRows.ubrs, W.raidRows.barrow
        ready(client, "ubrs")
        assert.is_true(W.ui.raidDetail.shown)
        assert.is_true(ubrs.card.height > 66)
        assert.are.equal(66, barrow.card.height)
        assert.are.equal(W.ui.raidDetail.point[5], ubrs.point[5] - 66)
        ubrs.fold.scripts.OnClick(ubrs.fold)
        assert.is_false(W.ui.raidDetail.shown)
        assert.are.equal(66, ubrs.card.height)
        barrow.fold.scripts.OnClick(barrow.fold)
        assert.are.equal("barrow", client.ns.charDb.raid)
        assert.is_true(W.ui.raidDetail.shown)
        assert.is_true(barrow.card.height > 66)
        assert.is_not_nil(client:findText("^This raid opens on 9 December"))
        client:click("Button", "Lead")
        assert.is_true(W.ui.raidCompose.shown)
        assert.is_true(W.ui.raidLoot.shown)
        assert.is_true(W.ui.raidDetail.point[5] < W.ui.raidLoot.point[5])
        barrow.scripts.OnClick(barrow)
        assert.is_true(W.ui.raidCompose.shown)
        barrow.fold.scripts.OnClick(barrow.fold)
        assert.is_false(W.ui.raidCompose.shown)
    end)

    it("have Upper Blackrock Spire, which the Group Finder lists already, and not the Dungeons tab", function()
        local world = World.new()
        local id = world:listGroup("Ubrs Lead", 837, { T = 0, H = 0, D = 0 })
        world.listings[id].numMembers, world.listings[id].level = 6, 60
        world:list("Ubrs Heal", "H", 837, 60)
        local client = open(world)
        ready(client, "ubrs")
        assert.is_not_nil(client:findText("^10%-player wing of Blackrock Spire%."))
        assert.is_not_nil(client:findText("^1 group$"))
        local row = client.ns.WindowParts.raidRows.ubrs
        assert.are.same({ false, false }, { row.lock.shown, row.bar.shown })
        assert.is_true(client.ns.WindowParts.raidRows.barrow.lock.shown)
        client.env.GetNumSavedInstances = function()
            return 1
        end
        client.env.GetSavedInstanceInfo = function()
            return "Upper Blackrock Spire", 1, 3600, 1, true, false, 0, true, 10, "Normal", 6, 2
        end
        client.ns.Window.refresh()
        assert.are.same({ true, "2/6" }, { row.lock.shown, row.lock.text })
        assert.is_true(client.ns.WindowParts.ui.join.enabled)
        client:click("Button", "FIND GROUP")
        world:advance(2)
        assert.are.equal("Ubrs Lead", client.whispers[#client.whispers].target)
        client:press("W")
        assert.is_true(client.listed)
        assert.are.same({ 837 }, client.listingArgs[1].activityIDs)
        client:click("Button", "STOP SEARCHING")
        client:click("Button", "Lead")
        assert.are.equal("1 group", row.groups.text)
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        assert.are.same({ "Ubrs Heal" }, client.invites)
        client:click("Button", "STOP SEARCHING")
        client:click("Button", "Dungeons")
        assert.is_nil(client:find("CheckButton", "Upper Blackrock Spire"))
        client:slash("/dq join tank ubrs")
        assert.is_nil(client.ns.engine.myEntry)
        assert.is_true(client:said("Upper Blackrock Spire is on the Raids tab now"))
    end)

    it("find a group for an attunement step in Upper Blackrock Spire on the Raids tab", function()
        local world = World.new()
        world:list("Ubrs Heal", "H", 837, 60)
        local client = open(world)
        client.env.UnitFactionGroup = function()
            return "Horde"
        end
        client.completedQuests = { [4903] = true }
        ready(client, "onyxia")
        local step = client.ns.WindowParts.ui.raidDetail.attune.steps[2]
        assert.are.equal("Find group", step.action.label.text)
        client:click("Button", "Find group", step)
        world:advance(1)
        assert.are.equal("raids", client.ns.charDb.tab)
        assert.are.equal("ubrs", client.ns.charDb.raid)
        assert.are.equal("ubrs", client.ns.RaidFinder.raid())
    end)

    it("are not redrawn while a mouse button is held, so a click on a row is not lost", function()
        local world = World.new()
        local client = open(world)
        local row = client.ns.WindowParts.raidRows.ubrs
        local hidden = 0
        local hide = row.Hide
        row.Hide = function(self)
            hidden = hidden + 1
            return hide(self)
        end
        local held = true
        client.env.IsMouseButtonDown = function()
            return held
        end
        client.ns.Window.refresh()
        assert.are.equal(0, hidden)
        held = false
        client.ns.Window.refresh()
        assert.is_true(hidden > 0)
    end)

    it("are redrawn while a mouse button turns the camera", function()
        local world = World.new()
        local client = open(world)
        local row = client.ns.WindowParts.raidRows.ubrs
        local hidden = 0
        local hide = row.Hide
        row.Hide = function(self)
            hidden = hidden + 1
            return hide(self)
        end
        client.env.IsMouseButtonDown = function()
            return true
        end
        client.env.IsMouselooking = function()
            return true
        end
        client.ns.Window.refresh()
        assert.is_true(hidden > 0)
    end)

    it("keep leading when the party of one from the first invite breaks up on a decline", function()
        local world = raidWorld()
        world:list("Mage Dps", "D", 1987, 60, 100)
        world.listings[#world.listings].class = "MAGE"
        local client = open(world, { level = 60, class = "PRIEST" })
        client.inviteMakesParty = true
        client:click("CheckButton", "Healer")
        ready(client, "hyjal")
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        assert.are.same({ "Mage Dps" }, client.invites)
        client:fire("GROUP_ROSTER_UPDATE")
        client:system("Mage Dps declines your group invitation.")
        client.inGroup, client.isLeader = false, false
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(2)
        assert.is_true(client.ns.RaidFinder.isLeading())
    end)

    it("leave the answer of a raid's leader asked by hand alone while filling a dungeon group", function()
        local world = World.new()
        local client = world:addClient("Tanky Mctank", { level = 20, class = "WARRIOR" })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:click("Button", "None")
        client:click("CheckButton", "The Deadmines")
        client:slash("/dq fill")
        world:advance(2)
        client.ns.RaidFinder.request({ leader = "Hs Lead", raids = { "hyjal" } })
        client:whisperFrom("Hs Lead", "sure, dps inv?", "MAGE")
        world:advance(3)
        assert.are.same({}, client.invites)
        assert.is_true(client:logged("whisper from Hs Lead left alone: a leader you asked to invite you"))
    end)

    it("say in the player's language that starting a raid left the dungeon queue, not that a group formed", function()
        local world = raidWorld()
        local client = world:addClient("Solo Player", { level = 60, locale = "deDE" })
        world:advance(CONNECT)
        client:slash("/dq join dps brd")
        world:advance(2)
        assert.is_not_nil(client.ns.engine.myEntry)
        assert.is_true(client.ns.RaidFinder.start({ raid = "hyjal", roles = "D", lead = true }))
        assert.is_nil(client.ns.engine.myEntry)
        local said = table.concat(client.chat, "\n")
        assert.is_falsy(said:find("gebildet, daher", 1, true))
        assert.is_truthy(said:find("Du suchst jetzt eine Schlachtzug-Gruppe, daher hast du die "
            .. "Dungeon-Warteschlange verlassen.", 1, true))
        assert.is_truthy(said:find("Dein Schlachtzug für ", 1, true))
    end)

    it("forget the raid being built when another group forms for the leader", function()
        local world = raidWorld()
        local client = world:addClient("Solo Player", { level = 60 })
        world:advance(CONNECT)
        assert.is_true(client.ns.RaidFinder.start({ raid = "hyjal", roles = "D", lead = true }))
        assert.are.equal("hyjal", client.ns.charDb.raidJoined.raid)
        client.ns.Queues.leaveOthers(client.ns.engine)
        assert.is_false(client.ns.RaidFinder.isActive())
        assert.is_nil(client.ns.charDb.raidJoined)
    end)

    it("mark the tab as beta in capitals, also in Russian, with a tooltip that joining and leading work", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 60, locale = "ruRU" })
        world:advance(CONNECT)
        client:slash("/dq")
        local tab = client.ns.WindowParts.ui.tabs.raids
        assert.are.equal("БЕТА", tab.beta.text)
        assert.is_true(tab.beta.shown)
        assert.is_nil(client.ns.WindowParts.ui.tabs.battlegrounds.badge)
        tab.scripts.OnEnter(tab)
        assert.is_truthy(client.env.GameTooltip.lines[1]:find("или веди свою", 1, true))
    end)

    it("take a dungeon group the player fills as its leader for no raid joined", function()
        local world = raidWorld()
        world:list("Listed Heal", "H", 799, 20, 300)
        for _, name in ipairs({ "Dps A", "Dps B", "Dps C" }) do
            world:list(name, "D", 799, 20, 200)
        end
        local client = world:addClient("Tanky Mctank", { level = 20 })
        world:advance(CONNECT)
        client.inviteMakesParty = true
        assert.is_true(client.ns.RaidFinder.start({ raid = "hyjal", roles = "T" }))
        client:slash("/dq join tank dm")
        client:slash("/dq fill")
        world:advance(2)
        assert.is_true(client.ns.Filler.isActive())
        assert.is_false(client:said("You joined a Hyjal Summit raid"))
    end)

    it("take the leader's party of a dungeon group the player said Yes to for no raid joined", function()
        local world = raidWorld()
        local clients = {}
        local players = { { "Tanky Mctank", "tank" }, { "Heally Mcheal", "healer" }, { "Dps One", "dps" },
            { "Dps Two", "dps" }, { "Dps Three", "dps" } }
        for i, player in ipairs(players) do
            clients[i] = world:addClient(player[1])
        end
        world:advance(8)
        assert.is_true(clients[5].ns.RaidFinder.start({ raid = "hyjal", roles = "D" }))
        for i, player in ipairs(players) do
            clients[i]:slash("/dq join " .. player[2] .. " auto")
        end
        world:advance(20)
        for i = 2, 5 do
            clients[i]:acceptPopup()
        end
        world:advance(1)
        clients[1].lockdown = true
        clients[1]:acceptPopup()
        world:advance(2)
        assert.is_false(clients[5]:said("You joined a Hyjal Summit raid"))
        clients[1].lockdown = false
        world:advance(10)
        assert.is_not_nil(clients[5].ns.Group.status())
        assert.is_false(clients[5].ns.RaidFinder.isActive())
    end)

    it("whisper a listed player once, however often WoW refuses the invite for a full party", function()
        local world = raidWorld()
        for i = 1, 4 do
            world:list("First Dps" .. i, "D", 1987, 60, 900)
            world.listings[#world.listings].class = "MAGE"
        end
        local client = open(world, { level = 60, class = "PRIEST" })
        client.inviteLifetime, client.silentExpiry = 120, true
        client:click("CheckButton", "Healer")
        ready(client, "hyjal")
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        world:list("Late Dps", "D", 1987, 60, 100)
        world.listings[#world.listings].class = "MAGE"
        client:press("W")
        for i = 1, 100 do
            world:advance(1)
            if i % 10 == 0 then
                client:press("W")
            end
        end
        local told = 0
        for _, sent in ipairs(client.whispers) do
            told = told + (sent.target == "Late Dps" and 1 or 0)
        end
        assert.is_true(#client.refusedInvites > 1)
        assert.are.equal(1, told)
    end)

    it("move the raid's players by the roles they were invited with once the raid is full", function()
        local world = raidWorld()
        local players = {
            { "Priest Heal", "H", "PRIEST", 900 }, { "War Dps", "D", "WARRIOR", 800 },
            { "Rogue Dps", "D", "ROGUE", 700 }, { "Tree Heal", "H", "DRUID", 600 },
            { "Sham Heal", "H", "SHAMAN", 500 }, { "Mage Dps", "D", "MAGE", 400 },
            { "Lock Dps", "D", "WARLOCK", 300 }, { "Hunt Dps", "D", "HUNTER", 200 },
            { "Bear Tank", "T", "DRUID", 100 },
        }
        for _, player in ipairs(players) do
            world:list(player[1], player[2], 1988, 60, player[4])
            world.listings[#world.listings].class = player[3]
        end
        local client = open(world, { level = 60, class = "WARRIOR" })
        client:click("CheckButton", "Tank")
        ready(client, "barrow")
        client:click("CheckButton", "DPS")
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        for _, player in ipairs(players) do
            client.partyClasses[player[1]] = player[3]
        end
        local groups = { ["Solo Player"] = 1 }
        local function roster()
            local list = { "Solo Player" }
            for _, name in ipairs(client.party) do
                list[#list + 1] = name
            end
            local sizes = {}
            for _, name in ipairs(list) do
                if groups[name] then
                    sizes[groups[name]] = (sizes[groups[name]] or 0) + 1
                end
            end
            for _, name in ipairs(list) do
                for group = 1, 8 do
                    if groups[name] then
                        break
                    elseif (sizes[group] or 0) < 5 then
                        groups[name], sizes[group] = group, (sizes[group] or 0) + 1
                    end
                end
            end
            return list
        end
        client.env.GetRaidRosterInfo = function(i)
            local name = roster()[i]
            if name then
                return name, 0, groups[name]
            end
        end
        client.env.SetRaidSubgroup = function(i, group)
            groups[roster()[i]] = group
        end
        client.env.SwapRaidSubgroup = function(a, b)
            local list = roster()
            groups[list[a]], groups[list[b]] = groups[list[b]], groups[list[a]]
        end
        local function inList(list, name)
            for _, other in ipairs(list) do
                if other == name then
                    return true
                end
            end
            return false
        end
        for _ = 1, 12 do
            for _, player in ipairs(players) do
                local name = player[1]
                if name ~= "Bear Tank" and inList(client.invites, name) and not inList(client.party, name) then
                    client:joins(name)
                end
            end
            world:advance(3)
            client:press("W")
        end
        for _ = 1, 15 do
            world:advance(1.1)
        end
        assert.is_true(client.ns.RaidFinder.isLeading())
        assert.are.equal(2, groups["Tree Heal"])
        client:joins("Bear Tank")
        for _ = 1, 20 do
            world:advance(1.1)
        end
        assert.is_false(client.ns.RaidFinder.isLeading())
        assert.are.equal(1, groups["Bear Tank"])
        assert.are.equal(2, groups["Tree Heal"])
    end)

    it("keeps looking after a /reload", function()
        local world = raidWorld()
        local id = world:listGroup("Hs Lead", 1987, { T = 0, H = 0, D = 0 })
        world.listings[id].numMembers = 12
        local client = open(world)
        ready(client, "hyjal")
        client:click("Button", "FIND GROUP")
        world:advance(2)
        local again = world:addClient("Solo Player", { level = 60, saved = client:logout() })
        world:advance(CONNECT)
        assert.is_true(again.ns.RaidFinder.isActive())
        assert.are.equal("hyjal", again.ns.RaidFinder.raid())
    end)

    it("keeps leading after a /reload, with the invites still out", function()
        local world = raidWorld()
        world:list("Hs Heal", "H", 1987, 60)
        local client = open(world)
        ready(client, "hyjal")
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        assert.are.same({ "Hs Heal" }, client.invites)
        local again = world:addClient("Solo Player", { level = 60, saved = client:logout() })
        world:advance(CONNECT)
        assert.is_true(again.ns.RaidFinder.isLeading())
        assert.are.equal("Hs Heal", again.ns.RaidFinder.coming()[1].name)
    end)
end)
