local World = require("tests.helpers.wowmock")
local Matchmaker = require("core.matchmaker")
local Playstyles = require("core.playstyles")

local LEARNING, RELAXED, SERIOUS, EXPERT = 1, 2, 3, 4

local function entry(id, joinedAt, role, playstyle)
    return { id = id, joinedAt = joinedAt, dungeons = { "DM" }, members = { { name = id, roles = role, level = 20 } },
        playstyle = playstyle }
end

local function ids(group)
    local list = {}
    for _, e in ipairs(group.entries) do
        list[#list + 1] = e.id
    end
    table.sort(list)
    return list
end

describe("playstyles", function()
    it("go together within a camp: Learning with Relaxed, Serious with Expert", function()
        assert.is_true(Playstyles.compatible(LEARNING, RELAXED))
        assert.is_true(Playstyles.compatible(SERIOUS, EXPERT))
        assert.is_false(Playstyles.compatible(RELAXED, SERIOUS))
        assert.is_false(Playstyles.compatible(LEARNING, EXPERT))
        assert.is_true(Playstyles.compatible(Playstyles.ANY, EXPERT))
    end)

    it("never puts the two camps in one group", function()
        local entries = {
            entry("Tank", 1, "T", RELAXED), entry("FastHeal", 2, "H", EXPERT), entry("CalmHeal", 3, "H", LEARNING),
            entry("Dps1", 4, "D"), entry("Dps2", 5, "D"), entry("Dps3", 6, "D", SERIOUS), entry("Dps4", 7, "D"),
        }
        local groups = Matchmaker.findGroups(entries)
        assert.are.equal(1, #groups)
        assert.are.same({ "CalmHeal", "Dps1", "Dps2", "Dps4", "Tank" }, ids(groups[1]))
        assert.are.same({ RELAXED, LEARNING }, groups[1].playstyles)
    end)

    it("keeps the camps apart when the longest waiting player has no preference", function()
        local entries = {
            entry("Tank", 1, "T"), entry("FastHeal", 2, "H", EXPERT), entry("CalmDps", 3, "D", RELAXED),
            entry("Dps4", 4, "D"), entry("Dps5", 5, "D"), entry("Dps6", 6, "D"),
        }
        local groups = Matchmaker.findGroups(entries)
        assert.are.same({ "Dps4", "Dps5", "Dps6", "FastHeal", "Tank" }, ids(groups[1]))
        local partial = Matchmaker.findPartialGroup({ entry("Tank", 1, "T"), entry("FastHeal", 2, "H", EXPERT),
            entry("CalmDps", 3, "D", RELAXED) }, { T = 1, H = 1, D = 3 }, 1000, 120, 2)
        assert.are.same({ "FastHeal", "Tank" }, ids(partial))
    end)

    it("names a group by the playstyle most players picked", function()
        assert.are.same({ LEARNING, RELAXED }, Playstyles.mix({
            { playstyle = RELAXED, players = 1 }, { playstyle = LEARNING, players = 2 },
        }))
        assert.are.same({ EXPERT, SERIOUS }, Playstyles.mix({
            { playstyle = EXPERT, players = 3 }, { playstyle = SERIOUS, players = 1 }, { players = 1 },
        }))
        assert.are.same({ SERIOUS, EXPERT }, Playstyles.mix({
            { playstyle = EXPERT, players = 1 }, { playstyle = SERIOUS, players = 1 },
        }))
        assert.are.same({}, Playstyles.mix({ { players = 5 } }))
    end)

    it("keeps the camps apart in a group that leaves roles for the Group Finder too", function()
        local entries = { entry("Tank", 1, "T", EXPERT), entry("Heal", 2, "H", RELAXED), entry("Dps", 3, "D") }
        local group = Matchmaker.findPartialGroup(entries, { T = 1, H = 1, D = 3 }, 1000, 120, 2)
        assert.are.same({ "Dps", "Tank" }, ids(group))
        assert.are.same({ EXPERT }, group.playstyles)
    end)
end)

describe("playstyles in the game", function()
    local function queue(world, name, role, style)
        local client = world:addClient(name, { level = 20 })
        world:advance(8)
        if style then
            client:slash("/dq style " .. style)
        end
        client:slash("/dq join " .. role .. " dm")
        world:advance(1)
        return client
    end

    it("forms a group from one camp and shows its playstyles", function()
        local world = World.new()
        local players = { { "Tanky Mctank", "tank", "relaxed" }, { "Fast Heal", "healer", "expert" },
            { "Calm Heal", "healer", "learning" }, { "Dps 1", "dps" }, { "Dps 2", "dps" }, { "Dps 3", "dps" } }
        local clients = {}
        for i, p in ipairs(players) do
            clients[i] = world:addClient(p[1], { level = 20 })
        end
        world:advance(8)
        for i, p in ipairs(players) do
            clients[i]:slash("/dq style " .. (p[3] or "any"))
            clients[i]:slash("/dq join " .. p[2] .. " dm")
        end
        world:advance(20)
        local tank, fast = clients[1], clients[2]
        assert.is_true(tank:proposalShown())
        assert.is_not_nil(tank:findText("^The Deadmines$"))
        assert.is_not_nil(tank:findText("^Relaxed · Learning$"))
        local _, _, popup = tank.ns.Popup.parts()
        assert.are.equal("You play", popup.youPlay.text)
        assert.are.equal("Tank", popup.youRole.text)
        assert.is_false(fast:proposalShown())
        assert.is_not_nil(fast.ns.engine.myEntry)
    end)

    local function proposeTo(client, seq, partner, playstyles)
        local before = #client.sent
        client.ns.engine:addProposal("Tanky Mctank", {
            seq = seq, dungeon = "5", entries = { { { name = partner, role = "T" } },
                { { name = client.name, role = "H" } } }, missing = "DDD", playstyles = playstyles,
        })
        for i = before + 1, #client.sent do
            local answer = client.sent[i]:match("^v2|A|Tanky Mctank|" .. seq .. "|(%a)$")
            if answer then
                return answer
            end
        end
    end

    it("turns down a proposal that mixes the camps", function()
        local world = World.new()
        local expert = queue(world, "Fast Heal", "healer", "expert")
        queue(world, "Tanky Mctank", "tank", "relaxed")
        world:advance(2)
        assert.are.equal("C", proposeTo(expert, 1, "Tanky Mctank", {}))
        assert.are.equal("C", proposeTo(expert, 2, "Unknown Tank", { RELAXED }))
        assert.is_false(expert:proposalShown())
        assert.are.equal("R", proposeTo(expert, 3, "Unknown Tank", { SERIOUS }))
    end)

    it("only invites Group Finder players whose playstyle fits", function()
        local world = World.new()
        world:list("Expert Heal", "H", 799, 20, 400, "Expert")
        world:list("Calm Heal", "H", 799, 20, 300, "Learning")
        local tank = world:addClient("Solo Tank", { level = 20 })
        world:advance(30)
        tank:slash("/dq style relaxed")
        tank:slash("/dq join tank dm")
        world:advance(3)
        assert.are.same({ "Calm Heal" }, tank.invites)
        tank:press("W")
        assert.are.equal(World.PLAYSTYLE.FunRelaxed, tank.listingArgs[1].generalPlaystyle)
    end)

    it("only asks Group Finder groups whose playstyle fits", function()
        local world = World.new()
        world:listGroup("Fast Group", 799, { T = 0, H = 0, D = 2 }, 400, "Expert")
        world:listGroup("Calm Group", 799, { T = 0, H = 0, D = 2 }, 300, "FunRelaxed")
        local solo = world:addClient("Solo Dps", { level = 20 })
        world:advance(30)
        solo:slash("/dq style learning")
        solo:slash("/dq join dps dm")
        world:advance(2)
        local asked = {}
        for _, w in ipairs(solo.whispers) do
            if w.text:find("could you invite me") then
                asked[#asked + 1] = w.target
            end
        end
        assert.are.same({ "Calm Group" }, asked)
    end)

    local function pick(client, word)
        for _, item in ipairs(client:dropdownItems(client:find("DropdownButton", client.ns.Playstyle.word(
            client.ns.Playstyle.mine())))) do
            if item.text == word then
                return item.pick()
            end
        end
        error("no playstyle " .. word)
    end

    it("lets the player choose in WoW's dropdown in the left column", function()
        local world = World.new()
        local client = world:addClient("Solo Tank", { level = 20 })
        world:advance(30)
        client:slash("/dq")
        assert.are.equal(0, client.ns.Playstyle.mine())
        assert.is_not_nil(client:findText("^PLAYSTYLE$"))
        local items = client:dropdownItems(client:find("DropdownButton", "Any"))
        local words, selected = {}, {}
        for _, item in ipairs(items) do
            words[#words + 1] = item.text
            if item.selected then
                selected[#selected + 1] = item.text
            end
        end
        assert.are.same({ "Any", "Relaxed", "Learning", "Serious", "Expert" }, words)
        assert.are.same({ "Any" }, selected)
        assert.are.equal("Grouped with everyone.", items[1].tooltip[3])
        pick(client, "Expert")
        assert.are.equal(EXPERT, client.ns.charDb.playstyle)
        assert.is_not_nil(client:find("DropdownButton", "Expert"))
        client:slash("/dq style any")
        assert.is_not_nil(client:find("DropdownButton", "Any"))
        assert.are.equal(World.PLAYSTYLE.FunRelaxed, client.ns.Playstyle.listingValue())
        pick(client, "Expert")
        client:click("CheckButton", "Tank")
        client:slash("/dq join tank dm")
        client.ns.Filler.stop()
        world:advance(1)
        assert.are.equal(EXPERT, client.ns.engine.myEntry.playstyle)
        assert.is_not_nil(client:findText("^Tank  ·  Expert or Serious  ·  1 dungeon  ·  Joining$"))
    end)

    it("falls back to its own list on a client without WoW's dropdown", function()
        local world = World.new()
        local client = world:addClient("Solo Tank", { level = 20, noDropdownButton = true })
        world:advance(30)
        client:slash("/dq")
        client:click("Button", "Any")
        local menu = client:frame("ForeverGroupsPlaystyleMenu")
        assert.is_true(menu:IsShown())
        client:click("Button", "Learning", menu)
        assert.is_false(menu:IsShown())
        assert.are.equal(LEARNING, client.ns.charDb.playstyle)
        assert.is_not_nil(client:find("Button", "Learning"))
    end)

    it("opens its own list, not WoW's menu, while WoW's Gamepad UI is on", function()
        local world = World.new()
        local client = world:addClient("Solo Tank", { level = 20 })
        client.env.InputUtil = { IsGamepadUIEnabled = function() return true end }
        world:advance(30)
        client:slash("/dq")
        local button = client:find("DropdownButton", "Any")
        button:SetMenuOpen(true)
        local menu = client:frame("ForeverGroupsOwnMenu")
        assert.is_true(menu:IsShown())
        client:click("Button", "Learning", menu)
        assert.is_false(menu:IsShown())
        assert.are.equal(LEARNING, client.ns.charDb.playstyle)
        assert.are.equal(0, button.menuClosed or 0)
    end)

    it("keeps its own list and submenu open while ticking a check", function()
        local world = World.new()
        local client = world:addClient("Solo Tank", { level = 20 })
        client.env.InputUtil = { IsGamepadUIEnabled = function() return true end }
        world:advance(30)
        local ticked = false
        local owner = client.env.CreateFrame("Button", nil, client.env.UIParent)
        owner:Show()
        client.ns.OwnMenu.toggle(owner, function(_, root)
            local sub = root:CreateButton("Roles")
            sub:CreateCheckbox("Tank", function() return ticked end, function() ticked = not ticked end)
        end)
        local menu = client:frame("ForeverGroupsOwnMenu")
        client:click("Button", "Roles", menu)
        client:click("Button", "Tank")
        assert.is_true(ticked)
        assert.is_true(menu:IsShown())
        local tank = client:find("Button", "Tank")
        assert.is_not_nil(tank)
        assert.is_true(tank.check:IsShown())
        client.ns.OwnMenu.toggle(owner)
        assert.is_false(menu:IsShown())
    end)
end)
