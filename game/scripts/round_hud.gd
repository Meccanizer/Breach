class_name RoundHud
extends Control
## What one needs to know in a round: the clock, who is left, health, armor, what is in the pockets, and what just happened.
## Hidden in free play. Esc opens the way out.

const SIDES: Array[String] = ["Attackers", "Defenders"]
const BIG_FOR := 4.5 ## seconds the large words stay
const FEED_FOR := 6.0
const MOST_FEED := 5
const WARN := 10.0 ## seconds left from which the clock is red
const BAD := HudLook.RED
const CLOSE := 14.0
const HURT_FADE := 1.6

var game: Match
var warning_text := ""
var drop_off_text := "" ## while I stand at home with a package
var hurt: ColorRect
var pause: Control

var banner_title := ""
var _subtitle := ""
var _goal := "" ## a line under it: what one's side has to do
var _big_left := 0.0
var _lines: Array[Dictionary] = []
var _hurt := 0.0
var _shown := []
var _phase_for := 0.0
var _banner_entry := 0.0
var _phase_entry := 0.0
var _warning_entry := 0.0
var _health_shown := 100.0
var _health_target := 100.0
var _armor := Vector2.ZERO
var _treatment_entry := 0.0
var _treatment_target := false
var _treatment_tween: Tween
var _banner_tween: Tween
var _phase_tween: Tween
var _warning_tween: Tween
var _health_tween: Tween
var _pause_tween: Tween


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	hurt = ColorRect.new()
	hurt.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	hurt.mouse_filter = MOUSE_FILTER_IGNORE
	var red := ShaderMaterial.new()
	red.shader = load("res://shaders/hurt.gdshader")
	hurt.material = red
	hurt.hide()
	add_child(hurt)
	pause = _make_pause()
	add_child(pause)
	pause.visibility_changed.connect(_animate_pause)


func watch(what: Match) -> void:
	game = what
	visible = game.is_on()
	if not game.is_on():
		return
	Settings.bindings_changed.connect(queue_redraw)
	game.phase_began.connect(_on_phase)
	game.someone_died.connect(_on_death)
	game.was_hurt.connect(func(id: int, lost: float, _zone: int, _at: Vector3, _way: Vector3) -> void:
		if id == game.session.me():
			_hurt = clampf(_hurt + 0.25 + lost / 60.0, 0.0, 1.0))
	game.told.connect(tell)
	_health_shown = game.vitals.health
	_health_target = _health_shown
	_armor = _armor_share()
	_on_phase(game.phase)


func tell(text: String) -> void:
	var line := {"text": text, "left": FEED_FOR, "entry": 0.0, "offset": 0.0}
	for earlier in _lines:
		earlier.offset += 6.0
	_lines.append(line)
	HudLook.motion(self, 0.23, func(t: float) -> void: line.entry = t)
	while _lines.size() > MOST_FEED:
		_lines.pop_front()


func say(title: String, below := "", seconds := BIG_FOR, goal := "") -> void:
	banner_title = title
	_subtitle = below
	_goal = goal
	_big_left = seconds
	if _banner_tween:
		_banner_tween.kill()
	_banner_tween = HudLook.motion(self, 0.32, func(t: float) -> void:
		_banner_entry = t
		queue_redraw(), Tween.TRANS_QUART)


func _process(delta: float) -> void:
	_hurt = move_toward(_hurt, 0.0, delta * HURT_FADE * maxf(_hurt, 0.2))
	hurt.visible = _hurt > 0
	if hurt.visible:
		hurt.material.set_shader_parameter("amount", _hurt)
	if game == null or not game.is_on():
		return
	_update_warning()
	_update_drop_off()
	if _health_target != game.vitals.health:
		_health_target = game.vitals.health
		if _health_tween:
			_health_tween.kill()
		var from := _health_shown
		_health_tween = HudLook.motion(self, 0.35, func(t: float) -> void:
			_health_shown = lerpf(from, _health_target, t)
			queue_redraw())
	var armor := _armor_share()
	if not _armor.is_equal_approx(armor):
		_armor = _armor.move_toward(armor, delta * 3.4)
		queue_redraw()
	if _treatment_target != game.medkit_equipped:
		_treatment_target = game.medkit_equipped
		if _treatment_tween:
			_treatment_tween.kill()
		var from := _treatment_entry
		_treatment_tween = HudLook.motion(self, 0.24, func(t: float) -> void:
			_treatment_entry = lerpf(from, 1.0 if _treatment_target else 0.0, t)
			queue_redraw(), Tween.TRANS_QUART)
	_phase_for += delta
	var animating := _big_left > 0.0 or not _lines.is_empty()
	_big_left = maxf(0.0, _big_left - delta)
	for line in _lines.duplicate():
		line.left -= delta
		line.offset = move_toward(line.offset, 0.0, delta * 42.0)
		if line.left <= 0:
			_lines.erase(line)
	var now := [game.alive(0), game.alive(1), ceili(game.time_left), game.vitals.health, game.vitals.helmet, game.vitals.vest, game.vitals.vest_kind, size,
			game.medkit_equipped, game.medkit_pending, game.healing_left, warning_text, _warning_entry, drop_off_text]
	if now != _shown or animating or _phase_for <= CLOSE + 0.1:
		_shown = now
		queue_redraw()


func _update_warning() -> void:
	var previous := warning_text
	match game.outside.own:
		game.outside.WARNED:
			warning_text = "Get back inside: marked in %d" % maxi(1, ceili(game.outside.own_left))
		game.outside.MARKED:
			warning_text = "You are marked: attackers can see you"
		_:
			warning_text = "You are marked: defenders can see you" if game.packages.is_marked(game.session.me()) else ""
	if (not previous and warning_text) or (previous.begins_with("Get") and warning_text.begins_with("You")):
		if _warning_tween:
			_warning_tween.kill()
		_warning_entry = 0.0
		_warning_tween = HudLook.motion(self, 0.24, func(t: float) -> void: _warning_entry = t)


func _update_drop_off() -> void:
	var left := game.packages.drop_off_left(game.session.me()) if game.phase == MatchRules.FIGHT else -1.0
	drop_off_text = "" if left < 0.0 else "Stay here: dropping off   %.1f s" % left if game.time_left >= left else "The time runs out first: %.1f s" % game.time_left


func _draw() -> void:
	if game == null or not game.is_on():
		return
	var zoom := HudLook.ui_scale(size)
	var bounds := size / zoom
	HudLook.layout(self, Vector2.ZERO, Vector2.ONE * zoom)
	_draw_clock(bounds.x / 2.0)
	_draw_vitals(bounds.y)
	_draw_messages(bounds)
	if drop_off_text:
		_draw_drop_off(bounds)
	if _treatment_entry > 0.0:
		_draw_treatment(bounds)


func _draw_clock(middle: float) -> void:
	var title: String = {MatchRules.WAITING: "WAITING", MatchRules.COUNTDOWN: "GET READY", MatchRules.LOOTING: "PREPARATION", MatchRules.FIGHT: "ASSAULT", MatchRules.OVER: "ROUND OVER"}[game.phase]
	var left := maxi(0, ceili(game.time_left))
	var critical := game.phase == MatchRules.FIGHT and left <= WARN
	var color := BAD if critical else HudLook.ENAMEL
	var clock_y := 9.0 - (1.0 - _phase_entry) * 5.0
	HudLook.plate(self, Rect2(middle - 150, clock_y, 300, 54), 0.53)
	HudLook.write(self, Vector2(middle, clock_y + 16), title, 13, color, HORIZONTAL_ALIGNMENT_CENTER, false)
	HudLook.write(self, Vector2(middle, clock_y + 46), "%d:%02d" % [left / 60, left % 60] if game.phase != MatchRules.WAITING else "–:––", 32, BAD if critical else HudLook.PAPER, HORIZONTAL_ALIGNMENT_CENTER, false)
	for team in 2:
		var x := middle + (-99 if team == 0 else 99)
		var alive := game.alive(team)
		var team_color := HudLook.RED if team == 0 else HudLook.ENAMEL
		if team == game.my_team():
			draw_circle(Vector2(x - 43, clock_y + 16), 2.5, team_color, true, -1.0, true)
		HudLook.write(self, Vector2(x, clock_y + 20), SIDES[team].to_upper(), 13, team_color, HORIZONTAL_ALIGNMENT_CENTER, false)
		HudLook.write(self, Vector2(x, clock_y + 44), str(alive), 22, HudLook.PAPER, HORIZONTAL_ALIGNMENT_CENTER, false)
		var roster := maxi(1, game.teams.values().count(team))
		HudLook.ticks(self, Rect2(x - 37, clock_y + 48, 74, 2), float(alive) / roster, team_color, mini(16, roster))
	var note: String = {MatchRules.WAITING: "Waiting for everyone to load", MatchRules.COUNTDOWN: "Get ready",
			MatchRules.LOOTING: "Scout outside and listen for the beeping" if game.scouting() else "Search the house",
			MatchRules.FIGHT: "Attackers are coming" if game.my_team() == 1 else "Eliminate the defenders", MatchRules.OVER: "Next round"}[game.phase]
	var fade := 1.0 if game.phase == MatchRules.WAITING else clampf(CLOSE - _phase_for, 0.0, 1.0)
	if fade > 0.0:
		HudLook.write(self, Vector2(middle, clock_y + 72), note, 15, Color(HudLook.PAPER, fade * _phase_entry), HORIZONTAL_ALIGNMENT_CENTER)


func _draw_vitals(bottom: float) -> void:
	var at := Vector2(HudLook.EDGE, bottom - HudLook.EDGE - 62)
	var color := BAD if game.vitals.health < 35 else HudLook.PAPER
	HudLook.plate(self, Rect2(at, Vector2(216, 62)), 0.52)
	draw_rect(Rect2(at + Vector2(13, 24), Vector2(21, 7)), HudLook.RED)
	draw_rect(Rect2(at + Vector2(20, 17), Vector2(7, 21)), HudLook.RED)
	HudLook.write(self, at + Vector2(42, 39), str(ceili(game.vitals.health)), 34, color, HORIZONTAL_ALIGNMENT_LEFT, false)
	HudLook.ticks(self, Rect2(at + Vector2(14, 49), Vector2(92, 4)), _health_shown / 100.0, color, 10)
	for i in 2:
		var worn := at + Vector2(124 + i * 45, 7)
		HudLook.armor(self, Rect2(worn, Vector2(28, 28)), i == 0, _armor[i])
		HudLook.write(self, worn + Vector2(14, 45), "%d%%" % ceili(_armor[i] * 100), 14, HudLook.MUTED, HORIZONTAL_ALIGNMENT_CENTER, false)


func _armor_share() -> Vector2:
	return Vector2(game.vitals.helmet / Vitals.full(-1), game.vitals.vest / Vitals.full(game.vitals.vest_kind) if game.vitals.vest > 0.0 else 0.0)


func _draw_messages(bounds: Vector2) -> void:
	var mid := bounds.x / 2.0
	if _big_left > 0.0:
		var opacity := minf(_banner_entry, _big_left * 2.6)
		var y := 103.0 - (1.0 - _banner_entry) * 10.0
		HudLook.write(self, Vector2(mid, y + 24), banner_title, 33, Color(HudLook.PAPER, opacity), HORIZONTAL_ALIGNMENT_CENTER)
		HudLook.write(self, Vector2(mid, y + 48), HudLook.fit(_subtitle, 17, bounds.x - 100), 17, Color(HudLook.PAPER, opacity * 0.92), HORIZONTAL_ALIGNMENT_CENTER)
		if _goal:
			HudLook.write(self, Vector2(mid, y + 74), _goal, 17, Color(HudLook.BRASS, opacity), HORIZONTAL_ALIGNMENT_CENTER)
	if warning_text:
		var y := 176.0 - (1.0 - _warning_entry) * 9.0
		draw_style_box(HudLook.style(Color(HudLook.DARK, 0.68 * _warning_entry), Color(BAD, _warning_entry * 0.75)), Rect2(mid - 190, y, 380, 33))
		HudLook.write(self, Vector2(mid, y + 22), warning_text, 15, Color(BAD, _warning_entry), HORIZONTAL_ALIGNMENT_CENTER, false)
	var max_width := minf(340.0, maxf(115.0, mid - 184.0))
	for i in _lines.size():
		var line := _lines[i]
		var text := HudLook.fit(line.text, 15, max_width - 24)
		var width := HudLook.font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 24
		var x: float = bounds.x - HudLook.EDGE - width + (1.0 - line.entry) * 16.0
		var y: float = 18.0 + i * 29.0 - line.offset
		var fade: float = minf(line.entry, line.left * 2.6)
		draw_style_box(HudLook.style(Color(HudLook.DARK, 0.56 * fade), Color(HudLook.LINE, fade)), Rect2(x, y, width, 25))
		HudLook.write(self, Vector2(x + 12, y + 17), text, 15, Color(HudLook.PAPER, fade), HORIZONTAL_ALIGNMENT_LEFT, false)


## A bar that fills while a package is dropped off, red when the round will end before.
func _draw_drop_off(bounds: Vector2) -> void:
	var at := Vector2(bounds.x / 2 - 170, bounds.y - 204)
	var left := maxf(0.0, game.packages.drop_off_left(game.session.me()))
	var color := BAD if game.time_left < left else HudLook.BRASS
	draw_style_box(HudLook.style(Color(HudLook.DARK, 0.68), Color(color, 0.75)), Rect2(at, Vector2(340, 52)))
	HudLook.write(self, at + Vector2(170, 25), drop_off_text, 16, BAD if game.time_left < left else HudLook.PAPER, HORIZONTAL_ALIGNMENT_CENTER, false)
	HudLook.ticks(self, Rect2(at + Vector2(14, 38), Vector2(312, 5)), 1.0 - left / game.packages.DROP_OFF, color, 18)


func _draw_treatment(bounds: Vector2) -> void:
	var at := Vector2(bounds.x / 2 - 153, bounds.y - 132 + (1.0 - _treatment_entry) * 16.0)
	var active := game.healing_left > 0
	var title := "Full health" if game.vitals.health >= 100 else "%s to treat" % Settings.label_for("Click")
	if active:
		title = "Treating   %.1f s" % game.healing_left
	elif game.medkit_pending:
		title = "Waiting for host…"
	draw_style_box(HudLook.style(Color(HudLook.DARK, 0.66 * _treatment_entry), Color(HudLook.BRASS, 0.65 * _treatment_entry)), Rect2(at, Vector2(306, 59)))
	HudLook.icon(self, "medkit", Rect2(at + Vector2(10, 8), Vector2(32, 27)), _treatment_entry)
	HudLook.write(self, at + Vector2(50, 32), title, 17, Color(HudLook.PAPER, _treatment_entry), HORIZONTAL_ALIGNMENT_LEFT, false)
	var action := "Cancel" if active or game.medkit_pending else "Put away"
	HudLook.write(self, at + Vector2(293, 31), "%s  %s" % [Settings.label_for("H"), action], 14, Color(HudLook.BRASS, _treatment_entry), HORIZONTAL_ALIGNMENT_RIGHT, false)
	if active:
		HudLook.ticks(self, Rect2(at + Vector2(13, 45), Vector2(280, 4)), 1.0 - game.healing_left / (Match.HEAL.x / Match.HEAL.y), HudLook.BRASS, 18)


func _on_phase(now: int) -> void:
	_phase_for = 0.0
	if _phase_tween:
		_phase_tween.kill()
	_phase_tween = HudLook.motion(self, 0.27, func(t: float) -> void:
		_phase_entry = t
		queue_redraw())
	var attacks := game.my_team() == 0
	var goal := "Find a beeping package and bring it back to your start." if attacks else "Don't let the attackers carry off a package."
	match now:
		MatchRules.WAITING, MatchRules.COUNTDOWN:
			if attacks:
				say(Gear.role_of(game.role).title, "You attack. " + _list(game.pack), 9.0, goal)
			else:
				say("Defend the house", "You have no weapon yet. Search drawers, wardrobes and boxes.", 9.0, goal)
		MatchRules.LOOTING:
			if attacks:
				var text := "Plant charges now. Detonate when the barriers drop." if game.has_item("strip") or game.has_item("charge") else "Choose an entry point. The barriers drop in %d seconds." % ceili(game.time_left)
				say("Scout the house", text, BIG_FOR, goal)
			else:
				say("Find a weapon", "The attackers come in %d seconds." % ceili(game.time_left), BIG_FOR, goal)
		MatchRules.FIGHT:
			say("Go!" if attacks else "They are coming")
		MatchRules.OVER:
			var won := game.winner == game.my_team()
			var why: String = {MatchRules.KILLED: "Every defender is down." if game.winner == 0 else "Every attacker is down.",
					MatchRules.TIME: "The time is up.", MatchRules.LEFT: "The other side has left.", MatchRules.DELIVERED: "The attackers got away with a package."}.get(game.how, "")
			var mine := game.my_team()
			say("%s win" % SIDES[game.winner], "%s  %s   %d : %d" % [why, "Your team won this round." if won else "Your team lost this round.", game.session.score[mine], game.session.score[1 - mine]], 20.0)


static func _list(pack: Gear.Pack) -> String:
	var parts := []
	for gun in pack.guns:
		parts.append("%s with %d magazines" % [Gear.title_of(gun), pack.magazines.get(gun, []).size() + 1])
	if pack.helmet:
		parts.append("helmet")
	if pack.vest:
		parts.append(["", "light vest", "heavy vest"][pack.vest])
	for item: String in pack.items:
		parts.append("%d x %s" % [pack.items[item], Gear.title_of(item).to_lower()])
	return ", ".join(parts)


func _on_death(id: int, by: int) -> void:
	if id == by or by == 0:
		tell("%s died" % game.name_of(id))
	else:
		tell("%s killed %s" % [game.name_of(by), game.name_of(id)])
	if id == game.session.me() and game.phase != MatchRules.OVER:
		say("You are down", "Click to watch the others of your team")


func _animate_pause() -> void:
	if not pause.visible:
		return
	if _pause_tween:
		_pause_tween.kill()
	pause.modulate.a = 0.0
	_pause_tween = HudLook.motion(self, 0.25, func(t: float) -> void:
		pause.modulate.a = t
		pause.pivot_offset = pause.size / 2
		pause.scale = Vector2.ONE * lerpf(0.96, 1.0, t), Tween.TRANS_QUART)


func _make_pause() -> Control:
	var back := PanelContainer.new()
	var look := HudLook.style(Color(HudLook.DARK, 0.82), HudLook.LINE)
	look.set_content_margin_all(28)
	back.add_theme_stylebox_override("panel", look)
	back.set_anchors_and_offsets_preset(PRESET_CENTER)
	back.grow_horizontal = GROW_DIRECTION_BOTH
	back.grow_vertical = GROW_DIRECTION_BOTH
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 14)
	back.add_child(rows)
	rows.add_child(UseHint.words("Match menu", 1.0, 26))
	for one: Array in [["Back to the game", "resume"], ["Settings", "settings"], ["Return everyone to lobby", "lobby"], ["Leave to the menu", "leave"], ["Quit", "quit"]]:
		var button := Button.new()
		button.text = one[0]
		button.name = one[1]
		button.visible = button.name != "lobby"
		button.focus_mode = FOCUS_NONE # space and enter belong to the game
		button.add_theme_font_size_override("font_size", 22)
		button.custom_minimum_size.y = 42
		button.add_theme_stylebox_override("normal", HudLook.style(HudLook.SURFACE, HudLook.LINE))
		button.add_theme_stylebox_override("hover", HudLook.style(HudLook.SURFACE.lightened(0.12), HudLook.ENAMEL))
		button.add_theme_stylebox_override("pressed", HudLook.style(HudLook.SURFACE.lightened(0.18), HudLook.BRASS))
		button.mouse_entered.connect(func() -> void:
			button.modulate.a = 0.75
			button.create_tween().tween_property(button, "modulate:a", 1.0, 0.17))
		rows.add_child(button)
	back.hide()
	return back


func button(which: String) -> Button:
	return pause.find_child(which, true, false)
