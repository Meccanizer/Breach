extends RefCounted
## The host resolves a sightline once. The mark stays where it was placed, even on moving targets.
const RANGE := 100.0
const COOLDOWN := 1500
const LIFETIME := 6000
const SOUND := "res://art/sounds/pings/%s.wav"
const LINES := {
	"attack": ["attackerping1", "attackerping2", "attackerping3"],
	"defend": ["defenderping1", "defenderping2", "defenderping3"],
	"gun": ["gunping1", "gunping2"],
	"ammo": ["ammoping"],
	"helmet": ["helmetping1", "helmetping2"],
	"vest_light": ["lightvestping1", "lightvestping2", "lightvestping3"],
	"vest_heavy": ["heavyvest1", "heavyvest2"],
	"other": ["generalping"],
}

var next_allowed := {}


static func category(item: String) -> String:
	if Gear.is_gun(item):
		return "gun"
	if item.begins_with("ammo_"):
		return "ammo"
	return item if item in ["helmet", "vest_light", "vest_heavy"] else "other"


func resolve(game: Match, id: int, eye: Vector3, way: Vector3) -> Array:
	var now := Time.get_ticks_msec()
	if now < next_allowed.get(id, 0) or not is_equal_approx(way.length_squared(), 1.0):
		return []
	var head := game.head_of(id)
	if eye.distance_to(head) > 1.25:
		return []
	next_allowed[id] = now + COOLDOWN
	var space := game.world.get_world_3d().direct_space_state
	var body: CollisionObject3D = game.player if id == game.session.me() else game.bodies.get(id)
	var ray := PhysicsRayQueryParameters3D.create(head, eye, 1)
	if body:
		ray.exclude = [body.get_rid()]
	if head.distance_squared_to(eye) > 0.001 and space.intersect_ray(ray):
		return []
	ray.from = eye
	ray.to = eye + way * RANGE
	ray.collision_mask = 0xffffffff & ~Barriers.LAYER
	var hit := space.intersect_ray(ray)
	var at: Vector3 = hit.get("position", ray.to)
	var title := ""
	var kind := "attack"
	if game.teams[id] == game.session.DEFENDERS:
		kind = "defend"
		if hit and hit.collider.is_in_group(Props.GROUP):
			kind = "other"
		# Loose equipment is drawn without a collider. Reuse the pickup visibility checks.
		var loot := game.loot as Loot
		var found := loot.in_reach(eye, way, Callable(), minf(Loot.VISIBLE_RANGE, eye.distance_to(at) + 0.1)) if loot else {}
		if found:
			at = found.node.global_position
			title = Gear.title_of(found.item)
			kind = category(found.item)
	if not hit and title.is_empty():
		return []
	return [id, at, title, LINES[kind].pick_random()]
