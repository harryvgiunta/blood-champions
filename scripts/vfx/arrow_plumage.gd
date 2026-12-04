extends RefCounted
## The real arrow owns this lightweight optical wake, host and guest alike.
const Falcon = preload("res://scripts/vfx/schools/falcon_volley.gd")
const Thorn = preload("res://scripts/vfx/schools/thorn_arrow.gd")

static func attach(node: Node3D, id: String, index: int) -> void:
	match id:
		"barrage", "rain_of_ash", "triple_volley": Falcon.flight(node, id, index)
		"snap_shot", "skewer", "piercing_shot": Thorn.flight(node, id, index)
