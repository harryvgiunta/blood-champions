extends SceneTree
## Run with isolated APPDATA/XDG_DATA_HOME and IRONWOOD_MOUSE_CAPTURE=0:
## godot --headless --path . --fixed-fps 60 --script res://tests/arena_pathing_regression.gd
## Real wave orders drive real Wildkin/watcher brains and move_and_slide against
## the imported arena colliders. No velocity injection or manual steering ticks.

const Stage = preload("res://scripts/roguelite/roguelite_stage.gd")
const ArenaNav = preload("res://scripts/roguelite/arena_navigation.gd")
const Wildkin = preload("res://scripts/roguelite/bestiary_wildkin.gd")
const Watcher = preload("res://scripts/warband/cage_watcher.gd")
const PREFIX := "user://arena_pathing_"
const SEED := 424242

# A grounded, stationary Warband target without a cosmetic ranger rig. Its real
# collision and gravity still matter: a misplaced target must fall and fail.
class Quarry extends WarbandBody:
	func _ready() -> void:
		set_process(false)
		collision_layer = 2
		collision_mask = 1
		floor_snap_length = 0.5
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.35
		capsule.height = 1.8
		var shape := CollisionShape3D.new()
		shape.shape = capsule
		shape.position.y = 0.9
		add_child(shape)

	func _physics_process(delta: float) -> void:
		velocity = Vector3(0.0, velocity.y - 18.0 * delta, 0.0)
		move_and_slide()

var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("ARENA_PATHING_FAIL " + why)


func _run() -> void:
	var started := Time.get_ticks_msec()
	for service in ["PlayerState", "Warband", "Roguelite"]:
		root.get_node(service).save_path = PREFIX + service + ".save"
	root.get_node("PlayerState").reset(false)
	root.get_node("Warband").reset_state()
	root.get_node("Roguelite").reset(false)
	root.get_node("GameFlow").active = false
	seed(SEED)
	check(Engine.physics_ticks_per_second == 60, "pursuit fixture requires the game's 60 Hz physics")
	for biome: String in ["wilderness", "caves"]:
		for shape in 5:
			await _case(biome, shape)
	for service in ["PlayerState", "Warband", "Roguelite"]:
		var path: String = PREFIX + service + ".save"
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	await root.get_node("Audio").finish_playback()
	print("ARENA_PATHING_REGRESSION checks=%d failures=%d wall_seconds=%.3f" % [
		checks, failures, (Time.get_ticks_msec() - started) / 1000.0])
	quit(1 if failures else 0)


func _viewport() -> SubViewport:
	var viewport := SubViewport.new()
	viewport.world_3d = World3D.new()
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(viewport)
	return viewport


func _point(value: Array) -> Vector3:
	return Vector3(float(value[0]), float(value[1]), float(value[2]))


func _case(biome: String, shape: int) -> void:
	var started := Time.get_ticks_msec()
	var prepared := _viewport()
	var live := _viewport()
	var field := Node3D.new()
	prepared.add_child(field)
	var stage := Stage.new()
	field.add_child(stage)
	stage.build(biome, SEED, 2 if biome == "wilderness" else 7, shape)
	var layout = stage.arena_layout
	check(layout != null, "%s/%d mounts an authored arena" % [biome, shape])
	if layout == null:
		prepared.free()
		live.free()
		return
	var region := layout.navigation as ArenaNav
	var points: Array = layout.metadata.get("navigation_test_points", [])
	var label := "%s/%s" % [biome, layout.id]
	check(region != null and points.size() >= 2, label + " has navigation and traversal endpoints")
	if region == null or points.size() < 2:
		prepared.free()
		live.free()
		return
	var start: Vector3 = layout.to_global(_point(points.front())) + Vector3.UP * 0.08
	var finish: Vector3 = layout.to_global(_point(points.back())) + Vector3.UP * 0.08
	var quarry := Quarry.new()
	quarry.position = finish
	field.add_child(quarry)
	var hunter
	if biome == "wilderness":
		hunter = Wildkin.new()
		hunter.configure({"species": "wolf"})
	else:
		hunter = Watcher.new()
		hunter.mob_id = Watcher.WARDEN_ID
		hunter.weapon_item = "club_makeshift"
		hunter.guard_scale = 0.0
	hunter.name = "ArenaHunter3"
	hunter.wave_pursuit = true
	hunter.safe_center = Vector3.INF
	hunter.targets.append(quarry)
	hunter.position = start
	field.add_child(hunter)
	# An overlapping body's coordinates in a different viewport must not find
	# the privately prepared region. No scene-tree group can establish this.
	var outsider := CharacterBody3D.new()
	outsider.position = start
	live.add_child(outsider)
	check(ArenaNav.for_body(outsider) == null, label + " keeps prepared navigation private")
	outsider.free()
	for tick in 60:
		await physics_frame
		if region.synchronized() and hunter.is_on_floor() and quarry.is_on_floor():
			break
	check(region.synchronized() and hunter.is_on_floor() and quarry.is_on_floor(),
		label + " registers baked navigation and both physical feet")
	check(ArenaNav.for_body(hunter) == region, label + " selects the matching lifted region")
	hunter.hunt(quarry)
	await _pursue(label, shape, stage, field, hunter, quarry, live, true)
	# Reversing the same real hunter also catches a cached route aimed at the old
	# quarry, and climbing-only solutions that cannot descend the terrace ramps.
	if shape in [2, 3] or biome == "caves":
		quarry.global_position = start
		quarry.velocity = Vector3.ZERO
		hunter.hunt(quarry)
		await _pursue(label + "/return", shape, stage, field, hunter, quarry, live, false)
	check(region.get_world_3d() == live.world_3d
		and NavigationServer3D.region_get_map(region.get_rid()) == live.world_3d.navigation_map,
		label + " transfers the region to the live world map")
	print("ARENA_PATHING_CASE %s wall_seconds=%.3f" % [label, (Time.get_ticks_msec() - started) / 1000.0])
	prepared.free()
	live.free()
	await physics_frame


func _pursue(label: String, shape: int, stage: Stage, field: Node3D,
		hunter: CharacterBody3D, quarry: Quarry, live: SubViewport, transfer: bool) -> void:
	var origin := hunter.global_position
	var destination := quarry.global_position
	var previous := origin
	var distance := 0.0
	var deviation := 0.0
	var low := origin.y
	var high := origin.y
	var contained := true
	var supported := true
	var reached := false
	var elapsed := 0
	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = 1
	var floor_bodies := stage.floor_bodies()
	var deadline := Time.get_ticks_msec() + 15000
	# The endpoints force the arena's named obstruction, not a short convenient
	# piece of flat ground. Bound failures in simulation time AND wall time.
	for tick in 45 * Engine.physics_ticks_per_second:
		await physics_frame
		elapsed = tick + 1
		if transfer and tick == 30:
			field.reparent(live)
			continue # Physics shapes enter the destination space on the next sync.
		var foot := hunter.global_position
		distance += foot.distance_to(previous)
		previous = foot
		low = minf(low, foot.y)
		high = maxf(high, foot.y)
		deviation = maxf(deviation, foot.distance_to(
			Geometry3D.get_closest_point_to_segment(foot, origin, destination)))
		if not stage.contains(foot) or not stage.contains(quarry.global_position):
			contained = false
			break
		if tick % 6 == 0:
			query.from = foot + Vector3.UP * 0.4
			query.to = foot - Vector3.UP * 0.7
			var hit := hunter.get_world_3d().direct_space_state.intersect_ray(query)
			if hit.is_empty() or not floor_bodies.has(hit.collider):
				supported = false
				break
		if hunter.is_on_floor() and quarry.is_on_floor() \
				and absf(foot.y - quarry.global_position.y) < 0.3 \
				and Vector2(foot.x - quarry.global_position.x, foot.z - quarry.global_position.z).length() < 2.4:
			reached = true
			break
		if Time.get_ticks_msec() >= deadline:
			break
	var details := "%s end=%s target=%s simulation_seconds=%.2f travel=%.2f deviation=%.2f" % [
		label, hunter.global_position, quarry.global_position, float(elapsed) / Engine.physics_ticks_per_second,
		distance, deviation]
	check(contained and supported, "hunter stays on the actual imported floor: " + details)
	check(reached, "real hunter reaches the quarry at its floor height: " + details)
	if shape == 3:
		check(high - low > 3.1, "hunter physically traverses the terrace elevations: " + details)
	elif shape != 0:
		check(deviation > 3.0, "hunter takes the obstacle/bridge/crossroad detour: " + details)
