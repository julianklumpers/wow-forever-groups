local World = require("tests.helpers.wowmock")

local CONNECT = 30
local LEAD = "Lead"

local function leader(world, class, classVariety)
    local client = world:addClient("Lead Player",
        { level = 20, class = class or "WARRIOR", classVariety = classVariety })
    world:advance(CONNECT)
    client:slash("/dq")
    client:click("CheckButton", "Tank")
    return client
end

describe("composing the party", function()
    it("is shown to a player who builds the group, every open place any class until chosen", function()
        local world = World.new()
        local client = leader(world)
        local W = client.ns.WindowParts
        assert.is_false(W.ui.composeTitle.shown)
        client:click("Button", LEAD)
        assert.is_true(W.ui.composeTitle.shown)
        assert.are.equal("Your party", W.ui.composeTitle.title.text)
        assert.are.equal("0 of 4 slots chosen", W.ui.composeTitle.label.text)
        assert.is_nil(client:find("CheckButton", "Choose the classes in my party"))
        for place = 2, 5 do
            assert.is_true(W.composeCards[place].shown)
            assert.are.equal("Any class", W.composeCards[place].title.text)
        end
        assert.is_false(W.ui.composeReset.shown)
        client:click("Button", "CREATE GROUP")
        assert.is_nil(client.ns.engine.myEntry.compose)
    end)

    -- Ticks these class names in a place card's dropdown menu.
    local function pick(client, card, names)
        for _, name in ipairs(names) do
            for _, item in ipairs(client:dropdownItems(card)) do
                if item.text == name then
                    item.pick()
                end
            end
        end
    end

    it("shows the places as cards, the player's own fixed, each a dropdown of the classes its role allows", function()
        local world = World.new()
        local client = leader(world)
        client:click("Button", LEAD)
        local cards = client.ns.WindowParts.composeCards
        assert.are.equal("You", cards[1].title.text)
        assert.are.equal("WARRIOR", cards[1].nameIcon.classFile)
        assert.is_false(cards[1].enabled)
        assert.are.equal("Any class", cards[2].title.text)
        assert.are.equal("Healer", cards[2].sub.text)
        local names = {}
        for _, item in ipairs(client:dropdownItems(cards[2])) do
            names[#names + 1] = item.text
        end
        assert.are.same({ "Any class", "Mail", "Paladin", "Leather", "Druid", "Shaman", "Cloth", "Priest" }, names)
        client.level = 40
        names = {}
        for _, item in ipairs(client:dropdownItems(cards[2])) do
            names[#names + 1] = item.text
        end
        assert.are.same({ "Any class", "Plate", "Paladin", "Mail", "Shaman", "Leather", "Druid", "Cloth", "Priest" },
            names)
    end)

    it("ticks or clears all classes of an armour in a place with its header", function()
        local world = World.new()
        local client = leader(world)
        client:click("Button", LEAD)
        local card = client.ns.WindowParts.composeCards[3]
        pick(client, card, { "Leather" })
        local chosen = {}
        for _, item in ipairs(client:dropdownItems(card)) do
            if item.selected then
                chosen[#chosen + 1] = item.text
            end
        end
        assert.are.same({ "Leather", "Druid", "Hunter", "Rogue", "Shaman" }, chosen)
        pick(client, card, { "Mage", "Leather" })
        chosen = {}
        for _, item in ipairs(client:dropdownItems(card)) do
            if item.selected then
                chosen[#chosen + 1] = item.text
            end
        end
        assert.are.same({ "Mage" }, chosen)
    end)

    it("falls back to its own class list on a client without WoW's dropdown menu", function()
        local world = World.new()
        local client = world:addClient("Lead Player", { level = 20, class = "WARRIOR", noDropdownButton = true })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:click("Button", LEAD)
        local card = client.ns.WindowParts.composeCards[2]
        client.inClick = true
        card.scripts.OnClick(card)
        client.inClick = false
        assert.is_nil(client:find("Button", "Warrior"))
        client:click("Button", "Priest")
        assert.are.same({ 0, 16, 0, 0, 0 }, client.ns.charDb.compose.masks)
    end)

    it("keeps the wished classes on the cards and sends them with the queue entry", function()
        local world = World.new()
        local client = leader(world)
        client:click("Button", LEAD)
        local cards = client.ns.WindowParts.composeCards
        local function smallIcons(card)
            local list = {}
            for _, icon in ipairs(card.small) do
                if icon.shown then
                    list[#list + 1] = icon.classFile
                end
            end
            return list
        end
        assert.is_true(cards[3].plusIcon.shown)
        assert.are.equal("Any class", cards[3].title.text)
        assert.are.equal(client.ns.DS.assets.portraitDashed, cards[3].ring.texture)
        pick(client, cards[3], { "Mage", "Rogue", "Warlock" })
        assert.are.same({ "ROGUE", "MAGE", "WARLOCK" }, smallIcons(cards[3]))
        assert.is_false(cards[3].big.shown)
        assert.are.equal("3 classes", cards[3].title.text)
        assert.is_false(cards[3].plusIcon.shown)
        pick(client, cards[3], { "Rogue", "Warlock" })
        assert.are.same({}, smallIcons(cards[3]))
        assert.is_true(cards[3].big.shown)
        assert.are.equal("MAGE", cards[3].big.classFile)
        assert.are.equal("Mage", cards[3].title.text)
        assert.are.same({ 0, 0, 64, 0, 0 }, client.ns.charDb.compose.masks)
        client:click("Button", "CREATE GROUP")
        local entry = client.ns.engine.myEntry
        assert.are.equal("0:0.0.64.0.0", entry.compose)
    end)

    it("shows the wished classes as their icons where the client has them", function()
        local world = World.new()
        local atlases = {}
        for _, class in ipairs({ "WARRIOR", "HUNTER", "ROGUE", "MAGE", "WARLOCK" }) do
            atlases["classicon-" .. string.lower(class)] = true
        end
        local client = world:addClient("Lead Player", { level = 20, class = "WARRIOR", atlases = atlases })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:click("Button", LEAD)
        local cards = client.ns.WindowParts.composeCards
        assert.are.equal("classicon-warrior", cards[1].art.atlas)
        assert.are.equal("You", cards[1].title.text)
        pick(client, cards[3], { "Mage", "Rogue", "Warlock", "Hunter", "Warrior" })
        local shown = {}
        for _, icon in ipairs(cards[3].small) do
            if icon.shown then
                shown[#shown + 1] = icon.icon.atlas
            end
        end
        assert.are.same({ "classicon-warrior", "classicon-hunter", "classicon-rogue" }, shown)
        assert.is_true(cards[3].more.shown)
        assert.are.equal("+2", cards[3].more.text.text)
        assert.are.equal("5 classes", cards[3].title.text)
    end)

    it("gives the player's and the party's places the party's art", function()
        local world = World.new()
        local client = world:addClient("Lead Player", { level = 20, class = "WARRIOR",
            atlases = { ["classicon-warrior"] = true, ["classicon-mage"] = true } })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:click("Button", LEAD)
        local cards = client.ns.WindowParts.composeCards
        assert.are.equal("classicon-warrior", cards[1].art.atlas)
        assert.is_true(cards[1].art.shown)
        assert.is_false(cards[3].art.shown)
        client.party, client.isLeader = { "Mage Friend" }, true
        client.partyClasses["Mage Friend"] = "MAGE"
        client:fire("GROUP_ROSTER_UPDATE")
        assert.are.equal("classicon-mage", cards[3].art.atlas)
        assert.is_true(cards[3].art.shown)
        assert.is_false(cards[4].art.shown)
        assert.are.equal("Mage Friend", cards[3].title.text)
        assert.is_true(cards[3].nameIcon.shown)
        assert.are.equal("classicon-mage", cards[3].nameIcon.icon.atlas)
        assert.is_nil(cards[3].sub.text:find("Mage", 1, true))
        assert.is_true(cards[1].nameIcon.shown)
        assert.are.equal("classicon-warrior", cards[1].nameIcon.icon.atlas)
    end)

    it("keeps the chosen classes for the next time, and Reset opens every place to any class", function()
        local world = World.new()
        local client = leader(world)
        client:click("Button", LEAD)
        local cards = client.ns.WindowParts.composeCards
        pick(client, cards[3], { "Mage" })
        client:click("Button", "CREATE GROUP")
        assert.are.equal("0:0.0.64.0.0", client.ns.engine.myEntry.compose)
        client:slash("/dq leave")
        assert.is_true(cards[3].shown)
        assert.are.equal("Mage", cards[3].title.text)
        client:click("Button", "Reset")
        assert.are.same({ 0, 0, 0, 0, 0 }, client.ns.charDb.compose.masks)
        assert.are.equal("Any class", cards[3].title.text)
        client:click("Button", "CREATE GROUP")
        assert.is_nil(client.ns.engine.myEntry.compose)
    end)

    it("uses the classes chosen while the old switch was off", function()
        local world = World.new()
        local client = world:addClient("Lead Player", { level = 20, class = "WARRIOR",
            saved = { db = { noClassVariety = true },
                charDb = { composeOn = false, compose = { masks = { 0, 0, 64, 0, 0 } } } } })
        world:advance(CONNECT)
        assert.is_nil(client.ns.charDb.composeOn)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client:click("Button", LEAD)
        assert.are.equal("Mage", client.ns.WindowParts.composeCards[3].title.text)
        client:click("Button", "CREATE GROUP")
        assert.are.equal("0:0.0.64.0.0", client.ns.engine.myEntry.compose)
    end)

    it("shows the player and the open places of the party in the group panel while searching", function()
        local world = World.new()
        local client = world:addClient("Lead Player", { level = 20, class = "WARRIOR", atlases = {
            ["classicon-warrior"] = true, ["classicon-priest"] = true, ["classicon-shaman"] = true,
            ["classicon-mage"] = true,
        } })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client.ns.charDb.wantsLead = true
        client.ns.charDb.compose = { masks = { 0, 48, 64, 0, 0 } }
        client:slash("/dq join tank dm")
        client.ns.Window.refresh()
        local W = client.ns.WindowParts
        local panel = W.ui.groupPanel
        assert.is_true(panel.header.shown)
        assert.is_false(W.ui.composeTitle.shown)
        local cards = panel.cards
        assert.are.equal("You", cards[1].title.text)
        assert.are.equal("classicon-warrior", cards[1].nameIcon.icon.atlas)
        assert.are.equal(client.ns.DS.assets.portraitRing, cards[1].ring.texture)
        for place = 2, 5 do
            assert.is_true(cards[place].shown)
            assert.are.equal(client.ns.DS.assets.portraitDashed, cards[place].ring.texture)
            assert.is_false(cards[place].plusIcon.shown)
        end
        assert.are.equal("Healer wanted", cards[2].title.text)
        assert.are.equal("DPS wanted", cards[3].title.text)
        assert.are.equal("Priest or Shaman", cards[2].sub.text)
    end)

    it("puts name and spec in the card's middle, a group's where at the bottom left and quests at the right", function()
        local world = World.new()
        local client = world:addClient("Lead Player", { level = 20, class = "WARRIOR",
            atlases = { ["classicon-warrior"] = true, ["classicon-priest"] = true } })
        world:advance(CONNECT)
        client:slash("/dq")
        local W = client.ns.WindowParts
        local card = W.slots[1]
        W.paintPlace(card, { role = "D", invite = { name = "Zephy Rin", left = 25 } },
            { width = 100, layout = { distance = true, quests = true } })
        local function middle()
            return -math.floor((card.placeHeight - (12 + 15)) / 2)
        end
        assert.are.equal(middle(), card.lines[1].point[5])
        W.paintPlace(card, { role = "D", name = "Swole Mcg", classToken = "WARRIOR" }, { width = 100, layout = {} })
        assert.are.equal("DPS", card.lines[2].text)
        assert.are.equal(middle(), card.lines[1].point[5])
        W.paintPlace(card, { role = "H", name = "Zephy Rin", classToken = "PRIEST", specIndex = 3 },
            { width = 100, layout = {} })
        assert.are.equal("Shadow", card.lines[2].text)
        W.paintPlace(card, { role = "D", name = "Swole Mcg", classToken = "WARRIOR", distance = 120, quests = 3 },
            { width = 100, layout = { distance = true, quests = true } })
        assert.are.equal(middle(), card.lines[1].point[5])
        assert.are.same({ "BOTTOMRIGHT", "BOTTOMRIGHT" }, { card.quests.point[1], card.quests.point[3] })
        assert.are.same({ "BOTTOMLEFT", "BOTTOMLEFT" }, { card.distance.point[1], card.distance.point[3] })
        assert.are.equal(card.quests.point[5], card.distance.point[5])
        assert.is_true(card.distance.point[4] + card.distance.width + card.quests.width + 6 <= card.placeWidth)
        local _, nameSize = client.ns.DS:GetFont("body"):GetFont()
        assert.are.equal(nameSize - 2, card.distance.fontSize)
        assert.are.equal(nameSize - 2, card.quests.fontSize)
        assert.are.equal(nameSize - 1, card.lines[2].fontSize)
        W.paintPlace(card, { role = "D", name = "No Addon", classToken = "WARRIOR", distance = 120, quests = "none" },
            { width = 100, layout = { distance = true, quests = true } })
        assert.is_false(card.quests.shown)
        assert.are.equal("BOTTOMLEFT", card.distance.point[1])
    end)

    it("lets the filler invite only players of a wished class for that place", function()
        local world = World.new()
        world:list("Listed Heal", "H", 799, 20, 300)
        for _, listed in ipairs({ { "Rogue A", "ROGUE", 400 }, { "Rogue B", "ROGUE", 300 }, { "Mage C", "MAGE", 100 },
            { "Rogue D", "ROGUE", 200 } }) do
            world:list(listed[1], "D", 799, 20, listed[3])
            world.listings[#world.listings].class = listed[2]
        end
        local client = leader(world)
        client.ns.charDb.wantsLead = true
        client.ns.charDb.compose = { masks = { 0, 0, 64, 64, 0 } }
        client:slash("/dq join tank dm")
        client:slash("/dq fill")
        world:advance(3)
        table.sort(client.invites)
        assert.are.same({ "Listed Heal", "Mage C", "Rogue A" }, client.invites)
    end)

    it("lets the filler take another wished class before a second of one, without waiting for it", function()
        local world = World.new()
        world:list("Listed Heal", "H", 799, 20, 300)
        for _, listed in ipairs({ { "Lock A", "WARLOCK", 400 }, { "Lock B", "WARLOCK", 300 },
            { "Rogue D", "ROGUE", 200 }, { "Mage C", "MAGE", 100 } }) do
            world:list(listed[1], "D", 799, 20, listed[3])
            world.listings[#world.listings].class = listed[2]
        end
        local client = leader(world, nil, true)
        client.ns.charDb.wantsLead = true
        client.ns.charDb.compose = { masks = { 0, 0, 192, 192, 0 } }
        client:slash("/dq join tank dm")
        client:slash("/dq fill")
        world:advance(3)
        table.sort(client.invites)
        assert.are.same({ "Listed Heal", "Lock A", "Mage C", "Rogue D" }, client.invites)
        assert.is_true(client:logged("Passed over Lock B %(Warlock%) for a DPS place"))
    end)

    it("does not log a player left out by the wishes as passed over for another class", function()
        local world = World.new()
        world:list("Mage C", "D", 799, 20, 100)
        world.listings[#world.listings].class = "MAGE"
        world:list("Rogue D", "D", 799, 20, 400)
        world.listings[#world.listings].class = "ROGUE"
        local client = leader(world, nil, true)
        client.ns.charDb.wantsLead = true
        client.ns.charDb.compose = { masks = { 0, 0, 64, 64, 64 } }
        client:slash("/dq join tank dm")
        client:slash("/dq fill")
        world:advance(3)
        assert.are.same({ "Mage C" }, client.invites)
        assert.is_false(client:logged("Passed over Rogue D"))
    end)

    it("sends the place of an invite still out without a wish, so the queue can count it", function()
        local world = World.new()
        world:list("Mage C", "D", 799, 20, 100)
        world.listings[#world.listings].class = "MAGE"
        local client = leader(world)
        client.ns.charDb.wantsLead = true
        client.ns.charDb.compose = { masks = { 0, 0, 64, 64, 64 } }
        client:slash("/dq join tank dm")
        client:slash("/dq fill")
        world:advance(3)
        assert.are.same({ "Mage C" }, client.invites)
        world:advance(5)
        local entry = client.ns.engine.myEntry
        assert.are.equal("D", entry.reserved)
        assert.are.equal("0:0.0.0.64.64", entry.compose)
        local free = {}
        for _, place in ipairs(client.ns.PartyCompose.freePlaces()) do
            free[#free + 1] = place.role .. place.mask
        end
        assert.are.same({ "H0", "D64", "D64" }, free)
    end)

    it("still queues, without the wishes, when they do not fit in the queue message", function()
        local world = World.new()
        local client = leader(world)
        client.ns.charDb.wantsLead = true
        client.ns.charDb.compose = { masks = { 0, 0, 64, 0, 0 } }
        local Protocol = client.ns.Protocol
        local encode = Protocol.encode
        Protocol.encode = function(msg, space)
            if msg.kind == "queue" and msg.compose then
                return nil, "message too long"
            end
            return encode(msg, space)
        end
        client:slash("/dq join tank dm")
        Protocol.encode = encode
        local entry = client.ns.engine.myEntry
        assert.is_not_nil(entry)
        assert.is_nil(entry.compose)
        assert.is_true(client:logged("you queue without them"))
    end)

    it("lets the filler invite only a wished class next to a party member, as the queue entry says", function()
        local world = World.new()
        for _, listed in ipairs({ { "Warrior Dps", "WARRIOR", 400 }, { "Mage Dps", "MAGE", 300 },
            { "Rogue Dps", "ROGUE", 200 } }) do
            world:list(listed[1], "D", 799, 20, listed[3])
            world.listings[#world.listings].class = listed[2]
        end
        world:list("Listed Heal", "H", 799, 20, 100)
        local client = leader(world)
        client.party, client.isLeader = { "Mage Friend" }, true
        client.partyClasses["Mage Friend"] = "MAGE"
        client.ns.charDb.compose = { masks = { 0, 0, 0, 64, 8 } }
        client:fire("GROUP_ROSTER_UPDATE")
        client:click("Button", "None")
        client:click("CheckButton", "The Deadmines")
        client:click("Button", "CREATE GROUP")
        assert.are.equal("0:0.0.0.64.8", client.ns.engine.myEntry.compose)
        client:slash("/dq fill")
        world:advance(3)
        table.sort(client.invites)
        assert.are.same({ "Listed Heal", "Mage Dps", "Rogue Dps" }, client.invites)
    end)

    local function shamanLeader(world, opts)
        opts = opts or {}
        local client = world:addClient("Lead Player", { level = 20, class = "SHAMAN" })
        world:advance(CONNECT)
        if opts.masks then
            client.ns.charDb.compose = { masks = opts.masks }
        end
        client:slash("/dq")
        client:click("CheckButton", "Healer")
        client:click("CheckButton", "DPS")
        client:click("Button", "None")
        client:click("CheckButton", "The Deadmines")
        client:press("W")
        world:advance(1)
        client.party, client.isLeader = { "Tank Friend" }, true
        client.partyClasses["Tank Friend"] = "WARRIOR"
        client.roles["Tank Friend"] = "TANK"
        client:fire("GROUP_ROSTER_UPDATE")
        return client
    end

    local function seatOf(client)
        for place, person in pairs(client.ns.PartyCompose.seating()) do
            if person.self then
                return place
            end
        end
    end

    it("seats the builder as DPS while someone who could heal is looking, without Needed most", function()
        local world = World.new()
        world:list("Heal A", "H", 799, 20, 300)
        world:list("Dps A", "D", 799, 20, 100)
        local client = shamanLeader(world)
        assert.are.equal(3, seatOf(client))
        assert.are.equal("HDD", (client.ns.Filler.missingFor({ { name = "Lead Player", roles = "HD" },
            { name = "Tank Friend", roles = "T" } })))
        assert.is_false(client.ns.WindowParts.roleToggles.H.needed.shown)
        assert.is_false(client.ns.WindowParts.roleToggles.D.needed.shown)
    end)

    it("seats the builder as healer when nobody looking could take the healer's place", function()
        local world = World.new()
        world:list("Dps A", "D", 799, 20, 100)
        local client = shamanLeader(world)
        assert.are.equal(2, seatOf(client))
    end)

    it("counts only the classes wished for a place, and never seats the builder where their class isn't", function()
        local world = World.new()
        world:list("Druid Heal", "H", 799, 20, 300)
        world.listings[#world.listings].class = "DRUID"
        local priestOnly = { 0, 16, 0, 0, 0 }
        local client = shamanLeader(world, { masks = priestOnly })
        assert.are.equal(3, seatOf(client))
        local shamanOk = { 0, 16 + 32, 0, 0, 0 }
        client.ns.charDb.compose = { masks = shamanOk }
        assert.are.equal(2, seatOf(client))
    end)

    it("keeps the builder's place once searching", function()
        local world = World.new()
        world:list("Dps A", "D", 799, 20, 100)
        local client = shamanLeader(world)
        assert.are.equal(2, seatOf(client))
        client:click("Button", "CREATE GROUP")
        world:list("Heal A", "H", 799, 20, 10)
        client:press("W")
        world:advance(1)
        assert.are.equal(2, seatOf(client))
    end)

    it("seats the leader by the roles ticked, not a role agreed for a group no longer followed", function()
        local world = World.new()
        local client = world:addClient("Lead Player", { level = 20, class = "SHAMAN" })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Healer")
        client:click("CheckButton", "DPS")
        client:press("W")
        world:advance(1)
        client.party, client.isLeader = { "Tank Friend" }, true
        client.partyClasses["Tank Friend"] = "WARRIOR"
        client.roles["Tank Friend"] = "TANK"
        client.ns.RoleSync.expect("Lead Player", "D")
        client:fire("GROUP_ROSTER_UPDATE")
        local seating = client.ns.PartyCompose.seating()
        assert.is_true(seating[2] and seating[2].self)
    end)

    it("forgets the roles agreed for a group once its run is ended or a new group is searched for", function()
        local world = World.new()
        local client = leader(world)
        client.ns.RoleSync.expect("Gone Dps", "D")
        client.ns.Run.endFollowing()
        assert.is_nil(client.ns.RoleSync.expected("Gone Dps"))
        client.ns.RoleSync.expect("Old Heal", "H")
        client.ns.Run.startOver()
        assert.is_nil(client.ns.RoleSync.expected("Old Heal"))
    end)

    it("takes the wish off the place of a player who joins in the role agreed, whatever WoW shows yet", function()
        local world = World.new()
        local client = leader(world)
        client.ns.charDb.wantsLead = true
        client.ns.charDb.compose = { masks = { 0, 16, 0, 0, 0 } }
        client:slash("/dq join tank dm")
        assert.are.equal("0:0.16.0.0.0", client.ns.engine.myEntry.compose)
        client.ns.RoleSync.expect("Druid Heal", "H")
        client.partyClasses["Druid Heal"] = "DRUID"
        client.roles["Druid Heal"] = "TANK"
        client:joins("Druid Heal")
        world:advance(1)
        assert.is_nil(client.ns.engine.myEntry.compose)
    end)

    it("keeps the party in step when the wishes no longer fit in the queue message", function()
        local world = World.new()
        local client = leader(world)
        client.ns.charDb.wantsLead = true
        client.ns.charDb.compose = { masks = { 0, 0, 0, 64, 0 } }
        client:slash("/dq join tank dm")
        local Protocol = client.ns.Protocol
        local encode = Protocol.encode
        Protocol.encode = function(msg, space)
            if msg.kind == "queue" and msg.compose and #msg.members > 1 then
                return nil, "message too long"
            end
            return encode(msg, space)
        end
        client.ns.RoleSync.expect("Friend One", "D")
        client:joins("Friend One")
        world:advance(1)
        Protocol.encode = encode
        local entry = client.ns.engine.myEntry
        assert.are.equal(2, #entry.members)
        assert.is_nil(entry.compose)
        assert.is_true(client:logged("you queue without them"))
    end)

    it("keeps the place a player was invited for once they join, so the other wishes stay", function()
        local world = World.new()
        world:list("Listed Heal", "H", 799, 20, 400)
        for _, listed in ipairs({ { "Rogue A", 300 }, { "Rogue B", 200 } }) do
            world:list(listed[1], "D", 799, 20, listed[2])
            world.listings[#world.listings].class = "ROGUE"
        end
        local client = leader(world)
        client.ns.charDb.wantsLead = true
        client.ns.charDb.compose = { masks = { 0, 0, 64, 0, 0 } }
        client:slash("/dq join tank dm")
        client:slash("/dq fill")
        world:advance(3)
        client:joins("Rogue A")
        world:advance(2)
        assert.are.equal("0:0.0.64.0.0", client.ns.engine.myEntry.compose)
        local free = {}
        for _, place in ipairs(client.ns.PartyCompose.freePlaces()) do
            free[#free + 1] = place.role .. place.mask
        end
        assert.are.same({ "D64" }, free)
        client:fire("PLAYER_LOGIN")
        assert.are.equal(4, client.ns.charDb.composeSeats["Rogue A"])
    end)

    it("does not send wishes again and again that did not fit in the queue message", function()
        local world = World.new()
        local client = leader(world)
        client.ns.charDb.wantsLead = true
        client.ns.charDb.compose = { masks = { 0, 0, 64, 0, 0 } }
        local Protocol = client.ns.Protocol
        local encode = Protocol.encode
        Protocol.encode = function(msg, space)
            if msg.kind == "queue" and msg.compose then
                return nil, "message too long"
            end
            return encode(msg, space)
        end
        client:slash("/dq join tank dm")
        local before = 0
        for _, text in ipairs(client.sent) do
            before = before + (text:find("^v2|Q|") and 1 or 0)
        end
        world:advance(60)
        Protocol.encode = encode
        local after = 0
        for _, text in ipairs(client.sent) do
            after = after + (text:find("^v2|Q|") and 1 or 0)
        end
        assert.is_true(after - before <= 1, (after - before) .. " queue messages sent")
    end)

    it("brings the wished class from the Forever Groups queue", function()
        local world = World.new()
        local lead = world:addClient("Lead Player", { level = 20, class = "WARRIOR" })
        local others = {}
        for i, player in ipairs({ { "Heal Er", "PRIEST", "healer" }, { "Rogue One", "ROGUE", "dps" },
            { "Rogue Two", "ROGUE", "dps" }, { "Rogue Three", "ROGUE", "dps" }, { "Mage Four", "MAGE", "dps" } }) do
            others[i] = { client = world:addClient(player[1], { level = 20, class = player[2] }), role = player[3] }
        end
        world:advance(CONNECT)
        lead.ns.charDb.wantsLead = true
        lead.ns.engine:setLead(true)
        lead.ns.charDb.compose = { masks = { 0, 0, 64, 0, 0 } }
        lead:slash("/dq join tank dm")
        for _, other in ipairs(others) do
            other.client:slash("/dq join " .. other.role .. " dm")
        end
        world:advance(15)
        local proposal = lead.ns.engine.proposals[lead.ns.engine.myProposalKey]
        assert.is_not_nil(proposal)
        local names = {}
        for _, member in ipairs(proposal.members) do
            names[#names + 1] = member.name
        end
        table.sort(names)
        assert.are.same({ "Heal Er", "Lead Player", "Mage Four", "Rogue One", "Rogue Three" }, names)
        assert.are.equal("Lead Player", proposal.leader)
    end)

    it("fades players in Who is looking whose class has no free place", function()
        local world = World.new()
        world:list("Rogue A", "D", 799, 20, 300)
        world.listings[#world.listings].class = "ROGUE"
        world:list("Mage B", "D", 799, 20, 200)
        world.listings[#world.listings].class = "MAGE"
        local client = leader(world)
        client:click("Button", LEAD)
        client.ns.charDb.compose = { masks = { 0, 0, 64, 64, 64 } }
        client:press("W")
        world:advance(1)
        assert.is_true(client.ns.QueueWindow.isShown())
        client.ns.QueueWindow.refresh()
        local rogue, mage = client:findText("^Rogue A$"), client:findText("^Mage B$")
        assert.is_not_nil(rogue)
        assert.are.equal(0.4, rogue.parent.alpha)
        assert.are.equal(1, mage.parent.alpha)
    end)

    it("drops everything of leading when the player goes back to joining", function()
        local world = World.new()
        world:listGroup("Group Lead", 799, { T = 1, H = 0, D = 1 })
        local client = leader(world)
        client:click("Button", LEAD)
        client.ns.charDb.compose = { masks = { 0, 0, 64, 0, 0 } }
        client:click("CheckButton", "Limit levels")
        assert.is_not_nil(client:find("Button", "CREATE GROUP"))
        client:click("Button", "Join")
        assert.is_nil(client.ns.charDb.wantsLead)
        assert.is_false(client.ns.WindowParts.ui.composeTitle.shown)
        assert.is_nil(client:find("CheckButton", "Limit levels"))
        client:click("Button", "FIND GROUP")
        local entry = client.ns.engine.myEntry
        assert.is_nil(entry.lead)
        assert.is_nil(entry.compose)
        assert.is_nil(entry.levels)
        world:advance(2)
        local asked = false
        for _, w in ipairs(client.whispers) do
            asked = asked or w.target == "Group Lead"
        end
        assert.is_true(asked)
        assert.are.same({ 0, 0, 64, 0, 0 }, client.ns.charDb.compose.masks)
        assert.is_true(client.ns.charDb.levelsOn)
    end)

    it("fills the content box exactly, the same margin on both sides", function()
        local world = World.new()
        local client = leader(world)
        local W = client.ns.WindowParts
        assert.are.equal(W.PAD, W.WIDTH - W.RIGHT)
        for _, count in ipairs({ 3, 5 }) do
            local columns = W.columns(count, W.SPACE.ml)
            assert.are.equal(W.PAD, columns[1].x)
            assert.are.equal(W.RIGHT, columns[count].x + columns[count].width)
        end
        client:click("Button", LEAD)
        assert.are.equal(W.columns(5, W.SPACE.ml)[5].x, W.composeCards[5].point[4])
        local tank = client:find("CheckButton", "Tank")
        assert.are.equal(W.PAD, tank.point[4])
    end)
end)

describe("a queue message too long for the language", function()
    local function tooLongWith(client, test)
        local Protocol = client.ns.Protocol
        local encode = Protocol.encode
        Protocol.encode = function(msg, space)
            if msg.kind == "queue" and msg.language and test(msg) then
                return nil, "message too long"
            end
            return encode(msg, space)
        end
        return function()
            Protocol.encode = encode
        end
    end

    local function queueMessages(client)
        local count = 0
        for _, text in ipairs(client.sent) do
            count = count + (text:find("^v2|Q|") and 1 or 0)
        end
        return count
    end

    it("still queues, without the language, and does not send it again and again", function()
        local world = World.new()
        local client = leader(world)
        local restore = tooLongWith(client, function()
            return true
        end)
        client:slash("/dq join tank dm")
        local entry = client.ns.engine.myEntry
        assert.is_not_nil(entry)
        assert.is_nil(entry.language)
        assert.is_true(client:logged("grouped with players of any language"))
        local before = queueMessages(client)
        world:advance(60)
        restore()
        assert.is_true(queueMessages(client) - before <= 1)
    end)

    it("keeps the party in step without the language when it no longer fits", function()
        local world = World.new()
        local client = leader(world)
        client:slash("/dq join tank dm")
        assert.is_not_nil(client.ns.engine.myEntry.language)
        local restore = tooLongWith(client, function(msg)
            return #msg.members > 1
        end)
        client.ns.RoleSync.expect("Friend One", "D")
        client:joins("Friend One")
        world:advance(1)
        local entry = client.ns.engine.myEntry
        assert.are.equal(2, #entry.members)
        assert.is_nil(entry.language)
        local before = queueMessages(client)
        world:advance(60)
        restore()
        assert.is_true(queueMessages(client) - before <= 1)
    end)

    it("keeps its own language when the update does not fit even without it", function()
        local world = World.new()
        local client = leader(world)
        client:slash("/dq join tank dm")
        local language = client.ns.engine.myEntry.language
        assert.is_not_nil(language)
        local Protocol = client.ns.Protocol
        local encode = Protocol.encode
        Protocol.encode = function(msg, space)
            if msg.kind == "queue" and #msg.members > 1 then
                return nil, "message too long"
            end
            return encode(msg, space)
        end
        client.ns.RoleSync.expect("Friend One", "D")
        client:joins("Friend One")
        world:advance(1)
        Protocol.encode = encode
        assert.are.equal(language, client.ns.engine.myEntry.language)
        assert.are.equal(language, client.ns.engine.language)
    end)
end)

describe("the place cards", function()
    local function placeOf(cards, name)
        for _, card in ipairs(cards) do
            if card.shown and card.title.text == name then
                return card
            end
        end
    end

    local function heights(cards)
        local seen, count = {}, 0
        for _, card in ipairs(cards) do
            if card.shown and not seen[card.height] then
                seen[card.height], count = true, count + 1
            end
        end
        return count
    end

    it("share one height in a row, the class icon before the name", function()
        local world = World.new()
        local client = world:addClient("Lead Player", { level = 20, class = "WARRIOR",
            atlases = { ["classicon-warrior"] = true, ["classicon-mage"] = true } })
        world:advance(CONNECT)
        client:slash("/dq")
        client:click("CheckButton", "Tank")
        client.party, client.isLeader = { "Maximiliana Longname" }, true
        client.partyClasses["Maximiliana Longname"] = "MAGE"
        client:fire("GROUP_ROSTER_UPDATE")
        local W = client.ns.WindowParts
        client:click("Button", "CREATE GROUP")
        local cards = W.ui.groupPanel.cards
        local card = placeOf(cards, "Maximiliana Longname")
        assert.is_not_nil(card)
        assert.is_false(card.title.wordWrap)
        assert.is_true(card.nameIcon.shown)
        assert.are.equal("classicon-mage", card.nameIcon.icon.atlas)
        assert.is_true(card.nameIcon.point[4] < card.title.point[4])

        client:click("Button", "STOP SEARCHING")
        assert.are.equal(1, heights(W.composeCards))
        local friend
        for _, place in ipairs(W.composeCards) do
            if place.shown and place.title.text == "Maximiliana Longname" then
                friend = place
            end
        end
        assert.is_not_nil(friend)
        assert.are.equal("MAGE", friend.nameIcon.classFile)
        assert.is_true(friend.nameIcon.point[4] < friend.title.point[4])
    end)
end)
