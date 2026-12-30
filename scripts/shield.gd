extends AnimatableBody3D
## Equipped shield. The face is local -Z, so a look-at basis points the
## boss at the blocker's forward. It is a moving physical body on the shield
## layer so arrows can strike it passively, without adding a hitbox to the
## character capsule.

const Geo = preload("res://scripts/geo.gd")
const Art = preload("res://scripts/weapon_art.gd")
const MODELS := ["shield_buckler", "shield_kite", "shield_tower", "shield_wood"]
const SHIELD_LAYER := 8
## All four sculptures share the kite's grip frame, not its outline.
const RADIUS := 0.36
const THICKNESS := 0.06
## Buckler, kite, tower, and the lashed planks of the makeshift tier.
const VARIANT_RADII := [0.26, 0.36, 0.48, 0.34]
## The hand closes around the raised bar, not the disc centre. Dimensions here
## belong to the kite; the bar and both mountings scale with the other boards.
const GRIP_Z := 0.145
const GRIP_LENGTH := 0.24
const GRIP_RADIUS := 0.020

var variant := 1
var bearer: Node3D
var _visual: Node3D
var _shape: CylinderShape3D
var _board: MeshInstance3D

func _ready() -> void:
	collision_layer = SHIELD_LAYER
	collision_mask = 0
	sync_to_physics = true
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	_build()
	_shape = CylinderShape3D.new()
	_shape.radius = RADIUS
	_shape.height = THICKNESS
	var collider := CollisionShape3D.new()
	collider.shape = _shape
	collider.rotation.x = PI * 0.5
	add_child(collider)
	visible = false
	set_variant(variant)
	set_active(false)

func _build() -> void:
	_board = Art.mount(_visual, MODELS[clampi(variant,0,MODELS.size()-1)])
	# A separate, measured palm contact on the real raised bar. Sample the
	# leather patch of the same atlas instead of stretching the whole sheet.
	var hide := Geo.material(Color("edddcf"))
	hide.albedo_texture = load("res://assets/props/weapons/armory_albedo.png")
	hide.normal_enabled = true
	hide.normal_texture = load("res://assets/props/weapons/armory_normal.png")
	hide.roughness_texture = load("res://assets/props/weapons/armory_orm.png")
	hide.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	hide.uv1_scale = Vector3(.228,.228,1)
	hide.uv1_offset = Vector3(.011,.511,0)
	var bar := Geo.cylinder(_visual,GRIP_RADIUS,GRIP_RADIUS,GRIP_LENGTH,
		Vector3(0,0,GRIP_Z),hide,16)
	bar.name = "GripBar"

func set_variant(index: int) -> void:
	variant = clampi(index,0,VARIANT_RADII.size()-1)
	var target := radius()
	if _shape != null:
		_shape.radius = target
		_shape.height = THICKNESS*(target/RADIUS)
	if _visual != null:
		# The shared construction scales to the variant; thickness included.
		var factor := target/RADIUS
		_visual.scale = Vector3(factor,factor,factor)
	if _board != null:
		_board.mesh = Art.model(MODELS[variant])

func radius() -> float:
	return float(VARIANT_RADII[clampi(variant,0,VARIANT_RADII.size()-1)])

func visible_basis() -> Basis:
	return _visual.global_basis.orthonormalized()

func present_offset(offset: Transform3D) -> void:
	var factor := radius()/RADIUS
	_visual.transform = Transform3D(offset.basis.scaled_local(Vector3.ONE*factor),offset.origin)

func grip_depth() -> float:
	return GRIP_Z*radius()/RADIUS

func set_active(active: bool) -> void:
	visible = active
	collision_layer = SHIELD_LAYER if active else 0

func is_shield() -> bool:
	return true

## A swept hit can reach the board or the character capsule first. Both ask the
## same defender; a paid block identifies the body to exclude from any blast.
static func intercept(collider: Object, incoming: Vector3, source_id: int, attacker, at: Vector3) -> Node3D:
	if collider != null and collider.has_method("intercept_meatball"):
		return collider.intercept_meatball(incoming, source_id, attacker if is_instance_valid(attacker) else null, at)
	var body: Node3D = collider.get("bearer") if collider.has_method("is_shield") else collider as Node3D
	if body != null and body.has_method("block_ranged"):
		if body.block_ranged(incoming, source_id, attacker if is_instance_valid(attacker) else null, at):
			return body
	return null

## Preserve the actual flight for a lowered shield's passive intercept. Other
## victims keep their usual damage interface.
static func damage_ranged(target: Object, amount: float, source_id: int, headshot: bool, incoming: Vector3) -> void:
	if target.has_method("receive_ranged"):
		target.receive_ranged(amount, source_id, headshot, incoming)
	else:
		target.take_damage(amount, source_id, headshot)
