local World = require("tests.helpers.wowmock")

local function plain(text)
    return (string.gsub(string.gsub(text, "|c%x%x%x%x%x%x%x%x", ""), "|r", ""))
end

local CONNECT = 8

local function footerTags(client)
    local texts = {}
    for _, pill in ipairs(client.ns.WindowParts.ui.footerTags.pills) do
        if pill.shown then
            texts[#texts + 1] = pill.label.text
        end
    end
    return texts
end
local MATCH = 20

local PLAYERS = {
    { "Tanky Mctank", "tank" }, { "Heally Mcheal", "healer" }, { "Dps One", "dps" }, { "Dps Two", "dps" },
    { "Dps Three", "dps" },
}

local function fullWorld()
    local world = World.new()
    local clients = {}
    for i, p in ipairs(PLAYERS) do
        clients[i] = world:addClient(p[1])
    end
    world:advance(CONNECT)
    for i, p in ipairs(PLAYERS) do
        clients[i]:slash("/dq join " .. p[2] .. " auto")
    end
    world:advance(MATCH)
    return world, clients
end

describe("WoW layer", function()
    it("joins the hidden channel and learns its own name from the echo", function()
        local world = World.new()
        local client = world:addClient("Roos Bieff")
        world:advance(CONNECT)
        assert.are.equal("Roos Bieff", client.ns.selfName)
        assert.is_not_nil(client.ns.engine)
        assert.are.equal(6, client.channels[client.ns.Comm.CHANNEL])
    end)

    it("trusts the matchmaking of players on the same or a newer version only", function()
        local world = World.new()
        local me = world:addClient("Mid Player", { version = "0.40.0" })
        world:addClient("Old Player", { version = "0.39.9" })
        world:addClient("Same Player", { version = "0.40.0" })
        world:addClient("New Player", { version = "0.41.0" })
        world:advance(120)
        local Version = me.ns.Version
        assert.is_false(Version.atLeastMine("Old Player"))
        assert.is_true(Version.atLeastMine("Same Player"))
        assert.is_true(Version.atLeastMine("New Player"))
        assert.is_false(Version.atLeastMine("Nobody Here"))
        assert.are.equal(Version.atLeastMine, me.ns.engine.trusts)
    end)

    it("keeps the version pings out of the saved log, also with debug on", function()
        local world = World.new()
        local one = world:addClient("One Player")
        local two = world:addClient("Two Player")
        one.ns.db.debug, two.ns.db.debug = true, true
        world:advance(120)
        for _, client in ipairs({ one, two }) do
            assert.is_false(client:logged("DQV|"), client.name)
            assert.is_true(client:logged("<- "), client.name)
        end
    end)

    it("leaves the channels of older versions", function()
        local world = World.new()
        local client = world:addClient("Roos Bieff", { beforeLogin = function(c)
            c.channels.DungeonQueueNet = 5
            c.channels.ForeverGroupsNet = 4
        end })
        world:advance(CONNECT)
        assert.is_nil(client.channels.DungeonQueueNet)
        assert.is_nil(client.channels.ForeverGroupsNet)
        assert.is_not_nil(client.channels[client.ns.Comm.CHANNEL])
    end)

    it("forms a group of five end to end: popups, accept, invites by the tank", function()
        local world, clients = fullWorld()
        for _, client in ipairs(clients) do
            assert.is_true(client:proposalShown(), client.name)
            local popup = client.env.ForeverGroupsProposalFrame
            local tankRow = client:find("FontString", client.name == "Tanky Mctank" and "You" or "Tanky Mctank", popup)
                .parent
            assert.is_not_nil(client:find("Texture", "Leader", tankRow), client.name)
        end
        for _, client in ipairs(clients) do
            client:acceptPopup()
        end
        world:advance(1)

        local tank = clients[1]
        table.sort(tank.invites)
        assert.are.same({ "Dps One", "Dps Three", "Dps Two", "Heally Mcheal" }, tank.invites)
        assert.are.equal(4, #tank.whispers)
        for i = 2, 5 do
            tank:joins(clients[i].name)
        end
        assert.are.equal("TANK", tank.roles["Tanky Mctank"])
        assert.are.equal("HEALER", tank.roles["Heally Mcheal"])
        assert.are.equal("WHISPER", tank.whispers[1].chatType)
        for i = 2, 5 do
            assert.are.same({}, clients[i].invites)
            assert.are.equal("Tanky Mctank", clients[i].acceptedFrom, clients[i].name)
            assert.is_true(clients[i].hiddenPopups.PARTY_INVITE)
            assert.is_true(clients[i]:said("Joined Tanky Mctank's group"), clients[i].name)
            assert.is_false(clients[i].ns.engine:snapshot().queued)
        end
        world:advance(4)
        assert.are.equal("HEALER", clients[2].roles["Heally Mcheal"])
        assert.are.equal("DAMAGER", clients[3].roles["Dps One"])
    end)

    it("regroups the others at once when one player declines, the rest from the Group Finder", function()
        local world, clients = fullWorld()
        clients[3]:declinePopup()
        world:advance(1)
        assert.is_false(clients[3].ns.engine:snapshot().queued)
        assert.is_true(clients[1].ns.engine:snapshot().queued)
        assert.is_true(clients[1]:said("You keep your place in the queue"))
        assert.is_true(clients[3]:said("You declined and left the queue"))
        world:advance(6)
        assert.is_true(clients[1]:proposalShown())
        assert.are.equal("DIALOG", clients[1]:frame("ForeverGroupsProposalFrame").strata)
        assert.are.equal("D", clients[1]:openPlaces())
        assert.is_not_nil(clients[1]:findText("^from the Group Finder$"))
    end)

    it("says so when the player let the proposal run out", function()
        local world, clients = fullWorld()
        for i = 1, 4 do
            clients[i]:acceptPopup()
        end
        world:advance(60)
        assert.is_false(clients[5].ns.engine:snapshot().queued)
        assert.is_true(clients[5]:said("You did not accept in time and left the queue"))
        assert.is_false(clients[5]:said("You declined"))
    end)

    it("takes over the settings of the old DungeonQueue addon and turns it off", function()
        local world = World.new()
        local client = world:addClient("Roos Bieff", { oldAddon = {
            db = { minimapAngle = 123, debug = true }, charDb = { lastRoles = "D" } } })
        world:advance(CONNECT)
        assert.are.equal(123, client.ns.db.minimapAngle)
        assert.are.equal(123, client.ns.db.minimapIcon.minimapPos)
        assert.are.equal("D", client.ns.charDb.lastRoles)
        assert.are.same({ "DungeonQueue" }, client.disabledAddOns)
        assert.is_true(client:said("DungeonQueue is now called Forever Groups"))
    end)

    it("refuses to queue while in a group or with an unknown dungeon", function()
        local world = World.new()
        local client = world:addClient("Solo Player")
        world:advance(CONNECT)
        client:slash("/dq join dps Nowhere")
        assert.is_true(client:said("Unknown dungeon"))
        client.inGroup = true
        client:slash("/dq join dps auto")
        assert.is_true(client:said("To queue as a party"))
        assert.is_false(client.ns.engine:snapshot().queued)
    end)

    it("queues for named dungeons", function()
        local world = World.new()
        local client = world:addClient("Solo Player")
        world:advance(CONNECT)
        client:slash("/dq join heal Deadmines, wc, 6")
        assert.are.same({ "5", "4", "6" }, client.ns.engine.myEntry.dungeons)
    end)

    it("keeps the queue position across a /reload", function()
        local world = World.new()
        local client = world:addClient("Solo Player")
        world:advance(CONNECT)
        client:slash("/dq join dps auto")
        local joinedAt = client.ns.engine.myEntry.joinedAt
        world:advance(30)
        local saved = client:logout()

        local reloaded = world:addClient("Solo Player", { saved = saved })
        world:advance(CONNECT)
        assert.is_true(reloaded:said("your place was kept"))
        assert.are.equal(joinedAt, reloaded.ns.engine.myEntry.joinedAt)
    end)

    it("keeps the queue position over a second /reload before the channel is back", function()
        local world = World.new()
        local client = world:addClient("Solo Player")
        world:advance(CONNECT)
        client:slash("/dq join dps auto")
        local joinedAt = client.ns.engine.myEntry.joinedAt
        world:advance(30)
        local first = world:addClient("Solo Player", { saved = client:logout() })
        world:advance(2)
        assert.is_nil(first.ns.engine)
        local second = world:addClient("Solo Player", { saved = first:logout() })
        world:advance(CONNECT)
        assert.are.equal(joinedAt, second.ns.engine.myEntry.joinedAt)
    end)

    it("tells the others the player's new level after a level-up while queued, also over a /reload", function()
        local world = World.new()
        local player = world:addClient("Solo Player", { level = 17 })
        local other = world:addClient("Other Player", { level = 18 })
        world:advance(CONNECT)
        player:slash("/dq join dps dm")
        world:advance(2)
        player:fire("PLAYER_LEVEL_UP", 18)
        assert.are.equal(18, player.ns.engine.myEntry.members[1].level)
        player.level = 18
        world:advance(30)
        assert.are.equal(18, player.ns.engine.myEntry.members[1].level)
        assert.are.equal(18, other.ns.engine.queue:get("Solo Player").members[1].level)
        local saved = player:logout()
        local again = world:addClient("Solo Player", { level = 19, saved = saved })
        world:advance(CONNECT)
        assert.are.equal(19, again.ns.engine.myEntry.members[1].level)
    end)

    it("puts a player back at the end of the queue after a longer disconnect", function()
        local world = World.new()
        local client = world:addClient("Solo Player")
        world:advance(CONNECT)
        client:slash("/dq join dps auto")
        local joinedAt = client.ns.engine.myEntry.joinedAt
        local saved = client:logout()
        world:advance(600)

        local back = world:addClient("Solo Player", { saved = saved })
        world:advance(CONNECT)
        assert.is_true(back:said("Back in the queue."))
        assert.is_false(back:said("your place was kept"))
        assert.is_true(back.ns.engine.myEntry.joinedAt > joinedAt)
    end)

    it("does not queue a player who was away longer than 15 minutes", function()
        local world = World.new()
        local client = world:addClient("Solo Player")
        world:advance(CONNECT)
        client:slash("/dq join dps auto")
        local saved = client:logout()
        world:advance(1000)

        local back = world:addClient("Solo Player", { saved = saved })
        world:advance(CONNECT)
        assert.is_nil(back.ns.engine.myEntry)
    end)

    it("retries after the server throttles a message", function()
        local world = World.new()
        local client = world:addClient("Solo Player")
        world:advance(CONNECT)
        client.sendResults = { 3, 3 }
        client:slash("/dq join dps auto")
        world:advance(1)
        assert.are.equal(1, client.ns.Comm.outbox:size())
        world:advance(10)
        assert.are.same({}, client.ns.Comm.outbox.queue)
        local queued = false
        for _, text in ipairs(client.sent) do
            queued = queued or text:find("^v2|Q|") ~= nil
        end
        assert.is_true(queued)
    end)

    it("retries a message WoW refuses with an unknown code, and logs the code", function()
        local world = World.new()
        local client = world:addClient("Solo Player")
        world:advance(CONNECT)
        client.sendResults = { 9 }
        client:slash("/dq join dps auto")
        world:advance(5)
        local queued = false
        for _, text in ipairs(client.sent) do
            queued = queued or text:find("^v2|Q|") ~= nil
        end
        assert.is_true(queued)
        assert.is_true(client:logged("%[retry, code 9%]"))
    end)

    it("with debug on, logs a repeated party message once per ten minutes", function()
        local world = World.new()
        local client = world:addClient("Solo Player")
        world:advance(CONNECT)
        client.inGroup = true
        local function count()
            local n = 0
            for _, line in ipairs(client.ns.db.log) do
                n = n + (line:find("-> party v1|GP|3|in", 1, true) and 1 or 0)
            end
            return n
        end
        for _ = 1, 3 do
            client.ns.Comm.sendParty("v1|GP|3|in")
        end
        assert.are.equal(3, count())
        client.ns.db.debug = true
        for _ = 1, 3 do
            client.ns.Comm.sendParty("v1|GP|3|in")
            world:advance(30)
        end
        assert.are.equal(4, count())
        client.ns.Comm.sendParty("v1|GP|3|10")
        world:advance(600)
        client.ns.Comm.sendParty("v1|GP|3|in")
        assert.are.equal(5, count())
    end)

    it("with debug on, keeps a longer log", function()
        local world = World.new()
        local client = world:addClient("Solo Player")
        world:advance(CONNECT)
        for i = 1, 2500 do
            client.ns.Log.record("DEBUG", "line %d", i)
        end
        assert.are.equal(2000, #client.ns.db.log)
        client.ns.db.debug = true
        for i = 1, 2500 do
            client.ns.Log.record("DEBUG", "line %d", i)
        end
        assert.are.equal(4500, #client.ns.db.log)
        client.ns.db.debug = false
        client.ns.Log.record("DEBUG", "last")
        assert.are.equal(2000, #client.ns.db.log)
        assert.is_truthy(client.ns.db.log[2000]:find("last", 1, true))
        assert.is_truthy(client.ns.db.log[1999]:find("line 2500", 1, true))
    end)

    it("tells the leader to click when WoW blocks the automatic invite", function()
        local world, clients = fullWorld()
        for _, client in ipairs(clients) do
            client:acceptPopup()
        end
        world:advance(5)
        local tank = clients[1]
        tank:fire("ADDON_ACTION_BLOCKED", "ForeverGroups", "C_PartyInfo.InviteUnit()")
        assert.is_true(tank:said("Type /fg invite"))
        tank.invites = {}
        tank:slash("/dq invite")
        assert.are.equal(4, #tank.invites)
    end)

    it("explains when no dungeon fits a low level and still lets you name one", function()
        local world = World.new()
        local client = world:addClient("Low Level", { level = 6 })
        world:advance(CONNECT)
        client:slash("/dq dungeons")
        assert.is_true(client:said("No dungeons fit level 6"))
        client:slash("/dq dungeons all")
        assert.is_true(client:said("Stratholme: Undead"))
        client:slash("/dq join dps auto")
        assert.is_true(client:said("No dungeons for your level"))
        client:slash("/dq join dps rfc")
        assert.is_true(client.ns.engine:snapshot().queued)
    end)

    it("shows status and help without errors", function()
        local world, clients = fullWorld()
        clients[1]:slash("/dq status")
        clients[1]:slash("/dq dungeons")
        clients[1]:slash("/dq debug")
        clients[1]:slash("/dq log 5")
        clients[1]:slash("/dq")
        world:advance(1)
        assert.is_true(clients[1]:said("Matchmaker: Dps One"))
        assert.is_true(clients[1]:said("Ragefire Chasm"))
    end)
end)

describe("WoW UI", function()
    local function connected(name, opts)
        local world = World.new()
        local client = world:addClient(name, opts)
        world:advance(CONNECT)
        return world, client
    end

    it("opens with /dq and queues through the window", function()
        local _, client = connected("Solo Player")
        client:slash("/dq")
        assert.is_true(client:frame("ForeverGroupsFrame").shown)
        assert.is_not_nil(client:find("CheckButton", "Wailing Caverns"))
        assert.is_true(client:find("CheckButton", "Wailing Caverns").checked)

        assert.is_false(client:find("Button", "FIND GROUP").enabled)
        assert.is_not_nil(client:findText("^Choose a role and at least one dungeon%.$"))
        assert.is_not_nil(client:findText("^%d+ selected$"))

        client:click("CheckButton", "DPS")
        client:click("CheckButton", "Wailing Caverns")
        client:click("Button", "FIND GROUP")
        local entry = client.ns.engine.myEntry
        assert.is_not_nil(entry)
        assert.are.equal("D", entry.members[1].roles)
        assert.are.same({ "1", "2", "3", "5" }, entry.dungeons)
        assert.is_false(client:find("CheckButton", "Tank", client:frame("ForeverGroupsFrame")).enabled)
        assert.are.equal("DPS  ·  Joining", plain(client.ns.WindowParts.ui.joinSummary.text))
        assert.are.same({ "RFC", "HoT", "RoL", "DM" }, footerTags(client))
        assert.are.equal("Searching  ·  0:00  ·  forming a new group (1/5)", client.ns.WindowParts.ui.searchLine.text)
        assert.is_nil(client:find("CheckButton", "Wailing Caverns"))
        assert.is_true(client.ns.WindowParts.ui.groupPanel.header.shown)

        client:click("Button", "STOP SEARCHING")
        assert.is_false(client.ns.engine:snapshot().queued)
        assert.is_not_nil(client:find("Button", "FIND GROUP"))
    end)

    it("queues with several roles and tells the player which one they got", function()
        local world = World.new()
        local flex = world:addClient("Flex Player")
        local others = {}
        for i, p in ipairs({ { "Heally Mcheal", "healer" }, { "Dps One", "dps" }, { "Dps Two", "dps" },
            { "Dps Three", "dps" } }) do
            others[i] = world:addClient(p[1])
            others[i].role = p[2]
        end
        world:advance(CONNECT)
        flex:slash("/dq")
        flex:click("CheckButton", "Tank")
        flex:click("CheckButton", "DPS")
        flex:click("Button", "FIND GROUP")
        assert.are.equal("TD", flex.ns.engine.myEntry.members[1].roles)
        for _, client in ipairs(others) do
            client:slash("/dq join " .. client.role .. " auto")
        end
        world:advance(MATCH)
        assert.are.equal("Tank", select(3, flex.ns.Popup.parts()).youRole.text)
        assert.are.equal("DPS", select(3, others[2].ns.Popup.parts()).youRole.text)
    end)

    it("accepts several roles on the command line", function()
        local _, client = connected("Solo Player")
        client:slash("/dq join tank,dps auto")
        assert.are.equal("TD", client.ns.engine.myEntry.members[1].roles)
        client:slash("/dq leave")
        client:slash("/dq join hd auto")
        assert.are.equal("HD", client.ns.engine.myEntry.members[1].roles)
        client:slash("/dq leave")
        client:slash("/dq join wizard auto")
        assert.is_true(client:said("Usage: /fg join"))
    end)

    it("hides roles the class cannot play", function()
        local _, mage = connected("Mage Player", { class = "MAGE" })
        mage:slash("/dq")
        assert.is_nil(mage:find("CheckButton", "Tank"))
        assert.is_nil(mage:find("CheckButton", "Healer"))
        assert.is_true(mage:find("CheckButton", "DPS").enabled)

        local _, shaman = connected("Shaman Player", { class = "SHAMAN" })
        shaman:slash("/dq")
        assert.is_nil(shaman:find("CheckButton", "Tank"))
        assert.is_true(shaman:find("CheckButton", "Healer").enabled)

        local _, druid = connected("Druid Player", { class = "DRUID" })
        druid:slash("/dq")
        assert.is_true(druid:find("CheckButton", "Tank").enabled)
    end)

    it("refuses a role the class cannot play on the command line", function()
        local _, priest = connected("Priest Player", { class = "PRIEST" })
        priest:slash("/dq join tank auto")
        assert.is_true(priest:said("Your class can only play: Healer/DPS"))
        assert.is_false(priest.ns.engine:snapshot().queued)
        priest:slash("/dq join heal,dps auto")
        assert.are.equal("HD", priest.ns.engine.myEntry.members[1].roles)
    end)

    it("drops remembered roles the class cannot play", function()
        local _, mage = connected("Mage Player", { class = "MAGE" })
        mage.env.ForeverGroupsCharDB.lastRoles = "TD"
        mage:slash("/dq")
        assert.are.equal("D", mage.env.ForeverGroupsCharDB.lastRoles)
        assert.is_true(mage:find("CheckButton", "DPS").checked)
    end)

    it("limits party member roles by their class", function()
        local _, leader = connected("Tanky Mctank", { class = "WARRIOR" })
        leader.party, leader.isLeader = { "Sneaky Rogue" }, true
        leader.partyClasses["Sneaky Rogue"] = "ROGUE"
        leader:slash("/dq")
        leader:hover(leader:findName("Sneaky Rogue").parent)
        assert.are.equal("DPS  (any role of the class)", leader.env.GameTooltip.lines[1])
        assert.is_nil(leader:find("CheckButton", "Healer"))
    end)

    it("remembers role and dungeons across sessions", function()
        local world, client = connected("Solo Player")
        client:slash("/dq")
        client:click("CheckButton", "Healer")
        client:click("CheckButton", "Ragefire Chasm")
        local saved = client:logout()
        local again = world:addClient("Solo Player", { saved = saved })
        world:advance(CONNECT)
        again:slash("/dq")
        assert.is_true(again:find("CheckButton", "Healer").checked)
        assert.is_false(again:find("CheckButton", "Ragefire Chasm").checked)
    end)

    it("shows the main button red to join, lead or replace, and dark to stop", function()
        local _, client = connected("Solo Player", { level = 20 })
        client:slash("/dq")
        client:click("CheckButton", "DPS")
        client:click("CheckButton", "The Deadmines")
        local join = client.ns.WindowParts.ui.join
        assert.is_nil(join.quiet)
        assert.is_true(join.bodyParts[1].shown)
        client:click("Button", "Lead")
        assert.are.equal("CREATE GROUP", join.text)
        client:click("Button", "CREATE GROUP")
        assert.are.equal("STOP SEARCHING", join.text)
        assert.is_true(join.quiet)
        assert.is_false(join.bodyParts[1].shown)
        client:click("Button", "STOP SEARCHING")
        assert.are.equal("CREATE GROUP", join.text)
        assert.is_nil(join.quiet)
        assert.is_true(join.bodyParts[1].shown)
    end)

    it("writes the main button in the bundled Barlow Semi Condensed, and in Inter Tight on a Russian client", function()
        local _, client = connected("Solo Player", { level = 20 })
        client:slash("/dq")
        local join = client.ns.WindowParts.ui.join
        local file = join.label:GetFontObject():GetFont()
        assert.are.equal("Interface\\AddOns\\ForeverGroups\\media\\fonts\\BarlowSemiCondensed-Bold.ttf", file)
        assert.are.equal("FIND GROUP", join.text)
        local bundled = io.open("media/fonts/BarlowSemiCondensed-Bold.ttf", "rb")
        assert.is_not_nil(bundled)
        bundled:close()
        local _, russian = connected("Solo Heal", { level = 20, locale = "ruRU" })
        russian:slash("/dq")
        assert.are.equal("Interface\\AddOns\\ForeverGroups\\media\\fonts\\InterTight-Bold.ttf",
            russian.ns.WindowParts.ui.join.label:GetFontObject():GetFont())
        assert.are.equal(russian.ns.Locale.upper(russian.ns.L["Find group"]), russian.ns.WindowParts.ui.join.text)
    end)

    it("shows Who is looking as quiet with nothing ticked, and Lead a group turns Join into Lead", function()
        local _, client = connected("Solo Player", { level = 20 })
        client:slash("/dq")
        assert.is_nil(client:findText("^It's quiet here$"))
        client:click("Button", "None")
        assert.is_not_nil(client:findText("^It's quiet here$"))
        assert.is_not_nil(client:findText("^Tick one or more dungeons to see who is looking for them%.$"))
        assert.is_nil(client:find("Button", "Players"))
        client:click("Button", "Lead a group")
        assert.is_true(client.ns.WindowParts.wantsLead("dungeons"))
        assert.is_nil(client:find("Button", "Lead a group"))
        client:click("CheckButton", "The Deadmines")
        assert.is_nil(client:findText("^It's quiet here$"))
        assert.is_not_nil(client:find("Button", "Players"))
    end)

    it("scrolls only the dungeon rows; the middle column fits what is above them", function()
        local _, client = connected("Solo Player", { level = 20 })
        client:slash("/dq")
        local W = client.ns.WindowParts
        local scroll, list = W.scroll, W.listScroll
        local solo, rows = scroll.contentHeight, list.contentHeight
        assert.is_true(list.shown)
        assert.are.equal(list, client:find("CheckButton", "Wailing Caverns").parent:GetParent())
        client:click("Button", "Other dungeons")
        assert.is_true(list.contentHeight > rows)
        assert.are.equal(solo, scroll.contentHeight)
        client:click("Button", "Other dungeons")
        assert.are.equal(rows, list.contentHeight)
        client.party, client.isLeader = { "Friend Person" }, true
        client:fire("GROUP_ROSTER_UPDATE")
        assert.is_true(scroll.contentHeight > solo)
        client:click("CheckButton", "DPS")
        client.roles["Friend Person"] = "TANK"
        local party = scroll.contentHeight
        client:click("Button", "CREATE GROUP")
        assert.is_true(scroll.contentHeight < party)
        client:click("Button", "STOP SEARCHING")
        assert.are.equal(party, scroll.contentHeight)
    end)

    it("makes the whole dungeon row the click area", function()
        local _, client = connected("Solo Player", { level = 20 })
        client:slash("/dq")
        local cell = client:find("CheckButton", "Wailing Caverns")
        local W = client.ns.WindowParts
        assert.are.equal(-(W.ROW_W - W.DUNGEON_CELL_X - 19), cell.hitInsets[2])
        assert.are.equal(-W.DUNGEON_CELL_X, cell.hitInsets[1])
        assert.are.equal("Your level", cell.suits.text)
        client:click("Button", "Other dungeons")
        assert.are.equal("Too high", client:find("CheckButton", "Stratholme: Undead").suits.text)
        local file, crop = client.ns.Dungeons.art("4", 10.8)
        assert.are.equal("Interface\\Glues\\LoadingScreens\\LoadScreenWailingCaverns", file)
        assert.are.same({ 0.115, 0.885 }, { crop[1], crop[2] })
        assert.is_true(math.abs((crop[4] - crop[3]) - 0.57 * 2.7 / 10.8) < 1e-9)
    end)

    it("shows the other dungeons below their own heading on request", function()
        local _, client = connected("Low Level", { level = 10 })
        client:slash("/dq")
        assert.is_nil(client:find("CheckButton", "Ragefire Chasm"))
        local toggle = client:find("Button", "Other dungeons")
        assert.is_false(toggle.expanded)
        local closedAt = toggle.point[5]
        client:click("Button", "Other dungeons")
        assert.is_true(toggle.expanded)
        assert.are.equal(closedAt, toggle.point[5])
        assert.is_not_nil(client:find("CheckButton", "Stratholme: Undead"))
        assert.is_true(tonumber(toggle.count:GetText():match("^(%d+) outside your level$")) > 0)
    end)

    it("queues a party with each member's role taken from WoW, flexible when unknown", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank")
        leader.party, leader.isLeader = { "Friend Person" }, true
        local others = {
            world:addClient("Heally Mcheal"), world:addClient("Dps One"), world:addClient("Dps Two"),
        }
        world:advance(CONNECT)

        leader:slash("/dq")
        leader:hover(leader:findName("Friend Person").parent)
        assert.are.equal("Tank/Healer/DPS  (any role of the class)", leader.env.GameTooltip.lines[1])
        leader:click("CheckButton", "Tank")
        leader:click("Button", "CREATE GROUP")
        assert.are.equal("THD", leader.ns.engine.myEntry.members[2].roles)

        others[1]:slash("/dq join healer auto")
        others[2]:slash("/dq join dps auto")
        others[3]:slash("/dq join dps auto")
        world:advance(MATCH)
        assert.is_true(leader:proposalShown())
        assert.is_not_nil(leader:find("FontString", "Friend Person"))
        leader:acceptPopup()
        for _, client in ipairs(others) do
            client:acceptPopup()
        end
        world:advance(5)
        table.sort(leader.invites)
        assert.are.same({ "Dps One", "Dps Two", "Heally Mcheal" }, leader.invites)
        assert.are.equal("DAMAGER", leader.roles["Friend Person"])
    end)

    it("gives the matchmaker each dungeon's level range from the Group Finder", function()
        local _, client = connected("Tanky Mctank")
        assert.are.same({ min = 17, max = 26 }, client.ns.Matchmaker.levelRange("5"))
        assert.is_nil(client.ns.Matchmaker.levelRange("nope"))
    end)

    it("sends the class of each party member with the queue entry", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank")
        local other = world:addClient("Dps One")
        leader.party, leader.isLeader = { "Friend Person" }, true
        leader.partyClasses["Friend Person"] = "PRIEST"
        world:advance(CONNECT)
        leader:slash("/dq")
        leader:click("CheckButton", "Tank")
        leader:click("Button", "CREATE GROUP")
        world:advance(2)
        assert.are.equal("PRIEST", leader.ns.engine.myEntry.members[2].class)
        assert.are.equal("PRIEST", other.ns.engine.queue.entries["Tanky Mctank"].members[2].class)
        leader.roles["Friend Person"] = "HEALER"
        leader:fire("ROLE_CHANGED_INFORM")
        world:advance(1)
        assert.are.equal("H", leader.ns.engine.myEntry.members[2].roles)
        assert.are.equal("PRIEST", leader.ns.engine.myEntry.members[2].class)
        local saved = leader:logout()
        assert.are.equal("PRIEST", saved.charDb.queue.members[2].class)
    end)

    it("updates a party member's level once WoW knows it", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank")
        leader.party, leader.isLeader = { "Friend Person" }, true
        leader.partyLevels = { ["Friend Person"] = 0 }
        world:advance(CONNECT)
        leader:slash("/dq")
        leader:click("CheckButton", "Tank")
        leader:click("Button", "CREATE GROUP")
        assert.are.equal(0, leader.ns.engine.myEntry.members[2].level)
        leader.partyLevels["Friend Person"] = 16
        world:advance(6)
        assert.are.equal(16, leader.ns.engine.myEntry.members[2].level)
    end)

    it("follows a party member who switches roles while queued", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank")
        leader.party, leader.isLeader = { "Friend Person" }, true
        leader.roles["Friend Person"] = "DAMAGER"
        world:advance(CONNECT)
        leader:slash("/dq")
        leader:click("CheckButton", "Healer")
        leader:click("Button", "CREATE GROUP")
        assert.are.equal("D", leader.ns.engine.myEntry.members[2].roles)
        leader.roles["Friend Person"] = "TANK"
        leader:fire("ROLE_CHANGED_INFORM")
        world:advance(1)
        assert.are.equal("T", leader.ns.engine.myEntry.members[2].roles)
    end)

    it("refuses roles that do not fit one group", function()
        local _, leader = connected("Tanky Mctank")
        leader.party, leader.isLeader = { "Other Tank" }, true
        leader:slash("/dq")
        leader:click("CheckButton", "Tank")
        leader.roles["Other Tank"] = "TANK"
        leader:click("Button", "CREATE GROUP")
        assert.is_not_nil(leader:findText("cannot make one group"))
    end)

    it("keeps the place in the queue when a party member leaves, but leaves when a stranger joins", function()
        local world, leader = connected("Tanky Mctank")
        leader.party, leader.isLeader = { "Friend Person" }, true
        leader:slash("/dq")
        leader:click("CheckButton", "Tank")
        leader.roles["Friend Person"] = "DAMAGER"
        leader:click("Button", "CREATE GROUP")
        assert.is_true(leader.ns.engine:snapshot().queued)
        local joinedAt = leader.ns.engine.myEntry.joinedAt
        leader.party = {}
        leader:fire("GROUP_ROSTER_UPDATE")
        world:advance(1)
        assert.is_true(leader.ns.engine:snapshot().queued)
        assert.are.equal(1, #leader.ns.engine.myEntry.members)
        assert.are.equal(joinedAt, leader.ns.engine.myEntry.joinedAt)
        assert.is_true(leader:said("Your group changed; you stay in the queue as a group of 1"))
        leader.party = { "Random Stranger" }
        leader:fire("GROUP_ROSTER_UPDATE")
        assert.is_false(leader.ns.engine:snapshot().queued)
        assert.is_true(leader:said("Your group changed"))
    end)

    it("does not let a party member queue", function()
        local _, member = connected("Party Member")
        member.party = { "The Leader" }
        member:slash("/dq")
        assert.is_not_nil(member:findText("^You are in .*party%. The leader decides what the group does%.$"))
        assert.is_nil(member:find("Button", "FIND GROUP"))
        assert.is_false(member.ns.WindowParts.roleToggles.D.enabled)
    end)

    it("lets a player who would like to lead lead the group and send the invites", function()
        local world = World.new()
        local clients = {}
        for i, p in ipairs(PLAYERS) do
            clients[i] = world:addClient(p[1])
        end
        world:advance(CONNECT)
        local dps = clients[3]
        dps:slash("/dq")
        dps:click("Button", "Lead")
        dps:click("CheckButton", "DPS")
        assert.is_not_nil(dps:findText("  ·  lead$"))
        assert.is_not_nil(dps:find("Button", "CREATE GROUP"))
        assert.is_nil(dps:find("Button", "FIND GROUP"))
        for i, p in ipairs(PLAYERS) do
            clients[i]:slash("/dq join " .. p[2] .. " auto")
        end
        world:advance(MATCH)
        for _, client in ipairs(clients) do
            assert.is_true(client:proposalShown(), client.name)
            local popup = client.env.ForeverGroupsProposalFrame
            local row = client:find("FontString", client == dps and "You" or "Dps One", popup).parent
            assert.is_not_nil(client:find("Texture", "Leader", row), client.name)
        end
        for _, client in ipairs(clients) do
            client:acceptPopup()
        end
        world:advance(1)
        assert.are.equal(4, #dps.invites)
        assert.are.same({}, clients[1].invites)
    end)

    it("lets only a player who is not in a party choose join or lead; a party shows Lead, locked", function()
        local world = World.new()
        local leader = world:addClient("Party Lead")
        world:advance(CONNECT)
        leader:slash("/dq")
        local lead = "Lead"
        assert.is_not_nil(leader:find("Button", lead))
        assert.is_not_nil(leader:find("Button", "Join"))
        leader:joins("Friend One")
        leader:slash("/dq")
        leader:slash("/dq")
        assert.is_false(leader:find("Button", lead).enabled)
        assert.is_false(leader:find("Button", "Join").enabled)
        assert.is_true(leader.ns.WindowParts.ui.leadChoice.chosen)
        assert.is_false(leader.ns.WindowParts.ui.joinChoice.chosen)
        local ui = leader.ns.WindowParts.ui
        assert.is_false(ui.statusTitle.shown)
        assert.is_true(ui.composeTitle.shown)
    end)

    it("leaves the invite to the player when joining by itself is off", function()
        local world = World.new()
        local clients = {}
        for i, p in ipairs(PLAYERS) do
            clients[i] = world:addClient(p[1])
            clients[i].ns.db.noAutoAccept = i == 2 or nil
        end
        world:advance(CONNECT)
        for i, p in ipairs(PLAYERS) do
            clients[i]:slash("/dq join " .. p[2] .. " auto")
        end
        world:advance(MATCH)
        for _, client in ipairs(clients) do
            client:acceptPopup()
        end
        world:advance(5)
        assert.is_nil(clients[2].acceptedFrom)
        assert.is_true(clients[2]:said("This is your Forever Groups invite from Tanky Mctank"))
        assert.are.equal("Tanky Mctank", clients[3].acceptedFrom)
    end)

    it("marks WoW's invite popup accepted before hiding it, so hiding does not decline", function()
        local world, clients = fullWorld()
        for _, client in ipairs(clients) do
            client:acceptPopup()
        end
        world:advance(1)
        assert.are.equal(1, clients[2].env.StaticPopup1.inviteAccepted)
    end)

    it("accepts the leader's invite that arrives before the last answer", function()
        local world, clients = fullWorld()
        for i = 2, 5 do
            clients[i]:acceptPopup()
        end
        clients[2]:invitedBy("Tanky Mctank")
        assert.are.equal("Tanky Mctank", clients[2].acceptedFrom)
        world:advance(1)
        assert.is_false(clients[2]:said("You are still in a group"))
    end)

    it("does not accept the leader's invite before the player accepted", function()
        local _, clients = fullWorld()
        clients[2]:invitedBy("Tanky Mctank")
        assert.is_nil(clients[2].acceptedFrom)
    end)

    it("stops expecting a leader whose invite never came", function()
        local world, clients = fullWorld()
        local inviteUnit = clients[1].env.C_PartyInfo.InviteUnit
        clients[1].env.C_PartyInfo.InviteUnit = function() end
        for _, client in ipairs(clients) do
            client:acceptPopup()
        end
        world:advance(1)
        assert.is_nil(clients[2].acceptedFrom)
        world:advance(180)
        clients[1].env.C_PartyInfo.InviteUnit = inviteUnit
        clients[2]:invitedBy("Tanky Mctank")
        assert.is_nil(clients[2].acceptedFrom)
    end)

    it("never accepts an invite from someone else", function()
        local world, clients = fullWorld()
        for _, client in ipairs(clients) do
            client:acceptPopup()
        end
        clients[2]:invitedBy("Random Stranger")
        assert.is_nil(clients[2].acceptedFrom)
        world:advance(5)
        assert.are.equal("Tanky Mctank", clients[2].acceptedFrom)
    end)

    it("shows live answers in the proposal popup", function()
        local world, clients = fullWorld()
        clients[1]:acceptPopup()
        world:advance(1)
        local heal = clients[2]
        local popup = heal.env.ForeverGroupsProposalFrame
        local tankRow = heal:find("FontString", "Tanky Mctank", popup).parent
        local healRow = heal:find("FontString", "You", popup).parent
        assert.is_true(tankRow.status.check.shown)
        assert.is_false(tankRow.status.mark.shown)
        assert.is_true(healRow.status.mark.shown)
        assert.is_false(healRow.status.check.shown)
        assert.is_nil(clients[1]:find("Button", "Accept"))
        assert.is_not_nil(clients[1]:find("FontString", "Accepted. Waiting for the others..."))
    end)

    it("shows the proposal popup as big as the main window", function()
        local world = World.new()
        local clients = {}
        for i, p in ipairs(PLAYERS) do
            clients[i] = world:addClient(p[1], { level = 20, class = p[3] })
        end
        world:advance(CONNECT)
        clients[1].env.UIParent.GetWidth = function()
            return 1920
        end
        clients[1].env.UIParent.GetHeight = function()
            return 1080
        end
        clients[1]:slash("/dq")
        clients[1].ns.WindowParts.setWindowSize(0.8)
        for i, p in ipairs(PLAYERS) do
            clients[i]:slash("/dq join " .. p[2] .. " dm")
        end
        world:advance(MATCH)
        assert.is_true(clients[1]:proposalShown())
        local main = clients[1]:frame("ForeverGroupsFrame")
        assert.are.equal(0.8, main.scale)
        assert.are.equal(0.8, clients[1].env.ForeverGroupsProposalFrame.scale)
    end)
end)

describe("WoW test tools", function()
    local ROTATION = { "T", "H", "D", "D", "D", "TD", "HD", "D", "THD", "D" }
    local SPECS = { T = "WARRIOR3", H = "PRIEST2", D = "MAGE3", TD = "DRUID2", HD = "SHAMAN3", THD = "DRUID2" }

    -- Puts fake players in the client's dungeon queue, for the dungeons of
    -- its level and the ones it queued for; returns their names.
    local function addFakes(client, count, roles)
        local ns = client.ns
        local dungeons, listed = {}, {}
        local function add(id)
            if not listed[id] then
                listed[id] = true
                dungeons[#dungeons + 1] = id
            end
        end
        for _, dungeon in ipairs(ns.Dungeons.forLevel(client.level)) do
            add(dungeon.id)
        end
        for _, id in ipairs(ns.engine.myEntry and ns.engine.myEntry.dungeons or {}) do
            add(id)
        end
        local names = {}
        for _ = 1, count do
            client.fakeCount = (client.fakeCount or 0) + 1
            local fakeRoles = roles or ROTATION[(client.fakeCount - 1) % #ROTATION + 1]
            local name = "Fake Player" .. client.fakeCount
            assert(ns.engine:addFake({ { name = name, roles = fakeRoles, level = client.level } }, dungeons,
                SPECS[fakeRoles]))
            names[#names + 1] = name
        end
        return names
    end

    local function queuedWithFakes(count, roles)
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20 })
        world:advance(CONNECT)
        client:slash("/dq join dps auto")
        return world, client, addFakes(client, count, roles)
    end

    it("fills a group with fake players and shows them in the popup", function()
        local world, client = queuedWithFakes(4, "T")
        assert.are.equal(4, client.ns.engine:clearFakes())
        local names = addFakes(client, 4)
        world:advance(MATCH)
        assert.is_true(client:proposalShown())
        local popup = client.env.ForeverGroupsProposalFrame
        assert.is_not_nil(plain(client:find("FontString", names[1]).parent.detail.text):find("  ·  fake$"))
        assert.is_not_nil(client:find("FontString", "You", popup))
        world:advance(4)
        local row = client:find("FontString", names[2]).parent
        assert.is_true(row.status.check.shown)
        client:acceptPopup()
        world:advance(1)
        assert.is_true(client:said("Its leader is a fake player"))
        assert.are.same({}, client.invites)
        client:slash("/dq")
        assert.is_true(client.ns.QueueWindow.isShown())
        assert.is_nil(client:findText("^open$"))
    end)

    it("adds fake players for a dungeon you chose outside your level", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 13 })
        world:advance(CONNECT)
        client:slash("/dq join dps dm")
        addFakes(client, 4)
        world:advance(MATCH)
        assert.is_true(client:proposalShown())
    end)

    it("shows the dungeon's picture in the proposal popup when the client has one", function()
        local function shownPicture(client, expected)
            for _, widget in ipairs(client.widgets) do
                local visible = widget.kind == "Texture" and widget.texture == expected
                local w = widget
                while visible and w do
                    visible = w.shown ~= false
                    w = w.parent
                end
                if visible then
                    return true
                end
            end
            return false
        end
        local pictures = {
            ["Ragefire Chasm"] = "Interface\\Glues\\LoadingScreens\\LoadScreenRagefireChasm",
            ["Hall of Thanes"] = 7963781,
            ["The Drowned City"] = false,
        }
        for dungeon, picture in pairs(pictures) do
            local world = World.new()
            local client = world:addClient("Solo Player", { level = 13 })
            world:advance(CONNECT)
            client:slash("/dq join dps " .. dungeon)
            addFakes(client, 4)
            world:advance(MATCH)
            assert.is_true(client:proposalShown(), dungeon)
            assert.is_not_nil(client:findText("^" .. dungeon .. "$"), dungeon)
            local any = shownPicture(client, "Interface\\Glues\\LoadingScreens\\LoadScreenRagefireChasm")
                or shownPicture(client, 7963781)
            assert.are.equal(picture ~= false, any, dungeon)
            if picture then
                assert.is_true(shownPicture(client, picture), dungeon)
            end
        end
    end)

    it("lists the proposal as tank, healer, then DPS", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20 })
        world:advance(CONNECT)
        client:slash("/dq join dps auto")
        local dps = addFakes(client, 2, "D")
        local healer = addFakes(client, 1, "H")[1]
        local tank = addFakes(client, 1, "T")[1]
        world:advance(MATCH)
        assert.is_true(client:proposalShown())
        local function rowY(name)
            return client:find("FontString", name, client.env.ForeverGroupsProposalFrame).parent.point[3]
        end
        assert.is_true(rowY(tank) > rowY(healer))
        assert.is_true(rowY(healer) > rowY("You"))
        assert.is_true(rowY(healer) > rowY(dps[1]))
        assert.is_true(rowY(healer) > rowY(dps[2]))
        assert.is_not_nil(client:find("Texture", "Leader", client:find("FontString", tank).parent))
    end)

    it("groups you with the fakes when many were added before you joined", function()
        local world = World.new()
        local client = world:addClient("Roos Bieff", { level = 13 })
        world:advance(CONNECT)
        addFakes(client, 30)
        world:advance(60)
        client:slash("/dq join dps Ragefire Chasm")
        world:advance(MATCH)
        assert.is_true(client:proposalShown())
        assert.is_not_nil(client:find("FontString", "You", client.env.ForeverGroupsProposalFrame))
    end)

    it("makes the next fake decline", function()
        local world, client = queuedWithFakes(4)
        client.ns.engine:setFakeBehavior("decline")
        world:advance(MATCH + 4)
        assert.is_true(client:said("You keep your place in the queue"))
    end)

    it("lists the queue", function()
        local _, client, names = queuedWithFakes(2, "H")
        client:slash("/dq queuelist")
        assert.is_true(client:said("Solo Player DPS.*%[you%]"))
        assert.is_true(client:said(names[1] .. " Healer"))
    end)
end)

describe("Main window layout", function()
    it("shows per dungeon how many players of each role are looking", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20 })
        world:list("Listed Tank", "TD", 799)
        world:list("Listed Heal", "H", 799)
        world:advance(12)
        client:slash("/dq")
        world:advance(1)
        client.ns.Window.refresh()
        local counts = client:find("CheckButton", "The Deadmines").counts
        assert.are.equal("1", counts.texts.T.text)
        assert.are.equal("1", counts.texts.H.text)
        assert.are.equal("1", counts.texts.D.text)
        assert.are.equal("0", client:find("CheckButton", "Wailing Caverns").counts.texts.T.text)
    end)

    it("keeps unpicked roles looking available and hides roles the class cannot play", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20, class = "MAGE" })
        world:advance(12)
        client:slash("/dq")
        local dps = client:find("CheckButton", "DPS")
        assert.is_true(dps.enabled)
        assert.are.equal(1, dps.alpha)
        assert.is_false(dps.selected)
        assert.is_nil(client:find("CheckButton", "Tank"))

        client:click("CheckButton", "DPS")
        assert.is_true(dps.selected)
        assert.are.equal("DPS", plain(client.ns.WindowParts.ui.joinSummary.text))
        assert.are.same({ "HoT", "RoL", "WC", "DM", "SFK" }, footerTags(client))
    end)
end)

describe("Main window hints", function()
    it("shows dashes until the Group Finder was searched", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20 })
        world:advance(12)
        client.ns.Window.show()
        client.ns.Window.refresh()
        assert.are.equal("-", client:find("CheckButton", "The Deadmines").counts.texts.D.text)
    end)
end)

describe("Main window left column", function()
    it("stacks the roles, join or lead and the playstyle in the left column", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20 })
        world:advance(12)
        client:slash("/dq")
        local W = client.ns.WindowParts
        local ui = W.ui
        local tank, dps = client:find("CheckButton", "Tank"), client:find("CheckButton", "DPS")
        assert.are.equal(W.left, tank.point[2])
        assert.is_true(dps.point[5] < tank.point[5])
        assert.are.equal(W.left, ui.modeTrack.point[2])
        assert.is_true(ui.modeTrack.point[5] < dps.point[5])
        assert.is_true(ui.playstyleButton.point[5] < ui.modeTrack.point[5])
        assert.is_nil(client:findText("Tick every role you can play"))
    end)
end)

describe("The role in a party of friends", function()
    it("is the one ticked role, held against changes, and left alone with several ticked", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20, class = "PALADIN" })
        world:advance(12)
        client:slash("/dq")
        client.party, client.isLeader = { "Friend Person" }, true
        client.roles["Solo Player"] = "DAMAGER"
        client:fire("GROUP_ROSTER_UPDATE")
        for _, role in ipairs({ "Tank", "Healer", "DPS" }) do
            local tile = client:find("CheckButton", role)
            if tile.checked then
                client:click("CheckButton", role)
            end
        end
        client:click("CheckButton", "Tank")
        world:advance(1)
        assert.are.equal("TANK", client.roles["Solo Player"])
        client.env.UnitSetRole("player", "DAMAGER")
        world:advance(1)
        assert.are.equal("TANK", client.roles["Solo Player"])
        client:click("CheckButton", "Healer")
        client:click("CheckButton", "Tank")
        world:advance(1)
        assert.are.equal("HEALER", client.roles["Solo Player"])
        client:click("CheckButton", "DPS")
        world:advance(1)
        client.env.UnitSetRole("player", "DAMAGER")
        world:advance(6)
        assert.are.equal("DAMAGER", client.roles["Solo Player"])
    end)
end)

describe("A queue update the queue refuses", function()
    it("is logged once per reason, not at every roster change", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20 })
        world:advance(30)
        leader.party, leader.isLeader = { "Friend Person" }, true
        leader.roles["Friend Person"] = "DAMAGER"
        leader:slash("/dq")
        leader:click("CheckButton", "Tank")
        leader:click("Button", "CREATE GROUP")
        world:advance(2)
        leader.roles["Friend Person"] = "TANK"
        leader:fire("ROLE_CHANGED_INFORM", "Friend Person", "Tanky Mctank", "DAMAGER", "TANK")
        for _ = 1, 4 do
            leader:fire("ROLE_CHANGED_INFORM")
            leader:fire("GROUP_ROSTER_UPDATE")
            world:advance(5)
        end
        local count = 0
        for _, line in ipairs(leader.ns.db.log) do
            count = count + (line:find("queue update refused: role composition", 1, true) and 1 or 0)
        end
        assert.are.equal(1, count)
        leader:slash("/dq leave")
        world:advance(1)
        leader.roles["Friend Person"] = "DAMAGER"
        leader.ns.RoleSync.forget("Friend Person")
        leader:click("Button", "CREATE GROUP")
        world:advance(2)
        assert.is_not_nil(leader.ns.engine.myEntry)
        leader.roles["Friend Person"] = "TANK"
        leader:fire("ROLE_CHANGED_INFORM", "Friend Person", "Tanky Mctank", "DAMAGER", "TANK")
        for _ = 1, 4 do
            leader:fire("ROLE_CHANGED_INFORM")
            leader:fire("GROUP_ROSTER_UPDATE")
            world:advance(5)
        end
        count = 0
        for _, line in ipairs(leader.ns.db.log) do
            count = count + (line:find("queue update refused: role composition", 1, true) and 1 or 0)
        end
        assert.are.equal(2, count)
    end)
end)

describe("Main window stability", function()
    it("keeps its height when roles are ticked and unticked", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20, class = "PRIEST" })
        world:list("Listed Heal", "H", 799)
        world:advance(12)
        client:slash("/dq")
        world:advance(1)
        client:click("CheckButton", "DPS")
        local window = client:frame("ForeverGroupsFrame")
        local height = window.height
        client:click("CheckButton", "Healer")
        assert.are.equal(height, window.height)
        client:click("CheckButton", "Healer")
        assert.are.equal(height, window.height)
    end)
end)

describe("Main window while queued", function()
    it("locks the roles while searching, also when joined by a typed command, and unlocks them on Stop", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20, class = "WARRIOR" })
        world:advance(12)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:slash("/dq join dps dm")
        world:advance(1)
        local W = client.ns.WindowParts
        assert.is_true(W.roleToggles.T.shown)
        assert.is_false(W.roleToggles.T.enabled)
        assert.is_nil(client:find("CheckButton", "The Deadmines"))
        assert.is_true(W.ui.groupPanel.header.shown)
        assert.is_truthy(plain(W.ui.joinSummary.text):find("^DPS  ·  Joining$"))
        client:click("Button", "STOP SEARCHING")
        assert.is_true(W.roleToggles.T.checked)
        assert.is_true(W.roleToggles.T.enabled)
    end)

    it("locks the join or lead choice and the playstyle while searching, and shows the group being formed", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20 })
        world:advance(12)
        client:slash("/dq")
        client:click("CheckButton", "DPS")
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
        world:advance(1)
        local W = client.ns.WindowParts
        assert.is_false(W.ui.levelsToggle.shown == true)
        assert.is_true(W.ui.leadChoice.shown)
        assert.is_false(W.ui.leadChoice.enabled)
        assert.is_false(W.ui.playstyleButton.enabled)
        assert.is_false(W.ui.composeTitle.shown == true)
        assert.is_not_nil(client:findText("^You lead this group: Forever Groups invites players who fit your party%.$"))
        client:click("Button", "STOP SEARCHING")
        assert.is_true(W.ui.levelsToggle.shown)
        assert.is_true(W.ui.levelsToggle.enabled)
        assert.is_true(W.ui.leadChoice.enabled)
        assert.is_true(W.ui.playstyleButton.shown)
        assert.is_true(W.ui.composeTitle.shown)
    end)
end)

describe("Main window edge cases", function()
    it("says so in a raid instead of calling the party complete", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20 })
        world:advance(12)
        client.party = { "A A", "B B", "C C", "D D" }
        client.inRaid = true
        client:slash("/dq")
        assert.is_not_nil(client:findText("^You are in a raid$"))
        assert.is_nil(client:findText("complete %(5/5%)"))
    end)

    it("reports /dq fill problems in chat when the window is closed", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20 })
        world:advance(12)
        client:slash("/dq fill")
        assert.is_true(client:said("Choose at least one role%."))
    end)

    it("queues for every dungeon of your level with 'all'", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20 })
        world:advance(12)
        client:slash("/dq join dps all")
        assert.is_true(#client.ns.engine.myEntry.dungeons > 1)
    end)

    it("locks the roles and shows the group being formed while filling", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20 })
        world:list("Listed Heal", "H", 799, 20, 300)
        world:advance(12)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:click("Button", "None")
        client:click("CheckButton", "The Deadmines")
        client:slash("/dq fill")
        world:advance(2)
        assert.is_true(client.ns.Filler.isActive())
        assert.is_false(client:find("CheckButton", "Tank", client:frame("ForeverGroupsFrame")).enabled)
        assert.is_nil(client:find("CheckButton", "The Deadmines"))
        assert.is_not_nil(client:findText("^Your new group$"))
        assert.is_not_nil(client:find("Button", "STOP SEARCHING"))
    end)

    it("clears an old error when a role is changed", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20 })
        world:advance(12)
        client:slash("/dq")
        client.ns.Window.onJoinClicked()
        assert.is_not_nil(client:findText("^Choose at least one role%.$"))
        client:click("CheckButton", "DPS")
        assert.is_nil(client:findText("^Choose at least one role%.$"))
    end)
end)

describe("Leaving while messages wait", function()
    it("never sends an old heartbeat after the leave", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20 })
        world:advance(12)
        client:slash("/dq join dps dm")
        world:advance(1)
        for _ = 1, 40 do
            client.sendResults[#client.sendResults + 1] = 11
        end
        world:advance(50)
        client:slash("/dq leave")
        client.sendResults = {}
        world:advance(10)
        local leftAt
        for i, text in ipairs(client.sent) do
            if text:find("^v2|L") then
                leftAt = i
            end
        end
        assert.is_not_nil(leftAt)
        for i = leftAt + 1, #client.sent do
            assert.is_nil(client.sent[i]:find("^v2|Q"), client.sent[i])
        end
    end)
end)

describe("Dungeons chosen outside the player's level", function()
    it("stay away below level 10, when WoW's Group Finder is closed to the player", function()
        local world = World.new()
        local low = world:addClient("Low Player", { level = 8 })
        local ten = world:addClient("Ten Player", { level = 10 })
        world:advance(12)
        low:slash("/dq")
        ten:slash("/dq")
        assert.is_nil(low:find("Button", "Other dungeons"))
        assert.is_not_nil(low:findText("^Dungeons open up at level 10%.$"))
        assert.is_not_nil(ten:find("Button", "Other dungeons"))
        assert.is_nil(ten:findText("^Dungeons open up"))
    end)

    it("stay in the list and count when the other dungeons are folded again", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20 })
        world:advance(12)
        client:slash("/dq")
        client:click("Button", "None")
        client:click("Button", "Other dungeons")
        client:click("CheckButton", "Gnomeregan")
        client:click("Button", "Other dungeons")
        assert.is_not_nil(client:find("CheckButton", "Gnomeregan"))
        assert.is_true(client:find("CheckButton", "Gnomeregan").checked)
        assert.are.same({ "11" }, client.ns.Window.selectedDungeonIds())

        client:click("CheckButton", "Gnomeregan")
        assert.is_nil(client:find("CheckButton", "Gnomeregan"))
    end)
end)

describe("closing the window", function()
    it("works with the close button in combat too", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20 })
        world:advance(12)
        client:slash("/dq")
        local frame = client:frame("ForeverGroupsFrame")
        assert.is_true(frame:IsShown())
        client.inCombat = true
        frame.CloseButton.scripts.OnClick(frame.CloseButton)
        assert.is_false(frame:IsShown())
    end)
end)
