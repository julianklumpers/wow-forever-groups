local World = require("tests.helpers.wowmock")
local LocaleKeys = dofile("tools/localekeys.lua")

local LOCALES = { "deDE", "esES", "ruRU" }

local function translations()
    local all = {}
    local ns = { Locale = { add = function(codes, strings)
        for _, code in ipairs(codes) do
            all[code] = strings
        end
    end } }
    for _, code in ipairs(LOCALES) do
        assert(loadfile("locales/" .. code .. ".lua"))(nil, ns)
    end
    return all
end

local function placeholders(text)
    local list = {}
    for spec in string.gmatch(text, "%%[%d%.]*[sdf]") do
        list[#list + 1] = spec
    end
    return table.concat(list, " ")
end

describe("translations", function()
    local keys = LocaleKeys.collect(".")
    local all = translations()

    for _, code in ipairs(LOCALES) do
        it("cover every text in " .. code .. ", with the same placeholders", function()
            local missing, wrong = {}, {}
            for key in pairs(keys) do
                local text = all[code][key]
                if not text then
                    missing[#missing + 1] = key
                elseif placeholders(text) ~= placeholders(key) then
                    wrong[#wrong + 1] = key .. " => " .. text
                end
            end
            table.sort(missing)
            table.sort(wrong)
            assert.are.same({}, missing)
            assert.are.same({}, wrong)
        end)
    end

    it("can be chosen in the settings, over WoW's language", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 20 })
        world:advance(30)
        client:slash("/fg settings")
        client:click("Button", "Languages")
        client:click("Button", "Deutsch")
        assert.are.equal("deDE", client.ns.db.language)
        assert.are.equal(all.deDE["Find group"], client.ns.L["Find group"])
        assert.are.equal("FOREVERGROUPS_LANGUAGE_RELOAD", client.popups[#client.popups])
        client:click("Button", "Automatic")
        assert.is_nil(client.ns.db.language)
        assert.are.equal("Find group", client.ns.L["Find group"])
    end)

    it("Russian titles use a letter with Cyrillic, also when chosen in the settings on another client", function()
        local INTER_SEMIBOLD = "Interface\\AddOns\\ForeverGroups\\media\\fonts\\InterTight-SemiBold.ttf"
        local world = World.new()
        local chosen = world:addClient("Solo Player", { level = 20 })
        chosen.ns.db.language = "ruRU"
        local russian = world:addClient("Solo Heal", { level = 20, locale = "ruRU" })
        local english = world:addClient("Solo Dps", { level = 20 })
        world:advance(30)
        assert.is_nil(chosen.ns.DS:GetFont("sectionTitle").fontFile:find("Barlow"))
        assert.is_nil(chosen.ns.DS:GetFont("mainButton").fontFile:find("Barlow"))
        assert.are.equal(INTER_SEMIBOLD, russian.ns.DS:GetFont("sectionTitle").fontFile)
        assert.are.equal(INTER_SEMIBOLD, chosen.ns.DS:GetFont("sectionTitle").fontFile)
        assert.is_truthy(english.ns.DS:GetFont("sectionTitle").fontFile:find("Barlow"))
    end)

    it("show in the player's language, while whispers stay English", function()
        local world = World.new()
        world:listGroup("Group Lead", 799, { T = 0, H = 0, D = 1 })
        local client = world:addClient("Solo Player", { level = 20, locale = "deDE" })
        world:advance(30)
        client:slash("/dq")
        local german = all.deDE["Find group"]
        assert.is_not_nil(client:find("Button", client.ns.Locale.upper(german)))
        assert.is_not_nil(client:findText("^" .. string.upper(all.deDE["Playstyle"]) .. "$"))
        client:slash("/dq join dps dm")
        world:advance(2)
        assert.is_truthy(client.whispers[1].text:find("could you invite me for The Deadmines", 1, true))
        client:slash("/dq leave")
        client:click("Button", all.deDE["Quests"])
        assert.is_not_nil(client:findText("^" .. all.deDE["Choose a role and a quest."] .. "$"))
    end)

    it("give the reason a start failed in the player's language", function()
        local world = World.new()
        local client = world:addClient("Party Leader", { level = 20, locale = "deDE", questLog = {
            { "Elwynn Forest", true }, { "Hogger", false, 176, 1 },
        } })
        world:advance(30)
        client.party, client.isLeader = { "Mate One", "Mate Two" }, true
        client:fire("GROUP_ROSTER_UPDATE")
        world:advance(2)
        client:slash("/dq")
        client:click("Button", all.deDE["Quests"])
        client:click("CheckButton", "Hogger")
        client:click("CheckButton", all.deDE["DPS"])
        client.ns.WindowParts.onQuestJoinClicked()
        local hint = client.ns.WindowParts.ui.hint:GetText()
        assert.truthy(hint:find(all.deDE["your party is already big enough for these quests"], 1, true), hint)
    end)

    it("say in the player's language that the battleground search stopped", function()
        local world = World.new()
        local client = world:addClient("Solo Player", { level = 25, locale = "deDE" })
        world:advance(30)
        assert.is_true(client.ns.BgFinder.start({ battleground = "wsg", size = 10, roles = "D" }))
        client.ns.BgFinder.stop()
        assert.is_true(client:said(all.deDE["Stopped looking for a battleground group."]))
    end)
end)

