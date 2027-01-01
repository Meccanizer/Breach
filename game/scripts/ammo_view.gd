class_name AmmoView
extends Control
## Primary and secondary share one frame. The equipped row owns the ammo feedback.

const WIDTH := 303.0
const ROW := 46.0
const HEIGHT := 104.0
const EXTRA := ROW + 4.0

var rifle: Rifle
var game: Match
var _guns: Array[String] = []
var _selected := ""
var _selected_slot := -1
var _rounds := 0
var _reload := 0.0
var _reloading := false
var _selection := -1.0
var _kick := 0.0
var _entry := 0.0
var _shown := []
var _switch: Tween
var _shot: Tween
var _appear: Tween
var _entry_target := -1.0


static func make() -> AmmoView:
	var view := AmmoView.new()
	view.name = "Ammo"
	view.mouse_filter = MOUSE_FILTER_IGNORE
	view.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	return view


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func _process(_delta: float) -> void:
	if game == null or rifle == null:
		return
	var carrying := not game.is_on() or not game.is_dead()
	var target := 1.0 if carrying else 0.0
	if target != _entry_target:
		_entry_target = target
		if _appear:
			_appear.kill()
		var from := _entry
		_appear = HudLook.motion(self, 0.24, func(t: float) -> void:
			_entry = lerpf(from, target, t)
			modulate.a = _entry
			queue_redraw(), Tween.TRANS_QUART)
	if not carrying:
		return
	var equipped := Match.gun_name(rifle.stats.gun) if rifle.is_armed() and not rifle.stowed and not game.medkit_equipped else ""
	_guns.assign(game.pack.guns.slice(0, Gear.MOST_GUNS))
	while _guns.size() < Gear.MOST_GUNS:
		_guns.append("")
	if equipped and not _guns.has(equipped):
		_guns.append(equipped)
	var slot := _guns.find(equipped) if equipped else -1
	if equipped != _selected or slot != _selected_slot:
		if _switch:
			_switch.kill()
		var from := _selection if _selection >= 0.0 else float(slot)
		var to := float(slot)
		_switch = HudLook.motion(self, 0.23, func(t: float) -> void:
			_selection = lerpf(from, to, t) if to >= 0.0 else -1.0
			queue_redraw(), Tween.TRANS_QUART)
		_kick = 0.0
	elif equipped and rifle.ammo < _rounds:
		if _shot:
			_shot.kill()
		_kick = 1.0
		_shot = HudLook.motion(self, 0.18, func(t: float) -> void:
			_kick = 1.0 - t
			queue_redraw())
	_selected_slot = slot
	_selected = equipped
	_rounds = rifle.ammo
	_reloading = equipped != "" and rifle.reloading
	_reload = rifle.reload_share() if _reloading else 0.0
	var state := [_guns.duplicate(), _selected, snappedf(_reload, 0.005), _reloading, size, game.pack.guns.size()]
	for gun in _guns:
		if gun:
			var stats := Gear.stats_of(gun)
			state.append([rifle.rounds_in(stats), rifle.spares(stats).duplicate(), rifle.guns.find(stats)])
	if state != _shown:
		_shown = state
		queue_redraw()


func panel_height() -> float:
	return HEIGHT + (EXTRA if _guns.size() > Gear.MOST_GUNS else 0.0)


func _draw() -> void:
	if game == null or _entry <= 0.0:
		return
	var zoom := HudLook.ui_scale(size)
	var height := panel_height()
	var origin := size - Vector2(WIDTH + HudLook.EDGE - (1.0 - _entry) * 18.0, height + HudLook.EDGE) * zoom
	HudLook.layout(self, origin.round(), Vector2.ONE * zoom)
	HudLook.plate(self, Rect2(0, 0, WIDTH, height), 0.55)
	if game.pack.guns.size() > Gear.MOST_GUNS:
		HudLook.write(self, Vector2(WIDTH, -6), "%d CARRIED  /  WHEEL" % game.pack.guns.size(), 14, HudLook.MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	for i in _guns.size():
		_draw_row(i)
	if _selection >= 0.0:
		var y := 12 + _selection * (ROW + 4)
		draw_rect(Rect2(0, y, 4, 27), HudLook.BRASS)
		draw_colored_polygon(PackedVector2Array([Vector2(4, y + 7), Vector2(10, y + 13), Vector2(4, y + 19)]), HudLook.BRASS)


func _draw_row(index: int) -> void:
	var gun := _guns[index]
	var y := 4.0 + index * (ROW + 4)
	var active := gun != "" and gun == _selected
	var stats := Gear.stats_of(gun)
	var slot := rifle.guns.find(stats) if stats else index
	if index > 0:
		HudLook.rule(self, Vector2(12, y - 2), WIDTH - 22)
	if slot in range(4):
		HudLook.keycap(self, Rect2(13, y + 11, 23, 22), Settings.label_for(str(slot + 1)), HudLook.BRASS if active else HudLook.MUTED)
	var label := Gear.title_of(gun).to_upper() if gun else "EMPTY"
	var label_size := 12 if label.length() > 11 else 16
	HudLook.write(self, Vector2(43, y + 19), label, label_size, HudLook.BRASS if active else HudLook.PAPER, HORIZONTAL_ALIGNMENT_LEFT, false)
	if not stats:
		return
	HudLook.icon(self, gun, Rect2(151 - (_kick * 4.0 if active else 0.0), y + 2, 85, 37), 1.0 if active else 0.85)
	var rounds := rifle.rounds_in(stats)
	var accent := HudLook.RED if rounds <= stats.magazine * 0.25 else HudLook.BRASS if active else HudLook.PAPER
	HudLook.write(self, Vector2(WIDTH - 9, y + 31 + (_kick * 2.0 if active else 0.0)), "%02d" % rounds, 30 if active else 24, accent, HORIZONTAL_ALIGNMENT_RIGHT, false)
	var spares := rifle.spares(stats)
	var reserve: int = spares.reduce(func(total: int, left: int) -> int: return total + left, 0) if stats.loose else spares.size()
	var loading := active and _reloading
	var detail := "LOADING" if stats.loose else "RELOADING"
	HudLook.write(self, Vector2(43, y + 36), detail if loading else "%d %s" % [reserve, "RDS" if stats.loose else "MAGS"], 13, HudLook.BRASS if loading else HudLook.MUTED, HORIZONTAL_ALIGNMENT_LEFT, false)
	if active:
		var share := _reload if _reload > 0.0 else float(rounds) / maxi(1, stats.magazine + stats.chamber)
		HudLook.ticks(self, Rect2(152, y + 40, 140, 3), share, accent, 14)
