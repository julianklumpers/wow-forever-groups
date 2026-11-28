-- Writes core/dungeonbossdata.lua from the ForeverDungeonJournal addon's data:
--   .lua51/bin/lua tools/dungeonbosses.lua "<AddOns>/ForeverDungeonJournal" > core/dungeonbossdata.lua
-- Only facts are taken (boss names in their order, levels, encounter ids,
-- creature display ids for the portrait WoW draws, rare or optional, the
-- quests whose objective names a boss); none of the journal's own texts or
-- pictures.

local dir = assert(arg[1], "usage: lua tools/dungeonbosses.lua <ForeverDungeonJournal folder>")

local FDJ = { Constants = { ALBA_FAIRMOON_LOCATION = "Alba Fairmoon, Sentinel Hill inn, Westfall" } }
setmetatable(FDJ, { __index = function(t, k)
    local v = {}
    rawset(t, k, v)
    return v
end })
local dummy
dummy = setmetatable({}, { __index = function()
    return dummy
end, __call = function()
    return dummy
end })
setmetatable(_G, { __index = function()
    return dummy
end })
for _, file in ipairs({ "Dungeons", "Bosses", "RunLogEncounters" }) do
    local chunk = assert(loadfile(dir .. "/Data/" .. file .. ".lua"))
    chunk("ForeverDungeonJournal", FDJ)
end
setmetatable(_G, nil)

local Dungeons = assert(loadfile("core/dungeons.lua"))(nil, {})

local encountersOf = {}
for encounterId, pair in pairs(FDJ.RUNLOG_ENCOUNTERS) do
    local key = pair[1] .. "\0" .. pair[2]
    encountersOf[key] = encountersOf[key] or {}
    table.insert(encountersOf[key], encounterId)
end

-- The boss's name and the journal's other names for it (also in other
-- languages: ENCOUNTER_END gives the client's).
local function names(boss)
    local list, seen = { boss.name }, { [boss.name] = true }
    for _, alias in ipairs(type(boss.aliases) == "table" and boss.aliases or {}) do
        if type(alias) == "string" and not seen[alias] then
            seen[alias] = true
            list[#list + 1] = alias
        end
    end
    return list
end

local function mentions(text, name)
    local escaped = name:lower():gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    return text:lower():find("%f[%w]" .. escaped .. "%f[%W]") ~= nil
end

local out, questBosses, report = {}, {}, {}
for _, dungeon in ipairs(Dungeons.list) do
    local data = FDJ.DB[dungeon.name]
    local levels = FDJ.BOSS_LEVELS[dungeon.name] or {}
    local bosses, main, fights = {}, 0, {}
    for _, boss in ipairs(type(data) == "table" and data.bosses or {}) do
        local skip = type(boss.name) ~= "string" or boss.trash or boss.listHidden or boss.trackerHidden
        local encounters = not skip and encountersOf[dungeon.name .. "\0" .. boss.name] or {}
        -- One fight with one of several bosses (the Ring of Law): one entry.
        local group = not skip and type(boss.fightGroup) == "string" and fights[boss.fightGroup]
        if group then
            for _, id in ipairs(encounters) do
                table.insert(group.encounters, id)
            end
            for _, name in ipairs(names(boss)) do
                table.insert(group.names, name)
            end
        elseif not skip then
            local small = (boss.rare or boss.optional or Dungeons.isRareBoss(dungeon.id, boss.name)) and true or nil
            if not small then
                main = main + 1
            end
            local display = boss.displayID or FDJ.STATIC_DISPLAY_IDS[boss.npcID or 0]
                or FDJ.STATIC_DISPLAY_IDS[boss.portraitNpcID or 0]
            local entry = { name = boss.fightGroup or boss.name,
                level = tonumber(levels[boss.name]) or levels[boss.name],
                encounters = encounters, small = small, names = names(boss),
                display = type(display) == "number" and display or nil }
            if boss.fightGroup then
                entry.level = nil
                fights[boss.fightGroup] = entry
            end
            bosses[#bosses + 1] = entry
        end
    end
    for _, quest in ipairs(type(data) == "table" and data.quests or {}) do
        if type(quest.id) == "number" and type(quest.objective) == "string" then
            for _, boss in ipairs(bosses) do
                for _, name in ipairs(boss.names) do
                    if mentions(quest.objective, name) then
                        questBosses[quest.id] = questBosses[quest.id] or {}
                        table.insert(questBosses[quest.id], boss.name)
                        break
                    end
                end
            end
        end
    end
    out[#out + 1] = { id = dungeon.id, bosses = bosses }
    if main ~= dungeon.bosses then
        report[#report + 1] = string.format("%s: %d bosses here, %d in core/dungeons.lua", dungeon.name, main,
            dungeon.bosses)
    end
end

local function quote(s)
    return string.format("%q", s)
end

local lines = {
    "local _, ns = ...",
    "ns = ns or {}",
    "",
    "-- Written by tools/dungeonbosses.lua from the ForeverDungeonJournal addon's",
    "-- data (facts only). Do not edit by hand: run the tool again.",
    "-- luacheck: push no max line length",
    "local BOSSES = {",
}
for _, dungeon in ipairs(out) do
    if #dungeon.bosses > 0 then
        lines[#lines + 1] = string.format("    [%q] = {", dungeon.id)
        for _, boss in ipairs(dungeon.bosses) do
            local parts = { "name = " .. quote(boss.name) }
            if type(boss.level) == "number" then
                parts[#parts + 1] = "level = " .. boss.level
            elseif type(boss.level) == "string" then
                parts[#parts + 1] = "level = " .. quote(boss.level)
            end
            if #boss.encounters > 0 then
                table.sort(boss.encounters)
                parts[#parts + 1] = "encounters = { " .. table.concat(boss.encounters, ", ") .. " }"
            end
            local quoted = {}
            for i = 2, #boss.names do
                quoted[#quoted + 1] = quote(boss.names[i])
            end
            if #quoted > 0 then
                parts[#parts + 1] = "aliases = { " .. table.concat(quoted, ", ") .. " }"
            end
            if boss.display then
                parts[#parts + 1] = "display = " .. boss.display
            end
            if boss.small then
                parts[#parts + 1] = "small = true"
            end
            lines[#lines + 1] = "        { " .. table.concat(parts, ", ") .. " },"
        end
        lines[#lines + 1] = "    },"
    end
end
lines[#lines + 1] = "}"
lines[#lines + 1] = ""
lines[#lines + 1] = "local QUEST_BOSSES = {"
local ids = {}
for id in pairs(questBosses) do
    ids[#ids + 1] = id
end
table.sort(ids)
for _, id in ipairs(ids) do
    local quoted = {}
    for i, name in ipairs(questBosses[id]) do
        quoted[i] = quote(name)
    end
    lines[#lines + 1] = string.format("    [%d] = { %s },", id, table.concat(quoted, ", "))
end
lines[#lines + 1] = "}"
lines[#lines + 1] = "-- luacheck: pop"
lines[#lines + 1] = ""
lines[#lines + 1] = "ns.DungeonBossData = { bosses = BOSSES, questBosses = QUEST_BOSSES }"
lines[#lines + 1] = "return ns.DungeonBossData"
print(table.concat(lines, "\n"))
for _, line in ipairs(report) do
    io.stderr:write(line, "\n")
end
