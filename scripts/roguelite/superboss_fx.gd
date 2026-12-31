class_name SuperbossFx
extends RefCounted
## Loop 1+ `/5` Superboss Ascensions — larger, vividly tinted titan versions of
## the biome bosses with pulsing auras, orbiting embers, and signature special effects.
## Runs identically on host and co-op guests via `spec["superboss"]` and `superboss_fx` packets.

const Fx := preload("res://scripts/vfx/mesh_vfx.gd")
const Sfx := preload("res://scripts/audio/sfx.gd")

const CRIMSON := "crimson"
const VOID := "void"
const STORM := "storm"
const GILDED := "gilded"
const PLAGUE := "plague"

const IDS: Array[String] = [CRIMSON, VOID, STORM, GILDED, PLAGUE]

const VARIANTS := {
	CRIMSON: {
		"title": "CRIMSON",
		"epithet": "Bloodfire Titan",
		"scale": 1.42,
		"color": Color(1.0, 0.16, 0.10),
		"rim": Color(1.0, 0.42, 0.14),
		"hp_mult": 1.45,
		"speed_mult": 1.22,
		"rate_mult": 1.30,
		"damage_mult": 1.18,
		"armor_dr": 0.0,
		"regen_pct": 0.0,
		"gold_mult": 1.5,
		"pulse_interval": 4.2,
	},
	VOID: {
		"title": "VOID",
		"epithet": "Abyssal Titan",
		"scale": 1.45,
		"color": Color(0.76, 0.16, 1.0),
		"rim": Color(0.95, 0.44, 1.0),
		"hp_mult": 1.40,
		"speed_mult": 1.10,
		"rate_mult": 1.25,
		"damage_mult": 1.15,
		"armor_dr": 0.0,
		"regen_pct": 0.0,
		"gold_mult": 1.5,
		"pulse_interval": 6.2,
	},
	STORM: {
		"title": "STORM",
		"epithet": "Tempest Titan",
		"scale": 1.40,
		"color": Color(0.16, 0.88, 1.0),
		"rim": Color(0.58, 0.96, 1.0),
		"hp_mult": 1.35,
		"speed_mult": 1.35,
		"rate_mult": 1.32,
		"damage_mult": 1.18,
		"armor_dr": 0.0,
		"regen_pct": 0.0,
		"gold_mult": 1.5,
		"pulse_interval": 3.6,
	},
	GILDED: {
		"title": "GILDED",
		"epithet": "Solar Colossus",
		"scale": 1.50,
		"color": Color(1.0, 0.84, 0.16),
		"rim": Color(1.0, 0.95, 0.52),
		"hp_mult": 1.65,
		"speed_mult": 1.05,
		"rate_mult": 1.15,
		"damage_mult": 1.20,
		"armor_dr": 0.40,
		"regen_pct": 0.0,
		"gold_mult": 3.0,
		"pulse_interval": 4.8,
	},
	PLAGUE: {
		"title": "PLAGUE",
		"epithet": "Venom Leviathan",
		"scale": 1.46,
		"color": Color(0.20, 1.0, 0.34),
		"rim": Color(0.55, 1.0, 0.42),
		"hp_mult": 1.55,
		"speed_mult": 1.12,
		"rate_mult": 1.18,
		"damage_mult": 1.14,
		"armor_dr": 0.0,
		"regen_pct": 0.025,
		"gold_mult": 1.5,
		"pulse_interval": 4.4,
	},
}

const OVERLAY_SHADER_CODE := """
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_back, unshaded, shadows_disabled;

uniform vec4 tint_color : source_color = vec4(1.0, 0.2, 0.12, 1.0);
uniform vec4 rim_color : source_color = vec4(1.0, 0.5, 0.2, 1.0);

void fragment() {
	float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fres = pow(1.0 - ndv, 2.15);
	float pulse = 0.78 + 0.22 * sin(TIME * 4.4 + VERTEX.y * 2.5);
	vec3 col = mix(tint_color.rgb, rim_color.rgb, fres);
	ALBEDO = col * (0.28 + 1.45 * fres) * pulse;
	ALPHA = clamp((0.16 + 0.72 * fres) * pulse, 0.0, 0.88);
}
"""

static var _overlay_shader: Shader
static var _overlay_mats: Dictionary = {}


class AuraRig extends Node3D:
	var light: OmniLight3D
	var ring: MeshInstance3D
	var _clock := 0.0

	func _process(delta: float) -> void:
		_clock = fmod(_clock + delta * 2.4, TAU * 8.0)
		if is_instance_valid(light):
			light.light_energy = 4.6 + 1.8 * sin(_clock * 1.8)
		if is_instance_valid(ring):
			ring.rotation.y += delta * 1.15
			var s := 1.0 + 0.06 * sin(_clock * 2.2)
			ring.scale = Vector3(s, 1.0, s)


static func valid(id: String) -> bool:
	return VARIANTS.has(id)


static func get_row(id: String) -> Dictionary:
	return VARIANTS.get(id, {})


static func title_of(id: String) -> String:
	return str(VARIANTS.get(id, {}).get("title", "APEX"))


static func color_of(id: String) -> Color:
	return VARIANTS.get(id, {}).get("color", Color(1.0, 0.35, 0.20))


static func roll(dice: RandomNumberGenerator, exclude: Array[String] = []) -> String:
	var pool: Array[String] = []
	for id: String in IDS:
		if id not in exclude:
			pool.append(id)
	if pool.is_empty():
		pool.assign(IDS)
	return pool[dice.randi_range(0, pool.size() - 1)]


static func _overlay_material(variant_id: String) -> ShaderMaterial:
	if _overlay_mats.has(variant_id):
		return _overlay_mats[variant_id] as ShaderMaterial
	if _overlay_shader == null:
		_overlay_shader = Shader.new()
		_overlay_shader.code = OVERLAY_SHADER_CODE
	var row: Dictionary = get_row(variant_id)
	var mat := ShaderMaterial.new()
	mat.shader = _overlay_shader
	mat.set_shader_parameter(&"tint_color", row.get("color", Color(1.0, 0.2, 0.12)))
	mat.set_shader_parameter(&"rim_color", row.get("rim", Color(1.0, 0.5, 0.2)))
	_overlay_mats[variant_id] = mat
	return mat


## Visually transform a boss into an amplified, larger, vividly tinted Superboss
## with pulsing titan light, rotating sigil ring, and orbiting embers.
static func dress(mob: Node3D, variant_id: String) -> void:
	if mob == null or not is_instance_valid(mob) or not valid(variant_id):
		return
	var row: Dictionary = get_row(variant_id)
	var scale_mult := float(row.get("scale", 1.42))
	var col: Color = row.get("color", Color(1.0, 0.2, 0.12))
	var rim: Color = row.get("rim", col)
	mob.set_meta(&"superboss", variant_id)
	mob.set_meta(&"superboss_scale", scale_mult)
	mob.set_meta(&"bar_color", col)
	mob.set_meta(&"bar_tag", "SUPERBOSS · " + str(row.get("title", "APEX")))
	if float(row.get("armor_dr", 0.0)) > 0.0:
		var prev_dr := float(mob.get_meta(&"armor_dr", 0.0))
		mob.set_meta(&"armor_dr", maxf(prev_dr, float(row.armor_dr)))
	if float(row.get("regen_pct", 0.0)) > 0.0:
		var prev_rg := float(mob.get_meta(&"vibrant_regen_pct", 0.0))
		mob.set_meta(&"vibrant_regen_pct", maxf(prev_rg, float(row.regen_pct)))
	# Amplify physical scale after rank sizing so the Superboss towers over the arena.
	if not mob.has_meta(&"superboss_scaled"):
		mob.set_meta(&"superboss_scaled", true)
		mob.scale *= scale_mult
	# Apply vivid Fresnel tint overlay across every mesh surface of the boss rig.
	var overlay := _overlay_material(variant_id)
	for child in mob.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi != null and mi.mesh != null and not str(mi.name).begins_with("Superboss"):
			mi.material_overlay = overlay
	if mob.get_node_or_null("SuperbossAura") != null:
		return
	var aura := AuraRig.new()
	aura.name = "SuperbossAura"
	mob.add_child(aura)
	var light := OmniLight3D.new()
	light.name = "SuperbossLight"
	light.light_color = col
	light.light_energy = 5.2
	light.omni_range = 18.0
	light.position = Vector3(0.0, 2.2, 0.0)
	aura.add_child(light)
	aura.light = light
	# Rotating titan ground sigil ring beneath the Superboss.
	var torus := TorusMesh.new()
	torus.inner_radius = 1.65
	torus.outer_radius = 2.05
	torus.rings = 24
	torus.ring_segments = 8
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	ring_mat.albedo_color = Color(rim.r, rim.g, rim.b, 0.72)
	ring_mat.no_depth_test = false
	var ring := MeshInstance3D.new()
	ring.name = "SuperbossRing"
	ring.mesh = torus
	ring.material_override = ring_mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.position = Vector3(0.0, 0.14, 0.0)
	aura.add_child(ring)
	aura.ring = ring
	if DisplayServer.get_name() != "headless":
		Fx.particles(aura, "diamond_ember", rim, {
			"amount": 28, "life": 1.1, "size": 0.24, "speed": 2.4,
			"direction": Vector3.UP, "spread": 68.0, "gravity": Vector3.UP * 0.6,
			"box": Vector3(1.5, 1.4, 1.5), "one_shot": false, "local": true,
		})


## Host-authoritative special effect tick for all live Superbosses.
static func step(director, delta: float) -> void:
	if director == null or director._client or not director.run_active or not director.wave_active:
		return
	var bodies: Array = director._standing_bodies()
	if bodies.is_empty():
		return
	var live_summons := 0
	for m in director._mobs:
		if is_instance_valid(m) and bool(director._mob_specs.get((m as Node).get_instance_id(), {}).get("summoned", false)):
			live_summons += 1
	for mob in director._mobs.duplicate():
		if not is_instance_valid(mob) or not bool(mob.get("alive")):
			continue
		var spec: Dictionary = director._mob_specs.get((mob as Node).get_instance_id(), {})
		var variant_id := str(spec.get("superboss", ""))
		if not valid(variant_id):
			continue
		var row: Dictionary = get_row(variant_id)
		var timer := float(mob.get_meta(&"sb_timer", 2.2)) - delta
		if timer > 0.0:
			mob.set_meta(&"sb_timer", timer)
			continue
		mob.set_meta(&"sb_timer", float(row.get("pulse_interval", 4.5)))
		_fire_effect(director, mob, variant_id, bodies, live_summons)
		if variant_id == VOID:
			live_summons += 2


static func _fire_effect(director, mob: Node3D, variant_id: String, bodies: Array, live_summons: int) -> void:
	var origin: Vector3 = mob.global_position
	var targets: Array[Vector3] = []
	for b in bodies:
		if is_instance_valid(b) and b is Node3D:
			targets.append((b as Node3D).global_position)
	match variant_id:
		CRIMSON:
			# Bloodfire Meteor Rain + Crimson Nova Ring around the Titan!
			for pt: Vector3 in targets:
				director._warn_blast(pt, true)
		VOID:
			# Abyssal Rift: summon up to 2 Shadow Thralls (capped at 6 summoned bodies) + Void Nova!
			if live_summons < 6 and is_instance_valid(director.stage):
				var spawn_n := mini(2, 6 - live_summons)
				for idx in spawn_n:
					var ang := TAU * float(idx) / float(maxi(1, spawn_n)) + float(Engine.get_physics_frames()) * 0.13
					var raw_pt := origin + Vector3(cos(ang) * 3.8, 0.0, sin(ang) * 3.8)
					var foot: Vector3 = director.stage.mob_foot(Vector2(raw_pt.x - director.stage.global_position.x, raw_pt.z - director.stage.global_position.z))
					if not foot.is_finite():
						foot = origin
					var thrall := {
						"kind": "devil", "species": "spawn", "cost": 0.0,
						"summoned": true, "life": 0.65, "speed": 1.25,
						"summoned_tint": Color(0.76, 0.22, 1.0),
					}
					director._spawn_spec(thrall, foot)
		STORM:
			# Tempest Sky-Bolts: telegraphed lightning blasts near standing players!
			for pt: Vector3 in targets:
				director._warn_blast(pt, true)
				var offset := Vector3(director._rng.randf_range(-3.2, 3.2), 0.0, director._rng.randf_range(-3.2, 3.2))
				director._warn_blast(pt + offset, true)
		GILDED:
			# Solar Judgment Shockwave: expanding golden damage pulse around the Colossus!
			var dmg: float = 18.0 * float(director.depth_damage())
			for b in bodies:
				if not is_instance_valid(b) or not (b is Node3D):
					continue
				var dist := (b as Node3D).global_position.distance_to(origin)
				if dist <= 11.5 and b.has_method("take_damage"):
					b.take_damage(dmg, -1, false)
		PLAGUE:
			# Venom Blight Pools: drop sizzling corrosive hazard zones under standing players!
			var tick_dmg: float = 7.0 * float(director.depth_damage())
			for pt: Vector3 in targets:
				director._zones.append({
					"position": pt, "radius": 3.4, "per_tick": tick_dmg,
					"left": 4.2, "clock": 0.15,
					"hostile": true, "color": Color(0.22, 1.0, 0.34),
				})
	spawn_pulse_vfx(director.stage, variant_id, origin, targets)
	director._broadcast({
		"t": "superboss_fx", "variant": variant_id, "at": origin, "targets": targets,
		"seed": director.run_seed, "field": director._floor_serial,
	})


## Render Superboss special-effect visuals on host and co-op guests.
static func spawn_pulse_vfx(parent: Node3D, variant_id: String, at: Vector3, targets: Array = []) -> void:
	if DisplayServer.get_name() == "headless" or not is_instance_valid(parent) or not parent.is_inside_tree():
		return
	var col: Color = color_of(variant_id)
	var root := Node3D.new()
	root.name = "SuperbossPulseFx"
	root.top_level = true
	parent.add_child(root)
	root.global_position = at
	var radius := 11.5 if variant_id == GILDED else 7.5
	Fx.ground(root, Transform3D(Basis.IDENTITY, at + Vector3.UP * 0.16), radius, col, 0.85)
	Fx.impact(root, at + Vector3.UP * 0.35, col, radius * 0.55)
	Fx.particles(root, "diamond_ember", col, {
		"amount": 26, "life": 0.65, "size": 0.26, "speed": 6.5,
		"direction": Vector3.UP, "spread": 75.0, "gravity": Vector3.DOWN * 5.0,
		"one_shot": true,
	})
	if variant_id == STORM:
		for raw_pt in targets:
			if raw_pt is Vector3:
				var pt: Vector3 = raw_pt
				Fx.line(root, pt + Vector3.UP * 18.0, pt + Vector3.UP * 0.2, col, 0.34, 0.42, true)
				Fx.ground(root, Transform3D(Basis.IDENTITY, pt + Vector3.UP * 0.16), 3.6, col, 0.55)
	elif variant_id == PLAGUE:
		for raw_pt in targets:
			if raw_pt is Vector3:
				var pt: Vector3 = raw_pt
				Fx.ground(root, Transform3D(Basis.IDENTITY, pt + Vector3.UP * 0.14), 3.4, col, 1.8)
	Fx.expire(root, 2.0)
