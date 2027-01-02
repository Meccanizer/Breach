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
var plate := PanelContainer.new()
var roster_scroll := ScrollContainer.new()
var roster_list := VBoxContainer.new()
var player_group := ButtonGroup.new()
var player_rows := {}
var selected_id := 0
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
	shade.color = Color(HudLook.DARK, 0.52)
	shade.theme = HudLook.theme().duplicate()
	shade.theme.default_font_size = 17
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		var fill: Color = {
			"normal": Color(HudLook.ENAMEL, 0.045), "hover": Color(HudLook.ENAMEL, 0.10),
			"pressed": Color(HudLook.BRASS, 0.18), "hover_pressed": Color(HudLook.BRASS, 0.24),
			"focus": Color.TRANSPARENT
		}[state]
		var style := HudLook.style(fill, HudLook.LINE)
		if state in ["pressed", "hover_pressed", "focus"]:
			style.border_color = HudLook.BRASS
			style.border_width_left = 3
		style.set_content_margin_all(8)
		shade.theme.set_stylebox(state, "Button", style)
	var tabs := {"normal": "unselected", "hover": "hovered", "pressed": "selected"}
	for state: String in tabs:
		shade.theme.set_stylebox("tab_" + tabs[state], "TabContainer", shade.theme.get_stylebox(state, "Button"))
	for state: String in ["font_color", "font_hover_color", "font_focus_color"]:
		shade.theme.set_color(state, "Button", HudLook.PAPER)
	for state: String in ["font_pressed_color", "font_hover_pressed_color"]:
		shade.theme.set_color(state, "Button", HudLook.BRASS)
	shade.theme.set_color("font_selected_color", "TabContainer", HudLook.BRASS)
	shade.theme.set_color("font_unselected_color", "TabContainer", HudLook.MUTED)
	shade.theme.set_color("font_hovered_color", "TabContainer", HudLook.PAPER)
	shade.theme.set_stylebox("panel", "TabContainer", HudLook.style(Color(HudLook.DARK, 0.45), HudLook.LINE))
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.add_child(plate)
	var margin := StyleBoxEmpty.new()
	margin.set_content_margin_all(16)
	plate.add_theme_stylebox_override("panel", margin)
	plate.draw.connect(func() -> void: HudLook.panel(plate, Rect2(Vector2.ZERO, plate.size), HudLook.ENAMEL))
	shade.resized.connect(_layout)
	plate.minimum_size_changed.connect(_layout)
	var box := VBoxContainer.new()
	plate.add_child(box)
	box.add_theme_constant_override("separation", 9)
	var top := HBoxContainer.new()
	box.add_child(top)
	var title := Label.new()
	title.text = "HOST CONTROL"
	title.modulate = HudLook.PAPER
	title.add_theme_font_size_override("font_size", 24)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	_button(top, "Disable all cheats", "Disable").size_flags_horizontal = Control.SIZE_FILL
	_button(top, "Close   F8", "Close").size_flags_horizontal = Control.SIZE_FILL
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	box.add_child(body)
	var sidebar := VBoxContainer.new()
	sidebar.custom_minimum_size.x = 250
	body.add_child(sidebar)
	var heading := Label.new()
	heading.text = "Select player"
	heading.modulate = HudLook.PAPER
	sidebar.add_child(heading)
	sidebar.add_child(roster_scroll)
	roster_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	roster_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	roster_scroll.follow_focus = true
	roster_scroll.add_child(roster_list)
	roster_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	player_group.pressed.connect(_select_player)
	var main := VBoxContainer.new()
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(main)
	main.add_child(readout)
	readout.modulate = HudLook.PAPER
	readout.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	main.add_child(pages)
	pages.custom_minimum_size = Vector2(704, 376)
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
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(confirm)
	confirm.title = "Confirm host action"
	confirm.confirmed.connect(func() -> void: _execute(pending))
	_layout()
	shade.hide()


func _layout() -> void:
	plate.size = plate.get_combined_minimum_size()
	var available := shade.size - Vector2.ONE * HudLook.EDGE * 2
	var max_zoom := maxf(1.0, 0.85 / get_window().content_scale_factor)
	var zoom := clampf(minf(available.x / plate.size.x, available.y / plate.size.y), 0.1, max_zoom)
	plate.scale = Vector2.ONE * zoom
	plate.position = ((shade.size - plate.size * zoom) * 0.5).round()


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
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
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
	status.text = admin.run(action, selected_id, item)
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
	_update_roster()
	var id := selected_id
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
		readout.text = "%s   /   %d HP   /   %s   %ds   /   %s" % [RoundHud.SIDES[game.teams[id]], game._vitals[id].health, ["Loading","Countdown","Preparation","Fight","Over"][game.phase], ceili(game.time_left), "  ".join(admin.flags[id]) if admin.flags.get(id) else "No cheats"]
	else:
		readout.text = "No player selected"
		equipment.text = ""


func _update_roster() -> void:
	var sides := [[], []]
	for id: int in game.bodies:
		sides[game.teams[id]].append(id)
	for ids: Array in sides:
		ids.sort()
	if sides == roster:
		return
	roster = sides
	for child in roster_list.get_children():
		roster_list.remove_child(child)
		child.queue_free()
	player_rows.clear()
	if not game.bodies.has(selected_id):
		selected_id = game._me if game.bodies.has(game._me) else 0
	for team in 2:
		var accent := HudLook.RED if team == 0 else HudLook.ENAMEL
		var heading := Label.new()
		heading.text = RoundHud.SIDES[team]
		var stripe := HudLook.style(Color(HudLook.ENAMEL, 0.06), accent)
		stripe.border_width_left = 2
		stripe.set_content_margin_all(6)
		heading.add_theme_stylebox_override("normal", stripe)
		heading.add_theme_color_override("font_color", HudLook.PAPER)
		roster_list.add_child(heading)
		for id: int in roster[team]:
			var row := Button.new()
			row.text = game.name_of(id) + (" (you)" if id == game._me else "")
			row.tooltip_text = row.text
			row.alignment = HORIZONTAL_ALIGNMENT_LEFT
			row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			row.custom_minimum_size.y = 34
			row.toggle_mode = true
			row.button_group = player_group
			row.set_meta(&"player_id", id)
			row.set_pressed_no_signal(id == selected_id)
			roster_list.add_child(row)
			player_rows[id] = row
	if player_rows.has(selected_id):
		roster_scroll.ensure_control_visible.call_deferred(player_rows[selected_id])


func _select_player(row: BaseButton) -> void:
	selected_id = row.get_meta(&"player_id")
	_update()
