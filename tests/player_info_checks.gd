extends SceneTree
## godot --headless --path game --script ../tests/player_info_checks.gd
var failed := false


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	if not ok:
		failed = true
		push_error(what)


func run() -> void:
	var session = root.get_node("Session")
	session.changes_scene = false
	for id in range(1, 8):
		session.players[id] = {"name": str(id), "team": int(id >= 5)}
	session.begin_round()
	for id in [1, 2, 2, 3, 4, 5, 6]:
		session.record_damage(5, id, 2, false, MatchRules.FIGHT)
	session._on_left(4)
	session._set_team(3, 1) # next round only
	for repeat in 2:
		session.record_damage(5, 1, 10, true, MatchRules.FIGHT)
	check(session.stats[5].deaths == 1 and session.stats[1].kills == 1 and session.stats[1].assists == 0, "Duplicate death or killer assisted")
	check(session.stats[2].assists == 1 and session.stats[3].assists == 1 and not session.stats.has(4), "One assist for each connected contributor")
	check(session.stats[5].assists == 0 and session.stats[6].assists == 0, "No self or friendly assists")
	session.record_damage(6, 1, 5, false, MatchRules.FIGHT)
	session.record_damage(6, 7, 100, true, MatchRules.FIGHT)
	session.record_damage(7, 7, 100, true, MatchRules.FIGHT)
	check(session.stats[6].deaths == 1 and session.stats[7].deaths == 1 and session.stats[7].kills == 0 and session.stats[1].assists == 0, "Friendly or self kill credit")
	session.record_damage(2, 6, 1, false, MatchRules.FIGHT)
	session.record_damage(2, 7, 50, true, MatchRules.OVER)
	check(session.stats[2].deaths == 0, "Post-round combat")
	session.begin_round(false, true)
	session.record_damage(2, 3, 100, true, MatchRules.FIGHT)
	check(session.stats[3].kills == 1 and session.stats[3].assists == 1 and session.stats[6].assists == 0, "Teams update and life history clears")
	session.to_lobby()
	session.begin_round()
	check(session.stats[3] == session.NO_SCORE, "Fresh match")
	session.leave()
	var house = load("res://scenes/break_in.tscn").instantiate()
	var watch = load("res://scripts/outside_watch.gd").new()
	watch.setup(house)
	for point in [Vector3(4, -3.2, -12), Vector3(-3, 0, -9), Vector3(17, 1.7, -4), Vector3(12, 3.55, -4), Vector3(30, 0, -4)]:
		check(watch.inside(point), "Indoor point " + str(point))
	for point in [Vector3(-3, 3.55, -9), Vector3(30, 3.55, -4), Vector3(5, -1.6, -19.65), Vector3(12, 6.975, -4), Vector3(12, 8, -4)]:
		check(not watch.inside(point), "Outdoor point " + str(point))
	var exits := 0
	for opening: Dictionary in house.get_meta("openings").values():
		if "yard" in opening.rooms or "balcony" in opening.rooms:
			var offset: Vector3 = opening.way.normalized() * 0.45
			check(watch.inside(opening.at + offset) != watch.inside(opening.at - offset), "Exit " + str(opening))
			exits += 1
	check(exits > 0, "House has external openings")
	var yard := Vector3(45, 0, 10)
	var indoor := Vector3(12, 0, -4)
	for id in [2, 3]:
		check(watch.advance(id, yard, 2.9) == 0, "No reveal at 2.9s")
	check(watch.advance(2, indoor, 0) == 0 and not watch.elapsed.has(2), "Brief re-entry")
	check(watch.advance(3, yard, 0.1) == 1 and watch.advance(3, yard, 1) == 0, "Single reveal at 3s")
	check(watch.advance(2, yard, 2.9) == 0 and watch.advance(2, yard, 0.1) == 1, "New full timer")
	check(watch.advance(3, indoor, 0) == -1, "Immediate concealment")
	watch.marked[2] = true
	watch.forget(2)
	check(watch.marked.is_empty() and watch.elapsed.is_empty(), "Death or disconnect clears marker")
	for tick in 180:
		check(watch.advance(3, yard, 1.0 / 60) == int(tick == 179), "60 Hz reveal at tick 180")
	watch.clear()
	check(watch.elapsed.is_empty(), "Phase reset")
	house.free()
	print("Scoring and boundary checks ", "failed" if failed else "passed", " (", exits, " openings)")
	quit(int(failed))
