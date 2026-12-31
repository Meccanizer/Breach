# Breaching and windows

## Map coverage

Each floor insert and its underside use the same panel. Missing cells determine the opening in the rendered mesh, the collision boxes and the native traces for sight and bullets.

- **Break-In**, both lighting variants, has 9 panels over the cellar and store under the dining room, kitchen and stair hall. The same openings pass through the lawn layer under the floor. The 48 upper panels cover the bedrooms, upstairs bathroom, sitting room, landing, balcony and low roofs over the pantry, laundry, garage and bay window.
- **Apartments** uses its existing 71 elevated concrete panels, including the balconies and flat roofs. **Hallway** has one storey and 8 wooden ceiling panels. Both use the same horizontal charge tuning.

Wall bearings, narrow perimeter strips, beams, stair flights and well edges stay solid to support the structure and preserve the stair routes. The highest house ceilings and pitched roof enclose an inaccessible attic. Cellar bottoms, retaining walls, earth, ground without a room beneath it and map boundaries keep players inside the world. In Apartments and Hallway the ground-floor covering can break, but the yard beneath it remains solid.

## Opening size

`SLAB_SCALE` in `core/include/core/tuning.h` is 0.65. The native test measures the mean area of missing cells across 128 centered blasts and reports the radius of a circle of that area. Brick provides a wall reference because both charges open it. Concrete walls still resist small charges.

| Charge | Brick wall radius | Concrete slab radius | Slab / wall |
| --- | ---: | ---: | ---: |
| Small | 0.696 m | 0.441 m | 63.4% |
| Heavy | 0.947 m | 0.607 m | 64.1% |

The grid and irregular edges account for the difference from 65%. The heavy opening gives a player room to drop through. Structural edges can clip either opening.

## Reproduce the checks

Run from the project root after rebuilding the extension and importing the game.

```sh
build/core_tests
godot --headless --path game --script ../tests/round_checks.gd
godot --headless --path game --script ../tests/barrier_checks.gd
godot --headless --path game --script ../tests/phase_checks.gd
godot --headless --path game --script ../tests/slab_checks.gd
godot --headless --path game --script ../tests/window_checks.gd
tests/breach_match_checks.sh
```

Omit `--headless` from the window check to sample stripe opacity from both sides at 1 and 40 meters. The Linux loopback script runs a host and guest with separate profiles. It positions them at test points, checks planting on both faces and rejects early detonation. It then compares the meshes after successive small and heavy blasts, fires bullets both ways, drops both players through both openings and checks the next round. It also checks every window overlay and compares broken and surviving glass through the phase change.

## Regenerate Break-In

Run `godot --headless --path game --script res://builders/build.gd -- break_in break_in_sun`. When the original house plan is absent, the builder uses the saved uncut floor outlines in both scenes. Keep these outlines so repeated builds can cut new openings from the original geometry. After changing geometry, rebake both lightmaps with the editor plugin in `game/addons/bake`. The play scene instances the rebuilt house directly.
