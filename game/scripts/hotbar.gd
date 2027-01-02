class_name Hotbar
extends Control
## Equipment and spare ammunition remain in a vertical list along the right edge.

const WIDTH := 212.0
const ROW := 36.0
const GAP := 3.0
const ABOVE := 8.0

var game: Match
var weapon_panel: AmmoView
var in_use := ""
var slots: Array[Dictionary] = []

var _rows := {}
var _signature := []
var _zoom := 1.0


static func make() -> Hotbar:
	var view := Hotbar.new()
	view.name = "Hotbar"
	view.mouse_filter = MOUSE_FILTER_IGNORE
	view.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	return view


func _ready() -> void:
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func _process(_delta: float) -> void:
	_fill()
	var zoom := HudLook.ui_scale(size)
	var bottom := size.y / zoom - HudLook.EDGE - weapon_panel.panel_height() - ABOVE if weapon_panel else 0.0
	var signature := [slots.duplicate(true), size, bottom]
	if signature == _signature:
		return
	_signature = signature
	if zoom != _zoom:
		_rows.clear()
		_zoom = zoom
	var room := maxf(0.0, bottom - 112.0)
	var pitch := minf(ROW + GAP, room / maxi(slots.size(), 1))
	for index in slots.size():
		var slot := slots[index]
		var y := bottom - (slots.size() - index) * pitch
		var arc := sin(PI * (index + 0.5) / slots.size()) * 14.0
		var x := size.x / _zoom - HudLook.EDGE - WIDTH - arc - (10.0 if slot.chosen else 0.0)
		var target := Vector4(x, y, minf(ROW, maxf(1.0, pitch - GAP)), 1.0)
		var row: Dictionary = _rows.get(slot.item, {"pose": target + Vector4(16, 5, 0, -1), "glow": 0.0, "pulse": 0.0})
		_rows[slot.item] = row
		var changed: bool = row.get("count", slot.count) != slot.count
		row.merge(slot, true)
		_move(row, target, 1.0 if slot.chosen else 0.0, 1.0 if changed else row.pulse)
	for item: String in _rows.keys():
		var row: Dictionary = _rows[item]
		if not slots.any(func(slot: Dictionary) -> bool: return slot.item == item) and not row.get("leaving", false):
			row.leaving = true
			_move(row, row.pose + Vector4(18, 0, 0, -row.pose.w), 0.0, 0.0)
	queue_redraw()


func _move(row: Dictionary, target: Vector4, glow: float, pulse: float) -> void:
	if row.get("target") == target and row.get("target_glow") == glow and pulse <= float(row.pulse):
		return
	row.target = target
	row.target_glow = glow
	row.leaving = target.w == 0.0
	if row.has("tween"):
		row.tween.kill()
	var from: Vector4 = row.pose
	var old: float = row.glow
	var tween := HudLook.motion(self, 0.24, func(t: float) -> void:
		row.pose = from.lerp(target, t)
		row.glow = lerpf(old, glow, t)
		row.pulse = pulse * (1.0 - t)
		queue_redraw(), Tween.TRANS_QUART)
	row.tween = tween
	if row.leaving:
		tween.finished.connect(func() -> void:
			_rows.erase(row.item)
			queue_redraw())


func _fill() -> void:
	slots.clear()
	if game == null or game.is_on() and game.is_dead():
		return
	var pack := game.pack
	var busy := in_use != "" and (pack.items.has(in_use) or in_use in ["medkit", "smoke", "frag", "flash"] or game.charges(true, in_use) > 0)
	for gun: String in pack.magazines:
		if not gun in pack.guns:
			_add("ammo_" + gun, str(pack.magazines[gun].size()), false)
	for item: String in pack.items:
		_add(item, str(pack.items[item]), busy and item == in_use)
	for item in Match.CHARGES:
		if not pack.items.has(item) and game.charges(true, item):
			_add(item, "0", busy and item == in_use)
	if busy and not pack.items.has(in_use) and not in_use in Match.CHARGES:
		_add(in_use, "", true)


func _add(item: String, count: String, chosen: bool) -> void:
	var key: String = HudLook.ITEM_KEYS.get(item, "")
	slots.append({"item": item, "key": Settings.label_for(key) if key else "", "count": count, "chosen": chosen})


func rect_of(item: String) -> Rect2:
	if not _rows.has(item):
		return Rect2()
	var pose: Vector4 = _rows[item].pose
	return Rect2(pose.x * _zoom, pose.y * _zoom, WIDTH * _zoom, pose.z * _zoom)


func _draw() -> void:
	for item: String in _rows:
		var row: Dictionary = _rows[item]
		var pose: Vector4 = row.pose
		if pose.w <= 0.001 or pose.z < 12.0:
			continue
		var compact := pose.z / ROW
		var fade := pose.w
		HudLook.layout(self, Vector2(pose.x, pose.y) * _zoom, Vector2(_zoom, _zoom * compact))
		var accent := HudLook.BRASS if row.chosen else HudLook.MUTED
		HudLook.plate(self, Rect2(0, 0, WIDTH, ROW), fade * (0.46 + row.glow * 0.22))
		draw_line(Vector2(1, 13), Vector2(1, 31), Color(HudLook.BRASS, row.glow * fade), 2.0, true)
		if row.key:
			HudLook.keycap(self, Rect2(8, 7, 25, 22), row.key, Color(accent, fade))
		HudLook.icon(self, item, Rect2(38, 3, 30, 29), fade)
		var title := Gear.title_of(item)
		HudLook.write(self, Vector2(73, 23), HudLook.fit(title, 14, 116), 14, Color(HudLook.PAPER, fade), HORIZONTAL_ALIGNMENT_LEFT, false)
		HudLook.write(self, Vector2(WIDTH - 8, 24 + row.pulse * 3.0), row.count, 18, Color(accent.lerp(HudLook.PAPER, row.pulse), fade), HORIZONTAL_ALIGNMENT_RIGHT, false)
