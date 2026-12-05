extends StaticBody3D
## A fixed, bolted striking fixture, not a creature. There is deliberately no
## health, take_damage, hostile registration, death, status effect or loot API.

const Sfx = preload("res://scripts/audio/sfx.gd")
const MODEL := "res://assets/props/training_dummies/training_dummies.glb"
const PIN := Vector3(0, 0.46, 0)
const PARTS := ["Foot", "Socket", "Bolts", "Spindle", "Cuirass", "Hood", "SleeveL", "SleeveR", "Trim"]
const DAMPING := 5.8
const FREQUENCY := 15.0
const DPS_SECONDS := 2

## Set before add_child: 0 is the heavy hide pell, 1 the taller sheaf man.
var style := 0
var _pivot: Node3D
var _moving: Array[CollisionShape3D] = []
# In local pin space: pitch (rad), axial travel (m), roll (rad).
var _displacement := Vector3.ZERO
var _speed := Vector3.ZERO
# One damage bucket per physics tick. Multiple contacts on one tick share a
# bucket, including hits from different players; different pells share nothing.
var _buckets := PackedFloat64Array()
var _bucket := 0
var _ticks_left := 0
var _window_damage := 0.0
var _meter := Label3D.new()
var _dps_tenths := 0
var _revision := 0
static var _meshes: Dictionary[String, Mesh] = {}
static var _hulls: Dictionary[String, Shape3D] = {}


func _ready() -> void:
	collision_layer = 2
	collision_mask = 0
	set_physics_process(false)
	_buckets.resize(DPS_SECONDS * Engine.physics_ticks_per_second)
	_meter.name = "DpsMeter"
	_meter.position.y = 2.46
	_meter.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_meter.pixel_size = 0.005
	_meter.font_size = 56
	_meter.outline_size = 10
	_meter.modulate = Color("ffe5a8")
	_meter.outline_modulate = Color("231914")
	_meter.text = "0.0 DPS"
	add_child(_meter) # Attached to the foot, not the rocking spindle.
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
## press dispatches this. Replicas only draw the host's presentation receipt.
func receive_training_hit(direction: Vector3, amount: float) -> void:
	if not direction.is_finite() or not is_finite(amount) or amount <= 0.0:
		return
	if not is_multiplayer_authority():
		return
	var session = _session()
	if is_instance_valid(session) and session.role() == "client":
		return
	# At the centre of a radial impact there is no invented lateral push:
	# the stuffing compresses vertically against its socket instead.
	var heading := direction.normalized() if not direction.is_zero_approx() else Vector3.DOWN
	var strength := clampf(sqrt(amount / 80.0), 0.12, 1.0)
	_buckets[_bucket] += amount
	_window_damage += amount
	_ticks_left = _buckets.size()
	_set_dps(roundi(_window_damage * 10.0 / DPS_SECONDS))
	show_practice_hit(heading, strength)
	_publish_meter(session, heading, strength)


func _session():
	var flow := get_node_or_null("/root/GameFlow")
	return flow.get("session") if flow != null else null


func _set_dps(tenths: int) -> void:
	if _dps_tenths != tenths:
		_dps_tenths = tenths
		_meter.text = "%.1f DPS" % (tenths * 0.1)


## Absolute, ordered readings: snapshotting a late join does not replay a hit,
## and neither packet timing nor a guest's predicted flight prices a blow.
func practice_meter_packet(world_id: int) -> Dictionary:
	return {"t":"armory_dummy", "world":world_id, "dummy":str(name),
		"revision":_revision, "dps_tenths":_dps_tenths}


func _publish_meter(session, heading := Vector3.ZERO, strength := 0.0) -> void:
	_revision += 1
	if not is_instance_valid(session) or session.role() != "host":
		return
	var receipt := practice_meter_packet(session.world.get_instance_id())
	if strength > 0.0:
		receipt.direction = heading
		receipt.strength = strength
	session.send_roguelite_event(receipt)


func apply_practice_receipt(packet: Dictionary) -> void:
	if not packet.get("revision") is int or packet.revision <= _revision \
			or not packet.get("dps_tenths") is int or packet.dps_tenths < 0:
		return
	_revision = packet.revision
	_set_dps(packet.dps_tenths)
	if packet.has("direction"):
		show_practice_hit(packet.direction, packet.strength)


func _advance_meter() -> void:
	if _ticks_left == 0:
		return
	_ticks_left -= 1
	_bucket = (_bucket + 1) % _buckets.size()
	var expired := _buckets[_bucket]
	if expired == 0.0:
		return
	_buckets[_bucket] = 0.0
	_window_damage = maxf(0.0, _window_damage - expired) if _ticks_left > 0 else 0.0
	var tenths := roundi(_window_damage * 10.0 / DPS_SECONDS)
	if tenths != _dps_tenths:
		_set_dps(tenths)
		_publish_meter(_session()) # An expiry is silent; it can't kick the spindle.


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
	_advance_meter()
	if _speed == Vector3.ZERO and _displacement == Vector3.ZERO:
		set_physics_process(_ticks_left > 0)
		return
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
		set_physics_process(_ticks_left > 0)
	var tilt := Basis.from_euler(Vector3(_displacement.x, 0, _displacement.z))
	_pivot.transform = Transform3D(tilt, PIN + Vector3.UP * _displacement.y)
	var posed := Transform3D(tilt, _pivot.position - tilt * PIN)
	for solid in _moving:
		solid.transform = posed
