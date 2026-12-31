extends SceneTree
## Verifies that every Briarwood (wilderness) arena at real lifted gameplay height
## (y = 650 m) builds a dense, physically grounded forest with:
## - sculpted subterranean root collars & surface buttress roots on every species
## - zero floating trees in empty sky
## - zero roots overhanging cliff edges
## - zero trees planted on top of bare Cover* boulders
## - solid colliders + spawn exclusion on all interior clearing trees

const Stage = preload("res://scripts/roguelite/roguelite_stage.gd")
const Land = preload("res://scripts/roguelite/arena_land.gd")
const TreeKit = preload("res://scripts/world/tree_kit.gd")
const Woodland = preload("res://scripts/roguelite/arena_woodland.gd")

var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("BRIARWOOD_FOREST_FAIL: " + why)


func _verify_root_meshes() -> void:
	var style := WorldStyle.frontier()
	for species: String in Woodland.SPECIES:
		var variants: Array[Dictionary] = []
		await TreeKit.fill_variants(variants, style.species_by_id(species), 48017 + species.hash(), 1, Callable())
		_check(variants.size() == 1, "%s failed to build variant" % species)
		var v: Dictionary = variants[0]
		var mesh: ArrayMesh = v.trunk
		var aabb := mesh.get_aabb()
		var base_r: float = float(v.base_radius)
		_check(aabb.position.y <= -0.95, "%s trunk lacks subterranean root collar (min_y=%.2f)" % [species, aabb.position.y])
		var root_half := maxf(absf(aabb.position.x), maxf(absf(aabb.end.x), maxf(absf(aabb.position.z), absf(aabb.end.z))))
		_check(root_half >= base_r * 2.0, "%s lacks spreading surface roots (reach=%.2f, base_r=%.2f)" % [species, root_half, base_r])


func _verify_arena(variation: int) -> void:
	var stage := Stage.new()
	stage.stage_index = 0
	stage.position = Stage.centre_for(0) # Real lifted island at y = 650 m
	root.add_child(stage)
	await stage.build("wilderness", 71001, 0, variation)
	await physics_frame
	await process_frame

	var layout := stage.arena_layout
	var id := layout.id
	var stand := layout.get_node_or_null("ForestDressing") as Node3D
	_check(stand != null, "%s: missing ForestDressing" % id)
	if stand == null:
		stage.free()
		return

	# Gather all Cover* boulder footprints in local space to ensure ZERO trees on boulders.
	var boulders: Array[Dictionary] = []
	for rock: MeshInstance3D in layout.model.find_children("Cover*", "MeshInstance3D", true, false):
		var rbox: AABB = (stand.global_transform.affine_inverse() * rock.global_transform) * rock.get_aabb()
		var center := rbox.get_center()
		boulders.append({"xz": Vector2(center.x, center.z), "r": maxf(rbox.size.x, rbox.size.z) * 0.5})

	var total_trunks := 0
	var hill_trunks := 0
	var floor_trunks := 0
	var floating := 0
	var on_boulder := 0
	var cliff_overhang := 0

	for mm: MultiMeshInstance3D in stand.find_children("Trunks_*", "MultiMeshInstance3D", true, false):
		var multi := mm.multimesh
		if multi == null:
			continue
		for idx in multi.instance_count:
			total_trunks += 1
			var xf := multi.get_instance_transform(idx)
			var at := xf.origin
			var xz := Vector2(at.x, at.z)
			var floor_y: float = layout.sample_height(xz)
			if is_finite(floor_y):
				floor_trunks += 1
				# Must sit embedded on flat meadow soil, never floating, never on a boulder,
				# and strictly clear of the pre-baked NavigationMesh.
				if absf(at.y - floor_y) > 0.35:
					floating += 1
				var on_floor := 0
				for k in 8:
					var a := TAU * float(k) / 8.0
					var ry: float = layout.sample_height(xz + Vector2(cos(a), sin(a)) * 1.0)
					if is_finite(ry):
						if absf(ry - floor_y) > 0.35:
							floating += 1
							break
						on_floor += 1
				if on_floor < 5:
					floating += 1
				for b in boulders:
					if xz.distance_to(b.xz as Vector2) < float(b.r) + 1.2:
						on_boulder += 1
						break
				_check(layout.nav_clear(xz, 1.05), "%s: floor tree at %s intrudes on baked NavigationMesh" % [id, str(xz)])
				# Must be excluded from mob spawn ground so mobs never spawn inside a trunk.
				_check(not layout.ground(xz, 0.5), "%s: floor tree at %s not registered in layout.ground()" % [id, str(xz)])
			else:
				hill_trunks += 1
				var hit := Land.sample_bank(id, xz)
				if not bool(hit.valid) or (hit.normal as Vector3).y < 0.55 or at.y > float(hit.y) - 0.05 or at.y < float(hit.y) - 1.35:
					floating += 1
					continue
				# Verify 8 surrounding root points stay supported on mossy soil (no cliff overhang).
				var cy := float(hit.y)
				for k in 8:
					var a := TAU * float(k) / 8.0
					var p := xz + Vector2(cos(a), sin(a)) * 1.35
					var rh := Land.sample_bank(id, p)
					if is_finite(float(layout.sample_height(p))) or not bool(rh.valid) or (rh.normal as Vector3).y < 0.40 or float(rh.y) < cy - 1.05:
						cliff_overhang += 1
						break

	var timber := stand.get_node_or_null("RootedTimber") as StaticBody3D
	var colliders := timber.get_child_count() if timber != null else 0
	var mounds := stand.get_node_or_null("RootMounds") as MultiMeshInstance3D
	var mound_cnt := mounds.multimesh.instance_count if mounds != null and mounds.multimesh != null else 0

	print("BRIARWOOD_CHECK %s total=%d hill=%d floor=%d colliders=%d mounds=%d floating=%d boulder=%d overhang=%d" % [
		id, total_trunks, hill_trunks, floor_trunks, colliders, mound_cnt, floating, on_boulder, cliff_overhang])

	_check(total_trunks >= 250, "%s: too few forest trees (%d < 250)" % [id, total_trunks])
	_check(hill_trunks >= 220, "%s: sparse surrounding woodland (%d < 220)" % [id, hill_trunks])
	_check(floor_trunks >= 8, "%s: too few soil-rooted interior trees (%d < 8)" % [id, floor_trunks])
	_check(colliders == floor_trunks, "%s: RootedTimber colliders (%d) != floor trees (%d)" % [id, colliders, floor_trunks])
	_check(mound_cnt == floor_trunks, "%s: RootMounds (%d) != floor trees (%d)" % [id, mound_cnt, floor_trunks])
	_check(floating == 0, "%s: %d floating or poorly seated trees" % [id, floating])
	_check(on_boulder == 0, "%s: %d trees intersecting Cover* boulders" % [id, on_boulder])
	_check(cliff_overhang == 0, "%s: %d hillside trees with roots overhanging cliffs" % [id, cliff_overhang])

	if id == "open_bowl":
		var oak := stand.get_node_or_null("BriarWindthrow") as MeshInstance3D
		_check(oak != null, "open_bowl: missing BriarWindthrow landmark")
		if oak != null:
			var oh := Land.sample_bank(id, Vector2(oak.position.x, oak.position.z))
			_check(bool(oh.valid) and oak.position.y < float(oh.y) - 0.4,
				"open_bowl: BriarWindthrow not embedded into hillside (oak_y=%.2f bank_y=%.2f)" % [oak.position.y, float(oh.y)])

	stage.free()
	await process_frame


func _run() -> void:
	await _verify_root_meshes()
	for v in 5:
		await _verify_arena(v)
	print("BRIARWOOD_FOREST_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(int(failures != 0))
