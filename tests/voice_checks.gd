extends SceneTree
## Voice chat: codec, gate and jitter buffer, when the microphone is open and what goes out, who hears whom, bad packets,
## the settings, and where a voice comes from and what walls do to it. A made-up microphone stands in for the real one,
## and the settings go to a file of their own.
##   python tools/quiet.py 150 godot --audio-driver Dummy --path game --script ../tests/voice_checks.gd
## With a picture of the settings page: ... -- <existing directory>
const FILE := "user://voice_checks.cfg"

var session
var settings
var voice
var out := ""
var checks := 0
var failed := 0
var went: Array = [] ## packets sent


## The microphone of this test: gives out what has been put in.
class Fake:
	var starts := 0
	var stops := 0
	var reads := 0
	var on := false
	var device := ""
	var queue := PackedVector2Array()
	var hz := 16000.0

	func start(what: String) -> bool:
		starts += 1
		on = true
		device = what
		return true

	func stop() -> void:
		stops += 1
		on = false

	func read() -> PackedVector2Array:
		reads += 1
		var all := queue
		queue = PackedVector2Array()
		return all

	func rate() -> float:
		return hz


## Just enough of a Match for who is where and who is dead.
class Game extends Node:
	var teams := {}
	var dead := {}
	var heads := {}
	var bodies := {}
	var me := 1

	func is_dead(id := 0) -> bool:
		return dead.has(id if id else me)

	func head_of(id: int) -> Vector3:
		return heads[id]


var mic := Fake.new()


func _initialize() -> void:
	create_timer(140.0).timeout.connect(quit.bind(1)) # never hang on an error
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		push_error(what)


func frames(count: int) -> void:
	for i in count:
		await process_frame


func steps(count: int) -> void:
	for i in count:
		await physics_frame


## So many frames of 40 ms of a tone, as two channels.
func tone(count: int, strength := 0.3, hz := 16000.0) -> PackedVector2Array:
	var wave := PackedVector2Array()
	wave.resize(int(count * hz * 0.04))
	for i in wave.size():
		var value := sin(TAU * 440.0 * i / hz) * strength
		wave[i] = Vector2(value, value)
	return wave


## Puts sound into the microphone and gives it time to be taken. Returns how many packets went out.
func speak(count: int, strength := 0.3) -> int:
	var before := went.size()
	mic.queue.append_array(tone(count, strength))
	await frames(3)
	return went.size() - before


func press(down: bool, key := KEY_K) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func packet(strength := 0.3) -> PackedByteArray:
	var wave := PackedFloat32Array()
	wave.resize(640)
	for i in 640:
		wave[i] = sin(TAU * 440.0 * i / 16000.0) * strength
	return VoiceCodec.new().encode(wave)


func run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args else ""
	session = root.get_node("Session")
	settings = root.get_node("Settings")
	voice = root.get_node("VoiceChat")
	session.only_here = true
	session.changes_scene = false
	check(voice.mic == null or OS.get_environment("BREACH_QUIET") == "", "no real microphone under a test")
	DirAccess.remove_absolute(FILE)
	settings.file = FILE
	settings._config = ConfigFile.new()
	voice.mic = mic
	voice.apply()
	voice.sent.connect(func(_number: int, data: PackedByteArray) -> void: went.append(data))

	codec()
	gate_and_jitter()
	await microphone()
	await saved()
	await rebinding()
	routing()
	bad_packets()
	await in_the_house()
	real_microphone_class()

	voice.mic = null
	DirAccess.remove_absolute(FILE)
	print("Voice checks: %d, failed: %d" % [checks, failed])
	quit(int(failed > 0))


func codec() -> void:
	var one := VoiceCodec.new()
	var signal_ := 0.0
	var noise := 0.0
	for f in 25:
		var wave := PackedFloat32Array()
		wave.resize(640)
		for i in 640:
			var t := (f * 640 + i) / 16000.0
			wave[i] = 0.35 * sin(TAU * 220 * t) + 0.15 * sin(TAU * 1300 * t)
		var data := one.encode(wave)
		check(data.size() == VoiceCodec.BYTES and VoiceCodec.BYTES == 323, "40 ms are 323 bytes")
		var back := VoiceCodec.decode(data)
		check(back.size() == 640, "decoded")
		for i in (640 if f else 0):
			signal_ += wave[i] * wave[i]
			noise += pow(wave[i] - back[i], 2)
	var snr := 10 * log(signal_ / noise) / log(10)
	print("Codec signal to noise: %.1f dB" % snr)
	check(snr > 24, "the codec keeps a voice clear: %.1f dB" % snr)
	check(one.encode(PackedFloat32Array()).is_empty(), "no frame, no packet")
	check(VoiceCodec.decode(PackedByteArray([1, 2, 3])).is_empty(), "no packet, no frame")
	var wrong := packet()
	wrong[2] = 200
	check(VoiceCodec.decode(wrong).is_empty(), "an impossible step is refused")
	var down := VoiceCodec.new().resample(tone(25, 0.5, 48000.0), 48000.0)
	var sum := 0.0
	for value in down:
		sum += value * value
	check(absi(down.size() - 16000) <= 2 and absf(sqrt(sum / down.size()) - 0.354) < 0.01, "48 kHz comes down to 16: %d, %f" % [down.size(), sqrt(sum / down.size())])


func gate_and_jitter() -> void:
	var gate = load("res://scripts/voice_gate.gd").new()
	var numbered := func(n: int) -> PackedFloat32Array: return PackedFloat32Array([n])
	for i in 5:
		check(gate.step(numbered.call(i), false, 10, 3).is_empty(), "shut while quiet")
	var first: Array = gate.step(numbered.call(5), true, 10, 3)
	check(first.map(func(f: PackedFloat32Array) -> int: return int(f[0])) == [2, 3, 4, 5], "three frames from before: %s" % [first])
	check(gate.step(numbered.call(6), true, 10, 3).size() == 1, "on")
	var after := 0
	for i in 30:
		after += gate.step(numbered.call(i), false, 10, 3).size()
	check(after == 10 and not gate.open, "hangs for ten frames: %d" % after)

	var jitter = load("res://scripts/voice_jitter.gd").new()
	var frame := func(n: int) -> PackedFloat32Array:
		var f := PackedFloat32Array()
		f.resize(640)
		f.fill(n)
		return f
	jitter.push(2, frame.call(2))
	check(jitter.pull(0.01, true).is_empty(), "waits for a second frame")
	jitter.push(1, frame.call(1))
	check(jitter.pull(0.01, true)[0] == 1 and jitter.pull(0.01, true)[0] == 2, "puts them in order")
	jitter.push(4, frame.call(4))
	check(jitter.pull(0.01, false).is_empty(), "a late one is waited for")
	check(jitter.pull(0.01, true)[0] == 0 and jitter.pull(0.01, true)[0] == 4, "a lost one is silence")
	jitter.push(3, frame.call(3))
	check(jitter.pull(0.01, true).is_empty() and not jitter.playing, "too late is thrown away, and the end is the end")
	jitter = load("res://scripts/voice_jitter.gd").new()
	jitter.push(9, frame.call(9))
	check(jitter.pull(0.05, true).is_empty() and jitter.pull(0.05, true)[0] == 9, "a single short word comes out after a moment")
	for i in 100:
		jitter.push(100 + i, frame.call(i))
	check(jitter._held.size() <= 12, "holds only so much")


func microphone() -> void:
	var a: bool = settings.bindings[KEY_K] == KEY_K and settings.bindings[KEY_V] == KEY_V
	check(a and settings.label_for("K") == "K" and settings.label_for("V") == "V", "push to talk is on K, melee stays on V")
	check(voice.enabled and voice.mode == voice.PUSH_TO_TALK, "on, with push to talk, from the start")
	await frames(3)
	check(mic.starts == 0, "no microphone while there is nobody to talk with")

	check(session.host(), "host")
	session.players[2] = {"name": "Other", "team": 1, "here": false} # somebody, who is sent nothing
	# off: nothing is opened, read or sent, whatever is held
	settings.keep("voice", "enabled", false)
	press(true)
	check(await speak(5) == 0, "off: nothing goes out")
	settings.open()
	settings._voice_page.show()
	await frames(3)
	settings.hide()
	settings._voice_page.hide()
	check(mic.starts == 0 and mic.reads == 0 and not voice.mic_open, "off: the microphone is never opened or read")
	press(false)
	mic.queue.clear()

	settings.keep("voice", "enabled", true)
	await frames(3)
	check(mic.starts == 1 and voice.mic_open, "opened")
	check(await speak(5) == 0, "push to talk: nothing without the key")
	press(true)
	check(settings.pressed(KEY_K), "the key is seen")
	var count := await speak(5)
	check(count == 5 and voice.transmitting(), "with the key it goes out: %d" % count)
	press(false)
	count = await speak(8)
	check(count == 2 and not voice.transmitting(), "and stops two frames after: %d" % count)
	check(absf(voice.level - linear_to_db(0.3 / sqrt(2))) < 0.3, "the level: %f" % voice.level)

	var field := LineEdit.new()
	root.add_child(field)
	field.grab_focus()
	press(true)
	check(await speak(3) == 0, "not while typing")
	press(false)
	field.free()

	settings.keep("voice", "mode", voice.ACTIVATED)
	settings.keep("voice", "threshold", -40)
	await speak(12, 0.0)
	check(await speak(5, 0.001) == 0, "voice activation: quiet stays in")
	count = await speak(4)
	check(count == 7, "loud goes out, with three frames from before: %d" % count)
	count = await speak(25, 0.001)
	check(count == 10 and not voice.gate.open, "and hangs on for 0.4 s: %d" % count)
	settings.keep("voice", "threshold", -6)
	check(await speak(5) == 0, "below the threshold")
	settings.keep("voice", "gain", 300)
	await speak(1)
	check(absf(voice.level - linear_to_db(0.9 / sqrt(2))) < 0.3, "the gain counts: %f" % voice.level)
	settings.keep("voice", "gain", 100)
	settings.keep("voice", "threshold", -40)
	await speak(20, 0.0)

	var stops := mic.stops
	settings.keep("voice", "enabled", false)
	var reads := mic.reads
	check(await speak(5) == 0 and mic.stops == stops + 1 and not mic.on and mic.reads == reads, "turning it off closes the microphone at once")
	mic.queue.clear()
	settings.keep("voice", "enabled", true)
	await frames(3)
	session.players.erase(2)
	await frames(3)
	check(not mic.on, "closed again when the last other one has left")
	settings.open()
	settings._voice_page.show()
	await frames(3)
	check(mic.on, "open for the meter on the settings page")
	settings.hide()
	await frames(3)
	check(not mic.on, "and closed with it")
	settings._voice_page.hide()
	session.leave()


func saved() -> void:
	settings.open()
	var tab: Button = settings.find_child("Voicechat", true, false)
	tab.button_pressed = true
	tab.pressed.emit()
	await frames(2)
	var page = settings._voice_page
	check(page.visible and settings.voice_shown(), "the tab shows the page")
	page.enabled.button_pressed = false
	page.enabled.button_pressed = true
	page.mode.select(1)
	page.mode.item_selected.emit(1)
	page.volume.value = 150
	page.gain.value = 180
	page.threshold.value = -33
	var there := ConfigFile.new()
	check(there.load(FILE) == OK, "written")
	for one: Array in [["enabled", true], ["mode", 1], ["volume", 150], ["gain", 180], ["threshold", -33]]:
		check(there.get_value("voice", one[0]) == one[1], "saved %s: %s" % [one[0], there.get_value("voice", one[0])])
	settings._config = ConfigFile.new()
	settings._config.load(FILE)
	voice.mode = 0
	voice.gain = 1.0
	voice.threshold = -40
	voice.apply()
	var bus := AudioServer.get_bus_index("Voice")
	check(voice.mode == 1 and is_equal_approx(voice.gain, 1.8) and voice.threshold == -33 and is_equal_approx(AudioServer.get_bus_volume_linear(bus), 1.5), "restored and applied")

	settings.keep("voice", "input", "A microphone that was unplugged")
	settings.keep("voice", "output", "Headphones that are gone")
	page.refresh()
	check(voice._device == "Default" and AudioServer.output_device == "Default", "a device that is gone: the default")
	check(page.input.get_item_text(page.input.selected).contains("not connected") and page.output.get_item_metadata(page.output.selected) == "Headphones that are gone", "and shown as such")
	check(settings.value("voice", "input", "") == "A microphone that was unplugged", "but kept for when it is back")
	check(voice.pick_device("B", PackedStringArray(["Default", "B"])) == "B", "one that is there is taken")
	page.input.item_selected.emit(0)
	check(settings.value("voice", "input", "") == "Default", "chosen and saved")
	settings.keep("voice", "output", "Default")

	if out:
		session.host()
		session.players[2] = {"name": "Other", "team": 1, "here": false}
		settings.keep("voice", "volume", 100)
		settings.keep("voice", "gain", 100)
		settings.keep("voice", "threshold", -40)
		page.refresh()
		root.size = Vector2i(1920, 1080)
		for i in 20:
			mic.queue.append_array(tone(1, 0.12))
			await frames(1)
		mic.queue.append_array(tone(3, 0.12))
		await frames(2)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(out.path_join("settings_voice.png"))
		settings.find_child("Controlsandvideo", true, false).button_pressed = true
		settings.find_child("Controlsandvideo", true, false).pressed.emit()
		await frames(3)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(out.path_join("settings_controls.png"))
		session.leave()
	settings.hide()
	settings.keep("voice", "mode", 0)
	settings.keep("voice", "volume", 100)
	settings.keep("voice", "gain", 100)


## The key to talk, bound on the voice page.
func rebinding() -> void:
	settings.open()
	var tab: Button = settings.find_child("Voicechat", true, false)
	tab.button_pressed = true
	tab.pressed.emit()
	var page = settings._voice_page
	check(page._key.text == "K", "shown: " + page._key.text)
	page._key.pressed.emit()
	check(page._key.text.begins_with("Press"), "waits")
	press(true, KEY_J)
	press(false, KEY_J)
	check(settings.bindings[KEY_K] == KEY_J and page._key.text == "J", "bound on the voice page: " + page._key.text)
	var there := ConfigFile.new()
	there.load(FILE)
	check(there.get_value("keys", str(KEY_K)) == KEY_J, "and saved")
	page._key.pressed.emit()
	press(true, KEY_R)
	press(false, KEY_R)
	check(settings.bindings[KEY_K] == KEY_R and settings.bindings[KEY_R] == KEY_J and page._note.text == "Reload is on J now.", "a taken key swaps, and says so: " + page._note.text)
	page._key.pressed.emit()
	press(true, KEY_ESCAPE)
	press(false, KEY_ESCAPE)
	check(settings.visible and settings.bindings[KEY_K] == KEY_R and page._key.text == "R", "Esc cancels")
	await frames(1)

	for action: int in settings.ACTIONS:
		settings.bindings[action] = action
	settings._refresh()
	settings.hide()


func routing() -> void:
	var v = load("res://scripts/voice.gd")
	var at := func(playing: bool, dead: bool, x: float) -> Dictionary: return {"round": playing, "dead": dead, "at": Vector3(x, 0, 0)}
	check(v.hears(at.call(false, false, 0), at.call(false, false, 900)), "in the lobby everybody hears everybody")
	check(not v.hears(at.call(true, false, 0), at.call(false, false, 0)) and not v.hears(at.call(false, false, 0), at.call(true, false, 0)), "those waiting are apart from the round")
	check(v.hears(at.call(true, false, 0), at.call(true, false, 24)) and not v.hears(at.call(true, false, 0), at.call(true, false, 40)), "in a round by distance")
	check(not v.hears(at.call(true, true, 0), at.call(true, false, 1)), "the living don't hear the dead")
	check(v.hears(at.call(true, true, 0), at.call(true, true, 900)), "the dead hear the dead anywhere")
	check(v.hears(at.call(true, false, 0), at.call(true, true, 10)) and not v.hears(at.call(true, false, 0), at.call(true, true, 40)), "the dead hear the living near them")
	check(v.loudness(1) == 1.0 and v.loudness(5) > v.loudness(10) and v.loudness(10) > v.loudness(20) and v.loudness(25) == 0.0 and v.loudness(60) == 0.0, "fades to nothing at 25 m")

	# the host works out where everybody is, with players 1 and 2 against 3 and 4, and 5 waiting
	var game := Game.new()
	game.teams = {1: 0, 2: 0, 3: 1, 4: 1}
	game.heads = {1: Vector3.ZERO, 2: Vector3(10, 0, 0), 3: Vector3(100, 0, 0), 4: Vector3(105, 0, 0)}
	root.add_child(game)
	session.round = {"serial": 1, "teams": game.teams}
	session.match_node = game
	var hear := func(from: int, to: int) -> bool: return v.hears(voice._about(from, false), voice._about(to, true))
	check(hear.call(2, 1) and not hear.call(2, 3) and hear.call(3, 4) and not hear.call(5, 1) and not hear.call(1, 5), "by distance, both teams")
	game.heads[3] = Vector3(12, 0, 0)
	check(hear.call(3, 2), "enemies near hear each other")
	game.dead = {1: true, 3: true}
	check(not hear.call(1, 2) and hear.call(1, 3) and hear.call(3, 1), "dead to dead only")
	game.heads[1] = Vector3(-100, 0, 0)
	check(not hear.call(2, 1), "far from one's own body")
	voice._watch = {1: 2}
	check(hear.call(2, 1), "near whom the dead watch")
	voice._watch = {1: 4} # claims to watch an enemy
	game.heads[4] = Vector3(-200, 0, 0)
	game.heads[2] = Vector3(-200, 0, 0)
	check(not hear.call(2, 1), "nobody listens by watching the enemy")
	voice._watch.clear()
	# what is heard here
	game.me = 1
	check(voice.way(2) == voice.PLACED and voice.way(3) == voice.FLAT and voice.way(5) == voice.SILENT, "dead: living from their place, dead in the ears")
	game.me = 2
	game.dead = {3: true}
	check(voice.way(1) == voice.PLACED and voice.way(3) == voice.SILENT, "alive: no dead")
	session.round = {}
	session.match_node = null
	check(voice.way(3) == voice.FLAT, "lobby: in the ears")
	game.free()


func bad_packets() -> void:
	session.players = {1: {"name": "me", "team": 0}, 2: {"name": "B", "team": 1}, 3: {"name": "C", "team": 1, "here": false}}
	voice._allow.clear()
	var good := packet()
	check(voice._accept(2, 1, good), "a good one")
	check(not voice._accept(9, 1, good), "from nobody")
	check(not voice._accept(3, 1, good), "from one not in yet")
	check(not voice._accept(2, -1, good), "with a bad number")
	var big := good.duplicate()
	big.resize(60000)
	check(not voice._accept(2, 2, big) and not voice._accept(2, 2, PackedByteArray()) and not voice._accept(2, 2, good.slice(0, 100)), "of a wrong size")
	var taken := 0
	for i in 500:
		taken += int(voice._accept(2, 10 + i, good))
	check(taken >= 13 and taken <= 17, "a flood is cut off: %d" % taken)
	voice._heard(9, 1, good) # lobby: way() is FLAT, but who is this
	session.players = {}
	voice._forget_gone()
	check(voice.speakers.is_empty() and voice._allow.is_empty(), "forgotten with their players")


func open() -> Node:
	session.players = {1: {"name": "P1", "team": 1}, 2: {"name": "P2", "team": 0}}
	session.round = {}
	session.score = [0, 0]
	session.begin_round(false)
	session.round.dice = 782
	var scene: Node = load(session.MAPS[0]).instantiate()
	scene.get_node("Player").use_keyboard = false
	var game = scene.get_node("Match")
	game.times = [30.0, 30.0, 600.0]
	root.add_child(scene)
	game._on_asked(2, [], &"loaded")
	while scene.has_node("WarmUp"):
		await process_frame
	await steps(12)
	scene.player.set_physics_process(false)
	return scene


## Hands the speaker of player 2 sound for a while.
func heard_for(count: int, from: int) -> void:
	for i in count:
		voice._heard(2, from + i, packet())
		await create_timer(0.04).timeout


func in_the_house() -> void:
	var scene := await open()
	var game = scene.get_node("Match")
	var sounds = scene.get_node("Sounds")
	var player = scene.player
	var body: Node3D = game.bodies[2]
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 2.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Voice"), capture)

	# somewhere near where a wall is in between and somewhere where none is
	var eye: Vector3 = player.camera.global_position
	var clear := Vector3.INF
	var walled := Vector3.INF
	for far: float in [4.0, 6.0, 8.0]:
		for i in 24:
			var spot := eye + Vector3(cos(i * TAU / 24), 0, sin(i * TAU / 24)) * far
			var open_way: float = sounds.openness(eye, spot)
			if open_way > 0.95 and clear == Vector3.INF:
				clear = spot
			if open_way < 0.2 and walled == Vector3.INF:
				walled = spot
	check(clear != Vector3.INF and walled != Vector3.INF, "found a clear and a walled spot")
	var lower: Vector3 = Vector3.UP * (player.STAND_HEIGHT - 0.15)
	body.global_position = clear - lower
	await heard_for(12, 0)
	var one = voice.speakers[2]
	check(one.placed and one.frames_played > 5 and 2 in voice.speaking(), "heard, from a place")
	check(one.near.playing and one.near.global_position.distance_to(clear) < 0.05 and one.near.global_position.distance_to(body.head()) < 0.01, "at the speaker's head: %s %s" % [one.near.global_position, clear])
	var sound := capture.get_buffer(capture.get_frames_available())
	var loudest := 0.0
	for value in sound:
		loudest = maxf(loudest, absf(value.x) + absf(value.y))
	check(loudest > 0.02, "it reaches the voice bus: %f" % loudest)
	var open_db: float = one.near.volume_db
	check(one.closed < 0.1, "nothing in the way: %f" % one.closed)
	var distance := eye.distance_to(clear)

	body.global_position = walled - lower
	await heard_for(15, 100)
	check(one.closed > 0.7 and one.near.volume_db < open_db - 6 + (distance - eye.distance_to(walled)), "walls muffle: %f, %f dB against %f" % [one.closed, one.near.volume_db, open_db])
	body.global_position = eye + Vector3(40, 0, 0) - lower
	await heard_for(5, 200)
	check(one.near.volume_db < -60, "silent from far: %f" % one.near.volume_db)
	session.players[2].name = "Anton"
	body.global_position = clear - lower
	await heard_for(8, 300)

	# the dead in a round
	game._gone[2] = true
	await heard_for(3, 400)
	check(not voice.speakers.has(2), "the dead are not heard by the living")
	game._gone[1] = true
	await heard_for(5, 500)
	check(voice.speakers.has(2) and not voice.speakers[2].placed and voice.speakers[2].flat.playing, "but by the dead, in their ears")
	scene.queue_free()
	session.match_node = null
	await frames(3)
	session.leave()
	await frames(2)
	check(voice.speakers.is_empty(), "all gone with the game")
	AudioServer.remove_bus_effect(AudioServer.get_bus_index("Voice"), 0)


## The class that holds the real one, only where there is no real one: the dummy driver has no microphone.
func real_microphone_class() -> void:
	if AudioServer.get_driver_name() != "Dummy":
		return
	var real = load("res://scripts/voice.gd").Mic.new()
	var on: bool = real.start("Default")
	var got: PackedVector2Array = real.read()
	real.stop()
	print("Dummy driver capture: started %s, %d frames, rate %d" % [on, got.size(), real.rate()])
	check(got.size() == 0 or on, "reads")
