extends RefCounted


## Start just outside the charge wall on the target's side.
static func exposed(world: GameWorld, at: Vector3, normal: Vector3, target: Vector3) -> bool:
	var side := 1.0 if (target - at).dot(normal) > 0.0 else -1.0
	return world.is_clear(at + normal * 0.3 * side, target)


static func velocity(way: Vector3, damage: float) -> Vector3:
	return (way.normalized() + Vector3.UP * 0.35) * clampf(damage * 0.055, 0.0, 9.0)
