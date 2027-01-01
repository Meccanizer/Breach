class_name RoundHud
extends Control
## What one needs to know in a round: the clock, who is left, health, armor, what is in the pockets, and what just happened.
## Hidden in free play. Esc opens the way out.

const SIDES: Array[String] = ["Attackers", "Defenders"]
const BIG_FOR := 4.5 ## seconds the large words stay
const FEED_FOR := 6.0
const MOST_FEED := 5
const WARN := 10.0 ## seconds left from which the clock is red
const BAD := Color(0.95, 0.42, 0.3)
const TOP := Vector2(132, 52) ## the plate with the clock
const LOW := Vector2(300, 118) ## and the one with health and armor
const FAR := 28.0 ## from the edge of the screen
const CLOSE := 14.0 ## seconds a line about what happens now stays below the clock
const HURT_FADE := 1.6 ## per second

var game: Match
var clock: Label
var what_now: Label
var health: Label
var big: Label
var small: Label
var warning: Label ## to a defender who is outside
var feed: Label
var hurt: ColorRect
var pause: Control

var _big_left := 0.0
var _lines: Array = [] ## [text, seconds left]
var _hurt := 0.0
var _shown := [] ## what is drawn now
var _phase_for := 0.0 ## seconds since it began


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	hurt = ColorRect.new()
	hurt.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	hurt.mouse_filter = MOUSE_FILTER_IGNORE
	var red := ShaderMaterial.new()
	red.shader = load("res://shaders/hurt.gdshader")
	hurt.material = red
	add_child(hurt)
	clock = _label(38, PRESET_CENTER_TOP, Rect2(-100, 14, 200, TOP.y), HORIZONTAL_ALIGNMENT_CENTER)
	clock.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	what_now = _label(18, PRESET_CENTER_TOP, Rect2(-300, 84, 600, 26), HORIZONTAL_ALIGNMENT_CENTER)
	health = _label(58, PRESET_BOTTOM_LEFT, Rect2(FAR + 18, -FAR - 92, 130, 70), HORIZONTAL_ALIGNMENT_LEFT)
	big = _label(44, PRESET_CENTER_TOP, Rect2(-700, 120, 1400, 56), HORIZONTAL_ALIGNMENT_CENTER)
	small = _label(22, PRESET_CENTER_TOP, Rect2(-700, 168, 1400, 60), HORIZONTAL_ALIGNMENT_CENTER)
	warning = _label(34, PRESET_CENTER_TOP, Rect2(-700, 236, 1400, 44), HORIZONTAL_ALIGNMENT_CENTER)
	warning.add_theme_color_override("font_color", BAD)
	feed = _label(18, PRESET_TOP_RIGHT, Rect2(-600 - FAR, 16, 600, 160), HORIZONTAL_ALIGNMENT_RIGHT)
	pause = _make_pause()
	add_child(pause)


func watch(what: Match) -> void:
	game = what
	for part: Control in [clock, what_now, health, big, small, feed, warning]:
		part.visible = game.is_on()
	visible = game.is_on()
	if not game.is_on():
		return
	Settings.bindings_changed.connect(queue_redraw)
	game.phase_began.connect(_on_phase)
	game.someone_died.connect(_on_death)
	game.was_hurt.connect(func(id: int, lost: float, _zone: int, _at: Vector3, _way: Vector3) -> void:
		if id == game.session.me():
			_hurt = clampf(_hurt + 0.25 + lost / 60.0, 0.0, 1.0))
	game.carries_changed.connect(_show_health)
	game.told.connect(tell)
	_show_health()
	_on_phase(game.phase)


## A line in the corner for a few seconds.
func tell(text: String) -> void:
	_lines.append([text, FEED_FOR])
	while _lines.size() > MOST_FEED:
		_lines.pop_front()


func say(title: String, below := "", seconds := BIG_FOR) -> void:
	big.text = title
	small.text = below
	_big_left = seconds


func _process(delta: float) -> void:
	_hurt = move_toward(_hurt, 0.0, delta * HURT_FADE * maxf(_hurt, 0.2))
	hurt.visible = _hurt > 0
	hurt.material.set_shader_parameter("amount", _hurt)
	if game == null or not game.is_on():
		return
	var seconds := ceili(game.time_left)
	clock.text = "%d:%02d" % [seconds / 60, seconds % 60] if game.phase != MatchRules.WAITING else ""
	clock.modulate = BAD if game.phase == MatchRules.FIGHT and game.time_left <= WARN else Color.WHITE
	what_now.text = {MatchRules.WAITING: "Waiting for everyone to load", MatchRules.COUNTDOWN: "Get ready", MatchRules.LOOTING: "Scout outside" if game.scouting() else "Search the house",
			MatchRules.FIGHT: "Attackers are coming" if game.my_team() == 1 else "Kill every defender before time runs out", MatchRules.OVER: "Next round"}[game.phase]
	match game.outside.own:
		game.outside.WARNED:
			warning.text = "Get back inside: marked in %d" % maxi(1, ceili(game.outside.own_left))
		game.outside.MARKED:
			warning.text = "You are marked: attackers can see you"
		_:
			warning.text = ""
	_phase_for += delta
	what_now.modulate.a = 1.0 if game.phase == MatchRules.WAITING else clampf(CLOSE - _phase_for, 0.0, 1.0)
	var now := [game.alive(0), game.alive(1), game.vitals.health, game.vitals.helmet, game.vitals.vest, game.vitals.vest_kind, clock.text == "", size,
			game.medkit_equipped, game.medkit_pending, game.healing_left]
	if now != _shown:
		_shown = now
		queue_redraw()
	_big_left -= delta
	var fade := clampf(_big_left * 2.0, 0.0, 1.0)
	big.modulate.a = fade
	small.modulate.a = fade
	for line: Array in _lines.duplicate():
		line[1] -= delta
		if line[1] <= 0:
			_lines.erase(line)
	feed.text = "\n".join(_lines.map(func(line: Array) -> String: return line[0]))


## The plates behind the clock and the health, one mark for everybody who is still alive, and what is worn.
func _draw() -> void:
	if game == null or not game.is_on():
		return
	if game.medkit_equipped:
		_draw_treatment()
	var middle := size.x / 2
	if clock.text:
		HudLook.plate(self, Rect2(middle - TOP.x / 2, 14, TOP.x, TOP.y), Vector2(-14, 14))
		HudLook.bar(self, Rect2(middle - TOP.x / 2, 14 + TOP.y, TOP.x, 3), HudLook.RED)
	for team in 2:
		var side := -1.0 if team == 0 else 1.0
		var all: int = game.teams.values().count(team)
		var mine := game.my_team() == team
		for i in all:
			var at := Rect2(middle + side * (TOP.x / 2 + 30 + i * 15) - 5, 26, 10, 26)
			if i < game.alive(team):
				HudLook.bar(self, at, HudLook.RED if team == 0 else HudLook.PAPER, side * 7)
			else:
				HudLook.bar(self, Rect2(at.position + Vector2(0, 22), Vector2(10, 4)), Color(HudLook.PAPER, 0.35), side)
		if mine and all:
			HudLook.write(self, Vector2(middle + side * (TOP.x / 2 + 24), 72), "Your team", 14, Color(HudLook.PAPER, 0.8), HORIZONTAL_ALIGNMENT_RIGHT if team == 0 else HORIZONTAL_ALIGNMENT_LEFT)
	var corner := Vector2(FAR, size.y - FAR - LOW.y)
	var lean := LOW.y * HudLook.SLANT
	HudLook.plate(self, Rect2(corner, LOW), Vector2(0, -lean))
	HudLook.bar(self, Rect2(corner + Vector2(LOW.x, 0), Vector2(7, LOW.y)), HudLook.RED, -lean)
	HudLook.write(self, corner + Vector2(20, 22), "ЗДОРОВЬЕ", 13, Color(HudLook.BRASS, 0.9))
	for i in 10: # like the marks on a gauge
		var full: bool = game.vitals.health > i * 10
		HudLook.bar(self, Rect2(corner + Vector2(20 + i * 12, 98), Vector2(8, 8)), (BAD if game.vitals.health < 35 else HudLook.PAPER) if full else Color(HudLook.PAPER, 0.2), -2)
	var worn := corner + Vector2(152, 40)
	HudLook.armor(self, Rect2(worn, Vector2(38, 38)), true, game.vitals.helmet / Vitals.full(-1))
	HudLook.armor(self, Rect2(worn + Vector2(52, 0), Vector2(38, 38)), false, game.vitals.vest / Vitals.full(game.vitals.vest_kind) if game.vitals.vest > 0 else 0.0)


func _draw_treatment() -> void:
	var at := Vector2(size.x / 2 - 238, size.y - 158)
	var active := game.healing_left > 0
	var title := "Full health" if game.vitals.health >= 100 else "%s to treat" % Settings.label_for("Click")
	if active:
		title = "Treating   %.1f s" % game.healing_left
	elif game.medkit_pending:
		title = "Waiting for host…"
	HudLook.plate(self, Rect2(at, Vector2(476, 72 if active else 48)), Vector2.ZERO, 0.90)
	HudLook.bar(self, Rect2(at, Vector2(6, 72 if active else 48)), HudLook.RED)
	HudLook.write(self, at + Vector2(20, 32), title, 23)
	var action := "Cancel" if active or game.medkit_pending else "Put away"
	HudLook.write(self, at + Vector2(456, 31), "%s  %s" % [Settings.label_for("H"), action], 18, HudLook.BRASS, HORIZONTAL_ALIGNMENT_RIGHT)
	if active:
		var bar := Rect2(at + Vector2(20, 47), Vector2(436, 11))
		draw_rect(bar, Color(HudLook.PAPER, 0.22))
		bar.size.x *= clampf(1.0 - game.healing_left / (Match.HEAL.x / Match.HEAL.y), 0.0, 1.0)
		draw_rect(bar, HudLook.BRASS)


func _on_phase(now: int) -> void:
	_phase_for = 0.0
	var attacks := game.my_team() == 0
	match now:
		MatchRules.WAITING, MatchRules.COUNTDOWN:
			if attacks:
				var about: Dictionary = Gear.ROLES[game.role]
				say(about.title, "You attack. " + _list(game.pack), 9.0)
			else:
				say("Defend the house", "You have no weapon yet. Search drawers, wardrobes and boxes.", 9.0)
		MatchRules.LOOTING:
			if attacks:
				var text := "Plant charges now. Detonate when the barriers drop." if game.has_item("strip") or game.has_item("charge") else "Choose an entry point. The barriers drop in %d seconds." % ceili(game.time_left)
				say("Scout the house", text)
			else:
				say("Find a weapon", "The attackers come in %d seconds." % ceili(game.time_left))
		MatchRules.FIGHT:
			say("Go!" if attacks else "They are coming")
		MatchRules.OVER:
			var won := game.winner == game.my_team()
			var why: String = {MatchRules.KILLED: "Every defender is down." if game.winner == 0 else "Every attacker is down.",
					MatchRules.TIME: "The time is up.", MatchRules.LEFT: "The other side has left."}.get(game.how, "")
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


func _show_health() -> void:
	health.text = str(ceili(game.vitals.health))
	health.modulate = BAD if game.vitals.health < 35 else Color.WHITE


func _label(font_size: int, corner: int, at: Rect2, side: int) -> Label:
	var label := UseHint.words("", 1.0, font_size)
	label.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.04, 0.75))
	label.add_theme_constant_override("outline_size", 8)
	label.set_anchors_and_offsets_preset(corner)
	label.offset_left = at.position.x
	label.offset_top = at.position.y
	label.offset_right = at.end.x
	label.offset_bottom = at.end.y
	label.horizontal_alignment = side
	label.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(label)
	return label


# --- the way out ---

func _make_pause() -> Control:
	var back := PanelContainer.new()
	var look := StyleBoxFlat.new()
	look.bg_color = Color(0.07, 0.07, 0.06, 0.85)
	look.set_content_margin_all(28)
	back.add_theme_stylebox_override("panel", look)
	back.set_anchors_and_offsets_preset(PRESET_CENTER)
	back.grow_horizontal = GROW_DIRECTION_BOTH
	back.grow_vertical = GROW_DIRECTION_BOTH
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 14)
	back.add_child(rows)
	rows.add_child(UseHint.words("The game goes on", 1.0, 26))
	for one: Array in [["Back to the game", "resume"], ["Settings", "settings"], ["Return everyone to lobby", "lobby"], ["Leave to the menu", "leave"], ["Quit", "quit"]]:
		var button := Button.new()
		button.text = one[0]
		button.name = one[1]
		button.visible = button.name != "lobby"
		button.focus_mode = FOCUS_NONE # space and enter belong to the game
		button.add_theme_font_size_override("font_size", 22)
		rows.add_child(button)
	back.hide()
	return back


func button(which: String) -> Button:
	return pause.find_child(which, true, false)
