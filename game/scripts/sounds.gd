class_name Sounds
extends Node3D
## Plays every sound in the world and of the round. Walls between a sound and the ear make it quieter and duller; an open
## door or a hole lets it through. Hears by itself what GameWorld and Props announce; steps, shots, reloads and the round
## are told by whoever does them. tools/make_sounds.py makes the files, build/sounds/listen.html plays them.
## What taps, radios and lamps sound like is in prop_sounds.gd. tools/rebalance_sounds.py sets the decibels in ABOUT from the
## files, and makes the takes of a gun's shot and its tails: run it again after replacing sounds.

const DIR := "res://art/sounds/"
const VOICES := 30 ## for sounds with a place
const STEP_VOICES := 6 ## within VOICES, reserved for nearby remote footfalls
const PAN := 1.9 ## Godot multiplies this by the project stereo panning strength
const LOOPS := 6 ## for those that go on, two of them for furniture that slides
const FLAT := 8 ## for one's own and the round's
const MOST := VOICES + LOOPS + FLAT + 3 ## and two of ambience and the heart
const SAME := 6 ## of one kind at a time
const WAITING := 24 ## sounds that come a little later
const QUIETEST := -58.0 ## decibels: not worth playing

## [how many variations, decibels, meters up to which it is that loud, meters after which nobody hears it].
## With each doubling of the distance it loses 6 dB.
const ABOUT := {
	"shot_pistol": [4, -2.3, 7.2, 84.0], "shot_smg": [4, -3.9, 7.2, 84.0], "shot_rifle": [4, 0.9, 9.0, 96.0], "shot_mg": [4, 0.2, 9.0, 96.0], "shot_sniper": [4, 2.7, 10.8, 108.0], "shot_shotgun": [4, 3.3, 10.8, 108.0],
	"tail_in_pistol": [2, -7.5, 10.8, 72.0], "tail_in_smg": [2, -7.0, 10.8, 72.0], "tail_in_rifle": [2, -5.0, 10.8, 72.0], "tail_in_mg": [2, -4.5, 10.8, 72.0], "tail_in_sniper": [2, -3.0, 12.6, 84.0], "tail_in_shotgun": [2, -3.5, 12.6, 84.0],
	"tail_out_pistol": [2, -9.5, 21.0, 120.0], "tail_out_smg": [2, -9.0, 21.0, 120.0], "tail_out_rifle": [2, -7.0, 27.0, 160.0], "tail_out_mg": [2, -6.5, 27.0, 160.0], "tail_out_sniper": [2, -5.0, 33.0, 200.0], "tail_out_shotgun": [2, -5.5, 30.0, 180.0],
	"far_pistol": [2, 4.8, 30.0, 160.0], "far_smg": [2, 3.6, 30.0, 160.0], "far_rifle": [2, 5.7, 36.0, 220.0], "far_mg": [2, 6.3, 36.0, 220.0], "far_sniper": [2, 9.8, 45.0, 260.0], "far_shotgun": [2, 10.9, 40.0, 240.0],
	"dry": [3, -2.8, 2.2, 13.8], "mag_out_light": [2, -2.0, 2.7, 20.7], "mag_in_light": [2, -4.5, 2.7, 20.7], "mag_out_heavy": [2, -2.4, 2.7, 23.0], "mag_in_heavy": [2, -4.3, 2.7, 23.0],
	"rack_light": [2, -4.5, 2.7, 23.0], "rack_heavy": [2, -5.1, 3.0, 25.3], "bolt_back": [2, -2.5, 2.7, 23.0], "bolt_forward": [2, -1.8, 2.7, 23.0], "pump": [3, -2.5, 3.3, 28.0], "shell_in": [4, -4.1, 2.7, 20.0],
	"mag_out_rifle": [1, -10.2, 2.7, 23.0], "mag_out_empty_rifle": [1, -10.1, 2.7, 23.0], "mag_in_rifle": [1, -12.5, 2.7, 23.0], "rack_rifle": [1, -10.7, 3.0, 25.3],
	"mag_out_mg": [1, -10.2, 2.7, 23.0], "mag_out_empty_mg": [1, -9.0, 2.7, 23.0], "mag_in_mg": [1, -10.2, 2.7, 23.0], "rack_mg": [1, -12.3, 3.0, 25.3],
	"shot_glock": [4, -2.9, 7.2, 84.0], "tail_in_glock": [2, -7.5, 10.8, 72.0], "tail_out_glock": [2, -9.5, 21.0, 120.0], "far_glock": [2, 3.3, 30.0, 160.0],
	"shot_deagle": [4, 2.0, 7.2, 84.0], "tail_in_deagle": [2, -5.5, 10.8, 72.0], "tail_out_deagle": [2, -7.5, 21.0, 120.0], "far_deagle": [2, 6.6, 30.0, 160.0],
	"shot_mp5": [4, -2.6, 7.2, 84.0], "tail_in_mp5": [2, -7.0, 10.8, 72.0], "tail_out_mp5": [2, -9.0, 21.0, 120.0], "far_mp5": [2, 3.8, 30.0, 160.0],
	"shot_dmr": [4, 2.4, 9.0, 96.0], "tail_in_dmr": [2, -4.0, 10.8, 72.0], "tail_out_dmr": [2, -6.0, 27.0, 160.0], "far_dmr": [2, 9.5, 36.0, 220.0],
	"shot_lmg": [4, -0.0, 9.0, 96.0], "tail_in_lmg": [2, -4.5, 10.8, 72.0], "tail_out_lmg": [2, -6.5, 27.0, 160.0], "far_lmg": [2, 7.1, 36.0, 220.0],
	"shot_launcher": [4, -1.3, 10.8, 108.0], "tail_in_launcher": [2, -6.0, 12.6, 84.0], "tail_out_launcher": [2, -8.0, 30.0, 180.0], "far_launcher": [2, 5.7, 40.0, 240.0],
	"mag_out_pistol": [1, 1.0, 2.7, 23.0], "mag_out_empty_pistol": [1, 0.6, 2.7, 23.0], "mag_in_pistol": [1, -9.2, 2.7, 23.0], "rack_pistol": [1, -8.9, 3.0, 25.3],
	"mag_out_smg": [1, 1.7, 2.7, 23.0], "mag_out_empty_smg": [1, -3.4, 2.7, 23.0], "mag_in_smg": [1, -8.4, 2.7, 23.0], "rack_smg": [1, -7.6, 3.0, 25.3],
	"mag_out_sniper": [1, -8.8, 2.7, 23.0], "mag_out_empty_sniper": [1, -8.8, 2.7, 23.0], "mag_in_sniper": [1, 0.5, 2.7, 23.0], "rack_sniper": [1, -7.2, 3.0, 25.3],
	"mag_out_glock": [1, 0.1, 2.7, 23.0], "mag_out_empty_glock": [1, 0.9, 2.7, 23.0], "mag_in_glock": [1, -11.5, 2.7, 23.0], "rack_glock": [1, -9.5, 3.0, 25.3],
	"mag_out_deagle": [1, 3.1, 2.7, 23.0], "mag_out_empty_deagle": [1, 3.4, 2.7, 23.0], "mag_in_deagle": [1, -11.2, 2.7, 23.0], "rack_deagle": [1, -12.6, 3.0, 25.3],
	"mag_out_mp5": [1, -5.4, 2.7, 23.0], "mag_out_empty_mp5": [1, -6.6, 2.7, 23.0], "mag_in_mp5": [1, -7.4, 2.7, 23.0], "rack_mp5": [1, -10.3, 3.0, 25.3],
	"mag_out_dmr": [1, -5.2, 2.7, 23.0], "mag_out_empty_dmr": [1, -5.2, 2.7, 23.0], "mag_in_dmr": [1, -6.7, 2.7, 23.0], "rack_dmr": [1, -13.6, 3.0, 25.3],
	"mag_out_lmg": [1, 2.1, 2.7, 23.0], "mag_out_empty_lmg": [1, 2.1, 2.7, 23.0], "mag_in_lmg": [1, -2.4, 2.7, 23.0], "rack_lmg": [1, -11.2, 3.0, 25.3],
	"mag_out_launcher": [1, -9.4, 2.7, 23.0], "mag_out_empty_launcher": [1, -9.4, 2.7, 23.0], "mag_in_launcher": [1, -5.4, 2.7, 23.0], "rack_launcher": [1, -10.9, 3.0, 25.3],
	"load_sniper": [5, -3.0, 2.7, 23.0], "bolt_up_sniper": [1, -9.0, 2.7, 23.0], "bolt_down_sniper": [1, -5.9, 2.7, 23.0], "bolt_back_dmr": [1, -8.2, 2.7, 23.0], "bolt_back_smg": [1, -4.8, 2.7, 23.0], "bolt_back_mp5": [1, -6.2, 2.7, 23.0], "shell_out_launcher": [1, -4.4, 2.7, 23.0],
	"lid_open_lmg": [1, -6.4, 2.7, 23.0], "belt_out_lmg": [1, -4.5, 2.7, 23.0], "belt_in_lmg": [1, -1.4, 2.7, 23.0], "lid_close_lmg": [1, -11.4, 2.7, 23.0],
	"shell_in_shotgun": [3, -1.6, 2.7, 20.0], "pump_back_shotgun": [1, -9.5, 3.3, 28.0], "pump_forward_shotgun": [1, -8.4, 3.3, 28.0],
	"shot_rpk": [4, 1.3, 9.0, 96.0], "tail_in_rpk": [2, -4.5, 10.8, 72.0], "tail_out_rpk": [2, -6.5, 27.0, 160.0], "far_rpk": [2, 7.3, 36.0, 220.0],
	"mag_out_rpk": [1, -10.3, 2.7, 23.0], "mag_out_empty_rpk": [1, -12.6, 2.7, 23.0], "mag_in_rpk": [1, -11.4, 2.7, 23.0], "rack_rpk": [1, -10.8, 3.0, 25.3],
	"shot_bizon": [4, -2.4, 7.2, 84.0], "tail_in_bizon": [2, -7.0, 10.8, 72.0], "tail_out_bizon": [2, -9.0, 21.0, 120.0], "far_bizon": [2, 3.9, 30.0, 160.0],
	"mag_out_bizon": [1, -9.7, 2.7, 23.0], "mag_out_empty_bizon": [1, -6.9, 2.7, 23.0], "mag_in_bizon": [1, -7.6, 2.7, 23.0], "rack_bizon": [1, -11.1, 3.0, 25.3],
	"shot_g36c": [4, -0.3, 9.0, 96.0], "tail_in_g36c": [2, -5.0, 10.8, 72.0], "tail_out_g36c": [2, -7.0, 27.0, 160.0], "far_g36c": [2, 5.6, 36.0, 220.0],
	"mag_out_g36c": [1, -6.7, 2.7, 23.0], "mag_out_empty_g36c": [1, -3.7, 2.7, 23.0], "mag_in_g36c": [1, -8.6, 2.7, 23.0], "rack_g36c": [1, -13.2, 3.0, 25.3],
	"gun_raise": [3, -4.0, 2.2, 10.3], "gun_lower": [3, -4.0, 2.2, 10.3], "case_wood": [4, -3.0, 2.2, 11.5], "case_concrete": [4, -3.0, 2.2, 13.8],
	"package_beep": [1, -6.0, 6.0, 60.0], "package_alarm": [1, 1.0, 10.0, 110.0],
	"rustle": [5, -5.0, 2.2, 10.3], "jump": [3, -5.0, 2.7, 16.1], "land_soft": [3, -9.4, 3.3, 23.0], "land_hard": [3, -7.7, 4.5, 32.2], "crouch": [3, -5.0, 2.2, 10.3], "stand": [2, -6.0, 2.2, 10.3],
	"hurt": [5, -2.2, 3.8, 25.3], "die": [3, -5.7, 4.2, 29.9], "medkit": [1, -4.0, 2.7, 16.1], "heart": [1, -6.0, 2.0, 5.0],
	"pass_crack": [4, -1.0, 3.0, 13.8], "pass_whizz": [4, -3.0, 2.2, 11.5], "ricochet": [4, -6.0, 4.5, 40.2],
	"hit_wood": [5, -3.0, 3.8, 40.2], "hit_drywall": [5, -4.0, 3.8, 36.8], "hit_brick": [5, -3.0, 3.8, 43.7], "hit_concrete": [5, -3.0, 3.8, 43.7], "hit_soil": [4, -5.0, 3.0, 28.7], "hit_metal": [5, -4.0, 3.8, 46.0],
	"hit_glass": [4, -3.0, 3.8, 36.8], "hit_china": [3, -4.0, 3.8, 34.5], "hit_cloth": [4, -5.0, 3.0, 23.0], "hit_body": [5, -4.3, 3.8, 29.9], "hit_helmet": [3, -4.1, 3.8, 39.1], "gore": [3, -6.2, 3.8, 32.0],
	"blast_strip": [2, 2.5, 11.7, 120.0], "blast_charge": [2, 3.2, 15.6, 160.0], "far_strip": [2, 2.5, 45.0, 300.0], "far_charge": [2, 3.4, 60.0, 400.0], "debris": [3, -2.0, 6.0, 46.0],
	"smoke_pin": [2, -4.0, 2.2, 13.8], "smoke_bounce": [4, -3.0, 3.0, 27.6], "smoke_hiss": [2, -3.0, 4.5, 34.5],
	"door_handle": [3, -3.0, 2.7, 17.2], "door_open": [4, -3.0, 3.3, 25.3], "door_creak": [3, -5.0, 3.3, 25.3], "door_close": [4, -6.9, 4.2, 36.8], "door_stop": [2, -4.0, 3.0, 18.4], "door_locked": [2, -2.0, 3.3, 25.3], "door_burst": [3, -4.4, 7.0, 60.0], "swing": [3, -5.0, 2.2, 11.0], "blow_fist": [4, -3.6, 3.0, 25.0], "blow_butt": [4, -4.8, 4.0, 36.0],
	"drawer_open": [3, -3.0, 3.0, 20.7], "drawer_close": [3, -3.0, 3.0, 20.7], "cupboard_open": [3, -3.0, 3.0, 20.7], "cupboard_close": [3, -3.0, 3.0, 20.7], "wardrobe_open": [3, -3.0, 3.0, 23.0], "wardrobe_close": [3, -3.0, 3.0, 23.0],
	"metal_open": [3, -3.0, 3.0, 23.0], "metal_close": [3, -3.0, 3.0, 23.0], "fridge_open": [3, -3.0, 3.0, 20.7], "fridge_close": [3, -3.0, 3.0, 20.7], "carton_open": [3, -4.0, 2.7, 16.1], "carton_close": [3, -4.0, 2.7, 16.1],
	"take_gun": [3, -3.0, 2.7, 17.2], "drop_gun": [3, -2.0, 3.3, 25.3], "take_ammo": [3, -4.0, 2.4, 13.8], "drop_ammo": [3, -3.0, 3.0, 18.4], "take_armor": [2, -3.0, 2.7, 16.1], "drop_armor": [2, -3.0, 3.3, 20.7],
	"take_item": [3, -4.0, 2.4, 12.6], "drop_item": [3, -4.0, 2.7, 14.9],
	"hammer": [5, -4.3, 4.5, 46.0], "board_place": [2, -3.0, 3.0, 20.7], "board_off": [2, -1.0, 3.8, 32.2], "blinds_down": [2, -4.0, 3.0, 18.4], "blinds_up": [2, -4.0, 3.0, 18.4],
	"break_glass": [4, -4.3, 5.2, 63.2], "break_bottle": [3, -3.0, 3.8, 34.5], "break_china": [3, -3.0, 3.8, 34.5], "break_wood": [4, -4.1, 4.5, 48.3], "break_plaster": [3, -3.9, 4.5, 39.1], "break_brick": [3, -4.3, 4.5, 46.0],
	"push": [1, -4.0, 3.8, 27.6],
	"bump_wood_light": [3, -3.0, 3.3, 27.6], "bump_wood_heavy": [3, -6.2, 5.2, 48.3], "bump_metal_light": [3, -4.0, 3.3, 29.9], "bump_metal_heavy": [3, -4.1, 5.2, 48.3], "bump_glass": [3, -4.0, 2.7, 20.7],
	"bump_china": [3, -4.0, 2.7, 20.7], "bump_cloth": [3, -5.0, 3.0, 17.2], "bump_plastic": [3, -4.0, 2.7, 20.7], "bump_paper": [3, -5.0, 2.7, 16.1],
	"round_tick": [2, -6.0, 1.0, 1.0], "round_tick_last": [1, -4.0, 1.0, 1.0], "round_loot": [1, -5.0, 1.0, 1.0], "round_fight": [1, -5.0, 1.0, 1.0], "round_30": [1, -6.0, 1.0, 1.0], "round_last_ten": [1, -8.0, 1.0, 1.0],
	"round_won_attackers": [1, -4.0, 1.0, 1.0], "round_won_defenders": [1, -4.0, 1.0, 1.0], "round_lost_attackers": [1, -4.0, 1.0, 1.0], "round_lost_defenders": [1, -4.0, 1.0, 1.0], "round_mate_down": [2, -6.0, 1.0, 1.0],
	"amb_outside": [1, -16.0, 1.0, 1.0], "amb_inside": [1, -16.0, 1.0, 1.0],
	"now_dog": [2, -12.0, 30.0, 200.0], "now_crow": [2, -12.0, 30.0, 200.0], "now_tram_bell": [2, -12.0, 30.0, 200.0], "now_siren": [1, -12.0, 40.0, 300.0], "now_creak": [3, -8.0, 6.0, 40.0], "now_pipe": [3, -9.0, 6.0, 40.0],
	"step_wood_walk": [5, -8.0, 3.2, 25.0], "step_wood_run": [5, -3.0, 4.4, 37.5], "step_wood_crouch": [5, -16.0, 2.0, 11.2], "step_concrete_walk": [5, -9.0, 3.2, 22.5], "step_concrete_run": [5, -4.0, 4.4, 35.0], "step_concrete_crouch": [5, -17.0, 2.0, 10.0],
	"step_tile_walk": [5, -8.0, 3.2, 25.0], "step_tile_run": [5, -3.0, 4.4, 37.5], "step_tile_crouch": [5, -16.0, 2.0, 11.2], "step_lino_walk": [5, -10.0, 3.2, 21.2], "step_lino_run": [5, -5.0, 4.4, 32.5], "step_lino_crouch": [5, -18.0, 2.0, 10.0],
	"step_carpet_walk": [5, -14.0, 2.9, 15.0], "step_carpet_run": [5, -9.0, 4.1, 23.8], "step_carpet_crouch": [5, -22.0, 1.9, 7.5], "step_grass_walk": [5, -11.0, 3.2, 18.8], "step_grass_run": [5, -6.0, 4.4, 30.0], "step_grass_crouch": [5, -19.0, 2.0, 10.0],
	"step_metal_walk": [5, -6.0, 3.5, 30.0], "step_metal_run": [5, -1.0, 4.8, 45.0], "step_metal_crouch": [5, -14.0, 2.0, 13.8],
}
const IN_ORDER: Array[String] = ["hammer", "round_tick"] ## from the first to the last; after a pause from the start again
const PAUSE := 1600 ## milliseconds
const LOUDER := {"shot": 8.0, "blas": 10.0, "far_": 5.0, "brea": 4.0} ## files that are made louder than the others, by how they begin

const LIFT := 5.0 ## decibels for everything with a place but shots and explosions, so steps stand out from the wind
const GUNFIRE := 3.0 ## and for shots and their tails
const OWN_STEP := -6.0 ## decibels for one's own footsteps
const WALK_STEP := 3.0 ## for those of others
const RUN_STEP := 1.0
const CROUCH_STEP := 3.0
const STEP_REACH := 1.5 ## footsteps stay as loud as up close this many times further, so they are still heard far off
const OWN_STRIDE := 0.2 ## meters to the left and right at which one's own feet are heard
const LOUDEST := 12.0 ## decibels a voice may reach
const SWAY := {"step_": 1.5, "shot_": 0.7, "hit_": 1.0} ## decibels by which one play differs from the next, by how the name begins
## What is heard under a roof goes through the Room bus: its size, how soon high tones die in it, and how much of it one hears.
const ROOM_SIZE := 0.45
const ROOM_DAMPING := 0.7
const ROOM_WET := 0.16
const EFFECTS_CEILING := -3.0 ## decibels the world may reach together: voices and the round's sounds keep room above it
const ROOFS := 4 ## new places looked at for a roof per tick at most; known ones cost nothing

const SURFACES: Array[String] = ["wood", "concrete", "tile", "lino", "carpet", "grass", "metal"]
const HOW: Array[String] = ["walk", "run", "crouch"]
const GUNS: Array[String] = ["pistol", "smg", "rifle", "mg", "sniper", "shotgun", "glock", "deagle", "mp5", "dmr", "lmg", "launcher", "rpk", "bizon", "g36c"] ## in the core's order
const BY_HAND: Array[int] = [4, 5] ## guns that are worked by hand after each shot
const OPENED: Array[String] = ["drawer", "cupboard", "wardrobe", "metal", "fridge", "carton"]
const HITS := {Kit.GLASS: "hit_glass", Kit.WOOD: "hit_wood", Kit.DRYWALL: "hit_drywall", Kit.BRICK: "hit_brick", Kit.CONCRETE: "hit_concrete", Kit.BLIND: "hit_wood"}
const STUFF_HITS := {"wood": "hit_wood", "metal": "hit_metal", "glass": "hit_glass", "china": "hit_china", "cloth": "hit_cloth", "plastic": "hit_wood", "paper": "hit_cloth", "plant": "hit_cloth", "flesh": "hit_body"}
const STUFF_BREAKS := {"wood": "break_wood", "metal": "bump_metal_light", "glass": "break_bottle", "china": "break_china", "cloth": "bump_cloth", "plastic": "bump_plastic", "paper": "carton_open", "plant": "break_china", "flesh": "gore"}
const STUFF_FALLS := {"wood": "bump_wood_light", "metal": "bump_metal_light", "glass": "bump_glass", "china": "bump_china", "cloth": "bump_cloth", "plastic": "bump_plastic", "paper": "bump_paper", "plant": "bump_china", "flesh": "bump_cloth"}
const STUFF_GROUND := {"wood": "wood", "metal": "metal", "glass": "tile", "china": "tile", "cloth": "carpet", "plastic": "lino", "paper": "carpet", "plant": "grass", "flesh": "carpet"}
## What a material's name begins with, and what that is to walk on. Anything else is as hard as concrete.
const LOOKS := {"floor_boards": "wood", "parquet": "wood", "wood": "wood", "door": "wood", "white_door": "wood", "ceiling": "wood", "padded_door": "wood", "floor": "tile", "small_tiles": "tile", "bath_wall": "tile", "glass": "tile", "pane": "tile",
	"lino": "lino", "lawn": "grass", "metal": "metal", "garage": "metal"}

const HEAVY := 25.0 ## kilograms: falls like a cupboard and not like a chair
const SLIDES := 8.0 ## and what makes a noise when it is pushed
const THICK := 3.2 ## decibels that walls take away when nothing gets past them
const DULL := 8.0 ## and that much of the high tones
const DULL_FROM := 1200.0 ## hertz
const AIR := 0.18 ## decibels of the high tones lost per meter
const AIR_FROM := 4.0 ## beyond this distance
const PATH_TICKS := 8 ## stagger checks across the voice pool
const PATHS := 12 ## looked along per tick at most, however much is going on
const PATHS_NEW := 4 ## of them kept for sounds that begin after the checks
const SAME_PATH := 0.3 ## meters within which sounds of one tick share what was found
const PATH_BLEND := 0.075 ## seconds for a change in obstruction to settle
const FAR := Vector2(24, 42) ## meters over which a near shot turns into a distant one
const NEAR_MISS := 2.4 ## meters from the head to a bullet one hears going by
const SONIC := 160.0 ## m/s: faster ones crack. Really 343, but the bullets of this game are slower than real ones
const FUSE := 1.0 ## seconds until a smoke can catches fire, CAN_FUSE in core/tuning.h
const OPEN_SKY := 40.0 ## meters
const NOW_AND_THEN := Vector2(16, 45) ## seconds between two single sounds of the ambience


class Kind:
	var name := ""
	var waves: Array[AudioStream] = []
	var loud := 0.0
	var near := 1.0
	var far := 1.0
	var weight := 0.0 ## how loud it is compared with others, for choosing which ones play
	var seconds := 0.0
	var bus := &"Effects"
	var in_order := false
	var last := -1
	var since := -100000 ## when it was last played, in milliseconds
	var where := Vector3.INF
	var apart := 25 ## milliseconds and meters within which two of them are the same event
	var wide := 0.5
	var most := SAME
	var bends := 0.03 ## how much its pitch changes
	var sway := 0.0 ## and its loudness, in decibels
	var echoes := false ## in a room


class Voice:
	var player: AudioStreamPlayer3D
	var kind: Kind
	var wanted := 0.0 ## decibels it would have without walls
	var level := 0.0 ## that reach the ear
	var began := 0
	var node: Node3D ## that it follows
	var has_node := false
	var obstruction := 0.0
	var target_obstruction := 0.0
	var asks := false ## for its path to be looked at


class Later:
	var kind: Kind
	var left := -1.0
	var place := Vector3.ZERO
	var loud := 1.0


@export var world: GameWorld
@export var props: Props
@export var windows: Windows

var me := 0 ## my number as a body, so being hit sounds like being me
var round_reports_hits := false
var follow_ear := true ## the ambience goes by where the ear is; otherwise as ambience() is told
var quiet_ambience := false
var inside := 0.0 ## where the ambience is now, from outside to inside

var _kinds := {} ## by name
var _steps := {} ## by surface, then by how: so that no name has to be put together for a step
var _shots: Array[Array] = [] ## by gun: near, tail indoors, tail outdoors, far
var _voices: Array[Voice] = []
var _loops: Array[Voice] = []
var _flat: Array[AudioStreamPlayer] = []
var _flat_kinds: Array[Kind] = []
var _later: Array[Later] = []
var _outside_loop: AudioStreamPlayer
var _inside_loop: AudioStreamPlayer
var _heart: AudioStreamPlayer
var _goal := 0.0
var _listens := false ## not while the map is being set up
var _tick := 0
var _next_now := 12.0
var _rugs: Array[Node3D] = []
var _rug_halves: Array[Vector3] = []
var _doors: Array[BreakablePanel] = []
var _turning: Array[bool] = [] ## by door
var _were := {} ## where each bullet was one step ago, by its number
var _cans := PackedVector3Array()
var _can_speed: Array[Vector3] = []
var _can_age: Array[float] = []
var _slides: Array[Voice] = [null, null]
var _hurt_since := {} ## by body, in milliseconds
var _ray := PhysicsRayQueryParameters3D.new()
var _paths_left := PATHS
var _path_ears := PackedVector3Array() ## of the paths looked at in this tick, and below where they led and what was found
var _path_ends := PackedVector3Array()
var _path_closed := PackedFloat32Array()
var _roofs := {} ## by meter of the map: whether there is a roof over it
var _roofs_left := ROOFS
var _foot := -1 ## which of one's own feet came down last
var _blended := -1 ## the tick in which the voices were last set
var _unblended := 0.0 ## seconds since


## The files of a name, without their ending.
static func files_of(name: String) -> Array[String]:
	var files: Array[String] = []
	if ABOUT[name][0] == 1:
		files.append(name)
	else:
		for i: int in ABOUT[name][0]:
			files.append("%s_%d" % [name, i + 1])
	return files


# Before _ready of Props: a thing that breaks forgets what it was made of.
func _enter_tree() -> void:
	if world and not world.box_hit.is_connected(_on_box_hit):
		world.box_hit.connect(_on_box_hit)


func _ready() -> void:
	top_level = true
	_make_buses()
	_load_all()
	_make_players()
	if world == null:
		return
	world.panel_hit.connect(_on_panel_hit)
	world.pieces_broken.connect(_on_pieces_broken)
	world.exploded.connect(_on_exploded)
	world.door_used.connect(_on_door_used)
	world.door_stopped.connect(_on_door_stopped)
	world.door_burst.connect(_on_door_burst)
	world.lock_broken.connect(func(_door: BreakablePanel, where: Vector3, _way: Vector3) -> void:
		at("bump_metal_heavy", where)
		at("door_handle", where))
	world.board_broke.connect(func(_board: BreakablePanel, where: Vector3, _way: Vector3) -> void: at("break_wood", where))
	world.body_hit.connect(_on_body_hit)
	if props:
		props.part_broken.connect(_on_part_broken)
		props.fell_apart.connect(_on_fell_apart)
		props.used.connect(_on_used)
		props.bumped.connect(_on_bumped)
	if windows:
		windows.fell_out.connect(func(one: Windows.Opening) -> void: at("break_wood", one.pane.global_transform * Vector3(one.size.x / 2, one.size.y / 2, 0)))
	for panel: BreakablePanel in world.find_children("*", "BreakablePanel", true, false):
		if panel.hinge > 0:
			_doors.append(panel)
			_turning.append(false)
	for name: String in ["rug*", "doormat*"]:
		for rug: Node3D in world.find_children(name, "Node3D", true, false):
			_rugs.append(rug)
			_rug_halves.append(Furniture.size_of(rug.name.rstrip("0123456789")) / 2)
	await get_tree().physics_frame
	_listens = true
	inside = how_inside(ear()) if follow_ear else _goal
	_goal = inside


static func _make_buses() -> void:
	for name: String in ["Effects", "Ambience", "Round"]:
		if AudioServer.get_bus_index(name) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, name)
			AudioServer.set_bus_send(AudioServer.bus_count - 1, &"Master")
	if AudioServer.get_bus_index("Room") < 0: # after Effects, so that it can feed into it
		AudioServer.add_bus()
		var bus := AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus, "Room")
		AudioServer.set_bus_send(bus, &"Effects")
		var room := AudioEffectReverb.new()
		room.room_size = ROOM_SIZE
		room.damping = ROOM_DAMPING
		room.wet = ROOM_WET
		room.dry = 1.0
		room.spread = 1.0
		room.hipass = 0.15
		room.predelay_msec = 12.0
		room.predelay_feedback = 0.0
		AudioServer.add_bus_effect(bus, room)
	_limit(AudioServer.get_bus_index("Effects"), EFFECTS_CEILING)
	_limit(0, -0.8)


## Many shots at once get denser instead of rough.
static func _limit(bus: int, ceiling: float) -> void:
	for i in AudioServer.get_bus_effect_count(bus):
		if AudioServer.get_bus_effect(bus, i) is AudioEffectHardLimiter:
			return
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = ceiling
	limiter.release = 0.18
	AudioServer.add_bus_effect(bus, limiter)


func _load_all() -> void:
	for name: String in ABOUT:
		var kind := Kind.new()
		var facts: Array = ABOUT[name]
		kind.name = name
		kind.loud = facts[1]
		kind.near = facts[2]
		kind.far = facts[3]
		kind.weight = LOUDER.get(name.left(4), 0.0)
		kind.in_order = name in IN_ORDER
		for file in files_of(name):
			if (name.ends_with("_rifle") or name.ends_with("_mg") or name.begins_with("mag_") or name.begins_with("rack_")) and not ResourceLoader.exists(DIR + file + ".wav"):
				continue # recordings of its own are optional
			var wave: AudioStream = load(DIR + file + ".wav")
			if wave:
				kind.waves.append(wave)
				kind.seconds = maxf(kind.seconds, wave.get_length())
		if name.begins_with("round_"):
			kind.bus = &"Round"
			kind.bends = 0.0
		elif name.begins_with("amb_") or name.begins_with("now_"):
			kind.bus = &"Ambience"
		elif not name.left(4) in ["shot", "tail", "far_", "blas"]:
			kind.loud += LIFT
		if name.begins_with("tail_") or name.begins_with("far_"):
			kind.most = 3 # they last, and the next one covers them
		elif name.begins_with("break_") or name.begins_with("blast_") or name.begins_with("bump_"):
			kind.apart = 90
			kind.wide = 3.0 if name.begins_with("break_") else 1.0
		elif name == "debris" or name == "die":
			kind.most = 2
		# Far samples have a much larger audible range. Match their reference
		# distance to the direct sound so crossing the blend never resets gain.
		if name.begins_with("far_"):
			var suffix := name.trim_prefix("far_")
			kind.near = ABOUT[("blast_" if suffix in ["charge", "strip"] else "shot_") + suffix][2]
		if name.begins_with("shot_") or name.begins_with("tail_"):
			kind.loud += GUNFIRE
		if name.begins_with("shot_"):
			kind.bends = 0.025
		for begins: String in SWAY:
			if name.begins_with(begins):
				kind.sway = SWAY[begins]
		# Tails and distant shots bring their own echoes.
		kind.echoes = kind.bus == &"Effects" and not name.left(4) in ["tail", "far_"]
		if kind.bus == &"Effects":
			kind.near *= 1.15
			kind.far *= 1.30
		if name.begins_with("step_"):
			kind.near *= STEP_REACH
			kind.far *= 1.20
		_kinds[name] = kind
	for surface in SURFACES:
		_steps[surface] = {}
		for how in HOW:
			_steps[surface][how] = _kinds["step_%s_%s" % [surface, how]]
	for gun in GUNS:
		_shots.append([_kinds["shot_" + gun], _kinds["tail_in_" + gun], _kinds["tail_out_" + gun], _kinds["far_" + gun]])


static func configure_voice(player: AudioStreamPlayer3D) -> void:
	player.panning_strength = PAN
	player.attenuation_filter_db = 0.0 # walls and distance are worked out here instead
	player.attenuation_filter_cutoff_hz = DULL_FROM
	player.emission_angle_enabled = true # face away from the listener to apply the directional filter
	player.emission_angle_degrees = 0.1
	player.area_mask = 0


func _make_players() -> void:
	for i in VOICES + LOOPS:
		var voice := Voice.new()
		voice.player = AudioStreamPlayer3D.new()
		voice.player.top_level = true
		configure_voice(voice.player)
		add_child(voice.player)
		(_voices if i < VOICES else _loops).append(voice)
	for i in FLAT:
		_flat.append(AudioStreamPlayer.new())
		_flat_kinds.append(null)
		add_child(_flat[i])
	for i in WAITING:
		_later.append(Later.new())
	_outside_loop = _endless("amb_outside")
	_inside_loop = _endless("amb_inside")
	_heart = _endless("heart")


func _endless(name: String) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = (_kinds[name] as Kind).waves[0]
	player.bus = (_kinds[name] as Kind).bus
	player.volume_db = -80
	add_child(player)
	return player


func _exit_tree() -> void:
	hush()
	_outside_loop.stop()
	_inside_loop.stop()


# --- what others call ---

## A sound with a place. loud: 1 as usual, 0.5 is 6 dB less.
func at(name: String, place: Vector3, loud := 1.0) -> void:
	_play(_kind(name), place, loud)


## One's own sounds, and those of the round: right in the ears.
func here(name: String, loud := 1.0) -> void:
	var kind := _kind(name)
	if kind == null or loud <= 0:
		return
	var best := 0
	for i in FLAT:
		if not _flat[i].playing:
			best = i
			break
		if _flat_kinds[i].bus == &"Effects" and _flat_kinds[best].bus == &"Round" or _flat[i].get_playback_position() > _flat[best].get_playback_position() and _flat_kinds[i].bus == _flat_kinds[best].bus:
			best = i
	var player := _flat[best]
	_flat_kinds[best] = kind
	player.stream = _next_wave(kind)
	player.bus = kind.bus
	player.volume_db = kind.loud + linear_to_db(loud)
	player.pitch_scale = 1.0 + randf_range(-kind.bends, kind.bends)
	player.play()


## Goes on where this node is, until it is gone or somebody calls stop() on what this returns.
func loop(name: String, node: Node3D) -> AudioStreamPlayer3D:
	var kind := _kind(name)
	if kind == null or node == null:
		return null
	var best: Voice = null
	for voice in _loops:
		if voice in _slides:
			continue
		if best == null or not voice.player.playing or best.player.playing and voice.level < best.level:
			best = voice
		if not best.player.playing:
			break
	if best == null:
		return null
	best.node = node
	best.has_node = true
	_begin(best, kind, node.global_position, 1.0)
	return best.player


## One foot comes down. surface: from SURFACES, or "" to look what is there. how: walk, run or crouch (quiet walk too).
func footstep(place: Vector3, surface: String, how: String, own := false) -> void:
	if surface == "":
		surface = ground_at(place + Vector3.UP * 0.3)
	var steps: Dictionary = _steps.get(surface, _steps.concrete)
	# Start above the sole. A ray ending exactly on a floor can hit the floor itself.
	var source := place + Vector3.UP * 0.12
	var gain := OWN_STEP
	if own:
		_foot = -_foot
		source += _listener().basis.x * (OWN_STRIDE * _foot)
	else:
		gain = WALK_STEP if how == "walk" else CROUCH_STEP if how == "crouch" else RUN_STEP
	_play(steps.get(how, steps.walk), source, db_to_linear(gain), not own and ear().distance_squared_to(source) <= 196.0)
	if how == "run" and randf() < 0.45:
		_play(_kinds.rustle, place + Vector3.UP, randf_range(0.25, 0.45) if own else randf_range(0.35, 0.7))


## A gun goes off: the blast, what the room or the houses around answer, and the case that falls down.
## gun: as in WeaponStats.gun. place: of the muzzle.
func shot(gun: int, place: Vector3) -> void:
	var kinds: Array = _shots[clampi(gun, 0, _shots.size() - 1)]
	var distance := place.distance_to(ear())
	var far := smoothstep(FAR.x, FAR.y, distance)
	if far < 1.0:
		_play(kinds[0], place, sqrt(1.0 - far))
		_play(kinds[1] if _roofed(place) else kinds[2], place, sqrt(1.0 - far))
	if far > 0.0:
		_play(kinds[3], place, sqrt(far))
	if distance < 10.0 and not gun in BY_HAND: # these throw it out when the bolt is worked
		case_falls(place, randf_range(0.42, 0.58))


## A spent case lands under this place, so many seconds from now.
func case_falls(place: Vector3, seconds := 0.45) -> void:
	var ground := ground_at(place)
	_after(seconds, _kinds.case_wood if ground in ["wood", "carpet", "lino"] else _kinds.case_concrete, place + Vector3.DOWN * 1.4, 0.25 if ground in ["grass", "carpet"] else 1.0)


## The same as at(), but in so many seconds.
func later(name: String, seconds: float, place: Vector3, loud := 1.0) -> void:
	_after(seconds, _kind(name), place, loud)


## One's own heart, when hardly any health is left. strength: 0 silent, 1 almost dead.
func heartbeat(strength: float) -> void:
	if strength <= 0.0:
		_heart.stop()
		return
	_heart.volume_db = (_kinds.heart as Kind).loud + linear_to_db(clampf(strength, 0.05, 1.0))
	_heart.pitch_scale = lerpf(0.92, 1.22, clampf(strength, 0.0, 1.0))
	if not _heart.playing:
		_heart.play()


## 0 outside, 1 deep inside. It takes a moment to get there. Only needed with follow_ear = false.
func ambience(how_far_inside: float) -> void:
	_goal = clampf(how_far_inside, 0.0, 1.0)


## Everything but the ambience ends, for a new round.
func hush() -> void:
	for voice in _voices + _loops:
		voice.player.stop()
		voice.has_node = false
		voice.node = null
	for player in _flat:
		player.stop()
	for one in _later:
		one.left = -1.0
	_heart.stop()
	_roofs.clear()
	for kind: Kind in _kinds.values():
		kind.since = -100000


# --- where one is ---

func _listener() -> Transform3D:
	var view := get_viewport()
	var listener := view.get_audio_listener_3d()
	if listener:
		return listener.global_transform
	var camera := view.get_camera_3d()
	return camera.get_camera_transform() if camera else global_transform


func ear() -> Vector3:
	return _listener().origin


## 0 under the open sky, 1 with walls and a roof all around. By an open window or under a porch it is something in between.
func how_inside(place: Vector3) -> float:
	if world == null:
		return 0.0
	var closed := 0.0
	if not world.is_clear(place, place + Vector3.UP * OPEN_SKY):
		closed += 2.0
	for i in 8:
		var around := Vector3(cos(i * TAU / 8), 0, sin(i * TAU / 8))
		if not world.is_clear(place, place + (around * 0.9 + Vector3.UP * (1.0 if i % 2 else 0.35)) * OPEN_SKY):
			closed += 1.0
	return smoothstep(0.3, 0.8, closed / 10.0)


func is_under_roof(place: Vector3) -> bool:
	return world != null and not world.is_clear(place, place + Vector3.UP * OPEN_SKY)


## is_under_roof, remembered by the meter, since walls and roofs seldom change. Only a few new places are looked at per
## tick; for the others the surroundings of the ear have to do.
func _roofed(place: Vector3) -> bool:
	if not _listens:
		return is_under_roof(place)
	var cell := Vector3i(place.floor())
	if _roofs.has(cell):
		return _roofs[cell]
	if _roofs_left <= 0:
		return inside > 0.5
	_roofs_left -= 1
	_roofs[cell] = is_under_roof(place)
	return _roofs[cell]


## The core looks along the live panel grid, so holes and open doors count and furniture doesn't.
func openness(from: Vector3, to: Vector3) -> float:
	return world.openness(from, to) if world else 1.0


## What one stands on here: looks down up to 3 m. Rugs count too.
func ground_at(place: Vector3) -> String:
	for i in _rugs.size():
		var rug := _rugs[i]
		if is_instance_valid(rug) and rug.is_inside_tree():
			var from := rug.to_local(place)
			var half := _rug_halves[i]
			if absf(from.x) < half.x and absf(from.z) < half.z and from.y > -0.1 and from.y < 2.5:
				return "carpet"
	_ray.from = place
	_ray.to = place + Vector3.DOWN * 3.0
	_ray.exclude = _people()
	var found := surface_of(get_world_3d().direct_space_state.intersect_ray(_ray))
	_ray.exclude = []
	return found


func _people() -> Array[RID]:
	var all: Array[RID] = []
	for player: Node in get_tree().get_nodes_in_group(&"players"):
		if player is CollisionObject3D:
			all.append(player.get_rid())
	return all


## What was hit by a ray, as something to walk on: one of SURFACES.
static func surface_of(hit: Dictionary) -> String:
	var what: Object = hit.get("collider")
	if what is BreakablePanel:
		match what.panel_material:
			Kit.GLASS: return "tile"
			Kit.WOOD, Kit.BLIND: return "wood"
		if what.face == null:
			return "concrete"
		var names: String = what.face.resource_path.get_file().get_basename()
		names = names.get_slice("_on_", 0)
		var behind: bool = names.contains("_and_") and (hit.normal as Vector3).dot(what.global_basis.z) < 0
		return _surface_named(names.get_slice("_and_", 1 if behind else 0))
	if what is Node and what.has_meta("kind"):
		return STUFF_GROUND.get(Furniture.facts(what.get_meta("kind")).get("stuff", "wood"), "wood")
	if what is Node:
		var mesh := what.get_node_or_null("Mesh") as MeshInstance3D
		if mesh and mesh.material_override:
			return _surface_named(mesh.material_override.resource_path.get_file().get_basename())
	return "concrete"


static func _surface_named(look: String) -> String:
	var best := ""
	for begins: String in LOOKS:
		if look.begins_with(begins) and begins.length() > best.length():
			best = begins
	return LOOKS.get(best, "concrete")


# --- playing ---

func _kind(name: String) -> Kind:
	var kind: Kind = _kinds.get(name)
	if kind == null:
		push_error("There is no sound called \"%s\"" % name)
	return kind


## Never the same variation twice in a row.
func _next_wave(kind: Kind) -> AudioStream:
	var count := kind.waves.size()
	var now := Time.get_ticks_msec()
	if kind.in_order:
		kind.last = 0 if now - kind.since > PAUSE else (kind.last + 1) % count
	elif count > 1:
		kind.last = (kind.last + 1 + randi() % (count - 1)) % count if kind.last >= 0 else randi() % count
	else:
		kind.last = 0
	kind.since = now
	return kind.waves[kind.last]


func _play(kind: Kind, place: Vector3, loud: float, near_step := false) -> void:
	if kind == null or loud <= 0:
		return
	var from := ear()
	var distance := from.distance_to(place)
	if distance > kind.far:
		return
	var now := Time.get_ticks_msec()
	if now - kind.since < kind.apart and kind.where.distance_to(place) < kind.wide:
		return
	var level := _level(kind, loud, distance)
	if level < QUIETEST:
		return
	var best: Voice = null
	var same := 0
	var quietest_same: Voice = null
	for i in range(0 if near_step else STEP_VOICES, VOICES):
		var voice := _voices[i]
		if not voice.player.playing:
			voice.level = -INF
		else:
			voice.level = _level_now(voice, now, from)
			if voice.kind == kind:
				same += 1
				if quietest_same == null or voice.level < quietest_same.level:
					quietest_same = voice
		if best == null or voice.level < best.level:
			best = voice
	if same >= kind.most:
		best = quietest_same
	if best.level > level:
		return
	kind.where = place
	_begin(best, kind, place, loud)


## What reaches the ear if no wall is in the way.
func _level(kind: Kind, loud: float, distance: float) -> float:
	return kind.loud + kind.weight + linear_to_db(loud) - linear_to_db(maxf(distance / kind.near, 1.0))


## Sounds die away, so an old one makes room more easily.
func _level_now(voice: Voice, now: int, from: Vector3) -> float:
	return _level(voice.kind, 1.0, voice.player.global_position.distance_to(from)) + voice.wanted - 30.0 * minf((now - voice.began) / 1000.0 / maxf(voice.kind.seconds, 0.05), 1.0)


func _begin(voice: Voice, kind: Kind, place: Vector3, loud: float) -> void:
	var player := voice.player
	voice.kind = kind
	voice.wanted = linear_to_db(loud) + randf_range(-kind.sway, kind.sway)
	voice.began = Time.get_ticks_msec()
	voice.level = _level(kind, loud, place.distance_to(ear()))
	player.global_position = place
	player.stream = _next_wave(kind)
	player.bus = &"Room" if kind.echoes and _roofed(place) else kind.bus
	player.unit_size = kind.near
	player.max_distance = kind.far
	player.pitch_scale = 1.0 + randf_range(-kind.bends, kind.bends)
	voice.asks = _paths_left <= 0
	voice.target_obstruction = _obstruction(player, kind.bus != &"Ambience")
	voice.obstruction = voice.target_obstruction
	_muffle(voice, _listener())
	player.play()


## Walls, glass and the way through the air.
func _muffle(voice: Voice, listener: Transform3D) -> void:
	_apply_spatial(voice.player, voice.kind.loud + voice.wanted, voice.obstruction, listener)


## For Voice, which looks along its own paths and no more often than it can afford.
func muffle(player: AudioStreamPlayer3D, gain_db: float, closed: float) -> void:
	_apply_spatial(player, gain_db, closed, _listener())


## Prop effects have their own loop pool, but share the same listener and sound paths.
func spatialize(player: AudioStreamPlayer3D, gain_db: float, walls := true) -> void:
	if walls and player.bus in [&"Effects", &"Room"]:
		var bus := &"Room" if _roofed(player.global_position) else &"Effects"
		if player.bus != bus:
			player.bus = bus
	_apply_spatial(player, gain_db, _obstruction(player, walls), _listener())


func _obstruction(player: AudioStreamPlayer3D, walls: bool) -> float:
	return _closed(ear(), player.global_position) if walls else 0.0


## How much is in the way. What starts at one place in one tick is looked at once, and when the tick's paths are used up
## a sound begins like the nearest one that was looked at.
func _closed(from: Vector3, to: Vector3) -> float:
	var nearest := -1
	var near := INF
	for i in _path_ends.size():
		var off := _path_ends[i].distance_squared_to(to)
		if off < near and _path_ears[i].distance_squared_to(from) < 0.01:
			near = off
			nearest = i
	if nearest >= 0 and (near < SAME_PATH * SAME_PATH or _paths_left <= 0):
		return _path_closed[nearest]
	if _paths_left <= 0:
		return 0.0
	_paths_left -= 1
	var closed := 1.0 - openness(from, to)
	_path_ears.append(from)
	_path_ends.append(to)
	_path_closed.append(closed)
	return closed


## A few voices per tick, those first that are heard best. The others keep asking.
func _look_along_paths() -> void:
	_paths_left = PATHS
	_path_ears.clear()
	_path_ends.clear()
	_path_closed.clear()
	if not _listens:
		return
	for i in range(_tick % PATH_TICKS, _voices.size(), PATH_TICKS):
		_voices[i].asks = true
	if _tick % PATH_TICKS < _loops.size():
		_loops[_tick % PATH_TICKS].asks = true
	var asking: Array[Voice] = []
	for voice in _voices + _loops:
		voice.asks = voice.asks and voice.player.playing
		if voice.asks:
			asking.append(voice)
	if asking.size() > PATHS - PATHS_NEW:
		asking.sort_custom(func(a: Voice, b: Voice) -> bool: return a.level > b.level)
	for voice in asking:
		if _paths_left <= PATHS_NEW:
			return
		voice.asks = false
		voice.target_obstruction = _obstruction(voice.player, voice.kind.bus != &"Ambience")


signal spatial_sample(place: Vector3, closed: float)

func _apply_spatial(player: AudioStreamPlayer3D, gain_db: float, closed: float, listener: Transform3D) -> void:
	if spatial_sample.has_connections():
		spatial_sample.emit(player.global_position, closed)
	var way := listener.origin - player.global_position
	# Stereo alone mirrors front and back. Soften highs behind the head
	# and below a floor, in addition to real obstruction on the sound path.
	var rear := maxf(0.0, -listener.basis.z.dot(way.normalized()))
	var below := smoothstep(1.9, 4.0, way.y)
	player.volume_db = gain_db - THICK * closed - 1.5 * rear
	player.max_db = clampf(player.volume_db, -24.0, LOUDEST) # closer than kind.near it gets no louder
	player.emission_angle_filter_attenuation_db = -minf(DULL * closed + AIR * maxf(0.0, way.length() - AIR_FROM) + 5.0 * rear + 3.0 * below, 36.0)
	if way.length_squared() > 0.0001:
		player.global_basis = Basis.looking_at(-way, Vector3.UP if absf(way.normalized().y) < 0.99 else Vector3.RIGHT) # its back to the ear


func _after(seconds: float, kind: Kind, place: Vector3, loud: float) -> void:
	for one in _later:
		if one.left < 0:
			one.left = seconds
			one.kind = kind
			one.place = place
			one.loud = loud
			return


## How many play right now, ambience and the heart included.
func count() -> int:
	var sum := 0
	for voice in _voices:
		sum += int(voice.player.playing)
	for voice in _loops:
		sum += int(voice.player.playing)
	for player in _flat:
		sum += int(player.playing)
	return sum + int(_outside_loop.playing) + int(_inside_loop.playing) + int(_heart.playing)


## Their names, for tests. Without the ambience.
func playing() -> Array[String]:
	var names: Array[String] = []
	for voice in _voices + _loops:
		if voice.player.playing:
			names.append(voice.kind.name)
	for i in FLAT:
		if _flat[i].playing:
			names.append(_flat_kinds[i].name)
	return names


## The newest one of this name that has a place.
func voice_of(name: String) -> AudioStreamPlayer3D:
	var best: Voice = null
	for voice in _voices + _loops:
		if voice.player.playing and voice.kind.name == name and (best == null or voice.began >= best.began):
			best = voice
	return best.player if best else null


# --- all the time ---

func _process(delta: float) -> void:
	for voice in _loops:
		if not voice.has_node:
			continue
		if not voice.player.playing:
			voice.has_node = false
			voice.node = null
		elif not is_instance_valid(voice.node) or not voice.node.is_inside_tree():
			voice.player.stop()
			voice.has_node = false
			voice.node = null
		else:
			voice.player.global_position = voice.node.global_position
	_unblended += delta
	if _tick != _blended: # the engine takes over what is set here only once per tick
		var blend := 1.0 - exp(-_unblended / PATH_BLEND)
		var listener := _listener()
		_blended = _tick
		_unblended = 0.0
		for voice in _voices + _loops:
			if voice.player.playing:
				voice.obstruction = lerpf(voice.obstruction, voice.target_obstruction, blend)
				_muffle(voice, listener)
	for one in _later:
		if one.left >= 0:
			one.left -= delta
			if one.left < 0:
				_play(one.kind, one.place, one.loud)
	_fade_ambience(delta)


func _fade_ambience(delta: float) -> void:
	inside = move_toward(inside, _goal, delta * 0.6)
	if quiet_ambience:
		_outside_loop.stop()
		_inside_loop.stop()
		return
	_outside_loop.volume_db = (_kinds.amb_outside as Kind).loud + linear_to_db(maxf(cos(inside * PI / 2), 0.0001))
	_inside_loop.volume_db = (_kinds.amb_inside as Kind).loud + linear_to_db(maxf(sin(inside * PI / 2), 0.0001))
	if not _outside_loop.playing:
		_outside_loop.play(randf() * 30.0)
		_inside_loop.play(randf() * 30.0)
	_next_now -= delta
	if _next_now <= 0:
		_next_now = randf_range(NOW_AND_THEN.x, NOW_AND_THEN.y)
		_single_sound()


## A dog, a tram, the wood of the house: somewhere around, and never one that could be taken for a player.
func _single_sound() -> void:
	var turn := randf() * TAU
	var way := Vector3(cos(turn), 0, sin(turn))
	if randf() < inside * 0.75:
		_play(_kinds.now_creak if randf() < 0.5 else _kinds.now_pipe, ear() + way * randf_range(5, 9) + Vector3.UP * randf_range(1, 3), 1.0)
		return
	var dice := randf()
	var kind: Kind = _kinds.now_dog if dice < 0.35 else _kinds.now_crow if dice < 0.65 else _kinds.now_tram_bell if dice < 0.88 else _kinds.now_siren
	_play(kind, ear() + way * randf_range(28, 45) + Vector3.UP * 6, lerpf(1.0, 0.3, inside))


func _physics_process(delta: float) -> void:
	_tick += 1
	_roofs_left = ROOFS
	_look_along_paths()
	if not _listens:
		return
	_watch_bullets(delta)
	_watch_cans(delta)
	_watch_doors()
	if _tick % 6 == 0:
		_watch_slides()
	if _tick % 20 == 0 and follow_ear:
		_goal = how_inside(ear())


## Bullets that go by close to the head. Only those seen before count, so never one's own on its way out.
func _watch_bullets(_delta: float) -> void:
	var ids := world.bullet_ids()
	if ids.is_empty():
		_were.clear()
		return
	var places := world.bullet_positions()
	var speeds := world.bullet_velocities()
	var head := ear()
	var are := {}
	for i in ids.size():
		are[ids[i]] = places[i]
		if not _were.has(ids[i]):
			continue
		var before: Vector3 = _were[ids[i]] # not worked out from its speed: it slows down, and some would slip through
		var step := places[i] - before
		var share := (head - before).dot(step) / maxf(step.length_squared(), 1e-6)
		if share <= 0.0 or share > 1.0:
			continue
		var closest := before + step * share
		var miss := closest.distance_to(head)
		if miss < NEAR_MISS:
			_play(_kinds.pass_crack if speeds[i].length() > SONIC else _kinds.pass_whizz, closest, 1.0 - 0.6 * miss / NEAR_MISS)
	_were = are


func _watch_cans(delta: float) -> void:
	var now := world.smoke_cans()
	while _cans.size() > now.size(): # the oldest is taken away first
		_cans.remove_at(0)
		_can_speed.pop_front()
		_can_age.pop_front()
	for i in now.size():
		if i >= _cans.size():
			_cans.append(now[i])
			_can_speed.append(Vector3.ZERO)
			_can_age.append(0.0)
			continue
		var speed := (now[i] - _cans[i]) / delta
		var jolt := (speed - _can_speed[i]).length()
		if _can_age[i] > 0.05 and jolt > 0.9:
			_play(_kinds.smoke_bounce, now[i], clampf(jolt / 5.0, 0.15, 1.0))
		_can_speed[i] = speed
		_can_age[i] += delta
		if _can_age[i] >= FUSE and _can_age[i] - delta < FUSE:
			_play(_kinds.smoke_hiss, now[i], 1.0)
		_cans[i] = now[i]


## On other computers than the host's a door is only told where to go.
func _watch_doors() -> void:
	for i in _doors.size():
		if _turning[i] or not is_instance_valid(_doors[i]) or world.door_turns(_doors[i]) == 0:
			continue
		_swing(i, not is_zero_approx(world.door_target(_doors[i])))


func _swing(door: int, opens: bool) -> void:
	_turning[door] = true
	var place := _handle_of(_doors[door])
	_play(_kinds.door_handle, place, 1.0)
	_play(_kinds.door_open if opens else _kinds.door_creak, place, 1.0 if opens else 0.6)


static func _handle_of(door: BreakablePanel) -> Vector3:
	var width := door.columns * float(Kit.PIECE[door.panel_material])
	return door.global_transform * Vector3(width - 0.1 if door.hinge == 1 else 0.1, 1.0, 0)


## The two nearest heavy things that are pushed over the floor.
func _watch_slides() -> void:
	if props == null:
		return
	for i in _slides.size():
		var voice := _slides[i]
		if voice == null:
			continue
		var body := voice.node as RigidBody3D if voice.has_node and is_instance_valid(voice.node) else null
		var speed := _slide_speed(body) if body else 0.0
		if speed <= 0.0:
			voice.player.stop()
			_slides[i] = null
		else:
			voice.wanted = linear_to_db(clampf(speed / 1.2, 0.15, 1.0))
	for thing: RigidBody3D in props._awake:
		if not _slides.has(null):
			return
		if _slide_speed(thing) > 0.0 and thing.global_position.distance_to(ear()) < (_kinds.push as Kind).far and not _slides.any(func(voice: Voice) -> bool: return voice != null and voice.node == thing):
			for voice in _loops:
				if not voice.player.playing and not voice in _slides:
					voice.node = thing
					voice.has_node = true
					_begin(voice, _kinds.push, thing.global_position, clampf(_slide_speed(thing) / 1.2, 0.15, 1.0))
					_slides[_slides.find(null)] = voice
					break


static func _slide_speed(thing: RigidBody3D) -> float:
	if thing.freeze or thing.mass < SLIDES or absf(thing.linear_velocity.y) > 0.4 or thing.angular_velocity.length() > 2.5:
		return 0.0
	var speed := Vector2(thing.linear_velocity.x, thing.linear_velocity.z).length()
	return speed if speed > 0.2 else 0.0


# --- what the world says ---

func _on_panel_hit(panel: BreakablePanel, pos: Vector3, _normal: Vector3, hit: int) -> void:
	if not _listens or panel == null:
		return
	if panel.panel_material == Kit.GLASS and hit == 3:
		_play(_kinds.break_glass, pos, 1.0)
		return
	_play(_kinds[HITS.get(panel.panel_material, "hit_concrete")], pos, 0.5 if panel.panel_material == Kit.BLIND else 1.0)
	if hit == 1 and panel.panel_material in [Kit.BRICK, Kit.CONCRETE] and randf() < 0.14:
		_play(_kinds.ricochet, pos, randf_range(0.5, 1.0))


func _on_box_hit(pos: Vector3, normal: Vector3, box: int, _damage: float, _way: Vector3) -> void:
	if not _listens:
		return
	if props and props.owns(box):
		var owner_of: Array = props._boxes[box]
		_play(_kinds[STUFF_HITS.get(props._stuff(owner_of[0], owner_of[1]), "hit_wood")], pos, 1.0)
		return
	_ray.from = pos + normal * 0.1
	_ray.to = pos - normal * 0.15
	var surface := surface_of(get_world_3d().direct_space_state.intersect_ray(_ray))
	_play(_kinds.hit_soil if surface == "grass" else _kinds.hit_metal if surface == "metal" else _kinds.hit_wood if surface == "wood" else _kinds.hit_concrete, pos, 1.0)
	if surface in ["metal", "concrete"] and randf() < 0.2:
		_play(_kinds.ricochet, pos, randf_range(0.5, 1.0))


## A bullet hole has its own sound already; this is for when more comes out than that.
func _on_pieces_broken(panel: BreakablePanel, places: PackedVector3Array, blast: bool) -> void:
	if not _listens or places.is_empty():
		return
	var middle := places[places.size() / 2]
	var piece: float = Kit.PIECE[panel.panel_material]
	var area := places.size() * piece * piece
	match panel.panel_material:
		Kit.GLASS: _play(_kinds.break_glass, middle, clampf(0.4 + area, 0.4, 1.0))
		Kit.WOOD:
			if area > 0.05:
				_play(_kinds.break_wood, middle, clampf(0.45 + area, 0.4, 1.0))
		Kit.BLIND:
			if blast:
				_play(_kinds.blinds_down, middle, 1.0)
		Kit.DRYWALL:
			if area > 0.05 and not blast:
				_play(_kinds.break_plaster, middle, clampf(0.45 + area, 0.4, 1.0))
		_:
			if not blast:
				_play(_kinds.break_brick, middle, clampf(0.45 + area, 0.4, 1.0))


func _on_exploded(_panel: BreakablePanel, pos: Vector3, _normal: Vector3, heavy: bool) -> void:
	if not _listens:
		return
	_roofs.clear() # a roof may be gone
	var far := smoothstep(20.0, 45.0, pos.distance_to(ear()))
	if far < 1.0:
		_play(_kinds.blast_charge if heavy else _kinds.blast_strip, pos, sqrt(1.0 - far))
	_play(_kinds.far_charge if heavy else _kinds.far_strip, pos, lerpf(0.35, 1.0, far)) # up close it is the echo from the street
	_after(0.4, _kinds.debris, pos, 1.0 if heavy else 0.7)


func _on_door_used(door: BreakablePanel, opens: bool) -> void:
	var which := _doors.find(door)
	if _listens and which >= 0:
		_swing(which, opens)


func _on_door_burst(door: BreakablePanel, _at: Vector3, _way: Vector3) -> void:
	if not _listens:
		return
	var which := _doors.find(door)
	if which >= 0:
		_turning[which] = true
	_play(_kinds.door_burst, _handle_of(door), 1.0)


func _on_door_stopped(door: BreakablePanel, open: bool) -> void:
	var which := _doors.find(door)
	if not _listens or which < 0:
		return
	_turning[which] = false
	_play(_kinds.door_stop if open else _kinds.door_close, _handle_of(door), 1.0)


func _on_body_hit(body: int, zone: int, _gun: int, _damage: float, pos: Vector3, _way: Vector3, _owner: int, _far: float, _shot: int) -> void:
	if not round_reports_hits:
		body_hit(body, zone, pos, false)


func body_hit(body: int, zone: int, pos: Vector3, armored: bool) -> void:
	if not _listens:
		return
	_play(_kinds.hit_helmet if zone == 0 and armored else _kinds.hit_body, pos, 1.0)
	var now := Time.get_ticks_msec()
	if now - _hurt_since.get(body, -10000) < 450:
		return
	_hurt_since[body] = now
	if body == me and me != 0:
		here("hurt")
	else:
		_play(_kinds.hurt, pos, 1.0)


# --- what things say ---

static func _stuff_of(thing: Node3D, part := "") -> String:
	var kind: String = thing.get_meta("kind", "")
	if kind == "": # a magazine that was let go
		return "metal"
	var facts := Furniture.facts(kind)
	return Furniture.parts(kind).get(part, {}).get("stuff", facts.get("stuff", "wood"))


func _on_part_broken(thing: Node3D, part: String, at_: Vector3) -> void:
	if _listens:
		_play(_kinds[STUFF_BREAKS.get(_stuff_of(thing, part), "break_wood")], at_, 0.8)


func _on_fell_apart(thing: Node3D, at_: Vector3) -> void:
	if _listens:
		_play(_kinds[STUFF_BREAKS.get(_stuff_of(thing), "break_wood")], at_, 1.0)


## Doors and drawers. What has an effect sounds by itself, see prop_effects.gd.
func _on_used(thing: Node3D, part: String, on: bool) -> void:
	var kind: String = thing.get_meta("kind", "")
	var about: Dictionary = Furniture.parts(kind).get(part, {})
	if not _listens or about.has("effect") or not about.has("moves"):
		return
	var what := "cupboard"
	if kind == "fridge":
		what = "fridge"
	elif kind == "cardboard_box":
		what = "carton"
	elif part.begins_with("drawer"):
		what = "drawer"
	elif _stuff_of(thing) == "metal":
		what = "metal"
	elif kind in ["wardrobe", "wall_unit"]:
		what = "wardrobe"
	var state := props.state_of(thing)
	_play(_kinds[what + ("_open" if on else "_close")], props._middle(state, part) if state else thing.global_position, 1.0)


func _on_bumped(thing: Node3D, at_: Vector3, speed: float) -> void:
	if not _listens:
		return
	var stuff := _stuff_of(thing)
	var kind: Kind = _kinds[STUFF_FALLS.get(stuff, "bump_wood_light")]
	if (thing as RigidBody3D).mass >= HEAVY and stuff in ["wood", "metal"]:
		kind = _kinds.bump_wood_heavy if stuff == "wood" else _kinds.bump_metal_heavy
	_play(kind, at_, clampf(remap(speed, 1.0, 6.0, 0.18, 1.0), 0.18, 1.0))
