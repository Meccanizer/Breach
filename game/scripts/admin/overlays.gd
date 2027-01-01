extends Control

const OPTIONS := ["Frame timing", "Network", "Movement", "Hitboxes", "Bullet paths", "Penetration", "Damage log", "Registration log", "Audio occlusion", "Surface health", "Panel collision"]
const HEARD := 32 ## places marked at once
var options := {}
var checks := []
var admin
var game: Match
var camera: Camera3D
var lines := []
var heard := {} ## the newest mark of each place a sound comes from: [until, at, label, color]
var shots := {}
var log_lines := []
var timing := 0.0
var surface := {}
var sample := 0.0
var was_active := false


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	admin = get_parent().admin
	game = admin.game
	camera = game.player.camera
	game.world.bullet_fired.connect(func(id: int, at: Vector3, _way: Vector3) -> void:
		if options.has("Bullet paths"):
			shots[id] = at)
	game.world.bullet_ended.connect(func(id: int, at: Vector3) -> void:
		_trace(id, at)
		shots.erase(id))
	game.world.bullet_contact.connect(func(id: int, at: Vector3, stopped: bool) -> void:
		_trace(id, at)
		if options.has("Penetration"):
			_mark("Penetration", at, "STOP" if stopped else "PASS", HudLook.RED if stopped else Color.GREEN))
	game.world.body_hit.connect(func(id: int, zone: int, _gun: int, damage: float, _at: Vector3, _way: Vector3, by: int, far: float, shot: int) -> void:
		_record("Registration log", "#%d  %s > %s   zone %d   %.1fm   raw %.1f" % [shot, game.name_of(by), game.name_of(id), zone, far, damage]))
	game.was_hurt.connect(func(id: int, lost: float, zone: int, _at: Vector3, _way: Vector3) -> void:
		_record("Damage log", "%s   zone %d   -%.1f HP" % [game.name_of(id), zone, lost]))


func toggle(on: bool, option: String) -> void:
	if on:
		options[option] = true
	else:
		options.erase(option)
		if option == "Bullet paths":
			shots.clear()
	if option == "Audio occlusion":
		heard.clear()
		var sampled: Signal = admin.play.get_node("Sounds").spatial_sample
		if on != sampled.is_connected(_hear): # so that nothing is told while nobody looks
			if on:
				sampled.connect(_hear)
			else:
				sampled.disconnect(_hear)


func reset() -> void:
	for check in checks:
		check.button_pressed = false
	lines.clear()
	log_lines.clear()
	shots.clear()
	heard.clear()


func _record(kind: String, message: String) -> void:
	if options.has(kind):
		log_lines.append([kind, message])
		if log_lines.size() > 10:
			log_lines.pop_front()


func _mark(kind: String, at: Vector3, label: String, color: Color, life := 2500) -> void:
	lines.append([Time.get_ticks_msec() + life, kind, at, label, color])
	if lines.size() > 512:
		lines.pop_front()


## Each sound is told again and again, and one label per place is enough.
func _hear(at: Vector3, closed: float) -> void:
	var place := Vector3i((at * 4.0).round())
	if heard.size() < HEARD or heard.has(place):
		heard[place] = [Time.get_ticks_msec() + 250, at, "OCC %.0f%%" % (closed * 100), Color.GREEN.lerp(HudLook.RED, closed)]


func _trace(id: int, at: Vector3) -> void:
	if shots.has(id):
		lines.append([Time.get_ticks_msec() + 2500, "Bullet paths", shots[id], at, Color.YELLOW])
		shots[id] = at
		if lines.size() > 512:
			lines.pop_front()


func _physics_process(delta: float) -> void:
	sample -= delta
	if sample <= 0 and (options.has("Surface health") or options.has("Panel collision")):
		sample = 0.1
		surface = admin.tools.aim(true)
	if shots:
		var ids := game.world.bullet_ids()
		var points := game.world.bullet_positions()
		for i in ids.size():
			_trace(ids[i], points[i])


func _process(delta: float) -> void:
	timing = delta * 1000
	if lines:
		var now := Time.get_ticks_msec()
		lines = lines.filter(func(one: Array) -> bool: return one[0] > now)
	for place: Vector3i in heard.keys():
		if heard[place][0] <= Time.get_ticks_msec():
			heard.erase(place)
	if options or admin.flags or game.timer_frozen or was_active:
		was_active = not options.is_empty() or not admin.flags.is_empty() or game.timer_frozen
		queue_redraw()


func _draw() -> void:
	var rows := []
	if game.timer_frozen:
		rows.append("TIMER FROZEN")
	for id: int in admin.flags:
		if admin.flags[id]:
			rows.append("CHEATS   /   %s   %s" % [game.name_of(id), " + ".join(admin.flags[id])])
	if options.has("Frame timing"):
		rows.append("%d FPS    %.2f ms" % [Engine.get_frames_per_second(), timing])
	if options.has("Network"):
		rows.append("HOST   %s   %d players" % [multiplayer.multiplayer_peer.get_class(), game.session.players.size()])
		if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
			for id in multiplayer.get_peers():
				var peer: ENetPacketPeer = multiplayer.multiplayer_peer.get_peer(id)
				if peer:
					rows.append("%s   %d ms RTT" % [game.name_of(id), peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)])
	if options.has("Movement"):
		rows.append("%s    %.2f m/s" % [game.player.global_position.snapped(Vector3.ONE * 0.01), game.player.velocity.length()])
	if options.has("Surface health") and (surface.has("missing") or is_instance_valid(surface.get("collider"))):
		rows.append(admin.tools.describe(surface))
	if options.has("Panel collision") and is_instance_valid(surface.get("collider")) and surface.collider is BreakablePanel:
		_tiles(surface.collider)
	if options.has("Hitboxes"):
		for id: int in game.bodies:
			if id != game._me and not game.is_dead(id):
				_capsules(game.bodies[id].hit_parts())
	for line: Array in lines:
		if not options.has(line[1]):
			continue
		if line[3] is Vector3:
			_segment(line[2], line[3], line[4])
		elif not camera.is_position_behind(line[2]):
			var point := camera.unproject_position(line[2])
			draw_circle(point, 4, line[4])
			draw_string(HudLook.font(), point + Vector2(6,0), line[3], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, line[4])
	for one: Array in heard.values():
		if not camera.is_position_behind(one[1]):
			var point := camera.unproject_position(one[1])
			draw_line(size * 0.5, point, one[3], 1.5)
			draw_circle(point, 4, one[3])
			draw_string(HudLook.font(), point + Vector2(6,0), one[2], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, one[3])
	for entry: Array in log_lines:
		if options.has(entry[0]):
			rows.append(entry[1])
	var y := 90
	for row: String in rows:
		draw_rect(Rect2(12, y - 18, HudLook.font().get_string_size(row).x + 20, 22), Color(HudLook.DARK, 0.9))
		HudLook.write(self, Vector2(20, y), row, 16, HudLook.BRASS)
		y += 23


func _segment(a: Vector3, b: Vector3, color: Color, width := 2.0) -> void:
	if not camera.is_position_behind(a) and not camera.is_position_behind(b):
		draw_line(camera.unproject_position(a), camera.unproject_position(b), color, width)


func _capsules(parts: PackedFloat32Array) -> void:
	for i in range(0, parts.size(), 8):
		var a := Vector3(parts[i], parts[i+1], parts[i+2])
		var b := Vector3(parts[i+3], parts[i+4], parts[i+5])
		if camera.is_position_behind(a) or camera.is_position_behind(b):
			continue
		var radius := camera.unproject_position(a).distance_to(camera.unproject_position(a + camera.global_basis.x * parts[i+6]))
		var color := Color(1.0, 0.55, 0.1, 0.42)
		_segment(a, b, color, radius * 2)
		for point in [a,b]:
			draw_circle(camera.unproject_position(point), radius, color)


func _tiles(panel: BreakablePanel) -> void:
	var tiles := game.world.solid_tiles(panel)
	for i in range(0, tiles.size(), 4):
		var at := Vector3(tiles[i], tiles[i+1], 0)
		var x := Vector3.RIGHT * tiles[i+2]
		var y := Vector3.UP * tiles[i+3]
		var points := [at, at+x, at+x+y, at+y]
		for j in 4:
			points[j] = panel.to_global(points[j] * Kit.PIECE[panel.panel_material])
		for j in 4:
			_segment(points[j], points[(j+1)%4], Color.CYAN)
