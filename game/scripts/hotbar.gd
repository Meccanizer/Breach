class_name Hotbar
extends Control
## Everything one carries, in a half circle at the right edge of the screen, right above the ammo bar: guns, spare ammunition for guns one doesn't
## have, items. What is in the hands is bright and stands out; the rest can be seen through.

const PLATE := Vector2(132, 50)
const APART := 58.0 ## pixels from one to the next, going down
const BEND := 1.12 ## radius of the circle compared with half its height; 1 is exactly half a circle
const EDGE := 26.0 ## pixels between the outermost ones and the edge of the screen
const ABOVE := 12.0 ## pixels between the lowest one and the ammo bar
const FAINT := 0.5 ## how solid the others are
const OUT := 22.0 ## pixels the chosen one comes further in
const EASE := 12.0 ## how fast that changes, per second
const KEYS := {"smoke": "7", "strip": "5", "charge": "6", "medkit": "H"}

var game: Match
var rifle: Rifle
var in_use := "" ## the item the hands are busy with, if any
var slots: Array[Dictionary] = [] ## {item, key, count, chosen, middle}, from the top

var _glow := {} ## by item: 0 to 1
var _drawn := []

static var _pictures := {}


static func make() -> Hotbar:
	var view := Hotbar.new()
	view.name = "Hotbar"
	view.mouse_filter = MOUSE_FILTER_IGNORE
	view.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	return view


func _process(delta: float) -> void:
	_fill()
	var now := []
	for slot in slots:
		var glow: float = _glow.get(slot.item, 0.0)
		glow = lerpf(glow, 1.0 if slot.chosen else 0.0, 1.0 - exp(-EASE * delta))
		_glow[slot.item] = 1.0 if glow > 0.995 else 0.0 if glow < 0.005 else glow
		now.append([slot.item, slot.count, slot.key, _glow[slot.item]])
	now.append(size)
	if now != _drawn:
		_drawn = now
		queue_redraw()


func _fill() -> void:
	slots.clear()
	if game == null or game.is_on() and game.is_dead():
		return
	var pack := game.pack
	var busy := in_use != "" and (pack.items.has(in_use) or in_use in ["medkit", "smoke"] or game.charges(true, in_use) > 0)
	for gun in pack.guns:
		var stats := Gear.stats_of(gun)
		var spare := 0
		for left: int in pack.magazines.get(gun, []):
			spare += left if stats.loose else 1
		var at := rifle.guns.find(stats)
		_add(gun, str(at + 1) if at >= 0 and at < 4 else "", # a fifth gun, in free play, is on the wheel only
				 "%d +%d" % [rifle.rounds_in(stats), spare], not busy and rifle.is_armed() and rifle.stats == stats)
	for gun: String in pack.magazines:
		if not gun in pack.guns:
			_add("ammo_" + gun, "", "x%d" % pack.magazines[gun].size(), false)
	for item: String in pack.items:
		_add(item, KEYS.get(item, ""), "x%d" % pack.items[item], busy and item == in_use)
	for item in Match.CHARGES: # the last one is on a wall, but its detonator is still here
		if not pack.items.has(item) and game.charges(true, item):
			_add(item, KEYS[item], "x0", busy and item == in_use)
	if busy and not pack.items.has(in_use) and not in_use in Match.CHARGES:
		_add(in_use, KEYS.get(in_use, ""), "", true) # the last one, just now
	for i in slots.size():
		slots[i].middle = _on_circle((i - (slots.size() - 1) / 2.0) * _apart())


## Closer together when there are too many to fit above the ammo bar, as in free play.
func _apart() -> float:
	var room := size.y - AmmoView.SIZE.y - 28 - ABOVE - PLATE.y
	return minf(APART, room / maxf(slots.size() - 1, 1.0))


## The place this far below the middle of the half circle.
func _on_circle(down: float) -> Vector2:
	var half := (slots.size() - 1) / 2.0 * _apart()
	var radius := maxf(half * BEND, 1.0)
	return Vector2(size.x - EDGE - PLATE.x / 2 - sqrt(maxf(0.0, radius * radius - down * down)) + sqrt(radius * radius - half * half), size.y - AmmoView.SIZE.y - 28 - ABOVE - PLATE.y / 2 - half + down)


func _add(item: String, key: String, count: String, chosen: bool) -> void:
	slots.append({"item": item, "key": Settings.label_for(key) if key else "", "count": count, "chosen": chosen, "middle": Vector2.ZERO})


## Where it is drawn; an empty Rect2 when one doesn't carry it.
func rect_of(item: String) -> Rect2:
	for slot in slots:
		if slot.item == item:
			return _rect(slot)
	return Rect2()


func _rect(slot: Dictionary) -> Rect2:
	var glow := smoothstep(0.0, 1.0, _glow.get(slot.item, 0.0))
	var big := PLATE * lerpf(minf(1.0, _apart() / PLATE.y), 1.14, glow)
	return Rect2(slot.middle - big / 2 - Vector2(OUT * glow, 0), big)


# --- how it looks ---

func _draw() -> void:
	if slots.size() > 2: # a thin line behind them holds them together
		var line := PackedVector2Array()
		var half := (slots.size() - 1) / 2.0 * _apart()
		for i in 33:
			line.append(_on_circle(lerpf(-half, half, i / 32.0)) + Vector2(PLATE.x / 2 + 14, 0))
		draw_polyline(line, Color(HudLook.PAPER, 0.3), 1.5, true)
	for slot in slots:
		if not slot.chosen:
			_draw_slot(slot)
	for slot in slots: # the chosen one over its neighbors
		if slot.chosen:
			_draw_slot(slot)


func _draw_slot(slot: Dictionary) -> void:
	var glow := smoothstep(0.0, 1.0, _glow.get(slot.item, 0.0))
	var seen := lerpf(FAINT, 1.0, glow)
	var rect := _rect(slot)
	var lean := rect.size.y * HudLook.SLANT * 0.6
	HudLook.plate(self, rect, Vector2(lean, lean), lerpf(0.30, 0.78, glow))
	HudLook.bar(self, Rect2(rect.position - Vector2(6, 0), Vector2(5, rect.size.y)), Color(HudLook.RED, glow) if glow > 0.02 else Color(HudLook.PAPER, 0.25), lean)
	var paper := Color(HudLook.PAPER, seen)
	var picture := _picture(slot.item)
	if picture:
		var high := rect.size.y * 0.72
		var wide := high * picture.get_width() / picture.get_height()
		var most := rect.size.x * 0.66
		if wide > most:
			high *= most / wide
			wide = most
		draw_texture_rect(picture, Rect2(Vector2(rect.get_center().x - wide / 2 + 4, rect.position.y + rect.size.y * 0.40 - high / 2), Vector2(wide, high)), false, paper)
	if slot.item == "medkit":
		var at := Vector2(rect.get_center().x + 4, rect.position.y + rect.size.y * 0.42)
		for arm: Vector2 in [Vector2(14, 5), Vector2(5, 14)]:
			draw_rect(Rect2(at - arm / 2, arm), Color(HudLook.RED, seen))
	HudLook.write(self, rect.end - Vector2(6, 6), slot.count, roundi(lerpf(14, 17, glow)), Color(HudLook.PAPER if glow > 0.5 else HudLook.BRASS, minf(1.0, seen + 0.2)), HORIZONTAL_ALIGNMENT_RIGHT)
	if slot.key:
		HudLook.write(self, rect.position + Vector2(lean + 6, 17), slot.key, 15, Color(HudLook.PAPER, minf(1.0, seen + 0.15)))


static func _picture(item: String) -> Texture2D:
	if not _pictures.has(item):
		var path := "res://art/icons/%s.png" % item
		_pictures[item] = load(path) if ResourceLoader.exists(path) else null
	return _pictures[item]
