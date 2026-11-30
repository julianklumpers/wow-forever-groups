local Compose = require("core.compose")
local BgMatch = require("core.bgmatch")
local Protocol = require("core.protocol")

local function entry(id, joinedAt, roles, extra)
    local made = { id = id, joinedAt = joinedAt, dungeons = { "wsg-20" },
        members = { { name = id, roles = roles, level = 25 } } }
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

local function roleOf(group, name)
    for _, member in ipairs(group.members) do
        if member.name == name then
            return member.role
        end
    end
end

local priest = Compose.maskOf({ "PRIEST" })

describe("a battleground leader's places on the wire", function()
    it("count the free places per role and classes, and read back the same", function()
        local places = { { role = "D", mask = 0 }, { role = "H", mask = priest }, { role = "D", mask = 0 },
            { role = "T", mask = 0 } }
        local text = Compose.encodePlaces(places)
        assert.are.equal("B:T0.H" .. priest .. ".D0x2", text)
        local back = Compose.decodePlaces(text)
        assert.are.equal(4, #back)
        assert.are.equal("B:", Compose.encodePlaces({}))
        assert.are.same({}, Compose.decodePlaces("B:"))
    end)

    it("refuse what is not a place list", function()
        assert.is_nil(Compose.decodePlaces("B:X0"))
        assert.is_nil(Compose.decodePlaces("B:H99999"))
        assert.is_nil(Compose.decodePlaces("B:D0x16"))
        assert.is_nil(Compose.decodePlaces("B:D0x0"))
        assert.is_nil(Compose.decodePlaces("0:1.0.0.0.0"))
        assert.is_nil(Compose.decode("B:D0"))
    end)

    it("travel in a queue entry", function()
        local msg = Protocol.decode(Protocol.encode({ kind = "queue", joinedAt = 1, dungeons = { "wsg-20" },
            members = { { name = "Lead", roles = "D", level = 25 } }, compose = "B:H0x2.D0x7" }))
        assert.are.equal("B:H0x2.D0x7", msg.compose)
    end)
end)

describe("seating a battleground leader's group", function()
    it("puts a leader who heals on a healer place", function()
        local seat = Compose.seatPlaces({ { role = "D", mask = 0 }, { role = "H", mask = 0 } },
            { { roles = "HD", class = "PRIEST" } }, {})
        assert.are.same({ 2 }, seat.seats)
    end)

    it("puts a tank without a tank place on a DPS place, leaving the healer place free", function()
        local seat = Compose.seatPlaces({ { role = "H", mask = 0 }, { role = "D", mask = 0 } },
            { { roles = "T", class = "WARRIOR" } }, {})
        assert.are.same({ 2 }, seat.seats)
        assert.are.equal("H", seat.free[1].role)
    end)

    it("seats an invited player on the wished place their class fits", function()
        local seat = Compose.seatPlaces({ { role = "H", mask = 0 }, { role = "H", mask = priest } }, {},
            { { roles = "H", class = "PRIEST" } })
        assert.are.same({ 2 }, seat.coming)
    end)
end)

describe("the battleground queue under a leader's places", function()
    it("takes only players who fit a free place, each playing its role", function()
        local leader = entry("Lead", 1, "D", { lead = true, compose = "B:H" .. priest .. ".D0x8" })
        local groups = BgMatch.findGroups({
            leader, entry("Shaman", 2, "H", { spec = "SHAMAN3" }), entry("Druid", 3, "HD", { spec = "DRUID3" }),
            entry("Priest", 4, "HD", { spec = "PRIEST1" }), entry("Mage", 5, "D", { spec = "MAGE1" }),
        })
        assert.are.equal(1, #groups)
        assert.are.same({ "Druid", "Lead", "Mage", "Priest" }, names(groups[1]))
        assert.are.equal("D", roleOf(groups[1], "Druid"))
        assert.are.equal("H", roleOf(groups[1], "Priest"))
    end)

    it("leaves a healer out of a group without healer places", function()
        local groups = BgMatch.findGroups({
            entry("Lead", 1, "D", { lead = true, compose = "B:D0x9" }), entry("Healer", 2, "H", { spec = "PRIEST1" }),
        })
        assert.are.same({}, groups)
    end)

    it("never puts two leaders with places in one group", function()
        local groups = BgMatch.findGroups({
            entry("Lead", 1, "D", { lead = true, compose = "B:D0x9" }),
            entry("Other Lead", 2, "D", { lead = true, compose = "B:D0x9" }),
        })
        assert.are.same({}, groups)
    end)

    it("checks a proposal's other players against the free places, not the leader's own", function()
        local rules = BgMatch.activeWishes("B:H0")
        assert.is_true(BgMatch.fitsWishes(rules, { { role = "D", own = true }, { role = "H" } }))
        assert.is_false(BgMatch.fitsWishes(rules, { { role = "D", own = true }, { role = "D" } }))
        assert.is_nil(BgMatch.activeWishes("0:1.0.0.0.0"))
    end)
end)
