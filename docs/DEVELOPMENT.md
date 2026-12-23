# Forever Groups — development notes

How the addon works inside, for anyone reading or changing the code. The player-facing overview is the
[README](../README.md).

## Parts

The addon by part, with its main files. `/bugscan` and `/cleanup` scan a part by it, so it names every file in `core/` and `wow/`
(`tests/parts_spec.lua` fails otherwise): a new file goes in with its part.

| Part | What it does | Main files |
|---|---|---|
| Matchmaking | The Forever Groups queue: who is grouped with whom, proposals, roles | `core/engine`, `matchmaker`, `queue`, `election`, `proposal`, `protocol`, `roles`, `dungeons`, `groupsize`, `zones`, `config`; `wow/main`, `queues` |
| Channel and network | The hidden channel, sending, who is online, version check | `wow/comm`, `channellog`, `channelguard`, `presence`, `version`, `events`; `core/outbox`, `ratelimit` |
| Group Finder search | Searching WoW's Group Finder, the own listing, posts in WoW's LookingForGroup channel | `wow/lfglist`, `lfgchat`, `keysearch`, `input`, `lfglisting`, `features` |
| Filling a group | Inviting Group Finder players, with whispers | `wow/filler`, `autofill`, `invites`, `whisperinvite`, `whispers`, `messages`; `core/fill`, `lfgpick` |
| Join a group | Asking leaders to invite the player, reading their answers | `wow/lfgapply`; `core/asks`, `replies` |
| Leading and wishes | Class choices and the level limit | `wow/partycompose`, `questcompose`, `partylevels`; `core/compose`, `levels`, `classes` |
| In the group | Places, roles, specs, item levels, entrance, bosses, replacements, taking the lead, the raid of ten | `wow/group`, `raid`, `groupview`, `groupplaces`, `run`, `takelead`, `partystatus`, `partyroles`, `rolesync`, `spec`, `inspectspec`, `itemlevel`, `entrances`, `zonemap`; `core/specs`, `dungeonbosses`, `dungeonbossdata` |
| Quests | The questing queue, finding and sharing quests, dungeon quests to pick up | `wow/quests`, `questqueue`, `questfinder`, `questgroup`, `questshare`, `questprep`, `questwelcome`; `core/questmatch`, `dungeonquests`, `dungeonquestdata`, `groupquests`, `groupquestdata` |
| Battlegrounds | The battleground tab and its search, a leader's places | `wow/bgqueue`, `bgfinder`, `bgcompose`; `core/battlegrounds`, `bgmatch`, `compose` |
| Raids | The raid tab (beta): joining or leading a raid through the Group Finder, the leader's plan, in the raid (bosses, groups, loot) | `wow/raidfinder`, `raidcompose`, `raidrun`; `core/raids`, `raidloot` |
| Window and UI | The window, status, notices, the demo | `wow/ui/`, `wow/status`, `seekstatus`, `notify`, `demo` |
| Other | Commands, bug report, log, languages, translations | `wow/slash`, `diagnostics`, `log`, `matchlanguages`, `playstyle`, `party`; `core/locale`, `languages`, `playstyles`, `locales/` |

## Layout

- `core/` – pure Lua 5.1, no WoW API: protocol, queue, matchmaking, election, proposals, engine
- `wow/` – thin WoW layer: hidden channel, send queue, invites, `/fg` commands (`/dq` still works); `wow/ui/` window and proposal popup;
  the main window is `wow/ui/window.lua` plus its parts in `wow/ui/window/` (shared, card, setup, left, dungeonlist, dungeonquests, compose, levels,
  quests, battlegrounds, raids, attunement, tabs). It is one screen per tab that stays the same while choosing, searching and in a
  group: the tabs (not in a group Forever Groups follows), the role tiles with join/lead and the playstyle (`W.layoutChoices`), then the
  status (`W.layoutStatus` in `card.lua`: a title line such as "In queue 4:31 as DPS" with the crown when leading,
  a line or two under it, and on the Dungeons tab the group's five places as place cards, `W.paintPlace`; with a group the
  dungeon's name and "Group complete · Relaxed · 3 of 5 at the entrance" on one line), the class choices only while
  not searching (`W.layoutCompose`; while searching the places take their spot), the level limit, then the list to
  tick with "Looking now" on its header line (`W.layoutHeaderLooking`, for dungeons, quests and battlegrounds);
  while the tab's queue searches the list makes way and "Looking now" follows the status title instead
  (`W.layoutLookingAfterStatus`); once Forever Groups follows a group, its actions come instead of the dungeon
  list (`W.layoutActions`: Waypoint to entrance, Share my quests, Quest progress). The bottom row has Find group (Stop while searching, with roles,
  how much is ticked and whether you join or lead on its left, `W.searchSummary`; under it, while searching, a green
  line with the time and what Forever Groups is doing: "joining X's group" or "forming a new group (4/5)",
  `W.paintSearchLine`), Find replacement, Remove LFG
  listing and, for a member whose leader has no addon, Make me leader. A party member sees the status and places
  without role tiles. When a group Forever Groups follows starts (a run, a questing group) the window turns to its
  tab (`W.followGroupTab`), and the tabs make way while it lasts (`W.paintTabs` returns false, the inner panel
  moves up under the title bar: `W.fitInset`, `W.insetTop`), since a group leaves the other queues. A gear in the title bar, left of the close
  button, opens and closes the settings (`ui.settingsButton`); the connection is a dot on the left of the title bar, after the round icon, with its word ("Online" when plainly connected; `W.refreshConnection`); there is no
  connecting card; while connecting the dot pulses (an OnUpdate on the bar) and the join button reads
  "Connecting...". Hovering a member's place while a leader sets up the party tells the roles they are queued for
  and where those come from (`PartyRoles.sourceOf`)
- while the open tab's queue searches (or a group proposal waits) its choices stay in sight but are locked
  (`W.locked` in `shared.lua`): the role tiles show the roles the entry searches with, the others dimmed
  (`W.shownRoles`, the role rows' `SetState`). On the Dungeons tab, searching alone or as leader (also for open
  places of a group already followed, and filling with `/fg fill`), the role
  rows, join/lead, the playstyle, the level limit and the dungeon list stay too, locked (`lockedSearch` in
  `refreshDungeonsTab`; `W.layoutDungeonList(y, locked)` greys WoW's check boxes and All / None, the quests still fold
  open), with a lock and "Settings are locked while searching" at the bottom of the left column (`ui.lockNote`, `DS:CreateNotice`); a solo search shows no status
  card: Who is looking's banner and the footer say what goes on. In a complete group or a run Forever Groups
  follows the Dungeons tab's left column stays too, locked (`W.layoutChoices(y, true, busy)`). On the other tabs
  while their queue searches the choices are hidden altogether (`W.hideChoices`): the status, the places and Stop say
  what it searches with. To change anything the player presses Stop and finds a group again. Another tab's choices
  stay open.
- a line the addon says in party chat goes through `Whispers.sayParty`, which logs whether it went out (WoW is silent
  when it does not); the group-complete message also logs why it was not said
- every whisper the addon sends goes through `wow/whispers.lua` (`Whispers.send`), which hides its "To ..." echo in
  the player's chat with a `CHAT_MSG_WHISPER_INFORM` filter (exact text and name, for 10 s); a leader asked
  automatically (`Whispers.expectReplies`, 90 s) has their whispers kept out with a `CHAT_MSG_WHISPER` filter, and a
  question of theirs (`Replies.isQuestion`) gets the `askAnswer` message; joining their group ends the hiding
  (`Whispers.stopQuiet`), and each answer goes to the log (`Log.detail`). `core/replies.lua` reads English and the
  common words of Russian, German, French, Spanish and Portuguese (words split on spaces, punctuation and digits,
  so UTF-8 letters stay whole; Cyrillic listed capitalised too, as `string.lower` only lowers A-Z). Both filters are off with
  `db.showSentWhispers` or `db.debug`
- how a group comes about is kept out of sight: process lines use `Log.detail` (saved log; chat only with
  `/fg debug on`, `db.debug`), and `Status.current` adds the asking/filling details only with `db.debug`; the chat
  gets outcomes ("Group found for X: you're the Tank.")
- `wow/ui/findertab.lua` adds a launcher tab to WoW's Group Finder (`LFGParentFrame`, from the load-on-demand
  `Blizzard_GroupFinder_VanillaStyle`) with WoW's `LargeSideTabButtonTemplate`, under the last side tab (LFGForever's
  `LFGForeverBlizzardTab` when present, re-placed on show). It only opens our window and closes theirs
  (`HideUIPanel`, out of combat); that Group Finder is secure code, so its panels are never shown or read
- `tests/helpers/wowmock.lua` has no `require`, like WoW: a module loaded before one it uses fails the tests
- the main window's design system (`wow/ui/window/shared.lua`): one content box with the same margin (`W.MARGIN`,
  18) inside the gold frame's border on both sides, which is what the eye measures against; that border is about 8
  wide on the left and 6 on the right (`W.BORDER_LEFT`/`W.BORDER_RIGHT`, measured in game): `W.PAD` its left edge, `W.RIGHT` its right edge (`W.RIGHT_OFFSET` for a TOPRIGHT anchor), `W.CONTENT` its width.
  Gaps are steps of `W.SPACE` (4, 6, 8, 12, 16, 24). Rows of tiles or cards are cut with `W.columns(count, gap)`,
  which hands the pixels left over from dividing to the first columns so a row fills the box exactly (the role
  tiles and the party cards, both `W.SPACE.s` apart)
- the one-second tick (`wow/main.lua`) and the Group Finder's result listeners (`wow/lfglist.lua`) run each part in
  its own `pcall`: an error goes to WoW's error handler and the other parts go on
- Limiting levels (Dungeons and Quests tabs, under "Lead a group"): `core/levels.lua` (min and max, 0 for no limit on
  that side, `untilAt` as for the class wishes) goes with the queue entry as its 12th field (`<until>:<min>:<max>`)
  while the player builds the group and has switched it on (`wow/partylevels.lua`, `charDb.levelsOn`; `untilAt` always 0: it holds for as long as the queue
  entry). Each side is a default until the player types a level there
  (`PartyLevels.limit`): the lowest and highest level of the ticked dungeons (the queue entry's while queued), on the
  Quests tab or with none ticked the player's level ±3; a typed level (`charDb.levelLimit`, `{ min, max }`, nil for a
  default side) never changes by itself, and emptying the box puts the side back to its default (a limit saved
  before, with `at`, is dropped). A default never crosses a typed side. One limit
  for every ticked dungeon or quest; a ticked dungeon whose range has no level within it gets an orange warning
  (`PartyLevels.outside`). Matchmaking: an entry with a limit in force anchors its own group and takes only solo
  players whose level fits (`Matchmaker.candidateFor`, also used by `core/questmatch.lua`); it leads. `Fill.pick`
  (`levels`), applicants and the quest finder's invites take only listed players within it (an unknown level does
  not fit); Who is looking fades players outside it, with the reason in the row's tooltip (`item.unwanted`; also for
  a class without a free place) and "faded: outside your limits" in the table's caption; right-click still invites. A whisperer's level is not known: one who joins outside it is
  named in chat once (the party there when the limit began counts as fixed). The block (`wow/ui/window/levels.lua`):
  "Limit levels" with "from [ ] to [ ]" (numeric boxes, saved on leaving the box when changed; a default in grey, a
  typed level in white)
- Matching by game language (see Game language below): `core/languages.lua` goes with every queue entry of all three
  queues as its 13th field (`<code>:<mask>`, e.g. `deDE:3`)
- Choosing the classes in the party: a leader's class wishes per place of a dungeon group (`core/compose.lua`: places T, H, D, D,
  D; per place a mask of the nine classes, 0 for any; `untilAt` server time after which anyone may join, always 0
  from the window: the wishes hold for as long as the queue entry, without a time after which anyone may join). They go
  with the dungeon queue entry as its 11th field (`v2|Q|...|<lead>|<until>:<m>.<m>.<m>.<m>.<m>`; older clients
  ignore it) while the player builds the group (party leader, or alone with "Lead a group"; "Choose the classes in
  my party" is a title with the five place cards under it, no switch: a place without choices is "Any class",
  Reset clears them all (for a group of ten its own, `charDb.composeRaid`); the choices stay in `charDb.compose`, and the old switch `charDb.composeOn` is dropped
  at load, so choices kept while it was off count again; `wow/partycompose.lua`, set on join and on every
  change). While the cards show, they take the place of the party's place rows; a party member's card has the
  same tooltip with the roles they are queued for (`W.memberRoleInfo`, `W.showRoleInfo`). Only when the player saw them when the search began:
  each search the player starts (Find group in the window or `/fg join`, Find group on the Quests tab, Fill from Group
  Finder; not a replacement search or a restored queue) notes per tab whether the player built the group then (`PartyLevels.noteStart`, `charDb.wishesHidden`); a player who pressed Find group with "Join a group"
  and is made leader of the group Forever Groups builds for them keeps neither class choices nor level limit
  (`PartyLevels.wishesCount`). Among the group's places an open place with a wish shows the wished classes as round
  icons where the spec line goes (`row.classes` from `PartyCompose.freePlaces`, matched to the open places by role
  in order; `W.paintPlace`), their names on a client without the class icons. The player's own place and the party
  members' are fixed (no wish), each in the first place of their role. Matchmaking (`Matchmaker.findGroups`/
  `findPartialGroup`, given `now`): an entry with wishes in force only anchors its own group, takes only solo
  players (their class from their spec), narrows each candidate's roles to those with a place for their class
  (`restrictFor`), and a finished group must give everyone a place of their own (`pickFor`, `Compose.place`: exact,
  so two Mages don't share one Mage place); a player of unknown class only takes a place open to any class. Such
  an entry leads its group (`composer` in `chooseLeaderEntry`), and as an anchor it may also take players who queued
  before it (`candidateIndices`; they cannot take it in; also in `core/questmatch.lua` for a level limit).
  One seating decides the leader's own group for everything (`Compose.seat` through `PartyCompose`'s `layout`):
  the player and the party first: a player keeps the place they were seated in before (`charDb.composeSeats`, by
  name, also after a /reload), else a place of their role without a wish (they never use up a wish meant for
  someone still to come; a Mage leader wishing for a Mage wants a second one), only then a wished place their
  class fits. Then the players on their way (`Group.expectedPlayers`, their class from their queue entry, and the
  invites still out, `Filler.pendingPlaces`, sorted by name) with `match`: a wished place their class fits first,
  the strictest first, as that is what they were taken for; the place they get is remembered, so they keep it
  once they join. The queue entry sends every place so taken without a wish (`seat.wire`; the matchmaker knows
  these players, and held places, only by role, so it counts them without a class: `restrictFor(..., own)`)
  and the filler, applicants, whisper invites and Who is looking use the places left (`seat.free`). A new player
  is taken when everyone picked so far and they still all fit those places (`Compose.fitsPlaces`), not by
  deciding a place for each in turn. While a party member's name loads, the entry keeps what it sent. `syncEntry`
  sends the wishes and the level limit with every queue update in the same message; when it no longer fits, the
  update goes without them (reported once, `reportTooLong`), as `ns.join` does, and they are not tried again until
  they change (`engine.unfit`). The matchmaker checks the wishes
  as each candidate is added (`feasible`, `Compose.fits` on everyone's roles so far), so a set that can never fit
  is dropped at once; before each dungeon's search a quick matching tells whether the places can be filled at
  all by the anchor and its candidates (`Compose.canFill`), so a wish for a class nobody queued costs next to
  nothing, and all leaders with wishes together get at most `WISH_BUDGET` of a round's search (`wishLeft`). A leader with
  wishes or a level limit also checks a proposal itself and turns it down when a player does not fit
  (`Engine:proposalKeepsMyWishes`, as a matchmaker of an older version doesn't know them; classes as
  `restrictFor` counts them). A player the leader has no queue entry of (their messages don't reach the leader, or
  not yet after a /reload) is left to a matchmaker that announced the leader's version or a newer one
  (`Version.atLeastMine`, the engine's `trusts` option), in any place of its role (`anyClass` in `Compose`); with
  an older or unknown matchmaker the leader still turns it down. `Engine:changeEntry` keeps a field that does not fit the queue message out. An applicant's class comes from `GetApplicantMemberInfo`; a player who whispers has it from their
  Group Finder listing (`classToken`), else from the whisper's GUID (`GetPlayerInfoByGUID`, `CHAT_MSG_WHISPER`'s
  12th argument), and only gets a place open to any class when neither tells. With the class known, the answers name
  only the roles that class can take (`openFor`: it plays the role and a free place takes it); a class no open place
  takes gets the `whisperClass` answer once when they ask to join, name a role or answer the role question asked
  them ("Sorry, we are not looking for a Hunter right now."; other chat is left alone) and no role
  question. A class that plays one role only (Rogue, Mage, Hunter, Warlock) asking to join is invited for it at once
  when a place takes it, without the role question. Who is looking fades solo players who don't fit the places left. The
  block
  sits under the join/lead buttons on the Dungeons tab: the switch, and while it is on the five places side by side
  as place cards (below): the wished classes as their round `classicon-<class>` icons in a grid of up to three by
  three (on a client without those atlases by name in their class colour, two, then "+n more"), and the player's
  and the party's places with who is there (those can't be clicked). A place open to any class has a dashed edge, a
  "+" and "Any class". Each card is a dropdown like the playstyle's (a `DropdownButton` with WoW's dropdown
  arrow at its bottom right): WoW's own menu with "Any class" and a check per class the role allows, the names in
  their class colour, under a small header per armour they wear at the player's level, plate first
  (`Widgets.classesByArmor`, `Classes.byArmor`: Warriors and Paladins mail below 40 and plate from 40, Hunters and
  Shamans leather below 40 and mail from 40; the Who is looking class box the same). A header ticks all its classes,
  or clears them when all were: a check (a plain menu button did nothing in Forever's client) in
  `GameFontNormalSmall`, gold (set again, the check makes its text white), with its box and tick (`leftTexture1`, and `leftTexture2`, which WoW makes only while it is ticked) hidden and the text moved to the
  left, a `CreateSpacer` of 4 above it; what the client offers is logged once ("menu header: …"), and whatever is
  missing is left as WoW draws it. Open while ticking; our own list (`wow/ui/classmenu.lua`) on a client without it. And Reset.
- the note on the own Group Finder listing (`wow/ui/window/note.lua`, `W.placeNote` from `W.layoutChoices`, under
  the playstyle or Join / Lead; not on the Battlegrounds tab, nor when `C_LFGList.IsPlayerAuthenticatedForLFG`
  says no). Addons can't write a listing's note: WoW's own box (`LFGListingFrame.ActivityView.Comment`,
  `SetSecurityDisableSetText`/`SetSecurityDisablePaste`) is read by the client on every `CreateListing` and
  `UpdateListing`, ours too (probe `/fgp notebox`, 2026-12-05). So that box itself is moved into the left column
  (`SetParent` into `ui.noteHolder`, loading `Blizzard_GroupFinder_VanillaStyle` for it) while our window is open
  and WoW's tab is not, and given back when our window closes (to the anchors it had) or WoW's Create Listing tab
  shows (a post-hook on its `ActivityView` `OnShow`: WoW anchored the box to its parent of that moment, ours, and
  it goes back on that same point). Only its place, its edit box's width and its frame textures and scroll bar
  (alpha 0) change; its fonts and enabled state stay WoW's. The box moves only from a `C_Timer.After(0)`
  (`settle`, `giveBackLater`). The first version crashed the client (2026-12-05, EXC_BAD_ACCESS around WoW's
  Create Listing tab, not with Forever Groups off): it moved the box inside the `OnShow`, then still with our fonts
  and `SetEnabled`. Only its text is read (the letter count, `GetNumLetters`/`GetMaxLetters`); the example text is
  the box's `Instructions` font string. Locked like the other choices while searching, by a frame of ours over it
  (`ui.noteBlocker`): the listing keeps the note it went up with, as Forever Groups doesn't call `UpdateListing`.
  Paste doesn't work in it, also for the player. No way to fill it from an addon: `SetText`/`Insert`, a note in
  `CreateListing`, `SetLFGComment`, a `questID`, shift-click links, `StoreSecureReference` with our own box (no
  error, not read) and the box's history (`AddHistoryLine`: the client hung) were all tried (`/fgp notefill`).
  On the Quests tab a warning line under the box (`ui.noteWarning`) asks for a quest in the note when it names none
  of the quests queued for (the one the entry narrowed to, `QuestFinder.focus`), else of those ticked:
  `Quests.noteNames` takes the whole title or one telling word of it (4+ letters, not bytes; not "wanted", "quest"
  and such), whatever the case (`Locale.lower`, also Cyrillic and accented letters) or punctuation, and the quest's title in it is gold. The note is required there ("· required"
  instead of "· optional"): while `W.noteLacksQuest()` Find group / Create group stay off, with "Type your quest in
  the note first." (also the hint when a click gets through, e.g. an attunement step). Only while the box is in our
  window: with it in WoW's tab, or no box, nothing is required. Typing that makes the line come or go refreshes the
  window. Other players' notes can't be read (`/fgp noteread`, 2026-12-08), so this is the only use of note text.
- the test mock makes clients that used the addon before unless `fresh = true` (see Demo for a new player's
  first opening)
- matchmaking (`core/matchmaker.lua`): `findGroups` goes over the queue once, each entry in turn anchoring a group
  with the earliest feasible set behind it (an exhaustive search within `SEARCH_BUDGET` steps a round, each anchor at
  most `ANCHOR_BUDGET` of them, split over its dungeons with at least `DUNGEON_MIN_BUDGET` each, so one anchor no
  group can be formed for never keeps the anchors behind it from their turn, nor one dungeon that can never fill
  (players who don't take each other's language) the anchor's other dungeons; an anchor that found nothing never finds a group later in the same run, as groups only take players away).
  The questing matcher searches the same way, with its own budgets. The questing and battleground
  matchers share its helpers (`wantsKey`, `sharedKeys`, `sharesPlayer`, `addNames`, `orderByLeader`). All three keep
  every pair in a group to players who take each other's language (`Languages.compatible` against the anchor,
  `Languages.fitsAll` against everyone chosen so far, also for partial groups). The queue's
  sorted list (`Queue:list`) and the election's candidates are worked out once per change to the queue
- `media/` – `icon.tga` (64×64, 32-bit uncompressed, top-left origin; the only image in the package: the minimap
  button, the AddOns list and Who is looking) and the logo for README and download sites (`logo-1024.png`,
  `logo-400.png`); all three are the one logo, its SVG source `media/source/logo.svg` (the ribbon's font is Cinzel
  from Google Fonts). Render it with headless Chrome (`--screenshot --default-background-color=00000000`), scale
  down with `sips -z`, and write the icon as an uncompressed TGA (`sips -s format tga` gives RLE): a short Python
  script that decodes the PNG with zlib and writes the pixels as BGRA does it. `banner.png` (1600×1000, for the
  download sites, not packaged) comes from `media/source/banner/banner.html` with its three screenshots (`main.png` the window in the middle,
  `group.png` a complete group on the left, `found.png` the Group found popup on the right):
  `"Google Chrome" --headless=new --hide-scrollbars --window-size=1600,1000 --virtual-time-budget=5000
  --screenshot=banner.png file://…/banner.html`; swap a screenshot by replacing its PNG there and rendering again
- `probe/ForeverGroupsProbe/` – API probe addon for in-game checks (`/fgp help`)
- `tests/` – busted specs; `tests/helpers/sim.lua` simulates engines on a shared channel, and can lose, hold back
  and reorder messages (`Sim:drop`, `Sim:lossy` with a seed, `Sim:releaseHeld`); `tests/helpers/wowmock.lua` loads
  the full addon (per the .toc) into mocked WoW clients, with WoW's limits: one Group Finder search per click or key
  press, about two per 5 s on the server (`LFG_LIST_SEARCH_FAILED` "throttled"), and an invite holding a party
  place for 60 s from 0.2 s after it is sent (`ERR_GROUP_FULL` past five). Each input is a frame of its own (`GetTime()` moves by 1e-6 per input),
  a search only changes the result list when the server takes it, listings can have a `language` that only a search
  in that language returns (a `stray` one comes for any search), and `C_LFGList.ClearSearchResults` empties the
  list. A client logs in like WoW: `ADDON_LOADED`, `PLAYER_LOGIN`, then `PLAYER_ENTERING_WORLD` (with `loading = true`
  the test fires that itself, after what WoW reports while loading; `beforeLogin` sets the party known at login); `tests/outside_searches_spec.lua` searches as another addon would, and `tests/search_fuzz_spec.lua` plays
  random runs of our searches, other addons' searches, cleared lists, language changes and new listings, and checks
  after every step that no other language comes in, no one is listed twice, none of our searches is refused or
  blocked, and that the lists catch up (`FUZZ_SEEDS`, `FUZZ_STEPS`)

## How the network behaves

All clients join one hidden channel with a password (`wow/comm.lua`). Its name and password are put together at
load time from scrambled bytes (`unscramble`), so neither is plain text in the files (a test checks): that keeps
out a curious `/join`, not someone reading the code. Every version keeps both; changing them splits the network
(as 0.33.0 did, leaving the old `ForeverGroupsNet` and `DungeonQueueNet` at every join). Joining: 5 s after
login, then polled 15 s; WoW's refusal notices (`WRONG_PASSWORD`, `BANNED`, `WRONG_FACTION`, `THROTTLED`, and
`INVALID_NAME` / `YOU_LEFT` as the server move below; checked on both notice events, Forever sent `INVALID_NAME` as
`CHAT_MSG_CHANNEL_NOTICE_USER`; on Forever a refused join may also get no answer at all) become the reason in the
warning and in the connection detail, and the next try waits 30 s, 1, 2, then 5 min (`RETRY_WAITS`); the warning
comes once per reason, "Connected to the Forever Groups channel again." when it works; a join that raises an error
is retried the same way. The Group Finder sentence is left out while the Group Finder is turned off. `YOU_LEFT`
outside a join rejoins after 5 s. Inside a battleground or arena (`IsInInstance` kind `pvp`/`arena`, `inPvp`) WoW
blocks `JoinTemporaryChannel` even under pcall (`ADDON_ACTION_BLOCKED`, report 0.35.1 in Warsong Gulch, retried five
times): there `Comm.join` does nothing but note it (`afterPvp`, connection "Paused" with the reason), the echo check
is off, a dead channel is not left (`leaveAfterPvp`) and the old-channel announcement waits; the first
`PLAYER_ENTERING_WORLD` outside leaves if needed and joins after 5 s. Every join
attempt and every notice of the channel is logged (`channel: …`) and the last ten are in `/fg bugreport`
(`Comm.diagnostics`); the notices stay out of the chat frames (`hideNotice`, both notice events, also for the old
`ForeverGroupsNet`). Once per session, after the handshake, a released copy steps into `ForeverGroupsNet`, says its
version there (`Version.announcementText`, the `DQV|` ping older versions already read) and leaves after 5 s (also
when WoW lets it in only after the 10 s it waits: it leaves again then, and once more 30 s later), so
older versions show their own update warning (they need two players saying it). The developer copy never does:
`dev.copy` sits in the `--@do-not-package@` block the packager strips (`Comm.isDevCopy`), so testing a version
through the symlink before its release warns nobody.

**Server moves (seen 2026-11-29).** Accepting an invite can move the player to the leader's server ("the world
around you may have been refreshed"). From then on the channel delivers nothing to or from that player, not even
its own messages, while WoW still lists them as a member and sends no notice; the leader is not affected. A
/reload changes nothing; leaving the group brought `INVALID_NAME`, after which every join was refused
(`INVALID_NAME`, `YOU_LEFT`); logging out to the character screen and back in fixed it, also while still in the
group. Detection (`Comm`): every message we put on the channel echoes back to us (`echoed`); a send that has not
after 8 s (`ECHO_WAIT`, checked every 2 s; the echo normally takes under a second, and until the channel is seen
dead the player misses proposals and spoils them for the others) gets a version announcement after it, and when that
does not come back within 8 s either, the channel is dead (`channelDead`); also on `INVALID_NAME` while in the channel and when the
handshake gets no answer 5 times (Forever Groups then starts anyway under `Party.unitName("player")`, so far always
the name the channel shows, so a player whose channel is dead from the login on still has the Group Finder and the
party; the same when a join is refused, for any reason or with no answer from WoW, `startAnyway`, while the join is
retried). An idle client sends only every 5 min, so 3 s after joining or leaving a group
it announces its version (`onRosterUpdate`): a move is seen about 20 s after the invite. Not while a boss fight's lockdown holds messages, nor in the demo.
Dead: leave the channel and join again after 10 s, then 2 and 5 min (`RECOVER_WAITS`), never a chat line (asking
players to log out and in does not get them to do it; user's choice): from the second time the connection detail
says "WoW moved you to another server; log out to the character screen and back in (/reload does not help)", and a
join refused as the move (`MOVED`) is only in the status and the log, never warned. "Connected … again." only
follows a join warning that did go to the chat (`warned`). While dead (also after a join refused as the move) the bar
still says Connected when the Group Finder is on ("Not connected" confused players; user's choice), with the detail
"WoW cut you off from the Forever Groups channel (it moved you to another server). Groups come from WoW's Group Finder
until it is back, at the latest after your next login."; with the Group Finder off it says Not connected with the
`MOVED` text.

**Relay, parked (2026-11-29).** Other Forever addons found the same: the channel's member list stays right while
delivery stops (BFF, github.com/Shtian/bff-wow PR #133; RareNet and OneForAll gave up on channel messages), and they
use addon whispers. A whisper relay for a player whose channel is dead (another addon user passes its messages on,
everyone whispers it theirs, a relayed player never matchmaker) was built and tested in the mock, then parked: with
few addon users there is rarely anyone to relay, and the groups come from the Group Finder anyway (user's choice).
It is on the branch `parked/channel-relay` (a snapshot of the whole working tree then). Not covered either way: a
one-way split between internal servers (the echo works on both sides), trial accounts (no addon messages on Forever
at all). The developer copy has `/fg chandead`: the channel acts dead for that client (nothing sent, nothing heard)
and back, to see the detection and the status in game.

**Channel journal (`wow/channellog.lua`).** Not seen in game yet: how often moves happen, how often a laggy channel
comes close to the 16 s, whether a move comes with a loading screen. So the
channel's health goes into the log as `channel: …`, and in the developer copy only (a `--@do-not-package@` block;
other players don't need it, user's choice) also into its own journal, `ForeverGroupsDB.channelLog` (400 lines, date
and character name, kept across sessions; the busy saved log fills within hours), and its last 60 lines into
`/fg bugreport`. Only the developer's own client is journaled: from the other side we see what reached us. `Comm` writes everything `remember` did (joins, WoW's notices, dead and back), the
start with version and group, each loading screen (`PLAYER_ENTERING_WORLD`: login, reload or loading screen), joining
or leaving a group and whether the echo of the probe after it came back (with the time), an echo later than 3 s (at
most once a minute, with how many since: `SLOW_ECHO`), and on dead the time since the last echo and the group. Back
after dead: how long and how many rounds.

Only the channel's owner (and moderators) can set a password, ban or appoint moderators. The creator owns it; when
the owner leaves WoW usually hands ownership to a member (seen live: `SET_MODERATOR` then `OWNER_CHANGED` with the
full name), but a channel can also end up with no owner at all. `wow/channelguard.lua`: the owner is read from the
roster after joining and after the handshake (`C_ChatInfo.GetChannelRosterInfo`, after `SetSelectedDisplayChannel`,
read again up to 5 times 2 s apart while WoW has not filled it yet;
`CHANNEL_OWNER` and `SET_MODERATOR` notices give the first name only) and from `OWNER_CHANGED`. While this client
owns it: on becoming owner and on every `PASSWORD_CHANGED` not its own (its own = by itself, by full or first
name, within 5 s of its reset; a password typed by hand counts as foreign) it sets the password again, at most once
per 10 s so two clients can never take turns; `PLAYER_BANNED` is answered with `ChannelUnban`, `SET_MODERATOR` of another player
with `ChannelUnmoderator` for every moderator in the roster. All three work from a timer (probe 2026-11-23; unban
and unmoderator only seen not blocked). With another owner or none it only logs.

A party member heard from in the party (they run Forever Groups) but silent on our channel for 7 min, with us on
the channel that long too, gets one debug log line per session (not the chat) (`Presence.checkSplit`, every 60 s; skipped while a
member's name is still loading, so nobody is forgotten; a member who is offline but still in the party is skipped
and forgotten until they speak in the party again): most likely WoW moved them to another server (see above),
else an older version, or Forever's split of custom channels between internal servers
(reported on Blizzard's forum in November 2026).

Queued players re-send their entry every 45 s.
The matchmaker is the queued player whose client has been online longest (ties by name), so the role stays with a
stable client. The three likeliest matchmakers also send a keep-alive (`v2|K`) every 10 s; one that is silent for 25 s
is skipped and the next takes over. Any message of a player counts as alive in both queues (dungeons and questing),
and a keep-alive is only sent when the client sent nothing else in the last 10 s, so a player in both queues sends
one stream of keep-alives, not two. A client that joins asks for the state (`v2|S`); queued players (in both queues: the questing engine answers the
dungeon protocol's sync too) answer with their
entry and re-send the open proposals they made or answered, so the newcomer knows who is reserved. Proposals resolve
on every client, so they complete even if the matchmaker disappears.

Messages wait in a send queue (`core/outbox.lua`, 6 at once and 1 per second) while WoW throttles or blocks them;
some are worthless once late and expire there: a proposal after 8 s (before its members would count as gone), an
answer after 30 s, a keep-alive after 10 s. A send WoW refuses with a code we don't know (or that raises an error) is
retried 2 s later, up to 3 tries, before it is dropped; only an invalid prefix, message or chat type is dropped at
once. Every refused send is logged with WoW's code (`-> … [retry, code 9]`), version pings too. A proposal of ours
that expired or was dropped is called off on this client too (`Engine:cancelOwnProposal`, from `Comm.onDropped`):
its players are free again and nobody counts as gone. Only one that never went out: a copy resent for a newcomer
(`Engine:resendOpenProposals`) that expires does not call off a proposal that reached the channel before
(`proposalsOut`). While nothing can go out (not on the channel, or a boss fight's
chat lockdown: `Comm.canSend`, the engine's `canSend` option) the matchmaker proposes no groups at all.

Messages can get lost or arrive late, so a proposal is built to end the same way on every client. While it is open
each member sends its own answer again every 8 s (`Config.ANSWER_RESEND`), and an answer that arrives before its
proposal is kept for 10 s (`earlyAnswers`). A member whose group formed leaves the queue with
`v2|L|<matchmaker>|<seq>`, which counts as its Yes (a plain `v2|L` is a No; older clients ignore the extra fields),
and a client that formed the group answers anyone still sending answers for it with its Yes again (at most every
4 s). A proposal that reaches a member more than 10 s after it was made (the matchmaker already counts that member as
gone) is answered with a conflict and a new heartbeat, so the member keeps its place; one older than 30 s is
ignored. A member who already said Yes to a proposal answers a second one that would win the election with a
conflict and stays with the first (`Engine:handleOwnInvolvement`): the others may have formed it with them already.
An entry that answered with a conflict is left out of matchmaking for 15 s (`Config.CONFLICT_PAUSE`) or until
a heartbeat with a changed entry arrives (`Queue:upsert` keeps `conflictAt` over one that changes nothing, as the
heartbeat sent with the conflict itself; else a leader whose wishes refuse a player it can't see would get the same
proposal every round). A queue entry lives on its own heartbeats only (`updatedAt` in `core/queue.lua`): any
message keeps a player alive for the keep-alive check, but not their entry, so a lost leave can't keep them in a
queue they left. `tests/network_spec.lua` covers each case, and a run with 15% of all messages lost (25 seeds) checks
that nobody leaves the queue without a group and that no leader misses the group its members formed. The answers
sent again cost about 0.5 messages/s at 30 queued (`LOAD=1` load test).

Every message speaks only for the player WoW names as its sender: a queue entry whose first member is someone else
is ignored, answers count for the sender only, and a party's queue status is only taken from the party leader. A
player who sends more than 20 messages in a burst, or more than one per second for a while, is ignored for 5 minutes and
taken out of the queue (`core/ratelimit.lua`); a normal client never gets near that, since its own send queue allows
6 at once and 1 per second.

Who is online: every message counts as a sign of life, each client announces itself (its version) when it
connects and every 5 minutes, and when a newcomer connects the others answer with their announcement a random
moment later: at most one per client every 10 s (a planned one serves every newcomer until it goes out), and with
more than 10 online only about 10 of them, the rest showing up at their next announcement (`wow/presence.lua`).
The same answers tell an older client that it is behind. Hovering "Connected" lists them; `/fg online` prints them.

Clients announce their version on login (`DQV|0.8.0|v2`, outside the `v2|` protocol so a client that only speaks an
old protocol still understands it). When an older client announces itself, a few newer ones answer (each waits a random moment and stays quiet once two others did). A client
warns its player once at least two other players run a newer version (one player cannot trigger it with a made-up
version), says so in the window's connection line, and repeats the warning on every login until the player updates.
A change that breaks the protocol bumps `Protocol.VERSION`; old clients then ignore the new messages and are told
they can no longer be matched with players who updated.

## Development

Lua 5.1, luacheck and busted are installed locally in `.lua51/`
(`uvx hererocks .lua51 --lua 5.1 --luarocks latest`, then `luarocks install luacheck busted luacov`).

```sh
.lua51/bin/busted                 # run tests
.lua51/bin/luacheck .             # lint
.lua51/bin/busted --coverage && .lua51/bin/luacov   # coverage report in luacov.report.out
SOAK_SEED=7 SOAK_STEPS=2000 .lua51/bin/busted tests/soak_spec.lua   # a longer random session
REALISTIC_SEEDS=60 REALISTIC_STEPS=300 .lua51/bin/busted tests/realistic_spec.lua   # more realistic groups
LOAD=1 .lua51/bin/busted tests/load_spec.lua   # channel load measurement (left out of the normal run)
LOAD_CLIENTS=150 LOAD_SECONDS=300 .lua51/bin/busted tests/load_spec.lua   # a bigger one
.lua51/bin/lua tools/simulate.lua busy 60 1 5 grace   # matchmaking variants (scenario, minutes, seed, runs, set)
.lua51/bin/busted --helper=tools/random_high.lua   # math.random() pinned to 0.999 (also tools/random_low.lua: 0)
python3 tools/mutate.py wow/x.lua 'fixed' 'buggy' tests/x_spec.lua   # KILLED when a test catches the bug; the file
                                  # is always put back (after a hard kill, by the next run from <file>.mutate-backup)
python3 tools/cleanscan.py wow/bgfinder.lua wow/raidfinder.lua   # functions nothing calls, repeated code blocks
python3 scripts/package.py        # dist/ForeverGroups-<version>.zip with only what the .toc loads
```

In Claude Code, `/bugscan [scope]` (a local command in `.claude/commands/bugscan.md`) runs a bug
scan of the uncommitted changes or of one part from the Parts table (without a scope it asks which): two reviewer agents (logic and state; the real client, translations and the
mock), every finding checked, each real bug fixed with a regression test and a mutation check.

`/cleanup [scope]` (`.claude/commands/cleanup.md`) cleans up the same scopes without changing behaviour: it scans with
`tools/cleanscan.py` (module functions no source file calls, with how many tests use them; blocks of 6+ code lines
found twice or more) and luacheck, two reviewer agents look for dead and duplicated code and for refactor and
efficiency gains (DRY, SOLID, KISS), safe cleanups are applied and the other proposals are offered to choose from.
The protocol, SavedVariables keys, translation keys and globals WoW calls stay as they are.

`tests/soak_spec.lua` runs ten simulated players doing random things in both queues (joining, leaving, answering
proposals, logging out) and checks after every step that nobody is stuck: no queue held without a proposal in the
other, no proposal open past its deadline, no popup without a proposal or proposal without a popup. The mock keeps
Group Finder results secret during chat-messaging lockdown (`World.SECRET`), as Midnight does.

`tests/realistic_spec.lua` has a leader build a group from the Group Finder among players who behave as seen in the
game: invitees who accept, decline, are already in a group or never answer; members whose Deadly Boss Mods sets
their role from their spec after joining and after their /reloads (first DAMAGER, then the spec's role); whisperers
of a fixed class who chat ("got ya", ":)"); and the leader's own /reloads. After every second rules must hold: every
member plays the role they were invited for (once the changes have been answered), no invite goes into a full
party, nobody is asked their role after being told it is not needed, at most three times per session, a
member's agreed role survives the leader's /reload, and whoever the filler's own rules (`Fill.pick` on the newest
results, with the filler's open roles, exclusions, places and class rules) would pick is invited within 2 s, as far
as places are free and no queue proposal is open (so a filler that skips someone or stalls fails it). A rule found broken in the game gets a behaviour here, so the
test looks for it in combinations nobody wrote down. (Seeded; REALISTIC_SEEDS and REALISTIC_STEPS search longer.)

`tools/simulate.lua` compares matchmaking variants without the game, second by second: Forever Groups players arrive
(roles, classes, 1-3 of 6 dungeons, some duos) and others see their entry 1-2 s later, the real
`Matchmaker.findGroups` / `findPartialGroup` run every 5 s at a moment of their own, and a player without a group
invites simulated Group Finder listings with the real `Fill.pick` / `Fill.plan` (60% accept after 5-20 s, the rest
time out after 30 s). A player with a possible partner waits the variant's `grace` first (`PARTNER_GRACE`, one
matchmaking round as `Config.MATCH_ROUND`), and with `hold` a group that builds leaves a role a queued solo Forever
Groups player can play to them for `holdFor` s (one round, as `addonRoles` in `wow/filler.lua`); one who invited anyone is a party for the matchmaker (open invites are reserved roles), two parties never merge, and an entry
whose invites fill the group leaves the matchmaker until a place opens (as `wow/main.lua` parks it). Every variant
replays the same arrivals and answers. Sets (`Sim.VARIANT_SETS`): `main` (current, no partial groups, no class
variety, no partner grace), `hold` (one round, 20 s, or no place left to Forever Groups players), `level` (with and
without the level preference), `adaptive` (the strict class time fixed at 5, 2 or 1 minutes, or growing with the
listed players available; measured: shorter saves at most ~30 s and gives 2-3x the class doubles, so 5 minutes stays)
and `grace` (0-20 s). Dungeons have levels (15-31) and players pick only those their
level fits; the "levels" column is the average gap between a group's highest and lowest level. The table shows groups by source (full from the queue, partial, a
lone player's own), the wait of queued players until their group is complete (average, median, 90th percentile, max),
who is still waiting at the end, groups with two of a class in one role or three of a class, Forever Groups players
per group, and the matchmaker's time per round. Left out: playstyles, languages, class wishes, asking listed groups
first. `tests/simulate_spec.lua` runs a short one so it keeps working.

`tests/load_spec.lua` (only with `LOAD=1` or a `LOAD_*` setting) measures the channel load: many dungeon engines on one channel, with players logging in and
out, reloading, queueing and answering proposals, once at a quiet login rate and once at a busy one (`LOAD_LOGINS`,
about what ~5000 players online would give). It prints the messages per second by kind, the queue messages per
queued player (and what that means for 1000 queued), how long a newcomer and a reloaded matchmaker take to see the
whole queue, the wait until a group per role, and how long `findGroups` takes on queues of 250 to 1000 players.

In game, `/fg selftest` tells which client features Forever Groups can use, and `/fg bugreport` opens the version,
the self-test, the addon's last errors (kept by a chained error handler, `wow/diagnostics.lua`) and the log, ready
to copy.

## In game

`/fg` (or the AddOns menu at the minimap) opens the window: role, dungeons, Join/Leave.

The minimap button (`wow/ui/minimap.lua`) is made with LibDBIcon-1.0 and a LibDataBroker launcher (bundled in
`libs/`, loaded first in the TOC; `libs/` is left out of luacheck), so minimap tools such as Leatrix Plus handle it
like any other addon's. It always shows the logo (`Widgets.ICON`); the status, the channel and what the clicks do
are in its tooltip. Left-click opens the window, right-click the settings, drag moves it (`db.minimapIcon`, which
takes over the old `db.minimapAngle`); `db.minimapHidden` hides it. The logo pulses while a group proposal waits.

`/fg join <tank|healer|dps> [auto | dungeon, ...]`, `/fg leave`, `/fg status`, `/fg dungeons`,
`/fg accept`, `/fg decline`, `/fg invite`, `/fg debug`, `/fg log [n]`,
`/fg style <relaxed | learning | serious | expert>`, `/fg progress`, `/fg demo`, `/fg changelog`.

What's new (`wow/ui/whatsnew.lua`): once per version, 6 s after logging in, a window with this version's top three
new, improved and fixed points (`WhatsNew.NOTES`, up to three each, a part without points left out; English only,
its fixed words are translated), the number of points in the `RELEASES.md` sections it covers (a small version
covers the ones before it too, as most players skip versions), and the CurseForge files page in a box to copy (WoW can't open a web page). It
waits while in a fight, the demo or a group proposal, and counts as seen once shown (`db.whatsNewSeen`, the
version). A fresh install gets the version as seen (the demo welcomes a new player). Escape closes it; `/fg
changelog` opens it again. At the main window's scale, like the proposal popup.

### Playstyle

A dropdown on the line under the role tiles, on the left (dungeons tab only; `W.buildPlaystyle` in `wow/ui/window/setup.lua`): the choice
and WoW's own dropdown button (atlas `common-dropdown-a-button`, with its `-hover` and `-pressedhover` states; the
plain `Arrow-Down-Up` when the atlas is missing) in a rounded box like the role tiles, as wide as the longest
playstyle, on a `DropdownButton` whose `SetupMenu` builds WoW's own menu with a radio per
playstyle (its tooltip says who you're grouped with). A client without `DropdownButton` gets our own list instead
(`wow/ui/playstylemenu.lua`). It offers "Any" (the default, `Playstyles.ANY`) and the four playstyles of WoW's Group
Finder: Relaxed, Learning, Serious or Expert (the words come from `GetGeneralPlaystyleString`). "Any" goes with
everyone; Learning and Relaxed players are grouped together, and so are Serious and Expert ones; the two camps never
are (`core/playstyles.lua`). The playstyle travels in the queue entry, the matchmaker keeps each group within one camp,
and a client turns down a proposal that mixes them. The proposal popup, the status and the party message name the
group's playstyles, the one most players picked first (on a tie the calmer one). While the popup asks, the main window
steps aside (`Window.stepAside`) and comes back once the proposal ends, if it was open (`Window.comeBack`).

**WoW's menus and the Gamepad UI** (`wow/ui/ownmenu.lua`). With WoW's Gamepad UI on (`InputUtil.IsGamepadUIEnabled`),
any WoW menu an addon opens taints Blizzard's gamepad manager: its close runs `SecureHelper` →
`FrameControlsManager:SetFallThroughCatcherActive` → … → `MainActionBarFrame:UpdateInteractIcons` in the addon's
taint, WoW forbids `SetPreferredGamepadInteractTarget()` and the controller's interact button stays blocked until a
reload (player report on 0.34.0, also BuffFrame's secret `expirationTime` errors after it; LFGForever and OpenMap
note the same). So every WoW menu goes through `OwnMenu`: `OwnMenu.setup(button, generator)` instead of
`SetupMenu` (playstyle, class places, Filter) replaces the button's `SetMenuOpen` (what its mouse down and
`OpenMenu` call), `OwnMenu.context` instead of `MenuUtil.CreateContextMenu` (player menu), `OwnMenu.reopen` /
`OwnMenu.close` instead of `OpenMenu` / `CloseMenu` (`CloseMenu` only while WoW's menu is open). While the Gamepad UI
is on they open our list instead, filled by the same generator through a stand-in for WoW's menu description
(titles, buttons with submenus, checks, radios, dividers, spacers, tooltips, `SetEnabled`, `AddInitializer` with
`fontString`/`leftTexture1` as WoW's, so `Widgets.classesByArmor`'s headers look the same). A check's click keeps
it open and builds it again (`MenuResponse.Refresh`, the default for a check), any other click closes it; a click
elsewhere or the owner hiding closes it. Not on `UISpecialFrames` (no Escape): the Gamepad UI's own closing of
windows reads that list.

The proposal popup (`wow/ui/proposal.lua`) follows the design: 336 wide at the main window's scale (its size from the grip and its shrinking to fit), the dungeon's picture as a banner with round
top corners (`DS:CreateRoundedArt` with square bottom corners and `CoverFile` for a texture and its crop from
`Dungeons.art`; a questing or battleground group has no picture and a shorter banner), a green "GROUP FOUND" pill,
the playstyles in a tag, the name, the level range in the dungeon list's level colours and "You play" with your
role. Then a row per place (44 high): a round portrait (spec art in a ring of the class colour, the role icon on
its bottom edge; a dashed ring for an open place), crown, class icon and name in the class colour ("You" for
yourself, your row lit in your class colour with an accent on its left edge), spec in the text colour and class
muted, and the answer in a circle (green check, gold "?", red cross). Under them "3/5 accepted", the time left with
a clock (`media/ui/icon-clock.tga` from `tools/uitextures.py`), a segment per player (green once they accepted) and
a thin gold bar for the time, then Decline and Accept (WoW's own `DECLINE` / `ACCEPT` words).

The Group Finder side uses WoW's own field (`generalPlaystyle` of a search result, Enum.LFGEntryGeneralPlaystyle):
groups are only asked and players only invited when their playstyle fits (a listing without a readable one is kept),
the "looking" counts only count those, and Forever Groups's own listing gets the group's playstyle (Relaxed when nobody
has one; WoW requires one). Adding the playstyle changed the protocol to `v2`, so clients up to 0.7.0 no longer
take part and are told to update.

### Game language

Players are grouped by the language of their WoW client, as in WoW's Group Finder (`core/languages.lua`,
`wow/matchlanguages.lua`). The own language is `GetLocale()` as the Group Finder names it (enGB → enUS, esMX →
esES, ptPT → ptBR); the player is grouped only with players of their own language unless they tick others in
Settings → Languages, "Languages you are matched with" (`db.languages`, a set of the extra codes; the old
`db.ownLanguageOnly` is cleared on load). The boxes are the codes `C_LFGList.GetAvailableLanguageSearchFilter()`
offers when the window shows (else enUS, deDE, esES, frFR, ruRU, ptBR), the own one ticked, greyed out and marked
"(your language)"; names are translated texts, not native ones (Western fonts have no Cyrillic).

Every queue entry (dungeons, quests, battlegrounds) carries the owner's language and the languages the owner takes
as the 13th field of `Q`: `<code>:<mask>`, the mask a bit per code of `Languages.CODES` in that order (enUS 1,
deDE 2, esES 4, frFR 8, ruRU 16, ptBR 32; the own bit always set), so `deDE:3` is a German client that also takes
English players. New codes go at the end of the list. A field that does not decode (an unknown code, no own bit) or
is missing (older versions, a client language outside the list) means unknown, and an unknown entry goes with
everyone. Two players may be in one group only when each takes the other's language; a party counts as its owner.
The matchers check every pair, and `Engine:proposalFitsMyEntry` turns down a proposal with a queued player who does
not fit (as for a playstyle). Ticking a box changes the entries of all three queues at once (`Engine:setLanguage`).
WoW's Group Finder searches with the same languages (`languageFilter` in `wow/lfglist.lua`: the own one and the
ticked ones it offers). The "looking" counts, the waiting counts of the Quests and Battlegrounds tabs, Who is looking
and the filler's and auto-fill's look at queued partners leave out players of a language that does not fit
(`Engine:sharesLanguage`). When the queue message is too long, `ns.join` and `syncEntry` drop the class wishes and
level limit first and then the language (reported once, `reportTooLong`): the entry then goes with everyone, and the
language comes back with the next join; `QuestQueue.join` does the same with the questing level limit and the
language. When an update does not fit even without them, the engine keeps the language its published entry still
has. The settings list only the codes of `Languages.CODES` (and the player's own) and keep room for all of them
(`MatchLanguages.mostOffered`).

### Spec

Forever has one specialization per class, with the three Classic talent trees side by side in one retail-style
talent tree (`C_ClassTalents` / `C_Traits`). A talent's column (its x position: below 4000, below 8000, above) tells
its tree, and the tree with the most points is the player's spec (`core/specs.lua`, `wow/spec.lua`; a tie means no
spec). The spec never takes part in matchmaking. When the spec changes (or the first time), its roles are ticked
(Feral ticks Tank and DPS); after that the player's own ticks stay, so a healer can still queue as DPS. Queueing with
roles that fit none of the spec gives a warning, nothing more. The spec travels in the queue entry ("SHAMAN2"), so
the proposal popup and the group's places show it for players with Forever Groups, and the whispers the addon sends name
it ("Level 20 Enhancement Shaman (DPS) here, could you invite me…"); the invite whisper only names it when the
player's own text has `{spec}`.

The role tiles show the class in that role (`Specs.forRole`, `Widgets.setTileLook`): the tree it plays the role with
(the current one if it fits, else the first), as retail's spec art (atlas `spec-thumbnail-<class>-<spec>`, cut to the
tile around its upper middle, under a gradient dark at the bottom; Feral as tank gets the guardian art), with a small
role icon at the bottom left and the role and the tree's name (when it is certain) on one line beside it. The art
exists in Forever's client for all nine classes (`/fgp classart`, `/fgp specart`). Unticked tiles are dimmed and grey;
a role the class can't play keeps the plain tile with the large role icon. "Needed most" is a small label at the top
left. Every place of a group in the window is the same place card (`wow/ui/window/placecard.lua`, `W.addPlaceParts`
and `W.paintPlace`): the group's places while searching and in a group. (The party composer's and the group panel's places are
round portraits instead: `W.paintPortrait` in the same file, on cards made with `W.newClassCard(…, true)`, which
leaves the place card's parts out; a look per place says what goes in it (`RINGS`: member solid in their class colour,
invite solid bright bronze (its disc in their class colour, `look.fill`), the others dashed: wished and open
dim bronze, left red; in the group panel a status pill over each (`look.status`, its colour from
`Widgets.describeDistance`'s `tone` for members; `statusRoom` keeps a row level), the leader's crown before the
name, members and invites on a faint panel (`look.panel`); a warm fill darkening to the edge,
`portrait-vignette.tga`; the player's own in a glow of their class colour), under it the title, a line and up to two notes; the portrait's size follows the column's width (`geometry`), with a soft dark
shade behind it (`media/ui/glow-round.tga`), a ring (`portrait-ring.tga`, dashed `portrait-dashed.tga` for an open
place; all three from `tools/uitextures.py`), the role in a small disc over its bottom, one class's icon big or up
to four two by two (a "+n" disc as the fourth when more), a member's art masked round, and under it the name or
class with the dropdown's arrow and the spec or role; `W.memberSpec` gives the spec line for both kinds.) A thin rounded
edge drawn by the card itself, the role in the top left corner as on the role tiles (on a frame of its own above
the edge and art); a member's card shows their spec art when the spec is known (their
own, learned from the queue or by inspecting; `Spec.indexOf`, `Specs.artFor`) and plays the place's role; else the
tree their class plays that role with (`Specs.forRole`: a Feral druid healing shows Restoration; the group popup
the same through `Spec.labelInRole`); when several trees could, or nothing is known, their class's emblem
(`classicon-<class>`, dimmed), both filling the card; the name is always in the small font on one line (cut off with
"..."), the class's round icon right before it, the two centred together, and the line under it has the spec only
(the class name and spec on a client without class icons); where the points per tree are known (the player,
members with Forever Groups who sent them, and members once inspected: `Spec.learn` keeps them, `Spec.treesOf`) it
names the tree with the most points and any
other with at least a third of all points, most first ("Shadow/Holy" for 0/20/31 or 0/5/6, "Shadow" for 0/3/8,
"Holy" for 0/51/0), so it works at low level too (that line is 2 points smaller than the name, set from
`GameFontHighlightSmall`'s own size, as a font set by hand outlives `SetFontObject`); else, when no tree of theirs plays the place's role (a
Shadow priest in a healer's place, a Protection warrior as DPS, both with two trees that could) or nothing is known
yet, that line names the place's role ("Healer", "DPS"). An invited player shows dimmed with "invited 0:24" or
"frees in 0:24", an open place with a wish a gold edge and the wished classes, an open place without one a dashed
edge with "open" (with "+" and "Any class" where it can be chosen). Name and spec (or the invite line) sit in the
middle of the card. In a group a row comes under that: the distance (a dot and "at entrance", "120 yd", "far
away", or "offline" in red for a member WoW calls not connected, `UnitIsConnected`, which also brings the row
when it would show no distances) at the bottom left and the quests ("3 quests", left out for a member without Forever Groups) at the bottom
right, each in its half of the card (cut off with "..." rather than overlapping) and 3 points smaller than the name
(the spec 2); name and spec stay in the middle of the whole card; every card has the same height
(`W.PLACE_HEIGHT`, room for that row included) in every view, class choices too; the role icons are fully opaque, also of open and invited places; art is cut to shape by `Widgets.coverAtlas`. In the
rounded boxes (role tiles, member places) art runs up to the border and follows the round corners through a mask
(`Widgets.roundArt`, `Interface\Common\common-iconmask`; `/fgp mask`); without mask support it stays 5 px in. `/fg demo` shows the places with a
whole group (see Demo below).

### Raids tab (beta)

Forever opens three raids on 2026-12-09: Barrow Deeps (10 players), Hyjal Summit (20) and Onyxia's Lair (40),
listed in `core/raids.lua` with their bosses (Hyjal Summit from OneForAll's data, which has them from wowtbc.gg's
Forever loot tables; Barrow Deeps from the client's achievement as the guides read it, with Chillhowl where older
data had Deepscar Matriarch), Onyxia's entrance (Dustwallow Marsh 52.6, 76.8, from QuestieDB Forever; the
others are not known yet) and its attunement (quest 6502 Alliance, 6602 Horde, `C_QuestLog.IsQuestFlaggedCompleted`).
A raid's card shows its loading screen from the client behind it (`art`: file id and the picture's place in the
file as OneForAll's tool measured them; `Raids.art` cuts it to the card's shape from the middle; darkened with
`SetVertexColor` so the text reads, a little lighter on the chosen card). Barrow Deeps has no loading screen in the
client (not found with `/fgp loadscreens`, which shows file ids by the forty): it uses OneForAll's own picture
(`media/raids/barrow-deeps.tga`, GPL-3.0, halved to 512 x 256).
Before the patch the client has no raid in its Group Finder (`/fgp raids`, 2026-12-03: categories 2 Dungeons, 116
Quests & Zones, 118 Battlegrounds, 120 Custom; only Upper Blackrock Spire has more than five players). Since the
patch (`/fgp raids`, 2026-12-10) category 114 Raids holds 838 Onyxia's Lair (40), 1987 Hyjal Summit (20) and 1988
The Barrow Deeps (10), all in activity group 290; Upper Blackrock Spire stays 837 in Dungeons. These are fixed in
`core/raids.lua` (`activity`); `LfgList` takes each once WoW has it in category 114 (`raidsNeeded`, again at most
once a minute while none is there), with the name WoW gives as the local one (`Raids.setActivity`), and searches
category 114 for them (`raidCategory`); raid results are a fourth kind (`searchRaids`, `raidListings`),
each with `open` (the raid's size less its members) and WoW's places left per role only when some are left and they
add up within `open` (for Upper Blackrock Spire they did not, so a raid's may not either). `/fgp raidapi` reads what
a raid leader's addon may do (subgroups, loot, markers, assistant, ready check), with `try` from timers.

The tab (`wow/ui/window/raids.lua`) shows the role tiles, Join or Lead and the playstyle, and in the middle the raids
by size (`Raids.bySize`; within a size by `order`) in sections that fold open one at a time (`charDb.raidSection`:
the size opened, 0 for none; by default the chosen raid's, else the smallest). A section's header has its size, how
many raids, their names while folded and how many groups with room for the player its raids have; an open one shows
a row per raid: its picture, where it is and its bosses, this week's lockout (`RaidFinder.lockout`, from
`GetSavedInstanceInfo` after `RequestRaidInfo`; by size only for a raid alone of its size, `Raids.onlyOfSize`; a raid kept among
the dungeons, UBRS, shows it only once WoW reports one, as Classic gave it none), groups
with room for the player (leading: every listed group with room, `RaidFinder.groupsWithRoom` for all roles, as the
leader joins none; the section's count too) and who looks per role, and "Attunement needed" while Onyxia's quest is not done. One raid
is chosen at a time (`charDb.raid`), and its row folds open at once (`charDb.raidFolded` keeps it shut after the
square button at the row's right folds it; that button on another row chooses that raid). The row's card
(`row.card`) grows round what it folds open, the raid's picture cut to its whole height (`Raids.art` with the
card's width / height); the row itself stays the line that chooses. Inside, each part has no box of its own, only
a line on top (`W.newRaidPart`): that it opens on 9 December while the Group Finder does not list it, leading the
plan and loot rules, then the bosses, attunement or key and the entrance (Waypoint where known). While the
player still needs the raid's attunement (`W.raidAttuning`), joining or leading, the row folds open to the
attunement alone. `Raids.attunementProgress` reads each quest of the chain (`quests[step]`: done, in the log;
all done once the step's last quest is) and counts them per step (`count`); the attunement shows "done/total" after
each step's title and the current step's quests in a box (`step.list`, `paintQuests`: turned in, the first not
done as Next, the rest dimmed).

Upper Blackrock Spire (`ubrs`) is a raid WoW keeps among the dungeons (`dungeon = "29"`, its activity 837 fixed in
`lfg`, `Raids.byDungeon`): no raid activity of its own, left out of the raid search, and
found with the dungeons' search instead (`RaidFinder.search`, `RaidFinder.dungeonIds` in `searchParts`' main part
while the Raids tab shows or it is looked for). `LfgList.raidListings` adds its dungeon listings as raid ones
(`raids = { "ubrs" }`, `open` its size less the members), so joining, leading, Who is looking and the counts treat it
as any raid; `RaidFinder.searched`/`secondsSinceSearch` read the dungeon search for it. On the Raids tab an input
searches, after the attunement's dungeons, a chosen raid kept among the dungeons, then the raids, then (for the
counts) the dungeons of those raids. A dungeon search for the tab covers only what it needs (`searchParts` returns
those dungeons alone and no rest while the Raids tab shows, so no 100-result cap cuts them and no rest search uses up
the server's room), and never goes out while one is on its way or within 10 s of one that covered them
(`searchDungeons`, `RAID_DUNGEON_AGE`): a tab click (age 0) after the window opened sent a second search whose
answer threw the first away, and Upper Blackrock Spire showed only 15-20 s later. Onyxia's attunement steps in it have Find group, which opens the Raids tab with
it chosen and finds a group there. Where the design has more (`INFO` in the tab, so far Barrow Deeps): a line beside the raid's name,
its key item (`key`: the Brooch of the Wardens, item 277136 from Wowhead's Forever data; its name from
`C_Item.GetItemNameByID` once WoW has it, its icon and rarity colour from `RaidFinder.itemIcon` and
`RaidFinder.itemColor`, "1/1" or "0/1" from `C_Item.GetItemCount` with the bank,
`RaidFinder.hasKey`), the raid group it usually takes (`typical`) and the ways in. While the player still needs
Onyxia's attunement (`RaidFinder.attuned`), its box shows the quest chain instead of the boss
(`wow/ui/window/attunement.lua`): per faction (`attunement` in `core/raids.lua`, from QuestieDB Forever: the quests
of each step, who starts it and where) the start with a Waypoint to the quest giver until a quest of it is done or
in the log, then the steps, each done once its last quest is (`Raids.attunementProgress` over
`C_QuestLog.IsQuestFlaggedCompleted` and `IsOnQuest`), named after one of its quests in the player's language
(`C_QuestLog.GetTitleForQuestID`, asked for with `RequestLoadQuestByID`; the English name until then), with its
places (zones by `C_Map.GetMapInfo`, dungeons by `Dungeons.name`), for the player's own faction
(`UnitFactionGroup`). A step not done has a button after its places (on a row under them when they don't fit):
Queue up for its dungeon, else Find group for its elite quests the Quests tab can queue (`W.questsOf`: rows of
the quest log, else `GroupQuests.nearby`), with how many look for it (`QueueWindow.playersLooking`, each player
once; shown once the Group Finder searched that dungeon or those quests' zones). The Raids tab's searches cover
them too (`W.attunementSearch`, only for the chosen raid while not attuned, the steps not done): an input there
searches the attunement's dungeons first when stale (added to the dungeon search's main part, `searchParts`), else
the raids, else the elite steps' zones (with the Quests tab's), one search per input. A click ticks only that (`charDb.lastDungeons`, or `W.chooseQuest` with the step's first quest), opens the tab (`W.openTab`, as a
tab click) and presses Find group there; while that tab's queue already searches, or a group is followed, it only
opens the tab. An elite step (pill "Elite") always has Find group: with none of its quests to queue it only opens
the Quests tab, without a count. After the raids open, the
activity ids, boss names and entrances are to be read from the client (as for dungeons) instead of the guides.

Leading (Lead alone, `charDb.wantsLeadRaids`, or as the leader of a party or raid) shows the plan above the chosen
raid's box (`wow/ui/window/raidcompose.lua`): "Your raid" with Any class or Choose classes, then the raid's groups of
five spots (two columns, four for 40), each spot a role and the classes it takes (a mask; with one class the spec's
name follows: `RaidCompose.specName`, four columns show the class alone; several: a class icon for each, each under the one before (the first on top), and their names,
"Druid / Paladin / Warrior", or "4 classes" where the names don't fit beside the role icon), a role alone ("Any healer", its role icon as big as a class icon; also with every class of the role
ticked, kept as any class) or open ("Open · any class", a + in
a dashed ring: `media/ui/circle-dashed.tga` from `tools/uitextures.py`); the role icon after a name is as big as Who
is looking's, and a group named by its spots (`RaidCompose.groupKind`: Tanks, Healers, Casters, Melee, Ranged, Open).
Any class (the default) shows the typical layout of the raid's size (`LAYOUTS` in `wow/raidcompose.lua`, from the
user's designs for 10, 20 and 40; another size: its `typical` roles) under a note: each spot takes any class of its
role, a player of its class invited first (`RaidCompose.preferred` in `RaidFinder`'s picks). Choose classes starts
from that layout and is the leader's own (`charDb.raidCompose[raid].spots`): each spot is a dungeon place's dropdown
(`W.newClassCard` with the tab's own source: role, Any class, the classes by armour; `RaidCompose.setRole`,
`setClasses`); × opens a spot; Start from typical and Clear all. A spot takes only its classes, an open spot any
role and class (`RaidCompose.places`). The tab's redraw leaves the plan shown (`W.hideRaidWidgets(true)`), as hiding
a dropdown's button closes its menu. Seating (`RaidCompose.seating`): a player first takes a spot that prefers their class for a
role of theirs, then the rest as for a battleground leader (`Compose.seatPlaces`), with the invites out. In WoW's
raid each member is moved to the raid group of their spot (`RaidCompose.sortRaid`, from `RaidFinder.tick`: out of
combat, one move a second, `SetRaidSubgroup` into a group with room, else `SwapRaidSubgroup` with a member not in their
own group, each once; after the raid became full it goes on for `SORT_TIME` s, with the roles the players were
invited with). Member i of the roster is named by the raid unit `raid<i>` (`Party.unitName`), as the roster's own
name form is unmeasured. `/fgp raidapi try` (2026-12-05): `SetRaidSubgroup` from a timer moves the member (1 to 2);
`SwapRaidSubgroup` not tried yet. From timers `PromoteToAssistant` and `DoReadyCheck` work too, `SetRaidTarget` is
forbidden (ADDON_ACTION_FORBIDDEN), and `SetLootMethod("group")` left the method as it was (3): that call wants
`Enum.LootMethod`, a number (2 master looter, 3 group loot), not a word; LayerSwap sets it by number on Forever. The
loot rules (Need / Greed, MS > OS, Soft reserve, +1 per item, loot master) are what the raid's loot follows in the raid
(below). Their tick boxes are WoW's own (UICheckButtonTemplate); what the leader ticks is kept in `charDb.lootRules`
(by rule key, else `RaidLoot.DEFAULTS`) and Soft reserve's per-player count in `charDb.lootReserve` (1 or 2).
Create group (`RaidFinder.start` with `lead`) lists the group in the Group Finder for the raid (`raid:` target, also
as a raid's leader) and invites players listed alone for it, longest listed first, only while each fits a free
place (`Compose.fitsFree`, with the `raidInvite` whisper), up to five in a party; then the party becomes a raid
(`C_PartyInfo.ConvertToRaid`) and fills up to the raid's size. Applicants to the listing who fit a free place are
invited on the next input (`RaidFinder.takeApplicant`; before the raid, only while the party's five places, invites
out included, have room). The `raidInvite` whisper goes to each player once. An invite holds its place for 62 s or until declined or
refused. It ends once the raid is full, when the group breaks up (once a second member joined: the party of one
WoW makes of the first invite does not count), or when someone else leads; a /reload keeps it
with the invites out. Find group
(`wow/raidfinder.lua`) is for a player on their own: it lists them in the Group Finder for the raid
(`Listing`'s `raid:` target), so leaders browsing there can invite them, and asks the leaders of listed groups for
the raid with room for one of their roles (`RaidFinder.groupsWithRoom`; a group whose places per role WoW does not
give, `*_REMAINING`, has room for any role: `readResult` guesses those only for a party), one at a time, the fullest first (the
`raidAsk` whisper; 20 s each, at once on a no; answers and questions as for dungeons). An invite from a leader asked
or from a leader whose group is listed for the raid is joined (`noAutoAcceptAsked` turns that off); one from anyone
else is left to the player. A raid leader asked by hand (`RaidFinder.request`) counts as asked for the whisper
invites (`RaidFinder.wasAsked`). Starting and joining leave the other queues (`Queues.leaveOthers("raids")`, with
`started` the chat line says the player looks for a raid instead of a group having formed), and a group formed
elsewhere ends the raid search. Joining, only a group someone else leads counts as the raid joined, and not the
leader's party of a group another queue proposed that the player said Yes to (`Queues.joining`): the party of one
from the player's own first invite filling a dungeon group is not a raid. A /reload keeps it (`charDb.raidFinder`). The mock has the raids only when a test
sets `world.raidActivities` (`World.RAID_ACTIVITIES`, category 114).

#### In the raid

Once the player is in a raid Forever Groups found, joined or built (`RaidRun.remember` from `RaidFinder`:
`charDb.raidJoined`, six hours), or in the instance of one of the raids (`GetInstanceInfo`), and no longer building it,
`wow/raidrun.lua` follows it (`charDb.raidRun`, kept over a /reload, gone after 10 s in no group, `UNGROUPED_WAIT`, as
right after a login WoW may not know the group yet; `charDb.raidJoined` goes the same way while not building one, and
when another group forms while building one, `RaidFinder.cancel`) and the
Raids tab shows it as the design draws it (`wow/ui/window/raidrun.lua`, the tab followed as a group's tab): in the
left column the raid's picture, how long it runs and its name, its bosses (down with the time after the start from
`ENCOUNTER_END` matched by name, `RaidLoot.bossIndex`, else by encounter id from the dungeon boss data for a raid
WoW keeps among the dungeons, and a raid of one boss takes any kill: WoW names the boss in the client's language;
a kill of a name the list lacks is added under it; the next
one marked); in the middle "Your raid" with the raid groups (WoW's subgroups, the plan's kind of group) and the next
pull; in the footer Ready check (leader or assistant, `DoReadyCheck`) and Leave raid. The right column holds the loot
(`wow/ui/lootpanel.lua`, in place of Who is looking) in four tabs: Now rolling, Loot log, Reserves, Items won.

Loot (`core/raidloot.lua` decides, `wow/raidrun.lua` does): with the leader's rules other than Need / Greed the
leader becomes master looter (`C_PartyInfo.SetLootMethod(2, name)`, out of combat, at most 3 tries 30 s apart, until
master loot is on: after that the leader's own change in WoW stays, `run.masterSet`; the
rules go to the raid's Forever Groups players as `v1|RL|U|msp1`). Forever has vanilla loot methods (master looter,
group loot, need before greed; no personal loot, BoP raid loot can't be traded on: RCLootCouncil's Forever build
removes those options), and Gargul and RCLootCouncil hand out loot on Forever with `GiveMasterLoot(slot,
GetMasterLootCandidate index)`. With the loot window open (`LOOT_READY`) the master looter sees its items of the
loot threshold or better and starts a roll for one (a click): one line in raid chat (`raidRoll`: the item's link,
/roll 100 for main spec, 99 for off spec, who reserved it) and `v1|RL|S|id|20` for the players with Forever Groups,
who see the roll with Roll and Off spec (`RandomRoll`). The rolls are read from WoW's `RANDOM_ROLL_RESULT` lines
(`RaidLoot.parseRoll`, also with the arguments in another order) for 20 s, a player's first roll of 1-100 (or 1-99
with MS > OS) counting. `RaidLoot.decide`: with soft reserves only who reserved the item (anyone while nobody did),
then main spec before off spec, then fewer items won this raid (+1 per item), then the highest roll; when the highest
roll did not win it says why. Who started the roll then says the winner in raid chat (`raidRollWinner`,
`v1|RL|W`; `S` and `W` count from the raid leader or the master looter), and Give
hands the item over (a click; checked 1.5 s later whether it left the loot window, else full bags are named). Every
rare or better item anyone in the raid gets inside the instance comes in from WoW's loot lines (`LOOT_ITEM`,
`RaidLoot.parseLoot`) into the loot log with the boss last killed and, when it was rolled for, how and the roll; it
counts as an item won, and its drop is learned for that boss (`db.raidLootSeen`). Reserves: players with Forever
Groups reserve up to the leader's count in WoW's menu (Reserve an item), from the known drops (`RaidLoot.TABLES`:
Upper Blackrock Spire and Onyxia from OneForAll's data) and the learned ones, sent as `v1|RL|R|id,id`; a player who
comes in or reloads asks with `v1|RL|Q` and gets the rules and the reserves again (from the tick, at most once per
10 s: a whole raid asks at once, and past 20 messages `Comm.limit` would mute the leader). Only reserves of players
in the raid count (`RaidRun.reservers`). Reserves lock once the first
boss is down (`RaidRun.reservesLocked`: a kill seen here, or the leader's rules message ending in `|L`), so nobody
picks an item after seeing what drops; after that a `v1|RL|R` changes nothing, also at the leader. Unmeasured: `GiveMasterLoot` from
our addon (two Forever loot addons use it), the roll line's form in each client language (WoW's own format string
is read), the reported master loot roll bugs (rolls not seen), which the /roll flow does not use.

### Battlegrounds tab

`core/battlegrounds.lua` lists the battlegrounds: Warsong Gulch (10 players, from level 10), Arathi Basin (15, from
20) and Darkspear Islands (15, from 30, Forever's own), each with its map. Forever's "Battlegrounds" category 118 has
an activity per battleground and level bracket and offers only those of the player's bracket (at 25: Warsong Gulch
920 and Arathi Basin 926; at 10-19 Warsong Gulch 919; `/fgp pvp`). `LfgList` reads them in game and tells them apart
by `mapID` (`battlegroundsNeeded`, again when the bracket changes; `Battlegrounds.setActivity`, `lfg` is the own
bracket's activity), and places an activity of another bracket in a result by its map too (`battlegroundOf`). A
battleground without an activity for the bracket finds players through the Forever Groups queue only. Battlegrounds put players together by level bracket (10-19, 20-29, ...), so only listings whose leader is in the
player's bracket count. `LfgList` searches that
category as a third kind of result (`searchBattlegrounds`, `battlegroundListings`), each listing with its open places
(`open`: the battleground's size less its members; roles hardly matter). The tab (`wow/ui/window/battlegrounds.lua`)
shows the role tiles, the wish to lead (`charDb.wantsLeadBattlegrounds`) and the group size (Party (5) / Premade (10)
as one segmented control in the left column) and, in the middle as the Dungeons and Quests lists (`W.listScroll`),
the bracket's battlegrounds (`charDb.battlegroundUnticked`): what each is played for and how busy it is
(`W.battlegroundActivity`: Busy with a listed group that has room for the player or 5 or more looking, Active with
anyone looking, Quiet with nobody), the bracket, the size, groups with room and counts per role. Battlegrounds not
open at the player's level fold under "Other battlegrounds" (`charDb.bgOthersOpen`), greyed with the level they open
at. While looking the roles, the size and the list stay, locked. Who is looking shows those listings.
Signing up stays the player's: at a battlemaster (`C_PvP.JoinBattlefield` is protected), where a leader can sign the
whole group up.

Find group on the tab looks two ways at once, whichever finds a group first: the Forever Groups battleground queue
(below) for all ticked battlegrounds, and WoW's Group Finder (`wow/bgfinder.lua`) for the first ticked one it lists;
Stop ends both. The Group Finder side takes a group size ("Party (5)" or "Premade",
`charDb.bgSize`; how many places: a leader's places, below). Alone and not wishing to lead, it first asks the leaders of listed groups in the bracket with room,
one at a time (the `bgAsk` whisper; the next after 20 s, at once on a no or when the group leaves the Group Finder;
answers and questions handled as for dungeons) and joins an asked leader's invite (`noAutoAcceptAsked` turns that
off); after 60 s without one (also when no group is listed, so the Forever Groups queue gets its chance first), or
with the wish to lead, or as a party leader, it builds the group from listed solo
players in the bracket (the longest listed first, each only while everyone picked still gets a free place: a role
they listed with, a class the place takes (`Compose.fitsFree` over `BgCompose.seating().free`; its search skips a
place alike one that failed, so many alike DPS places stay fast, and a choice after which the members still to
seat can't all get a place (`completable`, augmenting paths), so a raid's open places for any role stay fast too;
same places as a plain search); a player who fits
none is logged once ("fits none of your free places"); while healer or tank places are free the status says "Still
looking for N healers" / "tanks"; the
`bgInvite` whisper before a player's first invite (once, also when WoW refuses an invite for a full party and
they are picked again); a decline frees the place at once, no answer when WoW drops the invite (62 s), read from WoW's own
`ERR_DECLINE_GROUP_S` / `ERR_ALREADY_IN_GROUP_S` texts through `Filler.declinedName`). Once a player it invited
joins, the dungeon and questing queues are left (`Queues.leaveOthers`; while it builds they ignore the roster). While
it looks, the role tiles and battleground ticks are locked. A leader asked by hand from Who is looking counts as asked
for 5 minutes, as for dungeons. Past five players the
party becomes a raid first (`C_PartyInfo.ConvertToRaid` works from a timer, `/fgp raid`; WoW makes it one a moment
later). Once the group has its size, Find group ends with "sign it up at a battlemaster"; leaving the
group while it builds stops it. The status shows what it does,
and once signed up WoW's battleground queue (`GetBattlefieldStatus`: signed up with the estimated wait, ready to
enter, inside). Who is looking's "Request to join" asks a battleground group's leader the same way.

The battleground queue is a third engine (`wow/bgqueue.lua`) on the same channel with its own messages: the dungeon
protocol under the prefix `b1|` (`Protocol.BATTLEGROUNDS`, any roles up to five). An entry lists battleground keys
with the bracket (`wsg-20`: Warsong Gulch at 20-29, `Battlegrounds.key`). `core/bgmatch.lua` anchors a group on the
longest waiting player and one of its keys and adds the others who wait for it (more shared keys first, then by
waiting time) up to a party of five; two players are enough. Parties never merge (at most one entry with more than
one player, which leads), and a player listed twice (a stale solo entry next to the party's) is placed once;
otherwise the wish to lead decides. One healer when someone heals, the rest DPS where they
can; under a leader's places (the entry's compose field, below) everyone else must get a free place of a role they
play whose classes allow theirs (their class by their spec), and plays that role; one such leader per group. The
leader's engine checks a proposal against its own places too (`BgMatch.activeWishes` / `fitsWishes` from
`Engine:proposalKeepsMyWishes`, skipping its own players and held places). A party leader waits with the party, and the Group Finder invites on their way keep places (`reserved`, the
proposal's `missing`); a raid or a party of five leaves the queue, as does joining someone else's group. While solo
Forever Groups players wait for the same battleground, the Group Finder leaves places open for them
(`BgQueue.soloWaiting`, only those a free place of the leader's takes: `Compose.fitsFree`). Once a group forms the leader invites; for Warsong Gulch the leader's Find group goes on
filling it from the Group Finder up to the chosen size (`BgFinder.onFormed`), for the others the leader is told to
sign it up at a battlemaster; everyone else stops looking. A `/reload` keeps the place (`charDb.bgQueue`), as for the
other queues, and the Group Finder search with its invites still out and who was tried (`charDb.bgFinder`, saved at
logout). Queue messages are capped at 255 bytes, so the queue forms parties of at most five; a premade of ten
or fifteen fills on from the Group Finder as a raid.

A leader on the tab (a party's or raid's leader, or alone with Lead; `wow/bgcompose.lua`) has places: five for
Party; for Premade ten, plus five that start closed ("Add a place", `opened`) when every ticked battleground has
fifteen a side (Arathi Basin, Darkspear Islands): with several ticked the smallest size counts (`BgCompose.limit`).
Each place has a role (DPS until the leader picks Tank or Healer: no healer is required any more) and the classes
it takes; kept in `charDb.bgCompose` (`roles`, `masks`, `opened`). The player and the group (roles from the
Group Finder listing, the agreed role, WoW's role, else what the class can play) and invites on their way take
places first (`Compose.seatPlaces`: a place of their own role without a wish, then one their class fits, then a
DPS place, then any); the free places go with the queue entry as `B:H0x2.D0x7` (`Compose.encodePlaces`, set on
join and on every sync) and decide whom the Group Finder invites. The group's size is its open places, or everyone
in it when that is more (`BgCompose.size`). A player who builds a group without leading (Find group found no group
to join) gets places of any role and class. The window draws the places in rows of five, smaller than the dungeon
composer's (`W.layoutBgCompose`, `wow/ui/window/bgcompose.lua`); each opens the class menu with the role first
(Tank / Healer / DPS: choosing one reopens it with that role's classes), and the places past ten with "Not
needed". Locked while looking.

All three queues go along (`wow/queues.lua`): a player can wait in each; while one has a group proposal for the
player the others step out, and once a group forms the others are left ("A dungeon group formed, so you left the
battleground queue."), and Find group through the Group Finder stops. The same when a player the dungeon filler
invited joins (Find group for a battleground stops) or a battleground recruit joins (the dungeon filler stops).

### Quests tab

The window has three tabs at the top: Dungeons, Quests and Battlegrounds (not while in a group Forever Groups
follows), each with its queue's timer
while it waits; the player can wait in all three at once. The chosen tab shows the
art of WoW's Group Finder buttons (`groupfinder-button-dungeons` / `-questing`, found with `/fgp finderart`; the
`groupfinder-background-*` versions are too dark); the chosen
tab's picture runs on under it across the content and fades out, as one picture (`paintArt` in
`wow/ui/window/tabs.lua`, parts of the atlas through `Widgets.atlasPart`); the other tab shows only its name. With tabs
the inner panel starts right under their gold base line, which replaces its top border (the Inset's
`NineSlice.TopEdge` and top corners are hidden, `W.fitInset`) and runs between its side edges (`W.panelEdges`); the
chosen tab's sides run into it with an outward rounded corner. The Raids tab carries a small orange
"Beta" after its name (before the status dot), with a tooltip on joining and leading that points to
`/fg bugreport`. The Quests tab lists the group and elite quests in the quest
log outside dungeons: quests WoW tags Group (`C_QuestLog.GetQuestTagInfo`, tagID `Enum.QuestTag.Group`) or suggests
a group size for (`suggestedGroup`); Dungeon, Raid and PvP quests and quests under a dungeon's header are left out.
The player chooses one quest at a time (`charDb.questChosen`, by quest id, so a key's size can change with what
others queue while the choice stays; `W.isQuestChosen`, `W.chooseQuest`; nothing chosen at first), so the listing,
the required note and the matching are about the same quest; `W.tickedQuestKeys` gives that quest's key, or none
when it has no row (past `MAX_QUEST_ROWS`, or gone from "Not in your quest log"). The list follows the design like
the Dungeons tab's (`wow/ui/window/quests.lua`, built from the same parts in `dungeonlist.lua`: `W.buildListTools`
for the search box (its All / None hidden), a band with "Your quest log · pick one" instead of column titles, as
the Dungeons tab's "For your level", `W.buildTickCell` for a row's box,
here a round choice (`circleRing` with a `circleFill` dot), its row panel hidden for a card as a dungeon's
(`cell.card`, a gold edge on the "open" surface when chosen, lit under the mouse by `W.hoverCard`, as tall as the
row and its folded-open part, `W.CARD_GAP` apart), `W.buildRowCounts`/`W.paintRowCounts` for who
is looking, and the shared `W.listScroll`): "Group quests" with how many are chosen, then a card per quest laid out
as a dungeon card (`W.ROW_H` tall, the choice `W.DUNGEON_CELL_X` in, the text from `W.NAME_LEFT`): on the first line
the quest mark and its title in the card title font with WoW's tag ("ELITE", from `C_QuestLog.GetQuestTagInfo`), on
the second its level pill, zone and how far the player is ("Not started", "4 of 7 done" from the objectives' counts,
or Complete from `C_QuestLog.IsComplete`); to the right, without column titles, the group size ("3 players"), the
listed groups that need the player and who looks, per role, at a dungeon card's places. The fold button on the
card's right (`W.FOLD_BOX`, as a dungeon card's) folds a quest
open (`charDb.openGroupQuests`): its objectives (WoW's words without
their count, the count apart), its zone, Waypoint (`C_SuperTrack.SetSuperTrackedQuestID`, WoW's own arrow; hidden
on a client without it, not measured in game yet) and Share quest (`QuestShare.share`, only in a party and for a
quest WoW lets be shared). Without group quests in the log a box says how they show up. While queued the roles and
the list stay, locked, under the status (Stop to change them); a formed questing group shows the status only. The
footer sums up roles, quests and Joining or Leading, with the groups in the selection that need the player under
it. Hovering a quest shows its zone, its objectives as WoW
words them (`C_QuestLog.GetQuestObjectives`' `text`, finished ones green) and who waits for it; a right click
(the row takes `RightButtonUp` too, and undoes the tick WoW makes) opens it like WoW's own tracker
(`QuestMapFrame_OpenToQuestDetails`; without it `C_QuestLog.SetSelectedQuest` and `ToggleQuestLog`, the debug log
says which).

Under the log's quests, "Not in your quest log" (`W.otherQuests`, a band that folds open as "Other dungeons" does, `W.buildFoldBand`,
with how many; folded in until the player
opens it, then as they left it, `charDb.questOthersOpen`; folded in, only the chosen quest shows) lists up to `W.MAX_OTHER_QUESTS` group
and elite quests from `core/groupquestdata.lua` that the player could pick up (`GroupQuests.nearby`: the player's
faction, `requires` at most the player's level, quest level from 5 under to 6 over it, not in the log, not turned
in): those others wait for first, then the nearest in level; choosing one leaves the order alone, and a chosen one the
list would cut off takes the last place. Each goes under the key others queue it with, else
its own size (`size`, else 3 as in the quest log). Quest levels are coloured by `DS:QuestLevelColorName` (WoW's quest colours, its green range), not the dungeon ranges' `DS:LevelColorName`. Chosen like a quest in the log (`W.isQuestChosen`);
folded open it says "Get from <giver> · <zone>" with Waypoint (`QuestPrep.setWaypoint`). `Quests.forKey` finds a
key's quest in the log or the data (zone names from `C_Map.GetMapInfo`), for the zones Who is looking and the
Group Finder search.

A quest the player does not have is queued as lacking (`QuestQueue.lackingOf`, `Engine:setLacking`, refreshed
after quest log updates): on the wire its key carries an "n" (`176-3n`, `core/protocol.lua`); inside, keys stay
plain and `entry.lacking` holds them. `QuestMatch` forms a group for a quest only when at least one of its
entries has it (`holds`); an older version sees an unknown key and never groups it. On the Group Finder side a
lacking quest gets no invites of single players (`QuestFinder.onResults`, logged), only the ask to a group listed in
its zone. Once the group forms, the first by name of the Forever Groups players who have the quest (their party
reports, `QuestGroup.reportOf`) shares it with those who don't, once each, a moment after each roster change
(`QuestShare.shareForGroup`; it waits once for a member's report still on its way). Only a member without Forever
Groups is judged by `C_QuestLog.IsUnitOnQuest`, which says false at a distance.

The data: `tools/questiedb.py` reads the Forever QuestieDB's baked TOC metadata (base64 CBOR rows);
`python3 tools/groupquests.py ids "<AddOns>/QuestieDB"` lists the quests outside dungeons (level 1-60, no class or
profession quests, a giver on a map) into `probe/ForeverGroupsProbe/QuestTagIds.lua`; in game `/fgp questtags`
asks WoW which are tagged (`C_QuestLog.GetQuestTagInfo`, loading each with `RequestLoadQuestByID`, three tries)
and `/reload` saves it; `python3 tools/groupquests.py bake "<AddOns>/QuestieDB" "<AddOns>/Questie"
"<SavedVariables>/ForeverGroupsProbe.lua"` writes `core/groupquestdata.lua` with the Elite ones, Questie's Era tag
corrections on top. That file is GPL-3.0 (QuestieDB's licence). 2026-11-26: 170 tagged Elite by WoW, 292 with the
corrections.

Find group (Create group when leading) queues the player with the chosen
roles; a party leader queues the whole party (members keep their party roles) for the chosen quest the party is
not already big enough for, and a party that changes leaves the questing queue. Playstyles do not apply to quests.
A `/reload` keeps the place in the questing queue (`charDb.questQueue`), and the finder's invites still out, who
was tried and the quest the entry was narrowed to (`charDb.questFinder`, taken back by `QuestFinder.restore` with the
entry), so an invitee joining after the reload is no stranger. For both queues: back within 2 minutes
(`Config.ENTRY_TIMEOUT`) keeps the old place; back within 15 minutes (`Config.RESTORE_WINDOW`, a disconnect) queues
again at the end; later, not at all.

The questing queue is a second engine (`wow/questqueue.lua`) with its own messages: the dungeon protocol under the
prefix `q1|` (`Protocol.QUESTS`), where a group takes any mix of roles (the players decide; a tank and a healer are
only preferred when there are any). A queue entry
lists quest keys (`176-3`: quest 176 for a group of 3, the size WoW suggests or 3) where a dungeon entry lists
dungeons. `core/questmatch.lua` anchors a group on the longest waiting player and one of its quests, takes players
who share more of its quests first, then healers, then by waiting time, and passes over players only when the group
cannot be filled with them (a depth-first search in that order, within `SEARCH_BUDGET` steps a round and
`ANCHOR_BUDGET` per anchor, split over its quests with at least `KEY_MIN_BUDGET` each); at most one party per
group, as a player still in another party cannot accept the
invite. Playstyles do not apply; the group is complete at the quest's size.

A leader on the Quests tab (Lead alone, or a party's leader; `wow/questcompose.lua`) has five places like the dungeon
composer, without roles: as many places are open as the chosen quest suggests (`QuestCompose.baseSize`),
the others are "Not needed" (they stay empty) until the leader opens them; each open place takes any class or the
classes chosen for it (`charDb.questCompose` = `{ masks, closed, opened }` per place, closed / opened against that
start; at least one place besides the player stays open). `Compose.seatQuest` seats the player and the party on places without a wish first, invites coming on a
wished place their class fits, and gives the group's size (open or taken places) and the wishes for the wire (the
open places' masks in order, taken ones 0). The size goes out in the keys (`QuestCompose.keysFor`: `176-3` becomes
`176-4`; `Quests.forKey` finds the quest by ID for such a key), the wishes in the entry's `compose` field.
`core/questmatch.lua`: a leader (Lead, a party, wishes or a level limit) only groups at its own key; a solo player
who joins (`flexible`) goes with a group for the same quest at any size (`keyIn`). Such a solo player cannot take a
leader of another size in when it anchors, so a leader looks over the whole queue, also those who queued before it
(`groupFor`'s candidates). Under wishes the leader anchors
its own group, takes only solo players, and every player chosen needs a place their class (by spec) may take
(`keepsWishes`, `Compose.fitsQuest`); the engine checks a proposal the same way through `QuestMatch.fitsWishes`. The
Group Finder side (`wow/questfinder.lua`) invites only players whose class fits a free place
(`QuestCompose.allowsNext`, over the free places of `QuestCompose.seating`, which already holds the invites out, so
one results pass fills every wished place) and logs the others ("not a class you chose"); invites remember the
class, so they hold their place (`QuestFinder.coming`). A player who whispers about the questing listing is held to
the same wishes (`WhisperInvite` `fits`), and applicants are invited only while inviting Group Finder players is on
(`Features.fill`). The window shows the places (`W.layoutQuestCompose`, `wow/ui/window/questcompose.lua`), the level limit on
their title line (`W.layoutLevelsInline(y, "quests")`, as on the Dungeons tab), with the size and what the chosen quest suggests ("Your quest suggests 4
players"); the class menus come from `W.newClassCard` with a source that can close a place.

Once a group forms, a small progress panel of its own folds out (`wow/ui/progresswindow.lua`, under the minimap
until dragged, its place kept in `db.progressPosition`; the window's Quest progress and `/fg progress` fold it out
or in) that shows how far everyone is: for a questing group its quest(s), for a dungeon group the player's quests for that dungeon. Members
with Forever Groups send their progress in hidden PARTY addon messages (`v1|QP|questID:done/total:complete,...`, or
`questID:t` once turned in; `wow/questgroup.lua`); members without it are named in a note under the quests.

The panel is the quick tracker (`QuestGroup.trackerRows`: per quest the player first, then the members with the
quest, each with { done, total, complete } or { turnedIn }). Inside the dungeon of a run (`Run.current` +
`Run.isInside`) and while the main window is closed it shows on its own, unless folded in by hand
(`db.progressExpanded == false`). Header: "Forever Groups", a green "In group" pill and a chevron that folds all of
it in (`db.trackerFold.all`), a gold line under it. Group, only while not everyone is inside: each member's class
icon in the places' order (ring green once inside by `GroupPlaces.of`, the player's gold), "2 of 5 inside the
dungeon". Bosses: "3 of 8 killed", a bar per main boss, the bosses in two
columns (killed ticked and struck through, "!" where the player's quests need one). Quests ("2 active · 2 ready",
folded in at the start of every run, group or search
(`db.trackerFoldScope`, the same `scope` as its cross), unfolded by the player until the next): per open quest its title, its objectives in WoW's own words with their
count (`C_QuestLog.GetQuestObjectives`), "From <boss>" when the data knows the boss; then "Ready to turn in" with
"Turn in at Nalpak, The Barrens" (`turnin`/`turninMap` of `core/dungeonquestdata.lua`, the zone from
`C_Map.GetMapInfo`). A quest in the log that is only a step of one of the group dungeon's quest chains
(`DungeonQuests.leadsTo`; Raptor Horns before Smart Drinks, The Stagnant Oasis before Leaders of the Fang) is left
out of the tracker, inside and out: it belongs to the dungeon list, before queueing. Outside the dungeon only the quests
show, when unfolded, as before. Rounded (`DS.radius.large`) with the gold-brown `border` edge, fill
`DS.alpha.trackerFill`, drawn at `DS.size.trackerScale` of WoW's UI scale. It refreshes every 2 s, with the window
(`Window.refresh`) and when the window closes. Outside a dungeon, while `SeekStatus` has a group-panel kind (not a plain `party` without `queued`) and the window
is closed, it shows the search or group in small: the header's pill with `W.groupPanelTexts` (state, time, look),
the panel's title with the dungeon, the five places (class icon, the player's ring gold, an invited one dimmed with
its invite's time left, an open one its role), the panel's line, Looking now (`QueueWindow.lookingCounts` for the
entry's dungeons) while queued, Open window and Stop (`Window.stopDungeonSearch`, the same as the window's Stop).
`ProgressWindow.hide` (a group's quests over, from `wow/questgroup.lua`) only folds the outside quests in; the
tracker itself is off only by its cross or `/fg progress` (`toggle`). Its cross (`ProgressWindow.close`) sets `db.trackerOff` to what it follows now
(`scope`: the run, by its dungeon and start, else the group's context, else a questing group by its start, else the
queue entry): closed for that one,
and a new group's automatic `show(true)` leaves it closed, until `/fg progress` or the window's Quest progress
(`show()` clears it); the next run, group or search shows it again (an older version's `true` matches none). Objectives come through `QuestGroup.objectives`, so the demo can give
its own; `/fg demo tracker` shows it inside Wailing Caverns with the main window closed. When the player has turned in a
questing group's quests, a popup asks whether to leave the group.

While queued, the questing queue also uses WoW's Group Finder (`wow/questfinder.lua`): it searches the "Quests &
Zones" category (one activity per zone, matched by name to the quest log's zone headers) for the zones of the queued
quests, on the click that queues and then on key presses like the dungeon side. A player who joins (not "Lead a
group") and is still alone first asks the leader of a listed group in the zone that still has room, one at a time
(the next after 20 s without an invite). Players listed alone in a quest's zone are never invited (since
2026-12-08): someone listed for a zone may be doing any quest there, and an addon cannot read a listing's note
(`/fgp noteread`: a protected `|K…|k` string, also when put into a font string, edit box, tooltip or message frame of
our own). Others come through the questing queue (Forever Groups players on the same quest), and through the
player's own zone listing: who applies to it or whispers about it. Applicants and asked groups' leaders must be near
the quest's level: the
player's own level limit when set, else `LEVEL_SPREAD` (3) either side of the quest's level from the quest log
(`level` of `C_QuestLog.GetInfo`, kept as `quest.level` by `wow/quests.lua`; unknown: the player's level); who is
left out for it is logged once per queue entry ("quest finder: left out for Hogger, level outside 21-27: …"). Invites
(applicants, whisperers) go out with a whisper that names the quest and offers to share it ("Inviting you
for Hogger (Elwynn Forest, group of 3). I can share the quest."); the entry then narrows to that quest with the
invited roles reserved, invitees who join become members (their level follows the party: WoW often gives 0 at the
moment they join, and the real level comes with a later roster update), and the group is complete at the quest's
size. A queue
entry holds at most `Config.MAX_PREMADE` players and places, so once members and invites out are more (a quest for
five filled from the Group Finder) the party leaves the queue for the moment (`parked` in `wow/questqueue.lua`;
`QuestQueue.entry()` still returns it, marked `parked`, so the finder and the window carry on): joins are followed
there, the group completes at the quest's size, and an invite that runs out puts it back in the queue at its old
place (`QuestQueue.sync`, the one way every update goes). Opening
the window searches for what its open tab shows (`QueueWindow.searchIfStale(30, tab)`: the quests' zones on the
Quests tab, the battlegrounds on the Battlegrounds tab), and every tab switch searches for the new tab
(`searchIfStale(0, tab)`, so only the burst limit holds it back). Who is looking's "searched … ago" note uses the
open tab's own search time. The group is listed in its
zone while it needs players, unless a dungeon group needs the (single) listing. Zone results are kept apart from the
dungeon results, so a zone search never empties the dungeon side.

A player can wait in both queues. While one of them has a group proposal for the player, the other steps out (the
others see a leave) and comes back at the same place if that proposal fails (`Engine:setHeld`); once a group forms,
the other queue is left.

### Status

`Status.current()` (`wow/status.lua`) says what is going on whenever something is: queue time and roles, a
proposal and its countdown, waiting for the leader's invite, inviting your group, Group Finder invites, or "Group
complete!"; the window shows it (there is no status bar any more; `Status.refresh` only redraws the quest progress
panel). Party members who have the
addon see what their leader's queue does ("Your party is queued by X", proposals, the formed group) through
`v2|G|...` messages on the PARTY addon channel.

### Find group

One button. The click queues you for Forever Groups players and searches WoW's Group Finder at the same time; both
sources fill the group, whichever is first. Queued Forever Groups players who could share a group are merged at once (a
partial group); a player with no partner in sight fills from the Group Finder right away while staying in the queue. A possible
partner (same dungeon, language and playstyle camp, roles that fit; `hasPartner` in `wow/autofill.lua`) gets one
matchmaking round (`Config.MATCH_ROUND`, 9 s: the entry seen on the channel, the round, its proposal back); no match
then means the Group Finder at once. The matchmaker keeps running every 5 s, so one who fits an open place later
still gets it.
An incomplete group stays in the queue (same place) so later Forever Groups players can still join it. Group Finder
searches need player input: the Find group click, Accept, and, while roles are still open, the player's own key
presses and clicks in the game world (a keyboard frame that passes every key through, and a hook on the world
frame's mouse-down; `wow/keysearch.lua`), at most every 10 s and never in combat (`/fg autosearch` turns it off;
after a /reload in combat the keyboard frame is set up once the fight ends, `PLAYER_REGEN_ENABLED`). A click on the minimap button also searches. While queued or filling, input refreshes results older than 30 s even when no role is open
right now, so a decliner is replaced from fresh results; the filler keeps using results up to 5 minutes old (players
who delist drop out of them as WoW reports it) before it waits for input. The window's own searches (keeping Who is
looking fresh) stop while the right column shows a complete group's bosses instead (`BossPanel.dungeon()`).

### WoW's Group Finder

One setting, "Use WoW's Group Finder", turns all of the below on or off (`wow/features.lua`). Off, Forever Groups
only works with other Forever Groups players: it does not search, ask, invite from or list in the Group Finder, and
the "looking" counts show Forever Groups players only. On, each part has its own setting under it (refresh on key
presses, ask groups, invite listed players, list the group, invite players who whisper); those are greyed out while
the main setting is off. The languages to be grouped with sit below them and also count while it is off (see Game
language).

When queued players cannot make a full group, the matchmaker proposes a partial group right away (`PARTIAL_AFTER = 0`; at least 2
players); the roles left open are filled from WoW's own Group Finder: the leader's Accept click also runs a Group
Finder search (searching is protected and needs a click), then the best listed solo players (right role, level and
dungeon; single-role players first, longest listed first) get a whisper and an invite. For the first 5 minutes of a
group Forever Groups starts (`VARIETY_TIME`; not a replacement, `Filler.start`'s `replacement`, which never waits
and only takes another class first as below; not while the
leader's class wishes have a free place; `db.noClassVariety` turns it off) nobody is picked whose class the group
(members, the players a formed queue group brought who have not joined yet with the class of their queue entry,
and invites out, with their roles) already has in that role, or has twice (`Fill.avoided`, `MAX_OF_CLASS`;
`Filler.avoidClasses` → `Fill.pick`'s `avoid`, also for applicants to our listing): a Paladin tank and a Paladin DPS
are fine, a third Paladin waits. A tank or healer, who are scarce, waits so only for the first minute
(`Config.VARIETY_TIME_SCARCE`, `Filler.varietyLeft(role)`; the avoid set's `freeRoles` then frees those roles),
listed or whispering. The matchmaker holds groups from the queue to the same rule while their anchor (who
waited longest) has waited less than `Config.VARIETY_TIME` and has no class wishes (`checkFor` in
`core/matchmaker.lua`: a complete set is accepted only with a role assignment, from every assignment
`Roles.options(…, true)`, that passes `varied`; partial groups too). It knows each entry's owner's class (from
the spec on the wire) and a party's other players' classes (a 4th part of each `Q` member, `name:roles:level:class`
with WoW's class id, `Classes.code`; left out when the message would pass 255 bytes, ignored by older versions;
`member.class` from `Party.members()`, from a formed group's spec in `AutoFill.afterGroupFormed`, and from the
group's places when a run queues for a replacement, `queueGroup` in `wow/run.lua`); places held
for invites count as unknown and are never held back.
Only the elected matchmaker computes groups, so an older one simply leaves the rule out. Past that time the rule is a
preference: `Fill.pick`'s `prefer` (`Filler.preferClasses`, for a tank or healer already after their minute, next
to the DPS's `avoid`) picks with it first and fills the roles left open with anyone who fits ("Passed over … another class was listed" in the log); the matchmaker keeps the first complete set that
is not varied as a fallback, looks `PREFER_BUDGET` steps further for a varied one (the steps that cuts off are not
charged to the round's budget, `share.unused`), and takes the fallback when there is none (`canStayVaried` prunes sets that can never be varied while the rule is hard).
Under the leader's class wishes the rule is a preference from the start, but distance goes first and nobody waits
for another class: `Fill.pick`'s `spread` (`Filler.spreadClasses`, also for applicants; off with
`db.noClassVariety`) ranks a listing whose class the group has in that role or twice (`Fill.avoided`, the picks so
far included) after one of another class only among listings as many zones from the dungeon (`better`, right after
`steps`); the filler logs whom that passed over, as for `prefer`. The matchmaker (`spread` in `tryAnchor`) checks the wishes and `varied` together, keeps the first set that
passes the wishes only as the fallback, and takes a varied set found within `PREFER_BUDGET` only when its furthest
player is not further from the dungeon than the fallback's (`fit(...).steps`); across the anchor's dungeons a
fallback with a shorter walk beats a varied group.
Distance to the dungeon counts in zones (`core/zones.lua`, `wow/zonemap.lua`): the dungeon's own zone is step 0
(the zone of its entrance's map, plus the zone at the entrance's spot when that is another, so Undercity counts with
Tirisfal Glades for Ruins of Lordaeron), the zones bordering it step 1, and so on. Which zones border each other is
read once, the first time a distance is asked for: a 150x100 grid over Kalimdor and the Eastern Kingdoms, each point
named by `C_Map.GetMapInfoAtPosition` and climbed to its zone; zones on neighbouring points border each other
(`/fgp zonegraph` 2026-11-18: 15-17 ms a continent, the borders right; a strait narrower than a grid cell, such as
Teldrassil-Darkshore, counts as a border). A Group Finder player's zone is the result's `areaName` (`listing.area`,
per member `memberInfo[i].area`); a dungeon's name there (a player inside it) counts as its entrance's zone. Another
continent and a name not on the map rank after the furthest ring (`Zones.rank`). The closest go first
(`Fill.pick`'s `steps`, before single-role players and levels), and a player further away waits `Zones.STEP_WAIT`
(15 s) for each step beyond the first ring, another continent one step after the furthest ring, counted from the
search's start, also for a player who listed later: a group that searched that long already gave closer players the
time (`Filler`'s `zoneWait`; `Fill.pick`'s `held`, `Filler.zoneHeld`; the log counts them and names the one who
waits least: "further from the dungeon, waiting a little for someone closer [Duskwood, 3 zones away, for 20 s
more]").
With "Nearby only" (`charDb.nearOnly`, off by default; a tick box on the Limit levels line of the Dungeons tab
while the player builds the group, right of the levels after a thin line, `paintNear` in
`wow/ui/window/levels.lua` from `W.layoutLevels` and `W.layoutLevelsInline` (the party's title line while
composing), hidden with the level limit by `W.hideLevels`; it counts as the level limit does,
`PartyLevels.wishesCount("dungeons")`, so not for a search started with Join a group) the limit is hard: `Filler.tooFar`
keeps out a listed player more than `NEAR_STEPS` (1) zones from the dungeon, on another continent or with no zone
known (`ZoneMap.areaDistance` gives no steps), for good, so no further ring opens after `STEP_WAIT`; nothing is
limited while the dungeon's place is not known (`ZoneMap.distance` gives no ring). `Filler.zoneHeld` holds them
back in `Fill.pick`, and `Fill.reason` gives them "far" (before "held"), so the log says "further than 1 zone from
the dungeon or zone not known (Nearby only)", `Filler.held()` leaves them out and
`Filler.tooFarListed()` lists them for Who is looking's "Too far" pill. Players who whisper (`WhisperInvite`) or
apply (`Listing.checkApplicants`, no zone in `GetApplicantMemberInfo`) are not limited, nor is the queue's
matchmaker (no field for it on the wire; the queue gets no new work, Group Finder first).
Each invite's log line says where the player was ("Invited X from the Group Finder as DPS (Durotar, 1 zone from the
dungeon)", or the dungeon's own zone, another continent or off the map, distance or zone not known; `whereIs`).
The window shows them too: `Filler.held()` (after the filler's last look, `state.unfilled`/`lastListings`, through
the same per-player check as the log, `Fill.reason`) gives each held player's role, seconds left and zones away;
Who is looking puts an amber "Far · 0:20" pill on their row (the tooltip says how far and how long), and an open
place of that role says "1 fits, far away" / "inviting in 0:20" (`card.heldText`).
Who did not join shows too: `Filler.turnedDown()` gives the players of this fill whose outcome is `declined` (a red
"Declined" pill) or `noanswer`/`away` (a grey "No answer" pill), with when; their row is faded and the tooltip says
when and when they are invited again. Once let back in or invited again their outcome changes and the pill goes; a
new fill (`Filler.start`) starts with no outcomes.
On the Dungeons tab every row of Who is looking shows how far that player is and a group card's footer where its
leader is (`whereabouts` in `wow/ui/queuewindow.lua`): measured to the closest of their dungeons the player ticked,
from the listing's `area` (`ZoneMap.zoneOfArea`) or a queue entry's zone (`ZoneMap.zoneName`). A location pin
(`media/ui/icon-location.tga`, tinted) and the number of zones or "far" (another continent) on the row, the pin alone in the dungeon's zone, green in the dungeon's zone, gold one or two zones
away, amber further; the tooltip names the zone ("Duskwood · 1 zone from The Deadmines"). Nothing shows when the
zone is not known (no `areaName`, an area that is no zone of the map, a post in the LookingForGroup channel).
Someone closer who shows up meanwhile takes the place. A player whose zone is not told (no `areaName`, an older
client) and a dungeon or client without the map are left as they were: no wait, no order. Whisperers are not held.
The queue carries the owner's zone as the 14th field of `Q` (a map id, `Engine:setZone` at connect and on
`ZONE_CHANGED_NEW_AREA`; inside a dungeon its entrance's zone); the matchmaker (`Matchmaker.zoneDistance`, set by
`wow/main.lua`) sorts each dungeon's candidates by steps and leaves out those still waiting, counted from when they
joined the queue or the anchor did, whichever was later (`byDistance`, `Zones.waitLeft`; unlike the filler, so
every client's matchmaker keeps deciding the same); an entry without a zone is neither held nor moved. A solo player
asks the listed group whose furthest member is closest first (`LfgPick.groupsToApply`'s `steps`,
`Apply.groupSteps`). Tested in `tests/zones_spec.lua`, `tests/fill_spec.lua`, `tests/matchmaker_spec.lua`,
`tests/lfgpick_spec.lua` and "Players closer to the dungeon" in `tests/wow_fill_spec.lua` (`ZoneMap.setGraph`).
With several dungeons and none settled yet, the filler takes the one that suits the group best with the players
available now (`Fill.plan`, `Fill.score`, `Fill.better`; no guesses about who may come later): the fewest tank and
healer places nobody listed can fill, then the fewest places left open, then the fewest zones to the group's furthest
player (the picks, the player (`ZoneMap.myZone`) and the party members (`ZoneMap.unitZone`, `C_Map.GetBestMapForUnit`
on their party unit); `Filler.groupSteps`), then the levels closest to the middle of the dungeon's range on average
(`Filler.groupLevels` and the picks), then the first in the list. Its first invite settles the dungeon
(`Filler.choose`, "Chose Shadowfang Keep: 4 of 4 places filled now, the furthest player 1 zone away, levels 1.4 from
its middle." in the log). Applicants to our listing count the same way for every dungeon on the listing
(`Listing.checkApplicants`), so one is invited (and settles the dungeon) also before anyone from the search results.
The matchmaker breaks a tie between dungeons for the same players (equal ranks) by the walk of the furthest entry
whose zone is known, then the levels (`fit` in `isBetter`, `Matchmaker.levelRange` set by `wow/main.lua`). Tested in
"choosing between dungeons" in `tests/fill_spec.lua` and `tests/wow_fill_spec.lua`, "comparing listed groups" in
`tests/wow_lfg_spec.lua` and `tests/matchmaker_spec.lua`.
Levels are a preference too (never a limit; the dungeon's levels and a level limit still are): `Fill.pick`'s `near`
(`Filler.groupLevel`, the player's and the party's average) puts the closest level before the longest listed, after
single-role players; the matchmaker sorts an anchor's candidates by how far their average level is from the anchor's
(`Matchmaker.levelPreference`, `averageLevel`), whoever waited `VARIETY_TIME` counting as near, then by queue order. A whisperer held back waits in `wow/whisperinvite.lua` until then; the log counts
them per role ("of a class your group has in that role or twice, for 95 s more"), logged again only when more than
those seconds change (`messageKey`). The test mock turns it off unless a client
is made with `classVariety` (its listed players are mostly Paladins). Anyone who declines is replaced at
once; one who does not answer keeps the place until WoW drops the invite, as nobody else could have it meanwhile.
What WoW shows (`/fgp invitewatch`, 2026-11-18): "You have invited X to join your group." as an invite goes out,
"X joins the party." on accepting, "X declines your group invitation." on declining, and the same decline exactly
60 s after an invite nobody answered (inviting while alone makes a party of one at once, gone again with the
decline). So an unanswered invite frees its place by that message; a decline 59 s or more after the invite went out
counts as no answer (outcome noanswer), an earlier one as declined. `INVITE_TIMEOUT` (62 s from sending) only
catches that message missed, as after a /reload; the questing and battleground finders keep the place 62 s too, but
free it on the decline message as well. The quest finder then fills the freed place at once from results up to 20 s
old (`placeFreed`), else on the next search; a place still open while an invite is out is filled on any new results.
The window names whom the questing queue waits for ("waiting for X to accept (0:38 of 1:00)",
`QuestFinder.waiting`). What became of each invite is
kept (`state.outcomes`: declined, grouped for WoW's "is already in a group", missing for "Cannot find player",
noanswer, away; from WoW's own system text) and the player is passed over until they look again (`reopen`, before
each pick): one who was in a group or not found once they list again (a listing newer than the outcome:
`seenAt - age`, so a kept older listing never counts), one who declined once more after listing again, one who did
not answer once more when still listed 5 minutes after (`REOPEN_WAIT`); a second no is final for the fill. Who is
looking shows none of this (how a group comes about stays out of sight): only a player who is not available after
all (already in a group, or not found) is left out of it (`Filler.hidden`) while the listing shown is from a search
before that: a newer search that still lists them (WoW drops a player who joins a group from its Group Finder)
brings them back, and nothing once the fill is over; time alone does not, as the list only shows what a search said
(after 6 minutes without one they stay out until the next). Being shown again does not invite them again: that still
takes a new listing. One who declined or did not answer stays
listed: they may have meant yes, and the player can still invite them. `tests/realistic_spec.lua` checks that one a
newer search still lists is never left out. The invite follows the whisper
after 1.5 s, so an away player's automatic reply (`CHAT_MSG_AFK`/`CHAT_MSG_DND`) comes first and they are passed over
uninvited. Every open invite takes a place in the party, also one given up on: WoW keeps an unanswered invite open
for exactly 60 s. Every invite the addon sends goes through `wow/invites.lua` (the filler, the battleground and quest
finders, a formed queue group, whisper invites and the player menu), which counts the places open invites hold until
they are answered, joined or 62 s old (WoW's 60 s start when its server gets the invite, a moment after it is sent,
so a place counted free at 60 s could still be taken: "Your party is full"; each one logs how many WoW counts in the
group and the invites on record with their ages, "party full: …"). A /reload keeps them (`charDb.invites`, with their ages). The queue entry
saved for a /reload (`charDb.queue`; left as it is while not connected yet, so a second /reload before the channel
is back keeps it, also for the questing and battleground queues) carries the filler (`Filler.saved`, `Filler.restore`: the roles sought, the
invites still out, who not to invite again), so it fills on without whispering and inviting the same players twice.
When members and invites take all five places, or invites for a group of ten (two tanks, three healers) no longer
fit the queue's party of five, the party leaves the queue for the moment (`parked` in `wow/main.lua`,
`invitesFillQueue`; said in the log only, as it can happen at every decline) and joins again at its old place once a
place frees, with the places the invites still out hold; that too is saved, and after a /reload the
filler goes on and replaces whoever declines. The filler, the battleground finder and the quest finder invite no more than
the party has room for after those. WoW's `ERR_GROUP_FULL` ("Your party is full") names nobody and belongs to the
invite sent last (`Invites.onRefused` tells its sender, which may pick that player again); a place is then held by
something not counted, so the filler invites nobody until a place frees, which WoW always tells: any "declines your
group invitation" (an expired invite too, within 60 s) or the group's size changing (`placeFreed`), or one of the
filler's own invites running out (in case WoW's message did not get through, as a secret value in combat); at the
latest `SILENT_HOLD` after "Your party is full", when a silent invite (any part's) that held the place has lapsed.
The filler's own sent invites count in `freePlaces` from `Invites.HOLD` on as well, until the tick moves them to
`state.late`. A player picked again after "Your party is full" gets no second fill whisper (`state.told`).
A pending invite
can't be taken back (`C_PartyInfo.UninviteUnit` is protected and left the invite open in the probe). WoW does not always say anything at the minute: an
invite with no decline by `INVITE_TIMEOUT` goes to `state.late` as `silent` and still counts as a taken place in
`freePlaces` until `SILENT_HOLD` (122 s) after it was sent ("Your party is full" came 62-108 s and 70-107 s after
such an invite, the next invite went through at 120 s); `Filler.saved().held` carries those over a /reload, and a
pending invite that turns 60 s old during the loading screen is restored as such a held one. A player picked but not
invited yet (the whisper goes first) is left out of the saved state and may be picked again. Filling without the
queue (`/fg fill`, a formed group's last places) is saved too (`charDb.queue.fillOnly`), and the queue comes back
also when a player the filler invited joined during the loading screen (`partyMatchesEntry` with `filler.invited`). So Stop (the
window, `/fg leave`, `/fg fill stop`) also calls `GroupView.stopBuilding`: a group never complete (`context.complete`,
set at five members and carried over when a run's replacement makes a new context) and not entered is no longer
followed, so players who accept afterwards join a plain party, and the main button is not "Find replacement" in
Stop's place. WoW makes a party of the first invite and breaks it up when that invite is declined, so
`GroupView.check` lets a group go when the player is in no party only while the filler is not building it, and
counts it as joined (`context.joined`, after which leaving the party ends it) once someone else is in it.
While the filler's invites are still held after a stop (`Invites.held("filler")`) the line above the
button says how many. The group's places
fill their open places with `Filler.invites()` by role: the invited player's name with "invited" and the seconds
until WoW drops the invite, or "frees in" and the seconds until WoW drops an invite given up on (an away reply). A role that a solo Forever Groups player
waiting in the queue for the dungeon can play is left to the matchmaker first (`addonRoles` in `wow/filler.lua`) for
one round (`Config.MATCH_ROUND`), and while the proposal it makes is open the filler invites nobody, so the place
stays free until that player accepts, declines or lets it lapse; with no proposal in that round the Group Finder fills
the role. Measured with `tools/simulate.lua` (set `hold`): without keeping the place, Forever Groups players waited
35-40 s longer on average (normal: 6:17 against 5:36), as Group Finder players took the places they fitted. "Fill from Group Finder" in the window (or `/fg fill`) does the same for your own party;
Filling has no window of its own: what it waits for goes to the saved log
(`Log.detail`, chat with `/fg debug on`) and the window shows who is invited. When a role stays open while
players are listed for it, the line says why they were passed over (`Fill.skipped`: already invited/asked/declined,
outside the dungeon's levels, outside the level limit, a class the class choices leave out, another playstyle,
picked for another role). The saved log keeps 2000 lines (`wow/log.lua`); the version pings (`DQV|`) are not
logged, they used to push everything else out within minutes. In the developer copy only (a
`--@do-not-package@` block, stripped from releases by the packager), with `/fg debug on` it keeps 10000 lines and
logs the same party message (`-> party …`, sent every few seconds) once per 10 minutes.

Roles in the group (`wow/rolesync.lua`): each player's Forever Groups role is set in WoW's party frames once, and
is the role they were taken for. A party member who then gets another role is mostly WoW setting it from their spec
(a Feral druid invited as healer becomes the tank 6 s after joining; a Protection warrior listed as tank and DPS,
invited as DPS, the tank: seen 2026-11-17), so the leader sets it back at once, every time, as soon as WoW reports the change (two changes in a row, as Deadly
Boss Mods makes them, both at once; a role WoW takes at once counts as set right away, and a sooner look is never held
up by a later planned one). Only a loop pauses it: 6 set-backs of one player within 10 s (`LOOP_MAX`,
`LOOP_WINDOW`) mean something keeps changing it, logged once ("X's role keeps changing; pausing N s"), and it is set
back again once the oldest falls out of the window. This also holds when
they offered that role in the Group Finder and after each of their /reloads (Deadly Boss Mods sets it from the spec
again): the place they were taken for counts, not what they listed or their talents. Only the leader changing a
member's role in WoW's party frames makes it their new role (the `hooksecurefunc("UnitSetRole")` hook sees it;
Forever Groups' own calls are marked `setting` and left alone; Forever's party frames can change a role past that
hook, so the leader's client also takes `ROLE_CHANGED_INFORM` naming the leader as the changer, `leaderChanged`,
except for a role it set itself in the last `OWN_REPORT_WINDOW` seconds (`ownSets`, per member and role; a set that
did not take is never reported, so it does not count longer), so its
own set-back reported after the leader's change is not taken for one; on the member's own client `ROLE_CHANGED_INFORM`
names the leader as the one who changed it, `onRoleChanged`, so it is not set back there either), and the filler then looks for the role that became
free. A player who is not the leader (who cannot set others' roles) takes the member's role over at once. The
leader never takes a member's role over when WoW does not take the role it sets (3 tries, 2 s apart): WoW on Forever
shows the spec's role, not the role set (below), so a tank paladin without the Protection spec shows DPS; taken
over, a DPS leaving made room for it and the group looked for another tank (reported 2026-12-23). The role is kept
and the 3 tries start again after `HOLD_RETRY`; the player's own role is taken over only when they ticked it and
the group has room for it. WoW never says why: `UnitSetRole`
returns nothing and no event follows (seen 2026-12-02: a Protection warrior invited as tank stayed DPS through three
tries, while another took it at once). So each try is logged with what might stop it (`unitState`: the role WoW has,
in combat, online, visible, in range, dead, the roles `UnitGetAvailableRoles` allows; "n/a" where the client lacks
the function, "?" where it gives nothing), any `UI_ERROR_MESSAGE` or system message in the second after it, and
"WoW never took X for Y in 3 tries" (with "keeping X, the role they were taken for" for a member). `UnitSetRole` is restricted: from addon code WoW
blocks it while the player is in combat (measured 2026-12-03 with `/fgp setrole` as leader in combat:
`ADDON_ACTION_BLOCKED` with function `UNKNOWN()` fires inside the call, `pcall` returns ok, the role stays; by hand in
the party frames it works, as that is Blizzard's secure code). The member's own combat does not matter. LFG Forever
found the same and also waits out the Encounter, ChallengeMode and PvPMatch restrictions. So no try is made while
`mustWait()` (`InCombatLockdown()`, or `C_RestrictedActions.IsAddOnRestrictionActive` for those three); the roles keep
the place they were taken for, "roles wait until you are out of combat" is logged once, and `PLAYER_REGEN_ENABLED` /
`ADDON_RESTRICTION_STATE_CHANGED` set them (`canSetAgain`). The player's own role taken by another addon is not
answered then either. A try WoW still blocks (`ADDON_ACTION_BLOCKED` for this addon while `setting`, in `trySet`) is
not counted and waits `HOLD_RETRY` (15 s, `holdUntil`). A role WoW gives that the followed dungeon group has no room
for (`hasRoom`: the others' held roles plus this one, checked with `GroupSize.fits` on `GroupView.layout()`; a fourth
DPS, a second tank) is never taken over: the role is kept and the 3 tries start again after `HOLD_RETRY`. Other
groups always have room. On Forever a member set to DAMAGER shows their spec's role in `UnitGroupRolesAssigned`
(measured 2026-12-05: a Protection paladin stayed TANK and a Feral druid showed TANK while `ROLE_CHANGED_INFORM`
said DAMAGER, also for the paladin's own set; a set to HEALER showed at once), so without more the no-room hold
retried every `HOLD_RETRY` for the whole run. `confirmed` keeps per member the role a `ROLE_CHANGED_INFORM` reported
for Forever Groups' own set (`ownSets`, within `OWN_REPORT_WINDOW`; a later report of that same role keeps it, any
other clears it), and `currentRole` takes that over WoW's shown role ("WoW took X for Y but shows Z" logged once).
The mock's `specRoles` shows this: DAMAGER reads as the spec's role and each set is reported a second later. While a role waits, the window, the run's replacements and the class mix show the agreed
role, not WoW's (`roleOf` in `wow/groupview.lua` takes `RoleSync.expected` first, WoW's role only for a player
Forever Groups agreed nothing with). `unitState` logs "you in combat" too. The mock blocks `UnitSetRole` in combat or under
`restrictions` the same way. The
same goes for the player's own role when it is one they did not queue for:
the spec decides it elsewhere: Deadly Boss Mods sets the role from the spec 2 s after joining a group or a /reload
(`DBM:RoleCheck`, first DAMAGER, then the spec's role; found with the probe's role watch, which logs every
`UnitSetRole` with its Lua stack). While Forever Groups holds the player's role, `DBM.RoleCheck` is wrapped to do
nothing (in Forever's client it only sets the role; outside such groups DBM works as always), and the check DBM
already planned while loading (before Forever Groups loads) is called off with `DBM:Unschedule`; the saved roles
count from the moment the addon loads. Any other change is
set back: right away from a `hooksecurefunc("UnitSetRole")` hook, else when WoW reports it;
only with several roles ticked may it change between them. In a group Forever Groups follows the player's role is
always held: the current one if ticked, else the first ticked one. In any other party (one formed with a friend,
before or without a queue; not a raid, and a party that becomes one lets it go) a single ticked role is held the
same way (`claimTicked`, `tickHeld`; a tick that changes moves it, `RoleSync.ticked()` from the role tiles; when
the leader sets the player's role, that role is held instead and a tick no longer moves it, `onRoleChanged`, which
sets it itself as WoW's role data may still show the old one; a role agreed with a group ends the tick's hold too;
`tickHeld` is saved, `charDb.roleSyncTick`, so it holds over a /reload); with several ticked the role is left to the player. The agreed roles are kept in `charDb.roleSync`, so they still hold after a /reload; and in a group
Forever Groups follows (`GroupView.isTracking`) with nothing agreed for the player, a role outside the ticked ones
gives way to the first ticked one. Groups the addon does not follow are left alone. The group's places
show each member in their own role (two tanks as two tanks) and as open places what a group of one tank, one
healer and three DPS still lacks (`GroupView.composition`).

### Both directions

Forever's Group Finder is the board-style one (Blizzard_GroupFinder_VanillaStyle): no applications, players and
groups are listed and people whisper or invite each other. So a solo player first asks listed groups that need one of
their roles to invite them, by whisper to the leader (one at a time; listings up for 30 min or more last (`LfgPick.OLD_LISTING`, often an
away leader), then the one that would turn out best with the player in it (`Fill.score` from `Apply.groupScore`: its
places left after the player filled from the solo players listed now, of classes it and the player don't have in that
role; the walk of its furthest member or the player; its members' and the player's levels; a group listed for
several of the player's dungeons is asked for the one that suits best), then the one whose furthest member is
closest to the dungeon in zones, then nearest to full, then the most recently listed. Before asking, the best group
is compared with building our own (`Apply.buildScore`, `Fill.plan` over the player's dungeons): only when that fills
more tank and healer places (`Fill.clearlyBetter`; fewer open DPS places, a shorter walk or closer levels alone still
ask the group, as the player chose to join), nobody is asked and building starts once every asked leader is done
("Building your own group: it suits better than asking …" in the log); the next after 20 s without an invite
("No invite or answer from X within 20 s; asking another group." in the log), so two
invites never arrive at once; a leader asked automatically is not asked again for 5 min, one who said no for 15 min,
also in a later queue or after a reload (`charDb.askedLeaders`, `charDb.refusedLeaders`, `Apply.rememberRefusal`;
the questing, battleground and raid finders the same). It looks for a group to join for a while in all (the join
window: 60 s, `JOIN_WINDOW`, for every role), also with no group to ask at first: groups listed in that time are asked as
results come in (`Config.WAIT_FOR_NEW_GROUPS`; the test world turns it off for clients not made with
`waitForGroups`, so tests not about joining build at once as before). Building without having asked anyone says "No
group to join within N s" in the log (`Apply.wantsToBuild`, `Apply.tick`). With inviting listed players off (`noFill`) it never builds, so it
goes on asking past the join window; with the `applyAsk` message off it asks nobody and builds at once. Replies and invites are matched to the asked leader with or without a
realm (`Whispers.find`), and `WhisperInvite` ignores leaders we asked. Every whisper the addon sends is in the log
with its text ("Whispered X: …", `Whispers.send`; a failed one as "whisper to X failed"). A leader counts as asked only once the whisper
went out. An ask is over as soon as WoW reports its group delisted (`LFG_LIST_SEARCH_RESULT_UPDATED`, `LfgList.isDelisted`;
the listeners hear of it within 0.5 s), without waiting for the next search. The battleground and questing finders keep
their asks in `core/asks.lua` (`Asks`: when, from which result, the role offered, a yes, a no, a question answered);
the dungeon side keeps its own in `wow/lfgapply.lua`. An asked leader's invite
is accepted at once while still looking, or for a "Request to join" click, also one for a questing group while not
queued (`Group.acceptInvite`; off with
`noAutoAcceptAsked`). Several parts may know the inviter (a queue group, an asked leader); the first to accept takes
the invite and the others leave it alone for 2 s (`Group.justAccepted`). An invite from a listed group brings up WoW's role window (`LFGInvitePopup`, with
`PARTY_INVITE_REQUEST`'s tank/healer/damage flags) instead of the plain popup, and it stays up after joining
(probe, 2026-11-12); it is closed with `StaticPopupSpecial_Hide` right away and again after 0.3 and 1 s, and the role
is set through `RoleSync.expect` (`UnitSetRole("player")` once in the group). Every `PARTY_INVITE_REQUEST` is logged (debug) with
the inviter and its tank/healer/damage flags; an invite while asks are open that is from none of the asked leaders
is logged with their names and left to the player. An ask offers one role
(`LfgPick.askRole`): of the player's roles the scarcest the group still needs (tank, then healer, then DPS); with the
open places unknown (battleground asks, or a listing without them) healer, then DPS, then tank.
The ask's whisper names only that role and its spec, and the player joins with it, unless the invite asks for other
roles; then `LfgPick.joinRole` takes DPS while the group has a DPS place, else tank, else healer, from the listing's
open places, else the invite's flags. Quest and battleground asks do the same.
A listing's roles are the leader's `lfgRoles` (`rolesOf` in `wow/lfglist.lua`); `assignedRole` only counts when
those name none, since Forever reports DAMAGER for nearly every lister (a tank-only lister would otherwise count as
DPS too). An ask ends early when results that came in after it no longer list the group (by name, or as a
result id still listed: `LfgList.stillListed`, since a leader's name can arrive late) or show no
place for the player's roles, or when the leader whispers a clear no; a clear yes gives the leader 30 s more, also
past the join window (`core/replies.lua` reads the answer: refusal and yes words and phrases, "no problem" taken out first;
both or neither is left open). An invite from an asked leader holds off building; joining that group leaves the
Forever Groups queue. With no fitting group, or no invite in time, the player builds a group instead (inviting a player
makes you a party leader, after which another group's invite cannot be accepted, hence this order). A solo player who
chose "Lead a group" (one of two buttons, "Join a group" | "Lead a group", at the left of the line under the role
tiles on every tab, with the playstyle (dungeons) or the group size (battlegrounds) at its right and the questing
hint on the line below; `W.layoutLead`; a party leader gets no choice there, a party always leads, and on the Dungeons tab the status
title ("Your party: 2/5") takes that line instead, left of the playstyle (`layoutChoices`' shareLine, `W.playstyleRoom`); `charDb.wantsLead` for dungeons,
`charDb.wantsLeadQuests` for group quests, each going into its own queue's entry) asks no groups (`Apply.isSeeker`, and the questing
side in `wow/questfinder.lua`) and builds the group right away. The wish travels as the last field of the queue
entry (`v2|Q|…|<lead>`, "1"; older clients ignore it), and `Matchmaker.chooseLeaderEntry` picks the leader in this
order: a party (it never breaks up), a solo player who would like to lead, the tank, the earliest entry. While a group is
being filled it is also listed in the Group Finder (`wow/lfglisting.lua`; listing is protected, so it waits in
`wow/input.lua` for the next key press or click). WoW keeps a listing over a /reload, so `charDb.listing` remembers
ours: found listed again in the first 10 s after login it is ours again (removed or replaced as before); a listing
we did not make is left alone. Searches pass the player's own language and the ones ticked in the
settings as the language filter (see Game language); without a filter the server only returns the own language, and
a result does not say its language.

WoW returns at most 100 results per search, and its "found" count is just the number returned (no paging; five
low-level dungeons together already give 100, one alone 40-70 at a busy time; `/fgp lfgapi`). So a search covers
one part (`searchParts` in `wow/lfglist.lua`): the main part is the dungeons that matter (being filled, else queued
for, else ticked); the rest of the player's level, only for the window's numbers, is searched on its own. While
nothing is known about the rest yet, the first search covers everything at once (part "all"), so every dungeon has
numbers right away; only when that answer was cut at 100 results does the next key press or click, at least 1.5 s
later, search the main part on its own (an answer below 100 covers both parts, `lastPart` becomes "rest", which keeps
the two searches per five seconds free for a dungeon ticked next), and after a main search the rest follows the same way while the main results are younger than the refresh interval
(`LfgList.searchRestIfDue`, called from `wow/keysearch.lua` and from `LfgList.searchIfStale`). What counts as the
player's input for a search (`/fgp clicksearch`): key presses (a frame that lets keys through), a left click on the
3D world (`WorldFrame` OnMouseDown), zooming the camera (`CameraZoomIn`/`CameraZoomOut`), using an action button
(`UseAction`) and moving the mouse onto the main window or Who is looking (`KeySearch.watch`, OnEnter); not
`GLOBAL_MOUSE_DOWN` nor turning the camera (`CameraOrSelectOrMoveStart`), which are blocked. One click or key press allows one search: a second `Search` in the same handler is
`ADDON_ACTION_BLOCKED` (`/fgp lfgapi twice`), so the parts can't be searched at once. The server answers in about
0.2 s and allows about two searches (of any kind) per five seconds; a third is refused (`LFG_LIST_SEARCH_FAILED`
"throttled"), refused tries don't count (`/fgp lfgapi gap 1.5`, with the addon's own searches off: two in a row always
worked, the third within ~5 s always failed). Other addons and Blizzard's window search too (ForeverLFG,
LFGForever), so `LfgList` hooks `C_LFGList.Search` with `hooksecurefunc` when its file loads, before addons loading
later keep their own reference, and sees every search, whoever sends it; the hook runs in a `pcall` so no error reaches
the caller's search. It keeps the times of every search (`roomToSearch`): with two in the last 5.5 s a search waits
and goes out on a later input (`retryPart`; `Filler.searchAgain` then says so instead of warning). A second search in the same frame (`GetTime()` is the same within a frame) is one WoW
blocks: it is not counted, and the addon does not search itself after another search in that input. A refusal comes at once, so it is for the newest
search out; when that is ours it is undone (its dungeons count as not searched, the part keeps its turn, the search
times go back, `undoOwn`) and tried again on input at least 3 s later, at most 3 times in a row. A refused zone or battleground search gets its search time back too, so the next input asks
again instead of waiting on the old results. Wailing Caverns alone already gives 100 results at a busy time. Each search out is kept in `open` (ours or not, its kind by category, its activities and a copy of its
languages, the `true` ones; nil is the own language) for 15 s. An answer belongs to the searches its results fit (same
kind, most listings with an activity the search asked for: whether the server keeps strictly to them with a role
filter is not known). A newer search of ours of the same kind replaces an older one still out, unless that one is
from before the languages changed: then both fit and the answer is only merged. A search sent while another is unanswered ends that one: WoW answers it at once with nothing (debug log 2026-12-08, 0.0 s after the next search, e.g. the Raids tab's Upper Blackrock Spire search and then the Dungeons tab's). So an empty answer within 0.15 s (`ENDED_ANSWER`) of a search sent while another was out (`record.ends`) is the answer of the searches it ended: they leave `open` (ours are undone and go again on a later input) and the newer one stays out for its real answer. Only when that is one search of ours alone, sent with the
current languages and not followed by `ClearSearchResults`, do the results replace listings, only those of the
dungeons it searched (`record.covered`), and count as fresh (`updatedAt`, `zoneUpdatedAt`, `resultZones`,
`battlegroundsUpdatedAt`). Every other answer (another addon's search, several fitting at once, none seen) is merged
in: known leaders are updated, new ones added only when every fitting search asked for languages within the player's
(`languageFilter`), nothing is removed and no search time changes, since such results may be filtered to one language
or role. Ours among several fitting go again on a later input (whether WoW answers each search or only the newest is
not known). A leader is in one list only: placed in the dungeon, zone or battleground list, the same name leaves the
other two, and within one answer the newest listing per leader counts. A result update changes a listing only while
the id still has that leader's name; a late leader name is added like the rest of its answer
(`resultSet.newOk`), to the list of that answer's kind (dungeons, zones or battlegrounds), and the listeners hear
of it (`notifySoon`, which logs how many came in that way per kind), so a questing group can invite that player at
once. A listing for dungeons of both parts (it comes back in each search under a new id) is kept once
per leader, the newest; listings of a part not searched again are dropped after 2 minutes. Results the addon can't
place (no dungeon, zone or battleground among them) count only for its own search waiting alone; otherwise they are
another category searched in WoW's window and left alone. Each result left out of an own search's answer is counted by
its reason in the debug log line of that answer (`readResult`'s second return: your own listing, delisted, no leader
name or info, an activity not known, no roles; "left out: 1 no roles, 1 your own"). Taking a language off (`MatchLanguages.set` →
`LfgList.languagesChanged`) drops all three lists and their search state, as a listing does not say its language;
adding one keeps them, but the search times go back so the next input searches with it, and `freshResults` in
`wow/lfgapply.lua` waits for results from after the change before building a group instead of joining one. A dungeon search with no activity to search (The Stockade alone, for the Horde) is not sent. Alone and looking with one role, the main
search uses WoW's advanced filter (`Search`'s sixth argument, built from `C_LFGList.GetAdvancedFilter` with the
activities' `groupFinderActivityGroupID`s, which Forever requires, and one of `needsTank`/`needsHealer`/
`needsDamage`): the server then leaves out groups without a place for that role, solo players stay. With several
roles there is no filter: the server reads several as "needs all of them" (`/fgp lfgapi healdps`, 2026-11-13: 8
groups needing a healer and DPS, none needing only one of them, where the plain search had 3 and 16 of those). A click on a role tile also sets WoW's Group Finder roles to the ticked ones (`LfgList.syncRoles`,
Forever's `C_LFGListRoles.SetRoles`; only from that click, off for the session after an error). On a trial account
(`IsTrialAccount`, `IsVeteranTrialAccount`) a login message says addon messages, and so the queue, don't work there
(Forever 1.60.1).

Players who see the listing whisper the leader (there are no applications). While a group is being built,
`wow/whisperinvite.lua` invites a whisperer who names a role that is still open ("heal?", "dps lf group"), asks
which role they play when they only ask to join ("inv pls"), and says which roles are needed when theirs is taken.
It reads the role and join words of English and of the Group Finder's other languages (Russian, German, French,
Spanish, Portuguese) at once, whatever the player's client or ticked languages ("инв хил", "Heiler?"), on text lowered
with `Locale.lower` (Cyrillic and accented capitals too); its answers stay English.
For a questing group listed in its zone, a whisper that names its quest (`WhisperInvite.namesQuest`: the quest's
link, `|Hquest:id|h`, or its title of 8 letters or more written out) is a request to join and gets an invite at once
in a role the whisperer's class plays (DPS when unknown), no question: a questing group takes any roles, as long as
the leader's class wishes have a place for the class (`QuestCompose.allowsNext`).
An answer that names no role ("i can tnak") is asked again, at most three questions in all (`MAX_ASKS`); a line
within 3 s of the question ("inv?") is not taken as the answer. Role words are matched exactly, never guessed. Each
step goes to the saved log with the whisper's first 80 characters.
A whisperer whose role's place an open invite holds (every party place held, `Filler.room`, or their role only
among the roles invites still out hold, `Filler.pendingRoles`) is told so at once ("That spot is held by an open
invite right now. I'll invite you as soon as it frees up.", `whisperWait`, once per whisper) and waits; they are
invited when that place frees (the invite declined, turned down or expired), told what is still needed when their
role is taken after all, or told the group is full: by what happens, not after a fixed time (`WhisperInvite.tick`;
`Filler.step` first runs `WhisperInvite.inviteWaiting`, so a freed place goes to them before a listed player). Only for
a role their class plays (`openFor`). Invited before a fill for several dungeons chose one, the dungeon they are told
becomes the fill's (`Filler.settle`).
The roles a whisperer named are kept for the group (`known`): a later line without a role ("didnt get inv") counts
as the same roles, not a reason to ask again; a whisperer whose invite ran out or was declined, or who was in a group
when invited ("is already in a group"), is let back in once when they whisper again, unless the whisper is a plain refusal (`Replies.refusesInvite`: "no thanks", "nvm", a bare "no"; not "sorry was afk" or "are you full?", which `Replies.classify` would read as a leader's no) (`Filler.letBack`; one
still in a group may say so in the whisper, so for them every whisper lets them back until an invite reaches them; with the
place held by another open invite they wait for it like any whisperer), any other whisper from someone invited already is left alone (logged); other chat from someone waiting ("ok", "ty") gets no answer. "Inviting you as …" is said once per whisperer, and only when WoW
confirms the invite went out (`ERR_INVITE_PLAYER_S`, `Invites.onSent`; at once on a client without that text): an
invite WoW turns down ("Your party is full", `WhisperInvite.refused` from the filler) says nothing and puts them back
on the list. What was asked and told (`asked`) holds for the group being built only: forgotten once no group is being built. When that
is because the dungeon group is full (5 in the party, a dungeon followed), whoever was still asked for their role or
waiting for a place gets one "Sorry, our group for {dungeon} is full now" (`whisperFull`, `tellFull`); not those
already told no place takes them, nor anyone in the party, and not after Stop with a place still open.
Asking groups happens out of sight: no status, window or chat line says how many were asked (only the saved log
does). With `/fg debug on` the status shows "Building your own group: inviting …" once the filler runs.

### WoW's LookingForGroup channel

`wow/lfgchat.lua` reads posts in WoW's own LookingForGroup chat channel as a third source, next to the queue and the
Group Finder, for the Dungeons, Raids and Quests tabs (not Battlegrounds). WoW sends a channel's posts to its
members only: `LfgChat.ensure`, `JOIN_DELAY` (15 s) after each loading screen (WoW joins its own channels first),
joins a player who is not in it (`JoinChannelByName`, by the name `EnumerateServerChannels` lists, never in a
battleground), takes it out of every chat tab (`ChatFrame_RemoveChannel`, also each later login while
`charDb.lfgChatJoined`) and keeps the "Joined Channel" notice out of the chat. A player already in it keeps it as
it was. Leaving it themselves (a hook on `LeaveChannelByName`; our own leave is told apart by a flag) sets
`charDb.lfgChatLeft`: never joined again until they join it themselves (hooks on the join functions) or turn the
setting back on. The setting (`db.noLfgChannel`, "Read WoW's LookingForGroup channel", on by default) off leaves the
channel when Forever Groups joined it. Forever Groups never posts in it. The channel is
told by its zone channel id 26 (`CHAT_MSG_CHANNEL`'s 7th argument), the same in every language; its name carries a
number ("LookingForGroup 31", `/fgp lfgchat` 2026-12-09). `LfgChat.read` makes a post a group looking for players
("LFM", "LF2M", "need", "lf tank …", German, French, Spanish and Russian words) or a player looking for a group
("LFG", "LF group", "suche Gruppe", …; a player's phrase first, then a group's words, then "LFG" alone), with the
dungeons (short names, chat names like "dm east" before "dm", full names in English and the player's language), the
raids ("ony", "bd", "hyjal", "ubrs"; a raid post names no dungeon), the quests it links (Questie's
"[[42] Khan Hratha (96222)]" or WoW's quest link), the roles (`WhisperInvite.rolesIn`; a group without one, or with
"all", takes any; a player's are cut to their class, from the post's GUID) and a raid's "31/40". Guilds recruiting
("<Guild>", "recruit", "discord", links) and posts with a date, time or weekday are left out, as is a post naming
nothing known; the debug log says why. A post counts `LfgChat.KEPT` (5 min) from the last one; it is a listing like
the Group Finder's (`chat = true`, `post`, a negative `id`, `remaining` one of each wanted role, a raid's `open`),
merged in (`LfgChat.merge`, a player listed in the Group Finder counts there, not by their post) by Who is looking
(its own icon, the post in the tooltip), and, groups only, by the joins: `Apply`'s next group, `RaidFinder.groupsWithRoom`
and `QuestFinder` (a post for the quest it links, any level). `LfgList.isDelisted` / `stillListed` answer for a
post's id. Never in `LfgList.listings()`: filling a group never invites a player who posted.

### Who is looking

The addon's windows (`Widgets.window`) sit in the `MEDIUM` strata, WoW's own panels' and map's on Forever (the
map's is `MEDIUM`, toplevel, seen in game 2026-11-16; one strata higher it stayed behind), and are toplevel:
a click on WoW's map brings the map to the front, a click on the addon brings the addon back; only the group
proposal popup stays in `DIALOG`, above everything, as it waits for an answer. The main window and Who is looking
come to the front together (`GLOBAL_MOUSE_DOWN` over either raises both, the one clicked last; WoW raises only the
window clicked). The debug log names the map's strata once, at the first click while the map is open (WoW loads the map when it
is first opened): `world map strata: …, toplevel: …`.

`wow/ui/queuewindow.lua` is a drawer of the main window: a separate window docked to the right of the main window
(left when there is no room on the screen), with a tab between them (`QueueWindow.attach`, made with the main window:
the Group Finder eye and an arrow that points the way the drawer moves) that opens and closes it. It opens with the
main window unless the player closed it (the tab, its close button or Escape while the main window stays:
`db.whoClosed`); `/fg queue` opens it. A search started with Find group (or Find replacement) on any tab closes it
(`QueueWindow.collapse`); that is not remembered as closed, so it opens with the main window next time. Opening with the main window doesn't search (that can come from code; a
search must follow a click), the tab and `/fg queue` do. `Window.refresh` also refreshes it, so it follows the main
window's tab, roles and dungeons, and so do new Group Finder results (`LfgList.onUpdate`). `Window.refresh` does
nothing while a mouse button is held (`IsMouseButtonDown`): a redraw hides and shows the window's parts, and WoW
drops a click whose button was hidden between press and release. A button held to turn the camera
(`IsMouselooking`) clicks nothing, so the window is redrawn then. Ticking or unticking a
dungeon searches at once, however recent the last search (`LfgList.searchTicked`, from that click): listings of a
dungeon outside the searches expire after `KEEP_LISTINGS` s, so one ticked again had none until a later input. Not
with nothing ticked, nor while filling or queued (the ticks don't decide the search then), so no search uses up the
server's room that the next tick needs. It moves with the main window and hides with it. No tabs and no part per source: two tables that each hold both sources, **Groups** (Forever Groups' queued
parties and the Group Finder's listed groups) and then **Players** (queued solo players and solo players listed
for your dungeons), with "(n  ·  m in Forever Groups)" in the caption while the Group Finder is used. Every row
has an icon at its far right for where it comes from (the addon's icon or the Group Finder eye, `row.source`; a
Forever Groups row's tooltip says it too). A player in both sources shows once, from Forever Groups (`combined`), and on a sort tie
Forever Groups comes first. Refresh is a small button in the title bar, left of the close button, with WoW's own refresh icon
(`Interface\Buttons\UI-RefreshButton`, its Group Finder's) on the close button's frame level; what it does is in
its tooltip; when the Group Finder was last searched ("searched 12 s ago") sits left of it in the title bar (a
font string of the Refresh button, so on its level). The top line is the filter boxes'; a caption's summary is
cut short at the caption's width. Both tables have the same columns: Roles (what the
players can play; a party or group: the roles already in it), Name ("+N" for
the other members; before it, `row.badge`, a crown for a party or group, a solo player's `classicon-<class>`),
Classes (up to five class icons, tank, healer, DPS: a listed group's members, a Forever Groups party's leader from
its spec and its members from `member.class`, only the leader's when the message left those out, `queuedClasses`; its header and cells
stay empty in the Players table, so the columns still line up), Needs (the places a party or group still has open,
empty for a solo player; a party's from `Filler.missingFor`, a listed group's from its `remaining`; a Forever
Groups party with class wishes shows per open place the classes wished for, else the role, four icons or three and
"+n", with "Wants: ..." in its tooltip, `wishesOf`: of each role the places with a wish are open, since a place a
member holds wishes for nothing), Lvl, Dungeons and Time. A listing's and an applicant's roles are only those its class can play
(`Classes.filter`: WoW lets a Warlock tick tank and healer too). A table longer than its rows scrolls with the mouse
wheel and WoW's own scroll bar (`MinimalScrollBar` through `CreateFrame("EventFrame", ...)`, its `OnScroll` callback
and `SetScrollPercentage`/`SetVisibleExtentPercentage`; found with `/fgp scrollbar`; a thin track on a client
without it). A listed
group's members are read with `GetSearchResultPlayerInfo(id, i)` (class, assigned role and level, the leader first;
`listing.memberInfo`) and listed in its row's tooltip, tank, healer, DPS, as two columns (`AddDoubleLine`: class
icon through `|A:classicon-<class>:14:14|a`, class, the leader's crown and name; role and level). Hovering a party or group lists who is in it and what it needs, plus a Group Finder listing's note
(`LfgList.noteOf(listing)`, also for a solo player). WoW passes the note as a protected `|K...|k` string: shown as text by a
font string or tooltip, but unreadable to addons, so it cannot be matched to quests. WoW resolves it from its current
search results only (one kept from an older search showed as "Unknown"), so it is read at hover time, and only while
the listing's id is in the latest results under the same leader (`LfgList.isCurrent`); otherwise no note shows.
On a card or a player row the note is kept through later searches: each listing's note has a font string of its own
on a holder frame (`noteHolder`, per kind "card"/"row", keyed by leader and listing id, `noteKey`: a result id alone
may be another leader's after a new search, and the leader's chat post or later listing is another listing), set
only while `isCurrent`, and moved onto the card or row showing it (`placeNote`); its text is never set again while
stale, as that would draw "Unknown". A kept note whose width matches WoW's "Unknown" (`UNKNOWNOBJECT`/`UNKNOWN`,
measured by a hidden font string on the same holder, as the window has a scale of its own) goes, and so do the
notes of listings no longer in the list painted (`forgetNotes`). Not checked in game yet that a font string keeps a stale note as drawn. An empty table shows only its caption and a line of
text, without column headers. Each table folds (its caption is a +/- button) to one line with a summary ("5 tanks,
16 DPS", "12 need DPS"). Both tables are open by default; a fold the player sets is kept in `db.queueFold`
(`{ groups, players }`), also when they switch between joining and leading. A click
on a header sorts that table only, a second click reverses; each table keeps its own order for the session only (not saved, a reload
brings back the default: by role), shown by WoW's `Arrow-Up-Up`/`Arrow-Down-Up` next to the active header (a column marked
`descending` points down unreversed). The filters sit behind one Filter button
(`BOXES`), WoW's own menu with a submenu per filter (`SetupMenu`; without WoW's menu it is hidden and nothing is
filtered): **Roles** (a solo player's roles, a flexible player shows for any of them),
**Classes** (in their colour with `classicon-*`), **Needs** (a group's open places; quest and battleground groups
have none, so the roles in them; plus Room for my class: an open place of a role the player's class can play, for
a Forever Groups party with class wishes one wished for that class or any class, `openPlaces` shared with
`wishesOf`) and **Level** (players near my level, groups near my level: within 3 levels, `NEAR_LEVELS`; a group by
the average of its members' levels where known, else its leader's). Role icons in the current style
(`Widgets.roleMarkup`, the classic file cut with WoW's `GetTexCoordsForRole`); checks keep the menu open. Each menu
starts with "All roles" / "All classes" / "All groups" / "All levels", a check ticked while the box filters nothing,
that turns its filters off (a check like "Any class" of the class choices; a plain menu button for this did nothing
in game). A box without a filter says that "All …"; with one it shows it in gold: "Roles: Tank/Healer",
"Classes:" with up to three class icons and "+n", "Needs: Healer" with the player's class icon for room for their
class, "Level: 17-23". Up to three class icons, so all four boxes fit on the line with filters on. Kept in `db.whoFilter` (`{ players = { roles, classes,
near }, groups = { needs, myClass, near } }`); the old `db.queueRoles` is taken over for both tables once. An empty
filtered table says "Nobody matches your filters." / "No group matches your filters.". Right-clicking a row opens `wow/ui/playermenu.lua`
(WoW's `MenuUtil` context menu, else a small menu of our own; `OwnMenu.context`): Whisper and Invite to group for a player; Request to
join and Whisper leader for a group. Request to join whispers the leader the `applyAsk` message
(`LfgApply.request`); the request is remembered for 5 minutes so the leader's invite is recognised. For a questing group
it is the `questAsk` message naming a wanted quest in the group's zone (`QuestFinder.request`), kept for 5
minutes too, also while not queued (`Asks:add`'s `request`, `Asks:keepRequests`). Opened from the Quests
tab the window shows group quests instead (`QueueWindow.subject()`, which follows the main window's page, also when
that page changes by itself), without the playstyle filter and without a Needs column for questing parties (quest
groups have their own sizes and no fixed roles): the questing queue, and the Group Finder's "Quests & Zones"
listings (`LfgList.zoneListings`) in the zones of the wanted quests (the questing entry's, else the chosen one); with
no such quest, in every zone whose suggested levels (the zone activity's `minLevelSuggestion`/`maxLevelSuggestion`,
verified for all 41 zones) include the player's level (`LfgList.zonesForLevel`). The Group Finder cannot tell who
does which quest (no quest activities on Forever), so a ticked quest narrows the list to its zone. With a
Quests/Zone column; it searches those zones on input: when their results are older than the window's age, or
do not cover one of them (`LfgList.zonesStale`: a quest chosen after the tab searched the zones of the player's
level), never while a zone search is on its way. Choosing a quest is such input, and a key press while queued
(`QuestFinder.searchIfUseful`) searches an uncovered zone too, without waiting for the 20 s refresh. An open window switches along with the main window's tab (`QueueWindow.follow`). The Quests tab shows
the same counts per quest (`lookingCounts(wanted, "quests")`, `groupsNeedingMe(wanted, "quests")`). The main window
counts, per dungeon and in "Looking now", the listed groups that need one of the player's ticked roles
(`QueueWindow.groupsNeedingMe`, from the listings' `remaining`); a dungeon row has no tooltip (taken out,
2026-11-25). These
counts are hidden when Forever Groups won't ask groups for you: with "Lead a group" chosen (per tab) or with asking
groups switched off (`db.noApply`); "Who is looking" still lists the groups. Only for dungeons whose
Group Finder numbers are known (`LfgList.isSearched`: in the last dungeon search, or no activity, or the Group
Finder off). Before queueing, a dungeon search asks for the ticked dungeons and every dungeon for the player's
level, so the unticked rows are known too; once queued or filling, only those dungeons. The role tile of the role
needed most for the ticked dungeons (fewest looking per place in a group, among the roles the class can play; none
on a tie, with nobody looking, or for a class with only one role) says "Needed most" (`W.neededRole`, `Widgets.paintNeeded`), not while queued and
not on the Quests tab, and not while the player builds the group. Ticking several roles, the player's own role
comes from `Filler.missingFor` (shared by the composer, the filler and the other callers), which prefers it over its
usual tank and healer first: joining, the one needed most; building the group, `PartyCompose.ownRole`: among the
ticked roles whose places the wishes allow the player's class in, a tank's or healer's when nobody looking alone
(the Group Finder and the queue, for the ticked dungeons, of a class wished for that role, within the level limit)
could take that place, else DPS, also before a search; kept while searching.

### During and after forming

- **Joining:** the leader's client invites everyone (`wow/group.lua`, from a timer, which Forever allows). A
  member who accepted the proposal accepts the invite of that proposal's leader from `PARTY_INVITE_REQUEST` with
  `AcceptGroup()` and hides WoW's invite popup (`StaticPopup_Hide("PARTY_INVITE")`); verified in Forever with
  `/fgp autoaccept`. It first marks the popup `inviteAccepted` (its OnHide declines otherwise). The leader's
  invite is also accepted while the proposal is still open and the player answered yes, since it can arrive
  before the last answer; while it stays open the player keeps the queue entry (`Queues.joining`), as leaving it
  would answer No to that group, and leaves once it ends otherwise. The expected leader is forgotten after 2 minutes. Off with the `noAutoAccept` setting;
  other inviters are never accepted.
- **Taskbar flash:** proposals and invites flash the WoW icon in the taskbar and play a sound (`wow/notify.lua`).
- **Dungeon quests:** the dungeon table shows how many quests from the quest log belong to each dungeon (the quest
  log's area headers, plus any quest the dungeon quest data ties to it under another header: the dungeon's quest or a
  step of its chain, `DungeonQuests.dungeonsOf`, e.g. a Shaman's "Elemental Aid" under "Shaman" for Razorfen Kraul;
  `wow/quests.lua`), as WoW's ? quest icon and the number (`cell.quests`). The same list feeds the group's Quests
  box, sharing, progress and the quick tracker.
- **Group complete:** the leader's own notice and sound (no waypoint: that is the Waypoint to entrance button), and one "Group complete for … Meet at the
  entrance." in party chat (`partyComplete`); not that party line again when a replacement completes a group that was
  complete before (`announce(again)` in `wow/groupview.lua`: the party met already).
- **Entrances:** Waypoint to entrance sets a waypoint to the dungeon entrance, with directions (an entrance not
  known yet is asked for on the channel when the group is complete), and each
  group slot shows how far that player is. Sources, in order: WoW's own dungeon pins
  (`C_EncounterJournal.GetDungeonEntrancesForMap`; Forever's client has none), the entrances copied into
  `core/dungeons.lua` from ForeverDungeonJournal (no runtime dependency), and for a dungeon with neither, the spot a
  Forever Groups player stood on just before zoning in, shared on the channel (`v1|E|id|map|x|y`, asked for with
  `v1|E?|id`; `wow/entrances.lua`).
- **Level ranges:** only from WoW's Group Finder suggestion per activity (`C_LFGList.GetActivityInfoTable`), read at
  login. The Stockade has no built-in activity: WoW doesn't offer it to the Horde, so it is found by its instance map
  (`instance = 34`, the activity's `mapID`) among the Dungeons category's activities, at login and again (at most once a
  minute) before a search. Where it isn't offered, it is only listed under "Other dungeons". Below level 10 (`W.DUNGEON_LEVEL`; WoW's Group
  Finder is closed to the player then) the window lists no dungeons and no "Other dungeons", only "Dungeons open up
  at level 10."
- **Quest sharing:** in a group being built, party members with Forever Groups exchange which quests they have for the
  dungeon over PARTY addon messages (`v1|QL|dungeon|questID,...`, asked for with `v1|QR|dungeon`: on a roster
  change, and once connected after a login or /reload (`QuestShare.onReady`), as the lists live in memory only and
  party messages are read only once the own name is known); the window shows
  the counts per player, and "Share my quests" shares every shareable quest, 1.5 s apart (`wow/questshare.lua`).
  Sharing also happens by itself (`QuestShare.autoShare`, off with `db.noAutoShareQuests`) 5 s after someone
  arrives in the party who was not in it before for this dungeon's group (`seen` in `charDb.questShare`), or a list
  arrives within 30 s of that; not when someone only leaves, as by then the others' quests may be done and turned
  in, so they seem to lack them (a share to a whole finished group once went out that way): each of our shareable
  quests for the dungeon that a member lacks is shared, by the
  first by name of the Forever Groups players in the party holding it (lists of players who left are kept but
  not counted), once per member (`sharedTo`, so a member who joins later
  gets it too). A member with Forever Groups whose list has not come in is waited for once (5 s more); one without
  it gets the quest unless `C_QuestLog.IsUnitOnQuest(unit, id)` says it has it (that says false at a distance, and
  WoW skips members already on the quest: "X is already on that quest."). Sharing from a timer is allowed
  (`/fgp sharequest later`, 2026-11-14). With members without Forever Groups in the party (no list, not seen by
  `Presence`), each Forever Groups player asks the party once on coming into the group to share theirs
  (`QuestShare.askParty`, the `partyAskQuests` message; not with `db.noPartyAnnounce`). Only once the group is
  complete and announced (`GroupView.wasAnnounced`, so after "Group complete!") or inside the dungeon, so nobody
  invited later misses it: also a player who joins a run
  under way, but not one who saw a boss die in this run (`Run.current().kills`; a /reload in the dungeon with a
  level-up's roster update once asked mid-run). The one asking sends `v1|QA|dungeon` on the PARTY addon channel, and
  who hears it does not ask; at a new group the players ask in order of name, 3 s apart, so only the first does. A
  share WoW turns down with `ERR_QUEST_PUSH_TOO_FAR_S` or `ERR_QUEST_PUSH_BUSY_S` (a newcomer outside while we are
  inside; the line names the player, so it is matched to the quest shared in the last 1.5 s) is tried again every
  15 s, at most 20 times. What was shared, whether we asked or heard an ask are kept in `charDb.questShare` for the
  group's dungeon, so a /reload does not share or ask again; it is cleared on leaving the group (not on WoW's
  "no group" while loading, `ns.inWorld`). Only a real change
  starts a round (the tracked dungeon or the party's names, not every `GROUP_ROSTER_UPDATE`).
- **Replacement:** `wow/run.lua` counts bosses killed (`ENCOUNTER_END`). The run (`charDb.run`) goes on over a
  /reload or relog in the same dungeon with the same group (one of its members still there; whoever joins while the
  player is inside is added to the run's members, so a group formed in the dungeon counts too); right after a login WoW
  may not know the party yet (no party, or a name not loaded), so then the run is kept and decided at the next
  `GROUP_ROSTER_UPDATE` (`pending`, `settlePending`) instead of started over; still no party after 10 s
  (`settleAlone`) decides it by the party then known: the same group keeps the run, another one or none (the player
  alone now) starts a new run, a name still loading waits another 10 s; leaving the instance drops the undecided
  run's `pending`. While loading WoW can also report no group and no
  instance for a moment: a `GROUP_ROSTER_UPDATE` before the first `PLAYER_ENTERING_WORLD` ends nothing
  (`ns.inWorld`, set in `wow/events.lua`; the same holds for the quest sharing memory, the agreed roles and the
  followed group). A new search from the dungeon list (Find group / Create group in the window, `/dq fill` without an
  entry) first calls `Run.startOver`: the earlier run ends ("run ended: a new search for a group") and the group
  followed then is let go (`GroupView.forget`), so a party that stayed together after a run and searches the same
  dungeon again builds a new group: no bosses in the invite whisper, and Stop lets go of it as of any group never
  complete instead of offering "Find replacement". Why a run ends or starts over is logged ("run ended: …", "run kept until the party is known"). A dungeon's boss count comes from WoW's
  Adventure Guide when it lists the dungeon, else the built-in count (`core/dungeons.lua`), raised by finished runs (the most ever killed in one run). A rare spawn's kill (`Dungeons.isRareBoss`, names from OneForAll's data with its German and Spanish names) is not counted ("rare boss down, not counted: …"), so it can't raise that number. When someone leaves the full group before every known boss is down, the leader gets a popup to
  queue the group for a replacement (Forever Groups and the Group Finder); with
  `db.autoReplace` that happens without the popup. Everyone who left the group (`charDb.departed`, name → server time,
  noted on any roster change that leaves a group of two or more, kept 3 h and over a /reload; "… left the group; not
  invited again until a new search") is never invited again: `Filler.start` excludes them all and `Filler.keepOut`
  adds one who leaves while a fill goes on (Group Finder listings, applicants and whispers, "whisper from … left
  alone: they left this group"), and the leader's queue entry carries the newest four as its avoid list (`v2|Q|…|
  <zone>|<avoid>`, "Name One,Name Two"; `Engine:setAvoid` from `Run.avoidText`, dropped when the message would be
  too long), so `Matchmaker.findGroups`/`findPartialGroup` never put them with that party (`Matchmaker.avoids`, either
  way round). A proposal from an older matchmaker that does is answered with a conflict (`proposalFitsMyEntry`). One
  back in the group is off the list; Invite back still invites. A new search (`Run.startOver`), End run or a new
  group followed (`GroupView` setContext, as for `charDb.leavers`) empties it (`Run.forgetDeparted`). Where several dungeons share one instance name (Stratholme:
  Living and Undead) the run's wing starts as a guess (`run.ambiguous`); the followed group's dungeon settles it
  (`settleWing`, at zoning in, a roster change and before queueing) and so does a boss only one wing has
  (`wingOfKill`, "run is …, not …" in the log). A replacement is always for the followed group's dungeon
  (`queueGroup`: `GroupView.trackedDungeon` before the run's); for a group not followed whose wing is still a guess no
  replacement is asked for ("which wing of … is not known yet"). Only the popup's click searches the Group Finder; without it the
  filler starts from the current results and `wow/keysearch.lua` refreshes them on the next key press. While the
  followed run goes on (`GroupView.isActive`: not entered yet, inside, or outside while dead or a ghost after a wipe, `UnitIsDeadOrGhost`; not once the player zoned out alive, `context.cameOut`, until they go in again) the window shows no setup (roles, party, dungeons); for the leader with
  an open place its main button is "Find replacement" (`Run.findReplacement`, the same as the popup's). Its click
searches after the filler started, so the one search covers the run's dungeon.
  While the run of that dungeon has a boss down and goes on, every invite whisper for it (the filler's, the answer
  to a whisperer, the queue group's) is the `replaceInvite` message (`Messages.inviteText`,
  `Run.replacementProgress`: "1/6 bosses down, group is inside" in English, the group part only while the player
  and every party member are inside, `GroupPlaces.of`; one whose place is not known counts as outside).
  Its open places are cards like the class choices' (`placeRows(..., choosing)` maps each to a free
  `Compose.SLOT_ROLES` place, `row.wishSlot`), built by the same `W.newClassCard` (WoW's dropdown menu, our own list without it): a pick
  sets that place's classes (`PartyCompose.setClasses`), which the replacement search then uses; while it searches
  they are locked.
  Next to that button, while the followed run goes on and nothing searches, "End run" (`Run.endFollowing`):
  `GroupView.forget()`, the replacement popup closed, and `run.ended` so a later leaver of that run is not asked
  about (logged); the boss count goes on. Beside it "Next dungeon" (leader only): the run is ended the same way and
  `W.pickingNext` brings back the whole list for the group (not only the dungeons of ten, `W.raidOnly`). With the
  group exactly the size of the ticked dungeon (five, or ten for Upper Blackrock Spire), the main button says Go
  (`W.goesAsItIs`; one dungeon, else "Choose one dungeon for your group."; never for a group of ten and a dungeon of
  five): `GroupView.goOn` follows the same group for it (`context.next`), and the announcement
  says "Next: <dungeon>! Meet at the entrance." (message `partyNext`) instead of "Group complete". With open places
  it is a search as usual (a party of five to nine ticking Upper Blackrock Spire fills up to ten). The flag ends with any search, Go, or when the player no longer
  leads.
- **Join or lead (left column):** locked outside solo; a party's leader shows Lead and a member Join, except the
  leader of a group GroupView follows for a search they joined (`GroupView.ledSearch() == false`, `context.led`, set
  when following starts: true for a party's leader or alone with Lead chosen), who sees Join: a player who joined
  may lead the group Forever Groups built when no group took them. A group followed from before `led` was kept
  shows Lead.
- **Party (window):** `SeekStatus` gives `party` for a member of a party GroupView doesn't follow (someone
  invited the player; no dungeon): places from `GroupView.composition()`, the leader by `UnitIsGroupLeader`,
  `queued` from `PartyStatus.current()` when the leader searches with Forever Groups. Also without a connection.
  The group panel shows "Your party", "In a party" (or "Searching" with the time / "Group found" while the leader
  searches), the places, no Getting there or Quests; open places say "The leader fills this spot." (also for
  `joined`). The left column is shown locked for any member; footer roles · In a party, and "In a party · 3/5"
  (or the party status text while queued).
- **Players left (window):** `SeekStatus` gives `replacing` when the player leads a followed group
  (`GroupView.isActive`) that was complete once (`GroupView.wasComplete`: `context.complete` or entered) and has
  open places, before and while Find replacement searches (`searching`); a Filler invite takes its open place as
  invited; a group that went in before it was ever full (`GroupView.wasFull` false, `neverFull`) says "2 open" in
  place of "2 players left", also while searching (not "Finding replacements"), and its open places have no "Left the
  group" pill. `Run.leavers()` lists who left during the run and is not back (`charDb.leavers`, newest first, once per
  player; cleared by a new search, End run, or GroupView no longer following; at most 3 h old;
  recorded on `GROUP_ROSTER_UPDATE` from the members seen before: class, role, offline then = "Disconnected").
  The group panel (`grouppanel.lua`) shows "Your group", a red "2 players left" (gold
  "Finding replacements" with the time while searching), red bars over the open places, each open place as the
  composer's card (`W.paintWishCard`, square, with a strip "X left" at the bottom; a leaver of the place's role,
  else any), its class menu while not searching (`PartyCompose.setClasses` and `PartyLevels.noteStart`, as the
  old status cards did, or the wishes don't count for the filler). Under it Run progress (bosses from
  `Run.bosses`, else `Run.current`; nothing asks to share the entrance, and nothing says it in party chat)
  and Left the group (3 rows; who is in the group is noted by unit, the player never by name, as `ns.selfName` comes only with the channel handshake after a /reload; the list is cleared whenever GroupView follows no group or a new one, `setContext`; Invite back: `Invites.send(name, "group")`, off while that invite is open). Footer:
  roles · dungeons · Leading, and in red "2 open · Healer, DPS · run in progress". Who is looking stays on the
  right. `/fg demo players-left` shows it.
- **Taking the lead:** a member of a dungeon group with open places whose leader has no Forever Groups (not seen by
  `Presence`) gets a "Make me leader" button next to "Looking now" (`wow/takelead.lua`). It whispers the leader
  the `askLead` message; once the player leads within 10 minutes (`PARTY_LEADER_CHANGED` / `GROUP_ROSTER_UPDATE`),
  `Run.fillGroup` queues the group and fills it like a replacement, without a Group Finder search.

### Languages

What the player reads is translated: `core/locale.lua` keeps the translations (`locales/deDE.lua`, `esES.lua` for
esES and esMX, `ruRU.lua`) keyed by the English text, and `ns.L["English text"]` gives the player's language
(`db.language` from Settings → Languages → "Language of Forever Groups", else `GetLocale`), English when a text has none. Texts set once
when a window is built follow a new choice after a /reload, which the settings offer in a popup. Placeholders keep their order (Lua's `string.format` has no positional
arguments). `Log.info`/`Log.warn` translate their format themselves (the saved log stays English), and so do the
widgets for their labels and tooltips (`Widgets.button`, `check`, `header`, `link`, `tab`, `window`, `tooltip`) and
`W.setHint`; `ns.Locale.count(n, one, many)` picks singular or plural. Texts defined as data are marked with
`ns.Locale.mark(...)` (returns its argument), as are the reasons a start or join fails, shown through
`L[tostring(err)]`. Whispers and party messages stay English (`Widgets.describeRolesEnglish`,
`Dungeons.englishName`, `Battlegrounds.englishName`); dungeon and battleground names on screen come from the client
in its language (`GetActivityInfoTable(...).fullName`, `C_PvP.GetBattlegroundInfo`); `Dungeons.forArea` knows a
dungeon by that name too (`Dungeons.localNames`), so a run inside starts on any client. `tools/localekeys.lua` lists
every key from the source (`lua tools/localekeys.lua`), and `tests/locale_spec.lua` checks that each language has
all of them with the same placeholders. Not translated: the protocol's own error texts, `/fg selftest` and debug lines.

### Messages and settings

Every whisper and party message the addon sends is a template in `wow/messages.lua` (`Messages.LIST`), editable and
switchable in the settings' Messages tab (`wow/ui/messageswindow.lua`), with placeholders `{dungeon} {quest} {zone}
{size} {role} {roles} {spec} {level} {battleground} {about}`. A quest goes out as WoW's own chat link
(`Quests.linkOf`, `GetQuestLink`; the plain title without one), `{about}` says "elite, level 24, The Barrens, group
of 3" (`Quests.aboutText`); `Quests.withLink` keeps the plain values, which `Messages.text` uses when the link would
make the message longer than 255 bytes (a cut link would break it). This holds for the invite (`questInvite`), the
ask to a leader (`questAsk`) and the invite of a group the questing queue formed (`groupInvite`). A Group Finder
listing can't carry a note (probed 2026-11-29: CreateListing and SetLFGComment both leave it empty), so a questing
listing shows only its zone: applicants to it are invited when they fit (`Listing.checkApplicants` ->
`QuestFinder.takeApplicant`: a place open, the quest's level, the leader's class wishes; each skip logged once),
and `wow/questwelcome.lua` has the leader say the quest in party chat (`partyQuestWelcome`) to whoever joins while
the questing queue or group lasts, once per player, those joining within 2 s in one line; the party that queued
with the player counts as told (`QuestWelcome.markParty`). Who was told is kept per character
(`charDb.questWelcomed`, cleared once solo, not while loading: WoW may briefly report no group then), so a /reload
does not welcome the party again. In the asks to a leader `{spec}` is the spec that plays the
roles looked for (`Spec.myLabel(roles)`: a Feral druid looking as healer is a Restoration Druid; the class alone when
several specs could). A sentence whose placeholder is empty is dropped, `|` escapes are stripped and
the text is cut at 255 bytes. Sent messages start with `[Forever Groups]` (the ask to a leader ends with
"(Forever Groups)"), so incoming whispers with that mark are ignored. The settings window (`wow/ui/settings.lua`) has
a menu of subjects on the left (`PAGES`: Finding groups, Languages, Joining, In the group, Messages, Display, Sound,
Advanced) and the chosen one's page on the right: its title, a line on what it is about (`intro`), and per option
its check box with a line under it that says what it does (`desc`, measured with `GetStringHeight` so the next
option starts below it; greyed with the option while its parent is off). The longer explanation stays in the
option's tooltip (`tip`). The last page shown is `db.settingsTab`; an unknown one (such as the old "groups") opens
the first. Opened from the gear in the main window's title bar, the minimap button's right-click or `/fg settings`.
`tools/localekeys.lua` also reads the `desc` and `intro` fields.

### In the group

- **Specs with the addon:** party members send their points per tree on PARTY, `v1|SP|<class>|<a>/<b>/<c>`
  (`Spec.shareSoon`: 2 s after the talents change, and again when the party's members change, not at every roster
  update, nor when a member's name is briefly unknown; a send WoW does not take, as in a boss fight's chat lockdown,
  goes again 2 s later, `Comm.sendParty` says whether it went), so the places show
  everyone's own trees ("Protection" for a Protection warrior in a DPS place). The player's own points are the last
  ones WoW gave (`Spec.points` keeps them: WoW does not always give them, e.g. inside a dungeon). Tied points
  (6/6/0) are kept too and show both trees; all zero is ignored (an inspect gives that before WoW has the data).
- **Specs without the addon:** `wow/inspectspec.lua` inspects one party member at a time out of combat
  (`NotifyInspect`, `INSPECT_READY`, the talent config `-1`) and reads their tree like `wow/spec.lua`; again after
  10 minutes. A spec kept over a /reload is inspected once more (it may be old), unless the member's addon told
  their points this session (`Spec.learnedThisSession`). Members close by first (`CheckInteractDistance`), then those further away: on Forever a member outside
  the dungeon can be inspected from inside (the player's own inspect does it, 2026-11-17); one that gives no answer
  within 5 s is logged ("inspecting X: no answer") and tried again a minute later. A member without talent points
  (low level) reads as nothing. The log says what WoW gave ("inspected X: ROGUE2 (1 trees, 31 nodes, 12 ranks)").
- **Item levels:** `wow/itemlevel.lua` keeps each party or raid member's item level for the session. A member with
  Forever Groups tells theirs over the party addon channel (`v1|IL|<level>`, the equipped items of
  `GetAverageItemLevel`, rounded; again 3 s after the group changed or `PLAYER_EQUIPMENT_CHANGED`); any other is read
  when inspected (`C_PaperDollInfo.GetInspectItemLevel` after `INSPECT_READY`, `/fgp inspect` 2026-12-10: 31 for a
  level 31 member, at once; the per-slot item links gave only 5 slots then, so they are not used). A member whose item
  level is not known yet is inspected like one without a spec. The group panel's portraits show it in a pill in the
  top right corner ("ilvl 31", `W.itemLevelText`, `look.level`), the status (where they are) then in the top left
  (`look.statusLeft`); the Raids tab's raid groups show it on each member's row ("–" while not known), each group's
  average in its header, and the raid's beside "Your raid" ("Average ilvl 59 · 37 of 40 known"). In a party or raid
  the raid planner shows each member on the spot `RaidCompose.seating` gives them (class icon, name, item level, the
  spot's role) and "· 5 in the group · Average ilvl 58" after the planned count; open spots keep their plan. Hovering a member's
  portrait or row shows their name and item level (`W.memberTooltip`, `W.setMemberHover`), or that it is not known
  yet.
- **Kept over a /reload:** every spec learned this way, from a proposal (`Spec.remember`) or a party message, is
  saved per character (`charDb.knownSpecs`, name → spec, points, class, when) and kept for 4 hours after it was
  last learned (`KEEP_SPECS`), so a /reload with the group far away keeps showing their trees.
- **Where everyone is:** members send `v1|GP|<dungeon>|<in|far|yards>` on PARTY (`wow/groupplaces.lua`), so the places
  show "inside" or the distance to the entrance even when the player is already inside; "far" when the entrance is
  known but not the distance (another continent). A party member that follows no group takes the dungeon from its
  leader's `GP` (`GroupView.followLeader`, `context.fromLeader`): a member who was in the party before the leader
  searched hears of no group otherwise. Such a group is let go 75 s after the leader last named it (`STALE`; a
chat-messaging lockdown, in which nobody can send, counts as heard, and a report WoW did not take is sent again on
the next check), and
  a later dungeon from the leader replaces it; a group the member follows by itself is never replaced.
- **Secret values:** during boss fights Midnight makes chat event arguments secret (strings that error on any string
  operation). `wow/events.lua` replaces them with nil before any handler sees them (`ns.isSecret`).

### A group of ten (Upper Blackrock Spire)

Since 2026-12-05 Upper Blackrock Spire is on the Raids tab (`ubrs` in `core/raids.lua`, see Raids), not on the
Dungeons tab: `W.dungeonSections` leaves it out, `/fg join` refuses it ("... is on the Raids tab now"), and Fill to
ten (`W.goOnToRaid`) opens the Raids tab with it chosen and presses Create group there. What follows is the
dungeon-side support for a group of ten, still in the code (an older version's queue, a group of ten followed), no
longer reachable from the Dungeons tab's list.

Every dungeon in Forever's Group Finder is for five players except Upper Blackrock Spire, activity 837, with
`maxNumPlayers` 10 and `useDungeonRoleExpectations` false (`/fgp lfg info`, 2026-11-30). `core/dungeons.lua` gives it
`size = 10`; `core/groupsize.lua` turns a dungeon (or a search's dungeons) into a layout: `GroupSize.PARTY`
(`Config.SLOTS`) or `GroupSize.RAID`, two tanks, two healers, five DPS and one place for a healer or a DPS (`slots`
the most of each role, `least` the healers and DPS it needs). `GroupSize.open(layout, counts, flex)` gives the places
still open, `flex` ("H" or "D") deciding what the healer-or-DPS place asks for; `GroupSize.roles` the role of each
place in window order.

- **Searched on its own:** the list shows it under its own title (`W.dungeonSections`' fourth list, at its level, with
  Other dungeons open or when ticked). `W.tickDungeon` unticks the other kind when one is ticked, All never ticks it,
  and the level's default ticks leave it out. So a search's layout follows from any of its dungeons. Lists from
  elsewhere go through `GroupSize.apart`, which drops it when other dungeons are in the list: ticks an older version
  saved (`W.selectedDungeons`, `Raid.layout`), `/fg join` (all dungeons of the level, or typed) and `ns.join`.
- **On the wire:** its queue key goes out as `29t` (`Protocol.toWire`/`fromWire`, in Q, P and the party's G
  messages). Older versions don't know that key and never group it, and their plain `29` (a party of five there) is
  dropped, so old and new never mix. An older version's Q that waits only for that `29` decodes as a leave, so its
  entry for the other dungeons does not stay behind.
- **The queue forms the core:** the matchmaker still forms parties of at most five (one tank, one healer, three DPS),
  as for any dungeon. `Group.formed` then gives the filler the places open of the ten (`raidView`), so the leader fills
  the rest from the Group Finder.
- **Going on to ten:** the panel of a group complete for a dungeon of five shows its leader a "Next: Upper Blackrock
  Spire · 10 players" box when no search runs and a dungeon of ten fits the player's level (`W.nextRaid`). Its Fill to
  ten (`W.goOnToRaid`) ends the run followed (`Run.endFollowing`), ticks that dungeon alone and fills from the Group
  Finder (`Window.startFill`): the usual way from Lower to Upper Blackrock Spire, which share their entrance.
- **A party of five to nine:** full for a dungeon of five, it is offered the dungeons of ten only (`W.raidOnly`,
  `W.raidChoice`: the list stays when one is there to tick). Too big for the queue (`Config.MAX_PREMADE`), its leader's
  Find group skips it (`W.fillsOnly`; so does a smaller party with two tanks or two healers, which the queue's party
  of five cannot hold): `W.collectMembers` takes the party when its roles fit the ten (else "These roles cannot make
  one group of ten ...") and `Window.startFill` fills from the Group Finder.
- **`wow/raid.lua`:** `Raid.layout()` is the layout of the group followed (in a group), else of the queue entry, else
  of the ticked dungeons; for a raid the player leads with neither a group followed nor a queue entry it is ten
  whatever is ticked (such a raid can only be a group of ten, and unticking must not lock the leader out). While
  that is ten, `Party.state()` reads a raid as the player's own group ("leader" or "member", not "raid"), so filling,
  whisper invites and the queue go on in it; never a raid of more than ten or a battleground's (`Raid.fits`). `Raid.makeRoom` turns a full party
  into a raid (`C_PartyInfo.ConvertToRaid`, at most once in 5 s); the filler's `freePlaces` asks for it when the
  party has no place left and the layout has, and waits ("Turning the group into a raid to make room for ten.").
  Only once someone else joined (`GetNumGroupMembers() >= 2`, as the battleground filler): WoW makes a party of one
  with the first invite, and what it does with that one turned into a raid is not measured.
- **The raid's players:** `Party.units()` is party1-4, or in a raid the raid's units but the player's own;
  `Party.members`, `GroupView.members`, role sync, inspecting specs and taking the lead use it. `Party.chatType()`
  sends party messages (chat and addon) to RAID in a raid, where PARTY reaches only the player's subgroup;
  `Comm` takes RAID addon messages like PARTY ones.
- **The healer-or-DPS place:** the leader ticks its roles in its class menu: Healer (the default), DPS or both
  (`PartyCompose.flexPlace`/`flexRoles`/`toggleFlex`, kept as `charDb.composeRaid.flex` "H", "D" or "HD"; the compose
  source's `roleOptions`/`roleSet`/`toggleRole` make them check boxes there, one always stays ticked, and no other
  place on the Dungeons tab has a role to choose). A change keeps only the classes that play a ticked role and
  recomputes the filler's places. With both ticked the filler picks the role that fills the place soonest from who
  is listed now (`settleFlex`): the role with a fitting player beyond what that role's other places need, a healer
  when both have one, else it keeps its pick; only with no invite out, so an invited player's place stays theirs
  ("A DPS is listed sooner than a healer: the healer-or-DPS place asks for a DPS."). `Filler.flex()` is the role the
  place has now for the leader (`PartyCompose.flex`), "H" for anyone else (a listed group's places, a member's
  window); with both ticked the card says "Healer/DPS" and shows both role badges on the portrait's circle, side by
  side around its lowest point (`look.roles`, `card.badge2` in `wow/ui/window/placecard.lua`), in the composer and as
  the group panel's open place ("Healer/DPS wanted"). Players are seated there only when no other place of their
  role is left (`Compose.seat`'s `lastSlot`, also last among equal places for players coming), so the leader and
  the party never sit on it and its menu stays open to change the roles.
- **Listed groups of ten:** WoW's places left for them are a party's or ten of every role (`/fgp ubrs`: 42 listings,
  all solo, one with T1/H1/D2 left, one with T10/H10/D9), so `LfgList` works them out from who is in the group
  (`GroupSize.open` over TANK/HEALER/DAMAGER) and reads up to ten members; a listing for a dungeon of five too
  (Lower and Upper Blackrock Spire) keeps WoW's places left until it has six players; Who is looking counts such a group as having
  room up to ten. The search's server-side role filter is
  left off for it, as it uses those same numbers.
- **Places and wishes:** the leader's ten places (`PartyCompose.roles()`) have their own class wishes
  (`charDb.composeRaid`); `Compose.seat` takes the places' roles. They count for the Group Finder, whispers and the
  window, not on the queue entry (`PartyCompose.wireText` is nil for ten: the queue knows a party's five places only).
  The composer, the status places and the group panel show up to `W.MAX_PLACES` (10) in rows of five
  (`W.placeColumns`, one row per raid group), with the battleground places' compact portraits
  (`DS.size.portraitCompact`) and row gap.
- **Complete at ten:** `GroupView` counts the layout's size for "complete", the status line ("%d/%d") and its
  progress; a run's replacement popup and "sorry, we're full" whispers too. Inside, a run also counts when WoW calls
  the instance a raid (only for a dungeon of ten); which it is for Upper Blackrock Spire is not measured yet
  (`/fgp ubrs` inside says it).

### The design system

- `wow/ui/ds/` holds the design: `tokens.lua` (every colour, space, size and font by name; `DS:Color("gold")`;
  surfaces, edges, corner radii, tint strengths and hover levels by name, so the UI code has no loose colours or
  numbers: `DS:Box(frame, "field", "line", "medium")` is a rounded box, `DS:Hover(frame, "row")` a hover; `DS.states` holds how a choice looks normal and
  selected, painted with `DS:PaintState`),
  `core.lua` (fills, borders, gradients, masks, fonts, each with a plainer fallback when the client lacks it) and
  `components.lua` (window, columns, section headers, buttons, tabs, segmented control, role rows, pills, banners,
  a scroll area). Every listed quest carries WoW's own quest mark (`DS:QuestMark`, `DS:SetQuestMark(texture,
  "get" | "log" | "complete")`: the ! to get, the ? in the log grey, the ? to turn in yellow): a dungeon's quests,
  the group's Quests box, the Quests tab's rows and the quick tracker (its bosses a quest needs show the !).
  The footer's main button (`ui.join`) is `DS:CreateMainButton`: the red primary button (no ledge
  under it); `button:SetQuiet(true)` turns it dark with a thin gold edge for STOP SEARCHING. Its words are in
  capitals (`Locale.upper`, which also raises accented and Cyrillic letters), font style `mainButton`.
  The letters are bundled in `media/fonts/` (SIL OFL, licences beside them): Barlow Semi Condensed SemiBold for
  `display` (titles and headings: the window's name, section titles, the header's tabs), Barlow Semi Condensed Bold
  for `mainButton`, Inter Tight Regular and SemiBold for `body` and `bodyBold` (all other text), Inter Tight Bold
  for `bodyHeavy` (pills and tags, the `tiny` style), Inter Tight Italic for `bodyItalic` (the `note` style: a
  listing's note in Who is looking; Google Fonts' static 400 italic, version 3.004 like the others). Inter Tight's
  weights are static instances of Google Fonts' variable InterTight[wght].ttf (fontTools varLib.instancer, wght 400,
  600 and 700): WoW can't pick a weight from a variable font. Barlow has no Cyrillic letters, so Russian (the client's
  or chosen in the settings) takes Inter Tight SemiBold for `display` and Inter Tight Bold for `mainButton`
  (`DS:FontFile`); Inter Tight has them. Not WoW's `Fonts\FRIZQT__.TTF`: that is the Latin-only Friz (Russian
  clients use `FRIZQT___CYR.TTF`), and in 0.34.0 Russian titles showed as blocks in it. The older helpers (`Widgets.text`, `check`, `button`, `link`, tabs) still name
  WoW's font objects (GameFontNormal, ...) but get `DS:FontLike(template)`: a copy of that object (size, colour,
  shadow) in Inter Tight, SemiBold for the gold GameFontNormal* ones; `Widgets.font(template)` returns it, or WoW's own
  object where the client can't copy one. Tooltips and WoW's menus keep WoW's letter. A new font file needs a
  full game restart, not a /reload. Colours are the design's (`DS.colors`); the faint window picture
  is Forever's loading screen of the Excavation Site (file id 7963777 in the client, `DS.assets.background`), cut
  from its middle to the window's shape (`DS:CoverCrop`, again on every resize). The design's source (`new-design/`) is only a reference and not loaded.
- The main window (`W.build`): header (title, tabs `W.paintTabs`, connection, gear, close), three columns — left
  `W.left` (`wow/ui/window/left.lua`: character, roles, join or lead, playstyle or group size; `W.placeLeft`),
  middle `W.middle` with a scroll area whose content `W.content` is `W.WIDTH` wide (the parts lay out in it with
  `W.place`; `W.fitHeight` sets its height and lines up the footer buttons from the right, the summary right-aligned left of them, and on the Dungeons tab the dungeons as tags with their short names (`ui.footerTags`, `ui.footerDungeons`: five, then "+2") between the summary and the buttons), right `W.right` with Who is looking
  (`QueueWindow.attach` builds it into the column: the title with the last search and Refresh; while joining
  (`ns.SeekStatus.current()` in `wow/seekstatus.lua`, kind "joining": a group's leader asked for your invite,
  `Apply.current`, a proposal led by a party or a leader's invite on its way) a gold banner
  (`DS:CreateStatusBanner`, `DS.statusLooks.gold`), that group's card glowing gold, first in the list, and the
  Groups tab chosen. While finding (only queued; it looks like forming, the dungeon the one with the most of the player's quests), joining
  (alone, the line naming the group asked), joined (in a group someone else leads and fills, `state == "member"`:
  its places with the leader's crown, a line that the leader completes it, the footer "In a group · 3/5 · the leader
  completes it"), forming (the filler, a proposal of solo players, leading) or
  complete (`W.groupPanelKinds()`) the middle shows `wow/ui/window/grouppanel.lua`
  (`W.layoutGroupPanel`) instead of the status, class choices, level limit, actions and dungeon list: title and
  dungeon pill, the state with its time and "x of 5", a line and five
  round portraits (`W.paintPortrait`; kinds member, invite, open, left; a status pill over each; an open
  one "Tank wanted"), the seek status's places enriched with
  distance and quests from `W.placeRows`; then Getting there (entrance detail, at the entrance x of y, Waypoint)
  and Quests (`QuestShare.summary`/`mineFor`/`titleOf`: each quest and its holders' class icons; Share my quests,
  Ask for quests = `QuestShare.askNow`). End run (`ui.endRun`, WoW's button) ends the run: no more replacements,
  the player stays in the group (`Run.endFollowing`); it and a new search (`Run.startOver`) forget the group's agreed
  roles (`RoleSync.forgetAll`). In a questing group (`QuestGroup.isQuesting`; the leader and the members alike) the
  Quests tab shows the same panel
  from `wow/ui/window/questpanel.lua` (`W.layoutQuestPanel`, `W.questGroupPlaces`): "Your group" with the quest as a
  pill in its level colour, Forming (with the time since it formed) / Complete / Done with "x of y" (y: the quest's
  group size, `context.size`), and a place per player: whether they have the quest and how far they are
  (`QuestGroup.reportOf` for members with Forever Groups, else `C_QuestLog.IsUnitOnQuest`, unknown when WoW can't
  see them), and "In zone" / "Far away" (the unit's map, up to its zone, against the quest log's zone header); open
  places up to the size. Under them, while someone lacks the quest, their names and Share quest. The left column
  stays, locked; the footer reads "In a group · 2/3" or "Group complete · 3/3". The composer seats the player by the ticked roles unless Forever Groups follows a
  group (`GroupView.isTracking`): only then the role agreed for the player in it counts. Leading (alone in Lead mode or as party leader) is forming too (`lead`): the places
  seated as the composer's cards (`PartyCompose.seating`), its own line ("You lead this group: …"); everything under the banner hangs from `sections.body`
  (`QueueWindow.moveBody`); then a bar with the
  tanks, healers and DPS looking, Groups and Players tabs (`QueueWindow.showTab`), a Filter button whose menu has a
  submenu per filter, then a card per group (leader with how many more as a badge, the users icon `media/ui/icon-users.tga` and "+1"; "Needs you" at the top right, dungeon, Has, Needs, and the Group Finder note on one line after the note icon `media/ui/icon-note.tga` from `tools/uitextures.py`: `LfgList.noteOf`, shown as WoW gives it since addons can't read it, the card a row taller) or a row per player (with a note a third line under the class line, no icon, the row `NOTE_LINE` taller; the top two lines sit in `row.top`, so they keep their place; the list scrolls by the item up to `sections.most`, the first item from which the rest still fill it) With nothing ticked on the Dungeons or Quests tab (not
  searching, solo or leading), whoever is around, the column shows "It's quiet here" with a line to tick something in place
  of the counts, tabs and lists (`paintQuiet` in `wow/ui/queuewindow.lua`), and for a solo player on Join a Lead a
  group button that sets Lead for that tab (`W.setWantsLead`). In a party (`partyLeads`, any tab) the Groups tab is
  off (`tabs:SetTabEnabled`, dimmed, its count kept, a tooltip why) and Players is shown, and
  `QueueWindow.groupsNeedingMe` is empty: a party leads its own group, asking listed groups is for a player alone.
  The main button says Create group whenever the search builds a group with the player leading (`W.leads`: Lead
  chosen alone, or a party's leader), else Find group.
  (roles, round class icon, name, class and dungeon pills, level, wait)) — and the footer (summary, a hint such as
  how many groups in the selection need you, Find group and the other buttons). The Dungeons tab's list
  (`wow/ui/window/dungeonlist.lua`): title with how many are ticked, All / None, a search box, "For your level ·
  pick one or more", then a rounded card of 58 per dungeon, as the Raids tab's rows: its loading screen
  (`Dungeons.art` cut to the card's width / height, faded to the right, warm while ticked), WoW's tick box, the
  name with its level pill in the difficulty colour and how it suits the player ("Your level", "Nearly your
  level", "Hard", "Too high", "Too low"), "5 quests" (to get and in the log), groups, who looks and a square button
  folding the quests open; ticked, a gold edge. A card folded open grows round its quests. Other dungeons sit
  under a band like the Raids tab's sections, with how many fall outside the player's level. Rounded corners come from `DS:Round`: the fill (straight parts and a quarter disc per corner)
  under a frame's own textures, the 1 px edge (lines and a quarter ring per corner; the lines at least one screen pixel through `PixelUtil`, as a
  line of 1 at a UI scale below 1 vanishes where it falls between pixels) on a frame above its children;
  the corner pieces are `media/ui/corner-*.tga`, written by `python3 tools/uitextures.py`; the icons for settings,
  close and refresh (`media/ui/icon-*.tga`) come from the design. Titles get a
  soft glow (`DS:Glow`: a blurred oval, `media/ui/glow-soft.tga`, added behind them). A chosen role row glows
  softly (`DS:GlowBox`: the row's own rounded shape, blurred, in nine pieces `media/ui/glow-corner.tga` and
  `glow-edge.tga` under it). The header's status says how many are looking
  (`QueueWindow.lookingTotal`). The window keeps WoW's panel layer (MEDIUM); like WoW's own panels it is drawn at scale 1 on
  UIParent, so it follows WoW's UI scale on every screen (as OneForAll and LFG Forever do), times the size the player
  drags it to with the grip in its bottom right corner (its corner follows the cursor; `W.setWindowSize` on release,
  60-140 %), remembered per
  screen resolution (`db.windowSizes["3840x2160"]`). `W.fitScale` makes it smaller only when it doesn't fit and keeps
  its top left corner; `W.snapToPixels` puts that corner on a whole screen pixel after showing, dragging and sizing,
  so its 1-unit lines sit on whole pixels. Measured (`/fgp screen`, UI scale off): 1080p UIParent 1920 x 1080 units
  (1 unit = 1 px), 4K 2133 x 1200 (scale 0.64, WoW's minimum: 1 unit = 1.8 px). All sizes are the design's, in UIParent's units (`DS.size`: window 1400 x 875 (16:10), columns 264 / 752 / 384, header
  56, footer 72, rows 44 / 52, role rows 58, buttons 40 / 28, portraits 92 / 96, pills 18; `DS.space` 2 4 6 8 10 12 16
  20 24, `W.SPACE` is the same table; `DS.radius` 4 6 8 10 12; `DS:CreatePill` is fully round, its corners half its height, `DS:CreateTag` (a listing's
  dungeons, Elite, BETA) has corners of 4; a portrait's
  column is padded 10 6 12). Letter sizes are the design's (`DS.fonts`, `DS.TYPE_STEPS`): 19 the window's name, 16 section titles, 15 card
  titles, 14 names in lists, role rows and the main button, 13 text, tabs, Join / Lead, names under portraits and
  inputs, 12 secondary text, hints and small buttons, 11 labels in capitals, spec names and table heads, 10 pills
  and tags; the tracker has its own (`trackerTitle` 13, `trackerName` 13, `trackerText` 12, `trackerHint` 11,
  `trackerLabel` 10). Named paddings follow the design's list: `W.SECTION_TOP` / `W.SECTION_BOTTOM` (18 / 14) for a
  section header in the middle, the left column's `SECTION_PAD` 18 and character block 20 20 18, a folded-open
  dungeon or quest 2 16 12 46, a group's card 14, a popover 6 with options 0 10 and 34 high (`DS.surfaces.popover`,
  corners `card`), the search box's text 0 10 0 30, the dropdown 38 high padded 0 36 0 12, Join / Lead 32 in a
  track of 38. A button without a width is as wide as its label and the design's padding (`DS:CreateButton`:
  12 either side when small (28 high), 18 for a secondary one, 10 for a text-only one; `button:Fit()` after
  changing its font); a row of buttons that share a card's or the content's width (Getting there, Quests, the
  group's actions) sets their widths itself, inside a card's 16 padding. Every colour comes from `DS.colors` (no numbers in the components); tags and counts have the dark
  `tag` fill (`DS:CreatePill(..., "tag")`, `DS:CreateTag`), the red buttons a `redInner` edge inside their gold rim,
  the close button a `closeEdge` rim, the footer and the right column their own gradients, every member's portrait
  a ring in their class colour. A picture in a box with round corners (a role row's spec art) is cut by
  `DS:CreateRoundedArt`: a middle band, a strip above and below, four corners under WoW's round mask (WoW has no
  rounded-rectangle mask); its dark fade is cut the same way. `DS:Hover(frame, level, radius)` lights a box with
  round corners in their shape (`DS:HoverRound`): buttons, icon buttons, the close button, the dropdown, Join / Lead,
  check boxes and role rows. `DS:FontLike` puts WoW's font
  objects on the nearest step (`DS:TypeStep`; a bigger glyph like the place card's "+" stays) and in the design's
  colours (Highlight → `text` #ece4d4, Disable → `textDim`, Normal → `gold`): no white text. Measured (`/fgp screen`): on 1080p with the UI
  scale off UIParent is 1920 x 1080 units at scale 0.711; a window at a fractional scale (0.7) lost 1-unit lines to
  pixel snapping and drew soft letters. Ticked dungeons and Who is looking's filters are stored once changed.

### Dungeon quests to pick up

- **Data:** `core/dungeonquestdata.lua` is written by `tools/dungeonquests.lua` from the ForeverDungeonJournal addon's
  data (`.lua51/bin/lua tools/dungeonquests.lua "<AddOns>/ForeverDungeonJournal" > core/dungeonquestdata.lua`; run it
  again after a journal update). Only facts: quest id, English name, level and required level, faction, class, races
  left out, the quest giver's name (or the item or object that starts it) and map position (`uiMapID`, x, y), inside
  the dungeon, the chain steps to do first, quests that count it as done (`doneBy`) or make it unavailable (`lostIf`).
  Left out at generation: quests not on Forever, hidden chain steps, repeatable, profession and reputation quests.
  A quest can belong to two dungeons.
- **Who gets what:** `DungeonQuests.toGet(wanted, player)` (`core/dungeonquests.lua`): the player's faction, class
  and race; level at least the required level; not grey (the classic grey levels, `DungeonQuests.greyLevel`); not
  done (`C_QuestLog.IsQuestFlaggedCompleted`, works on Forever, `/fgp questdata` 2026-11-24) nor in the log. Behind a
  chain the first step not done stands in for the quest (with that step's giver and required level); a step in the
  log counts the quest as in the log; a step that is itself a listed quest of the wanted dungeons, or already shown
  for another quest, is not shown again.
- **In the log and done:** `DungeonQuests.list` adds the wanted dungeons' quests in the log ("log", with the chain
  step when only that is) and done ("done"), whatever their level; the row leaves the done ones out.
- **Where:** `wow/questprep.lua` (`QuestPrep.lines`) orders a dungeon's quests to get by the quest giver's zone: the
  player's zone first, then by zone steps from it (`ZoneMap.stepsFrom`, the borders of `wow/zonemap.lua`), inside
  the dungeon and unknown places last; then those in the log. `QuestPrep.summary` counts them for the row. Names come
  from the client (`C_QuestLog.GetTitleForQuestID`, in the client's language) once it has them
  (`RequestLoadQuestByID` the first time, `QUEST_DATA_LOAD_RESULT`), the English name until then. Waypoint sets
  `C_Map.SetUserWaypoint` and the arrow (`Entrances.setWaypointAt`; pin and arrow seen on Forever, 2026-11-24). WoW
  keeps one waypoint at a time.
- **Rows:** `wow/ui/window/dungeonquests.lua`. A dungeon card has a fold button on its right (`cell.fold`,
  shown when there are quests to get or in the log) and the quest count
  (`cell.toGet`); both fold the row open (`W.toggleQuests`, kept in `charDb.openQuests`). Under it a block
  (`cell.questBlock`, a child of the cell, so it hides with it): "Dungeon quests · 5 to get · 2 in your quest log",
  then lines with WoW's quest mark (`DS.assets.questAvailable` !, `questActive` ?, desaturated until complete), the name, "Get from giver · zone" ("Starts from item · zone" for a quest an
  item or object starts, `fromItem`), and a Waypoint button (to get), "In dungeon"
  (starts inside), "In quest log", or a green "Complete" once the quest in the log is done
  (`QuestGroup.progressOf`: `C_QuestLog.IsComplete` or all objectives). When only a chain step is in the log
  (`QuestPrep` line `leadsTo`), the line names that step, the quest the player actually holds, with "- Leads to: The
  Tempest's Weapons (quest)" after it, its giver, and its own progress; a chain's open step after the quest's name ("Leaders of the Fang - Do first: Hamuul Runetotem (quest)") and where to
  get that step on a grey line under it, with the
  button. Every quest takes two lines: its name (with "- Do first: … (quest)" when a step comes first), then where
  to get it or that step with Waypoint or its note. Every quest shows; the block has no scrolling of its own
  (the wheel stays with the list's scroll area). `W.layoutCells` stacks the blocks
  between the rows. The rows, their blocks, Other dungeons and the empty note live in `W.listScroll`
  (`W.listContent`, placed with `W.placeInList`), a scroll area of its own from under "For your level" to the
  middle column's bottom; the title, tools and that label stay in `W.content`, and `W.layoutDungeonList`
  returns the y under them, so the middle column itself only scrolls when what is above the list is too tall. Quest log, level and zone changes refresh it (0.3 s).

### Bosses of a complete group

- **Data:** `core/dungeonbossdata.lua` is written by `tools/dungeonbosses.lua` from the ForeverDungeonJournal addon's
  data (`.lua51/bin/lua tools/dungeonbosses.lua "<AddOns>/ForeverDungeonJournal" > core/dungeonbossdata.lua`; it
  names on stderr the dungeons whose count differs from `core/dungeons.lua`). Only facts: per dungeon the bosses in
  the journal's order, English name, level, `ENCOUNTER_END` ids (the journal's run log), the creature display id
  for the portrait (`display`: the boss's own, else the journal's `STATIC_DISPLAY_IDS` by npc id; 267 of 269),
  its other names (also in
  other languages, for matching a kill by name), and `small` for rare and optional bosses (the journal's flags and
  `Dungeons.isRareBoss`); the Ring of Law is one entry (`fightGroup`). Left out: trash, hidden list entries, the
  children of a group entry (Sunken Temple's altar trolls are one entry). `questBosses`: the quests whose objective
  names a boss. No abilities and no loot (the user's choice, 2026-11-25).
- **Killed:** `Run.bosses(dungeon)` (`wow/run.lua`) gives the list with `killed`: a kill of the run (by encounter
  id, else by name, `DungeonBosses.isKilled`); rare kills are kept apart (`run.rares`) so the boss count stays the
  same. No marking by hand (taken out on the user's wish, 2026-11-25). A kill the list can't place (no encounter
  id there, or a name in the client's language) is logged ("boss kill not in the bosses list of …") to fill in
  the data; bosses without an encounter id are matched by their English name and the journal's other names only.
- **Panel:** `wow/ui/bosspanel.lua` (`ForeverGroupsBossFrame`) lies over the right column. `BossPanel.refresh` (from
  `Window.refresh`) shows it on the Dungeons tab when `SeekStatus` says complete and the dungeon has a list, and
  hides Who is looking (`QueueWindow.setVisible`). Header "Bosses" with "1 of 4 killed" and a bar per boss; a card
  per boss (its portrait: `SetPortraitTextureFromCreatureDisplayID` draws it from `display`, once per model,
  greyed once killed, the number or a green tick small in its corner; the Adventure Guide is empty on Forever,
  `/fgp bossart` 2026-11-25, so no EJ icons; without a model the number in a ring; name struck through once killed, "Killed", "Lvl 16 elite", the player's own
  quests that ask for it as gold pills: `QuestShare.mineFor` and `DungeonBosses.forQuest`); the rare and optional
  ones as small rows under "Rare and optional bosses". It scrolls (BRD). `/fg demo group-complete` shows it
  with the first boss down.

### Test tools

- Tests put fake players in a queue with `Engine:addFake(members, dungeons, spec)`. They are never sent to the
  channel, never become matchmaker, never expire, and are only grouped with you; they accept 1-3 s after a
  proposal. `Engine:setFakeBehavior("decline" | "afk")` makes the first fake in the next proposal decline / stay
  silent; `Engine:clearFakes()` removes them. Who is looking and the popup tag them "fake".
- `/fg queuelist` lists the queue in chat with tags (you, in a proposal).
- `/fg debug` logs every sent/received message and, when it changes, why the matchmaker did or did not form a group.

### Demo

`/fg demo` (`wow/demo.lua`) walks through every screen with fixed example data, for screenshots: choosing alone with
Who is looking open, leading a party with class wishes and a level limit, joining a group that fits and forming a
new group (Who is looking's banner from `world.seek`; `/fg demo joining` and `/fg demo forming` open these two
screens directly, `/fg demo finding` and `group-complete` (also `complete`) the other states (not steps of the tour), without the bar and the darkening so they can be looked at as they are, `Demo.open`), the group-found
popup, in the group as its leader (the group in the middle: places, distances, getting there, dungeon quests; the
bosses on the right; End run and Next dungeon), the Quests tab, leading on it (the quest places, `W.questComposeCards`),
a questing group (its panel on the Quests tab), the Battlegrounds tab, and leading on it (the places per role,
`W.bgComposeCards`). A bar (`FULLSCREEN_DIALOG`) sits on top of the main window, or of the
group popup while the window steps aside, at the window's scale; under it when the window is too close to the top of
the screen, and at the top of the screen when neither shows. It carries an "Example" tag, the screen's number and
title, "Step n of m" and the step's explanation (wrapped; the bar grows with it). It opens with a welcome ("Show me
around" / "Skip", every window darkened). Each screen has `STEPS`: a text and a `target()` that returns the first
and last frame of the part it explains; steps whose part is not on screen are left out, and a test checks that every
screen outlines a part (`Demo.outlined`), so a screen whose parts moved shows up. The part gets a pulsing gold
outline and the main window, Who is looking and the popup are darkened around it (four bands per window, placed
from screen-pixel edges). Next/Previous go through the steps, then to the next screen or back to the last step of
the one before; back from the first step is the welcome, Done on the last ends it. Bar and darkening follow the
window five times a second. In the developer copy only (`Comm.isDevCopy`) the bar has an Overlay check box: off, no
darkening and no outline, and the bar sits at the top of the screen, for screenshots of the screens as they are.
`/fg demo` again or Settings → Display → "Show the demo" end or start it too. The player
is always "Aldric Dawnmere", a level 20 Protection Paladin; the others have made-up names.

- **A new player's introduction** (it replaced the old tour of the window): `ns.db.tourSeen` is false on a fresh
  install (no saved variables at all) and true for players who used Forever Groups before. While false, the window
  opens by itself 5 s into the first login (after a fight, `PLAYER_REGEN_ENABLED`; `db.welcomed`; `Demo.welcome`),
  and every opening (`Window.show`/`toggle`) and the moment the channel connects (`onReady`) try `Demo.maybeStart`,
  which starts it with `auto` 0.3 s later: when it can't start yet (not idle, not connected) it says nothing and the
  next opening tries again. Starting sets `tourSeen` on the real settings before `ns.db` becomes the copy, so a crash
  or `/reload` during it can't bring it back.

- **Only when idle:** connected, not in any queue, no proposal, not filling, asking or finding a battleground, solo,
  not in an instance and not in combat (`isIdle`); otherwise a chat line says so.
- **Nothing runs while it shows:** `wow/events.lua` hands no event to the handlers (`Demo.passes`) except
  `CHAT_MSG_CHANNEL_NOTICE` and `CHAT_MSG_CHANNEL_NOTICE_USER` (the channel's owner, password and bans are kept
  track of meanwhile); combat (`PLAYER_REGEN_DISABLED`), a loading screen (`PLAYER_ENTERING_WORLD`),
  logging out or reloading (`PLAYER_LOGOUT`) and joining a group end the demo first and then go through. The
  one-second tick (`wow/main.lua`) only refreshes the window and the quest progress panel. As a safety net `Comm.send`,
  `Comm.sendNow`, `Comm.sendParty`, `Whispers.send`, `Whispers.sayParty`, `Invites.send`, `Input.run`,
  `QuestShare.shareMine`, `TakeLead.ask`, the Group Finder searches and `LfgList.syncRoles`, Find group, fill and
  the right-click menu of Who is looking do nothing.
- **The screens read demo data:** `ns.selfName`, `ns.charDb` (a fresh table per screen), `ns.db` (a copy of the
  saved settings; the log and errors stay the real ones) and the three engines (real `Engine`s that send nothing)
  are swapped, and the model functions the screens ask (`Party.state/members/inGroup/playerClass/playerLevel`,
  `Spec.current/treeOf/indexOf`, `GroupView.members`, `QuestGroup.current/rows`, `Quests.groupQuests`,
  `QuestShare.summary`, `GroupPlaces.of`, the `LfgList` listings and their search state, ...) are replaced and put
  back when it ends. WoW's own functions are never replaced (that taints Blizzard's code): the window asks
  `Party.playerLevel()`, `Party.inGroup()` and `Party.playerClass()` instead of `UnitLevel("player")`,
  `IsInGroup()` and `UnitClass("player")`. `GroupView.swapContext` puts the demo group in place without saving it.
  The saved variables are never written while it runs.
- **Ending:** `Demo.stop` is safe to call twice and runs every step even if one fails; a screen that fails ends the
  demo with a chat line. It puts everything back, shows or hides the window and Who is looking as they were, and
  asks the channel for everyone's queue entries again (`Comm.resync`, a sync request like a newcomer's), since the
  messages that came in meanwhile were not read.

## Releasing

Releases go to CurseForge, Wago and WoWInterface through the BigWigs packager
(`.github/workflows/release.yml`, `.pkgmeta`):

1. Set the new version in `ForeverGroups.toc` (`## Version: 1.2.3`), rename `## Unreleased` to
   `## 1.2.3 (date)` in both `CHANGELOG.md` and `RELEASES.md`, and commit. `CHANGELOG.md` has every change in
   full; `RELEASES.md` has the short notes for players (New / Improved / Fixed, one or two lines a point, a link to
   the full changelog), and only those go to the sites as the release notes. Also set `WhatsNew.NOTES` in
   `wow/ui/whatsnew.lua`: the version, its date, the versions it tells about (`covers`, this one first), how many
   points their `RELEASES.md` sections have, and up to three new, improved and fixed points in English
   (`tests/whatsnew_spec.lua` fails until they match).
2. Tag it with the same version and a `v` in front, annotated, and push the tag:
   `git tag -a v1.2.3 -m "v1.2.3" && git push origin v1.2.3`.
3. The workflow runs luacheck and busted, checks that the tag matches the .toc
   version, then builds `ForeverGroups/` and uploads it to every site whose id is
   in the .toc (`X-Curse-Project-ID`, `X-Wago-ID`, `X-WoWI-ID`).
4. The project pages' description is not uploaded: when features changed, update
   `OVERVIEW.md` and paste it as the Overview on CurseForge (and the
   description on Wago and WoWInterface) by hand.

The repository needs the secrets `CF_API_KEY`, `WAGO_API_TOKEN` and
`WOWI_API_TOKEN` (Settings → Secrets and variables → Actions), and workflow
permissions set to "Read and write". `python3 scripts/package.py` still builds
the same zip locally in `dist/`.
