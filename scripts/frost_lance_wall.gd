extends RefCounted
## Frostbound combat effects, projectiles, destructible Ice-Lance barricades,
## Shard-Hound shatter spike rings, and Glacier-Ram frost-lane telegraphs.
## Host authorities resolve damage and Cold stacks; co-op guests call mirror()
## for pure presentation replicas with zero damage authority.

const Elements := preload("res://scripts/elements.gd")
const Fx := preload("res://scripts/vfx/mesh_vfx.gd")
const Stock := preload("res://scripts/vfx/mesh_vfx_materials.gd")
const Sfx := preload("res://scripts/audio/sfx.gd")
const Fire := preload("res://scripts/warband/demon_fire.gd")
const Blast := preload("res://scripts/roguelite/blood_spawn_blast.gd")
const PaleGorge := preload("res://scripts/roguelite/pale_gorge.gd")

const WAKE := "glacier_wake"
const SHATTER := "shard_shatter"
const LANCE := "frost_lance"
const WHIP := "rime_whip"
const QUAKE := "glacier_quake"
const AVALANCHE := "glacier_avalanche"
const IDS: Array[String] = [WAKE, SHATTER, LANCE, WHIP, QUAKE, AVALANCHE]

const ICE_CORE := Color("8be6ff")
const ICE_BRIGHT := Color("e6fbff")
const ICE_DEEP := Color("1c65a6")
const SCRATCH_TEX := "res://assets/world/pale_gorge/ice_scratches.png"

const SHARD_SPIKE_COUNT := 10
const SHARD_BURST_DELAY := 0.15
const SHARD_LINGER_TICK := 0.55

const WALL_WIDTH := 3.8
const WALL_HEIGHT := 2.5
const WALL_THICKNESS := 0.65
const DEFAULT_WALL_HP := 36.0
const DEFAULT_WALL_LIFE := 8.0

static var _wake_shader: Shader
static var _spike_mesh: ArrayMesh
static var _lance_mesh: ArrayMesh
static var _shard_chunk_mesh: ArrayMesh
static var _crystal_mat: StandardMaterial3D


## Resolve the live ticked Elements tracker for a target or caster and apply
## `stacks` of Elements.ICE cleanly. Host-only: replicas and clients no-op.
static func apply_cold(target: Node, stacks: int, source_id: int,
		caster: Node = null, seconds: float = Elements.LIFE) -> void:
	if stacks <= 0 or not is_instance_valid(target) or target.is_queued_for_deletion():
		return
	if target.get("alive") != true or target.get("replica") == true:
		return
	if target.get("authoritative") == false:
		return
	var tracker := _find_elements(target, caster)
	if tracker == null:
		return
	for _i in stacks:
		tracker.apply(target, Elements.ICE, 1.0, source_id, null, 0.0, seconds)


static func _find_elements(target: Node, caster: Node) -> Elements:
	if is_instance_valid(caster):
		var direct: Variant = caster.get("elements")
		if direct is Elements:
			return direct as Elements
		var c_run: Variant = caster.call("bonus_run") if caster.has_method("bonus_run") else caster.get("roguelite")
		if is_instance_valid(c_run):
			var c_dir: Variant = c_run.get("director")
			if is_instance_valid(c_dir) and c_dir.get("elements") is Elements:
				return c_dir.get("elements") as Elements
		var c_prac: Variant = caster.get("practice_elements")
		if c_prac is Elements:
			return c_prac as Elements
	if is_instance_valid(target):
		var t_run: Variant = target.call("bonus_run") if target.has_method("bonus_run") else target.get("roguelite")
		if is_instance_valid(t_run):
			var t_dir: Variant = t_run.get("director")
			if is_instance_valid(t_dir) and t_dir.get("elements") is Elements:
				return t_dir.get("elements") as Elements
		var t_prac: Variant = target.get("practice_elements")
		if t_prac is Elements:
			return t_prac as Elements
		if target.is_inside_tree():
			var scene := target.get_tree().current_scene
			if is_instance_valid(scene):
				var rog: Variant = scene.get("roguelite")
				if is_instance_valid(rog) and bool(rog.get("run_active")) and rog.get("elements") is Elements:
					return rog.get("elements") as Elements
				var abil: Variant = scene.get("abilities")
				if is_instance_valid(abil) and abil.get("practice_elements") is Elements:
					return abil.get("practice_elements") as Elements
				if is_instance_valid(rog) and rog.get("elements") is Elements:
					return rog.get("elements") as Elements
	return null


static func _looking_basis(forward: Vector3) -> Basis:
	var dir := forward.normalized() if not forward.is_zero_approx() else Vector3.FORWARD
	var up := Vector3.RIGHT if absf(dir.y) > 0.98 else Vector3.UP
	return Basis.looking_at(dir, up)


static func _ensure_wake_shader() -> Shader:
	if _wake_shader != null:
		return _wake_shader
	var s := Shader.new()
	s.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform sampler2D flux : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float length_m = 0.0;
uniform float progress : hint_range(0.0, 1.0) = 0.0;
varying float along;

void vertex() {
	along = length_m * 0.5 - VERTEX.z;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	bool lane = length_m > 0.0;
	float d = lane ? abs(p.x) : length(p);
	vec2 st = lane ? vec2(p.x, along * 0.48) : p;
	float flow = TIME * (lane ? 1.45 : 0.40);
	vec3 crystal = texture(flux, st * 0.55 - vec2(0.0, flow * 0.65)).rgb;
	vec3 shimmer = texture(flux, st * vec2(1.4, 0.72) + crystal.gb * 0.12 - vec2(flow * 0.12, flow)).rgb;
	float frost = dot(crystal, vec3(0.35, 0.42, 0.23)) + 0.52 * shimmer.b;
	float rim = smoothstep(0.80, 0.93, d);
	float edge = 1.0 - smoothstep(0.95, 1.0, d);
	vec3 ice = mix(vec3(0.08, 0.34, 0.64), vec3(0.42, 0.88, 1.0), smoothstep(0.32, 0.78, frost));
	ice += vec3(0.75, 0.96, 1.0) * smoothstep(0.76, 1.12, frost);
	float opacity = 0.88;
	if (lane) {
		float chevron = abs(fract((along + d * 0.92) / 2.6 - TIME * 2.2) - 0.5);
		float stripe = (1.0 - smoothstep(0.025, 0.085, chevron)) * (1.0 - smoothstep(0.52, 0.84, d));
		ice = ice * (0.55 + progress * 0.65) + vec3(0.95, 1.35, 1.65) * (stripe + rim);
		opacity = clamp(0.48 + progress * 0.32 + stripe * 0.9 + rim, 0.0, 1.0);
	} else {
		float fade = smoothstep(0.70, 1.0, progress);
		ice += vec3(0.72, 1.15, 1.45) * rim;
		ice *= 1.0 - fade * 0.55;
		opacity *= 1.0 - fade * 0.75;
	}
	ALBEDO = ice;
	ALPHA = opacity * edge;
}
"""
	_wake_shader = s
	return _wake_shader


## Sculpted 6-sided asymmetric tapered ice crystal spike (base at y = 0, tip at y = 1).
static func spike_mesh() -> ArrayMesh:
	if _spike_mesh != null:
		return _spike_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 6
	var base_r := 0.22
	var mid_r := 0.16
	var mid_y := 0.42
	var tip := Vector3(0.03, 1.0, -0.02)
	var base_ring: Array[Vector3] = []
	var mid_ring: Array[Vector3] = []
	for i in sides:
		var a := TAU * float(i) / float(sides)
		var jitter := 1.0 + 0.18 * sin(float(i) * 2.3 + 0.5)
		base_ring.append(Vector3(cos(a) * base_r * jitter, 0.0, sin(a) * base_r * jitter))
		mid_ring.append(Vector3(cos(a + 0.12) * mid_r * jitter, mid_y, sin(a + 0.12) * mid_r * jitter))
	for i in sides:
		var ni := (i + 1) % sides
		_add_flat_tri(st, base_ring[i], base_ring[ni], mid_ring[ni], Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 0.42))
		_add_flat_tri(st, base_ring[i], mid_ring[ni], mid_ring[i], Vector2(0.0, 0.0), Vector2(1.0, 0.42), Vector2(0.0, 0.42))
		_add_flat_tri(st, mid_ring[i], mid_ring[ni], tip, Vector2(0.0, 0.42), Vector2(1.0, 0.42), Vector2(0.5, 1.0))
	_spike_mesh = st.commit()
	return _spike_mesh


## Faceted ice-lance projectile mesh pointing along -Z (tail at +1.15, tip at -1.35).
static func lance_mesh() -> ArrayMesh:
	if _lance_mesh != null:
		return _lance_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 6
	var tip := Vector3(0.0, 0.0, -1.35)
	var tail := Vector3(0.0, 0.0, 1.15)
	var head_ring: Array[Vector3] = []
	var guard_ring: Array[Vector3] = []
	var shaft_ring: Array[Vector3] = []
	for i in sides:
		var a := TAU * float(i) / float(sides)
		var ca := cos(a)
		var sa := sin(a)
		var flare := 1.25 if (i % 2 == 0) else 0.85
		head_ring.append(Vector3(ca * 0.12 * flare, sa * 0.12 * flare, -0.45))
		guard_ring.append(Vector3(ca * 0.17 * flare, sa * 0.17 * flare, -0.18))
		shaft_ring.append(Vector3(ca * 0.065, sa * 0.065, 0.55))
	for i in sides:
		var ni := (i + 1) % sides
		_add_flat_tri(st, head_ring[i], head_ring[ni], tip, Vector2(0, 0.7), Vector2(1, 0.7), Vector2(0.5, 1))
		_add_flat_tri(st, guard_ring[i], guard_ring[ni], head_ring[ni], Vector2(0, 0.5), Vector2(1, 0.5), Vector2(1, 0.7))
		_add_flat_tri(st, guard_ring[i], head_ring[ni], head_ring[i], Vector2(0, 0.5), Vector2(1, 0.7), Vector2(0, 0.7))
		_add_flat_tri(st, shaft_ring[i], shaft_ring[ni], guard_ring[ni], Vector2(0, 0.2), Vector2(1, 0.2), Vector2(1, 0.5))
		_add_flat_tri(st, shaft_ring[i], guard_ring[ni], guard_ring[i], Vector2(0, 0.2), Vector2(1, 0.5), Vector2(0, 0.5))
		_add_flat_tri(st, tail, shaft_ring[ni], shaft_ring[i], Vector2(0.5, 0), Vector2(1, 0.2), Vector2(0, 0.2))
	_lance_mesh = st.commit()
	return _lance_mesh


## Faceted tumbling crystal debris chunk for shatter explosions.
static func shard_chunk_mesh() -> ArrayMesh:
	if _shard_chunk_mesh != null:
		return _shard_chunk_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := Vector3(0.02, 0.34, 0.0)
	var bot := Vector3(-0.02, -0.26, 0.0)
	var ring: Array[Vector3] = [
		Vector3(0.18, 0.04, 0.02),
		Vector3(0.04, -0.02, 0.16),
		Vector3(-0.15, 0.05, 0.08),
		Vector3(-0.12, -0.04, -0.14),
		Vector3(0.09, 0.02, -0.15),
	]
	for i in ring.size():
		var ni := (i + 1) % ring.size()
		_add_flat_tri(st, ring[i], ring[ni], top, Vector2(0, 0.5), Vector2(1, 0.5), Vector2(0.5, 1))
		_add_flat_tri(st, ring[ni], ring[i], bot, Vector2(1, 0.5), Vector2(0, 0.5), Vector2(0.5, 0))
	_shard_chunk_mesh = st.commit()
	return _shard_chunk_mesh


static func _add_flat_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3,
		uva: Vector2, uvb: Vector2, uvc: Vector2) -> void:
	var n := (b - a).cross(c - a)
	n = n.normalized() if not n.is_zero_approx() else Vector3.UP
	st.set_normal(n)
	st.set_uv(uva)
	st.add_vertex(a)
	st.set_normal(n)
	st.set_uv(uvb)
	st.add_vertex(b)
	st.set_normal(n)
	st.set_uv(uvc)
	st.add_vertex(c)


static func crystal_material(alpha := 0.84, emit_energy := 0.85) -> StandardMaterial3D:
	if _crystal_mat == null:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.68, 0.91, 1.0, 0.84)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.roughness = 0.14
		m.metallic = 0.12
		m.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
		m.rim_enabled = true
		m.rim = 0.85
		m.rim_tint = 0.35
		m.emission_enabled = true
		m.emission = Color("5fd8ff")
		m.emission_energy_multiplier = 0.85
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_crystal_mat = m
	var copy := _crystal_mat.duplicate() as StandardMaterial3D
	copy.albedo_color.a = alpha
	copy.emission_energy_multiplier = emit_energy
	return copy


## Lightweight tumbling ice-chunk burst node (pure visual, auto-frees cleanly
## in both rendered and headless builds).
class IceDebrisBurst extends Node3D:
	var _pieces: Array[MeshInstance3D] = []
	var _vels: Array[Vector3] = []
	var _spins: Array[Vector3] = []
	var _age := 0.0
	var _life := 1.05
	var _mat: StandardMaterial3D

	func setup(origin: Vector3, count: int, spread_radius: float, speed_min: float,
			speed_max: float, chunk_scale: float, bias_dir: Vector3, seed_val: int) -> void:
		global_position = origin
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_val
		var mesh := FrostLanceWall_chunk_mesh()
		_mat = FrostLanceWall_crystal_mat()
		for i in count:
			var angle := (TAU * float(i) / maxf(1.0, float(count))) + rng.randf_range(-0.25, 0.25)
			var dir := Vector3(cos(angle), rng.randf_range(0.35, 1.15), sin(angle)).normalized()
			if not bias_dir.is_zero_approx():
				dir = (dir + bias_dir.normalized() * 0.65).normalized()
			var piece := MeshInstance3D.new()
			piece.mesh = mesh
			piece.material_override = _mat
			piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			piece.position = Vector3(cos(angle) * rng.randf_range(0.05, spread_radius),
				rng.randf_range(0.15, 1.4), sin(angle) * rng.randf_range(0.05, spread_radius))
			piece.scale = Vector3.ONE * (chunk_scale * rng.randf_range(0.65, 1.45))
			piece.rotation = Vector3(rng.randf_range(0.0, TAU), rng.randf_range(0.0, TAU), rng.randf_range(0.0, TAU))
			add_child(piece)
			_pieces.append(piece)
			_vels.append(dir * rng.randf_range(speed_min, speed_max))
			_spins.append(Vector3(rng.randf_range(-7.5, 7.5), rng.randf_range(-7.5, 7.5), rng.randf_range(-7.5, 7.5)))

	func FrostLanceWall_chunk_mesh() -> ArrayMesh:
		return load("res://scripts/frost_lance_wall.gd").shard_chunk_mesh()

	func FrostLanceWall_crystal_mat() -> StandardMaterial3D:
		return load("res://scripts/frost_lance_wall.gd").crystal_material(0.88, 1.05)

	func _process(delta: float) -> void:
		_age += delta
		if _age >= _life:
			queue_free()
			return
		var fade := 1.0 - smoothstep(_life * 0.55, _life, _age)
		if _mat != null:
			_mat.albedo_color.a = 0.88 * fade
			_mat.emission_energy_multiplier = 1.05 * fade
		for i in _pieces.size():
			var p := _pieces[i]
			var v := _vels[i]
			v.y -= 16.5 * delta
			p.position += v * delta
			if p.position.y < 0.04:
				p.position.y = 0.04
				v.y = absf(v.y) * 0.28
				v.x *= 0.65
				v.z *= 0.65
			_vels[i] = v
			p.rotation += _spins[i] * delta


static func spawn_ice_debris(parent: Node3D, at: Vector3, count := 12,
		spread_radius := 0.75, speed_min := 4.0, speed_max := 9.5,
		chunk_scale := 0.75, bias_dir := Vector3.ZERO) -> Node3D:
	if not is_instance_valid(parent):
		return null
	var burst := IceDebrisBurst.new()
	burst.name = "IceDebrisBurst"
	burst.top_level = true
	parent.add_child(burst)
	var seed_val := int(absf(at.x) * 97.0 + absf(at.z) * 193.0) + count * 17
	burst.setup(at, count, spread_radius, speed_min, speed_max, chunk_scale, bias_dir, seed_val)
	return burst


static func spawn_frost_ring_wave(parent: Node3D, at: Vector3, max_radius: float,
		duration := 0.40) -> Node3D:
	if not is_instance_valid(parent):
		return null
	var root := Node3D.new()
	root.name = "FrostShockwave"
	root.top_level = true
	parent.add_child(root)
	root.global_position = at + Vector3.UP * 0.06
	var ink := Stock.material(ICE_CORE, Stock.RING)
	ink.set_shader_parameter(&"hot_color", ICE_BRIGHT)
	ink.set_shader_parameter(&"hot_hdr", 3.1)
	ink.set_shader_parameter(&"mid_hdr", 1.25)
	var ring := Stock.ring_node(root, ink, "IceWave")
	ring.scale = Vector3(0.25, 0.25, 0.25)
	var tw := root.create_tween().set_parallel(true)
	tw.tween_property(ring, "scale", Vector3(max_radius, 0.32, max_radius), duration).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(v: float) -> void: ink.set_shader_parameter(&"dissolve_progress", v), 0.0, 1.0, duration * 1.15).set_delay(duration * 0.25)
	tw.chain().tween_callback(root.queue_free)
	return root


## Shimmering icy frost-lane telegraph for Glacier-Ram's committed charge.
static func draw_mark(parent: Node3D, event: Dictionary, age := 0.0) -> Node3D:
	if not is_instance_valid(parent):
		return null
	var life := maxf(0.05, float(event.get("life", 0.85)))
	var radius := maxf(0.2, float(event.get("radius", 1.2)))
	var reach := maxf(0.0, float(event.get("length", 0.0)))
	var lane := reach > 0.0
	if not lane and age >= life:
		return null
	var axis: Vector3 = event.get("forward", Vector3.FORWARD)
	axis.y = 0.0
	axis = axis.normalized() if axis.length_squared() > 0.0001 else Vector3.FORWARD
	var at: Vector3 = event.get("at", Vector3.ZERO)
	var mark := MeshInstance3D.new()
	mark.name = "GlacierWake" if lane else "FrostPatch"
	mark.top_level = true
	var sheet := PlaneMesh.new()
	sheet.size = Vector2(radius * 2.0, reach if lane else radius * 2.0)
	mark.mesh = sheet
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ink := ShaderMaterial.new()
	ink.shader = _ensure_wake_shader()
	ink.set_shader_parameter(&"flux", load(SCRATCH_TEX))
	ink.set_shader_parameter(&"length_m", reach)
	mark.material_override = ink
	parent.add_child(mark)
	mark.global_transform = Transform3D(_looking_basis(axis), at + axis * (reach * 0.5) + Vector3.UP * 0.046)
	var t := mark.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	t.tween_method(func(v: float) -> void: ink.set_shader_parameter(&"progress", v), 0.0, 1.0, life)
	if not lane:
		t.tween_callback(mark.queue_free)
	if age > 0.0:
		t.custom_step(age)
	if lane and age < 0.35:
		Sfx.play("ram_skid", at)
	if DisplayServer.get_name() != "headless":
		Fx.particles(mark, "crystal_shard", ICE_CORE, {
			"amount": 10, "life": 0.48, "size": 0.14, "speed": 1.6,
			"box": Vector3(radius * 0.7, 0.05, reach * 0.45 if lane else radius * 0.7),
			"gravity": Vector3.UP * 0.5, "one_shot": false, "local": true,
		})
	return mark


## Trailing frost spray emitted along Glacier-Ram's hooves during its ice slide.
static func spawn_charge_spray(parent: Node3D, at: Vector3, forward: Vector3) -> void:
	if not is_instance_valid(parent) or DisplayServer.get_name() == "headless":
		return
	var back := -forward.normalized() if not forward.is_zero_approx() else Vector3.BACK
	var anchor := Node3D.new()
	anchor.name = "GlacierSpray"
	anchor.top_level = true
	parent.add_child(anchor)
	anchor.global_position = at + Vector3.UP * 0.25
	Fx.particles(anchor, "crystal_shard", ICE_CORE, {
		"amount": 8, "life": 0.38, "size": 0.16, "speed": 3.8,
		"direction": (back + Vector3.UP * 0.55).normalized(),
		"spread": 42.0, "gravity": Vector3.DOWN * 5.0, "one_shot": true,
	})
	Fx.expire(anchor, 0.5)


## Host-authoritative (or guest visual-only) Shard-Hound death ice-spike ring.
## Outlives the slain mob cleanly because it attaches directly to the world.
class ShardRingHazard extends Node3D:
	var radius := 3.4
	var life := 2.2
	var damage := 0.0
	var visual_only := false
	var caster: Node3D
	var caster_targets: Array = []
	var source_id := 115
	var cast_serial := 0
	var _elapsed := 0.0
	var _burst_done := false
	var _next_linger := SHARD_BURST_DELAY + SHARD_LINGER_TICK
	var _spikes: Array[MeshInstance3D] = []
	var _target_scales: Array[Vector3] = []
	var _spike_mat: StandardMaterial3D
	var _ground_mat: ShaderMaterial

	func configure(at: Vector3, r: float, seconds: float, age: float,
			is_visual_only: bool, dmg: float, owner_mob: Node3D,
			targets_in: Array, src: int, serial: int = 0) -> void:
		global_position = at
		radius = maxf(0.5, r)
		life = maxf(0.3, seconds)
		visual_only = is_visual_only
		damage = dmg
		caster = owner_mob
		caster_targets = targets_in.duplicate()
		source_id = src
		cast_serial = serial
		_elapsed = maxf(0.0, age)
		_burst_done = visual_only or _elapsed > SHARD_BURST_DELAY
		_build_visuals()
		_update_visual_state()
		if age < 0.25:
			Sfx.play("shard_shatter", at)
			var parent := get_parent() as Node3D
			if is_instance_valid(parent):
				FrostLanceWall_spawn_wave(parent, at, radius)
				FrostLanceWall_spawn_debris(parent, at)

	func FrostLanceWall_spawn_wave(parent: Node3D, at: Vector3, r: float) -> void:
		load("res://scripts/frost_lance_wall.gd").spawn_frost_ring_wave(parent, at, r, 0.36)

	func FrostLanceWall_spawn_debris(parent: Node3D, at: Vector3) -> void:
		load("res://scripts/frost_lance_wall.gd").spawn_ice_debris(parent, at + Vector3.UP * 0.2, 10, 0.6, 3.8, 7.5, 0.55)

	func _build_visuals() -> void:
		var helper = load("res://scripts/frost_lance_wall.gd")
		_spike_mat = helper.crystal_material(0.86, 1.15)
		var mesh: ArrayMesh = helper.spike_mesh()
		var rng := RandomNumberGenerator.new()
		rng.seed = int(absf(global_position.x) * 131.0 + absf(global_position.z) * 257.0) + 4109
		# Subtle frosted ground mist ring marking exact slow footprint.
		var disc := MeshInstance3D.new()
		disc.name = "FrostRingDisc"
		var plane := PlaneMesh.new()
		plane.size = Vector2(radius * 2.0, radius * 2.0)
		disc.mesh = plane
		disc.position.y = 0.042
		disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ground_mat = ShaderMaterial.new()
		_ground_mat.shader = helper._ensure_wake_shader()
		_ground_mat.set_shader_parameter(&"flux", load(SCRATCH_TEX))
		_ground_mat.set_shader_parameter(&"length_m", 0.0)
		disc.material_override = _ground_mat
		add_child(disc)
		# 10 jagged translucent blue-white Ice-Spikes erupting radially outward.
		for i in SHARD_SPIKE_COUNT:
			var angle := TAU * float(i) / float(SHARD_SPIKE_COUNT) + rng.randf_range(-0.14, 0.14)
			var dist := radius * rng.randf_range(0.50, 0.92)
			var spike := MeshInstance3D.new()
			spike.name = "IceSpike%d" % i
			spike.mesh = mesh
			spike.material_override = _spike_mat
			spike.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			spike.position = Vector3(cos(angle) * dist, 0.0, sin(angle) * dist)
			var outward := Vector3(cos(angle), 0.0, sin(angle))
			var tilt_axis := Vector3(-outward.z, 0.0, outward.x).normalized()
			var tilt := deg_to_rad(rng.randf_range(14.0, 28.0))
			spike.basis = Basis(tilt_axis, -tilt) * Basis(Vector3.UP, angle)
			var w := rng.randf_range(0.85, 1.35)
			var h := rng.randf_range(1.15, 1.85)
			_target_scales.append(Vector3(w, h, w))
			spike.scale = Vector3(w, 0.04, w)
			add_child(spike)
			_spikes.append(spike)
		if DisplayServer.get_name() != "headless":
			Fx.particles(self, "crystal_shard", ICE_CORE, {
				"amount": 18, "life": 0.68, "size": 0.15, "speed": 4.2,
				"radius": radius * 0.45, "spread": 75.0,
				"gravity": Vector3.DOWN * 3.5, "one_shot": true,
			})

	func _update_visual_state() -> void:
		var erupt := clampf(_elapsed / 0.14, 0.0, 1.0)
		var pop := 1.0 - pow(1.0 - erupt, 3.0)
		var dissolve := smoothstep(life - 0.35, life, _elapsed)
		var y_mul := maxf(0.02, pop * (1.0 - dissolve))
		for i in _spikes.size():
			var s := _target_scales[i]
			_spikes[i].scale = Vector3(s.x * (1.0 - dissolve * 0.4), s.y * y_mul, s.z * (1.0 - dissolve * 0.4))
		if _spike_mat != null:
			var pulse := 0.85 + 0.25 * sin(_elapsed * 7.5)
			_spike_mat.albedo_color.a = 0.86 * (1.0 - dissolve)
			_spike_mat.emission_energy_multiplier = 1.15 * pulse * (1.0 - dissolve)
		if _ground_mat != null:
			_ground_mat.set_shader_parameter(&"progress", clampf(_elapsed / life, 0.0, 1.0))

	func _physics_process(delta: float) -> void:
		_elapsed += delta
		if _elapsed >= life:
			if not visual_only and cast_serial > 0 and is_instance_valid(caster) \
					and not caster.is_queued_for_deletion() and caster.has_signal("fire_stage"):
				caster.fire_stage.emit({"cast": cast_serial, "spell": SHATTER, "cue": "end", "at": global_position})
			queue_free()
			return
		_update_visual_state()
		if visual_only:
			return
		if not _burst_done and _elapsed >= SHARD_BURST_DELAY:
			_burst_done = true
			_apply_ring_damage(damage, 3)
		elif _burst_done and _elapsed >= _next_linger:
			_next_linger += SHARD_LINGER_TICK
			_apply_ring_damage(damage * 0.28, 1)

	func _apply_ring_damage(hit_damage: float, cold_stacks: int) -> void:
		if not is_inside_tree():
			return
		var space := get_world_3d().direct_space_state
		var origin := global_position + Vector3.UP * 0.25
		var r_sq := radius * radius
		var helper = load("res://scripts/frost_lance_wall.gd")
		for victim in caster_targets:
			if not is_instance_valid(victim) or not (victim is Node3D) or victim.is_queued_for_deletion():
				continue
			if victim.get("alive") != true or victim.get("downed") == true:
				continue
			if victim.get("authoritative") == false:
				continue
			var body := victim as Node3D
			var gap := body.global_position - global_position
			if absf(gap.y) > 1.8 or Vector2(gap.x, gap.z).length_squared() > r_sq:
				continue
			var aim := Blast.aim_of(body)
			if not Blast.clear_line(space, origin, aim):
				continue
			var wounded := false
			if is_instance_valid(caster):
				wounded = Fire.wound(body, hit_damage, caster, Vector3.ZERO)
			elif body.has_method("take_damage"):
				body.call("take_damage", hit_damage, source_id)
				wounded = true
			if wounded:
				helper.apply_cold(body, cold_stacks, source_id, caster if is_instance_valid(caster) else self)


static func spawn_shard_ring(parent: Node3D, at: Vector3, radius := 3.4, life := 2.2,
		age := 0.0, visual_only := false, damage := 0.0, caster: Node3D = null,
		targets_list: Array = [], source_id := 115, serial := 0) -> Node3D:
	if not is_instance_valid(parent) or age >= life:
		return null
	var hazard := ShardRingHazard.new()
	hazard.name = "ShardRingHazard"
	hazard.top_level = true
	parent.add_child(hazard)
	hazard.configure(at, radius, life, age, visual_only, damage, caster, targets_list, source_id, serial)
	return hazard


## Layer-2 hurt shell for Frost-Valkyrie's destructible Ice-Lance Wall.
## Implements the shared breakable contract (`alive`, `receive_relic_hit`,
## `receive_cover_hit`) so melee, arrows, thrown blades, and spells smash it.
class WallHurtShell extends StaticBody3D:
	var alive := true
	var wall: Node3D

	func get_aim_position() -> Vector3:
		if is_instance_valid(wall):
			return wall.global_position + Vector3.UP * (WALL_HEIGHT * 0.5)
		return global_position + Vector3.UP * (WALL_HEIGHT * 0.5)

	func receive_relic_hit(amount: float, source: int) -> void:
		if alive and is_instance_valid(wall):
			wall.call("apply_damage", amount, source, amount >= 42.0, Vector3.ZERO)

	func receive_cover_hit(amount: float, source: int, heavy := false,
			impact_dir := Vector3.ZERO) -> void:
		if alive and is_instance_valid(wall):
			wall.call("apply_damage", amount, source, heavy, impact_dir)


## Temporary jagged crystalline barricade erupted when a Frost-Valkyrie lance
## pins into the floor. Solid on layer 1 (blocks movement/projectiles) and
## destructible on layer 2 (36 HP) with dual-body assembly.
class IceWall extends Node3D:
	signal destroyed(wall: Node3D)

	var max_hp := DEFAULT_WALL_HP
	var hp := DEFAULT_WALL_HP
	var alive := true
	var visual_only := false
	var life := DEFAULT_WALL_LIFE
	var cast_serial := 0
	var owner_mob: Node3D
	var _age := 0.0
	var _expiring := false
	var _cover_body: StaticBody3D
	var _cover_shape: CollisionShape3D
	var _hurt_shell: WallHurtShell
	var _hurt_shape: CollisionShape3D
	var _visual_root: Node3D
	var _mat: ShaderMaterial

	func configure(at: Vector3, throw_forward: Vector3, wall_hp: float,
			wall_life: float, is_visual_only: bool, caster_mob: Node3D,
			serial: int, age := 0.0) -> void:
		max_hp = maxf(1.0, wall_hp)
		hp = max_hp
		life = maxf(0.5, wall_life)
		visual_only = is_visual_only
		owner_mob = caster_mob
		cast_serial = serial
		_age = maxf(0.0, age)
		var flat := Vector3(throw_forward.x, 0.0, throw_forward.z)
		flat = flat.normalized() if flat.length_squared() > 0.0001 else Vector3.FORWARD
		global_transform = Transform3D(Basis.looking_at(flat, Vector3.UP), at)
		_build_colliders()
		_build_visuals()
		_update_erupt()
		if age < 0.25:
			Sfx.play("monolith_shatter", at + Vector3.UP * 0.8)
			var parent := get_parent() as Node3D
			if is_instance_valid(parent):
				load("res://scripts/frost_lance_wall.gd").spawn_frost_ring_wave(parent, at, 2.4, 0.30)

	func _build_colliders() -> void:
		# Layer 1 solid barrier: blocks movement, arrows, spells, and DemonFire rays.
		_cover_body = StaticBody3D.new()
		_cover_body.name = "CoverBody"
		_cover_body.collision_layer = 1
		_cover_body.collision_mask = 0
		_cover_body.set_meta("frost_ice_wall", self)
		_cover_shape = CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(WALL_WIDTH - 0.15, WALL_HEIGHT, WALL_THICKNESS)
		_cover_shape.shape = box
		_cover_shape.position = Vector3(0.0, WALL_HEIGHT * 0.5, 0.0)
		_cover_body.add_child(_cover_shape)
		add_child(_cover_body)
		# Layer 2 destructible hurt shell: accepts player melee, arrows, and spells.
		_hurt_shell = WallHurtShell.new()
		_hurt_shell.name = "HurtShell"
		_hurt_shell.wall = self
		_hurt_shell.collision_layer = 2
		_hurt_shell.collision_mask = 0
		_hurt_shell.set_meta("frost_ice_wall", self)
		_hurt_shape = CollisionShape3D.new()
		var hurt_box := BoxShape3D.new()
		hurt_box.size = Vector3(WALL_WIDTH + 0.18, WALL_HEIGHT + 0.12, WALL_THICKNESS + 0.34)
		_hurt_shape.shape = hurt_box
		_hurt_shape.position = Vector3(0.0, (WALL_HEIGHT + 0.12) * 0.5, 0.0)
		_hurt_shell.add_child(_hurt_shape)
		add_child(_hurt_shell)

	func _build_visuals() -> void:
		var helper = load("res://scripts/frost_lance_wall.gd")
		_visual_root = Node3D.new()
		_visual_root.name = "IceWallVisual"
		add_child(_visual_root)
		_mat = PaleGorge.monolith_material()
		_mat.set_shader_parameter(&"snow_cap_strength", 0.24)
		_mat.set_shader_parameter(&"ice_tint", Vector3(0.84, 0.96, 1.0))
		_mat.set_shader_parameter(&"damage_ratio", 0.0)
		var spike: ArrayMesh = helper.spike_mesh()
		# Central pinned Valkyrie lance standing upright at slight impact tilt.
		var shaft := MeshInstance3D.new()
		shaft.name = "PinnedLance"
		shaft.mesh = helper.lance_mesh()
		shaft.material_override = helper.crystal_material(0.92, 1.35)
		shaft.position = Vector3(0.0, 1.35, 0.0)
		shaft.rotation_degrees = Vector3(-82.0, 0.0, 6.0)
		shaft.scale = Vector3(1.15, 1.15, 1.25)
		_visual_root.add_child(shaft)
		# 7 jagged crystal blades spanning 3.8 m width perpendicular to throw axis.
		var offsets := [-1.62, -1.10, -0.56, 0.0, 0.56, 1.10, 1.62]
		var heights := [1.65, 2.08, 2.42, 2.58, 2.38, 2.02, 1.60]
		var tilts_z := [16.0, 9.0, 4.0, -2.0, -5.0, -10.0, -17.0]
		var widths := [1.35, 1.58, 1.78, 1.92, 1.72, 1.55, 1.32]
		for i in offsets.size():
			var blade := MeshInstance3D.new()
			blade.name = "CrystalBlade%d" % i
			blade.mesh = spike
			blade.material_override = _mat
			blade.position = Vector3(offsets[i], -0.04, (0.08 if i % 2 == 0 else -0.07))
			blade.rotation_degrees = Vector3(6.0 if i % 2 == 0 else -5.0, float(i) * 37.0, tilts_z[i])
			blade.scale = Vector3(widths[i], heights[i], widths[i] * 0.9)
			_visual_root.add_child(blade)
		if DisplayServer.get_name() != "headless":
			Fx.particles(self, "crystal_shard", ICE_CORE, {
				"amount": 16, "life": 0.55, "size": 0.16, "speed": 3.4,
				"box": Vector3(WALL_WIDTH * 0.45, 0.15, 0.25),
				"gravity": Vector3.DOWN * 4.5, "one_shot": true, "local": true,
			})

	func _update_erupt() -> void:
		if not is_instance_valid(_visual_root):
			return
		var pop := clampf(_age / 0.16, 0.0, 1.0)
		var ease_y := 1.0 - pow(1.0 - pop, 3.0)
		_visual_root.scale = Vector3(1.0, maxf(0.05, ease_y), 1.0)

	func apply_damage(amount: float, _source: int, heavy := false,
			impact_dir := Vector3.ZERO) -> void:
		if not alive or visual_only or not is_finite(amount) or amount <= 0.0:
			return
		hp = 0.0 if heavy else maxf(0.0, hp - amount)
		if hp <= 0.0:
			shatter(impact_dir)
			return
		var ratio := clampf(1.0 - hp / max_hp, 0.0, 1.0)
		if _mat != null:
			_mat.set_shader_parameter(&"damage_ratio", ratio)
		Sfx.play("tap_stone", global_position + Vector3.UP * 1.2)
		if is_instance_valid(_visual_root) and is_inside_tree():
			var tw := create_tween()
			tw.tween_property(_visual_root, "position:x", 0.07, 0.03)
			tw.tween_property(_visual_root, "position:x", -0.05, 0.04)
			tw.tween_property(_visual_root, "position:x", 0.0, 0.04)

	func shatter(impact_dir := Vector3.ZERO) -> void:
		if not alive:
			return
		alive = false
		_disable_colliders()
		if is_instance_valid(_visual_root):
			_visual_root.hide()
		Sfx.play("shard_shatter", global_position + Vector3.UP * 1.1)
		var parent := get_parent() as Node3D
		if is_instance_valid(parent):
			var helper = load("res://scripts/frost_lance_wall.gd")
			helper.spawn_ice_debris(parent, global_position + Vector3.UP * 0.4, 12, 1.4, 4.2, 8.8, 0.72, impact_dir)
			helper.spawn_frost_ring_wave(parent, global_position, 2.2, 0.28)
		_announce_end()
		destroyed.emit(self)
		queue_free()

	func expire_now() -> void:
		if not alive and _expiring:
			return
		alive = false
		_expiring = true
		_disable_colliders()
		_announce_end()
		destroyed.emit(self)
		if is_instance_valid(_visual_root) and is_inside_tree():
			var tw := create_tween()
			tw.tween_property(_visual_root, "scale:y", 0.02, 0.30).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.tween_callback(queue_free)
		else:
			queue_free()

	func _disable_colliders() -> void:
		if is_instance_valid(_hurt_shell):
			_hurt_shell.alive = false
			_hurt_shell.collision_layer = 0
		if is_instance_valid(_hurt_shape):
			_hurt_shape.disabled = true
		if is_instance_valid(_cover_body):
			_cover_body.collision_layer = 0
		if is_instance_valid(_cover_shape):
			_cover_shape.disabled = true

	func _announce_end() -> void:
		if not visual_only and cast_serial > 0 and is_instance_valid(owner_mob) \
				and not owner_mob.is_queued_for_deletion() and owner_mob.has_signal("fire_stage"):
			var at := global_position if is_inside_tree() else position
			owner_mob.fire_stage.emit({"cast": cast_serial, "spell": LANCE, "cue": "end", "at": at})

	func _physics_process(delta: float) -> void:
		if not alive:
			return
		_age += delta
		if _age <= 0.20:
			_update_erupt()
		if _age >= life:
			expire_now()


## Frost-Valkyrie flying crystalline Ice-Lance projectile. Deals direct cold
## damage on player impact, or pins upright into the floor to erupt an IceWall.
class Lance extends Node3D:
	signal finished
	signal wall_spawned(wall: Node3D)

	var caster: Node3D
	var heading := Vector3.FORWARD
	var speed := 24.0
	var damage := 13.0
	var wall_hp := DEFAULT_WALL_HP
	var wall_life := DEFAULT_WALL_LIFE
	var max_distance := 28.0
	var life := 1.8
	var visual_only := false
	var serial := 0
	var source_id := 116
	var _travelled := 0.0
	var _query := PhysicsRayQueryParameters3D.new()
	var _floor_query := PhysicsRayQueryParameters3D.new()

	func launch(owner_body: Node3D, from: Vector3, aim: Vector3, cast_id: int,
			dmg: float, spd := 24.0, hp := DEFAULT_WALL_HP, w_life := DEFAULT_WALL_LIFE,
			src := 116) -> void:
		caster = owner_body
		serial = cast_id
		damage = dmg
		speed = maxf(4.0, spd)
		wall_hp = hp
		wall_life = w_life
		source_id = src
		visual_only = false
		var delta_vec := aim - from
		heading = delta_vec.normalized() if delta_vec.length_squared() > 0.0001 else -owner_body.global_basis.z.normalized()
		_query.collision_mask = 1 | 4
		_floor_query.collision_mask = 1
		var parent := owner_body.get_parent() as Node3D
		if is_instance_valid(parent):
			_mount(parent, from)
		caster.fire_stage.emit({
			"spell": LANCE,
			"cast": serial,
			"cue": "release",
			"at": from,
			"forward": heading,
			"speed": speed,
			"life": life,
		})

	func _mount(parent: Node3D, at: Vector3) -> void:
		name = "FrostLance"
		top_level = true
		parent.add_child(self)
		var helper = load("res://scripts/frost_lance_wall.gd")
		global_transform = Transform3D(helper._looking_basis(heading), at)
		var mesh_inst := MeshInstance3D.new()
		mesh_inst.name = "LanceCrystal"
		mesh_inst.mesh = helper.lance_mesh()
		mesh_inst.material_override = helper.crystal_material(0.92, 1.45)
		mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mesh_inst)
		if DisplayServer.get_name() != "headless":
			Fx.particles(self, "crystal_shard", ICE_CORE, {
				"amount": 10, "life": 0.30, "size": 0.12, "speed": 0.8,
				"direction": Vector3.BACK, "spread": 24.0,
				"gravity": Vector3.DOWN * 0.4, "one_shot": false, "local": false,
			})

	func _physics_process(delta: float) -> void:
		if is_queued_for_deletion():
			return
		life -= delta
		if life <= 0.0:
			if visual_only:
				finish()
			else:
				_pin_wall(global_position)
			return
		if not visual_only and (not is_instance_valid(caster) or caster.is_queued_for_deletion()):
			finish()
			return
		var step := speed * delta
		var from := global_position
		var to := from + heading * step
		_query.from = from
		_query.to = to
		if visual_only:
			_query.collision_mask = 1
		else:
			_query.collision_mask = 1 | 4
			if caster is CollisionObject3D:
				_query.exclude = [(caster as CollisionObject3D).get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(_query)
		if not hit.is_empty():
			var hit_pos: Vector3 = hit.position
			var hit_normal: Vector3 = hit.normal
			var collider: Object = hit.get("collider")
			global_position = hit_pos
			if visual_only:
				finish()
				return
			if collider is CharacterBody3D and is_instance_valid(caster) \
					and caster.has_method("_is_hostile") and caster.get("targets") is Array:
				var victim := collider as CharacterBody3D
				var is_target: bool = (caster.targets as Array).has(victim) or caster.get("player") == victim
				if is_target and bool(caster.call("_is_hostile", victim)):
					_hit_player(victim, hit_pos, hit_normal)
					return
			_pin_wall(hit_pos, hit_normal)
			return
		global_position = to
		_travelled += step
		if _travelled >= max_distance:
			if visual_only:
				finish()
			else:
				_pin_wall(global_position)

	func _hit_player(victim: CharacterBody3D, at: Vector3, normal: Vector3) -> void:
		var wounded := Fire.wound(victim, damage, caster, heading * speed)
		var helper = load("res://scripts/frost_lance_wall.gd")
		if wounded:
			helper.apply_cold(victim, 1, source_id, caster)
		var parent := get_parent() as Node3D
		if is_instance_valid(parent):
			helper.spawn_ice_debris(parent, at, 8, 0.35, 3.2, 6.8, 0.45, -heading)
		Sfx.play("shard_shatter", at)
		if is_instance_valid(caster) and caster.has_signal("fire_stage"):
			caster.fire_stage.emit({
				"spell": LANCE,
				"cast": serial,
				"cue": "land",
				"at": at,
				"normal": normal,
				"pin": false,
			})
			caster.fire_stage.emit({"spell": LANCE, "cast": serial, "cue": "end", "at": at})
		finish()

	func _pin_wall(at: Vector3, normal := Vector3.UP) -> void:
		var probe := at
		if normal.y < 0.55:
			probe = at + normal * 0.45
		_floor_query.from = probe + Vector3.UP * 0.55
		_floor_query.to = probe - Vector3.UP * 14.0
		var floor_hit := get_world_3d().direct_space_state.intersect_ray(_floor_query)
		var pin_pos := Vector3(floor_hit.position) if not floor_hit.is_empty() else at
		var flat := Vector3(heading.x, 0.0, heading.z)
		flat = flat.normalized() if flat.length_squared() > 0.0001 else Vector3.FORWARD
		var parent := get_parent() as Node3D
		if is_instance_valid(parent):
			var wall := IceWall.new()
			wall.name = "FrostIceWall_%d" % serial
			wall.top_level = true
			parent.add_child(wall)
			wall.configure(pin_pos, flat, wall_hp, wall_life, false, caster, serial, 0.0)
			wall_spawned.emit(wall)
		if is_instance_valid(caster) and caster.has_signal("fire_stage"):
			caster.fire_stage.emit({
				"spell": LANCE,
				"cast": serial,
				"cue": "land",
				"at": pin_pos,
				"forward": flat,
				"pin": true,
				"wall_life": wall_life,
			})
		finish()

	func finish() -> void:
		if is_queued_for_deletion():
			return
		finished.emit()
		Fx.retire(self)


## Dynamic animated dual-arm crystalline Ice-Whip Lash VFX for the Rime-Sapling.
## Two luminous articulated ice-tendril whips extend cleanly from left & right
## forearms and snap across a wide forward arc with trailing frost crystals.
class IceWhipLash extends Node3D:
	var _life := 0.52
	var _age := 0.0
	var _reach := 7.4
	var _forward := Vector3.FORWARD
	var _right := Vector3.RIGHT
	var _meshes: Array[MeshInstance3D] = []
	var _mat: StandardMaterial3D
	var _core_mat: StandardMaterial3D
	var _light: OmniLight3D

	func configure(origin: Vector3, forward: Vector3, reach: float, age := 0.0) -> void:
		top_level = true
		global_position = origin
		_forward = Vector3(forward.x, 0.0, forward.z).normalized()
		if _forward.is_zero_approx():
			_forward = Vector3.FORWARD
		_right = Vector3(-_forward.z, 0.0, _forward.x).normalized()
		_reach = maxf(2.5, reach)
		_age = maxf(0.0, age)

		_mat = StandardMaterial3D.new()
		_mat.albedo_color = Color(0.10, 0.48, 0.96, 0.94)
		_mat.emission_enabled = true
		_mat.emission = Color(0.16, 0.64, 1.0)
		_mat.emission_energy_multiplier = 2.2
		_mat.roughness = 0.08
		_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

		_core_mat = StandardMaterial3D.new()
		_core_mat.albedo_color = Color(0.70, 0.96, 1.0, 0.98)
		_core_mat.emission_enabled = true
		_core_mat.emission = Color(0.45, 0.92, 1.0)
		_core_mat.emission_energy_multiplier = 3.2
		_core_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_core_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

		for i in 4:
			var mi := MeshInstance3D.new()
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
			_meshes.append(mi)

		_light = OmniLight3D.new()
		_light.light_color = Color("7ce8ff")
		_light.light_energy = 2.4
		_light.omni_range = 6.5
		_light.position = _forward * (_reach * 0.42) + Vector3.UP * 0.65
		add_child(_light)
		_rebuild()

	func _process(delta: float) -> void:
		_age += delta
		if _age >= _life:
			Fx.retire(self)
			return
		_rebuild()

	func _rebuild() -> void:
		var u := clampf(_age / _life, 0.0, 1.0)
		# Rapid whip extension (0..0.28), sharp crack-curl (0.28..0.55), shattering fade (0.55..1.0)
		var ext := clampf(u / 0.24, 0.0, 1.0)
		ext = 1.0 - pow(1.0 - ext, 3.0)
		var fade := 1.0 - smoothstep(0.50, 1.0, u)
		_mat.albedo_color.a = 0.92 * fade
		_mat.emission_energy_multiplier = 2.6 * fade
		_core_mat.albedo_color.a = 0.98 * fade
		_core_mat.emission_energy_multiplier = 3.8 * fade
		if is_instance_valid(_light):
			_light.light_energy = 2.8 * fade

		const SEGS := 18
		for w_i in 2:
			var side := -1.0 if w_i == 0 else 1.0
			# Whip sweeps dramatically from wide flank inward across centerline and cracks forward!
			var sweep_ang := lerpf(side * 0.92, -side * 0.34, clampf(u / 0.46, 0.0, 1.0))
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var pts: Array[Vector3] = []
			var hand_base := _right * (side * 0.34) + _forward * 0.44 + Vector3.UP * 0.68
			for s_i in SEGS + 1:
				var t := float(s_i) / float(SEGS)
				var dist := t * _reach * ext
				# Pin base cleanly to the outstretched hand (`t == 0` -> zero offset),
				# then whip wave builds outward toward the snapping tip!
				var wave_env := smoothstep(0.0, 0.22, t)
				var wave := sin(t * 7.2 - u * 22.0) * (0.28 + 0.42 * t) * wave_env * side * (1.0 - 0.35 * u)
				var arc_ang := sweep_ang * (0.35 + 0.65 * t)
				var dir_h := (_forward * cos(arc_ang) + _right * sin(arc_ang)).normalized()
				var perp := Vector3(-dir_h.z, 0.0, dir_h.x)
				var lift := (sin(t * PI) * 0.55 * (1.0 - 0.5 * u) + 0.14 * cos(t * 5.0 - u * 18.0)) * wave_env
				pts.append(hand_base + dir_h * dist + perp * wave + Vector3.UP * lift)
			# Build faceted dual-ribbon cross-section (horizontal + vertical fins) so whip looks 3D from every angle!
			for s_i in SEGS:
				var p0 := pts[s_i]
				var p1 := pts[s_i + 1]
				var t0 := float(s_i) / float(SEGS)
				var t1 := float(s_i + 1) / float(SEGS)
				var w0 := lerpf(0.028, 0.082, smoothstep(0.0, 0.16, t0)) if t0 < 0.16 else lerpf(0.082, 0.012, (t0 - 0.16) / 0.84)
				var w1 := lerpf(0.028, 0.082, smoothstep(0.0, 0.16, t1)) if t1 < 0.16 else lerpf(0.082, 0.012, (t1 - 0.16) / 0.84)
				var r0 := w0 * (0.55 + 0.45 * fade)
				var r1 := w1 * (0.55 + 0.45 * fade)
				var tang := (p1 - p0).normalized()
				var n1 := tang.cross(Vector3.UP)
				if n1.length_squared() < 0.001:
					n1 = Vector3.RIGHT
				n1 = n1.normalized()
				var n2 := tang.cross(n1).normalized()
				for axis: Vector3 in [n1, n2]:
					var a := p0 - axis * r0
					var b := p0 + axis * r0
					var c := p1 + axis * r1
					var d := p1 - axis * r1
					st.add_vertex(a); st.add_vertex(b); st.add_vertex(c)
					st.add_vertex(a); st.add_vertex(c); st.add_vertex(d)
			var mesh := st.commit()
			mesh.surface_set_material(0, _mat)
			_meshes[w_i * 2].mesh = mesh
			# Razor bright inner frost-core + protruding crystalline whip-barbs!
			var st_core := SurfaceTool.new()
			st_core.begin(Mesh.PRIMITIVE_TRIANGLES)
			for s_i in SEGS:
				var p0 := pts[s_i]
				var p1 := pts[s_i + 1]
				var t0 := float(s_i) / float(SEGS)
				var t1 := float(s_i + 1) / float(SEGS)
				var c0 := lerpf(0.036, 0.008, t0) * (0.55 + 0.45 * fade)
				var c1 := lerpf(0.036, 0.008, t1) * (0.55 + 0.45 * fade)
				var tang := (p1 - p0).normalized()
				var n1 := tang.cross(Vector3.UP)
				if n1.length_squared() < 0.001:
					n1 = Vector3.RIGHT
				n1 = n1.normalized()
				var n2 := tang.cross(n1).normalized()
				for axis: Vector3 in [n1, n2]:
					st_core.add_vertex(p0 - axis * c0); st_core.add_vertex(p0 + axis * c0); st_core.add_vertex(p1 + axis * c1)
					st_core.add_vertex(p0 - axis * c0); st_core.add_vertex(p1 + axis * c1); st_core.add_vertex(p1 - axis * c1)
				# Add razor frost-crystal barbs flaring off alternate whip joints!
				if s_i >= 2 and s_i % 2 == 0:
					var barb_dir := (n1 * (1.0 if s_i % 4 == 0 else -1.0) * 0.72 + n2 * 0.55 - tang * 0.42).normalized()
					var barb_len := lerpf(0.28, 0.14, t0) * fade
					var b_tip := p0 + barb_dir * barb_len
					var b_w := 0.045 * fade
					st_core.add_vertex(p0 - tang * b_w); st_core.add_vertex(p0 + tang * b_w); st_core.add_vertex(b_tip)
					st_core.add_vertex(p0 - n2 * b_w); st_core.add_vertex(p0 + n2 * b_w); st_core.add_vertex(b_tip)
			var core_mesh := st_core.commit()
			core_mesh.surface_set_material(0, _core_mat)
			_meshes[w_i * 2 + 1].mesh = core_mesh


static func spawn_ice_whip(parent: Node3D, origin: Vector3, forward: Vector3,
		reach: float = 7.4, age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent) or age >= 0.48:
		return null
	var lash := IceWhipLash.new()
	lash.name = "RimeIceWhip"
	parent.add_child(lash)
	lash.configure(origin, forward, reach, age)
	if age < 0.12:
		Sfx.play("rime_whip", origin + forward.normalized() * (reach * 0.35))
		spawn_ice_debris(parent, origin + forward.normalized() * (reach * 0.65) + Vector3.UP * 0.75, 10, 0.32, 3.2, 7.2, 0.42, forward)
	return lash


static func spawn_claw_arc(parent: Node3D, origin: Vector3, forward: Vector3, left_hand: bool) -> Node3D:
	if not is_instance_valid(parent):
		return null
	var fwd := Vector3(forward.x, 0.0, forward.z).normalized()
	if fwd.is_zero_approx():
		fwd = Vector3.FORWARD
	var side := -1.0 if left_hand else 1.0
	var right := Vector3(-fwd.z, 0.0, fwd.x).normalized()
	var at := origin + fwd * 0.95 + right * (side * 0.20) + Vector3.UP * 0.68
	Sfx.play("rime_swipe", at)
	return spawn_ice_debris(parent, at, 6, 0.26, 2.2, 4.8, 0.30, fwd + right * (-side * 0.45))


## Telegraph disc & rising frost vortex beneath the Glacier-Ram before Permafrost Quake.
class GlacierQuakeTell extends Node3D:
	var _age := 0.0
	var _windup := 0.85
	var _ink: ShaderMaterial
	var _light: OmniLight3D

	func configure(at: Vector3, radius: float, windup: float, initial_age: float) -> void:
		global_position = at + Vector3.UP * 0.05
		_windup = windup
		_age = initial_age
		var disc := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(radius * 2.0, radius * 2.0)
		disc.mesh = plane
		disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ink = ShaderMaterial.new()
		_ink.shader = load("res://scripts/frost_lance_wall.gd")._ensure_wake_shader()
		_ink.set_shader_parameter(&"flux", load(SCRATCH_TEX))
		_ink.set_shader_parameter(&"length_m", 0.0)
		disc.material_override = _ink
		add_child(disc)
		_light = OmniLight3D.new()
		_light.light_color = Color("70e4ff")
		_light.light_energy = 2.4
		_light.omni_range = radius * 2.0
		_light.position = Vector3.UP * 1.1
		add_child(_light)
		_update_visual()

	func _physics_process(delta: float) -> void:
		_age += delta
		if _age >= _windup:
			queue_free()
			return
		_update_visual()

	func _update_visual() -> void:
		var u := clampf(_age / maxf(0.01, _windup), 0.0, 1.0)
		if _ink != null:
			_ink.set_shader_parameter(&"progress", u * 0.85)
		if is_instance_valid(_light):
			_light.light_energy = lerpf(1.6, 5.0, u)


## Expanding 360-degree jagged glacier-ridge shockwave ring (jumpable / rollable).
class GlacierQuakeRing extends Node3D:
	var _age := 0.0
	var _duration := 1.15
	var _start_r := 1.5
	var _max_r := 16.0
	var _band := 1.65
	var _wall_mesh: MeshInstance3D
	var _crest_mesh: MeshInstance3D
	var _wall_mat: StandardMaterial3D
	var _crest_mat: StandardMaterial3D
	var _light: OmniLight3D

	func configure(at: Vector3, start_r: float, max_r: float, band: float, duration: float, initial_age: float) -> void:
		global_position = at + Vector3.UP * 0.05
		_start_r = start_r
		_max_r = max_r
		_band = band
		_duration = duration
		_age = initial_age
		_wall_mat = StandardMaterial3D.new()
		_wall_mat.albedo_color = Color(0.06, 0.24, 0.52, 0.94)
		_wall_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_wall_mat.roughness = 0.16
		_wall_mat.metallic = 0.15
		_wall_mat.emission_enabled = true
		_wall_mat.emission = Color("1672d4")
		_wall_mat.emission_energy_multiplier = 1.35
		_wall_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_crest_mat = StandardMaterial3D.new()
		_crest_mat.albedo_color = Color(0.32, 0.74, 0.98, 0.96)
		_crest_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_crest_mat.roughness = 0.10
		_crest_mat.emission_enabled = true
		_crest_mat.emission = Color("4cc2ff")
		_crest_mat.emission_energy_multiplier = 1.75
		_crest_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_wall_mesh = MeshInstance3D.new()
		_wall_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_wall_mesh)
		_crest_mesh = MeshInstance3D.new()
		_crest_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_crest_mesh)
		_light = OmniLight3D.new()
		_light.light_color = Color("7ce8ff")
		_light.light_energy = 4.0
		_light.omni_range = 13.0
		_light.position = Vector3.UP * 1.2
		add_child(_light)
		_rebuild()

	func _physics_process(delta: float) -> void:
		_age += delta
		if _age >= _duration:
			queue_free()
			return
		_rebuild()

	func _rebuild() -> void:
		var u := clampf(_age / maxf(0.01, _duration), 0.0, 1.0)
		var r := lerpf(_start_r, _max_r, u)
		var fade := 1.0 - smoothstep(0.72, 1.0, u)
		var half_w := _band * 0.44 * (0.75 + 0.25 * fade)
		var wall_h := 0.94 * (0.85 + 0.20 * sin(u * PI)) * (0.45 + 0.55 * fade)
		_wall_mat.albedo_color.a = 0.94 * fade
		_wall_mat.emission_energy_multiplier = 1.35 * fade
		_crest_mat.albedo_color.a = 0.96 * fade
		_crest_mat.emission_energy_multiplier = 1.75 * fade
		if is_instance_valid(_light):
			_light.light_energy = 4.2 * fade
			_light.omni_range = clampf(r * 1.25, 6.0, 18.0)
		const SEGS := 40
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var st_c := SurfaceTool.new()
		st_c.begin(Mesh.PRIMITIVE_TRIANGLES)
		var r_in := maxf(0.2, r - half_w)
		var r_out := r + half_w
		for i in SEGS:
			var a0 := TAU * float(i) / float(SEGS)
			var a1 := TAU * float(i + 1) / float(SEGS)
			var jag0 := 1.0 + 0.34 * absf(sin(float(i) * 2.5 + _age * 8.0))
			var jag1 := 1.0 + 0.34 * absf(sin(float(i + 1) * 2.5 + _age * 8.0))
			var c0 := cos(a0); var s0 := sin(a0)
			var c1 := cos(a1); var s1 := sin(a1)
			var p_in0 := Vector3(c0 * r_in, 0.0, s0 * r_in)
			var p_in1 := Vector3(c1 * r_in, 0.0, s1 * r_in)
			var p_out0 := Vector3(c0 * r_out, 0.0, s0 * r_out)
			var p_out1 := Vector3(c1 * r_out, 0.0, s1 * r_out)
			var p_top0 := Vector3(c0 * r, wall_h * jag0, s0 * r)
			var p_top1 := Vector3(c1 * r, wall_h * jag1, s1 * r)
			st.add_vertex(p_out0); st.add_vertex(p_out1); st.add_vertex(p_top1)
			st.add_vertex(p_out0); st.add_vertex(p_top1); st.add_vertex(p_top0)
			st.add_vertex(p_in1); st.add_vertex(p_in0); st.add_vertex(p_top0)
			st.add_vertex(p_in1); st.add_vertex(p_top0); st.add_vertex(p_top1)
			var c_low0 := p_top0 * 0.70 + Vector3(c0 * r, 0.0, s0 * r) * 0.30
			var c_low1 := p_top1 * 0.70 + Vector3(c1 * r, 0.0, s1 * r) * 0.30
			st_c.add_vertex(c_low0); st_c.add_vertex(c_low1); st_c.add_vertex(p_top1)
			st_c.add_vertex(c_low0); st_c.add_vertex(p_top1); st_c.add_vertex(p_top0)
		var m := st.commit()
		m.surface_set_material(0, _wall_mat)
		_wall_mesh.mesh = m
		var mc := st_c.commit()
		mc.surface_set_material(0, _crest_mat)
		_crest_mesh.mesh = mc


## Predictive + flanking falling ice-meteors & erupting glacial spire barrage.
class GlacierAvalancheBarrage extends Node3D:
	var _age := 0.0
	var _origin := Vector3.ZERO
	var _radius := 2.35
	var _pool_life := 3.2
	var _sites: Array[Dictionary] = []
	var _total_life := 5.0

	func configure(origin: Vector3, points: Array, radius: float, delay: float,
			stagger: float, pool_life: float, initial_age: float) -> void:
		global_position = Vector3.ZERO
		_origin = origin + Vector3.UP * 2.3
		_radius = radius
		_pool_life = pool_life
		_age = initial_age
		var flw := load("res://scripts/frost_lance_wall.gd")
		var spike_geo: ArrayMesh = flw.spike_mesh()
		var meteor_geo: ArrayMesh = flw.shard_chunk_mesh()
		var shader: Shader = flw._ensure_wake_shader()
		var tex: Texture2D = load(SCRATCH_TEX)
		for i in points.size():
			var pt: Vector3 = points[i]
			var fire_t := delay + float(i) * stagger
			var disc := MeshInstance3D.new()
			var plane := PlaneMesh.new()
			plane.size = Vector2(radius * 2.0, radius * 2.0)
			disc.mesh = plane
			disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			disc.position = pt + Vector3.UP * 0.055
			var ink := ShaderMaterial.new()
			ink.shader = shader
			ink.set_shader_parameter(&"flux", tex)
			ink.set_shader_parameter(&"length_m", 0.0)
			disc.material_override = ink
			add_child(disc)

			var meteor := MeshInstance3D.new()
			meteor.mesh = meteor_geo
			meteor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			meteor.material_override = flw.crystal_material(0.95, 2.2)
			meteor.position = _origin
			add_child(meteor)

			var spire_cluster := Node3D.new()
			spire_cluster.position = pt
			spire_cluster.visible = false
			add_child(spire_cluster)
			var smat := StandardMaterial3D.new()
			smat.albedo_color = Color(0.12, 0.42, 0.78, 0.94)
			smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			smat.roughness = 0.14
			smat.metallic = 0.14
			smat.rim_enabled = true
			smat.rim = 0.85
			smat.emission_enabled = true
			smat.emission = Color("2284e0")
			smat.emission_energy_multiplier = 0.85
			smat.cull_mode = BaseMaterial3D.CULL_DISABLED
			for s_idx in 4:
				var sp := MeshInstance3D.new()
				sp.mesh = spike_geo
				sp.material_override = smat
				sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				if s_idx == 0:
					sp.scale = Vector3(2.4, 3.5, 2.4)
				else:
					var a := TAU * float(s_idx - 1) / 3.0 + float(i) * 0.7
					sp.position = Vector3(cos(a) * 0.62, 0.0, sin(a) * 0.62)
					sp.rotation = Vector3(sin(a) * 0.28, a, -cos(a) * 0.28)
					sp.scale = Vector3(1.5, 2.2, 1.5)
				spire_cluster.add_child(sp)

			_sites.append({
				"pt": pt, "fire_t": fire_t, "erupted": false,
				"disc": disc, "ink": ink, "meteor": meteor,
				"cluster": spire_cluster, "smat": smat,
			})
		_total_life = delay + float(points.size()) * stagger + pool_life + 0.35
		_update_sites()

	func _physics_process(delta: float) -> void:
		_age += delta
		if _age >= _total_life:
			queue_free()
			return
		_update_sites()

	func _update_sites() -> void:
		var flw := load("res://scripts/frost_lance_wall.gd")
		for s: Dictionary in _sites:
			var pt: Vector3 = s.pt
			var fire_t: float = s.fire_t
			var disc: MeshInstance3D = s.disc
			var ink: ShaderMaterial = s.ink
			var meteor: MeshInstance3D = s.meteor
			var cluster: Node3D = s.cluster
			var smat: StandardMaterial3D = s.smat
			if _age < fire_t:
				var u := clampf(_age / maxf(0.05, fire_t), 0.0, 1.0)
				ink.set_shader_parameter(&"progress", u * 0.72)
				var arc_h := 10.5 * u * (1.0 - u)
				meteor.visible = true
				meteor.position = _origin.lerp(pt, u) + Vector3.UP * arc_h
				meteor.rotation = Vector3(_age * 7.0, _age * 5.0, _age * 4.0)
				meteor.scale = Vector3.ONE * lerpf(1.4, 2.2, u)
			else:
				meteor.visible = false
				var post := _age - fire_t
				if not bool(s.erupted):
					s.erupted = true
					if post < 0.25:
						Sfx.play("shard_shatter", pt)
						flw.spawn_ice_debris(self, pt + Vector3.UP * 0.4, 10, 0.45, 3.6, 8.2, 0.55)
				if post < 1.10:
					cluster.visible = true
					var h_u := clampf(post / 0.14, 0.0, 1.0) if post < 0.14 else 1.0 - smoothstep(0.55, 1.10, post)
					cluster.scale = Vector3(1.0, maxf(0.05, h_u), 1.0)
					smat.albedo_color.a = 0.92 * clampf(1.0 - smoothstep(0.65, 1.10, post), 0.0, 1.0)
				else:
					cluster.visible = false
				if post < _pool_life:
					disc.visible = true
					ink.set_shader_parameter(&"progress", clampf(0.70 + 0.30 * (post / _pool_life), 0.0, 1.0))
				else:
					disc.visible = false


static func spawn_quake_tell(parent: Node3D, origin: Vector3, radius: float = 4.8,
		windup: float = 0.85, age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent) or age >= windup:
		return null
	var tell := GlacierQuakeTell.new()
	tell.name = "PermafrostQuakeTell"
	tell.top_level = true
	parent.add_child(tell)
	tell.configure(origin, radius, windup, age)
	if age < 0.25:
		Sfx.play("glacier_creak", origin)
	return tell


static func spawn_quake_ring(parent: Node3D, origin: Vector3, start_r: float = 1.5,
		max_r: float = 16.0, band: float = 1.65, duration: float = 1.15, age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent) or age >= duration + 0.15:
		return null
	var ring := GlacierQuakeRing.new()
	ring.name = "PermafrostQuakeRing"
	ring.top_level = true
	parent.add_child(ring)
	ring.configure(origin, start_r, max_r, band, duration, age)
	if age < 0.22:
		Sfx.play("monolith_shatter", origin)
		Sfx.play("ram_skid", origin)
		spawn_ice_debris(parent, origin + Vector3.UP * 0.4, 14, 0.8, 4.2, 8.8, 0.55)
	return ring


static func spawn_avalanche(parent: Node3D, origin: Vector3, points: Array,
		radius: float = 2.35, delay: float = 0.95, stagger: float = 0.10,
		pool_life: float = 3.2, age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent) or points.is_empty():
		return null
	var total := delay + float(points.size()) * stagger + pool_life + 0.4
	if age >= total:
		return null
	var barrage := GlacierAvalancheBarrage.new()
	barrage.name = "GlacierAvalancheBarrage"
	barrage.top_level = true
	parent.add_child(barrage)
	barrage.configure(origin, points, radius, delay, stagger, pool_life, age)
	if age < 0.25:
		Sfx.play("glacier_creak", origin)
	return barrage


## Pure visual co-op guest replica router called by InfernalMirror.
## Never applies authoritative damage or status stacks.
static func mirror(parent: Node3D, event: Dictionary, age := 0.0) -> Node3D:
	if not is_instance_valid(parent):
		return null
	var spell := str(event.get("spell", ""))
	var cue := str(event.get("cue", ""))
	var at: Vector3 = event.get("at", Vector3.ZERO)
	match spell:
		WAKE:
			if cue == "release":
				return draw_mark(parent, event, age)
		WHIP:
			if cue == "release":
				return spawn_ice_whip(
					parent,
					at,
					event.get("forward", Vector3.FORWARD),
					float(event.get("reach", 7.4)),
					age
				)
		QUAKE:
			if cue == "begin":
				return spawn_quake_tell(parent, at, float(event.get("radius", 4.8)), float(event.get("windup", 0.85)), age)
			if cue == "release":
				return spawn_quake_ring(parent, at, float(event.get("start_radius", 1.5)),
					float(event.get("max_radius", 16.0)), float(event.get("band", 1.65)),
					float(event.get("duration", 1.15)), age)
		AVALANCHE:
			if cue == "release":
				var pts: Variant = event.get("points", [])
				if pts is Array:
					return spawn_avalanche(parent, at, pts as Array, float(event.get("radius", 2.35)),
						float(event.get("delay", 0.95)), float(event.get("stagger", 0.10)),
						float(event.get("pool_life", 3.2)), age)
		SHATTER:
			if cue == "release":
				return spawn_shard_ring(
					parent,
					at,
					float(event.get("radius", 3.4)),
					float(event.get("life", 2.2)),
					age,
					true
				)
		LANCE:
			if cue == "release":
				var spd := float(event.get("speed", 24.0))
				var total_life := float(event.get("life", 1.8))
				if age >= total_life:
					return null
				var forward: Vector3 = event.get("forward", Vector3.FORWARD)
				forward = forward.normalized() if not forward.is_zero_approx() else Vector3.FORWARD
				var shot := Lance.new()
				shot.heading = forward
				shot.speed = spd
				shot.life = total_life - age
				shot.visual_only = true
				shot._mount(parent, at + forward * (spd * age))
				return shot
			if cue == "land":
				if bool(event.get("pin", false)):
					var w_life := float(event.get("wall_life", DEFAULT_WALL_LIFE))
					if age >= w_life:
						return null
					var forward: Vector3 = event.get("forward", Vector3.FORWARD)
					var wall := IceWall.new()
					wall.name = "MirrorFrostIceWall"
					wall.top_level = true
					parent.add_child(wall)
					wall.configure(at, forward, DEFAULT_WALL_HP, w_life, true, null, 0, age)
					return wall
				if age < 0.35:
					Sfx.play("shard_shatter", at)
					return spawn_ice_debris(parent, at, 8, 0.35, 3.2, 6.8, 0.45)
	return null
