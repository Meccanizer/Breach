# Breach • ccba05-prep5

## Play and update

Extract the entire player ZIP. Run `Breach/BreachGame.exe` on Windows. Keep the game files together. Players on the original release or earlier prototypes need to install this version once.

From the main menu choose **Check for updates → Download and install → Restart now**. Everyone joining a match needs the same build. The game checks the latest public release of [Meccanizer/Breach](https://github.com/Meccanizer/Breach/releases/latest) only when asked. It verifies the download against GitHub's SHA-256 digest before extracting the player files. A failed check leaves the running copy intact.

Keep using the same shortcut. Updated versions are stored in `breach-updates` under the game's user data directory. Settings and the original copy survive updates. To start the original copy for troubleshooting, hold Shift while starting it or pass `-- --skip-update`. To reset the selected build, close the game and rename `active.txt` in that folder. Old numbered folders other than the active build can be removed while the game is closed.

## Controls

- **Middle click** during Looting or Fight to ping where you aim. Only your team sees the mark and hears the radio callout. Defenders can identify visible weapons and supplies. Attackers always mark a location. Your latest ping lasts six seconds and replaces your previous mark.

- During Looting, defenders can strike windows, doors and other surfaces with **V**. Players cannot hurt each other yet. Attackers can scout outside and plant charges while the barriers are up.
- With charges in your pack, press **5** for small or **6** for heavy, then left-click a breakable surface within 2.4 meters. **G** cycles charge types. Planted charges stay in place when Fight begins. Press right-click during Fight to detonate your charges of the selected type. Holding it before Fight won't trigger them.
- **7** equips smoke, **8** frag, and **9** flash grenades. Hold **left click** to aim with a visible trajectory and bounce preview; release to throw once the fight begins. The cross marks the predicted fuse position. Selecting the same grenade again or a weapon puts it away; opening a menu cancels aiming. Fuses start when thrown, so holding aim does not cook the grenade.
- Frags explode after 3 seconds, damaging exposed players within 7 meters and pushing nearby furniture. Flashes burst after 1.6 seconds, briefly whitening the screen of exposed players within 18 meters; distance and looking away reduce the effect. Solid walls protect against both. Riflemen bring frags, point troopers bring flashes, and both appear among house loot. Free play offers unlimited grenades through their keys.
- Once the winner appears, survivors can still shoot anyone, including teammates, until reset. These deaths don't affect the result or competitive stats.

- **Mouse** settings save and apply immediately in the main menu, lobby and Esc menu. Sensitivity ranges from 0.10× to 4.00×. The aim-down-sights multiplier ranges from 0.10× to 2.00× and blends in as you raise the sights. Both default to 1.00× with Invert Y off. **Reset mouse** keeps your bindings. **Reset controls** also restores all default bindings.
- **Wheel up / down** selects the previous / next occupied weapon slot and wraps at either end. The number keys still select a slot directly. You can rebind the wheel to single-press actions. It leaves menus, inventory, spectating and occupied hands alone. In debug free play, Page Up / Page Down adjust bullet speed.
- Enable **Toggle crouch** and **Toggle lean** in Settings → Controls and video to press once to hold the stance and again to release. Both crouch bindings share the same toggle; pressing the opposite lean switches sides. Hold behavior remains the default.
- **Tab** toggles inventory and the team scoreboard together. While dead or spectating, the same binding toggles the scoreboard alone. Rebinding inventory moves both to the new control. Each other player has a local voice slider from 0% (mute) to 200%; volumes save automatically.
- **F** opens and closes doors, drawers and cupboards, and picks up the gun or item in reach. It also sets down a small thing you carry. **E** only leans right. Cupboard doors take about 0.14 seconds to swing open. You can grab the next item while your first gun comes up. If your hands are busy, press again when they’re free. The host decides contested pickups.
- **F** or **T** picks up the furniture you look at, up to 100 kg. A ghost shows where it would go: green where it can stand, red where it can’t. Hold **R** to spin it continuously, or use the **mouse wheel** for precise turns. **G** tips it over a quarter; **left click**, **F** or **T** puts it down. Furniture can be stacked on other furniture: look at its top, or high on its side. It needs a hold under it, and falls when what it stands on is taken or destroyed. Broken pieces and small loose things are not in the way. You can’t shoot, throw it or drop it meanwhile, and heavy pieces slow you down.
- Loose planks are stacked inside windows. **F** picks one up directly in your hand; aim at a nearby window from inside and press **F** to nail it across. Add more planks to cover the opening. Planks use no inventory slots and can still be set down or thrown away from a window.
- **H** or selecting a medkit in inventory draws it. Press **Fire** (left click by default) to treat. The host spends one kit on acceptance. Full health and rejected requests cost nothing. The bar tracks up to 40 HP over four seconds at 45% movement speed before other modifiers.
- **H** or **X** puts the kit away. Selecting a valid weapon slot or charge also cancels treatment. You keep the HP already restored. An accepted kit is spent even if you cancel. Death and round end stop treatment. Tab and Esc alone leave it running. Treatment is available to defenders during search and both teams during combat.

- Settings is available in the main menu, lobby and Esc menu. Master volume saves automatically, including mute at zero. **Native + retro colors** is always on, including with older settings. The game draws 3D at full window resolution and applies the color effect before drawing menus and the HUD. FXAA defaults to on and VSync to off. **FPS limit** defaults to **Monitor**, the refresh rate of the screen the window is on; you can pick 60, 120, 144, 165, 240 or Unlimited instead. With VSync on, a limit at or above the refresh rate is set about 5% above it, so the two do not fight. Anti-aliasing, VSync and the limit remain adjustable. Select a binding and press a key or mouse button. Assigning an occupied input swaps the two controls. Esc cancels capture. F1 shows the current controls and F11 toggles fullscreen.
- Defenders have 35 seconds to search. Attackers can move outside to choose an entrance. The movement barrier stays up until Fight and its stripes fade beyond 7 meters. Map weapons come with one to three full spare magazines or shell cartons. The rare defender M79 pickup has only its one loaded grenade, with no map-spawned spare grenades.
- Windows keep their translucent stripes at any distance during preparation. One fist or weapon-butt hit on the glass shatters the pane. Boards and frames take damage separately. At Fight the stripes disappear and broken panes stay open until the next round.
- Plant either charge on the floor or the ceiling below it to open a path between rooms. Aim clear of walls and stairs. A heavy charge makes a wider opening for dropping through.
- Attackers start with one loaded magazine, five spares and a medkit. Breachers bring five small and two heavy charges.
- Empty packs give a 10% speed boost. Guns, armor, ammunition and supplies reduce speed down to a minimum of 80% before aiming, healing and other movement modifiers.
- All guns fire at 456 m/s. Wooden doors shatter at 35% damage.
- A helmet breaks on the first headshot it protects against. You still lose health, and a powerful shot can kill. Pellets from one shell share the protection. Pick up another helmet to cover your head again.
- On death, the body falls under physics in the direction of the hit. A pistol gives a small push. Sniper rifles and shotguns hit hardest. Each computer simulates the fall locally, so the final pose can vary.
- Duplicate weapons supply their remaining ammunition if you have a spare magazine slot. An empty weapon or full pack leaves the item in place.

## Multiplayer

The host counts each death once during Fight. An enemy kill gives the final shooter one kill and every other connected teammate who took health from that enemy during the same life one assist. Friendly fire and self-damage give no kill or assist credit. Totals carry across rounds and side swaps. Returning to the lobby clears them.

The server lobby uses the in-game HUD styling, with team rosters and profile tiles next to player names. Steam connections show Steam profile pictures in the lobby and beside in-game player tags; unavailable pictures and code-connected peers use initials. Smaller blue names mark living teammates and fade with their profile tiles near your crosshair. During Fight, all defenders receive an immediate **A defender is outside** alert whenever a defender steps outside; the alert gives no name or location. The exiting defender keeps their personal three-second countdown. Attackers see an orange **OUTSIDE** marker over each defender who spends three continuous seconds outside. Stepping back inside clears the marker and resets the timer. The balcony counts as outside and the enclosed veranda counts as inside.

Other players can see your drawn weapon, stowed guns, armor, spare magazines and supplies. A single model represents each kind of stacked supply.

If a round has started but movement or aiming stops, run each copy with `-- --trace-controls` and compare the `Round` entries in the Godot logs for the same serial number. The logs show readiness, phase delivery, input locks, scouting, spectator state, window focus, menus and mouse mode. Movement stays locked during countdown and after death. The rifle stays locked during Looting. Returning focus should recapture the mouse unless a menu or inventory is open.

If the guest sees a frozen view outside and the host waits for everyone to load, check the files on both computers. The prep5 debug export needs `core.windows.template_debug.x86_64.dll` beside `BreachGame.exe` and `BreachGame.pck`, including under Proton or Wine. Release exports use `core.windows.template_release.x86_64.dll`. Extract the complete matching ZIP and restart the game.

For Steam play, start Steam and sign in. Choose **Host on Steam** to create a public lobby, then other players can choose **Find servers**, select your lobby and choose **Join server**. Uncheck **Show in server browser** for a friends-only lobby. Hosts can also choose **Invite Steam friends**, and friends can accept the invitation through Steam. Both players need the same build and separate Steam accounts. The prototype uses Steam's shared test App ID 480 (Spacewar); a production release needs its own App ID. If Steam or its overlay is unavailable, use the code option below.

The first Steam-enabled build must be installed from a complete player ZIP: older versions of the updater don't install the new Steam libraries. Keep the Steam DLLs beside BreachGame.exe and BreachGame.pck.

For friends on the same LAN or shared VPN, check **Skip router check (LAN / VPN only)** beside **Host with code** for an instant invite. The game remembers your choice. Leave it unchecked for internet hosting so the game can find your public address and try to open a port.

Choose **Host with code** and copy the code once it appears. Share it privately with your group. Guests paste the code into **Code from the host** and select **Join**. If the game displays an answer code, send it back to the host, who enters it and selects **Let in**. Leave the guest window open while connecting. The host can press **Esc → Return everyone to lobby** during a match. This clears the score and keeps the players, teams and invite code. **End session and leave** disconnects the group.

Direct connections work on a LAN, a shared VPN, or when the host has a reachable UDP port. The lobby tells the host which route the game found. A router that filters incoming traffic can prevent internet joins. If that happens, another player can host or everyone can use a shared VPN.

## Publishing updates

The maintainer must push the source changes, including `.github/workflows/release.yml`, to the public Meccanizer/Breach repository. Check the **Actions** tab for **Breach player releases**. The workflow requests repository contents write access only for the publish job. It runs on game or build changes pushed to main, or manually from main. A successful run publishes a numbered GitHub release containing the Windows player ZIP. A source commit alone is invisible to players until the release succeeds.

The workflow stamps `game/build.cfg` and `version.txt` from the GitHub run ID. Keep the tag `breach-<number>`, asset name `Breach.zip`, and the archive layout from `tools/player_zip.py`. Treat published versions as immutable. Use a fresh workflow run to publish a fix. The prep5 local build uses serial 3. No personal GitHub token belongs in the game.

## Development

See [breaching and window checks](tests/breaching.md) for protected surfaces, opening sizes, scene generation and the two-player test.

Run `godot --headless --path game --script ../tests/player_info_checks.gd` for scoring and house boundaries. Use `../tests/player_view_checks.gd` for the HUD and equipment checks. To save screenshots, omit `--headless` and append `-- /path/to/existing/directory`. On Linux, `bash tests/assisted_kill.sh` runs a host and two guests over loopback and checks their scores, equipment, reveals and resets.

Run `godot --headless --path game --script ../tests/phase_checks.gd` for the action rules. On Linux, run `tests/repeated_rounds.sh` for a host and two local guests across 12 accelerated rounds. Add `--windowed-guest` to test mouse capture on a desktop where the test can take focus. The script prints its temporary log directory. All peers need the same round protocol and a rebuilt native extension.

For the source project, import `game/project.godot` in Godot 4.8 Standard, wait for asset import, then press F5. The editor always opens the development project. The player builds follow the active update. The project ZIP includes the debug extension for Windows.

For a native rebuild, populate `extension/godot-cpp` from https://github.com/godotengine/godot-cpp at revision `7d69bf2` and run `scons` from the project root with a C++17 compiler. The build also produces `build/core_tests` (`.exe` on Windows). After import, run the gameplay checks from the project root with `godot --headless --path game --script ../tests/round_checks.gd`.

Run `godot --headless --path game --script ../tests/interaction_checks.gd` for mouse input, wheel cycling, looting and treatment checks. Append `-- --test-profile` in a disposable user profile to also test saving and resetting settings. For a two-peer check, run `godot --headless --path game --script ../tests/interaction_peers.gd -- host breach-test-invite.txt`, then run the same command with `guest` in a second terminal in the same directory. Use a fresh invite filename for each run.

For a local Windows debug export, package with `python3 tools/player_zip.py --debug build/Breach-prep5.zip 3 build/prep5/BreachGame.pck build/prep5/BreachGame.exe game/bin/core.windows.template_debug.x86_64.dll`. Use the matching debug executable. Published updates require release exports and the default release packaging mode.

See [combat measurements and multiplayer checks](tests/combat.md) for the weapon comparison and repeatable test commands.

## Hosting a playtest

Press **F8** in a hosted round or solo practice. **Esc** or **F8** closes the panel. The match keeps running while you use it. Select a player from the team roster on the left to target them in **Players** or **Weapons & items**. Only the host has the panel.

- **Players** shows the selected player's health, current team and pack. Go and Bring move one player beside the other. Revive works in place during a live round. Respawn returns the player to their starting position and loadout. Team changes apply next round. Flight uses movement keys, Space to climb, crouch to descend and Shift for speed.
- **Weapons & items** searches the existing equipment catalog. Normal pack limits apply. Clear the pack first if you need a completely different loadout. Refill tops up guns, spare magazines, worn armor and carried supplies.
- **Destruction** uses the host's aim. Line up the crosshair before pressing F8. Breach triggers a damaging blast. Restore can select the former location of a missing surface or piece of furniture. For secondary damage like detached trim, broken locks and fallen objects, **Reset map + round** reloads the current round, including players and loot.
- **Round** can start preparation during countdown, skip to the fight, freeze the clock, adjust it by 30 seconds, force a win or clear team wins. Freezing the timer leaves combat running. Start during play advances to a fresh round. Restart and map changes keep the round number. Break-in and Hallway are the available playable scenes.
- **Debug** overlays remain visible after closing the panel. Bullet contacts show PASS or STOP. Registration shows the raw body hit, while damage shows actual HP lost. Surface health is the percentage of intact panel area. Cyan outlines show the solid collision rectangles.

**Disable all cheats** turns off god mode, unlimited ammo, flight, the clock freeze and debug overlays. It does not undo grants, damage or score changes. Cheats end at the round boundary. All players need the updated Windows extension and matching network version.
