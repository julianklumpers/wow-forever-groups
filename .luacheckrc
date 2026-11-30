std = "lua51"
max_line_length = 120
codes = true
exclude_files = { ".lua51/", "dist/", ".lua/", ".luarocks/", ".install/", "libs/", "new-design/" }

local wow_read_globals = {
    "HideUIPanel",
    "LFGParentFrame",
    "LFGInvitePopup",
    "StaticPopupSpecial_Hide",
    "MenuResponse",
    "InputUtil",
    "GameTooltip_AddNormalLine",
    "GameTooltip_SetTitle",
    "UIDropDownMenu_AddButton",
    "UIDropDownMenu_CreateInfo",
    "UIDropDownMenu_Initialize",
    "UIDropDownMenu_SetText",
    "UIDropDownMenu_SetWidth",
    "ACCEPT",
    "Ambiguate",
    "C_AddOns",
    "ChatFontNormal",
    "GetBuildInfo",
    "GetLocale",
    "seterrorhandler",
    "C_ClassTalents",
    "LOCALIZED_CLASS_NAMES_MALE",
    "C_Spell",
    "C_Traits",
    "C_ChatInfo",
    "C_GameRules",
    "C_LFGList",
    "C_PartyInfo",
    "C_Texture",
    "C_Timer",
    "ChatFrameUtil",
    "ChatFrame_AddMessageEventFilter",
    "ChatFrame_RemoveChannel",
    "CreateFrame",
    "DECLINE",
    "Enum",
    "FlashClientIcon",
    "GameTooltip",
    "LibStub",
    "GameTooltipText",
    "GameTooltipTextSmall",
    "GetGeneralPlaystyleString",
    "GetTexCoordsForRole",
    "IsInRaid",
    "UIParent",
    "UISpecialFrames",
    "UNKNOWNOBJECT",
    "UnitClass",
    "UnitRace",
    "UnitSex",
    "UnitExists",
    "UnitIsConnected",
    "UnitIsDeadOrGhost",
    "UnitIsUnit",
    "UnitGUID",
    "UnitIsPlayer",
    "UnitIsVisible",
    "NotifyInspect",
    "hooksecurefunc",
    "debugstack",
    "WorldFrame",
    "CanInspect",
    "CheckInteractDistance",
    "ClearInspectPlayer",
    "InspectFrame",
    "Constants",
    "UnitGroupRolesAssigned",
    "GetBuildInfo",
    "GetChannelName",
    "GetCursorPosition",
    "GetChatWindowChannels",
    "GetNormalizedRealmName",
    "GetNumGroupMembers",
    "GetServerTime",
    "GetTime",
    "GetPhysicalScreenSize", "GetQuestLink",
    "InCombatLockdown",
    "InviteUnit",
    "IsInGroup",
    "IsInInstance",
    "GetBattlefieldStatus",
    "GetMaxBattlefieldID", "ERR_GROUP_FULL", "ERR_INVITE_PLAYER_S", "C_PvP", "IsTrialAccount", "IsVeteranTrialAccount",
    "GetBattlefieldEstimatedWaitTime",
    "JoinChannelByName",
    "JoinTemporaryChannel",
    "SetChannelPassword", "ChannelUnban", "ChannelUnmoderator", "GetNumDisplayChannels", "GetChannelDisplayInfo",
    "SetSelectedDisplayChannel", "GetNumChannelMembers",
    "Minimap",
    "RaidNotice_AddMessage",
    "RAID_CLASS_COLORS",
    "RaidWarningFrame",
    "ChatTypeInfo",
    "LeaveChannelByName",
    "NUM_CHAT_WINDOWS",
    "PlaySound",
    "RemoveChatWindowChannel",
    "SOUNDKIT",
    "Settings",
    "SendChatMessage",
    "StaticPopup_Hide",
    "AcceptGroup",
    "CreateColor",
    "CreateFont",
    "GameFontNormalLarge",
    "Mixin",
    "BackdropTemplateMixin",
    "CLASS_ICON_TCOORDS",
    "STANDARD_TEXT_FONT",
    "StaticPopup_Visible",
    "StaticPopup_Show",
    "ReloadUI",
    "LeaveParty",
    "UnitFullName",
    "UnitInParty",
    "UnitIsGroupLeader",
    "MenuUtil",
    "ChatFrame_SendTell",
    "ChatFrame_OpenChat",
    "UnitLevel",
    "UnitName",
    "UnitSetRole",
    "date",
    "issecretvalue", "canaccessvalue", "GameFontNormalSmall", "GameFontHighlightSmall", "GameFontNormal", "GameFontDisableSmall", "UnitFactionGroup", "geterrorhandler", "C_QuestLog", "QuestLogPushQuest", "QuestMapFrame_OpenToQuestDetails", "ToggleQuestLog", "WorldMapFrame", "C_EncounterJournal", "EJ_GetEncounterInfoByIndex", "EJ_GetInstanceForMap", "EJ_GetCreatureInfo", "EJ_GetInstanceByIndex", "EJ_GetNumTiers", "EJ_SelectInstance", "EJ_SelectTier", "GetNumQuestLogEntries", "GetQuestLogTitle", "C_Map", "UiMapPoint", "C_SuperTrack", "UnitPosition", "CreateVector2D", "GetInstanceInfo",
    "strsplit",
    "time",
}

-- core/ gets plain Lua 5.1 only, so a WoW API call there fails the lint.

files["wow/"] = {
    read_globals = wow_read_globals,
    globals = {
        "ForeverGroups",
        "ForeverGroups_OnAddonCompartmentClick",
        "ForeverGroupsCharDB",
        "ForeverGroupsDB",
        "DungeonQueueDB",
        "DungeonQueueCharDB",
        "SLASH_FOREVERGROUPS1",
        "SLASH_FOREVERGROUPS2",
        "SLASH_FOREVERGROUPS3",
        "SlashCmdList",
        "StaticPopupDialogs",
    },
}

local probe_read_globals = { "GetCVar", "SetLFGComment", "GetFileIDFromPath", "GetQuestsCompleted", "GetLFGRoles", "LFGInvitePopupAccept_OnClick", "LFGInvitePopup_Show", "SetLFGRoles",
    "ChannelBan", "ChannelUnban", "DisplayChannelOwner", "GetChannelDisplayInfo", "GetChannelRosterInfo",
    "GetNumChannelMembers", "GetNumDisplayChannels", "SetChannelOwner", "SetChannelPassword",
    "SetSelectedDisplayChannel", "C_Club", "DEFAULT_CHAT_FRAME", "ChannelModerator",
    "ChannelUnmoderator" }
for _, name in ipairs(wow_read_globals) do
    probe_read_globals[#probe_read_globals + 1] = name
end

files["probe/"] = {
    read_globals = probe_read_globals,
    globals = {
        "ForeverGroupsProbeDB",
        "SLASH_FOREVERGROUPSPROBE1",
        "SLASH_FOREVERGROUPSPROBE2",
        "SlashCmdList",
        "StaticPopupDialogs",
    },
}

files["tests/helpers/wowmock.lua"] = {
    read_globals = { "setfenv", "unpack" },
}

-- Test helpers that pin math.random to an extreme.
files["tools/random_high.lua"] = { globals = { "math" } }
files["tools/random_low.lua"] = { globals = { "math" } }

files["locales/"] = {
    max_line_length = false,
}

-- The design system's constructors (DS:CreateX) give their frames methods
-- that take the frame as self.
files["wow/ui/ds/"] = {
    ignore = { "432/self", "212/self" },
}
