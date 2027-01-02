extends PanelContainer
## The voice chat page of the settings. What it shows and saves, Voice takes over at once.

const FLOOR := -60.0 ## decibels at the left end of the meter and the threshold
const LABEL := 330.0


## How loud the microphone is right now, and from where on voice activation sends.
class Meter extends Control:
	var level := FLOOR
	var threshold := -40.0
	var open := false ## it is on; else it stays dark
	var activated := false

	func _draw() -> void:
		var share := clampf(inverse_lerp(FLOOR, 0.0, level), 0.0, 1.0) if open else 0.0
		var mark := clampf(inverse_lerp(FLOOR, 0.0, threshold), 0.0, 1.0)
		var bar := Rect2(0, 6, size.x, size.y - 12)
		HudLook.ticks(self, bar, share, HudLook.RED if activated and level >= threshold else HudLook.BRASS, 48)
		draw_rect(Rect2(mark * (size.x - 3), 0, 3, size.y), Color(HudLook.PAPER, 1.0 if activated else 0.35))


var enabled := CheckButton.new()
var input := OptionButton.new()
var output := OptionButton.new()
var volume: HSlider
var gain: HSlider
var mode := OptionButton.new()
var threshold: HSlider
var meter := Meter.new()

var _grid := GridContainer.new()
var _key := Button.new()
var _note: Label
var _state: Label


func _ready() -> void:
	var look := HudLook.style(Color(HudLook.DARK, 0.82), HudLook.LINE)
	look.set_content_margin_all(28)
	add_theme_stylebox_override("panel", look)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 20)
	add_child(rows)
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", 22)
	_grid.add_theme_constant_override("v_separation", 18)
	rows.add_child(_grid)
	enabled.add_theme_font_size_override("font_size", 20)
	enabled.size_flags_horizontal = SIZE_SHRINK_BEGIN
	enabled.toggled.connect(func(on: bool) -> void:
		enabled.text = "On" if on else "Off"
		Settings.keep("voice", "enabled", on))
	_row("Voice chat", enabled)
	_devices("Microphone", input, "input")
	_devices("Speakers or headphones", output, "output")
	volume = _slider("Incoming voice volume", "volume", 0, 200, "%d%%")
	gain = _slider("Microphone level", "gain", 0, 300, "%d%%")
	for one: String in ["Push to talk", "Voice activation"]:
		mode.add_item(one)
	mode.add_theme_font_size_override("font_size", 20)
	mode.item_selected.connect(func(index: int) -> void: Settings.keep("voice", "mode", index))
	_row("Mode", mode)
	var bound := HBoxContainer.new()
	bound.add_theme_constant_override("separation", 12)
	_key.custom_minimum_size = Vector2(166, 38)
	_key.add_theme_font_size_override("font_size", 20)
	_key.add_theme_stylebox_override("normal", HudLook.style(HudLook.SURFACE, HudLook.LINE))
	_key.add_theme_stylebox_override("hover", HudLook.style(HudLook.SURFACE.lightened(0.12), HudLook.ENAMEL))
	_key.add_theme_stylebox_override("pressed", HudLook.style(HudLook.SURFACE.lightened(0.18), HudLook.BRASS))
	_key.pressed.connect(func() -> void: Settings.rebind(KEY_K, _key))
	bound.add_child(_key)
	_note = UseHint.words("", 0.65, 17)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.size_flags_horizontal = SIZE_EXPAND_FILL
	bound.add_child(_note)
	_row("Push-to-talk key", bound)
	threshold = _slider("Activation threshold", "threshold", FLOOR, 0, "%d dB")
	meter.custom_minimum_size.y = 34
	_row("Microphone now", meter)
	_state = UseHint.words("", 0.75, 18)
	rows.add_child(_state)
	rows.add_child(UseHint.words("Others nearby hear you from where you stand. Once dead, only the other dead hear you.", 0.55, 17))
	Settings.bindings_changed.connect(refresh)
	visibility_changed.connect(refresh)
	refresh()


func _row(title: String, control: Control) -> void:
	var label := UseHint.words(title, 0.85, 21)
	label.custom_minimum_size.x = LABEL
	_grid.add_child(label)
	control.size_flags_horizontal |= SIZE_EXPAND
	_grid.add_child(control)


func _devices(title: String, choice: OptionButton, key: String) -> void:
	choice.add_theme_font_size_override("font_size", 20)
	choice.clip_text = true
	choice.custom_minimum_size.x = 480
	choice.item_selected.connect(func(index: int) -> void: Settings.keep("voice", key, choice.get_item_metadata(index)))
	_row(title, choice)


func _slider(title: String, key: String, lower: float, upper: float, shown: String) -> HSlider:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	var slider := HSlider.new()
	slider.name = key
	slider.min_value = lower
	slider.max_value = upper
	slider.step = 1
	slider.size_flags_horizontal = SIZE_EXPAND_FILL
	slider.size_flags_vertical = SIZE_SHRINK_CENTER
	box.add_child(slider)
	var number := UseHint.words("", 0.9, 20)
	number.custom_minimum_size.x = 80
	box.add_child(number)
	slider.value_changed.connect(func(value: float) -> void:
		number.text = shown % int(value)
		Settings.keep("voice", key, int(value)))
	slider.set_meta(&"number", [number, shown])
	_row(title, box)
	return slider


func _fill(choice: OptionButton, there: PackedStringArray, saved: String) -> void:
	choice.clear()
	for device in there:
		choice.add_item(device)
		choice.set_item_metadata(-1 + choice.item_count, device)
	if not saved in there: # unplugged: kept for when it is back
		choice.add_item(saved + " (not connected, using default)")
		choice.set_item_metadata(choice.item_count - 1, saved)
		choice.select(choice.item_count - 1)
	else:
		choice.select(there.find(saved))


## Shows what is saved, without saving it again.
func refresh() -> void:
	var voice: Script = load("res://scripts/voice.gd")
	enabled.set_pressed_no_signal(bool(voice.setting("enabled")))
	enabled.text = "On" if enabled.button_pressed else "Off"
	_fill(input, AudioServer.get_input_device_list(), str(voice.setting("input")))
	_fill(output, AudioServer.get_output_device_list(), str(voice.setting("output")))
	for slider: HSlider in [volume, gain, threshold]:
		slider.set_value_no_signal(float(voice.setting(slider.name)))
		var number: Array = slider.get_meta(&"number")
		number[0].text = number[1] % int(slider.value)
	mode.select(int(voice.setting("mode")))
	show_key()


func show_key() -> void:
	_key.text = Settings.label_for("K")
	note("Click it, then press another.")


func note(text: String) -> void:
	_note.text = text


func _process(delta: float) -> void:
	if not Settings.voice_shown():
		return
	var voice := get_node_or_null("/root/VoiceChat")
	if voice == null:
		return
	meter.open = voice.mic_open
	meter.activated = voice.mode == voice.ACTIVATED
	meter.threshold = voice.threshold
	meter.level = maxf(voice.level, meter.level - 60.0 * delta) # falls slowly enough to be seen
	meter.queue_redraw()
	if not voice.enabled:
		_state.text = "Voice chat is off. The microphone is closed and nobody is heard."
	elif not voice.mic_open:
		_state.text = "The microphone couldn't be opened."
	elif not meter.activated:
		_state.text = "Hold the key to talk."
	else:
		_state.text = "Loud enough: this would be sent." if voice.gate.open else "Set the mark just above how loud it is when you don't speak."
