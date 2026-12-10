extends SceneTree
## Exercise all four worn wards (Ember Ward V2 wings, Focus V2 ink ribbons,
## Stone Skin V3 shale + vest, Energy Shield V3 glass + vest), replacement
## between snapshots, death hiding, and complete retirement on the actual rig.
const Body = preload("res://scripts/warband/warband_body.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Ember = preload("res://scripts/vfx/schools/ember_mantle.gd")
const Sanctum = preload("res://scripts/vfx/schools/sanctum_wards.gd")
const Signs = preload("res://scripts/ability_signatures.gd")
const State = preload("res://scripts/player_state.gd")
const ProcFixture = preload("res://tests/combat_proc_fixture.gd")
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

func check_vest(body: Body, id: String, rendered: bool) -> Node3D:
	var token := body.rig._ward.get_node(NodePath(id.to_pascal_case())) as Node3D
	if id in ["ember_ward", "focus"]:
		check(is_instance_valid(token) and token.is_visible_in_tree(), "Legacy ward token is visible: " + id)
		var mesh := token as MeshInstance3D
		var paint := mesh.material_override as ShaderMaterial if mesh != null else null
		var expected_shader: Shader = Ember.ENAMEL if id == "ember_ward" else Sanctum.INK
		check(mesh != null and mesh.mesh is ArrayMesh and paint != null and paint.shader == expected_shader,
			"Legacy ward mounts its baked shader sculpture: " + id)
		return token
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

func wear(body: Body, id: String, rank: int = 1) -> void:
	body.ability.cancel()
	check(ProcFixture.prepare(body, "staff_fire", id), "the wearer earns " + id)
	for i in range(1, rank):
		check(body.roguelite.gain_ability(id), "the wearer ranks up " + id)
	check(body.combat.begin_staff() and body.ability.active_id == "fireball", "the staff casts its starter with " + id)
	check(is_equal_approx(body._ward_lives[Body.WARD_IDS.find(id)], float(Rules.ward(Rules.by_id(id)).seconds) * Rules.proc_power(id, rank)),
		"the worn ward lasts its earned rank duration: " + id)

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
	body.authoritative = true
	body.rig.apply_loadout(State.build_loadout("staff_fire", "", {}))
	wear(body, "ember_ward", 2)
	var plates := sculptures(body.rig)
	var first_seat := check_vest(body, "ember_ward", rendered)
	check(not plates.is_empty(), "Ember Ward wings mount immediately")
	var prior_seat := first_seat

	for id: String in ["stone_skin", "energy_shield", "focus"]:
		var definition := Rules.by_id(id)
		var prior := sculptures(body.rig)
		wear(body, id)
		var seconds := body.ward_seconds
		for old in prior:
			check(not old.is_visible_in_tree() and not old.is_processing(), "Replaced sculpture is dark and idle: " + id)
		if prior_seat:
			check(not prior_seat.is_visible_in_tree(), "Replaced vest seat is dark: " + id)
			for page in prior_seat.find_children("*", "MeshInstance3D", true, false):
				check(not page.is_processing(), "Hidden mounted ink is parked: " + id)
		var seat := check_vest(body, id, rendered)
		var stamina := body.stamina
		Signs.cue(world, body.rig, definition, "ward", 0, Vector3.FORWARD, body.global_position + Vector3.FORWARD)
		check(seconds == body.ward_seconds and body.stamina == stamina and check_vest(body, id, rendered) == seat,
			"Performed cue neither renews nor doubles the worn " + id)
		var current := sculptures(body.rig).filter(func(p): return p.is_visible_in_tree())
		check(not current.is_empty(), "Real state shows " + id)
		body._tick_ward(0.2)
		body.rig.set_ward(true, id)
		check(sculptures(body.rig).filter(func(p): return p.is_visible_in_tree()) == current, "Snapshot refresh reuses " + id)
		check(check_vest(body, id, rendered) == seat, "Snapshot refresh does not rebuild the vest: " + id)
		prior_seat = seat

	body._tick_ward(body.ward_seconds)
	check(body.ward_seconds == 0.0 and body.ward_absorb == 0.0,
		"Advancing the remaining duration retires all ward protection: %.9f seconds left" % body.ward_seconds)
	for part in sculptures(body.rig):
		check(not part.is_visible_in_tree() and not part.is_processing(), "No drawing or ticking after expiry: %s" % body.get_path_to(part))
	if prior_seat: check(not prior_seat.is_visible_in_tree(), "Expiry hides the last mounted vest too")
	wear(body, "ember_ward")
	check(sculptures(body.rig).filter(func(p): return p.is_visible_in_tree()) == plates, "A later ward reuses the fitted wings")
	check(check_vest(body, "ember_ward", rendered) == first_seat, "The returning wearer reuses the same ward token")
	body._die(-1)
	for part in sculptures(body.rig):
		check(not part.is_visible_in_tree() and not part.is_processing(), "Death hides the active ward")
	body.rig.set_ward(true, "ember_ward")
	for part in sculptures(body.rig):
		check(not part.is_visible_in_tree() and not part.is_processing(), "Dead replica ignores stale ward time")
	world.free()
	print("WORN_WARD_CARRIER_REGRESSION rendered=", rendered, " failures=", failures)
	quit(1 if failures else 0)
