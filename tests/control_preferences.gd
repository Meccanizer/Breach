extends SceneTree
## Deterministic input edges for hold/toggle modes without a physical keyboard.
var failed := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failed += 1
		push_error(label)

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var input_script := GDScript.new()
	input_script.source_code = 'extends "res://scripts/settings.gd"\nvar keys := {}\nfunc pressed(action: int) -> bool:\n\treturn keys.get(action, false)\n'
	check(input_script.reload() == OK, "test input script compiles")
	var controls = input_script.new()
	controls.hide()
	controls.file = "user://control_preferences_test.cfg"
	controls.keep("controls", "toggle_crouch", true)
	controls.keep("controls", "toggle_lean", true)
	controls.keys[KEY_C] = true
	check(controls.crouch_pressed(), "press crouches")
	check(controls.crouch_pressed(), "holding does not repeat toggle")
	controls.keys.clear()
	check(controls.crouch_pressed(), "release stays crouched")
	controls.keys[KEY_CTRL] = true
	check(not controls.crouch_pressed(), "alternate toggles same stance")
	controls.keys.clear()
	controls.crouch_pressed()
	controls.keys[KEY_Q] = true
	check(controls.lean_input(true) == -1, "lean left")
	controls.keys.clear()
	check(controls.lean_input(true) == -1, "lean release stays")
	controls.keys[KEY_E] = true
	check(controls.lean_input(true) == 1, "opposite key switches side")
	controls.keys.clear()
	controls.lean_input(true)
	controls.keys[KEY_E] = true
	check(controls.lean_input(true) == 0, "same key returns upright")
	controls.reset_stances()
	controls.keep("controls", "toggle_crouch", false)
	controls.keys = {KEY_C: true}
	check(controls.crouch_pressed(), "hold crouches")
	controls.keys.clear()
	check(not controls.crouch_pressed(), "hold release stands")
	controls.free()
	DirAccess.remove_absolute("user://control_preferences_test.cfg")
	print("Control preferences: ", failed, " failures")
	quit(failed)
