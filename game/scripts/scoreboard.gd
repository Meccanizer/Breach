extends RefCounted
## Up to 32 players fit at once. The active round owns team assignments
## until the next spawn, including after someone requests a side change.
const WIDTH := 680.0
const COLUMNS := [475, 549, 630]
const HEADERS := ["Kills", "Deaths", "Assists"]
var rect := Rect2()
var sliders := {}


func draw(view: Control, game: Match, bounds: Vector2, entry := 1.0, scale := 1.0) -> void:
	var active := []
	var session := game.session
	var sides := [[], []]
	var count := 0
	for id: int in session.players:
		var person: Dictionary = session.players[id]
		if person.get("here", true):
			sides[game.teams.get(id, person.team)].append(id)
			count += 1
	var row := minf(39, floorf((bounds.y - 230) / maxi(1, count)))
	var x := (bounds.x - WIDTH) / 2 if game.is_dead() else bounds.x - WIDTH - HudLook.EDGE + (1.0 - entry) * 18.0
	rect = Rect2(x, 104, WIDTH, 132 + row * count)
	HudLook.panel(view, rect, HudLook.ENAMEL)
	HudLook.write(view, Vector2(x + 18, 139), "SCOREBOARD", 24, HudLook.PAPER, HORIZONTAL_ALIGNMENT_LEFT, false)
	HudLook.write(view, Vector2(x + WIDTH - 18, 137), "Round %d   ·   %s" % [session.round.number, Settings.label_for("Tab")], 15, HudLook.MUTED, HORIZONTAL_ALIGNMENT_RIGHT, false)
	HudLook.write(view, Vector2(x + 187, 138), "СЧЁТ", 15, HudLook.BRASS, HORIZONTAL_ALIGNMENT_LEFT, false)
	var y := 151.0
	for team in 2:
		var ids: Array = sides[team]
		ids.sort()
		HudLook.cell(view, Rect2(x + 8, y, WIDTH - 16, 33))
		view.draw_rect(Rect2(x + 8, y + 7, 2, 19), HudLook.RED if team == 0 else HudLook.ENAMEL)
		HudLook.write(view, Vector2(x + 22, y + 25), "%s   ·   %d" % [RoundHud.SIDES[team], session.score[team]], 21)
		HudLook.write(view, Vector2(x + 303, y + 24), "Voice", 17, HudLook.PAPER, HORIZONTAL_ALIGNMENT_CENTER)
		for col in 3:
			HudLook.write(view, Vector2(x + COLUMNS[col], y + 24), HEADERS[col], 17, HudLook.PAPER, HORIZONTAL_ALIGNMENT_CENTER)
		y += 36
		for id: int in ids:
			var mine: bool = id == session.me()
			var status := "Waiting" if not game.teams.has(id) else "Dead" if game.is_dead(id) else ""
			var color := HudLook.BRASS if mine else Color(HudLook.PAPER, 0.73 if status else 1.0)
			if mine:
				view.draw_rect(Rect2(x + 9, y, WIDTH - 18, row), Color(HudLook.BRASS, 0.13))
			var line := y + floorf(row / 2) + 6
			var player_name: String = session.players[id].name
			var suffix := " (you)" if mine else ""
			var font_size := mini(21, int(row) - 5)
			var width := 210
			var end := suffix
			while player_name and HudLook.font().get_string_size(player_name + end, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width:
				player_name = player_name.left(-1)
				end = "…" + suffix
			HudLook.write(view, Vector2(x + 22, line), player_name + end, font_size, color)
			HudLook.write(view, Vector2(x + 438, line), status, 16, HudLook.PAPER, HORIZONTAL_ALIGNMENT_RIGHT)
			if not mine:
				active.append(id)
				if not sliders.has(id):
					var slider := HSlider.new()
					slider.name = "PlayerVolume%d" % id
					slider.max_value = 200
					slider.step = 5
					slider.value = VoiceChat.player_volume(id)
					slider.value_changed.connect(func(value: float) -> void: VoiceChat.set_player_volume(id, value))
					view.add_child(slider)
					sliders[id] = slider
				var slider: HSlider = sliders[id]
				slider.position = Vector2(x + 253, y + (row - 20) / 2) * scale
				slider.size = Vector2(100, 20) * scale
				slider.tooltip_text = "%s voice: %d%% (0 mutes)" % [session.players[id].name, slider.value]
				slider.show()
			var stats: Dictionary = session.stats.get(id, session.NO_SCORE)
			for col in 3:
				HudLook.write(view, Vector2(x + COLUMNS[col], line), str(stats[HEADERS[col].to_lower()]), font_size, color, HORIZONTAL_ALIGNMENT_CENTER)
			y += row
	for id: int in sliders.keys():
		if id not in active:
			sliders[id].queue_free()
			sliders.erase(id)
