extends SceneTree
## Imported, consumer-visible ocular art contracts. Run after the normal import.
const Visual = preload("res://scripts/ocular_mob_visual.gd")
const DURATIONS := {"Idle": 2.0, "Walk": 0.8, "Run": 29.0 / 60.0,
	"Gaze": 2.4, "Stare": 1.5, "Jump": 0.35, "Land": 0.55,
	"Skewer": 1.25, "Bite": 0.8, "Hit": 0.35, "Death": 1.2}
var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("OCULAR_ASSET_FAIL " + description)


func make_visual(species: String, sac: bool = false):
	var visual = Visual.new()
	visual.mob_id = species
	visual.set_variant(sac)
	root.add_child(visual)
	visual.set_process(false)
	return visual


func sample(visual, clip: String, time: float) -> void:
	visual._player.play("Ocular_" + clip, 0.0)
	visual._player.seek(time, true)
	visual._skeleton.force_update_all_bone_transforms()


func point(visual, bone: String) -> Vector3:
	return visual._skeleton.get_bone_global_pose(visual._skeleton.find_bone(bone)).origin


func run() -> void:
	for species: String in ["ocular_spider", "ocular_spiderling"]:
		var visual = make_visual(species, true)
		check(visual._player != null and visual._skeleton != null, species + " has an imported animated rig")
		if visual._player == null or visual._skeleton == null:
			visual.free()
			continue
		var baby := species == "ocular_spiderling"
		var size := 0.22 if baby else 1.0
		var metadata: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/characters/ocular/ironwood_" + species + ".json"))
		for clip in DURATIONS:
			var name := "Ocular_" + str(clip)
			check(visual.has_clip(name), species + " exports " + name)
			if not visual.has_clip(name):
				continue
			var animation: Animation = visual._player.get_animation(name)
			check(absf(animation.length - float(DURATIONS[clip])) < 0.025, name + " preserves gameplay timing")
			check(absf(animation.length - float(metadata.clips[str(clip).to_lower()].duration)) < 0.025, name + " matches exported measurements")
			check(animation.loop_mode == (Animation.LOOP_LINEAR if clip in ["Idle", "Walk", "Run"] else Animation.LOOP_NONE), name + " has deliberate loop semantics")
		var body := visual._instance.find_child("OcularBody", true, false) as MeshInstance3D
		check(body != null and body.skin != null, species + " draws the actual skinned body")
		if body != null:
			check(body.mesh.get_aabb().size.x > 3.0 * size and body.mesh.get_aabb().size.x < 4.4 * size, species + " has a broad eight-legged silhouette")
			check(body.mesh.get_aabb().size.y > 1.7 * size and body.mesh.get_aabb().size.y < 2.5 * size, species + " is authored at its actual metre size")
			for surface in body.mesh.get_surface_count():
				var material := body.get_active_material(surface) as StandardMaterial3D
				check(material != null, species + " uses a native PBR surface")
				if material == null:
					continue
				check(material.albedo_texture != null and material.normal_texture != null and material.roughness_texture != null, species + " has complete embedded PBR maps")
				check(material.normal_enabled, species + " actually uses its normal map")
				var arrays := body.mesh.surface_get_arrays(surface)
				check(not (arrays[Mesh.ARRAY_TEX_UV] as PackedVector2Array).is_empty(), species + " maps its authored pigment through UVs")
		for joint in visual._skeleton.get_bone_count():
			check(absf(visual._skeleton.get_bone_rest(joint).basis.determinant()) > 0.001, species + " has invertible bind transforms")
		for side in ["l", "r"]:
			for leg in 4:
				var name := "tarsus_%d_%s" % [leg, side]
				check(visual._skeleton.find_bone(name) >= 0, species + " has independent " + name)
				if visual._skeleton.find_bone(name) < 0:
					continue
				sample(visual, "Run", 0.0)
				var start := point(visual, name)
				sample(visual, "Run", 0.20)
				check(start.distance_to(point(visual, name)) > 0.10 * size, species + " actually articulates " + name)
		sample(visual, "Walk", 0.0)
		var planted_start := point(visual, "tarsus_0_l")
		sample(visual, "Walk", 0.2)
		var planted_end := point(visual, "tarsus_0_l")
		check(absf(planted_end.y - planted_start.y) < 0.006 * size, species + " keeps stance feet planted despite body bob")
		check(absf(absf(planted_end.z - planted_start.z) - float(metadata.stride.walk) * 0.25) < 0.015 * size, species + " preserves measured in-place stride")
		var pupil: int = visual._skeleton.find_bone("pupil")
		var lid: int = visual._skeleton.find_bone("lid_upper")
		visual.set_action("gaze", 0.8)
		var dilated: Vector3 = visual._skeleton.get_bone_pose_scale(pupil)
		var peeled: Quaternion = visual._skeleton.get_bone_pose_rotation(lid)
		visual.set_action("stare", 0.7)
		var constricted: Vector3 = visual._skeleton.get_bone_pose_scale(pupil)
		check(dilated.x > constricted.x * 2.0 and constricted.x > 0.1, species + " dilates for gaze and visibly constricts for petrifying stare")
		visual.set_action("gaze", 0.0)
		check(peeled.angle_to(visual._skeleton.get_bone_pose_rotation(lid)) > 0.15, species + " peels its lid during the tell")
		visual.set_action("skewer", 0.4)
		var raised := point(visual, "tarsus_0_l")
		visual.set_action("skewer", 0.6)
		var contact := point(visual, "tarsus_0_l")
		check(raised.y > contact.y + 0.45 * size and contact.z < raised.z - 0.4 * size and absf(contact.x) < 0.5 * size, species + " front skewer converges on its victim at the authored impact")
		visual.set_action("leap", 0.2, false)
		check(visual.get_clip_name() == "Ocular_Jump", species + " crouches before launch")
		visual.set_action("leap", 1.1, true)
		check(visual.get_clip_name() == "Ocular_Jump", species + " holds an airborne leg tuck")
		visual.set_action("leap", 0.0, false)
		check(visual.get_clip_name() == "Ocular_Land", species + " selects landing only after flight")
		visual.set_action("leap", 0.55, false)
		check(absf(visual._player.current_animation_position - 0.55) < 0.02, species + " samples authoritative landing recovery")
		visual.set_action("idle", 0.0)
		var root_before: Transform3D = visual.transform
		visual.die()
		visual._animate(1.2)
		check(visual.get_clip_name() == "Ocular_Death" and point(visual, "pelvis").y < 0.9 * size, species + " completes its grounded collapse while gameplay is dead")
		check(visual.transform.is_equal_approx(root_before), species + " never moves or scales its physics-facing root")
		visual.free()
	_variant_isolation()
	print("OCULAR_ASSETS_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)


func _variant_isolation() -> void:
	var carrier = make_visual("ocular_spider", true)
	var bare = make_visual("ocular_spider", false)
	var baby = make_visual("ocular_spiderling", true)
	var sac_a := carrier._instance.find_child("OcularEggSac", true, false) as MeshInstance3D
	var sac_b := bare._instance.find_child("OcularEggSac", true, false) as MeshInstance3D
	check(sac_a != null and sac_b != null and sac_a.visible and not sac_b.visible, "sac variant isolates the actual authored mesh per adult")
	bare.set_variant(true)
	carrier.set_variant(false)
	check(not sac_a.visible and sac_b.visible, "changing carrier state does not affect its neighbour")
	check(baby._instance.find_child("OcularEggSac", true, false) == null, "newborns contain no costly sac mesh")
	baby.profile["ocular_landed"] = true
	baby.set_action("leap", 0.23, false)
	check(baby.get_clip_name() == "Ocular_Land" and absf(baby._player.current_animation_position - 0.23) < 0.02, "a first snapshot received after landing shows recovery, not a new takeoff")
	var a := carrier._instance.find_child("OcularBody", true, false) as MeshInstance3D
	var b := bare._instance.find_child("OcularBody", true, false) as MeshInstance3D
	check(a.mesh == b.mesh and a.get_active_material(0) == b.get_active_material(0), "instances share immutable meshes and PBR palettes")
	carrier.free()
	bare.free()
	baby.free()
