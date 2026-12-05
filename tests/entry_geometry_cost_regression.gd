extends SceneTree
## Godot --headless --path . --script res://tests/entry_geometry_cost_regression.gd
## Structural gates, not FPS thresholds. Run in a fresh process: a warm mesh cache
## alone cannot fix first entry. Isolate architecture from actors, UI and saves.
const Gallery = preload("res://scripts/warband/town_armory.gd")
# A pre-baked hand (control), a tailored glove, joined fittings and three shafts.
const ITEMS := ["bow_long", "armor_naked_hands", "armor_leather_chest", "arrow"]
var failures := 0
var observed := {} # Instance IDs only; don't keep measured resources alive.

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

# Count actual output, not calls to a particular baker. Imported subresources
# and externally baked meshes both have paths. Don't read back vertex arrays.
func _geometry(branch: Node3D) -> Vector3i:
	var seen := {}
	var counts := Vector3i.ZERO # all vertices, runtime vertices, previously unseen runtime vertices
	for view: MeshInstance3D in branch.find_children("*", "MeshInstance3D", true, false):
		var mesh := view.mesh as ArrayMesh
		if mesh == null or seen.has(mesh):
			continue
		seen[mesh] = true
		for s in mesh.get_surface_count():
			var n := mesh.surface_get_array_len(s)
			counts.x += n
			if mesh.resource_path.is_empty():
				counts.y += n
				if not observed.has(mesh.get_instance_id()):
					counts.z += n
		observed[mesh.get_instance_id()] = true
	return counts

func _run() -> void:
	var town_script = load("res://scripts/warband/town_hub.gd")
	var eye := Camera3D.new()
	root.add_child(eye)
	eye.make_current()
	for visit in ["first", "repeat"]:
		# The real fixed-seed hut/stall builder and its own solid owner, without
		# entering Town._ready (which would seat a soul and configure the HUD).
		var town = town_script.new()
		town._build_solids()
		var start := Time.get_ticks_usec()
		town._build_buildings()
		var build_us := Time.get_ticks_usec() - start
		var shells := _geometry(town)
		print("ENTRY_GEOMETRY %s town_buildings build_us=%d vertices=%d runtime_vertices=%d unseen_runtime=%d"
			% [visit, build_us, shells.x, shells.y, shells.z])
		_check(shells.x > 0 and shells.y == 0, visit + ": fixed town shells should arrive already baked")

		var room := Gallery.new()
		root.add_child(room)
		start = Time.get_ticks_usec()
		room.setup(town)
		print("ENTRY_GEOMETRY %s guild_fixtures setup_us=%d" % [visit, Time.get_ticks_usec() - start])
		# Drive the real proximity/ready/mount path one tick at a time. No
		# prepare_room(): it would wait for disk and conceal the walking cost.
		room.set_process(false)
		for id: String in ITEMS:
			await _visit(room, eye, id, visit)
		room.free()
		town.free()
	eye.free()
	print("ENTRY_GEOMETRY_COST_REGRESSION failures=", failures)
	quit(int(failures != 0))

func _visit(room: Gallery, eye: Camera3D, id: String, visit: String) -> void:
	var foot: Vector3 = room.service_point("armory_item:" + id)
	_check(foot.is_finite(), "missing service before dressing: " + id)
	if not foot.is_finite():
		return
	# Exclude fixture setup and previous observations from the timing window.
	await process_frame
	eye.global_position = foot + Vector3.UP * 1.5
	var specimen := room.find_child("Exhibit_" + id, true, false) as Node3D
	var peak_us := 0
	var mount_us := 0
	var peak_frame_us := 0
	var deadline := Time.get_ticks_msec() + 30000 # dead request watchdog, not a frame budget
	while specimen == null and Time.get_ticks_msec() < deadline:
		var start := Time.get_ticks_usec()
		room._process(0.0)
		mount_us = Time.get_ticks_usec() - start
		peak_us = maxi(peak_us, mount_us)
		await process_frame
		peak_frame_us = maxi(peak_frame_us, Time.get_ticks_usec() - start)
		specimen = room.find_child("Exhibit_" + id, true, false) as Node3D
	_check(specimen != null, "approach never mounted " + id)
	if specimen == null:
		return
	var mesh := _geometry(specimen)
	print("ENTRY_GEOMETRY %s %s peak_poll_us=%d mount_us=%d peak_interval_us=%d vertices=%d runtime_vertices=%d unseen_runtime=%d"
		% [visit, id, peak_us, mount_us, peak_frame_us, mesh.x, mesh.y, mesh.z])
	_check(mesh.x > 0 and mesh.y == 0, "%s: %s should mount authored geometry without tailoring or joining it in play" % [visit, id])
