extends MeshInstance3D
## Driver only: cast ownership, solved transforms, normalized impact footprint
## and cancellation. Each school supplies entirely different layers and motion.
const Furnace = preload("res://scripts/vfx/schools/solar_furnace.gd")
const Lance = preload("res://scripts/vfx/schools/cinnabar_lance.gd")
const Ossuary = preload("res://scripts/vfx/schools/ossuary_spear.gd")
const Bloom = preload("res://scripts/vfx/schools/mourning_bloom.gd")
const Sunbreak = preload("res://scripts/vfx/schools/sunbreak_ray.gd")
const Mantle = preload("res://scripts/vfx/schools/ember_mantle.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Sounds = preload("res://scripts/audio/sfx.gd")
const Orrery = preload("res://scripts/vfx/schools/orrery_seed.gd")

enum Motion { FLIGHT, GATHER, RELEASE, STRIKE, VEST, RAY }
const SEALS := {"fireball": Furnace, "cinder_lance": Lance, "bone_spear": Ossuary,
	"grave_bloom": Bloom, "fire_ray": Sunbreak, "ember_ward": Mantle, "orrery_seed": Orrery}
const FLIGHTS := {"fireball": Furnace, "cinder_lance": Lance, "bone_spear": Ossuary, "grave_bloom": Bloom, "orrery_seed": Orrery}
var _pigments: Array[ShaderMaterial] = []
var _motion: Motion
var _life := 0.0
var _age := 0.0
var _rig: Node3D
var _runner: Node
var _replica_gather := false
var _id := "" # Canonical school of this impression (also used by the rehearsal).
var _cast_id := "" # Activation identity, not the school's art selector.


static func gather(rig: Node3D, runner, definition: Dictionary,
		replica: bool = false) -> MeshInstance3D:
	var id := str(definition.get("id", ""))
	var school := str(definition.get("signature", id))
	if not SEALS.has(school) or not is_instance_valid(rig):
		return null
	var cues: Array = definition.get("cues", [])
	if cues.is_empty():
		return null
	var lead := float(cues[0].get("at", 0.0))
	if lead <= 0.0: # Fire Ray opens on the key itself.
		return null
	var node = new()
	node._setup(school, &"gather", Motion.GATHER)
	node._cast_id = id
	node._runner = runner
	node._replica_gather = replica
	node._rig = rig
	node._life = lead
	rig.add_child(node)
	node.top_level = true
	node._place_gather()
	if not replica:
		runner.cue.connect(node._on_release, CONNECT_ONE_SHOT)
		runner.finished.connect(node._on_finished, CONNECT_ONE_SHOT)
	return node


static func release(parent: Node3D, rig: Node3D, id: String, origin: Vector3,
		direction: Vector3) -> void:
	# This release runs once on the authority's performed cue and once on a
	# guest's reliable release. Flight/beam packets (including Echo) are quiet.
	id = Rules.signature_id(id)
	var beat := "ward" if id == "ember_ward" else ("beam" if id == "fire_ray" else "cast")
	Sounds.rite(id, beat, rig.global_position if beat == "ward" else origin)
	var node = new()
	if id == "ember_ward":
		node._setup(id, &"vest", Motion.VEST)
		node._rig = rig
		node._life = 0.82
		parent.add_child(node)
		node._place_vest()
		for material: ShaderMaterial in node._pigments:
			material.set_shader_parameter(&"staff_local", node.to_local(origin))
	else:
		node._setup(id, &"release", Motion.RELEASE)
		node._life = 0.23
		parent.add_child(node)
		node.global_transform = Transform3D(axis(direction), origin)


static func flight(parent: Node3D, id: String) -> MeshInstance3D:
	var node = new()
	node._setup(id, &"flight", Motion.FLIGHT)
	node.name = "SpellVisual"
	parent.add_child(node)
	node.basis = axis(Vector3.FORWARD)
	return node


static func ray(parent: Node3D) -> MeshInstance3D:
	var node = new()
	node._setup("fire_ray", &"ray", Motion.RAY)
	node.visible = false # No ray at the world origin before the first line solve.
	parent.add_child(node)
	return node


## Reused only at a solved terrain contact. Local +Y points out of the struck surface.
static func ray_contact(parent: Node3D) -> MeshInstance3D:
	var node = new()
	node._setup("fire_ray", &"tip", Motion.FLIGHT)
	parent.add_child(node)
	return node


static func contact(parent: Node3D, id: String, at: Vector3, outward: Vector3,
		radius: float, continues: bool) -> void:
	if not is_instance_valid(parent):
		return
	# A solved collision on the owner or its reliable contact on the mirror;
	# never the speculative flight, expiry, or one of the beam damage ticks.
	Sounds.rite(id, "pass" if continues else "impact", at)
	var node = new()
	var mark := &"burst" if radius > 0.0 else &"contact"
	if not continues and radius <= 0.0:
		if id == "cinder_lance": mark = &"wall"
		elif id == "bone_spear": mark = &"burst"
	var extent := radius if radius > 0.0 else 1.0
	# Life is optical only. The actual hurt, pierce and field booking have
	# already happened. Petals need time to unfurl, molten spray falls sooner.
	node._life = (1.10 if id == "grave_bloom" else 0.78) if radius > 0.0 else 0.44
	node._setup(id, mark, Motion.STRIKE)
	parent.add_child(node)
	node.global_transform = Transform3D(axis(outward).scaled(Vector3.ONE * extent), at)


## Stable local Y along the solved line (including a vertical shot).
static func axis(direction: Vector3) -> Basis:
	var y := direction.normalized() if direction.length_squared() > 0.00001 else Vector3.UP
	var x := y.cross(Vector3.UP if absf(y.y) < 0.95 else Vector3.FORWARD).normalized()
	return Basis(x, y, x.cross(y))


func _setup(id: String, stage: StringName, motion: Motion) -> void:
	_id = id
	_motion = motion
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pigments = SEALS[id].dress(self, stage)


func _ready() -> void:
	set_process(_motion != Motion.FLIGHT and _motion != Motion.RAY)


## FireRay owns these two optical clocks. Ray/tip share the cast's age, but
## a weld starts cold each time the solved line reaches a wall again.
func set_ray_heat(burn: float, wall: float = -1.0) -> void:
	for material in _pigments:
		material.set_shader_parameter(&"burn_age", burn)
		if wall >= 0.0:
			material.set_shader_parameter(&"wall_age", wall)


func _process(delta: float) -> void:
	if _motion == Motion.GATHER:
		if not is_instance_valid(_rig) or not is_instance_valid(_runner):
			queue_free()
			return
		if _replica_gather:
			# The reliable gather may precede the first ABILITY snapshot.
			_age += delta
		else:
			if not _runner.get("active") or _runner.get("active_id") != _cast_id:
				queue_free()
				return
			_age = float(_runner.get("elapsed"))
		_place_gather()
	else:
		_age += delta
		if _motion == Motion.VEST:
			if not is_instance_valid(_rig) or not _rig.is_inside_tree():
				queue_free()
				return
			_place_vest()
	if _age >= _life:
		queue_free()
		return
	for material in _pigments:
		material.set_shader_parameter(&"phase", clampf(_age / _life, 0.0, 1.0))


func _place_vest() -> void:
	var facing := -_rig.global_basis.z
	var yaw := atan2(-facing.x, -facing.z)
	global_transform = Transform3D(Basis(Vector3.UP, yaw), _rig.global_position)


func _place_gather() -> void:
	var at: Vector3 = _rig.cast_origin() if _rig.has_method("cast_origin") else _rig.global_position + Vector3.UP * 1.2
	var dir := -_rig.global_basis.z
	var combat = _runner.get("combat")
	if is_instance_valid(combat):
		var aim: Vector3 = combat.aim_point - at
		if aim.length_squared() > 0.00001:
			dir = aim
	global_transform = Transform3D(axis(dir), at)


func _on_release(_skill: String, _cue: String, _index: int) -> void:
	hide()
	queue_free()


func _on_finished(_skill: String) -> void:
	hide()
	queue_free()
