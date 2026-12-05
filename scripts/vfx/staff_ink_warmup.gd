extends SubViewport
## Title-owned, disposable render target. Only the receipt cursor and the live
## schools (and thus their mesh/shader caches) survive a trip out of the menu.
## Each row is one draw of a dressed stage, not an ability or a cast timeline.
const ITEMS := [ # school, stage, minimum visible surface draws
	["solar_furnace", &"flight", 2], # Leading ember and split exhaust.
	["sunbreak_ray", &"ray", 1], # The pulse and both edges share the opaque shaft.
	["solar_furnace", &"burst", 2], # Skimming front and molten runoff.
	["solar_furnace", &"gather", 1], ["solar_furnace", &"release", 1],
	["sunbreak_ray", &"release", 1], ["sunbreak_ray", &"tip", 1],
	# Watcher fireballs and locked beams use different art from the staff.
	["infernal_rites", &"missile", 2], ["infernal_rites", &"ray", 2],
	["infernal_rites", &"ray_contact", 1],
	# One opening per remaining StaffInk school: lance, spear and bloom share
	# this mesh with flight; Ward shares its opening bud with the vest cue.
	["cinnabar_lance", &"gather", 1], ["ossuary_spear", &"gather", 1],
	["mourning_bloom", &"gather", 1], ["ember_mantle", &"gather", 1],
	["orrery_seed", &"flight", 1], ["orrery_seed", &"burst", 1],
]

static var _next := 0
static var _running := false
static var _schools := {}
var _sample: MeshInstance3D


static func start(title: Control) -> void:
	if DisplayServer.get_name() == "headless" or _running or _next == ITEMS.size():
		return
	_running = true
	var studio = new()
	studio.name = "StaffInkWarmup"
	studio.size = Vector2i(64, 64)
	studio.world_3d = World3D.new()
	studio.gui_disable_input = true
	studio.render_target_update_mode = SubViewport.UPDATE_DISABLED
	title.add_child(studio)


func _ready() -> void:
	var camera := Camera3D.new()
	camera.current = true
	camera.position = Vector3(1.1, 1.4, 3.2)
	add_child(camera)
	camera.look_at(Vector3.ZERO)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45, 30, 0)
	add_child(light)
	# Present the menu first. Prepare in idle (after input), not inside the
	# renderer callback. No loop polling while a viewport update is pending.
	set_process(false)
	RenderingServer.frame_post_draw.connect(_after_draw)


func _process(_delta: float) -> void:
	set_process(false)
	var item: Array = ITEMS[_next]
	var key: String = item[0]
	var stage: StringName = item[1]
	if not _schools.has(key):
		_schools[key] = load("res://scripts/vfx/schools/%s.gd" % key)
	var school = _schools[key]
	_sample = MeshInstance3D.new()
	add_child(_sample)
	if key == "infernal_rites":
		# These three constructors only dress meshes. Never call tell/release,
		# instantiate a projectile, or open the gameplay or audio scripts.
		match stage:
			&"missile": school.missile(_sample, Vector3.UP)
			&"ray":
				var shaft: MeshInstance3D = school.ray(_sample)
				shaft.show() # Normally hidden until the line solver runs.
			&"ray_contact": school.ray_contact(_sample)
	else:
		var driven: Array = school.dress(_sample, stage)
		for paint: ShaderMaterial in driven:
			if stage == &"ray" or stage == &"tip":
				paint.set_shader_parameter(&"burn_age", 0.32)
				if stage == &"tip": paint.set_shader_parameter(&"wall_age", 0.25)
			else:
				paint.set_shader_parameter(&"phase", 0.42)
	if stage == &"ray":
		_sample.scale.y = 2.0
		_sample.position.y = -1.0
	render_target_update_mode = SubViewport.UPDATE_ONCE


func _after_draw() -> void:
	if is_queued_for_deletion():
		return
	if _sample != null:
		# A main-window frame alone proves nothing. Check that THIS viewport's
		# one-shot was consumed and it actually submitted the expected surfaces.
		if RenderingServer.viewport_get_update_mode(get_viewport_rid()) != RenderingServer.VIEWPORT_UPDATE_DISABLED:
			return
		var draws := get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
		var item: Array = ITEMS[_next]
		if draws < int(item[2]):
			push_warning("Staff warmup: %s/%s submitted %d draws; not counted" % [item[0], item[1], draws])
			queue_free() # No retry loop; a later visit can resume at this row.
			return
		print_verbose("Staff warmup: %s/%s draws=%d" % [item[0], item[1], draws])
		_next += 1
		_sample.free()
		_sample = null
		if _next == ITEMS.size():
			queue_free()
			return
	set_process(true)


func _exit_tree() -> void:
	RenderingServer.frame_post_draw.disconnect(_after_draw)
	_running = false
