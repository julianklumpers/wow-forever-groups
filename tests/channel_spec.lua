local World = require("tests.helpers.wowmock")

local CONNECT = 12

local function name(client)
    return client.ns.Comm.CHANNEL
end

local function state(world, client)
    return world:channel(name(client), client.shard)
end

local function warnings(client, pattern)
    local count = 0
    for _, line in ipairs(client.ns.db.log or {}) do
        if line:find("%[WARN%]") and line:find(pattern) then
            count = count + 1
        end
    end
    return count
end

describe("the Forever Groups channel", function()
    it("is joined with its password; the first player owns it and the next gets in", function()
        local world = World.new()
        local first = world:addClient("First Player")
        local second = world:addClient("Second Player")
        world:advance(CONNECT)
        local channel = state(world, first)
        assert.are.equal(2, #channel.members)
        assert.are.equal("First Player", channel.owner)
        assert.is_not_nil(channel.password)
        assert.is_not_nil(second.channels[name(second)])
        assert.are.equal("Second Player", second.ns.selfName)
    end)

    it("keeps out a join without the password", function()
        local world = World.new()
        local first = world:addClient("First Player")
        world:advance(CONNECT)
        local stranger = world:addClient("Stranger Danger")
        stranger.env.JoinTemporaryChannel(name(first))
        assert.is_nil(stranger.channels[name(first)])
        world:advance(CONNECT)
        assert.is_not_nil(stranger.channels[name(first)])
    end)

    it("has a name and password that are not written plainly in the addon's files", function()
        local world = World.new()
        local client = world:addClient("First Player")
        world:advance(CONNECT)
        local secrets = { name(client), state(world, client).password }
        for _, dir in ipairs({ "wow", "core" }) do
            local list = io.popen('find ' .. dir .. ' -name "*.lua"')
            for path in list:lines() do
                local file = assert(io.open(path))
                local text = file:read("*a")
                file:close()
                for _, secret in ipairs(secrets) do
                    assert.is_nil(text:find(secret, 1, true), path)
                end
            end
            list:close()
        end
    end)

    it("says why it could not join, and tries again later, waiting longer each time", function()
        local world = World.new()
        local client = world:addClient("Banned Player")
        client.joinRefused = "BANNED"
        world:advance(7)
        assert.are.equal(1, client.joinAttempts)
        assert.are.equal(1, warnings(client, "Could not join the Forever Groups channel: you are banned from it%. "
            .. "Trying again in 0:30%. Until then Forever Groups works through WoW's Group Finder only%."))
        local connection = client.ns.Comm.connection()
        assert.are.equal("failed", connection.state)
        assert.truthy(connection.detail:find("could not join the channel: you are banned from it", 1, true))
        world:advance(31)
        assert.are.equal(2, client.joinAttempts)
        world:advance(57)
        assert.are.equal(2, client.joinAttempts)
        world:advance(3)
        assert.are.equal(3, client.joinAttempts)
        assert.are.equal(1, warnings(client, "you are banned from it"))
        client.joinRefused = nil
        world:advance(125)
        assert.is_not_nil(client.channels[name(client)])
        assert.is_true(client:said("Connected to the Forever Groups channel again%."))
        assert.are.equal("connected", client.ns.Comm.connection().state)
    end)

    it("tries again later when joining raises an error", function()
        local world = World.new()
        local client = world:addClient("Unlucky Player")
        local join = client.env.JoinTemporaryChannel
        client.env.JoinTemporaryChannel = function()
            client.env.JoinTemporaryChannel = join
            error("client hiccup")
        end
        world:advance(7)
        assert.is_nil(client.channels[name(client)])
        assert.are.equal(1, warnings(client, "Could not join the Forever Groups channel: joining the channel failed%."))
        world:advance(31)
        assert.is_not_nil(client.channels[name(client)])
    end)

    it("does not promise the Group Finder when it is turned off", function()
        local world = World.new()
        local client = world:addClient("Banned Player")
        client.ns.db.noGroupFinder = true
        client.joinRefused = "BANNED"
        world:advance(7)
        assert.are.equal(1, warnings(client, "Could not join the Forever Groups channel: you are banned from it%. "
            .. "Trying again in 0:30%.$"))
        assert.is_nil(client.ns.Comm.connection().detail:find("Group Finder", 1, true))
    end)

    for _, code in ipairs({ "BANNED", "WRONG_PASSWORD", true }) do
        it("still fills a group from the Group Finder while the channel refuses it (" .. tostring(code) .. ")",
            function()
                local world = World.new()
                local tank = world:addClient("Tanky Mctank", { level = 20, beforeLogin = function(c)
                    c.joinRefused = code
                end })
                for _, lister in ipairs({ { "Listed Heal", "H" }, { "Listed Dps", "D" }, { "Listed Dpstwo", "D" },
                    { "Listed Dpsthree", "D" } }) do
                    world:list(lister[1], lister[2], 799, 20, 300)
                end
                world:advance(40)
                assert.are.equal("Tanky Mctank", tank.ns.selfName)
                tank:slash("/dq")
                tank:click("CheckButton", "Tank")
                tank:click("Button", "None")
                tank:click("CheckButton", "The Deadmines")
                tank:click("Button", "FIND GROUP")
                world:advance(5)
                assert.is_true(#tank.invites > 0)
            end)
    end

    it("calls a join WoW never answers 'WoW did not answer'", function()
        local world = World.new()
        local client = world:addClient("Silent Player")
        client.joinRefused = true
        world:advance(25)
        assert.are.equal(1, warnings(client, "Could not join the Forever Groups channel: WoW did not answer%."))
        assert.truthy(client.ns.Diagnostics.report():find("not joined after attempt 1 %(WoW did not answer%)"))
    end)

    it("joins again when WoW puts it out of the channel", function()
        local world = World.new()
        local client = world:addClient("Kicked Player")
        world:advance(CONNECT)
        local channel = name(client)
        client.env.LeaveChannelByName(channel)
        world:channelNotice({ client }, "CHAT_MSG_CHANNEL_NOTICE", channel, "YOU_LEFT")
        world:advance(1)
        assert.is_nil(client.channels[channel])
        world:advance(7)
        assert.is_not_nil(client.channels[channel])
    end)

    -- Report 0.35.1: in Warsong Gulch JoinTemporaryChannel was ADDON_ACTION_BLOCKED, five times, pcall or not.
    it("does not join or leave inside a battleground, and joins once out of it", function()
        local world = World.new()
        local client = world:addClient("Pvp Player")
        world:advance(CONNECT)
        local channel = name(client)
        local attempts = client.joinAttempts
        local left = 0
        local leave = client.env.LeaveChannelByName
        client.env.LeaveChannelByName = function(...)
            left = left + 1
            return leave(...)
        end
        client.inInstance, client.instanceType = true, "pvp"
        client:fire("PLAYER_ENTERING_WORLD", false, false)
        client.channelDead = true
        client.ns.Version.announce()
        world:advance(120)
        assert.are.equal(0, left)
        world:channelNotice({ client }, "CHAT_MSG_CHANNEL_NOTICE", channel, "YOU_LEFT")
        world:advance(600)
        assert.are.equal(attempts, client.joinAttempts)
        assert.are.equal(0, left)
        assert.are.equal("paused", client.ns.Comm.connection().state)
        assert.are.equal(0, warnings(client, "Could not join"))
        client.inInstance, client.instanceType = false, nil
        client.channelDead = false
        client:fire("PLAYER_ENTERING_WORLD", false, false)
        world:advance(CONNECT)
        assert.are.equal(attempts + 1, client.joinAttempts)
        assert.is_not_nil(client.channels[channel])
        assert.are.equal("connected", client.ns.Comm.connection().state)
    end)

    it("keeps WoW's notices about it and the old channel out of the chat, and only those", function()
        local world = World.new()
        local client = world:addClient("First Player")
        world:advance(CONNECT)
        for _, event in ipairs({ "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER" }) do
            local filter = client.chatFilters[event] and client.chatFilters[event][1]
            assert.is_not_nil(filter, event)
            assert.is_true(filter(nil, event, "PASSWORD_CHANGED", "Bad Owner", "", "6. x", "", "", 0, 6,
                name(client)))
            assert.is_true(filter(nil, event, "YOU_CHANGED", "", "", "7. ForeverGroupsNet", "", "", 0, 7,
                "ForeverGroupsNet"))
            assert.is_false(filter(nil, event, "YOU_CHANGED", "", "", "1. General", "", "", 0, 1, "General"))
        end
    end)

    it("shows the attempts, WoW's answers and the owner in the bug report and self-test", function()
        local world = World.new()
        local client = world:addClient("First Player")
        world:advance(CONNECT)
        local report = client.ns.Diagnostics.report()
        assert.truthy(report:find("Channel " .. name(client) .. ": 1 join attempts", 1, true))
        assert.truthy(report:find("joined as /6 %(attempt 1%)"))
        assert.truthy(report:find("WoW: YOU_CHANGED", 1, true))
        assert.truthy(report:find("/6 as First Player, you own it", 1, true))
    end)
end)

describe("the channel's owner", function()
    local function two()
        local world = World.new()
        local owner = world:addClient("First Player")
        local member = world:addClient("Second Player")
        world:advance(CONNECT)
        return world, owner, member
    end

    it("is found also when WoW fills the roster late", function()
        local world = World.new()
        local owner = world:addClient("First Player")
        owner.rosterEmpty = 4
        world:advance(CONNECT + 10)
        assert.is_true(owner.ns.ChannelGuard.isOwner())
    end)

    it("follows a change of owner also while the demo runs", function()
        local world, owner, member = two()
        member.ns.db.tourSeen = true
        member.ns.Demo.start()
        assert.is_true(member.ns.Demo.isOn())
        owner.env.LeaveChannelByName(name(owner))
        world:advance(1)
        member.ns.Demo.stop()
        assert.is_true(member.ns.ChannelGuard.isOwner())
        world:foreignPassword(name(member), "open sesame", "Bad Owner")
        world:advance(11)
        assert.are_not.equal("open sesame", state(world, member).password)
    end)

    it("puts the password back when someone else changes it; another member leaves it", function()
        local world, owner, member = two()
        local password = state(world, owner).password
        local sets = owner.passwordSets
        world:foreignPassword(name(owner), "open sesame", "Bad Owner")
        world:advance(10)
        assert.are.equal(password, state(world, owner).password)
        assert.are.equal(sets + 1, owner.passwordSets)
        assert.is_nil(member.passwordSets)
        assert.is_true(owner:logged("channel: password set %(changed by Bad Owner%)"))
    end)

    it("puts it back too when the owner changes it by hand, at most once per 10 seconds", function()
        local world, owner = two()
        local password = state(world, owner).password
        world:advance(20)
        local sets = owner.passwordSets
        owner.env.SetChannelPassword(name(owner), "by hand")
        world:advance(1)
        assert.are.equal(password, state(world, owner).password)
        assert.are.equal(sets + 2, owner.passwordSets)
        world:foreignPassword(name(owner), "again", "Bad Owner")
        world:advance(1)
        assert.are.equal("again", state(world, owner).password)
        world:advance(10)
        assert.are.equal(password, state(world, owner).password)
    end)

    it("does not keep resetting its own password when WoW names the owner by the first name only", function()
        local world = World.new()
        local owner = world:addClient("First Player")
        owner.firstNameNotices = true
        world:addClient("Second Player")
        world:advance(CONNECT)
        local sets = owner.passwordSets
        world:advance(60)
        assert.are.equal(sets, owner.passwordSets)
    end)

    it("lifts a ban and takes moderator away from the others", function()
        local world, owner, member = two()
        world:foreignBan(name(owner), "Some Player", "Bad Owner")
        world:foreignModerator(name(owner), "Second Player")
        world:advance(4)
        assert.are.same({ "unban Some Player", "unmoderator Second Player" }, owner.channelCalls)
        assert.is_nil(member.channelCalls)
        assert.is_nil(state(world, owner).bans["Some Player"])
        assert.is_nil(state(world, owner).moderators["Second Player"])
    end)

    it("passes on to a member, who then guards the password", function()
        local world, owner, member = two()
        owner.env.LeaveChannelByName(name(owner))
        world:advance(1)
        assert.are.equal("Second Player", member.ns.ChannelGuard.owner())
        assert.is_true(member.ns.ChannelGuard.isOwner())
        assert.are.equal(1, member.passwordSets)
        world:foreignPassword(name(member), "open sesame", "Bad Owner")
        world:advance(11)
        assert.are.equal(2, member.passwordSets)
        assert.are.equal(state(world, owner).password, state(world, member).password)
    end)

    it("is no one at times; then nobody guards and nothing breaks", function()
        local world, owner, member = two()
        world.ownerStays = true
        owner.env.LeaveChannelByName(name(owner))
        world:advance(1)
        member.ns.ChannelGuard.onJoined()
        world:advance(3)
        assert.are.equal(false, member.ns.ChannelGuard.owner())
        world:foreignPassword(name(member), "open sesame", "Bad Owner")
        world:advance(11)
        assert.is_nil(member.passwordSets)
        assert.truthy(member.ns.Diagnostics.report():find("no owner", 1, true))
    end)
end)

describe("a party member on another channel", function()
    local function party(world, a, b)
        a.party, b.party = { b.name }, { a.name }
        a.isLeader = true
        a:fire("GROUP_ROSTER_UPDATE")
        b:fire("GROUP_ROSTER_UPDATE")
        world:advance(2)
    end

    local function noted(client, who)
        local n = 0
        for _, line in ipairs(client.ns.db.log or {}) do
            n = n + (line:find(who .. " runs Forever Groups but is not on our channel", 1, true) and 1 or 0)
        end
        return n
    end

    it("is noted once in the log, not in the chat", function()
        local world = World.new()
        local me = world:addClient("Roos Bieff")
        local other = world:addClient("Mexy Tem")
        other.shard = "2"
        world:advance(CONNECT)
        party(world, me, other)
        local members = me.ns.Party.members
        me.ns.Party.members = function()
            return nil
        end
        world:advance(61)
        me.ns.Party.members = members
        world:advance(359)
        assert.are.equal(0, noted(me, "Mexy Tem"))
        world:advance(120)
        assert.are.equal(1, noted(me, "Mexy Tem"))
        assert.is_false(me:said("Mexy Tem"))
        world:advance(600)
        assert.are.equal(1, noted(me, "Mexy Tem"))
    end)

    it("is not noted when they went offline but stay in the party", function()
        local world = World.new()
        local me = world:addClient("Roos Bieff")
        local other = world:addClient("Kruugor Deathhowl")
        world:advance(CONNECT)
        party(world, me, other)
        world:advance(120)
        other.env.LeaveChannelByName(other.ns.Comm.CHANNEL)
        other:logout()
        me.offline["Kruugor Deathhowl"] = true
        world:advance(1200)
        assert.are.equal(0, noted(me, "Kruugor Deathhowl"))
    end)

    it("is not noted when they share the channel", function()
        local world = World.new()
        local me = world:addClient("Roos Bieff")
        local other = world:addClient("Kruugor Deathhowl")
        world:advance(CONNECT)
        party(world, me, other)
        world:advance(900)
        assert.is_true(me.ns.Presence.isOnline("Kruugor Deathhowl"))
        assert.are.equal(0, noted(me, "Kruugor Deathhowl"))
    end)
end)

-- Asking players to log out and in does not get them to do it, so none of
-- this goes to the chat: the connection status says it.
describe("a player WoW moved to another server", function()
    local MOVED = "WoW moved you to another server; log out to the character screen and back in (/reload does not "
        .. "help)"

    local function quiet(client)
        for _, line in ipairs(client.chat) do
            assert.is_nil(line:find("Forever Groups channel", 1, true), line)
            assert.is_nil(line:find("another server", 1, true), line)
            assert.is_nil(line:find("/reload", 1, true), line)
        end
    end

    -- The bar says Connected (the Group Finder goes on); the detail says why.
    local function cutOff(client)
        local connection = client.ns.Comm.connection()
        assert.are.equal("connected", connection.state)
        assert.truthy(connection.detail:find("WoW cut you off from the Forever Groups channel", 1, true),
            connection.detail)
        assert.is_true(client.ns.Comm.isDead())
    end

    local function back(client)
        assert.are.equal("connected", client.ns.Comm.connection().state)
        assert.is_false(client.ns.Comm.isDead())
        assert.is_nil(client.ns.Comm.connection().detail:find("cut you off", 1, true))
    end

    -- 2026-11-29: Kruugor invited Brad, WoW moved Brad to Kruugor's server, and
    -- from then on nothing of the channel reached Brad, not even his own messages.
    local function invitedAndMoved()
        local world = World.new()
        local leader = world:addClient("Kruugor Deathhowl")
        local brad = world:addClient("Brad Totempaal")
        world:advance(CONNECT)
        brad:invitedBy(leader.name)
        brad.env.AcceptGroup()
        brad.channelDead = true
        leader.party = { brad.name }
        leader.isLeader = true
        leader:fire("GROUP_ROSTER_UPDATE")
        return world, leader, brad
    end

    it("notices within 25 seconds of the invite, joins again unasked, then shows the fix in the status only",
        function()
            local world, leader, brad = invitedAndMoved()
            local attempts = brad.joinAttempts
            world:advance(25)
            assert.is_true(brad:logged("dead %(our own messages do not come back%); leaving it, joining again in 10 s"))
            world:advance(11)
            assert.are.equal(attempts + 1, brad.joinAttempts)
            world:advance(60)
            cutOff(brad)
            brad.joinRefused = "YOU_LEFT"
            world:advance(900)
            cutOff(brad)
            brad.channelDead, brad.joinRefused = false, nil
            world:advance(320)
            back(brad)
            quiet(brad)
            quiet(leader)
        end)

    it("is back without a trace in the status when joining again brings the channel back", function()
        local world, _, brad = invitedAndMoved()
        for _ = 1, 60 do
            world:advance(1)
            if brad:logged("channel: dead %(") then
                break
            end
        end
        brad.channelDead = false
        world:advance(30)
        assert.is_true(brad:logged("our messages come through again"))
        back(brad)
        quiet(brad)
    end)

    it("takes WoW's INVALID_NAME while in the channel as the move (seen on leaving the group)", function()
        local world = World.new()
        local client = world:addClient("Brad Totempaal")
        world:advance(CONNECT)
        local attempts = client.joinAttempts
        world:channelNotice({ client }, "CHAT_MSG_CHANNEL_NOTICE_USER", name(client), "INVALID_NAME")
        world:advance(1)
        assert.is_nil(client.channels[name(client)])
        assert.is_true(client:logged("dead %(WoW: INVALID_NAME%)"))
        world:advance(11)
        assert.are.equal(attempts + 1, client.joinAttempts)
        assert.is_not_nil(client.channels[name(client)])
        world:advance(60)
        back(client)
    end)

    -- 2026-11-29 12:08: Brad left the group, WoW sent INVALID_NAME, and every
    -- join after it was refused until he logged out and in.
    it("keeps trying when every join after the move is refused, the fix in the status, never in the chat",
        function()
            local world = World.new()
            local client = world:addClient("Brad Totempaal")
            world:advance(CONNECT)
            client.joinRefused = "INVALID_NAME"
            client.refusalEvent = "CHAT_MSG_CHANNEL_NOTICE_USER"
            world:channelNotice({ client }, "CHAT_MSG_CHANNEL_NOTICE_USER", name(client), "INVALID_NAME")
            world:advance(12)
            cutOff(client)
            world:advance(600)
            assert.is_true(client.joinAttempts >= 4)
            client.joinRefused = nil
            world:advance(320)
            back(client)
            quiet(client)
        end)

    for _, case in ipairs({
        { code = "INVALID_NAME", event = "CHAT_MSG_CHANNEL_NOTICE_USER" },
        { code = "INVALID_NAME", event = "CHAT_MSG_CHANNEL_NOTICE" },
        { code = "YOU_LEFT", event = "CHAT_MSG_CHANNEL_NOTICE" },
    }) do
        it("takes " .. case.code .. " as " .. case.event .. " while joining as the move, not as no answer",
            function()
                local world = World.new()
                local client = world:addClient("Brad Totempaal")
                client.joinRefused = case.code
                client.refusalEvent = case.event
                world:advance(7)
                cutOff(client)
                assert.are.equal("Brad Totempaal", client.ns.selfName)
                assert.is_not_nil(client.ns.engine)
                assert.truthy(client.ns.Diagnostics.report():find("not joined after attempt 1 (" .. MOVED .. ")", 1,
                    true))
                quiet(client)
            end)
    end

    it("says Not connected, with the fix, when the Group Finder is turned off", function()
        local world, _, brad = invitedAndMoved()
        brad.ns.db.noGroupFinder = true
        world:advance(25)
        local connection = brad.ns.Comm.connection()
        assert.are.equal("failed", connection.state)
        assert.are.equal(MOVED, connection.detail)
        quiet(brad)
    end)

    it("still warns in the chat when WoW gives another reason", function()
        local world = World.new()
        local client = world:addClient("Brad Totempaal")
        client.joinRefused = "INVALID_NAME"
        world:advance(7)
        client.joinRefused = "BANNED"
        world:advance(31)
        assert.are.equal(1, warnings(client, "you are banned from it"))
        client.joinRefused = nil
        world:advance(65)
        assert.is_true(client:said("Connected to the Forever Groups channel again%."))
    end)

    it("joins again after a handshake without an answer, the fix in the status instead of /reload", function()
        local world = World.new()
        world:addClient("Other Player")
        world:advance(CONNECT)
        local client = world:addClient("Brad Totempaal")
        client.channelDead = true
        world:advance(65)
        assert.is_true(client:logged("dead %(no answer to the handshake%)"))
        world:advance(70)
        cutOff(client)
        assert.are.equal("Brad Totempaal", client.ns.selfName)
        assert.is_not_nil(client.ns.engine)
        client.channelDead = false
        world:advance(320)
        back(client)
        quiet(client)
    end)

    it("does not take an answer held up by a boss fight's lockdown for a dead channel", function()
        local world = World.new()
        local client = world:addClient("Boss Fighter")
        world:advance(CONNECT)
        client.channelDead = true
        client.ns.Version.announce()
        client.ns.Comm.flush()
        client.lockdown = true
        world:advance(180)
        client.channelDead = false
        client.lockdown = false
        world:advance(60)
        assert.is_false(client:logged("dead %("))
        back(client)
    end)

    it("starts one round of rejoining when WoW refuses the name during the handshake", function()
        local world = World.new()
        local client = world:addClient("Brad Totempaal")
        client.channelDead = true
        world:advance(8)
        world:channelNotice({ client }, "CHAT_MSG_CHANNEL_NOTICE_USER", name(client), "INVALID_NAME")
        world:advance(50)
        local dead = 0
        for _, line in ipairs(client.ns.db.log) do
            dead = dead + (line:find("channel: dead %(") and 1 or 0)
        end
        assert.are.equal(1, dead)
    end)

    it("never sounds the alarm while the channel works, through groups, queueing and quiet hours", function()
        local world = World.new()
        local a = world:addClient("Roos Bieff")
        local b = world:addClient("Mexy Tem")
        world:advance(CONNECT)
        a:slash("/fg join dps all")
        world:advance(600)
        b:invitedBy(a.name)
        b.env.AcceptGroup()
        a.party = { b.name }
        a:fire("GROUP_ROSTER_UPDATE")
        world:advance(1800)
        for _, client in ipairs({ a, b }) do
            assert.is_false(client:logged("dead %("), client.name)
            assert.are.equal(1, client.joinAttempts, client.name)
        end
    end)
end)

describe("players of an older version", function()
    local function oldPlayer(world)
        local old = world:addClient("Old Player", { version = "0.32.0" })
        old.ns.Comm.CHANNEL = "ForeverGroupsNet"
        local join = old.env.JoinTemporaryChannel
        old.env.JoinTemporaryChannel = function(channel)
            return join(channel)
        end
        old.env.SetChannelPassword = function() end
        return old
    end

    local function newPlayer(world, playerName, released)
        local client = world:addClient(playerName, { version = "0.33.0" })
        if released then
            client.ns.Comm.isDevCopy = function()
                return false
            end
        end
        return client
    end

    it("hear from two released copies in their channel that a newer version runs", function()
        local world = World.new()
        local old = oldPlayer(world)
        world:advance(CONNECT)
        local first = newPlayer(world, "First Player", true)
        local second = newPlayer(world, "Second Player", true)
        world:advance(CONNECT)
        assert.is_true(old:said("Forever Groups 0%.33%.0 is out %(you have 0%.32%.0%)%. Please update"))
        world:advance(10)
        assert.is_nil(first.channels.ForeverGroupsNet)
        assert.is_nil(second.channels.ForeverGroupsNet)
        assert.is_not_nil(first.channels[first.ns.Comm.CHANNEL])
        assert.truthy(first.ns.Diagnostics.report():find("told ForeverGroupsNet that version 0.33.0 runs", 1, true))
    end)

    it("hear nothing from the developer copy", function()
        local world = World.new()
        local old = oldPlayer(world)
        world:advance(CONNECT)
        newPlayer(world, "First Player", false)
        newPlayer(world, "Second Player", false)
        world:advance(CONNECT + 10)
        assert.is_false(old:said("is out"))
        assert.are.equal(1, #world:channel("ForeverGroupsNet").members)
    end)

    it("leaves the old channel also when WoW lets it in only after it gave up", function()
        local world = World.new()
        local client = newPlayer(world, "First Player", true)
        local join = client.env.JoinTemporaryChannel
        client.env.JoinTemporaryChannel = function(channel, password)
            if channel == "ForeverGroupsNet" then
                world:schedule(client, 12, function()
                    join(channel, password)
                end)
                return 0
            end
            return join(channel, password)
        end
        world:advance(30)
        assert.is_not_nil(client.channels.ForeverGroupsNet)
        world:advance(30)
        assert.is_nil(client.channels.ForeverGroupsNet)
        assert.truthy(client.ns.Diagnostics.report():find("could not get into ForeverGroupsNet", 1, true))
    end)
end)
