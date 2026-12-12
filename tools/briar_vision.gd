extends SceneTree
## Source plates for briar_vision.py. The stage, posed skins and camera only
## exist during the bake. Draw the original silhouettes on transparent film.

const Forest := preload("res://scripts/forest_mob_visual.gd")
const Flying := preload("res://scripts/flying_mob_visual.gd")
const Ocular := preload("res://scripts/ocular_mob_visual.gd")
const SEED := 982451653
var output: String
var film: SubViewport
var lens: Camera3D


func _initialize() -> void:
	_bake.call_deferred()


func _bake() -> void:
	output = OS.get_environment("BRIAR_OUT")
	var sandbox := OS.get_environment("BRIAR_PROFILE").replace("\\", "/").simplify_path()
	var user := OS.get_user_data_dir().replace("\\", "/").to_lower()
	if output.is_empty() or sandbox.is_empty() or not user.begins_with(sandbox.to_lower() + "/") or DisplayServer.get_name() == "headless":
		push_error("Use python tools/briar_vision.py with a display and disposable profile")
		quit(2)
		return
	seed(SEED)
	film = SubViewport.new()
	film.own_world_3d = true
	film.size = Vector2i(2304, 1536)
	film.msaa_3d = Viewport.MSAA_4X
	film.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(film)
	lens = Camera3D.new()
	film.add_child(lens)
	await _wood()
	film.size = Vector2i(1280, 1280)
	film.transparent_bg = true
	var sky := Environment.new()
	sky.background_mode = Environment.BG_COLOR
	sky.background_color = Color.BLACK
	sky.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	sky.ambient_light_color = Color("a6b8ec")
	sky.ambient_light_energy = 0.72
	film.find_world_3d().environment = sky
	_light(Vector3(-0.84, 0.52, -0.32), Color("ffdaa2"), 1.25)
	_light(Vector3(0.77, 0.13, 0.63), Color("55faff"), 4.6)
	_light(Vector3(-0.24, 0.72, 0.84), Color("ff9454"), 3.1)
	await _pose(Forest.FOREST_SCENES.hollow_warden, "Warden_Attack", 0.50, 1.78, 4.3, -0.10, 0.04)
	await _pose(Flying.FLYING_SCENES.screech_bat, "ScreechBat_Attack", 0.45, 0.65, 3.3, 0.12, -0.06)
	await _pose(Ocular.OCULAR_SCENES.ocular_spider, "Ocular_Gaze", 0.76, 1.12, 4.5, 0.14, 0.23)
	film.queue_free()
	await process_frame
	await root.get_node("Audio").finish_playback()
	print("BRIAR_PLATES complete")
	quit(0)


func _wood() -> void:
	var air := WorldEnvironmentKit.new()
	air.initial_place = "wilderness"
	film.add_child(air)
	var stage := RogueliteStage.new()
	film.add_child(stage)
	stage.build("wilderness", SEED, 0, 0)
	stage.apply_lighting(air)
	air.environment.fog_depth_begin = 4.0
	air.environment.fog_depth_end = 69.0
	air.environment.fog_light_color = Color("68cbbe")
	air.environment.fog_depth_curve = 1.5
	air.get_node("PaintedSkyKey").shadow_enabled = true
	# Bring the same timber growing on the bank down to the path for a
	# foreground frame. Keep the far windthrow oak on the skyline.
	var stand := stage.arena_layout.get_node("ForestDressing")
	for row in [["ironoak", -3.7, 14.6, 1.3], ["silver_birch", 3.0, 15.1, 1.2],
			["briar_pine", 5.4, 12.5, 1.1], ["silver_birch", -4.3, 9.8, 1.0],
			["amber_rowan", -5.6, 7.4, 1.25], ["ironoak", 4.0, 7.1, 1.2],
			["briar_pine", -3.4, 2.2, 1.4], ["briar_pine", 4.3, -3.8, 1.3]]:
		var at := stage.floor_point(Vector2(row[1], row[2])) - Vector3.UP * 0.14
		var spin := Basis(Vector3.UP, row[1]).scaled(Vector3.ONE * row[3])
		for part in ["Trunks_", "Leaves_"]:
			var grove := stand.get_node(part + row[0]) as MultiMeshInstance3D
			var tree := MeshInstance3D.new()
			tree.mesh = grove.multimesh.mesh
			tree.material_override = grove.material_override
			film.add_child(tree)
			tree.global_transform = Transform3D(spin, at)
	var sun := OmniLight3D.new()
	sun.light_color = Color("ffde79")
	sun.light_energy = 5.0
	sun.omni_range = 19.0
	film.add_child(sun)
	sun.position = stage.floor_point(Vector2(0, 3)) + Vector3.UP * 3.0
	lens.fov = 70
	lens.look_at_from_position(stage.floor_point(Vector2(0, 21)) + Vector3.UP * 2.45,
		stage.global_position + Vector3(0.4, 5.3, -19))
	await _expose("wood")
	stage.free()
	air.free()
	sun.free()
	for tree in film.get_children():
		if tree is MeshInstance3D: tree.free()


func _light(source: Vector3, tint: Color, power: float) -> void:
	var lamp := DirectionalLight3D.new()
	lamp.light_color = tint
	lamp.light_energy = power
	lamp.basis = Basis.looking_at(-source.normalized())
	film.add_child(lamp)


func _pose(scene: String, clip: String, seconds: float, height: float, span: float, yaw: float, pitch: float) -> void:
	var actor := (load(scene) as PackedScene).instantiate() as Node3D
	film.add_child(actor)
	var sac := actor.find_child("OcularEggSac", true, false) as MeshInstance3D
	if sac: sac.hide()
	var player := actor.find_child("AnimationPlayer", true, false) as AnimationPlayer
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.play(clip)
	player.seek(seconds, true)
	lens.set_orthogonal(span, 0.1, 25.0)
	var target := Vector3.UP * height
	lens.look_at_from_position(target + Vector3(yaw, pitch, -1) * 7, target)
	await _expose(clip.get_slice("_", 0))
	actor.free()


func _expose(label: String) -> void:
	for frame in 4: await RenderingServer.frame_post_draw
	var image := film.get_texture().get_image()
	if image.save_png(output.path_join(label + ".png")) != OK:
		push_error("Could not save " + label)
