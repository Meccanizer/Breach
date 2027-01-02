class_name Controls
extends Control
## The list of all keys, on the left of the screen. F1 shows it and hides it again.

const PLAY := [
	[["W", "A", "S", "D"], "Move"],
	[["Mouse"], "Look"],
	[["Left click"], "Shoot, throw, place, treat"],
	[["Right click"], "Aim, detonate charges"],
	[["Middle click"], "Ping for team"],
	[["R"], "Reload"],
	[["Tab"], "Inventory / scoreboard"],
	[["1", "2", "3", "4"], "Change gun"],
	[["Wheel up", "Wheel down"], "Previous / next gun"],
	[["Shift"], "Sprint"],
	[["Space"], "Jump, climb over or through"],
	[["C", "Ctrl"], "Crouch"],
	[["Z"], "Lie down, get up"],
	[["Q", "E"], "Lean left, right"],
	[["Alt"], "Walk quietly"],
	[["F"], "Open, use, pick up, set down"],
	[["V"], "Hit with the gun butt or fist"],
	[["5", "6"], "Small charge, heavy charge"],
	[["7"], "Smoke grenade"],
	[["8"], "Frag grenade"],
	[["9"], "Flash grenade"],
	[["Hold left click"], "Aim grenade; release to throw"],
	[["G"], "Next charge"],
	[["H"], "Draw / cancel medkit"],
	[["X"], "Drop what is in hand"],
	[["F", "T"], "Carry furniture"],
	[["Left click", "F", "T"], "Furniture: put it down"],
	[["R", "Wheel up", "Wheel down"], "Furniture: turn (hold R to spin)"],
	[["G"], "Furniture: tip onto its side"],
	[["F"], "Carried plank: board up window"],
	[["B"], "Push to talk"],
	[["F11"], "Full screen"],
	[["Esc"], "Menu"],
	[["F1"], "Hide this list"],
]
const TESTING := [ ## these work in debug builds only
	[["N"], "Enemy soldier"],
	[["K"], "Friendly soldier"],
	[["M"], "Fill magazines, more charges"],
	[["P"], "Drop a bottle, pot, ball..."],
	[["PageUp", "PageDown"], "Bullet speed"],
	[["L"], "Switch lighting"],
	[["Backspace"], "Start over"],
]

var list: Control
var reminder: Control


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	Settings.bindings_changed.connect(_rebuild)
	list = _panel()
	add_child(list)
	list.hide()
	list.position = Vector2(28, 52) # below the frames per second
	reminder = _keys(["F1"], "Controls")
	add_child(reminder)
	reminder.position = Vector2(28, 48)
	reminder.modulate.a = 0.7


func _unhandled_key_input(event: InputEvent) -> void:
	if Settings.visible:
		return
	if event.pressed and not event.echo and event.physical_keycode == KEY_F1:
		list.visible = not list.visible
		reminder.visible = not list.visible
		var target := list if list.visible else reminder
		target.modulate.a = 0.0
		target.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT).tween_property(target, "modulate:a", 1.0 if list.visible else 0.7, 0.24)


func _rebuild() -> void:
	var old := list
	list = _panel()
	list.position = old.position
	list.visible = old.visible
	add_child(list)
	old.queue_free()


func _panel() -> Control:
	var back := PanelContainer.new()
	var look := HudLook.style(Color(HudLook.DARK, 0.72), HudLook.LINE)
	look.set_content_margin_all(14)
	back.add_theme_stylebox_override("panel", look)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rows := GridContainer.new()
	rows.columns = 2
	rows.add_theme_constant_override("h_separation", 16)
	rows.add_theme_constant_override("v_separation", 5)
	_fill(rows, PLAY)
	var session := get_node_or_null("/root/Session")
	if session and session.is_host() and not session.round.is_empty():
		_fill(rows, [[["F8"], "Host controls"]])
	if OS.is_debug_build() and (session == null or session.round.is_empty()):
		rows.add_child(UseHint.words("For testing", 0.6))
		rows.add_child(Control.new())
		_fill(rows, TESTING)
	back.add_child(rows)
	return back


func _fill(rows: GridContainer, controls: Array) -> void:
	for row: Array in controls:
		rows.add_child(_keys(row[0]))
		rows.add_child(UseHint.words(row[1]))


func _keys(names: Array, does := "") -> HBoxContainer:
	var caps := HBoxContainer.new()
	caps.add_theme_constant_override("separation", 5)
	for key: String in names:
		caps.add_child(UseHint.cap(Settings.label_for(key)))
	if does != "":
		var description := UseHint.words(does)
		description.add_theme_color_override("font_outline_color", Color(HudLook.DARK, 0.86))
		description.add_theme_constant_override("outline_size", 4)
		caps.add_child(description)
	return caps
