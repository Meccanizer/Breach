# Suppression and camera shake

Run with the Windows Godot 4.8 console executable from the project root:

```bat
"%GODOT_EXE%" --headless --editor --path game --import
"%GODOT_EXE%" --headless --audio-driver Dummy --path game --script ../tests/suppression_checks.gd
"%GODOT_EXE%" --headless --audio-driver Dummy --path game --script ../tests/hand_grenade_checks.gd
```

Suppression follows actual bullet segments within 3 meters of the local player's head. Proximity scales each weapon's `suppression` value in `game/data/*.tres`; the presets follow cartridge power. Repeated shots build pressure to 1. A trigger shot contributes at most once, with all shotgun pellets sharing its budget. Own fire is excluded. A solid surface between the closest point of the flight path and the head blocks pressure; rounds that penetrate and emerge nearby can suppress.

Pressure closes a soft vignette, shakes the view, and adds weapon sway, including the barrel's aimed direction. It starts recovering after 0.65 seconds without another near miss, at 0.32 per second. Effects clear on phase changes, death, scouting, or free flight. These are local presentation/handling effects driven by the existing replicated projectiles and grenade bursts, with no new suppression network packets.

Charges, launcher explosions and frag grenades give a stronger brief camera impulse nearby, reduced behind cover. Flashbang shake follows the same distance, cover and facing calculation as blindness. Nearby visible remote muzzle flashes give a much smaller impulse. The offset is added to the regular view pose without changing the stored mouse-look angles.

## Manual checks on Windows

- Have another player fire pistols, rifles, machine guns and sniper rounds close past your head. Compare one shot with sustained fire. Watch the edges close and the sights wander; stop firing and check smooth recovery.
- Repeat while aiming, leaning, crouching and reloading. Check that the weapon, hands and bullet direction remain together, and that the mouse retains control.
- Fire your own weapon next to a wall: it must not build suppression. Have another player shoot a solid wall in front of you, then repeat through a fresh breach or penetrable surface.
- Compare nearby and distant charge, launcher and frag explosions; repeat behind cover. Shake should be brief, stronger nearby, and reduced by cover.
- Detonate flashbangs in front, behind and beyond a solid wall. Front-facing exposure should shake more; a solid wall should block the flash reaction.
- Die under sustained fire, spectate, and begin another round. The previous player's vignette and weapon sway must clear.

## Validation of this change

Windows Godot 4.8 under Wine passed all 23 suppression checks and the existing hand-grenade integration checks (31 checks). A Forward+ graphical run rendered clear and fully suppressed views without shader errors; the vignette leaves the center and HUD readable. Native Windows multiplayer feel and final balance still need human playtesting.

The broader existing `phase_checks.gd` stopped at line 104 because its fixture assumes the local role always carries `strip`. Current random role loadouts can omit that item; this was separate from the suppression checks.
