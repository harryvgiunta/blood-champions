extends Node3D
## 2H Mace Knockback Ragdoll-Pinball System ("Grand Slam").
##
## Requires a 2H Mace/Hammer (`mace_iron`, `mace_maul`, or Unique 2H Mauls).
## - On-death proc: killing an enemy with a 2H Mace has a chance to launch their
##   slain ragdoll corpse backward as a frictionless, softly glowing missile.
## - Attack speed directly scales knockback & launch velocity (more attack speed
##   = massively harder knockback & faster flying ragdoll missiles!).
## - Launched corpses glide frictionlessly over terrain, tumble with live
##   `Skeleton3D` ragdoll limb flail, bounce off walls/arena borders, and deal
##   full weapon damage to every other enemy they fly into!

const Meatball = preload("res://scripts/skills/screaming_meatball.gd")
const BloodFx = preload("res://scripts/blood_fx.gd")
const ProcFx = preload("res://scripts/roguelite/proc_fx.gd")
const Elements = preload("res://scripts/elements.gd")
const Sfx = preload("res://scripts/audio/sfx.gd")

const GROUP := &"mace_knockback_missiles"
const MAX_ACTIVE_MISSILES := 18
const MAX_CHAIN_DEPTH := 2
const BASE_LAUNCH_SPEED := 10.0
const MIN_LAUNCH_SPEED := 7.0
const MAX_LAUNCH_SPEED := 44.0
const GRAVITY := 16.5
const HIT_COOLDOWN := 0.42
const MAX_WALL_BOUNCES := 6
const GLOW_COLOR := Color("cdeeff")
const GLOW_CORE := Color("fff2c6")


## Scale regular melee knockback from current attack speed factor (1.0 = base).
static func compute_knockback_scale(attack_speed_factor: float, has_grand_slam: bool = false) -> float:
	var spd := maxf(0.5, attack_speed_factor)
	var slope := 1.85 if has_grand_slam else 1.25
	if spd >= 1.0:
		return 1.0 + (spd - 1.0) * slope
	return maxf(0.55, spd)


## Compute frictionless ragdoll launch speed (m/s) from attack speed + knockback bonus.
static func compute_launch_speed(attack_speed_factor: float, knockback_mult: float = 0.0,
		has_grand_slam: bool = false) -> float:
	var spd := maxf(0.5, attack_speed_factor)
	var kb_factor := maxf(0.6, 1.0 + knockback_mult * 0.45)
	var as_slope := 1.55 if has_grand_slam else 1.15
	var as_factor := 1.0 + (spd - 1.0) * as_slope if spd >= 1.0 else maxf(0.65, spd)
	var base := BASE_LAUNCH_SPEED * (1.15 if has_grand_slam else 1.0)
	return clampf(base * kb_factor * as_factor, MIN_LAUNCH_SPEED, MAX_LAUNCH_SPEED)


class RagdollMissile extends Node3D:
	var actor: Node3D
	var run = null
	var director = null
	var corpse: Node3D
	var vel_xz := Vector3.ZERO
	var vel_y := 4.0
	var launch_speed := BASE_LAUNCH_SPEED
	var weapon_damage := 30.0
	var source_slot := 0
	var hit_radius := 1.08
	var hover_height := 0.42
	var lifetime := 2.8
	var age := 0.0
	var bounces := 0
	var allow_chain := false
	var chain_chance := 0.0
	var chain_depth := 0
	var enemies_hit := 0
	var total_damage_dealt := 0.0

	var _pivot: Node3D
	var _ragdoll_pivot: Node3D
	var _ragdoll_entry: Dictionary = {}
	var _aura_light: OmniLight3D
	var _skeleton: Skeleton3D
	var _bones: Array = []
	var _saved_overlays: Dictionary = {}
	var _hit_cd: Dictionary = {}
	var _tumble_axis := Vector3(1.0, 0.35, 0.4).normalized()
	var _tumble_rate := 9.0
	var _prev_pos := Vector3.ZERO
	var _trail_cd := 0.0
	var _floor_ray := PhysicsRayQueryParameters3D.new()
	var _wall_ray := PhysicsRayQueryParameters3D.new()
	var _bounds_center := Vector3.ZERO
	var _bounds_radius := 56.0
	var _settled := false

	func _ready() -> void:
		add_to_group(GROUP)
		_floor_ray.collision_mask = 1
		_wall_ray.collision_mask = 1
		_prev_pos = global_position
		if is_instance_valid(director) and is_instance_valid(director.stage):
			_bounds_center = (director.stage as Node3D).global_position
		elif is_instance_valid(actor):
			_bounds_center = actor.global_position
		if is_instance_valid(actor) and actor.get("bounds") != null:
			_bounds_radius = clampf(float(actor.get("bounds")) - 1.5, 18.0, 72.0)

	func bind_corpse(target: Node3D, dir: Vector3, speed: float) -> void:
		corpse = target
		launch_speed = speed
		var flat := Vector3(dir.x, 0.0, dir.z)
		flat = flat.normalized() if flat.length_squared() > 0.0001 else Vector3.FORWARD
		vel_xz = flat * speed
		vel_y = clampf(1.6 + speed * 0.065, 1.6, 4.0)
		lifetime = clampf(2.4 + speed * 0.04, 2.4, 4.2)
		_tumble_axis = Vector3(-flat.z, 0.32, flat.x).normalized()
		_tumble_rate = clampf(3.2 + speed * 0.14, 3.2, 9.5)

		_pivot = Node3D.new()
		_pivot.name = "RagdollPivot"
		add_child(_pivot)
		_ragdoll_pivot = Node3D.new()
		_ragdoll_pivot.name = "RagdollFlopPivot"
		_pivot.add_child(_ragdoll_pivot)

		if is_instance_valid(corpse):
			var info: Dictionary = Meatball.GoreMass.prepare_corpse_ragdoll(corpse)
			_skeleton = info.get("skeleton") as Skeleton3D
			_bones = info.get("bones", [])
			var pelvis_h := float(info.get("pelvis_y", 0.90))
			hit_radius = clampf(0.88 + pelvis_h * 0.24, 0.95, 1.55)
			hover_height = clampf(pelvis_h * 0.42, 0.32, 0.65)
			if corpse.get_parent() != null:
				corpse.get_parent().remove_child(corpse)
			_ragdoll_pivot.add_child(corpse)
			corpse.position = Vector3(0.0, -pelvis_h * 0.52, 0.0)
			corpse.rotation = Vector3(PI * 0.42, 0.0, 0.0)
			corpse.visible = true
			_ragdoll_entry = {
				"pivot": _ragdoll_pivot,
				"skeleton": _skeleton,
				"bones": _bones,
				"seed": float(corpse.get_instance_id() % 997) * 0.13,
				"base_basis": Basis.IDENTITY,
				"flop_ang": Vector3.ZERO,
				"flop_vel": Vector3.ZERO,
			}
			_apply_slight_glow(corpse)
			# Exclude corpse & actor from wall/floor rays.
			var ex: Array[RID] = []
			if corpse is CollisionObject3D:
				ex.append((corpse as CollisionObject3D).get_rid())
			if is_instance_valid(actor) and actor is CollisionObject3D:
				ex.append((actor as CollisionObject3D).get_rid())
			_floor_ray.exclude = ex
			_wall_ray.exclude = ex

		# Soft subtle glow halo & faint light so the ragdoll reads as slightly glowing.
		var halo := MeshInstance3D.new()
		halo.name = "KineticHalo"
		var sm := SphereMesh.new()
		sm.radius = 0.52
		sm.height = 1.04
		sm.radial_segments = 10
		sm.rings = 6
		halo.mesh = sm
		halo.material_override = MaceKnockbackHelper.wisp_material()
		halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		halo.scale = Vector3(1.15, 0.72, 1.35)
		_pivot.add_child(halo)

		_aura_light = OmniLight3D.new()
		_aura_light.light_color = GLOW_COLOR
		_aura_light.light_energy = 0.75
		_aura_light.omni_range = 3.4
		_aura_light.shadow_enabled = false
		add_child(_aura_light)

	func _apply_slight_glow(root: Node3D) -> void:
		if DisplayServer.get_name() == "headless":
			return
		var mat := MaceKnockbackHelper.glow_material()
		var stack: Array[Node] = [root]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			if n is MeshInstance3D:
				var mi := n as MeshInstance3D
				if mi.mesh != null:
					_saved_overlays[mi] = mi.material_overlay
					mi.material_overlay = mat
			for ch in n.get_children():
				stack.append(ch)

	func _restore_glow() -> void:
		if DisplayServer.get_name() == "headless":
			_saved_overlays.clear()
			return
		for mi in _saved_overlays:
			if is_instance_valid(mi):
				(mi as MeshInstance3D).material_overlay = _saved_overlays[mi]
		_saved_overlays.clear()

	func _physics_process(delta: float) -> void:
		step(delta)

	## Explicit physics step (also callable directly by deterministic headless tests!).
	func step(delta: float) -> void:
		if _settled or is_queued_for_deletion():
			return
		var dt := clampf(delta, 0.001, 0.06)
		age += dt
		if age >= lifetime or not is_instance_valid(corpse) or vel_xz.length_squared() < 1.0:
			_finish()
			return

		# Decay per-enemy hit cooldowns.
		if not _hit_cd.is_empty():
			var expired: Array = []
			for id_key in _hit_cd:
				var rem: float = float(_hit_cd[id_key]) - dt
				if rem <= 0.0:
					expired.append(id_key)
				else:
					_hit_cd[id_key] = rem
			for k in expired:
				_hit_cd.erase(k)

		_prev_pos = global_position
		var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state if is_inside_tree() else null

		# Pure frictionless horizontal advance with elastic wall/obstacle ricochet!
		var horiz_step := vel_xz * dt
		if space != null and horiz_step.length_squared() > 0.0001:
			var ray_len := horiz_step.length() + 0.55
			var ray_dir := horiz_step.normalized()
			_wall_ray.from = global_position + Vector3.UP * 0.45
			_wall_ray.to = _wall_ray.from + ray_dir * ray_len
			var hit := space.intersect_ray(_wall_ray)
			if not hit.is_empty():
				var normal: Vector3 = hit.normal as Vector3
				if absf(normal.y) < 0.55:
					var flat_n := Vector3(normal.x, 0.0, normal.z)
					if flat_n.length_squared() > 0.001:
						flat_n = flat_n.normalized()
						vel_xz = vel_xz.bounce(flat_n) * 0.94
						horiz_step = vel_xz * dt * 0.5
						bounces += 1
						_tumble_axis = Vector3(-vel_xz.z, 0.35, vel_xz.x).normalized()
						Sfx.play("bone_break", global_position)
						if is_instance_valid(get_parent()):
							ProcFx.ring(get_parent() as Node3D, global_position + Vector3.UP * 0.3, GLOW_COLOR, 0.95)
						if bounces >= MAX_WALL_BOUNCES:
							_finish()
							return

		var next_pos := global_position + horiz_step

		# Keep bouncing smoothly inside the arena boundary instead of flying into empty air.
		var rel_b := Vector2(next_pos.x - _bounds_center.x, next_pos.z - _bounds_center.z)
		var b_dist := rel_b.length()
		if b_dist > _bounds_radius:
			var inward := Vector3(-rel_b.x / b_dist, 0.0, -rel_b.y / b_dist)
			if vel_xz.dot(inward) < 0.0:
				vel_xz = vel_xz.bounce(inward) * 0.94
				bounces += 1
			next_pos.x = _bounds_center.x + (rel_b.x / b_dist) * _bounds_radius
			next_pos.z = _bounds_center.z + (rel_b.y / b_dist) * _bounds_radius

		# Vertical gravity + frictionless terrain skimming / elastic skip!
		vel_y -= GRAVITY * dt
		next_pos.y += vel_y * dt
		var floor_y := _sample_floor_y(space, next_pos, global_position.y - hover_height)
		var min_y := floor_y + hover_height
		if next_pos.y <= min_y:
			next_pos.y = min_y
			if vel_y < -3.2:
				vel_y = absf(vel_y) * 0.26
				if is_instance_valid(get_parent()):
					ProcFx.ring(get_parent() as Node3D, Vector3(next_pos.x, floor_y + 0.08, next_pos.z), GLOW_COLOR, 0.72)
			else:
				vel_y = 0.0

		global_position = next_pos

		# Wild frictionless ragdoll tumble + live Skeleton3D limb flail!
		if is_instance_valid(_pivot):
			_pivot.rotate(_tumble_axis, _tumble_rate * dt)
		if not _ragdoll_entry.is_empty():
			var spd := vel_xz.length()
			var whip := Vector3(vel_xz.x, vel_y, vel_xz.z) * 1.4
			var intensity := clampf(0.75 + spd * 0.035, 0.75, 2.2)
			Meatball.GoreMass.step_corpse_ragdoll(_ragdoll_entry, dt, age * 1.5, whip, intensity)

		# Subtle glowing skid trail wisps along the path (throttled so 18 missiles don't flood MeshVfx).
		_trail_cd -= dt
		if _trail_cd <= 0.0:
			_trail_cd = clampf(0.28 - vel_xz.length() * 0.002, 0.18, 0.28)
			if is_instance_valid(get_parent()):
				ProcFx.ring(get_parent() as Node3D, global_position, GLOW_COLOR, 0.42)

		# Fade the subtle glow down right before stopping.
		if is_instance_valid(_aura_light):
			var rem_frac := clampf((lifetime - age) / 0.55, 0.0, 1.0)
			_aura_light.light_energy = 0.75 * rem_frac

		# Swept collision check: flying into other enemies deals full weapon damage!
		_sweep_enemies(_prev_pos, global_position, space)

	func _sample_floor_y(space: PhysicsDirectSpaceState3D, at: Vector3, fallback: float) -> float:
		if space != null:
			_floor_ray.from = Vector3(at.x, at.y + 4.0, at.z)
			_floor_ray.to = Vector3(at.x, at.y - 10.0, at.z)
			var hit := space.intersect_ray(_floor_ray)
			if not hit.is_empty():
				return float((hit.position as Vector3).y)
		if is_instance_valid(director) and is_instance_valid(director.stage):
			if director.stage.has_method("floor_point"):
				return float((director.stage.floor_point(Vector2.ZERO) as Vector3).y)
			return float((director.stage as Node3D).global_position.y)
		return fallback

	func _sweep_enemies(a: Vector3, b: Vector3, space: PhysicsDirectSpaceState3D) -> void:
		var candidates: Array = []
		if is_instance_valid(director) and director.has_method("live_mobs"):
			candidates = director.live_mobs()
		elif space != null:
			var q := PhysicsShapeQueryParameters3D.new()
			var sp := SphereShape3D.new()
			sp.radius = maxf(1.8, a.distance_to(b) * 0.5 + hit_radius + 0.6)
			q.shape = sp
			q.collision_mask = 2
			q.transform = Transform3D(Basis.IDENTITY, (a + b) * 0.5)
			for entry in space.intersect_shape(q, 64):
				candidates.append(entry.get("collider"))

		var seg := b - a
		var seg_len_sq := seg.length_squared()
		var travel_dir := Vector3(vel_xz.x, 0.0, vel_xz.z)
		travel_dir = travel_dir.normalized() if travel_dir.length_squared() > 0.001 else Vector3.FORWARD

		for mob in candidates:
			if not is_instance_valid(mob) or not (mob is Node3D) or mob == actor or mob == corpse:
				continue
			if mob.get("alive") != true or mob.get("replica") == true or not mob.has_method("take_damage"):
				continue
			var mid: int = mob.get_instance_id()
			if _hit_cd.has(mid):
				continue
			var m_pos: Vector3 = (mob as Node3D).global_position
			var t := clampf((m_pos - a).dot(seg) / seg_len_sq, 0.0, 1.0) if seg_len_sq > 0.0001 else 0.0
			var closest := a + seg * t
			var flat_d := Vector2(m_pos.x - closest.x, m_pos.z - closest.z).length()
			if flat_d > hit_radius or absf(m_pos.y - closest.y) > 2.35:
				continue

			_hit_cd[mid] = HIT_COOLDOWN
			enemies_hit += 1
			if mob.has_method("note_attacker") and is_instance_valid(actor):
				mob.note_attacker(actor)
			var before: float = float(mob.get("health"))
			var dmg := weapon_damage * Elements.multiplier(mob, Elements.PHYSICAL, actor)
			mob.take_damage(dmg, source_slot, false)
			if is_instance_valid(mob):
				var paid := clampf(before - float(mob.get("health")), 0.0, before)
				total_damage_dealt += paid
				if paid > 0.0 and is_instance_valid(run) and run.has_method("skill_hit"):
					run.skill_hit(mob, paid, Elements.PHYSICAL, false, false)
				# Heavy impact feedback + shove on survivors!
				var host := get_parent() as Node3D
				if is_instance_valid(host):
					ProcFx.ring(host, m_pos + Vector3.UP * 0.9, GLOW_CORE, 1.15)
				if is_instance_valid(actor):
					BloodFx.arterial(actor, m_pos + Vector3.UP * 0.9, travel_dir, paid, 1.15)
				Sfx.play("bone_break", m_pos)
				if mob.get("alive") == true and mob is CharacterBody3D \
						and mob.get("boss") != true and mob.get("matriarch") != true:
					var side := (m_pos - closest)
					side.y = 0.0
					var shove_dir := (travel_dir * 0.72 + (side.normalized() if side.length_squared() > 0.001 else Vector3.ZERO) * 0.28).normalized()
					var shove_spd := clampf(vel_xz.length() * 0.36, 4.0, 12.0)
					(mob as CharacterBody3D).velocity += shove_dir * shove_spd + Vector3.UP * 1.8
				# Grand Slam billiard-break chain: enemies killed by a flying corpse can also fly!
				elif mob.get("alive") != true and allow_chain and chain_depth < MAX_CHAIN_DEPTH \
						and not mob.has_meta(&"mace_launched") and chain_chance > 0.0:
					var roll := float(run.engine.rng.randf()) if (is_instance_valid(run) and run.engine != null) else randf()
					if roll < chain_chance:
						var defl := (m_pos - closest)
						defl.y = 0.0
						var chain_dir := (travel_dir * 0.65 + (defl.normalized() if defl.length_squared() > 0.001 else Vector3.ZERO) * 0.35).normalized()
						var stage := get_parent() as Node3D
						if is_instance_valid(stage):
							mob.set_meta(&"mace_launched", true)
							MaceKnockbackHelper.spawn_missile(
								stage, actor, run, director, mob as Node3D,
								chain_dir, maxf(MIN_LAUNCH_SPEED, vel_xz.length() * 0.85),
								weapon_damage, true, chain_chance * 0.65, chain_depth + 1)

	func _finish() -> void:
		if _settled:
			return
		_settled = true
		_restore_glow()
		var stage := get_parent() as Node3D
		if is_instance_valid(corpse) and is_instance_valid(stage):
			var drop_pos := global_position
			var drop_rot := _pivot.global_rotation if is_instance_valid(_pivot) else Vector3.ZERO
			if corpse.get_parent() != null:
				corpse.get_parent().remove_child(corpse)
			stage.add_child(corpse)
			corpse.global_position = Vector3(drop_pos.x, drop_pos.y - hover_height + 0.06, drop_pos.z)
			corpse.global_rotation = Vector3(PI * 0.5, drop_rot.y, 0.0)
			corpse.visible = true
			if is_instance_valid(director) and director.get("corpses") is Array \
					and not (director.corpses as Array).has(corpse):
				(director.corpses as Array).append(corpse)
		remove_from_group(GROUP)
		queue_free()

	func force_clear() -> void:
		if _settled:
			return
		_settled = true
		_restore_glow()
		if is_instance_valid(corpse):
			corpse.queue_free()
		remove_from_group(GROUP)
		queue_free()


class MaceKnockbackHelper:
	static func glow_material() -> StandardMaterial3D:
		return Meatball.GoreMass.shared_mat(
			"mace_kb_ragdoll_glow",
			Color(GLOW_COLOR.r, GLOW_COLOR.g, GLOW_COLOR.b, 0.24),
			0.05, 0.18,
			Color(0.72, 0.88, 1.0), 0.90, 0.24
		)

	static func wisp_material() -> StandardMaterial3D:
		return Meatball.GoreMass.shared_mat(
			"mace_kb_wisp",
			Color(GLOW_CORE.r, GLOW_CORE.g, GLOW_CORE.b, 0.42),
			0.0, 0.20,
			GLOW_COLOR, 1.35, 0.42
		)

	static func spawn_missile(stage: Node3D, actor: Node3D, run, director, corpse: Node3D,
			launch_dir: Vector3, launch_speed: float, weapon_damage: float,
			allow_chain: bool = false, chain_chance: float = 0.0, chain_depth: int = 0) -> Node3D:
		if not is_instance_valid(stage) or not is_instance_valid(corpse):
			return null
		var tree := stage.get_tree()
		if tree != null:
			var existing := tree.get_nodes_in_group(GROUP)
			if existing.size() >= MAX_ACTIVE_MISSILES:
				var oldest := existing[0]
				if is_instance_valid(oldest) and oldest.has_method("_finish"):
					oldest.call("_finish")
		# Claim ownership of the corpse from the floor so it isn't freed mid-flight.
		if is_instance_valid(director) and director.get("corpses") is Array:
			(director.corpses as Array).erase(corpse)
		var start_pos: Vector3 = corpse.global_position + Vector3.UP * 0.55
		var missile := RagdollMissile.new()
		missile.name = "MaceRagdollMissile_%d" % corpse.get_instance_id()
		missile.actor = actor
		missile.run = run
		missile.director = director
		missile.weapon_damage = maxf(8.0, weapon_damage)
		missile.source_slot = int(actor.get("slot")) if (is_instance_valid(actor) and actor.get("slot") != null) else 0
		missile.allow_chain = allow_chain
		missile.chain_chance = chain_chance
		missile.chain_depth = chain_depth
		stage.add_child(missile)
		missile.global_position = start_pos
		missile.bind_corpse(corpse, launch_dir, launch_speed)
		Sfx.play("swing_2h", start_pos)
		Sfx.play("bone_break", start_pos)
		ProcFx.blast_front(stage, start_pos, 1.45, GLOW_COLOR)
		return missile


## Launch a slain mob's ACTUAL corpse as a frictionless, slightly glowing ragdoll missile!
static func launch_corpse(stage: Node3D, actor: Node3D, run, director, corpse: Node3D,
		launch_dir: Vector3, launch_speed: float, weapon_damage: float,
		allow_chain: bool = false, chain_chance: float = 0.0, chain_depth: int = 0) -> Node3D:
	return MaceKnockbackHelper.spawn_missile(
		stage, actor, run, director, corpse, launch_dir, launch_speed,
		weapon_damage, allow_chain, chain_chance, chain_depth)


static func active_missiles(tree_node: Node) -> Array[Node3D]:
	var out: Array[Node3D] = []
	if not is_instance_valid(tree_node) or not tree_node.is_inside_tree():
		return out
	for n in tree_node.get_tree().get_nodes_in_group(GROUP):
		if is_instance_valid(n) and n is Node3D and not n.is_queued_for_deletion():
			out.append(n as Node3D)
	return out


static func clear_all(tree_node: Node) -> void:
	if not is_instance_valid(tree_node) or not tree_node.is_inside_tree():
		return
	for n in tree_node.get_tree().get_nodes_in_group(GROUP):
		if is_instance_valid(n) and n.has_method("force_clear"):
			n.call("force_clear")
		elif is_instance_valid(n):
			n.queue_free()
