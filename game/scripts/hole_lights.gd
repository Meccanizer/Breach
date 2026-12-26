class_name HoleLights
extends Node3D
## Shines a small live light through holes in walls, because baked light cannot change.
## Add it as a child of a GameWorld. Each opened panel gets one light, for the holes that matter most to the viewer.

const LIMIT := 8 ## lights that may shine at once
const FADE := 0.15 ## seconds to appear, change or disappear
const RECHECK := 0.25 ## seconds between looking again which holes matter most
const ENERGY := 13.0 ## brightness that an endlessly large hole would reach
const HALF_RADIUS := 0.3 ## m; a round hole of this radius gives half of that
const REACH := 7.0 ## m
const FALLOFF := 0.5 ## how fast the light weakens on its way; 0 is like sunlight, 1 like a lamp
const EDGE := 3.0 ## higher keeps the pool of light even up to a sharper edge
const GLINT := 0.05 ## shine on polished floors; full strength would look like a mirror of a lamp
const BEHIND := 0.5 ## m from the back of the wall to the light, for the smallest hole
const BEHIND_PER_RADIUS := 2.5 ## further back for big holes, which keeps their beam from spreading too wide
const WIDEST := 1.0 ## m; radius of the beam at the hole, even when the whole wall is gone
const DROP := 0.45 ## m the beam sinks per meter forward (24 degrees), so it lands on the floor


class Slot:
	var light: SpotLight3D
	var hole := {} ## the hole it shows; empty when free
	var leaving := false ## fading out, free after that
	var fade: Tween


var _holes := {} ## by panel instance id
var _slots: Array[Slot] = []


func _ready() -> void:
	for i in LIMIT:
		var slot := Slot.new()
		slot.light = _new_light()
		_slots.append(slot)
	var timer := Timer.new()
	timer.wait_time = RECHECK
	timer.autostart = true
	timer.timeout.connect(_share_out)
	add_child(timer)
	(get_parent() as GameWorld).panel_opened.connect(_on_panel_opened)


## The holes that light up the most from where the viewer stands. Those with darkness behind them never count.
static func choose(holes: Array[Dictionary], eye: Vector3, limit: int) -> Array[Dictionary]:
	var weight := func(hole: Dictionary) -> float: return hole.area / maxf(1.0, eye.distance_squared_to(hole.center))
	var bright := holes.filter(func(hole: Dictionary) -> bool: return hole.color.r + hole.color.g + hole.color.b > 0)
	bright.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return weight.call(a) > weight.call(b))
	return bright.slice(0, limit)


func _new_light() -> SpotLight3D:
	var light := SpotLight3D.new()
	light.top_level = true # placed in the world, wherever this node is
	light.visible = false
	light.shadow_enabled = false
	light.light_bake_mode = Light3D.BAKE_DISABLED
	light.light_specular = GLINT
	light.spot_range = REACH
	light.spot_attenuation = FALLOFF
	light.spot_angle_attenuation = EDGE
	add_child(light)
	return light


func _on_panel_opened(panel: BreakablePanel) -> void:
	var id := panel.get_instance_id()
	_holes[id] = {id = id, center = panel.hole_center(), area = panel.hole_area(), color = panel.light_behind,
			basis = panel.global_basis.orthonormalized(), thickness = panel.thickness}
	_share_out()


## Gives the lights to the holes that matter most now.
func _share_out() -> void:
	var holes: Array[Dictionary] = []
	for id: int in _holes.keys():
		if is_instance_id_valid(id):
			holes.append(_holes[id])
		else:
			_holes.erase(id)
	var camera := get_viewport().get_camera_3d()
	var waiting := {}
	for hole in choose(holes, camera.global_position if camera else Vector3.ZERO, LIMIT):
		waiting[hole.id] = hole
	for slot in _slots:
		if slot.hole.is_empty():
			continue
		if waiting.has(slot.hole.id):
			_shine(slot, waiting[slot.hole.id])
			waiting.erase(slot.hole.id)
		else:
			_leave(slot)
	# holes that find no free light get one as soon as the first has faded out
	for slot in _slots:
		if slot.hole.is_empty() and not waiting.is_empty():
			var id: int = waiting.keys()[0]
			_shine(slot, waiting[id])
			waiting.erase(id)


func _shine(slot: Slot, hole: Dictionary) -> void:
	if is_same(slot.hole, hole) and not slot.leaving:
		return # nothing changed
	var size := sqrt(hole.area / PI) # the radius, if the hole were round
	var radius := minf(size, WIDEST)
	var back: float = hole.thickness / 2 + BEHIND + BEHIND_PER_RADIUS * radius
	# sinks for walls; for floors and ceilings this stays straight up or down
	var aim: Vector3 = (hole.basis.z + Vector3.DOWN * DROP).normalized()
	var place := Transform3D(Basis.looking_at(aim, hole.basis.y), hole.center - aim * back)
	var angle := rad_to_deg(atan(radius / back))
	var energy := ENERGY * size / (size + HALF_RADIUS)
	var light := slot.light
	if slot.hole.is_empty():
		light.transform = place
		light.spot_angle = angle
		light.light_color = hole.color
		light.light_energy = 0
		light.visible = true
	slot.hole = hole
	slot.leaving = false
	var fade := _new_fade(slot)
	fade.tween_property(light, "light_energy", energy, FADE)
	fade.parallel().tween_property(light, "transform", place, FADE)
	fade.parallel().tween_property(light, "spot_angle", angle, FADE)


func _leave(slot: Slot) -> void:
	if slot.leaving:
		return
	slot.leaving = true
	var fade := _new_fade(slot)
	fade.tween_property(slot.light, "light_energy", 0.0, FADE)
	fade.tween_callback(func() -> void:
		slot.light.visible = false
		slot.hole = {}
		slot.leaving = false
		_share_out())


func _new_fade(slot: Slot) -> Tween:
	if slot.fade:
		slot.fade.kill()
	slot.fade = create_tween()
	return slot.fade
