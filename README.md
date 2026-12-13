# HP2 Coop Launcher

Lobby browser and online connection for the co-op mode of **Harry Potter and the Chamber of Secrets (PC, 2002)**.

Start it → pick your name → **Solo**, **Host game** or **Join game** → play together.
No port forwarding, no IP addresses to share, no router settings.

- Main menu: Solo · Host game · Join game · Profile · Options · Quit
- Lobby browser with lobby name, host and player count
- Optional lobby password
- Player name is set once (Profile)
- Character choice in your profile and in the lobby (Harry, Ron, Hermione, Hagrid, Dumbledore, Snape, Draco, Tom Riddle, Lockhart, Lucius, Ginny)
- Interface in English (default), German, French, Spanish, Italian, Polish, Portuguese and Dutch. The choice is saved locally.
- The game's language (text and speech) follows the launcher language if your copy of the game includes both for that language. Otherwise the game keeps its installed language, so no voices go missing.

> **Character choice:** the selection is already shared in the lobby. Showing the chosen character in-game will come with a later mod update.

This repository contains **only** the launcher. Game files, the M212 engine and the co-op mod are **not** included. Install them from their original sources as described below.

---

## Installation

### 1. Harry Potter and the Chamber of Secrets

You need an installed PC copy of the game (2002).
Default path: `C:\Program Files (x86)\Harry Potter\Chamber of Secrets`

### 2. M212 engine (by Metallicafan212)

An enhanced engine for HP2. The co-op mod requires it.

1. Open the official [M212 HP2 Editor/Engine Info and FAQs](https://docs.google.com/document/d/1b_AsvqQtcTTLohgOdXqTHbC-oK6-KsD5ZeBuX4Usw2A/edit) document and download the current installer. More info at [HP-Games.net](https://hp-games.net/metallicafan212-s-harry-potter-2-en).
2. Run the installer and select your HP2 game folder.

### 3. Co-op mod (hp2-coop-multiplayer)

The co-op base: second player character, spell sync and map changes. The launcher builds on it.

1. Download the mod from [github.com/jenyaalexanov/hp2-coop-multiplayer](https://github.com/jenyaalexanov/hp2-coop-multiplayer): **Code → Download ZIP**.
2. Extract the ZIP, for example into your game folder.
3. Copy `config.example.json` to `config.json` and set `game_path` to your game folder (double backslashes, e.g. `"C:\\Program Files (x86)\\Harry Potter\\Chamber of Secrets"`).
4. Run `Install.bat` and confirm the administrator prompt.

Afterwards your game folder contains `instances\P1` and `instances\P2`. The launcher needs these.

### 4. HP2 Coop Launcher

1. Download `HP2Coop.exe` from the **Downloads of this repository**. Do not download it from anywhere else, see [Security](#security).
2. Put it into your game folder, next to the `System` and `instances` folders.
3. Run `HP2Coop.exe`.

On first start you choose your player name. The game folder is detected automatically if the exe is inside it.

Windows may show a SmartScreen warning on first start because the file has no paid code signature. Check the checksum (see below), then click "More info → Run anyway".

---

## Playing

**Solo:** starts the normal single-player game.

**Host:** *Host game* → lobby name and optional password → *Open lobby*. When someone has joined: choose a character → *Start game*.

**Join:** *Join game* → pick a lobby → enter the password if needed → choose a character and wait for the host to start.

Each launcher starts exactly **one** game. The game starts at Privet Drive. **Keep the launcher window open while playing.** It carries the connection.

### How the connection works

| Part | Route |
|---|---|
| Lobby list and handshake | public [Nostr](https://nostr.com) relays (e.g. relay.damus.io, nos.lol). The handshake is end-to-end encrypted (NIP-44). |
| Game traffic | directly between the two PCs via WebRTC (DTLS-encrypted), NAT traversal through public STUN servers |
| Game ↔ launcher | local only, `127.0.0.1` |

On very restrictive networks (e.g. both players on mobile data or strict corporate networks) a direct connection can fail. For that case you can add your own TURN server under `extraIce` in `%APPDATA%\HP2CoopLauncher\settings.json`.

---

## Security

Goal: playing with strangers must not put anyone at risk.

**What the launcher guarantees**

- **Nothing from the network is ever downloaded or executed.** The launcher only starts the `game.exe` in your own game folder. Other players cannot send files, maps or commands.
- **Lobby and player data are treated as plain text only.** Names are sanitized, length-limited and never inserted as HTML. The interface uses a strict Content Security Policy.
- **The local control interface is locked down.** It only listens on `127.0.0.1`. Other websites cannot control the launcher, not even via DNS rebinding: host, origin and content-type checks.
- **Remote game data only reaches the game.** Packets from the other player are delivered only to the game's co-op port (`127.0.0.1:7777`), limited in size (max. 1500 bytes) and rate. No other program or port on your PC is reachable through the launcher.
- **Lobby messages are signed, the handshake is encrypted.** Nobody can impersonate your host or read your password. Join attempts are rate-limited (3 per minute per player, 10 per minute in total), so passwords cannot be brute-forced.
- **Reject reasons and messages from other launchers are whitelisted.** A remote player cannot inject text or commands into your interface.
- **No account, no passwords on servers, no telemetry.** Settings are stored locally in `%APPDATA%\HP2CoopLauncher`.

**What you should know**

- **The other player sees your IP address.** Every direct PC-to-PC connection works this way, as in many other online games. If you don't want that, use password-protected lobbies and only play with people you know.
- The game (2002) and the co-op mod process the other player's game data. The launcher limits this data, but it cannot rule out bugs in the game or the mod itself.
- **Only download `HP2Coop.exe` from this repository** and compare the SHA-256 checksum (`HP2Coop.exe.sha256`):
  ```powershell
  Get-FileHash .\HP2Coop.exe -Algorithm SHA256
  ```
  Or build the exe yourself from source (see below). Never run exe files someone sends you in a chat.

Please do not post security issues publicly. Report them to the repository owner directly.

---

## Building

Requires [Go](https://go.dev) 1.26 or newer (`winget install GoLang.Go`).

```powershell
.\build.ps1 -Version 0.1.0
```

The result is `dist\HP2Coop.exe` plus its checksum. Run the tests with `go test ./...` inside `launcher`.

### Testing two players on one PC

For development only. Normal players always run one launcher with one game.

```powershell
.\TestLocal.ps1
```

This starts two launchers with separate profiles (`host` and `client`). Host a lobby in one window and join it from the other.

### Adding a language

Copy the `en` block in `launcher/web/i18n.js`, translate the values, and add the language code to `LANGUAGES` (same file) and to `languages` in `launcher/i18n.go`. For the in-game language, add the game's localization file extension to `gameLangExt` in `launcher/game.go`. The launcher only switches the game to a language if both its text (`System\HPMenu.<ext>`) and speech (`Sounds\AllDialog.<EXT>_uax`, English: `AllDialog.uax`) exist, because the game's language setting also selects the speech file.

### Layout

```
launcher/
  main.go     startup, local server, window
  app.go      lobby state, host/join, solo, character choice
  nostr.go    lobby list and encrypted handshake
  tunnel.go   WebRTC connection and UDP bridge to the game
  game.go     game folder detection, co-op settings, game language, launch
  config.go   settings
  i18n.go     message keys, allowed languages
  server.go   local API and security headers
  web/        interface (index.html, app.js, i18n.js, style.css)
```

---

## Credits

- **Metallicafan212** for the M212 engine
- **jenyaalexanov** for [hp2-coop-multiplayer](https://github.com/jenyaalexanov/hp2-coop-multiplayer) (MIT license)

Harry Potter is a trademark of Warner Bros. This project is not affiliated with EA or Warner Bros. No game files are distributed.

## Credits

- Co-op mod: [jenyaalexanov/hp2-coop-multiplayer](https://github.com/jenyaalexanov/hp2-coop-multiplayer) (MIT License). `mod/src/HP2Coop/HGame/Classes/CoopManager.uc` and `CoopPuppet.uc` are modified copies of its files; its license is in `mod/src/LICENSE-hp2-coop-multiplayer`.
- Engine and editor: Metallicafan212's M212 HP2 engine (not included, see above).
- Draconia Malfoy: generated by `mod/draconia/make_draconia_custom.py` on your PC; Harry's skeleton and Draco's head are read from your own game files, nothing from the game is in this repository.
