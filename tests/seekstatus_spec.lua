local World = require("tests.helpers.wowmock")

local CONNECT = 30

local function setup()
    local world = World.new()
    local solo = world:addClient("Solo Dps", { level = 20 })
    world:advance(CONNECT)
    return world, solo
end

describe("what Forever Groups is doing while you search", function()
    it("says it is joining the group whose leader it asks, in Who is looking and the footer", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 0, H = 1, D = 1 })
        solo:slash("/dq join dps dm")
        solo:slash("/dq")
        world:advance(2)
        local seek = solo.ns.SeekStatus.current()
        assert.are.equal("joining", seek.kind)
        assert.are.equal("Group Lead", seek.leader)
        assert.are.equal("D", seek.role)
        assert.are.equal(1, seek.found)
        assert.is_not_nil(solo:findText("^Joining a group$"))
        assert.is_not_nil(solo:findText("^Forever Groups is asking Group Lead's group for your invite%."))
        assert.is_not_nil(solo:findText("^Joining  ·  0:0%d$"))
        assert.is_not_nil(solo:findText(
            "^Group Lead's group needs a DPS%. Forever Groups is asking for your invite%. Waiting for the leader%.$"))
        assert.is_truthy(solo.ns.WindowParts.ui.searchLine.text:find("joining Group Lead's group$"))
    end)

    it("shows the group it joined, its leader filling it, with nothing left for the player to do", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 0, H = 0, D = 2 })
        solo:slash("/dq join dps dm")
        world:advance(2)
        solo:invitedBy("Group Lead")
        solo:joinGroupOf("Group Lead")
        world:advance(2)
        local seek = solo.ns.SeekStatus.current()
        assert.are.equal("joined", seek.kind)
        solo:slash("/dq")
        local W = solo.ns.WindowParts
        assert.is_not_nil(solo:findText("^Your group$"))
        assert.is_not_nil(solo:findText("^Joined$"))
        assert.is_not_nil(solo:findText("The leader completes it; there is nothing for you to do%.$"))
        assert.is_truthy(W.ui.searchLine.text:find("^In a group  ·  %d/5  ·  the leader completes it$"))
        assert.is_nil(solo:find("Button", "FIND GROUP"))
        assert.is_nil(solo:find("Button", "STOP SEARCHING"))
        assert.is_false(W.roleToggles.D.enabled)
        assert.is_true(W.ui.joinChoice.shown)
        assert.is_true(W.ui.joinChoice.chosen)
        assert.is_false(W.ui.joinChoice.enabled)
    end)

    it("shows a party someone invited the player to, its leader deciding, the choices locked", function()
        local world, solo = setup()
        solo.party, solo.isLeader = { "Sen Stabbington", "Sir Darkmedic" }, false
        solo.partyClasses = { ["Sen Stabbington"] = "ROGUE", ["Sir Darkmedic"] = "PRIEST" }
        solo:fire("GROUP_ROSTER_UPDATE")
        world:advance(2)
        local seek = solo.ns.SeekStatus.current()
        assert.are.equal("party", seek.kind)
        assert.are.equal(3, seek.found)
        solo:slash("/dq")
        local W = solo.ns.WindowParts
        assert.is_not_nil(solo:findText("^Your party$"))
        assert.is_not_nil(solo:findText("^In a party$"))
        assert.is_not_nil(solo:findText("^3 of 5$"))
        assert.is_not_nil(solo:findText("The leader decides what the group does%.$"))
        assert.is_not_nil(solo:findText("^The leader fills this spot%.$"))
        assert.is_nil(solo:findText("^Your party leader queues for the group%.$"))
        assert.are.equal("In a party  ·  3/5", W.ui.searchLine.text)
        assert.is_true(W.roleToggles.D.shown)
        assert.is_false(W.roleToggles.D.enabled)
        assert.is_true(W.ui.lockNote.shown)
        assert.is_false(W.ui.groupPanel.there.shown == true)
    end)

    it("marks only the player's own place as You before the own name is known", function()
        local world = World.new()
        local solo = world:addClient("Solo Dps", { level = 20 })
        world:advance(0.1)
        assert.is_nil(solo.ns.selfName)
        solo.party, solo.isLeader = { "Sen Stabbington", "Sir Darkmedic" }, false
        solo:fire("GROUP_ROSTER_UPDATE")
        local mine = 0
        for _, place in ipairs(solo.ns.SeekStatus.current().places) do
            if place.self then
                mine = mine + 1
            end
        end
        assert.are.equal(1, mine)
    end)

    it("puts the card of the group it is joining first in the Groups list", function()
        local world, solo = setup()
        world:listGroup("Two Of Five", 799, { T = 1, H = 1, D = 1 }, 900)
        world:listGroup("Four Of Five", 799, { T = 0, H = 0, D = 1 }, 10)
        world:listGroup("Also Two", 799, { T = 1, H = 1, D = 1 }, 600)
        solo:slash("/dq join dps dm")
        solo:slash("/dq")
        world:advance(2)
        local function top(name)
            return solo:findText("^" .. name .. "$").parent.point[5]
        end
        local last = top("Also Two") < top("Two Of Five") and top("Also Two") < top("Four Of Five")
        assert.is_true(last)
        solo.ns.SeekStatus.current = function()
            return { kind = "joining", leader = "Also Two", role = "D" }
        end
        solo.ns.QueueWindow.refresh()
        assert.is_true(top("Also Two") > top("Two Of Five"))
        assert.is_true(top("Also Two") > top("Four Of Five"))
    end)

    it("says it is forming a new group, the invited apart from those in it", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 1, H = 0, D = 0 })
        world:list("Listed Heal", "H", 799, 20, 300)
        solo:slash("/dq join dps dm")
        solo:slash("/dq")
        world:advance(3)
        assert.is_true(solo.ns.Filler.isActive())
        local seek = solo.ns.SeekStatus.current()
        assert.are.equal("forming", seek.kind)
        assert.are.equal(1, seek.found)
        assert.are.equal(5, seek.total)
        local names = {}
        for _, place in ipairs(seek.places) do
            names[#names + 1] = (place.name or ("(" .. place.role .. ")")) .. (place.invited and " invited" or "")
        end
        assert.are.same({ "(T)", "Listed Heal invited", "Solo Dps", "(D)", "(D)" }, names)
        assert.is_nil(solo:findText("^LEADER$"))
        assert.is_true(solo.ns.WindowParts.ui.groupPanel.header.shown)
        assert.is_not_nil(solo:findText("^Your new group$"))
        assert.is_not_nil(solo:findText("^1 of 5$"))
        assert.is_not_nil(solo:findText("^Tank wanted$"))
        assert.is_not_nil(solo:findText("^Invited · %d:%d%d$"))
        assert.are.equal("0 of 1", solo.ns.WindowParts.ui.groupPanel.there.atCount.text)
        assert.is_false(solo.ns.QueueWindow.banner().shown == true)
        assert.is_truthy(solo.ns.WindowParts.ui.searchLine.text:find("forming a new group %(1/5%)$"))
    end)

    it("writes an invited player's name in their class colour once the listing tells it", function()
        local world, solo = setup()
        world:listGroup("Group Lead", 799, { T = 1, H = 0, D = 0 })
        world:list("Listed Heal", "H", 799, 20, 300)
        world.listings[#world.listings].class = "PRIEST"
        solo.env.RAID_CLASS_COLORS = { PRIEST = { r = 1, g = 1, b = 1 } }
        solo:slash("/dq join dps dm")
        solo:slash("/dq")
        world:advance(3)
        local name = solo:findText("^Listed Heal$")
        assert.is_not_nil(solo:findText("^Invited · %d:%d%d$"))
        assert.are.same({ 1, 1, 1 }, { name.textColor[1], name.textColor[2], name.textColor[3] })
    end)

    it("shows a group the player leads as forming, seated as the class choices, with a line of its own", function()
        local world, solo = setup()
        world:list("Listed Heal", "H", 799, 20, 300)
        solo:slash("/dq")
        solo:click("CheckButton", "DPS")
        solo:click("Button", "Lead")
        solo:click("Button", "CREATE GROUP")
        world:advance(3)
        local seek = solo.ns.SeekStatus.current()
        assert.are.equal("forming", seek.kind)
        assert.is_true(seek.lead)
        assert.are.equal(1, seek.found)
        local names = {}
        for _, place in ipairs(seek.places) do
            names[#names + 1] = (place.name or "(open)") .. (place.leader and "*" or "")
        end
        assert.are.same({ "(open)", "Listed Heal", "Solo Dps*", "(open)", "(open)" }, names)
        assert.is_not_nil(solo:findText("^You lead this group: Forever Groups invites players who fit your party%.$"))
        assert.is_truthy(solo.ns.WindowParts.ui.searchLine.text:find("forming a new group %(1/5%)$"))
        assert.is_false(solo.ns.WindowParts.ui.composeTitle.shown == true)
        assert.is_false(solo.ns.QueueWindow.banner().shown == true)
    end)

    it("shows the player alone in a new group while only in the queue, as forming does", function()
        local world = World.new()
        local solo = world:addClient("Solo Dps", { level = 20 })
        world:advance(12)
        solo:slash("/dq")
        solo:click("CheckButton", "DPS")
        solo:click("Button", "FIND GROUP")
        world:advance(1)
        assert.are.equal("finding", solo.ns.SeekStatus.current().kind)
        assert.is_not_nil(solo:findText("^Forming  ·  0:0%d$"))
        assert.is_not_nil(solo:findText("^Forever Groups is looking for a group that fits you, or puts one together"))
        assert.is_not_nil(solo:findText("^1 of 5$"))
        assert.is_truthy(solo.ns.WindowParts.ui.searchLine.text:find("forming a new group %(1/5%)$"))
        assert.is_true(solo.ns.WindowParts.ui.groupPanel.there.shown)
        assert.is_true(solo.ns.WindowParts.ui.groupPanel.quests.shown)
    end)

    it("says the group is complete once all five are in, the player's own place marked", function()
        local world = World.new()
        local players = {
            { "Tanky Mctank", "tank" }, { "Heally Mcheal", "healer" }, { "Dps One", "dps" }, { "Dps Two", "dps" },
            { "Dps Three", "dps" },
        }
        local clients = {}
        for i, p in ipairs(players) do
            clients[i] = world:addClient(p[1], { level = 20 })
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
        assert.are.equal("forming", tank.ns.SeekStatus.current().kind)
        for i = 2, 5 do
            tank:joins(clients[i].name)
        end
        world:advance(1)
        local seek = tank.ns.SeekStatus.current()
        assert.are.equal("complete", seek.kind)
        local names = {}
        for _, place in ipairs(seek.places) do
            names[#names + 1] = place.name .. (place.self and " (you)" or "")
        end
        assert.are.same({ "Tanky Mctank (you)", "Heally Mcheal", "Dps One", "Dps Two", "Dps Three" }, names)
        tank:slash("/dq")
        assert.is_not_nil(tank:findText("^Your group$"))
        assert.is_not_nil(tank:findText("^Complete$"))
        assert.is_not_nil(tank:findText("^5 of 5$"))
    end)

    it("says nothing before searching and after Stop", function()
        local world, solo = setup()
        solo:slash("/dq")
        assert.is_nil(solo.ns.SeekStatus.current())
        assert.is_nil(solo:findText("^Forming a new group$"))
        solo:slash("/dq join dps dm")
        world:advance(3)
        assert.is_not_nil(solo.ns.SeekStatus.current())
        solo:click("Button", "STOP SEARCHING")
        world:advance(1)
        assert.is_nil(solo.ns.SeekStatus.current())
        assert.is_nil(solo:findText("^Forming a new group$"))
        assert.is_false(solo.ns.WindowParts.ui.searchLine.shown == true)
    end)
end)

describe("the quick tracker while searching", function()
    it("shows the search with the window closed, and Stop ends it", function()
        local world, solo = setup()
        world:list("Listed Tank", "T", 799, 20, 300)
        solo:slash("/dq join dps dm")
        world:advance(1)
        local tracker = solo.ns.ProgressWindow
        assert.is_true(tracker.isShown())
        assert.is_not_nil(solo:findText("^YOUR NEW GROUP$"))
        assert.is_not_nil(solo:findText("^Forming  ·  0:0%d$"))
        assert.is_not_nil(solo:findText("^No open group fitted, so Forever Groups is putting one together for you%.$"))
        assert.is_not_nil(solo:findText("^LOOKING NOW$"))
        assert.is_not_nil(solo:findText("^1:0%d$"))
        assert.is_not_nil(solo:findText("^You$"))
        solo:slash("/dq")
        assert.is_false(tracker.isShown())
        solo.ns.WindowParts.frame:Hide()
        assert.is_true(tracker.isShown())
        solo:click("Button", "Stop")
        world:advance(1)
        assert.is_nil(solo.ns.engine.myEntry)
        assert.is_false(tracker.isShown())
    end)

    it("leaves out a party the player was simply invited to", function()
        local world, solo = setup()
        solo.party, solo.isLeader = { "Sen Stabbington" }, false
        solo:fire("GROUP_ROSTER_UPDATE")
        world:advance(3)
        assert.are.equal("party", solo.ns.SeekStatus.current().kind)
        assert.is_false(solo.ns.ProgressWindow.isShown())
    end)

    it("says why /fg progress shows nothing", function()
        local world, solo = setup()
        solo:slash("/fg progress")
        assert.is_true(solo:said("Nothing to track right now"))
        solo:slash("/dq join dps dm")
        solo:slash("/dq")
        world:advance(1)
        solo:slash("/fg progress")
        assert.is_true(solo:said("The quick tracker shows when the main window is closed%."))
    end)

    it("stays closed after its cross while searching", function()
        local world, solo = setup()
        solo:slash("/dq join dps dm")
        world:advance(1)
        local close = solo.ns.ProgressWindow.panel().close
        close.scripts.OnClick(close)
        world:advance(3)
        assert.is_false(solo.ns.ProgressWindow.isShown())
    end)
end)

describe("a party member who was in the party before its leader searched", function()
    local function party()
        local world = World.new()
        local leader = world:addClient("Roos Brad", { level = 20 })
        local member = world:addClient("Swock Wix", { level = 20, class = "ROGUE" })
        local other = world:addClient("Other Member", { level = 20 })
        world:advance(CONNECT)
        leader.party, leader.isLeader = { "Swock Wix", "Other Member" }, true
        member.party = { "Roos Brad", "Other Member" }
        other.party = { "Roos Brad", "Swock Wix" }
        for _, client in ipairs({ leader, member, other }) do
            client:fire("GROUP_ROSTER_UPDATE")
        end
        world:advance(2)
        return world, leader, member, other
    end

    it("follows the group its leader fills, and the leader sees where the member is", function()
        local world, leader, member = party()
        assert.is_nil(member.ns.GroupView.trackedDungeon())
        leader.ns.GroupView.track("5")
        world:advance(12)
        assert.are.equal("5", member.ns.GroupView.trackedDungeon())
        assert.are.equal("joined", member.ns.SeekStatus.current().kind)
        assert.is_not_nil(leader.ns.GroupPlaces.of("Swock Wix", "party1", "5"))
        assert.is_true(member:logged("following Roos Brad's group for The Deadmines"))
    end)

    it("takes no group from a member who does not lead, nor over a group it follows", function()
        local world, _, member, other = party()
        other.ns.GroupView.track("5")
        world:advance(12)
        assert.is_nil(member.ns.GroupView.trackedDungeon())
        member.ns.GroupView.track("3")
        member.ns.GroupView.followLeader("Roos Brad", "5")
        assert.are.equal("3", member.ns.GroupView.trackedDungeon())
    end)

    it("keeps the group through a boss fight longer than the leader's silence is allowed", function()
        local world, leader, member, other = party()
        leader.ns.GroupView.track("5")
        world:advance(12)
        world:advance(20)
        for _, client in ipairs({ leader, member, other }) do
            client.lockdown = true
        end
        world:advance(90)
        assert.are.equal("5", member.ns.GroupView.trackedDungeon())
        assert.is_nil(member.ns.GroupPlaces.of("Roos Brad", nil, "5"))
        for _, client in ipairs({ leader, member, other }) do
            client.lockdown = false
        end
        world:advance(6)
        assert.is_not_nil(member.ns.GroupPlaces.of("Roos Brad", nil, "5"))
        world:advance(34)
        assert.are.equal("5", member.ns.GroupView.trackedDungeon())
        assert.is_false(member:logged("no longer following"))
    end)

    it("lets the group go once the leader no longer names it, and follows the leader's next one", function()
        local world, leader, member = party()
        leader.ns.GroupView.track("5")
        world:advance(12)
        leader.ns.GroupView.track("3")
        world:advance(35)
        assert.are.equal("3", member.ns.GroupView.trackedDungeon())
        leader.ns.GroupView.forget()
        world:advance(30)
        assert.are.equal("3", member.ns.GroupView.trackedDungeon())
        world:advance(60)
        assert.is_nil(member.ns.GroupView.trackedDungeon())
    end)
end)
