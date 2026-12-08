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
const ActionInk = preload("res://scripts/vfx/action_ink.gd")

enum Motion { FLIGHT, GATHER, RELEASE, STRIKE, VEST, RAY }
const SEALS := {"fireball": Furnace, "cinder_lance": Lance, "bone_spear": Ossuary,
	"grave_bloom": Bloom, "fire_ray": Sunbreak, "ember_ward": Mantle, "orrery_seed": Orrery}
# Pigment of the moving light and the air behind it. Use the performance id,
# not the damage simulation (splinters and a bone harpoon are different).
const FLIGHTS := {
	"fireball": [Color("ff9e36"), Color("72463d")],
	"cinder_lance": [Color("ffcc82"), Color("bd7567")],
	"bone_spear": [Color("f5e2ba"), Color("76b6b0")],
	"splinter_bolt": [Color("a6ffdc"), Color("86a9a4")],
	"grave_bloom": [Color("a4df65"), Color("56635b")],
	"orrery_seed": [Color("ffd16d"), Color("8688bb")],
}
var _pigments: Array[ShaderMaterial] = []
var _motion: Motion
var _life := 0.0
var _age := 0.0
var _id := "" # Canonical school of this impression (also used by the rehearsal).

static func release(parent: Node3D, rig: Node3D, id: String, origin: Vector3,
		direction: Vector3) -> void:
	# This release runs once on the authority's performed cue and once on a
	# guest's reliable release. Flight/beam packets (including Echo) are quiet.
	var school := Rules.signature_id(id)
	var beat := "ward" if school == "ember_ward" else ("beam" if school == "fire_ray" else "cast")
	var heading := direction.normalized()
	ActionInk.beat(parent, rig, id, beat, 0, heading, origin + heading, origin)
	Sounds.rite(school, beat, rig.global_position if beat == "ward" else origin)
	if beat == "cast" and FLIGHTS.has(id):
		var tint: Color = FLIGHTS[id][0]
		ActionInk.flash(parent, origin, tint, 1.9, 2.4, 0.19)


static func flight(parent: Node3D, id: String, performed := false) -> MeshInstance3D:
	var node = new()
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
		ActionInk.mount(node, id, "flight")
	return node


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
	# A solved collision on the owner or its reliable contact on the mirror;
	# never the speculative flight, expiry, or one of the beam damage ticks.
	var event := "pass" if continues else "impact"
	var school := Rules.signature_id(id)
	Sounds.rite(school, event, at)
	var extent := radius if radius > 0.0 else 1.0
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
	set_process(_motion == Motion.STRIKE)


## FireRay owns these two optical clocks. Ray/tip share the cast's age, but
## a weld starts cold each time the solved line reaches a wall again.
func set_ray_heat(burn: float, wall: float = -1.0) -> void:
	for material in _pigments:
		material.set_shader_parameter(&"burn_age", burn)
		if wall >= 0.0:
			material.set_shader_parameter(&"wall_age", wall)


func _process(delta: float) -> void:
	_age += delta
	if _age >= _life:
		queue_free()
		return
	for material in _pigments:
		material.set_shader_parameter(&"phase", clampf(_age / _life, 0.0, 1.0))

