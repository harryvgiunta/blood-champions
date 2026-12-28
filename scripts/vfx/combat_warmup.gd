extends Node3D
## GL Compatibility links a spatial program on its first actual draw, not when
## its .gdshader is loaded. Draw behind the title's opaque full-window plate:
## a texture viewport can select different GL programs from the window itself.
## The Play/Join door waits for completion alongside its threaded world read;
## retain the driver's shader references across subsequent scene changes.
const Blood = preload("res://scripts/blood_palette.gd")
const Figures = preload("res://scripts/damage_numbers.gd")
const Brood = preload("res://scripts/roguelite/blood_spawn_visual.gd")
const Ribbon = preload("res://scripts/vfx/flight_ribbon.gd")
const PlayerRibbon = preload("res://scripts/vfx/player_flight_ribbon.gd")
const SteelWake = preload("res://scripts/vfx/steel_wake.gd")
const ActionInk = preload("res://scripts/vfx/action_ink.gd")
const MeshStock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
const MeshFx = preload("res://scripts/vfx/mesh_vfx.gd")
const RANGER = preload("res://assets/characters/ironwood_ranger.glb")
const SCHOOL_DIR := "res://scripts/vfx/schools"
const EXTRAS := ["res://scripts/world/shaders/cinnabar_lance.gdshader",
	"res://scripts/roguelite/field_relic_ink.gdshader", "res://scripts/world/shaders/blood_spawn.gdshader",
	"res://scripts/roguelite/pit_floor.gdshader", "res://scripts/roguelite/blood_pit_paint.gdshader",
	"res://scripts/skills/skill_ink.gdshader", "res://scripts/skills/skill_energy.gdshader"]
# The chosen stage still gets a private draw for its actual mesh layouts,
# materials, lights and sky. Don't make that draw link every program at once.
const OUTDOOR := ["terrain", "grass", "foliage", "flame", "briar_landmark", "village_surface", "village_relief"]
const INDOOR := ["cave_rock", "cave_silt", "cave_formation", "cave_glow", "light_shaft"]
const INSTANCED := ["grass", "foliage", "cave_formation", "field_relic_ink"]
static var _resident: Dictionary[String, Shader] = {}
static var finished := false
var _paths := PackedStringArray()
var _next := -1 # First draw: the shared hit materials, particles and glyphs.
var _sample: Node3D
var _sample_draws := 0
var _stock: ArrayMesh
var _indoor_start := 0
var _key := DirectionalLight3D.new()
var _air := Environment.new()
var _eye := Camera3D.new()
var _sky_draws := 0


func _ready() -> void:
	name = "CombatWarmup"
	# A small region in the real framebuffer, with the actual window's format,
	# antialiasing and font oversampling. Nothing changes a gameplay camera.
	_eye.position = Vector3(0, 8.8, 28.0)
	add_child(_eye)
	_eye.look_at(Vector3.ZERO)
	_eye.current = true
	_key.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	_key.rotation_degrees = Vector3(-45, 30, 0)
	add_child(_key)
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0, 1, 1)
	lamp.omni_range = 8.0
	lamp.light_cull_mask = 1 # Layer 2 exercises the same art out of reach of a lamp.
	add_child(lamp)
	_air.background_mode = Environment.BG_SKY
	_air.sky = WorldEnvironmentKit.sky_for("arena")
	_air.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_air.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	_air.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_air.glow_enabled = true
	_air.glow_intensity = 0.35
	_air.glow_bloom = 0.0
	_air.glow_hdr_threshold = 0.95
	_air.fog_enabled = true
	_air.fog_mode = Environment.FOG_MODE_DEPTH
	_eye.environment = _air
	_paths.append_array(EXTRAS)
	for file in ResourceLoader.list_directory(SCHOOL_DIR):
		if file.ends_with(".gdshader"):
			_paths.append(SCHOOL_DIR.path_join(file))
	_paths.append(PlayerRibbon.STREAK.resource_path)
	_paths.append(SteelWake.PROGRAM.resource_path)
	_paths.append(ActionInk.PROGRAM.resource_path)
	# Four shared programs, each exercised with its real imported draw layout.
	for shader: Shader in [MeshStock.VOLUME, MeshStock.TRAIL, MeshStock.RING, MeshStock.HIT_FLASH]:
		_paths.append(shader.resource_path)
	var combat := _paths.duplicate()
	for program: String in OUTDOOR:
		_paths.append("res://scripts/world/shaders/%s.gdshader" % program)
	_indoor_start = _paths.size()
	_paths.append_array(combat)
	for program: String in INDOOR:
		_paths.append("res://scripts/world/shaders/%s.gdshader" % program)
	_stock = _swatch()
	set_process(false)
	RenderingServer.frame_post_draw.connect(_after_draw)


## World-material swatch. Combat effects below always use imported mesh stock.
func _swatch() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
	st.set_custom_format(1, SurfaceTool.CUSTOM_RGBA_FLOAT)
	for p: Vector3 in [Vector3(-0.5, -0.5, 0), Vector3(0, 0.5, 0), Vector3(0.5, -0.5, 0)]:
		st.set_normal(Vector3.BACK)
		st.set_uv(Vector2(p.x, p.y) + Vector2(0.5, 0.5))
		st.set_uv2(Vector2(0.3, 0.1))
		st.set_color(Color.WHITE)
		st.set_custom(0, Color(p.x, p.y, p.z, 1))
		st.set_custom(1, Color(0, 0, 1, 1))
		st.add_vertex(p)
	return st.commit()


func _process(_delta: float) -> void:
	set_process(false)
	_sample = Node3D.new()
	_sample_draws = 0
	add_child(_sample)
	if _next < 0:
		for variant in Blood.SPLAT_VARIANTS:
			_surface(Blood.soak_material(variant))
			_surface(Blood.patch_material(variant))
		_surface(Blood.pool_material())
		_surface(Blood.footprint_material())
		_surface(Blood.blot_material(), true, Blood.blot_mesh(), false)
		# CPU particles use their own instanced draw/layout. An ordinary mesh
		# with the drop pigment is not that first blood-spray submission.
		var spray := CPUParticles3D.new()
		spray.mesh = Blood.drop_mesh()
		spray.material_override = Blood.drop_material()
		spray.amount = 4
		spray.preprocess = 0.1
		spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_sample.add_child(spray)
		for font: Font in [Figures.FIGURES, Figures.LETTERS]:
			var label := Label3D.new()
			label.font = font
			label.font_size = 72 if font == Figures.FIGURES else 36
			label.outline_size = 8 if font == Figures.FIGURES else 6
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			label.text = "0123456789−" if font == Figures.FIGURES else "HEADSHOT CRIT DOWN SLAIN"
			_sample.add_child(label)
	else:
		if _next == _indoor_start:
			# The open sky's key becomes the chamber's grazing VaultBounce.
			# Keep that directional pass alongside the local lamp and fog.
			_key.light_energy = 0.77
			_key.light_specular = 0.18
			_air.background_mode = Environment.BG_COLOR
			_air.fog_sky_affect = 0.0
			_air.fog_mode = Environment.FOG_MODE_EXPONENTIAL
			_air.fog_density = 0.035
		var shader: Shader = _resident.get(_paths[_next])
		if shader == null: shader = load(_paths[_next]) as Shader
		if shader == null:
			push_error("Could not prepare combat shader: " + _paths[_next])
			queue_free()
			return
		_resident[_paths[_next]] = shader
		if shader == PlayerRibbon.STREAK:
			_surface(PlayerRibbon.streak_material(), false, PlayerRibbon.streak_mesh())
			return
		if shader == SteelWake.PROGRAM:
			_surface(SteelWake.wake_material(), false, SteelWake.wake_mesh())
			return
		if shader == ActionInk.PROGRAM:
			var paint := ActionInk.paint()
			paint.set_shader_parameter(&"phase", 0.33)
			_surface(paint, false, ActionInk.pages("quick_cut", "arc")[0].mesh)
			return
		if shader == MeshStock.TRAIL:
			_surface(Ribbon.streak_material(), false, Ribbon.streak_mesh())
			return
		if shader == MeshStock.VOLUME:
			# Process-material shader variants depend on emission shape and axial
			# alignment. A single point emitter does not warm a real impact.
			MeshFx.charge(_sample, Vector3.ZERO, Color("ff5b18"), 0.5)
			MeshFx.cast(_sample, Vector3.RIGHT, Vector3.FORWARD, Color("ce76f3"))
			MeshFx.impact(_sample, Vector3.LEFT, Color("ff5b18"), 0.55)
			MeshFx.ground(_sample, Transform3D.IDENTITY, 0.8, Color("78ce83"), 0.5)
			MeshFx.particles(_sample, "elongated_streak", Color("ffcf52"),
				{"amount": 4, "one_shot": false, "box": Vector3(0.1, 0.1, 0.5), "gravity": Vector3.ZERO})
			_surface(MeshStock.material(Color("a5d83c")), true, MeshStock.mesh("energy_spike"))
			# Preprocess the 30 Hz streams, then retain them through their
			# buffered GPU submission rather than only the parent's first draw.
			for particles: GPUParticles3D in _sample.find_children("*", "GPUParticles3D", true, false):
				particles.preprocess = 0.12
			return
		if shader == MeshStock.RING:
			_surface(MeshStock.material(Color("eaaa55"), MeshStock.RING), false, MeshStock.mesh("radial_shell"))
			_surface(MeshStock.material(Color("78ce83"), MeshStock.RING), false, MeshStock.mesh("rune_disc"))
			_surface(MeshStock.material(Color("32d6f1"), MeshStock.RING), true, MeshStock.mesh("tapered_ring"))
			return
		if shader == MeshStock.HIT_FLASH:
			_surface(MeshStock.hit_overlay(), false, MeshStock.mesh("crystal_shard"))
			# The first paid hit uses a skinned overlay. Static crystals compile
			# a different vertex program and cannot prepare this path.
			var figure := RANGER.instantiate()
			_sample.add_child(figure)
			for mesh: MeshInstance3D in figure.find_children("*", "MeshInstance3D", true, false):
				mesh.material_overlay = MeshStock.hit_overlay()
				mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			return
		if shader == Brood.HIDE_SHADER:
			var form := Brood.form_art(0)
			_surface(form.material, true, form.mesh) # Valid VAT indices and actual vertex layout.
		else:
			var paint := ShaderMaterial.new()
			paint.shader = shader
			var program := _paths[_next].get_file().get_basename()
			_surface(paint, false, _stock)
			if program in INSTANCED:
				_surface(paint, true)


func _surface(paint: Material, instanced := false, mesh: Mesh = null, instance_data := true) -> void:
	for light_mask: int in [1, 2]:
		_draw_surface(paint, instanced, mesh, light_mask, instance_data)


func _draw_surface(paint: Material, instanced: bool, mesh: Mesh, light_mask: int, instance_data: bool) -> void:
	var bounds := AABB(Vector3.ONE * -2.0, Vector3.ONE * 4.0)
	var sample: GeometryInstance3D
	if mesh == null: mesh = _stock
	if instanced:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_custom_data = instance_data
		batch.use_colors = instance_data
		batch.mesh = mesh
		batch.instance_count = 1
		batch.set_instance_transform(0, Transform3D.IDENTITY)
		if instance_data:
			batch.set_instance_color(0, Color.WHITE)
			batch.set_instance_custom_data(0, Color(0, 0.25, 0, 0))
		var stream := MultiMeshInstance3D.new()
		stream.multimesh = batch
		sample = stream
	else:
		var single := MeshInstance3D.new()
		single.mesh = mesh
		sample = single
	sample.custom_aabb = bounds
	sample.layers = light_mask
	sample.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sample.material_override = paint
	_sample.add_child(sample)


func _after_draw() -> void:
	if is_queued_for_deletion():
		return
	var viewport := get_viewport()
	if not get_window().can_draw() or viewport.get_camera_3d() != _eye: return
	var draws := viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
	if _sample == null:
		_sky_draws = draws # The opaque menu itself is canvas, not a 3D surface.
	else:
		if draws <= (_sky_draws if _next < _indoor_start else 0):
			push_warning("Combat warmup stopped at row %d: viewport submitted no surface" % _next)
			queue_free() # Never hang Play or count a failed draw as a completed pass.
			return
		_sample_draws += 1
		if _next >= 0 and _paths[_next] == MeshStock.VOLUME.resource_path and _sample_draws < 4:
			return
		_sample.free()
		_sample = null
		_next += 1
		if _next == _paths.size():
			finished = true
			print_verbose("Warmed %d programs across %d shader batches" % [_resident.size(), _next])
			queue_free()
			return
	set_process(true)


func _exit_tree() -> void:
	RenderingServer.frame_post_draw.disconnect(_after_draw)
