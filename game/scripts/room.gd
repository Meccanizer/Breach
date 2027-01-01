extends GameWorld
## A playable room. Everything in the group "solid" also stops bullets.

@export_file("*.lmbake") var all_baked := "res://scenes/hallway_static.lmbake" ## the light of version one: everything baked
@export_file("*.lmbake") var sun_live := "res://scenes/hallway_sun.lmbake" ## and of version two: the sun is only in it with its bounced light

## How bright the live sun is next to the same sun baked. The hallway's glass swallows most of its baked sun; 1 where glass is not in the bake.
@export var live_share := 1.0 / PI

## Lighting version two: the sun is a live light with shadows, so it pours through new holes by itself.
var live_sun := false:
	set(value):
		if value != live_sun:
			$Sun.light_energy *= live_share if value else 1.0 / live_share
		live_sun = value
		var bake := sun_live if value else all_baked
		if ResourceLoader.exists(bake): # a new map has none yet
			$LightmapGI.use(load(bake))
		$Sun.light_bake_mode = Light3D.BAKE_DYNAMIC if value else Light3D.BAKE_STATIC
		$Sun.visible = value
		$MovingLights.sun_is_live = value
		if value:
			_sharpen($Sun)


## A sun with a width gets a grainy rim around each shadow, and one map for the whole yard is so coarse that walls and things
## shade themselves in crawling stripes. So: no width, and a map of its own for what is near. The bake keeps the soft sun.
static func _sharpen(sun: DirectionalLight3D) -> void:
	sun.light_angular_distance = 0.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.shadow_bias = 0.1
	sun.shadow_normal_bias = 4.0


## Bind one bake per room, before props sample probes or WarmUp draws the map.
func start_lighting() -> void:
	if ResourceLoader.exists(sun_live):
		live_sun = true
	else:
		$LightmapGI.use($LightmapGI.light_data)


## The light around a place in the open: [color, where most of it comes from, as a lean].
func light_around(at: Vector3) -> Array:
	var map := get_node_or_null("LightmapGI") as BakedLight
	var found: Array = map.at(at, self) if map else []
	return found if found else [light_at(at), Vector3(0, 0.33, 0)]


func _ready() -> void:
	for shape: CollisionShape3D in find_children("*", "CollisionShape3D", true, false):
		if shape.get_parent().is_in_group("solid") and shape.shape is BoxShape3D:
			var size: Vector3 = shape.shape.size
			if shape.get_parent() is RigidBody3D: # a thing, which may be moved and turned
				var stuff: String = Furniture.facts(shape.get_parent().get_meta("kind")).get("stuff", "wood")
				stuff = Furniture.parts(shape.get_parent().get_meta("kind")).get(shape.get_meta("part"), {}).get("stuff", stuff)
				shape.set_meta("box", add_solid(shape.global_transform, Furniture.shape_size(shape), Props.KEEPS[stuff]))
			else:
				shape.set_meta("box", add_box(shape.global_transform * AABB(-size / 2, size)))
