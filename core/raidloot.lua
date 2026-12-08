local _, ns = ...
ns = ns or {}

-- A raid's loot as its leader hands it out (master loot): the rules the
-- leader chose at Create group, who may roll for an item, who gets it and
-- why, and the lines WoW writes for rolls and loot.
local RaidLoot = {}

-- The rules a raid starts with (the leader changes them on the Raids tab):
-- needGreed: WoW's own rolls, nothing of ours; msOs: a main spec roll (/roll,
-- 1-100) beats an off spec one (/roll 99); softReserve: only the players who
-- reserved an item roll for it (anyone when nobody did); plusOne: fewer
-- items won this raid goes first. reserves: items a player may reserve.
RaidLoot.DEFAULTS = { needGreed = false, msOs = true, softReserve = true, plusOne = true }
RaidLoot.MAX_RESERVES = 2

-- The rules from what the leader ticked (key -> true/false, missing keys
-- the default) and the reserves per player (1 or 2).
function RaidLoot.rules(saved, reserves)
    local rules = {}
    for key, on in pairs(RaidLoot.DEFAULTS) do
        local value
        if type(saved) == "table" then
            value = saved[key]
        end
        if value == nil then
            value = on
        end
        rules[key] = value == true
    end
    rules.reserves = reserves == 2 and 2 or 1
    return rules
end

local FLAGS = { msOs = "m", softReserve = "s", plusOne = "p", needGreed = "n" }

-- The rules as a short text for a party message ("msp2"), and back.
function RaidLoot.encodeRules(rules)
    local text = ""
    for _, key in ipairs({ "msOs", "softReserve", "plusOne", "needGreed" }) do
        if rules[key] then
            text = text .. FLAGS[key]
        end
    end
    return text .. tostring(rules.reserves == 2 and 2 or 1)
end

function RaidLoot.decodeRules(text)
    if type(text) ~= "string" or not string.match(text, "^[mspn]*[12]$") then
        return nil
    end
    local rules = {}
    for key, flag in pairs(FLAGS) do
        rules[key] = string.find(text, flag, 1, true) ~= nil
    end
    rules.reserves = tonumber(string.sub(text, -1))
    return rules
end

-- A Lua pattern for one of WoW's format strings ("%s rolls %d (%d-%d)", or
-- with positions as other languages have them: "%1$s würfelt. Ergebnis:
-- %2$d (%3$d-%4$d)"), and which argument each capture is.
local function pattern(template)
    local parts, order, auto, i = { "^" }, {}, 0, 1
    while i <= #template do
        local position, kind, after = string.match(template, "^%%(%d+)%$([sd])()", i)
        if not position then
            kind, after = string.match(template, "^%%([sd])()", i)
        end
        if kind then
            if position then
                position = tonumber(position)
            else
                auto = auto + 1
                position = auto
            end
            order[#order + 1] = position
            parts[#parts + 1] = kind == "d" and "(%d+)" or "(.+)"
            i = after
        else
            local char = string.sub(template, i, i)
            if char == "%" and string.sub(template, i + 1, i + 1) == "%" then
                i = i + 1
            end
            parts[#parts + 1] = (string.gsub(char, "[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
            i = i + 1
        end
    end
    parts[#parts + 1] = "$"
    return table.concat(parts), order
end

-- The arguments of `text` written with `template`, by position, or nil.
function RaidLoot.match(template, text)
    if type(template) ~= "string" or type(text) ~= "string" then
        return nil
    end
    local found, order = pattern(template)
    local captures = { string.match(text, found) }
    if #captures == 0 then
        return nil
    end
    local args = {}
    for i, position in ipairs(order) do
        args[position] = captures[i]
    end
    return args
end

-- A roll from WoW's line for it: name, roll, low, high; nil for another
-- line. template: RANDOM_ROLL_RESULT.
function RaidLoot.parseRoll(text, template)
    local args = RaidLoot.match(template or "%s rolls %d (%d-%d)", text)
    if not args or not args[1] then
        return nil
    end
    return args[1], tonumber(args[2]), tonumber(args[3]), tonumber(args[4])
end

-- Who got an item from WoW's loot line, and its link: templates { other =
-- LOOT_ITEM, otherMany = LOOT_ITEM_MULTIPLE, self = LOOT_ITEM_SELF, selfMany
-- = LOOT_ITEM_SELF_MULTIPLE }; selfName: the player's own name.
function RaidLoot.parseLoot(text, templates, selfName)
    templates = templates or {}
    for _, key in ipairs({ "otherMany", "other" }) do
        local args = RaidLoot.match(templates[key], text)
        if args and args[1] and args[2] then
            return args[1], args[2]
        end
    end
    for _, key in ipairs({ "selfMany", "self" }) do
        local args = RaidLoot.match(templates[key], text)
        if args and args[1] then
            return selfName, args[1]
        end
    end
    return nil
end

function RaidLoot.itemId(link)
    return type(link) == "string" and tonumber(string.match(link, "item:(%d+)")) or nil
end

-- Who gets an item. rolls: { { name, roll, low, high } } in the order WoW
-- wrote them (a player's first roll counts). opts: { reservers = { [name] =
-- true } (who reserved the item), wins = { [name] = items won }, rules }.
-- Returns { ranked (who rolled and may: name, roll, spec "MS"/"OS",
-- reserved, wins; who gets it first), winner, why (when the highest roll
-- did not win: { kind = "spec" or "items", other = that roll }), cantRoll
-- (names who rolled but did not reserve it), reservedOnly }.
function RaidLoot.decide(rolls, opts)
    local rules = opts.rules or RaidLoot.DEFAULTS
    local reservers = opts.reservers
    local reservedOnly = rules.softReserve and reservers ~= nil and next(reservers) ~= nil
    local seen, ranked, cant = {}, {}, {}
    for _, roll in ipairs(rolls or {}) do
        local high = roll.high
        local fair = roll.low == 1 and (high == 100 or (rules.msOs and high == 99))
        if fair and not seen[roll.name] then
            seen[roll.name] = true
            if reservedOnly and not reservers[roll.name] then
                cant[#cant + 1] = roll.name
            else
                ranked[#ranked + 1] = { name = roll.name, roll = roll.roll,
                    spec = (rules.msOs and high == 99) and "OS" or "MS", reserved = reservedOnly == true,
                    wins = (opts.wins or {})[roll.name] or 0, order = #ranked + 1 }
            end
        end
    end
    table.sort(ranked, function(a, b)
        if rules.msOs and a.spec ~= b.spec then
            return a.spec == "MS"
        end
        if rules.plusOne and a.wins ~= b.wins then
            return a.wins < b.wins
        end
        if a.roll ~= b.roll then
            return a.roll > b.roll
        end
        return a.order < b.order
    end)
    local winner, best = ranked[1], nil
    for _, entry in ipairs(ranked) do
        if not best or entry.roll > best.roll then
            best = entry
        end
    end
    local why
    if winner and best and best.roll > winner.roll then
        if rules.msOs and winner.spec ~= best.spec then
            why = { kind = "spec", other = best }
        else
            why = { kind = "items", other = best }
        end
    end
    return { ranked = ranked, winner = winner, why = why, cantRoll = cant, reservedOnly = reservedOnly == true }
end

-- The known drops per boss: { id, English name, quality } (3 rare, 4
-- epic), by raid and boss as core/raids.lua names them. Upper Blackrock
-- Spire's and Onyxia's from OneForAll's data (foreverchanges.pro and
-- wowtbc.gg loot tables, Wowhead's Forever item data); Gyth's under Rend
-- (one fight). Forever's own raids had none before they opened: their
-- drops are learned as they fall (ns.db.raidLootSeen).
RaidLoot.TABLES = {
    ubrs = {
        ["Pyroguard Emberseer"] = { { 16672, "Gauntlets of Elements", 3 }, { 12929, "Emberfury Talisman", 3 },
            { 12927, "Truestrike Shoulders", 3 }, { 12905, "Wildfire Cape", 3 }, { 12926, "Flaming Band", 3 } },
        ["Solakar Flamewreath"] = { { 16695, "Devout Mantle", 3 }, { 12609, "Polychromatic Visionwrap", 3 },
            { 12603, "Nightbrace Tunic", 3 }, { 12589, "Dustfeather Sash", 3 }, { 12606, "Crystallized Girdle", 3 } },
        ["Goraluk Anvilcrack"] = { { 13502, "Handcrafted Mastersmith Girdle", 3 },
            { 13498, "Handcrafted Mastersmith Leggings", 3 }, { 18047, "Flame Walkers", 3 },
            { 18048, "Mastersmith's Hammer", 3 } },
        ["Warchief Rend Blackhand"] = { { 12590, "Felstriker", 4 }, { 16733, "Spaulders of Valor", 3 },
            { 12587, "Eye of Rend", 3 }, { 12588, "Bonespike Shoulder", 3 }, { 12936, "Battleborn Armbraces", 3 },
            { 18104, "Feralsurge Girdle", 3 }, { 12935, "Warmaster Legguards", 3 }, { 18102, "Dragonrider Boots", 3 },
            { 22247, "Faith Healer's Boots", 3 }, { 18103, "Band of Rumination", 3 },
            { 12940, "Dal'Rend's Sacred Charge", 3 }, { 12939, "Dal'Rend's Tribal Guardian", 3 },
            { 12583, "Blackhand Doomsaw", 3 }, { 12871, "Chromatic Carapace", 4 },
            { 16669, "Pauldrons of Elements", 3 },
            { 22225, "Dragonskin Cowl", 3 }, { 12960, "Tribal War Feathers", 3 }, { 12953, "Dragoneye Coif", 3 },
            { 12952, "Gyth's Skull", 3 } },
        ["The Beast"] = { { 16729, "Lightforge Spaulders", 3 }, { 12967, "Bloodmoon Cloak", 3 },
            { 12968, "Frostweaver Cape", 3 }, { 12966, "Blackmist Armguards", 3 },
            { 12965, "Spiritshroud Leggings", 3 },
            { 12963, "Blademaster Leggings", 3 }, { 12964, "Tristam Legguards", 3 }, { 22311, "Ironweave Boots", 3 },
            { 12709, "Pip's Skinner", 3 }, { 12969, "Seeping Willow", 3 } },
        ["General Drakkisath"] = { { 12592, "Blackblade of Shahram", 4 }, { 22267, "Spellweaver's Turban", 3 },
            { 13141, "Tooth of Gnarr", 3 }, { 22269, "Shadow Prowler's Cloak", 3 }, { 13142, "Brigam Girdle", 3 },
            { 13098, "Painweaver Band", 3 }, { 22268, "Draconic Infused Emblem", 3 }, { 22253, "Tome of the Lost", 3 },
            { 12602, "Draconian Deflector", 3 }, { 16690, "Devout Robe", 3 }, { 16688, "Magister's Robes", 3 },
            { 16700, "Dreadmist Robe", 3 }, { 16721, "Shadowcraft Tunic", 3 }, { 16706, "Wildheart Vest", 3 },
            { 16674, "Beaststalker's Tunic", 3 }, { 16666, "Vest of Elements", 3 },
            { 16726, "Lightforge Breastplate", 3 }, { 16730, "Breastplate of Valor", 3 } },
    },
    onyxia = {
        ["Onyxia"] = { { 17064, "Shard of the Scale", 4 }, { 17068, "Deathbringer", 4 },
            { 17075, "Vis'kag the Bloodletter", 4 }, { 18423, "Head of Onyxia", 4 },
            { 18705, "Mature Black Dragon Sinew", 4 }, { 21108, "Draconic for Dummies", 4 } },
    },
}

-- The items to reserve in a raid, per boss in the raid's order: { { boss,
-- items = { { id, name, quality } } } }, the known drops first, then those
-- seen falling (seen: { [boss] = { [id] = { name, quality } } }).
function RaidLoot.items(raid, seen)
    local list, drops = {}, RaidLoot.TABLES[raid and raid.id] or {}
    local function add(boss)
        local items, known = {}, {}
        for _, item in ipairs(drops[boss] or {}) do
            items[#items + 1] = { id = item[1], name = item[2], quality = item[3] }
            known[item[1]] = true
        end
        local extra = {}
        for id, info in pairs((seen or {})[boss] or {}) do
            if not known[id] then
                extra[#extra + 1] = { id = id, name = type(info) == "table" and info.name or nil,
                    quality = type(info) == "table" and info.quality or nil }
            end
        end
        table.sort(extra, function(a, b)
            return a.id < b.id
        end)
        for _, item in ipairs(extra) do
            items[#items + 1] = item
        end
        if #items > 0 then
            list[#list + 1] = { boss = boss, items = items }
        end
    end
    for _, boss in ipairs(raid and raid.bosses or {}) do
        add(boss)
    end
    for boss in pairs(seen or {}) do
        local listed = false
        for _, name in ipairs(raid and raid.bosses or {}) do
            listed = listed or name == boss
        end
        if not listed then
            add(boss)
        end
    end
    return list
end

-- The boss of a raid by WoW's encounter name (case and spacing aside), its
-- index in the raid's list, or nil.
function RaidLoot.bossIndex(raid, name)
    if not raid or type(name) ~= "string" then
        return nil
    end
    local wanted = string.lower((string.gsub(name, "%s+", " ")))
    for i, boss in ipairs(raid.bosses or {}) do
        if string.lower(boss) == wanted then
            return i
        end
    end
    return nil
end

ns.RaidLoot = RaidLoot
return RaidLoot
