extends SceneTree
## From an imported project: godot --headless --path . --script res://tools/bake_blood_profiles.gd
## Rebuild after changing garments, bind skeletons, mounting transforms or the
## BloodSurface sampling recipe. Only publish the table after every mesh bakes.
const ProfileData = preload("res://scripts/blood_profile_data.gd")
const Measure = preload("res://scripts/blood_profile_measure.gd")
const OUT := "res://assets/vfx/blood/garment_profiles.res"
const CHARACTERS := "res://assets/characters/"
const RANGER := "ironwood_ranger.glb"

# List required inputs, rather than letting a deleted GLB silently shrink the bake.
const NATIVE := [RANGER, "ironwood_wolf.glb",
	"devils/ironwood_beast.glb", "devils/ironwood_cinder_devil.glb",
	"devils/ironwood_gargoyle.glb", "devils/ironwood_hell_goat.glb",
	"devils/ironwood_spawn.glb", "devils/ironwood_succubus.glb",
	"forest/ironwood_gallowsroot.glb", "forest/ironwood_hollow_warden.glb",
	"forest/ironwood_ossuary_stalker.glb"]
const REBOUND := ["armor/ironwood_makeshift.glb", "armor/ironwood_naked.glb",
	"armor/ironwood_briarwood.glb", "armor/ironwood_hollow.glb",
	"armor/ironwood_sanctuary.glb", "armor/ironwood_causeway.glb", "armor/ironwood_gorge.glb",
	"devils/fitted/ironwood_devil_gargoyle.glb", "devils/fitted/ironwood_devil_hell_goat.glb",
	"devils/fitted/ironwood_devil_spawn.glb", "devils/fitted/ironwood_devil_succubus.glb",
	"watchers/ironwood_watcher_gallowsroot.glb", "watchers/ironwood_watcher_hollow_warden.glb",
	"watchers/ironwood_watcher_ossuary_stalker.glb"]
const LOOKS := ["warband/ironwood_faces.glb", "warband/ironwood_hair.glb"]

var _data := ProfileData.new()

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var ranger := _instance(RANGER)
	if ranger == null:
		quit(1)
		return
	var rig := ranger.find_children("*", "Skeleton3D", true, false)
	if rig.size() != 1:
		push_error("Expected one reference skeleton in " + RANGER)
		ranger.free()
		quit(1)
		return
	var ranger_skeleton := rig[0] as Skeleton3D
	for file: String in NATIVE + REBOUND + LOOKS:
		var model := ranger if file == RANGER else _instance(file)
		var reference := ranger_skeleton if file not in NATIVE else null
		var ok := model != null and _bake_model(model, file, reference)
		if model != null and model != ranger:
			model.free()
		if not ok:
			ranger.free()
			quit(1)
			return
	ranger.free()
	var err := ResourceSaver.save(_data, OUT, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		push_error("Could not save %s: %s" % [OUT, error_string(err)])
		quit(1)
		return
	print("Baked %d garment panels to %s" % [_data.panels.size(), OUT])
	quit()


func _instance(file: String) -> Node:
	var scene := load(CHARACTERS + file) as PackedScene
	if scene == null:
		push_error("Missing required character scene: " + file)
		return null
	return scene.instantiate()


func _bake_model(model: Node, file: String, reference: Skeleton3D) -> bool:
	var count := 0
	# Include initially hidden pieces too (kit swaps, head variants and death).
	for mesh_node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mesh_node.skin == null:
			continue
		var skeleton := reference
		if skeleton == null:
			skeleton = mesh_node.get_node_or_null(mesh_node.skeleton) as Skeleton3D
		if skeleton == null or mesh_node.mesh == null:
			push_error("Missing skeleton or mesh on %s:%s" % [file, mesh_node.name])
			return false
		# Archer._looks_instance mounts a fresh identity node with just mesh and
		# skin. Armor and body skins repoint the skeleton path but keep the
		# imported mesh's *local* transform, exactly what measure_bones reads.
		if file in LOOKS:
			mesh_node.transform = Transform3D.IDENTITY
		var key := ProfileData.panel_key(mesh_node)
		if key.is_empty():
			push_error("Missing stable mesh or skin path on %s:%s" % [file, mesh_node.name])
			return false
		# A separate call per mesh gives even small accessories their own entire
		# sampling budget instead of striding past them in a whole-body sample.
		var measurement := Measure.measure_bones(skeleton, [mesh_node])
		var bones: Dictionary = measurement.get("bones", {})
		if bones.is_empty():
			push_error("No bone panel for %s:%s (%s)" % [file, mesh_node.name, key])
			return false
		var panel := {}
		for index: int in bones:
			var carrier: Dictionary = bones[index]
			carrier.erase("skeleton")
			carrier["lookup"] = _bake_lookup(carrier.radii, carrier.peak)
			carrier.erase("radii")
			panel[skeleton.get_bone_name(index)] = carrier
		if _data.panels.has(key) and (_data.panels[key] != panel
				or _data.panel_transforms[key] != mesh_node.transform):
			push_error("Authored panel key describes different rest panels: " + key)
			return false
		_data.panels[key] = panel
		_data.panel_transforms[key] = mesh_node.transform
		count += 1
	if count == 0:
		push_error("No skinned meshes in required scene: " + file)
		return false
	print("%s: %d panels" % [file, count])
	return true


## Resolve BloodSurface's four-corner outer shell and sparse seam rule once,
## so the baked carrier needs just one radius read at the point of impact.
func _bake_lookup(radii: PackedFloat32Array, peak: float) -> PackedFloat32Array:
	var lookup := PackedFloat32Array()
	lookup.resize(Measure.CELLS)
	for band in Measure.AXIAL_BANDS:
		var next_band := mini(band + 1, Measure.AXIAL_BANDS - 1)
		for bucket in Measure.ANGLE_BUCKETS:
			var next_bucket := (bucket + 1) % Measure.ANGLE_BUCKETS
			var cell := band * Measure.ANGLE_BUCKETS + bucket
			var outer := maxf(maxf(radii[cell], radii[band * Measure.ANGLE_BUCKETS + next_bucket]),
				maxf(radii[next_band * Measure.ANGLE_BUCKETS + bucket], radii[next_band * Measure.ANGLE_BUCKETS + next_bucket]))
			lookup[cell] = outer if outer > 0.0 else _seam_radius(radii, band, bucket, peak)
	return lookup


func _seam_radius(radii: PackedFloat32Array, band: int, bucket: int, peak: float) -> float:
	# First occupied ring wins. Within it, minimize the squared weighted
	# distance; preserve scan order on ties, just like the raw carrier lookup.
	for reach in range(1, 4):
		var best := -1
		var best_distance := 0
		for dy in range(-reach, reach + 1):
			var y := band + dy
			if y < 0 or y >= Measure.AXIAL_BANDS:
				continue
			for dx in range(-reach, reach + 1):
				if maxi(absi(dy), absi(dx)) != reach:
					continue
				var x := posmod(bucket + dx, Measure.ANGLE_BUCKETS)
				var cell := y * Measure.ANGLE_BUCKETS + x
				var distance := 2 * dy * dy + dx * dx
				if radii[cell] > 0.0 and (best < 0 or distance < best_distance):
					best = cell
					best_distance = distance
		if best >= 0:
			return radii[best]
	return peak
