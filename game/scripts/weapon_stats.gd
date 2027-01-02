class_name WeaponStats
extends Resource
## Numbers for one weapon that the Godot side needs. How its bullets fly and break walls is in core/include/core/tuning.h.

@export var title := "Rifle"
@export var gun := 2 ## place in the core's list: 0 pistol, 1 UZI, 2 AKM, 3 M4A1, 4 sniper, 5 shotgun, 6 Glock, 7 Deagle, 8 MP5, 9 DMR, 10 LMG, 11 grenade launcher, 12 RPK, 13 Bizon, 14 G36C
@export var rounds_per_minute := 600.0
@export var magazine := 25
@export var chamber := 1 ## rounds that stay in the chamber when the magazine is changed; 0 for guns that fire from an open bolt
@export var reload_time := 1.75 ## seconds to change the magazine with a round still in the chamber
@export var empty_reload_time := 2.3 ## and after the last round, when it has to be racked as well
## Takes loose shells, one after the other, instead of a magazine. Then these count and not the two above: until the first
## shell, for each one, and after the last; longer if it has to be racked because it was completely empty.
@export var loose := false
@export var load_start := 0.35
@export var load_shell := 0.5
@export var load_end := 0.35
@export var load_end_empty := 0.9
@export var aim_time := 0.3 ## seconds to raise the sights
## Meters a shot may be off after 10 m. It leaves the barrel straight and curves away: 4 times as far at 20 m.
## The same from the hip and through the sights.
@export var stray := 0.01
## Weight: how fast its owner runs with it in hand, how long it takes to catch up after the view turned fast, and how many
## degrees it wavers, which only heavy ones do. Pistols: 5.0, 0.03, 0.
@export var run_speed := 4.5
@export var catch_up := 0.15
@export var waver := 0.0
## Suppression added by a point-blank near miss; tuned to cartridge power. Repeated fire stacks to 1.
@export_range(0.0, 1.0) var suppression := 0.24
@export var kick := 1.0 ## how hard it jumps, compared with the rifle; from the hip it jumps more
@export_group("Model")
@export_file("*.glb") var model := "res://art/rifle/rifle.glb" ## made by tools/export_*.py; its pictures are beside it
## Tops of the sights, measured on the model. Aiming puts both in the middle of the view.
@export var rear_sight := Vector3(0, 0.0572, -0.161)
@export var front_sight := Vector3(0, 0.0545, -0.549)
@export var held := Vector3.ZERO ## where it is at the hip, against where the rifle is: right, up, back in meters. Short guns need to be higher to be seen
@export var eye_to_rear := 0.31 ## meters from the eye to the rear sight when aiming
## What happens during a clip: {clip: {signal of GunModel: seconds into the clip}}
@export var moments := {"fire": {"case_out": 0.026}, "reload": {"magazine_dropped": 0.620}, "reload_empty": {"magazine_dropped": 0.655}, "push_door": {"door_pushed": 0.310}}
## When a reload is heard, in seconds at reload_time or empty_reload_time: {clip: [magazine out, magazine in, bolt]}.
## Or by name, for guns with more to hear than that: {clip: {sound: seconds, or a list of them}}, for any clip with the hands at work.
## Without it they come at usual shares of the reload, see play_sounds.gd.
@export var reload_sounds := {}


## Seconds until it is loaded, about: with loose shells it depends on how many go in.
func time_to_load(racks: bool, shells := 0) -> float:
	if loose:
		return load_start + load_shell * shells + (load_end_empty if racks else load_end)
	return empty_reload_time if racks else reload_time
