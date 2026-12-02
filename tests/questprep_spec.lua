local World = require("tests.helpers.wowmock")
local DungeonQuests = require("core.dungeonquests")

local function data()
    return {
        quests = {
            { id = 1, dungeon = "5", name = "Red Silk Bandanas", level = 20, requires = 14, faction = "Alliance",
                giver = "Scout Riell", map = 1436, x = 0.567, y = 0.474 },
            { id = 2, dungeon = "5", name = "Horde Only", level = 20, requires = 14, faction = "Horde",
                giver = "Grunt", map = 1436, x = 0.1, y = 0.1 },
            { id = 3, dungeon = "5", name = "Mage Only", level = 20, requires = 14, class = "MAGE",
                giver = "Archmage", map = 1453, x = 0.2, y = 0.2 },
            { id = 4, dungeon = "5", name = "No Undead", level = 20, requires = 14, races = { "Scourge" },
                giver = "Priest", map = 1453, x = 0.3, y = 0.3 },
            { id = 5, dungeon = "5", name = "Too High", level = 30, requires = 25, giver = "Someone", map = 1453,
                x = 0.4, y = 0.4 },
            { id = 6, dungeon = "5", name = "Grey", level = 10, requires = 5, giver = "Someone", map = 1453,
                x = 0.4, y = 0.4 },
            { id = 7, dungeon = "5", name = "Chained", level = 22, requires = 16, giver = "End Giver", map = 1453,
                x = 0.5, y = 0.5, chain = { 100, 101 } },
            { id = 8, dungeon = "5", name = "Ghostly Errand", level = 20, requires = 14, giver = "Ghost",
                inside = true },
            { id = 9, dungeon = "4", name = "Other Dungeon", level = 20, requires = 14, giver = "Nalpak",
                map = 1413, x = 0.5, y = 0.5 },
            { id = 12, dungeon = "7", name = "Not In The List", level = 20, requires = 14, giver = "Someone",
                map = 1440, x = 0.5, y = 0.5 },
        },
        steps = {
            [100] = { name = "Step One", requires = 10, giver = "Gryan Stoutmantle", map = 1436, x = 0.56, y = 0.47 },
            [101] = { name = "Step Two", requires = 12, giver = "Thomas", map = 1453, x = 0.6, y = 0.6 },
        },
    }
end

local function player(opts)
    opts = opts or {}
    local done, inLog = opts.done or {}, opts.inLog or {}
    return { level = opts.level or 20, faction = opts.faction or "Alliance", race = opts.race or "Human",
        class = opts.class or "WARRIOR",
        done = function(id)
            return done[id] == true
        end,
        inLog = function(id)
            return inLog[id] == true
        end }
end

local function shown(list)
    local parts = {}
    for _, entry in ipairs(list) do
        parts[#parts + 1] = entry.step and (entry.quest.id .. ">" .. entry.step) or tostring(entry.quest.id)
    end
    return table.concat(parts, " ")
end

describe("dungeon quests to pick up", function()
    before_each(function()
        DungeonQuests.setData(data())
    end)

    it("leaves out other factions, classes and races, quests too high and grey ones", function()
        assert.are.equal("1 4 7>100 8", shown(DungeonQuests.toGet({ ["5"] = true }, player())))
        assert.are.equal("1 3 4 7>100 8", shown(DungeonQuests.toGet({ ["5"] = true }, player({ class = "MAGE" }))))
        assert.are.equal("2 7>100 8",
            shown(DungeonQuests.toGet({ ["5"] = true }, player({ faction = "Horde", race = "Scourge" }))))
    end)

    it("counts grey quests out from the classic grey levels", function()
        assert.are.equal(0, DungeonQuests.greyLevel(5))
        assert.are.equal(13, DungeonQuests.greyLevel(20))
        assert.are.equal(35, DungeonQuests.greyLevel(45))
        assert.are.equal(51, DungeonQuests.greyLevel(60))
        assert.are.equal("1 4 6 7>100 8", shown(DungeonQuests.toGet({ ["5"] = true }, player({ level = 14 }))))
        assert.are.equal("1 4 5 7>100 8", shown(DungeonQuests.toGet({ ["5"] = true }, player({ level = 25 }))))
        local quests = data()
        quests.quests[6].level = 13
        DungeonQuests.setData(quests)
        assert.are.equal("1 4 7>100 8", shown(DungeonQuests.toGet({ ["5"] = true }, player({ level = 20 }))))
        assert.are.equal("1 4 6 7>100 8", shown(DungeonQuests.toGet({ ["5"] = true }, player({ level = 18 }))))
    end)

    it("leaves out quests done, done another way, lost, or in the log, and counts those in the log", function()
        local quests = data()
        quests.quests[1].doneBy = { 50 }
        quests.quests[4].lostIf = { 60 }
        DungeonQuests.setData(quests)
        local list, inLog = DungeonQuests.toGet({ ["5"] = true }, player({ done = { [50] = true, [60] = true },
            inLog = { [8] = true } }))
        assert.are.equal("7>100", shown(list))
        assert.are.equal(1, inLog)
    end)

    it("shows a chain's first open step, then the quest itself once the chain is done", function()
        local want = { ["5"] = true }
        assert.are.equal("1 4 7>101 8", shown(DungeonQuests.toGet(want, player({ done = { [100] = true } }))))
        local list, inLog = DungeonQuests.toGet(want, player({ done = { [100] = true }, inLog = { [101] = true } }))
        assert.are.equal("1 4 8", shown(list))
        assert.are.equal(1, inLog)
        assert.are.equal("1 4 7 8", shown(DungeonQuests.toGet(want, player({ done = { [100] = true, [101] = true } }))))
        assert.are.equal("6 7>100", shown(DungeonQuests.toGet(want, player({ level = 11 }))))
        assert.are.equal("6", shown(DungeonQuests.toGet(want, player({ level = 11, done = { [100] = true } }))))
    end)

    it("tells which dungeon quest a chain step leads to, never for one of the dungeon's own quests", function()
        local quests = data()
        quests.quests[7].chain = { 100, 8, 101 }
        DungeonQuests.setData(quests)
        assert.are.equal(7, DungeonQuests.leadsTo(100, "5").id)
        assert.is_nil(DungeonQuests.leadsTo(100, "4"))
        assert.is_nil(DungeonQuests.leadsTo(8, "5"))
        assert.is_nil(DungeonQuests.leadsTo(1, "5"))
    end)

    it("lists a quest of two dungeons once", function()
        local quests = data()
        quests.quests[#quests.quests + 1] = { id = 1, dungeon = "4", name = "Red Silk Bandanas", level = 20,
            requires = 14, faction = "Alliance" }
        DungeonQuests.setData(quests)
        assert.are.equal("1 4 7>100 8 9", shown(DungeonQuests.toGet({ ["4"] = true, ["5"] = true }, player())))
        local _, inLog = DungeonQuests.toGet({ ["4"] = true, ["5"] = true }, player({ inLog = { [1] = true } }))
        assert.are.equal(1, inLog)
    end)

    it("leaves a chain out while its open step is listed itself, and shows a shared step once", function()
        local quests = data()
        quests.quests[#quests.quests + 1] = { id = 10, dungeon = "5", name = "After Bandanas", level = 21,
            requires = 15, chain = { 1 } }
        quests.quests[#quests.quests + 1] = { id = 11, dungeon = "5", name = "Also Chained", level = 21,
            requires = 15, chain = { 100 } }
        DungeonQuests.setData(quests)
        assert.are.equal("1 4 7>100 8", shown(DungeonQuests.toGet({ ["5"] = true }, player())))
        assert.are.equal("10 11", shown(DungeonQuests.toGet({ ["5"] = true }, player({
            done = { [1] = true, [4] = true, [7] = true, [8] = true, [100] = true, [101] = true } }))))
    end)

    it("lists the quests in the log and done as well, whatever their level, but not those for others",
        function()
            local quests = data()
            quests.quests[1].lostIf = { 60 }
            DungeonQuests.setData(quests)
            local parts = {}
            for _, entry in ipairs(DungeonQuests.list({ ["5"] = true }, player({ level = 40,
                done = { [6] = true, [2] = true, [60] = true }, inLog = { [101] = true, [5] = true } }))) do
                parts[#parts + 1] = entry.quest.id .. entry.status .. (entry.step and (">" .. entry.step) or "")
            end
            assert.are.equal("5log 6done 7log>101", table.concat(parts, " "))
        end)

    it("only takes facts that hold together from the generated data", function()
        local generated = assert(loadfile("core/dungeonquestdata.lua"))(nil, {})
        local Dungeons = assert(loadfile("core/dungeons.lua"))(nil, {})
        local ids = {}
        assert.is_true(#generated.quests > 250)
        for _, quest in ipairs(generated.quests) do
            local key = quest.id .. "@" .. quest.dungeon
            assert.is_nil(ids[key], "quest " .. key .. " twice")
            ids[key] = true
            assert.is_not_nil(Dungeons.get(quest.dungeon), "quest " .. quest.id)
            assert.is_true(quest.faction == nil or quest.faction == "Alliance" or quest.faction == "Horde")
            assert.is_true(type(quest.name) == "string" and quest.name ~= "")
            assert.is_true(type(quest.level) == "number" and type(quest.requires) == "number", "quest " .. quest.id)
            for _, place in ipairs({ quest, unpack((function()
                local steps = {}
                for _, step in ipairs(quest.chain or {}) do
                    assert.is_not_nil(generated.steps[step], "step " .. step .. " of quest " .. quest.id)
                    steps[#steps + 1] = generated.steps[step]
                end
                return steps
            end)()) }) do
                if place.map then
                    assert.is_true(place.x >= 0 and place.x <= 1 and place.y >= 0 and place.y <= 1)
                end
            end
        end
    end)
end)

describe("a dungeon row's quests", function()
    local TO_GET = "|TInterface\\GossipFrame\\AvailableQuestIcon:12:12|t "

    local function setUp(opts)
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20, class = "WARRIOR",
            questLog = opts and opts.questLog })
        client.ns.DungeonQuests.setData(opts and opts.data or data())
        client.mapInfo[1436] = { name = "Westfall", mapType = 3 }
        client.mapInfo[1453] = { name = "Stormwind City", mapType = 3 }
        client.questTitles = { [1] = "Rote Seidenbandanas" }
        world:advance(12)
        client:slash("/dq")
        return world, client, client:find("CheckButton", "The Deadmines")
    end

    local function rowOf(client, pattern)
        local text = client:findText(pattern)
        return text and text.parent
    end

    local function mark(row)
        return ({ ["Interface\\GossipFrame\\AvailableQuestIcon"] = "!",
            ["Interface\\GossipFrame\\ActiveQuestIcon"] = "?" })[row.icon.texture]
    end

    local function marks(cell)
        local counts = {}
        for _, row in ipairs(cell.questBlock.rows) do
            if row.shown and row.icon.shown then
                local seen = mark(row)
                counts[seen] = (counts[seen] or 0) + 1
            end
        end
        return counts
    end

    it("folds open from its arrow or its !, with each quest's giver, zone and a Waypoint", function()
        local world, client, cell = setUp()
        assert.is_true(cell.fold.shown)
        assert.is_false(client:find("CheckButton", "Shadowfang Keep").fold.shown)
        assert.is_nil(cell.questBlock)
        local below = client:find("CheckButton", "Shadowfang Keep").point[5]
        cell.fold.scripts.OnClick(cell.fold)
        assert.is_true(client.ns.charDb.openQuests["5"])
        assert.is_true(cell.questBlock.shown)
        assert.are.same({ ["!"] = 4 }, marks(cell))
        assert.is_not_nil(client:findText("^Get from Scout Riell .*Westfall"))
        assert.is_not_nil(client:findText("^Chained  %- Do first: Step One %(quest%)$"))
        assert.is_not_nil(client:findText("^Get from Gryan Stoutmantle .*Westfall"))
        assert.are.equal("In dungeon", rowOf(client, "^Get from Ghost").note.text)
        assert.is_false(rowOf(client, "^Ghostly Errand$").waypoint.shown)
        assert.is_false(rowOf(client, "^Chained ").waypoint.shown)
        assert.is_true(rowOf(client, "^Get from Gryan Stoutmantle .*Westfall").waypoint.shown)
        assert.is_true(client:find("CheckButton", "Shadowfang Keep").point[5] < below - 100)
        client:fire("QUEST_DATA_LOAD_RESULT", 1, true)
        world:advance(1)
        local row = rowOf(client, "^Rote Seidenbandanas$")
        row.waypoint.scripts.OnClick(row.waypoint)
        assert.are.same({ map = 1436, x = 0.567, y = 0.474 }, client.waypoint)
        assert.is_true(client:logged("Waypoint set to Scout Riell, Westfall."))
        client:click("Button", TO_GET .. "4")
        assert.is_false(cell.questBlock.shown)
        assert.is_nil(client.ns.charDb.openQuests["5"])
        assert.are.equal(below, client:find("CheckButton", "Shadowfang Keep").point[5])
    end)

    it("shows the quests in the log after those to get, without a Waypoint, and leaves done ones out", function()
        local world, client, cell = setUp()
        local done = { [4] = true }
        client.env.C_QuestLog.IsQuestFlaggedCompleted = function(id)
            return done[id] == true
        end
        client.questLog[#client.questLog + 1] = { "The Deadmines", true }
        client.questLog[#client.questLog + 1] = { "Ghostly Errand", nil, 8 }
        client.questLog[#client.questLog + 1] = { "Step Two", nil, 101, nil, nil, nil, true }
        client.questTitles[101] = "Step Two"
        client.loadedQuests = { [101] = true }
        client:fire("QUEST_LOG_UPDATE")
        world:advance(1)
        assert.is_not_nil(client:find("Button", TO_GET .. "1"))
        cell.fold.scripts.OnClick(cell.fold)
        assert.are.same({ ["!"] = 1, ["?"] = 2 }, marks(cell))
        assert.is_nil(client:findText("^No Undead$"))
        assert.is_nil(client:findText("Do first: "))
        assert.is_nil(client:findText("^Chained"))
        assert.is_not_nil(client:findText("^Step Two  .*Leads to: Chained %(quest%)"))
        local errand, step = rowOf(client, "^Get from Ghost"), rowOf(client, "^Get from Thomas")
        assert.are.equal("In quest log", errand.note.text)
        assert.are.equal("|cff4fd06aComplete|r", step.note.text)
        assert.is_false(rowOf(client, "^Step Two").icon.desaturated)
        assert.is_false(errand.waypoint.shown)
        assert.is_true(rowOf(client, "^Ghostly Errand$").icon.desaturated)
        client.questLog[#client.questLog - 1][7] = true
        client.questLog[#client.questLog][7] = nil
        client:fire("QUEST_LOG_UPDATE")
        world:advance(1)
        assert.are.equal("|cff4fd06aComplete|r", rowOf(client, "^Get from Ghost").note.text)
        assert.are.equal("?", mark(rowOf(client, "^Step Two")))
        assert.is_true(rowOf(client, "^Step Two").icon.desaturated)
        assert.are.equal("In quest log", rowOf(client, "^Get from Thomas").note.text)
        assert.is_false(rowOf(client, "^Ghostly Errand$").icon.desaturated)
        assert.is_not_nil(client:findText("^Get from Thomas .*Stormwind City"))
        local bandanas = rowOf(client, "[Bb]andanas$")
        assert.are.equal("!", mark(bandanas))
        assert.is_false(bandanas.icon.desaturated)
        assert.is_true(bandanas.point[5] > errand.point[5])
    end)

    it("says a quest an item starts starts from that item", function()
        local _, client, cell = setUp({ data = { steps = {}, quests = {
            { id = 20, dungeon = "5", name = "The Shard", level = 20, requires = 14, starter = "Glowing Shard",
                map = 1436, x = 0.5, y = 0.5 },
        } } })
        cell.fold.scripts.OnClick(cell.fold)
        assert.is_not_nil(client:findText("^Starts from Glowing Shard · Westfall$"))
    end)

    it("shows every quest, the block as tall as its quests, and leaves the wheel to the window", function()
        local quests = { quests = {}, steps = {} }
        for id = 1, 30 do
            quests.quests[id] = { id = id, dungeon = "5", name = string.format("Quest %02d", id), level = 20,
                requires = 14, giver = "Giver", map = 1436, x = 0.5, y = 0.5 }
        end
        local _, client, cell = setUp({ data = quests })
        cell.fold.scripts.OnClick(cell.fold)
        assert.is_not_nil(client:findText("^Quest 01$"))
        assert.is_not_nil(client:findText("^Quest 30$"))
        assert.is_nil(client:findText("scroll for more"))
        local block = cell.questBlock
        assert.is_nil(block.scripts.OnMouseWheel)
        assert.are.equal(2 + 60 * 35 + 12, block.height)
    end)

    it("puts the quest givers in the player's zone first", function()
        local _, client, cell = setUp()
        client.ns.ZoneMap.setGraph({ near = { [1436] = { [1453] = true }, [1453] = { [1436] = true } }, names = {} })
        client.positions.player = { 1453, 0.5, 0.5 }
        cell.fold.scripts.OnClick(cell.fold)
        assert.is_true(rowOf(client, "^No Undead$").point[5] > rowOf(client, "[Bb]andanas$").point[5])
        assert.is_true(rowOf(client, "[Bb]andanas$").point[5] > rowOf(client, "^Ghostly Errand$").point[5])
    end)
end)
