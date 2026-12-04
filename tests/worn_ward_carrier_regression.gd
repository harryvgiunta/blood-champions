extends SceneTree
## Exercise the performed ward, replacement between snapshots, and retirement
## on the actual ranger. Shader compilation and optical quality need a render.
const Body = preload("res://scripts/warband/warband_body.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Ember = preload("res://scripts/vfx/schools/ember_mantle.gd")
const Sanctum = preload("res://scripts/vfx/schools/sanctum_wards.gd")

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

func run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var body := Body.new()
	body.appearance = {"height": 1.12}
	world.add_child(body)
	body.set_process(false)
	body.rig.set_physics_process(false)
	body.start_ward(Rules.by_id("ember_ward"))
	var plates := sculptures(body.rig)
	check(not plates.is_empty() and wrist_gap(body, plates) < 0.11, "Copper starts at the posed staff wrist")
	var sk: Skeleton3D = body.rig.skeleton
	var elbow := sk.find_bone("lowerarm_r")
	sk.set_bone_pose_rotation(elbow, sk.get_bone_pose_rotation(elbow) * Quaternion(Vector3.RIGHT, 1.20))
	await process_frame
	await process_frame
	check(wrist_gap(body, plates) < 0.11, "A bent elbow still carries the wrist lames")

	for id: String in ["stone_skin", "energy_shield", "focus"]:
		var definition := Rules.by_id(id)
		var prior := sculptures(body.rig)
		body.start_ward(definition)
		var seconds := body.ward_seconds
		for old in prior:
			check(not old.is_visible_in_tree() and not old.is_processing(), "Replaced sculpture is dark and idle: " + id)
		var before := world.get_child_count()
		Sanctum.cue(world, body.rig, definition, "ward", 0, Vector3.FORWARD, Vector3.ZERO)
		check(seconds == body.ward_seconds and world.get_child_count() == before, "Performed cue neither renews nor doubles the worn " + id)
		var current := sculptures(body.rig).filter(func(p): return p.is_visible_in_tree())
		check(not current.is_empty(), "Real state shows " + id)
		body._tick_ward(0.2)
		body.rig.set_ward(true, id) # Same-style snapshot while the cue is settling.
		check(sculptures(body.rig).filter(func(p): return p.is_visible_in_tree()) == current, "Snapshot refresh reuses " + id)

	body._tick_ward(body.ward_seconds)
	for part in sculptures(body.rig):
		check(not part.is_visible_in_tree() and not part.is_processing(), "No drawing or ticking after expiry")
	body.start_ward(Rules.by_id("ember_ward"))
	check(sculptures(body.rig).filter(func(p): return p.is_visible_in_tree()) == plates, "A later ward reuses the fitted arm and coat")
	world.free()
	print("WORN_WARD_CARRIER_REGRESSION failures=", failures)
	quit(1 if failures else 0)
