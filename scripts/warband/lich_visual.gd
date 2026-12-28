extends Node3D
## Presentation node for The Lich. Wraps the 65-bone WatcherRig with LichMesh,
## equips the two-handed Bone Staff socket while replacing its art with the
## ornate Soul Crook, orbits three gilt-bone shards behind the shoulders, and
## implements DevilMob's _visual contract including Phase 2 glow escalation and
## ragdoll collapse.

const DevilVisual = preload("res://scripts/devil_mob_visual.gd")
const WatcherRig = preload("res://scripts/warband/watcher_fitted_rig.gd")
const LichMesh = preload("res://scripts/warband/lich_mesh.gd")
const CorpsePhysics = preload("res://scripts/corpse_physics.gd")
const MobLod = preload("res://scripts/mob_lod.gd")
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const Perf = preload("res://scripts/perf_probe.gd")

const FIT_SCALE := 1.18
const CHEST_HEIGHT := 1.48
const FRONT_RANGE := 5.0
const FLINCH_SECONDS := 0.30
const SWINGS := DevilVisual.SWINGS
const BLADE_IMPACT_SHARE := DevilVisual.BLADE_IMPACT_SHARE
const STRIKE_DAMAGE_SHARE := DevilVisual.STRIKE_DAMAGE_SHARE
const SWING_STATES := ["WINDUP", "STRIKE", "RECOVER"]


class LichRig extends WatcherRig:
	var soul_mat: StandardMaterial3D
	var scepter_node: Node3D
	var scepter_gem: MeshInstance3D
	var scepter_light: OmniLight3D

	func _attach_body_skin() -> void:
		if is_instance_valid(_skin_root):
			_skin_root.queue_free()
		_skin_meshes.clear()
		if skeleton != null:
			var built := LichMesh.attach(skeleton)
			var body_mesh: MeshInstance3D = built.mesh
			soul_mat = built.soul
			_skin_root = body_mesh
			_skin_meshes.append(body_mesh)
		_hide_ranger_body()
		_apply_armor_visibility()

	func attach_crook() -> void:
		if active_staff == null or not is_instance_valid(active_staff) or soul_mat == null:
			return
		if is_instance_valid(scepter_node):
			return
		var orig := active_staff.get_node_or_null("Model") as Node3D
		if orig != null:
			orig.visible = false
		var crook := LichMesh.build_scepter(soul_mat)
		scepter_node = crook.root
		scepter_gem = crook.gem
		scepter_light = crook.light
		active_staff.add_child(scepter_node)


var mob_id := "the_lich"
var profile: Dictionary = {}
var rig: LichRig
var silhouette := 1.0
var phase := 1

var _attack := ""
var _state := ""
var _dead := false
var _blocking := false
var _crouched := false
var _band := -1
var _near := true
var _parked := false
var _mob
var _halo: Node3D
var _shards: Array[MeshInstance3D] = []
var _orbit_time := 0.0


func _ready() -> void:
	name = "LichVisual"
	var actor := get_parent().get_parent()
	if actor is CharacterBody3D and "replica" in actor:
		_mob = actor
	rig = LichRig.new()
	rig.name = "LichRig"
	rig.heading_locked = true
	rig.sparse_props = true
	rig.view_paced = true
	rig.body_skin = {"path": "procedural:the_lich", "node": "LichBodyMesh", "height": _height()}
	add_child(rig)
	rig.fit_contacts("hollow_warden")
	# Archer shows active_staff only when weapon == "sword" and staff_active.
	# The sword mesh stays hidden while the ornate Lich Soul Crook renders on the socket.
	rig.set_weapon("sword")
	rig.set_staff(1, true)
	rig.attach_crook()
	_build_halo()
	set_phase(phase)


func _build_halo() -> void:
	if rig == null or rig.soul_mat == null:
		return
	_halo = Node3D.new()
	_halo.name = "LichHalo"
	add_child(_halo)
	_shards.clear()
	for i in 3:
		var shard := LichMesh.build_halo_shard(rig.soul_mat)
		_halo.add_child(shard)
		_shards.append(shard)
	_update_halo(0.0)


func _process(delta: float) -> void:
	if _dead or _parked:
		return
	var speed := 1.45 if phase == 2 else 0.72
	_orbit_time += delta * speed
	_update_halo(delta)
	if is_instance_valid(rig) and is_instance_valid(rig.scepter_gem):
		rig.scepter_gem.rotation.y += delta * (3.2 if phase == 2 else 1.5)
		rig.scepter_gem.position.y = sin(_orbit_time * 2.1) * 0.018
	if is_instance_valid(rig) and is_instance_valid(rig.scepter_light):
		var pulse := 0.88 + 0.16 * sin(_orbit_time * 2.8)
		rig.scepter_light.light_energy = (2.7 if phase == 2 else 1.65) * pulse


func _update_halo(_delta: float) -> void:
	if not is_instance_valid(_halo):
		return
	var scale_h := _height()
	_halo.position = Vector3(0.0, 1.72 * scale_h, 0.34 * scale_h)
	var radius := 0.52 * scale_h
	for i in _shards.size():
		var spread := float(i - 1) * 0.92 + sin(_orbit_time * 0.85) * 0.14
		var bob := sin(_orbit_time * 1.8 + float(i) * 1.9) * 0.06 * scale_h
		var shard := _shards[i]
		shard.position = Vector3(sin(spread) * radius, cos(spread) * 0.26 * scale_h + bob, 0.06 * scale_h * cos(spread))
		shard.rotation = Vector3(0.08, _orbit_time * 0.9 + float(i) * 0.7, -spread * 0.32)
		shard.scale = Vector3.ONE * (scale_h * (1.12 if phase == 2 else 0.92))


func set_phase(next_phase: int) -> void:
	phase = maxi(1, next_phase)
	if not is_instance_valid(rig) or rig.soul_mat == null:
		return
	var p2 := phase >= 2
	var col := LichMesh.SOUL_PHASE2 if p2 else LichMesh.SOUL_PHASE1
	var emit := LichMesh.SOUL_EMIT_PHASE2 if p2 else LichMesh.SOUL_EMIT_PHASE1
	rig.soul_mat.albedo_color = col
	rig.soul_mat.emission = emit
	rig.soul_mat.emission_energy_multiplier = 4.2 if p2 else 2.8
	if is_instance_valid(rig.scepter_light):
		rig.scepter_light.light_color = col
		rig.scepter_light.light_energy = 2.7 if p2 else 1.65
		rig.scepter_light.omni_range = 8.5 if p2 else 6.5


func set_rank_size(size: float) -> void:
	set_silhouette(size)


func set_silhouette(scale_val: float) -> void:
	silhouette = clampf(scale_val, 0.50, 2.20)
	if is_instance_valid(rig):
		rig.set_body_height(FIT_SCALE * silhouette)


func body_scale() -> float:
	return rig.body_scale() if is_instance_valid(rig) else FIT_SCALE * silhouette


func drawn_height() -> float:
	return _height()


func configure_gait(actor_seed: int, speed_scale: float = 1.0) -> void:
	if not is_instance_valid(rig):
		return
	var walk := float(profile.get("walk_speed", 1.75)) * speed_scale
	var run := float(profile.get("run_speed", 3.25)) * speed_scale
	rig.configure_gait(walk, run, lerpf(walk, run, 0.45), actor_seed)


func contact_length() -> float:
	return rig.contact_length(true) if is_instance_valid(rig) else 2.2 * _height()


func set_support_normal(normal: Vector3) -> void:
	if is_instance_valid(rig):
		rig.set_support_normal(normal)


func set_motion(velocity: Vector3, grounded: bool) -> void:
	if not is_instance_valid(rig):
		return
	rig.aim_at(_forward_point(), not rig.view_paced)
	rig.read_playout = _mob != null and _mob.replica
	rig.set_locomotion(velocity, grounded)


func set_combat(state: String, time: float) -> void:
	var previous := _state
	_state = state
	if not is_instance_valid(rig) or _dead:
		return
	if state == "DEAD":
		die()
		return
	rig.sample_invocation(state, time, profile)
	if state in SWING_STATES:
		rig.sample_mob_melee(str(SWINGS.get(_attack, "diagonal_right")), state, time,
			_windup(), float(profile.get("strike", 0.22)), float(profile.get("recover", 0.68)))
	elif state == "STAGGER" and previous != state:
		rig.abort_melee("right")
		rig.set_hit_react(FLINCH_SECONDS)
	elif previous in SWING_STATES:
		if rig.has_melee("right"):
			rig.abort_melee("right")


func set_poise(blocking: bool, crouched: bool) -> void:
	if blocking == _blocking and crouched == _crouched:
		return
	_blocking = blocking
	_crouched = crouched
	if is_instance_valid(rig):
		rig.set_blocking(blocking, -global_basis.z)
		rig.set_crouch(0.5 if crouched and not blocking else 0.0)


func set_attack(attack_name: String) -> void:
	_attack = attack_name


func set_distance(distance: float) -> void:
	var band := MobLod.band(distance)
	var near := distance <= MobLod.POSE_NEAR
	if band == _band and near == _near:
		return
	_band = band
	_near = near
	_apply_clock()


func set_parked(parked: bool) -> void:
	if parked == _parked:
		return
	_parked = parked
	_apply_clock()


func _apply_clock() -> void:
	if not is_instance_valid(rig) or _dead:
		return
	rig.set_gait_clock(not _parked and _band < 2)
	rig.set_pose_stride(1 if _near else 2 if _band <= 0 else MobLod.MID_FRAMES)
	rig.set_shadow_casting(not _parked and _band <= 0)


func die(direction: Vector3 = Vector3.ZERO) -> void:
	if _dead:
		return
	_dead = true
	_state = "DEAD"
	_blocking = false
	_crouched = false
	if is_instance_valid(_halo):
		if is_inside_tree():
			Fx.impact(get_parent(), _halo.global_position, LichMesh.SOUL_PHASE2, 1.3 * _height())
		_halo.hide()
		_halo.queue_free()
		_halo = null
	if is_instance_valid(rig):
		if is_instance_valid(rig.scepter_light):
			rig.scepter_light.light_energy = 0.0
		if rig.soul_mat != null:
			rig.soul_mat.emission_energy_multiplier = 0.35
		rig.enter_corpse_pose()
		Perf.begin("corpse.limp")
		CorpsePhysics.start_limp(rig, direction)
		Perf.end()


func is_dead() -> bool:
	return _dead


func cast_origin() -> Vector3:
	if not is_instance_valid(rig):
		return global_position + Vector3.UP * (1.6 * _height())
	rig._update_pose(0.0)
	if is_instance_valid(rig.scepter_gem):
		return rig.scepter_gem.global_position
	return rig.bow_hand.global_position


func refresh_strike_pose() -> void:
	if is_instance_valid(rig):
		rig._update_pose(0.0)


func head_hitbox_center() -> Vector3:
	if is_instance_valid(rig):
		return rig.head_hitbox_center()
	return global_position + Vector3.UP * (1.82 * _height())


func head_hit_profile() -> Vector2:
	if is_instance_valid(rig):
		return rig.head_hit_profile()
	return Vector2(0.34, 0.16) * _height()


func rank_chest_position() -> Vector3:
	if is_instance_valid(rig) and rig._chest != null:
		return rig._chest.global_position
	return global_position + Vector3.UP * (CHEST_HEIGHT * _height())


func blood_anchor() -> Node3D:
	var root: Node3D = rig.skin_root() if is_instance_valid(rig) else null
	return root if root != null else self


func strike_hand_position() -> Vector3:
	if is_instance_valid(rig) and is_instance_valid(rig.scepter_gem):
		return rig.scepter_gem.global_position
	if is_instance_valid(rig):
		return rig.get_blade_tip("right")
	return global_position + Vector3.UP * _height()


func _windup() -> float:
	return maxf(0.0, float(profile.get("effective_windup", profile.get("windup", 0.68))))


func _height() -> float:
	return rig.body_scale() if is_instance_valid(rig) else FIT_SCALE * silhouette


func _forward_point() -> Vector3:
	var forward := -global_basis.z
	var chest := global_position + Vector3.UP * (CHEST_HEIGHT * _height())
	return chest + forward * FRONT_RANGE + Vector3.UP * FRONT_RANGE * tan(float(profile.get("pose_pitch", 0.0)))
