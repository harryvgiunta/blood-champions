class_name SummonedDemon
extends CharacterBody3D
## Necromancy Keystone Summon: Towering Crimson-Armored Dreadlord built on the
## 65-bone Plate-Armored rig with forged blood-crimson steel, curved sweeping
## dark horns, glowing scarlet forehead sigil, branching obsidian-and-magma
## skeletal wing-spurs, iron chest chains, and a blazing molten fire greatsword.

const Archer = preload("res://scripts/archer.gd")
const State = preload("res://scripts/player_state.gd")
const Elements = preload("res://scripts/elements.gd")
const Feedback = preload("res://scripts/skills/skill_feedback.gd")
const ProcFx = preload("res://scripts/roguelite/proc_fx.gd")
const MinionImmolation = preload("res://scripts/skills/minion_immolation.gd")
const Sfx = preload("res://scripts/audio/sfx.gd")

const KEY := &"summoned_demon"
const GROUP := &"skill_demons"
const BASE_DURATION := 30.0
const DURATION_PER_LEVEL := 4.0
const BASE_HEALTH := 280.0
const DEMON_SCALE := 1.38
const MOVE_SPEED := 5.8
const SCAN_RANGE := 24.0
const CLEAVE_REACH := 3.25
const SLAM_RADIUS := 4.35
const ATTACK_INTERVAL := 1.06
const ESCORT_OFFSET := Vector3(2.4, 0.0, 1.4)

var caster
var cast
var alive := true
var replica := false
var health := BASE_HEALTH
var max_health := BASE_HEALTH
var left := BASE_DURATION
var damage_base := 48.0
var rig: Archer
var _target: Node3D
var _scan_cd := 0.0
var _attack_cd := 0.30
var _swing_time := 0.0
var _swing_duration := 0.56
var _swing_hit_done := false
var _swing_count := 0
var _swing_is_slam := false
var _anim_t := 0.0
var _wings_pivot: Node3D
var _tail_pivot: Node3D
var _sword_light: OmniLight3D
var _flame_aura: Array[MeshInstance3D] = []
var _timer_label: Label3D
var _last_timer_sec := -1


static func deploy(skill_cast, lifetime: float) -> Node3D:
	var owner_body = skill_cast.actor
	if not is_instance_valid(owner_body):
		return null
	clear(owner_body)
	var demon = new()
	demon.caster = owner_body
	demon.cast = skill_cast
	demon.left = lifetime
	var run = skill_cast.run
	var minion_dmg := 1.0 + maxf(-0.5, float(run.engine.stat("minion_damage_mult"))) if is_instance_valid(run) else 1.0
	var minion_life := 1.0 + maxf(-0.5, float(run.engine.stat("minion_life_mult"))) if is_instance_valid(run) else 1.0
	var base_wep: float = maxf(28.0, float(skill_cast.weapon_damage))
	demon.damage_base = base_wep * (1.85 + 0.30 * float(skill_cast.bonus)) * minion_dmg
	demon.max_health = maxf(BASE_HEALTH, float(owner_body.max_health) * (2.6 + 0.35 * float(skill_cast.bonus))) * minion_life
	demon.health = demon.max_health
	demon.top_level = true
	skill_cast.add_child(demon)
	owner_body.set_meta(KEY, demon)
	if not owner_body.tree_exiting.is_connected(demon._dismiss):
		owner_body.tree_exiting.connect(demon._dismiss)

	var fwd: Vector3 = skill_cast.forward if skill_cast.forward.length_squared() > 0.01 \
		else (-owner_body.rig.global_basis.z if is_instance_valid(owner_body.rig) else Vector3.FORWARD)
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 0.001 else Vector3.FORWARD
	var spawn_at: Vector3 = owner_body.global_position + fwd * 2.4
	var grounded: Vector3 = skill_cast.ground(spawn_at)
	if grounded.is_finite():
		spawn_at = grounded
	demon.global_position = spawn_at
	demon.look_at(spawn_at + fwd, Vector3.UP)
	demon._update_timer_label()
	MinionImmolation.sync(demon, owner_body, MinionImmolation.DEMON_BASE_RADIUS, DEMON_SCALE)
	Feedback.emit(skill_cast.get_parent(), "fire_nova", "ring", spawn_at + Vector3.UP * 0.25, Vector3.UP, 3.4, 0.45)
	Feedback.emit(skill_cast.get_parent(), "meteor", "impact", spawn_at + Vector3.UP * 0.85, Vector3.UP, 1.8, 0.50)
	if is_instance_valid(skill_cast.get_parent()):
		ProcFx.ring(skill_cast.get_parent(), spawn_at, Color(1.0, 0.22, 0.06), 3.4)
	return demon


static func clear(actor) -> void:
	if is_instance_valid(actor) and actor.has_meta(KEY):
		var old = actor.get_meta(KEY)
		if is_instance_valid(old) and old.has_method("_dismiss"):
			old._dismiss()


func _ready() -> void:
	add_to_group(GROUP)
	collision_layer = 0
	collision_mask = 1
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.56
	cap.height = 2.45
	col.shape = cap
	col.position = Vector3(0.0, 1.22, 0.0)
	add_child(col)
	_build_visual()
	_build_timer_label()


func _build_visual() -> void:
	# High-poly 65-bone Plate-Armored giant wielding a Greatsword!
	rig = Archer.new()
	rig.name = "DreadlordRig"
	rig.sparse_props = true
	rig.set_physics_process(false)
	rig.scale = Vector3.ONE * DEMON_SCALE
	add_child(rig)
	# Head = 5 (bare, replaced by demon helm/skull + curved horns), full Plate = 2 elsewhere!
	var loadout := State.build_loadout("sword_great", "",
		{"head": 5, "chest": 2, "hands": 2, "legs": 2, "feet": 2}, 0)
	rig.apply_loadout(loadout)
	rig.advance_animation(0.016)

	# --- Materials (balanced ACES emission so fiery orange/red stays saturated, never white) ---
	var m_crimson := _mat(Color(0.46, 0.055, 0.045), 0.62, 0.32)
	var m_crimson_dark := _mat(Color(0.26, 0.035, 0.035), 0.65, 0.36)
	var m_obsidian := _mat(Color(0.075, 0.068, 0.088), 0.52, 0.40)
	var m_iron := _mat(Color(0.22, 0.21, 0.25), 0.78, 0.32)
	var m_demon_skin := _mat(Color(0.16, 0.13, 0.17), 0.14, 0.58)
	var m_horn_base := _mat(Color(0.24, 0.18, 0.19), 0.18, 0.48)
	var m_horn_tip := _mat(Color(0.09, 0.07, 0.09), 0.25, 0.38)
	var m_fang := _mat(Color(0.92, 0.86, 0.72), 0.05, 0.25)
	var m_magma := _mat(Color(0.95, 0.24, 0.02), 0.1, 0.25, Color(1.0, 0.22, 0.01), 1.35)
	var m_rune_red := _mat(Color(0.95, 0.04, 0.02), 0.1, 0.2, Color(1.0, 0.04, 0.01), 1.45)
	var m_eye := _mat(Color(1.0, 0.56, 0.06), 0.0, 0.1, Color(1.0, 0.44, 0.04), 1.65)

	# Tint every real high-poly Plate armor mesh to deep forged Blood-Crimson steel!
	_tint_plate_crimson()
	# Darken bare skin & hide human hair so the demon visage blends seamlessly.
	_darken_demon_body(m_demon_skin)

	if is_instance_valid(rig.skeleton):
		# --- Head Bone: Sculpted Demon Face, Crimson Brow Sigil, Fangs & Massive Curved Horns ---
		var head_idx := int(rig._bones.get("Head", -1))
		if head_idx >= 0:
			var head_mount := _attach_aligned(head_idx, "DemonHeadAttach")
			_build_demon_head(head_mount, m_demon_skin, m_obsidian, m_horn_base, m_horn_tip, m_rune_red, m_eye, m_fang)

		# --- Upper Back/Chest Bone: Branching Wing-Spurs, Jagged Crimson Collar, Spiked Pauldron Crests & Chest Chain ---
		var spine_idx := int(rig._bones.get("spine_03", -1))
		if spine_idx >= 0:
			var chest_mount := _attach_aligned(spine_idx, "DemonChestAttach")
			_build_chest_adornments(chest_mount, m_crimson, m_crimson_dark, m_obsidian, m_iron, m_magma)
			_wings_pivot = Node3D.new()
			_wings_pivot.position = Vector3(0.0, 0.10, 0.16)
			_wings_pivot.scale = Vector3.ONE * 0.78
			chest_mount.add_child(_wings_pivot)
			_build_wing_spur(_wings_pivot, -1.0, m_obsidian, m_magma)
			_build_wing_spur(_wings_pivot, 1.0, m_obsidian, m_magma)

		# --- Pelvis Bone: Curved Obsidian Demon Tail ---
		var pelvis_idx := int(rig._bones.get("pelvis", -1))
		if pelvis_idx >= 0:
			var pelvis_mount := _attach_aligned(pelvis_idx, "DemonPelvisAttach")
			_tail_pivot = Node3D.new()
			_tail_pivot.position = Vector3(0.0, -0.04, 0.15)
			pelvis_mount.add_child(_tail_pivot)
			_build_demon_tail(_tail_pivot, m_obsidian, m_crimson_dark)

	# --- Blazing Molten Fire Greatsword on the rig's active Greatsword! ---
	if is_instance_valid(rig.active_sword):
		_ignite_greatsword(rig.active_sword)


func _tint_plate_crimson() -> void:
	for slot in ["chest", "hands", "legs", "feet"]:
		var sets: Dictionary = rig._armor_meshes.get(slot, {})
		var meshes: Array = sets.get(2, [])
		for node in meshes:
			if not (node is MeshInstance3D):
				continue
			var mi := node as MeshInstance3D
			var mat := _crimson_steel_from(mi)
			mi.material_override = mat
	# Hide any helmet meshes on head slot so our horned demon skull shows cleanly.
	for set_idx in rig._armor_meshes.get("head", {}):
		for node in rig._armor_meshes["head"][set_idx]:
			if is_instance_valid(node):
				node.visible = false


func _crimson_steel_from(mi: MeshInstance3D) -> StandardMaterial3D:
	var src: Material = mi.material_override
	if src == null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
		src = mi.get_active_material(0)
	var m: StandardMaterial3D = src.duplicate() if src is StandardMaterial3D else StandardMaterial3D.new()
	# Multiply rich blood-crimson dye over existing plate texture so rivets & bevel shading shine through!
	m.albedo_color = Color(0.84, 0.13, 0.10)
	m.metallic = 0.44
	m.roughness = 0.36
	m.rim_enabled = true
	m.rim = 0.42
	m.rim_tint = 0.55
	return m


func _darken_demon_body(m_skin: Material) -> void:
	for node in rig.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null:
			continue
		var nlow := mi.name.to_lower()
		if "hair" in nlow or "beard" in nlow or "brow" in nlow or "helm" in nlow:
			mi.visible = false
		elif "body" in nlow or "face" in nlow or "head" in nlow or "skin" in nlow or "ranger" in nlow:
			if mi.material_override == null:
				mi.material_override = m_skin


func _attach_aligned(bone_idx: int, node_name: String) -> Node3D:
	var attach := BoneAttachment3D.new()
	attach.name = node_name
	attach.bone_idx = bone_idx
	rig.skeleton.add_child(attach)
	var bone_rest_basis: Basis = (rig.skeleton.transform.basis * rig.skeleton.get_bone_global_rest(bone_idx).basis).orthonormalized()
	var aligned := Node3D.new()
	# Rotate 180 deg about Y so local -Z points out the rig's front and +Z points behind its back.
	aligned.basis = bone_rest_basis.inverse() * Basis(Vector3.UP, PI)
	attach.add_child(aligned)
	return aligned


func _build_demon_head(parent: Node3D, m_skin: Material, m_obsidian: Material,
		m_horn_base: Material, m_horn_tip: Material, m_rune_red: Material,
		m_eye: Material, m_fang: Material) -> void:
	# Smooth sculpted demonic skull/cranium covering the human face
	var skull := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.135
	sm.height = 0.30
	sm.radial_segments = 16
	sm.rings = 10
	skull.mesh = sm
	skull.position = Vector3(0.0, 0.11, -0.01)
	skull.scale = Vector3(0.95, 1.05, 1.05)
	skull.material_override = m_skin
	parent.add_child(skull)

	# Heavy angular dark obsidian brow ridges & cheekbones sculpted flush to the demon skull
	for side: float in [-1.0, 1.0]:
		_add_segment(parent, Vector3(side * 0.015, 0.148, -0.128), Vector3(side * 0.095, 0.172, -0.105), 0.016, 0.022, m_obsidian)
		_add_segment(parent, Vector3(side * 0.092, 0.115, -0.098), Vector3(side * 0.072, 0.038, -0.108), 0.022, 0.018, m_obsidian)
		# Fierce glowing amber-orange demon eyes
		var eye := MeshInstance3D.new()
		var em := SphereMesh.new()
		em.radius = 0.020
		em.height = 0.024
		eye.mesh = em
		eye.position = Vector3(side * 0.048, 0.130, -0.125)
		eye.scale = Vector3(1.35, 0.55, 0.6)
		eye.rotation = Vector3(0.0, 0.0, side * -0.25)
		eye.material_override = m_eye
		parent.add_child(eye)

	# Glowing scarlet demonic forehead rune (Doom brow sigil!)
	_add_segment(parent, Vector3(0, 0.155, -0.132), Vector3(0, 0.215, -0.126), 0.009, 0.007, m_rune_red)
	_add_segment(parent, Vector3(-0.040, 0.202, -0.126), Vector3(0, 0.178, -0.133), 0.008, 0.008, m_rune_red)
	_add_segment(parent, Vector3(0.040, 0.202, -0.126), Vector3(0, 0.178, -0.133), 0.008, 0.008, m_rune_red)

	# Snarling jaw cavity & jagged ivory fangs
	var maw := MeshInstance3D.new()
	var mm := BoxMesh.new()
	mm.size = Vector3(0.11, 0.052, 0.05)
	maw.mesh = mm
	maw.position = Vector3(0, 0.044, -0.112)
	maw.material_override = m_obsidian
	parent.add_child(maw)
	for f_idx in [-2, -1, 0, 1, 2]:
		var fx := float(f_idx) * 0.020
		var f_len := 0.038 if abs(f_idx) == 2 else 0.024
		_add_cone(parent, 0.009, f_len, Vector3(fx, 0.058, -0.136), Vector3(PI, 0, 0), m_fang)
		_add_cone(parent, 0.008, f_len * 0.85, Vector3(fx * 0.88, 0.024, -0.133), Vector3.ZERO, m_fang)

	# Twin MASSIVE smooth curved horns sweeping outward, forward, then towering up & in!
	for side: float in [-1.0, 1.0]:
		var pts: Array[Vector3] = [
			Vector3(side * 0.095, 0.16, -0.01),
			Vector3(side * 0.20, 0.21, -0.05),
			Vector3(side * 0.26, 0.33, -0.07),
			Vector3(side * 0.24, 0.49, -0.05),
			Vector3(side * 0.17, 0.64, -0.02),
			Vector3(side * 0.11, 0.77, 0.01),
			Vector3(side * 0.085, 0.86, 0.03),
		]
		var radii := [0.078, 0.070, 0.058, 0.044, 0.029, 0.015, 0.004]
		for i in pts.size() - 1:
			_add_segment(parent, pts[i], pts[i + 1], radii[i], radii[i + 1], m_horn_base if i < 3 else m_horn_tip)


func _build_chest_adornments(parent: Node3D, m_crimson: Material, m_crimson_dark: Material,
		m_obsidian: Material, m_iron: Material, m_magma: Material) -> void:
	# High flared gothic crimson collar framing the demon skull + magma trim
	for side: float in [-1.0, 1.0]:
		_add_segment(parent, Vector3(side * 0.16, 0.14, 0.06), Vector3(side * 0.24, 0.36, 0.02), 0.062, 0.022, m_crimson)
		_add_segment(parent, Vector3(side * 0.15, 0.16, -0.04), Vector3(side * 0.22, 0.32, -0.07), 0.045, 0.016, m_crimson_dark)
		_add_segment(parent, Vector3(side * 0.155, 0.18, -0.055), Vector3(side * 0.215, 0.30, -0.08), 0.012, 0.008, m_magma)
		# Flared crimson & obsidian shoulder-crest horns capping the plate pauldrons!
		_add_segment(parent, Vector3(side * 0.28, 0.14, 0.0), Vector3(side * 0.44, 0.22, -0.02), 0.075, 0.028, m_crimson)
		_add_segment(parent, Vector3(side * 0.30, 0.08, -0.08), Vector3(side * 0.46, 0.10, -0.06), 0.032, 0.012, m_obsidian)
		_add_segment(parent, Vector3(side * 0.30, 0.11, -0.105), Vector3(side * 0.43, 0.13, -0.085), 0.011, 0.007, m_magma)

	# Heavy diagonal iron chest chain + cursed hanging padlock/talisman (Doom signature!)
	var chain_a := Vector3(-0.20, 0.14, -0.175)
	var chain_b := Vector3(0.18, -0.08, -0.175)
	for i in 6:
		var t0 := float(i) / 6.0
		var t1 := float(i + 1) / 6.0
		var p0 := chain_a.lerp(chain_b, t0)
		var p1 := chain_a.lerp(chain_b, t1)
		_add_segment(parent, p0, p1, 0.020, 0.020, m_iron)
	# Hanging dark rune-sealed talisman charm on the chain
	var charm_p := chain_a.lerp(chain_b, 0.62) + Vector3(0.0, -0.05, -0.02)
	var charm := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(0.09, 0.12, 0.04)
	charm.mesh = cm
	charm.position = charm_p
	charm.rotation = Vector3(0.12, -0.20, 0.28)
	charm.material_override = m_iron
	parent.add_child(charm)
	var seal := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.022
	sm.height = 0.044
	seal.mesh = sm
	seal.position = Vector3(0, 0.0, -0.022)
	seal.material_override = m_magma
	charm.add_child(seal)


func _build_wing_spur(parent: Node3D, side: float, m_obsidian: Material, m_magma: Material) -> void:
	# Iconic Doom branching obsidian-and-magma skeletal antler wings!
	var base := Vector3(side * 0.12, 0.0, 0.02)
	var upper_mid := Vector3(side * 0.48, 0.62, 0.24)
	var upper_tip_a := Vector3(side * 0.30, 1.24, 0.34)
	var upper_tip_b := Vector3(side * 0.80, 1.08, 0.30)
	var upper_fork_c := Vector3(side * 0.96, 0.68, 0.26)
	var mid_elbow := Vector3(side * 0.58, 0.24, 0.22)
	var mid_tip := Vector3(side * 1.12, 0.78, 0.30)
	var low_elbow := Vector3(side * 0.68, -0.06, 0.18)
	var low_tip := Vector3(side * 1.14, 0.24, 0.24)
	var low_hook := Vector3(side * 0.86, -0.40, 0.14)

	var struts := [
		[base, upper_mid, 0.066, 0.048],
		[upper_mid, upper_tip_a, 0.045, 0.008],
		[upper_mid, upper_tip_b, 0.040, 0.008],
		[upper_mid, upper_fork_c, 0.032, 0.007],
		[base, mid_elbow, 0.056, 0.038],
		[mid_elbow, mid_tip, 0.036, 0.007],
		[mid_elbow, low_elbow, 0.036, 0.028],
		[low_elbow, low_tip, 0.028, 0.007],
		[low_elbow, low_hook, 0.026, 0.007],
	]
	for st in struts:
		_add_segment(parent, st[0], st[1], st[2], st[3], m_obsidian)
	# Glowing fiery molten-orange magma veins inside the wing-spur forks!
	_add_segment(parent, base.lerp(upper_mid, 0.45), upper_mid.lerp(upper_tip_a, 0.55), 0.020, 0.008, m_magma)
	_add_segment(parent, upper_mid, upper_mid.lerp(upper_tip_b, 0.45), 0.018, 0.006, m_magma)
	_add_segment(parent, mid_elbow.lerp(base, 0.25), mid_elbow.lerp(mid_tip, 0.50), 0.016, 0.006, m_magma)
	_add_segment(parent, low_elbow, low_elbow.lerp(low_tip, 0.42), 0.013, 0.005, m_magma)


func _build_demon_tail(parent: Node3D, m_obsidian: Material, m_crimson_dark: Material) -> void:
	var pts: Array[Vector3] = [
		Vector3(0, 0.0, 0.0),
		Vector3(0, -0.14, 0.16),
		Vector3(0, -0.34, 0.30),
		Vector3(0, -0.50, 0.44),
		Vector3(0, -0.44, 0.62),
	]
	var radii := [0.055, 0.044, 0.034, 0.024, 0.010]
	for i in pts.size() - 1:
		_add_segment(parent, pts[i], pts[i + 1], radii[i], radii[i + 1], m_obsidian)
	_add_cone(parent, 0.042, 0.14, pts[-1] + Vector3(0, 0.04, 0.04), Vector3(1.1, 0, 0), m_crimson_dark)


## Turn the Greatsword into a blazing molten fire blade with smooth radial-feathered
## roaring flame plumes, curling demon smoke wisps, and warm flickering light!
func _ignite_greatsword(sword: Node3D) -> void:
	var m_molten := _mat(Color(1.0, 0.48, 0.06), 0.25, 0.18, Color(1.0, 0.38, 0.03), 2.35)
	for child in sword.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null:
			continue
		var nlow := mi.name.to_lower()
		if not ("hilt" in nlow or "grip" in nlow or "pommel" in nlow):
			mi.material_override = m_molten

	# Find the blade's local bounding box so flame particles hug the exact blade length!
	var blade_center := Vector3(0.0, 0.0, -0.78)
	var blade_extents := Vector3(0.06, 0.06, 0.56)
	var merged := AABB()
	var has_aabb := false
	for child in sword.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi != null and mi.mesh != null:
			var b := mi.transform * mi.mesh.get_aabb()
			merged = b if not has_aabb else merged.merge(b)
			has_aabb = true
	if has_aabb:
		blade_center = merged.get_center()
		blade_extents = (merged.size * 0.42).max(Vector3(0.04, 0.04, 0.04))

	# Smooth circular radial-gradient texture (ZERO blocky square particles!)
	var soft_tex := _radial_soft_texture()

	# Layer 1: Roaring golden-orange fire plumes licking up off the blade
	var fire := CPUParticles3D.new()
	fire.position = blade_center
	fire.amount = 42
	fire.lifetime = 0.55
	fire.preprocess = 0.5
	fire.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	fire.emission_box_extents = blade_extents
	fire.direction = Vector3(0.0, 1.0, 0.0)
	fire.spread = 24.0
	fire.gravity = Vector3(0.0, 2.4, 0.0)
	fire.initial_velocity_min = 0.4
	fire.initial_velocity_max = 1.2
	fire.scale_amount_min = 0.22
	fire.scale_amount_max = 0.46
	var fire_ramp := Gradient.new()
	fire_ramp.colors = PackedColorArray([
		Color(1.0, 0.96, 0.62, 0.92),
		Color(1.0, 0.50, 0.06, 0.82),
		Color(0.85, 0.12, 0.02, 0.45),
		Color(0.35, 0.04, 0.01, 0.0),
	])
	fire_ramp.offsets = PackedFloat32Array([0.0, 0.35, 0.72, 1.0])
	fire.color_ramp = fire_ramp
	var fq := QuadMesh.new()
	fq.size = Vector2(0.55, 0.55)
	var fm := StandardMaterial3D.new()
	fm.albedo_texture = soft_tex
	fm.vertex_color_use_as_albedo = true
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	fq.material = fm
	fire.mesh = fq
	sword.add_child(fire)

	# Layer 2: Curling dark demon smoke rising above the flames (matching reference image!)
	var smoke := CPUParticles3D.new()
	smoke.position = blade_center + Vector3(0.0, 0.14, 0.0)
	smoke.amount = 22
	smoke.lifetime = 0.95
	smoke.preprocess = 0.8
	smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	smoke.emission_box_extents = blade_extents * 0.9
	smoke.direction = Vector3(0.0, 1.0, 0.0)
	smoke.spread = 32.0
	smoke.gravity = Vector3(0.0, 1.35, 0.0)
	smoke.initial_velocity_min = 0.35
	smoke.initial_velocity_max = 0.95
	smoke.scale_amount_min = 0.32
	smoke.scale_amount_max = 0.68
	var smoke_ramp := Gradient.new()
	smoke_ramp.colors = PackedColorArray([
		Color(0.35, 0.16, 0.10, 0.0),
		Color(0.18, 0.13, 0.12, 0.44),
		Color(0.10, 0.08, 0.09, 0.24),
		Color(0.06, 0.05, 0.06, 0.0),
	])
	smoke_ramp.offsets = PackedFloat32Array([0.0, 0.25, 0.68, 1.0])
	smoke.color_ramp = smoke_ramp
	var sq := QuadMesh.new()
	sq.size = Vector2(0.70, 0.70)
	var sm := StandardMaterial3D.new()
	sm.albedo_texture = soft_tex
	sm.vertex_color_use_as_albedo = true
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	sq.material = sm
	smoke.mesh = sq
	sword.add_child(smoke)

	# Warm fiery light cast onto the Dreadlord's crimson plate armor
	_sword_light = OmniLight3D.new()
	_sword_light.position = blade_center
	_sword_light.light_color = Color(1.0, 0.46, 0.12)
	_sword_light.light_energy = 2.4
	_sword_light.omni_range = 6.5
	sword.add_child(_sword_light)


static func _radial_soft_texture() -> GradientTexture2D:
	var g := Gradient.new()
	g.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 1.0),
		Color(1.0, 0.95, 0.85, 0.65),
		Color(1.0, 0.85, 0.70, 0.15),
		Color(1.0, 0.80, 0.60, 0.0),
	])
	g.offsets = PackedFloat32Array([0.0, 0.35, 0.72, 1.0])
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 64
	tex.height = 64
	return tex


func _build_timer_label() -> void:
	_timer_label = Label3D.new()
	_timer_label.name = "DemonTimer"
	_timer_label.position = Vector3(0.0, 3.65, 0.0)
	_timer_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_timer_label.no_depth_test = true
	_timer_label.pixel_size = 0.0085
	_timer_label.font_size = 30
	_timer_label.outline_size = 8
	_timer_label.modulate = Color(1.0, 0.72, 0.42)
	_timer_label.outline_modulate = Color(0.10, 0.02, 0.02)
	add_child(_timer_label)


func _update_timer_label() -> void:
	if _timer_label == null or not is_instance_valid(_timer_label):
		return
	var sec := maxi(0, ceili(left))
	if sec != _last_timer_sec:
		_last_timer_sec = sec
		_timer_label.text = "DREADLORD · %ds" % sec


func get_aim_position() -> Vector3:
	return global_position + Vector3.UP * 1.55


func take_damage(amount: float, _source_id: int = -1, _headshot: bool = false) -> void:
	if not alive or amount <= 0.0:
		return
	health = maxf(0.0, health - amount)
	if is_instance_valid(rig):
		rig.set_hit_react(0.35)
	if health <= 0.001:
		alive = false
		_dismiss()


## Stepped directly by SkillNecromancy.step(c, dt). Returns true when done.
func step_demon(dt: float) -> bool:
	if not alive or is_queued_for_deletion():
		return true
	left -= dt
	if left <= 0.0001 or not is_instance_valid(caster) or not caster.alive or caster.downed:
		_dismiss()
		return true
	_update_timer_label()
	_anim_t += dt
	MinionImmolation.step_minion(self, caster, dt, MinionImmolation.DEMON_BASE_RADIUS, DEMON_SCALE)

	_scan_cd -= dt
	if _scan_cd <= 0.0:
		_scan_cd = 0.22
		_acquire_target()

	_attack_cd = maxf(0.0, _attack_cd - dt)
	var desired_vel := Vector3.ZERO
	var face_dir := -global_basis.z

	if _swing_time > 0.0:
		_swing_time = maxf(0.0, _swing_time - dt)
		var progress := 1.0 - (_swing_time / maxf(0.01, _swing_duration))
		if not _swing_hit_done and progress >= 0.45:
			_swing_hit_done = true
			_deliver_attack()
		if is_instance_valid(_target) and _target.get("alive") == true:
			var to_t: Vector3 = _target.global_position - global_position
			to_t.y = 0.0
			if to_t.length_squared() > 0.01:
				face_dir = to_t.normalized()
	elif is_instance_valid(_target) and _target.get("alive") == true:
		var delta_t: Vector3 = _target.global_position - global_position
		delta_t.y = 0.0
		var dist := delta_t.length()
		if dist > 0.05:
			face_dir = delta_t / dist
		if dist <= CLEAVE_REACH * 0.92 and _attack_cd <= 0.0:
			_start_attack()
		elif dist > CLEAVE_REACH * 0.72:
			desired_vel = face_dir * MOVE_SPEED
	else:
		var home: Vector3 = caster.global_position + ESCORT_OFFSET
		var to_home := home - global_position
		to_home.y = 0.0
		var hdist := to_home.length()
		if hdist > 1.8:
			face_dir = to_home / hdist
			desired_vel = face_dir * (MOVE_SPEED * (1.15 if hdist > 8.0 else 0.90))
		if hdist > 28.0:
			global_position = caster.global_position + ESCORT_OFFSET

	face_dir.y = 0.0
	if face_dir.length_squared() > 0.001:
		var want_yaw := atan2(-face_dir.x, -face_dir.z)
		rotation.y = lerp_angle(rotation.y, want_yaw, clampf(dt * 9.5, 0.0, 1.0))

	velocity.x = lerpf(velocity.x, desired_vel.x, clampf(dt * 10.0, 0.0, 1.0))
	velocity.z = lerpf(velocity.z, desired_vel.z, clampf(dt * 10.0, 0.0, 1.0))
	if not is_on_floor():
		velocity.y = maxf(-18.0, velocity.y - 22.0 * dt)
	else:
		velocity.y = 0.0
	move_and_slide()

	if is_instance_valid(rig):
		rig.set_locomotion(velocity, is_on_floor(), -global_basis.z)
		rig.advance_animation(dt)
	_animate_extras()
	return false


func _animate_extras() -> void:
	if is_instance_valid(_wings_pivot):
		_wings_pivot.rotation.x = -0.05 + sin(_anim_t * 2.3) * 0.04
	if is_instance_valid(_tail_pivot):
		_tail_pivot.rotation.y = sin(_anim_t * 3.0) * 0.22
	if is_instance_valid(_sword_light):
		_sword_light.light_energy = 2.2 + 0.55 * sin(_anim_t * 14.0)


func _acquire_target() -> void:
	if cast == null or not is_instance_valid(cast):
		_target = null
		return
	var origin: Vector3 = caster.global_position if is_instance_valid(caster) else global_position
	var best: Node3D = null
	var best_d2 := SCAN_RANGE * SCAN_RANGE
	for unit in cast.enemies(origin + Vector3.UP, SCAN_RANGE):
		if not is_instance_valid(unit) or unit.get("alive") != true:
			continue
		var d2 := global_position.distance_squared_to(unit.global_position)
		if d2 < best_d2:
			best_d2 = d2
			best = unit
	_target = best


func _start_attack() -> void:
	_swing_count += 1
	_swing_is_slam = (_swing_count % 3) == 0
	_swing_duration = 0.72 if _swing_is_slam else 0.54
	_swing_time = _swing_duration
	_swing_hit_done = false
	_attack_cd = ATTACK_INTERVAL
	if is_instance_valid(rig):
		var variant := "overhead" if _swing_is_slam else ("diagonal_right" if (_swing_count % 2) == 1 else "diagonal_left")
		rig.begin_melee("right", variant)
	Sfx.play("swing_2h" if not _swing_is_slam else "cinder_land", global_position + Vector3.UP * 1.5)


func _deliver_attack() -> void:
	if cast == null or not is_instance_valid(cast):
		return
	var fwd := -global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 0.001 else Vector3.FORWARD
	var stage: Node = cast.get_parent()
	if _swing_is_slam:
		var slam_pos := global_position + fwd * 1.9
		Feedback.emit(stage, "fire_nova", "ring", slam_pos + Vector3.UP * 0.2, Vector3.UP, SLAM_RADIUS, 0.40)
		Feedback.emit(stage, "meteor", "impact", slam_pos + Vector3.UP * 0.5, Vector3.UP, 1.5, 0.35)
		if is_instance_valid(stage):
			ProcFx.ring(stage, slam_pos, Color(1.0, 0.34, 0.06), SLAM_RADIUS)
		for unit in cast.enemies(slam_pos + Vector3.UP * 0.8, SLAM_RADIUS):
			if not is_instance_valid(unit) or unit.get("alive") != true:
				continue
			cast.hit(unit, damage_base * 1.35, Elements.FIRE)
	else:
		Feedback.emit(stage, "bladestorm", "slash", global_position + Vector3.UP * 1.4, fwd, CLEAVE_REACH, 0.28)
		for unit in cast.enemies(global_position + Vector3.UP * 1.0, CLEAVE_REACH + 0.45):
			if not is_instance_valid(unit) or unit.get("alive") != true:
				continue
			var to_u: Vector3 = unit.global_position - global_position
			to_u.y = 0.0
			if to_u.length() > 0.65 and to_u.normalized().dot(fwd) < -0.15:
				continue
			cast.hit(unit, damage_base, Elements.FIRE)


func _dismiss() -> void:
	if is_queued_for_deletion():
		return
	alive = false
	MinionImmolation.clear(self)
	if is_instance_valid(caster) and caster.has_meta(KEY) and caster.get_meta(KEY) == self:
		caster.remove_meta(KEY)
	if cast != null and is_instance_valid(cast) and is_instance_valid(cast.get_parent()):
		ProcFx.ring(cast.get_parent(), global_position, Color(1.0, 0.28, 0.06), 2.5)
	queue_free()


# --- Procedural mesh helpers ------------------------------------------------

static func _mat(col: Color, metallic: float, roughness: float, emission: Color = Color.BLACK, emission_energy: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.metallic = metallic
	m.roughness = roughness
	if emission_energy > 0.0:
		m.emission_enabled = true
		m.emission = emission
		m.emission_energy_multiplier = emission_energy
	return m


static func _add_capsule(parent: Node3D, r: float, h: float, pos: Vector3, rot: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = r
	cm.height = h
	cm.radial_segments = 12
	cm.rings = 6
	mi.mesh = cm
	mi.position = pos
	mi.rotation = rot
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _add_cone(parent: Node3D, r: float, h: float, pos: Vector3, rot: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.004
	cm.bottom_radius = r
	cm.height = h
	cm.radial_segments = 10
	mi.mesh = cm
	mi.position = pos
	mi.rotation = rot
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _add_segment(parent: Node3D, a: Vector3, b: Vector3, r_a: float, r_b: float, mat: Material) -> MeshInstance3D:
	var diff := b - a
	var length := diff.length()
	if length < 0.001:
		return null
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.bottom_radius = r_a
	cm.top_radius = r_b
	cm.height = length
	cm.radial_segments = 12
	mi.mesh = cm
	mi.material_override = mat
	var y_axis := diff / length
	var ref := Vector3.FORWARD if absf(y_axis.dot(Vector3.UP)) > 0.95 else Vector3.UP
	var x_axis := ref.cross(y_axis).normalized()
	var z_axis := x_axis.cross(y_axis).normalized()
	mi.transform = Transform3D(Basis(x_axis, y_axis, z_axis), (a + b) * 0.5)
	parent.add_child(mi)
	return mi
