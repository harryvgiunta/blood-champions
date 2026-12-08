extends RefCounted
## Rank changes the finished body, not its species, loadout, life or authority.
## Both families use the same factors; all distances here are in body-local metres.
const WINDUP_SCALE := 0.45 # ranked rite and native spell tells; never effect duration

static func size(boss: bool) -> float:
	return 1.50 if boss else 1.30


static func pace(boss: bool) -> float:
	return 1.15 if boss else 1.12


static func power(boss: bool) -> float:
	return 1.65 if boss else 1.35


static func resize_capsule(collider: CollisionShape3D, ratio: float) -> void:
	# Both constructors allocate one capsule per body. Record both dimensions
	# first: Godot enforces height >= diameter while either setter is running.
	var shape := collider.shape as CapsuleShape3D
	var height := shape.height * ratio
	shape.radius *= ratio
	shape.height = height
	collider.position.y = height * 0.5


static func tag_height(body: Node3D, collider: CollisionShape3D, head: Vector3, head_half: float) -> float:
	var capsule_top := collider.position.y + (collider.shape as CapsuleShape3D).height * 0.5
	return maxf(capsule_top, body.to_local(head).y + head_half) + 0.35
