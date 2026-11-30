local QuestMatch = require("core.questmatch")
local Compose = require("core.compose")

local NOW = 1000

local function entry(id, joinedAt, quests, extra)
    local made = { id = id, joinedAt = joinedAt, dungeons = quests,
        members = { { name = id, roles = "D", level = 20 } } }
    for key, value in pairs(extra or {}) do
        made[key] = value
    end
    return made
end

local function names(group)
    local list = {}
    for _, member in ipairs(group.members) do
        list[#list + 1] = member.name
    end
    table.sort(list)
    return list
end

local function wishes(masks)
    return Compose.encode({ untilAt = 0, masks = masks })
end

describe("a questing leader's places", function()
    it("set the group's size: players who join go with it whatever size their own quest log says", function()
        local groups = QuestMatch.findGroups({
            entry("Lead", 1, { "176-4" }, { lead = true }), entry("A", 2, { "176-3" }), entry("B", 3, { "176-3" }),
            entry("C", 4, { "176-3" }), entry("D", 5, { "176-3" }),
        }, nil, NOW)
        assert.are.equal(1, #groups)
        assert.are.equal("176-4", groups[1].dungeon)
        assert.are.same({ "A", "B", "C", "Lead" }, names(groups[1]))
        assert.are.equal("Lead", groups[1].leader)
    end)

    it("take players of another size who queued before the leader", function()
        local groups = QuestMatch.findGroups({
            entry("A", 1, { "176-3" }), entry("Lead", 2, { "176-2" }, { lead = true }),
        }, nil, NOW)
        assert.are.equal(1, #groups)
        assert.are.same({ "A", "Lead" }, names(groups[1]))
        local party = entry("P", 2, { "176-4" })
        party.members[2] = { name = "Q", roles = "D", level = 20 }
        groups = QuestMatch.findGroups({ entry("A", 1, { "176-3" }), party, entry("B", 3, { "176-3" }) }, nil, NOW)
        assert.are.equal(1, #groups)
        assert.are.same({ "A", "B", "P", "Q" }, names(groups[1]))
        assert.are.equal("P", groups[1].leader)
    end)

    it("keep a leader out of a group of another size", function()
        local groups = QuestMatch.findGroups({
            entry("A", 1, { "176-3" }), entry("B", 2, { "176-3" }), entry("Lead", 3, { "176-5" }, { lead = true }),
            entry("C", 4, { "176-3" }),
        }, nil, NOW)
        assert.are.equal(1, #groups)
        assert.are.equal("176-3", groups[1].dungeon)
        assert.are.same({ "A", "B", "C" }, names(groups[1]))
    end)

    it("only group players for the same quest", function()
        assert.are.same({}, QuestMatch.findGroups({
            entry("Lead", 1, { "176-2" }, { lead = true }), entry("A", 2, { "123-2" }),
        }, nil, NOW))
    end)

    it("take only the classes the leader chose, and wait without them", function()
        local priest = Compose.maskOf({ "PRIEST" })
        local leader = entry("Lead", 1, { "176-3" }, { lead = true, compose = wishes({ 0, priest, 0, 0, 0 }) })
        local groups = QuestMatch.findGroups({
            leader, entry("Warrior", 2, { "176-3" }, { spec = "WARRIOR1" }),
            entry("Mage", 3, { "176-3" }, { spec = "MAGE1" }), entry("Priest", 4, { "176-3" }, { spec = "PRIEST1" }),
        }, nil, NOW)
        assert.are.equal(1, #groups)
        assert.are.same({ "Lead", "Priest", "Warrior" }, names(groups[1]))
        assert.are.same({}, QuestMatch.findGroups({
            leader, entry("Warrior", 2, { "176-3" }, { spec = "WARRIOR1" }),
            entry("Mage", 3, { "176-3" }, { spec = "MAGE1" }),
        }, nil, NOW))
    end)

    it("check a proposal's players against the wishes for the group's size", function()
        local rules = Compose.decode(wishes({ Compose.maskOf({ "PRIEST" }), 0, 0, 0, 0 }))
        assert.is_true(QuestMatch.fitsWishes(rules, { {}, { class = "PRIEST" } }, "176-2"))
        assert.is_false(QuestMatch.fitsWishes(rules, { {}, { class = "MAGE" } }, "176-2"))
        assert.is_true(QuestMatch.fitsWishes(rules, { {}, { class = "MAGE" }, { class = "PRIEST" } }, "176-3"))
    end)
end)

describe("seating a questing leader's group", function()
    local priest = Compose.maskOf({ "PRIEST" })

    it("puts the party on places without a wish, so the wishes stay for those to come", function()
        local seat = Compose.seatQuest({ priest, 0, 0, 0, 0 }, {}, { { class = "WARRIOR" }, { class = "PRIEST" } }, {})
        assert.are.same({ 2, 3 }, seat.seats)
        assert.are.equal(5, seat.size)
        assert.are.same({ priest, 0, 0, 0, 0 }, seat.wire)
    end)

    it("leaves closed places out of the group's size and its wishes", function()
        local seat = Compose.seatQuest({ 0, 0, priest, 0, 0 }, { [4] = true, [5] = true }, { { class = "MAGE" } }, {})
        assert.are.equal(3, seat.size)
        assert.are.same({ 0, 0, priest, 0, 0 }, seat.wire)
        assert.are.equal(2, #seat.free)
    end)

    it("opens a closed place again for a party bigger than the open places", function()
        local seat = Compose.seatQuest({}, { [2] = true, [3] = true, [4] = true, [5] = true },
            { { class = "MAGE" }, { class = "ROGUE" } }, {})
        assert.are.equal(2, seat.size)
        assert.are.same({ 1, 2 }, seat.seats)
    end)

    it("seats an invited player on the wished place their class fits", function()
        local seat = Compose.seatQuest({ 0, priest, 0, 0, 0 }, {}, { { class = "MAGE" } }, { { class = "PRIEST" } })
        assert.are.same({ 2 }, seat.coming)
        assert.are.same({ 0, 0, 0, 0, 0 }, seat.wire)
    end)
end)
