extends Node3D
## Owns every blood stain in one scene: surface patches, weapon coatings, body
## armor tints, and the short-lived spray bursts. Spatter, body tints and weapon
## stains live for 60 seconds, fade over the last three, and surface spatter is
## recycled oldest-first when a busy fight exceeds the render budget. Death pools
## are the exception: they take their own budget and live for the corpse's five
## minutes. Created lazily by `BloodFx.field_for`.

const Palette = preload("res://scripts/blood_palette.gd")
const Perf = preload("res://scripts/perf_probe.gd")

const PATCH_SEGMENTS := 12
const PATCH_RINGS := 2
const MAX_BURSTS := 14
const MAX_WEAPON_STAINS := 8
const MAX_BODY_SPLATS := 8
## Exact human skin, face, hair, beard and eye materials left untinted so blood
## coats worn armor and garments instead of turning a player's face or hair red.
const UNTINTED_MATERIALS := [
	"Naked_Skin", "Warband_Skin", "MI_Superhero_Male",
	"MI_Eyes", "MI_Hair_1", "Warband_Hair", "Warband_Hair_Mass", "Warband_Beard",
	"Forest_Ember",
]
## Death pools are the most important stains in a fight, so they get their own
## budget: the sixty-second spatter recycling never evicts the pool a corpse
## is lying in. One death lays a main pool plus two draining lobes, so sixty
## meshes cover twenty corpses at once — more than a five-minute frontier fight
## leaves behind.
const MAX_POOLS := 60
const GROUND_MASK := 1
const PATCH_LIFT := 0.005
## Samples start in the hit's tangent plane. Follow local relief, not a stair
## or overhang on a different level.
const PROJECTION_DEPTH := 0.05
## Death pools cover a whole body, so they use a denser conformed grid than the
## spatter patches; a coarse grid would clip through terrain humps at this size.
const POOL_RINGS := 4
const POOL_SEGMENTS := 16

var max_surface_stains := 160
var lifetime := Palette.LIFETIME
var pool_lifetime := Palette.POOL_LIFETIME
var _stains: Array[Dictionary] = []
## Active per-rig blood tint passes keyed by `rig.get_instance_id()`.
var _body_tints: Dictionary = {}
var _bursts: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _query := PhysicsRayQueryParameters3D.new()
var _clearance := PhysicsShapeQueryParameters3D.new()
var _clearance_box := BoxShape3D.new()
static var _flat_splat: ArrayMesh
static var _flat_pool: ArrayMesh
## Distinct owner key for pools so `_enforce_cap` counts them separately from
## the surface spatter. Never a tree node.
var _pool_owner := RefCounted.new()
## Live death pools: world position and radius, so a body can check whether a
## foot is standing in blood. Updated as pools spawn and expire.
var _pools: Array[Dictionary] = []

func _ready() -> void:
	_rng.seed = 0xB100D
	_clearance_box.margin = 0.0
	_clearance.shape = _clearance_box
	_clearance.collision_mask = GROUND_MASK
	set_process(true)

func _process(delta: float) -> void:
	Perf.begin("blood")
	advance(delta)
	Perf.end()

# --- public field API ------------------------------------------------------

## Directional spray at a real blade/projectile contact plus flung droplets that
## mark the ground and walls around it. Body blood comes from `wound`.
func impact(at: Vector3, direction: Vector3, amount: float, headshot: bool) -> void:
	var dir := direction
	if dir.length_squared() < 0.000001:
		dir = Vector3.UP
	dir = dir.normalized()
	var weight := clampf(amount, 4.0, 60.0)
	_spawn_burst(at, dir, weight, 1.0 + (0.25 if headshot else 0.0))
	# The blow itself leaves a splat where it stopped against scenery.
	var hit := _ray(at - dir * 0.02, at + dir * 0.55, GROUND_MASK)
	if not hit.is_empty():
		var normal: Vector3 = hit.normal
		if absf(normal.y) < 0.72:
			_spawn_patch(hit, 0.20 + weight * 0.006, false)
	_fling(at, dir, weight, headshot)

## Flung droplets: short rays away from the contact, each leaving a small patch
## where it lands. A hit reads as a splash only when the blood also hits the
## floor and wall around the victim, not a single decal pinned under it.
func _fling(at: Vector3, direction: Vector3, amount: float, headshot: bool) -> void:
	var radius := clampf(0.06 + amount * 0.0045, 0.07, 0.30)
	var reach := 1.25 + minf(amount, 60.0) * 0.016
	var up := Vector3.UP if absf(direction.y) < 0.94 else Vector3.RIGHT
	var side := direction.cross(up)
	if side.length_squared() < 0.0001:
		side = direction.cross(Vector3.RIGHT)
	side = side.normalized()
	var lift := side.cross(direction).normalized()
	# The drops that fall straight off the blade, so every contact marks the
	# floor beneath it even when the fan finds no wall.
	var below := _ground_hit(at)
	if not below.is_empty():
		_spawn_patch(below, radius * 0.62, false)
	var count := 3
	if amount >= 20.0:
		count += 1
	if headshot:
		count += 1
	for index in count:
		var spin := _rng.randf() * TAU
		var tilt := _rng.randf_range(0.16, 0.78)
		var flung := (direction * cos(tilt) \
			+ (side * cos(spin) + lift * sin(spin)) * sin(tilt)).normalized()
		var hit := _ray(at, at + flung * reach * _rng.randf_range(0.55, 1.0),
			GROUND_MASK)
		if hit.is_empty():
			continue
		_spawn_patch(hit, radius * _rng.randf_range(0.45, 1.0), false)

## A head coming off: the neck throws a fountain rather than a splash. Two wide
## bursts - one up and along the shaft, one down the shot - and a ring of soaks
## on the floor around the body, so a decapitation reads from across the room
## instead of only at the stump.
func arterial(at: Vector3, direction: Vector3, amount: float, scale: float = 1.0) -> void:
	var size_scale := clampf(scale, 0.35, 2.5)
	var weight := clampf(amount, 10.0, 90.0)
	var throw := direction
	if throw.length_squared() < 0.000001:
		throw = Vector3.UP
	throw = throw.normalized()
	_spawn_burst(at, (Vector3.UP * 1.3 + throw * 0.45).normalized(),
		weight * 2.2, size_scale * 1.6)
	_spawn_burst(at, throw, weight * 1.1, size_scale * 1.2, -0.35)
	for index in 6:
		var angle := TAU * float(index) / 6.0 + _rng.randf() * 0.5
		var reach := (0.30 + _rng.randf_range(0.0, 0.85)) * size_scale
		var point := at + Vector3(cos(angle) * reach, 0.0, sin(angle) * reach)
		var hit := _ground_hit(point)
		if hit.is_empty():
			continue
		_spawn_patch(hit, clampf(0.09 + weight * 0.0045, 0.12, 0.42) * size_scale, false)
	# Flung as well as sprayed: the fall from a fountain marks the ground it
	# lands on, and two fans reach further than one.
	_fling(at, Vector3.UP, weight, true)
	_fling(at, throw, weight, true)

## Damage that actually landed: body coating, floor spatter, and the death
## pool. `rig` may be null for a target with no visible body.
func wound(rig: Node3D, at: Vector3, amount: float, headshot: bool,
		lethal: bool, scale: float) -> void:
	var size_scale := clampf(scale, 0.35, 2.5)
	if is_instance_valid(rig):
		_stain_body(rig, at, amount, headshot, lethal, size_scale)
	var radius := clampf(0.14 + amount * 0.0075, 0.16, 0.62) * size_scale
	_ground_splat(at, radius)
	if lethal:
		_spawn_pool(at, size_scale)
		_spawn_burst(at + Vector3(0.0, 0.12 * size_scale, 0.0), Vector3.UP,
			maxf(amount, 24.0) * 1.6, size_scale * 1.25, 0.55)

## Someone else's blood on this body: the claw, paw or muzzle that struck. No
## floor decal — the victim's `wound` already owns the ground. The scatter stays
## local to the point that was hit, so a douse lands on the face of the body
## instead of the whole spine strip.
func bloodied(rig: Node3D, at: Vector3, amount: float, scale: float) -> void:
	var size_scale := clampf(scale, 0.35, 2.5)
	if is_instance_valid(rig):
		_stain_body(rig, at, amount, false, false, size_scale, true)
	_spawn_burst(at, Vector3.UP, maxf(amount, 6.0) * 0.7, size_scale * 0.65, 0.45)

## Wet coating on the blade that dealt the blow. Parented to the weapon node so
## it tracks every swing and socket change.
func stain_weapon(anchor: Node3D, amount: float, scale: float) -> void:
	if not is_instance_valid(anchor):
		return
	var box := _anchor_bounds(anchor)
	if box.size.length_squared() < 0.000001:
		return
	var center := box.get_center()
	var axis := 2
	if box.size.x >= box.size.y and box.size.x >= box.size.z:
		axis = 0
	elif box.size.y >= box.size.z:
		axis = 1
	var tip := Vector3.ZERO
	var component: float = center[axis]
	tip[axis] = -1.0 if component < 0.0 else 1.0
	var thin := 0
	for candidate in 3:
		if candidate == axis:
			continue
		if thin == axis or box.size[candidate] < box.size[thin]:
			thin = candidate
	var wide := 3 - axis - thin
	var thin_axis := Vector3.ZERO
	thin_axis[thin] = 1.0
	var wide_axis := Vector3.ZERO
	wide_axis[wide] = 1.0
	var blade_length: float = box.size[axis]
	var blade_value = anchor.get("blade_length") if "blade_length" in anchor else null
	if blade_value != null:
		blade_length = maxf(float(blade_value), 0.05)
	# Thin, sparse coating: a few small specks and a narrow smear.
	var droplet := clampf(blade_length * 0.012, 0.004, 0.010) * scale
	var lateral := clampf(blade_length * 0.020, 0.006, 0.022)
	var surface := clampf(blade_length * 0.012, 0.005, 0.010)
	var droplet_count := 2
	if amount >= 30.0:
		droplet_count += 1
	# Every drop is the same sphere. Upload only these instance transforms,
	# not a freshly read-back and re-triangulated copy for every contact.
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = Palette.blot_mesh()
	batch.instance_count = droplet_count + 1
	for index in droplet_count:
		var side := 1.0 if index % 2 == 0 else -1.0
		var normal := thin_axis * side
		var radius := droplet * _rng.randf_range(0.7, 1.3)
		var side_offset := (1.0 if _rng.randf() < 0.5 else -1.0) \
			* _rng.randf_range(0.35, 0.85)
		var position := tip * blade_length * _rng.randf_range(0.14, 0.46) \
			+ wide_axis * side_offset * lateral \
			+ normal * surface
		var size := Vector3(radius, radius * 0.22, radius * _rng.randf_range(0.8, 1.5))
		batch.set_instance_transform(index,
			Transform3D(_basis_from_y(normal) * Basis.from_scale(size), position))
	# A narrow, short smear: a thin dragged cut, not a thick coating.
	var smear_length := blade_length * _rng.randf_range(0.12, 0.22)
	var smear_width := lateral * _rng.randf_range(0.6, 1.0)
	var smear_side := 1.0 if _rng.randf() < 0.5 else -1.0
	var smear_normal := thin_axis * smear_side
	var smear := Transform3D(
		_basis_yz(smear_normal, tip) * Basis.from_scale(
			Vector3(smear_width, 0.004, smear_length)),
		tip * blade_length * _rng.randf_range(0.16, 0.34) \
			+ wide_axis * _rng.randf_range(0.15, 0.5) * lateral * smear_side \
			+ smear_normal * surface)
	batch.set_instance_transform(droplet_count, smear)
	var node := MultiMeshInstance3D.new()
	node.name = "BloodCoating"
	node.set_meta("blood_stain", "coating")
	node.multimesh = batch
	node.material_override = Palette.blot_material()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	anchor.add_child(node)
	node.position = center
	_register_stain(node, anchor, "group", MAX_WEAPON_STAINS, lifetime)

func surface_stain_count() -> int:
	var count := 0
	for stain in _stains:
		if stain.owner == null and is_instance_valid(stain.node):
			count += 1
	return count

func stain_count() -> int:
	return _stains.size() + _body_tints.size()

func burst_count() -> int:
	return _bursts.size()

func clear_all() -> void:
	for stain in _stains:
		if is_instance_valid(stain.node):
			(stain.node as Node).queue_free()
	for entry: Dictionary in _body_tints.values():
		_restore_body_tint(entry)
	for burst in _bursts:
		if is_instance_valid(burst.node):
			(burst.node as Node).queue_free()
	_stains.clear()
	_body_tints.clear()
	_bursts.clear()
	_pools.clear()

# --- lifetime --------------------------------------------------------------

func advance(delta: float) -> void:
	for index in range(_stains.size() - 1, -1, -1):
		var stain: Dictionary = _stains[index]
		var node = stain.node
		if not is_instance_valid(node):
			_stains.remove_at(index)
			continue
		stain.age = float(stain.age) + delta
		var remaining := float(stain.life) - float(stain.age)
		if remaining <= Palette.FADE_SECONDS:
			_apply_fade(stain, clampf(remaining / Palette.FADE_SECONDS, 0.0, 1.0))
		if remaining <= 0.0:
			(node as Node).queue_free()
			_stains.remove_at(index)
	var expired_tints: Array = []
	for key in _body_tints:
		var entry: Dictionary = _body_tints[key]
		if not is_instance_valid(entry.rig):
			expired_tints.append(key)
			continue
		entry.age = float(entry.age) + delta
		var remaining := float(entry.life) - float(entry.age)
		if remaining <= 0.0:
			_restore_body_tint(entry)
			expired_tints.append(key)
		elif remaining <= Palette.FADE_SECONDS:
			_set_tint_amount(entry,
				float(entry.intensity) * clampf(remaining / Palette.FADE_SECONDS, 0.0, 1.0))
	for key in expired_tints:
		_body_tints.erase(key)
	for index in range(_bursts.size() - 1, -1, -1):
		var burst: Dictionary = _bursts[index]
		burst.age = float(burst.age) + delta
		if not is_instance_valid(burst.node) or float(burst.age) >= float(burst.life):
			if is_instance_valid(burst.node):
				(burst.node as Node).queue_free()
			_bursts.remove_at(index)
	for index in range(_pools.size() - 1, -1, -1):
		if not is_instance_valid(_pools[index].node):
			_pools.remove_at(index)

## True when a world point is inside a live death pool. Pools are flat on the
## ground, so the check is a radius in the floor plane plus a height band: a
## rooftop above a street pool is not standing in it.
func is_in_blood(at: Vector3) -> bool:
	for pool in _pools:
		if not is_instance_valid(pool.node) or not pool.node.is_inside_tree():
			continue
		var center: Vector3 = pool.node.global_position
		if absf(at.y - center.y) > 0.8:
			continue
		var offset := at - center
		offset.y = 0.0
		if offset.length() <= float(pool.radius) * 1.1:
			return true
	return false

## A bloody footprint: an elongated patch in the travel direction, like a
## real foot print. `direction` is the horizontal travel vector. `strength`
## is 0..1 — the first steps in a pool are dense, later ones fade.
func footprint(at: Vector3, direction: Vector3, strength: float) -> void:
	if strength <= 0.01:
		return
	var hit := _ray(at + Vector3(0.0, 0.3, 0.0), at + Vector3(0.0, -1.5, 0.0),
		GROUND_MASK)
	if hit.is_empty():
		return
	var normal: Vector3 = hit.normal
	if normal.y < 0.35:
		return
	var dir := direction
	dir.y = 0.0
	if dir.length_squared() < 0.0001:
		dir = Vector3.FORWARD
	dir = dir.slide(normal).normalized()
	var side := normal.cross(dir).normalized()
	# Foot-sized: ~25 cm long, ~11 cm wide, scaled by how bloody the step is.
	var length := 0.125 * (0.7 + strength * 0.3)
	var width := 0.055 * (0.7 + strength * 0.3)
	var center: Vector3 = hit.position
	var vertices := PackedVector3Array()
	var samples := PackedInt32Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	# Enough samples to resolve the print's silhouette and tread, small enough
	# that two steps a second never costs anything.
	var rows := 7
	var cols := 7
	for row in rows:
		var t := float(row) / float(rows - 1)
		var taper := 0.75 + 0.25 * t
		var along := (t - 0.5) * length * 2.0
		for col in cols:
			var s := (float(col) / float(cols - 1) - 0.5) * 2.0
			var offset := dir * along + side * (s * width * taper)
			var point := _project(center + offset, normal, hit.rid)
			if not point.is_finite():
				samples.append(-1)
				continue
			samples.append(vertices.size())
			vertices.append(point - center)
			uvs.append(Vector2(t, float(col) / float(cols - 1)))
	for row in rows - 1:
		for col in cols - 1:
			var a := row * cols + col
			var b := a + 1
			var c := a + cols
			var d := c + 1
			_triangle(indices, samples[a], samples[c], samples[b])
			_triangle(indices, samples[b], samples[c], samples[d])
	var mesh := _surface_mesh(vertices, normal, uvs, indices)
	if mesh == null:
		return
	var patch := MeshInstance3D.new()
	patch.set_meta("blood_stain", "footprint")
	patch.mesh = mesh
	# Per-instance material so each step carries its own alpha: the first steps
	# in a pool are dense, later ones wipe off as the blood runs out.
	var mat := Palette.footprint_material().duplicate()
	mat.albedo_color.a = clampf(0.35 + strength * 0.65, 0.15, 1.0)
	patch.material_override = mat
	_mount_patch(patch, hit)
	# Named after parenting so every print gets a readable, unique name instead
	# of the engine's @MeshInstance3D@N fallback.
	patch.name = "BloodFootprint"
	# Footprints fade with the floor spatter and share its render budget; they
	# are not tied to the five-minute pool that made them.
	_register_stain(patch, null, "patch", max_surface_stains, lifetime)

func _apply_fade(stain: Dictionary, factor: float) -> void:
	var node = stain.node
	if not is_instance_valid(node):
		return
	if str(stain.kind) in ["patch", "soak"]:
		(node as GeometryInstance3D).transparency = 1.0 - factor
	else:
		(node as Node3D).scale = (stain.scale as Vector3) * maxf(factor, 0.001)

func _register_stain(node: Node, stain_owner, kind: String, cap: int,
		life: float) -> void:
	var entry := {"node": node, "owner": stain_owner, "kind": kind, "age": 0.0,
		"life": life, "scale": (node as Node3D).scale if node is Node3D else Vector3.ONE}
	_stains.append(entry)
	_enforce_cap(stain_owner, cap)

func _enforce_cap(stain_owner, cap: int) -> void:
	var count := 0
	for stain in _stains:
		if stain.owner != stain_owner or not is_instance_valid(stain.node):
			continue
		if (stain.node as Node).is_queued_for_deletion():
			continue
		count += 1
	var excess := count - cap
	var index := 0
	while excess > 0 and index < _stains.size():
		var stain: Dictionary = _stains[index]
		if stain.owner != stain_owner or not is_instance_valid(stain.node) \
				or (stain.node as Node).is_queued_for_deletion():
			index += 1
			continue
		if is_instance_valid(stain.node):
			(stain.node as Node).queue_free()
		_stains.remove_at(index)
		excess -= 1

# --- body and weapon stains ------------------------------------------------

## Adds localized organic blood splots & drip streaks onto the rig's worn
## armor/garment geometry at the actual hit spot via a shared `next_pass`
## shader (never washes the entire character red!).
func _stain_body(rig: Node3D, at: Vector3, amount: float, headshot: bool,
		lethal: bool, scale: float, localized: bool = false) -> void:
	var key := rig.get_instance_id()
	var entry: Dictionary = _body_tints.get(key, {})
	if entry.is_empty():
		var pass_mat := Palette.new_blood_tint_material()
		entry = {
			"rig": rig,
			"pass": pass_mat,
			"passes": [pass_mat],
			"intensity": 0.0,
			"age": 0.0,
			"life": lifetime,
			"slots": [],
			"wrapped_keys": {},
			"splats": [],
			"splat_seeds": [],
			"splat_cursor": 0,
		}
	_apply_tint_surfaces(entry, rig)
	if (entry.slots as Array).is_empty():
		return
	var base_r := clampf(0.19 + amount * 0.0022, 0.19, 0.27) * clampf(scale, 0.80, 1.15)
	base_r = clampf(base_r, 0.17, 0.28)
	if headshot:
		base_r = clampf(base_r * 0.92, 0.16, 0.26)
	elif lethal:
		base_r = clampf(base_r * 1.08, 0.21, 0.29)
	# Place splots on the actual outer torso/back/flank surface in unskinned mesh
	# space (`VERTEX` in `blood_tint.gdshader`). Centering at (0, y, 0) buried
	# the sphere inside hollow torsos and robes so almost nothing showed up.
	var surface_hits := _body_surface_hits(entry, rig, at, headshot, lethal)
	var base_strength := clampf(0.88 + amount * 0.004, 0.88, 1.0)
	for hit_index in surface_hits.size():
		var splot_r := base_r if hit_index == 0 else clampf(base_r * _rng.randf_range(0.82, 0.96), 0.15, 0.28)
		var drip := _rng.randf_range(0.28, 0.56) if not localized else _rng.randf_range(0.16, 0.34)
		_append_body_splot(entry, surface_hits[hit_index], splot_r, drip,
			base_strength if hit_index == 0 else base_strength * _rng.randf_range(0.86, 1.0))
	var remaining := float(entry.life) - float(entry.age)
	var current_factor := clampf(remaining / Palette.FADE_SECONDS, 0.0, 1.0) \
		if remaining < Palette.FADE_SECONDS else 1.0
	var prev_intensity := float(entry.intensity) * current_factor
	var next_intensity := 0.90 if prev_intensity <= 0.01 else minf(1.0, prev_intensity + 0.05)
	if lethal:
		next_intensity = 1.0
	entry.intensity = clampf(next_intensity, 0.0, 1.0)
	entry.age = 0.0
	entry.life = lifetime
	_sync_body_splats(entry)
	_set_tint_amount(entry, float(entry.intensity))
	_body_tints[key] = entry


func _body_rest_bounds(entry: Dictionary) -> AABB:
	var combined := AABB()
	var first := true
	for slot: Dictionary in entry.slots:
		var m := slot.get("mesh") as MeshInstance3D
		if not is_instance_valid(m) or m.mesh == null:
			continue
		var b := m.get_aabb()
		if b.size.length_squared() < 0.0001:
			continue
		if first:
			combined = b
			first = false
		else:
			combined = combined.merge(b)
	return combined


func _body_surface_hits(entry: Dictionary, rig: Node3D, world_at: Vector3,
		headshot: bool, lethal: bool) -> Array[Vector3]:
	var box := _body_rest_bounds(entry)
	if box.size.length_squared() < 0.01:
		var fallback := Vector3(0.0, 1.50 if headshot else 1.15, 0.16)
		var out: Array[Vector3] = [fallback]
		return out
	var ref_mesh: MeshInstance3D = null
	for slot: Dictionary in entry.slots:
		var m := slot.get("mesh") as MeshInstance3D
		if is_instance_valid(m) and m.is_inside_tree():
			ref_mesh = m
			break
	var center := box.get_center()
	var size := box.size
	var half_x := size.x * 0.5
	var half_z := size.z * 0.5
	# Estimate vertical band from the hit relative to the rig height (not the
	# posed/crouched mesh transform, which shifted `VERTEX` splots onto collars).
	var t_y := 0.80 if headshot else _rng.randf_range(0.56, 0.72)
	if not headshot and ref_mesh != null and is_instance_valid(rig) and rig.is_inside_tree():
		var local_hit := ref_mesh.to_local(world_at)
		var raw_t := (local_hit.y - box.position.y) / maxf(size.y, 0.1)
		if raw_t > 0.25 and raw_t < 0.90:
			t_y = clampf(lerpf(t_y, raw_t, 0.35), 0.42 if not lethal else 0.38, 0.76)
	var hit_y := box.position.y + size.y * t_y
	var hits: Array[Vector3] = []
	var quadruped := size.z > size.x * 1.4 and size.z > size.y * 1.1
	if quadruped:
		var flank_x := half_x * 0.78
		var span_z := size.z * 0.28
		var z_a := center.z + _rng.randf_range(-span_z, span_z)
		var z_b := center.z + _rng.randf_range(-span_z, span_z)
		hits.append(Vector3(flank_x, hit_y, z_a))
		hits.append(Vector3(-flank_x, clampf(hit_y + _rng.randf_range(-0.14, 0.14), box.position.y + size.y * 0.40, box.end.y - 0.12), z_b))
		if lethal:
			hits.append(Vector3(_rng.randf_range(-0.10, 0.10), box.position.y + size.y * 0.74, center.z + _rng.randf_range(-span_z, span_z)))
		return hits
	# Humanoid / robed bodies: place splots right on the outer front AND back
	# torso/robe surfaces so blood reads cleanly from both combat and camera angles.
	# Clamp X to the torso core so T-pose arm extents don't fling splots off-body.
	var torso_x := minf(half_x * 0.34, 0.20)
	var depth_z := minf(half_z * 0.86, 0.36)
	var y_back := clampf(hit_y + _rng.randf_range(-0.10, 0.08), box.position.y + size.y * 0.42, box.end.y - 0.12)
	var y_front := clampf(hit_y + _rng.randf_range(-0.10, 0.08), box.position.y + size.y * 0.42, box.end.y - 0.12)
	hits.append(Vector3(_rng.randf_range(-torso_x, torso_x), y_front, center.z + depth_z))
	hits.append(Vector3(_rng.randf_range(-torso_x, torso_x), y_back, center.z - depth_z))
	if lethal:
		var side := -1.0 if _rng.randf() < 0.5 else 1.0
		hits.append(Vector3(side * torso_x * 1.15, box.position.y + size.y * _rng.randf_range(0.45, 0.70), center.z + _rng.randf_range(-depth_z * 0.5, depth_z * 0.5)))
	return hits


func _append_body_splot(entry: Dictionary, local_pos: Vector3, radius: float,
		drip_len: float, strength: float) -> void:
	var splats: Array = entry.splats
	var seeds: Array = entry.splat_seeds
	var v_splat := Vector4(local_pos.x, local_pos.y, local_pos.z, radius)
	var v_seed := Vector4(_rng.randf_range(0.0, 99.0), drip_len, strength, 0.0)
	if splats.size() < MAX_BODY_SPLATS:
		splats.append(v_splat)
		seeds.append(v_seed)
	else:
		var idx := int(entry.splat_cursor) % MAX_BODY_SPLATS
		splats[idx] = v_splat
		seeds[idx] = v_seed
		entry.splat_cursor = (idx + 1) % MAX_BODY_SPLATS


func _sync_body_splats(entry: Dictionary) -> void:
	var splats: Array = entry.get("splats", [])
	var seeds: Array = entry.get("splat_seeds", [])
	var count := mini(splats.size(), MAX_BODY_SPLATS)
	var packed_splats := PackedVector4Array()
	var packed_seeds := PackedVector4Array()
	packed_splats.resize(MAX_BODY_SPLATS)
	packed_seeds.resize(MAX_BODY_SPLATS)
	for i in MAX_BODY_SPLATS:
		packed_splats[i] = splats[i] if i < count else Vector4.ZERO
		packed_seeds[i] = seeds[i] if i < count else Vector4.ZERO
	for pass_mat: ShaderMaterial in entry.passes:
		pass_mat.set_shader_parameter(&"splat_count", count)
		pass_mat.set_shader_parameter(&"splats", packed_splats)
		pass_mat.set_shader_parameter(&"splat_seeds", packed_seeds)

func _apply_tint_surfaces(entry: Dictionary, rig: Node3D) -> void:
	var candidates := _tint_meshes(rig)
	var slots: Array = entry.slots
	var wrapped_keys: Dictionary = entry.wrapped_keys
	var base_pass: ShaderMaterial = entry.pass
	var passes: Array = entry.passes
	for mesh_node: MeshInstance3D in candidates:
		var mesh_id := mesh_node.get_instance_id()
		if mesh_node.material_override != null:
			var slot_key := "%d:override" % mesh_id
			if wrapped_keys.has(slot_key):
				continue
			var active := mesh_node.material_override
			if not _is_tintable_material(active):
				continue
			var dup := active.duplicate() as Material
			var pass_mat := _chain_tint_pass(base_pass, passes, active.next_pass)
			dup.next_pass = pass_mat
			mesh_node.material_override = dup
			wrapped_keys[slot_key] = true
			slots.append({"mesh": mesh_node, "surface": -1, "override": true,
				"orig": active, "wrapped": dup})
			continue
		for surface in mesh_node.mesh.get_surface_count():
			var slot_key := "%d:%d" % [mesh_id, surface]
			if wrapped_keys.has(slot_key):
				continue
			var active := mesh_node.get_active_material(surface)
			if not _is_tintable_material(active):
				continue
			var orig_override := mesh_node.get_surface_override_material(surface)
			var dup := active.duplicate() as Material
			var pass_mat := _chain_tint_pass(base_pass, passes, active.next_pass)
			dup.next_pass = pass_mat
			mesh_node.set_surface_override_material(surface, dup)
			wrapped_keys[slot_key] = true
			slots.append({"mesh": mesh_node, "surface": surface, "override": false,
				"orig": orig_override, "wrapped": dup})

func _chain_tint_pass(base_pass: ShaderMaterial, passes: Array, existing_next: Material) -> ShaderMaterial:
	if existing_next == null:
		return base_pass
	var chained := base_pass.duplicate() as ShaderMaterial
	chained.set_meta("blood_tint", true)
	chained.next_pass = existing_next
	passes.append(chained)
	return chained

func _set_tint_amount(entry: Dictionary, value: float) -> void:
	for pass_mat: ShaderMaterial in entry.passes:
		pass_mat.set_shader_parameter(&"amount", value)

func _restore_body_tint(entry: Dictionary) -> void:
	for slot: Dictionary in entry.slots:
		var mesh_node := slot.mesh as MeshInstance3D
		if not is_instance_valid(mesh_node):
			continue
		if bool(slot.override):
			if mesh_node.material_override == slot.wrapped:
				mesh_node.material_override = slot.orig
		else:
			var surface := int(slot.surface)
			if mesh_node.get_surface_override_material(surface) == slot.wrapped:
				mesh_node.set_surface_override_material(surface, slot.orig)
	(entry.slots as Array).clear()
	(entry.wrapped_keys as Dictionary).clear()
	if entry.has("splats"):
		(entry.splats as Array).clear()
	if entry.has("splat_seeds"):
		(entry.splat_seeds as Array).clear()
	_sync_body_splats(entry)
	_set_tint_amount(entry, 0.0)

func _tint_meshes(rig: Node3D) -> Array[MeshInstance3D]:
	var ignored: Array[Node] = []
	if rig.has_method("weapon_anchor"):
		var held = rig.weapon_anchor()
		if is_instance_valid(held):
			ignored.append(held)
	for property in ["_melee_weapon", "_bow"]:
		var held = rig.get(property)
		if is_instance_valid(held):
			ignored.append(held as Node)
	var all: Array[MeshInstance3D] = []
	var skinned: Array[MeshInstance3D] = []
	for node in rig.find_children("*", "MeshInstance3D", true, false):
		var mesh_node := node as MeshInstance3D
		if mesh_node == null or mesh_node.mesh == null or not mesh_node.is_visible_in_tree():
			continue
		if mesh_node.has_meta("blood_stain") or mesh_node.is_in_group(&"mesh_vfx_surfaces"):
			continue
		var skip := false
		for root in ignored:
			if root == mesh_node or (is_instance_valid(root) and root.is_ancestor_of(mesh_node)):
				skip = true
				break
		if skip:
			continue
		var ancestor := mesh_node.get_parent()
		while ancestor != null and ancestor != rig:
			if ancestor is BoneAttachment3D:
				skip = true
				break
			ancestor = ancestor.get_parent()
		if skip:
			continue
		all.append(mesh_node)
		if mesh_node.skin != null:
			skinned.append(mesh_node)
	return skinned if not skinned.is_empty() else all

func _is_tintable_material(mat: Material) -> bool:
	if mat == null:
		return false
	var mat_name := str(mat.resource_name)
	if mat_name in UNTINTED_MATERIALS:
		return false
	if mat_name.begins_with("Warband_Eye") or mat_name.begins_with("Warband_Beard"):
		return false
	if mat is BaseMaterial3D:
		var base := mat as BaseMaterial3D
		if base.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			return false
		# Skip emissive eyes, embers and flames without skipping creature skins/fur
		# (e.g. `Fur_Beast`) that carry an emission map for subtle rim accents.
		if base.emission_enabled:
			var lower := mat_name.to_lower()
			if lower.contains("eye") or lower.contains("iris") or lower.contains("ember") \
					or lower.contains("glow") or lower.contains("flame") or lower.contains("fire"):
				return false
	return true

## An arrow carries a smear, not a blade coating: a wet skim on the shaft just
## behind the head and two specks. Sized from the shaft, never the fletching.
func stain_projectile(anchor: Node3D, amount: float) -> void:
	if not is_instance_valid(anchor) or not anchor.is_inside_tree():
		return
	var bounds := _anchor_bounds(anchor)
	if bounds.size.length_squared() < 0.000001:
		return
	var center := bounds.get_center()
	var axis := 2
	if bounds.size.x >= bounds.size.y and bounds.size.x >= bounds.size.z:
		axis = 0
	elif bounds.size.y >= bounds.size.z:
		axis = 1
	var shaft := center
	var component: float = center[axis]
	shaft[axis] = -1.0 if component < 0.0 else 1.0
	var thin := 0
	for candidate in 3:
		if candidate == axis:
			continue
		if thin == axis or bounds.size[candidate] < bounds.size[thin]:
			thin = candidate
	var wide := 3 - axis - thin
	var thin_axis := Vector3.ZERO
	thin_axis[thin] = 1.0
	var wide_axis := Vector3.ZERO
	wide_axis[wide] = 1.0
	var length: float = bounds.size[axis]
	var shaft_radius := clampf(length * 0.008, 0.004, 0.011)
	var smear_length := clampf(0.018 + amount * 0.0008, 0.018, 0.05)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var side := 1.0 if _rng.randf() < 0.5 else -1.0
	var normal := thin_axis * side
	var smear_center: Vector3 = shaft * length * _rng.randf_range(0.70, 0.88)
	var first := _wrap_shaft(tool, smear_center, normal, wide_axis, shaft, shaft_radius,
		smear_length * 0.5, shaft_radius * 0.9, 0)
	for index in 2:
		var speck_side := 1.0 if _rng.randf() < 0.5 else -1.0
		first = _wrap_shaft(tool, smear_center + shaft * _rng.randf_range(-0.02, 0.02),
			thin_axis * speck_side, wide_axis, shaft,
			shaft_radius * _rng.randf_range(0.5, 0.9), 0.004, 0.0035, first)
	var mesh := tool.commit()
	if mesh == null or mesh.get_surface_count() == 0:
		return
	var node := MeshInstance3D.new()
	node.name = "BloodSmear"
	node.set_meta("blood_stain", "coating")
	node.mesh = mesh
	node.material_override = Palette.soak_material(_rng.randi() % Palette.SPLAT_VARIANTS)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	anchor.add_child(node)
	node.position = center
	_register_stain(node, anchor, "group", MAX_WEAPON_STAINS, lifetime)

## Lays a small textured band around a thin shaft so the stain curves with it.
func _wrap_shaft(tool: SurfaceTool, center: Vector3, normal: Vector3,
		across: Vector3, axis: Vector3, radius: float, half_length: float,
		half_wide: float, first: int) -> int:
	# A band, never a full wrap: a shaft painted right round reads as goo.
	var rings := 2
	var segments := 2
	for row in rings + 1:
		var along := float(row) / float(rings) * 2.0 - 1.0
		for column in segments + 1:
			var sideways := float(column) / float(segments) * 2.0 - 1.0
			var turn := sideways * half_wide / maxf(radius + 0.0015, 0.002)
			var direction := (normal * cos(turn) + across * sin(turn)).normalized()
			var point: Vector3 = center + axis * (along * half_length) \
				+ direction * (radius + 0.0015)
			tool.set_normal(direction)
			tool.set_uv(Vector2(along * 0.5 + 0.5, sideways * 0.5 + 0.5))
			tool.add_vertex(point)
	var stride := segments + 1
	for row in rings:
		for column in segments:
			var a := first + row * stride + column
			var b := a + 1
			var c := a + stride
			var d := c + 1
			tool.add_index(a)
			tool.add_index(c)
			tool.add_index(b)
			tool.add_index(b)
			tool.add_index(c)
			tool.add_index(d)
	return first + (rings + 1) * stride

func _anchor_bounds(anchor: Node3D) -> AABB:
	var combined := AABB()
	var first := true
	var inverse := anchor.global_transform.affine_inverse()
	for node in anchor.find_children("*", "MeshInstance3D", true, false):
		var mesh_node := node as MeshInstance3D
		if mesh_node == null or mesh_node.mesh == null or mesh_node.has_meta("blood_stain"):
			continue
		var local: AABB = inverse * mesh_node.global_transform * mesh_node.get_aabb()
		if first:
			combined = local
			first = false
		else:
			combined = combined.merge(local)
	return combined

func _basis_from_y(up: Vector3) -> Basis:
	var y := up.normalized()
	if y.length_squared() < 0.0001:
		y = Vector3.UP
	var x := y.cross(Vector3.FORWARD)
	if x.length_squared() < 0.0001:
		x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)

func _basis_yz(y_dir: Vector3, z_dir: Vector3) -> Basis:
	var y := y_dir.normalized()
	if y.length_squared() < 0.0001:
		y = Vector3.UP
	var z := z_dir - y * z_dir.dot(y)
	if z.length_squared() < 0.0001:
		z = y.cross(Vector3.RIGHT)
	z = z.normalized()
	var x := y.cross(z).normalized()
	return Basis(x, y, z)

# --- floor patches ---------------------------------------------------------

## Drop from the contact, not from above a possible overhang. Head hits and
## airborne wounds need the same reach as other ground effects.
func _ground_hit(at: Vector3, min_up: float = 0.35) -> Dictionary:
	var hit := _ray(at + Vector3.UP * 0.05, at + Vector3.DOWN * 6.0, GROUND_MASK)
	if not hit.is_empty() and (hit.normal as Vector3).y < min_up:
		return {}
	return hit

## One main splat under the wound plus smaller satellites around it, so the
## floor around a hit is speckled instead of carrying a single tidy disc.
func _ground_splat(at: Vector3, radius: float) -> void:
	var specks := 2
	if radius >= 0.30:
		specks += 1
	for index in specks + 1:
		var spread := 0.20 if index == 0 else _rng.randf_range(0.26, 0.95)
		var speck := radius if index == 0 else radius * _rng.randf_range(0.16, 0.44)
		_ground_patch(at, speck, spread)

func _ground_patch(at: Vector3, radius: float, spread: float) -> void:
	var offset := Vector3(_rng.randf_range(-spread, spread), 0.0,
		_rng.randf_range(-spread, spread))
	var hit := _ground_hit(at + offset, 0.42)
	if hit.is_empty():
		return
	_spawn_patch(hit, radius, false)

## Blood pooling under a corpse: a main pool wide enough to read around the
## body's silhouette, then two lobes draining out from under the body. Pools
## live for `pool_lifetime` (five minutes, matching the corpse) instead of the
## sixty-second spatter lifetime, and have their own render budget.
func _spawn_pool(at: Vector3, scale: float) -> void:
	var hit := _ground_hit(at)
	if hit.is_empty():
		return
	_grow_pool(hit, 0.74 * scale, 0.28, 1.1, true)
	# The lobes creep out past the corpse so the pool is visible from above the
	# body, the way blood keeps running out of a body that has stopped moving.
	for index in 2:
		var angle := _rng.randf() * TAU
		var distance := _rng.randf_range(0.75, 1.35) * scale
		var offset := Vector3(cos(angle), 0.0, sin(angle)) * distance
		var lobe := _ground_hit(at + offset)
		if lobe.is_empty():
			continue
		_grow_pool(lobe,
			_rng.randf_range(0.20, 0.30) * scale, 0.30,
			_rng.randf_range(1.8, 3.2), false)

func _grow_pool(hit: Dictionary, radius: float, start_scale: float,
		seconds: float, creep: bool) -> MeshInstance3D:
	# Fit the largest footprint first. Growing a clipped mesh beyond its
	# sampled radius would push the rim back out over the edge.
	var growth := 1.18 if creep else 1.0
	var pool := _spawn_patch(hit, radius * growth, true)
	if pool == null:
		return null
	var final_size := pool.scale
	var full_size := final_size / growth
	pool.scale = full_size * start_scale
	var tween := pool.create_tween()
	tween.tween_property(pool, "scale", full_size, seconds) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if creep:
		tween.tween_property(pool, "scale", final_size, 12.0) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_pools.append({"node": pool, "radius": radius})
	return pool

func _spawn_patch(hit: Dictionary, radius: float, pool: bool) -> MeshInstance3D:
	var center: Vector3 = hit.position
	var normal: Vector3 = hit.normal
	var variant := _rng.randi() % Palette.SPLAT_VARIANTS
	var phase_seed := variant * 37 + _rng.randi() % 97
	var mesh := _flat_disk(pool) if _clear_flat_floor(hit, radius) \
		else _radial_mesh(center, normal, radius, phase_seed, pool, hit.rid)
	if mesh == null:
		return null
	var patch := MeshInstance3D.new()
	patch.name = "BloodPool" if pool else "BloodSplat"
	patch.set_meta("blood_stain", "pool" if pool else "splat")
	patch.mesh = mesh
	if mesh == _flat_splat or mesh == _flat_pool:
		patch.scale = Vector3(radius, 1.0, radius)
	patch.material_override = Palette.pool_material() if pool \
		else Palette.patch_material(variant)
	_mount_patch(patch, hit)
	if pool:
		_register_stain(patch, _pool_owner, "patch", MAX_POOLS, pool_lifetime)
	else:
		_register_stain(patch, null, "patch", max_surface_stains, lifetime)
	return patch

## The field tracks lifetimes, but the surface owns the geometry. Consecutive
## islands reuse the same world coordinates with different floor heights.
func _mount_patch(patch: MeshInstance3D, hit: Dictionary) -> void:
	var surface := hit.collider as Node3D
	var origin: Vector3 = hit.position + hit.normal * PATCH_LIFT
	patch.transform = surface.global_transform.affine_inverse() * Transform3D(patch.basis, origin)
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	patch.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	surface.add_child(patch)

## The lifted island's IslandGround is a single box, offset on its body. A
## level centre normal alone says nothing about the rest of a stain: its rim
## can cross the edge, or catch a stair, boulder or even a thin overhang.
func _clear_flat_floor(hit: Dictionary, radius: float) -> bool:
	var normal: Vector3 = hit.normal
	if not normal.is_equal_approx(Vector3.UP):
		return false
	var body := hit.collider as StaticBody3D
	if body == null or PhysicsServer3D.body_get_shape_count(hit.rid) != 1:
		return false # Never exclude unexamined sibling shapes on a compound body.
	var owner_id := body.shape_find_owner(hit.shape)
	var box := body.shape_owner_get_shape(owner_id, 0) as BoxShape3D
	if box == null:
		return false
	var pose := body.global_transform * body.shape_owner_get_transform(owner_id)
	if not pose.basis.y.is_equal_approx(Vector3.UP) \
			or not pose.basis.is_conformal() or not is_equal_approx(pose.basis.x.length_squared(), 1.0):
		return false
	var center: Vector3 = hit.position
	var local := pose.affine_inverse() * center
	var half := box.size * 0.5
	# Stay off rounded physics edges as well as the mathematical edge.
	var reach := radius + box.margin
	if absf(local.y - half.y) > 0.001 or absf(local.x) + reach >= half.x \
			or absf(local.z) + reach >= half.z:
		return false
	# One overlap covers every projection ray's path down to the known floor.
	# Do not cache clearance: props can move even when the floor never does.
	_clearance_box.size = Vector3(2.0 * radius, PROJECTION_DEPTH + PATCH_LIFT, 2.0 * radius)
	_clearance.transform = Transform3D(Basis.IDENTITY,
		center + Vector3.UP * ((PROJECTION_DEPTH - PATCH_LIFT) * 0.5))
	_clearance.exclude = [hit.rid]
	return get_world_3d().direct_space_state.intersect_shape(_clearance, 1).is_empty()

func _flat_disk(pool: bool) -> ArrayMesh:
	if pool:
		if _flat_pool == null:
			_flat_pool = _radial_mesh(Vector3.ZERO, Vector3.UP, 1.0, 0, true)
		return _flat_pool
	if _flat_splat == null:
		_flat_splat = _radial_mesh(Vector3.ZERO, Vector3.UP, 1.0, 0, false)
	return _flat_splat

## Both paths have the same radial silhouette, UV axes and surface lift. Only
## the conformed path drops each vertex onto the actual floor or wall.
func _radial_mesh(center: Vector3, normal: Vector3, radius: float, phase_seed: int,
		pool: bool, support: RID = RID()) -> ArrayMesh:
	var project := support.is_valid()
	var rings := POOL_RINGS if pool else PATCH_RINGS
	var segments := POOL_SEGMENTS if pool else PATCH_SEGMENTS
	var up := normal.normalized()
	var side := up.cross(Vector3.FORWARD)
	if side.length_squared() < 0.001:
		side = up.cross(Vector3.RIGHT)
	side = side.normalized()
	var back := side.cross(up).normalized()
	# Unknown horizontal terrain still gets every projection ray. Sample the
	# template's own vertices so the exact same disk can be used if all agree.
	var all_level := project and up.is_equal_approx(Vector3.UP)
	var phase := 0.0 if all_level else float(phase_seed % 628) * 0.01
	var vertices := PackedVector3Array()
	var samples := PackedInt32Array([0])
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	vertices.append(Vector3.ZERO)
	uvs.append(Vector2(0.5, 0.5))
	for ring in range(1, rings + 1):
		var fraction := float(ring) / float(rings)
		for segment in segments:
			var angle := TAU * float(segment) / float(segments) + phase
			var tangent := side * cos(angle) + back * sin(angle)
			var target := center + tangent * radius * fraction
			var point := target
			if project:
				# Stop at the first gap along each spoke, even if the outer
				# ring would reach solid ground on the far side.
				if ring > 1 and samples[samples.size() - segments] < 0:
					samples.append(-1)
					continue
				point = _project(target, up, support)
				if not point.is_finite():
					all_level = false
					samples.append(-1)
					continue
				if all_level and absf(point.y - center.y) > 0.0005:
					all_level = false
			samples.append(vertices.size())
			vertices.append(point - center)
			uvs.append(Vector2(0.5, 0.5) + Vector2(cos(angle), sin(angle)) * 0.5 * fraction)
	if all_level:
		return _flat_disk(pool)
	for segment in segments:
		_triangle(indices, 0, samples[1 + segment], samples[1 + (segment + 1) % segments])
	for ring in range(1, rings):
		var outer := 1 + ring * segments
		var inner := outer - segments
		for segment in segments:
			var next := (segment + 1) % segments
			_triangle(indices, samples[inner + segment], samples[outer + segment], samples[inner + next])
			_triangle(indices, samples[inner + next], samples[outer + segment], samples[outer + next])
	return _surface_mesh(vertices, up, uvs, indices)

func _project(target: Vector3, normal: Vector3, support: RID) -> Vector3:
	var reach := normal * PROJECTION_DEPTH
	var hit := _ray(target + reach, target - reach, GROUND_MASK)
	if hit.is_empty() or hit.rid != support or (hit.normal as Vector3).dot(normal) < 0.7:
		return Vector3.INF
	return hit.position

## Missing samples have no vertex. Never stretch a triangle into empty space.
func _triangle(indices: PackedInt32Array, a: int, b: int, c: int) -> void:
	if a < 0 or b < 0 or c < 0:
		return
	indices.append(a)
	indices.append(b)
	indices.append(c)

func _surface_mesh(vertices: PackedVector3Array, normal: Vector3, uvs: PackedVector2Array,
		indices: PackedInt32Array) -> ArrayMesh:
	if indices.is_empty():
		return null
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	normals.fill(normal)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func _ray(from: Vector3, to: Vector3, mask: int) -> Dictionary:
	if not is_inside_tree():
		return {}
	_query.from = from
	_query.to = to
	_query.collision_mask = mask
	return get_world_3d().direct_space_state.intersect_ray(_query)

# --- spray -----------------------------------------------------------------

func _spawn_burst(at: Vector3, direction: Vector3, amount: float, scale: float,
		up_bias: float = 0.0) -> void:
	while _bursts.size() >= MAX_BURSTS:
		var oldest: Dictionary = _bursts.pop_front()
		if is_instance_valid(oldest.node):
			(oldest.node as Node).queue_free()
	var burst := CPUParticles3D.new()
	burst.name = "BloodSpray"
	burst.one_shot = true
	burst.amount = clampi(int(round(26.0 + amount * 2.2)), 28, 120)
	burst.lifetime = _rng.randf_range(0.42, 0.80)
	burst.explosiveness = 0.92
	burst.direction = (direction + Vector3.UP * up_bias).normalized()
	burst.spread = 58.0
	burst.initial_velocity_min = 1.7 * scale
	burst.initial_velocity_max = 4.4 * scale
	burst.gravity = Vector3(0.0, -10.4, 0.0)
	# Drops, not motes: sub-millimetre specks vanished against the terrain, so
	# the spray uses pebble-to-marble droplets that read at combat distance.
	burst.scale_amount_min = 0.005 * scale
	burst.scale_amount_max = 0.012 * scale
	burst.mesh = Palette.drop_mesh()
	burst.material_override = Palette.drop_material()
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	burst.color = Color(1.0, 1.0, 1.0, 1.0)
	burst.local_coords = false
	burst.top_level = true
	burst.position = at
	add_child(burst)
	burst.emitting = true
	_bursts.append({"node": burst, "age": 0.0, "life": burst.lifetime + 0.6})
