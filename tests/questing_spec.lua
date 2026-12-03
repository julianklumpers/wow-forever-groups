local World = require("tests.helpers.wowmock")

local function plain(text)
    return (string.gsub(string.gsub(text, "|c%x%x%x%x%x%x%x%x", ""), "|r", ""))
end

local GROUP, PVP, DUNGEON = 1, 41, 81

local function questLog()
    return {
        { "Elwynn Forest", true }, { "Hogger", false, 176, GROUP }, { "Princess Must Die!", false, 88 },
        { "Westfall", true }, { "The Big Four", false, 300, nil, 4 }, { "Battle Plans", false, 301, PVP, 5 },
        { "Into the Mines", false, 302, DUNGEON, 5 },
        { "The Deadmines", true }, { "Red Silk Bandanas", false, 101, DUNGEON }, { "Mine Boss", false, 303, GROUP },
    }
end

local function questers(world, names, roles)
    local clients = {}
    for i, name in ipairs(names) do
        clients[i] = world:addClient(name, { level = 20, questLog = questLog() })
    end
    world:advance(12)
    for i, client in ipairs(clients) do
        client:slash("/dq")
        client:click("Button", "Quests")
        client:click("CheckButton", roles and roles[i] or "DPS")
        client:click("Button", "FIND GROUP")
    end
    return clients
end

describe("group and elite quests", function()
    it("are the quests WoW tags Group or suggests a group for, outside dungeons", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20, questLog = questLog() })
        world:advance(12)
        local found = {}
        for _, quest in ipairs(client.ns.Quests.groupQuests()) do
            found[#found + 1] = quest.title .. " " .. quest.key .. " " .. quest.zone
        end
        assert.are.same({ "Hogger 176-3 Elwynn Forest", "The Big Four 300-4 Westfall" }, found)
    end)

    it("colours a quest's level as WoW does", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 24 })
        local DS = client.ns.DS
        local seen = {}
        for _, level in ipairs({ 16, 17, 21, 22, 26, 27, 28, 29 }) do
            seen[#seen + 1] = DS:QuestLevelColorName(24, level)
        end
        assert.are.same({ "levelLow", "levelOk", "levelOk", "levelAlmost", "levelAlmost", "levelHard", "levelHard",
            "levelHigh" }, seen)
        assert.are.equal("levelOk", DS:QuestLevelColorName(5, 1))
        assert.are.equal("levelLow", DS:QuestLevelColorName(60, 50))
    end)

    it("lists elite quests near your level you don't have, and queues for one as lacking it", function()
        local world = World.new()
        local log = { { "Elwynn Forest", true }, { "Princess Must Die!", false, 88 } }
        local client = world:addClient("Solo Player", { level = 11, questLog = log })
        local other = world:addClient("Other Quester", { level = 11, questLog = questLog() })
        world:advance(12)
        client:slash("/dq")
        client:click("Button", "Quests")
        assert.is_not_nil(client:findText("^Not in your quest log$"))
        assert.is_false(client:find("CheckButton", 'WANTED: "Hogger"').checked)
        assert.is_nil(client:find("CheckButton", "Threat from Below"))
        client:click("CheckButton", 'WANTED: "Hogger"')
        assert.is_not_nil(client:findText("^1 selected$"))
        local others = client.ns.WindowParts.ui.questOthers
        others.scripts.OnClick(others)
        assert.is_not_nil(client:find("CheckButton", 'WANTED: "Hogger"'))
        assert.is_nil(client:find("CheckButton", "Book Return"))
        client:click("CheckButton", "DPS")
        client:click("Button", "FIND GROUP")
        world:advance(2)
        local seen = other.ns.questEngine.queue:get("Solo Player")
        assert.are.same({ "176-3" }, seen.dungeons)
        assert.are.same({ ["176-3"] = true }, seen.lacking)
    end)

    it("keeps a quest not in the log ticked when others queue it at another group size", function()
        local world = World.new()
        local log = { { "Elwynn Forest", true }, { "Princess Must Die!", false, 88 } }
        local client = world:addClient("Solo Player", { level = 11, questLog = log })
        world:advance(12)
        client:slash("/dq")
        client:click("Button", "Quests")
        client:click("CheckButton", 'WANTED: "Hogger"')
        assert.are.same({ "176-3" }, client.ns.WindowParts.tickedQuestKeys())
        client.ns.questEngine.queue:upsert({ id = "Lead Er", joinedAt = world:serverTime(),
            dungeons = { "176-5" }, members = { { name = "Lead Er", roles = "T", level = 11 } } },
            world:serverTime())
        client.ns.Window.refresh()
        assert.are.same({ "176-5" }, client.ns.WindowParts.tickedQuestKeys())
        assert.is_not_nil(client:findText("^1 selected$"))
    end)

    it("are listed in the Quests tab, ticked until unticked", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20, questLog = questLog() })
        world:advance(12)
        client:slash("/dq")
        assert.is_true(client:find("Button", "Dungeons", client:frame("ForeverGroupsFrame")).chosen)
        client:click("Button", "Quests")
        assert.is_true(client:find("Button", "Quests", client:frame("ForeverGroupsFrame")).chosen)
        local dungeons = client:find("Button", "Dungeons", client:frame("ForeverGroupsFrame"))
        assert.is_false(dungeons.chosen)
        assert.is_false(dungeons.underline.shown)
        assert.is_true(client:find("Button", "Quests", client:frame("ForeverGroupsFrame")).underline.shown)
        assert.is_not_nil(client:findText("^2 selected$"))
        assert.is_not_nil(client:findText("^ELITE$"))
        assert.is_not_nil(client:findText("^3 players$"))
        client:click("CheckButton", "The Big Four")
        assert.is_not_nil(client:findText("^1 selected$"))
        assert.is_nil(client:find("CheckButton", "Red Silk Bandanas"))
        client:click("Button", "Dungeons")
        assert.is_nil(client:findText("^Group quests$"))
        assert.is_not_nil(client:find("CheckButton", "The Deadmines"))
    end)

    it("show their objectives on hover and open in the quest log on a right click", function()
        local world = World.new()
        local log = questLog()
        log[2][6] = { { text = "Hogger slain: 0/1", finished = false }, { text = "Gnoll Paw: 1/1", finished = true } }
        local client = world:addClient("Solo Player", { level = 20, questLog = log })
        world:advance(12)
        client:slash("/dq")
        client:click("Button", "Quests")
        local row = client:find("CheckButton", "Hogger")
        for _, hook in ipairs(row.hooks.OnEnter) do
            hook(row)
        end
        local tip = table.concat(client.env.GameTooltip.lines, "\n")
        assert.is_truthy(tip:find("- Hogger slain: 0/1", 1, true))
        assert.is_truthy(tip:find("- Gnoll Paw: 1/1", 1, true))
        assert.is_truthy(tip:find("Right-click: open in your quest log", 1, true))

        local opened
        client.env.QuestMapFrame_OpenToQuestDetails = function(id)
            opened = id
        end
        row.checked = not row.checked
        row.scripts.OnClick(row, "RightButton")
        assert.are.equal(176, opened)
        assert.is_true(row.checked)
        assert.is_not_nil(client:findText("^2 selected$"))

        client.env.QuestMapFrame_OpenToQuestDetails = nil
        local toggled = false
        client.env.ToggleQuestLog = function()
            toggled = true
        end
        row.checked = not row.checked
        row.scripts.OnClick(row, "RightButton")
        assert.is_true(toggled)
        assert.is_true(row.checked)
    end)
end)

describe("the questing queue", function()
    it("forms a group of the quest's size and the leader invites", function()
        local world = World.new()
        local clients = questers(world, { "Aaa Player", "Bbb Player", "Ccc Player" }, { "Tank", "Healer", "DPS" })
        assert.are.equal(2, #clients[1].ns.questEngine.myEntry.dungeons)
        world:advance(15)
        for _, client in ipairs(clients) do
            assert.is_true(client:proposalShown(), client.name)
            assert.is_not_nil(client:findText("^Hogger$"), client.name)
        end
        for _, client in ipairs(clients) do
            client:acceptPopup()
        end
        world:advance(1)
        local leader
        for _, client in ipairs(clients) do
            if #client.invites > 0 then
                leader = client
            end
        end
        assert.is_not_nil(leader)
        assert.are.equal(2, #leader.invites)
        assert.is_false(leader.ns.GroupView.isTracking())
        assert.is_true(leader:said("Group formed for Hogger"))
        for _, client in ipairs(clients) do
            assert.is_nil(client.ns.questEngine.myEntry)
            if client ~= leader then
                assert.are.equal(leader.name, client.acceptedFrom, client.name)
            end
        end
    end)

    it("sends its own messages, which the dungeon queue ignores", function()
        local world = World.new()
        local clients = questers(world, { "Aaa Player", "Bbb Player" })
        world:advance(2)
        local quest = 0
        for _, text in ipairs(clients[1].sent) do
            if text:find("^q1|") then
                quest = quest + 1
            end
        end
        assert.is_true(quest > 0)
        assert.is_nil(clients[2].ns.engine.queue:get("Aaa Player"))
        assert.is_not_nil(clients[2].ns.questEngine.queue:get("Aaa Player"))
        clients[2].ns.Window.refresh()
        local counts = clients[2].ns.QueueWindow.lookingCounts({ ["176-3"] = true }, "quests")
        assert.are.equal(1, counts.D)
    end)

    it("steps out while a dungeon group is proposed, and a formed group ends the other queue", function()
        local world = World.new()
        local both = world:addClient("Both Queues", { level = 20, questLog = questLog() })
        local quester = world:addClient("Quest Only", { level = 20, questLog = questLog() })
        local dungeoners = {}
        for i, p in ipairs({ { "Heal Er", "healer" }, { "Dps One", "dps" }, { "Dps Two", "dps" },
            { "Dps Three", "dps" } }) do
            dungeoners[i] = world:addClient(p[1], { level = 20 })
        end
        world:advance(12)
        both:slash("/dq")
        both:click("Button", "Quests")
        both:click("CheckButton", "Tank")
        assert.is_true(both.ns.QueueWindow.isShown())
        both:click("Button", "FIND GROUP")
        assert.is_true(both.ns.QueueWindow.isShown())
        quester:slash("/dq")
        quester:click("Button", "Quests")
        quester:click("CheckButton", "DPS")
        quester:click("CheckButton", "Hogger")
        quester:click("Button", "FIND GROUP")
        world:advance(2)
        assert.is_not_nil(quester.ns.questEngine.queue:get("Both Queues"))
        both:slash("/dq join tank dm")
        for i, p in ipairs({ "healer", "dps", "dps", "dps" }) do
            dungeoners[i]:slash("/dq join " .. p .. " dm")
        end
        world:advance(15)
        assert.is_true(both:proposalShown())
        assert.is_not_nil(both:findText("^The Deadmines$"))
        assert.is_false(both.ns.Window.isShown())
        assert.is_true(both.ns.questEngine.held)
        assert.is_nil(quester.ns.questEngine.queue:get("Both Queues"))
        both:acceptPopup()
        for _, client in ipairs(dungeoners) do
            client:acceptPopup()
        end
        world:advance(5)
        assert.is_nil(both.ns.questEngine.myEntry)
        assert.is_true(both:said("A dungeon group formed, so you left the questing queue"))
    end)
end)

describe("questing with a party", function()
    it("lets the party leader queue the party, which leads the group", function()
        local world = World.new()
        local leader = world:addClient("Lead Player", { level = 20, questLog = questLog() })
        local solo = world:addClient("Solo Player", { level = 20, questLog = questLog() })
        world:advance(12)
        leader.party, leader.isLeader = { "Pal Player" }, true
        leader.roles["Pal Player"] = "HEALER"
        leader.ns.charDb.questCompose = { closed = { [4] = true, [5] = true } }
        for _, client in ipairs({ leader, solo }) do
            client:slash("/dq")
            client:click("Button", "Quests")
            client:click("CheckButton", client == leader and "Tank" or "DPS")
            assert.is_nil(client:findText("^Playstyle$"))
            client:click("Button", client == leader and "CREATE GROUP" or "FIND GROUP")
        end
        assert.are.equal(2, #leader.ns.questEngine.myEntry.members)
        assert.are.same({ "176-3" }, leader.ns.QuestQueue.keysFor({ "304-2", "176-3" }, 2))
        world:advance(15)
        assert.is_true(leader:proposalShown())
        leader:acceptPopup()
        solo:acceptPopup()
        world:advance(5)
        assert.are.same({ "Solo Player" }, leader.invites)
    end)

    it("opens as many places as the quests suggest; the leader adds or closes more, the size goes out in the keys",
        function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20, questLog = questLog() })
        world:advance(12)
        client.ns.charDb.wantsLeadQuests = true
        client:slash("/dq")
        client:click("Button", "Quests")
        client:click("CheckButton", "DPS")
        local QuestCompose = client.ns.QuestCompose
        assert.is_not_nil(client:findText("^Your party$"))
        assert.is_not_nil(client:findText("^4 players  ·  Your quests suggest 3%-4 players$"))
        assert.is_not_nil(client:findText("^Add a place$"))
        QuestCompose.setClasses(5, {})
        client.ns.Window.refresh()
        assert.is_not_nil(client:findText("^5 players  ·  Your quests suggest 3%-4 players$"))
        QuestCompose.setClosed(5, true)
        QuestCompose.setClosed(4, true)
        assert.is_false(QuestCompose.setClosed(1, true))
        client.ns.Window.refresh()
        assert.is_not_nil(client:findText("^3 players  ·  Your quests suggest 3%-4 players$"))
        client:click("Button", "CREATE GROUP")
        local keys = client.ns.questEngine.myEntry.dungeons
        table.sort(keys)
        assert.are.same({ "176-3", "300-3" }, keys)
    end)

    it("steps out of a proposal made for the old party when someone leaves", function()
        local world = World.new()
        local leader = world:addClient("Lead Player", { level = 20, questLog = questLog() })
        local solo = world:addClient("Solo Player", { level = 20, questLog = questLog() })
        world:advance(12)
        leader.party, leader.isLeader = { "Pal Player" }, true
        leader.roles["Pal Player"] = "HEALER"
        leader.ns.charDb.questCompose = { closed = { [4] = true, [5] = true } }
        for _, client in ipairs({ leader, solo }) do
            client:slash("/dq")
            client:click("Button", "Quests")
            client:click("CheckButton", client == leader and "Tank" or "DPS")
            client:click("Button", client == leader and "CREATE GROUP" or "FIND GROUP")
        end
        world:advance(15)
        assert.is_true(leader:proposalShown())
        leader:leaves("Pal Player")
        world:advance(1)
        assert.is_false(leader:proposalShown())
        assert.are.equal(1, #leader.ns.questEngine.myEntry.members)
        world:advance(5)
        assert.are.same({}, leader.invites)
    end)

    it("leaves the questing queue when the party changes", function()
        local world = World.new()
        local leader = world:addClient("Lead Player", { level = 20, questLog = questLog() })
        world:advance(12)
        leader.party, leader.isLeader = { "Pal Player" }, true
        leader:slash("/dq")
        leader:click("Button", "Quests")
        leader:click("CheckButton", "Tank")
        leader:click("Button", "CREATE GROUP")
        assert.is_not_nil(leader.ns.questEngine.myEntry)
        leader.party = { "Pal Player", "Stranger Player" }
        leader:fire("GROUP_ROSTER_UPDATE")
        assert.is_nil(leader.ns.questEngine.myEntry)
        assert.is_true(leader:said("Your party changed, so you left the questing queue"))
    end)
end)

describe("the questing queue after a /reload", function()
    it("keeps the place", function()
        local world = World.new()
        local client = questers(world, { "Solo Player" })[1]
        local joinedAt = client.ns.questEngine.myEntry.joinedAt
        world:advance(150)
        local saved = client:logout()
        local again = world:addClient("Solo Player", { level = 20, questLog = questLog(), saved = saved })
        world:advance(12)
        assert.are.equal(joinedAt, again.ns.questEngine.myEntry.joinedAt)
        assert.is_true(again:said("Back in the questing queue; your place was kept"))
    end)

    it("keeps looking when a player invited before the reload joins after it", function()
        local world = World.new()
        world:list("Zone Dps", "D", 9001, 20, 300)
        local client = world:addClient("Solo Player", { level = 20, questLog = questLog() })
        world:advance(12)
        client:slash("/dq")
        client:click("CheckButton", "DPS")
        client:click("Button", "Quests")
        client:click("CheckButton", "The Big Four")
        client:click("Button", "FIND GROUP")
        world:advance(3)
        for _ = 1, 2 do
            client:press("A")
            world:advance(11)
        end
        assert.are.same({ "Zone Dps" }, client.invites)
        local again = world:addClient("Solo Player", { level = 20, questLog = questLog(), saved = client:logout() })
        world:advance(12)
        assert.are.equal("D", again.ns.questEngine.myEntry.reserved)
        again:joins("Zone Dps")
        world:advance(1)
        assert.is_true(again.ns.QuestQueue.isQueued())
        assert.is_false(again:said("Your party changed, so you left the questing queue"))
    end)

    it("keeps the place over a second /reload before the channel is back", function()
        local world = World.new()
        local client = questers(world, { "Solo Player" })[1]
        local joinedAt = client.ns.questEngine.myEntry.joinedAt
        world:advance(30)
        local first = world:addClient("Solo Player", { level = 20, questLog = questLog(), saved = client:logout() })
        world:advance(2)
        assert.is_nil(first.ns.questEngine)
        local second = world:addClient("Solo Player", { level = 20, questLog = questLog(), saved = first:logout() })
        world:advance(12)
        assert.are.equal(joinedAt, second.ns.questEngine.myEntry.joinedAt)
    end)
end)

describe("a questing group's proposal", function()
    it("keeps the group for members who join the leader's party before the leader's Yes arrives", function()
        local world = World.new()
        local clients = questers(world, { "Aaa Player", "Bbb Player", "Ccc Player" }, { "Tank", "Healer", "DPS" })
        world:advance(15)
        local engine = clients[1].ns.questEngine
        local leaderName = engine.proposals[engine.myProposalKey].leader
        local leader
        for _, client in ipairs(clients) do
            if client.name == leaderName then
                leader = client
            else
                client:acceptPopup()
            end
        end
        world:advance(1)
        leader.lockdown = true
        leader:acceptPopup()
        world:advance(2)
        for _, client in ipairs(clients) do
            for _, text in ipairs(client.sent) do
                assert.is_nil(text:find("^q1|A|.*|N$"), client.name)
            end
        end
        leader.lockdown = false
        world:advance(10)
        for _, client in ipairs(clients) do
            assert.is_nil(client.ns.questEngine.myEntry, client.name)
        end
    end)
end)

describe("a formed questing group", function()
    local function formed(before)
        local world = World.new()
        local clients = questers(world, { "Aaa Player", "Bbb Player", "Ccc Player" }, { "Tank", "Healer", "DPS" })
        if before then
            before(clients)
        end
        world:advance(15)
        for _, client in ipairs(clients) do
            client:acceptPopup()
        end
        world:advance(5)
        for _, client in ipairs(clients) do
            client.party = {}
            for _, other in ipairs(clients) do
                if other ~= client then
                    client.party[#client.party + 1] = other.name
                end
            end
        end
        clients[1].isLeader = true
        return world, clients
    end

    it("shows a member the group panel on the Quests tab, as it does the leader", function()
        local world, clients = formed()
        for _, client in ipairs(clients) do
            client:fire("GROUP_ROSTER_UPDATE")
            client:fire("QUEST_LOG_UPDATE")
        end
        world:advance(3)
        local member = clients[2]
        assert.are.equal("member", member.ns.Party.state())
        assert.is_true(member.ns.QuestGroup.isQuesting())
        member.ns.Window.show()
        member.ns.Window.refresh()
        assert.is_not_nil(member:findText("^Your group$"))
        assert.is_nil(member:findText("^Your party leader looks for questing groups%.$"))
    end)

    it("shares its quest once with a member who lacks it, from the first by name who has it", function()
        local world, clients = formed(function(list)
            local a, b, c = list[1], list[2], list[3]
            for _, client in ipairs(list) do
                for _, other in ipairs({ a, c }) do
                    if other ~= client then
                        client.unitQuests[other.name] = { [176] = true }
                    end
                end
            end
            b.questLog = {}
            b:fire("QUEST_LOG_UPDATE")
        end)
        local a, b, c = clients[1], clients[2], clients[3]
        for _ = 1, 2 do
            for _, client in ipairs(clients) do
                client:fire("GROUP_ROSTER_UPDATE")
            end
            world:advance(4)
        end
        assert.are.same({ 176 }, a.pushed)
        assert.are.same({}, b.pushed)
        assert.are.same({}, c.pushed)
    end)

    it("leaves the share to the first holder by name also when WoW can't see that holder on the quest", function()
        local world, clients = formed(function(list)
            local a, b, c = list[1], list[2], list[3]
            a.unitQuests[c.name] = { [176] = true }
            b.unitQuests[a.name] = { [176] = true }
            b.unitQuests[c.name] = { [176] = true }
            b.questLog = {}
            b:fire("QUEST_LOG_UPDATE")
        end)
        local a, c = clients[1], clients[3]
        for _ = 1, 2 do
            for _, client in ipairs(clients) do
                client:fire("GROUP_ROSTER_UPDATE")
            end
            world:advance(4)
        end
        assert.are.same({ 176 }, a.pushed)
        assert.are.same({}, c.pushed)
    end)

    it("shares nothing when everyone has the quest, also one WoW can't see on it", function()
        local world, clients = formed(function(list)
            for _, client in ipairs(list) do
                for _, other in ipairs(list) do
                    if other ~= list[3] then
                        client.unitQuests[other.name] = { [176] = true }
                    end
                end
            end
        end)
        for _, client in ipairs(clients) do
            client:fire("GROUP_ROSTER_UPDATE")
        end
        world:advance(10)
        for _, client in ipairs(clients) do
            assert.are.same({}, client.pushed, client.name)
        end
    end)

    it("shares when a holder without Forever Groups sorts first by name", function()
        local world = World.new()
        local c = world:addClient("Ccc Player", { level = 20, questLog = questLog() })
        world:advance(12)
        c.party = { "Bbb Player", "Aaa Outsider" }
        c.isLeader = true
        c.unitQuests["Aaa Outsider"] = { [176] = true }
        c:fire("GROUP_ROSTER_UPDATE")
        world:advance(1)
        assert.is_true(c.ns.QuestShare.shareForGroup(176))
        assert.are.same({ 176 }, c.pushed)
    end)

    it("shares nothing before the own name is known", function()
        local _, clients = formed()
        local a = clients[1]
        a.ns.selfName = nil
        assert.is_false(a.ns.QuestShare.shareForGroup(176))
    end)

    it("shares nothing when everyone has the quest", function()
        local world, clients = formed(function(list)
            for _, client in ipairs(list) do
                for _, other in ipairs(list) do
                    client.unitQuests[other.name] = { [176] = true }
                end
            end
        end)
        for _, client in ipairs(clients) do
            client:fire("GROUP_ROSTER_UPDATE")
        end
        world:advance(4)
        for _, client in ipairs(clients) do
            assert.are.same({}, client.pushed, client.name)
        end
    end)

    it("shows everyone's progress in its own window", function()
        local world, clients = formed()
        local a, b = clients[1], clients[2]
        a.questLog[2][6] = { { numFulfilled = 1, numRequired = 1 } }
        a.questLog[2][7] = true
        b.questLog[2][6] = { { numFulfilled = 0, numRequired = 1 } }
        for _, client in ipairs(clients) do
            client:fire("GROUP_ROSTER_UPDATE")
            client:fire("QUEST_LOG_UPDATE")
        end
        world:advance(3)
        assert.is_true(a.ns.ProgressWindow.isShown())
        local rows = a.ns.QuestGroup.rows()
        assert.are.equal("Hogger", rows[1].title)
        local lines = {}
        for _, line in ipairs(rows[1].lines) do
            lines[line.name] = line.text
        end
        assert.are.same({ You = "ready to turn in", ["Bbb Player"] = "0/1", ["Ccc Player"] = "started" }, lines)
        assert.is_nil(a:findText("^READY TO TURN IN$"))
        local quests = a:findText("^QUESTS$").parent
        quests.scripts.OnClick(quests)
        assert.is_not_nil(a:findText("^READY TO TURN IN$"))
        local panel = a.ns.WindowParts.ui.groupPanel
        assert.are.equal("Hogger", panel.dungeon:GetText())
        assert.is_not_nil(a:findText("^Your group$"))
        assert.is_not_nil(a:findText("^0 of 1 done$"))
        assert.is_not_nil(a:findText("^Has the quest$"))
        assert.are.equal("3 of 3", panel.count.text.text)
        assert.is_nil(a:find("Button", "Dungeons", a:frame("ForeverGroupsFrame")))

        assert.is_truthy(a.ns.Status.current().text:find("^Questing: Hogger"))
        a:slash("/fg progress")
        assert.is_false(a.ns.ProgressWindow.isShown())
        assert.is_nil(a:findText("^READY TO TURN IN$"))
        assert.is_false(a.ns.db.progressExpanded)
        a:slash("/fg progress")
        assert.is_not_nil(a:findText("^READY TO TURN IN$"))
    end)

    it("names in the window who lacks the group's quest, with Share quest", function()
        local world, clients = formed(function(list)
            for _, client in ipairs(list) do
                client.ns.db.noAutoShareQuests = true
            end
            list[2].questLog = {}
            list[2]:fire("QUEST_LOG_UPDATE")
        end)
        local a = clients[1]
        for _, client in ipairs(clients) do
            client:fire("GROUP_ROSTER_UPDATE")
            client:fire("QUEST_LOG_UPDATE")
        end
        world:advance(3)
        a.ns.Window.refresh()
        assert.is_not_nil(a:findText("^Needs the quest$"))
        assert.is_not_nil(a:findText("^Bbb Player lacks the quest%.$"))
        assert.is_not_nil(a:find("Button", "Share quest"))
    end)

    it("does not ask when a shared quest is abandoned", function()
        local world, clients = formed()
        local a = clients[1]
        a:fire("QUEST_LOG_UPDATE")
        world:advance(1)
        table.remove(a.questLog, 2)
        a:fire("QUEST_LOG_UPDATE")
        world:advance(1)
        assert.are.equal(0, #a.popups)
    end)

    it("asks to leave the group once the shared quests are turned in", function()
        local world, clients = formed()
        local a = clients[1]
        a:fire("QUEST_LOG_UPDATE")
        world:advance(1)
        table.remove(a.questLog, 2)
        a.completedQuests = { [176] = true }
        a:fire("QUEST_LOG_UPDATE")
        world:advance(1)
        assert.are.equal("DUNGEONQUEUE_QUESTS_DONE", a.popups[#a.popups])
        local asked = #a.popups
        a:fire("QUEST_LOG_UPDATE")
        assert.are.equal(asked, #a.popups)
        assert.are.equal("Your shared quests are done. Leave the group?",
            a.env.StaticPopupDialogs.DUNGEONQUEUE_QUESTS_DONE.text)
        a:acceptStaticPopup()
        assert.is_true(a.leftParty)
        assert.is_false(a.ns.ProgressWindow.isShown())
    end)

    it("asks once the group's own quest is done, though members share other quests too", function()
        local world, clients = formed()
        for _, client in ipairs(clients) do
            client:fire("GROUP_ROSTER_UPDATE")
            client:fire("QUEST_LOG_UPDATE")
        end
        world:advance(3)
        local a = clients[1]
        assert.is_true(#a.ns.QuestGroup.current().quests > 1)
        a.ns.Window.show()
        assert.is_true(a.ns.Window.isShown())
        assert.are.equal("quests", a.ns.WindowParts.currentTab())
        table.remove(a.questLog, 2)
        a.completedQuests = { [176] = true }
        a:fire("QUEST_LOG_UPDATE")
        world:advance(1)
        assert.are.equal("DUNGEONQUEUE_QUESTS_DONE", a.popups[#a.popups])
    end)
end)

describe("the quick tracker of a questing group", function()
    it("closed in one questing group, shows again for the next", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20, questLog = questLog() })
        world:advance(12)
        client.ns.QuestGroup.start({ dungeon = "176-3" })
        world:advance(1)
        assert.is_true(client.ns.ProgressWindow.isShown())
        client.ns.ProgressWindow.close()
        assert.is_false(client.ns.ProgressWindow.isShown())
        world:advance(400)
        client.ns.QuestGroup.start({ dungeon = "300-4" })
        world:advance(1)
        assert.is_true(client.ns.ProgressWindow.isShown())
    end)
end)

describe("quest progress in a dungeon group", function()
    it("shows the dungeon quests of everyone with the addon, without asking to leave", function()
        local world = World.new()
        local leader = world:addClient("Tanky Mctank", { level = 20, questLog = {
            { "The Deadmines", true },
            { "Red Silk Bandanas", false, 101, nil, nil, { { numFulfilled = 4, numRequired = 10 } } },
            { "Oh Brother...", false, 102 },
        } })
        local heal = world:addClient("Heally Mcheal", { level = 20, questLog = {
            { "The Deadmines", true },
            { "Red Silk Bandanas", false, 101, nil, nil, { { numFulfilled = 10, numRequired = 10 } }, true },
        } })
        world:advance(12)
        leader.party, leader.isLeader = { "Heally Mcheal", "No Addon" }, true
        heal.party = { "Tanky Mctank", "No Addon" }
        leader.ns.GroupView.track("5")
        heal.ns.GroupView.track("5")
        leader:fire("GROUP_ROSTER_UPDATE")
        heal:fire("GROUP_ROSTER_UPDATE")
        world:advance(3)
        assert.is_true(leader.ns.ProgressWindow.isShown())
        local rows = {}
        local list, without = leader.ns.QuestGroup.rows()
        assert.are.same({ "No Addon" }, without)
        for _, row in ipairs(list) do
            local lines = {}
            for _, line in ipairs(row.lines) do
                lines[line.name] = line.text
            end
            rows[row.title] = lines
        end
        assert.are.same({
            ["Red Silk Bandanas"] = { You = "4/10", ["Heally Mcheal"] = "ready to turn in" },
            ["Oh Brother..."] = { You = "started", ["Heally Mcheal"] = "-" },
        }, rows)
        assert.is_nil(leader:findText("use Forever Groups, so their progress isn't shown"))
        leader:slash("/dq")
        assert.is_nil(leader:findText("^Questing group:"))
        leader:fire("QUEST_LOG_UPDATE")
        table.remove(leader.questLog, 3)
        table.remove(leader.questLog, 2)
        leader:fire("QUEST_LOG_UPDATE")
        world:advance(1)
        assert.are.equal(0, #leader.popups)
    end)
end)

describe("the questing queue and WoW's Group Finder", function()
    local ELWYNN, WESTFALL = 9001, 9002

    local function queued(world)
        local client = world:addClient("Solo Quester", { level = 20, questLog = {
            { "Elwynn Forest", true }, { "Hogger", false, 176, GROUP },
            { "Westfall", true }, { "The Big Four", false, 300, nil, 4 },
        } })
        world:advance(30)
        client:slash("/dq")
        client:click("Button", "Quests")
        client:click("CheckButton", "DPS")
        client:click("Button", "FIND GROUP")
        world:advance(1)
        return client
    end

    local function whispered(client, pattern)
        local names = {}
        for _, w in ipairs(client.whispers) do
            if w.text:find(pattern) then
                names[#names + 1] = w.target
            end
        end
        table.sort(names)
        return names
    end

    it("invites players listed in the quest's zone, with a whisper that says what for", function()
        local world = World.new()
        world:list("Zone Tank", "T", ELWYNN, 20, 300)
        world:list("Zone Dps", "D", ELWYNN, 20, 200)
        world:list("Late Dps", "D", ELWYNN, 20, 100)
        world:list("Other Zone", "D", WESTFALL, 20, 400)
        world:list("Dungeon Dps", "D", 799, 20, 500)
        local client = queued(world)
        assert.are.same({ "Zone Dps", "Zone Tank" }, whispered(client, "^%[Forever Groups%] Inviting you for "
            .. "|cffffff00|Hquest:176:20|h%[Hogger%]|h|r %(elite, Elwynn Forest, group of 3%)%. "
            .. "I can share the quest%.$"))
        local invites = { unpack(client.invites) }
        table.sort(invites)
        assert.are.same({ "Zone Dps", "Zone Tank" }, invites)
        assert.are.same({ "176-3" }, client.ns.questEngine.myEntry.dungeons)
        assert.are.equal("TD", client.ns.questEngine.myEntry.reserved)

        client.party, client.isLeader = { "Zone Tank" }, true
        client:fire("GROUP_ROSTER_UPDATE")
        assert.are.equal(2, #client.ns.questEngine.myEntry.members)
        assert.are.equal("D", client.ns.questEngine.myEntry.reserved)
        client.party = { "Zone Tank", "Zone Dps" }
        client:fire("GROUP_ROSTER_UPDATE")
        assert.is_nil(client.ns.questEngine.myEntry)
        assert.is_true(client:said("Your group for Hogger is complete"))
        assert.is_true(client.ns.ProgressWindow.isShown())
    end)

    it("queues an invited player's level once WoW knows it, not the 0 from when they joined", function()
        local world = World.new()
        world:list("Zone Tank", "T", ELWYNN, 20, 300)
        world:list("Zone Dps", "D", ELWYNN, 20, 200)
        local client = queued(world)
        client.party, client.isLeader, client.partyLevels = { "Zone Tank" }, true, { ["Zone Tank"] = 0 }
        client:fire("GROUP_ROSTER_UPDATE")
        assert.are.equal(0, client.ns.questEngine.myEntry.members[2].level)
        client.partyLevels["Zone Tank"] = 12
        client:fire("GROUP_ROSTER_UPDATE")
        local entry = client.ns.questEngine.myEntry
        assert.are.equal(12, entry.members[2].level)
        assert.are.equal("T", entry.members[2].roles)
        assert.are.equal("D", entry.reserved)
    end)

    local function queuedAt(world, level, questLevel)
        local client = world:addClient("Solo Quester", { level = level, questLog = {
            { "Elwynn Forest", true }, { "Hogger", false, 176, GROUP, level = questLevel },
        } })
        world:advance(30)
        client:slash("/dq")
        client:click("Button", "Quests")
        client:click("CheckButton", "DPS")
        client:click("Button", "FIND GROUP")
        world:advance(1)
        return client
    end

    it("invites only players within 3 levels of the quest, and logs who it left out", function()
        local world = World.new()
        world:list("Low Hunter", "D", ELWYNN, 12, 500)
        world:list("Peer Dps", "D", ELWYNN, 30, 400)
        world:list("Zone Tank", "T", ELWYNN, 24, 300)
        world:list("Zone Dps", "D", ELWYNN, 21, 200)
        local client = queuedAt(world, 30, 24)
        local invites = { unpack(client.invites) }
        table.sort(invites)
        assert.are.same({ "Zone Dps", "Zone Tank" }, invites)
        assert.is_true(client:logged(
            "quest finder: left out for Hogger, level outside 21%-27: Low Hunter 12, Peer Dps 30"))
    end)

    it("invites no Group Finder players for a quest nobody in the party has", function()
        local world = World.new()
        world:list("Zone Tank", "T", ELWYNN, 11, 300)
        world:list("Zone Dps", "D", ELWYNN, 11, 200)
        local client = world:addClient("Solo Quester", { level = 11, questLog = {
            { "Elwynn Forest", true }, { "Princess Must Die!", false, 88 },
        } })
        client.mapInfo[1429] = { name = "Elwynn Forest" }
        world:advance(30)
        client:slash("/dq")
        client:click("Button", "Quests")
        client:click("CheckButton", 'WANTED: "Hogger"')
        client:click("CheckButton", "DPS")
        client:click("Button", "FIND GROUP")
        world:advance(1)
        assert.are.same({}, client.invites)
        assert.is_true(client:logged("no Group Finder invites for 176%-3"))
    end)

    it("invites only the classes a leader chose for the open places", function()
        local world = World.new()
        world:list("Zone Mage", "D", ELWYNN, 24, 500)
        world.listings[#world.listings].class = "MAGE"
        world:list("Zone Priest", "H", ELWYNN, 24, 300)
        world.listings[#world.listings].class = "PRIEST"
        local client = world:addClient("Solo Quester", { level = 24, questLog = {
            { "Elwynn Forest", true }, { "Hogger", false, 176, GROUP, level = 24 },
        } })
        world:advance(30)
        client.ns.charDb.wantsLeadQuests = true
        client.ns.charDb.questCompose = { masks = { [2] = client.ns.Compose.maskOf({ "PRIEST" }) },
            closed = { [3] = true, [4] = true, [5] = true } }
        client:slash("/dq")
        client:click("Button", "Quests")
        client:click("CheckButton", "DPS")
        client:click("Button", "CREATE GROUP")
        world:advance(1)
        assert.are.same({ "Zone Priest" }, client.invites)
        assert.is_true(client:logged("not a class you chose for Hogger: Zone Mage MAGE"))
    end)

    it("fills two places with wishes from the same Group Finder results", function()
        local world = World.new()
        world:list("Zone Mage", "D", ELWYNN, 24, 500)
        world.listings[#world.listings].class = "MAGE"
        world:list("Zone Priest", "H", ELWYNN, 24, 300)
        world.listings[#world.listings].class = "PRIEST"
        local client = world:addClient("Solo Quester", { level = 24, questLog = {
            { "Elwynn Forest", true }, { "Hogger", false, 176, GROUP, level = 24 },
        } })
        world:advance(30)
        local Compose = client.ns.Compose
        client.ns.charDb.wantsLeadQuests = true
        client.ns.charDb.questCompose = { masks = { [2] = Compose.maskOf({ "MAGE" }),
            [3] = Compose.maskOf({ "PRIEST" }) }, closed = { [4] = true, [5] = true } }
        client:slash("/dq")
        client:click("Button", "Quests")
        client:click("CheckButton", "DPS")
        client:click("Button", "CREATE GROUP")
        world:advance(1)
        assert.are.same({ "Zone Mage", "Zone Priest" }, client.invites)
        assert.is_false(client:logged("not a class you chose"))
    end)

    it("invites a player who whispers only when the leader's class wishes take their class", function()
        local world = World.new()
        local client = world:addClient("Solo Quester", { level = 20, questLog = {
            { "Elwynn Forest", true }, { "Hogger", false, 176, GROUP },
        } })
        world:advance(30)
        client.ns.charDb.wantsLeadQuests = true
        client.ns.charDb.questCompose = { masks = { [2] = client.ns.Compose.maskOf({ "PRIEST" }) },
            closed = { [3] = true, [4] = true, [5] = true } }
        client:slash("/dq")
        client:click("Button", "Quests")
        client:click("CheckButton", "DPS")
        client:click("Button", "CREATE GROUP")
        world:advance(2)
        client:press("W")
        assert.is_true(client.listed)
        client:whisperFrom("Whisper Tank", "tank lf group", "WARRIOR")
        world:advance(1)
        assert.are.same({}, client.invites)
        client:whisperFrom("Whisper Priest", "heal lf group", "PRIEST")
        world:advance(1)
        assert.are.same({ "Whisper Priest" }, client.invites)
    end)

    it("follows the player's own level limit over the quest's level", function()
        local world = World.new()
        world:list("Low Hunter", "D", ELWYNN, 12, 500)
        world:list("Zone Tank", "T", ELWYNN, 24, 300)
        local client = world:addClient("Solo Quester", { level = 24, questLog = {
            { "Elwynn Forest", true }, { "Hogger", false, 176, GROUP, level = 24 },
        } })
        world:advance(30)
        client.ns.charDb.wantsLeadQuests = true
        client.ns.charDb.levelsOn = true
        client.ns.charDb.levelLimit = { min = 10, max = 14 }
        client:slash("/dq")
        client:click("Button", "Quests")
        client:click("CheckButton", "DPS")
        client:click("Button", "CREATE GROUP")
        world:advance(1)
        assert.are.same({ "Low Hunter" }, client.invites)
    end)

    it("takes the player's own level when the quest's is unknown", function()
        local world = World.new()
        world:list("Low Hunter", "D", ELWYNN, 12, 500)
        world:list("Zone Tank", "T", ELWYNN, 30, 300)
        world:list("Zone Dps", "D", ELWYNN, 27, 200)
        local client = queuedAt(world, 30, nil)
        local invites = { unpack(client.invites) }
        table.sort(invites)
        assert.are.same({ "Zone Dps", "Zone Tank" }, invites)
    end)

    it("joining, asks only a group whose leader is near the quest's level", function()
        local world = World.new()
        local low = world:listGroup("Low Group", ELWYNN, { T = 1, H = 1, D = 1 }, 300)
        world.listings[low].level = 12
        local near = world:listGroup("Near Group", ELWYNN, { T = 1, H = 1, D = 1 }, 200)
        world.listings[near].level = 24
        local client = world:addClient("Solo Player", { level = 24, questLog = {
            { "Elwynn Forest", true }, { "Hogger", false, 176, GROUP, level = 24 },
        } })
        world:advance(12)
        client:slash("/dq")
        client:click("CheckButton", "DPS")
        client:click("Button", "Quests")
        client:click("Button", "FIND GROUP")
        world:advance(3)
        local asked = {}
        for _, w in ipairs(client.whispers) do
            asked[#asked + 1] = w.target
        end
        assert.are.same({ "Near Group" }, asked)
        assert.is_true(client:logged("left out for Hogger, level outside 21%-27: Low Group 12"))
    end)

    it("shows who it waits for, and fills a declined place at once", function()
        local world = World.new()
        world:list("Zone Tank", "T", ELWYNN, 20, 300)
        world:list("Zone Dps", "D", ELWYNN, 20, 200)
        world:list("Spare Dps", "D", ELWYNN, 20, 100)
        local client = queued(world)
        world:advance(4)
        assert.is_not_nil(client:findText("^Hogger  ·  waiting for Zone Dps, Zone Tank to accept %(0:04 of 1:00%)$"))
        client:system("Zone Dps declines your group invitation.")
        assert.is_true(client:logged("Zone Dps can't join; inviting someone else%."))
        assert.are.same({ "Zone Tank", "Zone Dps", "Spare Dps" }, client.invites)
        assert.are.equal("TD", client.ns.questEngine.myEntry.reserved)
        client.party, client.isLeader = { "Zone Tank" }, true
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(1)
        assert.is_not_nil(client:findText("waiting for Spare Dps to accept %(0:0%d of 1:00%)"))
    end)

    it("fills a place freed after 60 s without an answer on the next search, not the one who let it lapse", function()
        local world = World.new()
        world:list("Zone Tank", "T", ELWYNN, 20, 300)
        world:list("Zone Dps", "D", ELWYNN, 20, 200)
        local client = queued(world)
        client.party, client.isLeader = { "Zone Tank" }, true
        client:fire("GROUP_ROSTER_UPDATE")
        world:list("Late Dps", "D", ELWYNN, 20, 10)
        world:advance(61)
        assert.are.equal("", client.ns.questEngine.myEntry.reserved)
        assert.is_true(client:logged("Zone Dps can't join; inviting someone else%."))
        for _ = 1, 2 do
            client:press("W")
            world:advance(3)
        end
        assert.are.same({ "Zone Tank", "Zone Dps", "Late Dps" }, client.invites)
        assert.are.equal("D", client.ns.questEngine.myEntry.reserved)
    end)

    it("frees an unanswered place after 62 s also when WoW says nothing", function()
        local world = World.new()
        world:list("Zone Tank", "T", ELWYNN, 20, 300)
        world:list("Zone Dps", "D", ELWYNN, 20, 200)
        local client = world:addClient("Solo Quester", { level = 20, questLog = {
            { "Elwynn Forest", true }, { "Hogger", false, 176, GROUP },
        } })
        client.inviteLifetime = 1000
        world:advance(30)
        client:slash("/dq")
        client:click("Button", "Quests")
        client:click("CheckButton", "DPS")
        client:click("Button", "FIND GROUP")
        world:advance(1)
        client.party, client.isLeader = { "Zone Tank" }, true
        client:fire("GROUP_ROSTER_UPDATE")
        world:list("Late Dps", "D", ELWYNN, 20, 10)
        world:advance(63)
        assert.is_true(client:logged("Zone Dps did not answer the invite; inviting someone else%."))
        assert.are.equal("", client.ns.questEngine.myEntry.reserved)
        for _ = 1, 2 do
            client:press("W")
            world:advance(3)
        end
        assert.are.same({ "Zone Tank", "Zone Dps", "Late Dps" }, client.invites)
    end)

    it("fills a place still open while an invite is out", function()
        local world = World.new()
        world:list("Zone Tank", "T", ELWYNN, 20, 300)
        local client = queued(world)
        assert.are.same({ "Zone Tank" }, client.invites)
        world:list("New Dps", "D", ELWYNN, 20, 10)
        world:advance(21)
        for _ = 1, 2 do
            client:press("W")
            world:advance(3)
        end
        assert.are.same({ "Zone Tank", "New Dps" }, client.invites)
        assert.are.equal("TD", client.ns.questEngine.myEntry.reserved)
    end)

    it("keeps an invited player's place until the invite expires", function()
        local world = World.new()
        world:list("Zone Tank", "T", ELWYNN, 20, 300)
        world:list("Zone Dps", "D", ELWYNN, 20, 200)
        local client = queued(world)
        assert.are.equal("TD", client.ns.questEngine.myEntry.reserved)
        world:advance(45)
        assert.are.equal("TD", client.ns.questEngine.myEntry.reserved)
        world:advance(20)
        assert.are.equal("", client.ns.questEngine.myEntry.reserved)
    end)

    it("fills a group of five from the Group Finder: out of the queue while the invites fill it", function()
        local world = World.new()
        for i, name in ipairs({ "Zone One", "Zone Two", "Zone Three", "Zone Four" }) do
            world:list(name, "D", ELWYNN, 20, 400 - i)
        end
        local client = world:addClient("Solo Quester", { level = 20, questLog = {
            { "Elwynn Forest", true }, { "The Big Five", false, 301, nil, 5 },
        } })
        world:advance(30)
        client:slash("/dq")
        client:click("Button", "Quests")
        client:click("CheckButton", "DPS")
        client:click("Button", "FIND GROUP")
        world:advance(1)
        assert.are.equal(4, #client.invites)
        assert.is_nil(client.ns.questEngine.myEntry)
        assert.is_true(client.ns.QuestQueue.entry().parked)
        local joinedAt = client.ns.QuestQueue.entry().joinedAt
        client.isLeader = true
        for i = 1, 3 do
            client.party[i] = client.invites[i]
            client:fire("GROUP_ROSTER_UPDATE")
            assert.are.equal(i + 1, #client.ns.QuestQueue.entry().members)
        end
        world:advance(63)
        local entry = client.ns.questEngine.myEntry
        assert.are.equal(4, #entry.members)
        assert.are.equal(joinedAt, entry.joinedAt)
        client.party[4] = "Zone Late"
        client:fire("GROUP_ROSTER_UPDATE")
        assert.is_true(client:said("Your party changed, so you left the questing queue"))

        local full = World.new()
        for i, name in ipairs({ "Zone One", "Zone Two", "Zone Three", "Zone Four" }) do
            full:list(name, "D", ELWYNN, 20, 400 - i)
        end
        local leader = full:addClient("Solo Quester", { level = 20, questLog = {
            { "Elwynn Forest", true }, { "The Big Five", false, 301, nil, 5 },
        } })
        full:advance(30)
        leader:slash("/dq")
        leader:click("Button", "Quests")
        leader:click("CheckButton", "DPS")
        leader:click("Button", "FIND GROUP")
        full:advance(1)
        leader.isLeader = true
        for i = 1, 4 do
            leader.party[i] = leader.invites[i]
            leader:fire("GROUP_ROSTER_UPDATE")
        end
        assert.is_true(leader:said("Your group for The Big Five is complete"))
        assert.is_nil(leader.ns.QuestQueue.entry())
    end)

    it("asks the leader of a group in the zone when nobody is listed alone", function()
        local world = World.new()
        world:listGroup("Full Lead", ELWYNN, { T = 0, H = 0, D = 2 }, 300)
        world:listGroup("Group Lead", ELWYNN, { T = 0, H = 1, D = 2 }, 200)
        local client = queued(world)
        assert.are.same({ "Group Lead" }, whispered(client, "could you invite me for .*%[Hogger%].*%?$"))
        assert.are.same({}, client.invites)
    end)

    it("joins the group of an asked leader who invites", function()
        local world = World.new()
        world:listGroup("Group Lead", ELWYNN, { T = 0, H = 1, D = 2 }, 200)
        local client = queued(world)
        assert.are.same({ "Group Lead" }, whispered(client, "could you invite me for .*%[Hogger%].*%?$"))
        client:invitedBy("Group Lead")
        assert.are.equal("Group Lead", client.acceptedFrom)
    end)

    it("does not take an asked leader's answer for someone asking to join", function()
        local world = World.new()
        world:listGroup("Group Lead", ELWYNN, { T = 0, H = 1, D = 2 }, 200)
        local client = queued(world)
        assert.are.same({ "Group Lead" }, whispered(client, "could you invite me for .*%[Hogger%].*%?$"))
        local before = #client.whispers
        client:whisperFrom("Group Lead", "sure, you dps?")
        world:advance(1)
        assert.are.same({}, client.invites)
        assert.are.equal(before + 1, #client.whispers)
        assert.is_truthy(client.whispers[#client.whispers].text:find("^Level 20.-, DPS%."))
    end)

    it("asks one group leader at a time", function()
        local world = World.new()
        world:listGroup("Group Lead", ELWYNN, { T = 0, H = 1, D = 2 }, 200)
        world:listGroup("Other Lead", ELWYNN, { T = 0, H = 1, D = 2 }, 100)
        local client = queued(world)
        world:advance(5)
        assert.are.equal(1, #whispered(client, "could you invite me for .*%[Hogger%].*%?$"))
    end)

    it("asks the next group leader at once when the first whispers no", function()
        local world = World.new()
        world:listGroup("Group Lead", ELWYNN, { T = 0, H = 1, D = 2 }, 200)
        world:listGroup("Other Lead", ELWYNN, { T = 0, H = 1, D = 2 }, 100)
        local client = queued(world)
        local first = whispered(client, "could you invite me for .*%[Hogger%].*%?$")[1]
        client:whisperFrom(first, "nope, sorry")
        world:advance(1)
        assert.are.same({ "Group Lead", "Other Lead" }, whispered(client, "could you invite me for .*%[Hogger%].*%?$"))
    end)

    it("invites an applicant to its questing listing who fits, telling them the quest", function()
        local world = World.new()
        local client = queued(world)
        world:advance(2)
        client:press("W")
        assert.is_true(client.listed)
        client:applicant("Low Apply", "D", 12)
        client:applicant("Fit Apply", "T", 20)
        client:press("W")
        assert.are.same({ "Fit Apply" }, client.applicantInvites)
        assert.are.same({ "Fit Apply" }, whispered(client, "Inviting you for .*%[Hogger%]"))
        assert.are.equal("T", client.ns.questEngine.myEntry.reserved)
        assert.is_true(client:logged("applicant Low Apply not invited for Hogger: level 12 outside 17%-23"))
    end)

    it("leaves applicants alone with inviting Group Finder players turned off", function()
        local world = World.new()
        local client = queued(world)
        client.ns.db.noFill = true
        world:advance(2)
        client:press("W")
        assert.is_true(client.listed)
        client:applicant("Fit Apply", "T", 20)
        client:press("W")
        assert.are.same({}, client.applicantInvites)
        assert.are.same({}, whispered(client, "Inviting you for"))
    end)

    it("welcomes whoever joins in party chat with the quest, once, also after a /reload", function()
        local world = World.new()
        world:list("Zone Tank", "T", ELWYNN, 20, 300)
        local client = queued(world)
        assert.are.same({ "Zone Tank" }, client.invites)
        client.party, client.isLeader = { "Zone Tank" }, true
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(3)
        local function welcomes()
            local count = 0
            for _, w in ipairs(client.whispers) do
                if w.chatType == "PARTY" and w.text:find("^%[Forever Groups%] Welcome! This group is for "
                    .. "|cffffff00|Hquest:176:20|h%[Hogger%]|h|r %(elite, Elwynn Forest, group of 3%)%.") then
                    count = count + 1
                end
            end
            return count
        end
        assert.are.equal(1, welcomes())
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(3)
        assert.are.equal(1, welcomes())
        local log = client.questLog
        client = world:addClient("Solo Quester", { level = 20, saved = client:logout(), questLog = log })
        client.party, client.isLeader = { "Zone Tank" }, true
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(30)
        assert.is_not_nil(client.ns.QuestQueue.entry())
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(3)
        for _, w in ipairs(client.whispers) do
            assert.is_nil(w.text:find("Welcome!", 1, true))
        end
    end)

    it("does not welcome again after a /reload in which WoW reported no group while loading", function()
        local world = World.new()
        world:list("Zone Tank", "T", ELWYNN, 20, 300)
        local client = queued(world)
        client.party, client.isLeader = { "Zone Tank" }, true
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(3)
        local log = client.questLog
        client = world:addClient("Solo Quester", { level = 20, saved = client:logout(), questLog = log,
            loading = true })
        client:fire("GROUP_ROSTER_UPDATE")
        client.party, client.isLeader = { "Zone Tank" }, true
        client:fire("PLAYER_ENTERING_WORLD")
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(30)
        assert.is_not_nil(client.ns.QuestQueue.entry())
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(3)
        for _, w in ipairs(client.whispers) do
            assert.is_nil(w.text:find("Welcome!", 1, true))
        end
    end)

    it("invites players who whisper about the listed group, while their role is still open", function()
        local world = World.new()
        local client = queued(world)
        client:whisperFrom("Early Heal", "heal?")
        assert.are.same({}, client.invites)
        world:advance(2)
        client:press("W")
        assert.is_true(client.listed)
        client:whisperFrom("Whisper Tank", "tank lf group")
        assert.are.same({ "Whisper Tank" }, client.invites)
        assert.are.same({ "Whisper Tank" }, whispered(client, "^%[Forever Groups%] Inviting you for .*%[Hogger%]"))
        assert.are.equal("T", client.ns.questEngine.myEntry.reserved)
        client:whisperFrom("Second Tank", "tank")
        assert.are.same({ "Second Tank" }, whispered(client, "Sorry, we only need Healer, DPS"))
        client:whisperFrom("Some One", "can I join?")
        assert.are.same({ "Some One" }, whispered(client, "Which role do you play"))
        client:whisperFrom("Some One", "heal")
        assert.are.same({ "Whisper Tank", "Some One" }, client.invites)
        client:whisperFrom("Late Dps", "dps")
        assert.are.same({ "Whisper Tank", "Some One" }, client.invites)
    end)

    it("invites a player who whispers the listed quest's link or title, without asking their role", function()
        local world = World.new()
        local client = queued(world)
        world:advance(2)
        client:press("W")
        assert.is_true(client.listed)
        client:whisperFrom("Link Rogue", "are you doing |cffffff00|Hquest:176:11|h[Hogger]|h|r ?", "ROGUE")
        assert.are.same({ "Link Rogue" }, client.invites)
        assert.are.same({}, whispered(client, "Which role do you play"))
        client:whisperFrom("Other Quest", "doing |cffffff00|Hquest:999:11|h[Something Else]|h|r ?")
        assert.are.same({ "Link Rogue" }, client.invites)
        local other = queued(World.new())
        other:press("W")
        other:whisperFrom("Title Mage", "anyone doing the big four?", "MAGE")
        assert.are.same({ "Title Mage" }, other.invites)
    end)

    it("lists the group in its zone on the next key press, unlisted when it leaves", function()
        local world = World.new()
        local client = queued(world)
        world:advance(2)
        client:press("W")
        assert.is_true(client.listed)
        assert.are.same({ ELWYNN }, client.listingArgs[1].activityIDs)
        assert.is_true(client:said("listed in WoW's Group Finder for Hogger %(Elwynn Forest%)"))
        client:click("Button", "STOP SEARCHING")
        world:advance(2)
        client:press("W")
        assert.is_false(client.listed)
    end)

    it("keeps the dungeon results when it searches the zones", function()
        local world = World.new()
        world:list("Dungeon Dps", "D", 799, 20, 500)
        world:list("Zone Tank", "T", ELWYNN, 20, 300)
        local client = world:addClient("Solo Quester", { level = 20, questLog = {
            { "Elwynn Forest", true }, { "Hogger", false, 176, GROUP },
        } })
        world:advance(30)
        client:slash("/dq")
        world:advance(1)
        assert.are.equal(1, #client.ns.LfgList.listings())
        client:click("Button", "Quests")
        client:click("CheckButton", "DPS")
        client:click("Button", "FIND GROUP")
        world:advance(1)
        assert.are.equal(1, #client.ns.LfgList.zoneListings())
        assert.are.equal("Dungeon Dps", client.ns.LfgList.listings()[1].name)
    end)
end)

describe("the window's status", function()
    it("shows the status of the chosen tab above its list", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20, questLog = questLog() })
        world:advance(12)
        client:slash("/dq")
        local W = client.ns.WindowParts
        assert.is_nil(client:findText("^Not in the queue$"))
        assert.is_false(W.ui.statusTitle.shown)
        client:click("Button", "Quests")
        assert.is_nil(client:findText("^Not looking for a questing group$"))
        assert.is_false(W.ui.headerLooking.shown)
        client:click("CheckButton", "DPS")
        assert.is_nil(client:find("Button", "Quests", client:frame("ForeverGroupsFrame")).statusKind)
        client:click("Button", "FIND GROUP")
        assert.is_not_nil(client:findText("^Looking for a questing group 0:00 as DPS$"))
        assert.is_true(W.ui.statusTitle.point[5] > W.ui.questHeader.point[5])
        assert.is_not_nil(client:find("Button", "Dungeons", client:frame("ForeverGroupsFrame")))
        world:advance(65)
        client:click("Button", "Dungeons")
        assert.are.equal("queued", client:find("Button", "Quests", client:frame("ForeverGroupsFrame")).statusKind)
        assert.is_not_nil(client:findText("^1:05$"))
        assert.is_nil(client:find("Button", "Dungeons", client:frame("ForeverGroupsFrame")).statusKind)
        assert.is_false(W.ui.statusTitle.shown)
        assert.is_nil(client:findText("^Looking for a questing group 0:00 as DPS$"))
        assert.are.equal("connected", client.ns.WindowParts.ui.connectionBar.info.state)
        assert.is_truthy(client.ns.WindowParts.ui.connectionBar.label.text:find("^%d+ looking$"))
    end)
end)

describe("a player who logs in while others look for a questing group", function()
    it("sees them within seconds, not at their next heartbeat", function()
        local world = World.new()
        local waiting = questers(world, { "Aaa Player" })[1]
        world:advance(2)
        assert.is_not_nil(waiting.ns.questEngine.myEntry)
        local newcomer = world:addClient("Bbb Player", { level = 20, questLog = questLog() })
        world:advance(12 + 6)
        assert.is_not_nil(newcomer.ns.questEngine.queue:get("Aaa Player"))
    end)
end)

describe("Who is looking for group quests", function()
    local ELWYNN = 9001

    it("lists the questing queue and the Group Finder's players and groups in the quests' zones", function()
        local world = World.new()
        world:list("Zone Dps", "D", ELWYNN, 20, 300)
        world:listGroup("Zone Group", ELWYNN, { T = 1, H = 0, D = 1 }, 120)
        world:list("Dungeon Dps", "D", 799, 20, 300)
        local client = questers(world, { "Solo Player" })[1]
        local other = world:addClient("Other Quester", { level = 20, questLog = questLog() })
        world:advance(12)
        other:slash("/dq")
        other:click("Button", "Quests")
        other:click("CheckButton", "Tank")
        other:click("Button", "FIND GROUP")
        world:advance(2)
        client.ns.db.queueFold = { players = false }
        client:slash("/dq queue")
        client:click("Button", "Dungeons")
        client:click("Button", "Quests")
        world:advance(1)
        assert.are.equal("quests", client.ns.QueueWindow.subject())
        assert.is_not_nil(client:findText("^Other Quester$"))
        assert.is_not_nil(client:findText("^Zone Dps$"))
        assert.is_nil(client:findText("^Dungeon Dps$"))
        client.ns.QueueWindow.showTab("groups")
        assert.is_not_nil(client:groupCard("Zone Group", "+2"))
        client.ns.QueueWindow.showTab("players")
        assert.is_not_nil(client:findText("^Elwynn Forest$"))
        for _, listing in ipairs(world.listings) do
            listing.comment = listing.leaderName == "Zone Group" and "|Kt157|k" or nil
        end
        world:advance(11)
        client:click("Button", "Refresh")
        client:click("Button", "Refresh")
        world:advance(1)
        client.ns.QueueWindow.showTab("groups")
        local groupRow = client:groupCard("Zone Group", "+2")
        groupRow.scripts.OnEnter(groupRow)
        local tip = table.concat(client.env.GameTooltip.lines, "\n")
        assert.is_truthy(tip:find('"|Kt157|k"', 1, true))

        client:click("Button", "Dungeons")
        world:advance(1)
        assert.is_true(client.ns.QueueWindow.isShown())
        assert.are.equal("dungeons", client.ns.QueueWindow.subject())
        client.ns.QueueWindow.showTab("players")
        assert.is_nil(client:findText("^Zone Dps$"))
        assert.is_not_nil(client:findText("^Dungeon Dps$"))
    end)

    it("logs why zone results were left out", function()
        local world = World.new()
        world:list("Zone Dps", "D", ELWYNN, 20, 300)
        world:list("No Roles", "", ELWYNN, 20, 300)
        world.listings[#world.listings].assignedRole = "NONE"
        world:list("Solo Player", "D", ELWYNN, 20, 30)
        world.listings[#world.listings].hasSelf = true
        local client = questers(world, { "Solo Player" })[1]
        world:advance(12)
        client:press("W")
        world:advance(1)
        assert.is_true(client:logged("zones: 1 usable listings of 3 results; left out: 1 no roles, 1 your own"))
    end)

    it("takes a zone listing whose leader's name came after the results, and invites them", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20, questLog = questLog() })
        world:advance(12)
        client.ns.db.queueFold = { players = false }
        client:slash("/dq")
        client:click("Button", "Quests")
        client:click("CheckButton", "DPS")
        client:click("Button", "Lead")
        client:click("Button", "CREATE GROUP")
        client:slash("/dq queue")
        client:press("W")
        world:advance(25)
        world:list("Late Dps", "D", ELWYNN, 20, 300)
        world.listings[#world.listings].leaderName = nil
        client:press("W")
        client:click("Button", "Refresh")
        world:advance(1)
        assert.is_true(client:logged("zones: 0 usable listings of 1 results; left out: 1 no leader name"))
        world.listings[#world.listings].leaderName = "Late Dps"
        client:fire("LFG_LIST_SEARCH_RESULT_UPDATED", #world.listings)
        world:advance(1)
        assert.is_not_nil(client:findText("^Late Dps$"))
        assert.are.same({ "Late Dps" }, client.invites)
        assert.is_true(client:logged("1 zones listings added whose leader's name came after the results"))
    end)

    it("is quiet without a ticked quest, while it still searches the zones of your level", function()
        local world = World.new()
        world:list("Westfall Dps", "D", 9002, 20, 300)
        world:list("Stranglethorn Dps", "D", 9003, 40, 300)
        local client = world:addClient("Solo Player", { level = 20 })
        world:advance(12)
        client.ns.db.queueFold = { players = false }
        client:slash("/dq")
        client:click("Button", "Quests")
        world:advance(1)
        assert.is_not_nil(client:findText("^It's quiet here$"))
        assert.is_nil(client:findText("^Westfall Dps$"))
        assert.are.same({ "Westfall" }, client.ns.LfgList.zonesForLevel(20))
        local found = {}
        for _, listing in ipairs((client.ns.LfgList.zoneListings())) do
            found[#found + 1] = listing.name or listing.leader
        end
        assert.are.same({ "Westfall Dps" }, found)
    end)

    it("shows only the zone of a ticked quest, not every zone of your level", function()
        local world = World.new()
        world:list("Zone Dps", "D", ELWYNN, 20, 300)
        world:list("Westfall Dps", "D", 9002, 20, 300)
        local client = world:addClient("Solo Player", { level = 20, questLog = questLog() })
        world:advance(12)
        client.ns.db.queueFold = { players = false }
        client:slash("/dq")
        client:click("Button", "Quests")
        client:click("CheckButton", "The Big Four")
        world:advance(1)
        assert.is_not_nil(client:findText("^Zone Dps$"))
        assert.is_nil(client:findText("^Westfall Dps$"))
    end)

    it("searches the zones of your quests when the window opens on the Quests tab", function()
        local world = World.new()
        world:list("Zone Dps", "D", ELWYNN, 20, 300)
        local client = world:addClient("Solo Player", { level = 20, questLog = questLog() })
        client.ns.charDb.tab = "quests"
        world:advance(12)
        client:slash("/fg")
        world:advance(1)
        assert.is_not_nil(select(2, client.ns.LfgList.zoneListings()))
        assert.is_nil(client:findText("^not searched yet$"))
    end)

    it("counts per quest who is looking in its zone and the groups there that need you", function()
        local world = World.new()
        world:list("Zone Dps", "D", ELWYNN, 20, 300)
        world:listGroup("Zone Group", ELWYNN, { T = 0, H = 0, D = 1 }, 120)
        local client = world:addClient("Solo Player", { level = 20, questLog = questLog() })
        world:advance(12)
        client:slash("/dq")
        client:click("CheckButton", "DPS")
        client:click("Button", "Quests")
        world:advance(1)
        local counts = client.ns.QueueWindow.lookingCounts({ ["176-3"] = true }, "quests")
        assert.are.equal(1, counts.D)
        assert.is_not_nil(client:findText("^1 group$"))
        assert.is_not_nil(client:findText("^1 group in your selection needs you$"))
    end)

    it("ignores the dungeon playstyle and asks a questing group's leader for a quest in its zone", function()
        local world = World.new()
        world:list("Zone Dps", "D", ELWYNN, 20, 300, "Learning")
        world:listGroup("Zone Group", ELWYNN, { T = 0, H = 0, D = 1 }, 120, "FunRelaxed")
        local client = world:addClient("Solo Player", { level = 20, questLog = questLog() })
        world:advance(12)
        client:slash("/dq style expert")
        client.ns.db.queueFold = { players = false }
        client:slash("/dq")
        client:click("CheckButton", "DPS")
        client:click("Button", "Quests")
        world:advance(1)
        assert.is_not_nil(client:findText("^Zone Dps$"))
        client.ns.QueueWindow.showTab("groups")
        local groupRow = client:groupCard("Zone Group", "+3")
        groupRow.scripts.OnMouseUp(groupRow, "RightButton")
        client:click("Button", "Request to join")
        local asked
        for _, w in ipairs(client.whispers) do
            if w.target == "Zone Group" then
                asked = w.text
            end
        end
        local link = "|cffffff00|Hquest:176:20|h[Hogger]|h|r"
        assert.is_truthy(asked and asked:find("could you invite me for " .. link .. "?", 1, true))
        world:advance(2)
        assert.is_true(client.ns.QuestFinder.wasAsked("Zone Group"))
        world:advance(300)
        assert.is_false(client.ns.QuestFinder.wasAsked("Zone Group"))
    end)

    it("joins the invite of a questing group's leader it asked by hand, also when not queued", function()
        local world = World.new()
        world:listGroup("Zone Group", ELWYNN, { T = 0, H = 0, D = 1 }, 120)
        local client = world:addClient("Solo Player", { level = 20, questLog = questLog() })
        world:advance(12)
        client.ns.db.queueFold = { players = false }
        client:slash("/dq")
        client:click("CheckButton", "DPS")
        client:click("Button", "Quests")
        world:advance(1)
        client.ns.QueueWindow.showTab("groups")
        local groupRow = client:groupCard("Zone Group", "+3")
        groupRow.scripts.OnMouseUp(groupRow, "RightButton")
        client:click("Button", "Request to join")
        world:advance(2)
        assert.is_false(client.ns.QuestQueue.isQueued())
        local accepted = false
        local accept = client.env.AcceptGroup
        client.env.AcceptGroup = function(...)
            accepted = true
            return accept(...)
        end
        client:invitedBy("Zone Group")
        world:advance(1)
        assert.is_true(accepted)
    end)

    it("joining, asks a listed group first and only then invites players itself", function()
        local world = World.new()
        world:list("Zone Dps", "D", ELWYNN, 20, 300)
        world:listGroup("Zone Group", ELWYNN, { T = 1, H = 1, D = 1 }, 120)
        local client = world:addClient("Solo Player", { level = 20, questLog = questLog() })
        world:advance(12)
        client:slash("/dq")
        client:click("CheckButton", "DPS")
        client:click("Button", "Quests")
        client:click("CheckButton", "The Big Four")
        client:click("Button", "FIND GROUP")
        world:advance(3)
        local asked = false
        for _, w in ipairs(client.whispers) do
            asked = asked or w.target == "Zone Group"
        end
        assert.is_true(asked)
        assert.are.same({}, client.invites)
        world:advance(30)
        for _ = 1, 2 do
            client:press("A")
            world:advance(11)
        end
        assert.are.same({ "Zone Dps" }, client.invites)
    end)

    it("follows the main window's tab, also while another queue searches", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20, questLog = questLog() })
        world:advance(12)
        client.ns.charDb.tab = "quests"
        client:slash("/dq join dps dm")
        client:slash("/dq")
        world:advance(1)
        assert.are.equal("quests", client.ns.QueueWindow.subject())
        client:click("Button", "Dungeons")
        assert.are.equal("dungeons", client.ns.QueueWindow.subject())
    end)
end)

describe("the wish to lead", function()
    it("is set separately for dungeons and for group quests", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20, questLog = questLog() })
        world:advance(12)
        local lead = "Lead"
        client:slash("/dq")
        client:click("CheckButton", "DPS")
        client:click("Button", lead)
        assert.is_not_nil(client:find("Button", "CREATE GROUP"))
        assert.is_true(client.ns.engine.lead)
        client:click("Button", "Quests")
        assert.is_not_nil(client:find("Button", "FIND GROUP"))
        assert.is_nil(client.ns.questEngine.lead)
        client:click("Button", lead)
        assert.is_not_nil(client:find("Button", "CREATE GROUP"))
        assert.is_true(client.ns.questEngine.lead)
        client:click("Button", "Dungeons")
        client:click("Button", "Join")
        assert.is_not_nil(client:find("Button", "FIND GROUP"))
        assert.is_nil(client.ns.engine.lead)
        assert.is_true(client.ns.questEngine.lead)
    end)
end)

describe("the window while searching", function()
    local function frameButton(client, label)
        return client:find("Button", label, client:frame("ForeverGroupsFrame"))
    end

    it("locks the Dungeons tab's roles, choices and list while searching, until Stop", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20, questLog = questLog() })
        world:advance(12)
        client:slash("/dq")
        client:click("CheckButton", "DPS")
        client:click("Button", "FIND GROUP")
        world:advance(1)
        local W = client.ns.WindowParts
        assert.is_not_nil(client.ns.engine.myEntry)
        for _, tab in ipairs({ "Dungeons", "Quests", "Battlegrounds" }) do
            assert.is_not_nil(frameButton(client, tab), tab)
        end
        assert.is_false(W.ui.statusTitle.shown == true)
        assert.is_true(W.roleToggles.T.shown)
        assert.is_false(W.roleToggles.T.enabled)
        assert.is_false(client:find("Button", "Join").enabled)
        assert.is_true(W.ui.playstyleButton.shown)
        assert.is_false(W.ui.playstyleButton.enabled)
        assert.is_true(W.ui.lockNote.shown)
        assert.is_nil(client:findText("^%d+ selected$"))
        assert.is_true(W.ui.groupPanel.header.shown)
        assert.is_not_nil(client:findText("^Your new group$"))
        assert.is_false(W.slots[1].shown == true)
        assert.are.equal("STOP SEARCHING", W.ui.join.text)
        assert.is_truthy(plain(W.ui.joinSummary.text):find("^DPS  ·  %d+ dungeons?  ·  Joining$"))
        assert.is_truthy(W.ui.searchLine.text:find("^Searching  ·  0:0%d  ·  "))
        client:click("Button", "STOP SEARCHING")
        world:advance(1)
        assert.is_nil(client.ns.engine.myEntry)
        assert.is_false(W.ui.lockNote.shown)
        assert.is_true(client:find("CheckButton", "The Deadmines").enabled)
        assert.is_true(W.roleToggles.D.enabled)
        assert.is_true(client:find("Button", "Join").enabled)
        assert.is_not_nil(client:findText("^%d+ selected$"))
        client:click("CheckButton", "Tank")
        assert.are.equal("TD", client.ns.charDb.lastRoles)
    end)

    it("locks the Quests tab's roles and list, until Stop", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20, questLog = questLog() })
        world:advance(12)
        client:slash("/dq")
        client:click("Button", "Quests")
        client:click("CheckButton", "DPS")
        client:click("Button", "FIND GROUP")
        world:advance(1)
        local W = client.ns.WindowParts
        assert.is_not_nil(client.ns.questEngine.myEntry)
        assert.is_not_nil(frameButton(client, "Dungeons"))
        assert.is_false(W.roleToggles.D.enabled)
        assert.is_not_nil(client:findText("^Group quests$"))
        assert.is_false(client:find("CheckButton", "Hogger").enabled)
        assert.is_false(W.ui.headerLooking.shown)
        assert.are.equal("STOP SEARCHING", W.ui.join.text)
        assert.is_truthy(plain(W.ui.joinSummary.text):find("^DPS  ·  2 quests  ·  Joining  ·  0:0%d$"))
        client:click("Button", "STOP SEARCHING")
        assert.is_true(W.roleToggles.D.enabled)
        assert.is_true(client:find("CheckButton", "Hogger").enabled)
        assert.is_not_nil(client:findText("^2 selected$"))
    end)

    it("keeps the other tabs' choices open while one tab searches", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20, questLog = questLog() })
        world:advance(12)
        client:slash("/dq join dps dm")
        client:slash("/dq")
        assert.is_false(client.ns.WindowParts.roleToggles.T.enabled)
        client:click("Button", "Quests")
        assert.is_true(client.ns.WindowParts.roleToggles.T.enabled)
        assert.is_not_nil(client:find("CheckButton", "Hogger"))
    end)
end)

describe("two proposals that cross", function()
    it("leave the first one standing: the other queue has stepped out and answers a conflict", function()
        local world = World.new()
        local client = world:addClient("Both Queues", { level = 20, questLog = questLog() })
        world:advance(12)
        client:slash("/dq join dps dm")
        client.ns.QuestQueue.join({ "176-3" }, { { name = "Both Queues", roles = "D", level = 20 } })
        world:advance(1)
        client.ns.questEngine:addProposal("Quest Leader", {
            seq = 1, dungeon = "176-3", entries = { { { name = "Quest Leader", role = "T" } },
                { { name = "Both Queues", role = "D" } } }, missing = "", playstyles = {},
        })
        assert.is_true(client:proposalShown())
        client.ns.engine:addProposal("Dungeon Leader", {
            seq = 2, dungeon = "5", entries = { { { name = "Dungeon Leader", role = "T" } },
                { { name = "Both Queues", role = "D" } } }, missing = "HDD", playstyles = {},
        })
        assert.is_true(client:proposalShown())
        assert.is_not_nil(client:findText("^Hogger$"))
        local dungeon = client.ns.engine.proposals["Dungeon Leader#2"]
        assert.are.equal("C", dungeon.answers["Both Queues"])
    end)
end)

