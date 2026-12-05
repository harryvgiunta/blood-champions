extends StaticBody3D
## A damage contact, not an actor. Layer 2 is the run's melee target mask
## (arrows and staff bolts raycast 1|2). Layer 1 would stop the blade's world
## sweep *before* damage. No brain, hostile group, health bar or death signal.

signal struck(body: StaticBody3D, amount: float, source: int)

const Art = preload("res://scripts/roguelite/breakable_art.gd")
const POOLS := {"powder_keg": 24.0, "life_font": 36.0, "wind_font": 30.0,
	"guild_cache": 42.0, "breach_seal": 60.0}

var kind := ""
var serial := 0
var visual_seed := 0
var replica := false
var health := 0.0
var alive := true
var version := 0
var _model: Art.RelicMesh
var _aim_height := 0.7


func configure(id: int, item: String, variation: int, mirror: bool) -> void:
	serial = id
	kind = item
	visual_seed = variation
	replica = mirror
	health = POOLS[kind]
	name = "FieldRelic%d" % id
	collision_layer = 2
	collision_mask = 0


func _ready() -> void:
	_model = Art.mount(self, kind, visual_seed) as Art.RelicMesh
	var hit := CollisionShape3D.new()
	# The intact batch uses the authored mesh bounds (not the shatter's arcs).
	var bounds: AABB = _model.transform * _model.multimesh.custom_aabb
	hit.position = bounds.get_center()
	_aim_height = hit.position.y
	if kind in ["guild_cache", "breach_seal"]:
		var box := BoxShape3D.new()
		box.size = bounds.size
		hit.shape = box
	else:
		var hull := CylinderShape3D.new()
		hull.radius = (bounds.size.x + bounds.size.z) * 0.25
		hull.height = bounds.size.y
		hit.shape = hull
	add_child(hit)


func get_aim_position() -> Vector3:
	return global_position + Vector3.UP * _aim_height


func receive_relic_hit(amount: float, source: int) -> void:
	if alive and not replica and is_finite(amount) and amount > 0.0:
		struck.emit(self, amount, source)


func show_wear(impact: bool = true) -> void:
	Art.strike(_model, health / float(POOLS[kind]), impact)


## Retire the contact synchronously: duplicate blows in the same tick can
## neither open it twice nor spend another missile on an invisible collider.
func retire() -> void:
	alive = false
	collision_layer = 0
	hide()
	queue_free()
