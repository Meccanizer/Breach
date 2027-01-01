# Environmental destruction on Windows

- Melee, bullets, and thrown impacts use the same wall-junction geometry as charges. Small impacts keep their original scale and material limits. The host sends the affected wall cells through the existing reliable destruction channel.
- Exposed wall edges can sample both sides of the existing lightmap and nearby baked probes. The wall faces keep their original charts. The dining table, piano, mailboxes, and stacked furniture have geometry corrections with their original baked UV layout. The Hallway jambs meet the header without overlapping it.
- A corner post breaks as part of the hole in the wall the charge is on: its gap meets the edge of that hole at the same heights, only floor and ceiling hold it, and nothing one piece wide is left. A charge on the post itself opens it as far as the walls around it.
- Rugs, doormats, and wall carpets lose the portions spanning broken panels. Rigid wall hangings and ceiling fixtures come loose when their mounts fail. The Hallway fixtures and notes disappear when their backing is destroyed.
- Shot or melee damage can break a door frame. A charge on its leaf or a nearby exposed blast can also destroy it. The frame collision and attached leaves are removed on both peers. Frame damage uses protocol r6.
- Thin wood, plastic, and fabric pass more bullet energy than thick materials. Thick metal can stop rounds. Penetration preserves the heading, and shots lose speed and damage along longer or glancing paths. Nearby charges can break multi-part furniture at its joints.

## Automated checks

Run from the project root with Windows Godot 4.8 and a Windows C++ toolchain. These commands build the extension and tests and import the project.

```powershell
scons platform=windows
.\build\core_tests.exe
godot --headless --editor --path game --import
godot --headless --path game --script "$PWD/tests/destruction_checks.gd"
godot --headless --path game --script "$PWD/tests/slab_checks.gd"
```

Run the focused multiplayer test in two terminals. Start the host first and wait for it to write the invite file.

```powershell
godot --headless --path game --script "$PWD/tests/destruction_peers.gd" -- host "$env:TEMP/breach-frame-invite.txt"
godot --headless --path game --script "$PWD/tests/destruction_peers.gd" -- guest "$env:TEMP/breach-frame-invite.txt"
```

The Windows binaries passed the native suite, map destruction and slab checks, and the focused loopback test under Wine. Both peers saw the same missing frame and leaf and a fresh frame in the next round. A Windows Forward+ render captured a Hallway breach, and the import audit found matching baked UVs across all 123 compared OBJ models. The broader match loopback matched the slab and frame destruction milestones and reported failures in the window-overlay coverage assertions.

## Manual Windows playtest

- Compare the remaining plaster, exposed edges, and shadows after blasting inside and outside corners in the house and apartments. Check both static and live-sun maps.
- Blow through the middle and edge of a surface behind a rug or wall carpet. Walk past the opening at a shallow angle and check that supported fabric still lines up with the wall or floor. Look beneath a breached slab for a released fixture.
- Shoot and melee a jamb on an open door, then blast a barred or double door. Check that the trim vanishes, the loose door clears the opening, and a guest can walk through the same space.
- Fire through wood, upholstery, and appliances at straight and shallow angles. Compare protection and part durability, then blast nearby furniture and look for clipping or jitter among the loose pieces.
- View the dining table, piano, mailbox lid, stacked furniture, and Hallway trim from shallow angles while moving. Recheck lighting and flicker on native Windows hardware.
