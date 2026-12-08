local _, ns = ...

local Dungeons = ns.Dungeons
local Fill = ns.Fill
local Input = ns.Input
local Log = ns.Log

-- While Forever Groups fills a group, it also lists that group in WoW's Group
-- Finder, so players browsing there can apply. A questing group waiting for
-- players is listed in its quest's zone instead, when no dungeon group needs
-- the listing (WoW allows one at a time). Applicants with a role the
-- group still needs are invited; the listing is removed when the group is
-- complete or filling stops. The exact CreateListing arguments differ between
-- WoW versions, so a few known shapes are tried.
local Listing = {}

local MAX_FAILURES = 3
local CONFIRM_TIME = 5

local ours = false
-- What our listing is for ("dungeon:799,800" or "quest:9001"), so a changed
-- target replaces it.
local listedKey
local listedAt
local failures = 0
local handled = {}
-- WoW keeps a listing over a /reload; charDb.listing says it is ours. It is
-- looked for during ADOPT_WAIT s, as WoW may tell a moment after login.
local ADOPT_WAIT = 10
local adopted = false
local adoptFrom

local function remember(key)
    if ns.charDb then
        ns.charDb.listing = key and { key = key } or nil
    end
end

local function call(name, ...)
    local fn = C_LFGList and C_LFGList[name]
    if type(fn) ~= "function" then
        return false, "missing"
    end
    return pcall(fn, ...)
end

local function isListed()
    local ok, listed = call("HasActiveEntryInfo")
    return ok and listed == true
end

local function activities()
    local ids = {}
    for _, id in ipairs(ns.Filler.dungeonIds()) do
        local dungeon = Dungeons.get(id)
        if dungeon and dungeon.lfg then
            ids[#ids + 1] = dungeon.lfg
        end
    end
    return ids
end

local function wantsDungeonListing()
    if not ns.Filler.isActive() or #activities() == 0 then
        return false
    end
    local view = ns.GroupView.status()
    return ns.Filler.stillNeeded() ~= "" and not (view and view.complete)
end

-- Leading a raid group past five, the player leads a raid (WoW's).
local function leadsRaid(state)
    return state == "raid" and UnitIsGroupLeader("player") and ns.RaidFinder.isLeading()
end

-- { ids, name } of what to list, or nil.
local function wanted()
    local state = ns.Party.state()
    if not ns.Features.listing() or failures >= MAX_FAILURES then
        return nil
    end
    if leadsRaid(state) then
        local raid = ns.RaidFinder.listing()
        return raid and { ids = { raid.activity }, name = raid.name, key = "raid:" .. raid.activity } or nil
    end
    if state ~= "solo" and state ~= "leader" then
        return nil
    end
    if wantsDungeonListing() then
        local id = ns.Filler.dungeon() or ns.Filler.dungeonIds()[1]
        local ids = activities()
        return { ids = ids, name = Dungeons.name(id), key = "dungeon:" .. table.concat(ids, ",") }
    end
    local quest = ns.QuestFinder.listing()
    if quest then
        return { ids = { quest.activity }, name = quest.name, key = "quest:" .. quest.activity }
    end
    local raid = ns.RaidFinder.listing()
    if raid then
        return { ids = { raid.activity }, name = raid.name, key = "raid:" .. raid.activity }
    end
    return nil
end

local function createListing()
    local target = wanted()
    if not target then
        return
    end
    local ids = target.ids
    local shapes = {
        { "table", function()
            return call("CreateListing", {
                activityIDs = ids, isAutoAccept = false, isPrivateGroup = false,
                generalPlaystyle = ns.Playstyle.listingValue(), isCrossFactionListing = false,
            })
        end },
        { "positional", function()
            return call("CreateListing", ids, 0, 0, false, false)
        end },
        { "activities only", function()
            return call("CreateListing", ids)
        end },
    }
    for _, shape in ipairs(shapes) do
        local ok, err = shape[2]()
        Log.debug("CreateListing (%s): %s", shape[1], ok and "ok" or tostring(err))
        if ok then
            ours, listedAt, listedKey = true, GetTime(), target.key
            remember(listedKey)
            Log.info("Your group is listed in WoW's Group Finder for %s.", target.name)
            return
        end
    end
    failures = MAX_FAILURES
    Log.debug("listing the group is not possible in this client")
end

local function removeListing()
    call("RemoveListing")
    ours, listedKey = false, nil
    remember(nil)
end

function Listing.tick()
    if not adopted and ns.charDb then
        adoptFrom = adoptFrom or GetTime()
        local saved = ns.charDb.listing
        local state = ns.Party.state()
        if not saved or type(saved.key) ~= "string"
            or (state ~= "solo" and state ~= "leader" and not leadsRaid(state)) then
            adopted = true
            remember(nil)
        elseif isListed() then
            adopted = true
            ours, listedKey, listedAt = true, saved.key, GetTime()
            Log.debug("the Group Finder listing from before the reload is ours (%s)", saved.key)
        elseif GetTime() - adoptFrom >= ADOPT_WAIT then
            adopted = true
            remember(nil)
        else
            return
        end
    end
    if ours and not isListed() and listedAt and GetTime() - listedAt > CONFIRM_TIME then
        -- The call went through but nothing was listed: WoW blocked it quietly.
        ours = false
        remember(nil)
        failures = failures + 1
        Log.debug("the Group Finder listing did not appear (%d/%d)", failures, MAX_FAILURES)
    end
    local target = wanted()
    local want = target ~= nil
    if want and ours and target.key ~= listedKey then
        want = false
    end
    if want then
        Input.cancel("unlist")
    end
    if want and not ours and not isListed() then
        Input.queue("list", "list your group", createListing)
    elseif not want then
        Input.cancel("list")
        if ours then
            Input.queue("unlist", "remove your listing", removeListing)
        end
    end
end

-- GetApplicantMemberInfo returns a table in some versions and separate values
-- (name, class, localizedClass, level, itemLevel, honorLevel, tank, healer,
-- damage) in others.
local function applicantMember(id)
    local ok, a, class, _, level, _, _, tank, healer, damage = call("GetApplicantMemberInfo", id, 1)
    if not ok then
        return nil
    end
    if type(a) == "table" then
        return { name = a.name, level = a.level, tank = a.tank, healer = a.healer, damage = a.damage,
            class = a.classFilename or a.class }
    end
    return { name = a, level = level, tank = tank, healer = healer, damage = damage, class = class }
end

-- Applicants to a questing listing: each one who fits (QuestFinder.takeApplicant)
-- is invited, with the whisper that names the quest.
local function checkQuestApplicants()
    local ok, ids = call("GetApplicants")
    if not ok or type(ids) ~= "table" then
        return
    end
    for _, id in ipairs(ids) do
        local infoOk, info = call("GetApplicantInfo", id)
        local member = applicantMember(id)
        local readable = infoOk and type(info) == "table" and not ns.isSecret(info.applicationStatus)
            and not ns.isSecret(info.numMembers) and member and not ns.isSecret(member.name)
        if readable and info.applicationStatus == "applied" and (info.numMembers or 1) == 1 and not handled[id]
            and type(member.name) == "string" then
            local class = not ns.isSecret(member.class) and member.class or nil
            local roles = (member.tank and "T" or "") .. (member.healer and "H" or "") .. (member.damage and "D" or "")
            if type(class) == "string" then
                roles = ns.Classes.filter(roles, class) or ""
            end
            local role, quest = ns.QuestFinder.takeApplicant({ name = member.name, roles = roles,
                classToken = class, level = tonumber(member.level) })
            if role then
                handled[id] = true
                local name, title = member.name, quest.title
                Input.queue("applicant:" .. id, "invite applicant " .. name, function()
                    C_LFGList.InviteApplicant(id)
                    Log.info("Invited %s, who applied to your group, for %s.", name, title)
                end)
            end
        end
    end
end

-- Applicants to a raid leader's listing: each one who fits a free place of
-- the plan (RaidFinder.takeApplicant) is invited.
local function checkRaidApplicants()
    local ok, ids = call("GetApplicants")
    if not ok or type(ids) ~= "table" then
        return
    end
    for _, id in ipairs(ids) do
        local infoOk, info = call("GetApplicantInfo", id)
        local member = applicantMember(id)
        local readable = infoOk and type(info) == "table" and not ns.isSecret(info.applicationStatus)
            and not ns.isSecret(info.numMembers) and member and not ns.isSecret(member.name)
        if readable and info.applicationStatus == "applied" and (info.numMembers or 1) == 1 and not handled[id]
            and type(member.name) == "string" then
            local class = not ns.isSecret(member.class) and member.class or nil
            local roles = (member.tank and "T" or "") .. (member.healer and "H" or "") .. (member.damage and "D" or "")
            if type(class) == "string" then
                roles = ns.Classes.filter(roles, class) or ""
            end
            local role = ns.RaidFinder.takeApplicant({ name = member.name, roles = roles, classToken = class })
            if role then
                handled[id] = true
                local name, roleName = member.name, ns.Widgets.roleName(role)
                Input.queue("applicant:" .. id, "invite applicant " .. name, function()
                    C_LFGList.InviteApplicant(id)
                    Log.info("Invited %s, who applied to your raid, as %s.", name, roleName)
                end)
            end
        end
    end
end

function Listing.checkApplicants()
    if ours and string.find(listedKey or "", "^raid:") then
        if ns.RaidFinder.isLeading() then
            checkRaidApplicants()
        end
        return
    end
    if ours and string.find(listedKey or "", "^quest:") then
        if ns.Features.fill() then
            checkQuestApplicants()
        end
        return
    end
    if not ours or not ns.Filler.isActive() or not string.find(listedKey or "", "^dungeon:") then
        return
    end
    local ok, ids = call("GetApplicants")
    if not ok or type(ids) ~= "table" then
        return
    end
    local dungeon = ns.Filler.dungeon()
    local dungeons = ns.Filler.dungeonIds()
    local candidates, byName = {}, {}
    for _, id in ipairs(ids) do
        local infoOk, info = call("GetApplicantInfo", id)
        local member = applicantMember(id)
        local readable = infoOk and type(info) == "table" and not ns.isSecret(info.applicationStatus)
            and not ns.isSecret(info.numMembers) and member and not ns.isSecret(member.name)
        if readable and info.applicationStatus == "applied"
            and (info.numMembers or 1) == 1 and not handled[id] and type(member.name) == "string" then
            local roles = (member.tank and "T" or "") .. (member.healer and "H" or "") .. (member.damage and "D" or "")
            if type(member.class) == "string" and not ns.isSecret(member.class) then
                roles = ns.Classes.filter(roles, member.class) or ""
            end
            if roles ~= "" then
                candidates[#candidates + 1] = {
                    name = member.name, roles = roles, dungeons = dungeons, solo = true,
                    level = tonumber(member.level), age = 0,
                    classToken = not ns.isSecret(member.class) and member.class or nil,
                }
                byName[member.name] = id
            end
        end
    end
    local ranges = {}
    for _, id in ipairs(dungeons) do
        local entry = Dungeons.get(id)
        ranges[id] = entry and entry.min and { min = entry.min, max = entry.max } or nil
    end
    local plan = Fill.plan(candidates, {
        missing = ns.Filler.stillNeeded(), dungeons = dungeons, exclude = ns.Filler.excluded(), ranges = ranges,
        places = ns.Filler.freePlaces(), levels = ns.PartyLevels.rules("dungeons"), avoid = ns.Filler.avoidClasses(),
        prefer = ns.Filler.preferClasses(), spread = ns.Filler.spreadClasses(), near = ns.Filler.groupLevel(),
        groupSteps = ns.Filler.groupSteps, groupLevels = ns.Filler.groupLevels(),
    })
    local picks = plan and plan.picks or {}
    if not dungeon and #picks > 0 then
        ns.Filler.choose(plan)
    end
    for _, pick in ipairs(picks) do
        local id = byName[pick.name]
        local roleName = ns.Widgets.roleName(pick.role)
        if ns.Filler.trackInvite(pick.name, pick.role, pick.class) then
            -- Only now: one refused while a queue proposal is open is asked again later.
            handled[id] = true
            Input.queue("applicant:" .. id, "invite applicant " .. pick.name, function()
                C_LFGList.InviteApplicant(id)
                Log.info("Invited %s, who applied to your group, as %s.", pick.name, roleName)
            end)
        end
    end
end

-- For /fg selftest: "listed", "refused" (WoW turned our listings down) or
-- "not tried".
function Listing.status()
    if listedKey or ours then
        return "listed"
    elseif failures > 0 then
        return "refused"
    end
    return "not tried"
end

function Listing.isOurs()
    return ours
end

-- "dungeon" or "quest": what our own listing is for, or nil.
function Listing.listedFor()
    return ours and listedKey and string.match(listedKey, "^(%a+):") or nil
end

function Listing.init()
    ns.on("LFG_LIST_APPLICANT_LIST_UPDATED", Listing.checkApplicants)
    ns.on("LFG_LIST_APPLICANT_UPDATED", Listing.checkApplicants)
    ns.on("LFG_LIST_ACTIVE_ENTRY_UPDATE", function()
        if not isListed() and adopted then
            ours = false
            remember(nil)
        end
    end)
    ns.on("LFG_LIST_ENTRY_CREATION_FAILED", function()
        ours = false
        remember(nil)
        failures = failures + 1
        Log.debug("WoW refused the Group Finder listing (%d/%d)", failures, MAX_FAILURES)
    end)
end

ns.Listing = Listing
