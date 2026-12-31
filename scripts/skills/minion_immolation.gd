class_name MinionImmolation
extends Node3D
## Immolated Creations passive controller & glowing Ember-Edge fire presentation.
##
## Attached dynamically to any player-summoned minion (Demon, The Bois, Skeletons,
## etc.) while its summoner owns the Immolated Creations passive. Radiates a
## fire DoT burn aura dealing 20% of the minion's maximum health per second
## (scaled by Fire Damage & Damage over Time), with AoE radius scaled by AoE
## radius bonuses (`ability_radius`).

const Elements = preload("res://scripts/elements.gd")
const Fire = preload("res://scripts/world/fire_fx.gd")
const Textures = preload("res://scripts/world/texture_library.gd")
const Kit = preload("res://scripts/world/camp_kit.gd")
const HitFeedback = preload("res://scripts/vfx/hit_feedback.gd")
const GlowShader = preload("res://scripts/skills/immolation_glow.gdshader")

const NODE_NAME := &"MinionImmolation"
const TICK_INTERVAL := 0.25
const DEFAULT_BASE_RADIUS := 3.2
const DEMON_BASE_RADIUS := 4.0
const ALLY_GROUPS := [&"skill_boys", &"skill_skeletons", &"skill_demons"]

static var _glow_mat: ShaderMaterial
static var _flame_mesh: ArrayMesh
static var _halo_mesh: QuadMesh
static var _ring_mesh: PlaneMesh
static var _ember_scene: PackedScene

var minion: Node3D
var caster
var base_radius := DEFAULT_BASE_RADIUS
var visual_scale := 1.0
var active_radius := DEFAULT_BASE_RADIUS
var _tick_clock := 0.0
var _coated: Dictionary = {}
var _ring_node: MeshInstance3D
var _embers: CPUParticles3D
var _sphere := SphereShape3D.new()
var _overlap := PhysicsShapeQueryParameters3D.new()


static func _caster_run(owner_body):
	if not is_instance_valid(owner_body):
		return null
	var run = owner_body.bonus_run() if owner_body.has_method("bonus_run") else owner_body.get("roguelite")
	if not is_instance_valid(run) or run.engine == null:
		return null
	return run


static func burn_rate(owner_body) -> float:
	var run = _caster_run(owner_body)
	if run == null:
		return 0.0
	return maxf(0.0, float(run.engine.stat("minion_immolation")))


static func is_active(owner_body) -> bool:
	return burn_rate(owner_body) > 0.0


static func aoe_multiplier(owner_body) -> float:
	var run = _caster_run(owner_body)
	if run == null:
		return 1.0
	return 1.0 + maxf(0.0, float(run.engine.stat("ability_radius")))


static func radius_for(owner_body, radius_base: float = DEFAULT_BASE_RADIUS) -> float:
	return maxf(0.5, radius_base) * aoe_multiplier(owner_body)


static func dps_for(minion_body: Node3D, owner_body) -> float:
	if not is_instance_valid(minion_body):
		return 0.0
	var rate := burn_rate(owner_body)
	if rate <= 0.0:
		return 0.0
	var run = _caster_run(owner_body)
	var hp := maxf(0.0, float(minion_body.get("max_health")))
	if hp <= 0.0:
		return 0.0
	var fire_mult := maxf(0.1, 1.0 + float(run.engine.stat("fire_damage_mult")))
	var dot_mult := maxf(0.1, 1.0 + float(run.engine.stat("dot_damage_mult")))
	return hp * rate * fire_mult * dot_mult


## Attach, update, or extinguish Immolated Creations visuals/aura on `minion_body`.
## Pass `active_override = 1` / `0` for guest replicas driven by wire state bits.
static func sync(minion_body: Node3D, owner_body, radius_base: float = DEFAULT_BASE_RADIUS,
		vscale: float = 1.0, active_override := -1) -> Node3D:
	if not is_instance_valid(minion_body) or minion_body.is_queued_for_deletion():
		return null
	var want_active: bool = (active_override > 0) if active_override >= 0 else is_active(owner_body)
	var existing = minion_body.get_node_or_null(NodePath(NODE_NAME))
	if not want_active:
		if existing != null:
			existing.extinguish()
			existing.queue_free()
		return null
	if existing == null:
		existing = new()
		existing.name = NODE_NAME
		existing.minion = minion_body
		existing.caster = owner_body
		existing.base_radius = radius_base
		existing.visual_scale = maxf(0.5, vscale)
		existing.active_radius = radius_for(owner_body, radius_base) if active_override < 0 else radius_base
		minion_body.add_child(existing)
	else:
		existing.caster = owner_body
		existing.base_radius = radius_base
		existing.visual_scale = maxf(0.5, vscale)
		var next_r := radius_for(owner_body, radius_base) if active_override < 0 else radius_base
		existing._sync_radius(next_r)
		existing._ensure_coat()
	return existing


static func step_minion(minion_body: Node3D, owner_body, delta: float,
		radius_base: float = DEFAULT_BASE_RADIUS, vscale: float = 1.0) -> void:
	var fx = sync(minion_body, owner_body, radius_base, vscale)
	if fx != null:
		fx.advance_burn(delta)


static func clear(minion_body: Node3D) -> void:
	if not is_instance_valid(minion_body):
		return
	var existing = minion_body.get_node_or_null(NodePath(NODE_NAME))
	if existing != null:
		existing.extinguish()
		existing.queue_free()


func _ready() -> void:
	_overlap.collision_mask = 2
	_overlap.shape = _sphere
	# Stagger burn-tick phase across minions so 20+ minions never fire AoE ticks on the same frame!
	_tick_clock = fmod(float(absi(get_instance_id()) % 15) * (TICK_INTERVAL / 15.0), TICK_INTERVAL)
	_build_visual()
	_sync_radius(active_radius)
	_apply_coat()


func _build_visual() -> void:
	# 1. Ember-Edge flame mantle built with the same flame-card shader as WeaponFlame.
	if _flame_mesh == null:
		var merged := Kit.Merged.new()
		var rng := RandomNumberGenerator.new()
		rng.seed = 90421
		var paint := Textures.flame_material().duplicate() as ShaderMaterial
		paint.set_shader_parameter("glow", 1.95)
		paint.set_shader_parameter("rise_speed", 1.38)
		paint.set_shader_parameter("frame_rate", 9.5)
		Fire.flame_cards(merged, paint, rng, 0.56, -0.10)
		_flame_mesh = merged.commit(self, "TorsoFlames", false).mesh as ArrayMesh
		var first := get_node_or_null("TorsoFlames") as MeshInstance3D
		if first != null:
			first.position = Vector3(0.0, 0.88 * visual_scale, 0.0)
			first.scale = Vector3.ONE * (1.35 * visual_scale)
			first.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	else:
		var torso := MeshInstance3D.new()
		torso.name = "TorsoFlames"
		torso.mesh = _flame_mesh
		torso.position = Vector3(0.0, 0.88 * visual_scale, 0.0)
		torso.scale = Vector3.ONE * (1.35 * visual_scale)
		torso.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(torso)

	var crown := MeshInstance3D.new()
	crown.name = "CrownFlames"
	crown.mesh = _flame_mesh
	crown.position = Vector3(0.0, 1.48 * visual_scale, 0.0)
	crown.scale = Vector3.ONE * (0.88 * visual_scale)
	crown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(crown)

	# 2. Warm additive corona halo matching WeaponFlame's soft ember glow.
	if _halo_mesh == null:
		var hmat := StandardMaterial3D.new()
		hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		hmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		hmat.billboard_keep_scale = true
		hmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		hmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		hmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		hmat.albedo_texture = Fire.soft_texture()
		hmat.albedo_color = Color(1.0, 0.36, 0.05, 0.54)
		_halo_mesh = QuadMesh.new()
		_halo_mesh.size = Vector2(1.75, 1.75)
		_halo_mesh.material = hmat
	var halo := MeshInstance3D.new()
	halo.name = "EmberHalo"
	halo.mesh = _halo_mesh
	halo.position = Vector3(0.0, 1.05 * visual_scale, 0.0)
	halo.scale = Vector3.ONE * visual_scale
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(halo)

	# 3. Trailing rising ember sparks (packed once so every minion shares resources).
	if _ember_scene == null:
		_embers = Fire.embers(self, 0.55, 0.42, 6)
		_embers.name = "ImmolationEmbers"
		_embers.local_coords = false
		_embers.lifetime = 0.55
		_embers.preprocess = 0.0
		_embers.initial_velocity_min = 0.45
		_embers.initial_velocity_max = 1.35
		_embers.gravity = Vector3(0.02, 1.15, 0.03)
		_embers.scale_amount_min = 1.1
		_embers.scale_amount_max = 2.0
		_embers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_embers.emitting = true
		_ember_scene = PackedScene.new()
		_ember_scene.pack(_embers)
	else:
		_embers = _ember_scene.instantiate() as CPUParticles3D
		_embers.name = "ImmolationEmbers"
		add_child(_embers)
	_embers.position = Vector3(0.0, 0.85 * visual_scale, 0.0)
	_embers.scale = Vector3.ONE * visual_scale
	_embers.emitting = true

	# 4. Ground burn-aura heat ring scaled live to the minion's exact AoE radius.
	if _ring_mesh == null:
		var rshader := Shader.new()
		rshader.code = """
shader_type spatial;
render_mode blend_add, depth_draw_never, unshaded, cull_disabled;

void fragment() {
	vec2 p = UV * 2.0 - vec2(1.0);
	float d = length(p);
	if (d > 1.0) discard;
	float ang = atan(p.y, p.x);
	float flicker = 0.82 + 0.18 * sin(TIME * 6.5 + ang * 5.0);
	float rim = smoothstep(0.84, 0.96, d) * (1.0 - smoothstep(0.96, 1.0, d));
	float inner = smoothstep(0.18, 0.94, d) * (1.0 - d) * 0.42;
	float alpha = clamp((rim * 0.62 + inner * 0.28) * flicker, 0.0, 0.72);
	vec3 col = mix(vec3(0.95, 0.24, 0.03), vec3(1.0, 0.66, 0.14), rim);
	ALBEDO = col;
	ALPHA = alpha;
}
"""
		var rmat := ShaderMaterial.new()
		rmat.shader = rshader
		_ring_mesh = PlaneMesh.new()
		_ring_mesh.size = Vector2(2.0, 2.0)
		_ring_mesh.material = rmat
	_ring_node = MeshInstance3D.new()
	_ring_node.name = "BurnAuraRing"
	_ring_node.mesh = _ring_mesh
	_ring_node.position = Vector3(0.0, 0.07, 0.0)
	_ring_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring_node)


func _sync_radius(radius: float) -> void:
	active_radius = maxf(0.5, radius)
	if is_instance_valid(_ring_node):
		_ring_node.scale = Vector3(active_radius, 1.0, active_radius)


func _ensure_coat() -> void:
	if _coated.is_empty():
		_apply_coat()


func _apply_coat() -> void:
	# Skip full-rig material_overlay on crowd minions (Boys & Skeletons) so 20+
	# burning minions don't double every skinned draw call; their torso flames,
	# crown flames, ember halo, and burn aura ring already read clearly!
	if not is_instance_valid(minion):
		return
	if minion.get("is_boy") == true or minion.is_in_group("raised_skeletons"):
		return
	var rig = minion.get("rig")
	if not is_instance_valid(rig):
		return
	if _glow_mat == null:
		_glow_mat = ShaderMaterial.new()
		_glow_mat.shader = GlowShader
	if "_hit_feedback" in minion:
		HitFeedback.stop(minion)
	for child in rig.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		if mesh == null or is_ancestor_of(mesh):
			continue
		if mesh.skin == null and mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			continue
		if _coated.has(mesh) or mesh.material_overlay == _glow_mat:
			continue
		_coated[mesh] = mesh.material_overlay
		mesh.material_overlay = _glow_mat


func extinguish() -> void:
	if is_instance_valid(_embers):
		_embers.emitting = false
	for mesh in _coated:
		if is_instance_valid(mesh) and mesh.material_overlay == _glow_mat:
			mesh.material_overlay = _coated[mesh]
	_coated.clear()


func _exit_tree() -> void:
	extinguish()


func advance_burn(delta: float) -> void:
	if delta <= 0.0 or not is_instance_valid(minion) or minion.is_queued_for_deletion() \
			or minion.get("alive") != true or minion.get("replica") == true:
		return
	if not is_instance_valid(caster) or caster.is_queued_for_deletion() \
			or not bool(caster.get("authoritative")) or caster.get("alive") != true or bool(caster.get("downed")):
		return
	var cur_radius := radius_for(caster, base_radius)
	_sync_radius(cur_radius)
	_tick_clock += delta
	while _tick_clock >= TICK_INTERVAL - 0.000001:
		_tick_clock -= TICK_INTERVAL
		_burn_tick(TICK_INTERVAL, cur_radius)


func _burn_tick(step_dt: float, radius: float) -> void:
	var dps := dps_for(minion, caster)
	var tick_base := dps * step_dt
	if tick_base <= 0.0 or not is_inside_tree():
		return
	var world_3d := get_world_3d()
	if world_3d == null:
		return
	var space := world_3d.direct_space_state
	if space == null:
		return
	var run = _caster_run(caster)
	var has_director := run != null and is_instance_valid(run.director)
	var field := int(run.director.pose_field()) if has_director else 0
	var combat = caster.get("combat")
	var source_id: int = int(combat.source_id) if is_instance_valid(combat) else int(caster.get("slot"))
	var origin: Vector3 = minion.global_position
	var max_dy := maxf(2.8, radius * 0.7)
	var radius_sq := radius * radius

	var pool: Array = []
	if has_director and run.director.has_method("live_mobs"):
		pool = run.director.live_mobs()
	if pool.is_empty():
		_sphere.radius = radius + 1.0
		_overlap.transform = Transform3D(Basis.IDENTITY, origin + Vector3.UP * 0.9)
		var seen := {}
		for entry in space.intersect_shape(_overlap, 256):
			var cid: int = int(entry.collider_id)
			if seen.has(cid):
				continue
			seen[cid] = true
			pool.append(entry.collider)
	for raw_u in pool:
		var unit := raw_u as Node3D
		if unit == null or not is_instance_valid(unit) or unit == caster or unit == minion or unit.is_queued_for_deletion():
			continue
		var diff := unit.global_position - origin
		if (diff.x * diff.x + diff.z * diff.z) > radius_sq or absf(diff.y) > max_dy:
			continue
		var is_ally := false
		for grp: StringName in ALLY_GROUPS:
			if unit.is_in_group(grp):
				is_ally = true
				break
		if is_ally:
			continue
		if unit.has_method("receive_training_hit"):
			unit.receive_training_hit(origin.direction_to(unit.global_position), tick_base)
			continue
		if unit.get("alive") != true or unit.get("replica") == true or not unit.has_method("take_damage"):
			continue
		if has_director and not unit.has_meta(&"admin_practice") \
				and int(run.director.fortune_field(run, unit)) != field:
			continue
		var amount := tick_base * Elements.exposure(unit, Elements.FIRE)
		if unit.has_method("note_attacker"):
			unit.note_attacker(caster)
		var before: float = float(unit.get("health"))
		unit.set_meta(Elements.TICK_TINT, Elements.tint(Elements.FIRE))
		unit.take_damage(amount, source_id, false)
		if not is_instance_valid(unit):
			continue
		unit.remove_meta(Elements.TICK_TINT)
		var paid := clampf(before - float(unit.get("health")), 0.0, before)
		if paid > 0.0 and unit.get("alive") == false and run != null and not unit.has_meta(&"admin_practice"):
			run.proc_hit(unit, true, paid)
