extends Node
## Match-scoped. Only results travel over Session's reliable, serial-checked channel.
## There is deliberately no admin command in Match.ASKS.

var game: Match
var play
var flags := {}
var tools
var panel
var layers: Vector2i


func _ready() -> void:
	play = get_parent()
	game = play.game
	layers = Vector2i(game.player.collision_layer, game.player.collision_mask)
	tools = preload("res://scripts/admin/destruction.gd").new(play)
	if game.is_host():
		panel = preload("res://scripts/admin/panel.gd").new()
		add_child(panel)
	else:
		game.hears[&"admin_result"] = _receive


func authorized() -> bool:
	return game.is_on() and game.is_host() and game.session.is_host() and game.session.match_node == game


func _receive(sender: int, data: Array) -> void:
	if sender == 1 and not game.is_host() and game.is_on() and game.session.match_node == game:
		_apply(data)


func _publish(data: Array, to := 0) -> void:
	if not authorized():
		return
	if to != game._me:
		game.session.tell(to, &"admin_result", data)
	if to in [0, game._me]:
		_apply(data)


func _apply(data: Array) -> void:
	match data[0]:
		"flags":
			game.rifle.endless_ammo = data[1].has("Ammo")
			game.player.free_flight = data[1].has("Flight")
			if game.player.free_flight:
				game.player._vault = {}
		"pack":
			game._clear_medkit()
			play.charge_hands.drop()
			game.pack = Gear.Pack.from_data(data[1])
			game._arm()
		"move":
			game.player.global_position = data[1]
			game.player.velocity = Vector3.ZERO
			game.player._vault = {}
		"revive":
			_revive(data[1], data[2])
		"repair":
			tools.repair(data[1])


func _revive(id: int, at: Vector3) -> void:
	if not game.bodies.has(id) or not game.is_dead(id):
		return
	var old: Node = game._unseen if id == game._me else game.bodies[id]
	old.get_parent().remove_child(old)
	old.queue_free()
	game._gone.erase(id)
	game._add_body(id, Transform3D(Basis.IDENTITY, at))
	if id == game._me:
		play.watcher.on = false
		play.round_hud.say("Back in play")
		game.player.set_physics_process(true)
		game.player.collision_layer = layers.x
		game.player.collision_mask = layers.y
		game.player.add_to_group(&"players")
		game._hold_back()
		play._sync_phase(game.phase)


func enabled(id: int, what: String) -> bool:
	return flags.get(id, []).has(what)


func forget(id: int) -> void:
	flags.erase(id)


func cleanup() -> void:
	flags.clear()
	game.timer_frozen = false
	game.player.free_flight = false
	game.rifle.endless_ammo = false
	game.hears.erase(&"admin_result")
	if panel:
		panel.close_panel()
		panel.debug.reset()


func run(action: String, id := 0, item := "") -> String:
	if not authorized():
		return "Host only"
	var session := game.session
	if action == "Disable":
		for who: int in flags:
			_publish(["flags", []], who)
		flags.clear()
		game.timer_frozen = false
		game._repeat = 0
		panel.debug.reset()
		return "All cheats and overlays off"
	if action in ["Restart", "Reset map", "Break-in", "Hallway", "Start"]:
		var index := ["Break-in", "Hallway"].find(action)
		var practice: bool = session.round.practice
		if action == "Start" and game.phase == MatchRules.WAITING:
			return "Waiting for everyone to load"
		if action == "Start" and game.phase == MatchRules.COUNTDOWN:
			game._rules.adjust_time(-game._rules.time_left())
			return "Starting preparation"
		var teams := {}
		for person: Dictionary in session.players.values():
			if person.get("here", true):
				teams[person.team] = true
		if teams.size() < 2 and not practice:
			return "Both teams need players"
		cleanup()
		session.begin_round(practice, false, action != "Start", index)
		return "Loading"
	if action == "Reset score":
		session.score = [0, 0]
		game._repeat = 0
		return "Score cleared"
	if game.phase in [MatchRules.OVER, MatchRules.WAITING]:
		return "Wait for an active round"
	match action:
		"Skip": game._rules.skip_prep()
		"Freeze": game.timer_frozen = not game.timer_frozen
		"+30": game._rules.adjust_time(30)
		"-30": game._rules.adjust_time(-30)
		"Attackers", "Defenders": game._rules.force_win(int(action == "Defenders"))
		"Destroy", "Breach", "Restore":
			return tools.execute(action, self)
		_:
			if not game.bodies.has(id) or not session.players.has(id):
				return "Select a connected player"
			return _player(action, id, item)
	game._repeat = 0
	return action + "  /  round updated"


func _player(action: String, id: int, item: String) -> String:
	var s := game.session
	if action == "Switch":
		s._set_team(id, 1 - s.players[id].team)
		return "Next round  /  " + ["Attackers", "Defenders"][s.players[id].team]
	if game.is_dead(id) and action not in ["Revive", "Respawn"]:
		return "Revive this player first"
	match action:
		"God", "Flight", "Ammo":
			var active: Array = flags.get(id, [])
			if action in active:
				active.erase(action)
			else:
				active.append(action)
			if active:
				flags[id] = active
			else:
				flags.erase(id)
			_publish(["flags", active], id)
			if action == "Ammo" and action in active:
				_inventory(id, "Load", "")
		"Heal":
			game._vitals[id].heal(100)
			game._tell_health(id)
		"Revive", "Respawn":
			var at: Vector3 = game._places[id] if action == "Respawn" else game._place_of(id)
			if game.is_dead(id):
				game._rules.revive(id)
				s._damaged_by[id] = {}
				game._vitals[id] = Vitals.new()
				_publish(["revive", id, at])
			if action == "Respawn":
				var role: String = game._roles().get(id, "")
				var pack := Gear.Pack.of_role(role) if role else Gear.Pack.new()
				game._packs[id] = pack
				game._vitals[id] = Vitals.new()
				Match._wear(game._vitals[id], pack)
				game._healing.erase(id)
				_publish(["pack", pack.to_data()], id)
				s._damaged_by[id] = {}
			game._vitals[id].heal(100)
			_move(id, at)
			game._tell_health(id)
		"Go", "Bring":
			if game.is_dead() or id == game._me:
				return "Select another living player while alive"
			if action == "Go":
				_move(game._me, game._place_of(id) + Vector3.RIGHT)
			else:
				_move(id, game.player.global_position + Vector3.RIGHT)
		"Give", "Clear", "Refill":
			return _inventory(id, action, item)
		_:
			return "Unknown command"
	return action + "  /  " + game.name_of(id)


func _move(id: int, at: Vector3) -> void:
	if game._states.has(id):
		var pose: PackedFloat32Array = game._states[id]
		pose[1] = at.x
		pose[2] = at.y
		pose[3] = at.z
		game._states[id] = pose
	_publish(["move", at], id)


func _inventory(id: int, action: String, item: String) -> String:
	var pack: Gear.Pack = game._packs[id]
	var health: Vitals = game._vitals[id]
	match action:
		"Clear":
			pack = Gear.Pack.new()
			game._packs[id] = pack
			health.helmet = 0
			health.wear_vest(0)
		"Give":
			if not Gear.ITEMS.has(item):
				return "Choose an item"
			if not pack.take(item):
				return pack.why_not(item) if pack.why_not(item) else "Already equipped or no room"
			if item == "helmet":
				health.wear_helmet()
			if item.begins_with("vest_"):
				health.wear_vest(pack.vest)
		"Refill", "Load":
			for gun: String in pack.guns:
				pack.rounds[gun] = Gear.magazine_of(gun)
			if action == "Refill":
				for gun: String in pack.magazines:
					pack.magazines[gun].fill(Gear.magazine_of(gun))
				while pack.guns and pack.count_magazines() < pack.room():
					pack.take("ammo_" + pack.guns[pack.count_magazines() % pack.guns.size()])
				for kind: String in pack.items:
					pack.items[kind] = maxi(pack.items[kind], 3)
				Match._wear(health, pack)
	game._healing.erase(id)
	_publish(["pack", pack.to_data()], id)
	game._tell_health(id)
	return (Gear.title_of(item) if action == "Give" else action) + "  /  " + game.name_of(id)
