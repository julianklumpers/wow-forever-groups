# Release notes

## 0.39.0 (2026-12-24)

### New

- **Nearby only:** leading a dungeon group, tick it next to Limit levels and Forever Groups only invites
  players in the dungeon's zone or a zone next to it.

### Fixed

- **Tanks stay tanks:** when someone leaves, your tank is no longer turned into a DPS while Forever Groups invites
  another tank.

The full list of changes is in
[CHANGELOG.md](https://github.com/julianklumpers/wow-forever-groups/blob/main/CHANGELOG.md).

## 0.38.3 (2026-12-16)

### Fixed

- **Notes stay:** a group's or player's note in Who is looking no longer disappears when the list refreshes by itself.

The full list of changes is in
[CHANGELOG.md](https://github.com/julianklumpers/wow-forever-groups/blob/main/CHANGELOG.md).

## 0.38.2 (2026-12-14)

### Improved

- **Joining a group:** Forever Groups looks for an existing group for 1 minute, also as DPS, before it starts its own.
- **Waypoints only when you want them:** a complete group no longer replaces your waypoint with the dungeon's
  entrance, and Forever Groups no longer asks you to share the entrance in party chat. Click Waypoint to entrance
  when you want it.

The full list of changes is in
[CHANGELOG.md](https://github.com/julianklumpers/wow-forever-groups/blob/main/CHANGELOG.md).

## 0.38.1 (2026-12-11)

### Improved

- **Who declined:** while your group fills, Who is looking shows who declined your invite or didn't answer it. Hover
  them to see when, and whether Forever Groups invites them again. A new group starts with a clean slate.

### Fixed

- **The Stockade for the Alliance:** it shows its levels and finds groups in WoW's Group Finder, like every other
  dungeon.
- **Stratholme replacements:** a replacement for a Stratholme group is found for the wing the group is doing, not
  always for Living.
- **Who left stays out:** someone who left your group is not invited again during that run, also when they queue
  again. Invite back still works, and a new group starts with a clean slate.

The full list of changes is in
[CHANGELOG.md](https://github.com/julianklumpers/wow-forever-groups/blob/main/CHANGELOG.md).

## 0.38.0 (2026-12-10)

### New

- **Notes in Who is looking:** groups and players show the note on their Group Finder listing, without hovering.
- **LookingForGroup chat:** groups and players posting in WoW's LookingForGroup channel for your dungeon, raid or
  quest now show in Who is looking, with a chat icon and their post. Joining, Forever Groups asks a group whose post
  wants your role, as it does for the Group Finder. Forever Groups reads the channel without it showing in your
  chat; turn it off in the settings.
- **Who is looking:** see how many zones each player is from your dungeon (or "far" on another continent), and on a
  group's card the zone its leader is in. Hover a player for the zone's name.
- **Item levels:** see the item level of everyone in your party (top right on their portrait) and your raid (per
  player, per group and the raid's average). Leading a raid, the planner shows who joined on their spot, with their
  item level. Hover someone for theirs.

### Improved

- **Joining a group:** Forever Groups tries longer to get you into an existing group before it starts its own: 2
  minutes as DPS, 1 minute as a tank or healer. Groups that list in that time are asked too, and a leader who missed
  your whisper is asked again after 5 minutes.

### Fixed

- **Raid groups in the Group Finder:** now that the raids are open, groups listed for Barrow Deeps, Hyjal Summit and
  Onyxia's Lair are found under their own raid.

The full list of changes is in
[CHANGELOG.md](https://github.com/julianklumpers/wow-forever-groups/blob/main/CHANGELOG.md).

## 0.37.0 (2026-12-08)

### New

- **Raids (beta):** a Raids tab for Upper Blackrock Spire, Barrow Deeps, Hyjal Summit and Onyxia's Lair, sorted by
  size. Pick a raid and your role, and Find group gets you into a raid group. Upper Blackrock Spire moved here from
  the Dungeons tab and works right away. Leading? Plan your tanks, healers and DPS (or classes) and Create group
  invites players who fit. The other raids work from 9 December, when they open. Not attuned for Onyxia yet?
  The tab walks you through the quest chain to the Drakefire Amulet, step by step and quest by quest (what you
  turned in is ticked off), with a button per step that finds a group for its dungeon or elite quests at once.
- **Dungeons tab:** a new look in line with the Raids tab: a card per dungeon with its picture, how its level suits
  you and a button that folds its quests open.
- **In the raid:** the Raids tab shows your raid's bosses, groups and loot. The leader hands out the loot by the
  rules chosen at Create group: master loot, soft reserves, main spec before off spec and +1 per item. Rolls, the
  winner and why show in the window; players with Forever Groups reserve items (until the first boss is down) and
  roll with one click.
- **Note on your listing:** type a note in the left column (like "MS > OS" or the quest you're doing) and it shows
  on your group's listing in WoW's Group Finder.

### Improved

- **Battlegrounds:** out of beta.
- **Quests:** Forever Groups no longer invites random players from a quest's zone, who were often doing other
  quests. Players with Forever Groups on the same quest are still matched with you; otherwise you're listed in the
  zone, and players who apply or whisper you are invited. The note is now required on the Quests tab: type the
  quest in it before you search. You now pick one quest at a time, so your listing, note and match are all about
  the same quest.

### Fixed

- **Who is looking:** after a quick switch between tabs the list of the Dungeons tab could stay empty ("0:00 ago")
  until you clicked Refresh.
- **Quests:** the player cards of your questing group are wide again, so names and quest progress are no
  longer cut off.
- **Battlegrounds:** a listed player no longer gets the invite whisper over and over while your premade is full.
- **Filling a group:** a tank or healer of a class your group already has is invited after 1 minute instead of 5,
  so a scarce healer is no longer missed while the addon waits for another class.
- **Group Finder:** a group's note no longer shows as "Unknown" when you hover it.
- **Your group:** party members with Forever Groups who were in your party before you started filling it now see
  the group, its entrance and quests, and you see where they are instead of "Unknown".
- **Your group:** a group that went into the dungeon before it was full no longer says "Left the group" and
  "Finding replacements" for its open spots: nobody left them.
- **Roles:** a DPS player with a tank spec is no longer set to DPS over and over during the run. WoW still shows
  them with a tank icon in its party frames; Forever Groups shows the role they joined as.

The full list of changes is in
[CHANGELOG.md](https://github.com/julianklumpers/wow-forever-groups/blob/main/CHANGELOG.md).

## 0.36.2 (2026-12-03)

### Fixed

- **Roles:** inviting while you're fighting no longer leaves you with four DPS or blocked-action errors; the roles
  are set the moment the fight is over.
- **Group Finder:** a tank or healer listed for that role only is no longer invited as DPS.
- **Group Finder:** works also while WoW refuses the Forever Groups channel; before, Find group did nothing then.
- **Battlegrounds:** a premade no longer gets stuck at 4 players, keeps filling after a /reload, and no longer makes
  the game stutter with 15 places.
- **Questing groups:** members see their group on the Quests tab, and a /reload no longer ends the search.
- **Whispers:** a player promised a place gets it, for the right dungeon and a role their class plays.
- **German, Spanish and Russian:** the dungeon you are in is recognised, and more messages are translated.

## 0.36.1 (2026-12-03)

### Fixed

- **Roles:** a player invited while fighting keeps the role they were invited for, so the group no longer fills up
  with the wrong roles.

## 0.36.0 (2026-12-02)

### Improved

- **Quick tracker** is a little smaller and starts with its quests folded in, so it is less in the way.
- **Quick tracker:** quests that only unlock a dungeon quest (like Raptor Horns) no longer show up as something to
  do in the dungeon.

### Fixed

- **Who is looking:** ticking or unticking a dungeon searches right away, so the list no longer stays empty for a
  few seconds.
- **Far-away players:** after a long search, a player far from the dungeon is invited right away instead of
  waiting again for someone closer.
- **Who is looking:** a group listed for several dungeons now shows the dungeon you are looking for.

## 0.35.2 (2026-12-01)

### Improved

- **Quick tracker:** closing it hides it for this run only; your next dungeon brings it back.

### Fixed

- **Battlegrounds:** no more blocked-action errors in BugSack; the channel is joined again once you leave.

The full list of changes is in
[CHANGELOG.md](https://github.com/julianklumpers/wow-forever-groups/blob/main/CHANGELOG.md).

## 0.35.1 (2026-11-30)

### Fixed

- **Controller players:** the dropdowns no longer block the controller's interact button with WoW's Gamepad UI on.

The full list of changes is in
[CHANGELOG.md](https://github.com/julianklumpers/wow-forever-groups/blob/main/CHANGELOG.md).

## 0.35.0 (2026-11-30)

### New

- **What's new** shows the top changes once after each update (`/fg changelog` opens it again).
- **"Group found" popup** in the new look, with round portraits and who accepted.

### Improved

- The demo (`/fg demo`) shows the new features.

### Fixed

- Russian titles and buttons show their letters again instead of blocks.

The full list of changes is in
[CHANGELOG.md](https://github.com/julianklumpers/wow-forever-groups/blob/main/CHANGELOG.md).

## 0.34.0 (2026-11-30)

### New

- **A new window.** One window with your settings on the left, the dungeon list in the middle and Who is looking on
  the right. Drag the bottom right corner to resize it.
- **Your group at a glance.** Round portraits for every place, with each player's state: Searching, Invited, At
  entrance, Far away, Left the group.
- **Bosses.** Once your group is complete, the dungeon's bosses are listed and ticked off as you kill them.
- **Quick tracker.** A small panel for your search and, inside the dungeon, your group, bosses and quests.
- **Dungeon quests.** Fold a dungeon open to see the quests you can still pick up, with a waypoint to each quest
  giver.
- **Upper Blackrock Spire with ten players.** Upper Blackrock Spire is searched on its own: two tanks, two healers,
  five DPS, and one place you set to healer or DPS.
- **Next dungeon.** After a run, keep your group and pick another dungeon, or the same one again.
- **Battleground groups.** As the leader, choose the role and classes for each place.
- **Questing groups.** Five places with class choices. Whispers link the quest, and new players get a welcome in
  party chat.
- **Settings** open from the gear in the title bar and are sorted by subject.

### Improved

- When you lead with several roles ticked, Forever Groups puts you in the role the group needs.
- Whispers in Russian, German, French, Spanish and Portuguese are understood.
- The invites wait a little for players close to the dungeon before taking someone far away.
- Quest levels are coloured as in WoW.

### Fixed

- WoW can move you to another server when you join a group. When that happens, the Forever Groups channel stops
  working. Forever Groups now notices this and keeps finding groups through WoW's Group Finder.
- Filling a group no longer stops after "Your party is full" or a /reload.
- Accepting an invite early no longer breaks the group up for everyone.
- Your place in the queue survives a /reload.
- Rare bosses no longer count toward a run's bosses. Blackfathom Deeps counts 6 bosses.

The full list of changes is in
[CHANGELOG.md](https://github.com/julianklumpers/wow-forever-groups/blob/main/CHANGELOG.md).
