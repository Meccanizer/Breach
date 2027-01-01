# Windows combat presentation checks

Set `GODOT_EXE` to the Windows Godot 4.8 console executable and run the commands below from the project root in Command Prompt.

```bat
"%GODOT_EXE%" --headless --editor --path game --import
"%GODOT_EXE%" --headless --path game --script ../tests/projectile_presentation_checks.gd
"%GODOT_EXE%" --headless --path game --script ../tests/phase_checks.gd
"%GODOT_EXE%" --headless --path game --script ../tests/interaction_checks.gd
"%GODOT_EXE%" --path game --script ../tests/window_checks.gd
"%GODOT_EXE%" --path game --script ../tests/spatial_audio_checks.gd
```

For the loopback drop test, run the next commands in separate Command Prompt windows. Start the guest after the host writes the invite file.

```bat
"%GODOT_EXE%" --headless --path game --script ../tests/interaction_peers.gd -- host "%TEMP%\breach-invite.txt"
"%GODOT_EXE%" --headless --path game --script ../tests/interaction_peers.gd -- guest "%TEMP%\breach-invite.txt"
```

## Manual playtesting

- Use headphones on two Windows clients. Have a teammate walk and fire on either side of an intact wall, then repeat through the center and along the edge of a fresh breach. Check that stereo direction and distance remain useful, an intact wall softens the sound, and moving past an edge does not cause an abrupt jump. Repeat above or below a floor.
- Observe rifle fire from the side and at a shallow angle in bright and dark rooms. Check that the projectile reads as a small slug with a brief wake and stays on its flight path. Compare armored and unarmored player hits with impacts on brick, wood and glass.
- View an intact window during prep from both teams, then break a pane as a defender and check the same opening again. The frame and glass should still read as a window where intact. The attacker should see the opaque stripes even after the pane breaks. At Fight, the stripes should clear and broken glass should stay broken.
- On a remote client, right-click through several inventory cells quickly. Drop a partially loaded gun and magazines with different round counts and pick them back up. Check the ground placement, quantities and exact round counts. Try again under representative network latency and near stairs or a breached floor.
