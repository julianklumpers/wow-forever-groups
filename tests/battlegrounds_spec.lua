local World = require("tests.helpers.wowmock")

local function plain(text)
    return (string.gsub(string.gsub(text, "|c%x%x%x%x%x%x%x%x", ""), "|r", ""))
end
local Battlegrounds = require("core.battlegrounds")

local CONNECT = 30

describe("battleground level brackets", function()
    it("put players together by tens from level 10", function()
        assert.are.equal(20, Battlegrounds.bracket(25))
        assert.are.equal("10-19", Battlegrounds.bracketText(17))
        assert.is_nil(Battlegrounds.bracket(9))
        assert.is_true(Battlegrounds.sameBracket(21, 29))
        assert.is_false(Battlegrounds.sameBracket(19, 20))
        assert.are.equal(0, #Battlegrounds.forLevel(9))
        assert.are.equal("wsg", Battlegrounds.forLevel(10)[1].id)
    end)
end)

describe("the Battlegrounds tab", function()
    local function setup()
        local world = World.new()
        world:list("Bg Heal", "H", 920, 22)
        world:list("Bg Dps", "D", 920, 24)
        world:list("Low Dps", "D", 919, 15)
        world:listGroup("Bg Lead", 920, { T = 0, H = 0, D = 2 })
        world:list("Dungeon Dps", "D", 799, 25)
        local client = world:addClient("Solo Player", { level = 25 })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("Button", "Battlegrounds")
        world:advance(1)
        return world, client
    end

    it("lists the battlegrounds for the player's bracket with who looks for them in the Group Finder", function()
        local _, client = setup()
        assert.are.equal("battlegrounds", client.ns.charDb.tab)
        local row = client:findText("^Warsong Gulch$").parent
        assert.are.equal("20-29", row.bracket:GetText())
        assert.are.equal("10 players", row.players.text)
        assert.are.equal("Capture the flag", row.mode.text)
        assert.are.equal("Busy", row.activity.text)
        assert.are.equal("1", row.counts.texts.H.text)
        assert.are.equal("1", row.counts.texts.D.text)
        assert.are.equal("1 group", row.groups.text)
        assert.is_not_nil(client:findText("^Level 20%-29 bracket  ·  2 selected$"))
        local basin = client:findText("^Arathi Basin$").parent
        assert.are.equal("15 players", basin.players.text)
        assert.are.equal("Quiet", basin.activity.text)
        assert.is_nil(client:findText("^Darkspear Islands$"))
        assert.is_not_nil(client:find("Button", "Other battlegrounds"))
        assert.is_true(client.ns.WindowParts.ui.join.shown)
        client:click("CheckButton", "DPS")
        assert.are.equal("DPS  ·  Premade (10)  ·  2 battlegrounds  ·  Joining",
            plain(client.ns.WindowParts.ui.joinSummary.text))
        assert.is_not_nil(client:findText("^1 group in your selection needs you$"))
        assert.is_not_nil(client:find("Button", "Premade (10)"))
        assert.is_not_nil(client:findText("^Build a raid of up to 10 and queue as one premade%.$"))
        client:click("Button", "Other battlegrounds")
        local islands = client:findText("^Darkspear Islands$").parent
        assert.is_false(islands.enabled)
        assert.are.equal("30+", islands.bracket:GetText())
        assert.are.equal("Opens at level 30", islands.activity.text)
    end)

    it("says when the battlegrounds were searched", function()
        local _, client = setup()
        assert.is_not_nil(select(2, client.ns.LfgList.battlegroundListings()))
        assert.is_nil(client:findText("^not searched yet$"))
        assert.is_not_nil(client:findText("^%d+:%d%d ago$"))
    end)

    it("finds the listings under the Group Finder's activities for the player's bracket", function()
        local world = World.new()
        world:list("Wsg Dps", "D", 920, 22)
        world:list("Ab Heal", "H", 926, 23)
        local client = world:addClient("Solo Player", { level = 25 })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("Button", "Battlegrounds")
        world:advance(1)
        local found = {}
        for _, listing in ipairs(client.ns.LfgList.battlegroundListings()) do
            found[listing.name] = listing.battlegrounds[1]
        end
        assert.are.same({ ["Wsg Dps"] = "wsg", ["Ab Heal"] = "ab" }, found)
    end)

    it("shows a listed battleground group of more than five in Who is looking", function()
        local world = World.new()
        local id = world:listGroup("Ab Lead", 926, { T = 0, H = 0, D = 0 })
        world.listings[id].numMembers = 11
        local client = world:addClient("Solo Player", { level = 25 })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("Button", "Battlegrounds")
        world:advance(1)
        local groups = client.ns.QueueWindow.groupFinderGroups("battlegrounds")
        assert.are.equal(1, #groups)
        assert.are.equal(4, groups[1].open)
    end)

    it("says in Who is looking that nobody is listed for the battlegrounds", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 25 })
        world:advance(CONNECT)
        client.ns.db.queueFold = { players = false, groups = false }
        client:slash("/dq")
        client:click("Button", "Battlegrounds")
        world:advance(1)
        assert.is_not_nil(client:findText("^Nobody listed for your battlegrounds%.$"))
        client.ns.QueueWindow.showTab("groups")
        assert.is_not_nil(client:findText("^No groups listed for your battlegrounds%.$"))
        assert.is_nil(client:findText("dungeons%.$"))
    end)

    it("searches under the new bracket's activities after a level up", function()
        local world = World.new()
        world:list("Wsg Dps", "D", 920, 22)
        local client = world:addClient("Solo Player", { level = 19 })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("Button", "Battlegrounds")
        world:advance(6)
        assert.are.equal(0, #client.ns.LfgList.battlegroundListings())
        client.level = 20
        client:click("Button", "Dungeons")
        world:advance(6)
        client:click("Button", "Battlegrounds")
        world:advance(1)
        assert.are.equal("Wsg Dps", client.ns.LfgList.battlegroundListings()[1].name)
    end)

    it("keeps no activity of the old bracket when the new one has none", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 29 })
        world:advance(CONNECT)
        assert.are.equal(920, client.ns.LfgList.battlegroundActivity("wsg"))
        client.level = 30
        assert.is_nil(client.ns.LfgList.battlegroundActivity("wsg"))
    end)

    it("searches again on every switch to the tab", function()
        local world, client = setup()
        world:advance(2)
        client:click("Button", "Dungeons")
        world:advance(4)
        client:click("Button", "Battlegrounds")
        assert.is_true(client.ns.LfgList.secondsSinceBattlegroundSearch() < 1)
    end)

    it("knows each listed battleground group's open places", function()
        local _, client = setup()
        local listings = client.ns.LfgList.battlegroundListings()
        local lead
        for _, listing in ipairs(listings) do
            if listing.leader == "Bg Lead" then
                lead = listing
            end
        end
        assert.are.equal(7, lead.open)
        assert.are.same({ "wsg" }, lead.battlegrounds)
        assert.are.equal(2, #client.ns.QueueWindow.groupFinderPlayers("battlegrounds"))
        assert.are.equal(1, #client.ns.QueueWindow.groupFinderGroups("battlegrounds"))
    end)

    it("keeps the dungeon results apart", function()
        local world, client = setup()
        world:advance(6)
        client:click("Button", "Dungeons")
        client:click("Button", "None")
        world:advance(6)
        client:click("CheckButton", "The Deadmines")
        world:advance(1)
        local names = {}
        for _, listing in ipairs(client.ns.LfgList.listings()) do
            names[#names + 1] = listing.name
        end
        assert.are.same({ "Dungeon Dps" }, names)
        assert.are.equal(3, #client.ns.LfgList.battlegroundListings())
    end)

    it("remembers the wish to lead apart from the other tabs", function()
        local _, client = setup()
        client:click("Button", "Lead")
        assert.is_true(client.ns.charDb.wantsLeadBattlegrounds)
        assert.is_nil(client.ns.charDb.wantsLead)
    end)
end)

describe("Find group on the Battlegrounds tab", function()
    local function ready(world, client, roles)
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("Button", "Battlegrounds")
        for _, role in ipairs(roles) do
            client:click("CheckButton", role)
        end
        world:advance(1)
    end

    it("asks a listed group's leader in the player's bracket and joins when invited", function()
        local world = World.new()
        world:listGroup("Bg Lead", 920, { T = 0, H = 0, D = 1 })
        world:listGroup("Dungeon Lead", 799, { T = 0, H = 1, D = 1 })
        local client = world:addClient("Solo Player", { level = 25 })
        ready(world, client, { "Healer" })
        client:click("Button", "FIND GROUP")
        world:advance(2)
        local asked = client.whispers[#client.whispers]
        assert.are.equal("Bg Lead", asked.target)
        assert.is_truthy(asked.text:find("could you invite me for Warsong Gulch", 1, true), asked.text)
        assert.is_not_nil(client:findText("^Looking for a Warsong Gulch group$"))
        client:invitedBy("Bg Lead")
        world:advance(1)
        assert.are.same({ "Bg Lead" }, client.party)
        assert.is_false(client.ns.BgFinder.isActive())
        assert.is_true(client:said("Joined Bg Lead's battleground group"))
    end)

    it("does not count a leader as asked when the whisper could not go out", function()
        local world = World.new()
        world:listGroup("Bg Lead", 920, { T = 0, H = 0, D = 1 })
        local client = world:addClient("Solo Player", { level = 25 })
        ready(world, client, { "Healer" })
        client.ns.db.noWhisper = true
        client:click("Button", "FIND GROUP")
        world:advance(2)
        assert.is_false(client.ns.BgFinder.wasAsked("Bg Lead"))
        client.ns.db.noWhisper = false
        client.ns.BgFinder.onResults()
        assert.is_true(client.ns.BgFinder.wasAsked("Bg Lead"))
    end)

    it("builds a premade of ten from listed players, becoming a raid past five", function()
        local world = World.new()
        for i = 1, 9 do
            world:list("Bg Player" .. i, i <= 2 and "H" or "D", 920, 22, 100 + i)
        end
        world:list("Low Player", "D", 919, 15)
        local client = world:addClient("Solo Player", { level = 25 })
        ready(world, client, { "Tank" })
        client:click("Button", "Lead")
        client.ns.BgCompose.setRole(2, "H")
        client.ns.BgCompose.setRole(3, "H")
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        assert.are.equal(4, #client.invites)
        assert.are.equal("Bg Player9", client.invites[1])
        for _, name in ipairs(client.invites) do
            client:joins(name)
        end
        world:advance(3)
        assert.are.equal(1, client.raidConversions)
        assert.is_true(client.inRaid)
        world:advance(2)
        assert.are.equal(9, #client.invites)
        assert.is_false(table.concat(client.invites, ","):find("Low Player", 1, true) ~= nil)
        for i = 5, 9 do
            client:joins(client.invites[i])
        end
        world:advance(2)
        assert.is_false(client.ns.BgFinder.isActive())
        assert.is_true(client:said("group is complete %(10 players%)"))
    end)

    it("keeps the leader's healer places open when no healer is listed", function()
        local world = World.new()
        for i = 1, 12 do
            world:list("Bg Player" .. i, "D", 920, 22)
        end
        local client = world:addClient("Solo Player", { level = 25 })
        ready(world, client, { "DPS" })
        client:click("Button", "Lead")
        client.ns.BgCompose.setRole(4, "H")
        client.ns.BgCompose.setRole(9, "H")
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        for _, name in ipairs(client.invites) do
            client:joins(name)
        end
        world:advance(5)
        for i = 5, #client.invites do
            client:joins(client.invites[i])
        end
        world:advance(5)
        assert.are.equal(7, #client.invites)
        assert.is_true(client.ns.BgFinder.isActive())
        assert.is_truthy(client:findText("Still looking for 2 healers"))
        world:list("Late Healer", "H", 920, 22)
        client.inClick, client.clickSearched = true, false
        client.ns.LfgList.searchBattlegrounds()
        client.inClick = false
        world:advance(2)
        assert.are.equal("Late Healer", client.invites[8])
    end)

    it("puts a healer already in the leader's party on a healer place", function()
        local world = World.new()
        for i = 1, 12 do
            world:list("Bg Player" .. i, "D", 920, 22)
        end
        local client = world:addClient("Solo Player", { level = 25 })
        client.party, client.isLeader = { "Friend Heal" }, true
        client.roles["Friend Heal"] = "HEALER"
        client.ns.BgCompose.setRole(1, "H")
        client.ns.BgCompose.setRole(2, "H")
        ready(world, client, { "DPS" })
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        for _, name in ipairs(client.invites) do
            client:joins(name)
        end
        world:advance(5)
        for i = 4, #client.invites do
            client:joins(client.invites[i])
        end
        world:advance(5)
        assert.are.equal(7, #client.invites)
        assert.is_truthy(client:findText("Still looking for 1 healer"))
    end)

    it("stops looking once the player joins someone else's raid", function()
        local world = World.new()
        world:listGroup("Bg Lead", 920, { T = 0, H = 0, D = 1 })
        local client = world:addClient("Solo Player", { level = 25 })
        ready(world, client, { "DPS" })
        client:click("Button", "FIND GROUP")
        world:advance(2)
        assert.is_true(client.ns.BgFinder.isActive())
        client.party, client.inRaid, client.isLeader = { "Raid Lead", "Raid Two", "Raid Three" }, true, false
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(2)
        assert.is_false(client.ns.BgFinder.isActive())
    end)

    it("counts the player as a healer when they ticked Healer", function()
        local world = World.new()
        for i = 1, 6 do
            world:list("Bg Player" .. i, "D", 920, 22)
        end
        local client = world:addClient("Solo Player", { level = 25 })
        ready(world, client, { "Healer" })
        client:click("Button", "Party (5)")
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        assert.are.equal(4, #client.invites)
    end)

    it("waits for an unanswered invite's place instead of inviting into a full party", function()
        local world = World.new()
        for i = 1, 8 do
            world:list("Bg Player" .. i, "D", 920, 22)
        end
        local client = world:addClient("Solo Player", { level = 25 })
        ready(world, client, { "Healer" })
        client:click("Button", "Party (5)")
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        assert.are.equal(4, #client.invites)
        for i = 1, 3 do
            client:joins(client.invites[i])
        end
        world:advance(40)
        assert.are.same({}, client.refusedInvites)
        assert.are.equal(4, #client.invites)
        assert.is_false(client:logged("did not answer the invite"))
        world:advance(25)
        assert.are.equal(5, #client.invites)
        assert.are.same({}, client.refusedInvites)
    end)

    it("whispers a listed player once, however often WoW refuses the invite for a full party", function()
        local world = World.new()
        for i = 1, 4 do
            world:list("Bg Player" .. i, "D", 920, 22, 900)
        end
        local client = world:addClient("Solo Player", { level = 25 })
        client.inviteLifetime, client.silentExpiry = 120, true
        ready(world, client, { "Healer" })
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        world:list("Late Player", "D", 920, 22, 100)
        client:press("W")
        for i = 1, 100 do
            world:advance(1)
            if i % 10 == 0 then
                client:press("W")
            end
        end
        local told = 0
        for _, sent in ipairs(client.whispers) do
            told = told + (sent.target == "Late Player" and 1 or 0)
        end
        assert.is_true(#client.refusedInvites > 1)
        assert.are.equal(1, told)
    end)

    it("stops building when the player leaves the group", function()
        local world = World.new()
        for i = 1, 9 do
            world:list("Bg Player" .. i, "D", 920, 22)
        end
        local client = world:addClient("Solo Player", { level = 25 })
        ready(world, client, { "Tank" })
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        client:joins(client.invites[1])
        world:advance(1)
        local invited = #client.invites
        client.party = {}
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(5)
        assert.is_false(client.ns.BgFinder.isActive())
        assert.are.equal(invited, #client.invites)
        assert.is_true(client:said("You left your Warsong Gulch group"))
    end)

    it("does not ask a leader who said no again for a quarter of an hour", function()
        local world = World.new()
        world:listGroup("Bg Lead", 920, { T = 0, H = 0, D = 1 })
        local client = world:addClient("Solo Player", { level = 25 })
        ready(world, client, { "Healer", "DPS" })
        client:click("Button", "FIND GROUP")
        world:advance(2)
        client:whisperFrom("Bg Lead", "no sorry, full")
        world:advance(6 * 60)
        assert.is_true(client.ns.Apply.recentlyAsked("Bg Lead"))
    end)

    it("answers a leader's question with the one role it offered", function()
        local world = World.new()
        world:listGroup("Bg Lead", 920, { T = 0, H = 0, D = 1 })
        local client = world:addClient("Solo Player", { level = 25 })
        ready(world, client, { "Healer", "DPS" })
        client:click("Button", "FIND GROUP")
        world:advance(2)
        assert.is_truthy(client.whispers[#client.whispers].text:find("Level 25 Healer here", 1, true))
        client:whisperFrom("Bg Lead", "what spec?")
        local answer = client.whispers[#client.whispers]
        assert.are.equal("Bg Lead", answer.target)
        assert.is_truthy(answer.text:find(", Healer.", 1, true), answer.text)
    end)

    it("frees the place of a player who declines, in WoW's own words", function()
        local world = World.new()
        for i = 1, 6 do
            world:list("Bg Player" .. i, "D", 920, 22, 100 + i)
        end
        local client = world:addClient("Solo Player", { level = 25 })
        ready(world, client, { "Healer" })
        client:click("Button", "Party (5)")
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        assert.are.equal(4, #client.invites)
        client:system(client.invites[1] .. " declines your group invitation.")
        world:advance(2)
        assert.are.equal(5, #client.invites)
    end)

    it("leaves the dungeon queue once a player it invited joins", function()
        local world = World.new()
        for i = 1, 4 do
            world:list("Bg Player" .. i, "D", 920, 22)
        end
        local client = world:addClient("Solo Player", { level = 25 })
        world:advance(CONNECT)
        client:slash("/dq join tank dm")
        client:slash("/dq")
        client:click("Button", "Battlegrounds")
        client:click("CheckButton", "Tank")
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        assert.is_not_nil(client.ns.engine.myEntry)
        client:joins(client.invites[1])
        world:advance(1)
        assert.is_nil(client.ns.engine.myEntry)
        assert.is_true(client:said("A battleground group formed, so you left the dungeon queue"))
    end)

    it("locks the roles, the group size and the list while it looks, until Stop", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 25 })
        ready(world, client, { "Healer" })
        client:click("Button", "FIND GROUP")
        world:advance(5)
        local W = client.ns.WindowParts
        assert.is_not_nil(client:find("Button", "Dungeons", client:frame("ForeverGroupsFrame")))
        assert.is_true(W.ui.lockNote.shown)
        assert.is_not_nil(client:findText("^Level 20%-29 bracket"))
        assert.is_false(client:find("CheckButton", "Warsong Gulch").enabled)
        assert.is_false(client:find("Button", "Party (5)").enabled)
        assert.is_false(W.ui.headerLooking.shown)
        assert.are.equal("STOP SEARCHING", W.ui.join.text)
        client:click("Button", "STOP SEARCHING")
        world:advance(1)
        assert.is_true(client:find("CheckButton", "Tank").enabled)
        assert.is_true(client:find("CheckButton", "Warsong Gulch").enabled)
    end)

    it("forgets a leader asked by hand after five minutes", function()
        local world = World.new()
        world:listGroup("Bg Lead", 920, { T = 0, H = 0, D = 1 })
        local client = world:addClient("Solo Player", { level = 25 })
        ready(world, client, { "DPS" })
        client.ns.LfgList.searchBattlegrounds()
        world:advance(1)
        local listing
        for _, found in ipairs(client.ns.LfgList.battlegroundListings()) do
            listing = found.leader == "Bg Lead" and found or listing
        end
        client.ns.BgFinder.request(listing)
        assert.is_true(client.ns.BgFinder.wasAsked("Bg Lead"))
        world:advance(301)
        assert.is_false(client.ns.BgFinder.wasAsked("Bg Lead"))
        client:invitedBy("Bg Lead")
        assert.is_nil(client.acceptedFrom)
    end)

    it("keeps to a party of five when chosen", function()
        local world = World.new()
        for i = 1, 6 do
            world:list("Bg Player" .. i, "D", 920, 22)
        end
        local client = world:addClient("Solo Player", { level = 25 })
        ready(world, client, { "Healer" })
        client:click("Button", "Party (5)")
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        for _, name in ipairs(client.invites) do
            client:joins(name)
        end
        world:advance(3)
        assert.are.equal(4, #client.invites)
        assert.is_nil(client.raidConversions)
        assert.is_true(client:said("group is complete %(5 players%)"))
    end)
end)

describe("a battleground leader's places", function()
    local function lead(world, client)
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("Button", "Battlegrounds")
        client:click("CheckButton", "DPS")
        client:click("Button", "Lead")
        world:advance(1)
    end

    it("are ten DPS, and for the bigger battlegrounds alone five more the leader can add", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 25 })
        lead(world, client)
        assert.are.equal(10, client.ns.BgCompose.size())
        assert.is_not_nil(client:findText("^10 players  ·  10 DPS$"))
        client.ns.WindowParts.battlegroundUnticked().wsg = true
        client.ns.Window.refresh()
        assert.are.equal(15, client.ns.BgCompose.limit())
        assert.are.equal(10, client.ns.BgCompose.size())
        client.ns.BgCompose.setRole(11, "H")
        client.ns.Window.refresh()
        assert.are.equal(11, client.ns.BgCompose.size())
        assert.is_not_nil(client:find("Button", "Premade (11)"))
        assert.is_not_nil(client:findText("^11 players  ·  1 healer  ·  10 DPS$"))
        client.ns.WindowParts.battlegroundUnticked().wsg = nil
        client.ns.Window.refresh()
        assert.are.equal(10, client.ns.BgCompose.size())
    end)

    it("keep a place's menu open while the window refreshes", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 25 })
        lead(world, client)
        for _, widget in ipairs(client.widgets) do
            widget.menuClosed = nil
        end
        client.ns.Window.refresh()
        world:advance(2)
        for _, widget in ipairs(client.widgets) do
            local clickable = widget.menuGenerator ~= nil and widget.shown and widget.open == true
            assert.is_false(clickable and (widget.menuClosed or 0) > 0)
        end
    end)

    it("let the Group Finder invite only players whose role and class a free place takes", function()
        local world = World.new()
        world:list("Shaman Heal", "H", 920, 22, 300)
        world.listings[#world.listings].class = "SHAMAN"
        world:list("Priest Heal", "H", 920, 22, 200)
        world.listings[#world.listings].class = "PRIEST"
        world:list("Mage Dps", "D", 920, 22, 100)
        world.listings[#world.listings].class = "MAGE"
        local client = world:addClient("Solo Player", { level = 25 })
        lead(world, client)
        client.ns.BgCompose.setRole(2, "H")
        client.ns.BgCompose.setClasses(2, { "PRIEST" })
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        local invited = table.concat(client.invites, ",")
        assert.is_truthy(invited:find("Priest Heal", 1, true), invited)
        assert.is_truthy(invited:find("Mage Dps", 1, true), invited)
        assert.is_falsy(invited:find("Shaman Heal", 1, true), invited)
        assert.is_true(client:logged("Shaman Heal %(Healer%) fits none of your free places"))
    end)

    it("keeps no place open for a queued solo player who fits none of the free places", function()
        local world = World.new()
        for i = 1, 10 do
            world:list("Bg Player" .. i, "D", 920, 22)
        end
        local healer = world:addClient("Heal Solo", { level = 25, class = "PRIEST" })
        local client = world:addClient("Solo Player", { level = 25 })
        world:advance(CONNECT)
        assert.is_true(healer.ns.BgQueue.join({ "wsg" }, healer.ns.BgQueue.members("H")))
        world:advance(5)
        client:slash("/dq")
        client:click("Button", "Battlegrounds")
        client:click("CheckButton", "DPS")
        world:advance(1)
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        for _ = 1, 6 do
            for _, name in ipairs(client.invites) do
                local inParty = false
                for _, member in ipairs(client.party) do
                    inParty = inParty or member == name
                end
                if not inParty then
                    client:joins(name)
                end
            end
            client.inClick, client.clickSearched = true, false
            client.ns.LfgList.searchBattlegrounds()
            client.inClick = false
            world:advance(10)
        end
        assert.is_true(#client.party + 1 > 4)
    end)
end)

