class_name Inventory
extends Control
## What one carries, on the left side of the screen while Tab is on: the middle stays free, and one can go on walking.
## Left click uses a thing, right click lays it on the floor. A click beside the panel closes it.

signal used(item: String, rounds: int)
signal laid(item: String, rounds: int) ## should be put on the floor
signal closed

const WIDE := 456.0
const AT := Vector2(28, 150)
const EDGE := 18.0
const GUN := 66.0 ## heights
const MAGAZINE := 108.0
const ITEM := 60.0
const GAP := 8.0
const KEYS := {"smoke": "7", "strip": "5", "charge": "6", "medkit": "H"}

var game: Match
var rifle: Rifle
var cells: Array[Dictionary] = [] ## what is drawn: {rect, kind, item, rounds}; item is "" where something would fit

var _texts: Array[Array] = [] ## headings: [baseline, text, sign]
var _under := -1 ## the cell under the mouse
var _tall := 0.0
var scoreboard := preload("res://scripts/scoreboard.gd").new()
var _scale := 1.0


static func make() -> Inventory:
	var view := Inventory.new()
	view.name = "Inventory"
	view.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	view.hide()
	return view


func open() -> void:
	_lay_out()
	show()


func close() -> void:
	if visible:
		hide()
		closed.emit()


func _process(_delta: float) -> void:
	if visible:
		_lay_out()
		queue_redraw()


func _lay_out() -> void:
	cells.clear()
	_texts.clear()
	_scale = minf(1.0, minf(size.x / 1120.0, size.y / 1080.0)) if size.x > 0 and size.y > 0 else 1.0
	if game.is_dead():
		return
	var pack := game.pack
	var left := AT.x + EDGE
	var inner := WIDE - EDGE * 2
	var y := AT.y + 62
	y = _heading(y, "Guns", "ОРУЖИЕ")
	for i in maxi(Gear.MOST_GUNS, pack.guns.size()):
		var gun := pack.guns[i] if i < pack.guns.size() else ""
		cells.append({"rect": Rect2(left, y, inner, GUN), "kind": "gun", "item": gun, "rounds": rifle.rounds_in(Gear.stats_of(gun)) if gun else -1})
		y += GUN + GAP
	y = _heading(y, "Magazines   %d of %d" % [pack.count_magazines(), pack.room()], "МАГАЗИНЫ")
	var most := 6 ## in a row
	var wide := (inner - GAP * (most - 1)) / most
	var all: Array[Array] = []
	for gun in Gear.GUNS:
		for rounds: int in pack.magazines.get(gun, []):
			all.append(["ammo_" + gun, rounds])
	for i in maxi(most, all.size()):
		var one: Array = all[i] if i < all.size() else ["", -1]
		cells.append({"rect": Rect2(left + (wide + GAP) * (i % most), y + (MAGAZINE + GAP) * (i / most), wide, MAGAZINE), "kind": "magazine" if i < maxi(pack.room(), all.size()) else "no_room", "item": one[0], "rounds": one[1]})
	y += (MAGAZINE + GAP) * ceili(maxf(maxi(all.size(), pack.room()), most) / most)
	y = _heading(y, "Items", "СНАРЯЖЕНИЕ")
	wide = (inner - GAP) / 2
	var kinds := pack.items.keys()
	for i in maxi(Gear.MOST_KINDS, kinds.size()):
		cells.append({"rect": Rect2(left + (wide + GAP) * (i % 2), y + (ITEM + GAP) * (i / 2), wide, ITEM), "kind": "item", "item": kinds[i] if i < kinds.size() else "", "rounds": -1})
	y += (ITEM + GAP) * ceili(maxi(Gear.MOST_KINDS, kinds.size()) / 2.0)
	y = _heading(y, "Armor", "БРОНЯ")
	cells.append({"rect": Rect2(left, y, wide, ITEM), "kind": "helmet", "item": "", "rounds": -1})
	cells.append({"rect": Rect2(left + wide + GAP, y, wide, ITEM), "kind": "vest", "item": "", "rounds": -1})
	_tall = y + ITEM + 52 - AT.y


func _heading(y: float, text: String, sign: String) -> float:
	_texts.append([Vector2(AT.x + EDGE, y + 18), text, sign])
	return y + 28


## Where it is drawn; an empty Rect2 when it isn't there.
func rect_of(item: String, rounds := -1) -> Rect2:
	for cell in cells:
		if cell.item == item and (rounds < 0 or cell.rounds == rounds):
			return cell.rect
	return Rect2()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouse:
		_under = cells.find_custom(func(cell: Dictionary) -> bool: return cell.item != "" and cell.rect.has_point(event.position / _scale))
	if not (event is InputEventMouseButton and event.pressed):
		return
	accept_event()
	var point: Vector2 = event.position / _scale
	var in_pack := not game.is_dead() and Rect2(AT, Vector2(WIDE, _tall)).has_point(point)
	if Settings.action_for(event) == KEY_TAB and not (in_pack and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]):
		close()
		return
	if game.is_on() and scoreboard.rect.has_point(point):
		return
	if not in_pack:
		if event.button_index == MOUSE_BUTTON_LEFT:
			close()
	elif _under >= 0:
		var cell := cells[_under]
		if event.button_index == MOUSE_BUTTON_LEFT:
			used.emit(cell.item, cell.rounds)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			laid.emit(cell.item, cell.rounds if cell.kind == "magazine" else -1)


# --- how it looks ---

func _draw() -> void:
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE * _scale)
	if game.is_on():
		scoreboard.draw(self, game, size / _scale)
	if game.is_dead():
		return
	HudLook.plate(self, Rect2(AT, Vector2(WIDE, _tall)), Vector2.ZERO, 0.8)
	HudLook.plate(self, Rect2(AT, Vector2(WIDE, 46)), Vector2.ZERO, 0.5)
	HudLook.bar(self, Rect2(AT, Vector2(8, 46)), HudLook.RED)
	HudLook.bar(self, Rect2(AT + Vector2(WIDE - 120, 0), Vector2(14, 46)), HudLook.RED, 16)
	HudLook.bar(self, Rect2(AT + Vector2(WIDE - 98, 0), Vector2(5, 46)), HudLook.RED, 16)
	HudLook.write(self, AT + Vector2(22, 33), "Inventory", 28)
	HudLook.write(self, AT + Vector2(WIDE - 16, 30), Settings.label_for("Tab"), 18, Color(HudLook.PAPER, 0.8), HORIZONTAL_ALIGNMENT_RIGHT)
	for text in _texts:
		HudLook.write(self, text[0], text[1], 18, Color(HudLook.PAPER, 0.9))
		HudLook.write(self, Vector2(AT.x + WIDE - EDGE, text[0].y), text[2], 13, Color(HudLook.BRASS, 0.8), HORIZONTAL_ALIGNMENT_RIGHT)
	for i in cells.size():
		_draw_cell(cells[i], i == _under)
	HudLook.write(self, AT + Vector2(EDGE, _tall - 14), "Left click: use      Right click: put down", 16, Color(HudLook.PAPER, 0.7))


func _draw_cell(cell: Dictionary, lit: bool) -> void:
	var rect: Rect2 = cell.rect
	var item: String = cell.item
	if cell.kind == "no_room": # a better vest would hold more
		draw_rect(rect, Color(HudLook.PAPER, 0.1), false, 1.0)
		draw_line(rect.position, rect.end, Color(HudLook.PAPER, 0.1), 1.0, true)
		return
	draw_rect(rect, Color(HudLook.PAPER, 0.16 if lit else 0.05 if item or cell.kind in ["helmet", "vest"] else 0.02))
	draw_rect(rect, Color(HudLook.PAPER, 0.75 if lit else 0.28), false, 1.0)
	match cell.kind:
		"gun": _draw_gun(rect, item, cell.rounds)
		"magazine":
			if item:
				var gun := Gear.gun_of(item)
				var middle := rect.get_center().x
				HudLook.magazine(self, Vector2(middle + (5.0 if gun in ["rifle", "carbine", "mp5", "rpk", "g36c"] else 0.0), rect.position.y + 9), 56, gun, cell.rounds)
				HudLook.write(self, Vector2(middle, rect.end.y - 23), str(cell.rounds), 18, HudLook.PAPER, HORIZONTAL_ALIGNMENT_CENTER)
				HudLook.write(self, Vector2(middle, rect.end.y - 7), Gear.title_of(gun).get_slice(" ", 0), 14, Color(HudLook.PAPER, 0.7), HORIZONTAL_ALIGNMENT_CENTER)
		"item":
			if item:
				if item == "medkit" and game.medkit_equipped:
					draw_rect(Rect2(rect.position, Vector2(5, rect.size.y)), HudLook.RED)
				HudLook.write(self, rect.position + Vector2(14, 27), Gear.title_of(item), 20)
				HudLook.write(self, rect.position + Vector2(14, 48), "x%d" % game.pack.items[item], 18, HudLook.BRASS)
				_key(Vector2(rect.end.x - 34, rect.position.y + 18), KEYS.get(item, ""))
		"helmet": _draw_armor(rect, true, "Helmet", game.vitals.helmet / Vitals.full(-1) if game.pack.helmet else 0.0)
		"vest":
			var kind := game.pack.vest
			_draw_armor(rect, false, ["Vest", "Light vest", "Heavy vest"][kind], (game.vitals.vest / Vitals.full(kind) if game.is_on() else 1.0) if kind else 0.0)


func _draw_gun(rect: Rect2, gun: String, rounds: int) -> void:
	if gun == "":
		HudLook.write(self, rect.position + Vector2(16, 40), "No gun", 20, Color(HudLook.PAPER, 0.35))
		return
	var stats := Gear.stats_of(gun)
	if rifle.is_armed() and rifle.stats == stats and not game.medkit_equipped:
		draw_rect(Rect2(rect.position, Vector2(5, rect.size.y)), HudLook.RED)
	_key(rect.position + Vector2(16, 20), str(rifle.guns.find(stats) + 1))
	HudLook.write(self, rect.position + Vector2(56, 41), Gear.title_of(gun), 24)
	HudLook.magazine(self, Vector2(rect.end.x - 26, rect.position.y + 7), 52, gun, rounds - mini(rounds, stats.chamber))
	HudLook.write(self, Vector2(rect.end.x - 58, rect.position.y + 42), "%d / %d" % [rounds, stats.magazine], 22, HudLook.PAPER, HORIZONTAL_ALIGNMENT_RIGHT)


func _draw_armor(rect: Rect2, is_helmet: bool, title: String, left: float) -> void:
	HudLook.armor(self, Rect2(rect.position + Vector2(12, 12), Vector2(36, 36)), is_helmet, left)
	HudLook.write(self, rect.position + Vector2(62, 27), title, 20, Color(HudLook.PAPER, 1.0 if left > 0 else 0.35))
	HudLook.write(self, rect.position + Vector2(62, 48), "%d%%" % ceili(left * 100) if left > 0 else "None", 18, HudLook.BRASS if left > 0 else Color(HudLook.PAPER, 0.35))


func _key(at: Vector2, letter: String) -> void:
	letter = Settings.label_for(letter)
	if letter:
		draw_rect(Rect2(at, Vector2(24, 26)), Color(HudLook.PAPER, 0.6), false, 1.5)
		HudLook.write(self, at + Vector2(12, 20), letter, 18, HudLook.PAPER, HORIZONTAL_ALIGNMENT_CENTER)
