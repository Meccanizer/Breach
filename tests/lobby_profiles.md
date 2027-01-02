# Lobby profiles and teammate tags

Run the Windows Godot 4.8 console executable with `--headless --path game --script ../tests/lobby_profile_checks.gd` for roster counts, start eligibility, delayed picture delivery, cached texture reuse, invalid image rejection, fallback tiles, and a full 32-player roster. Omit `--headless` and append `-- <existing screenshot directory>` to capture three window sizes.

Run `--headless --path game --script ../tests/player_view_checks.gd` for compact teammate tags, reveal visibility, crosshair fading, death and spectator behavior. `package_checks.gd` also checks the package carrier tag.

For live Steam verification, sign into separate Steam accounts and join the same Steam lobby. Confirm each player sees both profile pictures beside lobby names. Start a match on the same team: the remote player's picture should appear beside their smaller blue name and fade with it near the crosshair. Leave and reconnect, switch sides, and return to the lobby. Verify missing avatars fall back to initials without changing the roster or blocking match start. Code-connected remote players use initials because the direct transport does not establish a Steam identity.

Validated locally using Windows Godot under Wine: rendered lobby layouts at 960×600, 1280×720, and 1920×1080; simulated asynchronous Steam pictures and cache reuse. Live downloads with signed-in Steam accounts remain a manual check.
