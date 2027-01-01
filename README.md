# HP2 Coop Launcher

Lobby browser and online connection for the co-op mode of **Harry Potter and the Chamber of Secrets (PC, 2002)**.

> Unofficial, non-commercial fan project, not affiliated with EA or Warner Bros. You need your own copy of the game; no game files are included. See [Legal notice](#legal-notice).

Start it → pick your name → **Solo**, **Host game** or **Join game** → play together.
No port forwarding, no IP addresses to type in, no router settings. Connections are peer-to-peer, so the other player can see your IP address (see [Security](#security)).

- Main menu: Solo · Host game · Join game · Profile · Options · Quit (plus *Rejoin* after a drop-out). A bar across the top of every page announces a new version; the bottom line shows who made the launcher and its version. *What's new?* at the top lists the changes of the last 10 versions (from `CHANGELOG.md`, built into the launcher).
- Lobby browser with lobby name, host and player count
- Lobby password; hosting without one asks again first, because then anyone can join and see your IP address
- Player name is set once (Profile)
- Character choice in your profile and in the lobby: 36 characters (Harry, Ron, Hermione, Ginny, the Weasley twins, Percy, Oliver, Draco, Draconia, Crabbe, Goyle, the Slytherin prefect, Lucius, Tom Riddle twice, Dumbledore, McGonagall, Snape, Lockhart, Sprout, Pomfrey, Flitwick, Filch, Hagrid, the ghosts Myrtle, Nick, the Fat Friar, the Bloody Baron and the Pink Lady, Dobby, Peeves and students), with a 3D preview that shows the character standing with its wand. In the game you play as the chosen character, with Harry's movements on the character's own skeleton (the mouth stays closed, Harry's lip movements do not fit other faces) and a wand in the right hand, a bigger one for grown-ups; your partner sees it too. A character the partner's game does not know is shown as Harry.
- Interface in English (default), German, French, Spanish, Italian, Polish, Portuguese, Dutch and Simplified Chinese. The choice is saved locally.
- The game's text follows the launcher language if your copy of the game has that text (otherwise English, then its installed language). Voices always stay in the language your copy has, so none go missing (e.g. English text with German voices). The co-op messages always follow the launcher language: they use Unreal's own localization: the mod reads them with `Localize()` from its own files `System\HP2Coop.<ext>`, which the launcher writes into each game copy for the text language the game runs with, plus English in `HP2Coop.int` as the engine's fallback. For Chinese the game's own fonts have no characters, so the mod draws these messages with a Windows font. A file the launcher did not write is never overwritten.
- **Your character's voice:** Harry's lines, spells, jumps and cries of pain sound higher or lower to match the character (girl, woman or man), always at the normal speed. A slider in the profile and in the lobby moves it by up to six half tones either way, with a button to listen; the partner hears it, too. The launcher makes these sounds on your PC from your own copy of the game at the start; the other characters have no spell or jump sounds of their own in the game.
- Solo and the lobby host pick the start with two buttons: Campaign (new game, chapters; for the host also the shared saves) or Custom map (extra maps in the game's Maps folder).
- Small talks hold nobody up, whoever sets them off: in a scene of a few seconds with at most three lines, that saves nothing and starts no lesson, duel or map change, both of you keep walking. It runs in both games at the same moment, the figures speak and move and doors open, but neither character nor camera is taken. A short look at something is treated the same: both hear it, nobody loses the view. Only a scene that sends its player back (caught sneaking) plays as it is for the one who was caught.
- All other cutscenes play in both games together, and at once: when one of you reaches a cutscene, the partner's game puts them beside that player and both watch it (at the last star of a challenge: at the star). If the partner is unconscious, the cutscene wakes them. Every cutscene, also each one of a chain and the ones at a level start, starts in both games at the same moment: both games get ready at it, the host gives the go and starts half a ping later. Whoever is ready first waits frozen; without an answer the cutscene plays alone after 10 s (25 s after a level change, up to 60 s while the partner is still in another cutscene, up to 5 minutes while the partner is still learning a spell). After a level change a cutscene also waits while the partner's game connects again (up to 25 s). Short camera cuts (no dialogue file, nobody speaks, no save or objective, Harry is not walked anywhere: a door opens, a platform comes down) hold nobody: they play at once, and the partner's game plays them at the same moment without moving the partner. Small talk that takes neither Harry nor the camera (someone says a line while you walk on) holds nobody either: each game plays it as it comes, nobody waits for anyone. Only a cutscene name is sent; the game plays only cutscenes of its own current map that are still allowed to play. The scenes that start together with a level (one sets the hall up, another one talks) also run side by side, as in the original game; one that plays on in the background without holding a player keeps no other scene waiting. If both walk into different cutscenes at the same time, one of them plays for both; the cutscene a player walked into meanwhile is not played afterwards (the other one may have moved the story on), walking into it again plays it if it still can. The result cutscenes of a duel, a Quidditch match and the Quidditch trench run are never started from the partner's game: in a duel or match only one player plays (see *Duels and Quidditch*), and the watcher's game ends its match with the player's result itself.
- One world for both: doors, lifts, the moving staircases, platforms and pushed crates move the same in both games (whoever moves one moves it for both; the newer change wins, at a tie the host's). Vines, webs, slime and spell signs cleared by one are cleared for both, and secret areas found count for both. Puzzles with several switches, steps that follow one another, creatures to defeat or gnomes to throw out count what either player does, the countdown and the points of a challenge run together, and what a trap or a trigger lets appear (creatures, beans) appears in both games. The partner's figure also uses your triggers: pressure plates, lift calls and doors fire in your game too. Triggers that change the level, start a cutscene (those have their own sync), save, or only concern the one standing there (music, hints, views, map parts hidden around a player) are left out. Enemies: the host decides which game runs each one (the player nearer to it, or the one still standing when the other is unconscious). That game moves it, hits it and lets it die; in the other game it is a copy that does not think for itself: it stands, turns and moves where it is in that game and plays the same animation, so both see it attack the same player. What it shoots or throws (fire, spikes, twigs, poison clouds, a Horklump's head) flies in both games on the same path, and a snail's copy leaves its trail; the arms of a Tentacula strike, lie stunned and are cut off in both games, and a spiky plant that has shot stands bare in both; in each game it hurts the player it hits there, so walking into a shot meant for the partner hurts you too. Spells hit the copy with their effects but without damage (the damage is done once, where it runs). When the host gives an enemy back to your game, it goes on with what it was doing, with the hits it still takes; a crab on its back, a stunned gnome or one in somebody's hand stays with the game that runs it until it is up again. Either of you can pick up a stunned gnome or imp or a Horklump's head, whichever game runs it: the other one sees it in your hand, sees it fly, and it lands, bursts and knocks others over in both games (if both reach for it at once, the host has it). Spongify pads are switched on for both, each web that holds Aragog counts once, Goyle sleeps equally deep in both games, and sellers have the same stock left. One defeated in either game is gone in both. The bosses (Peeves, Aragog, the Basilisk) work the same way, only that the host gives them to one player and then to the other, and every hit counts. The guards in the Slytherin common room are shared like enemies: caught is caught for both. Spiders come out of their nests only in the host's game, and the guest's makes the same ones. So do the people and animals who walk about the castle: both games walk them along the same path and the guest's catches up with the host's; what somebody says when bumped into is the same in both. The Whomping Willow is paced by the host: each root strikes in both games at the same moment, for whichever player is near, and hurts the player of each game where he stands.
- Spells: what one player has learned in a lesson, both have. The games tell each other their spell books (only the seven lesson spells, as numbers), and a missing one is added.
- At 0 health in co-op you lie unconscious instead of loading a save game. The host decides in the lobby whether the partner can revive you: hold a spell on you for 4 s, release, and when it hits you get up with 30 % health; otherwise you get up when either player's next cutscene starts, beside the partner (50 % health; 30 % when reviving is on, since you could have been revived anyway). Whoever fell too deep to be reached, or was knocked out by a door that came down on them, is put beside the partner. Both unconscious: as in the solo game, the last save is loaded, in both games, and both start with 30 % health. Saves are shared: a save book (or a new level) saves both games. Dying in a boss fight loads the save for both, so the whole fight starts again. In solo everything works as in the original game.
- **Doors that shut behind you** (and lifts that go one way only) wait until both players are through, on every map. If the second one does not follow within 3 minutes, it shuts and that player is brought to the other. Who rides a lift stays on it; nobody is placed under a moving lift or off the edge of a platform. The mod finds these doors by measuring whether a move blocks a doorway, so it needs no list and works on custom maps too.
- **Unstuck** (ESC menu, co-op only): round buttons on the right. *Unstuck* puts you back where you stood safely a few seconds ago; *To <partner>* puts you beside your partner (same level, not in a boss fight; also while you lie unconscious, so the partner can revive you). Unconscious and fallen where the partner cannot come (far below them, in water or a harmful zone), you are brought beside them after 4 s. **Doors that shut for good:** many maps drop bars behind the player. In co-op they wait until you are both through, at most 30 s after the first of you (60 s if nobody goes through). What a creature, a spell or a lock sets in motion is part of a puzzle and never waits. Scales with two platforms go by who stands where: both players on one side, it goes down; one on each, it stands level. If they then shut with one of you outside, that player is put beside the other; if any other door shuts in front of the very player who set it off, that player is put behind it. Each game follows its own player's way and tells the other only on which side of that door it ended; each door moves a player once at most. Parts of a level that the map shows or hides as you walk (such as the Whomping Willow seen from the tunnel) are set as they were at that place. 10 s cooldown: the buttons turn grey and show the seconds left, also in their tooltip; under the mouse they light up like the game's own icons; only positions and that show/hide state are sent.
- **Last save** (ESC menu, co-op only, third round button with the book): for when something hangs that nothing else fixes. One player asks, the other has 30 s to agree with the same button (both see the seconds left); then both games load the last shared save. If needed, the host can force it: clicking the button again while the host's own request is open loads in both games at once. A guest's request never loads anything by itself: the go counts only while your own vote is open, and only the host can force. 10 s cooldown between two requests; only possible on the same level. *Unstuck* or *To <partner>* takes your own open request back.
- **Finish the nearest task** (ESC menu, host only, round button on the left): for a riddle that hangs. What is nearest to the host and not done yet is done for both: a counter that still waits (creatures on their plates), the next step of a sequence, or a door that shuts off a way. If one press is not enough, press again after 5 s. It never leads to another map, a fight, a duel or a lesson, and the guest cannot ask for it.
- **Shopping together:** when one player talks to a seller, the other one hears the seller, sees the offer with its price, the beans, and what was bought. Whoever stands near the seller votes on it with the same two buttons; if the two do not agree, the host's choice counts, and without a vote in time the buyer's. Both see who voted what, and each other's mouse at the offer; the same goes for trades and the question before a duel. While the seller talks, both can keep walking; both stand still only while the buy question is open. A seller with nothing to sell says so to both.
- **Duels with the students are bought together:** whoever talks to the student, both of you vote, wherever the host is on the map. The host's yes counts once the guest has answered or the time is up, and you enter the duel together. A duel needs the host's yes; without it nothing starts and no beans are spent. A won duel frees the next student in both games, whoever played, and a save in which one of you is ahead catches up.
- **The Quidditch board is read together:** when one of you walks up to it, the other sees the same page instead of the ESC menu, with the partner's mouse and a frame around the match they click. Both games play the match that was picked, and won matches count for both. When you vote on who plays (Quidditch, duel, flight), the names stand beside the choice, and the menu stays open until it is decided.
- **Quick save and quick load** (F5 and F9, co-op only; also round buttons in the ESC menu): *Quick save* saves both games right where you stand, whoever of you presses it. It is refused in a fight, a match or a cutscene, while one of you is unconscious or on another map, and for 20 s after the last one. *Quick load* is the *Last save* button above as a key. Both launchers keep a copy of the save, so either of you can host next time and go on from there (*Shared save*). The keys are set only where F5 and F9 are free in the game's settings; the game's page of key bindings (keyboard and gamepad) has both, so you can choose others.
- **The host decides for both** when the games load, save, change the map or pause. What the guest's game wants (a death in a boss fight, a save book, an exit, a duel or Quidditch match) goes to the host as a request; the host's game checks it and then both do it at once. The host's loads and map changes are numbered, so a guest that missed one notices and catches up. The host's difficulty counts for both.
- **Pause for both:** the menu stops both games. When one of you opens it (Esc, or a page of the book), it opens in the other game too, and as soon as one of you closes theirs, both play on. A pause ends by itself after 10 minutes; each player can start 20 in 10 minutes. In a cutscene, too: the scene stops in both games and goes on for both.
- **The menu is read together:** whoever turns to the card book (down to the same card), the map, Quidditch, duels, house points or challenges takes the partner along, and each sees the other's mouse with the name beside it. Options and credits stay everybody's own; coming back from there leads to the page the other reads.
- Health display: under your own lightning bolt a smaller one shows your partner's health; both show the player names. In the flying car and on the broom, where the game shows no health of your own, the partner's is left out too.
- **One stock for both:** beans, potions, ingredients, wizard cards, Quidditch gear and house points. What one finds, buys, brews or wins, both have; what one spends, drinks or loses to a gnome goes from both. The host's count is the right one. Health is each player's own. The bean room gives half the time it gives a single player.
- **Duels, Quidditch and the flying car:** one player plays, chosen in the ESC menu; the other watches live (see [Playing](#playing)).
- **Rejoin** after a crash or drop-out, and **Shared saves** to go on another day (see [Playing](#playing)).
- **One-click updates**, signed by the maintainer (see [Installation](#4-hp2-coop-launcher)).
- Skipping a cutscene is a vote: one player starts it ("Kaze wants to skip the cutscene (1/2)"), the cutscene is skipped in both games when the other agrees. Votes and the go name the cutscene: a vote for an earlier cutscene does not skip the next one, and a go that arrives a moment before the cutscene runs in the other game (between two cutscenes of a chain) is carried out as soon as it does. A skip that arrives while the game is still fast-forwarding the previous cutscene is tried again for a few seconds; if the partner votes for a cutscene this game has already passed, the partner may skip it alone.

This repository contains the launcher and the co-op mod's original classes (MIT, see [Credits](#credits)). Game files, the M212 engine and the HP2 PC Extended Mod are **not** included. Install them from their original sources as described below.

---

## Installation

### 1. Harry Potter and the Chamber of Secrets

You need an installed PC copy of the game (2002).
Default path: `C:\Program Files (x86)\Harry Potter\Chamber of Secrets`

### 2. M212 engine (by Metallicafan212)

An enhanced engine for HP2. The launcher requires it: it uses M212's compiler and its mod folders.

Join the [Discord](https://discord.gg/th3K6Epnug) if you need help with M212 HP2 Editor/Engine or anything else (use #current_engine_discussion) or just want to hang out with other Harry Potter modders.

PS: Please do not share any binaries or executables related to the editor/engine outside of the Discord server. 

### 3. HP2 PC Extended Mod (by DivingDeep39 and Liuke Withoutacoolname)

The co-op builds on the Extended Mod: the launcher starts only with it, and host and guest need the same version with the same add-ons. Install everything from its own page and follow its instructions, in this order:

1. M212 engine 3.4A (step 2 above).
2. [HP2 PC Extended Mod](https://hp-games.net/mods-cs-hp2pcextendedmod-en): the main files, then the language pack of your game.
3. Its three add-ons from the same page: *Advanced Flying Car* (AdvFC), *Adv4* and *Adv10*.
4. [Cut & Restored Maps](https://hp-games.net/mods-cs-cutandrestoredmaps-en).

The launcher only recognises the Extended Mod (its version note `v.<date>.txt` in the game folder, its classes in `System\HGame.u` and the add-ons' notes); nothing of it is downloaded, changed or passed on. *Options* shows whether it was found and links to its page. The lobby list shows a host with another Extended version or other add-ons, and joining such a host says what differs.

### 4. HP2 Coop Launcher

Download it only from this repository's **[Releases](https://github.com/KazeshoniGER/hp2coopserverbrowser/releases/latest)**, or build it yourself. Never run an `HP2Coop.exe` someone sends you, see [Security](#security).

1. Open the [newest release](https://github.com/KazeshoniGER/hp2coopserverbrowser/releases/latest) and click `HP2Coop-<version>.exe` under **Assets**. You only need to do this once: after that the launcher updates itself.
2. Put it into your game folder, next to the `System` folder. You may rename it to `HP2Coop.exe`.
3. Run it.

Or build it yourself from this repository ([Building](#building) shows every step; nothing to install).

On first start you choose your player name. The game folder is detected automatically if the exe is inside it, or if the game is in one of its usual folders.

**Updates with one click.** At start, and every 30 minutes while it stays open, the launcher asks this repository's newest release whether there is a newer version. If so, a bar across the top of every page shows *Update now*: one click downloads it, checks it, puts it in place of `HP2Coop.exe` and restarts the launcher (only while you are not in a lobby and the game is closed). A new version is installed only if it carries the maintainer's signature, see [Security](#security). *Options* has *Look for a new version at start* (on by default) and *Check now*, which turns into *Install version …* once a newer one is found. After an update, the new launcher shows *Updated to version …* in green. Host and guest need the same version: the lobby list shows a host's other version, and joining tells who has to update.

You do **not** need to install the co-op mod ([hp2-coop-multiplayer](https://github.com/jenyaalexanov/hp2-coop-multiplayer)) yourself: its classes are part of the launcher (see below).

**The game's own files stay untouched** (why, see [How it is put together](#how-it-is-put-together)). Everything the co-op needs lives in one folder of its own, `HP2CoopLauncher` inside your game folder:

- `P1`, `P2`: the copies the games run from (host and joining player). They link to the game's folders and files (no extra disk space), have their own settings (`Documents\HP2Coop-P1`, `HP2Coop-P2`: settings, saves, log) and load our packages through M212's mod folder (`ModFolders\HP2Coop`), which puts them in front of the game's own `HGame.u`.
- `Build`: where the mod is compiled, with its sources.
- `Mod`: the built packages.

If you copy the game folder with it to another PC or drive, Windows turns the links into real, soon outdated copies. The launcher replaces them by links again before each build and each start.

Single player stays the game as you installed it (M212 with the Extended Mod). To remove the co-op, delete `HP2CoopLauncher` (and `Documents\HP2Coop-*`). An older launcher version, or the co-op mod's own installer, replaced the game's `System\HGame.u`; the launcher puts the plain M212 file back from the backup the installer made (`HGame.u.bak-hp2coop`) and removes what older versions put into the game folder. The co-op mod installer's `instances` folder is no longer used; you can delete it.

If the game is in `Program Files`, Windows lets only administrators write there: right-click the launcher and choose **Run as administrator** each time, or move the game folder somewhere else (for example `C:\Games`).

**Characters are prepared automatically.** Once a game folder is set, the launcher builds the game side of the mod on your PC (1–3 minutes, only the first time, after launcher updates and after an M212 or Extended Mod update changed the game's packages). No Python or other tools are needed:

1. It exports the classes of your own Extended `HGame.u`, and the textures they import, with M212's compiler (`ucc batchexport`, kept in the launcher's settings folder until that file changes). Nothing is downloaded for this.
2. It takes the co-op mod's classes from [hp2-coop-multiplayer](https://github.com/jenyaalexanov/hp2-coop-multiplayer) at a fixed commit; they are part of the launcher (`launcher/modsrc/coopmod`, with their license) and checked the same way, so nothing is downloaded for them. Our files replace the ones we changed (`launcher/modsrc/coopmod-changes.diff` shows every change against the original) and our own classes are added. Then it compiles `HGame.u` with M212's compiler in its build folder; if compiling fails, the previous build stays in use.
3. It compiles our own package `HP2CoopExt.u` (`launcher/modsrc/HP2CoopExt`). The mod loads it at runtime through a small docking class (`HGame.CoopExt`); if it is missing, the game plays like the plain co-op mod (everyone as Harry). Already in it: the HUD parts, the characters (list, models, animations, wand size, voice pitch, brooms), the ESC menu's Unstuck / To-partner / Last save buttons, the vote to skip cutscenes and reviving the partner, shared cutscenes (sync, waiting for the partner, waking up in them, "both unconscious"), shared saves, rejoining, duels and Quidditch (who plays, watching), and the shared world (moving parts, the partner's triggers, enemies and their shots, the Whomping Willow). HGame keeps only what must live in the game's own classes: the figures' states (unconscious, getting up, waiting) and small hooks in the cutscene, save book, HUD and ESC menu. It also shows our messages ("... revived you", "Connected with ...") readably in the middle of the screen. Without the extension nobody falls unconscious: players die as in the plain co-op mod, and messages go to the console line. Our features move into this package step by step, so updates of the co-op mod or M212 touch as little of our work as possible.
4. It generates the character models (`HP2CoopDraconia.u`, about 40 MB) from your own game files:
   - Draconia Malfoy: our own body on Harry's skeleton, with Draco's head and Hermione's hands.
   - The Pink Lady: the game's model has no back, so the launcher closes her dress (`launcher/ladyback.go`).
   - Every other character gets its own skeleton with Harry's movements (`launcher/retarget.go`) and a wand bone, so faces, arm lengths and the wand in the hand fit each model. Skeletons with their own bone names (the Bloody Baron) are renamed to Harry's; objects carried in the story (Filch's broom) are left out of the playable copy; Dobby keeps the head pose of his own idle animation. The camera follows at the character's size (further back for Hagrid, closer for Dobby), only while walking around. Characters marked `ownSkeleton` are offered in the game only when their own skeleton could be built; otherwise whoever picks them plays Harry.

Both players need the same launcher version: the mod speaks its own protocol version, and a partner with another version gets a message instead of silent errors.

Windows may show a SmartScreen warning on first start because the file has no paid code signature. If you downloaded it from this repository's Releases, built it yourself or checked the checksum (see [Security](#security)), click "More info → Run anyway".

Windows Defender may also report the launcher as a trojan by mistake (names ending in `!ml` are a guess by its machine learning, common for small unsigned programs that open network connections and start other programs). Do not switch Defender off. Compare the checksum with the one in `latest.json` first; if it differs, delete the file. If it is the same, you can restore the file in *Windows Security → Protection history* and [report the false alarm to Microsoft](https://www.microsoft.com/en-us/wdsi/filesubmission).

---

## Playing

**Solo:** starts the normal single-player game.

**Host:** *Host game* → lobby name and optional password → *Open lobby*. When someone has joined: choose a character → *Start game*.

**Join:** *Join game* → pick a lobby → enter the password if needed → choose a character and wait for the host to start.

**In the lobby:** both players pick a character and press *Ready*; there is a small chat, and the host can kick a player.

**Start point (host):** *New game* (Privet Drive), *Chapter 1–10*, or a custom map from your `Maps` folder. A chapter start sets the game's chapter state and gives what earlier chapters gave and later ones do not offer again: the spells learned before it (a spell whose lesson is in that chapter is learned there, as in the game), the house points of those lessons (30 each), and the wizard cards, beans and story items of the levels that can be played only once. What lies in the castle, the grounds and the challenges can still be collected, so it is not given. Most chapters begin with the scene that tells what happened before; chapters 4, 6 and 9 begin in the entrance hall and chapter 10 at the grand staircase, because their scenes lead nowhere or skip a level. Custom maps must be in both players' `Maps` folders.

**Shared saves (host):** after every shared save (save book, new level, quick save) both launchers keep a copy of it (and of what the game remembers for each map: where people stood, which beans were taken), with the level, the time and the partner, and two older ones for each partner, at least 20 minutes apart (a way back when the last save was made at a bad moment). When you host again with the same partner (also after the host's game crashed, or the next day), choose *Load game* and the *Shared save* (with level and time), and both games start there: each player loads their own copy, the host waits paused until the guest stands beside them, and then both go on. The launcher checks that both copies belong together (same level, same partner, saved within 10 minutes of each other); otherwise the guest cannot get ready and the lobby says why. *Manage saves* (in the lobby once *Load game* is chosen, and in the options) shows your copies for each player and deletes the ones you no longer need, on your own PC only; not while a game runs.

**In the game:** the partner's health is shown as a smaller lightning bolt row below your own, with their name.

**Duels, Quidditch and the flying car:** these are made for one player. When both players are at the start, both games stand still and each player chooses in the ESC menu: *I play* or *{partner} plays*. Same choice: that player plays. Different choices: the player with priority plays (first the host; after every such decision the other one gets priority, so it stays fair). If only one answers within 20 seconds, that answer counts; if nobody answers, the player with priority plays. (One thing stays possible: a partner who never waits for the choice can get a match that starts long after the map began more often than their turn. Only the choice is lost by that.) The other player watches:
- **Duel:** the watcher sees the duel from the same camera spot as the player: the opponent moves, charges and casts as in the player's game, the player's spells fly the same way, hits and bounced spells look the same, and the spell selector on the left shows the player's choice. The watcher's own figure is hidden, also in the player's game, so it does not stand on the stage.
- **Quidditch:** both fly as their own character: the launcher takes the broom out of Harry's broom model and puts it under each character's own model, moved with Harry's broom animations on the character's bone lengths (`launcher/broom.go`), so every character flies with all of Harry's moves, looks included. The watcher sees the match live as the player sees it: the same camera view (also in the trench run), the player's broom flight with its moves (turns, boost, kicks, bumps, reaching for the Snitch), the Seeker, the Snitch, the Bludgers and the other players where they are in the player's game, and the same progress bar, score and health. The watcher's own match stands still meanwhile and cannot be lost or won on its own. If the player leaves during the match, the watcher's game loads the last save (its match stood still and cannot go on from there).
- **Flying car** (Extended Mod's *Advanced Flying Car*): the car stays the car for both. The watcher sees the player's car fly as it flies in the player's game (moves, boost trail and sound), through the player's camera, with the same damage, boost and Muggle-sighting bars. The watcher's own car flies along invisibly through the same triggers, so lightning, wind, clouds, music, hints and cutscenes happen in both games; it cannot be hit, seen or crash. A lightning strike or a searchlight on the player's car flashes and beeps in the watcher's game too. When the player's car crashes, is struck or is seen, the watcher's game shows the same scene at once; both games then load the save and the same player flies on, without a new vote. If the player leaves during the flight, the watcher's game loads the last save.

At the end both games take the player's result (won or lost), with the same result cutscene, house points and story.

Each launcher starts exactly **one** game. **Keep the launcher window open while playing.** It carries the connection. The launcher has no other window and ends when you close it; if a game still runs, it stays in the background until the game ends, and starting it again brings its window back. What it does is logged in `%APPDATA%\HP2CoopLauncher\launcher.log` (*Options → Open log folder*); look through it before you share it, it can contain names and addresses.

**If someone drops out:**
- A short internet outage is repaired by the launchers on their own (for up to 2 minutes); the games just wait.
- If the guest's game closes or crashes, the host's game pauses at once (enemies, boss fights, everything) and asks: wait for the guest, or *Play on alone* (ESC menu).
- The guest presses *Start the game again* in the launcher, or *Rejoin* after restarting the launcher, in the main menu or beside that game in the lobby list, where it is full (2/2) for everybody else (closing the launcher does not end the game for good, only *Leave* does). Their game loads the last shared save, and the host's game loads it too, so both worlds are the same again (doors, switches, enemies and pickups as at that save; the host loses what was done since). Only a save made in this game counts: if there is none yet (no save book and no level change since the start), the guest starts on the host's map instead of loading an older save from another game. The same happens during play when the host loads a save the guest's game does not have (each save has a number for this): then the guest's map starts anew beside the host. From then on the host's progress counts. Either way the guest then gets the host's progress (spells, cards, beans, potions, ingredients, points, results, state of the story). The guest is placed beside the host, and both games go on at the same moment; a few seconds later, as soon as no enemy is near, both save together again. The host's game loads only while it waits for the returning guest, once per return.
- The guest has *Play on alone* too while the host is away; for the guest it only ends the pause. When the host comes back, the guest's map starts anew beside them, with the host's progress, so both are in the same world again (at most every 2 minutes; until then it stays paused). After three times in one game, or with *Play on alone* while the host is back, co-op ends for both: two different worlds are not played together.
- If the launcher itself has stopped, its window says so. Close the window and start the launcher again; a guest then finds *Rejoin* in the main menu, a host starts again from the last shared save.
- After the host's *Play on alone* nobody can rejoin that game. The host waits at most 30 minutes.
- If the host's game ends, the session ends. Host again with the same partner and choose a *Shared save* to go on from there.

### How the connection works

| Part | Route |
|---|---|
| Lobby list and handshake | public [Nostr](https://nostr.com) relays (nos.lol, relay.primal.net, nostr.mom, relay.snort.social, offchain.pub). A join request is repeated every 4 s until the host answers, in case one gets lost. The handshake is end-to-end encrypted (NIP-44). |
| Game traffic | directly between the two PCs via WebRTC (DTLS-encrypted), NAT traversal through public STUN servers |
| Game ↔ launcher | local only, `127.0.0.1` |

On very restrictive networks (e.g. both players on mobile data or strict corporate networks) a direct connection can fail. For that case you can add your own TURN server under `extraIce` in `%APPDATA%\HP2CoopLauncher\settings.json`.

---

## How it is put together

Harry Potter 2 never had a co-op. This project adds one in layers, each kept apart, so that none of them has to change the others' files:

1. **The game** (EA, 2002): your own installed copy. Its files are never changed.
2. **M212** (Metallicafan212): an improved engine for the game. It brings the compiler we build with and *mod folders*: a folder `ModFolders\<name>\System` whose files the game loads in front of its own, without replacing them.
3. **The HP2 PC Extended Mod** (DivingDeep39, Liuke Withoutacoolname) with its add-ons and Cut & Restored Maps: the game's classes we build on, taken from your own `HGame.u`.
4. **The co-op mod** ([hp2-coop-multiplayer](https://github.com/jenyaalexanov/hp2-coop-multiplayer), MIT): the second player, spell sync, map changes. We use its original classes at a fixed commit and change them only where we need a hook; `launcher/modsrc/coopmod-changes.diff` lists every change.
5. **Our extension** (`HP2CoopExt`): everything we add (characters, reviving, shared cutscenes and saves, rejoin, unstuck, HUD) lives in a package of its own. The co-op mod's code only calls into it through one small class (`HGame.CoopExt`).
6. **The launcher**: lobby, encrypted connection, and the part that puts the layers together on your PC.

**Why it is built on your PC.** Game files must not be passed around, so this repository holds none. The launcher takes the classes of your own Extended `HGame.u`, adds the co-op mod's classes at a fixed version (each file checked against a SHA-256 list), merges our changes in and compiles with *your* M212. The result fits exactly the game, engine and Extended version you have.

**Why nothing of the game is changed.** Earlier, co-op mods replaced the game's `System\HGame.u`; single player then ran the co-op code too, and every M212 update could overwrite the mod (or the mod the update). Now the launcher keeps everything in `HP2CoopLauncher` inside the game folder (see [Installation](#4-hp2-coop-launcher)):

- The games run from copies of their own (`P1` host, `P2` joining player). On an NTFS drive (the usual Windows drive) these copies consist of links to the game's folders and files, so they take no extra space and always see the current game files. Only their settings are their own (window, language, user folder).
- On a drive without links (exFAT or FAT, often external disks and USB sticks) the launcher notices that and makes real copies instead. They need about as much space as the game three times over (`P1`, `P2`, `Build`) and are brought up to date before each start. An NTFS drive is still the better place for the game.
- Our packages reach those copies through M212's mod folder. The game's own `HGame.u` (the Extended Mod's) stays as it is; in the co-op copies ours is loaded in front of it.
- Compiling happens in a third copy (`Build`), with its sources and package list, so the game's folders and your M212 settings never see it. Its package list gets `IpDrv` (the network classes the co-op needs) before `HGame`; a plain M212 does not list it.

**What that gives.**

- Single player stays the game as you installed it.
- An M212 or Extended Mod update replaces files in the game folder: the launcher notices it, links the copies to the new files and rebuilds the mod against them.
- A new version of the co-op mod: we move the fixed commit and look at the diff, our extension is not touched.
- Removing the co-op is deleting one folder.

## Security

Goal: playing with strangers must not put anyone at risk.

**What the launcher guarantees**

- **Nothing from other players is ever downloaded or executed.** The launcher only starts the `game.exe` in your own game folder and, for an update, its own signed new version. Other players cannot send files, maps or commands.
- **Only one download, and it is checked.** The mod is made from your own installed game; no scripts or pictures are downloaded for it. The update check reads this repository's newest release and installs only what carries the maintainer's signature (see *Updates must be signed*).
- **Lobby and player data are treated as plain text only.** Names are sanitized, length-limited and never inserted as HTML. The interface uses a strict Content Security Policy.
- **The local control interface is locked down.** It only listens on `127.0.0.1`. Other websites cannot control the launcher, not even via DNS rebinding: host, origin and content-type checks.
- **Remote game data only reaches the game.** Packets from the other player are delivered only to the game's co-op port (`127.0.0.1:7777` for the host's game, `7778` for the guest's), limited in size (max. 1500 bytes) and rate. A game sends the messages of a frame together in one packet (at most 48 messages); a message to the game from its own launcher is only ever taken from the start of a packet, which the launcher never passes on from the partner. No other program or port on your PC is reachable through the launcher. A link has exactly two channels with messages of at most 16 KB; if the other side opens anything else, it is closed, and a partner who takes nothing in does not fill your memory.
- **Lobby messages are signed, the handshake is encrypted.** Nobody can impersonate your host or read your password. Join attempts are rate-limited (3 per minute per player; in total 10 per minute with a password, 30 without), so passwords cannot be brute-forced. A lobby or message signed more than five minutes ago or ahead is ignored, and so is an answer to a question your launcher did not ask. At most 200 lobbies are listed.
- **Reject reasons and messages from other launchers are whitelisted.** A remote player cannot inject text or commands into your interface.
- **The game is not reachable from the network.** The launcher starts the game with `-MULTIHOME=127.0.0.1`, so the co-op port (UDP 7777 or 7778) only exists on your own PC; on top of that our mod drops every packet that does not come from your own launcher (`127.0.0.1` and its port, the encrypted link). Tested: a game started this way listens on `127.0.0.1` only, and packets from the LAN are never seen. If Windows once asked you to allow `game.exe` through the firewall (the plain co-op mod needs that), you can remove that rule again: Windows Security → Firewall → Allow an app.
- **Names and chat cannot run code.** Player names are cut to 20 characters and stripped of control characters, invisible ones and those that turn the writing around, and the protocol separator `|`; the game only ever draws them as text.
- **Data from the other game is checked in the mod too.** Map names must be plain names (no URL options or addresses), a spell must be one of the eleven a player can cast (never a monster's fire or web), names are shortened and stripped of control characters, character choices come from a fixed list, a cutscene from the partner is only played if your own current map has a cutscene of that plain name, a spell book from the partner can only add the seven lesson spells.
- **The other player cannot wreck your game.** What their game sends is limited in the mod: at most 8 spells a second, only from near their figure and never aimed at your own figure; their map changes only to maps of your own `Maps` folder (not the start or menu map) and at most one per 20 seconds on a map; a guest never loads, saves, changes the map or pauses for both by itself: it asks, and the host's game says yes only where its own map has a reason for it. A load: a cutscene that loads the save, or the guest's death in a boss fight or in front of Goyle; never out of a duel or match the host plays. A save: only on firm ground, never in a fall. A map change: an exit to that very map with the guest beside it, or its cutscene playing in the host's game (else the host's game waits 20 seconds, and at least a minute after the level began), at most once per 20 seconds, and never out of the host's cutscene. Where the guest is counts only if its figure walked there; after a jump its place is no reason for 20 seconds. And the host has the last word: after three loads or three map changes in five minutes that only the guest's game gave a reason for, the guest stays unconscious until the host revives it, or waits until the host walks through the exit too. A partner whose messages come and go, or who is back and never says so, pauses the other game for 3 minutes in all (12 seconds of it come back for each minute of play), then it goes on without waiting; and whoever waits longer than a moment has *Play on alone* in the ESC menu. A partner who never says who plays a duel, a match or the flight, or shows nothing of it, holds you for a minute at most at its start, and after 30 seconds *Play on alone* is there as well (also after 10 minutes of watching). A guest who began the match before the host got there plays on and the host watches; one who still chooses waits for the host's word. A pause for both (the menu): 20 in 10 minutes for each player, 10 minutes each at most. After six loads or map changes in five minutes each further one waits 30 seconds; a cutscene of theirs that goes through an exit, itself or through what it triggers, counts like a map change unless the host walked there too (one refused is played in the host's game later, so the story stays the same in both); their word never puts anyone in the air or where it hurts, nor the host at an exit, and moves the host beside them at most once per 5 seconds; a cutscene that cannot play in your game neither moves nor holds you, and getting ready at one after the other does not hold you longer than at one; and the start signal of a cutscene counts only from the host, for one your game is ready at; the guest follows only the host, never the other way round; the guest follows a load of the host after 3 seconds at the earliest (after six loads in five minutes only every 20 seconds), always with its own save on its own PC, and starts its map anew for the host at most once per 2 minutes (once per 30 seconds while there is no save of this game yet; an old save of another game is never loaded), waiting 20 seconds at most to be placed; a guest's game can change the house points by at most 600 in 10 minutes; "save now" at most once per 20 seconds (a second one waits); lines their messages cause on your screen about one a second; after a return the host's game loads the shared save at most once per 2 minutes; *To partner* only goes to a safe spot near their figure. While you watch their duel, what they send (opponent's position, spells, hits, bounces, camera) only counts on the same map, near the arena, with the numbers clamped, at most 8 spells, hits and bounces a second; spells you see there cannot hurt you, and while you play a duel the watcher cannot cast into it. While you watch their Quidditch match, their game only moves figures that are already in your level (found by name), never creates anything, plays only the broom's known one-off moves, and clamps every number. A match result counts only while you watch, once.
- **Nothing the other player sends can run code.** In the launcher no program is started with data from others and nothing is inserted as HTML. In the mod, data from the other game is never used as a console command or URL; numbers are range-checked (no NaN/infinity), animation names are limited, so a modified game on the other side cannot crash yours.
- **The shared world cannot be bent.** Moving parts and enemies from the other game are only ones your own map already has (found by name). The only things spawned for an enemy are its shots, from our own fixed list (a number, never a class name), near an enemy of your map that the host gave the partner and that shoots this kind, at most 32 at once, and the spiders of a nest of your own map (three kinds, from the host only, at most 40 alive of one nest and 80 in all, never on top of you); their damage and the rest come from your own copy of that enemy, never from the partner. Beans and items thrown out by a chest come from a fixed list too (a wizard card by its number in the game's own list, from the host only), near one of the players, at most 256 at once; in a duel the guest plays, its game may add beans and chocolate frogs only, at most eight on that map: what its two chests hold. A moving part is only put on its own path (near its keyframes; a pushed crate near where it started), keyframe numbers are range-checked, enemies are only moved near where your copy is, and only the host decides who runs an enemy (a guest cannot take over the host's; it may pick up a gnome or an imp that lies stunned in the host's game, if its figure is beside it). A Horklump's head is only ever one that is already in your game, in a hand near it, and only hurts you if it bursts where you stand. A guest's figure that jumps about the map more than the game ever makes it (6 jumps, one more every 20 seconds) sets off no triggers and gets no enemies until it has walked for 20 seconds. A cutscene that only starts by walking to it counts from the guest only if its figure was there; else it plays in the host's game when the host gets there. What the partner says it picked up must be something one can pick up; the host also takes it only from near the guest's figure. The beans the partner says a gnome dropped end at 300 for each gnome of a map. Passers-by are only made at a generator of your own map, of the kinds it makes itself, and only the host's word counts for them; their lines are a number, never a text. A boss is never defeated by the guest's word alone: at most a hit or two may be missing in the host's game. The willow takes only the host's word, for a willow and root of your map. All of it is rate-limited. Triggers fire for the partner only where they would for you, and never ones that change the level, save or give items. From the shared stock a guest can take or add only what a player could in ten minutes (numbers of a fixed list, never the health), and what a gnome is said to have picked up must lie beside a gnome their game runs.
- **Custom maps are never transferred.** The host only names a map; it is loaded from your own `Maps` folder. Be careful where you get maps from: an Unreal map can contain scripts, so only install maps from people you trust.
- **Rejoining needs a secret of that session.** The host gives the guest a random code when the game starts; only the guest's launcher with that code, from the same player key, can come back, and only while the host waits. Until then nobody else gets the seat, and strangers asking to join do not use up the partner's attempts. The host can start the guest's game only after the guest pressed *Ready* for it (again after each game) or asked to come back. No save files are ever transferred: a returning player loads their own last save, and *Shared save* only exchanges the level name and the time.
- **Lobby chat is plain text.** Control and direction-override characters are removed, messages are limited to 200 characters and 2 per second, those that arrive too; the host can kick a player, who then cannot rejoin that lobby.
- **Updates must be signed.** The one-click update installs a new `HP2Coop.exe` only if `latest.json` of the newest release carries an Ed25519 signature that matches the public key built into the launcher, and the downloaded file has exactly the signed size and SHA-256. The private key is a file on the maintainer's PC (`release.key`, 256 random bits, encrypted with a long password, never in the repository). So even someone who took over the GitHub account could not push anything onto your PC: without that file and its password there is no valid signature, and the launcher refuses. A release can never go back to an older version, and the launcher only replaces itself, nothing else. Checking only reads two files from github.com (which sees your IP address, as with any website); switch it off in *Options*.
- **No account, no passwords on servers, no telemetry.** Settings are stored locally in `%APPDATA%\HP2CoopLauncher`.

**What you should know**

- **The other player sees your IP address.** Every connection runs directly between the two PCs (peer-to-peer), as in many other online games. The launcher says so when you host or join, and hosting without a password shows an extra warning first. Only open lobbies with a password, share it only with people you trust, and only join lobbies of people you know.
- **Who plays a duel or a Quidditch match is agreed between the two games.** If the host arrives much later than the guest, a manipulated guest can claim the match for itself without the vote. It gains only the choice; the host then watches or goes on from the ESC menu.
- The game (2002) and the co-op mod process the other player's game data. The launcher limits this data, but it cannot rule out bugs in the game or the mod itself.
- **Only download `HP2Coop.exe` from this repository's [Releases](https://github.com/KazeshoniGER/hp2coopserverbrowser/releases/latest)**, or build it yourself (see [Building](#building)). To check a download, compare its checksum with the `sha256` in the same release's `latest.json`:
  ```powershell
  Get-FileHash .\HP2Coop-0.1.0.exe -Algorithm SHA256
  ```
  Never run exe files someone sends you in a chat.

Please do not post security issues publicly. Report them to the repository owner directly.

---

## Building

Optional: most players simply download the finished `HP2Coop.exe` (see [Installation](#4-hp2-coop-launcher)). Build it yourself if you want to be sure the exe is made from exactly this code. You don't need to install anything. Takes about five minutes the first time.

1. **Download this repository:** on this page, click the green **Code** button, then **Download ZIP**. You get a `.zip` file.
2. **Unpack it:** right-click the `.zip` file → **Extract All…** → **Extract**.
3. **Double-click `build.bat`** in the unpacked folder.
   - If Windows shows "Windows protected your PC", click **More info** → **Run anyway**.
   - A black window opens. The first time it downloads Go, the official build tool from [go.dev](https://go.dev) (about 80 MB, checked against its known checksum, kept only inside this folder in `.tools`). Then it builds the launcher. This takes a few minutes; just wait.
4. **When it asks for your game folder:** paste the path of your game folder (the folder that contains `System`, for example `C:\Program Files (x86)\Harry Potter\Chamber of Secrets`) and press Enter. It copies `HP2Coop.exe` there. To find the path: open the game folder in Explorer, click into the address bar, copy it.
   - If it says it could not copy (no permission): right-click `build.bat` → **Run as administrator** and do it again, or copy `dist\HP2Coop.exe` into the game folder yourself.
5. Press Enter to close the window. Start `HP2Coop.exe` in your game folder.

If the window shows a red "Build failed" message, copy its whole text and ask for help.

**A newer version:** the launcher installs it itself (see [Updates with one click](#4-hp2-coop-launcher)). Or download and unpack the repository again (steps 1–2) and double-click `build.bat` again: the version number comes from the `VERSION` file, so your own build counts as that release.

### For developers

- `build.bat` takes the version number from the `VERSION` file; `build.bat 0.1.0` (or `.\build.ps1 -Version 0.1.0` in PowerShell) sets another one. The result is `dist\HP2Coop.exe` plus `dist\HP2Coop.exe.sha256`. `build.ps1` uses an installed Go if there is one.
- With Git: `git clone https://github.com/KazeshoniGER/hp2coopserverbrowser.git`, later `git pull`.
- Tests: `cd launcher` and `go test ./...`.
- Build only the game side of the mod, without the interface (for example after changing `launcher/modsrc`):

  ```cmd
  dist\HP2Coop.exe --build-mod "C:\Program Files (x86)\Harry Potter\Chamber of Secrets"
  ```

### Making a release (maintainer only)

Needs `release.key` in the repository folder: the key that signs releases, encrypted with the maintainer's password. It is ignored by Git and must never be committed or sent anywhere.

1. Raise the number in `VERSION`, commit and push. Every release needs a higher number than the one online: the last digit for fixes (`0.1.0` → `0.1.1`), the middle one for new features (`0.1.0` → `0.2.0`). `VERSION` is the only place the number lives. In the same commit, add a section `## <version>` to [CHANGELOG.md](CHANGELOG.md): what is new for players since the last release, in plain words (no commit hashes, nothing they do not notice).
2. Double-click `release.bat`. Before it builds anything it checks:
   - you are on `main`, nothing is uncommitted, and your PC and GitHub hold exactly the same commits. If GitHub has commits your PC does not know, it stops: someone else may have pushed code. Look at them before anything else;
   - the version is newer than the release online;
   - `CHANGELOG.md` has a section for this version.

   Then it lists the commits that go into the release (oldest first, the newest at the bottom) and asks you to confirm with `yes` that all of them are yours. It builds the launcher, asks for the key password (three tries) and writes `dist\release-<version>\HP2Coop-<version>.exe` and `latest.json`, the signed description of that exe.
3. It publishes both files: it tags the commit (`v<version>`), pushes the tag and creates the GitHub release `v<version>` with the exe and `latest.json` attached. Its notes are the sections of `CHANGELOG.md` for every version since the last release plus a short install hint, so players read only what is new, and nothing is missing when a version was never released. The commit list is only for you, to confirm.

It needs the official [GitHub CLI](https://cli.github.com), signed in once:

```powershell
winget install --id GitHub.cli
```

```powershell
gh auth login
```

`release.bat` checks that before anything else. Launchers find the new version at their next start or with *Check now*: they always ask `releases/latest/download/latest.json`, which GitHub serves from the newest release. The repository must be public. Where the files are hosted does not matter for safety: the launcher checks the signature.

#### Keeping the release key safe

Whoever has `release.key` **and** its password can put a program on every player's PC. So:

- **Password:** at least 20 characters (a sentence is fine), kept in your head, on paper or in a password manager, but never next to the key file (not in a file beside it, not on the same USB stick). The key file is encrypted with it (Argon2id and AES-256-GCM): a copy of the file alone cannot sign anything, and each guess at the password costs about a second. `release.bat` asks for it each time; it never appears on a command line.
- **Backup:** keep a copy of the protected `release.key` on a USB stick or in the password manager. Without the file (or without the password) no launcher out there will accept a new version, and a new key would only work for launchers built after it. Never put it into a cloud folder, a chat or an email.
- **Accounts:** two-step sign-in on the Google account used to log in to GitHub (best with a passkey, plus printed backup codes). The repository's `main` branch and its `v*` tags only accept pushes from the maintainer and cannot be rewritten or deleted (Settings → Rules → Rulesets).
- **Only sign what you know:** never release commits you did not write or check; `release.bat` stops if GitHub and your PC differ.

Setting up a key (done once): `dist\HP2Coop.exe -gen-release-key release.key` with the password in the environment variable `HP2COOP_KEY_PASSWORD` writes a protected key and prints its public half, which goes into `releasePubKey` in `launcher/update.go`. An older, unprotected key file is encrypted with `protect-key.bat`; `release.bat` refuses to work with an unprotected key.

### Testing two players on one PC

For development only. Normal players always run one launcher with one game.

```powershell
.\TestLocal.ps1
```

This starts two launchers with separate profiles (`host` and `client`). Host a lobby in one window and join it from the other.

### Rules for changes

- **Every text a player sees exists in every language the launcher offers** (now 9): launcher texts in `launcher/web/i18n.js`, in-game texts in `launcher/gametext.go`. Never write a visible text in only one language; a text that names a button uses that button's exact label in each language. The tests fail when a language misses a key.
- **Every change a player notices goes into [CHANGELOG.md](CHANGELOG.md)**, under the next version, in plain words.
- **This README changes in the same commit** when features, setup, security or layout change.

### Adding a language

Copy the `en` block in `launcher/web/i18n.js`, translate the values, and add the language code to `LANGUAGES` (same file) and to `languages` in `launcher/i18n.go`. The game's own language is chosen separately (see `gameLanguage` in `launcher/game.go`): a language counts only if both its text (`System\HPMenu.<ext>`) and speech (`Sounds\AllDialog.<EXT>_uax`, English: `AllDialog.uax`) exist, because the game's language setting also selects the speech file. The co-op messages in the game are in `gameTexts` in `launcher/gametext.go`; add the new language there too. For a language whose letters the game's fonts lack (Chinese), also name a Windows font in `nativeFont`: the mod then draws with that font (as the game does for its own Asian versions) and the text files are written as UTF-16.

### Layout

```
launcher/
  main.go     startup, local server, window, maintainer commands
  hidden.go   runs without a console: messages, second start
  app.go      lobby state, host/join, solo, character choice
  nostr.go    lobby list and encrypted handshake
  tunnel.go   WebRTC connection to the partner
  bridge.go   UDP bridge between that connection and the game
  keyrows.go  our keys on the game's page of key bindings
  rejoin.go   getting back into a running co-op game
  sharedsave.go  the last shared saves with each partner, to go on later
  startpoint.go  start points (new game, chapters with their progress, custom maps, save)
  game.go     game folder detection, co-op settings, game language, launch
  instance.go the launcher's own game copies (links, settings, M212 mod
              folder), cleanup of older setups
  gametext.go co-op messages in the game, written as HP2Coop.<ext> localization
  config.go   settings
  i18n.go     message keys, allowed languages
  server.go   local API and security headers
  modbuild.go builds HGame.u (sources, "injects", UCC) and our packages in the
              build copy
  modstate.go runs the build in the background, shown in the UI
  characters.go  reads characters.json, generates the mod's character list
  draconia.go generates the Draconia Malfoy model and textures
  ladyback.go closes the back of the Pink Lady's dress
  retarget.go gives every character its own skeleton with Harry's movements
  broom.go    puts every character on Harry's broom (Quidditch)
  preview.go, pose.go  3D character previews in the interface
  coopicons.go icons of the co-op buttons in the ESC menu
  update.go   one-click updates, signature check
  keyfile.go  the maintainer's password-protected release key
  picker.go   Windows folder dialog; uiwatch.go ends the launcher when its window closes
  modsrc/     UnrealScript: our changed co-op mod classes + our own classes,
              Draconia import, hash lists of the game and co-op mod sources,
              coopmod-changes.diff (our changes against the original;
              refresh: HP2_COOP_DIFF=1 go test -run WriteCoopModDiff),
              HP2CoopExt/ (our own package)
  characters.json  selectable characters (the mod's list is generated from it)
  web/        interface (index.html, app.js, i18n.js, style.css)
```

---

## Privacy

The launcher has no account, no telemetry and no server of ours. It connects to others only for what you use it for:

- **Lobbies and joining:** public Nostr relays (listed in `launcher/nostr.go`) carry your lobby (name, player name, chosen start) and the encrypted handshake. They see your IP address and a random player key made on your PC.
- **The connection between two players:** public STUN servers of Google and Cloudflare tell the launcher its own address; after that game data and chat go directly and encrypted to the other player, who sees your IP address.
- **Updates:** GitHub is asked for the newest release at the start.

Settings, logs and saved games stay on your PC (`%APPDATA%\HP2CoopLauncher`, `Documents\HP2Coop-*`); delete these folders to remove them.

---

## License

The launcher and our own mod code are open source under the [MIT license](LICENSE). The co-op mod's classes in `launcher/modsrc/coopmod` are by jenyaalexanov, also [MIT](launcher/modsrc/coopmod/LICENSE). Neither covers the game, the M212 engine or the Extended Mod, which are not part of this repository.

---

## Credits

- **Metallicafan212** for the M212 engine
- **DivingDeep39** and **Liuke Withoutacoolname** for the [HP2 PC Extended Mod](https://hp-games.net/mods-cs-hp2pcextendedmod-en), its add-ons and [Cut & Restored Maps](https://hp-games.net/mods-cs-cutandrestoredmaps-en), which the co-op builds on (each player installs them from there)
- **jenyaalexanov** for [hp2-coop-multiplayer](https://github.com/jenyaalexanov/hp2-coop-multiplayer) (MIT license). Its original classes at a fixed commit are in `launcher/modsrc/coopmod` together with its license (`launcher/modsrc/coopmod/LICENSE`); `launcher/modsrc/HGame` holds our changed versions of some of them (diff: `launcher/modsrc/coopmod-changes.diff`) and our own classes.
- **Die4Ever** for the [unrealscript-injector](https://github.com/Die4Ever/unrealscript-injector) whose `injects` mechanism `modbuild.go` follows.
- Draconia Malfoy is generated on your PC by `launcher/draconia.go`; Harry's skeleton, Draco's head and Hermione's hands come from your own game files. The other characters' animation sets are made on your PC from Harry's (`launcher/retarget.go`).

## Legal notice

This is an unofficial, non-commercial fan project, made as a hobby for the community. It is not affiliated with, endorsed, sponsored or approved by Electronic Arts, KnowWonder, Warner Bros. Entertainment, J.K. Rowling or Wizarding World Digital.

- HARRY POTTER characters, names and related indicia are © & ™ Warner Bros. Entertainment Inc. *Harry Potter and the Chamber of Secrets* (PC, 2002) is © Electronic Arts Inc. All other trademarks belong to their owners. The names of the game and its characters are used here only to say what the project works with.
- **You need your own, legally obtained copy of the game.** The project does not replace a purchase and does not work without one.
- **No game files are included or distributed**: no maps, models, textures, sounds, music, texts or compiled game packages. Everything the co-op mode needs from the game (character models, animations, the compiled `HGame.u`) is made on your own PC from your own copy. Saved games are never sent between players.
- The classes and textures of HGame come from your own installed game with the Extended Mod, which each player installs from its own page; nothing of them is in this repository or downloaded by the launcher.
- **Nothing is sold.** The launcher is free; there are no payments, ads, donations, paid features or in-game purchases, and the project does not earn money in any other way.
- The launcher does not bypass or change any copy protection or license check of the game; the game's own files stay untouched.

If you hold rights in any of this and want something changed or removed, please contact the repository owner; we will respond promptly.
