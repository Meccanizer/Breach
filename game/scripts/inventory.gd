class_name Inventory
extends Control
## Tab opens the field inventory. Left click uses an item, right click drops it.

signal used(item: String, rounds: int)
signal laid(item: String, rounds: int)
signal closed

const WIDTH := 456.0
const EDGE := 16.0
const GUN := 55.0
const MAGAZINE := 68.0
const ITEM := 49.0
const GAP := 5.0

var game: Match
var rifle: Rifle
var cells: Array[Dictionary] = []

var _headings: Array[Array] = []
var _under := -1
var _press := -1
var _impact := 0.0
var _height := 0.0
var _scale := 1.0
var _origin := Vector2.ZERO
var _entry := 0.0
var _opening: Tween
var _click: Tween
var _hover := {}
var _hover_tweens := {}
var scoreboard := preload("res://scripts/scoreboard.gd").new()


static func make() -> Inventory:
	var view := Inventory.new()
	view.name = "Inventory"
	view.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	view.hide()
	return view


func _ready() -> void:
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func open() -> void:
	if _opening:
		_opening.kill()
	for tween: Tween in _hover_tweens.values():
		tween.kill()
	_hover_tweens.clear()
	_hover.clear()
	_under = -1
	_press = -1
	_entry = 0.0
	modulate.a = 0.0
	_lay_out()
	show()
	_opening = HudLook.motion(self, 0.27, func(t: float) -> void:
		_entry = t
		modulate.a = t
		queue_redraw(), Tween.TRANS_QUART)


func close() -> void:
	if visible:
		hide()
		closed.emit()


func _process(_delta: float) -> void:
	if visible:
		_lay_out()
		_update_hover(get_local_mouse_position())
		queue_redraw()


func _lay_out() -> void:
	cells.clear()
	_headings.clear()
	# The scoreboard and pack share the available width, including on narrow windows.
	_scale = minf(HudLook.ui_scale(size), maxf(1.0, size.x) / 1220.0)
	if game.is_dead():
		return
	var pack := game.pack
	var inner := WIDTH - 2 * EDGE
	var y := _heading(58, "Weapons")
	for i in Gear.MOST_GUNS:
		var gun := pack.guns[i] if i < pack.guns.size() else ""
		cells.append({"rect": Rect2(EDGE, y, inner, GUN), "kind": "gun", "item": gun, "rounds": rifle.rounds_in(Gear.stats_of(gun)) if gun else -1, "slot": i})
		y += GUN + GAP
	if pack.guns.size() > Gear.MOST_GUNS:
		var extra := pack.guns.slice(Gear.MOST_GUNS)
		var half := (inner - GAP) / 2.0
		for i in extra.size():
			var gun: String = extra[i]
			var rect := Rect2(EDGE + (half + GAP) * (i % 2), y + (ITEM + GAP) * (i / 2), half, ITEM)
			cells.append({"rect": rect, "kind": "gun", "item": gun, "rounds": rifle.rounds_in(Gear.stats_of(gun)), "slot": i + Gear.MOST_GUNS})
		y += (ITEM + GAP) * ceili(extra.size() / 2.0)
	y = _heading(y + 8, "Ammunition", "%d / %d pouches" % [pack.count_magazines(), pack.room()])
	var columns := 6
	var wide := (inner - GAP * (columns - 1)) / columns
	var magazines: Array[Array] = []
	for gun in Gear.GUNS:
		for rounds: int in pack.magazines.get(gun, []):
			magazines.append(["ammo_" + gun, rounds])
	var capacity := maxi(pack.room(), magazines.size())
	var rows := maxi(1, ceili(float(capacity) / columns))
	for i in rows * columns:
		var one: Array = magazines[i] if i < magazines.size() else ["", -1]
		cells.append({"rect": Rect2(EDGE + (wide + GAP) * (i % columns), y + (MAGAZINE + GAP) * (i / columns), wide, MAGAZINE), "kind": "magazine" if i < capacity else "no_room", "item": one[0], "rounds": one[1]})
	y = _heading(y + rows * (MAGAZINE + GAP) + 8, "Equipment")
	wide = (inner - GAP) / 2.0
	var kinds := pack.items.keys()
	var item_slots := maxi(Gear.MOST_KINDS, kinds.size())
	for i in item_slots:
		cells.append({"rect": Rect2(EDGE + (wide + GAP) * (i % 2), y + (ITEM + GAP) * (i / 2), wide, ITEM), "kind": "item", "item": kinds[i] if i < kinds.size() else "", "rounds": -1})
	y = _heading(y + (ITEM + GAP) * ceili(item_slots / 2.0) + 8, "Armor")
	cells.append({"rect": Rect2(EDGE, y, wide, ITEM), "kind": "helmet", "item": "", "rounds": -1})
	cells.append({"rect": Rect2(EDGE + wide + GAP, y, wide, ITEM), "kind": "vest", "item": "", "rounds": -1})
	_height = y + ITEM + 44.0
	_scale = minf(_scale, maxf(1.0, size.y) / (_height + 208.0))
	_origin = Vector2(HudLook.EDGE - (1.0 - _entry) * 18.0, 104.0)


func _heading(y: float, title: String, detail := "") -> float:
	_headings.append([y, title, detail])
	return y + 25


func rect_of(item: String, rounds := -1) -> Rect2:
	for cell in cells:
		if cell.item == item and (rounds < 0 or cell.rounds == rounds):
			var rect: Rect2 = cell.rect
			return Rect2((rect.position + _origin) * _scale, rect.size * _scale)
	return Rect2()


func _update_hover(point: Vector2) -> void:
	var local := point / _scale - _origin
	var next := cells.find_custom(func(cell: Dictionary) -> bool: return cell.item != "" and cell.rect.has_point(local))
	if next == _under:
		return
	_fade_hover(_under, 0.0)
	_under = next
	_fade_hover(_under, 1.0)


func _fade_hover(index: int, target: float) -> void:
	if index < 0:
		return
	if _hover_tweens.has(index):
		_hover_tweens[index].kill()
	var from: float = _hover.get(index, 0.0)
	_hover_tweens[index] = HudLook.motion(self, 0.16, func(t: float) -> void:
		_hover[index] = lerpf(from, target, t))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouse:
		_lay_out()
		_update_hover(event.position)
	if not (event is InputEventMouseButton and event.pressed):
		return
	accept_event()
	var point: Vector2 = event.position / _scale
	var in_pack := not game.is_dead() and Rect2(_origin, Vector2(WIDTH, _height)).has_point(point)
	if Settings.action_for(event) == KEY_TAB and not (in_pack and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]):
		close()
		return
	if game.is_on() and scoreboard.rect.has_point(point):
		return
	if not in_pack:
		if event.button_index == MOUSE_BUTTON_LEFT:
			close()
	elif _under >= 0 and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		var cell := cells[_under]
		if _click:
			_click.kill()
		_press = _under
		_impact = 1.0
		_click = HudLook.motion(self, 0.23, func(t: float) -> void: _impact = 1.0 - t)
		if event.button_index == MOUSE_BUTTON_LEFT:
			used.emit(cell.item, cell.rounds)
		else:
			laid.emit(cell.item, cell.rounds if cell.kind == "magazine" else -1)


func _draw() -> void:
	if game == null or _scale <= 0.0:
		return
	var zoom := Vector2.ONE * _scale
	HudLook.layout(self, Vector2.ZERO, zoom)
	if game.is_on():
		scoreboard.draw(self, game, size / _scale, _entry, _scale)
	if game.is_dead():
		return
	HudLook.layout(self, _origin * _scale, zoom)
	HudLook.panel(self, Rect2(0, 0, WIDTH, _height), HudLook.ENAMEL)
	HudLook.write(self, Vector2(EDGE, 34), "INVENTORY", 24, HudLook.PAPER, HORIZONTAL_ALIGNMENT_LEFT, false)
	HudLook.write(self, Vector2(WIDTH - EDGE - 56, 32), "Close", 14, HudLook.MUTED, HORIZONTAL_ALIGNMENT_RIGHT, false)
	HudLook.keycap(self, Rect2(WIDTH - EDGE - 48, 15, 48, 24), Settings.label_for("Tab"), HudLook.MUTED)
	HudLook.write(self, Vector2(173, 33), "СНАРЯЖЕНИЕ", 15, HudLook.BRASS, HORIZONTAL_ALIGNMENT_LEFT, false)
	HudLook.rule(self, Vector2(EDGE, 46), WIDTH - EDGE * 2)
	for heading in _headings:
		HudLook.write(self, Vector2(EDGE, heading[0] + 16), heading[1].to_upper(), 16, HudLook.ENAMEL, HORIZONTAL_ALIGNMENT_LEFT, false)
		HudLook.write(self, Vector2(WIDTH - EDGE, heading[0] + 16), heading[2], 14, HudLook.MUTED, HORIZONTAL_ALIGNMENT_RIGHT, false)
	for i in cells.size():
		_draw_cell(cells[i], _hover.get(i, 0.0), _impact if i == _press else 0.0)
	HudLook.rule(self, Vector2(EDGE, _height - 32), WIDTH - EDGE * 2)
	HudLook.write(self, Vector2(EDGE, _height - 13), "Left click  Use", 14, HudLook.MUTED, HORIZONTAL_ALIGNMENT_LEFT, false)
	HudLook.write(self, Vector2(WIDTH - EDGE, _height - 13), "Right click  Drop", 14, HudLook.MUTED, HORIZONTAL_ALIGNMENT_RIGHT, false)


func _draw_cell(cell: Dictionary, hover: float, impact: float) -> void:
	var rect: Rect2 = cell.rect.grow(-impact * 1.5)
	var item: String = cell.item
	if cell.kind == "no_room":
		HudLook.cell(self, rect)
		HudLook.write(self, rect.get_center() + Vector2(0, 4), "—", 14, HudLook.LINE, HORIZONTAL_ALIGNMENT_CENTER, false)
		return
	var active := item == "medkit" and game.medkit_equipped
	if cell.kind == "gun" and item:
		active = rifle.is_armed() and not rifle.stowed and rifle.stats == Gear.stats_of(item) and not game.medkit_equipped
	HudLook.cell(self, rect, maxf(0.72 if active else 0.0, hover * 0.85), HudLook.BRASS if impact > 0.4 else HudLook.ENAMEL)
	match cell.kind:
		"gun":
			_draw_gun(rect, item, cell.rounds, cell.slot, active, hover)
		"magazine":
			if item:
				var gun := Gear.gun_of(item)
				var middle := rect.get_center().x
				HudLook.icon(self, item, Rect2(middle - 19, rect.position.y + 5, 38, 29))
				HudLook.write(self, Vector2(middle, rect.end.y - 20), str(cell.rounds), 16, HudLook.PAPER, HORIZONTAL_ALIGNMENT_CENTER, false)
				HudLook.write(self, Vector2(middle, rect.end.y - 6), HudLook.fit(Gear.title_of(gun), 11, rect.size.x - 7), 11, HudLook.MUTED, HORIZONTAL_ALIGNMENT_CENTER, false)
			else:
				HudLook.pouch(self, rect.get_center() - Vector2(0, 14), 28, 0.22)
		"item":
			if item:
				HudLook.icon(self, item, Rect2(rect.position + Vector2(8, 7), Vector2(40, 40)))
				HudLook.write(self, rect.position + Vector2(56, 23), HudLook.fit(Gear.title_of(item), 14, 118), 14, HudLook.PAPER, HORIZONTAL_ALIGNMENT_LEFT, false)
				HudLook.write(self, rect.position + Vector2(56, 43), "×%d" % game.pack.items[item], 15, HudLook.BRASS, HORIZONTAL_ALIGNMENT_LEFT, false)
				if HudLook.ITEM_KEYS.has(item):
					HudLook.keycap(self, Rect2(rect.end.x - 34, rect.position.y + 15, 26, 23), Settings.label_for(HudLook.ITEM_KEYS[item]))
			else:
				HudLook.write(self, rect.position + Vector2(14, 32), "Empty slot", 15, HudLook.MUTED, HORIZONTAL_ALIGNMENT_LEFT, false)
		"helmet":
			_draw_armor(rect, true, "Helmet", game.vitals.helmet / Vitals.full(-1) if game.pack.helmet else 0.0)
		"vest":
			var kind := game.pack.vest
			_draw_armor(rect, false, ["Vest", "Light vest", "Heavy vest"][kind], (game.vitals.vest / Vitals.full(kind) if game.is_on() else 1.0) if kind else 0.0)


func _draw_gun(rect: Rect2, gun: String, rounds: int, slot: int, active: bool, hover: float) -> void:
	var stats := Gear.stats_of(gun)
	var capacity := stats.magazine + stats.chamber if stats else 0
	if slot >= Gear.MOST_GUNS:
		HudLook.icon(self, gun, Rect2(rect.position + Vector2(10 - hover * 3.0, 5), Vector2(94, 43)))
		HudLook.write(self, rect.position + Vector2(112, 23), HudLook.fit(Gear.title_of(gun), 14, 88), 14, HudLook.PAPER, HORIZONTAL_ALIGNMENT_LEFT, false)
		HudLook.write(self, rect.position + Vector2(112, 43), "%d / %d" % [rounds, capacity], 15, HudLook.MUTED, HORIZONTAL_ALIGNMENT_LEFT, false)
		return
	var key := rifle.guns.find(stats) if stats else slot
	if key in range(4):
		HudLook.keycap(self, Rect2(rect.position + Vector2(10, 19), Vector2(30, 23)), Settings.label_for(str(key + 1)), HudLook.ENAMEL if active else HudLook.MUTED)
	HudLook.write(self, rect.position + Vector2(50, 22), ["PRIMARY", "SECONDARY"][slot] if slot < 2 else "WEAPON", 11, HudLook.ENAMEL if active else HudLook.MUTED, HORIZONTAL_ALIGNMENT_LEFT, false)
	HudLook.write(self, rect.position + Vector2(50, 44), Gear.title_of(gun) if gun else "Empty", 15 if gun == "shotgun" else 17, HudLook.PAPER if gun else HudLook.MUTED, HORIZONTAL_ALIGNMENT_LEFT, false)
	if gun:
		HudLook.icon(self, gun, Rect2(rect.position + Vector2(183 - hover * 4.0, 5), Vector2(145, 49)))
		HudLook.write(self, Vector2(rect.end.x - 12, rect.position.y + 38), "%d / %d" % [rounds, capacity], 16, HudLook.PAPER, HORIZONTAL_ALIGNMENT_RIGHT, false)


func _draw_armor(rect: Rect2, is_helmet: bool, title: String, left: float) -> void:
	HudLook.armor(self, Rect2(rect.position + Vector2(11, 10), Vector2(34, 34)), is_helmet, left)
	HudLook.write(self, rect.position + Vector2(55, 23), title, 16, HudLook.PAPER, HORIZONTAL_ALIGNMENT_LEFT, false)
	HudLook.write(self, rect.position + Vector2(55, 42), "%d%%" % ceili(left * 100) if left > 0 else "None", 15, HudLook.ENAMEL if left > 0 else HudLook.MUTED, HORIZONTAL_ALIGNMENT_LEFT, false)
