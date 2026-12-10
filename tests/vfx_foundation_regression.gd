extends SceneTree
## Shared shader/asset gate, before any individual ability is converted.
## On a display this draws real closed meshes, verifies erosion and compares
## HDR spill against an empty frame with identical post-processing. No gameplay.
const Stock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
var checks := 0
var failures := 0
var world := Node3D.new()
var eye := Camera3D.new()
var air := Environment.new()
var pieces: Array[MeshInstance3D] = []
var paints: Array[ShaderMaterial] = []
var flash: MeshInstance3D
var folder := ""

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("VFX_FOUNDATION_FAIL " + why)

func run() -> void:
	root.add_child(world)
	for id: String in Stock.MESH_IDS:
		var mesh := Stock.mesh(id)
		var arrays := mesh.surface_get_arrays(0)
		check(mesh.get_surface_count() == 1 and arrays[Mesh.ARRAY_TEX_UV].size() == arrays[Mesh.ARRAY_VERTEX].size(), id + " imports one UV-mapped surface")
		check(mesh == Stock.mesh(id), id + " reuses immutable authored stock")
	var tube := Stock.mesh("trail_tube").get_aabb()
	check(is_equal_approx(tube.position.z, -1.0) and is_zero_approx(tube.end.z)
		and tube.size.x > 1.7 and tube.size.y > 1.7, "trail stock is a closed extrusion, not a camera-facing strip")
	check(Stock.NOISE.get_width() == 128 and Stock.NOISE.get_height() == 128, "shared seamless noise imports at its authored resolution")
	var env := WorldEnvironment.new()
	world.add_child(env)
	air.background_mode = Environment.BG_COLOR
	air.background_color = Color(0.025, 0.035, 0.06)
	air.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.ambient_light_color = Color(0.36, 0.43, 0.52)
	air.ambient_light_energy = 0.5
	air.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	air.glow_enabled = true
	air.glow_intensity = 0.35
	air.glow_bloom = 0.0
	air.glow_hdr_threshold = 0.95
	env.environment = air
	world.add_child(eye)
	eye.position = Vector3(0, 4.4, 8.5)
	eye.look_at(Vector3(0, 0.6, 0))
	eye.current = true
	eye.fov = 48
	var ink := Stock.material(Color("ff5722"))
	paints.append(ink)
	var volume := Stock.node(world, "impact_dome", ink, "VolumeSwatch")
	volume.position = Vector3(-2, 0, 0)
	pieces.append(volume)
	var ribbon := Stock.material(Color("38bfff"), Stock.TRAIL)
	var path := PackedVector3Array()
	path.resize(16)
	path[0] = Vector3(-0.75, 0, 0.5)
	path[1] = Vector3(0, 1.1, 0)
	path[2] = Vector3(0.75, 0.3, -0.5)
	ribbon.set_shader_parameter(&"path_points", path)
	ribbon.set_shader_parameter(&"path_count", 3)
	ribbon.set_shader_parameter(&"half_width", 0.20)
	paints.append(ribbon)
	pieces.append(Stock.node(world, "trail_tube", ribbon, "ExtrudedTrailSwatch"))
	var wave := Stock.material(Color("96d95b"), Stock.RING)
	paints.append(wave)
	var ring := Stock.node(world, "radial_shell", wave, "RingSwatch")
	ring.position = Vector3(2, 0.2, 0)
	pieces.append(ring)
	flash = Stock.node(world, "crystal_shard", Stock.hit_overlay(), "TargetFlashSwatch")
	flash.position = Vector3(0, 0.7, 2.2)
	flash.scale = Vector3.ONE * 0.65
	for material: ShaderMaterial in paints:
		var hot: Color = material.get_shader_parameter(&"hot_color")
		var mid: Color = material.get_shader_parameter(&"mid_color")
		var edge: Color = material.get_shader_parameter(&"edge_color")
		check(hot != mid and mid != edge and edge != hot, "each program owns a hot/mid/edge ramp")
		check(float(material.get_shader_parameter(&"hot_hdr")) >= 2.5, "core exceeds bloom's HDR threshold")
	if DisplayServer.get_name() != "headless":
		root.size = Vector2i(960, 640)
		folder = OS.get_environment("IRONWOOD_VFX_FOUNDATION_PROOF")
		if not folder.is_empty(): DirAccess.make_dir_recursive_absolute(folder)
		await draw_frames(5)
		await capture("library_live")
		await bloom_check()
		flash.hide()
		for material: ShaderMaterial in paints: material.set_shader_parameter(&"dissolve_progress", 0.52)
		await draw_frames(2)
		await capture("library_eroding")
		for material: ShaderMaterial in paints: material.set_shader_parameter(&"dissolve_progress", 1.0)
		await draw_frames(2)
		var erased := root.get_texture().get_image()
		for piece: MeshInstance3D in pieces: piece.hide()
		await draw_frames(2)
		var empty := root.get_texture().get_image()
		var change := 0.0
		for y in range(0, erased.get_height(), 8):
			for x in range(0, erased.get_width(), 8):
				change = maxf(change, distance(erased.get_pixel(x,y), empty.get_pixel(x,y)))
		check(change < 0.015, "full erosion removes the mesh rather than leaving an opaque dark silhouette")
		print("VFX_EROSION_RESIDUAL ", change)
		await capture("library_eroded")
	world.queue_free()
	await process_frame
	await process_frame
	print("VFX_FOUNDATION_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func distance(a: Color, b: Color) -> float:
	return maxf(absf(a.r-b.r), maxf(absf(a.g-b.g), absf(a.b-b.b)))

func draw_frames(count: int) -> void:
	for _i in count: await RenderingServer.frame_post_draw

func capture(label: String) -> void:
	if folder.is_empty(): return
	check(root.get_texture().get_image().save_png(folder.path_join(label + ".png")) == OK, "saved " + label)

func bloom_check() -> void:
	for piece: MeshInstance3D in pieces: piece.hide()
	# Keep the GL post-processing path identical; only add/remove the HDR source.
	flash.hide()
	await draw_frames(3)
	var off := root.get_texture().get_image()
	flash.show()
	await draw_frames(3)
	var on := root.get_texture().get_image()
	var centre := eye.unproject_position(flash.global_position)
	centre *= Vector2(on.get_size()) / eye.get_viewport().get_visible_rect().size
	var halo := 0.0
	var far_field := 0.0
	# Geometry spans less than 22 pixels from this station; inspect spent light,
	# not brighter pixels on the model itself.
	for y in range(maxi(0, int(centre.y)-50), mini(on.get_height(), int(centre.y)+51)):
		for x in range(maxi(0, int(centre.x)-50), mini(on.get_width(), int(centre.x)+51)):
			var radius := Vector2(x,y).distance_to(centre)
			if radius >= 26 and radius <= 46:
				halo = maxf(halo, distance(on.get_pixel(x,y), off.get_pixel(x,y)))
	for y in range(10,70,4):
		for x in range(10,70,4):
			far_field = maxf(far_field, distance(on.get_pixel(x,y), off.get_pixel(x,y)))
	check(halo > 0.001, "HDR hit light blooms outside its closed mesh")
	check(far_field < 0.01, "bloom does not wash the remote background")
	print("VFX_BLOOM halo_delta=", halo, " far_delta=", far_field)
	await capture("library_glow")
	for piece: MeshInstance3D in pieces: piece.show()
