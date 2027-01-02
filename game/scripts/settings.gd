extends CanvasLayer

signal bindings_changed
signal voice_changed

const VoicePage := preload("res://scripts/voice_settings.gd")

const FILE := "user://breach_controls.cfg"
# Default physical keys identify actions. Negative values represent mouse buttons.
const ACTIONS := {
	KEY_W: "Forward", KEY_S: "Back", KEY_A: "Left", KEY_D: "Right",
	KEY_SHIFT: "Sprint", KEY_ALT: "Walk quietly", KEY_SPACE: "Jump / climb",
	KEY_C: "Crouch", KEY_CTRL: "Crouch (alternate)", KEY_Z: "Prone",
	KEY_Q: "Lean left", KEY_E: "Lean right", KEY_TAB: "Inventory / scoreboard",
	-MOUSE_BUTTON_MIDDLE: "Team ping",
	-MOUSE_BUTTON_LEFT: "Fire / place / treat", -MOUSE_BUTTON_RIGHT: "Aim / detonate",
	-MOUSE_BUTTON_WHEEL_UP: "Previous weapon", -MOUSE_BUTTON_WHEEL_DOWN: "Next weapon",
	KEY_R: "Reload", KEY_V: "Melee", KEY_F: "Open / use / pick up", KEY_T: "Carry furniture",
	KEY_G: "Next charge / tip furniture", KEY_H: "Draw medkit", KEY_X: "Drop",
	KEY_1: "Weapon 1", KEY_2: "Weapon 2", KEY_3: "Weapon 3", KEY_4: "Weapon 4",
	KEY_5: "Small charge", KEY_6: "Heavy charge", KEY_7: "Smoke grenade", KEY_8: "Frag grenade", KEY_9: "Flash grenade",
	KEY_B: "Push to talk"
}
# The wheel emits a pulse. Actions polled while held need a button or key.
const WHEEL := [-MOUSE_BUTTON_WHEEL_UP, -MOUSE_BUTTON_WHEEL_DOWN]
const PULSES := [-MOUSE_BUTTON_MIDDLE, KEY_SPACE, KEY_Z, KEY_R, KEY_V, KEY_F, KEY_T, KEY_G, KEY_H, KEY_X,
	KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9]
var sensitivity := 1.0
var ads_multiplier := 1.0
var invert_y := false
var _stance_down := {}
var _stance_on := {}
var bindings := {}
var _buttons := {}
var _waiting := 0
var _status: Label
var _config := ConfigFile.new()
var file := FILE ## tests keep theirs elsewhere
var _voice_page: Control
const FPS_LIMITS := [-1, 60, 120, 144, 165, 240, 0] ## -1 the monitor's rate, 0 unlimited
var _fps_choice: OptionButton
var _screen_rate := 0 ## the refresh rate the cap was last set for, 0 unknown


func _ready() -> void:
	layer = 100
	hide()
	_config.load(file)
	if _config.has_section_key("video", "Rendering"):
		_config.erase_section_key("video", "Rendering")
		_config.save(file)
	if _config.get_value("video", "fullscreen", false):
		get_window().mode = Window.MODE_FULLSCREEN
	for action: int in ACTIONS:
		bindings[action] = _config.get_value("keys", str(action), action)
	if not _config.has_section_key("keys", str(KEY_B)) and bindings.values().count(KEY_B) > 1:
		bindings[KEY_B] = KEY_Y # B already does something else here
	if bindings.values().count(-MOUSE_BUTTON_MIDDLE) > 1:
		# Preserve an older custom middle-button binding.
		for key in [KEY_Y, KEY_U, KEY_J, KEY_I]:
			if key not in bindings.values():
				bindings[-MOUSE_BUTTON_MIDDLE] = key
				break
	_build()
	_apply_video()
	get_window().focus_entered.connect(_follow_screen) # the window may be on another monitor by now
	_follow_screen.call_deferred() # or still have been on its way there


func value(section: String, key: String, fallback: Variant) -> Variant:
	return _config.get_value(section, key, fallback)


func keep(section: String, key: String, what: Variant) -> void:
	_config.set_value(section, key, what)
	_config.save(file)
	if section == "voice":
		voice_changed.emit()


## The voice page is on screen, with its meter.
func voice_shown() -> bool:
	return visible and _voice_page.visible


func pressed(action: int) -> bool:
	var code: int = bindings.get(action, action)
	return not visible and (Input.is_mouse_button_pressed(-code) if code < 0 else Input.is_physical_key_pressed(code))


## Edge detection keeps toggle controls compatible with custom key bindings.
func stance(action: int, enabled: bool = true) -> bool:
	var down := enabled and pressed(action)
	var was: bool = _stance_down.get(action, false)
	_stance_down[action] = down
	if not enabled or visible:
		_stance_on[action] = false
	elif down and not was:
		_stance_on[action] = not _stance_on.get(action, false)
	return bool(_stance_on.get(action, false)) if value("controls", "toggle_crouch" if action == KEY_C else "toggle_lean", false) else down


func reset_stances() -> void:
	_stance_down.clear()
	_stance_on.clear()


func crouch_pressed() -> bool:
	var crouch := stance(KEY_C)
	var alternate := pressed(KEY_CTRL)
	if value("controls", "toggle_crouch", false):
		if alternate and not _stance_down.get(KEY_CTRL, false):
			crouch = not crouch
			_stance_on[KEY_C] = crouch
	else:
		crouch = crouch or alternate
	_stance_down[KEY_CTRL] = alternate
	return crouch


func lean_input(enabled: bool) -> float:
	var right := stance(KEY_E, enabled)
	var left := stance(KEY_Q, enabled)
	if value("controls", "toggle_lean", false) and right and left:
		if pressed(KEY_E):
			left = false
			_stance_on[KEY_Q] = false
		else:
			right = false
			_stance_on[KEY_E] = false
	return float(right) - float(left)


func action_for(event: InputEvent) -> int:
	var code: int = -event.button_index if event is InputEventMouseButton else event.physical_keycode
	var action: Variant = bindings.find_key(code)
	return action if action != null else 0


func label_for(original: String) -> String:
	var action := int({"Left click": -1, "Click": -1, "Right click": -2, "Middle click": -MOUSE_BUTTON_MIDDLE,
		"Wheel up": -MOUSE_BUTTON_WHEEL_UP, "Wheel down": -MOUSE_BUTTON_WHEEL_DOWN}.get(original, OS.find_keycode_from_string(original)))
	return _name(bindings[action]) if bindings.has(action) else original


func _name(code: int) -> String:
	if code == -MOUSE_BUTTON_MIDDLE:
		return "Middle click"
	if code in WHEEL:
		return "Wheel up" if code == -MOUSE_BUTTON_WHEEL_UP else "Wheel down"
	return "Mouse %d" % -code if code < 0 else OS.get_keycode_string(code)


func open() -> void:
	_follow_screen()
	_refresh()
	_voice_page.refresh() # devices come and go
	show()


func _refresh() -> void:
	_waiting = 0
	_status.text = "Select a control, then press a key or mouse button. Esc cancels."
	for action: int in _buttons:
		_buttons[action].text = _name(bindings[action])
	_voice_page.show_key()


## Waits for the key or button that does this from now on. button: the one that was clicked, on either page.
func rebind(action: int, button: Button) -> void:
	_refresh()
	_waiting = action
	button.text = "Press a key…"


func _say(text: String) -> void:
	_status.text = text
	_voice_page.note(text)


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
		_say("Reserved control. Choose another or press Esc.")
		return
	var other: Variant = bindings.find_key(code)
	if (code in WHEEL and _waiting not in WHEEL and _waiting not in PULSES
			or other != null and bindings[_waiting] in WHEEL and other not in WHEEL and other not in PULSES):
		_say("The wheel needs a single-press action. Choose another or press Esc.")
		return
	var moved: bool = other != null and other != _waiting
	if other != null:
		bindings[other] = bindings[_waiting]
	bindings[_waiting] = code
	_save_keys()
	if moved:
		_say("%s is on %s now." % [ACTIONS[other], _name(bindings[other])])


func _save_keys() -> void:
	for action: int in bindings:
		_config.set_value("keys", str(action), bindings[action])
	_config.save(file)
	_refresh()
	bindings_changed.emit()


func set_fullscreen(on: bool) -> void:
	get_window().mode = Window.MODE_FULLSCREEN if on else Window.MODE_WINDOWED
	_config.set_value("video", "fullscreen", on)
	_config.save(file)
	_follow_screen()


func _apply_video() -> void:
	RetroView.configure(_config.get_value("video", "Anti-aliasing", 1))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if _config.get_value("video", "VSync", 0) else DisplayServer.VSYNC_DISABLED)
	_apply_fps()


## The Engine.max_fps for a limit from FPS_LIMITS on a screen of this refresh rate. 0 is no cap.
static func fps_cap(limit: int, rate: float, vsync: bool) -> int:
	var screen := ceili(maxf(rate, 0.0))
	if limit < 0:
		limit = screen
	# VSync paces the frames itself, and a cap at the same rate would beat against it.
	if vsync and screen > 0 and limit >= screen:
		return roundi(screen * 1.05)
	return limit


func _fps_limit() -> int:
	var saved: Variant = _config.get_value("video", "FPS limit", -1)
	return saved if saved is int and saved in FPS_LIMITS else -1


func _refresh_rate() -> int:
	return ceili(maxf(DisplayServer.screen_get_refresh_rate(get_window().current_screen), 0.0))


func _apply_fps() -> void:
	_screen_rate = _refresh_rate()
	Engine.max_fps = fps_cap(_fps_limit(), _screen_rate, _config.get_value("video", "VSync", 0) == 1)
	_fps_choice.set_item_text(0, "Monitor (%d)" % _screen_rate if _screen_rate else "Monitor")


## Only a change of rate sets the cap again, so one that a benchmark has lifted stays lifted.
func _follow_screen() -> void:
	if _refresh_rate() != _screen_rate:
		_apply_fps()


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
		_config.save(file))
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
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 12)
	rows.add_child(tabs)
	var general := VBoxContainer.new()
	general.add_theme_constant_override("separation", 16)
	rows.add_child(general)
	_voice_page = VoicePage.new()
	_voice_page.name = "VoicePage"
	_voice_page.custom_minimum_size = Vector2(890, 676) # as high as the other, so the title stays put
	_voice_page.hide()
	rows.add_child(_voice_page)
	var resets: Array[Button] = []
	var group := ButtonGroup.new()
	for title: String in ["Controls and video", "Voice chat"]:
		var tab := Button.new()
		tab.name = title.replace(" ", "")
		tab.text = title
		tab.toggle_mode = true
		tab.button_group = group
		tab.button_pressed = title != "Voice chat"
		tab.custom_minimum_size = Vector2(260, 42)
		tab.add_theme_font_size_override("font_size", 21)
		tab.add_theme_stylebox_override("normal", HudLook.style(HudLook.SURFACE, HudLook.LINE))
		tab.add_theme_stylebox_override("hover", HudLook.style(HudLook.SURFACE.lightened(0.12), HudLook.ENAMEL))
		tab.add_theme_stylebox_override("pressed", HudLook.style(HudLook.SURFACE.lightened(0.2), HudLook.BRASS))
		tab.pressed.connect(func() -> void:
			_refresh()
			general.visible = title != "Voice chat"
			_voice_page.visible = not general.visible
			for button in resets:
				button.visible = general.visible)
		tabs.add_child(tab)
	var stances := HBoxContainer.new()
	general.add_child(stances)
	for key: String in ["toggle_crouch", "toggle_lean"]:
		var toggle := CheckButton.new()
		toggle.text = "Toggle crouch" if key == "toggle_crouch" else "Toggle lean"
		toggle.button_pressed = value("controls", key, false)
		toggle.toggled.connect(func(on: bool) -> void:
			_stance_on.clear()
			keep("controls", key, on))
		stances.add_child(toggle)
	var video := HBoxContainer.new()
	video.add_theme_constant_override("separation", 16)
	general.add_child(video)
	video.add_child(UseHint.words("Native + retro colors", 0.85, 21))
	var options := {"Anti-aliasing": ["Off", "FXAA"], "VSync": ["Off", "On"]}
	for title: String in options:
		video.add_child(UseHint.words(title, 0.85, 21))
		var choice := OptionButton.new()
		choice.add_theme_font_size_override("font_size", 20)
		for value: String in options[title]:
			choice.add_item(value)
		choice.select(_config.get_value("video", title, 0 if title == "VSync" else 1))
		choice.item_selected.connect(func(index: int) -> void:
			_config.set_value("video", title, index)
			_config.save(file)
			_apply_video())
		video.add_child(choice)
	video.add_child(UseHint.words("FPS limit", 0.85, 21))
	_fps_choice = OptionButton.new()
	_fps_choice.name = "FpsLimit"
	_fps_choice.add_theme_font_size_override("font_size", 20)
	for limit: int in FPS_LIMITS:
		_fps_choice.add_item("Monitor" if limit < 0 else str(limit) if limit else "Unlimited")
	_fps_choice.select(FPS_LIMITS.find(_fps_limit()))
	_fps_choice.item_selected.connect(func(index: int) -> void:
		_config.set_value("video", "FPS limit", FPS_LIMITS[index])
		_config.save(file)
		_apply_fps())
	video.add_child(_fps_choice)
	var fullscreen := CheckButton.new()
	fullscreen.text = "Full screen"
	fullscreen.add_theme_font_size_override("font_size", 20)
	fullscreen.toggled.connect(set_fullscreen)
	visibility_changed.connect(func() -> void:
		fullscreen.set_pressed_no_signal(get_window().mode == Window.MODE_FULLSCREEN))
	var sound := HBoxContainer.new()
	sound.add_theme_constant_override("separation", 24)
	general.add_child(sound)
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
		_config.save(file))
	var mouse := HBoxContainer.new()
	mouse.add_theme_constant_override("separation", 12)
	general.add_child(mouse)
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
		_config.save(file))
	mouse.add_child(invert)
	_status = UseHint.words("", 0.8, 19)
	general.add_child(_status)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(890, 480)
	general.add_child(scroll)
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
		button.pressed.connect(rebind.bind(action, button))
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
		if title != "Back":
			resets.append(button)
