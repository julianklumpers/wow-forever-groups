local _, ns = ...

local Log = ns.Log

-- WoW's own LookingForGroup chat channel as a third source, next to the
-- Forever Groups queue and WoW's Group Finder: posts like "LFM DM East need
-- tank" or "[quest] LFG" are read into listings shaped like the Group
-- Finder's (chat = true, the post kept to show), for Who is looking and for
-- asking groups when joining. WoW sends a channel's posts to its members
-- only: a player not in it is joined to it, kept out of every chat tab
-- (setting "noLfgChannel" off, the default), unless they left it themselves.
-- Forever Groups never posts in it.
local LfgChat = {}

-- The channel's id in WoW's channel data, the same in every language; its
-- name carries a number ("LookingForGroup 31", /fgp lfgchat 2026-12-09).
LfgChat.CHANNEL = 26
-- A post counts this long; one posted again starts over.
LfgChat.KEPT = 300

-- [name] = listing; ids count down from -1, apart from the Group Finder's.
local posts = {}
local lastId = 0
local version = 0

local function isSecret(value)
    if canaccessvalue ~= nil then
        return not canaccessvalue(value)
    end
    return issecretvalue ~= nil and issecretvalue(value) == true
end

-- Posts about something else than a group now: guilds recruiting, raids on
-- a later day or hour, trading. Matched on the text in small letters.
local NOISE = { "recruit", "guild", "gilde", "guilde", "hermandad", "гильди", "discord", "http", "www%.",
    "%f[%w]wts%f[%W]", "%f[%w]wtb%f[%W]", "raid ?time", "raid ?nights?", "weekly",
    "%d+%.%d+%.", "%d%d?:%d%d", "%d+ ?uhr", "%d+ ?[ap]m%f[%A]",
    "%f[%a]monday", "%f[%a]tuesday", "%f[%a]wednesday", "%f[%a]thursday", "%f[%a]friday", "%f[%a]saturday",
    "%f[%a]sunday", "%f[%a]tomorrow", "%f[%a]tonight", "%f[%a]sat%f[%A]", "%f[%a]sun%f[%A]",
    "montag", "dienstag", "mittwoch", "donnerstag", "freitag", "samstag", "sonntag", "%f[%a]morgen%f[%A]",
    "%f[%a]heute abend" }

-- Words of a player who looks for a group, and of a group that looks for
-- players, in English, German, French, Spanish and Russian (whole words, or
-- phrases in the text with single spaces). The player's phrases are looked
-- for first ("cherche groupe" is a player, "cherche tank" a group); "lfg"
-- only after the group's words ("LFG need heal" is a group).
local PLAYER_PHRASES = { "lf group", "lf grp", "lf party", "looking for group", "looking for a group",
    "suche gruppe", "sucht gruppe", "suche grp", "cherche groupe", "cherche grp", "busco grupo",
    "ищу группу", "ищу пати" }
local GROUP_WORDS = { "lfm", "need", "needs", "suchen", "brauchen", "cherche", "besoin", "buscamos", "falta",
    "faltan", "нужен", "нужна", "нужны", "ищем" }
local ALL_ROLES = { "all", "any", "alle", "tous", "todos", "все" }

-- Dungeon names as written in chat, by dungeon id; besides each dungeon's
-- short name and full name (English and the player's language).
local DUNGEON_WORDS = {
    ["4"] = { "wc" }, ["5"] = { "dm", "vc", "deadmines" }, ["6"] = { "sfk" }, ["7"] = { "bfd" },
    ["8"] = { "stocks", "stockade", "stockades" }, ["9"] = { "excav", "excavation" }, ["10"] = { "dalaran" },
    ["11"] = { "gnomer", "gnomeregan" }, ["13"] = { "sm gy", "smgy", "graveyard" },
    ["14"] = { "sm lib", "smlib", "library" }, ["15"] = { "sm arm", "smarm", "armory", "armoury" },
    ["16"] = { "drowned" }, ["17"] = { "sm cath", "smcath", "cath", "cathedral" }, ["19"] = { "ulda", "uld" },
    ["20"] = { "krol", "kroldok" }, ["22"] = { "mara", "maraudon" }, ["23"] = { "alcaz" },
    ["24"] = { "st", "sunken temple" }, ["26"] = { "blackmaw" },
    ["27"] = { "dm east", "dme", "dm e", "dm:e", "dm jump" }, ["28"] = { "lbrs" },
    ["30"] = { "dm north", "dmn", "dm n", "dm trib", "dm tribute", "tribute" },
    ["31"] = { "dm west", "dmw", "dm w" }, ["32"] = { "scholo", "scholomance", "scholo" },
    ["33"] = { "shaper", "shapers" }, ["34"] = { "strat live", "strat living", "strat l" },
    ["35"] = { "strat ud", "strat undead", "strat u", "baron" },
}
-- Words that stand for several dungeons at once.
local GROUPED_WORDS = { sm = { "13", "14", "15", "17" }, strat = { "34", "35" }, strath = { "34", "35" },
    stratholme = { "34", "35" }, ["dire maul"] = { "27", "30", "31" } }
local RAID_WORDS = { onyxia = { "ony", "onyxia", "onyxias", "ony40" }, barrow = { "bd", "barrow" },
    hyjal = { "hyjal", "hyjal summit" }, ubrs = { "ubrs" } }

-- The text without colours, and a link as the words it shows.
local function strip(text)
    text = string.gsub(text, "|c%x%x%x%x%x%x%x%x", "")
    text = string.gsub(text, "|r", "")
    text = string.gsub(text, "|H[^|]*|h(.-)|h", "%1")
    return text
end

-- " lf tank dm east " from the text: small letters, links and colours out,
-- punctuation as spaces (an apostrophe dropped: "krol'dok"), single spaces.
local function plain(text)
    local lower = ns.Locale.lower(text)
    lower = string.gsub(lower, "'", "")
    lower = string.gsub(lower, "[%p]", " ")
    lower = string.gsub(lower, "%s+", " ")
    return " " .. lower .. " "
end

local function has(text, phrase)
    return string.find(text, " " .. phrase .. " ", 1, true) ~= nil
end

local function hasAny(text, list)
    for _, phrase in ipairs(list) do
        if has(text, phrase) then
            return true
        end
    end
    return false
end

-- The quests a post links: Questie's "[[42] Khan Hratha (96222)]" (seen in
-- the channel), or WoW's own quest link. Returns the ids and the text
-- without them.
local function questsIn(text)
    local ids, seen = {}, {}
    local function add(id)
        if not seen[id] then
            seen[id] = true
            ids[#ids + 1] = id
        end
    end
    text = string.gsub(text, "%[%[%d+%][^%[%]]-%((%d+)%)%]", function(id)
        add(id)
        return " "
    end)
    text = string.gsub(text, "|Hquest:(%d+)[^|]*|h.-|h", function(id)
        add(id)
        return " "
    end)
    return ids, text
end

local function dungeonWords()
    local words = {}
    for _, dungeon in ipairs(ns.Dungeons.list) do
        local ids = { dungeon.id }
        local list = { string.lower(dungeon.short), string.lower(dungeon.name),
            (string.gsub(string.lower(dungeon.name), "^the ", "")) }
        local localName = ns.Dungeons.localNames[dungeon.id]
        if localName then
            list[#list + 1] = ns.Locale.lower(localName)
        end
        for _, word in ipairs(DUNGEON_WORDS[dungeon.id] or {}) do
            list[#list + 1] = word
        end
        for _, word in ipairs(list) do
            words[#words + 1] = { word = plain(word):sub(2, -2), ids = ids }
        end
    end
    for word, ids in pairs(GROUPED_WORDS) do
        words[#words + 1] = { word = word, ids = ids }
    end
    -- Longest first: "dm east" before "dm", "strat ud" before "strat".
    table.sort(words, function(a, b)
        if #a.word ~= #b.word then
            return #a.word > #b.word
        end
        return a.word < b.word
    end)
    return words
end

local function raidsIn(text)
    local ids = {}
    for _, raid in ipairs(ns.Raids.list) do
        local list = { string.lower(raid.name) }
        for _, word in ipairs(RAID_WORDS[raid.id] or {}) do
            list[#list + 1] = word
        end
        local localName = ns.Raids.localNames[raid.id]
        if localName then
            list[#list + 1] = ns.Locale.lower(localName)
        end
        for _, word in ipairs(list) do
            if has(text, plain(word):sub(2, -2)) then
                ids[#ids + 1] = raid.id
                break
            end
        end
    end
    return ids
end

-- The dungeons a text names, each word used once (the longest first, so
-- "dm east" is Dire Maul: East, not also The Deadmines).
local function dungeonsIn(text, words)
    local ids, seen = {}, {}
    for _, item in ipairs(words) do
        local phrase = " " .. item.word .. " "
        if string.find(text, phrase, 1, true) then
            for _, id in ipairs(item.ids) do
                if not seen[id] then
                    seen[id] = true
                    ids[#ids + 1] = id
                end
            end
            text = string.gsub(text, phrase:gsub("%p", "%%%0"), " ")
        end
    end
    return ids
end

-- Reads a post: { kind = "group" | "player", roles (a group's wanted, a
-- player's own; all a class can play when none is named), dungeons, raids,
-- quests (ids, Upper Blackrock Spire among the raids), members (a raid's
-- "31/40") }, or nil and why not. class: the poster's class token, if known.
function LfgChat.read(text, class)
    if type(text) ~= "string" or isSecret(text) or text == "" then
        return nil, "unreadable"
    end
    if string.find(text, "<[^>]+>") then
        return nil, "a guild's post"
    end
    local quests, rest = questsIn(text)
    rest = strip(rest)
    local raw = ns.Locale.lower(rest)
    for _, pattern in ipairs(NOISE) do
        if string.find(raw, pattern) then
            return nil, "not about a group now"
        end
    end
    local lower = plain(rest)
    local kind
    if hasAny(lower, PLAYER_PHRASES) then
        kind = "player"
    elseif hasAny(lower, GROUP_WORDS) or string.find(lower, " lf%d+m ") then
        kind = "group"
    elseif has(lower, "lfg") then
        kind = "player"
    end
    local roles = ns.WhisperInvite.rolesIn(rest)
    if not kind and has(lower, "lf") then
        -- "lf tank DM East": a group; "tank lf DM East", "lf DM East": a player.
        local after = string.match(lower, " lf (%S+) ")
        kind = after and ns.WhisperInvite.rolesIn(after) ~= "" and "group" or "player"
    end
    if not kind then
        return nil, "neither LFM nor LFG"
    end
    local raids = raidsIn(lower)
    local dungeons = dungeonsIn(lower, dungeonWords())
    for i = #dungeons, 1, -1 do
        if dungeons[i] == "29" then
            table.remove(dungeons, i)
        end
    end
    if #raids > 0 then
        -- "ony" or "bd" also matches a dungeon's short name nowhere; a raid
        -- post names no dungeon.
        dungeons = {}
    end
    if #dungeons == 0 and #raids == 0 and #quests == 0 then
        return nil, "no dungeon, raid or quest"
    end
    if kind == "group" and (roles == "" or hasAny(lower, ALL_ROLES)) then
        roles = "THD"
    elseif kind == "player" and roles == "" then
        roles = "THD"
    end
    if class and kind == "player" then
        roles = ns.Classes.filter(roles, class) or ""
    end
    if roles == "" then
        return nil, "no role the class plays"
    end
    local members = tonumber(string.match(raw, "(%d+)%s*/%s*%d+"))
    return { kind = kind, roles = roles, dungeons = dungeons, raids = raids, quests = quests, members = members }
end

local function zonesOf(quests)
    local zones, seen = {}, {}
    for _, id in ipairs(quests) do
        local zone
        for _, quest in ipairs(ns.Quests.groupQuests()) do
            if tostring(quest.questID) == id then
                zone = quest.zone
            end
        end
        local known = not zone and ns.GroupQuests.get(id)
        zone = ns.LfgList.zoneName(zone or (known and ns.Quests.mapName(known.zone)))
        if zone and not seen[zone] then
            seen[zone] = true
            zones[#zones + 1] = zone
        end
    end
    return zones
end

local function remainingOf(roles)
    local remaining = { T = 0, H = 0, D = 0 }
    for role in string.gmatch(roles, ".") do
        remaining[role] = 1
    end
    return remaining
end

function LfgChat.onPost(text, sender, guid)
    if type(sender) ~= "string" or isSecret(sender) or sender == "" then
        return
    end
    local name = sender
    if name == ns.selfName then
        return
    end
    local class
    local playerInfo = _G.GetPlayerInfoByGUID
    if type(guid) == "string" and not isSecret(guid) and playerInfo then
        local _, token = playerInfo(guid)
        class = type(token) == "string" and not isSecret(token) and token or nil
    end
    local read, why = LfgChat.read(text, class)
    local before = posts[name]
    if not read then
        if before then
            posts[name] = nil
            version = version + 1
        end
        Log.debug("lfg chat: %s's post left out (%s): %s", name, why, Log.escape(string.sub(text or "", 1, 80)))
        return
    end
    lastId = lastId - 1
    local now = GetTime()
    local solo = read.kind == "player"
    local listing = {
        id = lastId, chat = true, post = text, name = name, leader = name, classToken = class,
        roles = read.roles, solo = solo, members = read.members or 1, at = now,
        firstAt = before and before.solo == solo and before.firstAt or now,
        remaining = not solo and remainingOf(read.roles) or nil,
    }
    -- Only the fields of what the post is about, as a Group Finder listing
    -- has (Who is looking tells a raid's listing by its raids field).
    for field, areas in pairs({ dungeons = read.dungeons, raids = read.raids, quests = read.quests,
        zones = zonesOf(read.quests) }) do
        listing[field] = #areas > 0 and areas or nil
    end
    if #read.raids > 0 then
        local raid = ns.Raids.get(read.raids[1])
        listing.open = math.max(0, (raid and raid.size or 40) - listing.members)
    end
    posts[name] = listing
    version = version + 1
    Log.debug("lfg chat: %s %s for %s%s%s as %s", name, solo and "looks for a group" or "looks for players",
        table.concat(read.dungeons, ","), table.concat(read.raids, ","), table.concat(read.quests, ","), read.roles)
end

local function prune()
    local now = GetTime()
    for name, listing in pairs(posts) do
        if now - listing.at >= LfgChat.KEPT then
            posts[name] = nil
            version = version + 1
        end
    end
end

-- Changes whenever a post comes, goes or ages out.
function LfgChat.version()
    prune()
    return version
end

-- The current posts of a kind ("dungeons", "raids", "zones"): the Group
-- Finder's listing fields, age the seconds since the player's first post.
function LfgChat.listings(kind)
    prune()
    local list = {}
    local now = GetTime()
    for _, listing in pairs(posts) do
        local areas = listing[kind]
        if areas and #areas > 0 then
            listing.age = now - listing.firstAt
            list[#list + 1] = listing
        end
    end
    table.sort(list, function(a, b)
        return a.id > b.id
    end)
    return list
end

-- list with the posts of this kind added, of players not in it already (the
-- Group Finder's listing of a player counts, not their post). groupsOnly:
-- only posts of groups looking for players.
function LfgChat.merge(list, kind, groupsOnly)
    local chat = LfgChat.listings(kind)
    if #chat == 0 then
        return list
    end
    local names = {}
    for _, listing in ipairs(list) do
        names[listing.name or ""] = true
        names[listing.leader or ""] = true
    end
    local merged = {}
    for i, listing in ipairs(list) do
        merged[i] = listing
    end
    for _, listing in ipairs(chat) do
        if not names[listing.name] and not (groupsOnly and listing.solo) then
            merged[#merged + 1] = listing
        end
    end
    return merged
end

function LfgChat.isChatId(id)
    return type(id) == "number" and id < 0
end

-- Whether the post with this id still counts.
function LfgChat.isCurrent(id)
    prune()
    for _, listing in pairs(posts) do
        if listing.id == id then
            return true
        end
    end
    return false
end

function LfgChat.reset()
    posts = {}
    version = version + 1
end

-- The channel's name in each client language; it is joined by the one WoW
-- lists among the server's channels.
LfgChat.NAMES = { "LookingForGroup", "SucheNachGruppe", "RechercheDeGroupe", "BuscarGrupo", "ПоискСпутников" }
-- WoW joins its own channels a few seconds after the loading screen.
LfgChat.JOIN_DELAY = 15
-- The "Joined Channel" notice of our own join stays out of the chat.
local QUIET = 5

local quietUntil = -math.huge
-- Set while Forever Groups itself joins or leaves, so the hooks below tell
-- the player's own /join and /leave from ours.
local ours = false

local function isChannelName(name)
    if type(name) ~= "string" or isSecret(name) then
        return false
    end
    local info = C_ChatInfo and C_ChatInfo.GetChannelInfoFromIdentifier
        and C_ChatInfo.GetChannelInfoFromIdentifier(name)
    if type(info) == "table" and info.zoneChannelID ~= nil and not isSecret(info.zoneChannelID) then
        return info.zoneChannelID == LfgChat.CHANNEL
    end
    local lower = ns.Locale.lower(string.gsub(name, "^%d+%.%s*", ""))
    for _, known in ipairs(LfgChat.NAMES) do
        if string.sub(lower, 1, #known) == ns.Locale.lower(known) then
            return true
        end
    end
    return false
end

-- The name the player is in the channel by, or nil.
local function joinedName()
    local list = type(_G.GetChannelList) == "function" and { _G.GetChannelList() } or {}
    for i = 1, #list, 3 do
        if isChannelName(list[i + 1]) then
            return list[i + 1]
        end
    end
    return nil
end

local function serverName()
    local listed = type(_G.EnumerateServerChannels) == "function" and { _G.EnumerateServerChannels() } or {}
    for _, name in ipairs(listed) do
        for _, known in ipairs(LfgChat.NAMES) do
            if name == known then
                return name
            end
        end
    end
    return LfgChat.NAMES[1]
end

local function hide(name)
    for i = 1, NUM_CHAT_WINDOWS or 10 do
        local frame = _G["ChatFrame" .. i]
        if frame and ChatFrame_RemoveChannel then
            pcall(ChatFrame_RemoveChannel, frame, name)
        end
    end
end

local function inPvp()
    local _, kind = IsInInstance()
    return kind == "pvp" or kind == "arena"
end

function LfgChat.wanted()
    return not ns.db.noLfgChannel and not ns.charDb.lfgChatLeft
end

-- Joins the channel, kept out of the chat tabs, when the player wants it read
-- and is not in it; once joined by us, keeps it out of the tabs.
function LfgChat.ensure()
    if not LfgChat.wanted() or inPvp() or type(JoinChannelByName) ~= "function" then
        return
    end
    local name = joinedName()
    if name then
        if ns.charDb.lfgChatJoined then
            hide(name)
        end
        return
    end
    name = serverName()
    quietUntil = GetTime() + QUIET
    ours = true
    local ok, err = pcall(JoinChannelByName, name)
    ours = false
    if not ok then
        Log.debug("lfg chat: joining %s raised %s", name, tostring(err))
        return
    end
    ns.charDb.lfgChatJoined = true
    hide(name)
    C_Timer.After(1, function()
        hide(name)
    end)
    Log.debug("lfg chat: joined %s, out of the chat tabs", name)
end

-- After the setting changed: off leaves the channel when Forever Groups
-- joined it; on joins it, also after the player had left it.
function LfgChat.settingChanged()
    if not ns.db.noLfgChannel then
        ns.charDb.lfgChatLeft = nil
        LfgChat.ensure()
        return
    end
    local name = ns.charDb.lfgChatJoined and joinedName()
    ns.charDb.lfgChatJoined = nil
    if name and type(LeaveChannelByName) == "function" then
        ours = true
        pcall(LeaveChannelByName, name)
        ours = false
        LfgChat.reset()
    end
end

local function onLeave(name)
    if not ours and isChannelName(name) then
        ns.charDb.lfgChatLeft = true
        ns.charDb.lfgChatJoined = nil
        LfgChat.reset()
        Log.debug("lfg chat: you left %s, so Forever Groups won't join it again", tostring(name))
    end
end

local function onJoin(name)
    if not ours and isChannelName(name) then
        ns.charDb.lfgChatLeft = nil
        ns.charDb.lfgChatJoined = nil
    end
end

local function quietNotice(_, _, _, _, _, _, _, _, zoneId)
    return zoneId == LfgChat.CHANNEL and GetTime() < quietUntil
end

function LfgChat.init()
    ns.on("CHAT_MSG_CHANNEL", function(text, sender, _, _, _, _, zoneId, _, _, _, _, guid)
        if zoneId == LfgChat.CHANNEL and not isSecret(zoneId) then
            LfgChat.onPost(text, sender, guid)
        end
    end)
    for _, fn in ipairs({ "LeaveChannelByName" }) do
        if type(_G[fn]) == "function" then
            hooksecurefunc(fn, onLeave)
        end
    end
    for _, fn in ipairs({ "JoinChannelByName", "JoinPermanentChannel", "JoinTemporaryChannel" }) do
        if type(_G[fn]) == "function" then
            hooksecurefunc(fn, onJoin)
        end
    end
    if ChatFrame_AddMessageEventFilter then
        ChatFrame_AddMessageEventFilter("CHAT_MSG_CHANNEL_NOTICE", quietNotice)
    end
    ns.on("PLAYER_ENTERING_WORLD", function()
        C_Timer.After(LfgChat.JOIN_DELAY, LfgChat.ensure)
    end)
end

ns.LfgChat = LfgChat
return LfgChat
