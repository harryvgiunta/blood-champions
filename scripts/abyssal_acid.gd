class_name AbyssalAcid
extends RefCounted
## Custom Tideborn VFX, projectiles, lingering hazards, and guest InfernalMirror
## replay for The Drowned Causeway:
##   - WaterShockwaveHazard: Anchor-Brute expanding frothy tidewater shockwave
##   - Glob & AcidPool: Abyssal Mortar high-arcing parabolic acid glob, warning
##     ring, impact splash, and bubbling corrosive DoT pool
##   - Fin-Stalker breach splash & submerged V-wake droplets
## All visuals are GL-Compatibility safe (no Decal, no SCREEN_TEXTURE), with
## strict host-only authoritative damage and silent guest-only mirroring.

const Fire := preload("res://scripts/warband/demon_fire.gd")
const Blast := preload("res://scripts/roguelite/blood_spawn_blast.gd")
const Elements := preload("res://scripts/elements.gd")
const Fx := preload("res://scripts/vfx/mesh_vfx.gd")
const Stock := preload("res://scripts/vfx/mesh_vfx_materials.gd")
const Sfx := preload("res://scripts/audio/sfx.gd")

const SHOCKWAVE := "water_shockwave"
const ACID := "abyssal_acid"
const BREACH := "fin_breach"
const IDS: Array[String] = [SHOCKWAVE, ACID, BREACH]

const WATER_CYAN := Color("5ad8ec")
const WATER_FOAM := Color("dffaff")
const WATER_DEEP := Color("0a3e4f")
const ACID_BRIGHT := Color("9eff2a")
const ACID_CORE := Color("dcff70")
const ACID_DARK := Color("245912")

const SHOCKWAVE_START_RADIUS := 0.8
const SHOCKWAVE_BAND_HALF := 0.95
const SHOCKWAVE_PUSH_SPEED := 5.6
const ACID_POOL_TICK := 0.6
const ACID_POOL_FADE := 0.55
const ACID_POISON_SECONDS := 3.4
const ACID_CORROSION_SECONDS := 3.0
const ACID_CORROSION_MAGNITUDE := 0.20


class Rules:
	static func source_of(caster: Node3D) -> int:
		if is_instance_valid(caster) and caster.has_method("fire_damage_source"):
			return int(caster.call("fire_damage_source"))
		return Fire.DAMAGE_SOURCE

	static func cover_blocks(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> bool:
		if from.distance_squared_to(to) < 0.0001:
			return false
		var query := PhysicsRayQueryParameters3D.create(from, to, 1)
		query.hit_from_inside = true
		return not space.intersect_ray(query).is_empty()

	static func apply_acid_status(victim: Node, tick_damage: float, caster: Node3D) -> void:
		if not is_instance_valid(victim) or victim.get("alive") == false or victim.get("downed") == true:
			return
		var src := source_of(caster)
		if victim.has_method("apply_hostile_status"):
			# Players receive replicated Poison DoT + Corrosion armor shred via HostileStatus.
			var dps := maxf(1.8, tick_damage * 0.45)
			victim.call("apply_hostile_status", "poison", ACID_POISON_SECONDS, dps, src)
			victim.call("apply_hostile_status", "corrosion", ACID_CORROSION_SECONDS, ACID_CORROSION_MAGNITUDE, src)
			return
		# Non-player targets (e.g. practice actors) receive Nature/Poison stacks if an Elements tracker exists.
		var run = victim.get("roguelite")
		if run != null and run.get("director") != null and run.director.get("elements") is Elements:
			(run.director.elements as Elements).apply(victim, Elements.NATURE, maxf(1.0, tick_damage), src)


## Expanding frothy concentric tidewater shockwave spawned by the Anchor-Brute's
## overhead anchor slam. Pulses outward over `life` seconds, dealing host-only
## shockwave damage and outward shove across the expanding ring wavefront.
class WaterShockwaveHazard extends Node3D:
	var max_radius := 5.4
	var life := 2.6
	var damage := 10.8
	var visual_only := false
	var caster: Node3D
	var start_age := 0.0

	var _age := 0.0
	var _hit_victims: Dictionary = {}
	var _outer_ring: MeshInstance3D
	var _outer_mat: ShaderMaterial
	var _inner_ring: MeshInstance3D
	var _inner_mat: ShaderMaterial
	var _crest_spray: GPUParticles3D
	var _splash_stopped := false

	func _ready() -> void:
		name = "WaterShockwaveHazard"
		_age = start_age
		if _age >= life:
			queue_free()
			return
		_outer_mat = Stock.material(WATER_CYAN, Stock.RING)
		_outer_mat.set_shader_parameter(&"hot_color", WATER_FOAM)
		_outer_mat.set_shader_parameter(&"mid_color", WATER_CYAN)
		_outer_mat.set_shader_parameter(&"edge_color", WATER_DEEP)
		_outer_mat.set_shader_parameter(&"inner_radius", 0.68)
		_outer_mat.set_shader_parameter(&"outer_radius", 1.02)
		_outer_mat.set_shader_parameter(&"distortion", 0.042)
		_outer_mat.set_shader_parameter(&"hot_hdr", 2.9)
		_outer_mat.set_shader_parameter(&"mid_hdr", 1.25)
		_outer_mat.set_shader_parameter(&"energy_strength", 1.2)
		_outer_mat.set_shader_parameter(&"uv_speed", Vector2(0.28, -0.95))
		_outer_ring = Stock.ring_node(self, _outer_mat, "ShockwaveCrest")
		_outer_ring.position.y = 0.07

		_inner_mat = Stock.material(WATER_FOAM, Stock.RING)
		_inner_mat.set_shader_parameter(&"hot_color", WATER_FOAM)
		_inner_mat.set_shader_parameter(&"mid_color", WATER_CYAN)
		_inner_mat.set_shader_parameter(&"edge_color", WATER_DEEP)
		_inner_mat.set_shader_parameter(&"inner_radius", 0.78)
		_inner_mat.set_shader_parameter(&"outer_radius", 1.0)
		_inner_mat.set_shader_parameter(&"distortion", 0.032)
		_inner_mat.set_shader_parameter(&"hot_hdr", 2.1)
		_inner_mat.set_shader_parameter(&"mid_hdr", 0.9)
		_inner_mat.set_shader_parameter(&"energy_strength", 0.85)
		_inner_mat.set_shader_parameter(&"uv_speed", Vector2(-0.22, -0.68))
		_inner_ring = Stock.ring_node(self, _inner_mat, "ShockwaveEcho")
		_inner_ring.position.y = 0.055

		if DisplayServer.get_name() != "headless":
			_crest_spray = Fx.particles(_outer_ring, "diamond_ember", WATER_FOAM, {
				"amount": 18, "life": 0.42, "size": 0.14, "speed": 1.6,
				"radius": 0.92, "ring": true, "gravity": Vector3.DOWN * 5.2,
				"direction": Vector3.UP, "spread": 32.0, "one_shot": false, "local": true,
			})
			if start_age < 0.25:
				Fx.particles(self, "sharp_splinter", WATER_CYAN, {
					"amount": 18, "life": 0.55, "size": 0.24, "speed": 5.8,
					"gravity": Vector3.DOWN * 11.0, "direction": Vector3.UP, "spread": 62.0,
				})
				Fx.particles(self, "diamond_ember", WATER_FOAM, {
					"amount": 16, "life": 0.52, "size": 0.16, "speed": 4.6,
					"gravity": Vector3.DOWN * 9.5, "direction": Vector3.UP, "spread": 72.0,
				})
		_update_visuals(_wave_radius(_age), clampf(_age / maxf(life, 0.05), 0.0, 1.0))

	func _wave_radius(elapsed: float) -> float:
		var t := clampf(elapsed / maxf(life, 0.05), 0.0, 1.0)
		return lerpf(SHOCKWAVE_START_RADIUS, max_radius, 1.0 - pow(1.0 - t, 1.65))

	func _update_visuals(r: float, t: float) -> void:
		if is_instance_valid(_outer_ring):
			var h := lerpf(0.62, 0.16, t)
			_outer_ring.scale = Vector3(r, h, r)
			_outer_mat.set_shader_parameter(&"dissolve_progress", smoothstep(0.58, 1.0, t))
			_outer_mat.set_shader_parameter(&"energy_strength", lerpf(1.35, 0.42, t))
		if is_instance_valid(_inner_ring):
			var echo_t := clampf((_age - 0.22) / maxf(life, 0.05), 0.0, 1.0)
			var echo_r := lerpf(0.45, max_radius * 0.86, 1.0 - pow(1.0 - echo_t, 1.5))
			_inner_ring.visible = _age >= 0.16
			_inner_ring.scale = Vector3(echo_r, lerpf(0.42, 0.10, echo_t), echo_r)
			_inner_mat.set_shader_parameter(&"dissolve_progress", smoothstep(0.48, 1.0, echo_t))
		if not _splash_stopped and t >= 0.78 and is_instance_valid(_crest_spray):
			_splash_stopped = true
			_crest_spray.emitting = false

	func _physics_process(delta: float) -> void:
		if is_queued_for_deletion():
			return
		_age += delta
		if _age >= life:
			queue_free()
			return
		var t := clampf(_age / maxf(life, 0.05), 0.0, 1.0)
		var r := _wave_radius(_age)
		_update_visuals(r, t)
		if visual_only or damage <= 0.0 or not is_instance_valid(caster):
			return
		var space := get_world_3d().direct_space_state
		var origin := global_position + Vector3.UP * 0.45
		for body in Fire.bodies(caster):
			if not is_instance_valid(body) or not (body is Node3D) or body == caster:
				continue
			if body.get("alive") == false or body.get("downed") == true:
				continue
			var id: int = body.get_instance_id()
			if _hit_victims.has(id):
				continue
			var victim := body as Node3D
			var gap := victim.global_position - global_position
			if gap.y < -1.15 or gap.y > 1.25:
				continue
			var flat := Vector3(gap.x, 0.0, gap.z)
			var dist := flat.length()
			if dist > max_radius + 0.35 or absf(dist - r) > SHOCKWAVE_BAND_HALF:
				continue
			var aim: Vector3 = victim.call("get_aim_position") if victim.has_method("get_aim_position") else victim.global_position + Vector3.UP * 0.9
			if Rules.cover_blocks(space, origin, aim):
				continue
			_hit_victims[id] = true
			var push_dir := flat.normalized() if dist > 0.01 else Vector3.FORWARD
			var wounded := Fire.wound(victim, damage, caster, push_dir)
			if wounded and is_instance_valid(victim) and victim.get("alive") != false and victim.get("downed") != true:
				var impulse := push_dir * (SHOCKWAVE_PUSH_SPEED * lerpf(1.0, 0.55, t))
				if victim.has_method("apply_blast_impulse"):
					victim.call("apply_blast_impulse", impulse)
				elif victim is CharacterBody3D:
					var actor := victim as CharacterBody3D
					actor.velocity += Blast.bounded_kick(actor.velocity, impulse)


## Bubbling corrosive emerald-green acid puddle left behind by an Abyssal Mortar
## glob. Ticks host-only corrosive damage + Poison/Corrosion every 0.6 s for 5.0 s.
class AcidPool extends Node3D:
	var radius := 2.4
	var life := 5.0
	var tick_damage := 5.6
	var tick_interval := ACID_POOL_TICK
	var visual_only := false
	var caster: Node3D
	var start_age := 0.0

	var _age := 0.0
	var _next_tick := ACID_POOL_TICK
	var _fading := false
	var _fade_age := 0.0
	var _disc: MeshInstance3D
	var _disc_mat: ShaderMaterial
	var _rim: MeshInstance3D
	var _rim_mat: ShaderMaterial
	var _vapor: GPUParticles3D
	var _bubbles: GPUParticles3D

	func _ready() -> void:
		name = "AbyssalAcidPool"
		_age = start_age
		if _age >= life + ACID_POOL_FADE:
			queue_free()
			return
		_next_tick = _age + tick_interval

		_disc_mat = Stock.material(ACID_BRIGHT, Stock.RING)
		_disc_mat.set_shader_parameter(&"hot_color", ACID_CORE)
		_disc_mat.set_shader_parameter(&"mid_color", ACID_BRIGHT)
		_disc_mat.set_shader_parameter(&"edge_color", ACID_DARK)
		_disc_mat.set_shader_parameter(&"inner_radius", 0.0)
		_disc_mat.set_shader_parameter(&"outer_radius", 1.0)
		_disc_mat.set_shader_parameter(&"distortion", 0.048)
		_disc_mat.set_shader_parameter(&"hot_hdr", 2.1)
		_disc_mat.set_shader_parameter(&"mid_hdr", 1.05)
		_disc_mat.set_shader_parameter(&"energy_strength", 0.88)
		_disc_mat.set_shader_parameter(&"ground_stamp", false)
		_disc_mat.set_shader_parameter(&"uv_speed", Vector2(0.11, -0.34))
		_disc = Stock.node(self, "rune_disc", _disc_mat, "AcidPoolDisc")
		_disc.position.y = 0.05
		_disc.scale = Vector3(radius * 1.02, 0.08, radius * 1.02)

		_rim_mat = Stock.material(ACID_CORE, Stock.RING)
		_rim_mat.set_shader_parameter(&"hot_color", ACID_CORE)
		_rim_mat.set_shader_parameter(&"mid_color", ACID_BRIGHT)
		_rim_mat.set_shader_parameter(&"edge_color", ACID_DARK)
		_rim_mat.set_shader_parameter(&"inner_radius", 0.84)
		_rim_mat.set_shader_parameter(&"outer_radius", 1.02)
		_rim_mat.set_shader_parameter(&"distortion", 0.036)
		_rim_mat.set_shader_parameter(&"hot_hdr", 2.8)
		_rim_mat.set_shader_parameter(&"mid_hdr", 1.25)
		_rim_mat.set_shader_parameter(&"energy_strength", 1.15)
		_rim_mat.set_shader_parameter(&"uv_speed", Vector2(-0.24, 0.42))
		_rim = Stock.ring_node(self, _rim_mat, "AcidPoolRim")
		_rim.position.y = 0.065
		_rim.scale = Vector3(radius, 0.16, radius)

		if DisplayServer.get_name() != "headless":
			_vapor = Fx.particles(self, "diamond_ember", ACID_BRIGHT, {
				"amount": 18, "life": 0.92, "radius": radius * 0.82,
				"size": 0.12, "speed": 1.35, "gravity": Vector3.UP * 0.85,
				"direction": Vector3.UP, "spread": 24.0, "one_shot": false, "local": true,
			})
			_bubbles = Fx.particles(self, "fractured_orb", ACID_CORE, {
				"amount": 10, "life": 0.52, "radius": radius * 0.72,
				"size": 0.09, "speed": 1.25, "gravity": Vector3.DOWN * 3.4,
				"direction": Vector3.UP, "spread": 38.0, "one_shot": false, "local": true,
			})

		if _age >= life:
			_begin_fade(_age - life)

	func _begin_fade(initial_fade: float = 0.0) -> void:
		_fading = true
		_fade_age = initial_fade
		if is_instance_valid(_vapor):
			_vapor.emitting = false
		if is_instance_valid(_bubbles):
			_bubbles.emitting = false

	func _physics_process(delta: float) -> void:
		if is_queued_for_deletion():
			return
		if _fading:
			_fade_age += delta
			var frac := clampf(_fade_age / ACID_POOL_FADE, 0.0, 1.0)
			if is_instance_valid(_disc_mat):
				_disc_mat.set_shader_parameter(&"dissolve_progress", frac)
			if is_instance_valid(_rim_mat):
				_rim_mat.set_shader_parameter(&"dissolve_progress", frac)
			if _fade_age >= ACID_POOL_FADE:
				queue_free()
			return

		_age += delta
		var pulse := 0.5 + 0.5 * sin(_age * 5.2)
		if is_instance_valid(_disc_mat):
			_disc_mat.set_shader_parameter(&"charge_progress", pulse * 0.45)
		if is_instance_valid(_rim_mat):
			_rim_mat.set_shader_parameter(&"energy_strength", lerpf(0.95, 1.35, pulse))

		if _age >= life:
			_begin_fade(0.0)
			return

		if not visual_only and tick_damage > 0.0 and _age >= _next_tick:
			_next_tick += tick_interval
			_tick_corrode()

	func _tick_corrode() -> void:
		if not is_instance_valid(caster):
			return
		var space := get_world_3d().direct_space_state
		var origin := global_position + Vector3.UP * 0.22
		var r2 := radius * radius
		for body in Fire.bodies(caster):
			if not is_instance_valid(body) or not (body is Node3D) or body == caster:
				continue
			if body.get("alive") == false or body.get("downed") == true:
				continue
			var victim := body as Node3D
			var gap := victim.global_position - global_position
			if absf(gap.y) > 1.25 or Vector2(gap.x, gap.z).length_squared() > r2:
				continue
			var aim: Vector3 = victim.call("get_aim_position") if victim.has_method("get_aim_position") else victim.global_position + Vector3.UP * 0.9
			if Rules.cover_blocks(space, origin, aim):
				continue
			victim.set_meta(Elements.TICK_TINT, Elements.tint(Elements.NATURE))
			var wounded := Fire.wound(victim, tick_damage, caster, Vector3.ZERO)
			if is_instance_valid(victim) and victim.has_meta(Elements.TICK_TINT):
				victim.remove_meta(Elements.TICK_TINT)
			if wounded:
				Rules.apply_acid_status(victim, tick_damage, caster)


## High-arcing parabolic Abyssal Mortar acid glob + pulsing landing telegraph ring
## that seamlessly transitions into its bubbling AcidPool on impact so host and
## guest mirror share one clean lifecycle handle.
class Glob extends Node3D:
	var origin := Vector3.ZERO
	var target := Vector3.ZERO
	var flight_time := 1.65
	var arc_height := 10.5
	var splash_radius := 2.4
	var direct_damage := 16.0
	var pool_life := 5.0
	var visual_only := false
	var caster: Node3D
	var start_age := 0.0

	var _elapsed := 0.0
	var _landed := false
	var _body: Node3D
	var _core: MeshInstance3D
	var _warning_root: Node3D
	var _warning_fill: MeshInstance3D
	var _warning_mat: ShaderMaterial
	var _pool: AcidPool

	func _ready() -> void:
		name = "AbyssalAcidGlob"
		flight_time = maxf(0.35, flight_time)
		_elapsed = maxf(0.0, start_age)
		if _elapsed >= flight_time + pool_life + ACID_POOL_FADE:
			queue_free()
			return
		if _elapsed >= flight_time:
			_enter_pool(_elapsed - flight_time, false)
			return
		_build_flight_visuals()
		_update_flight(_elapsed)

	func _sample_position(elapsed: float) -> Vector3:
		var t := clampf(elapsed / flight_time, 0.0, 1.0)
		var pos := origin.lerp(target, t)
		pos.y += 4.0 * arc_height * t * (1.0 - t)
		return pos

	func _sample_velocity(elapsed: float) -> Vector3:
		var t := clampf(elapsed / flight_time, 0.0, 1.0)
		var vel := (target - origin) / flight_time
		vel.y += 4.0 * arc_height * (1.0 - 2.0 * t) / flight_time
		return vel

	func _build_flight_visuals() -> void:
		_body = Node3D.new()
		_body.name = "GlobBody"
		add_child(_body)

		var core_mat := Stock.material(ACID_BRIGHT)
		core_mat.set_shader_parameter(&"hot_color", ACID_CORE)
		core_mat.set_shader_parameter(&"mid_color", ACID_BRIGHT)
		core_mat.set_shader_parameter(&"edge_color", ACID_DARK)
		core_mat.set_shader_parameter(&"hot_hdr", 3.6)
		core_mat.set_shader_parameter(&"mid_hdr", 1.5)
		core_mat.set_shader_parameter(&"charge_progress", 1.0)
		_core = Stock.node(_body, "fractured_orb", core_mat, "AcidGlobCore")
		_core.scale = Vector3(0.46, 0.46, 0.62)

		var tail_mat := Stock.material(ACID_BRIGHT)
		tail_mat.set_shader_parameter(&"hot_color", ACID_CORE)
		tail_mat.set_shader_parameter(&"mid_color", ACID_BRIGHT)
		tail_mat.set_shader_parameter(&"edge_color", ACID_DARK)
		tail_mat.set_shader_parameter(&"hot_hdr", 2.4)
		tail_mat.set_shader_parameter(&"charge_progress", 1.0)
		var tail := Stock.node(_body, "spiral_bolt", tail_mat, "AcidGlobTail")
		tail.scale = Vector3(0.28, 0.28, 0.92)
		tail.position = Vector3(0.0, 0.0, 0.45)

		if DisplayServer.get_name() != "headless":
			Fx.particles(_body, "diamond_ember", ACID_BRIGHT, {
				"amount": 16, "life": 0.48, "size": 0.14, "speed": 0.9,
				"gravity": Vector3.DOWN * 3.2, "direction": Vector3.BACK,
				"spread": 32.0, "one_shot": false, "local": false,
			})

		# Ground landing-warning ring locked cleanly at the target site.
		_warning_root = Node3D.new()
		_warning_root.name = "AcidLandingWarning"
		_warning_root.top_level = true
		add_child(_warning_root)
		_warning_root.global_position = target + Vector3.UP * 0.06

		var outer := Fx.ground(_warning_root, Transform3D(Basis.IDENTITY, target + Vector3.UP * 0.06),
			splash_radius, ACID_BRIGHT, flight_time)
		if outer != null and _elapsed > 0.0:
			Fx.seek(outer, _elapsed)

		_warning_mat = Stock.material(ACID_BRIGHT, Stock.RING)
		_warning_mat.set_shader_parameter(&"hot_color", ACID_CORE)
		_warning_mat.set_shader_parameter(&"mid_color", ACID_BRIGHT)
		_warning_mat.set_shader_parameter(&"edge_color", ACID_DARK)
		_warning_mat.set_shader_parameter(&"inner_radius", 0.0)
		_warning_mat.set_shader_parameter(&"outer_radius", 1.0)
		_warning_mat.set_shader_parameter(&"distortion", 0.028)
		_warning_mat.set_shader_parameter(&"energy_strength", 0.65)
		_warning_fill = Stock.node(_warning_root, "rune_disc", _warning_mat, "AcidWarningFill")
		_warning_fill.position.y = 0.015
		_warning_fill.scale = Vector3(0.25, 0.05, 0.25)

	func _update_flight(elapsed: float) -> void:
		var pos := _sample_position(elapsed)
		var vel := _sample_velocity(elapsed)
		global_position = pos
		if is_instance_valid(_body):
			_body.global_position = pos
			if vel.length_squared() > 0.001:
				var forward := vel.normalized()
				var up := Vector3.RIGHT if absf(forward.y) > 0.98 else Vector3.UP
				_body.global_basis = Basis.looking_at(forward, up)
			if is_instance_valid(_core):
				_core.rotation.z = elapsed * 5.2
		if is_instance_valid(_warning_fill):
			var t := clampf(elapsed / flight_time, 0.0, 1.0)
			var fill_r := lerpf(splash_radius * 0.18, splash_radius * 0.98, t)
			var pulse := 0.5 + 0.5 * sin(elapsed * 12.0)
			_warning_fill.scale = Vector3(fill_r, 0.06, fill_r)
			_warning_mat.set_shader_parameter(&"energy_strength", lerpf(0.45, 1.15, t) * lerpf(0.85, 1.15, pulse))

	func _physics_process(delta: float) -> void:
		if is_queued_for_deletion():
			return
		if _landed:
			if not is_instance_valid(_pool):
				queue_free()
			return
		_elapsed += delta
		if _elapsed >= flight_time:
			_land()
			return
		_update_flight(_elapsed)

	func _land() -> void:
		var incoming := _sample_velocity(flight_time)
		global_position = target
		Fx.retire(_body)
		_body = null
		Fx.retire(_warning_root)
		_warning_root = null
		Sfx.play("acid_burst", target)
		if DisplayServer.get_name() != "headless":
			Fx.impact(self, target + Vector3.UP * 0.08, ACID_BRIGHT, splash_radius * 0.68, Vector3.UP, false)
			Fx.particles(self, "sharp_splinter", ACID_CORE, {
				"amount": 16, "life": 0.55, "size": 0.20, "speed": 4.8,
				"gravity": Vector3.DOWN * 10.5, "direction": Vector3.UP, "spread": 68.0,
			})
		if not visual_only and direct_damage > 0.0 and is_instance_valid(caster):
			_resolve_splash(incoming)
		_enter_pool(0.0, true)

	func _resolve_splash(incoming: Vector3) -> void:
		var space := get_world_3d().direct_space_state
		var check_origin := target + Vector3.UP * 0.45
		var r2 := splash_radius * splash_radius
		for body in Fire.bodies(caster):
			if not is_instance_valid(body) or not (body is Node3D) or body == caster:
				continue
			if body.get("alive") == false or body.get("downed") == true:
				continue
			var victim := body as Node3D
			var gap := victim.global_position - target
			if absf(gap.y) > 2.0 or Vector2(gap.x, gap.z).length_squared() > r2:
				continue
			var aim: Vector3 = victim.call("get_aim_position") if victim.has_method("get_aim_position") else victim.global_position + Vector3.UP * 0.9
			if Rules.cover_blocks(space, check_origin, aim):
				continue
			var wounded := Fire.wound(victim, direct_damage, caster, incoming)
			if wounded:
				Rules.apply_acid_status(victim, direct_damage * 0.35, caster)

	func _enter_pool(pool_age: float, _fresh_impact: bool) -> void:
		_landed = true
		global_position = target
		_pool = AcidPool.new()
		_pool.radius = splash_radius
		_pool.life = pool_life
		_pool.tick_damage = direct_damage * 0.35
		_pool.visual_only = visual_only
		_pool.caster = caster
		_pool.start_age = pool_age
		add_child(_pool)
		_pool.global_position = target
		_pool.tree_exited.connect(_on_pool_done, CONNECT_ONE_SHOT)

	func _on_pool_done() -> void:
		if not is_queued_for_deletion():
			queue_free()


## Spawn an expanding Anchor-Brute Water-Shockwave hazard (authoritative on host,
## silent visual on guest mirror).
static func spawn_shockwave(parent: Node3D, at: Vector3, radius: float = 5.4,
		life: float = 2.6, damage: float = 0.0, caster: Node3D = null,
		visual_only: bool = false, age: float = 0.0) -> WaterShockwaveHazard:
	if not is_instance_valid(parent) or not at.is_finite() or age >= life:
		return null
	var hazard := WaterShockwaveHazard.new()
	hazard.max_radius = maxf(1.2, radius)
	hazard.life = maxf(0.2, life)
	hazard.damage = damage
	hazard.visual_only = visual_only
	hazard.caster = caster
	hazard.start_age = maxf(0.0, age)
	parent.add_child(hazard)
	hazard.global_position = at
	return hazard


## Spawn a high-arcing Abyssal Mortar Acid Glob that bursts into a bubbling
## Corrosive Acid Pool on impact.
static func spawn_acid_glob(parent: Node3D, from: Vector3, to: Vector3,
		flight_time: float = 1.65, arc_height: float = 10.5, splash_radius: float = 2.4,
		direct_damage: float = 16.0, pool_life: float = 5.0, caster: Node3D = null,
		visual_only: bool = false, age: float = 0.0) -> Glob:
	if not is_instance_valid(parent) or not from.is_finite() or not to.is_finite():
		return null
	if age >= flight_time + pool_life + ACID_POOL_FADE:
		return null
	var glob := Glob.new()
	glob.origin = from
	glob.target = to
	glob.flight_time = maxf(0.35, flight_time)
	glob.arc_height = clampf(arc_height, 4.0, 16.0)
	glob.splash_radius = maxf(0.8, splash_radius)
	glob.direct_damage = direct_damage
	glob.pool_life = maxf(0.5, pool_life)
	glob.visual_only = visual_only
	glob.caster = caster
	glob.start_age = maxf(0.0, age)
	parent.add_child(glob)
	glob.global_position = from
	return glob


## Spawn a standalone bubbling Corrosive Acid Pool directly at `at`.
static func spawn_acid_pool(parent: Node3D, at: Vector3, radius: float = 2.4,
		life: float = 5.0, tick_damage: float = 5.6, caster: Node3D = null,
		visual_only: bool = false, age: float = 0.0) -> AcidPool:
	if not is_instance_valid(parent) or not at.is_finite() or age >= life + ACID_POOL_FADE:
		return null
	var pool := AcidPool.new()
	pool.radius = maxf(0.8, radius)
	pool.life = maxf(0.5, life)
	pool.tick_damage = tick_damage
	pool.visual_only = visual_only
	pool.caster = caster
	pool.start_age = maxf(0.0, age)
	parent.add_child(pool)
	pool.global_position = at
	return pool


## Crisp erupting water-column splash burst when a Fin-Stalker breaches out of
## the black tidewater into its surface lunge.
static func spawn_breach(parent: Node3D, at: Vector3, forward: Vector3 = Vector3.FORWARD,
		age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent) or not at.is_finite() or age >= 0.65:
		return null
	var root := Node3D.new()
	root.name = "FinBreachSplash"
	parent.add_child(root)
	root.global_position = at + Vector3.UP * 0.08
	var heading := Vector3(forward.x, 0.0, forward.z)
	heading = heading.normalized() if heading.length_squared() > 0.001 else Vector3.FORWARD

	if DisplayServer.get_name() != "headless":
		var ring_mat := Stock.material(WATER_FOAM, Stock.RING)
		ring_mat.set_shader_parameter(&"hot_color", WATER_FOAM)
		ring_mat.set_shader_parameter(&"mid_color", WATER_CYAN)
		ring_mat.set_shader_parameter(&"edge_color", WATER_DEEP)
		ring_mat.set_shader_parameter(&"inner_radius", 0.58)
		ring_mat.set_shader_parameter(&"hot_hdr", 2.8)
		ring_mat.set_shader_parameter(&"energy_strength", 1.25)
		var ring := Stock.ring_node(root, ring_mat, "BreachCollar")
		ring.scale = Vector3(0.25, 0.35, 0.25)

		var tw := root.create_tween().set_parallel(true)
		tw.tween_property(ring, "scale", Vector3(1.95, 0.14, 1.95), 0.38).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		tw.tween_method(func(v: float): ring_mat.set_shader_parameter(&"dissolve_progress", v), 0.0, 1.0, 0.42).set_delay(0.08)
		if age > 0.0:
			tw.custom_step(age)

		var spray_dir := (Vector3.UP * 1.35 + heading * 0.75).normalized()
		Fx.particles(root, "elongated_streak", WATER_FOAM, {
			"amount": 16, "life": 0.46, "size": 0.26, "speed": 5.6,
			"gravity": Vector3.DOWN * 11.5, "direction": spray_dir, "spread": 44.0,
		})
		Fx.particles(root, "sharp_splinter", WATER_CYAN, {
			"amount": 14, "life": 0.42, "size": 0.18, "speed": 4.4,
			"gravity": Vector3.DOWN * 10.0, "direction": Vector3.UP, "spread": 58.0,
		})

	Fx.expire(root, maxf(0.08, 0.65 - age))
	return root


## Frothy whitewater V-wake droplets trailing behind a submerged Fin-Stalker's
## dorsal fin as it skims across the flooded causeway.
static func spawn_wake(parent: Node3D, at: Vector3, forward: Vector3) -> void:
	if DisplayServer.get_name() == "headless" or not is_instance_valid(parent) or not at.is_finite():
		return
	var heading := Vector3(forward.x, 0.0, forward.z)
	heading = heading.normalized() if heading.length_squared() > 0.001 else Vector3.FORWARD
	var side := Vector3(-heading.z, 0.0, heading.x)

	var wake := Node3D.new()
	wake.name = "FinSubmergedWake"
	parent.add_child(wake)
	wake.global_position = at + Vector3.UP * 0.04

	var ring_mat := Stock.material(WATER_FOAM, Stock.RING)
	ring_mat.set_shader_parameter(&"hot_color", WATER_FOAM)
	ring_mat.set_shader_parameter(&"mid_color", WATER_CYAN)
	ring_mat.set_shader_parameter(&"edge_color", WATER_DEEP)
	ring_mat.set_shader_parameter(&"inner_radius", 0.72)
	ring_mat.set_shader_parameter(&"hot_hdr", 2.0)
	ring_mat.set_shader_parameter(&"energy_strength", 0.9)
	var ripple := Stock.ring_node(wake, ring_mat, "WakeRipple")
	ripple.scale = Vector3(0.22, 0.08, 0.22)
	var tw := wake.create_tween().set_parallel(true)
	tw.tween_property(ripple, "scale", Vector3(1.15, 0.04, 1.15), 0.34).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(v: float): ring_mat.set_shader_parameter(&"dissolve_progress", v), 0.0, 1.0, 0.34)
	tw.chain().tween_callback(wake.queue_free)

	for sign_x: float in [-1.0, 1.0]:
		var spray_dir: Vector3 = (-heading * 0.55 + side * sign_x * 0.85 + Vector3.UP * 0.55).normalized()
		Fx.particles(wake, "diamond_ember", WATER_FOAM, {
			"amount": 4, "life": 0.30, "size": 0.09, "speed": 2.1,
			"gravity": Vector3.DOWN * 6.5, "direction": spray_dir, "spread": 22.0,
		})


## Guest-side silent replay entry point invoked by InfernalMirror for all
## Tideborn spells (`water_shockwave`, `abyssal_acid`, `fin_breach`).
static func mirror(parent: Node3D, event: Dictionary, age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent):
		return null
	var cue := str(event.get("cue", ""))
	if cue != "release":
		return null
	var spell := str(event.get("spell", ""))
	var at: Vector3 = event.get("at", Vector3.INF)
	if not at.is_finite():
		return null
	var safe_age := maxf(0.0, age)
	match spell:
		SHOCKWAVE:
			var radius := float(event.get("radius", 5.4))
			var life := float(event.get("life", 2.6))
			if safe_age < 0.25:
				Sfx.play("anchor_slam", at)
			return spawn_shockwave(parent, at, radius, life, 0.0, null, true, safe_age)
		ACID:
			var target: Vector3 = event.get("target", Vector3.INF)
			if not target.is_finite():
				return null
			var flight := float(event.get("flight", 1.65))
			var arc := float(event.get("arc", 10.5))
			var radius := float(event.get("radius", 2.4))
			var life := float(event.get("life", 5.0))
			if safe_age < 0.25:
				Sfx.play("acid_lob", at)
			return spawn_acid_glob(parent, at, target, flight, arc, radius, 0.0, life, null, true, safe_age)
		BREACH:
			var forward: Vector3 = event.get("forward", Vector3.FORWARD)
			if safe_age < 0.22:
				Sfx.play("fin_lunge", at)
			return spawn_breach(parent, at, forward, safe_age)
	return null
