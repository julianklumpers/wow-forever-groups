local World = require("tests.helpers.wowmock")

local function completeGroup()
    local world = World.new()
    local players = {
        { "Tanky Mctank", "tank" }, { "Heally Mcheal", "healer" }, { "Dps One", "dps" }, { "Dps Two", "dps" },
        { "Dps Three", "dps" },
    }
    local clients = {}
    for i, p in ipairs(players) do
        local opts = { level = 20 }
        if i == 1 then
            opts.questLog = { { "The Deadmines", true },
                { "The Defias Brotherhood", false, 166, nil, nil,
                    { { text = "Defias Thug slain: 3/10", numRequired = 10, numFulfilled = 3 } } },
                { "Oh Brother...", false, 167, nil, nil, { { numRequired = 1, numFulfilled = 1 } }, true } }
        end
        clients[i] = world:addClient(p[1], opts)
        clients[i].ns.db.noAutoAccept = true
    end
    world:advance(8)
    for i, p in ipairs(players) do
        clients[i]:slash("/dq join " .. p[2] .. " dm")
    end
    world:advance(20)
    for i = 1, 5 do
        clients[i]:acceptPopup()
    end
    world:advance(3)
    local tank = clients[1]
    for i = 2, 5 do
        tank:joins(clients[i].name)
    end
    world:advance(1)
    return world, tank
end

describe("the bosses in the right column of a complete group", function()
    it("takes Who is looking's place with the dungeon's bosses and the player's quests for them", function()
        local world, tank = completeGroup()
        assert.are.equal("complete", tank.ns.SeekStatus.current().kind)
        tank:slash("/dq")
        world:advance(1)
        assert.is_true(tank:frame("ForeverGroupsBossFrame").shown)
        assert.is_false(tank:frame("ForeverGroupsQueueFrame").shown)
        assert.is_not_nil(tank:findText("^0 of 8 killed$"))
        assert.is_not_nil(tank:findText("^Rhahk'Zor$"))
        assert.is_not_nil(tank:findText("^Lvl 19 elite$"))
        assert.is_not_nil(tank:findText("^! The Defias Brotherhood$"))
        assert.is_not_nil(tank:findText("^Miner Johnson$"))
        assert.is_nil(tank:findText("^Killed$"))
    end)

    it("shows the player's own progress beside each quest in the middle", function()
        local world, tank = completeGroup()
        tank:slash("/dq")
        world:advance(1)
        assert.is_not_nil(tank:findText("^3/10$"))
        assert.is_not_nil(tank:findText("^Ready$"))
    end)

    it("marks a boss killed in the run", function()
        local world, tank = completeGroup()
        tank:slash("/dq")
        tank.inInstance, tank.instanceName = true, "The Deadmines"
        tank:fire("PLAYER_ENTERING_WORLD")
        world:advance(1)
        tank:fire("ENCOUNTER_END", 2741, "Rhahk'Zor", 1, 5, 1)
        world:advance(1)
        assert.is_not_nil(tank:findText("^1 of 8 killed$"))
        local bosses = tank.ns.Run.bosses("5")
        assert.is_true(bosses[1].killed)
        assert.is_false(bosses[3].killed)
        local card = tank:findText("^Rhahk'Zor$").parent
        assert.are.equal(14403, card.portrait.display)
        assert.is_not_nil(card.portrait.art.portrait)
        assert.is_true(card.portrait.art.desaturated == true)
        assert.is_true(card.portrait.badge.check.shown)
        assert.is_false(card.badge.shown)
    end)

    it("logs a kill it can't place in the bosses list, for its data", function()
        local world, tank = completeGroup()
        tank.inInstance, tank.instanceName = true, "The Deadmines"
        tank:fire("PLAYER_ENTERING_WORLD")
        world:advance(1)
        tank:fire("ENCOUNTER_END", 2741, "Rhahk'Zor", 1, 5, 1)
        tank:fire("ENCOUNTER_END", 9999, "Schredder", 1, 5, 1)
        world:advance(1)
        assert.is_false(tank:logged("not in the bosses list of The Deadmines: encounter 2741"))
        assert.is_true(tank:logged("not in the bosses list of The Deadmines: encounter 9999, Schredder"))
    end)

    it("ticks a rare boss without counting it", function()
        local world, tank = completeGroup()
        tank:slash("/dq")
        tank.inInstance, tank.instanceName = true, "The Deadmines"
        tank:fire("PLAYER_ENTERING_WORLD")
        world:advance(1)
        tank:fire("ENCOUNTER_END", 9001, "Miner Johnson", 1, 5, 1)
        world:advance(1)
        assert.is_not_nil(tank:findText("^0 of 8 killed$"))
        assert.is_true(tank.ns.Run.bosses("5")[2].killed)
    end)

    it("keeps Who is looking while the group is not complete", function()
        local world = World.new()
        local solo = world:addClient("Solo Dps", { level = 20 })
        world:advance(30)
        solo:slash("/dq join dps dm")
        solo:slash("/dq")
        world:advance(2)
        assert.is_true(solo:frame("ForeverGroupsQueueFrame").shown)
        assert.is_false(solo:frame("ForeverGroupsBossFrame").shown == true)
    end)
end)

describe("the quick tracker inside the dungeon", function()
    local function inside()
        local world, tank = completeGroup()
        tank.inInstance, tank.instanceName = true, "The Deadmines"
        tank:fire("PLAYER_ENTERING_WORLD")
        world:advance(3)
        return world, tank
    end

    it("shows the bosses and the group's quests while the main window is closed", function()
        local world, tank = inside()
        local tracker = tank.ns.ProgressWindow
        assert.is_true(tracker.isShown())
        assert.is_not_nil(tank:findText("^BOSSES$"))
        assert.is_not_nil(tank:findText("^0 of 8 killed$"))
        assert.is_not_nil(tank:findText("^In group$"))
        assert.is_not_nil(tank:findText("^GROUP$"))
        assert.is_not_nil(tank:findText("^1 of 5 inside the dungeon$"))
        local marks = 0
        for _, widget in ipairs(tank.widgets) do
            if widget.kind == "Texture" and widget.shown and widget.texture == tank.ns.DS.assets.questAvailable then
                marks = marks + 1
            end
        end
        assert.is_true(marks > 0)
        assert.is_not_nil(tank:findText("^1 active  ·  1 ready$"))
        assert.is_nil(tank:findText("^The Defias Brotherhood$"))
        local quests = tank:findText("^QUESTS$").parent
        quests.scripts.OnClick(quests)
        assert.is_not_nil(tank:findText("^The Defias Brotherhood$"))
        assert.is_not_nil(tank:findText("^Defias Thug slain$"))
        assert.is_not_nil(tank:findText("^3/10$"))
        assert.is_not_nil(tank:findText("^From Edwin VanCleef$"))
        assert.is_not_nil(tank:findText("^READY TO TURN IN$"))
        assert.is_not_nil(tank:findText("^Oh Brother%.%.%.$"))
        assert.is_not_nil(tank:findText("^Turn in at "))
        tank:fire("ENCOUNTER_END", 2741, "Rhahk'Zor", 1, 5, 1)
        world:advance(1)
        assert.is_not_nil(tank:findText("^1 of 8 killed$"))
        tank:slash("/dq")
        assert.is_false(tracker.isShown())
        tank.ns.WindowParts.frame:Hide()
        assert.is_true(tracker.isShown())
    end)

    it("leaves out a quest that only leads to one of the dungeon's quests", function()
        local world, tank = inside()
        table.insert(tank.questLog, { "Wiley's Errand", false, 135, nil, nil,
            { { text = "Find Wiley: 0/1", numRequired = 1, numFulfilled = 0 } } })
        tank:fire("QUEST_LOG_UPDATE")
        world:advance(3)
        local quests = tank:findText("^QUESTS$").parent
        quests.scripts.OnClick(quests)
        assert.is_not_nil(tank:findText("^1 active  ·  1 ready$"))
        assert.is_nil(tank:findText("^Wiley's Errand$"))
        assert.is_nil(tank:findText("^Find Wiley$"))
    end)

    it("folds a part in on a click on its title, and /fg progress hides it", function()
        local _, tank = inside()
        local title = tank:findText("^BOSSES$").parent
        title.scripts.OnClick(title)
        assert.is_nil(tank:findText("^Rhahk'Zor$"))
        assert.is_not_nil(tank:findText("^0 of 8 killed$"))
        title.scripts.OnClick(title)
        assert.is_not_nil(tank:findText("^Rhahk'Zor$"))
        tank:slash("/fg progress")
        assert.is_false(tank.ns.ProgressWindow.isShown())
        tank:slash("/fg progress")
        assert.is_true(tank.ns.ProgressWindow.isShown())
    end)

    it("leaves out a quest turned in since the group formed, and one dropped", function()
        local world, tank = inside()
        local quests = tank:findText("^QUESTS$").parent
        quests.scripts.OnClick(quests)
        assert.is_not_nil(tank:findText("^Oh Brother%.%.%.$"))
        tank:fire("QUEST_LOG_UPDATE")
        world:advance(1)
        table.remove(tank.questLog, 3)
        tank.completedQuests = { [167] = true }
        tank:fire("QUEST_LOG_UPDATE")
        world:advance(3)
        assert.is_true(tank.ns.QuestGroup.current().turnedIn[167])
        assert.is_nil(tank:findText("^Oh Brother%.%.%.$"))
        assert.is_nil(tank:findText("^READY TO TURN IN$"))
        assert.is_not_nil(tank:findText("^1 active  ·  0 ready$"))
        table.remove(tank.questLog, 2)
        tank:fire("QUEST_LOG_UPDATE")
        world:advance(3)
        assert.is_nil(tank:findText("^The Defias Brotherhood$"))
        assert.is_nil(tank:findText("^QUESTS$"))
    end)

    it("drops the group part once everyone is inside, and folds all in with the header's chevron", function()
        local world, tank = inside()
        for _, name in ipairs({ "Heally Mcheal", "Dps One", "Dps Two", "Dps Three" }) do
            tank.ns.GroupPlaces.onMessage(name, "v1|GP|5|in")
        end
        world:advance(2)
        tank.ns.ProgressWindow.refresh()
        assert.is_nil(tank:findText("^GROUP$"))
        assert.is_not_nil(tank:findText("^BOSSES$"))
        local fold = tank.ns.ProgressWindow.panel().fold
        fold.scripts.OnClick(fold)
        assert.is_nil(tank:findText("^BOSSES$"))
        assert.is_true(tank.ns.ProgressWindow.isShown())
        fold.scripts.OnClick(fold)
        assert.is_not_nil(tank:findText("^BOSSES$"))
    end)

    it("stays closed after its cross for this run, until /fg progress", function()
        local world, tank = inside()
        local tracker = tank.ns.ProgressWindow
        local close = tracker.panel().close
        close.scripts.OnClick(close)
        assert.is_false(tracker.isShown())
        assert.is_true(tank:said("Quick tracker closed for this run%. /fg progress shows it again%."))
        tracker.show(true)
        world:advance(3)
        assert.is_false(tracker.isShown())
        tank:slash("/fg progress")
        assert.is_true(tracker.isShown())
    end)

    it("comes back in the next run after its cross closed it in this one", function()
        local world, tank = inside()
        local tracker = tank.ns.ProgressWindow
        local close = tracker.panel().close
        close.scripts.OnClick(close)
        world:advance(30)
        tank.ns.ProgressWindow.refresh()
        assert.is_false(tracker.isShown())
        tank.inInstance = false
        tank:fire("PLAYER_ENTERING_WORLD")
        tank.ns.Run.startOver()
        world:advance(60)
        tank.inInstance = true
        tank:fire("PLAYER_ENTERING_WORLD")
        world:advance(3)
        tank.ns.ProgressWindow.refresh()
        assert.is_true(tracker.isShown())
    end)

    it("starts each run with the quests folded in, and keeps them open within the run", function()
        local world, tank = inside()
        local tracker = tank.ns.ProgressWindow
        assert.is_nil(tank:findText("^The Defias Brotherhood$"))
        local quests = tank:findText("^QUESTS$").parent
        quests.scripts.OnClick(quests)
        world:advance(5)
        tracker.refresh()
        assert.is_not_nil(tank:findText("^The Defias Brotherhood$"))
        tank.inInstance = false
        tank:fire("PLAYER_ENTERING_WORLD")
        tank.ns.Run.startOver()
        world:advance(60)
        tank.inInstance = true
        tank:fire("PLAYER_ENTERING_WORLD")
        world:advance(3)
        tracker.refresh()
        assert.is_true(tracker.isShown())
        assert.is_nil(tank:findText("^The Defias Brotherhood$"))
        assert.is_not_nil(tank:findText("^QUESTS$"))
    end)

    it("comes back for a player who closed it for good in an older version", function()
        local _, tank = inside()
        tank.ns.db.trackerOff = true
        tank.ns.ProgressWindow.refresh()
        assert.is_true(tank.ns.ProgressWindow.isShown())
    end)

    it("shows a complete group outside the dungeon in small, its state green", function()
        local _, tank = completeGroup()
        tank.ns.db.progressExpanded = false
        tank.ns.ProgressWindow.refresh()
        assert.is_true(tank.ns.ProgressWindow.isShown())
        assert.is_not_nil(tank:findText("^YOUR GROUP$"))
        assert.is_not_nil(tank:findText("^Complete$"))
        assert.is_nil(tank:find("Button", "Stop", tank.ns.ProgressWindow.panel()))
    end)

    it("is not there without a group or a search", function()
        local world = World.new()
        local solo = world:addClient("Solo Dps", { level = 20 })
        world:advance(30)
        solo.ns.ProgressWindow.refresh()
        assert.is_false(solo.ns.ProgressWindow.isShown())
    end)
end)

describe("Blackfathom Deeps' bosses", function()
    it("counts six: Lorgus Jett sends no kill in Forever's client, so he is small and not counted", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 26 })
        world:advance(1)
        local main, small = 0, {}
        for _, boss in ipairs(client.ns.DungeonBosses.list("7")) do
            if boss.small then
                small[#small + 1] = boss.name
            else
                main = main + 1
            end
        end
        assert.are.equal(6, main)
        assert.are.same({ "Lorgus Jett" }, small)
        assert.is_true(client.ns.Dungeons.isRareBoss("7", "Lorgus Jett"))
    end)
end)
