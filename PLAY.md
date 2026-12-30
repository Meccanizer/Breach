# Breach • ccba05-prep5

## Play and update

Extract the entire player ZIP. Run `Breach/Breach.exe` on Windows. Keep the game files together. Players on the original release or earlier prototypes need to install this version once.

From the main menu choose **Check for updates → Download and install → Restart now**. Everyone joining a match needs the same build. The game checks the latest public release of [Meccanizer/Breach](https://github.com/Meccanizer/Breach/releases/latest) only when asked. It verifies the download against GitHub's SHA-256 digest before extracting the player files. A failed check leaves the running copy intact.

Keep using the same shortcut. Updated versions are stored in `breach-updates` under the game's user data directory. Settings and the original copy survive updates. To start the original copy for troubleshooting, hold Shift while starting it or pass `-- --skip-update`. To reset the selected build, close the game and rename `active.txt` in that folder. Old numbered folders other than the active build can be removed while the game is closed.

## Controls

- Settings is available in the main menu, lobby and Esc menu. Master volume saves automatically, including mute at zero. Native resolution and FXAA are the defaults. Classic pixels restores the old rendering. Select a binding and press a key or mouse button. Assigning an occupied input swaps the two controls. Esc cancels capture. F1 shows the current controls and F11 toggles fullscreen.
- Defenders have 35 seconds to search. Attackers can move outside to choose an entrance. Striped barriers block movement until combat starts. They appear as you approach and fade out beyond 7 meters. Map weapons come with one to three full spare magazines or shell cartons.
- Attackers start with one loaded magazine, five spares and a medkit. Breachers bring five small and two heavy charges. Use H to heal with default bindings.
- Empty packs give a 10% speed boost. Guns, armor, ammunition and supplies reduce speed down to a minimum of 80% before aiming, healing and other movement modifiers.
- All guns fire at 456 m/s. Wooden doors shatter at 35% damage.
- On death, the body falls under physics in the direction of the hit. A pistol gives a small push. Sniper rifles and shotguns hit hardest. Each computer simulates the fall locally, so the final pose can vary.
- Duplicate weapons supply their remaining ammunition if you have a spare magazine slot. An empty weapon or full pack leaves the item in place.

## Multiplayer

If the guest sees a frozen view outside and the host waits for everyone to load, check the files on both computers. The prep5 debug export needs `core.windows.template_debug.x86_64.dll` beside `Breach.exe` and `Breach.pck`, including under Proton or Wine. Release exports use `core.windows.template_release.x86_64.dll`. Extract the complete matching ZIP and restart the game.

For Steam play, start Steam and sign in. Choose **Host on Steam** to create a public lobby, then other players can choose **Find servers**, select your lobby and choose **Join server**. Uncheck **Show in server browser** for a friends-only lobby. Hosts can also choose **Invite Steam friends**, and friends can accept the invitation through Steam. Both players need the same build and separate Steam accounts. The prototype uses Steam's shared test App ID 480 (Spacewar); a production release needs its own App ID. If Steam or its overlay is unavailable, use the code option below.

The first Steam-enabled build must be installed from a complete player ZIP: older versions of the updater don't install the new Steam libraries. Keep the Steam DLLs beside Breach.exe and Breach.pck.

For friends on the same LAN or shared VPN, check **Skip router check (LAN / VPN only)** beside **Host with code** for an instant invite. The game remembers your choice. Leave it unchecked for internet hosting so the game can find your public address and try to open a port.

Choose **Host with code** and copy the code once it appears. Share it privately with your group. Guests paste the code into **Code from the host** and select **Join**. If the game displays an answer code, send it back to the host, who enters it and selects **Let in**. Leave the guest window open while connecting. The host can press **Esc → Return everyone to lobby** during a match. This clears the score and keeps the players, teams and invite code. **End session and leave** disconnects the group.

Direct connections work on a LAN, a shared VPN, or when the host has a reachable UDP port. The lobby tells the host which route the game found. A router that filters incoming traffic can prevent internet joins. If that happens, another player can host or everyone can use a shared VPN.

## Publishing updates

The maintainer must push the source changes, including `.github/workflows/release.yml`, to the public Meccanizer/Breach repository. Check the **Actions** tab for **Breach player releases**. The workflow requests repository contents write access only for the publish job. It runs on game or build changes pushed to main, or manually from main. A successful run publishes a numbered GitHub release containing the Windows player ZIP. A source commit alone is invisible to players until the release succeeds.

The workflow stamps `game/build.cfg` and `version.txt` from the GitHub run ID. Keep the tag `breach-<number>`, asset name `Breach.zip`, and the archive layout from `tools/player_zip.py`. Treat published versions as immutable. Use a fresh workflow run to publish a fix. The prep5 local build uses serial 3. No personal GitHub token belongs in the game.

## Development

For the source project, import `game/project.godot` in Godot 4.8 Standard, wait for asset import, then press F5. The editor always opens the development project. The player builds follow the active update. The project ZIP includes the debug extension for Windows.

For a native rebuild, populate `extension/godot-cpp` from https://github.com/godotengine/godot-cpp at revision `7d69bf2` and run `scons` from the project root with a C++17 compiler. The build also produces `build/core_tests` (`.exe` on Windows). After import, run the gameplay checks from the project root with `godot --headless --path game --script ../tests/round_checks.gd`.

For a local Windows debug export, package with `python3 tools/player_zip.py --debug build/Breach-prep5.zip 3 build/prep5/Breach.pck build/prep5/Breach.exe game/bin/core.windows.template_debug.x86_64.dll`. Use the matching debug executable. Published updates require release exports and the default release packaging mode.
