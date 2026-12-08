local _, ns = ...

-- The channel's health: joins, WoW's notices, a dead channel, group changes
-- and loading screens. Always in the log; the developer copy also keeps a lasting
-- journal apart from the busy log, which a long session fills within hours,
-- so a server move can still be looked up days later.
local ChannelLog = {}

local dev = {}
--@do-not-package@
-- Developer copy only, the packager strips it from releases.
local MAX_LINES = 400

function dev.store(line)
    local db = ns.db
    if not db then
        return
    end
    db.channelLog = db.channelLog or {}
    local list = db.channelLog
    list[#list + 1] = line
    while #list > MAX_LINES do
        table.remove(list, 1)
    end
end
--@end-do-not-package@

local function who()
    if ns.Comm and ns.Comm.selfName then
        return ns.Comm.selfName
    end
    local name = UnitName and UnitName("player")
    return (type(name) == "string" and not ns.isSecret(name)) and name or "?"
end

function ChannelLog.note(fmt, ...)
    local ok, msg = pcall(string.format, fmt, ...)
    msg = ok and msg or fmt
    ns.Log.debug("channel: %s", msg)
    if dev.store then
        dev.store(date("%Y-%m-%d %H:%M:%S") .. " " .. who() .. ": " .. msg)
    end
end

function ChannelLog.lines(n)
    local list = ns.db and ns.db.channelLog or {}
    local result = {}
    for i = math.max(1, #list - n + 1), #list do
        result[#result + 1] = list[i]
    end
    return result
end

ns.ChannelLog = ChannelLog
