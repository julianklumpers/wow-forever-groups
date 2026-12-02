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

- **Dungeons**, one or more at a time, solo or with your party. Upper Blackrock Spire works with ten players.
- **Group quests**: the group and elite quests in your log, and the ones nearby you could still pick up.
- **Battlegrounds** (beta): team up for Warsong Gulch, Arathi Basin and Darkspear Islands, from a party of five to a
  full premade.
- **Join or lead**: join a group, or lead one and choose the classes and levels you want.
- **Good groups, not just fast ones**: a mix of classes, players close to the dungeon and close to your level.
- **Who is looking**: see who's searching for the same dungeons, and whisper, invite or ask to join with a
  right-click.
- **In the dungeon**: who's still on the way, the bosses ticked off as they die, and your quests. If someone leaves,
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
  rare bosses come from the OneForAll addon.
- The group quests outside dungeons come from the Forever QuestieDB, the database of the Questie addon, by Muehe,
  TheCrux (BreakBB), Drejjmit, Dyaxler, Cheeq, TechnoHunter, Yttrium and everyone else who worked on it.
- The minimap button uses LibDBIcon-1.0, LibDataBroker-1.1, CallbackHandler-1.0 and LibStub (see
  `libs/README.md`).
- The fonts are Barlow Semi Condensed and Inter Tight, under the SIL Open Font License (see `media/fonts/`).

For developers: how it works inside, the tests and releases are in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## License

[MIT](LICENSE), except `core/groupquestdata.lua`, which holds the Questie data and is under the GPL-3.0.
