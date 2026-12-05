extends RefCounted
## The real arrow owns this lightweight optical wake, host and guest alike.
const Rules = preload("res://scripts/ability_rules.gd")
const Falcon = preload("res://scripts/vfx/schools/falcon_volley.gd")
const Thorn = preload("res://scripts/vfx/schools/thorn_arrow.gd")
const Heron = preload("res://scripts/vfx/schools/heron_flight.gd")
const Belfry = preload("res://scripts/vfx/schools/belfry_bolt.gd")

static func attach(node: Node3D, id: String, index: int) -> void:
	id = Rules.signature_id(id)
	match id:
		"barrage", "rain_of_ash", "triple_volley": Falcon.flight(node, id, index)
		"snap_shot", "skewer", "piercing_shot": Thorn.flight(node, id, index)
		"heron_flight": Heron.flight(node, id, index)
		"belfry_bolt": Belfry.flight(node, id, index)
