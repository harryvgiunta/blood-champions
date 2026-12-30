extends RefCounted
## Shared static specimens for field rewards and the town's practice weapons.
## The hand resources are baked offline from the equipped models.
const State = preload("res://scripts/player_state.gd")
const Goods = preload("res://scripts/warband/armory_goods.gd")
const WeaponArt = preload("res://scripts/weapon_art.gd")
const ENVELOPE := Vector3(1.4, 2.05, 1.0)

const HAND_DIR := "res://assets/props/armory_hands"
static var _hands: Dictionary[String, MeshLibrary] = {}
static var _requests: Dictionary[String, bool] = {}

## +Z is the viewing face. Place the identity root at the *top* of the stand:
## the lowest vertex touches y=0; display_bounds is the measured local box.
static func build(item_id: String) -> Node3D:
	var row: Dictionary = State.ITEMS.get(item_id, {})
	if row.is_empty():
		return null
	var object: Node3D
	if row.get("slot", "") in ["main", "off"]:
		object = build_hand(item_id, row, true)
	else:
		object = Goods.build(item_id)
		if object != null:
			object.name = "Goods"
			object.remove_meta("item_id")
	if object == null:
		push_error("No armory model for %s" % item_id)
		return null
	var box := _bounds(object, Transform3D.IDENTITY)
	if not box.has_volume():
		push_error("Empty armory model for %s" % item_id)
		object.free()
		return null
	var factor := minf(1.0, minf(ENVELOPE.x / box.size.x,
		minf(ENVELOPE.y / box.size.y, ENVELOPE.z / box.size.z)))
	var foot := Vector3(box.get_center().x, box.position.y, box.get_center().z)
	object.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * factor), -foot * factor) * object.transform
	var stand := Node3D.new()
	stand.name = "Exhibit_" + item_id
	stand.process_mode = Node.PROCESS_MODE_DISABLED
	stand.set_meta("item_id", item_id)
	stand.set_meta("display_bounds", AABB((box.position - foot) * factor, box.size * factor))
	stand.add_child(object)
	return stand


# The walking path never waits for disk. Explicit prepare_room and direct loot
# requests have a synchronous contract and may finish the very same request.
static func ready_to_mount(id: String) -> bool:
	if _hands.has(id):
		return true
	var path := HAND_DIR.path_join(id + ".res")
	if not ResourceLoader.exists(path) and WeaponArt.has_model(id):
		return true
	if not _requests.has(id):
		if ResourceLoader.load_threaded_request(path, "MeshLibrary") != OK:
			return true # the builder reports a missing resource
		_requests[id] = true
		var root := (Engine.get_main_loop() as SceneTree).root
		if not root.tree_exiting.is_connected(_finish_pending): root.tree_exiting.connect(_finish_pending, CONNECT_ONE_SHOT)
	return ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_IN_PROGRESS

static func _finish_pending() -> void:
	for id: String in _requests: ResourceLoader.load_threaded_get(HAND_DIR.path_join(id + ".res"))
	_requests.clear()


## Static catalog mesh, +Z display face. Only the gallery wants the iron fork.
static func build_hand(item_id: String, row: Dictionary, mounted: bool = false) -> Node3D:
	if row.get("slot", "") not in ["main", "off"] or State.ITEMS.get(item_id) != row:
		return null
	var library: MeshLibrary = _hands.get(item_id)
	if library == null:
		var path := HAND_DIR.path_join(item_id + ".res")
		if ResourceLoader.exists(path):
			library = (ResourceLoader.load_threaded_get(path) if _requests.erase(item_id) else load(path)) as MeshLibrary
		if library == null:
			if WeaponArt.has_model(item_id):
				var holder := Node3D.new()
				holder.name = "MountedPiece" if mounted else "LoosePiece"
				var view := MeshInstance3D.new()
				view.name = "ProceduralModel"
				view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				view.mesh = WeaponArt.model(item_id)
				# Procedural weapons run along -Z; orient upright (+Y) with +Z display face.
				view.rotation.x = PI * 0.5
				holder.add_child(view)
				return holder
			push_error("Missing armory hand resource: " + path)
			return null
		_hands[item_id] = library
	var model := MeshInstance3D.new()
	model.name = "MountedPiece" if mounted else "LoosePiece"
	model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.mesh = library.get_item_mesh(1 if mounted else 0)
	return model


## Use vertices for rotated goods rather than the corners of their old axis-
## aligned box: the latter leaves a pointed piece floating above the pedestal.
static func _bounds(node: Node3D, parent: Transform3D) -> AABB:
	var at := parent * node.transform
	var result := AABB()
	var any := false
	if node is MeshInstance3D and node.mesh != null and node.visible:
		var mesh: Mesh = node.mesh
		if at.basis.is_equal_approx(Basis.from_scale(at.basis.get_scale())):
			result = at * mesh.get_aabb()
			any = true
		else:
			for s in mesh.get_surface_count():
				var vertices: PackedVector3Array = mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
				for v in vertices:
					var p := at * v
					result = result.expand(p) if any else AABB(p, Vector3.ZERO)
					any = true
	for child in node.get_children():
		if child is Node3D and child.visible:
			var part := _bounds(child, at)
			if part.size != Vector3.ZERO:
				result = result.merge(part) if any else part
				any = true
	return result
