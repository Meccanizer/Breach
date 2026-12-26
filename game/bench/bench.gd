extends Node3D
## The speed test: the same 60 second tour of the hallway every time, under the heaviest load the game allows.
## Options after "--":  --seconds=N  --quit  --out=<report path>  --shot=<picture path, taken halfway>
##   --live-sun  tests the second lighting version, where the sun is a live light

const GOAL := 60.0 ## fps the slowest 1% of frames must reach
const WARM_UP := 2.0 ## seconds before counting, while shaders load
const SETTLE := 0.5 ## seconds not counted after reloading the room or saving a picture; neither happens in the game
const WINDOW := Vector2i(1920, 1080)

const SHOT_EVERY := 6 ## physics ticks: 600 rounds per minute
const AIM_TICKS := 240 ## then a gun turns to its next wall
const SPREAD := 1.2 ## meters around the point aimed at, so the walls get chewed instead of drilled
const BLAST_EVERY := 300
const RELOAD_AT := 0.5 ## share of the glass, wood and drywall that is gone

const SMALL_PIECE := 0.125 ## meters, the pieces of glass, wood and drywall
const SUN := Color(1.0, 0.925, 0.75)
const SKY := Color(0.83, 0.945, 0.906)

## The camera's path: x, z and heading in degrees (0 looks along -z, 90 along -x), one stop every STOP seconds.
## After the last stop it starts over, one full turn further.
const STOP := 2.5
const PATH: Array[Vector3] = [
	Vector3(0, -11.5, 180), Vector3(0, -6.5, 180), Vector3(0, -1, 200), Vector3(0, 1, 360), # the corridor, both ways
	Vector3(0, -2.5, 370), Vector3(-1, -4.5, 440), Vector3(-4, -3.5, 480), Vector3(-4.5, -6, 600), # the sunny room
	Vector3(0, -7, 630), Vector3(3.3, -7.5, 560), Vector3(3, -3.5, 420), Vector3(0, -9, 360), # the dim room
]

## Where each gun stands, then the points it aims at in turn.
const GUNS := [
	[Vector3(0, 1.5, 0.5), Vector3(1.5, 1.4, -3.8), Vector3(-1.5, 1.4, -3.5), Vector3(0, 2.75, -4)],
	[Vector3(0, 1.5, -11.5), Vector3(1.5, 1.4, -8.2), Vector3(-1.5, 1.4, -7.5), Vector3(0, 2.75, -7.5)],
	[Vector3(-4, 1.5, -4.5), Vector3(-4, 1.4, -1), Vector3(-6.25, 1.6, -3.8), Vector3(-4, 1.4, -8)],
	[Vector3(3.4, 1.5, -4.5), Vector3(1.6, 1.4, -5), Vector3(3.4, 2.75, -6.5), Vector3(5.1, 1.4, -4)],
	[Vector3(-0.8, 1.5, -6), Vector3(1.5, 1.2, -6.7), Vector3(0, 2.75, -9.5), Vector3(1.5, 1.4, -10.5)],
]

## Panels blown open in turn. No concrete: a strip does nothing to it.
const BLASTS: Array[String] = ["Brick1", "Drywall1", "SunNear", "Brick2", "Ceiling1", "DimRight0", "Drywall3", "SunFar",
	"Brick0", "DimCeiling1", "Drywall0", "SunLeftB", "Drywall2c", "Brick3", "DimFar"]

## Flashlights besides the camera's own: place and middle heading.
const TORCHES := [[Vector3(0.6, 1.5, 1), 0.0], [Vector3(-3, 1.5, -7.4), 160.0], [Vector3(4.4, 1.5, -2.6), 30.0]]

## Stand-ins for light through holes: place, direction, color.
const HOLES := [
	[Vector3(-1.7, 1.4, -3.5), Vector3.RIGHT, SUN], [Vector3(-1.7, 1.2, -7), Vector3.RIGHT, SUN],
	[Vector3(-1.7, 1.4, -10.5), Vector3.RIGHT, SKY], [Vector3(1.6, 1.4, -4.5), Vector3.LEFT, SKY],
	[Vector3(1.6, 1.3, -8), Vector3.LEFT, SKY], [Vector3(0, 2.8, -5.5), Vector3.DOWN, SKY],
	[Vector3(-4, 2.8, -4), Vector3.DOWN, SKY], [Vector3(5.2, 1.4, -5.5), Vector3.LEFT, SKY],
]

var _seconds := maxf(1.0, _option("seconds", "60").to_float())
var _out := _option("out", "user://bench_live_sun.txt" if "--live-sun" in OS.get_cmdline_user_args() else "user://bench.txt")
var _shot := _option("shot", "")
var _quit := "--quit" in OS.get_cmdline_user_args()
var _live_sun := "--live-sun" in OS.get_cmdline_user_args()

var _stage := Node3D.new() ## everything three-dimensional
var _room: GameWorld
var _room_file: PackedScene = load("res://scenes/hallway.tscn")
var _camera := Camera3D.new()
var _torches: Array[Flashlight] = []
var _flashes: Array[GunFlash] = []
var _status := Label.new()
var _dice := RandomNumberGenerator.new()

var _tick := 0
var _blasts := 0
var _reloads := 0
var _clock := -WARM_UP ## seconds into the tour
var _last := 0 ## when the previous frame began, in microseconds
var _skip_until := 0
var _step_began := 0
var _done := false

# one entry per counted frame, in milliseconds
var _frames := PackedFloat64Array()
var _gpu := PackedFloat64Array()
var _cpu := PackedFloat64Array()
var _physics_peak := PackedFloat64Array()
var _physics := PackedFloat64Array() # one entry per physics step instead


func _ready() -> void:
	_dice.seed = 1
	seed(1) # flashes and debris use the shared dice
	process_physics_priority = 1000 # after the room, so a step can be timed from its start to here
	get_tree().physics_frame.connect(func() -> void: _step_began = Time.get_ticks_usec())
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	_set_up_window()
	add_child(_stage)
	_open_room()
	_add_camera()
	_add_lights()
	var layer := CanvasLayer.new()
	layer.layer = 10 # above the pixelated picture, so text stays sharp
	add_child(layer)
	_status.position = Vector2(24, 16)
	_status.add_theme_font_size_override("font_size", 28)
	_status.add_theme_constant_override("outline_size", 8)
	_status.add_theme_color_override("font_outline_color", Color.BLACK)
	layer.add_child(_status)


## Always the same number of pixels, whatever the monitor.
func _set_up_window() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var window := get_window()
	window.mode = Window.MODE_WINDOWED
	window.borderless = true
	window.size = WINDOW
	window.move_to_center()


func _open_room() -> void:
	if _room:
		_room.free()
	_room = _room_file.instantiate()
	_room.get_node("HoleLights").free() # eight fixed ones stand in, so every run has the same load
	_stage.add_child(_room)
	_room.live_sun = _live_sun
	var bullets := BulletView.new()
	bullets.world = _room
	_room.add_child(bullets)
	var impacts := Impacts.new()
	impacts.world = _room
	var smoke := SmokeView.new()
	smoke.world = _room
	_room.add_child(smoke)
	impacts.debris = Debris.new()
	impacts.debris.world = _room
	impacts.particles = Particles.new()
	impacts.particles.world = _room
	_room.add_child(impacts.particles)
	_room.add_child(impacts.debris)
	_room.add_child(impacts)


func _add_camera() -> void:
	_camera.keep_aspect = Camera3D.KEEP_WIDTH
	_camera.fov = 90
	_camera.near = 0.03
	_stage.add_child(_camera)
	_camera.make_current()
	_move_camera()


func _add_lights() -> void:
	for i in TORCHES.size() + 1:
		var torch := Flashlight.new()
		if i == 0: # the player's own
			torch.position = Vector3(0.15, -0.15, 0)
			_camera.add_child(torch)
		else:
			torch.position = TORCHES[i - 1][0]
			_stage.add_child(torch)
		_torches.append(torch)
	for hole: Array in HOLES:
		var light := SpotLight3D.new()
		light.spot_angle = 45
		light.spot_range = 7
		light.light_energy = 3
		light.light_color = hole[2]
		light.shadow_enabled = false
		_stage.add_child(light)
		light.look_at_from_position(hole[0], hole[0] + hole[1], Vector3.UP if hole[1].y == 0 else Vector3.RIGHT)
	for gun: Array in GUNS:
		var flash := GunFlash.new()
		flash.position = gun[0]
		_stage.add_child(flash)
		_flashes.append(flash)


func _physics_process(_delta: float) -> void:
	_tick += 1
	for i in GUNS.size():
		if (_tick + i) % SHOT_EVERY == 0:
			_fire(i)
	if _tick % BLAST_EVERY == 0:
		_blast_next()
	if _tick % 60 == 0 and _share_gone() > RELOAD_AT:
		_open_room()
		_reloads += 1
		_skip_until = Time.get_ticks_usec() + int(SETTLE * 1e6)
	elif _is_counting():
		_physics.append((Time.get_ticks_usec() - _step_began) / 1000.0)


func _fire(gun: int) -> void:
	var from: Vector3 = GUNS[gun][0]
	var targets: int = GUNS[gun].size() - 1
	var target: Vector3 = GUNS[gun][1 + (_tick / AIM_TICKS) % targets]
	target += Vector3(_dice.randf_range(-1, 1), _dice.randf_range(-1, 1), _dice.randf_range(-1, 1)) * SPREAD
	_room.fire(2, from, (target - from).normalized())
	_flashes[gun].look_at(target)
	_flashes[gun].fire()


func _blast_next() -> void:
	var panel: BreakablePanel = _room.get_node(BLASTS[_blasts % BLASTS.size()])
	_blasts += 1
	_room.blast(panel, panel.to_global(panel.get_aabb().get_center()), false)


## How much of the glass, wood and drywall has been shot away, 0 to 1.
func _share_gone() -> float:
	var gone := 0.0
	var whole := 0.0
	for child in _room.get_children():
		var panel := child as BreakablePanel
		if panel and panel.panel_material <= 2:
			gone += panel.hole_area()
			whole += panel.columns * panel.rows * SMALL_PIECE * SMALL_PIECE
	return gone / whole


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	if _last > 0 and not _done:
		var frame := (now - _last) / 1000.0 # not _delta, which Godot smooths and caps
		var before := _clock
		_clock += frame / 1000.0
		if _is_counting():
			_count(frame)
		if _shot != "" and before < _seconds / 2 and _clock >= _seconds / 2:
			_save_picture()
		_status.text = "Speed test: %d seconds left" % ceili(_seconds - maxf(_clock, 0))
		if _clock >= _seconds:
			_finish()
			return
	_last = now
	if _done:
		return
	_move_camera()
	_sweep_torches()


func _is_counting() -> bool:
	return _clock > 0 and not _done and Time.get_ticks_usec() > _skip_until


func _count(frame: float) -> void:
	var view := get_viewport().get_viewport_rid()
	_frames.append(frame)
	_gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(view))
	_cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(view) + RenderingServer.get_frame_setup_time_cpu())
	_physics_peak.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)


func _stop_at(i: int) -> Vector3:
	return PATH[posmod(i, PATH.size())] + Vector3(0, 0, 360) * floorf(i / float(PATH.size()))


func _move_camera() -> void:
	var along := maxf(_clock, 0) / STOP
	var i := floori(along)
	var at := _stop_at(i).cubic_interpolate(_stop_at(i + 1), _stop_at(i - 1), _stop_at(i + 2), along - i)
	_camera.position = Vector3(at.x, 1.6, at.y)
	_camera.rotation = Vector3(-0.03, deg_to_rad(at.z), 0)


func _sweep_torches() -> void:
	for i in range(1, _torches.size()):
		var swing := 35.0 * sin(_clock * 0.7 + i * 2.0)
		_torches[i].rotation = Vector3(-0.08, deg_to_rad(TORCHES[i - 1][1] + swing), 0)


func _save_picture() -> void:
	await RenderingServer.frame_post_draw
	var path := ProjectSettings.globalize_path(_shot)
	if get_viewport().get_texture().get_image().save_png(path) != OK:
		push_error("Could not save the picture to " + path)
	_skip_until = Time.get_ticks_usec() + int(SETTLE * 1e6)


func _finish() -> void:
	_done = true
	set_physics_process(false)
	var slow_fps := 1000.0 / _slowest(_frames)
	var passed := slow_fps >= GOAL
	var verdict := "%s: the slowest 1%% of frames ran at %.1f fps. The goal is %d fps or better." % [
			"PASS" if passed else "FAIL", slow_fps, GOAL]
	var details := _describe(slow_fps)
	var file := FileAccess.open(_out, FileAccess.WRITE)
	var saved := ""
	if file:
		saved = "This report is saved in " + file.get_path_absolute()
		file.store_string("\n".join(["SPEED TEST", "", verdict, "", details, "", saved, ""]))
		file.close()
	else:
		saved = "The report could NOT be saved to %s (%s)" % [_out, error_string(FileAccess.get_open_error())]
	print("\n".join([verdict, details, saved]))
	if _quit:
		get_tree().quit(0 if file else 1)
		return
	_show_report(verdict, details + "\n\n" + saved + "\n\nPress any key to close.", passed)


func _describe(slow_fps: float) -> String:
	var total := _sum(_frames)
	var size := DisplayServer.window_get_size()
	var lines: Array[String] = [
		_line("Lighting version", "live sun" if _live_sun else "fully baked"),
		_line("Average speed", "%.1f fps" % (1000.0 * _frames.size() / total)),
		_line("Slowest 1% of frames", "%.1f fps on average" % slow_fps),
		_line("Longest single frame", "%.1f ms" % _most(_frames)),
		_line("Graphics card's work", "%.2f ms per frame on average, %.2f ms at worst" % [_mean(_gpu), _most(_gpu)]),
		_line("Preparing the picture", "%.2f ms per frame on average, on the processor" % _mean(_cpu)),
		_line("Walls and bullets", "%.2f ms per physics step on average, %.2f ms at worst" % [_mean(_physics), _most(_physics)]),
		_line("Godot's physics time", "%.2f ms (Godot only reports the longest step of each second)" % _mean(_physics_peak)),
		"",
		_line("Graphics card", "%s, %s" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_current_rendering_driver_name()]),
		_line("Processor", "%s, %d threads" % [OS.get_processor_name(), OS.get_processor_count()]),
		_line("Window", "%d x %d" % [size.x, size.y]),
		_line("Version", _version()),
		_line("Counted", "%d frames in %.0f seconds, after %.0f seconds of warming up" % [_frames.size(), total / 1000.0, WARM_UP]),
	]
	if _reloads > 0:
		lines.append(_line("Room rebuilt", "%d times. Those moments are not counted" % _reloads))
	if size != WINDOW:
		lines.append("Note: the goal is meant for a window of %d x %d." % [WINDOW.x, WINDOW.y])
	return "\n".join(lines)


func _line(name: String, value: String) -> String:
	return name.rpad(24) + value


## tools/package.sh puts version.txt beside the game.
func _version() -> String:
	var label := FileAccess.get_file_as_string(OS.get_executable_path().get_base_dir().path_join("version.txt")).strip_edges()
	var kind := "from the editor" if OS.has_feature("editor") else ("debug build" if OS.is_debug_build() else "release build")
	return "%s, %s, Godot %s" % [label if label != "" else "not packaged", kind, Engine.get_version_info().string]


func _show_report(verdict: String, text: String, passed: bool) -> void:
	_stage.queue_free()
	Engine.max_fps = 30 # nothing left to draw
	var back := ColorRect.new()
	back.color = Color(0.06, 0.07, 0.08)
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	_status.add_sibling(back)
	_status.hide()
	var mono := SystemFont.new() # keeps the columns straight
	mono.font_names = PackedStringArray(["Consolas", "Courier New", "monospace"])
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 70)
	column.add_theme_constant_override("separation", 40)
	back.add_child(column)
	for part: Array in [[verdict, 44, Color(0.45, 0.95, 0.5) if passed else Color(1.0, 0.45, 0.4)], [text, 28, Color.WHITE]]:
		var label := Label.new()
		label.text = part[0]
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.add_theme_font_override("font", mono)
		label.add_theme_font_size_override("font_size", part[1])
		label.add_theme_color_override("font_color", part[2])
		column.add_child(label)


func _unhandled_key_input(event: InputEvent) -> void:
	if _done and event.is_pressed() and not event.is_echo():
		get_tree().quit()


func _option(name: String, fallback: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--%s=" % name):
			return arg.trim_prefix("--%s=" % name)
	return fallback


func _sum(values: PackedFloat64Array) -> float:
	var sum := 0.0
	for value in values:
		sum += value
	return sum


func _mean(values: PackedFloat64Array) -> float:
	return _sum(values) / maxi(1, values.size())


func _most(values: PackedFloat64Array) -> float:
	var most := 0.0
	for value in values:
		most = maxf(most, value)
	return most


## Average length of the longest 1% of frames, in milliseconds.
func _slowest(values: PackedFloat64Array) -> float:
	var sorted := values.duplicate()
	sorted.sort()
	return _mean(sorted.slice(-maxi(1, sorted.size() / 100)))
