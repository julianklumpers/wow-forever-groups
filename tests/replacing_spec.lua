local World = require("tests.helpers.wowmock")

local CONNECT = 8

local function listClass(world, name, roles, class, age)
    world:list(name, roles, 799, 20, age)
    world.listings[#world.listings].class = class
end

-- A full group the tank formed from the Group Finder.
-- opts: lead (the search started as leader), variety (class variety on, as
-- in the addon; the test helper has it off).
local function fullGroup(opts)
    opts = opts or {}
    local world = World.new()
    local client = world:addClient("Tanky Mctank", { level = 20, class = "WARRIOR", classVariety = opts.variety })
    client.ns.db.noListing = true
    client.ns.charDb.wantsLead = opts.lead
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
    return world, client
end

local function invited(client, name)
    for _, other in ipairs(client.invites) do
        if other == name then
            return true
        end
    end
    return false
end

describe("the group the player builds", function()
    it("stays followed when WoW's party from the first invite breaks up on a decline", function()
        local world = World.new()
        local client = world:addClient("Tanky Mctank", { level = 20, class = "WARRIOR" })
        client.ns.db.noListing = true
        listClass(world, "Dps Rogue", "D", "ROGUE", 900)
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:slash("/dq fill")
        world:advance(200)
        assert.is_true(client.ns.Filler.isActive())
        assert.is_true(client.ns.GroupView.isTracking())
        client.inGroup, client.isLeader = true, true
        client:fire("GROUP_ROSTER_UPDATE")
        client:system("Dps Rogue declines your group invitation.")
        client.inGroup = nil
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(2)
        assert.is_true(client.ns.GroupView.isTracking())
        for name, class in pairs({ Heal = "PRIEST", ["Dps Mage"] = "MAGE", ["Dps Hunter"] = "HUNTER" }) do
            client.partyClasses[name] = class
            client:joins(name)
        end
        client.partyClasses["Late Rogue"] = "ROGUE"
        client:joins("Late Rogue")
        world:advance(5)
        assert.are.equal("complete", client.ns.SeekStatus.current().kind)
    end)

    it("shows Join, locked, to a player who joined and leads the group built for them", function()
        local world = World.new()
        local client = world:addClient("Eva Lion", { level = 20, class = "HUNTER" })
        client.ns.db.noListing = true
        listClass(world, "Tank", "T", "WARRIOR", 900)
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "DPS")
        client:click("Button", "None")
        client:click("CheckButton", "The Deadmines")
        client:click("Button", "FIND GROUP")
        world:advance(40)
        assert.is_true(client.ns.Filler.isActive())
        client.partyClasses.Tank = "WARRIOR"
        client:joins("Tank")
        world:advance(1)
        local ui = client.ns.WindowParts.ui
        assert.are.equal("leader", client.ns.Party.state())
        assert.is_true(ui.joinChoice.chosen)
        assert.is_false(ui.leadChoice.chosen)
        assert.is_false(client:find("Button", "Join").enabled)
    end)

    it("shows Lead, locked, to a party's leader whose search filled the group, whatever was chosen alone", function()
        local world = World.new()
        local client = world:addClient("Eva Lion", { level = 20, class = "HUNTER" })
        client.ns.db.noListing = true
        listClass(world, "Heal", "H", "PRIEST", 900)
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "DPS")
        client:click("Button", "None")
        client:click("CheckButton", "The Deadmines")
        client.party, client.isLeader = { "Party Tank" }, true
        client.partyClasses["Party Tank"] = "WARRIOR"
        client.roles["Party Tank"] = "TANK"
        client:fire("GROUP_ROSTER_UPDATE")
        assert.is_nil(client.ns.charDb.wantsLead)
        client:click("Button", "CREATE GROUP")
        world:advance(40)
        assert.is_true(client.ns.GroupView.isTracking())
        client.partyClasses.Heal = "PRIEST"
        client:joins("Heal")
        world:advance(1)
        local ui = client.ns.WindowParts.ui
        assert.is_true(ui.leadChoice.chosen)
        assert.is_false(ui.joinChoice.chosen)
        client.ns.charDb.groupContext.led = nil
        client.ns.Window.refresh()
        assert.is_true(ui.leadChoice.chosen)
    end)

    it("stays followed through a declined first invite of a group the queue formed", function()
        local world = World.new()
        local client = world:addClient("Tanky Mctank", { level = 20, class = "WARRIOR" })
        world:advance(CONNECT)
        client.ns.GroupView.track("5")
        client.inGroup, client.isLeader = true, true
        client:fire("GROUP_ROSTER_UPDATE")
        client.inGroup = nil
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(2)
        assert.is_true(client.ns.GroupView.isTracking())
    end)
end)

describe("players who left the group the player leads", function()
    it("shows who left, the run's progress and Who is looking, with Find replacement", function()
        local world, client = fullGroup()
        assert.are.equal("complete", client.ns.SeekStatus.current().kind)
        client:leaves("Dps Rogue")
        world:advance(1)
        local seek = client.ns.SeekStatus.current()
        assert.are.equal("replacing", seek.kind)
        assert.are.equal(4, seek.found)
        assert.is_false(seek.searching)
        assert.is_not_nil(client:findText("^Your group$"))
        assert.is_not_nil(client:findText("^1 player left$"))
        assert.is_not_nil(client:findText("^Choose which classes may fill each open spot"))
        assert.is_not_nil(client:findText("^Dps Rogue left$"))
        assert.is_not_nil(client:findText("^Dps Rogue$"))
        assert.is_not_nil(client:findText("^Left the group  ·  just now$"))
        assert.is_not_nil(client:findText("^Bosses killed$"))
        assert.is_not_nil(client:find("Button", "Invite back"))
        assert.is_not_nil(client:find("Button", "FIND REPLACEMENT"))
        assert.is_not_nil(client:find("Button", "End run"))
        assert.is_true(client:frame("ForeverGroupsQueueFrame").shown)
        assert.is_false(client:frame("ForeverGroupsBossFrame").shown == true)
        assert.are.equal("1 open  ·  DPS", client.ns.WindowParts.ui.searchLine.text)
    end)

    it("offers Find replacement to a ghost outside the dungeon after a wipe, not once out alive", function()
        local world, client = fullGroup()
        client.inInstance, client.instanceName = true, "The Deadmines"
        client:fire("PLAYER_ENTERING_WORLD")
        world:advance(1)
        client.dead = true
        client:fire("PLAYER_DEAD")
        client.inInstance = false
        client:fire("PLAYER_ENTERING_WORLD")
        world:advance(1)
        client:leaves("Dps Rogue")
        world:advance(1)
        assert.are.equal("replacing", client.ns.SeekStatus.current().kind)
        assert.is_not_nil(client:find("Button", "FIND REPLACEMENT"))
        client.dead = nil
        client:fire("PLAYER_UNGHOST")
        world:advance(1)
        assert.is_nil(client:find("Button", "FIND REPLACEMENT"))
    end)

    it("offers no Find replacement to a player who dies in the open world after coming out alive", function()
        local world, client = fullGroup()
        client.inInstance, client.instanceName = true, "The Deadmines"
        client:fire("PLAYER_ENTERING_WORLD")
        world:advance(1)
        client.inInstance = false
        client:fire("PLAYER_ENTERING_WORLD")
        world:advance(1)
        client:leaves("Dps Rogue")
        world:advance(1)
        assert.is_nil(client:find("Button", "FIND REPLACEMENT"))
        world:advance(600)
        client.dead = true
        client:fire("PLAYER_DEAD")
        world:advance(1)
        assert.is_nil(client:find("Button", "FIND REPLACEMENT"))
        assert.are_not.equal("replacing", (client.ns.SeekStatus.current() or {}).kind)
        client.dead = nil
        client.inInstance = true
        client:fire("PLAYER_ENTERING_WORLD")
        world:advance(1)
        client.dead = true
        client:fire("PLAYER_DEAD")
        client.inInstance = false
        client:fire("PLAYER_ENTERING_WORLD")
        world:advance(1)
        assert.is_not_nil(client:find("Button", "FIND REPLACEMENT"))
    end)

    it("never lists the player among those who left, also when their name was not known yet", function()
        local world, client = fullGroup()
        local self = client.ns.selfName
        client.ns.selfName = nil
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(1)
        client.ns.selfName = self
        client:leaves("Dps Rogue")
        world:advance(1)
        local function names(list)
            local out = {}
            for _, leaver in ipairs(list) do
                out[#out + 1] = leaver.name
            end
            return out
        end
        assert.are.same({ "Dps Rogue" }, names(client.ns.charDb.leavers))
        table.insert(client.ns.charDb.leavers, { name = self, at = 0 })
        client.ns.charDb.leavers[2].at = client.env.GetServerTime() - 60
        assert.are.same({ "Dps Rogue" }, names(client.ns.Run.leavers()))
    end)

    it("says a player who was offline when they left disconnected", function()
        local world, client = fullGroup()
        client.offline["Dps Mage"] = true
        client:fire("GROUP_ROSTER_UPDATE")
        client:leaves("Dps Mage")
        world:advance(1)
        assert.is_not_nil(client:findText("^Disconnected  ·  just now$"))
        assert.are.equal("MAGE", client.ns.Run.leavers()[1].class)
        assert.are.equal("D", client.ns.Run.leavers()[1].role)
    end)

    it("invites a player back, and leaves them out of the list once back", function()
        local world, client = fullGroup()
        client:leaves("Dps Rogue")
        world:advance(1)
        client:click("Button", "Invite back")
        assert.is_true(invited(client, "Dps Rogue"))
        assert.is_false(client:find("Button", "Invite back").enabled)
        client:joins("Dps Rogue")
        world:advance(1)
        assert.are.equal(0, #client.ns.Run.leavers())
        assert.are.equal("complete", client.ns.SeekStatus.current().kind)
    end)

    it("keeps the panel while Find replacement searches, the class choices locked", function()
        local world, client = fullGroup()
        client:leaves("Dps Rogue")
        world:advance(1)
        client:click("Button", "FIND REPLACEMENT")
        world:advance(1)
        local seek = client.ns.SeekStatus.current()
        assert.are.equal("replacing", seek.kind)
        assert.is_true(seek.searching)
        assert.is_not_nil(client:findText("^Finding replacements"))
        assert.is_not_nil(client:findText("^Forever Groups is looking for players who fit the open spots"))
        assert.is_truthy(client.ns.WindowParts.ui.searchLine.text:find("finding replacements %(4/5%)$"))
        assert.is_not_nil(client:find("Button", "STOP SEARCHING"))
    end)

    it("shows the panel while connecting too", function()
        local world, client = fullGroup()
        client:leaves("Dps Rogue")
        world:advance(1)
        local engine = client.ns.engine
        client.ns.engine = nil
        client.ns.Window.refresh()
        assert.are.equal("replacing", client.ns.SeekStatus.current().kind)
        assert.is_not_nil(client:findText("^1 player left$"))
        assert.is_nil(client:find("Button", "Share my quests"))
        client.ns.engine = engine
    end)

    local function pickClass(client, class)
        local open
        for _, card in ipairs(client.ns.WindowParts.ui.groupPanel.cards) do
            if card.shown and card.wishSlot then
                open = card
            end
        end
        assert.is_not_nil(open)
        for _, item in ipairs(client:dropdownItems(open)) do
            if item.text == class then
                item.pick()
            end
        end
    end

    it("invites only the class chosen on the open place, over the class the group lacks", function()
        local world, client = fullGroup({ variety = true })
        client:leaves("Dps Rogue")
        listClass(world, "Rogue Two", "D", "ROGUE", 900)
        listClass(world, "Mage Two", "D", "MAGE", 10)
        world:advance(1)
        pickClass(client, "Mage")
        client:click("Button", "FIND REPLACEMENT")
        world:advance(2)
        client:press("W")
        world:advance(5)
        assert.is_true(invited(client, "Mage Two"))
        assert.is_false(invited(client, "Rogue Two"))
    end)

    it("without a class chosen, prefers a class the group lacks over one who waited longer", function()
        local world, client = fullGroup({ variety = true })
        client:leaves("Dps Rogue")
        listClass(world, "Rogue Two", "D", "ROGUE", 10)
        listClass(world, "Mage Two", "D", "MAGE", 900)
        world:advance(1)
        client:click("Button", "FIND REPLACEMENT")
        world:advance(2)
        client:press("W")
        world:advance(5)
        assert.is_true(invited(client, "Rogue Two"))
        assert.is_false(invited(client, "Mage Two"))
    end)

    it("keeps the level limit of a search started as leader for the replacement", function()
        local world, client = fullGroup({ lead = true })
        client.ns.charDb.levelsOn = true
        client.ns.charDb.levelLimit = { min = 18, max = 20 }
        client:leaves("Dps Rogue")
        world:list("Dps High", "D", 799, 21, 950)
        world:list("Dps Fits", "D", 799, 18, 10)
        world:advance(1)
        client:click("Button", "FIND REPLACEMENT")
        world:advance(2)
        client:press("W")
        world:advance(5)
        assert.is_true(invited(client, "Dps Fits"))
        assert.is_false(invited(client, "Dps High"))
    end)

    it("prefers the replacement closest to the group's level", function()
        local world, client = fullGroup()
        client:leaves("Dps Rogue")
        world:list("Dps Low", "D", 799, 17, 950)
        world:list("Dps Close", "D", 799, 20, 10)
        world:advance(1)
        client:click("Button", "FIND REPLACEMENT")
        world:advance(2)
        client:press("W")
        world:advance(5)
        assert.is_true(invited(client, "Dps Close"))
        assert.is_false(invited(client, "Dps Low"))
    end)

    it("forgets who left once the group falls apart, also for a new group from a typed search", function()
        local world, client = fullGroup()
        client:leaves("Dps Rogue")
        world:advance(1)
        assert.are.equal(1, #client.ns.Run.leavers())
        for _, name in ipairs({ "Heal", "Dps Mage", "Dps Hunter" }) do
            client:leaves(name)
        end
        world:advance(5)
        assert.is_false(client.ns.GroupView.isTracking())
        world.listings = {}
        listClass(world, "Heal Two", "H", "PRIEST", 900)
        listClass(world, "Mage Two", "D", "MAGE", 900)
        listClass(world, "Hunter Two", "D", "HUNTER", 900)
        listClass(world, "Rogue Two", "D", "ROGUE", 900)
        client:slash("/dq join tank all")
        world:advance(1)
        client:slash("/dq fill")
        world:advance(2)
        for name, class in pairs({ ["Heal Two"] = "PRIEST", ["Mage Two"] = "MAGE", ["Hunter Two"] = "HUNTER",
            ["Rogue Two"] = "ROGUE" }) do
            client.partyClasses[name] = class
            client:joins(name)
        end
        world:advance(65)
        client:leaves("Rogue Two")
        world:advance(1)
        local names = {}
        for _, leaver in ipairs(client.ns.Run.leavers()) do
            names[#names + 1] = leaver.name
        end
        assert.are.same({ "Rogue Two" }, names)
    end)

    it("keeps who left for the whole run, once per player, until End run", function()
        local world, client = fullGroup()
        client:leaves("Dps Rogue")
        world:advance(1)
        world:advance(1800)
        assert.are.equal(1, #client.ns.Run.leavers())
        assert.is_not_nil(client:findText("^1 left this run$"))
        assert.is_not_nil(client:findText("^Left the group  ·  30 min ago$"))
        client:joins("Dps Rogue")
        world:advance(1)
        client:leaves("Dps Rogue")
        world:advance(1)
        assert.are.equal(1, #client.ns.Run.leavers())
        client:click("Button", "End run")
        assert.are.equal(0, #client.ns.Run.leavers())
    end)
end)

describe("a group that goes in before it is full", function()
    it("shows the open places without the old text, and says open, not left", function()
        local world = World.new()
        local client = world:addClient("Tanky Mctank", { level = 20, class = "WARRIOR" })
        client.ns.db.noListing = true
        listClass(world, "Heal", "H", "PRIEST", 900)
        listClass(world, "Dps Mage", "D", "MAGE", 900)
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:slash("/dq fill")
        world:advance(2)
        client.partyClasses = { Heal = "PRIEST", ["Dps Mage"] = "MAGE" }
        client:joins("Heal")
        client:joins("Dps Mage")
        world:advance(2)
        assert.is_true(client.ns.Filler.isActive())
        client.ns.Window.refresh()
        assert.is_not_nil(client:findText("^DPS wanted$"))
        client.inInstance, client.instanceName = true, "The Deadmines"
        client:fire("PLAYER_ENTERING_WORLD")
        world:advance(1)
        client.ns.Window.refresh()
        local seek = client.ns.SeekStatus.current()
        assert.are.equal("replacing", seek.kind)
        assert.is_true(seek.neverFull)
        assert.is_true(seek.searching)
        assert.is_nil(client:findText("^DPS wanted$"))
        assert.is_nil(client:findText("^Left the group$"))
        assert.is_nil(client:findText("^Finding replacements"))
        assert.is_not_nil(client:findText("^2 open"))
        client:click("Button", "STOP SEARCHING")
        world:advance(1)
        assert.is_not_nil(client:findText("^2 open$"))
        assert.is_nil(client:findText("players left$"))
    end)
end)

describe("the window's small parts", function()
    it("says the entrance in party chat in English on a German client", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20, locale = "deDE" })
        world:advance(30)
        client.ns.Dungeons.localNames["5"] = "Die Todesminen"
        client.ns.Entrances.shareWithParty("5")
        local said
        for _, w in ipairs(client.whispers) do
            if w.chatType == "PARTY" then
                said = w.text
            end
        end
        assert.are.equal("Entrance of The Deadmines: ", string.sub(said, 1, 27))
    end)

    it("leaves WoW's tooltip at its own size, also for something in the window", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20 })
        world:advance(30)
        client:slash("/dq")
        local W = client.ns.WindowParts
        W.setWindowSize(0.7)
        local tip = client.env.GameTooltip
        tip:SetScale(0.9)
        tip:SetOwner(W.ui.join)
        assert.are.equal(0.9, tip:GetScale())
        tip:SetOwner(client.env.UIParent)
        assert.are.equal(0.9, tip:GetScale())
    end)

    it("puts Needed most on the right of the role row, in its middle", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20 })
        world:advance(30)
        client:slash("/dq")
        local toggle = client.ns.WindowParts.roleToggles.T
        assert.are.equal("RIGHT", toggle.needed.point[1])
        assert.are.equal(toggle, toggle.needed.point[2])
    end)
end)

describe("a run in Stratholme, whose two wings share one instance name", function()
    local function undeadGroup()
        local world = World.new()
        local client = world:addClient("Tanky Mctank", { level = 58, class = "WARRIOR" })
        client.ns.db.noListing = true
        client.ns.db.autoReplace = true
        for _, listing in ipairs({ { "Heal", "H", "PRIEST" }, { "Dps Mage", "D", "MAGE" },
            { "Dps Hunter", "D", "HUNTER" }, { "Dps Rogue", "D", "ROGUE" }, { "Dps Warlock", "D", "WARLOCK" } }) do
            world:list(listing[1], listing[2], 1603, 58, 900)
            world.listings[#world.listings].class = listing[3]
        end
        world:list("Living Dps", "D", 816, 58, 900)
        world.listings[#world.listings].class = "MAGE"
        world:advance(8)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:click("Button", "None")
        client:click("CheckButton", "Stratholme: Undead")
        client:slash("/dq fill")
        world:advance(2)
        for name, class in pairs({ Heal = "PRIEST", ["Dps Mage"] = "MAGE", ["Dps Hunter"] = "HUNTER",
            ["Dps Rogue"] = "ROGUE" }) do
            client.partyClasses[name] = class
            client:joins(name)
        end
        world:advance(65)
        return world, client
    end

    it("replaces for Undead when WoW reported no group for a moment as the leader came in", function()
        local world, client = undeadGroup()
        local party = client.party
        client.party = {}
        client.inInstance, client.instanceName = true, "Stratholme"
        client:fire("PLAYER_ENTERING_WORLD")
        client.party = party
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(1)
        assert.are.equal("35", client.ns.Run.current().dungeon)
        client:leaves("Dps Rogue")
        world:advance(3)
        assert.are.equal("35", client.ns.Filler.dungeon())
        assert.are.equal("Dps Warlock", client.invites[#client.invites])
        assert.is_false(invited(client, "Living Dps"))
    end)

    it("asks no replacement for a group it doesn't follow until a boss down tells the wing", function()
        local world = World.new()
        local client = world:addClient("Tanky Mctank", { level = 58, class = "WARRIOR" })
        client.ns.db.noListing = true
        world:list("Living Dps", "D", 816, 58, 900)
        world:list("Undead Dps", "D", 1603, 58, 900)
        world:advance(8)
        client.party, client.isLeader = { "Heal", "Dps A", "Dps B", "Dps C" }, true
        client:fire("GROUP_ROSTER_UPDATE")
        client.inInstance, client.instanceName = true, "Stratholme"
        client:fire("PLAYER_ENTERING_WORLD")
        world:advance(1)
        client:leaves("Dps A")
        world:advance(1)
        assert.are.equal(0, #client.popups)
        assert.is_true(client:logged("which wing of Stratholme this is is not known yet"))
        client:joins("Dps A")
        world:advance(1)
        client:fire("ENCOUNTER_END", 480, "Nerub'enkan", 1, 5, 1)
        assert.are.equal("35", client.ns.Run.current().dungeon)
        client:leaves("Dps B")
        world:advance(1)
        assert.are.equal(1, #client.popups)
        client:acceptStaticPopup()
        world:advance(3)
        assert.are.equal("35", client.ns.Filler.dungeon())
        assert.is_false(invited(client, "Living Dps"))
    end)
end)
