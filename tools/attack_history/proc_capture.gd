extends SceneTree
## Archive presentation fixture. All effect geometry/shaders and flight clocks come
## from the selected runtime. This is NOT a gameplay/proc-roll verification.
var world := Node3D.new()
var effect_root: Node3D
var director
var fx
var projectile_script
var fortune_script
var label := Label.new()
var draw := -1
var row := {}
var rows: Array[Dictionary] = []
var config := {}
var out := ""
var failed := false

func _initialize() -> void:
	RenderingServer.frame_post_draw.connect(func(): draw += 1)
	call_deferred("_run")

func _run() -> void:
	out = OS.get_environment("IRONWOOD_PROC_OUT")
	var sandbox := OS.get_environment("IRONWOOD_PROC_PROFILE").replace("\\", "/").to_lower()
	if DisplayServer.get_name() == "headless" or out.is_empty() or sandbox.is_empty() or not OS.get_user_data_dir().replace("\\", "/").to_lower().begins_with(sandbox + "/"):
		push_error("Use proc_capture.py capture: rendered isolated process required")
		quit(2)
		return
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("IRONWOOD_PROC_PLAN")))
	if not raw is Dictionary:
		push_error("Invalid proc preview plan")
		quit(2)
		return
	config = raw
	seed(38171)
	root.add_child(world)
	current_scene = world
	_build_stage()
	director = load("res://scripts/roguelite/run_director.gd").new()
	# Deliberately do not enter the director into the tree: no run, waves or gameplay.
	director.world = world
	fx = load("res://scripts/roguelite/proc_fx.gd")
	projectile_script = load("res://scripts/roguelite/proc_projectile.gd")
	if ResourceLoader.exists("res://scripts/roguelite/fortune_strikes.gd"):
		fortune_script = load("res://scripts/roguelite/fortune_strikes.gd")
	if root.has_node("PerfOverlay"): root.get_node("PerfOverlay").set_open(false)
	var audio := root.get_node_or_null("Audio")
	if audio != null: audio.set_music_muted(true)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	for spec: Dictionary in config.cases:
		await _take(spec)
		rows.append(row)
		if failed: break
	var file := FileAccess.open(out.path_join("manifest.json"), FileAccess.WRITE)
	if file == null:
		push_error("Cannot write proc manifest")
		failed = true
	else:
		file.store_string(JSON.stringify({"schema": 1, "fps": 60, "seed": 38171,
			"capture_mode": "historical_presentation_preview", "gameplay_verified": false,
			"takes": rows}, "\t"))
		file.close()
	director.free()
	world.queue_free()
	await process_frame
	if audio != null and audio.has_method("finish_playback"): await audio.finish_playback()
	print("PROC_PREVIEW_FAILED" if failed else "PROC_PREVIEW_OK")
	quit(1 if failed else 0)

func _build_stage() -> void:
	var ground := StaticBody3D.new()
	ground.collision_layer = 1
	world.add_child(ground)
	var shape := BoxShape3D.new()
	shape.size = Vector3(50, 0.4, 50)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	ground.add_child(collider)
	ground.position.y = -0.2
	var surface := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = shape.size
	surface.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("403e3c")
	surface.material_override = material
	ground.add_child(surface)
	# Terrain witness: authored projectile collision, not an invented arrival flash.
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	world.add_child(wall)
	wall.position = Vector3(0, 1.4, -5.5)
	var wall_shape := BoxShape3D.new()
	wall_shape.size = Vector3(14, 2.8, 0.3)
	var wall_collider := CollisionShape3D.new()
	wall_collider.shape = wall_shape
	wall.add_child(wall_collider)
	var wall_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = wall_shape.size
	wall_mesh.mesh = box
	wall_mesh.material_override = material
	wall.add_child(wall_mesh)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("22252b")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("bcb4ac")
	world.add_child(environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-48, -32, 0)
	world.add_child(light)
	var camera := Camera3D.new()
	camera.fov = 48
	world.add_child(camera)
	camera.look_at_from_position(Vector3(9, 7, 11), Vector3(0, 1, -1.5), Vector3.UP)
	camera.make_current()
	root.add_child(label)
	label.position = Vector2(22, 18)
	label.add_theme_constant_override("outline_size", 5)

func _event(beat: String, details := {}) -> void:
	var event := {"beat": beat, "draw": draw + 1}
	event.merge(details)
	row.events.append(event)

func _take(spec: Dictionary) -> void:
	effect_root = Node3D.new()
	world.add_child(effect_root)
	director.world = effect_root
	director.stage = effect_root
	row = {"id": spec.id, "family": spec.family, "view": "neutral_three_quarter",
		"capture_mode": "historical_presentation_preview", "gameplay_verified": false,
		"events": [], "source_evidence": spec.evidence, "parameters": spec}
	label.text = "HISTORICAL PRESENTATION PREVIEW — NOT GAMEPLAY VERIFIED\n" + str(spec.id)
	var curtain := ColorRect.new()
	root.add_child(curtain)
	curtain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	curtain.color = Color.BLACK
	for frame in 6: await RenderingServer.frame_post_draw
	curtain.hide()
	curtain.queue_free()
	row["start_draw"] = draw + 1
	for frame in 24: await RenderingServer.frame_post_draw
	row["press_draw"] = draw + 1
	await _present(spec)
	row["action_end_draw"] = draw
	for frame in 60: await RenderingServer.frame_post_draw
	row["end_draw"] = draw
	effect_root.queue_free()
	await process_frame
	await process_frame

func _present(spec: Dictionary) -> void:
	_event("presentation_begin")
	if str(spec.family).begins_with("fortune."):
		var elapsed := 0
		for beat in 3:
			var due := ceili(float(beat + 1) * float(config.fortune_interval_seconds) * 60.0)
			for frame in due - elapsed: await RenderingServer.frame_post_draw
			elapsed = due
			fortune_script.draw(effect_root, str(spec.style), Vector3(0, 1.1, 2), Vector3(0, 1.1, -1), beat + 1)
			_event("fortune_beat", {"beat_index": beat + 1})
	elif spec.family == "kill":
		var tint: Array = spec.kill_colour
		fx.kill_pop(effect_root, Vector3.ZERO, Color(tint[0], tint[1], tint[2]), 1.0)
	elif str(spec.family).begins_with("legacy."):
		match str(spec.family):
			"legacy.ring": fx.ring(effect_root, Vector3.ZERO)
			"legacy.flare": fx.flare(effect_root, Vector3.UP)
			"legacy.lightning": fx.lightning(effect_root, Vector3(-2, 1.2, 0), Vector3(2, 1.2, -2))
	else:
		var event := {"kind": spec.event, "at": Vector3.ZERO, "mod": spec.mod,
			"radius": spec.radius, "seconds": spec.seconds, "power": 2.0, "count": 8,
			"points": [Vector3(-2, 1.2, -1), Vector3(2, 1.2, -2), Vector3(0, 1.2, -4)]}
		if spec.family == "arc": event.points = [Vector3(0, 1.1, -5)]
		if spec.family == "shockwave": event.points = [Vector3(0, 0, -5)]
		if spec.receiver_event:
			director.call("_apply_fx", event)
			_event("source_receiver", {"method": "RunDirector._apply_fx", "kind": spec.event})
		if not spec.receiver_has_carrier:
			match str(spec.family):
				"arc": _flight("dagger", Vector3(0, 1.2, 1), Vector3.FORWARD, spec)
				"nova":
					for index in 8:
						var angle := TAU * index / 8.0
						_flight("splinter", Vector3.UP * 1.1, Vector3(cos(angle), 0, sin(angle)), spec)
				"bomb": _flight("bomb", Vector3.UP, Vector3.ZERO, spec)
				"shockwave": _flight("wave", Vector3(0, 0.9, -1.2), Vector3.FORWARD, spec)
	for frame in int(ceil(float(spec.seconds) * 60.0)) + 90:
		await RenderingServer.frame_post_draw
	_event("presentation_tail")

func _colour(key: String, mod: String) -> Color:
	var constants: Dictionary = fx.get_script_constant_map()
	var base: Color = constants[key]
	return director.call("_proc_colour", {"mod": mod}, base) if director.has_method("_proc_colour") else base

func _flight(kind: String, origin: Vector3, direction: Vector3, spec: Dictionary) -> void:
	var node = projectile_script.new()
	node.kind = kind
	node.radius = float(spec.flight_radius)
	node.life = float(spec.flight_life)
	node.delay = float(spec.fuse)
	node.hit_mask = 1
	# Zero damage, real terrain contacts and real source-owned detonation clocks.
	# Setting visual_only would suppress current bomb detonation and contact art.
	node.visual_only = false
	if kind == "dagger" and float(spec.homing_turn) > 0.0:
		var target := Node3D.new()
		effect_root.add_child(target)
		target.position = Vector3(0, 0, -5)
		node.homing_target = target
		node.homing_turn = float(spec.homing_turn)
		direction = (target.global_position + Vector3.UP * 1.1 - (origin - Vector3.UP * 1.2)).normalized()
	if "colour" in node:
		node.colour = _colour("BLOOD" if kind == "bomb" else "SPARK", str(spec.mod))
	if node.has_signal("detonated"):
		node.connect("detonated", func(at: Vector3, radius: float): _event("source_detonation", {"radius": radius, "position": [at.x, at.y, at.z]}))
	if node.has_signal("contacted"):
		node.connect("contacted", func(at: Vector3, _normal: Vector3, terrain: bool, sequence: int): _event("source_contact", {"terrain": terrain, "sequence": sequence, "position": [at.x, at.y, at.z]}))
	effect_root.add_child(node)
	node.launch(origin, direction, float(spec.speed), 0.0)
	_event("source_projectile", {"kind": kind, "speed": spec.speed, "life": spec.flight_life})
