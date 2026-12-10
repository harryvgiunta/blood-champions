extends SceneTree
## Render imported, dressed WarbandBody rigs, not isolated Blender meshes. Launch
## with tools/groom_lookbook.py (also works against a preserved --main-pack).
const Looks = preload("res://scripts/warband/warband_looks.gd")
const Actor = preload("res://scripts/warband/warband_body.gd")
const Preview = preload("res://scripts/character_preview.gd")
const Armor = preload("res://scripts/armor_data.gd")
const VIEWS := {"front": 0.0, "three_quarter": 45.0, "rear": 180.0}
var stage: SubViewport
var camera: Camera3D
var key: DirectionalLight3D
var out: String
var rows: Array = []
var failed := false

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var sandbox := OS.get_environment("GROOM_PROFILE").replace("\\", "/").simplify_path()
	out = OS.get_environment("GROOM_OUT")
	if sandbox.is_empty() or out.is_empty() or DisplayServer.get_name() == "headless" or not OS.get_user_data_dir().replace("\\", "/").to_lower().begins_with(sandbox.to_lower() + "/"):
		push_error("Run python tools/groom_lookbook.py with a renderer and disposable user://")
		quit(2)
		return
	stage = SubViewport.new()
	stage.own_world_3d = true
	stage.size = Vector2i(448, 448)
	stage.msaa_3d = Viewport.MSAA_4X
	stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(stage)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("394147")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("e1e8ef")
	env.ambient_light_energy = 0.34
	stage.find_world_3d().environment = env
	key = DirectionalLight3D.new()
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 6.0
	key.light_angular_distance = 0.6
	key.light_energy = 0.72
	stage.add_child(key)
	camera = Camera3D.new()
	camera.fov = 32.0
	camera.near = 0.025
	stage.add_child(camera)
	var table := Looks.data()
	# Use real IDs, including for the optional entire beard/face fit matrix.
	# No change to the roster, appearance hash, gear economy or save.
	var found_cuts := {}
	var found_beards := {}
	var found_fits := {}
	var exhaustive := OS.get_environment("GROOM_ALL_FITS") == "1"
	for id in range(1, 4097):
		var profile := Looks.profile_for(id)
		var fit := "%s/%s" % [profile.face_name, profile.beard_name]
		if not found_cuts.has(profile.hair) or not found_beards.has(profile.beard) or (exhaustive and not found_fits.has(fit)):
			await capture(profile, id == 1)
			found_cuts[profile.hair] = true
			found_beards[profile.beard] = true
			found_fits[fit] = true
		if found_cuts.size() == table.hair.size() and found_beards.size() == table.beards.size() and (not exhaustive or found_fits.size() == table.faces.size() * table.beards.size()):
			break
	if found_cuts.size() != table.hair.size() or found_beards.size() != table.beards.size() or (exhaustive and found_fits.size() != table.faces.size() * table.beards.size()):
		push_error("Incomplete coverage of the authored style table")
		failed = true
	var manifest := FileAccess.open(out.path_join("manifest.json"), FileAccess.WRITE)
	if manifest == null:
		quit(2)
		return
	manifest.store_string(JSON.stringify({"engine": Engine.get_version_info().string,
		"renderer": RenderingServer.get_current_rendering_method(), "cases": rows}, "\t"))
	manifest.close()
	print("GROOM_LOOKBOOK cases=", rows.size(), " failed=", failed)
	quit(1 if failed else 0)

func capture(profile: Dictionary, controls: bool) -> void:
	var actor := Actor.new()
	actor.appearance = profile
	stage.add_child(actor)
	var rig = actor.rig
	# One deterministic standing pose. The camera and light move, not the man.
	rig.set_physics_process(false)
	rig.set_process(false)
	rig.set_armor(Armor.SET_IDS.find("naked"))
	rig.set_weapon("none")
	rig.advance_animation(1.0 / 60.0)
	actor._label.hide()
	var eyes := rig._looks_face.find_child(str(profile.face_name) + "_Eyes", true, false) as MeshInstance3D
	var frame := head_frame(rig, eyes)
	var center := frame * (eyes.mesh.get_aabb().get_center() + Vector3(0, 0.002, -0.035))
	var case := {"id": profile.player_id, "face": profile.face_name, "hair": profile.hair_name,
		"beard": profile.beard_name, "dye": profile.hair_tone, "skin": profile.skin, "views": {}}
	for view: String in VIEWS:
		frame_view(frame, center, float(VIEWS[view]), -1.0)
		await shot(case, view, stage)
	if controls:
		frame_view(frame, center, 0, 1.0)
		await shot(case, "relit", stage)
		frame_view(frame, center, 0, -1.0)
		var bone: int = rig.skeleton.find_bone("Head")
		var pose: Quaternion = rig.skeleton.get_bone_pose_rotation(bone)
		rig.skeleton.set_bone_pose_rotation(bone, pose * Quaternion(Vector3.UP, 0.46))
		await shot(case, "turned", stage)
		rig.skeleton.set_bone_pose_rotation(bone, pose)
		rig.set_armor_piece("head", Armor.SET_IDS.find("plate"))
		await shot(case, "helmet", stage)
		var portrait := Preview.new()
		portrait.size = Vector2(448, 448)
		root.add_child(portrait)
		portrait.set_bust(true)
		portrait.set_appearance(profile)
		portrait.rig.set_armor(Armor.SET_IDS.find("naked"))
		portrait.flash(8)
		await shot(case, "hud_portrait", portrait.viewport)
		portrait.free()
	rows.append(case)
	actor.free()

## Frame from the actual eye mesh and named bind, independent of height, yaw
## and stance. The hairline and the underside of the jaw both stay in frame.
func head_frame(rig, eyes: MeshInstance3D) -> Transform3D:
	var skeleton := rig.skeleton as Skeleton3D
	for i in eyes.skin.get_bind_count():
		if eyes.skin.get_bind_name(i) == &"Head":
			return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("Head")) * eyes.skin.get_bind_pose(i)
	push_error("Missing imported Head bind")
	failed = true
	return Transform3D.IDENTITY

func frame_view(frame: Transform3D, center: Vector3, yaw: float, side: float) -> void:
	var around := Basis(Vector3.UP, deg_to_rad(yaw))
	var stand := frame.basis * around * Vector3(0, 0.025, 0.70)
	camera.look_at_from_position(center + stand, center, Vector3.UP)
	var light := frame.basis * around * Vector3(0.85 * side, 1.0, 1.1)
	key.look_at_from_position(center + light, center, Vector3.UP)

func shot(row: Dictionary, view: String, target: SubViewport) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var name := "%03d_%s.png" % [int(row.id), view]
	var image := target.get_texture().get_image()
	if image == null or image.is_empty() or image.save_png(out.path_join(name)) != OK:
		failed = true
		push_error("Could not capture " + name)
	else:
		row.views[view] = name
