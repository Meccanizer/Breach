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
	warnings(house)
	house.free()
	print("Scoring and boundary checks ", "failed" if failed else "passed", " (", exits, " openings)")
	quit(int(failed))


## Team alerts and personal warnings, here the host's own player (1) and a guest (2); 3 defends too, 4 and 5 attack.
func warnings(house: Node3D) -> void:
	var stub := GDScript.new()
	stub.source_code = """extends Node
const ATTACKERS := 0
const DEFENDERS := 1
var players := {1: {}, 2: {}, 3: {}, 4: {}, 5: {}}
var said := []
func me() -> int:
	return 1
func tell(to: int, what: StringName, about: Array, _surely := true) -> void:
	said.append([to, what, about])
"""
	stub.reload()
	var session: Node = stub.new()
	var game = load("res://scripts/match.gd").new()
	game.session = session
	game.teams = {1: 1, 2: 1, 3: 1, 4: 0, 5: 0}
	game.phase = MatchRules.FIGHT
	game._host = true
	game._on = true
	var watch = game.outside
	watch.setup(house)
	var yard := Vector3(45, 0, 10)
	var indoor := Vector3(12, 0, -4)
	var alerts: Array[String] = []
	game.told.connect(func(text: String) -> void: alerts.append(text))
	# the guest
	watch.observe(game, 2, indoor, 1.0)
	check(session.said.is_empty(), "Nothing to tell inside")
	watch.observe(game, 2, yard, 0.0)
	check(session.said == [[2, &"defender_outside", []], [3, &"defender_outside", []], [2, &"exposed", [watch.WARNED, 3.0]]], "Immediate generic alert to defenders plus personal timer: " + str(session.said))
	check(alerts == ["A defender is outside"], "Host defender receives teammate exit alert")
	session.said.clear()
	watch.observe(game, 2, yard, 2.0)
	check(session.said.is_empty() and alerts.size() == 1, "No repeated alerts while outside")
	watch.observe(game, 2, indoor, 0.0)
	check(session.said == [[2, &"exposed", [watch.SAFE, 0.0]]], "Cleared on brief re-entry: " + str(session.said))
	session.said.clear()
	watch.observe(game, 2, yard, 0.0)
	check(alerts.size() == 2 and session.said.size() == 3, "Re-entry resets immediate team alert")
	session.said.clear()
	watch.observe(game, 2, yard, 3.0)
	var to_defender: Array = session.said.filter(func(one: Array) -> bool: return one[1] == &"exposed")
	var to_attackers: Array = session.said.filter(func(one: Array) -> bool: return one[1] == &"outside")
	check(to_defender == [[2, &"exposed", [watch.MARKED, 0.0]]], "Marked, told to that guest alone: " + str(to_defender))
	check(to_attackers.map(func(one: Array) -> int: return one[0]) == [4, 5] and session.said.size() == 3, "Attackers hear the mark, nobody else")
	check(watch.own == watch.SAFE, "The host's own player is not told about the guest")
	session.said.clear()
	watch.observe(game, 2, indoor, 0.0)
	check(session.said.filter(func(one: Array) -> bool: return one[1] == &"exposed") == [[2, &"exposed", [watch.SAFE, 0.0]]], "Cleared after a mark")
	session.said.clear()
	# the host's own player
	watch.observe(game, 1, yard, 0.0)
	check(watch.own == watch.WARNED and watch.own_left == 3.0 and session.said == [[2, &"defender_outside", []], [3, &"defender_outside", []]], "Host exit alerts guest defenders and starts personal timer")
	session.said.clear()
	watch.observe(game, 1, yard, 3.0)
	check(watch.own == watch.MARKED, "Host's player marked")
	check(session.said.size() == 2 and session.said.all(func(one: Array) -> bool: return one[1] == &"outside" and one[0] in [4, 5]), "Only attackers hear of the host's mark")
	watch.observe(game, 1, indoor, 0.0)
	check(watch.own == watch.SAFE, "Host's player cleared inside")
	watch.observe(game, 1, yard, 0.0)
	watch.clear() # what every phase change does
	check(watch.own == watch.SAFE and watch.elapsed.is_empty(), "Cleared with the phase")
	game.phase = MatchRules.OVER
	game._on_exposed([watch.MARKED, 0.0])
	check(watch.own == watch.SAFE, "A late message after the round is ignored")
	game.phase = MatchRules.FIGHT
	game._gone[1] = true # marked_checks.gd covers dying itself, in a whole scene
	game._on_exposed([watch.WARNED, 2.0])
	check(watch.own == watch.SAFE, "The dead are not warned")
	var before_alerts := alerts.size()
	game.phase = MatchRules.OVER
	game._on_defender_outside([])
	game.phase = MatchRules.FIGHT
	game.teams[1] = session.ATTACKERS
	game._on_defender_outside([])
	check(alerts.size() == before_alerts, "Late alerts and attacker alerts ignored")
	game.free()
	session.free()
