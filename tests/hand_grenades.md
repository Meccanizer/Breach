# Hand grenades

Run on Windows Godot 4.8 after importing the game:

```text
godot --headless --path game --script ../tests/hand_grenade_checks.gd
```

The integration check covers all three grenades' hold/release state and visible arcs, canceling on stow, host inventory spending and launch validation, speed limits, frag damage, flash distance/facing/wall protection, swept bounce collision, fuse expiry, and round cleanup.

Manual Windows playtest:

- In free play, equip smoke (7), frag (8), and flash (9). Hold left click, move the view, and check the arc and fuse marker. Release to throw; waiting while aiming must not start the fuse.
- Aim toward a wall and a floor. Check that the preview bounces and the grenade follows it. Throw beside a doorway to check the release position stays outside nearby walls.
- Open inventory, pause, switch weapons, and switch grenades while aiming. Releasing afterward must not throw the previous grenade.
- In a host/guest round, use rifleman for frags and point trooper for flashes, or find them as defender loot. Check hand models, inventory counts, drops, and matching bursts on both peers. Throws must wait until Fight.
- Compare a flash in front, behind, farther away, and behind an intact wall. Check fade recovery and that flashes do not inflict damage. Check frag blast damage and furniture impulse, with an intact wall shielding the player.

Validation: 37 grenade checks, 32 round-phase checks, and 183 interaction checks passed using the Windows Godot engine under Wine. Native Windows visual playtesting and an actual two-computer match remain manual checks.
