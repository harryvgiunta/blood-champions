extends Node3D
## The Screaming Meatball (2H Mace + Gravity/Necro).
##
## - Magnetic Weld: 2H Mace swings pull surviving enemies inward toward the mace
##   head instead of knocking them back.
## - Actual Corpse Katamari: Slaying an enemy large enough (`max_health >= 25`)
##   physically sticks the ACTUAL mob corpse onto the head of your mace inside a
##   big bloody, messy fleshy gore ball for 20 seconds (+5% size & +20% blunt
##   damage each). Real corpse Skeleton3D limbs whip and fly around wildly like
##   ragdolls with swing inertia, centrifugal spin, and slinging blood spray!
## - Writhing Meat-Shield: The stuck corpses physically intercept incoming enemy
##   projectiles (arrows, spells, thrown weapons) on `Shield.SHIELD_LAYER`.
## - Scroll Payoff: Scrolling mid-swing unsticks the entire bloody fleshy ball
##   of actual corpses and yeets it forward like a rolling bowling ball,
##   flattening every enemy in a straight line before detonating into bone shrapnel!

const Shield = preload("res://scripts/shield.gd")
const BloodFx = preload("res://scripts/blood_fx.gd")
const CorpseHold = preload("res://scripts/corpse_hold.gd")
const CorpsePhysics = preload("res://scripts/corpse_physics.gd")
const ProcFx = preload("res://scripts/roguelite/proc_fx.gd")
const SkillFeedback = preload("res://scripts/skills/skill_feedback.gd")
const Elements = preload("res://scripts/elements.gd")
const Sfx = preload("res://scripts/audio/sfx.gd")

const BODY_DURATION := 20.0
const SIZE_PER_BODY := 0.05
const BLUNT_PER_BODY := 0.20
const MIN_CORPSE_HP := 18.0
const MAX_VISUAL_BODIES := 16
const BOULDER_SPEED := 21.0
const BOULDER_RANGE := 22.0
const BLOOD_DARK := Color("4f060a")
const BLOOD_WET := Color("8c0d14")
const FLESH_RAW := Color("a83236")
const FLESH_BRUISED := Color("6e1922")
const SINEW_PINK := Color("b84c48")
const BONE_IVORY := Color("ddd3be")


class GoreMass:
	static var _mats: Dictionary = {}

	static func shared_mat(key: String, color: Color, metallic: float = 0.04, roughness: float = 0.22,
			emission: Color = Color.BLACK, energy: float = 0.0, alpha: float = 1.0) -> StandardMaterial3D:
		if _mats.has(key):
			return _mats[key] as StandardMaterial3D
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(color.r, color.g, color.b, alpha)
		mat.metallic = metallic
		mat.roughness = roughness
		if energy > 0.0:
			mat.emission_enabled = true
			mat.emission = emission
			mat.emission_energy_multiplier = energy
		if alpha < 0.99:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mats[key] = mat
		return mat

	static func fibonacci_dir(i: int, total: int) -> Vector3:
		var n := maxi(1, total)
		var golden := PI * (3.0 - sqrt(5.0))
		var y := 1.0 - (float(i) + 0.5) * (2.0 / float(n))
		var r := sqrt(maxf(0.0, 1.0 - y * y))
		var theta := golden * float(i)
		return Vector3(cos(theta) * r, y, sin(theta) * r).normalized()

	## Build a compact dark wet-blood binding knot tucked around the mace head spikes
	## between the full-color stuck corpses (never a giant glowing red ball!).
	static func build_fleshy_core(name_prefix: String = "FleshyCore") -> Node3D:
		var root := Node3D.new()
		root.name = name_prefix
		var wet_blood := shared_mat("meat_wet_blood_dark", Color("450508"), 0.06, 0.15)
		var dark_clot := shared_mat("meat_dark_clot_dark", Color("2b0204"), 0.08, 0.18)
		var arterial := shared_mat("meat_arterial_dark", Color("5e090e"), 0.04, 0.16)

		# Small dark blood-slicked core tucked strictly inside the corpse tangle
		var core_m := SphereMesh.new()
		core_m.radius = 0.11
		core_m.height = 0.21
		core_m.radial_segments = 10
		core_m.rings = 7
		var center := MeshInstance3D.new()
		center.mesh = core_m
		center.scale = Vector3(1.06, 0.92, 1.04)
		center.material_override = dark_clot
		root.add_child(center)

		# 6 small asymmetrical wet blood clots peeking between the corpses
		var glob_m := SphereMesh.new()
		glob_m.radius = 0.065
		glob_m.height = 0.12
		glob_m.radial_segments = 8
		glob_m.rings = 6
		var mats: Array[StandardMaterial3D] = [wet_blood, dark_clot, arterial]
		for i in 6:
			var dir := fibonacci_dir(i, 6)
			var glob := MeshInstance3D.new()
			glob.mesh = glob_m
			glob.position = dir * (0.08 + float(i % 2) * 0.03)
			glob.scale = Vector3(
				0.75 + float((i * 3) % 4) * 0.14,
				0.65 + float((i * 5) % 4) * 0.15,
				0.80 + float((i * 7) % 3) * 0.14)
			glob.rotation = Vector3(float(i) * 0.7, float(i) * 1.1, float(i) * 0.5)
			glob.material_override = mats[i % mats.size()]
			root.add_child(glob)

		# Subtle thin dark crimson blood strands between the corpses
		var rope_m := CylinderMesh.new()
		rope_m.top_radius = 0.011
		rope_m.bottom_radius = 0.018
		rope_m.height = 0.34
		rope_m.radial_segments = 5
		for i in 4:
			var a := fibonacci_dir(i, 4)
			var rope := MeshInstance3D.new()
			rope.mesh = rope_m
			rope.position = a * 0.09
			rope.rotation = Vector3(float(i) * 0.95, float(i) * 1.37, float(i) * 0.62)
			rope.material_override = wet_blood if (i % 2 == 0) else dark_clot
			root.add_child(rope)
		return root

	## Subtle small wet blood droplets pinned right at a stuck corpse's spike impalement point
	## (leaves the corpse itself 100% its original colors!).
	static func build_weld_splat() -> Node3D:
		var holder := Node3D.new()
		holder.name = "BloodWeldSplat"
		var mat_a := shared_mat("meat_wet_blood_dark", Color("450508"), 0.06, 0.15)
		var mat_b := shared_mat("meat_dark_clot_dark", Color("2b0204"), 0.08, 0.18)
		var sm := SphereMesh.new()
		sm.radius = 0.052
		sm.height = 0.09
		sm.radial_segments = 7
		sm.rings = 5
		for i in 3:
			var chunk := MeshInstance3D.new()
			chunk.mesh = sm
			chunk.position = Vector3(float(i - 1) * 0.055, float((i % 2) * 2 - 1) * 0.04, 0.025 * float(i))
			chunk.scale = Vector3(1.1 - 0.18 * float(i), 0.7 + 0.15 * float(i), 0.9)
			chunk.material_override = mat_a if (i % 2 == 0) else mat_b
			holder.add_child(chunk)
		return holder

	## Fallback meat-chunk (only used if a cosmetic guest/test attaches without a mob node).
	static func build_flesh_chunk(index: int) -> Node3D:
		var root := Node3D.new()
		root.name = "MeatChunk_%d" % index
		var mat := shared_mat("meat_raw_flesh", FLESH_RAW, 0.05, 0.24, Color("480c10"), 0.18)
		var blood := shared_mat("meat_wet_blood", BLOOD_WET, 0.08, 0.16, Color("380406"), 0.25)
		var bone := shared_mat("meat_bone", BONE_IVORY, 0.05, 0.60)
		var glob := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.24
		sm.height = 0.44
		sm.radial_segments = 10
		sm.rings = 7
		glob.mesh = sm
		glob.scale = Vector3(1.1, 0.85, 1.25)
		glob.material_override = blood if (index % 2 == 0) else mat
		root.add_child(glob)
		# Jagged protruding broken bone sticking out of the meat chunk
		var rib := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.022
		cm.bottom_radius = 0.042
		cm.height = 0.48
		cm.radial_segments = 6
		rib.mesh = cm
		rib.position = Vector3(0.08, 0.16, 0.05)
		rib.rotation = Vector3(0.45, 0.3, -0.55)
		rib.material_override = bone
		root.add_child(rib)
		return root

	## Strip floor-falling ragdoll physics & animation scripts from an actual slain mob
	## so it stays pinned to the mace while we drive live ragdoll limb whip on its Skeleton3D!
	static func prepare_corpse_ragdoll(corpse: Node3D) -> Dictionary:
		CorpseHold.drop_rank_tag(corpse)
		corpse.remove_from_group(&"skill_corpses")
		corpse.visible = true
		corpse.set_physics_process(false)
		corpse.set_process(false)
		if corpse is CollisionObject3D:
			var co := corpse as CollisionObject3D
			co.collision_layer = 0
			co.collision_mask = 0
			co.set_deferred("collision_layer", 0)
			co.set_deferred("collision_mask", 0)
		# Pause all AnimationPlayers and freeze visual controller scripts so nothing fights ragdoll bones.
		var stack: Array[Node] = [corpse]
		var skeleton: Skeleton3D = null
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			if n != corpse:
				if n is AnimationPlayer:
					(n as AnimationPlayer).stop(true)
					(n as AnimationPlayer).active = false
				elif n is PhysicalBoneSimulator3D:
					var sim := n as PhysicalBoneSimulator3D
					sim.physical_bones_stop_simulation()
					sim.queue_free()
					continue
				elif n is Timer and n.get_parent() is Skeleton3D:
					# Cancel CorpsePhysics._poll / _defer timers so ragdoll never freezes or drops!
					n.queue_free()
					continue
				elif n is CollisionObject3D:
					(n as CollisionObject3D).collision_layer = 0
					(n as CollisionObject3D).collision_mask = 0
				elif n is Skeleton3D and skeleton == null:
					skeleton = n as Skeleton3D
				# Stop visual/rig scripts (Archer, WatcherVisual, DevilMobVisual, etc.) from resetting pose
				if n.get_script() != null and not (n is Skeleton3D):
					n.set_process(false)
					n.set_physics_process(false)
			for ch in n.get_children():
				stack.append(ch)

		var pelvis_height := 0.90
		var ragdoll_bones: Array[Dictionary] = []
		if skeleton != null:
			skeleton.remove_meta("corpse_ragdoll")
			var pelvis_id := skeleton.find_bone("pelvis")
			if pelvis_id < 0:
				for i in skeleton.get_bone_count():
					if skeleton.get_bone_name(i).to_lower().contains("pelvis") \
							or skeleton.get_bone_name(i).to_lower().contains("hips"):
						pelvis_id = i
						break
			if pelvis_id >= 0:
				var p_y := (skeleton.get_bone_global_rest(pelvis_id).origin.y) * absf(skeleton.scale.y)
				if p_y > 0.2 and p_y < 2.5:
					pelvis_height = p_y
			for i in skeleton.get_bone_count():
				var lname := skeleton.get_bone_name(i).to_lower()
				var weight := _bone_flop_weight(lname)
				if weight <= 0.0:
					continue
				var base_rot: Quaternion = skeleton.get_bone_pose_rotation(i)
				if not base_rot.is_normalized():
					base_rot = skeleton.get_bone_rest(i).basis.get_rotation_quaternion()
				var phase_lag := 0.0
				if lname.begins_with("lower") or lname.begins_with("calf") or lname.begins_with("shin") \
						or lname.begins_with("hock") or lname.begins_with("hand") or lname.begins_with("foot"):
					phase_lag = 1.15
				elif lname.begins_with("head") or lname.begins_with("tail") or lname.begins_with("wing"):
					phase_lag = 0.75
				ragdoll_bones.append({
					"id": i,
					"base_rot": base_rot,
					"weight": weight,
					"lag": phase_lag,
					"side": -1.0 if (lname.ends_with("_l") or lname.contains("left")) else 1.0,
				})
		return {
			"skeleton": skeleton,
			"bones": ragdoll_bones,
			"pelvis_y": pelvis_height,
		}

	static func _bone_flop_weight(lower: String) -> float:
		if lower.begins_with("upperarm") or lower.begins_with("upper_arm") or lower.begins_with("upper_fore"):
			return 1.25
		if lower.begins_with("lowerarm") or lower.begins_with("lower_arm") or lower.begins_with("lower_fore"):
			return 1.45
		if lower.begins_with("thigh_"):
			return 1.20
		if lower.begins_with("calf_") or lower.begins_with("shin_") or lower.begins_with("hock_"):
			return 1.40
		if lower.begins_with("hand_") or lower.begins_with("foot_") or lower.begins_with("front_paw"):
			return 0.95
		if lower.begins_with("spine") or lower == "chest":
			return 0.52
		if lower.begins_with("neck_") or lower == "head":
			return 1.10
		if lower.begins_with("tail_") or lower.begins_with("wing_"):
			return 1.50
		return 0.0

	## Drive live limp ragdoll whip across the corpse's real mount pivot AND its real Skeleton3D bones!
	static func step_corpse_ragdoll(entry: Dictionary, dt: float, clock: float,
			whip_world: Vector3, spin_intensity: float = 1.0) -> void:
		var pivot: Node3D = entry.get("pivot")
		if not is_instance_valid(pivot):
			return
		var seed_v := float(entry.get("seed", 0.0))
		# Spring-damper limp body pendulum driven by real mace swing inertia + gravity
		var local_whip := whip_world
		if pivot.get_parent() is Node3D and pivot.is_inside_tree():
			local_whip = (pivot.get_parent() as Node3D).global_basis.inverse() * whip_world
		var target_pitch := clampf(-local_whip.z * 0.045 + sin(clock * 7.8 + seed_v) * 0.28 * spin_intensity, -1.25, 1.25)
		var target_roll := clampf(local_whip.x * 0.045 + cos(clock * 6.4 + seed_v * 1.3) * 0.32 * spin_intensity, -1.25, 1.25)
		var target_yaw := clampf(local_whip.y * 0.03 + sin(clock * 5.2 + seed_v * 0.7) * 0.24 * spin_intensity, -1.0, 1.0)
		var flop_ang: Vector3 = entry.get("flop_ang", Vector3.ZERO)
		var flop_vel: Vector3 = entry.get("flop_vel", Vector3.ZERO)
		var goal := Vector3(target_pitch, target_yaw, target_roll)
		var spring_k := 36.0
		var damp := 5.5
		var accel := (goal - flop_ang) * spring_k - flop_vel * damp
		flop_vel += accel * minf(dt, 0.05)
		flop_ang += flop_vel * minf(dt, 0.05)
		flop_ang.x = clampf(flop_ang.x, -1.45, 1.45)
		flop_ang.y = clampf(flop_ang.y, -1.25, 1.25)
		flop_ang.z = clampf(flop_ang.z, -1.45, 1.45)
		entry["flop_ang"] = flop_ang
		entry["flop_vel"] = flop_vel

		var base_basis: Basis = entry.get("base_basis", Basis.IDENTITY)
		pivot.basis = base_basis * Basis.from_euler(flop_ang)

		# Flail every limb, head, spine, and tail bone on the actual corpse's Skeleton3D!
		var skel: Skeleton3D = entry.get("skeleton")
		if not is_instance_valid(skel):
			return
		var bones: Array = entry.get("bones", [])
		var whip_mag := clampf(whip_world.length() * 0.045, 0.25, 1.65) * spin_intensity
		for b: Dictionary in bones:
			var bid := int(b.id)
			var w := float(b.weight)
			var lag := float(b.lag)
			var side := float(b.side)
			var base_rot: Quaternion = b.base_rot
			var ax := clampf((flop_ang.x * 0.95 + sin(clock * 11.5 + seed_v + lag) * 0.55 * whip_mag) * w, -1.55, 1.55)
			var az := clampf((flop_ang.z * 0.85 * side + cos(clock * 9.3 + seed_v * 1.4 + lag) * 0.50 * whip_mag) * w, -1.45, 1.45)
			var ay := clampf((flop_ang.y * 0.65 + sin(clock * 7.1 + seed_v * 0.8 + lag) * 0.30 * whip_mag) * w, -1.0, 1.0)
			var delta_q := Quaternion.from_euler(Vector3(ax, ay, az))
			skel.set_bone_pose_rotation(bid, (base_rot * delta_q).normalized())


static func is_large_enough(target: Object) -> bool:
	if target == null or not is_instance_valid(target):
		return false
	if target.get("is_critter") == true:
		return false
	var hp_var: Variant = target.get("max_health")
	if hp_var == null:
		return false
	return float(hp_var) >= MIN_CORPSE_HP


## Physical meat-shield collider mounted on `Shield.SHIELD_LAYER = 8`.
## Arrows, spell projectiles, and thrown weapons all call `Shield.intercept(...)`
## which delegates straight here.
class MeatballShieldBody extends AnimatableBody3D:
	var bearer: Node3D
	var shape_res: SphereShape3D
	var intercepted_count := 0

	func _ready() -> void:
		name = "MeatballShield"
		collision_layer = 0
		collision_mask = 0
		sync_to_physics = true
		shape_res = SphereShape3D.new()
		shape_res.radius = 0.45
		var col := CollisionShape3D.new()
		col.shape = shape_res
		add_child(col)

	func is_meatball_shield() -> bool:
		return true

	func set_shield_state(active: bool, radius: float) -> void:
		collision_layer = Shield.SHIELD_LAYER if active else 0
		if shape_res != null:
			shape_res.radius = maxf(0.25, radius)

	func intercept_meatball(incoming: Vector3, source_id: int, attacker, at: Vector3) -> Node3D:
		if bearer == null or not is_instance_valid(bearer):
			return null
		if source_id >= 0 and source_id == int(bearer.get("slot")):
			return null
		if attacker != null and is_instance_valid(attacker) and attacker == bearer:
			return null
		intercepted_count += 1
		var hit_at := at if at.is_finite() else global_position
		var spray_dir := -incoming.normalized() if incoming.length_squared() > 0.0001 else Vector3.UP
		BloodFx.impact(bearer, hit_at, spray_dir, 28.0, false)
		Sfx.play("hit_blunt", hit_at)
		var host := bearer.get_parent() as Node3D
		if is_instance_valid(host):
			ProcFx.splash_gout(host, hit_at, 0.85, BLOOD_WET)
		return bearer


## Attached bloody fleshy Katamari cluster mounted on the head of a 2H Mace (`contact_tip_z`).
## Holds the ACTUAL slain mob corpses impaled inside a pulsating bloody flesh mass!
class MeatballCluster extends Node3D:
	var bearer: Node3D
	var entries: Array[Dictionary] = []
	var shield_body: MeatballShieldBody
	var _flesh_core: Node3D
	var _corpses_root: Node3D
	var _clock := 0.0
	var _blood_spray_cd := 0.0
	var _prev_world_pos := Vector3.INF
	var _prev_world_vel := Vector3.ZERO

	func _ready() -> void:
		name = "ScreamingMeatballCluster"
		_flesh_core = GoreMass.build_fleshy_core("BloodyFleshCore")
		_flesh_core.visible = false
		add_child(_flesh_core)

		_corpses_root = Node3D.new()
		_corpses_root.name = "StuckCorpses"
		add_child(_corpses_root)

		shield_body = MeatballShieldBody.new()
		shield_body.bearer = bearer
		add_child(shield_body)
		_refresh_layout()

	func count() -> int:
		return entries.size()

	func size_multiplier() -> float:
		return 1.0 + SIZE_PER_BODY * float(entries.size())

	func blunt_damage_bonus() -> float:
		return BLUNT_PER_BODY * float(entries.size())

	func ball_radius() -> float:
		if entries.is_empty():
			return 0.0
		return clampf(0.45 + 0.12 * float(entries.size()), 0.50, 1.85)

	func intercepted_projectiles() -> int:
		return shield_body.intercepted_count if is_instance_valid(shield_body) else 0

	## Physically stick an ACTUAL slain mob corpse onto the mace head!
	func attach_corpse(corpse: Node3D, max_hp: float) -> int:
		var idx := entries.size()
		var pivot: Node3D = null
		var ragdoll_info: Dictionary = {}
		var attached_node: Node3D = null
		if is_instance_valid(corpse) and idx < MAX_VISUAL_BODIES and is_instance_valid(_corpses_root):
			ragdoll_info = GoreMass.prepare_corpse_ragdoll(corpse)
			pivot = Node3D.new()
			pivot.name = "CorpseMount_%d" % idx
			_corpses_root.add_child(pivot)
			# Reparent the ACTUAL mob corpse directly onto the mace head!
			if corpse.get_parent() != null:
				corpse.get_parent().remove_child(corpse)
			pivot.add_child(corpse)
			var py := float(ragdoll_info.get("pelvis_y", 0.90))
			# Impale the corpse's torso onto the mace spikes at full natural colors so limbs hang free!
			corpse.position = Vector3(0.0, -py, 0.0)
			corpse.rotation = Vector3.ZERO
			corpse.scale = Vector3.ONE * 0.94
			corpse.visible = true
			# Subtle wet blood clot right at the impalement spot (never tints the corpse red)
			var splat := GoreMass.build_weld_splat()
			pivot.add_child(splat)
			attached_node = corpse
		elif is_instance_valid(corpse):
			# Over visual budget (>16 corpses): absorb its blood & mass cleanly
			corpse.queue_free()
		entries.append({
			"timer": BODY_DURATION,
			"max_hp": max_hp,
			"corpse": attached_node,
			"pivot": pivot,
			"skeleton": ragdoll_info.get("skeleton", null),
			"bones": ragdoll_info.get("bones", []),
			"base_basis": Basis.IDENTITY,
			"flop_ang": Vector3.ZERO,
			"flop_vel": Vector3.ZERO,
			"seed": float(idx) * 2.137 + _clock * 3.1,
		})
		_refresh_layout()
		if is_inside_tree():
			Sfx.play("hit_blunt", global_position)
			Sfx.play("burst", global_position)
			if is_instance_valid(bearer):
				BloodFx.impact(bearer, global_position, Vector3.UP, 32.0, false)
		return entries.size()

	## Fallback for synthetic/cosmetic attachments when no live mob corpse node exists.
	func attach_body(max_hp: float, _tint: Color = Color("8c0d14")) -> int:
		var idx := entries.size()
		var pivot: Node3D = null
		if idx < MAX_VISUAL_BODIES and is_instance_valid(_corpses_root):
			pivot = Node3D.new()
			pivot.name = "MeatMount_%d" % idx
			_corpses_root.add_child(pivot)
			pivot.add_child(GoreMass.build_flesh_chunk(idx))
		entries.append({
			"timer": BODY_DURATION,
			"max_hp": max_hp,
			"corpse": null,
			"pivot": pivot,
			"skeleton": null,
			"bones": [],
			"base_basis": Basis.IDENTITY,
			"flop_ang": Vector3.ZERO,
			"flop_vel": Vector3.ZERO,
			"seed": float(idx) * 2.137 + _clock * 3.1,
		})
		_refresh_layout()
		if is_inside_tree():
			Sfx.play("hit_blunt", global_position)
		return entries.size()

	func step(dt: float) -> void:
		_clock += dt
		if entries.is_empty():
			_prev_world_pos = Vector3.INF
			_prev_world_vel = Vector3.ZERO
			_sync_rig()
			return

		# Measure real mace-head swing velocity & acceleration so corpse limbs whip like ragdolls!
		var world_vel := Vector3.ZERO
		var world_accel := Vector3.ZERO
		if is_inside_tree():
			var cur_pos := global_position
			if _prev_world_pos.is_finite() and dt > 0.0001:
				world_vel = (cur_pos - _prev_world_pos) / dt
				world_accel = (world_vel - _prev_world_vel) / dt
			_prev_world_pos = cur_pos
			_prev_world_vel = world_vel
		var whip_world := (-world_accel * 0.25 - world_vel * 1.15 + Vector3.DOWN * 12.0).limit_length(42.0)

		var changed := false
		var keep: Array[Dictionary] = []
		for e: Dictionary in entries:
			var rem := float(e.timer) - dt
			var p: Node3D = e.get("pivot")
			var c: Node3D = e.get("corpse")
			var corpse_lost := c != null and not is_instance_valid(c)
			if rem > 0.0001 and not corpse_lost:
				e["timer"] = rem
				keep.append(e)
			else:
				changed = true
				if is_instance_valid(p):
					if is_inside_tree() and is_instance_valid(bearer):
						BloodFx.impact(bearer, p.global_position, Vector3.UP, 18.0, false)
					p.queue_free()
				elif is_instance_valid(c):
					c.queue_free()
		if changed:
			entries = keep
			_refresh_layout()

		# Drive live ragdoll flailing on every stuck mob corpse!
		var swing_boost := clampf(1.0 + world_vel.length() * 0.14, 1.0, 2.8)
		for e: Dictionary in entries:
			GoreMass.step_corpse_ragdoll(e, dt, _clock, whip_world, swing_boost)

		# Keep the dark blood binding compact inside the corpse cluster (never swallowing the corpses!)
		if is_instance_valid(_flesh_core) and _flesh_core.visible:
			var pulse := 1.0 + sin(_clock * 5.2) * 0.03
			var base_s := clampf(0.55 + 0.07 * float(entries.size()), 0.55, 1.45)
			_flesh_core.scale = Vector3.ONE * (base_s * pulse)

		# Sling messy crimson blood droplets while swinging (and drip wet blood while idle)!
		_blood_spray_cd -= dt
		if _blood_spray_cd <= 0.0 and is_inside_tree() and is_instance_valid(bearer):
			var spd := world_vel.length()
			if spd > 2.5:
				_blood_spray_cd = 0.09
				BloodFx.impact(bearer, global_position, world_vel.normalized(), 16.0 + float(entries.size()) * 2.5, false)
			else:
				_blood_spray_cd = 0.55
				BloodFx.impact(bearer, global_position, Vector3.DOWN, 8.0, false)
		_sync_rig()

	## Detach ALL stuck actual mob corpses cleanly and hand them over to the rolling boulder!
	func detach_all() -> Dictionary:
		var n := entries.size()
		var total_hp := 0.0
		var transferred: Array[Dictionary] = []
		for e: Dictionary in entries:
			total_hp += float(e.get("max_hp", 40.0))
			var pivot: Node3D = e.get("pivot")
			if is_instance_valid(pivot):
				if pivot.get_parent() != null:
					pivot.get_parent().remove_child(pivot)
				transferred.append({
					"pivot": pivot,
					"corpse": e.get("corpse"),
					"skeleton": e.get("skeleton"),
					"bones": e.get("bones", []),
					"seed": float(e.get("seed", 0.0)),
					"flop_ang": e.get("flop_ang", Vector3.ZERO),
					"flop_vel": e.get("flop_vel", Vector3.ZERO),
					"base_basis": e.get("base_basis", Basis.IDENTITY),
				})
		var origin := global_position if is_inside_tree() else Vector3.ZERO
		entries.clear()
		_prev_world_pos = Vector3.INF
		_prev_world_vel = Vector3.ZERO
		_refresh_layout()
		return {"count": n, "total_hp": total_hp, "transferred": transferred, "origin": origin}

	func clear() -> void:
		for e: Dictionary in entries:
			var p: Node3D = e.get("pivot")
			var c: Node3D = e.get("corpse")
			if is_instance_valid(p):
				p.queue_free()
			elif is_instance_valid(c):
				c.queue_free()
		entries.clear()
		_prev_world_pos = Vector3.INF
		_prev_world_vel = Vector3.ZERO
		_refresh_layout()

	func _refresh_layout() -> void:
		var n := entries.size()
		var active := n > 0
		var rad := ball_radius()
		if is_instance_valid(_flesh_core):
			_flesh_core.visible = active
			if active:
				var core_scale := clampf(0.55 + 0.07 * float(n), 0.55, 1.45)
				_flesh_core.scale = Vector3.ONE * core_scale
		# Mount actual full-color stuck mob corpses prominently around the mace head with blood between them!
		var visual_entries: Array[Dictionary] = []
		for e: Dictionary in entries:
			if is_instance_valid(e.get("pivot")):
				visual_entries.append(e)
		var v_total := visual_entries.size()
		var shell_r := clampf(0.24 + 0.09 * float(n), 0.26, 1.25)
		for i in v_total:
			var e: Dictionary = visual_entries[i]
			var pivot: Node3D = e.pivot
			var dir := GoreMass.fibonacci_dir(i, v_total)
			pivot.position = dir * shell_r
			var up_ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
			var b := Basis.looking_at(dir, up_ref) * Basis(Vector3.RIGHT, PI * 0.35 + float(i % 4) * 0.48)
			e["base_basis"] = b
			pivot.basis = b
		if is_instance_valid(shield_body):
			shield_body.bearer = bearer
			shield_body.set_shield_state(active, rad)
		_sync_rig()

	func _sync_rig() -> void:
		if not is_instance_valid(bearer):
			return
		var rig = bearer.get("rig")
		if is_instance_valid(rig):
			rig.meatball_size_mult = size_multiplier() if not entries.is_empty() else 1.0
			rig.meatball_radius_bonus = (ball_radius() * 0.65) if not entries.is_empty() else 0.0


## Rolling bloody fleshy Katamari bowling-ball carrying the ACTUAL stuck mob corpses!
## Flattens every enemy along a straight line before detonating into bone shrapnel.
class MeatballBoulder extends Node3D:
	var actor: Node3D
	var run = null
	var director = null
	var direction := Vector3.FORWARD
	var body_count := 1
	var total_corpse_hp := 40.0
	var radius := 1.0
	var bowl_damage := 60.0
	var blast_damage := 50.0
	var shard_damage := 24.0
	var blast_radius := 5.0
	var shard_count := 10
	var source_slot := 0
	var cosmetic_only := false
	var travelled := 0.0
	var max_distance := BOULDER_RANGE
	var detonated := false
	var flattened_count := 0
	var shrapnel_hits := 0
	var _hit_ids: Dictionary = {}
	var _ball_root: Node3D
	var _carried: Array[Dictionary] = []
	var _shield: MeatballShieldBody
	var _clock := 0.0
	var _blood_trail_cd := 0.0
	var _ray := PhysicsRayQueryParameters3D.new()
	var _shape_query := PhysicsShapeQueryParameters3D.new()
	var _sphere := SphereShape3D.new()

	func _ready() -> void:
		name = "ScreamingMeatballBoulder"
		_ray.collision_mask = 1
		_sphere.radius = radius + 0.35
		_shape_query.shape = _sphere
		_shape_query.collision_mask = 2
		_build_visuals()
		if not cosmetic_only:
			_shield = MeatballShieldBody.new()
			_shield.bearer = actor
			add_child(_shield)
			_shield.set_shield_state(true, radius)

	func _build_visuals() -> void:
		_ball_root = Node3D.new()
		_ball_root.name = "RollingBloodyMass"
		add_child(_ball_root)

		var core := GoreMass.build_fleshy_core("BoulderFleshCore")
		core.scale = Vector3.ONE * clampf(radius * 0.62, 0.65, 1.65)
		_ball_root.add_child(core)

		var transferred: Array = get_meta(&"transferred", [])
		if not transferred.is_empty():
			var total := transferred.size()
			for i in total:
				var item: Dictionary = transferred[i]
				var pivot: Node3D = item.get("pivot")
				if not is_instance_valid(pivot):
					continue
				_ball_root.add_child(pivot)
				var dir := GoreMass.fibonacci_dir(i, total)
				pivot.position = dir * (radius * 0.45)
				var up_ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
				var b := Basis.looking_at(dir, up_ref) * Basis(Vector3.RIGHT, PI * 0.35 + float(i % 4) * 0.45)
				item["base_basis"] = b
				pivot.basis = b
				_carried.append(item)
		else:
			# Fallback for cosmetic remote guest FX
			var vis_n := clampi(body_count, 1, MAX_VISUAL_BODIES)
			for i in vis_n:
				var pivot := Node3D.new()
				pivot.add_child(GoreMass.build_flesh_chunk(i))
				var dir := GoreMass.fibonacci_dir(i, vis_n)
				pivot.position = dir * (radius * 0.55)
				_ball_root.add_child(pivot)
				_carried.append({"pivot": pivot, "skeleton": null, "bones": [], "seed": float(i) * 1.9, "base_basis": Basis.IDENTITY})

	func _physics_process(delta: float) -> void:
		if detonated:
			return
		_clock += delta
		var step_dist := BOULDER_SPEED * delta
		var space := get_world_3d().direct_space_state if is_inside_tree() else null
		var next_pos := global_position + direction * step_dist
		var hit_wall := false
		if space != null:
			_ray.from = global_position + Vector3.UP * 0.45
			_ray.to = next_pos + Vector3.UP * 0.45
			var wall := space.intersect_ray(_ray)
			if not wall.is_empty() and float((wall.normal as Vector3).y) < 0.65:
				next_pos = (wall.position as Vector3) - direction * maxf(0.35, radius * 0.4)
				hit_wall = true
			_ray.from = Vector3(next_pos.x, global_position.y + 2.4, next_pos.z)
			_ray.to = Vector3(next_pos.x, global_position.y - 6.0, next_pos.z)
			var floor_hit := space.intersect_ray(_ray)
			if not floor_hit.is_empty():
				next_pos.y = (floor_hit.position as Vector3).y + radius * 0.82
		global_position = next_pos
		travelled += step_dist
		# Tumble the whole bloody corpse-ball forward like a bowling ball!
		if is_instance_valid(_ball_root):
			var roll_axis := Vector3.UP.cross(direction)
			if roll_axis.length_squared() > 0.001:
				_ball_root.rotate(roll_axis.normalized(), step_dist / maxf(radius, 0.4))
		# Centrifugal ragdoll flailing on all the carried actual mob corpses!
		var roll_whip := -direction * 24.0 + Vector3.UP * 8.0
		for item: Dictionary in _carried:
			GoreMass.step_corpse_ragdoll(item, delta, _clock, roll_whip, 2.2)
		# Messy blood splatter trail along the bowling lane
		_blood_trail_cd -= delta
		if _blood_trail_cd <= 0.0 and is_instance_valid(actor):
			_blood_trail_cd = 0.07
			BloodFx.impact(actor, global_position, -direction + Vector3.UP * 0.4, 24.0, false)
		if not cosmetic_only:
			_flatten_lane(space)
		if hit_wall or travelled >= max_distance:
			_detonate(space)

	func _flatten_lane(space: PhysicsDirectSpaceState3D) -> void:
		var candidates: Array = []
		if is_instance_valid(director) and director.has_method("live_mobs"):
			candidates = director.live_mobs()
		elif space != null:
			_shape_query.transform = Transform3D(Basis.IDENTITY, global_position)
			for hit: Dictionary in space.intersect_shape(_shape_query, 32):
				var col = hit.get("collider")
				if col != null and not candidates.has(col):
					candidates.append(col)
		var hit_r := radius + 0.65
		var side_vec := direction.cross(Vector3.UP).normalized()
		for mob in candidates:
			if not is_instance_valid(mob) or not (mob is Node3D) or mob == actor:
				continue
			if mob.get("alive") != true or mob.get("replica") == true:
				continue
			if not mob.has_method("take_damage"):
				continue
			var id: int = mob.get_instance_id()
			if _hit_ids.has(id):
				continue
			var diff: Vector3 = (mob as Node3D).global_position - global_position
			var horiz := Vector2(diff.x, diff.z).length()
			if horiz > hit_r or absf(diff.y) > maxf(2.2, radius * 1.45):
				continue
			_hit_ids[id] = true
			flattened_count += 1
			if mob.has_method("note_attacker") and is_instance_valid(actor):
				mob.note_attacker(actor)
			var before: float = float(mob.get("health"))
			var dmg := bowl_damage * Elements.multiplier(mob, Elements.PHYSICAL, actor)
			mob.take_damage(dmg, source_slot, false)
			if is_instance_valid(mob):
				var paid := clampf(before - float(mob.get("health")), 0.0, before)
				if paid > 0.0 and is_instance_valid(run) and run.has_method("skill_hit"):
					run.skill_hit(mob, paid, Elements.PHYSICAL, false, false)
				if mob.get("alive") == true:
					if mob.has_method("stagger"):
						mob.stagger(0.95)
					elif mob.get("combat") != null and mob.combat.has_method("stagger"):
						mob.combat.stagger(0.95)
					if mob is CharacterBody3D and mob.get("boss") != true and mob.get("matriarch") != true:
						var side_sign := 1.0 if diff.dot(side_vec) >= 0.0 else -1.0
						(mob as CharacterBody3D).velocity += side_vec * (side_sign * 9.0) + direction * 6.5 + Vector3.UP * 4.2
				if is_instance_valid(actor):
					BloodFx.impact(actor, (mob as Node3D).global_position + Vector3.UP * 0.9, direction, dmg, false)
			Sfx.play("hit_blunt", global_position)

	func _detonate(space: PhysicsDirectSpaceState3D) -> void:
		if detonated:
			return
		detonated = true
		if is_instance_valid(_shield):
			_shield.set_shield_state(false, 0.25)
		var host := get_parent() as Node3D
		var center := global_position
		if is_instance_valid(host):
			ProcFx.blast_front(host, center, blast_radius, BLOOD_WET)
			ProcFx.splash_gout(host, center, blast_radius * 0.9, BLOOD_WET)
			ProcFx.spike_ring(host, center, blast_radius * 0.85, BONE_IVORY)
			SkillFeedback.emit(host, "corpse_explosion", "impact", center, Vector3.UP, blast_radius * 0.55, 0.45)
			SkillFeedback.emit(host, "corpse_explosion", "ring", center, Vector3.UP, blast_radius, 0.40)
		if is_instance_valid(actor):
			BloodFx.arterial(actor, center, Vector3.UP, 80.0, 2.2)
		Sfx.play("burst", center)
		Sfx.play("bone_break", center)
		Sfx.play("marrow", center)
		if not cosmetic_only:
			var mobs: Array = director.live_mobs() if (is_instance_valid(director) and director.has_method("live_mobs")) else []
			for mob in mobs:
				if not is_instance_valid(mob) or not (mob is Node3D) or mob == actor:
					continue
				if mob.get("alive") != true or mob.get("replica") == true or not mob.has_method("take_damage"):
					continue
				var diff: Vector3 = (mob as Node3D).global_position - center
				if Vector2(diff.x, diff.z).length() > blast_radius or absf(diff.y) > maxf(3.5, blast_radius * 0.6):
					continue
				if mob.has_method("note_attacker") and is_instance_valid(actor):
					mob.note_attacker(actor)
				var before: float = float(mob.get("health"))
				var dmg := blast_damage * Elements.multiplier(mob, Elements.PHYSICAL, actor)
				mob.take_damage(dmg, source_slot, false)
				if is_instance_valid(mob):
					var paid := clampf(before - float(mob.get("health")), 0.0, before)
					if paid > 0.0 and is_instance_valid(run) and run.has_method("skill_hit"):
						run.skill_hit(mob, paid, Elements.PHYSICAL, false, false)
					if mob.get("alive") == true and mob is CharacterBody3D \
							and mob.get("boss") != true and mob.get("matriarch") != true:
						var away := Vector3(diff.x, 0.0, diff.z)
						var push := away.normalized() if away.length_squared() > 0.001 else Vector3.FORWARD
						(mob as CharacterBody3D).velocity += push * 10.5 + Vector3.UP * 3.8
			# 360-degree piercing Bone Shrapnel burst!
			var shard_reach := 11.5 + 0.45 * float(body_count)
			var live_after: Array = director.live_mobs() if (is_instance_valid(director) and director.has_method("live_mobs")) else []
			var ray_origin := center + Vector3.UP * 0.35
			for i in shard_count:
				var ang := TAU * float(i) / float(shard_count)
				var s_dir := Vector3(cos(ang), 0.03, sin(ang)).normalized()
				var end_pt := ray_origin + s_dir * shard_reach
				if space != null:
					_ray.from = ray_origin
					_ray.to = end_pt
					var wall := space.intersect_ray(_ray)
					if not wall.is_empty():
						end_pt = wall.position as Vector3
				if is_instance_valid(host):
					SkillFeedback.emit(host, "bone_shrapnel", "bolt", ray_origin, end_pt, 0.14, 0.28)
				var seg_len := ray_origin.distance_to(end_pt)
				if seg_len <= 0.1:
					continue
				for mob in live_after:
					if not is_instance_valid(mob) or not (mob is Node3D) or mob == actor:
						continue
					if mob.get("alive") != true or mob.get("replica") == true or not mob.has_method("take_damage"):
						continue
					var m_pos: Vector3 = mob.get_aim_position() if mob.has_method("get_aim_position") else (mob as Node3D).global_position + Vector3.UP * 0.9
					var rel := m_pos - ray_origin
					var proj := rel.dot(s_dir)
					if proj < 0.0 or proj > seg_len:
						continue
					var perp := (m_pos - (ray_origin + s_dir * proj)).length()
					if perp > 0.72:
						continue
					shrapnel_hits += 1
					if mob.has_method("note_attacker") and is_instance_valid(actor):
						mob.note_attacker(actor)
					var before: float = float(mob.get("health"))
					var dmg := shard_damage * Elements.multiplier(mob, Elements.PHYSICAL, actor)
					mob.take_damage(dmg, source_slot, false)
					if is_instance_valid(mob):
						var paid := clampf(before - float(mob.get("health")), 0.0, before)
						if paid > 0.0 and is_instance_valid(run) and run.has_method("skill_hit"):
							run.skill_hit(mob, paid, Elements.PHYSICAL, false, false)
		else:
			var shard_reach := 11.5 + 0.45 * float(body_count)
			var ray_origin := center + Vector3.UP * 0.35
			if is_instance_valid(host):
				for i in shard_count:
					var ang := TAU * float(i) / float(shard_count)
					var s_dir := Vector3(cos(ang), 0.03, sin(ang)).normalized()
					SkillFeedback.emit(host, "bone_shrapnel", "bolt", ray_origin, ray_origin + s_dir * shard_reach, 0.14, 0.28)
		visible = false
		queue_free()


## Ensure the player's currently mounted 2H Mace sword node owns a `MeatballCluster`.
static func ensure_cluster(actor: Node3D) -> Node3D:
	if not is_instance_valid(actor):
		return null
	var rig = actor.get("rig")
	if not is_instance_valid(rig) or not rig.has_method("is_mace") or not rig.is_mace():
		return null
	var sword: Node3D = rig.get("active_sword")
	if not is_instance_valid(sword):
		return null
	var existing: Node3D = sword.get_node_or_null("ScreamingMeatballCluster") as Node3D
	if existing != null:
		existing.set("bearer", actor)
		existing.position = Vector3(0.0, 0.0, float(sword.get("contact_tip_z")) + 0.14)
		return existing
	var cluster := MeatballCluster.new()
	cluster.bearer = actor
	cluster.position = Vector3(0.0, 0.0, float(sword.get("contact_tip_z")) + 0.14)
	sword.add_child(cluster)
	return cluster


## Find any mounted `MeatballCluster` on the actor's active mace (without creating one).
static func active_cluster(actor: Node3D) -> Node3D:
	if not is_instance_valid(actor):
		return null
	var rig = actor.get("rig")
	if not is_instance_valid(rig):
		return null
	var sword: Node3D = rig.get("active_sword")
	if not is_instance_valid(sword):
		return null
	return sword.get_node_or_null("ScreamingMeatballCluster") as Node3D


## Magnetic gravity weld on a surviving hit: yank the enemy inward toward the mace head
## instead of knocking them back!
static func magnetic_pull(actor: Node3D, target: Node3D) -> void:
	if not is_instance_valid(actor) or not is_instance_valid(target):
		return
	if target.get("alive") != true:
		return
	var rig = actor.get("rig")
	var anchor: Vector3 = actor.global_position
	if is_instance_valid(rig) and rig.has_method("get_blade_tip"):
		var tip: Vector3 = rig.get_blade_tip("right")
		if tip.is_finite():
			anchor = actor.global_position.lerp(tip, 0.55)
	var to_mace := anchor - target.global_position
	var flat := Vector3(to_mace.x, 0.0, to_mace.z)
	var dist := flat.length()
	if dist > 0.35:
		var pull_dir := flat / dist
		var boss_or_mat: bool = target.get("boss") == true or target.get("matriarch") == true
		var strength := 3.0 if boss_or_mat else clampf(dist * 3.8, 5.5, 11.5)
		if target is CharacterBody3D:
			var cb := target as CharacterBody3D
			var outward := cb.velocity.dot(-pull_dir)
			if outward > 0.0:
				cb.velocity += pull_dir * outward
			cb.velocity += pull_dir * strength + Vector3.UP * (0.4 if boss_or_mat else 1.4)
		elif not boss_or_mat:
			target.global_position += pull_dir * minf(0.55, dist * 0.45)
	var host := actor.get_parent() as Node3D
	if is_instance_valid(host):
		ProcFx.chain_web(host, anchor + Vector3.UP * 0.4, [target.global_position + Vector3.UP * 0.9], BLOOD_WET)


## Physically weld the ACTUAL slain mob corpse onto the head of the player's 2H Mace!
static func absorb_kill(actor: Node3D, target: Node3D, director = null) -> int:
	if not is_instance_valid(actor) or not is_instance_valid(target):
		return 0
	if not is_large_enough(target):
		return 0
	if target.has_meta(&"meatball_absorbed") or target.has_meta(&"mace_launched"):
		return 0
	var cluster := ensure_cluster(actor)
	if cluster == null:
		return 0
	target.set_meta(&"meatball_absorbed", true)
	# Claim ownership of the corpse from the floor so the stage doesn't free it out from under the mace!
	if is_instance_valid(director) and director.get("corpses") is Array:
		(director.corpses as Array).erase(target)
	var count: int = cluster.call("attach_corpse", target, float(target.get("max_health")))
	return count


## Spawn the rolling bloody fleshy Katamari bowling ball carrying the ACTUAL stuck corpses!
static func launch_boulder(stage: Node3D, actor: Node3D, run, director,
		aim_point: Vector3, payload: Dictionary, weapon_dmg: float,
		ability_radius_bonus: float = 0.0, bone_shrapnel_rank: int = 0,
		cosmetic_only: bool = false) -> Node3D:
	if not is_instance_valid(stage) or not is_instance_valid(actor):
		return null
	var count := int(payload.get("count", 0))
	if count <= 0:
		return null
	var start: Vector3 = payload.get("origin", Vector3.ZERO) as Vector3
	if start == Vector3.ZERO or not start.is_finite():
		start = actor.global_position + Vector3.UP * 1.15
	var dir := aim_point - actor.global_position
	dir.y = 0.0
	if dir.length_squared() < 0.001:
		var rig = actor.get("rig")
		dir = -rig.global_basis.z if is_instance_valid(rig) else Vector3.FORWARD
		dir.y = 0.0
	dir = dir.normalized() if dir.length_squared() > 0.0001 else Vector3.FORWARD
	var rad := clampf(0.85 + 0.14 * float(count), 0.90, 2.65)
	var spawn_at := Vector3(start.x, maxf(actor.global_position.y + rad * 0.82, start.y), start.z) + dir * 0.45
	var boulder := MeatballBoulder.new()
	boulder.actor = actor
	boulder.run = run
	boulder.director = director
	boulder.direction = dir
	boulder.body_count = count
	boulder.total_corpse_hp = float(payload.get("total_hp", 40.0 * float(count)))
	boulder.radius = rad
	boulder.source_slot = int(actor.get("slot")) if actor.get("slot") != null else 0
	boulder.cosmetic_only = cosmetic_only
	var shrapnel_scale := 1.0 + 0.14 * float(maxi(0, bone_shrapnel_rank))
	boulder.bowl_damage = maxf(24.0, weapon_dmg) * (1.5 + 0.35 * float(count))
	boulder.blast_damage = maxf(22.0, weapon_dmg) * (1.2 + 0.25 * float(count)) + boulder.total_corpse_hp * 0.12
	boulder.shard_damage = maxf(14.0, weapon_dmg) * (0.42 + 0.08 * float(count)) * shrapnel_scale
	boulder.blast_radius = clampf(4.2 + 0.35 * float(count), 4.2, 9.5) * (1.0 + maxf(0.0, ability_radius_bonus))
	boulder.shard_count = clampi(8 + 2 * count + bone_shrapnel_rank, 10, 28)
	boulder.set_meta(&"transferred", payload.get("transferred", []))
	stage.add_child(boulder)
	boulder.global_position = spawn_at
	Sfx.play("swing_2h", spawn_at)
	Sfx.play("burst", spawn_at)
	ProcFx.splash_gout(stage, spawn_at, rad * 0.9, BLOOD_WET)
	return boulder
