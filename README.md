<p align="center"><img src="media/logo-400.png" width="160" alt="Forever Groups logo"></p>

# Forever Groups

**Pick a role, get a group.** Forever Groups finds groups for dungeons, group quests and battlegrounds on WoW
Forever, and does the inviting, whispering and role-setting for you.

<p align="center">
  <img src="media/screenshots/main-window.png" width="420" alt="The Forever Groups window: your roles on the left, the dungeons in the middle and who is looking on the right">
  <img src="media/screenshots/group-found.png" width="320" alt="Group found: the dungeon, the five players and who accepted">
</p>

## How it works

Tick the roles you can play, pick the dungeons you'd like to run and press **Find group**. Forever Groups looks at
other Forever Groups players and at WoW's own Group Finder, and puts together the best group it can from who is
around right now. When it's ready, everyone gets a short popup to accept, and you're in.

The other players don't need the addon: anyone listed in the Group Finder can be found and invited too. The more
people use it, though, the faster groups form.

## What you get

- **Dungeons**, one or more at a time, solo or with your party.
- **Group quests**: the group and elite quests in your log, and the ones nearby you could still pick up; pick one
  at a time. Forever Groups players on the same quest are matched with you; otherwise you're listed in the quest's zone, with the quest
  in your note (required for quests).
- **Raids** (beta): join or lead a raid group for Upper Blackrock Spire, Barrow Deeps, Hyjal Summit or Onyxia's
  Lair, sorted by size, with your lockout and the bosses at a glance. Leading, you plan how many tanks, healers and
  DPS (or how many of each class) the raid takes, and Forever Groups invites players from WoW's Group Finder who fit.
  In the raid you see its bosses and groups, and the leader hands out the loot by your rules: master loot, soft
  reserves (locked once the first boss is down), main spec before off spec and +1 per item, with the rolls, the
  winner and why in the window.
- **Battlegrounds**: team up for Warsong Gulch, Arathi Basin and Darkspear Islands, from a party of five to a
  full premade.
- **Join or lead**: join a group, or lead one and choose the classes and levels you want.
- **A note on your listing**: tell the Group Finder what you're after ("MS > OS", the quest you're doing).
- **Good groups, not just fast ones**: a mix of classes, players close to the dungeon and close to your level.
  Leading, tick "Nearby only" to invite only players close to the dungeon.
- **Who is looking**: see who's searching for the same dungeons, and whisper, invite or ask to join with a
  right-click. Each player shows how many zones they are from your dungeon (a coloured location pin), and each group where its leader is. Groups
  and players show the note on their Group Finder listing. While your group fills, a player who declined your
  invite says so ("Declined", or "No answer" when it ran out), until a new group is built.
  Who posts in WoW's LookingForGroup channel for your dungeon, raid or quest shows too (read without
  it showing in your chat), and a group whose post wants your role is asked when you join.
- **In the dungeon**: everyone's item level, who's still on the way, the bosses ticked off as they die, and your quests. If someone leaves,
  one click finds a replacement.
- **Next dungeon**: had a good run? Keep the group and go again.
- **Your language**: English, German, Spanish and Russian. Every whisper it sends can be rewritten or turned off.

<p align="center">
  <img src="media/screenshots/who-is-looking.png" width="420" alt="Who is looking: the players and groups searching for your dungeons">
  <img src="media/screenshots/group-card.png" width="420" alt="In the group: where everyone is, their quests and the dungeon's bosses">
</p>

## Getting started

1. Install it from CurseForge, Wago or WoWInterface. The first time you log in, a short tour shows you around.
2. Type `/fg`, click the minimap button, or open the Forever Groups tab in WoW's Group Finder.
3. Tick your roles and dungeons and press **Find group**.

`/fg help` lists all commands.

## Questions

**Will it spam people?**
No. It only contacts players listed for the same dungeon or quest: a short whisper before an invite, or a question
to one group leader at a time. None of it clutters your chat, and you can change or turn off every message.

**Is there a server behind it?**
No, everything happens in game. Forever Groups players find each other through a hidden addon channel, and everyone
else through WoW's Group Finder. If the channel ever stops working, the addon keeps going through the Group Finder.

**Does it work with a controller?**
Yes, also with WoW's Gamepad UI on.

## Feedback and support

Found a bug or have an idea? [Open an issue](https://github.com/julianklumpers/wow-forever-groups/issues) and paste
the text from `/fg bugreport`.

If Forever Groups saves you some time, you can buy me a coffee:

<a href="https://ko-fi.com/julianklumpers43513"><img height="36" src="https://storage.ko-fi.com/cdn/kofi2.png?v=6" alt="Buy me a coffee at ko-fi.com"></a>

## Credits

- Dungeon entrances, bosses and dungeon quests are based on the ForeverDungeonJournal addon by Exehn. The names of
  rare bosses and the bosses of Hyjal Summit come from the OneForAll addon (which has the raid's from wowtbc.gg's
  Forever loot tables) and the raids' loading screens in the game (which picture and where it sits in the file);
  the picture of Barrow Deeps is OneForAll's own (GPL-3.0); the loot of Upper Blackrock Spire and Onyxia's Lair
  (to reserve) also comes from OneForAll's data (foreverchanges.pro and wowtbc.gg loot tables);
  Onyxia's entrance from the Forever QuestieDB.
- The group quests outside dungeons and Onyxia's attunement chain come from the Forever QuestieDB, the database of the Questie addon, by Muehe,
  TheCrux (BreakBB), Drejjmit, Dyaxler, Cheeq, TechnoHunter, Yttrium and everyone else who worked on it.
- The minimap button uses LibDBIcon-1.0, LibDataBroker-1.1, CallbackHandler-1.0 and LibStub (see
  `libs/README.md`).
- The fonts are Barlow Semi Condensed and Inter Tight, under the SIL Open Font License (see `media/fonts/`).

For developers: how it works inside, the tests and releases are in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## License

[MIT](LICENSE), except `core/groupquestdata.lua`, which holds the Questie data and is under the GPL-3.0.
