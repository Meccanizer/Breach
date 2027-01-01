# Porting a weapon

Worked example: the AKM that replaced the old rifle. Its settings are in `tools/port_gun/akm.json`. Commands run from the project root. `<godot>` is the Godot 4.8 console program and `<work>` an empty folder outside the project.

## 1. Pick a source

This repository is public and every game change pushed to main publishes a player build, so only use assets whose real author allows reuse.

* Good: CC0, CC BY, or written permission from the author. Save the licence page on the day of the download and add a row to `CREDITS.md`. CC BY needs the author, title, link, licence and what was changed.
* Not usable: the ArcCW, ARC9 and Customizable Weaponry packs checked so far (Gunsmith Offensive, Gunsmith Reloaded, Urban Coalition, EFT, the MW packs, CW 2.0). Their credits lead to Call of Duty, Tarkov, CS:GO or Insurgency, or no reuse terms are given. They are still good references for handling and timing.
* A CC label on Sketchfab proves little. Skip models whose text says "ripped", or that carry a game's name.
* Look for separate magazine, bolt and trigger pieces, and 5,000 to 20,000 triangles. 4K textures are fine, they get reduced.

For a compiled Source model (`.mdl`, `.vvd`, `.vtx` and its `.vtf` pictures), `tools/port_gun/from_mdl.py` does steps 2 to 4 up to `build_gun.py` without Blender; `ak47.json` is the example. A gun that comes as several models, one per part, lists them under `"assembly"` with their places; `m4a1.json` is that example. Then run `build_gun.py` on the same folder, and `anim_from_mdl.py` to bring the model's own hand and gun movements onto the game's arms.

## 2. Cut it into parts

Copy `akm.json`, set `object` to the mesh's name in the `.blend`, remove `parts`, and run:

```sh
blender -b -Y --factory-startup -P tools/port_gun/cut_parts.py -- tools/port_gun/<gun>.json <source.blend> <work>
```

It lists the loose pieces, largest first, with their boxes. `-Y` keeps scripts inside the downloaded file from running. Put the piece numbers under `parts`; the game needs these names:

| Name | What it is |
|---|---|
| `Rifle` | Everything that does not move. Always this name, whatever the gun |
| `Magazine` | Leaves with the left hand, drops, and is the pickup |
| `Bolt` | Bolt or slide, with its handle |
| `Trigger`, `Selector` | Moved by clips or left alone |

The gun must be one mesh, in meters after `scale`, with the barrel along Blender's +Y. Run it again to get `<work>/parts.glb` and the pictures.

## 3. Fit it to the hands

`old` names the gun whose arms and clips are reused. Choose the one handled most alike. `scale` and `move` (right, forward, up) bring the new gun to the old one's place. Match, in this order: pistol grip, trigger, handguard under the left hand, magazine, bolt handle. The AKM took 0.95 and 10.7 cm forward. Within 2 to 3 cm at the magazine and handle looks right in motion.

A gun handled differently (revolver, rocket launcher, belt-fed) needs its own clips. Import the old `.glb` in Blender, keep the `Skeleton`, its 42 bones and the clip names, and animate new ones.

## 4. Build the model and pictures

```sh
python tools/port_gun/build_gun.py tools/port_gun/<gun>.json <work>
```

It needs numpy and Pillow. Only the gun's meshes are exchanged in the old `.glb`; arms, skeleton and clips stay as they are. Settings:

* `keep`, `keep_pieces`: parts of the old gun to take along, here the cartridge, the torch and its switch. Their bits of picture move to a strip under the new one.
* `boxes`: plain steel blocks, here the torch mount. `nodes`: new places for `Muzzle`, `Torch` and so on, in Godot's axes (right, up, back).
* `plastic_magazine`: false for a steel one.

**The look.** Pictures are 1024 wide. Each material gets 6 or 7 flat colors with hard edges, dark in the corners, and a light worn line along the edges. Steel is blue-gray around (57, 58, 60) and wood brown around (76, 50, 33). The gun in hand is drawn three times as bright, so colors that look too dull in the file are right. Change `RAMPS` in `build_gun.py` only for a new material. `surface` is red for open to light, green for roughness, blue for metal.

Import once, then copy everything from `[params]` down in `rifle.glb.import` to the new gun's `.import`, and import again. Godot's defaults (30 fps, optimizer on) spoil the clips.

```sh
<godot> --headless --editor --path game --import
```

## 5. Sounds

Put the seconds at which single shots start under `sounds`, and run:

```sh
python tools/port_gun/cut_sounds.py tools/port_gun/<gun>.json <folder with recordings>
```

It writes `shot` (4), `tail_in`, `tail_out` and `far` (2 each) for `sound_name`, as loud as the other guns. Use shots with silence after them. A gun needs its name in `GUNS` in `sounds.gd`. Reload sounds are shared: heavy or light, see `HEAVY_GUNS` in `play_sounds.gd`. Git keeps the old files.

## 6. Hook it up

* `game/data/<gun>.tres`: `model`, `rear_sight`, `front_sight`, `moments` and the numbers of step 7. Aiming puts both sight points in the middle of the view. Measure them on the model. If the rear sight hides the front post, raise `rear_sight` by 2 to 3 mm, as on the AKM.
* `game/scripts/avatar_body.gd`, `GUNS`: the model others see, and where the left hand goes.
* `game/scripts/gear.gd`, `ITEMS`: title and magazine size. It must match the `.tres`.
* Pickups and dropped magazines follow `model` by themselves.
* Icons: `python tools/quiet.py 60 <godot> --path game --script res://builders/icons.gd -- <gun> ammo_<gun>`
* Leave `game/art/rifle/` in place. Its pictures also belong to the arms, the smoke grenade and the small charge.
* A new gun, rather than a replacement, also needs a number: `GUNS` in `core/include/core/tuning.h`, `PIERCES` in `damage.h`, and the lists in `sounds.gd`, `ragdoll.gd` and `gore.gd`.

## 7. Balance

| | Where | Needs a native build |
|---|---|---|
| Damage, range, bullet speed, wall damage | `core/include/core/tuning.h` | yes |
| Armor piercing | `core/include/core/damage.h` | yes |
| Fire rate, recoil (`kick`), spread (`stray`), aim and reload time | `game/data/<gun>.tres` | no |

Think in shots and milliseconds to kill, (shots − 1) × 60,000 / rounds per minute, on a bare chest up close:

| | Damage | Per minute | Kick | Shots | Time |
|---|---|---|---|---|---|
| Old rifle | 40 | 600 | 1.0 | 4 | 300 ms |
| **AKM** | 44 | 520 | 1.35 | 3 | 231 ms |
| SMG | 31 | 800 | 0.6 | 4 | 225 ms |

The AKM hits harder and kicks harder, and the SMG stays just ahead up close. Change the expected shots in `core/tests/test_damage.cpp` first, then the numbers.

Native build: `git submodule update --init extension/godot-cpp`, `python -m venv .venv`, `.venv/Scripts/pip install scons`, then `.venv/Scripts/scons target=template_debug`. Close the game and the editor first, they hold the library open.

## 8. Check it

```sh
build/core_tests
python tools/quiet.py 80 <godot> --audio-driver Dummy --path game --script ../tests/gun_view_shots.gd -- <work> res://data/<gun>.tres
```

`quiet.py` runs the game on a desktop that is never shown, so it does not take the mouse. Look at the pictures for: sights in the middle when aiming, the magazine in the hand at every step, the hand on the bolt handle while it moves, no holes where parts were cut. Then run `combat_checks.gd` and `interaction_checks.gd` from `tests/`, and listen to the gun in a real match.
