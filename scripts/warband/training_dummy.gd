extends StaticBody3D
## A fixed, bolted striking fixture, not a creature. There is deliberately no
## health, take_damage, hostile registration, death, status effect or loot API.

const Sfx = preload("res://scripts/audio/sfx.gd")
const MODEL := "res://assets/props/training_dummies/training_dummies.glb"
const PIN := Vector3(0, 0.46, 0)
const PARTS := ["Foot", "Socket", "Bolts", "Spindle", "Cuirass", "Hood", "SleeveL", "SleeveR", "Trim"]
const DAMPING := 5.8
const FREQUENCY := 15.0

## Set before add_child: 0 is the heavy hide pell, 1 the taller sheaf man.
var style := 0
var _pivot: Node3D
var _moving: Array[CollisionShape3D] = []
# In local pin space: pitch (rad), axial travel (m), roll (rad).
var _displacement := Vector3.ZERO
var _speed := Vector3.ZERO
static var _meshes: Dictionary[String, Mesh] = {}
static var _hulls: Dictionary[String, Shape3D] = {}


func _ready() -> void:
	collision_layer = 2
	collision_mask = 0
	set_physics_process(false)
	_pivot = Node3D.new()
	_pivot.name = "SocketPin"
	_pivot.position = PIN
	add_child(_pivot)
	if _meshes.is_empty():
		# Only resources outlive the room. No model nodes, shape owners, clocks
		# or per-target materials in the cache. Build on first room entry only.
		var sheet := (load(MODEL) as PackedScene).instantiate()
		for part: MeshInstance3D in sheet.find_children("*", "MeshInstance3D", true, false):
			_meshes[str(part.name)] = part.mesh
		sheet.free()
	var prefix := "Straw_" if style == 1 else "Hide_"
	for part_name: String in PARTS:
		var key := prefix + part_name
		var mesh := _meshes[key]
		var moving := part_name not in ["Foot", "Socket", "Bolts"]
		var skin := MeshInstance3D.new()
		skin.name = part_name
		skin.mesh = mesh
		if moving:
			skin.position = -PIN
			_pivot.add_child(skin)
		else:
			add_child(skin)
		# Convex envelopes of the actual sewn sections catch a shaft on the
		# shoulder or hood, but leave the daylight beside the spindle open.
		if part_name in ["Trim", "Bolts"]:
			continue
		if not _hulls.has(key):
			_hulls[key] = mesh.create_convex_shape(true, false)
		var solid := CollisionShape3D.new()
		solid.shape = _hulls[key]
		add_child(solid)
		if moving:
			_moving.append(solid)


func get_aim_position() -> Vector3:
	return to_global(Vector3(0, 1.312 if style == 1 else 1.302, 0))


## A caught shaft takes the transform of the surface it actually hit. A pin
## may move, a floor bolt cannot. Neither turns the shaft into a pickup.
func training_anchor(shape_index: int) -> Node3D:
	var solid := shape_owner_get_owner(shape_find_owner(shape_index)) as CollisionShape3D
	return _pivot if _moving.has(solid) else self


## Entered only by a solved combat contact. Neither a camera aim nor a button
## press dispatches this. The network wire only ever enters show_practice_hit.
func receive_training_hit(direction: Vector3, amount: float) -> void:
	if not direction.is_finite() or not is_finite(amount) or amount <= 0.0:
		return
	if not is_multiplayer_authority():
		return
	var flow := get_node_or_null("/root/GameFlow")
	var session = flow.get("session") if flow != null else null
	if is_instance_valid(session) and session.role() == "client":
		return
	# At the centre of a radial impact there is no invented lateral push:
	# the stuffing compresses vertically against its socket instead.
	var heading := direction.normalized() if not direction.is_zero_approx() else Vector3.DOWN
	var strength := clampf(sqrt(amount / 80.0), 0.12, 1.0)
	show_practice_hit(heading, strength)
	if is_instance_valid(session) and session.role() == "host":
		session.send_roguelite_event({"t":"armory_dummy", "dummy":str(name),
			"direction":heading, "strength":strength})


func show_practice_hit(direction: Vector3, strength: float) -> void:
	if not direction.is_finite() or direction.is_zero_approx() or not is_finite(strength) or strength <= 0.0:
		return
	var heading := (global_basis.inverse() * direction).normalized()
	var kick := Vector3(heading.z, heading.y * 0.16, -heading.x)
	_speed = (_speed + kick * lerpf(1.2, 3.5, minf(strength, 1.0))).limit_length(4.5)
	_speed.y = clampf(_speed.y, -0.62, 0.62)
	set_physics_process(true)
	if is_visible_in_tree():
		Sfx.field_sound("block_wood", get_aim_position())


func _physics_process(delta: float) -> void:
	# Closed-form damped spring: a second hit adds momentum to the existing
	# swing rather than teleporting the model back to its windup pose.
	var decay := exp(-DAMPING * delta)
	var c := cos(FREQUENCY * delta)
	var s := sin(FREQUENCY * delta) / FREQUENCY
	var old := _displacement
	_displacement = decay * (old * c + (_speed + DAMPING * old) * s)
	_speed = decay * (_speed * c - (DAMPING * _speed + (DAMPING * DAMPING + FREQUENCY * FREQUENCY) * old) * s)
	if _speed.length_squared() < 0.000016 and _displacement.length_squared() < 0.00000016:
		_speed = Vector3.ZERO
		_displacement = Vector3.ZERO
		set_physics_process(false)
	var tilt := Basis.from_euler(Vector3(_displacement.x, 0, _displacement.z))
	_pivot.transform = Transform3D(tilt, PIN + Vector3.UP * _displacement.y)
	var posed := Transform3D(tilt, _pivot.position - tilt * PIN)
	for solid in _moving:
		solid.transform = posed
