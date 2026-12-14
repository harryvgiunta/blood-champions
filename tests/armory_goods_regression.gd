extends SceneTree
## Headless: --path . --script res://tests/armory_goods_regression.gd
## With a renderer, `-- --capture` writes each field item's static model
## into .runtime/armory-goods/<catalog ID>.png.
const Goods := preload("res://scripts/warband/armory_goods.gd")
const Catalog := preload("res://scripts/player_state.gd")
const OUT := "res://.runtime/armory-goods"
var errors := 0
var studio: SubViewport
var camera: Camera3D

func _initialize() -> void:
	_run.call_deferred()

func _require(ok: bool, message: String) -> void:
	if not ok:
		errors += 1
		push_error(message)

func _run() -> void:
	var capture := OS.get_cmdline_user_args().has("--capture")
	if capture:
		_studio()
	var goods_meshes := {}
	for id: String in Catalog.ITEMS:
		var item: Dictionary = Catalog.ITEMS[id]
		var model := Goods.build(id)
		if item.slot in ["main", "off"]:
			_require(model == null, "Goods must not duplicate hand exhibit " + id)
			if model != null:
				model.free()
			continue
		_require(model != null, "Missing " + id)
		if model == null:
			continue
		var views := model.find_children("*", "MeshInstance3D", true, false)
		_require(not views.is_empty(), id + ": empty model")
		_require(model.find_children("*", "Skeleton3D", true, false).is_empty(), id + ": live skeleton")
		var bounds: AABB
		var first := true
		var draws := {}
		for view: MeshInstance3D in views:
			_require(view.mesh is ArrayMesh and view.skin == null, id + ": not a static authored surface")
			for s in view.mesh.get_surface_count():
				_require(view.get_active_material(s) != null, id + ": unpainted surface")
				var material := view.get_active_material(s)
				_require(not draws.has(material), id + ": duplicate material draw")
				draws[material] = true
			var box := view.transform * view.mesh.get_aabb()
			bounds = box if first else bounds.merge(box)
			first = false
		_require(absf(bounds.position.y) <= .002 and Vector2(bounds.get_center().x, bounds.get_center().z).length() < .002, id + ": missed plinth center")
		if item.category != "armor" and not views.is_empty():
			var sample := views[0] as MeshInstance3D
			_require(sample.mesh.get_surface_count() == 1, id + ": case should be one draw")
			_require(not goods_meshes.has(sample.mesh), id + ": reused a different specimen's sculpture")
			goods_meshes[sample.mesh] = true
			if item.category == "jewelry":
				var metal := sample.get_active_material(0) as ShaderMaterial
				_require(metal != null and metal.get_shader_parameter("pigment") is Texture2D
					and metal.get_shader_parameter("relief") is Texture2D and metal.get_shader_parameter("finish") is Texture2D,
					id + ": lost the casting's paint, relief or metal finish")
			else:
				var mat := sample.get_active_material(0) as BaseMaterial3D
				_require(mat != null and mat.albedo_texture != null and mat.normal_texture != null, id + ": lost specimen paint or relief")
		elif id in ["armor_naked_chest", "armor_naked_legs"]:
			var garment := views[0] as MeshInstance3D
			_require(garment.mesh.get_surface_count() == 1 and not garment.get_active_material(0).resource_name.contains("Skin"), id + ": showing the body rather than garment")
		elif id.ends_with("_hands"):
			_require(bounds.size.z > .25, id + ": hands left at full T-pose spacing")
		if capture:
			studio.add_child(model)
			var aim := bounds.get_center()
			camera.position = aim + Vector3(.48, .72, 2.40)
			camera.look_at(aim)
			studio.render_target_update_mode = SubViewport.UPDATE_ONCE
			await RenderingServer.frame_post_draw
			var frame := studio.get_texture().get_image()
			_require(frame != null and frame.save_png("%s/%s.png" % [OUT, id]) == OK, id + ": capture failed")
		model.free()
	_require(Goods.build("not_a_catalog_item") == null, "Unknown row produced a stand")
	if studio != null:
		studio.free()
	print("ARMORY_GOODS_REGRESSION failures=%d" % errors)
	quit(int(errors != 0))

func _studio() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	studio = SubViewport.new()
	studio.own_world_3d = true
	studio.size = Vector2i(448, 448)
	studio.msaa_3d = Viewport.MSAA_4X
	root.add_child(studio)
	camera = Camera3D.new()
	camera.fov = 31
	camera.current = true
	studio.add_child(camera)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("36343a")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("ddd1c1")
	env.ambient_light_energy = .92
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	studio.find_world_3d().environment = env
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-39, 25, 0)
	key.light_energy = 1.7
	studio.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-25, 156, 0)
	rim.light_color = Color("c9d6e6")
	rim.light_energy = .8
	studio.add_child(rim)
