local World = require("tests.helpers.wowmock")

local CONNECT = 30

local function reader()
    local client = World.new():addClient("Some Player", { level = 60 })
    return client.ns.LfgChat.read
end

describe("a post in WoW's LookingForGroup channel", function()
    local read = reader()

    -- Posts seen in the channel on Forever (/fgp lfgchat, 2026-12-09).
    it("is read as a group looking for players, or a player looking for a group", function()
        local post = read("lf Tank DM East", "MAGE")
        assert.are.equal("group", post.kind)
        assert.are.same({ "27" }, post.dungeons)
        assert.are.equal("T", post.roles)

        post = read("LFM [[60] Le sceau de l'ascension (4743)] need tank and dps", "WARLOCK")
        assert.are.equal("group", post.kind)
        assert.are.same({ "4743" }, post.quests)
        assert.are.equal("TD", post.roles)

        post = read("[[42] Khan Hratha (96222)] [[40] The Corrupter (1488)] LFG", "WARLOCK")
        assert.are.equal("player", post.kind)
        assert.are.same({ "96222", "1488" }, post.quests)
        assert.are.equal("D", post.roles)
    end)

    it("leaves out guilds recruiting and raids on a later day", function()
        assert.is_nil(read("<Kritisch Verfehlt> sucht für Ony Do. 10.12.2026 -20:00 noch DD's (prefer "
            .. "Rogue/Retri/Eule/Schami)) +++  (keine Magier/WL/Feral) /w me mit Klasse+Spec +++ "
            .. "Gildenbeitritt möglich"))
        assert.is_nil(read("KERNRASUR sucht für den 3. 10er-Raid am 10.12. um 20 Uhr noch einen Hexer, eine Eule, "
            .. "einen Ele-Schami oder Shadow. Ab dann wöchentliche Raids mit festem 10er-Kader! Interesse? /w me!"))
        assert.is_nil(read("<Twisted> is recruiting! Join us for Weekly Clears & Good vibes! Raid Nights Thursday "
            .. "7:30 ST & Wednesday 7:30 ST if required. LF 1 DPS/HEALER hybrid & Rotation players"))
        assert.is_nil(read("Der rePlay Whoop ist auch in Forever am Start! Bock auf flexibles Raiden ohne "
            .. "Kopfschmerzen? Alle Infos gibts im Read-First Channel im Discord - https://discord.gg/x"))
    end)

    it("tells Dire Maul's wings from The Deadmines, and a raid with how full it is", function()
        assert.are.same({ "5" }, read("LFM DM need heal").dungeons)
        assert.are.same({ "31" }, read("LFM DM West need tank").dungeons)
        local post = read("LFM ONY 31/40 need heals and dps")
        assert.are.same({ "onyxia" }, post.raids)
        assert.are.same({}, post.dungeons)
        assert.are.equal(31, post.members)
        assert.are.equal("HD", post.roles)
        assert.are.same({ "ubrs" }, read("LF2M UBRS").raids)
    end)

    it("is a player's with their roles, else all their class plays", function()
        local post = read("tank LFG scholo", "WARRIOR")
        assert.are.equal("player", post.kind)
        assert.are.equal("T", post.roles)
        assert.are.equal("TD", read("LFG strat", "WARRIOR").roles)
        assert.are.equal("player", read("cherche groupe pour BRD", "MAGE").kind)
        assert.are.equal("group", read("cherche tank pour BRD", "MAGE").kind)
    end)
end)

describe("posts in the LookingForGroup channel", function()
    it("show in Who is looking with their own icon for five minutes", function()
        local world = World.new()
        local client = world:addClient("Some Player", { level = 58 })
        world:advance(CONNECT)
        client.ns.charDb.lastDungeons = { ["27"] = true }
        client:slash("/dq")
        world:advance(1)
        client:fire("CHAT_MSG_CHANNEL", "lf Tank DM East", "Mambo Funkenflug", "", "4. LookingForGroup 31", "", "",
            26, 4, "LookingForGroup 31", 0, 1, "Player-1-Mambo")
        client:fire("CHAT_MSG_CHANNEL", "LFG DM East", "Trade Talker", "", "2. Trade - City", "", "", 2, 2,
            "Trade - City", 0, 2, "Player-1-Trade")
        assert.are.equal(1, #client.ns.LfgChat.listings("dungeons"))
        assert.are.equal("Mambo Funkenflug", client.ns.LfgChat.listings("dungeons")[1].leader)
        world:advance(client.ns.LfgChat.KEPT)
        assert.are.equal(0, #client.ns.LfgChat.listings("dungeons"))
    end)
end)

local function post(client, sender, text, class)
    local guid = "Player-1-" .. sender
    client.guids[guid] = class
    client:fire("CHAT_MSG_CHANNEL", text, sender, "", "4. LookingForGroup 31", "", "", 26, 4, "LookingForGroup 31", 0,
        1, guid)
end

local function whispered(client, pattern)
    local names = {}
    for _, w in ipairs(client.whispers) do
        if w.text:find(pattern) then
            names[#names + 1] = w.target
        end
    end
    return names
end

describe("joining a group", function()
    it("asks the leader of a group that posted for the player's role, and joins on the invite", function()
        local world = World.new()
        local client = world:addClient("Solo Tank", { level = 58 })
        world:advance(CONNECT)
        post(client, "Mambo Funkenflug", "lf Tank DM East", "MAGE")
        post(client, "Heal Seeker", "LFM DM East need heal", "PRIEST")
        post(client, "Solo Rogue", "dps LFG DM East", "ROGUE")
        client:slash("/dq join tank dm east")
        world:advance(2)
        assert.are.same({ "Mambo Funkenflug" }, whispered(client, "could you invite me for Dire Maul: East"))
        client:invitedBy("Mambo Funkenflug")
        world:advance(1)
        assert.are.same({ "Mambo Funkenflug" }, client.party)
    end)

    it("asks a questing group that posted with the quest's link", function()
        local world = World.new()
        local client = world:addClient("Solo Quester", { level = 20, questLog = {
            { "Elwynn Forest", true }, { "Hogger", false, 176, 1 },
        } })
        world:advance(CONNECT)
        post(client, "Hog Poster", "LFM [[22] Hogger (176)] need dps", "WARRIOR")
        post(client, "Other Quest", "LFM [[22] Princess Must Die! (88)] need dps", "WARRIOR")
        client:slash("/dq")
        client:click("Button", "Quests")
        world:advance(6)
        client:click("CheckButton", "Hogger")
        client:click("CheckButton", "DPS")
        client:click("Button", "FIND GROUP")
        world:advance(3)
        assert.are.same({ "Hog Poster" }, whispered(client, "could you invite me for .*%[Hogger%]"))
    end)
end)

describe("leading a group", function()
    it("never invites a player who posted in the LookingForGroup channel", function()
        local world = World.new()
        local client = world:addClient("Lead Tank", { level = 58 })
        world:advance(CONNECT)
        post(client, "Chat Dps", "dps LFG DM East", "ROGUE")
        client.ns.charDb.wantsLead = true
        client:slash("/dq join tank dm east")
        world:advance(30)
        assert.are.same({}, client.invites)
        assert.is_not_nil(client.ns.QueueWindow.groupFinderPlayers("dungeons")[1])
    end)
end)

describe("WoW's LookingForGroup channel", function()
    it("is joined out of the chat tabs for a player not in it", function()
        local world = World.new()
        local client = world:addClient("Some Player", { level = 30 })
        world:advance(client.ns.LfgChat.JOIN_DELAY + 1)
        assert.is_not_nil(client.channels.LookingForGroup)
        assert.is_true(client.removedChannels.LookingForGroup)
        assert.is_true(client.ns.charDb.lfgChatJoined)
    end)

    it("stays as it is for a player already in it", function()
        local world = World.new()
        local client = world:addClient("Some Player", { level = 30 })
        client.channels.LookingForGroup = 4
        world:advance(client.ns.LfgChat.JOIN_DELAY + 1)
        assert.is_nil(client.worldJoins)
        assert.is_nil(client.removedChannels.LookingForGroup)
        assert.is_nil(client.ns.charDb.lfgChatJoined)
    end)

    it("is not joined again once the player left it, until they join it or turn the setting on", function()
        local world = World.new()
        local client = world:addClient("Some Player", { level = 30 })
        world:advance(client.ns.LfgChat.JOIN_DELAY + 1)
        client.env.LeaveChannelByName("LookingForGroup")
        assert.is_true(client.ns.charDb.lfgChatLeft)
        local again = world:addClient("Some Player", { level = 30, saved = client:logout() })
        world:advance(again.ns.LfgChat.JOIN_DELAY + 1)
        assert.is_nil(again.channels.LookingForGroup)
        again.env.JoinPermanentChannel("LookingForGroup")
        assert.is_nil(again.ns.charDb.lfgChatLeft)
        assert.is_nil(again.ns.charDb.lfgChatJoined)
    end)

    it("is left when the setting is turned off, if Forever Groups joined it", function()
        local world = World.new()
        local client = world:addClient("Some Player", { level = 30 })
        world:advance(client.ns.LfgChat.JOIN_DELAY + 1)
        client.ns.db.noLfgChannel = true
        client.ns.LfgChat.settingChanged()
        assert.is_nil(client.channels.LookingForGroup)
        assert.is_nil(client.ns.charDb.lfgChatLeft)
        client:fire("PLAYER_ENTERING_WORLD")
        world:advance(client.ns.LfgChat.JOIN_DELAY + 1)
        assert.is_nil(client.channels.LookingForGroup)
        client.ns.db.noLfgChannel = nil
        client.ns.LfgChat.settingChanged()
        assert.is_not_nil(client.channels.LookingForGroup)
    end)
end)
