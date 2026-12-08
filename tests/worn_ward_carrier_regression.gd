extends SceneTree
## Exercise the performed ward, replacement between snapshots, and retirement
## on the actual ranger. Shader compilation and optical quality need a render.
const Body = preload("res://scripts/warband/warband_body.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Ember = preload("res://scripts/vfx/schools/ember_mantle.gd")
const Sanctum = preload("res://scripts/vfx/schools/sanctum_wards.gd")
const Signs = preload("res://scripts/ability_signatures.gd")
const Ink = preload("res://scripts/vfx/action_ink.gd")

var failures := 0

func _initialize() -> void:
	call_deferred(&"run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func sculptures(rig: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for part: MeshInstance3D in rig.find_children("*", "MeshInstance3D", true, false):
		var paint := part.material_override as ShaderMaterial
		if part.mesh != null and paint != null and paint.shader in [Ember.ENAMEL, Sanctum.GLASS, Sanctum.SHALE, Sanctum.INK]:
			out.append(part)
	return out

func wrist_gap(body: Body, pieces: Array[MeshInstance3D]) -> float:
	var sk: Skeleton3D = body.rig.skeleton
	var wrist := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("hand_r")).origin
	var nearest := INF
	for part in pieces:
		var vertices: PackedVector3Array = part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		for v in vertices:
			nearest = minf(nearest, wrist.distance_to(part.global_transform * v))
	return nearest

func check_vest(body: Body, id: String, rendered: bool) -> Node3D:
	var token := body.rig._ward.get_node(NodePath(id.to_pascal_case())) as Node3D
	var seat := token.find_child("WardInkSeat", true, false) as Node3D
	check(is_instance_valid(seat) and seat.is_visible_in_tree(), "Real ward state owns the visible seat: " + id)
	if not seat: return null
	var sk: Skeleton3D = body.rig.skeleton
	var chest := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("spine_03")).origin
	check(seat.global_position.distance_to(chest) < 0.005 and seat.global_basis.get_scale().is_equal_approx(Vector3.ONE),
		"Ward origin follows the posed chest but its ink remains in absolute metres: " + id)
	if rendered:
		var pieces := seat.find_children("*", "MeshInstance3D", true, false)
		var pages := Ink.pages(id, "vest")
		check(not pages.is_empty() and pieces.size() == pages.size(), "Exactly one set of baked vest pages: " + id)
		for i in mini(pieces.size(), pages.size()):
			check(pieces[i].mesh == pages[i].mesh and pieces[i].is_visible_in_tree() and pieces[i].is_processing(),
				"Visible worn ink is the performed school's live page: " + id)
	return seat

func run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var rendered := DisplayServer.get_name() != "headless"
	if rendered:
		var eye := Camera3D.new()
		world.add_child(eye)
		eye.look_at_from_position(Vector3(3, 2, 4), Vector3.UP)
		eye.make_current()
	var body := Body.new()
	body.appearance = {"height": 1.12}
	world.add_child(body)
	body.set_process(false)
	body.rig.set_physics_process(false)
	body.start_ward(Rules.by_id("ember_ward"))
	var plates := sculptures(body.rig)
	var first_seat := check_vest(body, "ember_ward", rendered)
	check(not plates.is_empty() and wrist_gap(body, plates) < 0.11, "Copper starts at the posed staff wrist")
	var sk: Skeleton3D = body.rig.skeleton
	var elbow := sk.find_bone("lowerarm_r")
	sk.set_bone_pose_rotation(elbow, sk.get_bone_pose_rotation(elbow) * Quaternion(Vector3.RIGHT, 1.20))
	await process_frame
	await process_frame
	check(wrist_gap(body, plates) < 0.11, "A bent elbow still carries the wrist lames")
	var prior_seat := first_seat

	for id: String in ["stone_skin", "energy_shield", "focus"]:
		var definition := Rules.by_id(id)
		var prior := sculptures(body.rig)
		body.start_ward(definition)
		var seconds := body.ward_seconds
		for old in prior:
			check(not old.is_visible_in_tree() and not old.is_processing(), "Replaced sculpture is dark and idle: " + id)
		if prior_seat:
			check(not prior_seat.is_visible_in_tree(), "Replaced vest seat is dark: " + id)
			for page in prior_seat.find_children("*", "MeshInstance3D", true, false):
				check(not page.is_processing(), "Hidden mounted ink is parked: " + id)
		var seat := check_vest(body, id, rendered)
		var stamina := body.stamina
		# A performed cue may draw a transient page in the world. It must not
		# add another worn token, rearm the ward, or pay/refund any stamina.
		Signs.cue(world, body.rig, definition, "ward", 0, Vector3.FORWARD, body.global_position + Vector3.FORWARD)
		check(seconds == body.ward_seconds and body.stamina == stamina and check_vest(body, id, rendered) == seat,
			"Performed cue neither renews nor doubles the worn " + id)
		var current := sculptures(body.rig).filter(func(p): return p.is_visible_in_tree())
		check(not current.is_empty(), "Real state shows " + id)
		body._tick_ward(0.2)
		body.rig.set_ward(true, id) # Same-style snapshot while the cue is settling.
		check(sculptures(body.rig).filter(func(p): return p.is_visible_in_tree()) == current, "Snapshot refresh reuses " + id)
		check(check_vest(body, id, rendered) == seat, "Snapshot refresh does not rebuild the vest: " + id)
		prior_seat = seat

	body._tick_ward(body.ward_seconds)
	for part in sculptures(body.rig):
		check(not part.is_visible_in_tree() and not part.is_processing(), "No drawing or ticking after expiry")
	if prior_seat: check(not prior_seat.is_visible_in_tree(), "Expiry hides the last mounted vest too")
	body.start_ward(Rules.by_id("ember_ward"))
	check(sculptures(body.rig).filter(func(p): return p.is_visible_in_tree()) == plates, "A later ward reuses the fitted arm and coat")
	check(check_vest(body, "ember_ward", rendered) == first_seat, "The returning wearer reuses the same vest seat")
	world.free()
	print("WORN_WARD_CARRIER_REGRESSION rendered=", rendered, " failures=", failures)
	quit(1 if failures else 0)
