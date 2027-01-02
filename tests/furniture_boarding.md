Furniture and window boarding
============================

- Aim at a chair, including gaps between its legs. F or T picks it up. Drawers and doors keep their normal F actions; T carries a usable cabinet.
- Hold R while carrying furniture: it spins continuously. Wheel up/down still turns by 15 degrees; G tips it. Click, F or T places it where the green preview stands.
- Open inventory, pause or settings while holding R: rotation stops.
- Find the physical plank stacks inside windows. F carries one directly. It should never appear in inventory or use either utility slot.
- From inside, aim at the window and press F to attach the held plank. Repeat to fill the opening. A full opening, an obstructed window or the outside face should not accept another board.
- Away from a window, F still sets a plank down and click throws it. Damaged plank fragments cannot become full boards.
- Fire at a mounted board or breach the opening: the boards use normal destructible wood.
- With host and guest, have the guest carry and mount a plank. Both should see one board, the original loose plank should vanish, and the guest's hand should clear.

Automated checks (Windows Godot; Wine is supported):

    Godot --headless --path game --script ../tests/haul_checks.gd
    Godot --headless --path game --script ../tests/boarding_checks.gd
    Godot --headless --path game --script ../tests/window_checks.gd

For the peer test, start host and guest with the same empty folder:

    Godot --headless --path game --script ../tests/boarding_peers.gd -- host <folder>
    Godot --headless --path game --script ../tests/boarding_peers.gd -- guest <folder>

Validation on January 1, 2027 (Windows Godot 4.8 under Wine):
- Window regression checks passed.
- Physical boarding checks passed, including full/outside/obstructed openings and unchanged inventory.
- Host and guest boarding checks passed, including rejection of an out-of-range request and removal of the loose plank on both peers.
- Furniture control checks passed: F pickup, rotation timing, placement, tipping and destruction in hand. The full physics suite reported one failure at the second wardrobe in the stacking test; an earlier run also exceeded the debris-placement position tolerance. Placement/support physics were not changed by this pass.
- Held physical-key input and final visual feel still need an interactive Windows playtest; the headless Windows driver exposes neither captured mouse mode nor physical key state.

Melee knockdown:

- Punch or gun-butt a loose chair, bookshelf or wardrobe near its middle: it should tip within one or two connected swings, including when aimed slightly downward.
- Repeat as a guest: the host should tip the piece and both players should see the same motion.
- Built-in and wall-mounted furniture stays anchored; ordinary bullet impacts retain their existing push.

    Godot --headless --path game --script ../tests/melee_furniture_checks.gd
