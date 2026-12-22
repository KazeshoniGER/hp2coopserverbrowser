# Changelog

What is new for players in each release. `release.bat` takes the sections of all versions since the last release as the release notes on GitHub, so each section lists only what changed since the version before, in plain words.

## 0.1.10

- **Bars and doors that shut behind you now wait for both of you.** They used to shut as soon as one player came near, sometimes in front of both (as at the Whomping Willow after freeing Ron). Now they shut when you are both through. If the second player does not follow within 30 seconds, they shut and that player is brought to the other.
- **"Last save" keeps you together.** After loading a save, both games took each other for being on different maps: you did not see each other and cutscenes played for each alone. Fixed.
- **Flying car:** when the car crashes, is struck or is seen, both now see it happen, load the save and fly on. Before, the watcher was left hanging. Reaching the end of the flight no longer makes the watcher's game load the last save by mistake.
- **Asked for the last save by mistake?** *Unstuck* or *To <partner>* now takes the request back.
- Host and guest need this same version.

## 0.1.9

- **Works from folders with spaces in their name**, such as `C:\Program Files (x86)\EA Games\Harry Potter und die Kammer des Schreckens`. Before, preparing the characters stopped there with "Extended Mod classes: exit status 1".
- **Works for Windows user names with special letters** (ä, ş, Cyrillic ...).
- **No more black window**: the launcher shows only its own window and ends when you close it. If a game is still running, it keeps the connection and ends together with the game; start the launcher again to get its window back.
- When the launcher may not write into the game folder, it now says so and what to do. If preparing the characters fails, it shows the real reason.

## 0.1.8

- **The host decides for enemies.** Each enemy runs in one game only, chosen by the host (the player nearer to it; the one still standing when the other is unconscious). Spells in the other game show their hit but do no damage there, so an enemy no longer loses health twice or dies in one game only.
- **Enemies look and act the same in both games.** In the game that does not run an enemy it no longer thinks for itself: it stands, turns, moves and attacks exactly as in the game that runs it, against the same player.
- **Enemy shots fly in both games**: fire from fire crabs, spikes, Bowtruckle twigs, poison clouds and a Horklump's head take the same path for both, and a snail leaves its trail in both games. They hurt whoever they hit in each game, so you also get hit when you walk into a shot meant for your partner.
- **Small talk no longer stops anyone**: lines someone says while you walk on (no camera, Harry is not held) play in each game as they come, without waiting for the partner.
- **The Whomping Willow strikes the same in both games**: the host paces its roots, they hit the ground at the same moment for both, whoever stands near them.
- **Much less delay between the games**: the messages of a frame now travel as one packet. Before, they queued up in the game until spells, pickups and moves showed up a second or two late, even on the same PC.
- **What a chest, jar, box or defeated enemy drops is the same in both games**: the host's game chooses how many, which colour and where they fly. Whoever picks one up takes it in both games, so each bean and each piece of Wiggentree bark counts once for both.
- **A possible crash after saving is fixed**: the co-op mod could still look for things that were already gone from the map (a collected bean, a defeated enemy, a spell that has flown).
- **Chapter starts give exactly the spells learned before**: Skurge is no longer there before its lesson in chapter 5, Spongify no longer before its lesson in chapter 13.
- Waiting for the partner at a cutscene while pulling yourself up a ledge no longer lets you glide on.
- **Safer against a modified game on the other side**: a partner can no longer fill your game with things, cast monsters' spells, flood your screen with messages or give enemies endless health.
- Host and guest need version 0.1.8 or newer to play together.

## 0.1.7

- The co-op now builds on the **HP2 PC Extended Mod** with its three add-ons (AdvFC, Adv4, Adv10) and Cut & Restored Maps. Every player needs them installed; the README shows the order, *Options* links to the mod's page. Host and guest need the same Extended version with the same add-ons; the lobby list and joining say what differs.
- **The flying car** works like duels and Quidditch: both choose in the ESC menu who flies, the other watches live through the flyer's camera, with the car's moves, boost, damage, Muggle-sighting bar, lightning and cutscenes. After a crash the same player flies on without a new vote.
- The car is no longer replaced by your character, and your partner no longer stands in the air during the flight.
- In the flying car and on the broom the partner's health is no longer shown, since the game shows none of your own there.
- The sparks at the wand tip while someone aims (holding the mouse button) are now visible in the partner's game too.
- Host and guest need version 0.1.7 or newer to play together.

## 0.1.6

- Doors, lifts, the moving staircases, platforms and pushed crates are the same in both games. Whoever moves one moves it for both, and whoever stands on it rides along in the partner's game too.
- Your partner's figure presses plates, opens doors and calls lifts in your game as well, as if you had walked there yourself.
- Enemies are the same in both games: each one is run by the player nearer to it, and the other game shows it at the same place. An enemy one of you defeats is gone for both.
- *To <partner>* also works while you lie unconscious: you are put beside your partner, still unconscious, so they can revive you.
- If you fall somewhere your partner cannot reach you (deep down, into water or a harmful zone) while unconscious, you are brought to your partner after 4 s.
- Host and guest need version 0.1.6 or newer to play together.

## 0.1.5

- After a level change, the first cutscene waits until both games are connected again. Before, the guest's game sometimes played it alone, and the host was left with a black screen.
- Short camera cuts without dialogue (a door opens, a platform comes down) no longer make anyone wait. Both games show them at the same moment.
- Learning a spell (the arrow game): whoever finishes first waits until the partner has finished too, then both watch the end together. Before, the partner's lesson was cut short and the spell was missing.
- Spells one player has learned are learned by both. A spell that went missing in an earlier session comes back as soon as you play together again.
- *To <partner>* also works while you wait frozen at a cutscene for your partner. The cutscene then starts where your partner is.

## 0.1.4

- If the host has a newer launcher, the message when joining now tells you to click *Update now* at the top.

## 0.1.3

- The launcher now looks for a new version at start and every 30 minutes. When one is ready, the bar at the top has an *Update now* button: one click and it updates itself.
- In *Options*, *Check now* turns into *Install version …* as soon as a new version is found. One click installs it, without asking again.
- After an update, the new launcher says in green which version you now have.

## 0.1.2

- When a new version is ready, a bar across the top of the launcher says so. One click installs it.
- The launcher also looks for a new version every 6 hours while it stays open, not only at start.
- The bottom line shows who made the launcher and which version you have.

## 0.1.1

- Updates now come from GitHub. If you still have 0.1.0, download this version once by hand; after that the launcher updates itself.

## 0.1.0

- First release.
