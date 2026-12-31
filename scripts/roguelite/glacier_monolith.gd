class_name GlacierMonolith
extends Node3D
## Destructible Frozen Monolith tactical cover actor for the Pale Gorge biome.
## Dual-body collision assembly:
## - CoverBody (layer 1): solid cover blocking enemy projectiles, DemonFire rays,
##   and charging Glacier-Rams (tagged with `glacier_monolith` metadata).
## - HurtShell (layer 2): destructible target accepting player melee, arrows,
##   and spells via `receive_relic_hit` / `receive_cover_hit`.
## Heavy strikes (or a ramming Glacier-Ram) shatter the monolith instantly into
## explosive AoE Glacial Shrapnel that wounds, chills, and knocks back hostiles.

signal damaged(monolith_id: int, hp: float, max_hp: float, pos: Vector3, source_id: int)
signal shattered(monolith_id: int, pos: Vector3, source_id: int)

const PaleGorge := preload("res://scripts/roguelite/pale_gorge.gd")
const Elements := preload("res://scripts/elements.gd")
const Blast := preload("res://scripts/roguelite/blood_spawn_blast.gd")
const Frost := preload("res://scripts/frost_lance_wall.gd")
const Fx := preload("res://scripts/vfx/mesh_vfx.gd")
const Sfx := preload("res://scripts/audio/sfx.gd")

const DEFAULT_MAX_HP := 85.0
const HEAVY_THRESHOLD := 42.0
const LIGHT_CHIP_MULT := 0.65
const SHRAPNEL_RADIUS := 6.0
const SHRAPNEL_DAMAGE := 52.0
const SHRAPNEL_COLD_STACKS := 3
const SHRAPNEL_KNOCKBACK := 6.5
const COVER_RADIUS := 1.05
const COVER_HEIGHT := 4.2
const HURT_RADIUS := 1.38
const HURT_HEIGHT := 4.3
const SHRAPNEL_DEBRIS_COUNT := 18

static var _fallback_mesh: ArrayMesh

var id: int = 0
var max_hp: float = DEFAULT_MAX_HP
var hp: float = DEFAULT_MAX_HP
var alive: bool = true
var replica: bool = false
var scale_factor: float = 1.0
var floor_scale: float = 1.0
var director = null

var _mesh_node: MeshInstance3D
var _mat: ShaderMaterial
var _cover_body: StaticBody3D
var _cover_shape: CollisionShape3D
var _hurt_shell: MonolithHurtShell
var _hurt_shape: CollisionShape3D
var _shake_tween: Tween


## Outer layer-2 StaticBody3D exposing the combat breakable contract.
class MonolithHurtShell extends StaticBody3D:
	var alive := true
	var monolith: Node3D

	func get_aim_position() -> Vector3:
		if is_instance_valid(monolith) and monolith.has_method("get_aim_position"):
			return monolith.call("get_aim_position")
		return global_position + Vector3.UP * 1.8

	func receive_relic_hit(amount: float, source: int) -> void:
		if alive and is_instance_valid(monolith):
			monolith.call("receive_relic_hit", amount, source)

	func receive_cover_hit(amount: float, source: int, heavy := false,
			impact_dir := Vector3.ZERO) -> void:
		if alive and is_instance_valid(monolith):
			monolith.call("receive_cover_hit", amount, source, heavy, impact_dir)


## Per-floor lifecycle manager owning all GlacierMonolith instances on a Pale
## Gorge stage. Instantiated by PaleGorgeTwist.
class FloorManager extends RefCounted:
	var monoliths: Dictionary = {} # id -> GlacierMonolith
	var spent: Dictionary = {}     # id -> true

	func mount_floor(parent: Node3D, stage, owner_director,
			damage_scale := 1.0, is_replica := false) -> Array:
		clear()
		var out: Array = []
		if not is_instance_valid(parent) or stage == null:
			return out
		var specs: Array[Dictionary] = PaleGorge.monolith_specs(stage)
		var mesh: Mesh = PaleGorge.monolith_mesh(stage)
		var mono_script := load("res://scripts/roguelite/glacier_monolith.gd") as GDScript
		for i in specs.size():
			var spec: Dictionary = specs[i]
			var mono: Node3D = mono_script.new()
			var mono_id := i + 1
			mono.call(
				"configure",
				mono_id,
				float(spec.get("scale", 1.0)),
				damage_scale,
				is_replica,
				owner_director,
				mesh
			)
			parent.add_child(mono)
			mono.global_position = Vector3(spec.get("pos", Vector3.ZERO))
			mono.rotation.y = float(spec.get("yaw", 0.0))
			monoliths[mono_id] = mono
			out.append(mono)
		return out

	func get_monolith(monolith_id: int) -> Node3D:
		var m: Variant = monoliths.get(monolith_id)
		return m as Node3D if is_instance_valid(m) else null

	func live_monoliths() -> Array:
		var out: Array = []
		for m in monoliths.values():
			if is_instance_valid(m) and bool(m.get("alive")):
				out.append(m)
		return out

	func mark_spent(monolith_id: int) -> void:
		spent[monolith_id] = true

	func clear() -> void:
		for m in monoliths.values():
			if is_instance_valid(m):
				m.call("retire")
		monoliths.clear()
		spent.clear()


func configure(monolith_id: int, scale_in := 1.0, damage_scale := 1.0,
		is_replica := false, owner_director = null, shared_mesh: Mesh = null) -> void:
	id = monolith_id
	scale_factor = clampf(scale_in, 0.45, 2.5)
	floor_scale = maxf(0.1, damage_scale)
	replica = is_replica
	director = owner_director
	max_hp = DEFAULT_MAX_HP
	hp = max_hp
	alive = true
	name = "GlacierMonolith_%02d" % id
	set_meta("glacier_monolith", self)
	_build_visual(shared_mesh)
	_build_colliders()


func _build_visual(shared_mesh: Mesh) -> void:
	_mesh_node = MeshInstance3D.new()
	_mesh_node.name = "MonolithMesh"
	_mesh_node.mesh = shared_mesh if shared_mesh != null else _build_fallback_mesh()
	_mat = PaleGorge.monolith_material()
	_mat.set_shader_parameter(&"damage_ratio", 0.0)
	_mesh_node.material_override = _mat
	_mesh_node.scale = Vector3.ONE * scale_factor
	add_child(_mesh_node)


func _build_colliders() -> void:
	# Inner solid cover collider on layer 1.
	_cover_body = StaticBody3D.new()
	_cover_body.name = "CoverBody"
	_cover_body.collision_layer = 1
	_cover_body.collision_mask = 0
	_cover_body.set_meta("glacier_monolith", self)
	_cover_shape = CollisionShape3D.new()
	var cover_cyl := CylinderShape3D.new()
	cover_cyl.radius = COVER_RADIUS * scale_factor
	cover_cyl.height = COVER_HEIGHT * scale_factor
	_cover_shape.shape = cover_cyl
	_cover_shape.position = Vector3(0.0, cover_cyl.height * 0.5, 0.0)
	_cover_body.add_child(_cover_shape)
	add_child(_cover_body)
	# Outer destructible hurt shell on layer 2.
	_hurt_shell = MonolithHurtShell.new()
	_hurt_shell.name = "HurtShell"
	_hurt_shell.monolith = self
	_hurt_shell.collision_layer = 2
	_hurt_shell.collision_mask = 0
	_hurt_shell.set_meta("glacier_monolith", self)
	_hurt_shape = CollisionShape3D.new()
	var hurt_cyl := CylinderShape3D.new()
	hurt_cyl.radius = HURT_RADIUS * scale_factor
	hurt_cyl.height = HURT_HEIGHT * scale_factor
	_hurt_shape.shape = hurt_cyl
	_hurt_shape.position = Vector3(0.0, hurt_cyl.height * 0.5, 0.0)
	_hurt_shell.add_child(_hurt_shape)
	add_child(_hurt_shell)


func get_aim_position() -> Vector3:
	return global_position + Vector3.UP * (1.85 * scale_factor)


func receive_relic_hit(amount: float, source: int) -> void:
	receive_cover_hit(amount, source, amount >= HEAVY_THRESHOLD, Vector3.ZERO)


func receive_cover_hit(amount: float, source: int, heavy := false,
		impact_dir := Vector3.ZERO) -> void:
	if not alive or replica or not is_finite(amount) or amount <= 0.0:
		return
	if heavy or amount >= HEAVY_THRESHOLD:
		hp = 0.0
		_shatter(source, null, impact_dir)
		return
	hp = maxf(0.0, hp - amount * LIGHT_CHIP_MULT)
	if hp <= 0.0:
		_shatter(source, null, impact_dir)
		return
	apply_damage_visual(hp / max_hp, true)
	damaged.emit(id, hp, max_hp, global_position, source)


## Invoked when a charging Glacier-Ram slams into this monolith's CoverBody.
## Instantly shatters into AoE Glacial Shrapnel (affecting nearby hostiles
## including the ram) and signals the twist manager for co-op replication.
func shatter_by_ram(ram: Node3D, impact_dir := Vector3.ZERO) -> void:
	if not alive or replica:
		return
	hp = 0.0
	_shatter(-1, ram, impact_dir)


## Update glowing fracture cracks, shake, sparks and chip audio.
func apply_damage_visual(hp_fraction: float, play_hit := true) -> void:
	var dmg := clampf(1.0 - hp_fraction, 0.0, 1.0)
	if _mat != null:
		_mat.set_shader_parameter(&"damage_ratio", dmg)
	if not play_hit:
		return
	var hit_at := get_aim_position()
	Sfx.play("tap_stone", hit_at)
	if DisplayServer.get_name() != "headless" and is_inside_tree():
		var parent := get_parent() as Node3D
		if is_instance_valid(parent):
			var spark_anchor := Node3D.new()
			spark_anchor.top_level = true
			parent.add_child(spark_anchor)
			spark_anchor.global_position = hit_at
			Fx.particles(spark_anchor, "crystal_shard", Frost.ICE_CORE, {
				"amount": 8, "life": 0.36, "size": 0.14, "speed": 4.2,
				"spread": 75.0, "gravity": Vector3.DOWN * 7.0, "one_shot": true,
			})
			Fx.expire(spark_anchor, 0.48)
	if is_instance_valid(_mesh_node) and is_inside_tree():
		if _shake_tween != null and _shake_tween.is_valid():
			_shake_tween.kill()
		_mesh_node.position = Vector3.ZERO
		_shake_tween = create_tween()
		_shake_tween.tween_property(_mesh_node, "position:x", 0.08, 0.03)
		_shake_tween.tween_property(_mesh_node, "position:x", -0.06, 0.04)
		_shake_tween.tween_property(_mesh_node, "position:x", 0.03, 0.03)
		_shake_tween.tween_property(_mesh_node, "position:x", 0.0, 0.04)


## Co-op guest receipt for chipped damage. Never runs authoritative damage.
func apply_remote_damage(new_hp: float, play_hit := true) -> void:
	if not alive:
		return
	hp = clampf(new_hp, 0.0, max_hp)
	apply_damage_visual(hp / max_hp, play_hit)


## Co-op guest receipt for shatter (or silent late-join tombstone).
func apply_remote_shatter(play_fx := true) -> void:
	if not alive:
		return
	alive = false
	hp = 0.0
	_disable_colliders()
	if is_instance_valid(_mesh_node):
		_mesh_node.hide()
	if play_fx:
		_play_shatter_fx(Vector3.ZERO)


func retire() -> void:
	alive = false
	_disable_colliders()
	if is_instance_valid(_mesh_node):
		_mesh_node.hide()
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


func _shatter(source_id: int, killer_ram: Node3D = null, impact_dir := Vector3.ZERO) -> void:
	if not alive:
		return
	# Synchronously remove both colliders before any AoE LOS or cascading hit runs.
	var excluded: Array[RID] = []
	if is_instance_valid(_cover_body):
		excluded.append(_cover_body.get_rid())
	if is_instance_valid(_hurt_shell):
		excluded.append(_hurt_shell.get_rid())
	alive = false
	_disable_colliders()
	if is_instance_valid(_mesh_node):
		_mesh_node.hide()
	_play_shatter_fx(impact_dir)
	if not replica:
		_detonate_shrapnel(source_id, killer_ram, excluded)
	shattered.emit(id, global_position, source_id)


func _play_shatter_fx(impact_dir: Vector3) -> void:
	var origin := global_position + Vector3.UP * 1.4
	Sfx.play("monolith_shatter", origin)
	var parent := get_parent() as Node3D
	if not is_instance_valid(parent):
		return
	Frost.spawn_ice_debris(
		parent,
		global_position + Vector3.UP * 0.45,
		SHRAPNEL_DEBRIS_COUNT,
		0.85 * scale_factor,
		5.2,
		11.5,
		0.85 * scale_factor,
		impact_dir
	)
	Frost.spawn_frost_ring_wave(parent, global_position, SHRAPNEL_RADIUS, 0.40)
	if DisplayServer.get_name() != "headless":
		var burst := Node3D.new()
		burst.name = "MonolithFrostBurst"
		burst.top_level = true
		parent.add_child(burst)
		burst.global_position = origin
		Fx.particles(burst, "crystal_shard", Frost.ICE_CORE, {
			"amount": 28, "life": 0.72, "size": 0.24, "speed": 7.2,
			"radius": 0.65, "spread": 88.0,
			"gravity": Vector3.DOWN * 6.0, "one_shot": true,
		})
		Fx.expire(burst, 0.85)


func _detonate_shrapnel(source_id: int, killer_ram: Node3D, excluded: Array[RID]) -> void:
	if not is_inside_tree():
		return
	var space := get_world_3d().direct_space_state
	var origin := global_position + Vector3.UP * 1.15
	var candidates := _gather_hostiles(space, origin, killer_ram, excluded)
	var base_damage := SHRAPNEL_DAMAGE * floor_scale
	var cold_owner: Node = director if is_instance_valid(director) else self
	for mob in candidates:
		if not Blast.living(mob):
			continue
		if mob.has_meta("ironwood_player"):
			continue
		var aim := Blast.aim_of(mob)
		var flat_dist := Vector2(mob.global_position.x - global_position.x,
			mob.global_position.z - global_position.z).length()
		if flat_dist > SHRAPNEL_RADIUS + 0.35 and origin.distance_to(aim) > SHRAPNEL_RADIUS:
			continue
		if not _clear_shrapnel_line(space, origin, aim, excluded):
			continue
		var offset := mob.global_position - global_position
		offset.y = 0.0
		var push_dir := offset.normalized() if offset.length_squared() > 0.0001 else Vector3.FORWARD
		var impulse := push_dir * SHRAPNEL_KNOCKBACK
		if mob.has_method("note_impact"):
			mob.call("note_impact", impulse)
		var dmg := base_damage * Elements.exposure(mob, Elements.ICE)
		mob.call("take_damage", dmg, source_id, false)
		if not Blast.living(mob):
			continue
		Frost.apply_cold(mob, SHRAPNEL_COLD_STACKS, source_id, cold_owner)
		if mob.has_method("apply_blast_impulse"):
			mob.call("apply_blast_impulse", impulse)
		elif mob is CharacterBody3D:
			var actor := mob as CharacterBody3D
			actor.velocity += Blast.bounded_kick(actor.velocity, impulse)


func _gather_hostiles(space: PhysicsDirectSpaceState3D, origin: Vector3,
		killer_ram: Node3D, excluded: Array[RID]) -> Array[Node3D]:
	var out: Array[Node3D] = []
	var seen := {}
	if is_instance_valid(director) and director.has_method("live_mobs"):
		for mob in director.live_mobs():
			if is_instance_valid(mob) and mob is Node3D and not seen.has(mob):
				seen[mob] = true
				out.append(mob as Node3D)
	# Also sweep physics layer 2 (hostile actors) so standalone arenas, practice
	# spawns, and headless unit tests resolve shrapnel without needing director.
	var sphere := SphereShape3D.new()
	sphere.radius = SHRAPNEL_RADIUS + 0.65
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.transform = Transform3D(Basis.IDENTITY, origin)
	query.collision_mask = 2
	query.collide_with_areas = false
	query.exclude = excluded
	for hit in space.intersect_shape(query, 96):
		var col: Variant = hit.get("collider")
		if not is_instance_valid(col) or not (col is Node3D):
			continue
		var node := col as Node3D
		if node.has_meta("ironwood_player") or node.has_meta("glacier_monolith"):
			continue
		if node.has_method("take_damage") and "alive" in node and not seen.has(node):
			seen[node] = true
			out.append(node)
	if is_instance_valid(killer_ram) and not seen.has(killer_ram):
		seen[killer_ram] = true
		out.append(killer_ram)
	return out


static func _clear_shrapnel_line(space: PhysicsDirectSpaceState3D, from: Vector3,
		to: Vector3, excluded: Array[RID]) -> bool:
	if from.is_equal_approx(to):
		return true
	var start := from if from.y >= to.y else to
	var end := to if from.y >= to.y else from
	var ray := PhysicsRayQueryParameters3D.create(start, end, 1)
	ray.hit_from_inside = true
	ray.exclude = excluded
	return space.intersect_ray(ray).is_empty()


static func _build_fallback_mesh() -> ArrayMesh:
	if _fallback_mesh != null:
		return _fallback_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 6
	var base_ring: Array[Vector3] = []
	var crown_ring: Array[Vector3] = []
	for i in sides:
		var a := TAU * float(i) / float(sides)
		base_ring.append(Vector3(cos(a) * 1.05, 0.0, sin(a) * 1.05))
		crown_ring.append(Vector3(cos(a + 0.1) * 0.72, 3.35, sin(a + 0.1) * 0.72))
	var tip := Vector3(0.0, 4.25, 0.0)
	for i in sides:
		var ni := (i + 1) % sides
		var n := (base_ring[ni] - base_ring[i]).cross(crown_ring[ni] - base_ring[i]).normalized()
		for v in [base_ring[i], base_ring[ni], crown_ring[ni], base_ring[i], crown_ring[ni], crown_ring[i]]:
			st.set_normal(n)
			st.set_uv(Vector2(v.x, v.y) * 0.25)
			st.add_vertex(v)
		var nt := (crown_ring[ni] - crown_ring[i]).cross(tip - crown_ring[i]).normalized()
		for v in [crown_ring[i], crown_ring[ni], tip]:
			st.set_normal(nt)
			st.set_uv(Vector2(v.x, v.y) * 0.25)
			st.add_vertex(v)
	_fallback_mesh = st.commit()
	return _fallback_mesh
