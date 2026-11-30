local GroupSize = require("core.groupsize")

local RAID, PARTY = GroupSize.RAID, GroupSize.PARTY

describe("group size", function()
    it("makes Upper Blackrock Spire a group of ten and every other dungeon a party", function()
        assert.are.equal(RAID, GroupSize.forDungeon("29"))
        assert.are.equal(PARTY, GroupSize.forDungeon("28"))
        assert.are.equal(PARTY, GroupSize.forDungeons({ "7", "28" }))
        assert.are.equal(RAID, GroupSize.forDungeons({ "29" }))
    end)

    it("opens two tanks, two healers, five DPS and a healer-or-DPS place in an empty group of ten", function()
        assert.are.same({ T = 2, H = 3, D = 5 }, GroupSize.open(RAID, {}))
        assert.are.same({ T = 2, H = 2, D = 6 }, GroupSize.open(RAID, {}, "D"))
        assert.is_true(GroupSize.flexOpen(RAID, {}))
    end)

    it("fills the healer-or-DPS place with a third healer or a sixth DPS", function()
        assert.are.same({ T = 0, H = 0, D = 0 }, GroupSize.open(RAID, { T = 2, H = 3, D = 5 }))
        assert.are.same({ T = 0, H = 0, D = 0 }, GroupSize.open(RAID, { T = 2, H = 2, D = 6 }))
        assert.is_false(GroupSize.flexOpen(RAID, { T = 1, H = 3, D = 1 }))
        assert.are.same({ T = 1, H = 0, D = 4 }, GroupSize.open(RAID, { T = 1, H = 3, D = 1 }))
        assert.are.same({ T = 0, H = 2, D = 0 }, GroupSize.open(RAID, { T = 2, D = 6 }))
    end)

    it("keeps a party at one tank, one healer and three DPS", function()
        assert.are.same({ T = 1, H = 0, D = 2 }, GroupSize.open(PARTY, { H = 1, D = 1 }))
        assert.is_false(GroupSize.flexOpen(PARTY, {}))
    end)

    it("leaves room for both tanks", function()
        assert.is_true(GroupSize.fits(RAID, { T = 2, H = 3, D = 5 }))
        assert.is_false(GroupSize.fits(RAID, { T = 1, H = 3, D = 6 }))
        assert.is_false(GroupSize.fits(RAID, { T = 3 }))
        assert.is_false(GroupSize.fits(PARTY, { D = 4 }))
    end)

    it("leaves a group of ten out of a list with other dungeons", function()
        assert.are.same({ "28", "7" }, GroupSize.apart({ "28", "29", "7" }))
        assert.are.same({ "29" }, GroupSize.apart({ "29" }))
    end)

    it("lists the places' roles, the healer-or-DPS place after the healers", function()
        assert.are.same({ "T", "H", "D", "D", "D" }, GroupSize.roles(PARTY))
        assert.are.same({ "T", "T", "H", "H", "H", "D", "D", "D", "D", "D" }, GroupSize.roles(RAID, "H"))
        assert.are.same({ "T", "T", "H", "H", "D", "D", "D", "D", "D", "D" }, GroupSize.roles(RAID, "D"))
    end)
end)
