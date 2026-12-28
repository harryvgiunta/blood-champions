class_name LichSpells
extends RefCounted
## Authored necromantic boss spells for The Lich: telegraphs, projectiles,
## eruptions, novas, summon sigils, and Phase 2 pulse.
## Shared by host authority and guest InfernalMirror so both peers draw the
## exact same footprints and timing with zero client damage authority.

const Fire = preload("res://scripts/warband/demon_fire.gd")
const Shield = preload("res://scripts/shield.gd")
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const Stock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
const Sfx = preload("res://scripts/audio/sfx.gd")

const DAMAGE_SOURCE := 90 # Watchers faction family.

const SOUL_VOLLEY := "lich_soul_volley"
const GRAVE_ERUPTION := "lich_grave_eruption"
const BLIGHT_NOVA := "lich_blight_nova"
const CALL_DEAD := "lich_summon"
const PHASE_PULSE := "lich_phase_pulse"
const IDS: Array[String] = [SOUL_VOLLEY, GRAVE_ERUPTION, BLIGHT_NOVA, CALL_DEAD, PHASE_PULSE]

const COLOUR_P1 := Color("28f0b0")
const COLOUR_P2 := Color("69ffe8")

const SPELLS := {
	SOUL_VOLLEY: {"shape": "volley", "range": 24.0, "windup": 0.72, "cooldown": 4.8,
		"damage": 12.0, "speed": 14.5, "radius": 0.44, "life": 2.4},
	GRAVE_ERUPTION: {"shape": "eruption", "range": 18.0, "windup": 1.05, "cooldown": 7.5,
		"damage": 18.0, "radius": 2.35},
	BLIGHT_NOVA: {"shape": "nova", "range": 6.5, "windup": 0.90, "cooldown": 8.2,
		"damage": 16.0, "radius": 6.0},
	CALL_DEAD: {"shape": "summon", "range": 26.0, "windup": 1.15, "cooldown": 15.0,
		"damage": 0.0, "radius": 2.2},
	PHASE_PULSE: {"shape": "pulse", "range": 99.0, "windup": 0.0, "cooldown": 0.0,
		"damage": 0.0, "radius": 7.5},
}


static func spell(id: String) -> Dictionary:
	return (SPELLS.get(id, {}) as Dictionary).duplicate(true)


static func colour_for(phase: int) -> Color:
	return COLOUR_P2 if phase >= 2 else COLOUR_P1


## Linear spectral bolt shot straight down a locked heading. Terrain-clipped,
## shield-blockable via block_ranged, and harmless when visual_only is true.
class Bolt extends Node3D:
	var heading := Vector3.FORWARD
	var speed := 14.5
	var radius := 0.44
	var damage := 12.0
	var life := 2.4
	var visual_only := false
	var caster: Node3D
	var colour := COLOUR_P1
	var _query := PhysicsRayQueryParameters3D.new()
	var _age := 0.0
	var _core: MeshInstance3D

	func _ready() -> void:
		_query.collision_mask = 1
		var paint := Stock.material(colour)
		paint.set_shader_parameter(&"hot_color", Color("ebfff8"))
		paint.set_shader_parameter(&"hot_hdr", 3.6)
		paint.set_shader_parameter(&"charge_progress", 1.0)
		_core = Stock.node(self, "fractured_orb", paint, "SoulBoltOrb")
		_core.scale = Vector3.ONE * 0.46
		var trail_paint := Stock.material(colour)
		trail_paint.set_shader_parameter(&"hot_hdr", 2.2)
		trail_paint.set_shader_parameter(&"charge_progress", 1.0)
		var tail := Stock.node(self, "spiral_bolt", trail_paint, "SoulBoltTail")
		tail.scale = Vector3(0.24, 0.24, 0.72)
		if not heading.is_zero_approx():
			look_at_from_position(global_position, global_position + heading, Vector3.UP)
		Fx.particles(self, "diamond_ember", colour, {"amount": 8, "life": 0.35,
			"radius": 0.16, "size": 0.09, "speed": 1.2, "gravity": Vector3.UP * 0.4, "one_shot": false})

	func _physics_process(delta: float) -> void:
		_age += delta
		life -= delta
		if life <= 0.0:
			queue_free()
			return
		if is_instance_valid(_core):
			_core.rotation.z += delta * 6.5
		var from := global_position
		var to := from + heading * speed * delta
		_query.from = from
		_query.to = to
		var hit := get_world_3d().direct_space_state.intersect_ray(_query)
		if not hit.is_empty():
			global_position = Vector3(hit.position) + Vector3(hit.normal) * 0.04
			_burst(hit.normal)
			queue_free()
			return
		global_position = to
		if visual_only or not is_instance_valid(caster) or caster.get("alive") != true:
			return
		var hit_r := radius + 0.32
		var hit_r2 := hit_r * hit_r
		for body: Node3D in Fire.bodies(caster):
			if not is_instance_valid(body) or body == caster or body.get("alive") == false or body.get("downed") == true:
				continue
			var aim: Vector3 = body.get_aim_position() if body.has_method("get_aim_position") else body.global_position + Vector3.UP * 0.9
			var closest := _closest_on_seg(from, to, aim)
			var flat := Vector2(closest.x - aim.x, closest.z - aim.z).length_squared()
			if flat <= hit_r2 and absf(closest.y - aim.y) <= 1.15:
				if not Fire.cover_clips(caster, from, aim):
					_strike(body, aim)
					_burst(-heading)
					queue_free()
					return

	func _strike(body: Node3D, aim: Vector3) -> void:
		var incoming := heading * speed
		if body.has_method("block_ranged") and body.block_ranged(incoming, DAMAGE_SOURCE, caster, aim):
			return
		if body.has_method("note_attacker"):
			body.note_attacker(caster)
		Shield.damage_ranged(body, damage, DAMAGE_SOURCE, false, incoming)

	func _burst(normal: Vector3) -> void:
		var parent := get_parent() as Node3D
		if is_instance_valid(parent):
			var node := Fx.impact(parent, global_position, colour, 0.72)
			if node != null and not normal.is_zero_approx():
				node.position += normal * 0.04
			Sfx.play("bone_chip", global_position)

	static func _closest_on_seg(a: Vector3, b: Vector3, p: Vector3) -> Vector3:
		var ab := b - a
		var denom := ab.length_squared()
		if denom < 0.000001:
			return a
		return a + ab * clampf((p - a).dot(ab) / denom, 0.0, 1.0)


## Draw a glowing ring/rune telegraph on ground points or around the caster.
static func tell(parent: Node3D, spell_id: String, points: Array, radius: float,
		windup: float, phase: int = 1, age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent) or windup <= 0.0 or age >= windup:
		return null
	var root := Node3D.new()
	root.name = "LichTell_" + spell_id
	parent.add_child(root)
	var col := colour_for(phase)
	match spell_id:
		SOUL_VOLLEY:
			if not points.is_empty():
				root.global_position = points[0]
				var charge := Fx.charge(root, points[0], col, windup)
				Fx.seek(charge, age)
		GRAVE_ERUPTION, BLIGHT_NOVA, CALL_DEAD:
			for pt in points:
				if not pt is Vector3 or not pt.is_finite():
					continue
				_ground_ring(root, pt, radius, col, windup, age)
	var t := root.create_tween()
	t.tween_interval(maxf(0.05, windup - age))
	t.tween_callback(root.queue_free)
	return root


static func _ground_ring(root: Node3D, at: Vector3, radius: float, col: Color,
		windup: float, age: float) -> void:
	var outer := Fx.ground(root, Transform3D(Basis.IDENTITY, at + Vector3.UP * 0.04), radius, col, windup)
	if outer != null:
		Fx.seek(outer, age)
	var paint := Stock.material(col)
	paint.set_shader_parameter(&"hot_hdr", 2.8)
	paint.set_shader_parameter(&"charge_progress", 0.35)
	var fill := Stock.node(root, "rune_disc", paint, "LichRuneFill")
	fill.global_position = at + Vector3.UP * 0.06
	fill.scale = Vector3(0.15, 0.08, 0.15)
	var t := fill.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	t.tween_property(fill, "scale", Vector3(radius * 0.96, 0.10, radius * 0.96), windup)
	t.parallel().tween_method(func(v: float): paint.set_shader_parameter(&"charge_progress", v), 0.35, 1.0, windup)
	if age > 0.0:
		t.custom_step(age)


## Spawn a fan of Soul Bolts aimed across `forward`. Returns the spawned bolts.
static func spawn_volley(parent: Node3D, origin: Vector3, forward: Vector3,
		count: int, spread_deg: float, row: Dictionary, caster: Node3D,
		phase: int = 1, visual_only: bool = false, age: float = 0.0) -> Array[Bolt]:
	var out: Array[Bolt] = []
	if not is_instance_valid(parent):
		return out
	var flat := forward.normalized()
	if flat.is_zero_approx():
		flat = Vector3.FORWARD
	var col := colour_for(phase)
	var total := maxi(1, count)
	var speed := float(row.get("speed", 14.5))
	var life := float(row.get("life", 2.4))
	for i in total:
		var offset := 0.0 if total == 1 else remap(float(i), 0.0, float(total - 1), -spread_deg, spread_deg)
		var heading := flat.rotated(Vector3.UP, deg_to_rad(offset)).normalized()
		var bolt := Bolt.new()
		bolt.heading = heading
		bolt.speed = speed
		bolt.radius = float(row.get("radius", 0.44))
		bolt.damage = float(row.get("damage", 12.0))
		bolt.life = life - age
		if bolt.life <= 0.0:
			bolt.free()
			continue
		bolt.visual_only = visual_only
		bolt.caster = caster
		bolt.colour = col
		parent.add_child(bolt)
		bolt.global_position = origin + heading * (speed * age)
		out.append(bolt)
	if age < 0.2:
		Sfx.play("marrow", origin)
		Fx.cast(parent, origin, flat, col)
	return out


## Burst one or more bone-and-teal Grave Eruption pillars at locked ground sites.
static func draw_eruptions(parent: Node3D, points: Array, radius: float,
		phase: int = 1, age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent) or age >= 1.1:
		return null
	var root := Node3D.new()
	root.name = "LichGraveEruptions"
	parent.add_child(root)
	var col := colour_for(phase)
	for pt in points:
		if not pt is Vector3 or not pt.is_finite():
			continue
		var burst := Fx.impact(root, pt + Vector3.UP * 0.25, col, radius * 0.72)
		if burst != null and age > 0.0:
			Fx.seek(burst, age)
		var spike_paint := Stock.material(col)
		spike_paint.set_shader_parameter(&"hot_color", Color("ebfff8"))
		spike_paint.set_shader_parameter(&"hot_hdr", 2.6)
		spike_paint.set_shader_parameter(&"mid_hdr", 0.85)
		spike_paint.set_shader_parameter(&"displacement", 0.015)
		spike_paint.set_shader_parameter(&"charge_progress", 1.0)
		var pillar := Stock.node(root, "energy_spike", spike_paint, "GravePillar")
		pillar.rotation.x = PI * 0.5
		pillar.global_position = pt + Vector3.UP * 1.9
		pillar.scale = Vector3(radius * 0.55, radius * 0.55, 0.25)
		var funnel_paint := Stock.material(col)
		funnel_paint.set_shader_parameter(&"hot_hdr", 2.2)
		funnel_paint.set_shader_parameter(&"mid_hdr", 0.72)
		funnel_paint.set_shader_parameter(&"displacement", 0.018)
		funnel_paint.set_shader_parameter(&"charge_progress", 1.0)
		var swirl := Stock.node(root, "twisted_funnel", funnel_paint, "GraveSwirl")
		swirl.rotation.x = PI * 0.5
		swirl.global_position = pt
		swirl.scale = Vector3(radius * 0.45, radius * 0.45, 2.3)
		var tw := root.create_tween().set_parallel(true)
		tw.tween_property(pillar, "scale", Vector3(radius * 0.78, radius * 0.78, 3.8), 0.14).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		tw.tween_method(func(v: float): spike_paint.set_shader_parameter(&"dissolve_progress", v), 0.0, 1.0, 0.75).set_delay(0.18)
		tw.tween_property(swirl, "rotation:z", TAU, 0.85)
		tw.tween_method(func(v: float): funnel_paint.set_shader_parameter(&"dissolve_progress", v), 0.0, 1.0, 0.80).set_delay(0.12)
		if age > 0.0:
			tw.custom_step(age)
		Fx.particles(root, "diamond_ember", col, {"amount": 16, "life": 0.65,
			"radius": radius * 0.65, "size": 0.12, "speed": 3.4, "gravity": Vector3.UP * -2.0, "one_shot": true})
		if age < 0.25:
			Sfx.play("grave", pt)
	var cleanup := root.create_tween()
	cleanup.tween_interval(maxf(0.05, 1.15 - age))
	cleanup.tween_callback(root.queue_free)
	return root


## Expanding spectral Blight Nova shockwave around The Lich.
static func draw_nova(parent: Node3D, at: Vector3, radius: float,
		phase: int = 1, age: float = 0.0) -> Node3D:
	if not is_instance_valid(parent) or age >= 0.9:
		return null
	var root := Node3D.new()
	root.name = "LichBlightNova"
	parent.add_child(root)
	var col := colour_for(phase)
	var ring_paint := Stock.material(col, Stock.RING)
	ring_paint.set_shader_parameter(&"hot_hdr", 2.4)
	ring_paint.set_shader_parameter(&"mid_hdr", 0.85)
	var ring := Stock.node(root, "tapered_ring", ring_paint, "NovaRing")
	ring.global_position = at + Vector3.UP * 0.40
	ring.scale = Vector3(0.4, 0.28, 0.4)
	var dome_paint := Stock.material(col)
	dome_paint.set_shader_parameter(&"hot_hdr", 2.0)
	dome_paint.set_shader_parameter(&"mid_hdr", 0.72)
	dome_paint.set_shader_parameter(&"displacement", 0.008)
	dome_paint.set_shader_parameter(&"charge_progress", 1.0)
	var dome := Stock.node(root, "impact_dome", dome_paint, "NovaDome")
	dome.global_position = at + Vector3.UP * 0.05
	dome.scale = Vector3(0.4, 0.35, 0.4)
	var tw := root.create_tween().set_parallel(true)
	tw.tween_property(ring, "scale", Vector3(radius, 0.36, radius), 0.38).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(v: float): ring_paint.set_shader_parameter(&"dissolve_progress", v), 0.0, 1.0, 0.50).set_delay(0.14)
	tw.tween_property(dome, "scale", Vector3(radius * 0.78, 1.15, radius * 0.78), 0.32).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(v: float): dome_paint.set_shader_parameter(&"dissolve_progress", v), 0.0, 1.0, 0.42).set_delay(0.05)
	tw.chain().tween_callback(root.queue_free)
	if age > 0.0:
		tw.custom_step(age)
	if age < 0.25:
		Sfx.play("bone_break", at)
		Sfx.play("grave_seed", at)
	return root


## Guest-side silent replay called by InfernalMirror for all `lich_*` events.
static func mirror(parent: Node3D, event: Dictionary, age: float = 0.0) -> Node3D:
	var id := str(event.get("spell", ""))
	var cue := str(event.get("cue", ""))
	var phase := int(event.get("phase", 1))
	var at: Vector3 = event.get("at", Vector3.ZERO)
	var pts: Array = event.get("points", [at])
	var radius := float(event.get("radius", SPELLS.get(id, {}).get("radius", 2.0)))
	if cue == "begin":
		var windup := float(event.get("windup", SPELLS.get(id, {}).get("windup", 0.8)))
		return tell(parent, id, pts, radius, windup, phase, age)
	if cue != "release":
		return null
	match id:
		SOUL_VOLLEY:
			var forward: Vector3 = event.get("forward", Vector3.FORWARD)
			var count := int(event.get("count", 3))
			var spread := float(event.get("spread", 16.0))
			spawn_volley(parent, at, forward, count, spread, spell(id), null, phase, true, age)
			return null
		GRAVE_ERUPTION:
			return draw_eruptions(parent, pts, radius, phase, age)
		BLIGHT_NOVA, PHASE_PULSE:
			return draw_nova(parent, at, radius, phase, age)
		CALL_DEAD:
			return draw_eruptions(parent, pts, 1.15, phase, age)
	return null
