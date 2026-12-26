extends RefCounted
## The scene the game starts with: the break-in house, a player with a rifle, and everything that shows what happens.

var map := "res://scenes/break_in.tscn"
var spawn := "Yard" ## a marker under Spawns; without one the player starts at the origin


func build() -> Node:
	var root := Node3D.new()
	root.name = "Play"
	root.set_script(load("res://scripts/play.gd"))
	var world: GameWorld = load(map).instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	world.name = "World"
	root.add_child(world)
	var player: Player = load("res://scenes/player.tscn").instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	player.name = "Player"
	var start: Node3D = world.get_node_or_null("Spawns/" + spawn)
	player.position = start.position if start else Vector3(0, 0.05, 0)
	player.rotation.y = start.rotation.y if start else 0.0
	root.add_child(player)

	var rifle: Rifle = player.get_node("Camera/Rifle")
	var bullets := BulletView.new()
	bullets.name = "Bullets"
	bullets.world = world
	root.add_child(bullets)
	var smoke := SmokeView.new()
	smoke.name = "Smoke"
	smoke.world = world
	root.add_child(smoke)
	var cans := SmokeCans.new()
	cans.name = "SmokeCans"
	cans.world = world
	root.add_child(cans)
	var doors := Doors.new()
	doors.name = "Doors"
	doors.world = world
	root.add_child(doors)
	var cases := Cases.new()
	cases.name = "Cases"
	cases.world = world
	root.add_child(cases)
	var debris := Debris.new()
	debris.name = "Debris"
	debris.world = world
	root.add_child(debris)
	doors.debris = debris
	var particles := Particles.new()
	particles.name = "Particles"
	particles.world = world
	root.add_child(particles)
	var things := WallThings.new()
	things.name = "WallThings"
	things.world = world
	things.particles = particles
	var props := Props.new()
	props.name = "Props"
	props.world = world
	props.particles = particles
	props.debris = debris
	things.props = props
	doors.props = props
	root.add_child(props)
	var windows := Windows.new()
	windows.name = "Windows"
	windows.world = world
	windows.props = props
	windows.debris = debris
	root.add_child(windows)
	var effects := PropEffects.new()
	effects.name = "PropEffects"
	effects.world = world
	effects.props = props
	effects.particles = particles
	root.add_child(effects)
	root.add_child(things)
	var impacts := Impacts.new()
	impacts.debris = debris
	impacts.particles = particles
	impacts.props = props
	impacts.name = "Impacts"
	impacts.world = world
	root.add_child(impacts)
	var carry := Carry.new()
	carry.name = "Carry"
	carry.world = world
	carry.props = props
	carry.player = player
	carry.rifle = rifle
	root.add_child(carry)
	var loot := Loot.new()
	loot.name = "Loot"
	loot.world = world
	loot.props = props
	root.add_child(loot)
	var watcher := Watcher.new()
	watcher.name = "Watcher"
	root.add_child(watcher)
	var tools := Node.new()
	tools.name = "DevTools"
	tools.set_script(load("res://scripts/dev_tools.gd"))
	root.add_child(tools)
	var hud := _hud(rifle)
	var game := Match.new()
	game.name = "Match"
	game.world = world
	game.player = player
	game.rifle = rifle
	game.doors = doors
	game.loot = loot
	game.hud = hud.get_node("Round")
	root.add_child(hud)
	root.add_child(game)
	var sounds := Sounds.new()
	sounds.name = "Sounds"
	sounds.world = world
	sounds.props = props
	sounds.windows = windows
	root.add_child(sounds)
	var gore := Gore.new()
	gore.name = "Gore"
	gore.world = world
	gore.particles = particles
	gore.debris = debris
	gore.props = props
	gore.sounds = sounds
	root.add_child(gore)
	var melee := Melee.new()
	melee.name = "Melee"
	melee.world = world
	melee.player = player
	melee.rifle = rifle
	melee.game = game
	root.add_child(melee)
	var heard := PlaySounds.new()
	heard.name = "PlaySounds"
	heard.sounds = sounds
	heard.player = player
	heard.rifle = rifle
	heard.game = game
	heard.melee = melee
	root.add_child(heard)
	var warm_up := WarmUp.new() # last, so everything else is there already
	warm_up.name = "WarmUp"
	warm_up.world = world
	warm_up.player = player
	root.add_child(warm_up)
	return root


func _hud(rifle: Rifle) -> CanvasLayer:
	var hud := CanvasLayer.new()
	hud.name = "Hud"
	hud.layer = 10
	hud.set_script(load("res://scripts/hud.gd"))
	hud.rifle = rifle
	var dot := ColorRect.new()
	dot.name = "Dot"
	dot.color = Color(1, 1, 1, 0.7)
	dot.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	dot.offset_left = -2
	dot.offset_top = -2
	dot.offset_right = 2
	dot.offset_bottom = 2
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(dot)
	hud.add_child(AmmoView.make())
	hud.add_child(Hotbar.make())
	var notice := _line("Notice", 24, Control.PRESET_CENTER_TOP, Rect2(-300, 40, 600, 50))
	notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud.add_child(notice)
	hud.add_child(_line("Fps", 18, Control.PRESET_TOP_LEFT, Rect2(28, 14, 384, 30)))
	hud.add_child(UseHint.make())
	var controls := Controls.new()
	controls.name = "Controls"
	hud.add_child(controls)
	var round_hud := RoundHud.new()
	round_hud.name = "Round"
	hud.add_child(round_hud)
	hud.add_child(Inventory.make())
	return hud


func _line(title: String, font_size: int, corner: int, at: Rect2) -> Label:
	var line := Label.new()
	line.name = title
	line.add_theme_font_size_override("font_size", font_size)
	line.add_theme_color_override("font_color", Color(HudLook.PAPER, 0.85))
	line.add_theme_color_override("font_outline_color", Color(HudLook.DARK, 0.6))
	line.add_theme_constant_override("outline_size", 5)
	line.set_anchors_and_offsets_preset(corner)
	line.offset_left = at.position.x
	line.offset_top = at.position.y
	line.offset_right = at.end.x
	line.offset_bottom = at.end.y
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line
