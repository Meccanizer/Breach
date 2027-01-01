extends CanvasLayer

const PAGES := ["Players", "Weapons & items", "Destruction", "Round", "Debug"]
const CONFIRM := {
	"Restart": "Restart this round for everyone?",
	"Start": "Start the round? During play this advances to a new round.",
	"Reset map": "Reload this round for everyone? All damage, loot and players reset.",
	"Break-in": "Reload everyone into Break-in?",
	"Hallway": "Reload everyone into Hallway?",
	"Reset score": "Clear both teams’ wins?",
	"Attackers": "Award this round to attackers?",
	"Defenders": "Award this round to defenders?"
}
var admin
var game: Match
var debug
var shade := ColorRect.new()
var target := OptionButton.new()
var status := Label.new()
var readout := Label.new()
var equipment := Label.new()
var pages := TabContainer.new()
var confirm := ConfirmationDialog.new()
var pending := ""
var keyboard := false
var captured := false
var roster := []
var refresh := 0.0


func _ready() -> void:
	layer = 90
	admin = get_parent()
	game = admin.game
	debug = preload("res://scripts/admin/overlays.gd").new()
	add_child(debug)
	shade.color = Color(0.01, 0.015, 0.01, 0.48)
	shade.theme = HudLook.theme().duplicate()
	shade.theme.default_font_size = 21
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = {"normal": Color("303429"), "hover": Color("50513b"), "pressed": HudLook.RED, "focus": Color.TRANSPARENT}[state]
		style.border_color = HudLook.BRASS if state != "normal" else Color("555644")
		style.border_width_bottom = 2
		style.set_content_margin_all(7)
		shade.theme.set_stylebox(state, "Button", style)
	shade.theme.set_color("font_color", "Button", HudLook.PAPER)
	shade.theme.set_color("font_selected_color", "TabContainer", HudLook.BRASS)
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	shade.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var plate := PanelContainer.new()
	center.add_child(plate)
	var style := StyleBoxFlat.new()
	style.bg_color = HudLook.DARK
	style.border_color = HudLook.BRASS
	style.border_width_top = 4
	style.set_content_margin_all(16)
	plate.add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	plate.add_child(box)
	box.add_theme_constant_override("separation", 9)
	var top := HBoxContainer.new()
	box.add_child(top)
	var title := Label.new()
	title.text = "BREACH    /    HOST CONTROL"
	title.modulate = HudLook.BRASS
	title.add_theme_font_size_override("font_size", 27)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	_button(top, "Disable all cheats", "Disable")
	_button(top, "Close   F8", "Close")
	box.add_child(target)
	box.add_child(readout)
	readout.modulate = HudLook.PAPER
	readout.clip_text = true
	box.add_child(pages)
	pages.custom_minimum_size = Vector2(820, 310)
	for page: String in PAGES:
		var scroll := ScrollContainer.new()
		scroll.name = page
		pages.add_child(scroll)
		var content := VBoxContainer.new()
		content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(content)
		_build(page, content)
	box.add_child(status)
	status.modulate = HudLook.BRASS
	status.clip_text = true
	add_child(confirm)
	confirm.title = "Confirm host action"
	confirm.confirmed.connect(func() -> void: _execute(pending))
	shade.hide()


func _button(parent: Control, title: String, action: String, item := "") -> Button:
	var b := Button.new()
	b.text = title
	b.custom_minimum_size = Vector2(0, 45)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(_press.bind(action, item))
	parent.add_child(b)
	return b


func _build(page: String, box: Control) -> void:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var actions := {}
	match page:
		"Players":
			actions = {"God mode":"God", "Infinite ammo":"Ammo", "Free flight":"Flight", "Heal to full":"Heal", "Revive in place":"Revive", "Respawn at start":"Respawn", "Go to player":"Go", "Bring to me":"Bring", "Switch next round":"Switch"}
		"Weapons & items":
			var search := LineEdit.new()
			search.placeholder_text = "Search weapons, ammunition and gear"
			box.add_child(search)
			var row := HBoxContainer.new()
			box.add_child(row)
			_button(row, "Clear inventory", "Clear")
			_button(row, "Refill equipment", "Refill")
			for key: String in Gear.ITEMS:
				var b := _button(grid, "+  " + Gear.title_of(key), "Give", key)
				b.set_meta("search", (key + " " + b.text).to_lower())
			search.text_changed.connect(func(query: String) -> void:
				for b in grid.get_children():
					b.visible = query.to_lower() in b.get_meta("search"))
		"Destruction":
			actions = {"Destroy target":"Destroy", "Breach (live blast)":"Breach", "Restore at aim":"Restore", "Reset map + round":"Reset map"}
		"Round":
			actions = {"Start round":"Start", "Skip preparation":"Skip", "Freeze / resume":"Freeze", "Add 30 s":"+30", "Remove 30 s":"-30", "Restart round":"Restart", "Attackers win":"Attackers", "Defenders win":"Defenders", "Reset score":"Reset score", "Load Break-in":"Break-in", "Load Hallway":"Hallway"}
		"Debug":
			grid.columns = 2
			for option: String in debug.OPTIONS:
				var check := CheckBox.new()
				check.text = option
				check.toggled.connect(debug.toggle.bind(option))
				grid.add_child(check)
				debug.checks.append(check)
	box.add_child(grid)
	for title: String in actions:
		_button(grid, title, actions[title])
	var note := Label.new()
	note.modulate = HudLook.PAPER
	note.text = {
		"Players":"Flight uses movement keys, Space to rise, crouch to descend and Shift for speed.",
		"Weapons & items":"Select an item to give it. Normal carry limits apply.",
		"Destruction":"Aim before opening. Restore looks through missing collision.",
		"Round":"Restart and map changes reset players, inventory and cheats.",
		"Debug":"Overlays stay visible when the panel closes."
	}[page]
	box.add_child(note)
	if page == "Players":
		equipment.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		equipment.modulate = HudLook.BRASS
		box.add_child(equipment)


func _press(action: String, item: String) -> void:
	if action == "Close":
		close_panel()
	elif CONFIRM.has(action):
		pending = action
		confirm.dialog_text = CONFIRM[action]
		confirm.popup_centered()
	else:
		_execute(action, item)


func _execute(action: String, item := "") -> void:
	status.text = admin.run(action, target.get_selected_id(), item)
	refresh = 0


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or confirm.visible:
		return
	if event.physical_keycode == KEY_F8 or (shade.visible and event.physical_keycode == KEY_ESCAPE):
		get_viewport().set_input_as_handled()
		if shade.visible:
			close_panel()
		elif admin.authorized() and not Settings.visible and not admin.play.has_node("WarmUp") and not admin.play.round_hud.pause.visible:
			open_panel()


func open_panel() -> void:
	admin.play.inventory.close()
	admin.play._clear_reach()
	keyboard = game.player.use_keyboard
	captured = game.player._wants_mouse
	game.player.use_keyboard = false
	game.player.move_input = Vector2.ZERO
	game.player.wants_lean = 0
	game.rifle.trigger = false
	game.rifle.aiming = false
	game.player.release_mouse()
	admin.play._release_primary = true
	shade.show()
	status.text = "Host only   /   Changes apply immediately"
	_update()


func close_panel() -> void:
	if not shade.visible:
		return
	confirm.hide()
	shade.hide()
	game.player.use_keyboard = keyboard
	if captured:
		game.player.hold_mouse()


func _process(delta: float) -> void:
	if not shade.visible:
		return
	refresh -= delta
	if refresh <= 0:
		_update()


func _update() -> void:
	refresh = 0.2
	var ids := game.bodies.keys()
	if ids != roster:
		var selected := target.get_selected_id()
		roster = ids
		target.clear()
		for id: int in ids:
			target.add_item("TARGET    /    " + game.name_of(id) + ("   (you)" if id == game._me else ""), id)
		target.select(ids.find(selected if selected in ids else game._me))
	var id := target.get_selected_id()
	if pages.current_tab == 2:
		readout.text = "Aim   /   " + admin.tools.describe(admin.tools.aim())
		readout.text += "    |    Restore   /   " + admin.tools.describe(admin.tools.aim(true))
	elif id in game._vitals:
		var pack: Gear.Pack = game._packs[id]
		var items := PackedStringArray()
		for gun: String in pack.guns:
			items.append("%s (%d)" % [Gear.title_of(gun), pack.rounds[gun]])
		if pack.helmet:
			items.append("Helmet")
		if pack.vest:
			items.append(["", "Light vest", "Heavy vest"][pack.vest])
		for kind: String in pack.items:
			items.append("%s ×%d" % [Gear.title_of(kind), pack.items[kind]])
		equipment.text = "PACK   /   %d spare mags   /   %s" % [pack.count_magazines(), "   ·   ".join(items) if items else "Empty"]
		readout.text = "%s   /   %d HP   /   %s   %ds   /   %s" % [["Attackers","Defenders"][game.teams[id]], game._vitals[id].health, ["Loading","Countdown","Preparation","Fight","Over"][game.phase], ceili(game.time_left), "  ".join(admin.flags[id]) if admin.flags.get(id) else "No cheats"]
