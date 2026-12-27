# Breach • ccba05-prep3

## Play and update

Extract the entire player ZIP. Run `Breach/Breach.exe` on Windows or `Breach/Breach.x86_64` on Linux. Keep the game files together. Players on the original release or earlier prototypes need to install this version once.

From the main menu choose **Check for updates → Download and install → Restart now**. Everyone joining a match needs the same build. The game checks the latest public release of [Meccanizer/Breach](https://github.com/Meccanizer/Breach/releases/latest) only when asked. It verifies the download against GitHub's SHA-256 digest before extracting the player files. A failed check leaves the running copy intact.

Keep using the same shortcut. Updated versions are stored in `breach-updates` under the game's user data directory. Settings and the original copy survive updates. To start the original copy for troubleshooting, hold Shift while starting it or pass `-- --skip-update`. To reset the selected build, close the game and rename `active.txt` in that folder. Old numbered folders other than the active build can be removed while the game is closed.

## Controls

- Settings is available in the main menu, lobby and Esc menu. Native resolution and FXAA are the defaults. Classic pixels restores the old rendering. Select a binding and press a key or mouse button. Assigning an occupied input swaps the two controls. Esc cancels capture. F1 shows the current controls and F11 toggles fullscreen.
- Defenders have 35 seconds to search. Attackers can move outside to choose an entrance. The house barriers drop and combat starts together.
- Duplicate weapons supply their remaining ammunition if you have a spare magazine slot. An empty weapon or full pack leaves the item in place.

## Multiplayer

Choose **Host a match** and copy the code once it appears. Share it privately with your group. Guests can copy the code and click **Paste & join**, or type it and press Enter. Everyone uses the same code. The host can press **Esc → Return everyone to lobby** during a match. This clears the score and keeps the players, teams and invite code. **End session and leave** disconnects the group.

Direct connections work on a LAN, a shared VPN, or when the host has a reachable UDP port. The lobby tells the host which route the game found. A router that filters incoming traffic can prevent internet joins. If that happens, another player can host or everyone can use a shared VPN.

### Optional automatic introductions for internet play

The project ships without a public server. To enable automatic guest introductions on compatible routers, run the included Python 3 helper on a publicly reachable machine you control with UDP port 24580 open.

```sh
python3 tools/rendezvous.py --bind 0.0.0.0
```

Before distributing the project, put the helper’s IPv4 address in `game/network.cfg` in the `ipv4` field. All copies need the same setting. Players still share only one code. The helper sees the endpoints and a temporary room ID. It forwards guest addresses to the host, never the game password or gameplay traffic. It cannot relay a match through routers that block peer connections.

## Publishing updates

The maintainer must push the source changes, including `.github/workflows/release.yml`, to the public Meccanizer/Breach repository. Check the **Actions** tab for **Breach player releases**. The workflow requests repository contents write access only for the publish job. It runs on game or build changes pushed to main, or manually from main. A successful run publishes a numbered GitHub release containing both player ZIPs. A source commit alone is invisible to players until the release succeeds.

The workflow stamps `game/build.cfg` and `version.txt` from the GitHub run ID. Keep the tag `breach-<number>`, asset names `Breach.zip` and `Breach-linux.zip`, and the archive layout from `tools/player_zip.py`. Treat published versions as immutable. Use a fresh workflow run to publish a fix. The initial local builds use serial 1. No personal GitHub token belongs in the game.

## Development

For the source project, import `game/project.godot` in Godot 4.8 Standard, wait for asset import, then press F5. The editor always opens the development project. The player builds follow the active update. The project ZIP includes the debug extensions for Windows and Linux.

For a native rebuild, populate `extension/godot-cpp` from https://github.com/godotengine/godot-cpp at revision `7d69bf2` and run `scons` from the project root with a C++17 compiler. The build also produces `build/core_tests` (`.exe` on Windows). After import, run the gameplay checks from the project root with `godot --headless --path game --script ../tests/round_checks.gd`.
