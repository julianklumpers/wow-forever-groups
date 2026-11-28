local _, ns = ...

local L = ns.L

local Widgets = ns.Widgets
local Dungeons = ns.Dungeons

-- One status for the whole addon: what goes on, for the main window.
local Status = {}

local COMPLETE_SHOWN = 10

local completeText
local completeUntil = 0

function Status.complete(text)
    completeText = text
    completeUntil = GetServerTime() + COMPLETE_SHOWN
    Status.refresh()
end

local function openProposal(engine)
    local key = engine.myProposalKey
    local proposal = key and engine.proposals[key]
    if proposal and not proposal.outcome then
        return proposal
    end
end

local LEAD = "You lead this group: you invite the players."
local WAITING = "You are in the queue: a group will be found for you."

local function lead(text, detail, extra)
    local status = { text = text, detail = detail, lead = true, headline = L[LEAD] }
    for key, value in pairs(extra or {}) do
        status[key] = value
    end
    return status
end

local function waiting(text, detail, extra)
    local status = { text = text, detail = detail, lead = false, headline = L[WAITING] }
    for key, value in pairs(extra or {}) do
        status[key] = value
    end
    return status
end

-- { text, detail, headline, lead, alert, roles } or nil when nothing is going
-- on. lead says whether this player is the one inviting players (party
-- leader, group leader, or filling from the Group Finder) or the one waiting
-- to be found.
-- scope "dungeons" leaves the questing queue out (the window's Dungeons tab);
-- without it, the status bar shows both.
function Status.current(scope)
    local dungeonsOnly = scope == "dungeons"
    local engine = ns.engine
    if not engine then
        return nil
    end
    local now = GetServerTime()
    local leadsParty = ns.Party.state() == "leader"
    local proposal = openProposal(engine) or (not dungeonsOnly and ns.questEngine and openProposal(ns.questEngine))
        or (not dungeonsOnly and ns.bgEngine and openProposal(ns.bgEngine))
    if proposal then
        local left = math.max(0, proposal.answerDeadline - now)
        local make = (proposal.leader == ns.selfName) and lead or waiting
        if proposal.answers[ns.selfName] == "Y" then
            return make(string.format(L["Accepted, waiting for the others (%d s)"], left))
        end
        return make(string.format(L["Group found! %d s to accept"], left), nil, { alert = true })
    end

    local view = ns.GroupView.status()
    local slots = view and view.slots
    local group = ns.Group.status()
    if group and dungeonsOnly and ns.QuestMatch.parse(group.dungeon) then
        group = nil
    end
    if group and group.role == "member" then
        return {
            text = string.format(L["Accept the invite from %s"], group.leader),
            detail = string.format(L["Group for %s"], ns.Quests.nameOf(group.dungeon)),
            alert = true, lead = false,
            headline = string.format(L["A group was found: accept the WoW invite from %s."], group.leader),
        }
    end
    -- How the group comes about (asking leaders, inviting from the Group
    -- Finder) shows only with /fg debug on; otherwise it simply happens.
    local details = ns.db and ns.db.debug
    local applied = ns.Apply.summary()
    if applied and applied.invitedBy and (details or ns.db.noAutoAcceptAsked) then
        return {
            text = string.format(L["Accept the invite from %s"], applied.invitedBy),
            detail = string.format(L["Group for %s"], Dungeons.name(applied.dungeon)), alert = true, lead = false,
            headline = string.format(L["%s invited you from WoW's Group Finder: accept the invite."],
                applied.invitedBy),
        }
    end
    local fill = ns.Filler.summary()
    local detail = details and fill and string.format(L["Building your own group: %s"], fill) or nil
    if group and group.role == "leader" then
        return lead(string.format(L["Inviting your group: %d of %d joined"], group.joined, group.total), detail,
            { slots = slots, progress = group.total > 0 and group.joined / group.total or nil })
    end

    local entry = engine.myEntry
    local questEntry = not dungeonsOnly and ns.QuestQueue.entry() or nil
    if entry and questEntry then
        detail = (detail and (detail .. "  ·  ") or "") .. L["Also looking for a questing group"]
    end
    if entry then
        local roles = entry.members[1].roles
        local text = string.format(L["In queue %s as %s"], Widgets.formatTime(now - entry.joinedAt),
            Widgets.describeRoles(roles))
        if #entry.members > 1 then
            text = text .. " " .. string.format(L["(party of %d)"], #entry.members)
        end
        if leadsParty or fill then
            local status = lead(text, detail, { roles = roles })
            status.headline = L["You lead this group and are in the queue: the queue and you both look for players."]
            return status
        end
        return waiting(text, detail, { roles = roles })
    end
    if questEntry then
        local roles = questEntry.members[1].roles
        local parts = { ns.QuestQueue.describe(questEntry.dungeons) }
        local invitees, since = ns.QuestFinder.waiting()
        if invitees then
            parts[#parts + 1] = string.format(L["waiting for %s to accept (%s of 1:00)"], table.concat(invitees, ", "),
                Widgets.formatTime(since))
        end
        if details and ns.Listing.isOurs() then
            parts[#parts + 1] = L["listed in the Group Finder"]
        end
        return waiting(string.format(L["Looking for a questing group %s as %s"],
            Widgets.formatTime(now - questEntry.joinedAt), Widgets.describeRoles(roles)),
            table.concat(parts, "  ·  "), { roles = roles })
    end
    if fill then
        return lead(details and string.format(L["Group Finder: %s"], fill) or L["Group forming"], view and view.text,
            { slots = slots })
    end

    if view then
        local headline = L[view.complete and (view.inside and "Your group is in the dungeon. Have fun!"
            or "Your group is complete. Have fun!")
            or (leadsParty and LEAD or "The leader is completing your group.")]
        return { text = view.text, slots = slots, lead = leadsParty, headline = headline, done = view.complete,
            group = view, progress = view.progress }
    end

    if not dungeonsOnly and ns.Party.inGroup() and ns.QuestGroup.isQuesting() then
        local titles = {}
        for i, id in ipairs(ns.QuestGroup.current().quests) do
            titles[i] = ns.Quests.titleOf(id)
        end
        return { text = string.format(L["Questing: %s"], table.concat(titles, ", ")), lead = leadsParty,
            done = true, headline = L["Your questing group."] }
    end

    local party = ns.PartyStatus.current()
    if party then
        local headline = string.format(L["%s leads your party and searches; you don't need to do anything."],
            party.leader)
        if party.phase == "proposal" then
            return { text = string.format(L["%s is answering a group proposal"], party.leader), alert = true,
                lead = false, headline = headline, detail = string.format(L["For %s"], Dungeons.name(party.dungeon)) }
        elseif party.phase == "formed" then
            return { text = string.format(L["Group formed for %s"], Dungeons.name(party.dungeon)), lead = false,
                headline = headline, detail = string.format(L["Leader: %s"], party.leader) }
        end
        local text = string.format(L["Your party is queued by %s (%s)"], party.leader,
            Widgets.formatTime(now - party.joinedAt))
        return { text = text, lead = false, headline = headline, roles = party.roles,
            detail = party.roles and string.format(L["You: %s"], Widgets.describeRoles(party.roles)) or nil }
    end

    if completeText and now <= completeUntil then
        return { text = completeText, lead = leadsParty }
    end
    return nil
end

-- What used to redraw the status bar: now the quest progress panel, which
-- follows the same changes.
function Status.refresh()
    ns.ProgressWindow.refresh()
end

ns.Status = Status
