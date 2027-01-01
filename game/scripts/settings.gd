extends CanvasLayer

signal bindings_changed

const FILE := "user://breach_controls.cfg"
# Default physical keys identify actions. Negative values represent mouse buttons.
const ACTIONS := {
	KEY_W: "Forward", KEY_S: "Back", KEY_A: "Left", KEY_D: "Right",
	KEY_SHIFT: "Sprint", KEY_ALT: "Walk quietly", KEY_SPACE: "Jump / climb",
	KEY_C: "Crouch", KEY_CTRL: "Crouch (alternate)", KEY_Z: "Prone",
	KEY_Q: "Lean left", KEY_E: "Lean right", KEY_TAB: "Inventory / scoreboard",
	-MOUSE_BUTTON_LEFT: "Fire / place / treat", -MOUSE_BUTTON_RIGHT: "Aim / detonate",
	-MOUSE_BUTTON_WHEEL_UP: "Previous weapon", -MOUSE_BUTTON_WHEEL_DOWN: "Next weapon",
	KEY_R: "Reload", KEY_V: "Melee", KEY_F: "Open / use / pick up", KEY_T: "Carry furniture",
	KEY_G: "Next charge / tip furniture", KEY_H: "Draw medkit", KEY_X: "Drop",
	KEY_1: "Weapon 1", KEY_2: "Weapon 2", KEY_3: "Weapon 3", KEY_4: "Weapon 4",
	KEY_5: "Small charge", KEY_6: "Heavy charge", KEY_7: "Smoke grenade"
}
# The wheel emits a pulse. Actions polled while held need a button or key.
const WHEEL := [-MOUSE_BUTTON_WHEEL_UP, -MOUSE_BUTTON_WHEEL_DOWN]
const PULSES := [KEY_SPACE, KEY_Z, KEY_R, KEY_V, KEY_F, KEY_T, KEY_G, KEY_H, KEY_X,
	KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7]
var sensitivity := 1.0
var ads_multiplier := 1.0
var invert_y := false
var bindings := {}
var _buttons := {}
var _waiting := 0
var _status: Label
var _config := ConfigFile.new()


func _ready() -> void:
	layer = 100
	hide()
	_config.load(FILE)
	if _config.has_section_key("video", "Rendering"):
		_config.erase_section_key("video", "Rendering")
		_config.save(FILE)
	if _config.get_value("video", "fullscreen", false):
		get_window().mode = Window.MODE_FULLSCREEN
	for action: int in ACTIONS:
		bindings[action] = _config.get_value("keys", str(action), action)
	_build()
	_apply_video()


func pressed(action: int) -> bool:
	var code: int = bindings.get(action, action)
	return not visible and (Input.is_mouse_button_pressed(-code) if code < 0 else Input.is_physical_key_pressed(code))


func action_for(event: InputEvent) -> int:
	var code: int = -event.button_index if event is InputEventMouseButton else event.physical_keycode
	var action: Variant = bindings.find_key(code)
	return action if action != null else 0


func label_for(original: String) -> String:
	var action := int({"Left click": -1, "Click": -1, "Right click": -2,
		"Wheel up": -MOUSE_BUTTON_WHEEL_UP, "Wheel down": -MOUSE_BUTTON_WHEEL_DOWN}.get(original, OS.find_keycode_from_string(original)))
	return _name(bindings[action]) if bindings.has(action) else original


func _name(code: int) -> String:
	if code in WHEEL:
		return "Wheel up" if code == -MOUSE_BUTTON_WHEEL_UP else "Wheel down"
	return "Mouse %d" % -code if code < 0 else OS.get_keycode_string(code)


func open() -> void:
	_refresh()
	show()


func _refresh() -> void:
	_waiting = 0
	_status.text = "Select a control, then press a key or mouse button. Esc cancels."
	for action: int in _buttons:
		_buttons[action].text = _name(bindings[action])


func _input(event: InputEvent) -> void:
	if not visible or not event.is_pressed() or event.is_echo():
		return
	if event is InputEventKey and event.physical_keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if _waiting:
			_refresh()
		else:
			hide()
		return
	if not _waiting or not (event is InputEventKey or event is InputEventMouseButton):
		return
	get_viewport().set_input_as_handled()
	var code: int = -event.button_index if event is InputEventMouseButton else event.physical_keycode
	if code in [0, KEY_F1, KEY_F11, -MOUSE_BUTTON_WHEEL_LEFT, -MOUSE_BUTTON_WHEEL_RIGHT]:
		_status.text = "Reserved control. Choose another or press Esc."
		return
	var other: Variant = bindings.find_key(code)
	if (code in WHEEL and _waiting not in WHEEL and _waiting not in PULSES
			or other != null and bindings[_waiting] in WHEEL and other not in WHEEL and other not in PULSES):
		_status.text = "The wheel needs a single-press action. Choose another or press Esc."
		return
	if other != null:
		bindings[other] = bindings[_waiting]
	bindings[_waiting] = code
	_save_keys()


func _save_keys() -> void:
	for action: int in bindings:
		_config.set_value("keys", str(action), bindings[action])
	_config.save(FILE)
	_refresh()
	bindings_changed.emit()


func set_fullscreen(on: bool) -> void:
	get_window().mode = Window.MODE_FULLSCREEN if on else Window.MODE_WINDOWED
	_config.set_value("video", "fullscreen", on)
	_config.save(FILE)


func _apply_video() -> void:
	RetroView.configure(_config.get_value("video", "Anti-aliasing", 1))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if _config.get_value("video", "VSync", 1) else DisplayServer.VSYNC_DISABLED)


func _mouse_slider(row: HBoxContainer, title: String, key: String, upper: float) -> HSlider:
	row.add_child(UseHint.words(title, 0.85, 21))
	var slider := HSlider.new()
	slider.name = key
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.min_value = 0.1
	slider.max_value = upper
	slider.step = 0.01
	slider.value = _config.get_value("mouse", key, 1.0)
	row.add_child(slider)
	var value_label := UseHint.words("%.2fx" % slider.value, 0.9, 21)
	value_label.custom_minimum_size.x = 64
	row.add_child(value_label)
	set(key, slider.value)
	slider.value_changed.connect(func(value: float) -> void:
		set(key, value)
		value_label.text = "%.2fx" % value
		_config.set_value("mouse", key, value)
		_config.save(FILE))
	return slider


func _build() -> void:
	var back := ColorRect.new()
	back.color = Color(0.055, 0.059, 0.05, 0.98)
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	back.add_child(center)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 16)
	center.add_child(rows)
	rows.add_child(UseHint.words("SETTINGS", 1.0, 42))
	var line := ColorRect.new()
	line.color = Color(0.72, 0.36, 0.2)
	line.custom_minimum_size.y = 4
	rows.add_child(line)
	var video := HBoxContainer.new()
	video.add_theme_constant_override("separation", 24)
	rows.add_child(video)
	video.add_child(UseHint.words("Native + retro colors", 0.85, 21))
	var options := {"Anti-aliasing": ["Off", "FXAA"], "VSync": ["Off", "On"]}
	for title: String in options:
		video.add_child(UseHint.words(title, 0.85, 21))
		var choice := OptionButton.new()
		choice.add_theme_font_size_override("font_size", 20)
		for value: String in options[title]:
			choice.add_item(value)
		choice.select(_config.get_value("video", title, 1))
		choice.item_selected.connect(func(index: int) -> void:
			_config.set_value("video", title, index)
			_config.save(FILE)
			_apply_video())
		video.add_child(choice)
	var fullscreen := CheckButton.new()
	fullscreen.text = "Full screen"
	fullscreen.add_theme_font_size_override("font_size", 20)
	fullscreen.toggled.connect(set_fullscreen)
	visibility_changed.connect(func() -> void:
		fullscreen.set_pressed_no_signal(get_window().mode == Window.MODE_FULLSCREEN))
	var sound := HBoxContainer.new()
	sound.add_theme_constant_override("separation", 24)
	rows.add_child(sound)
	sound.add_child(fullscreen)
	sound.add_child(UseHint.words("Master volume", 0.85, 21))
	var volume := HSlider.new()
	volume.name = "MasterVolume"
	volume.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	volume.step = 1
	volume.value = _config.get_value("audio", "volume", 100)
	sound.add_child(volume)
	var percent := UseHint.words("", 0.9, 21)
	percent.custom_minimum_size.x = 68
	sound.add_child(percent)
	var apply_volume := func(value: float) -> void:
		AudioServer.set_bus_volume_linear(0, value / 100.0)
		AudioServer.set_bus_mute(0, value == 0)
		percent.text = "%d%%" % int(value)
	apply_volume.call(volume.value)
	volume.value_changed.connect(func(value: float) -> void:
		apply_volume.call(value)
		_config.set_value("audio", "volume", int(value))
		_config.save(FILE))
	var mouse := HBoxContainer.new()
	mouse.add_theme_constant_override("separation", 12)
	rows.add_child(mouse)
	var look := _mouse_slider(mouse, "Mouse sensitivity", "sensitivity", 4.0)
	var ads := _mouse_slider(mouse, "ADS multiplier", "ads_multiplier", 2.0)
	var invert := CheckButton.new()
	invert.text = "Invert Y"
	invert.add_theme_font_size_override("font_size", 20)
	invert_y = _config.get_value("mouse", "invert_y", false)
	invert.button_pressed = invert_y
	invert.toggled.connect(func(on: bool) -> void:
		invert_y = on
		_config.set_value("mouse", "invert_y", on)
		_config.save(FILE))
	mouse.add_child(invert)
	_status = UseHint.words("", 0.8, 19)
	rows.add_child(_status)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(890, 480)
	rows.add_child(scroll)
	var keys := GridContainer.new()
	keys.columns = 4
	keys.add_theme_constant_override("h_separation", 22)
	keys.add_theme_constant_override("v_separation", 8)
	scroll.add_child(keys)
	for action: int in ACTIONS:
		var label := UseHint.words(ACTIONS[action], 0.9, 20)
		label.custom_minimum_size.x = 200
		keys.add_child(label)
		var button := Button.new()
		button.custom_minimum_size = Vector2(166, 38)
		button.add_theme_font_size_override("font_size", 20)
		button.pressed.connect(func() -> void:
			_refresh()
			_waiting = action
			button.text = "Press a key…")
		keys.add_child(button)
		_buttons[action] = button
	var footer := HBoxContainer.new()
	rows.add_child(footer)
	for title: String in ["Back", "Reset mouse", "Reset controls"]:
		var button := Button.new()
		button.text = title
		button.custom_minimum_size = Vector2(190, 46)
		button.add_theme_font_size_override("font_size", 21)
		button.pressed.connect(func() -> void:
			if title == "Back":
				hide()
				return
			look.value = 1.0
			ads.value = 1.0
			invert.button_pressed = false
			if title == "Reset controls":
				for action: int in ACTIONS:
					bindings[action] = action
				_save_keys()
			else:
				_refresh())
		footer.add_child(button)
