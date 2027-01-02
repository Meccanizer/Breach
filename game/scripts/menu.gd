extends Control
## The start menu, and the place where everyone waits before a match. The whole look is made here.

const Updates := preload("res://scripts/game_update.gd")
const PLAY := "res://scenes/play.tscn"
const SETTINGS := "user://settings.cfg"
const ProfileIcon := preload("res://scripts/profile_icon.gd")
const LobbyPanel := preload("res://scripts/lobby_panel.gd")
const INK := HudLook.PAPER
const BACK := Color(0.075, 0.078, 0.07)
const PANEL := Color(0.12, 0.125, 0.11, 0.86)
const RUST := Color(0.72, 0.36, 0.20)
const SIDES: Array[String] = ["Attackers", "Defenders"]
const PICTURE := "res://art/menu.png"

var session: Node
var remembers := true ## player preferences, for next time

var updates: Control
var update_text: Label
var update_action: Button
var update_back: Button
var progress: ProgressBar
var request: HTTPRequest
var offer := {}
var download := ""
var installed := false

var front: Control
var lobby: Control
var message: Label
var name_field: LineEdit
var code_field: LineEdit
var host_button: Button
var steam_host_button: Button
var steam_invite_button: Button
var steam_public: CheckBox
var steam_find_button: Button
var steam_server_list: ItemList
var steam_servers: Array = []
var steam_join_button: Button
var steam_browser_status: Label
var skip_router: CheckBox
var join_button: Button
var practice_buttons: Array[Button] = []
var code_label: Label
var reach_label: Label
var let_in_row: Control ## for the host: what the friend sent back
var let_in_field: LineEdit
var let_in_label: Label
var answer_panel: Control ## for a guest: what to send back
var answer_label: Label
var start_button: Button
var start_label: Label
var switch_button: Button
var team_lists: Array[VBoxContainer] = []
var team_headers: Array[Label] = []
var lobby_status: Label
var build_label: Label

var _starts_with := 0 ## players; 0: only when the button is pressed


func _ready() -> void:
	Settings.hide()
	# exported builds can't be started with another scene, so the speed test is reached from here
	if "--bench" in OS.get_cmdline_user_args():
		get_tree().change_scene_to_file.call_deferred("res://bench/bench.tscn")
		return
	if session == null:
		session = get_node("/root/Session")
	if not session.obeyed and Updates.startup():
		get_tree().quit()
		return
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	# The lobby runs entirely in GDScript. A missing extension would otherwise
	# let us connect, then fail to load Play and leave everyone waiting.
	for required in ["GameWorld", "BreakablePanel", "MatchRules", "Vitals", "VoiceCodec"]:
		var present := ClassDB.class_exists(required)
		if not present or required == "MatchRules" and not ClassDB.class_has_method(required, "may_shoot"):
			var platform := "windows" if OS.get_name() == "Windows" else "linux"
			var target := "debug" if OS.is_debug_build() else "release"
			var suffix := "dll" if platform == "windows" else "so"
			var library := "core.%s.template_%s.x86_64.%s" % [platform, target, suffix]
			var problem := "Breach couldn't load %s." if not present else "Breach found an outdated %s."
			var reason := problem % library + "\nExtract the entire matching game ZIP into a new folder and launch it there."
			push_error(reason)
			var panel := _panel([UseHint.words(reason, 1.0, 22), _button("Quit", func() -> void: get_tree().quit())])
			add_child(panel)
			panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
			return
	theme = HudLook.theme()
	_build()
	session.changed.connect(_refresh)
	session.joined.connect(_refresh)
	session.code_made.connect(func(_code: String, _reach: String) -> void: _refresh())
	session.answer_made.connect(func(_answer: String) -> void: _refresh())
	session.ended.connect(_on_ended)
	session.steam_servers_found.connect(_on_steam_servers)
	_restore_preferences()
	message.text = session.last_words
	session.last_words = ""
	_refresh()
	host_button.grab_focus()
	Updates.activate()
	if not session.obeyed:
		session.obeyed = true
		obey(OS.get_cmdline_user_args())


func _restore_preferences() -> void:
	var settings := ConfigFile.new()
	if remembers:
		settings.load(SETTINGS)
	name_field.text = settings.get_value("player", "name", "Player")
	skip_router.button_pressed = settings.get_value("player", "skip_router", false)


func _take_name() -> void:
	session.my_name = name_field.text.strip_edges() if name_field.text.strip_edges() else "Player"
	if remembers:
		var settings := ConfigFile.new()
		settings.load(SETTINGS)
		settings.set_value("player", "name", session.my_name)
		settings.set_value("player", "skip_router", skip_router.button_pressed)
		settings.save(SETTINGS)


## What the game was started with, so that a shortcut or a script can bring everyone together:
## --name=Anna, --host or --host=file for the code, --start=number of players, --join=code or a file with it.
func obey(orders: PackedStringArray) -> void:
	for order in orders:
		var what := order.get_slice("=", 0)
		var value := order.trim_prefix(what).trim_prefix("=")
		if what == "--name":
			name_field.text = value
			remembers = false
		elif what == "--start":
			_starts_with = int(value)
		elif what == "--host":
			_host()
			if value:
				_write_code(value)
		elif what == "--join":
			if JoinCode.read(value).is_empty():
				value = await _read_code(value)
			code_field.text = value
			_join()


func _write_code(file: String) -> void:
	while session.code == "":
		await get_tree().process_frame
	var out := FileAccess.open(file + ".new", FileAccess.WRITE)
	out.store_string(session.code)
	out.close()
	DirAccess.rename_absolute(file + ".new", file) # never seen half written


## The host may still be starting.
func _read_code(file: String) -> String:
	for i in 300:
		if FileAccess.file_exists(file):
			break
		await get_tree().create_timer(0.2).timeout
	return FileAccess.get_file_as_string(file).strip_edges()


# --- buttons ---

func _host_steam() -> void:
	_take_name()
	message.text = "Creating Steam lobby?"
	if not session.host_steam(steam_public.button_pressed):
		message.text = "Steam is unavailable. Start Steam and restart the game, or use a code."
	_refresh()


func _find_steam_servers() -> void:
	steam_servers.clear()
	steam_server_list.clear()
	steam_join_button.disabled = true
	if session.find_steam_servers():
		steam_browser_status.text = "Searching Steam?"
		steam_find_button.disabled = true
	else:
		steam_browser_status.text = "Steam is unavailable or a search is already running."


func _on_steam_servers(servers: Array) -> void:
	steam_find_button.disabled = not session.steam_ready
	steam_servers = servers
	steam_server_list.clear()
	for server: Dictionary in servers:
		steam_server_list.add_item("%s  ?  %d / %d players" % [server.host, server.players, server.limit])
	steam_browser_status.text = "No matching servers found. Refresh to try again." if servers.is_empty() else "Select a server to join."


func _join_steam_server() -> void:
	var selected := steam_server_list.get_selected_items()
	if selected.is_empty() or selected[0] >= steam_servers.size():
		return
	_take_name()
	message.text = "Joining Steam lobby?"
	session.join_steam(steam_servers[selected[0]].id)
	_refresh()


func _host() -> void:
	_take_name()
	message.text = ""
	if not session.host(skip_router.button_pressed) and not message.text:
		message.text = "Hosting didn't work: this computer has no free port."
	_refresh()


func _join() -> void:
	_take_name()
	if session.join(code_field.text):
		message.text = "Looking for the host..."
		join_button.disabled = true
	else:
		message.text = "That is not a complete code. Ask the host to copy it again."


func _let_in() -> void:
	if session.let_in(let_in_field.text):
		let_in_field.text = ""
		let_in_label.text = "Letting your friend in. This can take some seconds."
	else:
		let_in_label.text = "That is not a complete answer code. Ask your friend to copy it again."


func _practice(team: int) -> void:
	_take_name()
	session.practice(team)


func _free() -> void:
	session.leave()
	get_tree().change_scene_to_file(PLAY)


func _on_ended(why: String) -> void:
	message.text = why
	_refresh()


func _refresh() -> void:
	if not is_inside_tree():
		return
	var together: bool = session.is_online() and session.players.has(session.me())
	front.visible = not together and not updates.visible
	lobby.visible = together
	join_button.disabled = session.is_online() and not together
	steam_host_button.disabled = not session.steam_ready or session.is_online()
	host_button.disabled = session.is_online() and not together
	answer_panel.visible = not together and session.answer != ""
	answer_label.text = session.answer
	if answer_panel.visible:
		message.text = ""
	if not together:
		return
	message.text = ""
	var host: bool = session.is_host()
	code_label.text = session.code if session.code else ("Steam friends lobby" if session.reach == "steam" else ("Asking the router..." if host else ""))
	code_label.get_parent().visible = host and session.reach != "steam"
	reach_label.visible = host
	steam_host_button.disabled = not session.steam_ready or session.is_online()
	steam_invite_button.visible = host and session.reach == "steam"
	reach_label.text = {"steam": "Friends can join from an invitation. Public lobbies also appear in the Steam server browser.",
			"internet": "Send this code to your friends. They type it in under Join.",
			"answer": "Send this code to your friends. When they type it in, they get an answer code. Put that in here to let them in, one for each friend.",
			"vpn": "Send this code to your friends in the same virtual network. They type it in under Join.",
			"lan": "Share this code with friends on the same local network. For internet play, host again with the router check enabled.",
			"strict": "Your router doesn't allow direct connections, so this code only works in your home network. Let a friend host, or meet in a free virtual network such as Radmin VPN and host again.",
			"home": "The internet can't be reached, so this code only works for people in your home network."}.get(session.reach, "")
	let_in_row.visible = host and session.reach == "answer"
	let_in_label.visible = let_in_row.visible and let_in_label.text != ""
	var counts := [0, 0]
	for list in team_lists:
		for child in list.get_children():
			list.remove_child(child)
			child.queue_free()
	for id: int in session.players:
		var one: Dictionary = session.players[id]
		var here: bool = one.get("here", true)
		counts[one.team] += 1 if here else 0
		team_lists[one.team].add_child(_player_card(id, one))
	for team in 2:
		team_headers[team].text = "%s  /  %02d" % [SIDES[team].to_upper(), counts[team]]
		if team_lists[team].get_child_count() == 0:
			team_lists[team].add_child(UseHint.words("Waiting for players", 0.5, 16))
	lobby_status.text = "SERVER LOBBY   /   %02d CONNECTED" % session.players.size()
	start_button.visible = host
	start_button.disabled = counts.min() == 0
	start_label.text = "" if host and counts.min() > 0 else ("Each side needs at least one player." if host else "The host starts the match. If one is on right now, you join in the next round.")
	if host and _starts_with > 0 and counts[0] + counts[1] >= _starts_with and not start_button.disabled:
		_starts_with = 0
		session.begin_round.call_deferred()


# --- the look ---

func _build() -> void:
	var back := ColorRect.new()
	back.color = BACK
	back.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(back)
	if ResourceLoader.exists(PICTURE):
		var picture := TextureRect.new()
		picture.texture = load(PICTURE)
		picture.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		picture.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		picture.modulate = Color(0.62, 0.62, 0.62)
		add_child(picture)
	var column := VBoxContainer.new()
	column.name = "MenuColumn"
	column.position = Vector2(130, 40)
	column.custom_minimum_size.x = 620
	column.add_theme_constant_override("separation", 16)
	add_child(column)
	var brand := ConfigFile.new()
	brand.load("res://branding.cfg")
	var title := UseHint.words(str(brand.get_value("game", "title", "")).to_upper(), 1.0, 92)
	column.add_child(title)
	var line := ColorRect.new()
	line.color = RUST
	line.custom_minimum_size = Vector2(620, 4)
	column.add_child(line)
	message = UseHint.words("", 1.0, 20)
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.custom_minimum_size.y = 34
	message.add_theme_color_override("font_color", Color(0.95, 0.72, 0.45))
	column.add_child(message)
	build_label = UseHint.words("Version " + session.build, 0.5, 18)
	build_label.set_anchors_and_offsets_preset(PRESET_BOTTOM_LEFT, PRESET_MODE_MINSIZE, 24)
	add_child(build_label)
	front = _build_front()
	column.add_child(front)
	lobby = _build_lobby()
	# Lobby has its own responsive canvas; the front menu keeps its existing layout.
	var shade := ColorRect.new()
	shade.color = Color(HudLook.DARK, 0.3)
	shade.mouse_filter = MOUSE_FILTER_IGNORE
	shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(shade)
	var lobby_scroll := ScrollContainer.new()
	lobby_scroll.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	lobby_scroll.offset_left = 48
	lobby_scroll.offset_right = -48
	lobby_scroll.offset_top = 28
	lobby_scroll.offset_bottom = -52
	lobby_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(lobby_scroll)
	lobby.size_flags_horizontal = SIZE_EXPAND_FILL
	lobby_scroll.add_child(lobby)
	lobby.visibility_changed.connect(func() -> void:
		lobby_scroll.visible = lobby.visible
		shade.visible = lobby.visible
		column.visible = not lobby.visible)
	lobby.hide()
	update_text = UseHint.words("", 1.0, 22)
	update_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	update_text.custom_minimum_size = Vector2(560, 74)
	progress = ProgressBar.new()
	progress.custom_minimum_size.y = 26
	update_action = _button("Check again", _update_action)
	update_back = _button("Back", _close_updates)
	updates = _panel([UseHint.words("Game updates", 1.0, 28), update_text, progress, _row([update_action, update_back])])
	updates.hide()
	column.add_child(updates)


func _build_front() -> Control:
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 16)
	name_field = _field("", 20)
	rows.add_child(_panel([_row([UseHint.words("Your name", 0.8, 20), name_field])]))
	steam_host_button = _button("Host on Steam", _host_steam)
	steam_host_button.disabled = not session.steam_ready
	steam_public = CheckBox.new()
	steam_public.text = "Show in server browser"
	steam_public.button_pressed = true
	steam_public.add_theme_font_size_override("font_size", 18)
	steam_public.add_theme_color_override("font_color", INK)
	steam_find_button = _button("Find servers", _find_steam_servers)
	steam_find_button.disabled = not session.steam_ready
	steam_join_button = _button("Join server", _join_steam_server)
	steam_join_button.disabled = true
	steam_server_list = ItemList.new()
	steam_server_list.custom_minimum_size = Vector2(560, 100)
	steam_server_list.item_selected.connect(func(_index: int) -> void: steam_join_button.disabled = false)
	steam_server_list.item_activated.connect(func(_index: int) -> void: _join_steam_server())
	steam_browser_status = UseHint.words("Find public servers on this game version.", 0.7, 18)
	host_button = _button("Host with code", _host)
	host_button.size_flags_horizontal = SIZE_EXPAND_FILL
	skip_router = CheckBox.new()
	skip_router.text = "Skip router check (LAN / VPN only)"
	skip_router.tooltip_text = "Get a code instantly for friends on the same network or a shared VPN."
	skip_router.add_theme_font_size_override("font_size", 18)
	skip_router.add_theme_color_override("font_color", INK)
	code_field = _field("Code from the host", 40)
	code_field.text_submitted.connect(func(_text: String) -> void: _join())
	join_button = _button("Join", _join)
	rows.add_child(_panel([UseHint.words("Play together", 1.0, 26), _row([steam_host_button, steam_public]), _row([steam_find_button, steam_join_button]), steam_server_list, steam_browser_status, _row([host_button, skip_router]), _row([code_field, join_button])]))
	answer_label = UseHint.words("", 1.0, 30)
	answer_panel = _panel([UseHint.words("Send this answer code back to the host", 1.0, 22), _row([answer_label, _button("Copy", func() -> void: DisplayServer.clipboard_set(session.answer)), _button("Cancel", func() -> void: session.leave())]),
			UseHint.words("You join by yourself as soon as the host has put it in. Keep this open.", 0.65)])
	answer_panel.hide()
	rows.add_child(answer_panel)
	for team in 2:
		practice_buttons.append(_button("As %s" % SIDES[team].trim_suffix("s").to_lower(), _practice.bind(team)))
	rows.add_child(_panel([UseHint.words("Alone", 1.0, 26), _row([practice_buttons[0], practice_buttons[1], _button("Free play", _free)]),
			UseHint.words("A practice round has the full rules, but nobody to fight. Free play has no clock and all test keys.", 0.65)]))
	# In the screen's corner, not below the panels: down there they no longer fit on the screen.
	var corner := _row([_button("Settings", Settings.open), _button("Check for updates", _check_updates), _button("Quit", func() -> void: get_tree().quit())])
	corner.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	corner.grow_vertical = Control.GROW_DIRECTION_BEGIN
	corner.set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT, PRESET_MODE_MINSIZE, 24)
	add_child(corner)
	rows.visibility_changed.connect(func() -> void: corner.visible = rows.visible)
	return rows


func _build_lobby() -> Control:
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 18)
	rows.add_child(UseHint.words("BREACH / STAGING", 1.0, 42))
	lobby_status = UseHint.words("SERVER LOBBY", 0.7, 16)
	rows.add_child(lobby_status)
	code_label = UseHint.words("", 1.0, 24)
	var copy := _button("Copy code", func() -> void: DisplayServer.clipboard_set(session.code))
	steam_invite_button = _button("Invite Steam friends", session.invite_steam)
	reach_label = UseHint.words("", 0.75, 16)
	reach_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	let_in_field = _field("Answer code from a friend", 20)
	let_in_field.text_submitted.connect(func(_text: String) -> void: _let_in())
	let_in_row = _row([let_in_field, _button("Let in", _let_in)])
	let_in_label = UseHint.words("", 0.75, 16)
	rows.add_child(_lobby_panel([_row([code_label, copy]), steam_invite_button, reach_label, let_in_row, let_in_label]))
	var teams := []
	for team in 2:
		var names := VBoxContainer.new()
		names.add_theme_constant_override("separation", 6)
		team_lists.append(names)
		var heading := UseHint.words(SIDES[team].to_upper(), 1.0, 20)
		heading.add_theme_color_override("font_color", HudLook.BRASS if team == 0 else Color("aadeff"))
		team_headers.append(heading)
		var scroll := ScrollContainer.new()
		scroll.custom_minimum_size.y = 228
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		names.size_flags_horizontal = SIZE_EXPAND_FILL
		scroll.add_child(names)
		var box := _lobby_panel([heading, scroll], HudLook.BRASS if team == 0 else Color("aadeff"))
		box.size_flags_horizontal = SIZE_EXPAND_FILL
		teams.append(box)
	rows.add_child(_row(teams))
	switch_button = _button("Change sides", func() -> void: session.change_team(1 - session.players[session.me()].team))
	start_button = _button("Start the match", func() -> void: session.begin_round())
	start_label = UseHint.words("", 0.75, 16)
	start_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(start_label)
	rows.add_child(_row([start_button, switch_button, _button("Settings", Settings.open), _button("Leave", func() -> void: session.leave(); _refresh())]))
	return rows


func _lobby_panel(parts: Array, accent := HudLook.BRASS) -> Control:
	var panel := LobbyPanel.new()
	panel.accent = accent
	var margins := StyleBoxEmpty.new()
	margins.set_content_margin_all(18)
	panel.add_theme_stylebox_override("panel", margins)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	for part: Control in parts:
		column.add_child(part)
	panel.add_child(column)
	return panel


func _player_card(id: int, one: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var icon := ProfileIcon.new()
	icon.session = session
	icon.peer_id = id
	icon.player_name = one.name
	icon.accent = HudLook.BRASS if one.team == 0 else Color("aadeff")
	icon.custom_minimum_size = Vector2(40, 40)
	row.add_child(icon)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = SIZE_EXPAND_FILL
	var title := UseHint.words(one.name, 1.0, 18)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.custom_minimum_size.x = 80
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	details.add_child(title)
	var badges: Array[String] = []
	if id == 1:
		badges.append("HOST")
	if id == session.me():
		badges.append("YOU")
	badges.append("CONNECTED" if one.get("here", true) else "CONNECTING")
	details.add_child(UseHint.words(" / ".join(badges), 0.55, 12))
	row.add_child(details)
	return row


func _panel(rows: Array) -> Control:
	var back := PanelContainer.new()
	var look := StyleBoxFlat.new()
	look.bg_color = PANEL
	look.set_content_margin_all(18)
	back.add_theme_stylebox_override("panel", look)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	for row: Control in rows:
		column.add_child(row)
	back.add_child(column)
	return back


func _row(parts: Array) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	for part: Control in parts:
		row.add_child(part)
	return row


static func _box(color: Color, edge: Color) -> StyleBoxFlat:
	var look := StyleBoxFlat.new()
	look.bg_color = color
	look.border_color = edge
	look.set_border_width_all(2)
	look.content_margin_left = 18
	look.content_margin_right = 18
	look.content_margin_top = 8
	look.content_margin_bottom = 9
	return look


func _button(text: String, does: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", 22)
	button.add_theme_color_override("font_color", INK)
	button.add_theme_color_override("font_disabled_color", Color(INK, 0.35))
	button.add_theme_stylebox_override("normal", _box(HudLook.SURFACE, Color(HudLook.LINE, 0.55)))
	button.add_theme_stylebox_override("hover", _box(HudLook.SURFACE.lightened(0.15), HudLook.BRASS))
	button.add_theme_stylebox_override("pressed", _box(HudLook.SURFACE.lightened(0.25), HudLook.BRASS))
	button.add_theme_stylebox_override("focus", _box(Color.TRANSPARENT, Color(INK, 0.9)))
	button.add_theme_stylebox_override("disabled", _box(Color(0.14, 0.14, 0.12), Color(INK, 0.12)))
	button.pressed.connect(does)
	return button


func _field(hint: String, most: int) -> LineEdit:
	var field := LineEdit.new()
	field.placeholder_text = hint
	field.max_length = most
	field.size_flags_horizontal = SIZE_EXPAND_FILL
	field.add_theme_font_size_override("font_size", 22)
	field.add_theme_color_override("font_color", INK)
	field.add_theme_stylebox_override("normal", _box(Color(0.06, 0.06, 0.055), Color(INK, 0.35)))
	field.add_theme_stylebox_override("focus", _box(Color.TRANSPARENT, INK))
	return field


func _check_updates() -> void:
	if session.is_online() or request:
		return
	message.text = ""
	front.hide()
	updates.show()
	progress.hide()
	offer = {}
	installed = false
	update_text.text = "Checking GitHub for a newer build…"
	_fetch(Updates.API)


func _fetch(url: String) -> void:
	update_action.hide()
	update_back.text = "Cancel"
	request = HTTPRequest.new()
	add_child(request)
	request.timeout = 15 if download.is_empty() else 600
	request.body_size_limit = 1048576 if download.is_empty() else offer.size
	request.download_file = download
	request.accept_gzip = false
	request.request_completed.connect(_response)
	if request.request(url, ["User-Agent: Breach-Updater"]) != OK:
		_response(HTTPRequest.RESULT_CANT_CONNECT, 0, [], PackedByteArray())


func _process(_delta: float) -> void:
	if request and download:
		progress.value = 100.0 * request.get_downloaded_bytes() / offer.size


func _response(result: int, status: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	request.queue_free()
	request = null
	progress.hide()
	update_back.text = "Back"
	update_action.text = "Check again"
	update_action.show()
	if result != HTTPRequest.RESULT_SUCCESS or status != 200:
		update_text.text = "Couldn't reach the release. Check your connection and try again."
		offer = {}
	elif download.is_empty():
		offer = Updates.inspect(JSON.parse_string(body.get_string_from_utf8()), Updates.serial())
		if offer.has("message"):
			update_text.text = offer.message
			offer = {}
		else:
			installed = Updates.installed(offer.number)
			update_action.text = "Launch update" if installed else "Download and install"
			update_text.text = "Build %d is already installed." % offer.number if installed else "Build %d is available (%s). Your current copy and settings will be kept." % [offer.number, String.humanize_size(offer.size)]
	else:
		update_action.hide()
		update_back.disabled = true
		update_text.text = "Verifying and installing the download…"
		await get_tree().process_frame
		await get_tree().process_frame
		var error := Updates.install(download, offer)
		update_back.disabled = false
		update_action.show()
		if error:
			update_text.text = error
			offer = {}
		else:
			installed = true
			update_text.text = "Update installed. Restart to play the new build."
			update_action.text = "Restart now"
	_clear_download()


func _update_action() -> void:
	if offer.is_empty():
		_check_updates()
	elif installed:
		if Updates.launch(offer.number):
			get_tree().quit()
		else:
			update_text.text = "Couldn't start the update. You can keep playing this copy."
	elif DirAccess.make_dir_recursive_absolute(Updates.ROOT) != OK:
		update_text.text = "Couldn't create the download folder."
	else:
		download = Updates.ROOT.path_join("%d-%d.part" % [OS.get_process_id(), Time.get_ticks_usec()])
		update_text.text = "Downloading build %d…" % offer.number
		progress.value = 0
		progress.show()
		_fetch(offer.url)


func _clear_download() -> void:
	if download:
		DirAccess.remove_absolute(download)
		download = ""


func _close_updates() -> void:
	if request:
		request.cancel_request()
		request.queue_free()
		request = null
	_clear_download()
	updates.hide()
	front.show()
	host_button.grab_focus()
