local _, ns = ...

local Widgets = ns.Widgets

-- The settings window: a menu of subjects on the left, the chosen subject's
-- options on the right, each with a line that says what it does (the longer
-- explanation stays in its tooltip). Every option is stored in
-- ForeverGroupsDB; options that are on by default are stored as their
-- opposite (e.g. noWhisper) so a fresh install needs no defaults table.
local Settings = {}

local WIDTH, HEIGHT = 720, 600
local MENU_WIDTH = 170
local MENU_Y = -40
local MENU_ROW = 28
local PAGE_WIDTH = WIDTH - MENU_WIDTH - 16
local TEXT_WIDTH = PAGE_WIDTH - 40

local PAGES = {
    {
        key = "finding", title = "Finding groups",
        intro = "Forever Groups always looks for other Forever Groups players. These options decide what it does "
            .. "with WoW's Group Finder as well.",
        options = {
            { key = "noGroupFinder", inverted = true, label = "Use WoW's Group Finder",
                desc = "Also finds players and groups listed in WoW's Group Finder, not only Forever Groups players.",
                tip = "Off: Forever Groups only works with other Forever Groups players; it does not "
                    .. "search, ask, invite from or list in WoW's Group Finder. On: choose below which "
                    .. "parts it uses." },
            { key = "autoSearchOff", inverted = true, parent = "noGroupFinder",
                label = "Refresh WoW's Group Finder while I play",
                desc = "Searches again on your key presses and clicks while your group still needs players.",
                tip = "While your group still needs players, the Group Finder is searched again on your "
                    .. "key presses and clicks in the game world, at most every 10 seconds and never in "
                    .. "combat." },
            { key = "noApply", inverted = true, parent = "noGroupFinder",
                label = "Ask groups in WoW's Group Finder to invite me",
                desc = "When you search alone, listed groups that need your role are asked for an invite first.",
                tip = "When you search alone, first whisper the leader of a listed group that needs your "
                    .. "role, one at a time (the next after 20 seconds, or at once on a no). Without an "
                    .. "invite within two minutes (one as a tank or healer) you build your own group. Groups "
                    .. "listed in that time are asked too." },
            { key = "noFill", inverted = true, parent = "noGroupFinder",
                label = "Invite players listed in WoW's Group Finder",
                desc = "Fills your group with listed players when no Forever Groups player fits.",
                tip = "When no other Forever Groups player fits, build your group from players listed in "
                    .. "WoW's Group Finder (also the open places of a group the queue formed, and players "
                    .. "in the zone of a group quest). Off: only Forever Groups players; the Fill button "
                    .. "still works." },
            { key = "noClassVariety", inverted = true, parent = "noGroupFinder",
                label = "Prefer different classes in my group",
                desc = "For the first 5 minutes no second player of a class for the same role.",
                tip = "For the first 5 minutes of building your group, Forever Groups invites no second "
                    .. "player of a class for the same role, and no third of a class at all; after that "
                    .. "anyone who fits, another class first when one is listed. Your own class choices "
                    .. "always come first, and a replacement is "
                    .. "never held back. Groups of Forever Groups players from the queue always follow this "
                    .. "rule while their longest waiting player has waited less than 5 minutes." },
            { key = "noListing", inverted = true, parent = "noGroupFinder",
                label = "List my group in WoW's Group Finder",
                desc = "Others can apply to your group; applicants with a role you need are invited.",
                tip = "While your group still needs players, it is listed so others can apply; applicants "
                    .. "with a role you need are invited." },
            { key = "noLfgChannel", inverted = true,
                label = "Read WoW's LookingForGroup channel",
                desc = "Players and groups posting there show in Who is looking; groups are asked when you join.",
                tip = "Forever Groups reads the posts in WoW's LookingForGroup chat channel: players and "
                    .. "groups looking for your dungeon, raid or quest show in Who is looking, and a group whose "
                    .. "post wants your role is asked when you join. Not in that channel? You are put in it "
                    .. "without it showing in your chat. Leave it yourself and Forever Groups leaves it be. "
                    .. "Forever Groups never posts there." },
            { key = "noWhisperInvite", inverted = true, parent = "noGroupFinder",
                label = "Invite players who whisper me a needed role",
                desc = "A whisper like 'heal?' gets an invite while that role is still open.",
                tip = "While Forever Groups builds your group or has it listed (dungeons and quests), a "
                    .. "whisper like 'heal?' or 'dps lf group' gets an invite if that role is still open. "
                    .. "A whisper asking to join without a role gets asked which role they play." },
        },
    },
    {
        key = "languages", title = "Languages", languages = true,
        intro = "Like WoW's Group Finder, you are grouped with players whose game is in your language. Tick more "
            .. "languages to be grouped with those players too.",
        options = {},
    },
    {
        key = "joining", title = "Joining",
        intro = "What happens when a group wants you.",
        options = {
            { key = "noAutoAccept", inverted = true,
                label = "Join the group by itself once everyone accepted",
                desc = "After you accepted a group proposal, the leader's invite is accepted for you.",
                tip = "After you accepted a group proposal, the invite from that group's leader is "
                    .. "accepted for you, so you are in the group right away. Invites from anyone else "
                    .. "are never accepted for you." },
            { key = "noAutoAcceptAsked", inverted = true,
                label = "Join a group I asked to invite me by itself",
                desc = "An invite from a leader you asked is accepted while you are still looking.",
                tip = "When the leader of a group you (or Forever Groups for you) whispered to ask for an "
                    .. "invite sends it, you join at once while you're still looking. Invites from leaders "
                    .. "you didn't ask are never accepted for you." },
        },
    },
    {
        key = "group", title = "In the group",
        intro = "What Forever Groups does once your group is together.",
        options = {
            { key = "autoReplace",
                label = "Find a replacement by itself when someone leaves",
                desc = "As leader, a new player is looked for right away instead of asking you first.",
                tip = "As leader, when a player leaves before every boss is down, Forever Groups looks "
                    .. "for a replacement right away instead of asking you first." },
            { key = "noAutoShareQuests", inverted = true,
                label = "Share my dungeon quests with players who lack them",
                desc = "Your quests for the dungeon are shared with the players who don't have them yet.",
                tip = "In a group for a dungeon, your quests for it are shared with the players who don't "
                    .. "have them yet. With several Forever Groups players holding the same quest, one of "
                    .. "them shares it. Players without Forever Groups get every shareable quest (WoW "
                    .. "skips those who have it)." },
        },
    },
    {
        key = "messages", title = "Messages", editor = true,
        intro = "What Forever Groups says for you in whispers and party chat.",
        options = {
            { key = "noWhisper", inverted = true, label = "Whisper players before inviting them",
                desc = "A short whisper with the dungeon and role, sent right before the invite." },
            { key = "showSentWhispers", inverted = true,
                label = "Hide the whispers Forever Groups sends for me",
                desc = "The players still get them; only the copy in your own chat is left out.",
                tip = "The players still get them; only the copy in your own chat (\"To ...\") is left "
                    .. "out, and so are the answers of a leader Forever Groups asked for you (it answers "
                    .. "their questions about your level, class or spec). Whispers you type yourself, and "
                    .. "from anyone else, always show. /fg debug on shows everything." },
            { key = "noPartyAnnounce", inverted = true, label = "Post in party chat",
                desc = "As leader, says in party chat that the group is complete, and when you look for a "
                    .. "replacement." },
        },
    },
    {
        key = "display", title = "Display", extras = true,
        intro = "What Forever Groups shows besides its window.",
        options = {
            { key = "minimapHidden", inverted = true, label = "Show the minimap button",
                desc = "Left-click opens the window, right-click the settings." },
        },
    },
    {
        key = "sound", title = "Sound",
        intro = "How Forever Groups gets your attention when you need to answer.",
        options = {
            { key = "noSound", inverted = true, label = "Play a sound for proposals and a complete group",
                desc = "So you hear it while you are doing something else." },
            { key = "noFlash", inverted = true,
                label = "Flash the WoW icon in the taskbar when you need to answer",
                desc = "For group proposals and invites, so you notice them while the game is in the background." },
        },
    },
    {
        key = "advanced", title = "Advanced",
        intro = "For finding out why something does or does not happen.",
        options = {
            { key = "debug", label = "Debug messages in chat",
                desc = "Shows every message the addon sends and receives, and why groups do or do not form." },
        },
    },
}

local LANGUAGE_COLUMNS, LANGUAGE_WIDTH = 3, 170

local frame
local checks = {}
local languageChecks, languageArea = {}, nil
local styleRows = {}
local languageBoxes = {}
local menu, pages = {}, {}

local function findOption(key)
    for _, page in ipairs(PAGES) do
        for _, option in ipairs(page.options) do
            if option.key == key then
                return option
            end
        end
    end
end

-- true when the feature is on.
function Settings.isOn(key)
    local option = findOption(key)
    if not option then
        return false
    end
    local stored = ns.db[key] == true
    if option.inverted then
        return not stored
    end
    return stored
end

local function applied()
    ns.Status.refresh()
    ns.MinimapButton.refresh()
    ns.Window.refresh()
end

-- The languages to be grouped with, as WoW's Group Finder offers them each
-- time the window shows; the own language is always on.
local function refreshLanguages()
    if not languageArea then
        return
    end
    for _, check in pairs(languageChecks) do
        check:Hide()
    end
    local MatchLanguages = ns.MatchLanguages
    local own, accepted = MatchLanguages.own(), MatchLanguages.accepted()
    for i, code in ipairs(MatchLanguages.offered()) do
        local check = languageChecks[code]
        if not check then
            check = Widgets.check(languageArea.page, nil, function(self)
                MatchLanguages.set(code, self:GetChecked())
                applied()
            end)
            languageChecks[code] = check
        end
        local name = MatchLanguages.NAMES[code] or code
        check.label:SetText(code == own and string.format(ns.L["%s (your language)"], ns.L[name]) or ns.L[name])
        Widgets.fitClickArea(check)
        Widgets.tooltip(check, name, "You are grouped with players whose game is in a ticked language and who "
            .. "ticked yours, in the Forever Groups queue and in WoW's Group Finder.")
        check:ClearAllPoints()
        check:SetPoint("TOPLEFT", languageArea.x + ((i - 1) % LANGUAGE_COLUMNS) * LANGUAGE_WIDTH,
            languageArea.y - math.floor((i - 1) / LANGUAGE_COLUMNS) * 26)
        check:SetChecked(accepted[code] == true)
        Widgets.setEnabled(check, code ~= own)
        check:Show()
    end
end

local function currentPage()
    local key = ns.db.settingsTab
    for _, page in ipairs(PAGES) do
        if page.key == key then
            return key
        end
    end
    return PAGES[1].key
end

-- Options with a parent (the Group Finder parts) are greyed out while the
-- parent is off; their own value stays as it was.
local function refresh()
    for _, check in ipairs(checks) do
        check:SetChecked(Settings.isOn(check.option.key))
        local parent = check.option.parent
        local enabled = not parent or Settings.isOn(parent)
        Widgets.setEnabled(check, enabled)
        check.desc:SetAlpha(enabled and 1 or 0.5)
    end
    local current = Widgets.roleStyleKey()
    for _, row in ipairs(styleRows) do
        row.selected:SetShown(row.style.key == current)
    end
    for _, box in ipairs(languageBoxes) do
        local chosen = ns.db.language == box.code
        Widgets.paintOutline(box, { 1, 1, 1, chosen and 0.08 or 0.03 },
            chosen and { 1, 0.82, 0, 1 } or { 1, 1, 1, 0.3 })
        box.label:SetTextColor(chosen and 1 or 0.8, chosen and 0.82 or 0.8, chosen and 0 or 0.8)
    end
    refreshLanguages()
end

local RELOAD_POPUP = "FOREVERGROUPS_LANGUAGE_RELOAD"

local function chooseLanguage(code)
    if ns.db.language == code then
        return
    end
    ns.db.language = code
    refresh()
    if StaticPopupDialogs and StaticPopup_Show then
        StaticPopupDialogs[RELOAD_POPUP] = {
            text = ns.L["The new language shows everywhere after reloading the interface. Reload now?"],
            button1 = ns.L["Reload"],
            button2 = ns.L["Later"],
            OnAccept = function()
                ReloadUI()
            end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
        }
        StaticPopup_Show(RELOAD_POPUP)
    end
end

-- A wrapped line of grey text; returns the y under it.
local function note(page, text, x, y, width, font)
    local line = Widgets.text(page, font or "GameFontDisableSmall")
    line:SetPoint("TOPLEFT", x, y)
    line:SetWidth(width)
    line:SetText(ns.L[text])
    return line, y - math.ceil(line:GetStringHeight() or 12)
end

-- The language of Forever Groups itself: Automatic (WoW's) or one of the
-- translations, as boxes on one line.
local function buildLanguage(page, y)
    local header = Widgets.header(page, "Language of Forever Groups")
    header:SetPoint("TOPLEFT", 18, y)
    local _, below = note(page, "The language of this addon's windows and messages to you. Whispers to other "
        .. "players stay English, so everyone can read them.", 22, y - 24, TEXT_WIDTH)
    y = below - 10
    local x = 22
    local choices = { { name = ns.L["Automatic"] } }
    for _, choice in ipairs(ns.Locale.CHOICES) do
        choices[#choices + 1] = choice
    end
    for _, choice in ipairs(choices) do
        local box = Widgets.backdropFrame("Button", page)
        box:SetHeight(24)
        Widgets.addOutline(box)
        box.code = choice.code
        box.label = Widgets.text(box, "GameFontHighlightSmall", "CENTER")
        box.label:SetPoint("CENTER")
        box.label:SetText(choice.name)
        local width = (box.label:GetStringWidth() or 60) + 20
        box:SetWidth(width)
        box:SetPoint("TOPLEFT", x, y)
        box:SetScript("OnClick", function()
            chooseLanguage(choice.code)
        end)
        x = x + width + 8
        languageBoxes[#languageBoxes + 1] = box
    end
    return y - 34
end

local function buildMatchLanguages(page, y)
    local header = Widgets.header(page, "Languages you are matched with")
    header:SetPoint("TOPLEFT", 18, y)
    languageArea = { page = page, x = 22, y = y - 26 }
    return y - 26 - math.ceil(ns.MatchLanguages.mostOffered() / LANGUAGE_COLUMNS) * 26 - 12
end

local function paintMenuItem(item, chosen)
    item.chosen = chosen
    item.fill:SetColorTexture(1, 1, 1, chosen and 0.08 or 0.04)
    item.fill:SetShown(chosen or item.hovered == true)
    item.bar:SetShown(chosen)
    item.label:SetTextColor(chosen and 1 or 0.85, chosen and 0.82 or 0.85, chosen and 0 or 0.85)
end

-- The chosen subject's page shows and its menu entry is lit.
local function showPage(key)
    ns.db.settingsTab = key
    for _, page in ipairs(PAGES) do
        pages[page.key]:SetShown(page.key == key)
        paintMenuItem(menu[page.key], page.key == key)
    end
    refresh()
    if key == "messages" then
        ns.MessagesWindow.refresh()
    end
end

local function buildMenuItem(page, i)
    local item = CreateFrame("Button", nil, frame)
    item:SetSize(MENU_WIDTH - 20, MENU_ROW - 2)
    item:SetPoint("TOPLEFT", 14, MENU_Y - (i - 1) * MENU_ROW)
    item.fill = item:CreateTexture(nil, "BACKGROUND")
    item.fill:SetAllPoints()
    item.bar = item:CreateTexture(nil, "ARTWORK")
    item.bar:SetWidth(3)
    item.bar:SetPoint("TOPLEFT", 0, 0)
    item.bar:SetPoint("BOTTOMLEFT", 0, 0)
    item.bar:SetColorTexture(1, 0.82, 0, 1)
    local text = item:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    text:SetPoint("LEFT", 12, 0)
    item:SetFontString(text)
    item:SetText(ns.L[page.title])
    item.label = text
    item:SetScript("OnClick", function()
        showPage(page.key)
    end)
    item:SetScript("OnEnter", function(self)
        self.hovered = true
        paintMenuItem(self, self.chosen)
    end)
    item:SetScript("OnLeave", function(self)
        self.hovered = false
        paintMenuItem(self, self.chosen)
    end)
    menu[page.key] = item
end

local function buildStyleRow(parent, style, y)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(PAGE_WIDTH - 44, 32)
    row:SetPoint("TOPLEFT", 22, y)
    row.style = style
    row.selected = row:CreateTexture(nil, "BACKGROUND")
    row.selected:SetAllPoints()
    row.selected:SetColorTexture(1, 0.82, 0, 0.15)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    for i, role in ipairs(Widgets.ROLES) do
        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(28, 28)
        icon:SetPoint("LEFT", 4 + (i - 1) * 32, 0)
        Widgets.paintRoleIcon(icon, role, style)
    end
    local label = Widgets.text(row, "GameFontHighlight")
    label:SetPoint("LEFT", 112, 0)
    label:SetText(ns.L[style.label])
    row:SetScript("OnClick", function()
        Widgets.setRoleStyle(style.key)
        refresh()
        applied()
    end)
    styleRows[#styleRows + 1] = row
end

-- The page's title and what it is about, then each option: its check box
-- and, under it, a line that says what it does.
local function buildOptions(page, spec)
    local title = Widgets.text(page, "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 18, -6)
    title:SetText(ns.L[spec.title])
    local _, y = note(page, spec.intro, 18, -30, TEXT_WIDTH + 4, "GameFontHighlightSmall")
    y = y - 14
    for _, option in ipairs(spec.options) do
        local check = Widgets.check(page, option.label, function(self)
            local on = self:GetChecked() and true or false
            if option.inverted then
                ns.db[option.key] = not on or nil
            else
                ns.db[option.key] = on or nil
            end
            if option.key == "noLfgChannel" then
                ns.LfgChat.settingChanged()
            end
            if option.key == "noGroupFinder" and on then
                -- A click may search: fill the lists right away.
                ns.LfgList.search()
            end
            refresh()
            applied()
        end)
        check.option = option
        local x = option.parent and 40 or 18
        check:SetPoint("TOPLEFT", x, y)
        if option.tip then
            Widgets.tooltip(check, option.label, option.tip)
        end
        local desc, below = note(page, option.desc, x + 24, y - 21, TEXT_WIDTH - (x - 18))
        check.desc = desc
        checks[#checks + 1] = check
        y = below - 10
    end
    return y - 4
end

local function buildExtras(page, y)
    local iconsHeader = Widgets.header(page, "Role icons")
    iconsHeader:SetPoint("TOPLEFT", 18, y)
    y = y - 26
    for _, style in ipairs(Widgets.ROLE_STYLES) do
        if Widgets.roleStyleAvailable(style) then
            buildStyleRow(page, style, y)
            y = y - 34
        end
    end
    y = y - 8
    local demo = Widgets.button(page, "Show the demo", 200)
    demo:SetPoint("TOPLEFT", 22, y)
    demo:SetScript("OnClick", function()
        frame:Hide()
        ns.Demo.start()
    end)
end

local function build()
    frame = Widgets.window("ForeverGroupsSettingsFrame", "Forever Groups Settings", WIDTH, HEIGHT)
    local divider = frame:CreateTexture(nil, "ARTWORK")
    divider:SetWidth(1)
    divider:SetPoint("TOPLEFT", MENU_WIDTH, MENU_Y + 4)
    divider:SetPoint("BOTTOMLEFT", MENU_WIDTH, 16)
    divider:SetColorTexture(1, 0.82, 0, 0.25)
    for i, spec in ipairs(PAGES) do
        buildMenuItem(spec, i)
        local page = CreateFrame("Frame", nil, frame)
        page:SetPoint("TOPLEFT", MENU_WIDTH + 8, MENU_Y + 2)
        page:SetPoint("BOTTOMRIGHT", -8, 12)
        pages[spec.key] = page
        local y = buildOptions(page, spec)
        if spec.languages then
            y = buildMatchLanguages(page, y)
            buildLanguage(page, y)
        end
        if spec.editor then
            ns.MessagesWindow.build(page, PAGE_WIDTH, y)
        end
        if spec.extras then
            buildExtras(page, y)
        end
    end
    frame:SetScript("OnShow", function()
        showPage(currentPage())
    end)
end

-- page: one of PAGES' keys ("finding", "messages", "display", ...); without
-- one the last page used.
function Settings.show(page)
    if not frame then
        build()
    end
    frame:Show()
    showPage(page or currentPage())
end

function Settings.toggle(page)
    if frame and frame:IsShown() and (not page or page == currentPage()) then
        frame:Hide()
    else
        Settings.show(page)
    end
end

-- Adds an entry to WoW's own AddOns settings that opens this window, if this
-- client has that settings API.
function Settings.register()
    local api = _G.Settings
    if type(api) ~= "table" or type(api.RegisterCanvasLayoutCategory) ~= "function" then
        return
    end
    local panel = CreateFrame("Frame")
    local text = Widgets.text(panel, "GameFontNormalLarge")
    text:SetPoint("TOPLEFT", 16, -16)
    text:SetText("Forever Groups")
    local open = Widgets.button(panel, "Open Forever Groups settings", 220)
    open:SetPoint("TOPLEFT", 16, -48)
    open:SetScript("OnClick", function()
        Settings.show()
    end)
    pcall(function()
        local category = api.RegisterCanvasLayoutCategory(panel, "Forever Groups")
        api.RegisterAddOnCategory(category)
    end)
end

-- The subjects and their options, for the tests.
Settings.PAGES = PAGES

ns.Settings = Settings
