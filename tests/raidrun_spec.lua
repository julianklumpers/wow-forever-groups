local World = require("tests.helpers.wowmock")
local RaidLoot = require("core.raidloot")

local CONNECT = 30
local FELSTRIKER = "|cffa335ee|Hitem:12590::::::::60:::::|h[Felstriker]|h|r"
local CLOAK = "|cff0070dd|Hitem:12905::::::::60:::::|h[Wildfire Cape]|h|r"

describe("raid loot rules", function()
    local function roll(name, value, high)
        return { name = name, roll = value, low = 1, high = high or 100 }
    end

    it("give the item to fewer items won first, then main spec, then the highest roll", function()
        local decision = RaidLoot.decide({ roll("Selune Brightleaf", 87), roll("Bruk Stonehide", 64) },
            { wins = { ["Selune Brightleaf"] = 1 }, rules = RaidLoot.rules() })
        assert.are.equal("Bruk Stonehide", decision.winner.name)
        assert.are.equal("items", decision.why.kind)
        assert.are.equal("Selune Brightleaf", decision.why.other.name)
    end)

    it("put a main spec roll before an off spec one, and say so", function()
        local decision = RaidLoot.decide({ roll("Off Spec", 95, 99), roll("Main Spec", 12) },
            { rules = RaidLoot.rules() })
        assert.are.equal("Main Spec", decision.winner.name)
        assert.are.equal("spec", decision.why.kind)
    end)

    it("let only the players who reserved an item roll for it, anyone while nobody did", function()
        local rolls = { roll("Nyssa Blackthorn", 99), roll("Bruk Stonehide", 30) }
        local reserved = RaidLoot.decide(rolls, { reservers = { ["Bruk Stonehide"] = true },
            rules = RaidLoot.rules() })
        assert.are.equal("Bruk Stonehide", reserved.winner.name)
        assert.are.same({ "Nyssa Blackthorn" }, reserved.cantRoll)
        local open = RaidLoot.decide(rolls, { reservers = {}, rules = RaidLoot.rules() })
        assert.are.equal("Nyssa Blackthorn", open.winner.name)
    end)

    it("count a player's first fair roll only", function()
        local decision = RaidLoot.decide({ roll("Wren Talon", 20), roll("Wren Talon", 100),
            { name = "Tovin Ash", roll = 900, low = 1, high = 1000 }, roll("Lyra Moonveil", 40) },
            { rules = RaidLoot.rules() })
        assert.are.equal("Lyra Moonveil", decision.winner.name)
        assert.are.equal(2, #decision.ranked)
    end)

    it("read WoW's roll and loot lines, also with the arguments in another order", function()
        assert.are.same({ "Bruk Stonehide", 64, 1, 100 },
            { RaidLoot.parseRoll("Bruk Stonehide rolls 64 (1-100)", "%s rolls %d (%d-%d)") })
        assert.are.same({ "Bruk", 7, 1, 99 },
            { RaidLoot.parseRoll("Bruk würfelt. Ergebnis: 7 (1-99)", "%1$s würfelt. Ergebnis: %2$d (%3$d-%4$d)") })
        local templates = { other = "%s receives loot: %s.", self = "You receive loot: %s." }
        assert.are.same({ "Bruk Stonehide", FELSTRIKER },
            { RaidLoot.parseLoot("Bruk Stonehide receives loot: " .. FELSTRIKER .. ".", templates, "Me Myself") })
        assert.are.same({ "Me Myself", CLOAK },
            { RaidLoot.parseLoot("You receive loot: " .. CLOAK .. ".", templates, "Me Myself") })
    end)

    it("go to the raid's players as a short text and back", function()
        local rules = RaidLoot.rules({ plusOne = false }, 2)
        assert.is_false(rules.plusOne)
        assert.is_true(rules.msOs)
        assert.are.same(rules, RaidLoot.decodeRules(RaidLoot.encodeRules(rules)))
        assert.is_nil(RaidLoot.decodeRules("x1"))
    end)
end)

describe("in a raid", function()
    local MEMBERS = { "Bruk Stonehide", "Selune Brightleaf", "Nyssa Blackthorn", "Wren Talon" }

    local function raidFields(client, leader)
        client.party = {}
        for _, name in ipairs(MEMBERS) do
            if name ~= client.name then
                client.party[#client.party + 1] = name
            end
        end
        if client.name ~= "Solo Player" then
            client.party[#client.party + 1] = "Solo Player"
        end
        client.partyClasses = { ["Bruk Stonehide"] = "DRUID", ["Selune Brightleaf"] = "DRUID",
            ["Nyssa Blackthorn"] = "HUNTER", ["Wren Talon"] = "HUNTER", ["Solo Player"] = "WARRIOR" }
        client.inGroup, client.inRaid, client.isLeader = true, true, leader
        client.leaderName = leader and client.name or "Solo Player"
        client.inInstance = true
    end

    local function inRaid(client, raid, leader)
        raidFields(client, leader)
        client.ns.RaidRun.remember(raid)
        client:fire("GROUP_ROSTER_UPDATE")
    end

    local function leading(world)
        local client = world:addClient("Solo Player", { level = 60, class = "WARRIOR" })
        world:advance(CONNECT)
        inRaid(client, "ubrs", true)
        client:slash("/dq")
        world:advance(1.1)
        return client
    end

    local function lootWindow(client, ...)
        client.lootSlots = {}
        for _, link in ipairs({ ... }) do
            client.lootSlots[#client.lootSlots + 1] = { link = link, quality = link:find("a335ee") and 4 or 3 }
        end
        client:fire("LOOT_READY")
    end

    it("shows the raid: its bosses, the groups and the loot, and makes the leader master looter", function()
        local world = World.new()
        local client = leading(world)
        assert.are.equal("raids", client.ns.charDb.tab)
        assert.is_not_nil(client:findText("^Your raid$"))
        assert.is_not_nil(client:findText("^Group 1"))
        assert.is_not_nil(client:findText("^0 of 6$"))
        assert.is_not_nil(client:findText("^Next pull: Pyroguard Emberseer$"))
        assert.is_not_nil(client:findText("In raid  ·  Upper Blackrock Spire  ·  5/10"))
        assert.is_true(client.ns.LootPanel.frame().shown)
        assert.are.same({ method = 2, name = "Solo Player" }, client.lootMethodsSet[1])
        assert.is_not_nil(client:findText("^you hand it out$"))
        client:fire("ENCOUNTER_END", 2800, "Pyroguard Emberseer", 1, 10, 1)
        world:advance(1.1)
        assert.is_not_nil(client:findText("^1 of 6$"))
        assert.is_not_nil(client:findText("^Next pull: Solakar Flamewreath$"))
    end)

    it("shows each member's item level in the raid groups, each group's average and the raid's", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 60, class = "WARRIOR", itemLevel = 60 })
        world:advance(CONNECT)
        client.ns.ItemLevel.onMessage("Bruk Stonehide", "v1|IL|62")
        client.ns.ItemLevel.onMessage("Selune Brightleaf", "v1|IL|58")
        client.inCombat = true
        inRaid(client, "ubrs", true)
        client:slash("/dq")
        world:advance(1.1)
        assert.is_not_nil(client:findText("^62$"))
        assert.is_not_nil(client:findText("^58$"))
        assert.is_not_nil(client:findText("^–$"))
        assert.is_not_nil(client:findText("^ilvl 60$"))
        assert.is_not_nil(client:findText("^Average ilvl 60 · 3 of 5 known$"))
        local row = client:findText("^62$").parent
        row.scripts.OnEnter(row)
        assert.are.same({ "Item level 62" }, client.env.GameTooltip.lines)
    end)

    it("rolls for an item of the loot window and gives it to fewer items won first", function()
        local world = World.new()
        local client = leading(world)
        client:fire("ENCOUNTER_END", 2800, "Pyroguard Emberseer", 1, 10, 1)
        client:fire("CHAT_MSG_LOOT", "Selune Brightleaf receives loot: " .. CLOAK .. ".")
        lootWindow(client, FELSTRIKER)
        world:advance(1.1)
        assert.is_not_nil(client:findText("^Felstriker$"))
        client:click("Button", "Roll")
        local said = client.whispers[#client.whispers]
        assert.are.equal("RAID", said.chatType)
        assert.is_truthy(said.text:find("Roll for " .. FELSTRIKER, 1, true), said.text)
        client:system("Selune Brightleaf rolls 87 (1-100)")
        client:system("Bruk Stonehide rolls 64 (1-100)")
        world:advance(21)
        assert.is_not_nil(client:findText("rolled higher %(87%), but already won 1 item"))
        assert.is_truthy(client.whispers[#client.whispers].text:find("Bruk Stonehide wins", 1, true))
        client:click("Button", "Give to Bruk")
        assert.are.same({ { slot = 1, index = 2 } }, client.given)
        client:fire("CHAT_MSG_LOOT", "Bruk Stonehide receives loot: " .. FELSTRIKER .. ".")
        local log = client.ns.RaidRun.current().log
        assert.are.equal("Bruk Stonehide", log[2].name)
        assert.are.equal(64, log[2].roll)
        assert.are.equal("Pyroguard Emberseer", log[2].boss)
    end)

    it("shows a player with Forever Groups the leader's roll and what they reserved", function()
        local world = World.new()
        local leader = world:addClient("Solo Player", { level = 60, class = "WARRIOR" })
        local member = world:addClient("Bruk Stonehide", { level = 60, class = "DRUID" })
        world:advance(CONNECT)
        inRaid(leader, "ubrs", true)
        inRaid(member, "ubrs", false)
        member:slash("/dq")
        world:advance(2)
        assert.is_not_nil(member:findText("^Solo hands it out$"))
        assert.is_true(member.ns.RaidRun.toggleReserve(12590))
        assert.is_false(member.ns.RaidRun.toggleReserve(12905))
        world:advance(1.1)
        assert.is_true(leader.ns.RaidRun.reservers(12590)["Bruk Stonehide"])
        lootWindow(leader, FELSTRIKER)
        leader:slash("/dq")
        leader:click("Button", "Roll")
        world:advance(1.1)
        assert.are.equal(12590, member.ns.RaidRun.roll().id)
        member:click("Button", "Roll")
        assert.are.same({ { low = 1, high = 100 } }, member.randomRolls)
    end)

    it("locks the reserves once the first boss is down, also for a player who didn't see the kill", function()
        local world = World.new()
        local leader = world:addClient("Solo Player", { level = 60, class = "WARRIOR" })
        local member = world:addClient("Bruk Stonehide", { level = 60, class = "DRUID" })
        world:advance(CONNECT)
        inRaid(leader, "ubrs", true)
        inRaid(member, "ubrs", false)
        member:slash("/dq")
        world:advance(2)
        member.ns.charDb.lootTab = 3
        assert.is_true(member.ns.RaidRun.toggleReserve(12590))
        world:advance(1.1)
        assert.is_not_nil(member:findText("^Reserves lock once the first boss is down%.$"))
        leader:fire("ENCOUNTER_END", 2800, "Pyroguard Emberseer", 1, 10, 1)
        world:advance(11)
        assert.is_true(member.ns.RaidRun.reservesLocked())
        assert.is_false(member.ns.RaidRun.toggleReserve(12905))
        assert.is_false(member.ns.RaidRun.toggleReserve(12590))
        member.ns.Window.refresh()
        assert.is_not_nil(member:findText("^Reserves are locked: the first boss is down%.$"))
        assert.is_false(member.ns.LootPanel.reserveButton().shown)
        leader.ns.RaidRun.onMessage("Bruk Stonehide", "v1|RL|R|12905")
        assert.is_true(leader.ns.RaidRun.reservers(12590)["Bruk Stonehide"])
        assert.is_nil(leader.ns.RaidRun.reservers(12905)["Bruk Stonehide"])
    end)

    it("ends with the raid, keeps it over a /reload, and takes no later raid group for it", function()
        local world = World.new()
        local client = leading(world)
        client:fire("ENCOUNTER_END", 2800, "Pyroguard Emberseer", 1, 10, 1)
        local again = world:addClient("Solo Player", { level = 60, class = "WARRIOR", saved = client:logout() })
        raidFields(again, true)
        world:advance(CONNECT)
        assert.is_not_nil(again.ns.RaidRun.current().kills[1])
        again.party, again.inGroup, again.inRaid = {}, false, false
        world:advance(12)
        assert.is_nil(again.ns.RaidRun.current())
        raidFields(again, true)
        again.inInstance = false
        again:fire("GROUP_ROSTER_UPDATE")
        world:advance(1.1)
        assert.is_nil(again.ns.RaidRun.current())
    end)

    it("keeps the raid over a relog when WoW knows the group only seconds later", function()
        local world = World.new()
        local client = leading(world)
        client:fire("ENCOUNTER_END", 2800, "Pyroguard Emberseer", 1, 10, 1)
        local again = world:addClient("Solo Player", { level = 60, class = "WARRIOR", saved = client:logout() })
        again.party, again.inGroup, again.inRaid = {}, false, false
        world:advance(3)
        raidFields(again, true)
        again.inInstance = false
        again:fire("GROUP_ROSTER_UPDATE")
        world:advance(2)
        assert.is_not_nil(again.ns.RaidRun.current().kills[1])
    end)

    it("forgets a raid joined that broke up before it became one", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 60, class = "WARRIOR" })
        world:advance(CONNECT)
        client.ns.RaidRun.remember("onyxia")
        client.party, client.inGroup = { "Bruk Stonehide" }, true
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(2)
        client.party, client.inGroup = {}, false
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(600)
        raidFields(client, true)
        client.inInstance = false
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(3)
        assert.is_nil(client.ns.RaidRun.current())
        assert.is_nil(client.lootMethodsSet)
    end)

    it("places a kill WoW names in the client's language", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 60, class = "WARRIOR", locale = "deDE" })
        world:advance(CONNECT)
        inRaid(client, "ubrs", true)
        world:advance(1.1)
        client:fire("ENCOUNTER_END", 276, "Feuerwache Glutseher", 1, 10, 1)
        assert.is_not_nil(client.ns.RaidRun.kills()[1])
        assert.are.equal("Pyroguard Emberseer", client.ns.RaidRun.current().lastBoss)
        assert.are.equal(2, client.ns.RaidRun.nextBoss())
        local ony = world:addClient("Bruk Stonehide", { level = 60, class = "DRUID", locale = "ruRU" })
        world:advance(CONNECT)
        inRaid(ony, "onyxia", false)
        world:advance(1.1)
        ony:fire("ENCOUNTER_END", 1084, "Ониксия", 1, 40, 1)
        assert.is_not_nil(ony.ns.RaidRun.kills()[1])
    end)

    it("leaves the leader's own loot choice in WoW alone once master loot is on", function()
        local world = World.new()
        local client = leading(world)
        assert.are.equal(1, #client.lootMethodsSet)
        client.lootMethod, client.masterLooterIndex = 2, 2
        world:advance(35)
        client.lootMethod, client.masterLooterIndex = 3, nil
        world:advance(35)
        assert.are.equal(1, #client.lootMethodsSet)
    end)

    it("starts a raid led by hand in a raid instance, and its master looter's roll reaches the raid", function()
        local world = World.new()
        local leader = world:addClient("Solo Player", { level = 60, class = "WARRIOR" })
        local looter = world:addClient("Bruk Stonehide", { level = 60, class = "DRUID" })
        local member = world:addClient("Wren Talon", { level = 60, class = "HUNTER" })
        world:advance(CONNECT)
        for _, client in ipairs({ leader, looter, member }) do
            raidFields(client, client == leader)
            client.instanceName, client.instanceType = "Upper Blackrock Spire", "raid"
            client:fire("GROUP_ROSTER_UPDATE")
        end
        world:advance(1.1)
        assert.are.equal("ubrs", leader.ns.RaidRun.current().raid)
        for _, client in ipairs({ leader, looter, member }) do
            client.lootMethod, client.masterLooterIndex = 2, client == looter and 1 or 2
        end
        world:advance(35)
        assert.are.equal(1, #leader.lootMethodsSet)
        lootWindow(looter, FELSTRIKER)
        assert.is_true(looter.ns.RaidRun.startRoll(looter.ns.RaidRun.lootWindow()[1]))
        world:advance(1.1)
        assert.are.equal(12590, member.ns.RaidRun.roll().id)
        looter:system("Wren Talon rolls 50 (1-100)")
        local before = #looter.whispers
        world:advance(21)
        local said = false
        for i = before + 1, #looter.whispers do
            said = said or looter.whispers[i].text:find("Wren Talon wins", 1, true) ~= nil
        end
        assert.is_true(said)
        assert.are.equal("Wren Talon", member.ns.RaidRun.current().lastWinner.name)
    end)

    it("lets everyone else win an item its only reserver left the raid with", function()
        local world = World.new()
        local client = leading(world)
        client.ns.RaidRun.onMessage("Wren Talon", "v1|RL|R|12590")
        assert.is_true(client.ns.RaidRun.reservers(12590)["Wren Talon"])
        client.party = { "Bruk Stonehide", "Selune Brightleaf", "Nyssa Blackthorn" }
        client:fire("GROUP_ROSTER_UPDATE")
        lootWindow(client, FELSTRIKER)
        assert.is_true(client.ns.RaidRun.startRoll(client.ns.RaidRun.lootWindow()[1]))
        client:system("Selune Brightleaf rolls 87 (1-100)")
        world:advance(21)
        assert.are.equal("Selune Brightleaf", client.ns.RaidRun.decision().winner.name)
    end)

    it("answers a whole raid asking for the rules at once with one message", function()
        local world = World.new()
        local client = leading(world)
        world:advance(11)
        local function count(kind)
            local n = 0
            for _, text in ipairs(client.sent) do
                n = n + ((text:find("^v1|RL|" .. kind) and 1) or 0)
            end
            return n
        end
        client.ns.RaidRun.toggleReserve(12590)
        world:advance(11)
        local rules, reserves = count("U"), count("R")
        for _, name in ipairs(MEMBERS) do
            client.ns.RaidRun.onMessage(name, "v1|RL|Q")
        end
        world:advance(11)
        assert.are.equal(rules + 1, count("U"))
        assert.are.equal(reserves + 1, count("R"))
    end)

    it("draws the roll for a reserved item right after a /reload, before its name is known", function()
        local world = World.new()
        local client = leading(world)
        assert.is_true(client.ns.RaidRun.toggleReserve(12590))
        lootWindow(client, FELSTRIKER)
        client.ns.RaidRun.startRoll(client.ns.RaidRun.lootWindow()[1])
        client.ns.selfName = nil
        assert.has_no.errors(function()
            client.ns.RaidRun.decision()
            client.ns.Window.refresh()
        end)
    end)
end)
