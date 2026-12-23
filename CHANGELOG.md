# Changelog

## 0.39.0 (2026-12-24)

- Added: "Nearby only" on the Dungeons tab while you lead, on the Limit levels line, right of the levels after a
  thin line (also on the party's title line while composing; `paintNear` in `wow/ui/window/levels.lua`,
  `charDb.nearOnly`, off by default; it counts as the level limit does, only for a search started as the builder). On, a
  player listed in WoW's Group Finder is invited only from the dungeon's zone or a zone bordering it
  (`Filler.tooFar`, `NEAR_STEPS` in `wow/filler.lua`): nobody further away, on another continent or whose zone WoW
  doesn't show, and the 15 s a zone after which a player further away is invited anyway (`Zones.STEP_WAIT`) no longer
  opens further zones. No limit while the dungeon's place on the map is not known. The log counts them as a reason
  of their own (`Fill.reason` "far", "Nearby only"), Who is looking shows "Too far" on their row with the reason in the tooltip
  (`Filler.tooFarListed`), and the open places don't say "inviting in". Whisperers and applicants are still invited
  (their zone isn't known), and the queue's matchmaker is unchanged.
- Fixed: a tank (a paladin tanking without the Protection spec) could become a DPS in Forever Groups once a DPS left
  the group, and the leader's Forever Groups then set them to DPS and invited tanks. WoW on Forever shows a member's
  spec role, not the role set, so a role WoW did not confirm (its report lost, or not sent again after the leader's
  /reload) looked untaken; after three tries the shown role was taken over as soon as the group had room for it,
  which the leaver made. A member's role is now never taken over: they keep the role they were taken for and the
  tries start again after 15 s (`RoleSync.apply`, `wow/rolesync.lua`). Only the leader changing it in WoW's party
  frames changes it. The player's own role is still taken over when they ticked it and the group has room.

## 0.38.3 (2026-12-16)

- Fixed: a Group Finder note on a group's card or a player's row in Who is looking went away at the next automatic
  refresh. WoW draws a note only while its listing is in WoW's latest search results, and the refresh's next search
  (the other dungeons, zones, raids) replaces those. Each listing's note now has a font string of its own
  (`noteHolder`, `placeNote` in `wow/ui/queuewindow.lua`, kept by leader and listing id: the leader's chat post or
  a later listing never shows it), set only while the note can be read (`LfgList.isCurrent`), and kept through
  later searches while that listing is in the list. Should WoW draw a kept note as "Unknown" after all (measured on
  the note's own frame, as the window has a scale of its own), it goes, as before. The tooltip still shows the note only from the latest results.

## 0.38.2 (2026-12-14)

- Removed: the waypoint to the entrance set by itself when the group is complete (`announce` in
  `wow/groupview.lua`); Waypoint to entrance still sets it. An entrance not known yet is still asked for then.
- Removed: sharing the entrance in party chat: Run progress's "New players start outside. Share the entrance…" with
  Share entrance waypoint, the quick tracker's Waypoint (`Entrances.shareWithParty` is gone). Waypoint to entrance
  only sets your own waypoint.
- Changed: a solo player looks for a group to join for 1 minute with every role (`JOIN_WINDOW`); the 2 minutes for
  DPS (`JOIN_WINDOW_DPS`) are gone. Groups listed in that minute are still asked.

## 0.38.1 (2026-12-11)

- Added: Who is looking shows who declined your invite this fill (a red "Declined" pill, the row faded) or let it run
  out or answered away (grey "No answer"), with when and whether they are invited again in the tooltip
  (`Filler.turnedDown()`). The pill goes once they are invited again; a new group starts without them.
- Fixed: The Stockade had no Group Finder activity (measured on a Horde character, who isn't offered it), so for the
  Alliance it showed "?" as its levels and was never searched in or listed on WoW's Group Finder. Its activity is
  now found in game by its instance map (`instance = 34` in `core/dungeons.lua`, `Dungeons.setActivity`), at login
  and before a search. The test world can offer dungeon activities (`world.dungeonActivities`).
- Fixed: inside Stratholme Forever Groups could look for a replacement for Living while the group was for Undead.
  Both wings share one instance name, so a run there started as a guess (the first wing) and the replacement search
  took the run's dungeon before the followed group's. The followed group's dungeon now settles the run's wing (at
  zoning in, a roster change and before queueing), so does a boss only one wing has, and a replacement is always for
  the followed group's dungeon; a group not followed whose wing is still a guess gets no replacement search
  (`settleWing`, `wingOfKill`, `queueGroup` in `wow/run.lua`).
- Fixed: a player who left the group could be invited again for the same run. Only the one who left the full group
  was kept out, and only of the Group Finder: a second leaver was invited again from it, and a leaver with Forever
  Groups who queued again was grouped with the party by the queue. Everyone who left is now kept out of every way of
  inviting until a new search, End run or a new group (`charDb.departed`, `Run.departed`, `Filler.keepOut`); the
  leader's queue entry carries them as a new last field, avoid (`v2|Q|…|<zone>|<avoid>`), which the matchmaker
  honours (`Matchmaker.avoids`), and a proposal from an older matchmaker that ignores it is answered with a conflict.
  Invite back still works.

## 0.38.0 (2026-12-10)

- Added: a group's card and a player's row in Who is looking show their Group Finder note on one line (on a card after a
  note icon, `media/ui/icon-note.tga`, new in `tools/uitextures.py`; on a row without one); the whole note stays in the tooltip, in Inter Tight
  Italic 11 (new `media/fonts/InterTight-Italic.ttf`, font style `note`). A player row
  with a note gets a third line, so rows differ in height: the list now scrolls as far as the last rows still fill
  it (`sections.most`, was a fixed number of rows). Only shown: the
  note can't be read by addons, so matching and invites are unchanged.
- Changed: "Needs you" on a group's card in Who is looking moved from the footer to the top right, beside the
  leader; the leader's zone in the footer gets that room.
- Added: posts in WoW's LookingForGroup chat channel as a third source (`wow/lfgchat.lua`). A player not in that
  channel is joined to it, out of every chat tab, unless they left it themselves; setting "Read WoW's
  LookingForGroup channel" (on by default) off leaves it again. The addon never posts in it. Groups looking for players ("LFM", "need tank",
  "lf tank DM East") and players looking for a group ("LFG"), for dungeons, raids and quests (Questie's quest links),
  show in Who is looking with a chat icon and the post in the tooltip, for 5 minutes after the last post. When
  joining, a group whose post wants your role is asked like a Group Finder group (dungeons, raids, quests); a player
  who posted is never invited by itself. Guild recruiting and posts about a later day or hour are left out. Built
  on the posts of `/fgp lfgchat` (new probe command), 2026-12-09.
- Added: Who is looking on the Dungeons tab shows how far each player is from the closest ticked dungeon they look
  for: a coloured location pin and the number of zones or "far" on the row (the green pin alone in the dungeon's zone), the zone's name in the tooltip, and the
  leader's zone in a group card's footer. From the Group Finder's `areaName` and the queue's zone, through
  `ZoneMap` (new `ZoneMap.zoneName`); nothing shows for a zone not known.
- Changed: the raids' Group Finder activities are fixed now that the raids are open (`/fgp raids`, 2026-12-10:
  category 114 Raids, 838 Onyxia's Lair, 1987 Hyjal Summit, 1988 The Barrow Deeps) instead of guessed from every
  category by name or size (`Raids.match` removed). The test world lists them under the same ids.
- Changed: joining, Forever Groups tries longer to join a listed group before building its own
  (`wow/lfgapply.lua`). A solo player now looks for a group to join for 2 minutes as DPS and 1 minute with a tank or
  healer role ticked (`JOIN_WINDOW_DPS`, `JOIN_WINDOW`; was 60 s for everyone), also when no group fits at first:
  groups listed in that time are asked too, where before a player with no group to ask built at once
  (`Config.WAIT_FOR_NEW_GROUPS`; the test world turns it off unless a test passes `waitForGroups`). Building is only
  chosen over asking a group when it fills more tank and healer places (`Fill.clearlyBetter`); before, building
  also won on open DPS places, the walk or the levels (`Fill.better`). A leader who did not answer is asked again
  after 5 minutes instead of 15; one who said no still waits 15 (`charDb.refusedLeaders`, `Apply.rememberRefusal`,
  also for quests, battlegrounds and raids). The log says "No group to join within N s" when it builds without
  having asked anyone.
- Added: item levels of party and raid members (`wow/itemlevel.lua`). A member with Forever Groups tells theirs over
  the party addon channel (`v1|IL|<level>`, from `GetAverageItemLevel`'s worn items); any other's is read when
  `wow/inspectspec.lua` inspects them (`C_PaperDollInfo.GetInspectItemLevel`, measured with `/fgp inspect` on
  2026-12-10), which now also inspects a member whose item level is not known yet. The group panel's portraits show
  it in a pill in the top right corner ("ilvl 31"), where the member is (the status) moving to the top left; the Raids
  tab's raid groups show it per member ("–" while not known), per group and for the raid ("Average ilvl 59 · 37 of
  40 known"). The raid planner (leading) shows who is in the party or raid on the spot they are seated on
  (`RaidCompose.seating`), with their class, name and item level, and how many are in the group with their average. Hovering a portrait or a raid member shows their item level, or that it is not known yet. Probe:
  `/fgp inspect` also reads item levels.

## 0.37.0 (2026-12-08)

- Added: Onyxia's attunement shows how far you are within each step: "2/7" after each step's name, and under the
  step you're on its quests one by one, those turned in ticked and struck through and the next one in gold ("You are
  here" on that step). All quests of the chain have their English name until WoW gives the player's own.
- Changed: Battlegrounds is out of beta (no badge or beta tooltip on its tab); the Raids tab now carries the
  orange "Beta" badge instead of the green "New" one.
- Fixed: after a quick switch between tabs, Who is looking on the Dungeons tab could stay empty with "0:00 ago" until Refresh. A search sent while another is unanswered ends that one, and WoW answers the ended one at once with nothing (debug log 2026-12-08); that empty answer was taken for the new search's, which emptied the searched dungeons' listings, and the real answer that followed was only merged in, without new leaders. An empty answer within 0.15 s of a search sent while another was out is now the ended searches' (ours go again on the next input) and the new search waits for its own (`LfgList.refresh`, `ENDED_ANSWER`). The test world answers such a search the same way; two tests that had both searches answered were changed to it.
- Changed: the questing queue no longer invites players listed alone in a quest's zone of WoW's Group Finder, joining
  or leading: someone listed for a zone may be doing any quest there, and an addon cannot read a listing's note
  (`/fgp noteread`: the note stays a protected `|K…|k` string, also in a font string, edit box, tooltip or message
  frame of the addon's own). Forever Groups players on the same quest are still matched, the group is listed in the
  zone, and who applies to that listing or whispers about it is invited. Joining, the leaders of groups in the zone
  are still asked (they decide). The invite log says "their place is open again" when an invite runs out.
- Added: on the Quests tab the note is required: Find group / Create group stay off, with a warning under the note
  (the quest's title in gold), until it names the quest (`Quests.noteNames`: the title or one telling word
  of it), as Group Finder players only see your zone.
- Changed: the Quests tab takes one quest at a time (`charDb.questChosen`, by quest id; a round choice instead of a
  tick box, no All / None). Nothing is chosen at first. The listing, the required note and the matching are about that
  one quest; before, every group quest in the log was ticked and the listing named only the first. The composer says
  "Your quest suggests N players"; an attunement step with elite quests chooses its first. Choosing a quest under
  "Not in your quest log" no longer moves it to the top; a chosen one the list would cut off takes the last place.
  Each quest is a card like a dungeon's: a gold edge when chosen, lit under the mouse, and the button that folds its
  objectives open on the right of the row. The cards are laid out as a dungeon's (title on the first line; level,
  zone and progress under it; group size, groups and who looks to the right) and the column titles are gone, a band
  says "Your quest log · pick one". "Not in your quest log" is a band like "Other dungeons" with how many, folded in
  at first (also with no group quests in the log) until the player opens it.
- Added: probe `/fgp noteread`. Fixed in the probe: `/fgp notebox seen` and `/fgp questlist seen` read the result
  count instead of the results.
- In the raid, the Raids tab shows it as the design draws it: in the left column the raid's picture, how long it runs
  and its bosses (down with the time, the next one marked); in the middle "Your raid" with its raid groups and the
  next pull; Ready check and Leave raid in the footer. The right column holds the loot in four tabs. With rules other
  than Need / Greed the leader becomes master looter. Now rolling: the items of an open boss loot, each to roll for;
  a roll is said in raid chat (main spec /roll, off spec /roll 99, who reserved it) and shown to players with Forever
  Groups with Roll and Off spec buttons; after 20 s the winner by the rules (soft reserve, main spec first, fewer
  items won first, then the highest roll), why when the highest roll did not win, and Give to (master loot) or Roll
  again. Loot log: every rare or epic item anyone got, from which boss, how and the roll. Reserves: players with
  Forever Groups reserve up to the leader's count from WoW's menu (Upper Blackrock Spire's and Onyxia's drops known,
  the new raids' learned as they drop), locked once the first boss is down (also for a player who joins later, from
  the leader's rules); every reserved item with who reserved it and what became of it. Items won:
  how many each player got, fewest first. Works for Upper Blackrock Spire at once.

- Fixed: a questing group's cards in the middle were a tenth of the width instead of a fifth (the group panel
  has ten cards since Upper Blackrock Spire's group of ten), cutting off names, "In zone" and the quest notes.
  They are laid out five to a row again, as in a dungeon group.
- Fixed: leading a raid of 20 or 40 froze the game for seconds to over a minute once more players were listed than
  the plan had room for: checking whether a listed player fits a free place tried every way to seat the players
  picked before them over the role places and the open ones. It now drops a choice that leads nowhere at once
  (augmenting paths), with the same places as before.
- Fixed: Find group for a raid took a dungeon group the player was filling as its leader (the party of one from
  the first invite), or the party of a dungeon group they had just said Yes to, for a raid joined: it said "You
  joined a … raid", stopped filling and left the dungeon queue. Only a group someone else leads counts now.
- Fixed: once a raid the player led was full, its players were moved to their raid group without the roles they
  were invited with, so a druid tank and a druid healer could swap groups.
- Fixed: moving a raid's players to their raid group read their names from WoW's raid roster; they are now read as
  the rest of Forever Groups reads names (the raid unit's full name), so a roster giving the first name only still
  works.
- Fixed: building a raid or a battleground premade, a listed player whose invite WoW refused (the party full, as
  an invite WoW stays silent about holds its place up to two minutes) got the invite whisper again every second.
  Each player gets it once.
- Fixed: a raid joined whose party broke up before it became a raid, or a raid being built when another group
  formed, was remembered for six hours: a raid group the player led later (outside a raid) was taken for it, with
  master loot set and the window on the in-raid screen. It is forgotten 10 s after the player is in no group, and
  when another group forms while building one.
- Fixed: a relog in the raid could end it (bosses down, loot log, reserves gone) when WoW knew the group only a
  moment after the login. The raid ends after 10 s in no group.
- Fixed: the leader's own loot choice in WoW (another master looter, group loot) was undone by Forever Groups
  twice, 30 s apart. Once master loot is on, it stays the leader's call. A master looter who is not the leader
  now reaches the raid: players with Forever Groups see the roll, and the winner is said in raid chat.
- Fixed: boss kills in a raid were matched by English name only, so on German, Spanish or Russian clients no boss
  was marked down and the next pull stayed on the first. Upper Blackrock Spire's are now matched by encounter id,
  and Onyxia's Lair takes any kill (one boss). Barrow Deeps and Hyjal Summit still need their ids measured.
- Fixed: an item reserved by someone who left the raid could be won by nobody (soft reserve): only reserves of
  players in the raid count.
- Fixed: a raid starting at once (everyone asking for the rules) made the leader send the rules once per player,
  and every reserver their reserves; past 20 messages each member ignored the leader for five minutes, rolls
  included. Answers now go out at most once per 10 s.
- Fixed: right after a /reload the Raids tab could fail with a Lua error while a roll for an item the player
  reserved was shown, until Forever Groups knew the player's name again.
- Fixed: a quest chosen after opening the Quests tab (which searched the zones of the player's level, as nothing
  was chosen yet) had its own zone searched only 20 s later: Who is looking stayed empty for it and Find group
  asked no group there. Choosing a quest now searches its zone (when WoW leaves room for a search), and so does the
  next key press while queued, as soon as the zone results don't cover the chosen quest's zone.
- Fixed: the required quest note ignored case only for A-Z (a Russian "хоггер" did not name "Хоггер"), and a
  two-letter Russian word such as "на" counted as naming any quest with it.

- The footer's summary sits right next to the buttons, and shows the dungeons as tags with their short names
  (RFC, DM) instead of "2 dungeons": five, then "+2".
- A party member with Forever Groups who was in the party before its leader started filling it now follows the
  leader's group: it shows "Your group" with the dungeon, the entrance and its quests, and tells the party where it
  is, so the leader sees "inside" or the distance instead of "Unknown". The member takes the dungeon from the place
  reports the leader already sends, and lets it go 75 s after the leader stops naming it. A boss fight, in which
  nobody can send them, does not count toward those 75 s, and the leader's report goes out again right after it.
- Fixed: a member far from a dungeon whose entrance is known (another continent) never told the party where it was,
  so it showed as "Unknown": the "far" report was never sent.
- Fixed: the Quests tab's group panel showed a member without Forever Groups whom WoW sees without the quest as not
  known, not as lacking it, so "lacks the quest" and Share quest left them out.
- Fixed: a group that went into the dungeon before it was full showed its open spot as "Left the group" and the
  header "Finding replacements" while filling it, though nobody had left. It says "1 open" and the open spot has no
  pill.
- Whisper invites: a whisper the addon leaves unanswered now says why in the debug log (no group being filled,
  told already, not about joining, names no role), so a whisperer who got no answer can be traced.
- Filling a group: a tank or healer of a class the group already has in that role, or twice, now waits 1 minute
  for another class instead of 5. A group with two priests as DPS waited 5 minutes before inviting the only healer
  listed, a priest, who had left by then. DPS still wait 5 minutes. After that minute a listed tank or healer of
  another class still goes first.
- Fixed: leading on the Raids tab, a raid's row and its section said "—" and "No groups yet" while groups were
  listed for it: they counted only groups with room for you. Leading, they count every listed group with room.
- The Raids tab folds the chosen raid's row open, as the Dungeons tab does a dungeon's quests: its bosses, entrance,
  attunement and, when you lead, the plan and loot rules sit inside the row on the raid's picture, no longer in boxes
  under the list. A button at the row's right folds it shut or open again; choosing a raid opens it at once. While you still need a
  raid's attunement (Onyxia), its row shows only that, joining or leading.
- The Dungeons tab looks like the Raids tab: a card per dungeon with its picture, the name with its level range and
  how it suits you (Your level, Hard, Too high), "5 quests", the groups and who looks, and a button at the right
  that folds its quests open. "For your level · pick one or more" replaces the column titles, and Other dungeons
  sit under a band with how many fall outside your level.
- New Raids tab (beta) for Forever's raids opening on 9 December: Barrow Deeps (10), Hyjal Summit (20) and Onyxia's
  Lair (40). A card per raid with its size, bosses, this week's lockout, the groups with room for you and who looks
  per role, and "Attunement needed" while Onyxia's quest is not done; the chosen raid's bosses and, for Onyxia, a
  Waypoint to the entrance. Find group joins a raid: you are listed in WoW's Group Finder for it, the leaders of
  listed groups with room for your role are asked to invite you (the fullest first), and an invite from one of them
  or from a raid listed for it is accepted. Who is looking shows the players and groups listed for the raid. The
  raids are found in the Group Finder by themselves once WoW lists them; until then a raid you pick says under
  the list that it opens on 9 December.
- The Raids tab lists the raids by size (10, 20, 40 players) in sections that fold open one at a time, a row per
  raid instead of the cards; a folded section names its raids and how many groups look.
- Upper Blackrock Spire moved from the Dungeons tab to the Raids tab, and works there at once (WoW's Group Finder
  lists it already): join or lead it like the other raids. Fill to ten after a party's run now opens the Raids tab
  for it, and Onyxia's attunement steps in it find a group there. `/fg join` no longer takes it. Its row shows no
  lockout, as it had none in Classic, unless WoW reports one. The demo lost its Upper Blackrock Spire screen (11
  screens now).
- Leading a raid on the Raids tab (Lead, or as your party's or raid's leader): "Your raid" shows the raid's groups of
  five spots. Any class shows the typical layout for 10, 20 or 40 players: each spot takes any class of its role,
  the layout's class first. Choose classes gives each spot the dropdown of a dungeon place: its role and one or more
  classes (with one, its spec follows from the role), or any class of the role; × leaves it open for anyone; Start
  from typical and Clear all. Players who join are moved to
  the raid group of their spot, also once the raid is full. Create group lists your group in WoW's Group
  Finder for the raid and invites players listed there for it who fit a free spot, turns the party into a raid past
  five and fills it up to the raid's size; applicants who fit are invited too, while the party has room. A first
  invite turned down no longer stops building the raid (WoW's party of one from that invite broke up). The loot rules show as designed, with WoW's
  own tick boxes and a 1 / 2 choice for Soft reserve; what the leader ticks is kept per character and is what the
  raid's loot follows.
- Barrow Deeps on the Raids tab: its key, the Brooch of the Wardens with WoW's own icon (what it opens and whether
  you have it), the raid group it usually takes (2 tanks, 3 healers, 5 DPS) and its three entrances. Its first boss
  is Chillhowl, as the client now names it.
- Onyxia's Lair on the Raids tab, while you still need the attunement: the quest chain to the Drakefire Amulet for
  your faction (Alliance or Horde, from your character), where it starts with a Waypoint to the quest giver, each
  step with what to do and where (zones and dungeons), the step you are on and the ones done from your quest log.
  A step with a dungeon has Queue up and one with elite quests Find group, with how many players look for it (the
  Raids tab searches the Group Finder for those dungeons and quests too): a
  click ticks only that dungeon on the Dungeons tab, or only those quests on the Quests tab, and finds a group there
  at once (while that tab already searches it only opens it). An elite step is marked Elite; its Find group only
  opens the Quests tab while none of its quests is in your quest log or near your level. Once you are attuned, it shows the boss again. Also its typical raid (3 tanks, 10 healers, 27 DPS) and its entrance.
- The raid cards show the raid's picture behind them: the game's loading screen for Hyjal Summit and Onyxia's Lair,
  OneForAll's picture for Barrow Deeps (the game has none).
- Fixed: a click in the window (a raid, a dungeon, a tab) was sometimes lost and needed a second one: the window,
  redrawn every second and with each Group Finder result, hid and showed its parts while the mouse button was down.
  It is no longer redrawn while a mouse button is held, unless that button turns the camera.
- Fixed: Upper Blackrock Spire's groups and players on the Raids tab took 15-20 s to show after a /reload: a tab
  click sent a second search that threw the first one's answer away, and searches for the other dungeons of your
  level used up WoW's room for searches. The Raids tab now searches only the dungeons it needs, once.
- The thin edges of the window's boxes are at least one screen pixel thick, so with WoW's UI scale below 1 no edge
  (like the top of the chosen raid's row) disappears any more.
- The window's background picture now comes from the game itself (the same loading screen), not from the addon:
  the addon is 1.7 MB smaller.
- Raids tab: starting to look for or lead a raid while in another queue says you left that queue to look for a
  raid, no longer that a raid group formed; that line and "Building your … raid." are translated. A raid group
  whose places per role WoW doesn't give counts as having room for any role (it showed no room for DPS). The
  answer of a raid's leader you asked from Who is looking is no longer taken as someone asking to join the dungeon
  group you fill. The tab's tooltip says you can lead too, and its "New" is in capitals in Russian as well.
- Probe: `/fgp loadscreens` shows loading screens by file id, to find Barrow Deeps' picture.
- Probe: `/fgp raids` lists the raids in the Group Finder; `/fgp raidapi` what a raid leader's addon may do.
- A note for your group's listing in the left column (Dungeons, Quests and Raids tabs), under Join / Lead and the
  playstyle, with a letter count. Addons can't write a listing's note, so this is WoW's own note box, moved into the
  Forever Groups window: what you type there goes on the listing Forever Groups makes for you, and others see it in
  WoW's Group Finder. It is locked like the other choices while searching, and goes back to WoW's Create Listing
  tab whenever you open that.
- Probe: `/fgp notebox` checks whether a note typed in WoW's own Group Finder box goes along on a listing an
  addon makes (check, try, update, embed, remove).
- Probe: `/fgp notefill` tries two untested ways to get text into WoW's note box: its own history (Up arrow) and
  registering an edit box of our own as the note box (check, history, watch, swap). Neither works: the swapped box
  is not read, and the history made the client hang.
- Probe: `/fgp questlist` checks whether a listing can carry a quest (`questID`) that other players' addons can
  read (check, try, seen, remove).
- Fixed: a Group Finder listing's note in a group's or player's tooltip could show as "Unknown". WoW only shows
  the note from its current search results; a listing kept from an older search now shows no note instead.
- Fixed: a player who signed up as DPS with a tank spec (a Protection paladin) got their role set to DPS again every
  few seconds for the whole run. WoW on Forever shows a member set to DPS with their spec's role (the tank icon) while
  it reports the DPS role as taken, so Forever Groups saw "tank" and kept setting it. A role WoW reports as taken
  from Forever Groups' own set now counts, and is set once; the tank icon in WoW's party frames stays, as WoW draws it.

## 0.36.2 (2026-12-03)

- The player who owns the Forever Groups channel no longer sets its password again every 10 seconds when WoW names
  them by their first name only in the "password changed" notice.
- Roles are set once your fight is over, not during it. WoW blocks addons from setting roles while you are in combat
  (measured: a blocked action, the role unchanged; by hand it still works). A healer invited while you were fighting
  stayed DPS, Forever Groups took that over after a few seconds and the group had four DPS; each try was also a
  blocked action in BugSack. Now the roles keep the places they were invited for and are set the moment the fight
  (or a boss encounter, Mythic+ run or PvP match) ends. Whether a member fights no longer matters. Meanwhile the
  window shows each player in the role they were invited for, not the one WoW still shows.
- A role WoW gives that the group has no room for (a fourth DPS, a second tank) is never taken over: Forever Groups
  keeps the role the player was invited for and tries again every 15 seconds.
- A player listed in WoW's Group Finder as tank only or healer only is no longer invited as DPS. WoW reports nearly
  every listed player as DPS besides the roles they ticked, and Forever Groups counted that as a role too.
- Forever Groups now works through WoW's Group Finder also while WoW refuses its channel (banned, a wrong password,
  no answer at all). Before, only a server move did that: otherwise Find group did nothing at all, although the
  warning said the Group Finder still worked.
- A group proposal no longer falls apart for its matchmaker when a newcomer logs in during a boss fight: the copy
  sent again for the newcomer expired, and the matchmaker called off the proposal everyone else still had open.
- A player told "I'll invite you as soon as it frees up" now gets the place when it frees, not a listed player.
- Looking for several dungeons: a player invited after whispering is told the dungeon the group then goes to. Before,
  they could be told Wailing Caverns while the group went to The Deadmines.
- With "Invite players listed in WoW's Group Finder" off, Forever Groups keeps asking listed groups to invite you
  after the first minute; before it stopped for good. With the message that asks a leader turned off, it builds your
  group at once.
- A player waiting for a place is never invited for a role their class can't play (a Mage who said "or heal").
- A player WoW refused an invite for ("Your party is full") no longer hears "Inviting you now" a second time.
- The log names the role of a player who applied to your group in your language.
- Battlegrounds: a premade no longer stops at 4 players while a solo Forever Groups player waits for the battleground
  whom none of your free places takes (a healer for an all-DPS premade).
- Battlegrounds: after a /reload Forever Groups goes on filling your premade from the Group Finder.
- Battlegrounds: a premade with places 11 to 15 open no longer makes the game stutter for seconds while a listed
  player fits none of the places.
- Upper Blackrock Spire: Reset on your ten places clears their class choices. Before, it did nothing.
- German, Spanish and Russian clients: Forever Groups now recognises the dungeon you are in, so bosses, the entrance
  and the group's progress are followed there too.
- A member of a questing group sees the group on the Quests tab, as the leader does, instead of "Your party leader
  looks for questing groups".
- Request to join on a questing group: the leader's invite is accepted by itself also when you are not queued.
- A /reload while an invite for your questing group is out no longer ends the search when that player joins.
- Closing the quick tracker in one questing group no longer hides it for every later questing group.
- A quest you ticked under "Not in your quest log" stays ticked when others queue it for another group size.
- The welcome for a questing group is no longer said in party chat again after a /reload.
- More messages are translated: why a search could not start, the battleground search's messages and `/fg join`'s
  errors.

## 0.36.1 (2026-12-03)

- A member invited while fighting keeps the role they were invited for. WoW takes no role for a player in combat, so
  Forever Groups waits until they are out of it (up to a minute) instead of giving up after three tries within a few
  seconds. Before, a priest invited as DPS while fighting became the healer, the filler invited another DPS, and the
  healer still invited held the last place: a tank who whispered had to wait a minute for that invite to run out.

## 0.36.0 (2026-12-02)

- Quick tracker: a quest that only leads to one of the group dungeon's quests (Raptor Horns before Smart Drinks in
  Wailing Caverns) is no longer listed; it can't be done inside. The dungeon list still shows it, before you queue.
- The log says more when WoW doesn't take a role Forever Groups sets for a member (a tank invited as Tank stayed
  DPS): per try whether they were in combat, online, in sight and in range, which roles WoW allows them, and any
  message WoW gave right after. WoW itself never says why, so this should show the cause next time.
- Ticking or unticking a dungeon searches the Group Finder at once. Before, a dungeon searched in the last few
  seconds (or ever, for ticking) waited for your next click or key press, and its listings could have expired:
  Who is looking stayed empty for up to ten seconds. With nothing ticked, or while queued or filling, it doesn't
  search, so the next tick has the server's room.
- The quick tracker is a little smaller (85 %), so it is less in the way while you play.
- A complete group now says "Your group is complete" instead of "Everyone is in", which read as if everyone was
  already inside the dungeon. The quick tracker no longer lists the players without Forever Groups under its quests.
- The quick tracker's quests start folded in each time it appears for a new run, group or search; unfold them and
  they stay open until the next.
- Filling from the Group Finder: a player further from the dungeon now waits for someone closer counted from when
  your search started, not from when they listed. A tank 10 zones away who listed after you had searched four
  minutes waited another 2:15; now they are invited at once. The log names the far player who waits least, with
  their zone and seconds left. The queue's own matchmaking is unchanged.
- Who is looking: a group listed for several dungeons is named by the one you are looking for. A group listed for
  City of Dalaran and Shadowfang Keep showed "City of Dalaran" while you had only Shadowfang Keep ticked.

## 0.35.2 (2026-12-01)

- Closing the quick tracker with its cross now hides it for this dungeon run only: in your next run (or your next
  group or search) it's back by itself. Before, it stayed away for good until `/fg progress`, also if you closed it
  in an older version.
- Battlegrounds: Forever Groups no longer tries to join its channel inside a battleground or arena, where WoW blocks
  it (BugSack showed `ADDON_ACTION_BLOCKED` for `JoinTemporaryChannel`, several times per battleground). It waits
  until you are out and joins then; meanwhile the connection status says "Paused" and why.

## 0.35.1 (2026-11-30)

- Controller players: with WoW's Gamepad UI on, closing one of Forever Groups' dropdowns (playstyle, class
  places, Filter, the right-click menu on a player) blocked the controller's interact button until a /reload
  ("ForeverGroups tried to call SetPreferredGamepadInteractTarget()"). WoW's own menus opened by an addon do that,
  so while the Gamepad UI is on these dropdowns open a list of Forever Groups' own with the same choices.

- Bug reports stay readable: while Forever Groups waits a few minutes for a class your group doesn't have yet, it
  no longer writes the same "Nobody listed for: Tank" line to the log every second.

## 0.35.0 (2026-11-30)

- What's new: after an update, Forever Groups shows the version's top changes once, a few seconds after you log
  in (not in a fight), with the address of the full changelog on CurseForge to copy. `/fg changelog` opens it again.
  New players don't get it; they get the demo.

- The "Group found" popup has the new look: the dungeon's picture with a "Group found" pill, its levels and your
  role on it, a round portrait per player with their role, name in their class colour, spec and class, and their
  answer in a circle; your own row says "You". Under them who accepted, a segment per player and the time left.

- Russian: titles, tabs and the main button showed blocks instead of letters on a Russian client. They are in
  Inter Tight now, which has Cyrillic letters.

- The demo (`/fg demo`) shows what is new: leading a group of ten for Upper Blackrock Spire, the bosses and Next
  dungeon in your group, leading a questing group and leading a battleground group, each with its places. The
  questing group's screen explains its group on the Quests tab again (it pointed to a panel that no longer
  showed), and a dungeon row's ! says it lists the quests you can still pick up.

## 0.34.0 (2026-11-30)

- A player from WoW's Group Finder who declined your invite, or did not answer it, and then whispers you a
  refusal ("no thanks, sorry") is no longer invited again. A whisper like "didnt get inv" still gets them one
  more invite, and so does an apology or a question ("sorry was afk", "are you full?").
- A group listed for both Lower and Upper Blackrock Spire with five or fewer players is read as a group of five,
  with WoW's own open places. Before, it counted as a group of ten, so a player looking for Lower Blackrock Spire
  could start a group of their own instead of joining one that needed them, or be offered for a role the group
  already had.
- Looking for a dungeon group and a battleground group at the same time: once a player one of them invited joins,
  the other stops. Before, Forever Groups kept inviting dungeon players into the battleground group, or the other
  way round.
- Upper Blackrock Spire: while Forever Groups invites a second tank (or more healers) from WoW's Group Finder for
  your group of ten, you leave the queue for the moment, as when the invites take every place. Before, the queue
  went on as if nobody was invited and could add a third tank or put you in another player's group.
- A party with two tanks or two healers can now look for Upper Blackrock Spire: it fills from WoW's Group Finder
  (before, Find group said the roles could not make one group).
- Back in the queue after an invite was declined, the places the other invites still hold now count right away.
  Before, the queue could form a group for roles already invited.
- A player who accepted a group no longer switches to a second group offered at the same moment, so the group they
  accepted forms with them on every player's screen.
- "Not everyone accepted. You keep your place in the queue." and "You did not accept in time and left the queue."
  are now in German, Spanish and Russian too.
- Leaving the queue while the Group Finder fills the last places, and coming back when an invite is declined, is no
  longer said in chat each time (it is in the log).

- The window is a little taller: 16:10 instead of about 16:9, with more room for the places and the lists.

- Next dungeon: while you lead a group Forever Groups follows, Next dungeon beside End run ends the run and brings
  the dungeon list back, so the same group can do another dungeon or the same one again. A full group picks one
  and presses Go: it is followed for that dungeon at once (waypoint, quests, bosses), and party chat says "Next:
  <dungeon>! Meet at the entrance." (one of your own messages in the settings). A group with open places finds
  players for them as usual, and Upper Blackrock Spire fills it up to ten.
- A player who was already in a group when Forever Groups invited them, and whispers you after leaving it, now
  gets one more invite (before, the whisper was left alone). With their place held by another open invite they
  hear so and are invited once it frees, like anyone who whispers.
- The log now says where each player invited from WoW's Group Finder was: their zone and how many zones from the
  dungeon, so a bug report shows whether the closest players went first.

- Upper Blackrock Spire is now a group of ten, as it is on Forever (a player asked: "is this for only 5man
  groups?"). It stands apart under its own title in the dungeon list and is searched on its own: ticking it
  unticks the other dungeons and the other way round, and All leaves it out (so do `/fg join` and the ticks an
  older version saved with other dungeons). The group takes two tanks, two healers, five DPS and one place for a
  healer or a DPS: as the leader you tick Healer, DPS or both in that place's menu (Healer by default; with both,
  its card shows both role icons), and with both Forever Groups takes the role it can fill soonest from who is
  listed right now; you and your party are never put on that place, so its menu stays open. Forever Groups
  invites up to ten, turning the party into a raid once it is full, and keeps going until all ten are there; a
  group of Forever Groups players from the queue is filled up to ten the same way, and a party of five (up to
  nine) can look for it too: it fills straight from WoW's Group Finder. After Lower Blackrock Spire, the panel of
  your complete group offers "Next: Upper Blackrock Spire · 10 players" with Fill to ten, so the same group goes
  on in one click. As the leader you see ten
  places in two rows of five, as compact as the battleground places, and choose the classes for each. Asking a
  listed group of ten for a place goes by who is already in it (WoW counts its places as a party's), messages
  to the group go to raid chat, and the group's window, roles and specs cover the whole raid. Older versions of
  Forever Groups keep their party-of-five Upper Blackrock Spire to themselves, so the two never mix.

- Battlegrounds: as the leader you now choose your group per place, like on the Dungeons tab but smaller, in rows
  of five. Every place is a DPS for any class until you pick Tank or Healer and the classes you want, so you decide
  how many tanks and healers come (the fixed "at least two healers" is gone). Forever Groups only brings players
  who fit a free place, from its queue and from WoW's Group Finder. A premade is ten, and for Arathi Basin and
  Darkspear Islands (fifteen a side) you can add up to five more places; with several battlegrounds ticked the
  smallest counts, so the group fits each.
- Questing fixes: the welcome in party chat is no longer said again to the same players after a /reload; leading
  with class choices, players who whisper you are invited only when a place takes their class (like players listed
  in WoW's Group Finder), two wished places fill from the same search (before, the second waited for the next one),
  and applicants are left alone while "Invite players listed in WoW's Group Finder" is off.
- Fixes to staying connected through another player when your channel stops working: that player now also passes
  on its own messages (before, with only the two of you, you saw nobody), and it keeps doing so for as long as you
  keep sending (before, it stopped after about five minutes). WoW's system messages in a boss fight no longer cause
  a Lua error in Forever Groups' chat filter.
- A dungeon's quests now show the quest you actually have in your log when it is a step of a longer chain: a
  Horde shaman on "Elemental Aid" (defeat Charlga Razorflank) sees "Elemental Aid - Leads to: The Tempest's Weapons
  (quest)" under Razorfen Kraul, with its own quest giver and Complete once done. Before, the line carried only the
  chain's last quest, so your quest seemed missing. Such a quest now also counts for the dungeon in your group's
  Quests box, Share my quests and the quick tracker, though your quest log keeps it under "Shaman" (before, only
  quests under the dungeon's own header counted).
- Joining a group can make WoW move you to the leader's server ("the world around you may have been refreshed").
  The Forever Groups channel then silently stopped working for you: you saw nobody in the queue and nobody saw you.
  Forever Groups now notices this within about 20 seconds (its own messages stop coming back, or WoW refuses the channel)
  and keeps finding groups through WoW's Group Finder. The window stays on Connected; hovering it says what
  happened. Meanwhile it keeps trying to get back on the channel, and once it works again everything goes back to
  normal by itself; logging out and back in brings the channel back at once. No messages in the chat.
- Forever Groups also starts when the channel doesn't answer at all after a login or /reload (before, it waited
  for the channel and did nothing, not even the Group Finder). The chat line about a party member who is not on
  your channel is gone (it is in the log for bug reports).
- A join WoW refused with "invalid name" was reported as "WoW did not answer", and after five unanswered tries
  Forever Groups stopped trying until a /reload ("Try /reload" in the chat, which did not help). Both are fixed.
- A questing group in WoW's Group Finder shows only its zone (a listing can't carry a note), so Forever Groups now
  tells players the quest itself: players who apply to your questing listing and fit (a place open, the quest's
  level, your class choices) are invited with the whisper that names the quest, and whoever joins your questing
  group gets one line in party chat: "Welcome! This group is for [quest] (elite, level 24, The Barrens, group of
  3). Accept the quest share if you don't have it yet." (Messages: "Party chat: welcome to a questing group"; off
  with "Post in party chat").
- Whispers for questing groups name the quest as a link the other player can click: the invite, the ask to a
  group's leader and the invite of a group the queue formed. The invite also says what it is: "Inviting you for
  [Wrongly Blamed, Justly Corrected] (elite, level 24, The Barrens, group of 3). I can share the quest." (a new
  {about} placeholder for your own text). When the link would make a whisper too long, the quest's name is used.
- Leading on the Quests tab (Lead, or as a party's leader) you get five places, like a dungeon group: as many are
  open as your ticked quests suggest (the largest), the others say Not needed; click one to add it, or set an open
  one to Not needed, so you decide how big the group gets. Choose the classes for each open place. "Your party"
  says how many players that makes and what your quests suggest ("Your quests suggest 3 players"), with the level
  limit at its right as on the Dungeons tab.
  Forever Groups only takes the classes you chose, from its queue and from WoW's Group Finder, and players who
  join go into your group whatever size their own quest log gives the quest.
- In a questing group the Quests tab shows your group like a dungeon group: "Your group" with the quest, Forming /
  Complete / Done with "2 of 3", and a portrait per player with whether they have the quest and how far they are
  ("2 of 5 done", "Complete", "Needs the quest"), and whether they are in the quest's zone or far away; open places
  up to the quest's group size. Who still lacks the quest is named under it, with Share quest. Your roles and join
  or lead stay in sight, locked, and the footer says "In a group · 2/3". The "Quest progress »" link is gone from
  the window; `/fg progress` still shows or hides the quick tracker.
- Who is looking: a group card's "Needs you" sits in its bottom right corner, beside the level and waiting time,
  and the dungeon's level range is a pill in the colours of the dungeon list.
- The Battlegrounds tab follows the new design, like the Dungeons and Quests lists: "Battlegrounds" with your
  level bracket and how many are ticked, All and None, column titles, and a row per battleground with what it is
  played for ("Capture the flag", "Resource race") and how busy it is (Busy, Active or Quiet), its bracket, its
  size, the groups with room for you and who is looking. Battlegrounds not open at your level fold under "Other
  battlegrounds", greyed with the level they open at. The group size is one switch in the left column (Party (5)
  / Premade (10)) with a line on what it does. While looking, the roles, the size and the list stay in sight,
  locked. The footer says Joining or Leading, and how many listed groups in your selection need you.
- Blackfathom Deeps counts 6 bosses: Lorgus Jett shows small and isn't counted, as WoW sends no kill for him
  (he is no encounter in Forever's client), so he could never show as killed.
- Once your group is complete and the window shows its bosses, it no longer keeps searching WoW's Group Finder
  for Who is looking, which isn't shown then.
- "Needed most" no longer shows on a role while you are in a group (complete, a run, or a member of a party):
  the roles are locked there and there is nothing to choose.
- Every player's portrait in your group has a ring in their class colour, not only your own.
- Your own place in Your group says how far you are from the dungeon's entrance (or Inside) also while you
  search alone or the group is still forming, not only once the group is followed.
- Matchmaking fixes: accepting the leader's invite before the leader's own Yes reached you no longer says No to
  that group and breaks it up for everyone; your level in the queue follows a level-up; a second /reload before
  Forever Groups is connected again keeps your place in the queues; a matchmaker in a boss fight no longer shows
  its own group over and over with "Not everyone accepted"; a leader with class choices or a level limit no longer
  turns down, over and over, a group with a player whose queue entry hasn't reached them (it trusts a matchmaker
  on its own version or newer, which checks the choices itself).
- Group Finder fixes: after "Your party is full" filling no longer stops for good once the invite holding the place
  lapses without a word; it no longer invites into a place its own unanswered invite still holds; filling (also
  without the queue) and the queue come back after a /reload, also when an invited player joined during the loading
  screen; a player picked just before a /reload is invited after it instead of being left out; a whisperer whose
  invite ran out or was declined is invited again when they ask again; your own Group Finder listing is still
  removed after a /reload once it is no longer needed; a Spanish "ya tenemos dps" ("we already have DPS") counts as
  a no, not a yes; "the Healer spot was given to someone else" names the role in your language.
- Players who whisper you while you build a group are understood in Russian, German, French, Spanish and Portuguese
  too ("инв хил", "Heiler?", "tanque o daño"), whatever your own language or the languages you ticked; the answers
  stay English.
- A /reload during a long boss fight no longer warns that the Forever Groups channel can't be reached: WoW only holds
  the messages until the fight ends, and Forever Groups connects then.
- Fixes: a questing group's quest is shared by one player only, also when WoW can't see a holder far away on it,
  and still shared when a Group Finder player without Forever Groups holds it too; `/fg fill` keeps the roles it
  agrees for your party; Russian chosen in the settings shows its letters in titles and on the main button; the
  tabs' "filling", "finding" and "paused", "Whisper leader" and the connection's state (Connected, Paused, ...)
  are translated.
- New look (work in progress): the main window follows the new design. One window of 1400 x 900 with the title,
  tabs, connection and settings in its header; your character, roles, join or lead and playstyle in a left column;
  what the tab chooses in the middle (it scrolls); Who is looking in the right column instead of a drawer; and a
  footer with what Find group will do and its button. WoW's own letter and text colours, and a
  faint background picture. The window (and the tracker) is as big as WoW's own panels on every screen, following WoW's UI scale; drag the grip in the window's bottom right corner to make it bigger or smaller (remembered per screen size); it shrinks only when it doesn't fit, and sits on whole screen pixels so its lines stay sharp; Who is looking is wider, so names fit, and dungeon names get more room. Sizes, spacing, corners, column widths, fonts and colours follow the design: Barlow Semi Condensed for titles and Inter Tight for all other text, the window 1400 x 780 with columns 264 / 752 / 384; warm text (#ece4d4) instead of white, WoW's own fonts in Forever Groups' windows too. Who is looking has Groups and
  Players tabs, a bar with the tanks, healers and DPS looking, cards for groups and its filters behind one Filter
  button; a dungeon's Groups column counts the listed groups with room for you. Hovering a dungeon shows no tooltip any more.
- Your party's places (leading a dungeon group, alone or with a party), and the group's places while searching and
  in a group, are round portraits on a soft shade instead of boxes with the role and a coloured bar over them: the role in a small disc at the bottom of each, the class wished for ("Warrior")
  or "3 classes" under it with the dropdown's arrow, and the role under that; you and your party members show your
  spec's art in a ring of your class colour with name and spec; several classes show two by two, the last as "+2"
  when more are chosen; an open place has a dashed ring with a "+". Your own portrait glows in your class colour. In the group each place has its state in a
  small pill over it ("Searching", "At entrance", "Far away", "Invited · 0:42", "Left the group"); the leader's
  crown sits before their name; the players in it stand on a faint panel, with their quests under their spec; an
  open place reads "Tank wanted" with the classes you chose for it under it; an invited player's portrait is filled
  faintly in their class colour; a place someone left has a dashed red ring with who left.
- While Forever Groups asks a group that fits to invite you, Who is looking says so in a gold box under its title
  ("Joining a group"); that group's card glows gold, moves to the top of the list, and the Groups tab opens. The
  middle shows you alone in "Your new group" (Joining), and once you are in that group but it is not complete yet,
  "Your group" (Joined) with its leader's crown and a line that the leader completes it; there is nothing for you to
  do (`/fg demo joining`, `/fg demo joined`).
- While Forever Groups finds the best match or forms a new group for you, and once your group is complete
  (joined, formed or led), the middle of the window shows the group: "Your new group" / "Your group" with the
  dungeon, Forming with the time (also while only you are in it yet) or Complete, "4 of 5", a line saying what goes on, a bar per place and
  the five places (role over each, the leader's crown, You; an open place says which role is looked for; a player
  invited but not joined yet shows greyed with "invited 0:42" and a dashed edge, and does not count as in the group). Under
  them Getting there (the entrance, how many are at it, Waypoint to entrance) and Quests (the dungeon's quests
  and who has them, Share my quests and Ask for quests, which asks the party in chat to share theirs). Who is
  looking stays on the right until the group is complete. The left column stays locked ("Settings are locked while you are in a group"). The
  footer reads "Group complete · 5/5 · ready to go", and End run (WoW's own button) ends the run: no more
  replacements, you stay in your group to go again or choose another dungeon. `/fg demo finding`, `forming` and `group-complete` show these screens. The footer says "Joining"
  or "Leading" after your roles and dungeons, and under it, in green, how long you have searched and the same news.
- An open place in your new group shows the classes you chose for it while Forever Groups searches: their icons
  over "Looking for a healer" and their names under it ("Priest or Druid"; more than three: "5 classes"). The
  role over each place (Tank, Healer, DPS) is in the design's muted gold, and the group's cards are tidier: the class
  icon on top, the name under it a size smaller on two lines (first and last name, so it is no longer cut off), the
  spec under that; with more room between the cards and under the title and its line.
- A dungeon's quests to pick up say what the right side is: "Get from Nalpak · The Barrens", or "Starts from
  Glowing Shard · The Barrens" for a quest an item starts. Every quest takes two lines: its name (with "- Do first:
  Raptor Horns (quest)" when a step comes first), then where to get it with Waypoint or "In quest log" under it.
  A folded-open dungeon shows all its quests, as tall as they need; only the window's scroll bar scrolls.
- The dungeon list keeps clear of the scroll bar: the rows (and a folded-open dungeon's panel) end before it.
- Only the dungeon rows scroll: the roles, the party, the list's title and its column titles stay in place, and
  the rows under them scroll on their own down to the window's bottom.
- The gold diamond before a section title (Your party, Dungeons, the quick tracker's title) sits level with the
  title's capitals instead of a little below them.
- Left the group no longer lists you yourself: right after a /reload your own name is not known yet for a
  moment, and the next change in the group took you for someone who left.
- After a wipe, while you are a ghost outside the dungeon, the run still counts as going on: someone who leaves
  then gets Find replacement and the players-left view, not Find group. Out of the dungeon alive the run is over
  for that, as before.
- An invite WoW sends no decline for (it said nothing at the minute) now keeps its party place until WoW lets it
  go, about two minutes after it was sent. The filler invited the next player at the minute, got "Your party is
  full" and showed it as an error; now it waits for that place, shows when it frees, and invites then. This holds
  over a /reload too.
- A group Forever Groups builds for you stays followed when the first player invited declines. WoW makes a party of
  the first invite and breaks it up on a decline; Forever Groups took that for the group being gone, so the
  complete group showed as a plain party ("No need to queue") and a player leaving it got no Find replacements.
- When you joined and Forever Groups built the group with you as its leader, Join or lead keeps showing Join
  (locked) instead of Lead.
- A whisper that names the quest your questing group is listed for, its link or its full title ("doing [Wrongly
  Blamed, Justly Corrected]?"), gets an invite right away, in a role the whisperer's class plays; before, it got no
  answer at all unless it also said "inv", "group" or a role.
- Ticked several roles and building the group yourself (Lead, or as a party's leader): Forever Groups puts you
  where the group completes fastest. Is nobody looking who could take the healer's (or tank's) place, counting only
  the classes you wish for it, you take it; else you play DPS. Never in a place whose wishes leave your class out,
  and your place stays as it is once you search. "Needed most" no longer shows then. Joining, you get the role
  marked "Needed most" when the group allows it, as its tooltip says.
- WoW's own quest marks wherever quests are listed: the yellow ! for a quest you can get (or get shared), the ? for
  one in your quest log, grey until it can be turned in, then yellow. In your group's Quests box, on the Quests tab,
  in the quick tracker (its quests, Ready to turn in, and the bosses your quests need) and in a dungeon's quests.
- The leader's crown sits in the top left corner of their place card (your group and Your party), no longer next
  to the role above it.
- In a group your party's search filled, Join or lead keeps showing Lead (a party always leads), also when you had
  Join chosen for searching alone. A group built for a search you joined still shows Join.
- A player who fits an open place but waits for being far from the dungeon now says so: in Who is looking an amber
  "Far · 0:20" counts down to their invite (hover: how many zones away and how long Forever Groups waits for someone
  closer), and the open place shows "1 fits, far away · inviting in 0:20".
- Building your party after a run, your own place follows the roles you ticked (Healer when that is needed most and
  you ticked it), not the role you had in the last group. End run and a new search forget that group's agreed roles,
  so Forever Groups no longer sets them back in WoW's party frames either.
- Your party's places show the class icon on top and the name under it, first and last name on two lines, as
  in the group panel. The "Your party: 2/5" line with the crown above them is gone for the leader (the places say
  it, the crown stays above the leader's place); party members still see it with "Your party leader queues".
- Who is looking: a player's dungeon pills stop before their role icons; what doesn't fit goes into "+2". Hover the
  player to see all their dungeons (or quests, zones, battlegrounds) written out in full.
- A party's leader sees CREATE GROUP on the main button (a party always leads its group), not FIND GROUP.
- Who is looking in a party: the Groups tab is greyed out (its count stays) and Players is shown, as a party leads
  its own group and never joins another; its tooltip says so. No group shows "Needs you" while you are in a party,
  and the dungeon and quest lists no longer count groups that need you then.
- A quest's level is coloured as WoW does: red 5 or more levels above you, orange 3-4 above, yellow from 2 below
  to 2 above, green lower while it still gives experience, grey below that. Before, every quest below your level
  showed grey.
- Who is looking: a group that says nothing about the roles it needs (a questing group in WoW's Group Finder) no
  longer shows an empty Needs line; its card is shorter.
- Quests tab: "Not in your quest log" lists the group and elite quests near your level that you could still pick
  up (from the Forever QuestieDB), those others look for first. Each shows where to get it, with a Waypoint to the
  quest giver; folded in, the ones you ticked stay in sight. Tick one to look for a group for it as well: a group forms only with someone who has the quest,
  and the first player in the group who has it shares it with those who don't. While you lack a quest, Forever
  Groups asks groups listed in its zone but invites no single Group Finder players for it.
- Who is looking with nothing ticked on the Dungeons or Quests tab: "It's quiet here", a line to tick something,
  and a Lead a group button that switches Join to Lead. The column is about what you want to do; the Quests tab's
  rows show who is around per quest.
- Who is looking: how many more are in a group shows as a small badge with a users icon ("+1") beside its leader, and the group's
  dungeon is gold.
- The Quests tab follows the design: "Group quests" with All, None and a search box, column titles, and a row per
  quest with its ELITE tag, zone, how far you are (Not started, 4 of 7 done, Complete), level, group size (with the users icon), the
  groups that need you and who is looking. Fold a quest open for its objectives, a Waypoint and Share quest. With no
  group quests in your log a box tells you how they show up. While searching, the roles and the list stay in
  sight, locked. Its button now says Find group (Create group when you lead), like the Dungeons tab.
- New letters in the whole window: Barlow Semi Condensed for titles and headings, Inter Tight for the rest.
  Russian keeps WoW's own letter in titles and buttons (Barlow has no Cyrillic letters); its text is Inter Tight too.
- The main button follows the design: red with a gold rim, its words in bold capitals: FIND GROUP to join,
  CREATE GROUP to lead (Dungeons and Battlegrounds; it said Find players), FIND REPLACEMENTS when players left a
  run. While searching it turns dark with a thin gold edge and says STOP SEARCHING.
- A folded-open dungeon's quests carry WoW's own quest marks: the yellow ! for a quest to get, the ? for one in
  your quest log (grey until it can be turned in, then yellow).
- Your party's class cards are square, with a little more room between the title and the cards, and under
  them.
- Going into the dungeon while Forever Groups still looks for players: the open places no longer show the old
  "Looking for a tank" text under the class choices, and a group that was never full says "2 open", not
  "2 players left".
- An invited player's name on their place shows in their class colour when the Group Finder tells their class.
- The quick tracker also follows a dungeon search: with the main window closed it shows the window's group screen
  in small (its state and time in the header, the five places with you, those found and those invited with the
  time their invite has left, what Forever Groups is doing, how many look for your dungeons now) with Open window
  and Stop; then your group until you go in. Not for a party you were simply invited to.
- Quick tracker: inside a dungeon, while the main window is closed, a small panel shows "In group"; while not
  everyone is inside, the group's class icons (green once inside), "2 of 5 inside the dungeon" and Waypoint (the
  entrance in party chat); the bosses in two columns (killed ones ticked, "!" where your quests need a boss); and
  your quests still in your log (folded in at first) with their objectives, then the ones ready to turn in with
  the NPC and zone.
  The header's chevron folds it all in, each part folds on its title; drag it anywhere; `/fg progress` hides or
  shows it. It replaces the old quest progress panel, which shows the quests outside a dungeon as before.
  `/fg demo tracker` shows it with example data. Its cross closes it for good, also in later dungeons, until
  `/fg progress` brings it back.
- The log (`/fg bugreport`, debug) now has the text of every whisper Forever Groups sends, and a line when an asked
  group's leader neither invites nor answers within 20 s.
- Fixes in the new window: the class choice on an open place took no clicks once that card had shown a player;
  players who left an earlier group showed up under "Left the group" of the next one; Share entrance waypoint
  said the dungeon's name in your client's language in party chat (now English, as all party messages); the
  "Needed most" tag sat at the wrong place; a questing group's line still pointed to the removed status bar.
  WoW's tooltips keep their own size, also over the window.
- The Quests box of your group shows your own progress beside each quest ("6/20", or a green "Ready" when done).
- Once your group is complete, the right column shows the dungeon's bosses instead of Who is looking: "Bosses" with
  "1 of 4 killed" and a bar per boss, a card per boss in order with its round portrait (drawn by WoW from the
  boss's model; its number small in the corner, a green tick and the portrait greyed and the name struck
  through once killed; the number alone for the two bosses without a known model), its level, and your own quests that ask for it ("! Slaying the Beast"). Rare and optional bosses are
  listed small at the bottom and are not counted. Kills are ticked off by themselves in the dungeon.
  `/fg demo group-complete` shows it.
- When players leave the group you lead, the middle shows "Your group" with how many left (in red), red bars
  over the open places, and each open place as a class choice card (click to choose its classes) with who left
  it at the bottom. Under it Run progress (bosses killed, and Share entrance waypoint, which puts the entrance
  in party chat for the players who come) and Left the group: who left or disconnected during the run,
  each with Invite back. While Find replacements searches the cards lock and it says "Finding replacements".
  The footer reads "2 open · Healer, DPS · run in progress". `/fg demo players-left` shows it. A complete group,
  one you lost players from, and one you joined also show this way while Forever Groups is still connecting.
- In a party someone invited you to (not one Forever Groups formed), the middle shows "Your party" like the other
  group screens: "In a party", "3 of 5", the places with the leader's crown, open places "The leader fills this
  spot", and "You are in X's party. The leader decides what the group does." While the leader searches with
  Forever Groups it says so ("Searching" with the time, "X leads your party and searches"). The left column
  stays in sight, locked; the footer reads "In a party · 3/5".
- Join or lead stays in the left column in a group too, locked: Lead when you lead the party, Join when you
  joined one.
- Roles your class can't play are left out of the role list (a hunter sees only DPS).
- The status bar is gone (and its setting with it): the window, Who is looking and the group card say what goes on.
  The quest progress of a group now shows in a small panel of its own, under the minimap until you drag it.
- While searching for a dungeon group the window keeps your roles, join or lead, playstyle and the dungeon list in
  sight, greyed and locked, with a lock and "Settings are locked while searching" at the bottom of the left column; Stop unlocks them.
  In a complete group or a run the left column stays in sight the same way, locked.
- The demo has two new screens: joining a group that fits and forming a new group. `/fg demo finding`, `joining`,
  `forming` and `group-complete` open these screens directly, without queueing and without the demo's bar and darkening; `/fg demo`
  ends them.
- The connection dot moved to the left of the main window's title bar, with "Online" beside it (or what is going on
  instead: connecting, a problem, an update out).
- A gear in the main window's title bar opens the settings, so the languages you are matched with and the other
  options no longer hide behind a right-click on the minimap button.
- The settings have a new layout: a menu of subjects on the left (Finding groups, Languages, Joining, In the group,
  Messages, Display, Sound, Advanced), and under every option a line that says what it does. Everything about
  languages, the ones you are matched with and the language of Forever Groups itself, is together under Languages.
- Dungeon quests to pick up: a dungeon in the list shows a yellow ! with the number of quests you can still pick up
  for it (WoW's quest-giver icon; the quests already in your log now show as a ? with their number instead of "2 quests").
  The arrow before its name (or the !) folds the row open to those quests: each with its quest giver and zone and a
  Waypoint button for the arrow on screen ("In dungeon" for one that starts inside), your zone first, then nearer
  before further; for a quest behind a chain, the first quest of the chain you still have to do on a line under it;
  then the quests you have in your log, marked "Complete" once they are ready to turn in. Quests you did, can't take (faction, class, race) or that are grey for you
  are left out. At most six lines, the mouse wheel scrolls the rest; what you fold open stays open.
- Rare bosses (those that do not always spawn, like the Lordaeron Captain) no longer count toward a run's bosses, so
  killing one can't make a dungeon look like it has one boss more.

## 0.33.0 (2026-11-23)

- **Update needed:** Forever Groups moved to a new, password-protected channel, so older versions no longer see
  players with this one (and the other way round). The old channel could be locked by whoever happened to own it,
  and new players were sometimes refused without a word. In `/chatlist` the channel now has a name that looks like
  random letters; that is on purpose. Players who still have an older version are told in the old channel that a
  newer one is out: each player who updated says it there once per login, and an older version shows its update
  warning once two of them have.
- The channel guards itself: while your Forever Groups owns it, a password changed by anyone is put back, a ban is
  lifted and other moderators lose that role.
- When the channel can't be joined, the message now says why (wrong password, banned, the other faction, WoW not
  answering) instead of guessing "too many chat channels", and Forever Groups tries again after 30 seconds, then
  1, 2 and 5 minutes. Meanwhile it works through WoW's Group Finder only, and the window says so. When it gets in
  after all, the chat says so.
- In a party with someone who runs Forever Groups but is not on your channel (an older version, or WoW splitting
  the channel), the chat says once that you can group but won't see each other in the queue.
- `/fg bugreport` lists the channel's join attempts and WoW's answers, and the self-test says who owns the
  channel.
- "Choose the classes in my party" no longer has a check box: leading a dungeon group, the five places are always
  shown under it, each open place "Any class" until you pick classes for it, and Reset opens every place to any
  class again. Classes you chose before are still there and count right away. Hovering a party member's place
  shows the roles they are queued for, as their row did.
- When you join a group while queued on your own, the chat now says "You joined a group, so you left the queue"; it
  said you were no longer the party leader. The messages about leaving the queue are now translated too.
- Fixed: a player invited from WoW's Group Finder for a group quest stayed at level 0 in the questing queue, as WoW
  often doesn't know their level yet when they join, so a leader with a level limit would never take your group.
  Their real level now replaces it as soon as WoW has it, as on the Dungeons tab.
- Fixed: a party that stayed together after a dungeon run and searched for that dungeon again was treated as
  looking for a replacement: invites said how many bosses were down from the old run, and after Stop the button
  became "Find replacement", which said "Looking for a replacement" in party chat. A new search now starts a new
  group.
- Group quests: players from WoW's Group Finder are only invited, and groups only asked, when they are within 3
  levels of the quest's level (a level 12 was invited for a level 24 quest). Your own "Limit levels" still goes
  first. Who is left out for their level shows in the debug log.
- Group quests: the status now says whom you are waiting for, e.g. "waiting for Fluma Bluma to accept (0:38 of
  1:00)"; before it looked as if nothing happened. A player who declines is replaced at once, and one who doesn't
  answer is replaced after WoW's 60 seconds; a place nobody was invited for yet is still filled meanwhile.

## 0.32.0 (2026-11-21)

- Who is looking shows every class in a Forever Groups party in the Classes column, tank, healer, DPS, like the
  groups from WoW's Group Finder; it showed only the leader's. Its members don't need the addon for this.
- Fixed: a player in WoW's Group Finder whose name came in just after the search results was left out of group
  quests and battlegrounds until the next search, so a quest group could find nobody to invite in a quiet zone
  (often a third of the results come in that way). They are now taken as soon as their name arrives, as for
  dungeons.
- Who is looking on the Battlegrounds tab says "Nobody listed for your battlegrounds" when it is empty; it spoke of
  your dungeons.
- A dungeon ticked just after opening the window gets its Group Finder results at once more often: the first search
  of every dungeon of your level is no longer followed by a second one for the ticked dungeons when it came back
  complete (under WoW's 100 results), which left no room for a search of the newly ticked dungeon until a later key
  press or mouse move. The debug log says when a search is held back for WoW's limit of two searches per five
  seconds.
- The debug log says why Group Finder results were left out (your own listing, no roles, an activity not known, …),
  next to how many were usable, and how many came in later once their leader's name arrived.
- The debug log names who sent each party invite and which roles it asks for, and says so when a dungeon invite came
  from none of the leaders you asked (such an invite is left to you, with WoW's own window).

## 0.31.0 (2026-11-20)

- With the classes in your party chosen, two of the same class in one role are no longer taken while another of
  your chosen classes is just as close to the dungeon: with a Mage and a Warlock wished for two DPS places and a
  Warlock already in, a Mage gets the second place before a second Warlock. It never waits for another class and
  never takes one from further away; a second Warlock still comes when nobody else fits. This holds for players
  from WoW's Group Finder, applicants to your listing and Forever Groups players in the queue.
- Fixed: as leader you can change a member's role in WoW's party frames again: Forever Groups set it straight back to
  the role they were taken for, as the change came past the call it watched; it now also follows WoW's report that
  you changed it. Members who change their own role are still set back.
- Fixed: the Battlegrounds tab found nobody from WoW's Group Finder above level 19. The Group Finder has a
  battleground activity per level bracket, and Forever Groups searched only Warsong Gulch's for 10-19. It now reads
  the activities for your bracket from WoW, again after a level up into the next bracket, and so also finds the
  players and groups listed for Arathi Basin.
- Fixed: Who is looking left out listed battleground groups of five or more players (as a dungeon group of five is
  full), so an Arathi Basin group of 11 counted on the Battlegrounds tab but was not in the list. A battleground
  group now shows while it has room for its battleground's size.
- The places of "Choose the classes in my party" no longer show a tooltip on mouse-over; the card itself already
  shows the role and the chosen classes.
- The class cards of "Choose the classes in my party" light up softly inside their rounded edge on mouse-over, as the
  role tiles do, instead of a yellow block over the whole card.

## 0.30.0 (2026-11-18)

- The class menus (the class choices per place and the Classes box in Who is looking) group the classes under
  Plate, Mail, Leather and Cloth, by the armour they wear at your level: below 40 Warriors and Paladins are under
  Mail and Hunters and Shamans under Leather. A click on a header ticks all its classes, or clears them.
- With several dungeons ticked, Forever Groups now picks the one that suits the group best with the players
  available right now: first the one whose tank and healer places can be filled, then the one with the fewest
  places left open, then the shortest walk for the group's furthest player (you and your party members included),
  then the levels closest to the middle of the dungeon's range. Before, it took the dungeon with the most players
  and, on a tie, the lowest one in the list. The log says why ("Chose Shadowfang Keep: 4 of 4 places filled now,
  the furthest player 1 zone away, levels 1.4 from its middle.").
- Join group compares the listed groups with building your own: a group is asked when it turns out at least as
  well (its places left after you, filled from who is listed now; its walk and levels), and your own group is
  built at once when that suits better. Before, groups were asked for the first minute in any case. A group listed
  for several of your dungeons is asked for the one that suits best.
- Forever Groups players in the queue are looked at first, but no longer waited for: a possible partner gets one
  matchmaking round (about 9 seconds instead of 20), and a place a Forever Groups player in the queue can take is
  kept free for that round (was 20 seconds) and then for as long as the group proposed to them is open, until they
  accept, decline or let it lapse. With no proposal in that round the Group Finder fills the place.
- Of the same players, a group from the Forever Groups queue goes to the dungeon with the shortest walk, then the
  levels that suit it best (before: the first dungeon by its number).
- A party in the queue now sends its members' classes, so no Forever Groups player of the same class joins in the
  same role as a friend in your party (as for Group Finder players). Older versions ignore them.
- Fixed: a player who applied to your group while it was listed for several dungeons was never invited; now they
  count for each of those dungeons, and inviting them settles the dungeon.
- Fixed: a group formed while you waited inside the dungeon is no longer taken for a new group after a /reload, which
  put the bosses down back to 0.
- Whispers while every place is held by an open invite are no longer met with silence: the player hears that the
  spot is held and is invited as soon as it frees up (or told what's still needed if their role gets taken, or
  that the group is full). A later "didn't get inv" no longer gets the role question when they named their role
  already, an invite WoW turns down puts them back on the list, and "Inviting you" is said once, only when WoW
  confirms the invite went out. The new answer can be changed or turned off with the other whisper texts.
- A replacement's invite whisper says "group is inside" only when everyone in the group is inside the dungeon,
  not just you.
- No second "Group complete … Meet at the entrance" in party chat when a replacement completes the group again:
  the group met already.
- After WoW says "Your party is full", Forever Groups no longer tries again every 10 seconds: it invites again as
  soon as WoW tells a place freed (a decline, an invite that expired, or someone joining or leaving).
- An invited player who doesn't answer now keeps their place until WoW drops the invite, instead of being given up
  on after 30 seconds while WoW still held the place for them. WoW reports an unanswered invite as declined after
  60 seconds, which frees the place right then (and counts as no answer); a decline frees it at once. The Quests
  and Battlegrounds finders keep the place 62 seconds too.
- Fixed: a player who joined your party before WoW knew their level stayed in the queue as level 0; their level is
  now updated once it is known.
- Players close to the dungeon go first. Forever Groups reads from WoW's map which zones border each other, and
  counts how many zones a player is away from the dungeon's own zone. Of the players who fit, the closest is invited
  first; one further away waits 15 seconds for each zone beyond the ones bordering the dungeon (another continent
  last), so someone closer who shows up meanwhile gets the place. The same goes for Forever Groups players in the
  queue (who now send the zone they are in), and when you join a listed group, the one closest to the dungeon is
  asked first. Players who whisper you are invited at once, as before.
- A replacement from the Group Finder is now of another class than the group has when one is listed, as after
  the first 5 minutes of building a group; it still never waits for one.
- A player who whispered you and was still asked for their role, or waiting for a place, when your group filled
  up now gets a whisper that the group is full ("Sorry, our group for {dungeon} is full now. Good luck!"; the text
  can be changed or turned off with the other answers).
- Fixed: Forever Groups no longer shares your dungeon quests by itself when someone leaves the group. It shares
  when someone new joins; after a run the others had their quests done and turned in, so they seemed to lack them
  and got them shared again.
- Fixed: a /reload or relog in a group no longer makes Forever Groups forget that group. While loading WoW may
  briefly report no group (and no instance), which put the bosses down back to 0, shared the dungeon quests and
  asked the party for theirs again (also when the run was over), and could drop the agreed roles and the group
  followed (also when a party member's name takes longer than 10 seconds to load). Shares turned down as too far
  away or busy are logged.
- Fixed: Stop while a group is still being built lets go of that group. Invites sent before the stop can't be taken
  back, so whoever accepts one still joins your party, but Forever Groups no longer follows it: no "Find replacement"
  in place of Stop (a second click no longer queued and listed the group again), no "Group complete!", waypoint or
  quest sharing. The window says how many of those invites WoW still holds open. Stopping a replacement search for a
  group that was complete keeps following it.
- Fixed: other addons (ForeverLFG, LFGForever) and WoW's own Group Finder window no longer upset Forever Groups'
  Group Finder results. Their searches count against the server's limit, so ours are no longer refused after
  theirs; their results are added to ours without removing any, never count as a fresh search, and bring in new
  players only when they searched in languages you group with, so a search in all languages elsewhere can't put
  players of other languages between yours. A player listed for a zone after a dungeon (or the other
  way round) is in one list only.
- Taking a language off in the settings drops the Group Finder results found with it and searches again on your
  next key press; adding one searches with it on your next key press, and joining a listed group waits for that
  search before building a group of your own.
- Fixed: a member whose role you set as leader in WoW's party frames no longer has their own Forever Groups set it
  back, also in a friend's party with one role ticked; the "not looking for a {class}" answer only goes to a whisper
  about joining (or an answer to the role question), not to other chat; your ticked role is not forced on you in a
  raid, also when the party becomes one; a member whose spec was kept over a /reload is inspected once more, one
  whose addon told their points is not inspected; party members send their talent points again only when someone
  joins, not at every roster update.
- Fixed: your talent points reach a player who joins during a boss fight (they are sent again once WoW lets them
  through), and a member's tied trees (6/6/0) show like your own.
- Fixed: the role held for your one ticked role in a friend's party still follows your tick and lets go in a raid
  after a /reload; the leader's change of your role holds whichever way WoW reports it; a role agreed with a group is
  not moved by your ticks.
- Fixed: a whisperer waiting for a place held by an open invite is still invited when it frees; someone told "we
  only need …" is asked their role again in a later group; a player who declines after the filler gave up waiting
  frees the place at once and is not invited again until they list again.
- Fixed: our own Group Finder search counts even when the server adds a listing for another dungeon, and a search
  still out from before a language change is not taken for the new one.
- Fixed: an unanswered invite's party place counts as free 2 s after WoW's 60 s (also over a /reload, and the window
  shows it held until then), so the next invite no longer gets "Your party is full" right at the end.
- Fixed: another addon's refused Group Finder search no longer hides that ours is still on its way, and a search
  without languages (which may be all of them) brings in no new players.
- Who is looking leaves out a player Forever Groups invited who turned out to be in a group already (or not found),
  until a newer search still lists them; one who declined or did not answer stays, so you can still invite them
  yourself.
- A player who was in a group is invited again once they list again; one who declined once more after listing
  again; one who did not answer once more when still listed five minutes later.
- A player invited for a role keeps that role: when WoW or an addon makes them something else from their spec (a
  Protection warrior invited as DPS becoming the tank), the leader sets it back, every time, also when they listed
  that other role too. Only you as leader change it: set their role in WoW's party frames and Forever Groups keeps
  that one.
- When an invite is not accepted, the debug log says what WoW said.
- A player who whispers to join while your class choices leave their class out is told once, politely, that you are
  not looking for their class (Settings → Messages), instead of being asked their role for nothing; a class that
  fits is asked only about the roles it can take.
- A queue update the queue refuses (a party of two tanks) is logged once, not at every roster change.
- A Rogue, Mage, Hunter or Warlock who whispers to join is invited as DPS right away when a DPS place takes their
  class, instead of being asked their role.
- After telling a whisperer their role is not needed ("Sorry, we only need Healer right now."), Forever Groups no
  longer asks for their role when they just reply "got ya" or ":)"; naming a needed role still gets an invite.
- In a party with a friend, a single ticked role becomes your role in WoW's party frames, and is set back when
  something else changes it; with several ticked your role is left alone.
- The group card shows the trees party members with Forever Groups have their points in (they tell each other),
  and your own trees no longer turn into the place's tree when WoW briefly gives no talent points.
- The group card also inspects members who are far away (outside the dungeon), not only those close by.
- The specs the group card learned (from the proposal, from inspecting a member nearby, or from their message) now
  survive a /reload, for four hours, so "Holy/Shadow" no longer turns into "Healer" once the group is far away.

## 0.29.0 (2026-11-16)

- The windows no longer always cover WoW's own: click the map and it comes to the front, click Forever Groups and
  it comes back (the main window and Who is looking together). A group proposal still shows above everything.
- The Battlegrounds tab is marked Beta: it is new and not fully tested in the game yet.
- Quests tab: hover a quest to see its objectives, right-click it to open it in your quest log.
- Fixed: filling a quest for five from WoW's Group Finder left the questing queue ("Your party changed") and the
  group never started; the party now steps out of the queue while the invites fill it and is complete at five.
- Fixed: the class rule of the first 5 minutes now also counts the Forever Groups players still on their way to a
  group formed from the queue, so no second Mage DPS is invited from the Group Finder while one is coming.
- Fixed: a player joining at the moment roles changed could be counted twice, leaving a place unfilled or ending
  with "Group complete!" at four players.
- Fixed: after 5 minutes the matchmaker formed fewer groups per round than it could when many players of clashing
  classes waited.
- Fixed: a battleground premade now counts a healer already in the leader's party, and Find group stops once you
  join someone else's raid.
- Fixed: quests were not shared by yourself when a member who left had the same quest; party members kept seeing
  "Your party is queued by …" after that player stopped leading; "Request to join" on a questing group was
  forgotten after a second when not queued; a player who whispered while a group proposal was open was never
  invited; `/fg fill` gave a Lua error with the Group Finder off before the window was opened; "Playstyle:" and
  "Choose a role and at least one quest." are now translated.
- A Shaman can no longer pick tank: the role is greyed out, and Forever Groups no longer offers a Shaman a tank
  place or lists a Shaman as a possible tank.
- Who is looking has four filter boxes on its top line instead of the three role buttons, each with WoW's own
  menu: Roles and Classes of the players, Needs of the groups (with "Room for my class"), and Level (players and
  groups near your level). A box without a filter says "All roles", "All classes" and so on; with one it shows it
  in gold ("Roles: Tank/Healer", "Level: 17-23"), and "All …" at the top of its menu turns it off again. Roles you
  chose before are kept. Refresh moved to a small button in the window's title bar, with when it last searched next to it.
- The lines Who is looking shows for an empty table ("Nobody listed for your dungeons." and the like) are now
  translated too.
- A message WoW refuses for a reason Forever Groups doesn't know is tried again a few times instead of lost, so a
  group proposal no longer gets stuck on it; the saved log says which code WoW gave.
- Of the players who fit, those closest to the group's level go first: from WoW's Group Finder (and applicants) the
  one nearest the group's average level before the one listed longest, and in the Forever Groups queue the ones
  nearest the longest waiting player's level (someone who waited 5 minutes counts as near). Only a preference: the
  dungeon's levels and your level limit still decide who may come, and nobody waits for a closer level.
- After those 5 minutes another class still goes first: Forever Groups no longer waits for one, but when a Mage and a
  third Warrior are both there, the Mage gets the place (Group Finder, applicants and the queue alike).
- Groups of Forever Groups players from the queue follow the same class rule: while the longest waiting of them has
  waited less than 5 minutes, no class twice in one role and none three times (a flexible player gets the role that
  keeps it varied); after that anyone who fits. Not where the leader chose classes.
- A replacement for a run with a boss down gets that in the invite whisper: "Hi! Our The Deadmines run needs a dps
  (1/6 bosses down, group is inside). Inviting you now." (also to a player who whispered, or one from the queue). Its
  own message in Settings → Messages.
- While Forever Groups builds your group, the first 5 minutes it invites no second player of a class for the same
  role and no third of a class at all (from WoW's Group Finder, applicants and whispers): a Paladin tank with a
  Paladin DPS is fine, three Warrior DPS are not; after that anyone who fits. Your own class choices still decide
  where you made them, and a replacement is never held back. Settings → "Prefer different classes in my group" (on).

## 0.28.0 (2026-11-16)

- A party leader no longer sees "You lead this party" or "Queue your party below…": "Your party: 2/5"
  moves up onto the playstyle's line instead.
- "End run" next to Find replacement while Forever Groups follows a run: it stops following the group without
  leaving it, so the roles, the choices and the tabs come back, and nobody leaving later brings the replacement
  question back for that run.
- In a run with an open place, the leader can click the place to choose which classes the replacement may be, the
  same menu as the class choices; Find replacement then only invites those classes. While it searches the choice is
  locked.
- A group member who went offline shows "offline" in red where the distance goes on the group card.
- After a /reload in a group, the quests of the other Forever Groups players show again instead of "?": their
  lists were asked for before Forever Groups was connected, and the answers were lost.
- Under each group member's name: their talent trees once Forever Groups has inspected them, the tree with the
  most points and any other with at least a third of their points, most first ("Shadow/Holy" for a hybrid priest,
  "Holy" for a pure one, also at low level), in a font a size smaller than the name. Without those points, a
  spec that doesn't fit the place (a Shadow priest healing) or none known yet shows the place's role ("Healer",
  "DPS") instead of nothing.
- The window keeps one screen while you choose, wait and play, on all three tabs: there is no separate queue card
  or group card any more. While you wait, and in a formed group, the choices make way (the roles, join or lead, the
  playstyle and the level limit come back with Stop, which is how you change them), the group's
  five places show under them where the class choices sit when you lead (who is in, who is invited with the time
  left, open places), with "In queue 4:31 as DPS" above them and who is looking right after it; the list makes way
  until you stop. The Find group button becomes Stop, with your roles, how much you search for and the time in
  the queue.
- The tabs stay while you wait, as you can wait for a dungeon, a quest and a battleground at once, so the "Also
  find a questing group »" links are gone. Once a dungeon run or questing group forms, the window shows its tab
  without the others (a group leaves the other queues); they come back when it is over.
- In a group the screen stays the same too: the roles, the group's places with distance and quests under "The
  Deadmines · Group complete · ...", and Waypoint to entrance, Share my quests and Quest progress where the dungeon
  list is. Make me leader moves to the bottom of the window. "Looking now" sits on the header line of the
  dungeons, quests and battlegrounds.
- The group's places and the cards of "Choose the classes in my party" are now one and the same card: rounded,
  the role in the top left corner as on the role tiles, the spec art filling it, the name and spec in the middle (in
  a group where they are at the bottom left and their quests at the bottom right); an invited player
  dimmed with the time left, an open place dashed ("open", or "Any class" where you can choose), a wished place
  with a gold edge and the classes' icons. Every name uses the same small font on one line, cut off with "..."
  when it doesn't fit, with the class icon right before it; this fixes a class icon that ended up at the left
  edge next to a name on two lines, and names cut off although there was room. All five cards in a row have the
  same height.
- The group's places show each member's class as a round icon before their name, with only the spec right under it
  ("Feral" instead of "Druid Feral"); where they are sits at the bottom left ("at entrance") and their quests at
  the bottom right ("3 quests"; nothing for a player without Forever Groups, whose quests aren't known). The cards of "Choose the classes in my party" show you and your party members the same way.
- While you build your group, an open place your class choices keep for some classes shows those classes' icons
  among the group's places (up to five, then "+n"), so you can see what it waits for.
- Opening the window in a group in the first seconds after logging in or a /reload no longer gives an error
  ("card.lua: table index is nil").

## 0.27.0 (2026-11-15)

- The invite whisper to a player from the Group Finder no longer ends with "I'm the Retribution Paladin."; your own
  text can still name your spec with {spec}.
- A player who whispers to join but answers the role question without a role ("i can tnak") is asked again, up to
  three times, instead of getting no answer; after that Forever Groups moves on to other players.
- The group card always shows tank, healer, DPS in that order, open places included; with only DPS in the group the
  open tank and healer places came after them.
- Questing groups no longer put two parties together: the second party could not accept the invite while still in
  its own party.
- A questing group now also forms when it takes passing over a player who shares more quests, such as one of
  another language or a party that leaves no room; before, nobody was grouped.
- A battleground group no longer gets stuck when a party member still has a queue entry of their own: that player
  was put in the group twice, so the group could not be sent and kept your party waiting.
- One player no dungeon group can be formed for no longer keeps Forever Groups from finding the complete groups
  further down the queue, and one of a player's dungeons or quests that can never fill no longer keeps their
  others from being tried.
- A questing queue entry with many quests now still queues, without your level limit and languages, instead of not
  queueing at all.
- Find group no longer waits forever for a Forever Groups player it can't be grouped with (another playstyle, two
  leaders with class choices or a level limit): after 20 s it fills your group from WoW's Group Finder.
- A /reload while the last places are being filled no longer stops the filling: a player who then declines is still
  replaced, and players whose invite is still open are not whispered and invited a second time.
- A player who whispers you while every place is held by an open invite is no longer told "Inviting you" and then
  refused with "Your party is full": they are invited as soon as a place frees up.
- With class choices, a player who whispers you now gets the place kept for their class (a Druid for a Druid tank
  place, say), read from their Group Finder listing or the whisper; before, they only got a place open to any class.
- When the queue message is too long (many dungeons ticked), you now still queue without your languages instead of
  not queueing at all; you are then grouped with players of any language.
- You are grouped by the language of your game, like in WoW's Group Finder: only with players whose game is in
  your language, unless you tick more languages in Settings → Groups → "Languages you are matched with". Two players
  are only grouped when each takes the other's language. This holds for dungeons, group quests and battlegrounds,
  and WoW's Group Finder searches the same languages. Players on an older version of Forever Groups are still
  grouped with every language.
- The setting "Find players of every language" is gone. Everyone starts with their own language only, also if you
  had it switched on: tick the languages you want in the settings.
- Who is looking and the "looking" and "waiting" counts leave out Forever Groups players whose language you can't be
  grouped with.
- `/fg demo` walks through every screen of Forever Groups with example data. A bar on top of the window, marked
  "Example", first welcomes you, then explains each screen step by step: the part it explains gets a gold outline
  and the rest is darkened. Next and Previous step through it, Done or Skip ends it. Nothing is sent while it
  shows, and it ends by itself in combat or on a loading screen. Settings → Display → "Show the demo" starts it too.
- New players get this demo instead of the old tour, once, the first time the window opens (if something is going
  on then, such as a queue or a group, the next time). `/fg tour` and "Show the tour again" are gone.
- The test commands `/fg preview`, `/fg fake`, `/fg guides`, `/fg slots` and `/fg dryrun` are gone.
- The "Dry run" setting is gone: Forever Groups always whispers and invites the players it picks.
- Class choices and a level limit you set up earlier no longer count when you press Find group with "Join a group":
  when Forever Groups then builds a group for you, it used to apply them unseen (only a Druid could tank, say), so
  players of the role were never invited.
- How many groups were asked to invite you is no longer shown anywhere (status bar, questing card), and how many
  players were invited from the Group Finder shows on the questing card only with `/fg debug on`: Forever Groups
  does this out of sight.
- The saved log keeps more (2000 lines, without the version pings that filled it within minutes), and says why
  players listed for a role that stays open were not invited (outside the levels, another playstyle, …).
- The party chat asking for dungeon quests waits until the group is complete, after "Group complete!", instead of
  coming while invites were still out (so players who joined later missed it).
- With more than one battleground ticked, the Find group button says "2 battlegrounds" instead of their names, which
  ran into the button's own text.
- The icon in the game (minimap button, AddOns list) is now the Forever Groups logo itself.
- The minimap button is a standard LibDBIcon button now, so minimap tools such as Leatrix Plus
  collect and show it properly. It always shows the Forever Groups logo (no more changing eye);
  what Forever Groups is doing, and what the clicks do, is in its tooltip.
- Find questing group with "Join a group" first asks the groups already listed for your quest,
  and only starts a group of its own when there is none to ask.
- The window searches WoW's Group Finder for the tab it opens on: on the Quests tab right away,
  instead of showing "not searched yet" until Refresh. Switching tabs always searches again for
  the new tab.
- The dungeons' header line drops the "Looking now:" label: the counts follow "Dungeons for level …"
  directly.
- Who is looking shows at most 10 groups and 10 players; scroll for the rest.
- Who is looking on the Battlegrounds tab says when the battlegrounds were searched, instead of
  "not searched yet"; scrolling its lists refreshes the battleground results.
- Who is looking on the Quests tab shows only the players and groups in the zones of the quests
  you ticked; the zones for your level only when you have no group quest ticked.
- Questing groups take any mix of roles: two tanks, two healers or only DPS is up to the players
  (dungeon groups stay one tank, one healer and three DPS). A tank and a healer are still
  preferred when they're there.
- Choosing classes or limiting levels as leader works much more reliably: your own class no
  longer uses up one of your wished places, the Group Finder invites, the queue and your own check
  of a proposed group now all count the places the same way (so groups no longer fail to form or
  form against your choices), a group now also forms when players who suit you queued before you,
  and leaders waiting for a class nobody plays no longer hold up everyone else's groups. A choice that doesn't fit in the queue
  message (many dungeons ticked) now says so once instead of breaking later updates, and you still
  queue, without it.
- Limit levels also points out the first player who joins you while you are alone, and your
  default range (Quests tab) is right on the moment you level up.
- A party member whose role can't be set in WoW is now taken over in the role they play.
- Who is looking: the columns are now Roles, Name, Classes, Needs, Lvl, Dungeons and Time, so the
  name follows the roles.
- Who is looking: Groups and Players are both open by default, and what you fold stays folded;
  choosing "Join a group" or "Lead a group" no longer folds or unfolds them.
- Who is looking: a Forever Groups party that chose its classes shows them in the Needs column
  (the class icons per open place, the role for a place open to any class), and its tooltip
  says which classes it wants for which role.
- Who is looking has two tables instead of four: Groups and Players, each with both the
  Forever Groups queue and WoW's Group Finder. A small icon at the right of each row says where
  it comes from (the caption counts the Forever Groups ones); a player in both shows once.
  When the Group Finder was last searched now sits next to Refresh.
- Who is looking: a table with more players than fit gets WoW's own scroll bar, to drag or
  click its arrows; the mouse wheel still scrolls too.
- A player listed in WoW's Group Finder counts only in the roles their class can play: a
  Warlock who ticked tank, healer and DPS shows (and is invited) as DPS only. The same for
  players who apply to your listing.
- Who is looking: a crown before a group's leader and a class icon before a player's name, a
  Classes column with the class icons of a group's members (tank, healer, DPS), and a little more room between the
  Roles, Needs and Name columns. Hovering a group from WoW's Group
  Finder lists everyone in it, tank, healer, DPS: class icon and class in their class colour (the
  leader with a crown and their name) on the left, role and level on the right.
- A player invited from WoW's Group Finder keeps the role they were invited for when WoW
  changes it to their spec's role a few seconds after joining (a Feral druid listed as healer
  became the tank, leaving the group with two tanks): as leader, Forever Groups sets it back.
  A role they also offered in their listing is taken over as their choice, and after two times
  a role they insist on is too.
- Every line Forever Groups says in party chat is now in the log, and so is why the "group
  complete" message was not said.
- As party leader setting up dungeons, your party (and its places) shows under your choices
  instead of at the top, and the list "Party: roles follow each member's role in WoW" is gone:
  hover a member's place to see the roles they are queued for and where those come from. While
  you choose the classes in your party, the class cards show your party, with the same art, and
  the places above them stay away. `/fg preview party` shows the window as the leader of a sample party, to try
  it without one.
- Who is looking says why a player is faded (outside your level limit, or no place left for their
  class): in the table's caption and in the player's tooltip, which also says you can still
  invite them yourself.
- Below level 10, when WoW's Group Finder is not open to you yet, "Other dungeons" stays away and
  the list says dungeons open up at level 10.
- "Looking now" sits on the dungeons' header line while you choose, in place of "· 1 selected"
  (the Find button already counts your dungeons); the window gets a line shorter.
- "Join a group" or "Lead a group": two buttons under the role tiles take the place of the
  "I'd like to lead" tick box, on every tab, with the playstyle (or the battleground group
  size) on the right of the same line; a party leader sees "You lead this party".
- Limit levels (Dungeons and Quests tabs, when you lead): only players from the lowest to the
  highest level you set join your group, for every dungeon or quest you ticked, from the queue
  and from WoW's Group Finder. A ticked dungeon
  the limit leaves nobody for gets a warning. It holds for as long as you look; switched off,
  your levels are kept. The boxes start at the lowest and highest level of the dungeons you
  ticked (on the Quests tab your own level, 3 either way), in grey; a level you type stays put
  until you empty the box. A player who joins outside
  it (after a whisper) is pointed out.
- Choose the classes in your party (Dungeons tab, under "Lead a group" or as party leader):
  switch it on and your group's five places show as cards with the classes you want there by
  name, in their class colour (an open place is a dashed slot with a "+"); each card is a dropdown where you tick the classes you want there by name, in their class colour, for
  example a Mage for one DPS place. Switched off, your
  choices are kept for next time. Forever Groups then only puts players of those classes in your group, from its queue
  and from WoW's Group Finder (invites, applicants; a player who whispers you only gets a place
  open to any class), for as long as you look. Players who
  don't fit show faded in Who is looking. Your choice is kept per character.
- A short tour for new players: on the first login the window opens by itself and points out
  the roles, who is looking now and the Who is looking list, the dungeons and what a dungeon
  row tells you, the tabs and Find group, one at a time (Next or Skip), with the rest of the
  window darkened. Players who used Forever Groups before don't get it; Settings → Display →
  "Show the tour again" and `/fg tour` bring it back for anyone.
- Groups form more reliably when chat messages get lost or arrive late. A lost "accept" no
  longer leaves the leader behind while the others wait for an invite, answers are sent again
  while a group is being proposed, and a proposal that arrives too late keeps your place instead
  of dropping you from the queue.
- A player who left one queue while staying in another no longer lingers in the first one.
- Battleground and quest groups no longer invite into a full party while an earlier invite is
  still open (WoW keeps an invite for a minute); a refused invite goes to the same player later.
- "Find replacement" searches the Group Finder for the run's dungeon.
- After a refused Group Finder search for quests or battlegrounds, the next key press searches
  again instead of waiting half a minute.
- Searching on key presses works again after a /reload during a fight, once the fight ends.
- One error in a part of the addon no longer stops the rest from running.
- "Needed most" no longer marks the only role of a class that plays one (a warlock's DPS).
- Dungeon quests are shared by themselves: in a group for a dungeon, your quests for it go to the
  players who don't have them yet, once each (one Forever Groups player shares a quest several
  have). Settings → Groups → "Share my dungeon quests with players who lack them" turns it off.
  A player who joins later, also while the others are already inside or past a boss, gets them
  too: a share WoW turns down because they are too far away is tried again every 15 s.
  With players in the group who don't have Forever Groups (their quests can't be seen), each
  Forever Groups player asks the party once on coming into the group to share theirs (not after
  seeing a boss die, so not again after a /reload mid-run) ("Anyone have quests for The Deadmines? Please share them with
  the group."; one message for the whole group, editable under Messages).
- Searching another category in WoW's own Group Finder window no longer wipes the dungeon
  groups Forever Groups found.
- A group proposal that could not be sent in time (chat locked during a boss fight) is called
  off quietly, instead of counting everyone in it as gone.
- When a group you asked to invite you leaves the Group Finder, the next group is asked right
  away. A leader whose whisper could not be sent is no longer counted as asked.
- An invite is accepted once, also when several parts of the addon know who sent it.
- Matchmaking does less repeated work on a long queue.

## 0.26.0 (2026-11-14)

- Forever Groups speaks German, Spanish and Russian: the window, tooltips, settings and the chat
  lines for you follow your WoW client's language (English otherwise). Dungeon and battleground
  names come from the client in your language. Whispers and party messages stay English, as the
  player reading them may speak any language. Settings → Display → Language picks one yourself
  (Automatic follows WoW); it shows everywhere after a /reload, which it offers.
- A new logo: the party with the crowned leader in gold on leather, in a ring with stars and
  a ribbon reading "Forever Groups". The icon in game (title bar, status bar, addon list) is
  the same party on a round gold-rimmed coin.
- The role you chose wins over your spec: queued only as healer with a Feral (tank) spec, you
  became the tank a few seconds after the group formed (Deadly Boss Mods sets the role from the
  spec), and Forever Groups went along and looked for another healer. Now Deadly Boss Mods'
  role check is skipped while Forever Groups holds your role, and any other change is set back
  at once; only with several roles ticked may it pick between them. This holds after a /reload
  too.
- Filling a group from the Group Finder no longer stalls on "Your party is full": WoW keeps an
  unanswered invite open for a minute and it takes a place in the party, so the filler waits for
  that place instead of inviting players WoW refuses. The group card shows it: an open place
  holds the player invited for it with the time left ("invited 0:18"), or, once given up on, when
  WoW frees the place ("frees in 0:24"). It also whispers first and invites
  a moment later, so a player who is away (AFK, DND) is passed over instead of invited.
- WoW's Group Finder gives at most 100 results per search, and five dungeons together already
  reached that, so groups for the dungeons you ticked could be missing. Now the dungeons you
  ticked (or queued for) are searched on their own, and the other dungeons of your level just
  after, for the numbers in the window (the very first search covers them all at once, so the
  numbers show right away). WoW allows about two searches per five seconds: Forever Groups keeps
  to that, so its searches are no longer refused, and one that has to wait (or that WoW refused
  anyway) goes out on your next key press or click a few seconds later instead of at the next
  refresh. A player listed for several dungeons counts once. Besides key presses and clicks in
  the world, zooming the camera, using an action button and moving the mouse onto the window
  now refresh the results too. Looking alone with one role, the search asks WoW only
  for groups with a place for that role.
- Ticking roles also sets your roles in WoW's Group Finder.
- On a trial account a message at login says that other Forever Groups players can't see you
  in the queue (WoW doesn't let trial accounts send addon messages); the Group Finder still
  works.
- An ask to a group's leader offers one role, no longer "Healer/DPS": the scarcest the group
  still needs of your roles (tank, then healer, then DPS; when the open places are not known,
  healer, then DPS, then tank), and you join with that role. A leader's "what spec?" gets the
  same role back. The leader's invite whispers name the spec of the role they play.
- Whispers name the spec that fits the role you look for: a Feral druid looking only as healer
  asks as "Restoration Druid (Healer)", no longer as "Feral Druid (Healer)".
- The group card shows every member in their own role: two tanks no longer show one of them as
  the healer.
- The "Filling from the Group Finder" window is gone: filling simply happens (`/fg debug on`
  shows it).
- A Battlegrounds tab next to Dungeons and Quests: the battlegrounds for your level bracket
  (Warsong Gulch from 10, Arathi Basin from 20, Darkspear Islands from 30) with who is looking
  for them: Forever Groups players, and in WoW's Group Finder (only Warsong Gulch is listed
  there) solo players by role and the groups that still have room. Who is looking shows them
  too. Find group there puts you in a new Forever Groups battleground queue, where players
  with the addon form a party (two are enough), and at the same time asks a listed group's
  leader to invite you (and joins); after a minute without either it builds your own group
  from listed players: a party of five or a premade of ten,
  which becomes a raid past five. A premade gets at least two healers (a party one; you count
  when you ticked Healer): those places stay open until healers are found, and the card says
  how many it still looks for. Leaving that group stops it. Then sign it up at a battlemaster;
  the card shows the battleground queue (signed up, wait, ready to enter). A party formed in
  the Forever Groups queue fills on from the Group Finder the same way, and while other Forever
  Groups players wait for the same battleground, places stay open for them. You can wait for a
  dungeon, a quest and a battleground at once: once one forms a group, the others are left,
  also when Find group builds your battleground group from the Group Finder. While it looks,
  the roles and battlegrounds it looks with can't be changed (Stop first).
- Finding a group now simply happens: no more chat lines about asking leaders, inviting players
  from the Group Finder or building your own group, and no "Asking groups to invite you (1
  asked) · own group in 0:24" in the status. You see "In queue" / "Looking for a group", then
  "Group forming" and your group; when you join a group a leader you asked, one line says so:
  "Group found for Ragefire Chasm: you're the Tank."
- The answers of a leader Forever Groups asked for you stay out of your chat too, and when such a
  leader asks back for your level, class or spec ("lvl?", "what spec?"), Forever Groups answers
  for you, unseen (Settings → Messages: "Answer to an asked leader's question"). Whispers from
  anyone else always show.
- A leader's answer is understood in Russian, German, French, Spanish and Portuguese too ("нет",
  "voll", "complet", "да", "ja", "oui", "лвл?", "quel niveau ?"...). Once you're in the leader's
  group, their whispers show again. What a leader answered is in the saved log.
- A Forever Groups tab on WoW's own Group Finder, under its side tabs (and under LFGForever's,
  if you have that): it opens the Forever Groups window.
- `/fg debug on` shows all of it again in chat and in the status (`/fg debug off` hides it);
  everything is always in the saved log for `/fg bugreport`.
- In a group whose leader has no Forever Groups and that still has open places, a "Make me
  leader" button whispers the leader to promote you; once you lead, Forever Groups fills the
  group for you.
- When someone leaves your group, you still get the "Find replacement" popup; new setting
  (Settings → Groups → In the group): "Find a replacement by itself when someone leaves". While
  the run goes on, the window shows the group card with a "Find replacement" button for the open
  place (also after "No" in the popup), no longer the roles, party and dungeon list of a new
  search.
- Back within 15 minutes after a disconnect, you're in the queue again (at the end; within 2
  minutes you keep your place, as before).
- Each dungeon in the list says how much your role is wanted right now: "Tank needed" when
  fewer other tanks are looking than a group needs, next to the groups that need you
  ("3 groups · Healer needed"), or "quiet" when nobody looks; also for the dungeons you didn't
  tick, so you can see where you're wanted. The window is a little wider for it.
- The role tile of the role needed most right now (of those your class can play) says
  "Needed most".
- The group card shows every member with their spec's art (or their class's emblem while the
  spec is not known) and class and spec on one line ("Druid Feral"). A spec that does not play
  the member's role gives way to the one that does: a Feral druid healing shows as Restoration,
  on the card and in the group popup. While the popup asks for your answer the main window
  steps aside, and comes back afterwards if it was open.
- The role tiles show your class: the art of the spec you play each role with (a druid's tank
  tile shows the bear, a priest's healer tile Holy or Discipline), with the role and the spec's
  name at the bottom.
- Playstyle and "I'd like to lead" moved to the line under the role tiles, in place of the tips
  that were there ("Can you play another role too?", "You will most likely play ...").
- The "Your roles" heading is gone: the role tiles come first, right under the tabs.
- The chosen tab (Dungeons or Quests) shows the art of WoW's own Group Finder, and its picture
  runs on into the page below it and fades out. The tab runs into the gold line with rounded
  corners, and that line now is the top edge of the page.

## 0.25.2 (2026-11-13)

- Fixes from a code review: an asked group whose listing can't be read for a moment no longer
  counts as gone (so two leaders aren't asked at once); when the only group's leader says no
  (or it fills up or leaves), your own group is built right away instead of after a minute;
  answers like "no probs", "not full yet" or "we have no tank" are no longer read as a no;
  a leader's answer is matched also when WoW adds the realm to the name, and never taken for
  someone asking to join your group; a questing invite is no longer accepted once Forever
  Groups started inviting players itself; a leader is only kept from being asked again when
  the question was really sent; hiding the whole UI (Alt+Z) no longer closes "Who is looking"
  for good; and the window no longer redraws "Who is looking" twice per update.
- The group card shows the dungeon's picture behind its title, like the group-found popup:
  shaded behind the text and fading into the card, across the window's whole inner panel, with
  the members under it. The member places have rounded corners. Without tabs, the inner panel
  starts right under the title bar.
- No "Connecting..." screen in the window any more: while Forever Groups connects, it shows
  your group or your choices as usual, and in a party no tabs that would disappear a moment
  later. You still see it's connecting: the Find group button reads "Connecting..." until it
  can be pressed, and the dot in the title bar pulses.
- More room between the main window's section headers and their line, so the playstyle box
  and "I'd like to lead" no longer touch it; every header the same.
- The connection moved to the window's title bar: a small dot left of the close button (hover
  for details), with its word only while it isn't simply connected (connecting, a problem, an
  update out). The strip it had above the card is gone when there are no tabs.

## 0.25.1 (2026-11-13)

- The whispers Forever Groups sends for you (asking a leader, before an invite, answers to "heal?")
  no longer show as "To ..." lines in your own chat; the other player still gets them. Answers
  that come back always show. Settings → Messages: "Hide the whispers Forever Groups sends for me".
- Ticking a dungeon that wasn't searched yet searches WoW's Group Finder right away, so "Who is
  looking" and the counts show its players and groups at once; unticking one updates the list
  without a new search. New results show the moment they arrive.
- Main window: while you choose alone, "Your roles" now comes first, with "Looking now" under
  it; the "Not in the queue" / "Not looking for a questing group" line is gone. On both tabs.
- "Who is looking" is now a drawer on the side of the main window instead of a separate window
  behind a small link: it's open by default and follows what you pick in the main window. A tab
  with the Group Finder eye on the window's edge opens and closes it, and it stays the way you
  left it. The "Who is looking »" link is gone; `/fg queue` still opens it.
- Asking groups in WoW's Group Finder to invite you now asks one leader at a time, and the
  next only after 20 seconds without an invite (it used to whisper three leaders within a few
  seconds). Two invites can no longer arrive at once, leaving one leader waiting for nothing.
  The same for group quests.
- It doesn't wait the full 20 seconds when it's clear nothing will come: the next leader is
  asked at once when the group leaves the Group Finder or has no place for your role any more,
  or when the leader whispers a clear no ("sorry, full", "nope"). A leader who whispers yes
  ("sure, sec") gets up to 30 seconds more for the invite, even past the moment Forever Groups
  would start building your own group. Their whisper still shows in your chat as usual.
- When a leader you asked invites you, you join right away instead of having to click the
  invite in time (also after "Request to join" in "Who is looking"). Settings → Joining: "Join
  a group I asked to invite me by itself". Invites from leaders you didn't ask are never
  accepted for you. WoW's role window for that invite is closed for you and your role is set:
  DPS when the group still has a DPS place, else tank, else healer (of the roles you ticked).
- Recently listed groups are asked first; a listing that has been up for half an hour or more
  and still isn't full (often an away leader) comes last.
- A leader who was asked isn't asked again for 15 minutes, also when you queue again or reload.

## 0.25.0 (2026-11-12)

- Fixes: "Request to join" on a questing group in "Who is looking" no longer causes an error
  (it now asks for a quest of yours in that zone). Quest listings are no longer filtered by your
  dungeon playstyle. Questing parties no longer show dungeon roles under Needs. An open "Who is
  looking" switches along when the main window changes page by itself (a group formed, a queue
  left). With "Who is looking" open on the Quests tab, the dungeon queue's Group Finder
  results still refresh. A quest in a zone that wasn't searched shows no counts instead of
  zeros.
- "Who is looking": sorting a table by a column no longer sorts the other tables too; each
  table keeps its own order until you close the game or reload, then it's back to the default.
  A small arrow next to the column a table is sorted by shows the direction (up: A to Z, tank
  first; down: highest level or longest waiting first), instead of the "reversed order" note.
- Playstyle is no longer required: "Any" is the new default and groups you with everyone, so
  more players fit together. The playstyle moved from its own section to a dropdown on the
  "Your roles" header, with WoW's own dropdown button and menu; pick one there (or `/fg style relaxed`, `/fg style any`) to be grouped
  with like-minded players only. A playstyle you picked before is kept. Your own WoW Group
  Finder listing still says Relaxed when you have no preference, since WoW requires one.
- "I'd like to lead" on the roles header: when a group forms with you, you become its leader (a
  party that queues together keeps its own leader). Forever Groups then doesn't ask listed
  groups to invite you; it builds the group for you, with you as leader. The button then reads
  "Find players" ("Find questing players" on the Quests tab). It's set separately for
  dungeons and for group quests.
- "Who is looking" tables fold to one line with a summary ("Groups (18) · 12 need DPS"). By
  default the groups are open and the players folded; with "I'd like to lead" on it's the other
  way round, right away when you tick it. Fold or open one yourself and it stays that way until
  you change "I'd like to lead".
- Group quests get the same overview as dungeons: on the Quests tab, "Looking now", per quest
  who is looking in its zone and the groups there that need you, and "Who is looking »" lists
  the questing queue plus the players and groups listed in WoW's Group Finder (Quests & Zones)
  in those zones and in every zone suggested for your level, also without group quests of your
  own. An open "Who is looking" switches along when you switch tabs.
- "Who is looking" shows a Group Finder listing's note in its tooltip (often which quest a
  group is for), for groups and for solo players who wrote one.
- Next to each dungeon's counts: how many groups in WoW's Group Finder need one of your roles
  ("5 groups", hover for the leaders), and the total in "Looking now" ("14 groups need you").
  Hidden while "I'd like to lead" is on or "Ask groups in WoW's Group Finder to invite me" is
  off, since Forever Groups then builds your own group; "Who is looking" still lists them.
- "Who is looking" has no tabs any more: one framed block per source, Forever Groups (Parties,
  Players) and WoW Group Finder (Groups, Players), each table with its count (an empty one is a
  single line) and the same columns, including a new "Needs" column: the
  places a party or group still has open. A small number on a needed role says how many (2 DPS
  still needed); the tooltip also says how many are in the group. "+3" after a name means the leader
  plus three. Hover a party or group to see who is in it.
- Filling from WoW's Group Finder no longer holds a role for a Forever Groups player who is
  building a group of their own, or when your own group isn't in the queue (e.g. "Fill from
  Group Finder" for your party); the fill window keeps saying which role it leaves to them.

## 0.24.0 (2026-11-12)

- Fake players for testing (`/fg fake`) get made-up names instead of "Fake 1", "Fake 2"…
- Fake players only queue for the dungeons of your level.
- Fake players get a class and spec that fit their roles (a tank fake is a Protection Warrior or
  Paladin), shown in class colours in the popup and in "Who is looking".
- "Who is looking" shows Forever Groups players in their class colour.
- After a test group with fake players the window no longer shows an empty group card under
  "Not in the queue".
- Fake players are always grouped with you: with many fakes, or fakes added before you joined,
  they used to form groups among themselves and no proposal came.
- Right-click a player in "Who is looking" to whisper or invite them.
- "Who is looking" has a Groups tab: groups in WoW's Group Finder for your dungeons, with the
  roles they still need, their size and how long they're listed. Right-click a group to
  request to join (a whisper to the leader asking for an invite) or to whisper the leader.
  The leader's invite is then recognised, with a sound and a note to accept it.
- "Who is looking" opens docked to the right of the main window, moves with it and closes
  with it.
- "Who is looking" is a table: columns Role, Name, Level, Dungeons and Time, for Forever
  Groups players and the Group Finder list alike. Click a column header to sort, again to
  reverse (replaces the sort buttons). A long dungeon list is shortened ("RFC, HoT, RoL, +32").
- Once everyone accepted the proposal you join the group by yourself: the invite from the
  group's leader is accepted for you (no second click). Invites from anyone else never are.
  Settings → Groups → "Join the group by itself once everyone accepted" turns it off.
- Joining by itself also works when the leader's invite arrives before the last Accept reaches
  you, never accepts an invite from a leader whose group is more than 2 minutes old, and marks
  WoW's invite popup accepted so closing it cannot decline.
- A "Request to join" from Who is looking is kept when you press Stop or `/fg leave`, so the
  leader's invite is still recognised, and it no longer delays building your own group.
- `/fg fake` also queues the fakes for dungeons you picked outside your level.
- Who is looking docks on the right side on small screens too; the sort tooltips on the Groups
  tab name the right column; the fallback right-click menu closes when you click elsewhere.
- Setting a role waits for the server: a player who just joined no longer looks like they
  switched roles, which made the addon invite a second healer from the Group Finder.
- Forever Groups players come first: a role that someone with the addon waiting in the queue can
  play is not filled from WoW's Group Finder (also when a Group Finder player declines); the
  Group Finder only fills the other roles, or that role after all if no group forms within 20 s.
- Players who log in see who is looking for a questing group within seconds (the "waiting" counts
  on the Quests tab), instead of after up to 45 seconds.
- Filling from WoW's Group Finder stalls less: results stay usable for 5 minutes instead of 2,
  and while you play they are refreshed every 30 seconds, so a player who declines is replaced
  at once and new listings are seen.
- A Group Finder player who doesn't answer the invite is replaced after 30 seconds instead of
  60 (70 for questing groups).
- The leader sends all invites at once instead of half a second apart, so the group is together
  right after the last Accept.
- The "Group found!" popup shows the dungeon's loading screen as a banner in the style of
  ForeverDungeonJournal's cards (name on a soft dark top, playstyle, level range and your role
  in the corners, a bronze edge): the classic ones and
  Forever's own (Hall of Thanes, Ruins of Lordaeron, Excavation Site, City of Dalaran, Krol'dok
  Stronghold, Blackmaw Hold, Shaper's Terrace), all from the game itself. The Drowned City and
  Alcaz Prison keep the plain look for now.
- A place the leader fills from WoW's Group Finder shows as its own row in the "Group found!"
  popup ("Open · from the Group Finder"), so it always shows five places.
- The "Group found!" popup lists tank, healer, then DPS, with names in class colours, a crown
  on the leader, your own row lit up, spec (or "fake") under each name and "3/5 accepted" next
  to the timer. After you accept, the buttons make way for "Waiting for the others".
- While you wait in one queue the Dungeons/Quests tabs are hidden; a link "Also find a questing
  group »" (or "dungeon group") opens the other one. Waiting in both shows the tabs again.

## 0.23.1 (2026-11-12)

- Also released on Wago.
- A changelog per version, shown with every release.

## 0.23.0 (2026-11-12)

- The hidden channel is now called ForeverGroupsNet; your character leaves the old
  DungeonQueueNet channel once. Older test versions (DungeonQueue) can no longer group with
  this one.
- Shorter README for players.

## 0.22.0 (2026-11-12)

- WoW's Group Finder list also refreshes when you click in the game world (a target, an NPC,
  the ground), not only on key presses. Still at most every 10 seconds and never in combat.

## 0.21.1 (2026-11-12)

- "I'm the {spec}" is no longer added to the "group found" invite and the questing invite.

## 0.21.0 (2026-11-12)

- Settings in one window with tabs: Groups, Messages, Display.
- `/fg messages` opens the Messages tab.

## 0.20.0 (2026-11-12)

- Every whisper and party message can be rewritten (in any language) or turned off, with
  placeholders like {dungeon}, {role} and {spec} and a live preview.

## 0.19.6 (2026-11-12)

- New logo and icon.

## 0.19.2 (2026-11-12)

- Players who whisper about your listed questing group ("heal?") get an invite while their role
  is open.

## 0.19.1 (2026-11-12)

- Tabs come back once the group left the dungeon or the shared quests are turned in.
- Boss counter: a new group or a boss killed again starts a new run; kills in other instances
  no longer count.
- The dungeon and quest searches no longer invite for both at once.
- "Shared quests done, leave the group?" now also shows when members share other quests.
- "You did not accept in time" instead of "You declined" when a proposal ran out.
- Fixes for boss fights (Group Finder list, party chat).

## 0.19.0 (2026-11-11)

- Renamed to Forever Groups. New commands `/fg` and `/forevergroups` (`/dq` still works).

## 0.18.0 (2026-11-11)

- Status bar icons to share your quests and to fold out the quest progress under the bar
  (replaces the separate progress window).

## 0.17.0 (2026-11-11)

- New status bar: addon icon, full dungeon name and a progress line (bosses or players found).

## 0.16.x (2026-11-11)

- Specs of party members without the addon, read by inspecting them out of combat.
- Bosses shown as "4/7 bosses".
- No more Lua errors during boss fights.

## 0.15.x (2026-11-11)

- The group card stays inside the dungeon, with the status bar.
- See where everyone is: "inside" or the distance to the entrance.
- "no addon" for players without Forever Groups.
- The Dungeons/Quests tabs hide while you're in a group.

## 0.14 and earlier

- First test versions (as DungeonQueue): dungeon and questing queues, playstyles, WoW Group
  Finder support, group card, quest sharing and progress.
