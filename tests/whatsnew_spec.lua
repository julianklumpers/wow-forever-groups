local World = require("tests.helpers.wowmock")

local function tocVersion()
    for line in io.lines("ForeverGroups.toc") do
        local version = line:match("^## Version: (%S+)")
        if version then
            return version
        end
    end
end

local function releasePoints(version)
    local count, inside = 0, false
    for line in io.lines("RELEASES.md") do
        if line:match("^## ") then
            inside = line == "## " .. version or line:sub(1, #version + 4) == "## " .. version .. " "
        elseif inside and line:match("^%- ") then
            count = count + 1
        end
    end
    return count
end

local function shown(client)
    local frame = client.env.ForeverGroupsWhatsNewFrame
    return frame ~= nil and frame.shown == true
end

describe("what's new", function()
    it("is about this version, with at most three points in each part", function()
        local client = World.new():addClient("Some Player", { level = 20 })
        local notes = client.ns.WhatsNew.NOTES
        assert.are.equal(tocVersion(), notes.version)
        assert.are.equal(notes.version, notes.covers[1])
        local points = 0
        for _, version in ipairs(notes.covers) do
            points = points + releasePoints(version)
        end
        assert.are.equal(points, notes.changes)
        assert.is_true(#notes.new <= 3 and #notes.improved <= 3 and #(notes.fixed or {}) <= 3)
        assert.is_true(#notes.new + #notes.improved + #(notes.fixed or {}) > 0)
    end)

    it("shows once after an update, a few seconds after logging in", function()
        local world = World.new()
        local client = world:addClient("Some Player", { level = 20, update = true })
        world:advance(2)
        assert.is_false(shown(client))
        world:advance(10)
        assert.is_true(shown(client))
        assert.is_not_nil(client:findText("^Forever Groups " .. tocVersion() .. "$"))
        assert.is_not_nil(client:findText("^NEW$"))
        assert.is_not_nil(client:findText("^Nearby only$"))
        assert.is_not_nil(client:findText("^Item levels$"))
        assert.is_not_nil(client:findText("^Waypoints only when you want them$"))
        assert.is_not_nil(client:findText("^FIXED$"))
        assert.is_not_nil(client:findText("^The Stockade for the Alliance$"))
        assert.is_not_nil(client:findText("^Notes stay$"))
        assert.is_not_nil(client:findText("^Tanks stay tanks$"))
        client:click("Button", "Got it")
        assert.is_false(shown(client))
        local again = world:addClient("Some Player", { level = 20, saved = client:logout() })
        world:advance(20)
        assert.is_false(shown(again))
    end)

    it("is not shown to a new player, and /fg changelog opens it any time", function()
        local world = World.new()
        local client = world:addClient("New Player", { level = 20, fresh = true })
        world:advance(20)
        assert.is_false(shown(client))
        client:slash("/fg changelog")
        assert.is_true(shown(client))
    end)

    it("waits for a fight to end", function()
        local world = World.new()
        local client = world:addClient("Some Player", { level = 20, update = true })
        client.env.InCombatLockdown = function()
            return true
        end
        world:advance(20)
        assert.is_false(shown(client))
        client.env.InCombatLockdown = function()
            return false
        end
        world:advance(10)
        assert.is_true(shown(client))
    end)
end)
