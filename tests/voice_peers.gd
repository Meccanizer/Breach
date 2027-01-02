extends SceneTree
## Two peers over loopback, each with a made-up microphone: voice in the lobby, then in a round by distance, from the
## speaker's head, and with one of them dead. Start both:
##   python tools/quiet.py 100 godot --audio-driver Dummy --path game --script ../tests/voice_peers.gd -- host <empty directory>
##   python tools/quiet.py 100 godot --audio-driver Dummy --path game --script ../tests/voice_peers.gd -- guest <the same directory>
var session
var voice
var game
var play
var host: bool
var folder: String
var failed := false
var mic := Fake.new()
var capture := AudioEffectCapture.new()


class Fake:
	var queue := PackedVector2Array()

	func start(_what: String) -> bool:
		return true

	func stop() -> void:
		pass

	func read() -> PackedVector2Array:
		var all := queue
		queue = PackedVector2Array()
		return all

	func rate() -> float:
		return 16000.0


func _initialize() -> void:
	create_timer(90.0).timeout.connect(quit.bind(1)) # never hang on an error
	run.call_deferred()


func mark(label: String, data := "ok") -> void:
	var file := FileAccess.open(folder.path_join(label), FileAccess.WRITE)
	file.store_string(data)
	file.close()


func wait_for(label: String) -> String:
	var path := folder.path_join(label)
	while not FileAccess.file_exists(path) or FileAccess.get_file_as_string(path).is_empty():
		await process_frame
	return FileAccess.get_file_as_string(path)


func sync(label: String) -> void:
	mark(("host" if host else "guest") + label)
	await wait_for(("guest" if host else "host") + label)


func steps(count: int) -> void:
	for i in count:
		await physics_frame


func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(("host " if host else "guest ") + label)
		failed = true


## Talks for so many frames of 40 ms, at the pace of a real microphone.
func talk(count: int) -> void:
	var from := Time.get_ticks_usec()
	var said := 0
	while said < count:
		await process_frame
		while said < count and Time.get_ticks_usec() - from >= said * 40000:
			for i in 640:
				var value := sin(TAU * 440.0 * (said * 640 + i) / 16000.0) * 0.3
				mic.queue.append(Vector2(value, value))
			said += 1


func heard(who: int) -> int:
	return voice.speakers[who].frames_played if voice.speakers.has(who) else 0


## How many frames of the other one arrive while they talk for a second. One talks, then both agree.
func exchange(label: String, speaker_is_host: bool) -> int:
	await sync(label + "-ready")
	var other: int = session.multiplayer.get_peers()[0]
	var before := heard(other)
	capture.clear_buffer()
	if host == speaker_is_host:
		await talk(25)
		await create_timer(0.5).timeout
		mark(label + "-said")
	else:
		await wait_for(label + "-said")
	await sync(label + "-done")
	return heard(other) - before


func loudest() -> float:
	var most := 0.0
	for value in capture.get_buffer(capture.get_frames_available()):
		most = maxf(most, absf(value.x) + absf(value.y)) # to one side, one ear gets hardly any
	return most


func run() -> void:
	var args := OS.get_cmdline_user_args()
	host = args[0] == "host"
	folder = args[1]
	session = root.get_node("Session")
	voice = root.get_node("VoiceChat")
	var settings := root.get_node("Settings")
	settings.file = folder.path_join(args[0] + ".cfg")
	settings._config = ConfigFile.new()
	voice.mic = mic
	settings.keep("voice", "mode", voice.ACTIVATED)
	capture.buffer_length = 5.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index("Voice"), capture)
	session.only_here = true
	session.changes_scene = false
	session.my_name = "Hanna" if host else "Gustav"
	if host:
		session.first_port = 28000 + OS.get_process_id() % 4000
		check(session.host(), "host")
		var invite := JoinCode.read(session.code)
		mark("code", JoinCode.make("127.0.0.1", "", invite.port, invite.secret))
		while session.players.size() < 2 or session.players.values().any(func(p): return p.has("here")):
			await process_frame
	else:
		check(session.join(await wait_for("code")), "join")
		while session.players.size() < 2:
			await process_frame
	await sync("met")
	var other: int = session.multiplayer.get_peers()[0]

	# the lobby: right in the ears, both ways, and what it costs
	var wire: ENetConnection = session.multiplayer.multiplayer_peer.host
	await create_timer(0.5).timeout
	wire.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
	await create_timer(1.7).timeout
	var idle := wire.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA) / 1.7
	await sync("measure")
	if not host:
		await talk(50)
		var took := 2.0
		var sent := wire.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA) / took
		print("Upload while speaking: %.1f KB/s (%.0f kbit/s), idle %.2f KB/s" % [sent / 1000.0, sent * 8.0 / 1000.0, idle / 1000.0])
		check(sent > 6000 and sent < 11000, "upload: %f" % sent)
		await create_timer(0.5).timeout
		mark("measured")
	else:
		await wait_for("measured")
		check(heard(other) >= 45, "the guest's 50 frames arrived: %d" % heard(other))
		check(voice.speakers.has(other) and not voice.speakers[other].placed, "in the lobby without a place")
		var peak := loudest()
		check(peak > 0.1, "and reach the speakers: %f" % peak)
	var count := await exchange("lobby", true)
	if not host:
		check(count >= 22, "the host is heard: %d of 25" % count)
		check(loudest() > 0.1, "aloud")
		# what is no packet is thrown away
		var before := heard(other)
		voice._say.rpc_id(1, 5, PackedByteArray([1, 2, 3]))
		var big := PackedByteArray()
		big.resize(20000)
		voice._say.rpc_id(1, 6, big)
		await create_timer(0.4).timeout
		mark("junk")
	else:
		var before := heard(other)
		await wait_for("junk")
		check(heard(other) == before, "junk is not played")

	# a round: the teams change sides, so the guest attacks
	await sync("round")
	if host:
		session.begin_round(false, true)
	else:
		while not session.round:
			await process_frame
	play = load("res://scenes/play.tscn").instantiate()
	game = play.get_node("Match")
	game.times = [1.5, 30.0, 90.0]
	play.get_node("Player").use_keyboard = false
	root.add_child(play)
	root.size = Vector2i(1280, 720)
	var me: int = session.me()
	var guest := other if host else me
	while game.phase < MatchRules.LOOTING:
		await physics_frame
	play.player.set_physics_process(false)
	var spot: Vector3 = play.player.global_position
	if host:
		mark("spot", var_to_str(spot))
	else:
		spot = str_to_var(await wait_for("spot"))
		play.player.global_position = spot + Vector3(60, 0, 0)
	await sync("far")
	await steps(30)
	count = await exchange("far", false)
	if host:
		check(count == 0, "60 m away the host sends and plays nothing of it: %d" % count)
	else:
		play.player.global_position = spot + Vector3(1.5, 0, 0)
	await sync("near")
	await steps(60)
	count = await exchange("near", false)
	if host:
		check(count >= 22, "beside one another: %d" % count)
		var one = voice.speakers[guest]
		var head: Vector3 = game.bodies[guest].head()
		check(one.placed and one.near.playing, "from a place")
		check(one.near.global_position.distance_to(head) < 0.05, "at the head of the speaker's body: %s %s" % [one.near.global_position, head])
		check(head.distance_to(spot + Vector3(1.5, play.player.STAND_HEIGHT - 0.15, 0)) < 0.4, "which stands where they went: %s" % head)
		check(loudest() > 0.05, "aloud")
	count = await exchange("near-back", true)
	if not host:
		check(count >= 22 and voice.speakers[other].placed, "and the host from their place: %d" % count)
		check(voice.speakers[other].near.global_position.distance_to(game.bodies[other].head()) < 0.05, "at their head")
		if args.size() > 2:
			await sync("picture")
			await talk(12)
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(args[2].path_join("hud.png"))
			mark("pictured")
		else:
			await sync("picture")
			mark("pictured")
	else:
		await sync("picture")
		await talk(40)
		await wait_for("pictured")

	# the guest dies: the host no longer hears them, they still hear the host near their body
	if host:
		game._lead(40.0)
	while game.phase != MatchRules.FIGHT:
		await physics_frame
	await sync("fight")
	if host:
		await steps(10)
		game.hurt(guest, 1, 0, 1000.0, game.bodies[guest].head(), Vector3.LEFT, me)
	while not game.is_dead(guest):
		await physics_frame
	await steps(30)
	count = await exchange("dead", false)
	if host:
		check(count == 0, "the living don't hear the dead: %d" % count)
	count = await exchange("dead-hears", true)
	if not host:
		check(count >= 22 and voice.speakers[other].placed, "the dead hear the living near them: %d" % count)

	print(args[0], " voice peers ", "failed" if failed else "passed")
	await sync("done")
	await steps(10 if host else 2)
	session.leave()
	play.queue_free()
	await steps(3)
	quit(int(failed))
