extends Node3D
## Spectral Orbit (3D Electron-Shell Weapon Gyroscope).
##
## Activating Spectral Orbit awakens a 12s (+1s/rank) astral resonance around
## the caster and spawns an opening shell of 3 piercing spectral blades.
## Every weapon attack, spell cast, or arrow/multishot projectile loosed while
## active spawns a piercing spectral weapon onto a slightly tilted 3D orbital
## plane around your character — expanding outward like electron shells!
##
## Scaling:
## - Low attack speed: ~3-4 spinning blades orbiting you.
## - High attack speed + multishot: 80+ glowing weapons inside a full 3D
##   gyroscope shredding both grounded mobs AND flying/aerial enemies!

const Elements = preload("res://scripts/elements.gd")
const ProcFx = preload("res://scripts/roguelite/proc_fx.gd")
const Combat = preload("res://scripts/combat.gd")
const Sfx = preload("res://scripts/audio/sfx.gd")

const KEY := &"spectral_orbit_field"
const BASE_BUFF_DURATION := 12.0
const BUFF_DURATION_PER_LEVEL := 1.0
const BASE_BLADE_LIFE := 5.0
const BLADE_LIFE_PER_LEVEL := 0.25
const MAX_BLADES := 120
const STARTER_BURST := 3
const INNER_RADIUS := 1.45
const OUTER_RADIUS := 5.85
const SHELL_BANDS := 5
const BLADE_HIT_RADIUS := 0.95
const TARGET_HIT_COOLDOWN := 0.24
const GOLDEN_ANGLE := 2.39996323
const CYAN_CORE := Color("62f2ff")
const VIOLET_MID := Color("b67bff")
const GOLD_OUTER := Color("ffd966")

static var _blade_mesh: ArrayMesh
static var _blade_mat: StandardMaterial3D

var actor: Node3D
var run = null
var director = null
var buff_left := 0.0
var skill_level := 1
var total_spawned := 0
var total_hits := 0
var ground_hits := 0
var aerial_hits := 0

# Packed per-blade parallel state for high-speed 80..120+ blade simulation
var _blades: Array[Dictionary] = []
var _spawn_seq := 0
var _multimesh_inst: MultiMeshInstance3D
var _mm: MultiMesh
var _gyro_a: MeshInstance3D
var _gyro_b: MeshInstance3D
var _clock := 0.0
var _sfx_cd := 0.0
var _hit_cds: Dictionary = {} # "blade_uid:mob_id" -> remaining cooldown
var _shape_query := PhysicsShapeQueryParameters3D.new()
var _sphere := SphereShape3D.new()


static func _shared_blade_mesh() -> ArrayMesh:
	if _blade_mesh != null:
		return _blade_mesh
	var mesh := ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Sleek double-edged spectral glaive/sword blade centered at origin along -Z/+Z
	var add_tri := func(a: Vector3, b: Vector3, c: Vector3) -> void:
		var n := (b - a).cross(c - a).normalized()
		st.set_normal(n)
		st.add_vertex(a)
		st.set_normal(n)
		st.add_vertex(b)
		st.set_normal(n)
		st.add_vertex(c)
	var tip := Vector3(0.0, 0.0, -0.72)
	var butt := Vector3(0.0, 0.0, 0.44)
	var l_mid := Vector3(-0.11, 0.0, -0.10)
	var r_mid := Vector3(0.11, 0.0, -0.10)
	var top_ridge := Vector3(0.0, 0.042, -0.10)
	var bot_ridge := Vector3(0.0, -0.042, -0.10)
	var g_l := Vector3(-0.22, 0.0, 0.24)
	var g_r := Vector3(0.22, 0.0, 0.24)
	var g_f := Vector3(0.0, 0.025, 0.16)
	var g_b := Vector3(0.0, 0.025, 0.30)
	# Blade diamond faces (front)
	add_tri.call(tip, l_mid, top_ridge)
	add_tri.call(tip, top_ridge, r_mid)
	add_tri.call(tip, bot_ridge, l_mid)
	add_tri.call(tip, r_mid, bot_ridge)
	# Blade diamond faces (rear to hilt)
	add_tri.call(l_mid, butt, top_ridge)
	add_tri.call(top_ridge, butt, r_mid)
	add_tri.call(bot_ridge, butt, l_mid)
	add_tri.call(r_mid, butt, bot_ridge)
	# Crossguard wings
	add_tri.call(g_l, g_b, g_f)
	add_tri.call(g_f, g_b, g_r)
	add_tri.call(g_l, g_f, g_b)
	add_tri.call(g_r, g_b, g_f)
	st.commit(mesh)
	_blade_mesh = mesh
	return _blade_mesh


static func _shared_blade_mat() -> StandardMaterial3D:
	if _blade_mat != null:
		return _blade_mat
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(1.0, 1.0, 1.0, 0.90)
	mat.emission_enabled = true
	mat.emission = Color("80e8ff")
	mat.emission_energy_multiplier = 2.6
	mat.roughness = 0.18
	mat.metallic = 0.5
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_blade_mat = mat
	return _blade_mat


static func ensure_field(actor_node: Node3D, run_ref = null, director_ref = null) -> Node3D:
	if not is_instance_valid(actor_node):
		return null
	if actor_node.has_meta(KEY):
		var existing = actor_node.get_meta(KEY)
		if is_instance_valid(existing):
			existing.run = run_ref
			existing.director = director_ref
			return existing as Node3D
	var field = new()
	field.actor = actor_node
	field.run = run_ref
	field.director = director_ref
	field.name = "SpectralOrbitField"
	actor_node.set_meta(KEY, field)
	actor_node.add_child(field)
	return field


static func active_field(actor_node: Node3D) -> Node3D:
	if not is_instance_valid(actor_node) or not actor_node.has_meta(KEY):
		return null
	var existing = actor_node.get_meta(KEY)
	return existing as Node3D if is_instance_valid(existing) else null


static func activate(actor_node: Node3D, rank: int = 1, run_ref = null, director_ref = null) -> Node3D:
	var field := ensure_field(actor_node, run_ref, director_ref)
	if field == null:
		return null
	var lv := maxi(1, rank)
	field.skill_level = lv
	field.buff_left = maxf(field.buff_left, BASE_BUFF_DURATION + BUFF_DURATION_PER_LEVEL * float(lv - 1))
	field.spawn_blades(STARTER_BURST)
	Sfx.play("ember_fold", actor_node.global_position + Vector3.UP)
	return field


static func clear(actor_node: Node3D) -> void:
	var field := active_field(actor_node)
	if field != null:
		actor_node.remove_meta(KEY)
		field.queue_free()


func _ready() -> void:
	_sphere.radius = OUTER_RADIUS + 2.5
	_shape_query.shape = _sphere
	_shape_query.collision_mask = 2

	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	_mm.mesh = _shared_blade_mesh()
	_mm.instance_count = MAX_BLADES
	_mm.visible_instance_count = 0

	_multimesh_inst = MultiMeshInstance3D.new()
	_multimesh_inst.name = "OrbitalWeapons"
	_multimesh_inst.multimesh = _mm
	_multimesh_inst.material_override = _shared_blade_mat()
	_multimesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_multimesh_inst.extra_cull_margin = 10.0
	add_child(_multimesh_inst)

	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 1.65
	ring_mesh.outer_radius = 1.71
	ring_mesh.rings = 32
	ring_mesh.ring_segments = 6
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(CYAN_CORE.r, CYAN_CORE.g, CYAN_CORE.b, 0.34)
	ring_mat.emission_enabled = true
	ring_mat.emission = CYAN_CORE
	ring_mat.emission_energy_multiplier = 2.0
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	_gyro_a = MeshInstance3D.new()
	_gyro_a.mesh = ring_mesh
	_gyro_a.material_override = ring_mat
	_gyro_a.position = Vector3.UP * 1.1
	_gyro_a.visible = false
	add_child(_gyro_a)

	_gyro_b = MeshInstance3D.new()
	_gyro_b.mesh = ring_mesh
	_gyro_b.material_override = ring_mat
	_gyro_b.position = Vector3.UP * 1.1
	_gyro_b.rotation = Vector3(0.55, 0.0, -0.42)
	_gyro_b.visible = false
	add_child(_gyro_b)


func is_buff_active() -> bool:
	return buff_left > 0.0001


func blade_count() -> int:
	return _blades.size()


func spawn_blades(count: int = 1) -> int:
	var n := maxi(1, count)
	var life := BASE_BLADE_LIFE + BLADE_LIFE_PER_LEVEL * float(maxi(0, skill_level - 1))
	var radius_mult := 1.0 + (maxf(0.0, float(run.engine.stat("ability_radius"))) if (is_instance_valid(run) and run.engine != null) else 0.0)
	for i in n:
		_spawn_seq += 1
		if _blades.size() >= MAX_BLADES:
			_blades.pop_front()
		var shell := _spawn_seq % SHELL_BANDS
		var shell_frac := float(shell) / float(maxi(1, SHELL_BANDS - 1))
		# Each blade gets a distinct tilted 3D orbital plane (15°..68°) forming a full 3D gyroscope!
		var plane_az := fposmod(float(_spawn_seq) * GOLDEN_ANGLE, TAU)
		var tilt_sign := 1.0 if (_spawn_seq % 2 == 0) else -1.0
		var tilt_rad := tilt_sign * lerpf(0.26, 1.18, shell_frac)
		var plane_basis := Basis(Vector3.UP, plane_az) * Basis(Vector3.RIGHT, tilt_rad)
		var start_r := (INNER_RADIUS + 0.25 * float(shell)) * radius_mult
		var end_r := (OUTER_RADIUS + 0.35 * float(shell)) * radius_mult
		var ang_speed := (6.2 - 0.55 * float(shell)) * (1.0 if (_spawn_seq % 3 != 0) else -1.0)
		_blades.append({
			"uid": _spawn_seq,
			"age": 0.0,
			"life": life,
			"shell": shell,
			"angle": fposmod(float(_spawn_seq) * 1.17 + float(i) * (TAU / float(n)), TAU),
			"ang_speed": ang_speed,
			"start_r": start_r,
			"end_r": end_r,
			"plane": plane_basis,
			"spin": float(_spawn_seq) * 0.7,
		})
		total_spawned += 1
	return _blades.size()


func _blade_damage() -> float:
	var base_wep := 12.0
	if is_instance_valid(run) and run.has_method("weapon_base_damage") and float(run.weapon_base_damage("right")) > 0.0:
		base_wep = float(run.weapon_base_damage("right"))
	elif is_instance_valid(actor) and is_instance_valid(actor.get("rig")):
		base_wep = maxf(10.0, Combat.throw_damage(actor.rig) / Combat.THROW_DAMAGE)
	var mult := 1.0
	if is_instance_valid(run) and run.engine != null:
		var eff_local_pct: float = float(run.local_phys_pct())
		base_wep = (base_wep + float(run.local_phys_flat())) * (1.0 + eff_local_pct * 0.50)
		var raw: float = float(run.engine.stat("damage_mult")) + maxf(
			float(run.engine.stat("melee_damage_mult")),
			maxf(float(run.engine.stat("spell_damage_mult")), float(run.engine.stat("arrow_damage_mult"))))
		mult = maxf(0.5, 1.0 + raw * 0.55)
	return base_wep * (0.22 + 0.03 * float(maxi(0, skill_level - 1))) * mult


func step(dt: float) -> void:
	_clock += dt
	if buff_left > 0.0:
		buff_left = maxf(0.0, buff_left - dt)
	if _sfx_cd > 0.0:
		_sfx_cd = maxf(0.0, _sfx_cd - dt)
	# Decay per-(blade, mob) pierce hit cooldowns
	if not _hit_cds.is_empty():
		var expired: Array = []
		for k in _hit_cds:
			var rem := float(_hit_cds[k]) - dt
			if rem <= 0.0001:
				expired.append(k)
			else:
				_hit_cds[k] = rem
		for k in expired:
			_hit_cds.erase(k)

	if not is_instance_valid(actor) or actor.get("alive") == false or actor.get("downed") == true:
		_blades.clear()
		buff_left = 0.0
		_sync_visuals(dt)
		return

	# Advance every orbital blade outward along its expanding electron shell
	var keep: Array[Dictionary] = []
	for b: Dictionary in _blades:
		var next_age := float(b.age) + dt
		if next_age < float(b.life):
			b["age"] = next_age
			b["angle"] = float(b.angle) + float(b.ang_speed) * dt
			b["spin"] = float(b.spin) + dt * 11.0
			keep.append(b)
	_blades = keep

	if _blades.is_empty():
		return
	if is_instance_valid(director) and director.is_client():
		return
	if not actor.get("authoritative"):
		return
	_resolve_hits()


func _blade_local_pos(b: Dictionary) -> Vector3:
	var t := clampf(float(b.age) / maxf(0.01, float(b.life)), 0.0, 1.0)
	# Quantized-smooth electron shell expansion outward from inner orbit to outer shell
	var r := lerpf(float(b.start_r), float(b.end_r), ease(t, 0.72))
	var ang := float(b.angle)
	var orbit_pt := Vector3(cos(ang) * r, 0.0, sin(ang) * r)
	var plane: Basis = b.plane
	return Vector3(0.0, 1.15, 0.0) + plane * orbit_pt


func _sync_visuals(dt: float) -> void:
	var n := _blades.size()
	if _mm != null:
		_mm.visible_instance_count = mini(n, MAX_BLADES)
		for i in _mm.visible_instance_count:
			var b: Dictionary = _blades[i]
			var t := clampf(float(b.age) / maxf(0.01, float(b.life)), 0.0, 1.0)
			var pos := _blade_local_pos(b)
			var ang := float(b.angle)
			var tangent_local := Vector3(-sin(ang), 0.0, cos(ang)) * signf(float(b.ang_speed))
			var plane: Basis = b.plane
			var tangent := (plane * tangent_local).normalized()
			var up_ref := Vector3.UP if absf(tangent.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
			var basis := Basis.looking_at(tangent, up_ref) * Basis(Vector3.FORWARD, float(b.spin))
			var sz := lerpf(0.85, 1.35, t) * (1.0 - maxf(0.0, (t - 0.85) / 0.15))
			_mm.set_instance_transform(i, Transform3D(basis.scaled(Vector3.ONE * maxf(0.05, sz)), pos))
			var col := CYAN_CORE.lerp(VIOLET_MID, minf(1.0, t * 2.0)) if t < 0.5 else VIOLET_MID.lerp(GOLD_OUTER, (t - 0.5) * 2.0)
			_mm.set_instance_color(i, col)
	var show_gyro := n > 0 or buff_left > 0.0
	if is_instance_valid(_gyro_a):
		_gyro_a.visible = show_gyro
		if show_gyro:
			_gyro_a.rotation.y += dt * (2.6 + 0.04 * float(n))
			_gyro_a.rotation.x = sin(_clock * 1.9) * 0.45
			var s := clampf(1.0 + float(n) * 0.018, 1.0, 2.4)
			_gyro_a.scale = Vector3.ONE * s
	if is_instance_valid(_gyro_b):
		_gyro_b.visible = show_gyro
		if show_gyro:
			_gyro_b.rotation.z -= dt * (3.1 + 0.05 * float(n))
			_gyro_b.rotation.y += dt * 1.7
			var s2 := clampf(1.15 + float(n) * 0.022, 1.15, 2.8)
			_gyro_b.scale = Vector3.ONE * s2


func _resolve_hits() -> void:
	var candidates: Array = []
	if is_instance_valid(director) and director.has_method("live_mobs"):
		candidates = director.live_mobs()
	elif is_inside_tree():
		var space := get_world_3d().direct_space_state
		if space != null:
			_shape_query.transform = Transform3D(Basis.IDENTITY, actor.global_position + Vector3.UP * 1.5)
			for entry in space.intersect_shape(_shape_query, 128):
				var col = entry.get("collider")
				if col != null and not candidates.has(col):
					candidates.append(col)
	if candidates.is_empty():
		return

	var base_origin := actor.global_position
	var dmg_base := _blade_damage()
	var src_slot := int(actor.get("slot")) if actor.get("slot") != null else 0
	var max_reach_sq := (OUTER_RADIUS * 2.0 + 3.5) * (OUTER_RADIUS * 2.0 + 3.5)
	var hit_r_sq := BLADE_HIT_RADIUS * BLADE_HIT_RADIUS

	# Pre-filter live mobs within outer orbital envelope (includes BOTH ground mobs & flying/aerial mobs!)
	var nearby: Array[Dictionary] = []
	var origin_center := base_origin + Vector3.UP * 1.15
	for mob in candidates:
		if not is_instance_valid(mob) or not (mob is Node3D) or mob == actor:
			continue
		if mob.get("alive") != true or mob.get("replica") == true or not mob.has_method("take_damage"):
			continue
		var m_pos: Vector3 = mob.get_aim_position() if mob.has_method("get_aim_position") else (mob as Node3D).global_position + Vector3.UP * 0.9
		var dist_sq := m_pos.distance_squared_to(origin_center)
		if dist_sq > max_reach_sq:
			continue
		var is_aerial := (m_pos.y - base_origin.y) >= 2.0
		nearby.append({"mob": mob, "id": mob.get_instance_id(), "pos": m_pos, "r": sqrt(dist_sq), "aerial": is_aerial})
	if nearby.is_empty():
		return

	var shell_pad := BLADE_HIT_RADIUS + 1.15
	for b: Dictionary in _blades:
		var t := clampf(float(b.age) / maxf(0.01, float(b.life)), 0.0, 1.0)
		var b_r := lerpf(float(b.start_r), float(b.end_r), ease(t, 0.72))
		var b_world := base_origin + _blade_local_pos(b)
		var b_uid_hi := int(b.uid) << 32
		for entry: Dictionary in nearby:
			if absf(float(entry.r) - b_r) > shell_pad:
				continue
			var mob = entry.mob
			if not is_instance_valid(mob) or mob.get("alive") != true:
				continue
			var m_pos: Vector3 = entry.pos
			if b_world.distance_squared_to(m_pos) > hit_r_sq:
				continue
			var cd_key := b_uid_hi | (int(entry.id) & 0xffffffff)
			if _hit_cds.has(cd_key):
				continue
			_hit_cds[cd_key] = TARGET_HIT_COOLDOWN
			if mob.has_method("note_attacker"):
				mob.note_attacker(actor)
			var before: float = float(mob.get("health"))
			var dmg := dmg_base * Elements.multiplier(mob, Elements.PHYSICAL, actor)
			mob.take_damage(dmg, src_slot, false)
			total_hits += 1
			if bool(entry.aerial):
				aerial_hits += 1
			else:
				ground_hits += 1
			if is_instance_valid(mob):
				var paid := clampf(before - float(mob.get("health")), 0.0, before)
				if paid > 0.0 and is_instance_valid(run) and run.has_method("skill_hit"):
					run.skill_hit(mob, paid, Elements.PHYSICAL, false, false)
			if _sfx_cd <= 0.0:
				_sfx_cd = 0.09
				Sfx.play("hit_dagger", b_world)


func _process(delta: float) -> void:
	if is_instance_valid(actor):
		_sync_visuals(delta)


func _physics_process(delta: float) -> void:
	step(delta)
