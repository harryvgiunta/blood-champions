extends MeshInstance3D
## Driver only: cast ownership, solved transforms, normalized impact footprint
## and cancellation. LEGACY_STAFF retains school sculptures; performed spells
## outside that set own independent ActionInk pages even when sharing audio.
const Furnace = preload("res://scripts/vfx/schools/solar_furnace.gd")
const Lance = preload("res://scripts/vfx/schools/cinnabar_lance.gd")
const Ossuary = preload("res://scripts/vfx/schools/ossuary_spear.gd")
const Bloom = preload("res://scripts/vfx/schools/mourning_bloom.gd")
const Sunbreak = preload("res://scripts/vfx/schools/sunbreak_ray.gd")
const Mantle = preload("res://scripts/vfx/schools/ember_mantle.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Sounds = preload("res://scripts/audio/sfx.gd")
const Orrery = preload("res://scripts/vfx/schools/orrery_seed.gd")
const ActionInk = preload("res://scripts/vfx/action_ink.gd")

enum Motion { FLIGHT, GATHER, RELEASE, STRIKE, VEST, RAY }
const SEALS := {"fireball": Furnace, "cinder_lance": Lance, "bone_spear": Ossuary,
	"grave_bloom": Bloom, "fire_ray": Sunbreak, "ember_ward": Mantle, "orrery_seed": Orrery}
const STAFF_IDS := ["fireball", "cinder_lance", "bone_spear", "grave_bloom", "fire_ray", "ember_ward", "orrery_seed",
	"splinter_bolt", "thorn_lance", "sporeburst", "frost_shard", "winter_star", "sun_cinder", "blood_needle"]
## Exact catalog IDs using pre-ActionInk school sculptures instead of ActionInk.
const LEGACY_STAFF := {
	"fireball": Furnace,
	"bone_spear": Ossuary,
	"grave_bloom": Bloom,
	"ember_ward": Mantle,
	"orrery_seed": Orrery,
	"splinter_bolt": Ossuary,
}
# Pigment of the moving light and the air behind it. Use the performance id,
# not the damage simulation (splinters and a bone harpoon are different).
const FLIGHTS := {
	"fireball": [Color("ff9e36"), Color("72463d")],
	"cinder_lance": [Color("ffcc82"), Color("bd7567")],
	"bone_spear": [Color("f0e6cc"), Color("78629c")],
	"splinter_bolt": [Color("66dfff"), Color("448fd4")],
	"grave_bloom": [Color("a4df65"), Color("56635b")],
	"orrery_seed": [Color("84f368"), Color("208451")],
	"thorn_lance": [Color("43fa72"), Color("107442")],
	"sporeburst": [Color("c1fa30"), Color("7cae28")],
	"frost_shard": [Color("55d9ff"), Color("2679ff")],
	"winter_star": [Color("95efff"), Color("4c94ff")],
	"sun_cinder": [Color("ff9123"), Color("d73a12")],
	"blood_needle": [Color("ff1644"), Color("ad002f")],
}
var _pigments: Array[ShaderMaterial] = []
var _motion: Motion
var _life := 0.0
var _age := 0.0
var _rig: Node3D
var _runner: Node
var _replica_gather := false
var _id := "" # Canonical school of this impression (also used by the rehearsal).
var _cast_id := "" # Activation identity, not the school's art selector.
var _corona: Node3D


static func is_legacy_staff(id: String) -> bool:
	return LEGACY_STAFF.has(id)


static func is_legacy_flight(id: String) -> bool:
	return LEGACY_STAFF.has(id) and id != "ember_ward"


static func cancel_gather(rig: Node3D, id: String) -> void:
	var key := StringName("staff_gather_" + id)
	if not is_instance_valid(rig) or not rig.has_meta(key):
		return
	var node = rig.get_meta(key)
	rig.remove_meta(key)
	if is_instance_valid(node):
		node.hide()
		node.queue_free()


static func gather(rig: Node3D, runner, definition: Dictionary, replica: bool = false, owns_pose: bool = true) -> MeshInstance3D:
	var id := str(definition.get("id", ""))
	if not LEGACY_STAFF.has(id) or not is_instance_valid(rig):
		return null
	if owns_pose: cancel_gather(rig, id)
	var cues: Array = definition.get("cues", [])
	if cues.is_empty():
		return null
	var lead := float(cues[0].get("at", 0.0))
	if lead <= 0.0:
		return null
	var node = new()
	node._setup_school(LEGACY_STAFF[id], id, &"gather", Motion.GATHER)
	node._cast_id = id
	node._runner = runner
	node._replica_gather = replica or not is_instance_valid(runner)
	node._rig = rig
	node._life = lead
	rig.add_child(node)
	node.top_level = true
	node._place_gather()
	if owns_pose:
		var key := StringName("staff_gather_" + id)
		rig.set_meta(key, node)
		node.tree_exiting.connect(func():
			if rig.has_meta(key) and rig.get_meta(key) == node: rig.remove_meta(key), CONNECT_ONE_SHOT)
	if not node._replica_gather:
		if runner.has_signal(&"cue"): runner.cue.connect(node._on_release, CONNECT_ONE_SHOT)
		if runner.has_signal(&"finished"): runner.finished.connect(node._on_finished, CONNECT_ONE_SHOT)
	return node


static func release(parent: Node3D, rig: Node3D, id: String, origin: Vector3,
		direction: Vector3) -> void:
	# This release runs once on the authority's performed cue and once on a
	# guest's reliable release. Flight/beam packets (including Echo) are quiet.
	cancel_gather(rig, id)
	var school := Rules.signature_id(id)
	var beat := "ward" if school == "ember_ward" else ("beam" if school == "fire_ray" else "cast")
	if LEGACY_STAFF.has(id):
		Sounds.rite(school, beat, rig.global_position if beat == "ward" else origin)
		if not is_instance_valid(parent): return
		var node = new()
		if id == "ember_ward":
			node._setup_school(LEGACY_STAFF[id], id, &"vest", Motion.VEST)
			node._rig = rig
			node._life = 0.82
			parent.add_child(node)
			node._place_vest()
			for material: ShaderMaterial in node._pigments:
				material.set_shader_parameter(&"staff_local", node.to_local(origin))
		else:
			node._setup_school(LEGACY_STAFF[id], id, &"release", Motion.RELEASE)
			node._life = 0.23
			parent.add_child(node)
			node.global_transform = Transform3D(axis(direction), origin)
		return
	var heading := direction.normalized()
	ActionInk.beat(parent, rig, id, beat, 0, heading, origin + heading, origin)
	Sounds.rite(school, beat, rig.global_position if beat == "ward" else origin)
	if beat == "cast" and FLIGHTS.has(id):
		var tint: Color = FLIGHTS[id][0]
		ActionInk.flash(parent, origin, tint, 1.9, 2.4, 0.19)


static func flight(parent: Node3D, id: String, performed := false) -> MeshInstance3D:
	var node = new()
	if LEGACY_STAFF.has(id):
		node._setup_school(LEGACY_STAFF[id], id, &"flight", Motion.FLIGHT)
		node.basis = axis(Vector3.FORWARD)
		node.name = "SpellVisual"
		parent.add_child(node)
		return node
	if not performed:
		# A proc, for instance Fortune Spur, isn't another performance. It
		# keeps its own native sculpture: local +Y along the shot.
		node._setup(Rules.signature_id(id), &"flight", Motion.FLIGHT)
		node.basis = axis(Vector3.FORWARD)
	else:
		node._id = id
		node._motion = Motion.FLIGHT
	node.name = "SpellVisual"
	parent.add_child(node)
	if performed:
		# The interpolated tip already has -Z along travel, +Z in its wake.
		var mount := ActionInk.mount(node, id, "flight")
		if id == "sun_cinder" and mount != null:
			for page: MeshInstance3D in mount.get_children():
				if page.mesh.resource_name == "sun_cinder/flight@corona": node._corona = page
	return node


# Only a confirmed continuation sheds the outer train. Removing the page
# from the carrier keeps the next leg and any later ricochets bare.
func shed_corona() -> void:
	if is_instance_valid(_corona):
		_corona.hide()
		_corona.queue_free()
		_corona = null


static func ray(parent: Node3D) -> MeshInstance3D:
	var node = new()
	node._id = "fire_ray"
	node._motion = Motion.RAY
	node.visible = false # No ray at the world origin before the first line solve.
	parent.add_child(node)
	ActionInk.mount(node, "fire_ray", "ray")
	return node


## Reused only at a solved terrain contact. Local +Y points out of the struck surface.
static func ray_contact(parent: Node3D) -> MeshInstance3D:
	var node = new()
	node._setup("fire_ray", &"tip", Motion.FLIGHT)
	parent.add_child(node)
	return node


static func contact(parent: Node3D, id: String, at: Vector3, outward: Vector3,
		radius: float, continues: bool, terrain := false, performed := true) -> void:
	if not is_instance_valid(parent):
		return
	if id == "ember_edge":
		var spark = new()
		spark._life = 0.28
		spark._setup_school(Furnace, id, &"burst", Motion.STRIKE)
		parent.add_child(spark)
		# The furnace halo spans several local units; this is a contact pop,
		# not a full fireball plume covering the wielder's torso.
		var scale_factor := minf(radius * 0.4, 0.5)
		spark.global_transform = Transform3D(axis(outward).scaled(Vector3.ONE * scale_factor), at)
		return
	# A solved collision on the owner or its reliable contact on the mirror;
	# never the speculative flight, expiry, or one of the beam damage ticks.
	var event := "pass" if continues else "impact"
	var school := Rules.signature_id(id)
	Sounds.rite(school, event, at)
	var extent := radius if radius > 0.0 else 1.0
	if LEGACY_STAFF.has(id):
		var legacy_node = new()
		var mark := &"burst" if radius > 0.0 else &"contact"
		if not continues and radius <= 0.0 and id in ["splinter_bolt", "bone_spear"]:
			mark = &"burst"
		legacy_node._life = (1.10 if id == "grave_bloom" else 0.78) if radius > 0.0 else 0.44
		legacy_node._setup_school(LEGACY_STAFF[id], id, mark, Motion.STRIKE)
		parent.add_child(legacy_node)
		legacy_node.global_transform = Transform3D(axis(outward).scaled(Vector3.ONE * extent), at)
		return
	if not continues and FLIGHTS.has(id):
		ActionInk.flash(parent, at + outward.normalized() * 0.16, FLIGHTS[id][0], clampf(1.4 + radius, 1.7, 4.5), 3.8, 0.44)
	if performed:
		# Pages are baked in metres at the catalogue blast radius. Only scale
		# the *change* from the normal footprint; a point rite that acquired
		# splash has a unit contact page. A pass is never a blast.
		var effect: Dictionary = Rules.by_id(id).get("effect", {})
		var base := float(effect.get("radius", 0.0))
		if continues: extent = 1.0
		elif radius > 0.0 and base > 0.0: extent = radius / base
		ActionInk.impact(parent, id, at, outward, event, extent, terrain)
		return
	# An unperformed projectile retains its own impact art, never an ability page.
	var node = new()
	var mark := &"burst" if radius > 0.0 else &"contact"
	if not continues and radius <= 0.0:
		if id == "cinder_lance": mark = &"wall"
		elif id == "bone_spear": mark = &"burst"
	id = school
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
	_setup_school(SEALS[id], id, stage, motion)


func _setup_school(school_class, id: String, stage: StringName, motion: Motion) -> void:
	_id = id
	_motion = motion
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Fortune's native harpoon shares this sculpture. Do not change its
	# material when binding the frozen leaves to Splinter Bolt.
	if id == "splinter_bolt":
		_pigments = Ossuary.dress(self, stage, true)
	else:
		_pigments = school_class.dress(self, stage)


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
		if not is_instance_valid(_rig):
			queue_free()
			return
		if _replica_gather:
			_age += delta
		else:
			if not is_instance_valid(_runner) or not _runner.get("active") or _runner.get("active_id") != _cast_id:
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
	if is_instance_valid(_runner):
		var combat = _runner.get("combat")
		if is_instance_valid(combat):
			var aim: Vector3 = combat.aim_point - at
			if aim.length_squared() > 1e-05:
				dir = aim
	global_transform = Transform3D(axis(dir), at)


func _on_release(_skill: String, _cue: String, _index: int) -> void:
	hide()
	queue_free()


func _on_finished(_skill: String) -> void:
	hide()
	queue_free()
