# Combat evidence

The [comparison](combat_results.csv) pairs prep5 with the combat pass. Each row covers 128 trials against the same standing, rifle-equipped defender. The three loadouts share the exact same projectiles. The original baseline preceded the changes. The saved comparison reruns the prep5 source with its original eight-argument impact signal and four-argument damage call.

## Reading the results

* Distances are horizontal meters from muzzle to target origin. Fire comes from 1.5 m up. Aim uses the midpoint of a real Avatar capsule. Both chest rows aim at the chest. The rear view isolates it, while `front_center` includes the raised arms. Arm aim uses the outer forearm. Aiming at a zone does not guarantee hitting it.
* Seeds start at 1 through 128, advancing by 128 per follow-up shot. The last five columns of each result group count first-shot impacts by zone, including every pellet. Divide first kills and magazine kills by 128 for the corresponding rates.
* Shots to kill use the lower median across all trials, treating a surviving target as beyond magazine capacity. A dash means fewer than half died within one magazine. Milliseconds use (shots − 1) × 60,000 / weapon RPM. These are ideal firing intervals with perfect re-aim. Flight time, reloads, movement, recoil recovery, aim time and network delay are excluded.

## What changed

The trigger checks ammunition, timing and weapon state. Rifle projects the barrel ray from the eye and aims from the muzzle toward that point, falling back to the eye for close obstructions. The reliable request carries the weapon ID, origin, direction and spread seed. The host validates permission, inventory, ammo, seed, reach and direction before firing once. Clients predict visuals. Only the host applies player damage.

The host samples recent body capsules using the 100 ms render buffer plus measured round trip, less half a pose update interval, capped at 12 physics ticks. History advances during flight. Walls, death and equipment stay current. The estimate can be off during jitter, sudden direction changes and stalls. A firearm crossing a forearm with a clear continuation into that player's torso within 0.8 m scores one torso wound at first contact. An isolated arm still counts as an arm. A penetrating sniper round remembers everyone it struck.

| Gun | Decision and measured reason |
|---|---|
| Pistol | Damage 34 → 37. At 8 m the bare belly drops from five hits to four, and the outer arm from seven to six. Exposed chest stays four. |
| SMG | Damage 25 → 31, half damage at 18 m instead of 22 m. At 8 m an exposed bare chest takes four hits instead of five. At 20 m it still takes eight against the rifle's four. |
| Rifle | Retained 40 damage and 600 RPM. The arm correction alone takes frontal center from six hits to four. Three hits would beat the SMG at close range. |
| Sniper | Retained 125 damage and 50 RPM. A bare frontal chest now drops in one, either vest takes two, and a limb still takes two. |
| Shotgun | 20 → 24.8 damage per pellet, spread radius at 10 m 0.42 → 0.40 m. Eight close chest hits clear a light vest, while eight leg hits cost 99.2 HP. Heavy vest survives. |

The rifle has since become the AKM: 44 damage, 520 RPM, recoil 1.35 and spread 0.012. Up close a bare chest takes three hits, and either vest four. The saved comparison predates it. See [porting a weapon](../PORTING_WEAPONS.md).

Fire rates, recoil, magazines, muzzle speed and penetration stayed fixed to isolate the damage and registration changes. A helmet is consumed by the first protected firearm shot. All head pellets from that shot share the original remaining absorption cap. A second shot gets no protection until replacement. High damage can still kill through a helmet.

## Repeating the checks

Run from the project root after importing the game in Godot 4.8.

```sh
scons
build/core_tests
godot --headless --path game --script ../tests/round_checks.gd
godot --headless --path game --script ../tests/combat_checks.gd
godot --headless --path game --script ../tests/combat_matrix.gd
python3 tests/combat_peers.py
python3 tests/combat_peers.py 50
```

The peer harness uses separate local Godot processes and a loopback UDP relay. The argument adds milliseconds in each direction. Host and guest each fire a pistol at a stationary player and a player crossing at 4 m/s, 5 m away. The harness drives the trigger with controlled camera and muzzle transforms. The helmet replication check then applies a known nonlethal head impact on the host. The native and single-scene checks cover shotgun grouping, replacement and lethal drops.

On delayed prep5 both stationary shots hit, both moving shots missed, and all four requests were accepted. Final runs at both delay settings recorded four accepted shots and four hits each, with matching owner HP and ammunition. This small sample does not estimate the miss rate in live matches. Check rapid reversals, peeking behind cover, head tracking under jitter, and SMG recoil in actual rooms.
