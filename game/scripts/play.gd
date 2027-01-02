extends Node3D
## The playable map: connects the player's gun to the world.

const THROW := 9.5 ## m/s
const HEALING := 0.45 ## and while using a medkit
const LEDGE_KEY := Vector3(-0.42, 0.12, 0) ## where the key to climb shows, from the middle of the edge: clear of the gun
const BESIDE_DRAWER := 0.03 ## meters: loot this far beside where one looks no longer comes before a shut drawer right there
const REMIND := 2.0 ## seconds the key to set a thing down shows after picking it up

var _opening := false
var _door: BreakablePanel ## the hand is on its way to this one
var _prop := {} ## or to this
var _ledge := {} ## what one could climb over from here, see Vault.find
var _next_look := 0 ## fixed steps until looking for one again
var _was_changing := false
var _clicked := false ## the left mouse button, one step ago
var _right_clicked := false
var _release_primary := false ## a treatment press must not carry over to a weapon or charge
var _last_controls := {}

@onready var world: GameWorld = $World
@onready var player: Player = $Player
@onready var rifle: Rifle = $Player/Camera/Rifle
@onready var flash: GunFlash = $Player/Camera/Rifle/Muzzle/GunFlash
@onready var doors: Doors = $Doors
@onready var props: Props = $Props
@onready var carry: Carry = $Carry
@onready var loot: Loot = $Loot
@onready var melee: Melee = $Melee
@onready var charge_hands: ChargeHands = $Player/Camera/ChargeHands
@onready var game: Match = $Match
@onready var watcher: Watcher = $Watcher
@onready var round_hud: RoundHud = $Hud/Round
@onready var inventory: Inventory = $Hud/Inventory
@onready var hint: UseHint = $Hud/UseHint
@onready var ledge_mark := LedgeMark.new()
@onready var barriers := Barriers.new()
@onready var haul := Haul.new()
var combat_stress: Node

@onready var torch: Flashlight = $Player/Camera/Rifle/Torch/Flashlight


func _ready() -> void:
	Settings.hide()
	combat_stress = preload("res://scripts/combat_stress.gd").new()
	combat_stress.name = "CombatStress"
	combat_stress.world = world
	combat_stress.player = player
	combat_stress.rifle = rifle
	combat_stress.game = game
	add_child(combat_stress)
	rifle.world = world
	rifle.fired.connect(_on_fired)
	rifle.recoiled.connect(func(turn: Vector2) -> void: player.look(deg_to_rad(turn.x), deg_to_rad(turn.y)))
	rifle.model.case_out.connect(func(at: Transform3D) -> void: $Cases.eject(at, player.velocity, rifle.stats.loose))
	rifle.model.magazine_dropped.connect(_on_magazine_dropped)
	if rifle.model.has_signal("door_pushed"):
		rifle.model.connect("door_pushed", _on_door_pushed)
	torch.hide()
	charge_hands.game = game
	charge_hands.wall_ahead = _wall_ahead
	charge_hands.told.connect($Hud.notice)
	charge_hands.picked.connect(func(_item: String) -> void: $Sounds.at("bump_cloth", player.camera.global_position, 0.6))
	charge_hands.placed.connect(func(_item: String) -> void: $Sounds.at("bump_plastic", player.camera.global_position + player.aim_dir(), 0.8))
	charge_hands.thrown.connect(throw_grenade)
	charge_hands.detonated.connect(func(_item: String) -> void: $Sounds.at("smoke_pin", player.camera.global_position))
	haul.world = world
	haul.props = props
	haul.player = player
	haul.game = game
	add_child(haul)
	game.share(props, carry, haul)
	if not game.is_on():
		game.practice_pack()
		if world.has_meta("room_corners"):
			loot.fill(randi(), [])
		game.told.connect($Hud.notice)
	player.pushes_glass.connect(func(pane: BreakablePanel, at: Vector3, way: Vector3) -> void:
		if game.is_on():
			game.push_glass(pane, at, way)
		else:
			Match.push_out(world, pane, at, way))
	add_child(ledge_mark)
	barriers.name = "Barriers"
	add_child(barriers)
	barriers.enclose(world)
	game.phase_began.connect(_sync_phase)
	var grenades := HandGrenades.new()
	grenades.name = "HandGrenades"
	grenades.play = self
	game.grenades = grenades
	add_child(grenades)
	_sync_phase(game.phase)
	player.vaulted.connect(_on_vaulted)
	player.climbs_through.connect(_on_climbs_through)
	game.someone_struck.connect(func(id: int, _butt: bool, hit: Dictionary) -> void:
		if id == game.session.me() and hit:
			melee.feel())
	game.body_struck.connect($Gore.hit)
	game.body_fell.connect($Gore.fell)
	rifle.shot.connect(func(gun: int, from: Vector3, _way: Vector3, _stray: float, _dice: int) -> void: $Gore.note_shot(gun, from))
	game.someone_shot.connect(func(_id: int, gun: int, from: Vector3) -> void: $Gore.note_shot(gun, from))
	game.someone_died.connect(func(id: int, _by: int) -> void:
		if id == game.session.me():
			_die())
	if game.is_on():
		var tags := preload("res://scripts/player_tags.gd").new()
		tags.game = game
		$Hud.add_child(tags)
		$Hud.move_child(tags, 0)
		game.admin = preload("res://scripts/admin/controller.gd").new()
		add_child(game.admin)
	inventory.game = game
	inventory.rifle = rifle
	inventory.used.connect(_use_carried)
	inventory.laid.connect(_put_down)
	inventory.closed.connect(player.hold_mouse)
	round_hud.button("resume").pressed.connect(func() -> void: _pause(false))
	round_hud.button("settings").pressed.connect(Settings.open)
	if game.is_on() and game.is_host() and game.session.is_online():
		var lobby := round_hud.button("lobby")
		lobby.show()
		lobby.pressed.connect(game.session.to_lobby)
		round_hud.button("leave").text = "End session and leave"
	round_hud.button("leave").pressed.connect(_leave)
	round_hud.button("quit").pressed.connect(func() -> void: get_tree().quit())


func _die() -> void:
	_clear_reach()
	inventory.close()
	carry.drop()
	torch.hide()
	rifle.trigger = false
	rifle.aiming = false
	watcher.start(game, player)
	_sync_phase(game.phase)


## The game goes on behind it: others are playing too.
func _pause(on: bool) -> void:
	if on:
		inventory.close()
	round_hud.show()
	round_hud.pause.visible = on
	round_hud.visible = on or game.is_on()
	if on:
		player.release_mouse()
	else:
		player.hold_mouse()


func _leave() -> void:
	if game.is_on():
		game.session.leave()
	else:
		get_tree().change_scene_to_file("res://scenes/menu.tscn")


func _sync_phase(_phase: int) -> void:
	var keeps_in: bool = game.is_on() and game.phase in [MatchRules.COUNTDOWN, MatchRules.LOOTING] and not watcher.on
	player.scouting = game.is_on() and game.scouting()
	if keeps_in != barriers.is_up:
		barriers.set_up(keeps_in, player)
	if charge_hands.can_detonate():
		$Hud.notice("%s to detonate" % Settings.label_for("Right click"))


## Opt-in peer comparison. Log changes only, without recording individual inputs.
func _trace_controls() -> void:
	var focus := get_viewport().gui_get_focus_owner()
	var state := {
		"peer": game.session.me(), "serial": game.session.round.get("serial", 0), "phase": game.phase,
		"loading": has_node("WarmUp"), "keyboard": player.use_keyboard, "held": player.held,
		"rifle": rifle.held_back, "scouting": player.scouting, "barrier": barriers.is_up,
		"dead": game.is_dead(), "spectating": watcher.on, "physics": player.is_physics_processing(),
		"focus": get_window().has_focus(), "ui": str(focus.get_path()) if focus else "",
		"pause": round_hud.pause.visible, "settings": Settings.visible, "inventory": inventory.visible,
		"mouse": Input.mouse_mode
	}
	if state != _last_controls:
		print("Round controls ", state)
		_last_controls = state


func _physics_process(delta: float) -> void:
	if game.is_on() and game.session.trace_controls:
		_trace_controls()
	if _reaching() and not rifle.is_hand_away(): # an intervening gun change interrupted the clip
		_clear_reach()
	player.nod = rifle.model.head_turn
	player.slowed = lerpf(1.0, 0.55, rifle.aim) * carry.slows() * haul.slows() * game.pack.speed_multiplier() * (HEALING if game.healing_left > 0 else 1.0)
	rifle.hauling = haul.is_busy()
	_turn_furniture(delta)
	if charge_hands.is_out() and (_carries() or game.medkit_equipped or watcher.on or player.held or game.is_on() and not game.may_plant()):
		charge_hands.drop()
	rifle.holding = _carries() or game.medkit_equipped or charge_hands.is_out()
	game.hand_item = charge_hands.item if charge_hands.has_charge() or charge_hands.has_grenade() else "detonator" if charge_hands.has_detonator() else ""
	player.hands_full = _carries() or game.medkit_equipped or rifle.is_busy()
	player.steady = rifle.aim
	player.run_speed = rifle.run_speed()
	rifle.resting = player.is_crouched()
	rifle.lying = player.is_prone() and not player.is_changing()
	player.hands_busy = not _carries() and (rifle.trigger or rifle.aiming or rifle.reloading)
	rifle.sprinting = player.is_sprinting()
	rifle.unsteady = player.is_in_air()
	rifle.pace = player.velocity
	_look_for_ledges()
	$Hud.hotbar.in_use = "medkit" if game.medkit_equipped else charge_hands.item
	_show_what_can_be_used()
	if inventory.visible or round_hud.pause.visible or Settings.visible or not player.use_keyboard or not get_window().has_focus() or player.is_vaulting() or player.is_changing():
		charge_hands.aiming_grenade = false
	if player.use_keyboard:
		rifle.aiming = not game.medkit_equipped and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Settings.pressed(-MOUSE_BUTTON_RIGHT)
		var primary := Settings.pressed(-MOUSE_BUTTON_LEFT)
		_release_primary = primary and (game.medkit_equipped or _release_primary)
		var click := primary and not _release_primary and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		rifle.trigger = click and not game.gun_drop_pending(rifle.stats.gun)
		if click and not _clicked:
			if watcher.on:
				watcher.next()
			elif haul.is_busy():
				place_furniture()
			elif charge_hands.is_out():
				place_charge()
			else:
				carry.toss()
		if rifle.aiming and not _right_clicked:
			detonate_charge()
		if _clicked and not click:
			if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and get_window().has_focus() and not inventory.visible and not round_hud.pause.visible:
				charge_hands.release_grenade()
			else:
				charge_hands.aiming_grenade = false
		_clicked = click
		_right_clicked = rifle.aiming
		player.wants_lean = Settings.lean_input(not (watcher.on or _carries()))
	if player.is_changing() != _was_changing: # a hand on the floor, down and up again
		_was_changing = player.is_changing()
		if _was_changing and not game.medkit_equipped and rifle.is_armed() and not rifle.is_busy() and rifle.model.has_method("push_door"):
			rifle.model.call("push_door")
	if player.is_vaulting() or player.is_changing():
		rifle.trigger = false
		rifle.aiming = false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_command(event)


func _unhandled_key_input(event: InputEvent) -> void:
	_command(event)


func _command(event: InputEvent) -> void:
	if Settings.visible or not player.use_keyboard or not event.is_pressed() or event.is_echo():
		return
	if event is InputEventKey and event.physical_keycode == KEY_ESCAPE:
		if inventory.visible:
			inventory.close()
		else:
			_pause(not round_hud.pause.visible)
		return
	var action := KEY_F11 if event is InputEventKey and event.physical_keycode == KEY_F11 else Settings.action_for(event)
	if round_hud.pause.visible or watcher.on and action not in [KEY_TAB, KEY_F11]:
		return
	if action == -MOUSE_BUTTON_MIDDLE:
		if not inventory.visible and not player.held:
			game.ping()
		return
	if action == KEY_F and push_door():
		return
	if haul.is_busy() and action not in [KEY_TAB, KEY_C, KEY_CTRL, KEY_F11]:
		_command_furniture(action)
		return
	if game.medkit_equipped and action in [KEY_R, KEY_T, KEY_F, KEY_V]:
		return
	match action:
		-MOUSE_BUTTON_LEFT:
			if game.medkit_equipped and not inventory.visible:
				_release_primary = true
				game.use_medkit()
		-MOUSE_BUTTON_WHEEL_UP, -MOUSE_BUTTON_WHEEL_DOWN:
			if inventory.visible or carry.is_busy() or charge_hands.is_out() or game.medkit_equipped or rifle.holding or rifle.stowed:
				return
			if player.held or player.is_vaulting() or player.is_changing() or rifle.is_hand_away() or melee.is_striking() or game.is_on() and not game.may_move():
				return
			rifle.cycle(-1 if action == -MOUSE_BUTTON_WHEEL_UP else 1)
		KEY_R:
			if _reaching() or game.reload_drop_pending(rifle.stats.gun):
				return
			carry.drop()
			put_charge_away()
			rifle.reload()
		KEY_TAB: show_inventory(not inventory.visible)
		KEY_F: use()
		KEY_T: take_furniture()
		KEY_V:
			if game.is_on() and not game.may_melee():
				return
			carry.drop()
			charge_hands.drop()
			melee.strike()
		KEY_Z: lie_down(not player.wants_prone)
		KEY_C, KEY_CTRL: player.wants_prone = false
		KEY_5: hold_charge("strip")
		KEY_6: hold_charge("charge")
		KEY_7: hold_charge("smoke")
		KEY_8: hold_charge("frag")
		KEY_9: hold_charge("flash")
		KEY_G: hold_charge("charge" if charge_hands.item == "strip" or not charge_hands.available("strip") else "strip")
		KEY_X: drop_held()
		KEY_H when game.is_on():
			if game.medkit_equipped:
				game.cancel_medkit()
			else:
				_draw_medkit()
		KEY_F11:
			Settings.set_fullscreen(get_window().mode != Window.MODE_FULLSCREEN)
		KEY_1, KEY_2, KEY_3, KEY_4:
			carry.drop()
			put_charge_away()
			_select_gun(action - KEY_1)


func _select_gun(slot: int) -> void:
	if slot < 0 or slot >= rifle.guns.size() or not rifle.guns[slot] or _reaching():
		return
	if rifle.guns[slot] in rifle.barred:
		$Hud.notice("Only your sidearm while you carry the package")
		return
	game.cancel_medkit()
	rifle.switch_to(slot)


func _draw_medkit() -> void:
	if watcher.on or player.held or player.is_vaulting() or player.is_changing() or _carries() or rifle.is_busy() or melee.is_striking():
		return
	if game.equip_medkit():
		inventory.close()
		put_charge_away()
		rifle.trigger = false
		rifle.aiming = false
		rifle.holding = true
		_release_primary = Settings.pressed(-MOUSE_BUTTON_LEFT)


func lie_down(on: bool) -> void:
	if on and (watcher.on or _carries() or player.is_in_air() or player.is_vaulting()):
		return
	player.wants_prone = on
	if on and not player._find_room_to_lie():
		player.wants_prone = false
		$Hud.notice("No room to lie down")


## The mouse is free meanwhile, but one can go on walking.
func show_inventory(on: bool) -> void:
	if not on:
		inventory.close()
	elif not round_hud.pause.visible:
		inventory.open()
		player.release_mouse()


## Inventory selection draws a gun, charge, smoke grenade or kit. Magazines are used directly.
func _use_carried(item: String, rounds: int) -> void:
	if _reaching() or haul.is_busy():
		return
	if item == "medkit":
		_draw_medkit()
		return
	if game.medkit_equipped and not (Gear.is_gun(item) or item in Match.CHARGES or item in Gear.GRENADES):
		return
	carry.drop()
	if Gear.is_gun(item) or Gear.gun_of(item):
		put_charge_away()
	if Gear.is_gun(item):
		_select_gun(rifle.guns.find(Gear.stats_of(item)))
	elif Gear.gun_of(item):
		if rifle.is_armed() and Gear.stats_of(Gear.gun_of(item)) == rifle.stats:
			if not game.reload_drop_pending(rifle.stats.gun):
				rifle.reload(rounds)
		else:
			$Hud.notice("Take the gun for it in hand first")
	else: # these need a place to go to, so one has to look around
		inventory.close()
		if (item in Match.CHARGES or item in Gear.GRENADES) and charge_hands.item != item:
			hold_charge(item)


## Inventory drops are sent at the click, independently of the reach animation.
func _put_down(item: String, rounds: int) -> void:
	if game.lay_down(item, rounds) and charge_hands.item == item and not game.has_item(item):
		put_charge_away()


## Lets go of what is in hand: something carried, a charge or the gun. The gun simply falls, a charge is put down by the hand that has it.
func drop_held() -> void:
	if haul.is_busy() or watcher.on or player.held or player.scouting or game.is_on() and not game.may_move():
		return
	if carry.is_busy():
		carry.drop()
	elif game.medkit_equipped:
		game.cancel_medkit()
	elif game.is_on() and game.packages.carries(game.session.me()) and not charge_hands.is_out():
		game.put_package_down()
	elif rifle.is_busy():
		return
	elif charge_hands.is_out():
		if charge_hands.has_charge() or charge_hands.has_grenade() and game.has_item(charge_hands.item):
			var item: String = charge_hands.item
			put_charge_away()
			game.lay_down(item)
	elif rifle.is_armed():
		game.lay_down(Match.gun_name(rifle.stats.gun))


## An empty one falls and stays on the floor for a while. One with rounds left goes back into its pouch.
func _on_magazine_dropped(at: Transform3D) -> void:
	if not rifle.throws_away:
		return
	props.toss_in(rifle.model.find_child("Magazine", true, false), at, player.velocity + Vector3.DOWN * 0.4, 0.3, "metal")


func _on_fired(_muzzle: Transform3D) -> void:
	flash.fire(rifle.stats.gun, rifle.aim)


## The preview and throw use the same release origin and launch velocity.
func grenade_launch() -> Array:
	var view := player.camera.global_basis
	var eye := player.camera.global_position
	var hand := eye + view * Vector3(0.15, -0.10, -0.35)
	var ray := PhysicsRayQueryParameters3D.create(eye, hand)
	ray.exclude = [player.get_rid()]
	ray.collision_mask &= ~Barriers.LAYER
	var hit := world.get_world_3d().direct_space_state.intersect_ray(ray)
	if hit:
		hand = hit.position + hit.normal * 0.05
	return [hand, (-view.z * THROW + view.y * THROW * 0.28 + player.velocity).limit_length(20.0)]


func throw_grenade() -> void:
	var item := charge_hands.item
	if item not in Gear.GRENADES or haul.is_busy() or game.is_on() and not (game.may_fight() and game.has_item(item)):
		return
	var launch := grenade_launch()
	$Sounds.at("smoke_pin", launch[0])
	if item == "smoke":
		world.throw_smoke(launch[0], launch[1])
		if game.is_on():
			game.threw_smoke(launch[0], launch[1])
	else:
		game.throw_grenade(item, launch[0], launch[1])

## Takes a charge or a smoke grenade in hand: "strip" is the small charge, "charge" the heavy one. The same key puts it away again.
func hold_charge(item: String) -> void:
	if haul.is_busy() or watcher.on or player.held or rifle.reloading or rifle.is_hand_away() or melee.is_striking() or game.is_on() and not game.may_plant():
		return
	carry.drop()
	if charge_hands.hold(item):
		game.cancel_medkit()


func put_charge_away() -> void:
	charge_hands.drop()


## Sticks the charge in hand to the wall ahead, or throws the smoke grenade.
func place_charge() -> void:
	charge_hands.place()


## Sets off those that are up, of the kind in hand.
func detonate_charge() -> void:
	charge_hands.detonate()


func _wall_ahead() -> Dictionary:
	return game.charge_surface(player.camera.global_position, player.aim_dir())


## What lies in reach and may be taken by this player. Only defenders search.
func _loot_in_reach(eye: Vector3, ahead: Vector3) -> Dictionary:
	if game.is_on() and not game.may_move():
		return {}
	var found := loot.in_reach(eye, ahead, game.may_take)
	if found and found.item in game.pack.guns:
		found.text = Loot.text_for(game.pack.pickup(found.item), loot.rounds_of(found.number))
	return found


## A door right ahead comes before a drawer beside it.
func _prop_in_reach(eye: Vector3, ahead: Vector3) -> Dictionary:
	var prop := props.in_reach(eye, ahead)
	return {} if prop.get("aside", false) and doors.is_faced(eye, ahead) else prop


## The one thing the key would work on for somebody with these eyes: {package}, {item}, {loose}, {prop} or {door}, or nothing.
func _meant(eye: Vector3, ahead: Vector3) -> Dictionary:
	var package: Dictionary = game.packages.in_reach(eye, ahead) if game.is_on() else {}
	if package:
		return {"package": package}
	var item := _loot_in_reach(eye, ahead)
	var prop := _prop_in_reach(eye, ahead)
	if item and not (item.off > BESIDE_DRAWER and prop.get("direct", false) and not prop.on):
		return {"item": item}
	var loose := carry.in_reach(eye, ahead, prop)
	if loose:
		return {"loose": loose}
	if prop:
		return {"prop": prop}
	var door := doors.in_reach(eye, ahead)
	return {"door": door} if door else {}


func _carries() -> bool:
	return carry.is_busy() or haul.is_busy()


func _hands_taken() -> bool:
	return _carries() or game.medkit_equipped or charge_hands.is_out()


## The door an elbow could push while a charge, a medkit or something carried is out. What is carried is set down with
## the same key, so then one has to look right at the leaf.
func _door_to_push() -> BreakablePanel:
	if not _hands_taken() or watcher.on or player.held or player.scouting or game.is_on() and not game.may_move():
		return null
	var eye := player.camera.global_position
	return doors.faced(eye, player.aim_dir(), haul.thing if haul.is_busy() else carry.thing) if _carries() else doors.in_reach(eye, player.aim_dir())


## Opens or shuts the door ahead without a free hand. Whatever is out stays out.
func push_door() -> bool:
	var door := _door_to_push()
	if door:
		_move_door(door, not doors.is_open(door))
	return door != null


func _move_door(door: BreakablePanel, opening: bool) -> void:
	if game.is_on():
		game.use_door(door, player.camera.global_position, opening)
	else:
		world.use_door(door, player.camera.global_position)


func _point_at_door(door: BreakablePanel) -> void:
	hint.point_at(door, doors.handle_spot(door) if door else Vector3.ZERO, "F", "Close" if door and doors.is_open(door) else "Open")


func _show_what_can_be_used() -> void:
	var pushed := _door_to_push()
	if pushed and not (charge_hands.has_charge() and _wall_ahead()):
		_point_at_door(pushed)
		return
	if haul.is_busy():
		hint.point_at(haul.spot, Vector3.ZERO, "Click", haul_text())
		return
	if carry.is_busy(): # a reminder, then it is out of the way
		var board := _boarding_target()
		if board:
			hint.point_at(board.node, board.spot, "F", "Board up window")
			return
		hint.point_at(carry.thing if carry.since < REMIND else null, Vector3.ZERO, "F", "Set down")
		return
	if game.medkit_equipped or watcher.on or player.held:
		hint.point_at(null)
		return
	if charge_hands.is_out():
		var wall := _wall_ahead() if charge_hands.has_charge() else {}
		var action := "Place the charge"
		if charge_hands.can_detonate():
			action += ", " + Settings.label_for("Right click") + " to detonate"
		if pushed:
			action += ", %s to %s the door" % [Settings.label_for("F"), "close" if doors.is_open(pushed) else "open"]
		hint.point_at(wall.get("collider"), wall.collider.to_local(wall.position) if wall else Vector3.ZERO, "Click", action)
		return
	if player.scouting or not rifle.can_loot():
		hint.point_at(null)
		return
	var eye := player.camera.global_position
	var meant := _meant(eye, player.aim_dir())
	if rifle.is_busy() and not meant.has("item") and not meant.has("package") and not meant.get("prop", {}).get("quick", false):
		hint.point_at(null)
		return
	var heavy := haul.in_reach(eye, player.aim_dir()) if _may_haul() else null
	for what: String in ["package", "item", "loose", "prop"]:
		if meant.has(what):
			var also := ", %s to carry" % Settings.label_for("T") if heavy and what == "prop" and meant.prop.thing == heavy else ""
			hint.point_at(meant[what].node, meant[what].spot, "F", meant[what].text + also)
			return
	if heavy:
		hint.point_at(heavy, Haul.middle_of(heavy), "F", "Carry furniture (%s also works)" % Settings.label_for("T"))
		return
	var door: BreakablePanel = meant.get("door")
	if door == null and _ledge:
		_show_ledge()
		return
	var shut := doors.shut_in_reach(eye, player.aim_dir()) if door == null else {}
	if shut and (not game.is_on() or game.may_melee()):
		hint.point_at(shut.door, shut.door.to_local(eye + player.aim_dir() * 1.2), "V", "%s, smash it" % shut.text)
		return
	_point_at_door(door)


## Ten times a second is often enough for a hint. Whoever presses the key gets a fresh look.
func _look_for_ledges() -> void:
	_next_look -= 1
	if _next_look <= 0:
		_next_look = 6
		_ledge = {} if watcher.on or player.hands_full else player.find_ledge()


func _show_ledge() -> void:
	if not _ledge.has("smash"):
		ledge_mark.lie_on(_ledge)
		hint.point_at(ledge_mark, LEDGE_KEY, "Space", "Climb")
	elif is_instance_valid(_ledge.smash) and (not game.is_on() or game.may_melee()):
		var part: BreakablePanel = _ledge.smash
		hint.point_at(part, part.to_local(_ledge.spot + Vector3.UP * 0.5 + _ledge.way.cross(Vector3.UP) * LEDGE_KEY.x), "V", "Smash")
	else:
		hint.point_at(null)


## The left hand takes hold of the ledge.
func _on_vaulted(ledge: Dictionary) -> void:
	_ledge = {}
	if rifle.is_armed() and rifle.model.has_method("push_door"):
		rifle.model.call("push_door")
	if game.is_on():
		game.climb(ledge.spot)


func _on_climbs_through(panels: Array) -> void:
	for part: BreakablePanel in panels:
		if game.is_on():
			game.clear_window(part, player.global_position + Vector3.UP * 0.5)
		else:
			Vault.clear(world, part)


# --- furniture ---

func _may_haul() -> bool:
	return not (_hands_taken() or watcher.on or player.held or player.scouting or player.is_prone() or player.is_changing() or player.is_vaulting() or game.is_on() and not game.may_move())


## Takes the piece of furniture one looks at in both hands.
func take_furniture() -> void:
	if not _may_haul() or rifle.is_busy() or _reaching() or melee.is_striking():
		return
	haul.take(haul.in_reach(player.camera.global_position, player.aim_dir()))


## A whole loose plank is carried directly, never put in the inventory.
func _boarding_target() -> Dictionary:
	if not carry.is_busy() or carry._doing != Carry.HOLDING or not Windows.is_plank(carry.thing, props):
		return {}
	if watcher.on or player.held or player.scouting or game.is_on() and not game.may_move():
		return {}
	return $Windows.in_reach(player.camera.global_position, player.aim_dir(), true, carry.thing)


func place_furniture() -> void:
	if not haul.place():
		$Hud.notice("It can't stand there")


func _command_furniture(action: int) -> void:
	match action:
		KEY_T, KEY_F: place_furniture()
		KEY_R, -MOUSE_BUTTON_WHEEL_UP: haul.spin(1)
		-MOUSE_BUTTON_WHEEL_DOWN: haul.spin(-1)
		KEY_G: haul.tip()
		KEY_X: $Hud.notice("Furniture has to be put down")


## Poll every physics step so holding R turns continuously, independent of key repeat.
func _turn_furniture(delta: float) -> void:
	if haul.is_busy() and player.use_keyboard and not inventory.visible and not round_hud.pause.visible and not Settings.visible and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Settings.pressed(KEY_R):
		haul.spin_held(delta)


func haul_text() -> String:
	return ("Put down" if haul.fits else "Can't stand here") + ", %s to turn (hold to spin), %s to tip" % [Settings.label_for("R"), Settings.label_for("G")]


## Uses what is within reach: a door, a drawer, a tap. Guns, items and loose things are picked up, and the last are set
## down again. The left hand does it, so it has to be free.
func use() -> void:
	if carry.is_busy():
		var board := _boarding_target()
		if board:
			if game.things:
				game.things.want_board(carry.thing, player.camera.global_position, player.aim_dir())
			elif $Windows.nail_up(board.window, board.place):
				props._remove(props.state_of(carry.thing))
			return
		carry.set_down()
		return
	if _hands_taken() or watcher.on or player.held or player.scouting or not rifle.can_loot():
		return
	var meant := _meant(player.camera.global_position, player.aim_dir())
	# Resolve once at the press. No hand animation or deferred retry can target different loot.
	if meant.has("package"):
		game.take_package(meant.package.number)
		return
	if meant.has("item"):
		game.want(meant.item.number)
		return
	if meant.has("prop") and meant.prop.quick:
		props.use(meant.prop.thing, meant.prop.part)
		return
	if rifle.is_busy():
		return
	if meant.has("loose"):
		carry.pick_up(meant.loose.thing)
		return
	if meant.is_empty() and _may_haul():
		take_furniture()
		return
	_prop = meant.get("prop", {})
	_door = meant.get("door")
	_opening = _door != null and not doors.is_open(_door)
	if meant:
		_reach_out()


func _reaching() -> bool:
	return not _prop.is_empty() or is_instance_valid(_door)


func _reach_out() -> void:
	if rifle.is_armed() and rifle.model.has_method("push_door"):
		rifle.model.call("push_door")
	else:
		_on_door_pushed()


func _on_door_pushed() -> void:
	if is_instance_valid(_door):
		_move_door(_door, _opening)
	if _prop and is_instance_valid(_prop.thing):
		props.use(_prop.thing, _prop.part)
	_clear_reach()


func _clear_reach() -> void:
	_opening = false
	_door = null
	_prop = {}
