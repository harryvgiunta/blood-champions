extends SceneTree
## Live windowed Godot 4.7.2 visual capture of both new biomes, all 6 new
## enemies, both combat twists, and both new detour portal gates.
##
## Run via:
##   .\.runtime\godot\Godot_v4.7.2-stable_win64.exe --path . --windowed --resolution 1280x720 --disable-vsync --audio-driver Dummy --fixed-fps 60 --script res://tools/biome_showcase.gd -- --no-mouse-capture

const WORLD := "res://scenes/warband_world.tscn"
const Props := preload("res://scripts/roguelite/roguelite_props.gd")
const Director := preload("res://scripts/roguelite/run_director.gd")

var out_dir := "C:/tmp/ironwood/blood_champions/.runtime/biome_showcase"
var cam: Camera3D


func _initialize() -> void:
	call_deferred("_run")


func _snap(filename: String, frames: int = 8) -> void:
	for _i in frames:
		await process_frame
	var img := root.get_viewport().get_texture().get_image()
	var path := out_dir + "/" + filename
	img.save_png(path)
	print("SHOWCASE_SNAP ", path, " ", img.get_width(), "x", img.get_height())


func _aim(pos: Vector3, look_at_pt: Vector3, fov: float = 58.0) -> void:
	cam.fov = fov
	cam.global_position = pos
	if pos.distance_squared_to(look_at_pt) > 0.01:
		cam.look_at(look_at_pt, Vector3.UP)
	cam.make_current()


func _find_species(director, species: String) -> Node3D:
	for mob in director.live_mobs():
		if is_instance_valid(mob) and str(mob.get("mob_id")) == species:
			return mob as Node3D
	return null


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "town"
	var world := (load(WORLD) as PackedScene).instantiate()
	root.add_child(world)
	for _i in 1200:
		if world.controller != null and not world.bodies.is_empty():
			break
		await physics_frame
	var d = world.roguelite
	var body: Node3D = world.bodies[0]
	cam = Camera3D.new()
	cam.name = "ShowcaseCam"
	cam.near = 0.1
	cam.far = 600.0
	world.add_child(cam)

	# 1. Start run and inspect both new detour portal gates side by side!
	d.run_seed = 424242
	d.start_run()
	for _i in 6: await physics_frame
	var st_f1: Node3D = d.stage
	var gate_origin: Vector3 = st_f1.midway_point()
	# Stand both new biome detour gates right beside the center forward gate for crisp inspection.
	var p_cause := Props.portal(st_f1, gate_origin + Vector3(-5.0, 0.0, -5.0), "drowned_causeway", "THE DROWNED CAUSEWAY", {
		"biome": "drowned_causeway", "biome_detour": true, "optional": true,
		"label": "OPTIONAL BIOME  ·  2× GOLD",
		"contract": {"kind": "combat", "biome": "drowned_causeway", "biome_detour": true, "chest": {"payout": "gear", "tier": "epic"}},
	})
	var p_gorge := Props.portal(st_f1, gate_origin + Vector3(5.0, 0.0, -5.0), "pale_gorge", "THE PALE GORGE", {
		"biome": "pale_gorge", "biome_detour": true, "optional": true,
		"label": "OPTIONAL BIOME  ·  2× GOLD",
		"contract": {"kind": "combat", "biome": "pale_gorge", "biome_detour": true, "chest": {"payout": "gear", "tier": "epic"}},
	})
	var p_pit := Props.portal(st_f1, gate_origin + Vector3(0.0, 0.0, -5.8), "arena", "THE BLOOD PIT", {
		"biome": "arena", "blood_arena": true, "optional": true,
		"label": "OPTIONAL BONUS  ·  2× GOLD",
		"contract": {"kind": "combat", "biome": "arena", "blood_arena": true, "chest": {"payout": "gear", "tier": "epic"}},
	})
	_aim(gate_origin + Vector3(0.0, 3.2, 5.2), gate_origin + Vector3(0.0, 2.3, -5.2), 62.0)
	await _snap("01_detour_gates.png", 12)
	p_cause.queue_free()
	p_gorge.queue_free()
	p_pit.queue_free()

	# 2. Jump into THE DROWNED CAUSEWAY
	d.admin_goto_detour("drowned_causeway")
	for _i in 15: await physics_frame
	var dc_stage: Node3D = d.stage
	var dc_entry: Vector3 = dc_stage.entry_posts(1)[0]
	var dc_mid: Vector3 = dc_stage.midway_point()
	body.global_position = dc_entry
	# Wide atmospheric entry view
	_aim(dc_entry + Vector3(0.0, 3.6, 5.5), dc_mid + Vector3(0.0, 2.0, -8.0), 62.0)
	await _snap("02_causeway_entry.png", 12)

	# Elevated overview showing seawalls, wrecked hulls, black tidewater & braziers
	_aim(dc_mid + Vector3(-42.0, 26.0, 44.0), dc_mid + Vector3(4.0, 1.0, -4.0), 56.0)
	await _snap("03_causeway_overview.png", 10)

	# Trigger live Crashing Surge Wave and capture it mid-sweep!
	if is_instance_valid(dc_stage.twist) and dc_stage.twist.has_method("trigger_surge"):
		dc_stage.twist.trigger_surge(1, 1, 0.25, 3.2)
		for _t in 105: # ~1.75s -> mid-transit across central lane
			await physics_frame
		_aim(dc_mid + Vector3(16.0, 4.4, 9.5), dc_mid + Vector3(-2.0, 1.8, 0.0), 60.0)
		await _snap("04_causeway_surge_wave.png", 6)

	# Close-ups of all 3 Tideborn enemies in-engine in Drowned Causeway!
	var brute := _find_species(d, "anchor_brute")
	if is_instance_valid(brute):
		var fwd := -brute.global_basis.z
		_aim(brute.global_position + fwd * 4.8 + brute.global_basis.x * 2.2 + Vector3.UP * 2.1,
			brute.global_position + Vector3.UP * 1.4, 48.0)
		await _snap("05_causeway_anchor_brute.png", 10)
	var stalker := _find_species(d, "fin_stalker")
	if is_instance_valid(stalker):
		var fwd := -stalker.global_basis.z
		_aim(stalker.global_position + fwd * 3.4 + stalker.global_basis.x * 1.8 + Vector3.UP * 1.35,
			stalker.global_position + Vector3.UP * 0.65, 48.0)
		await _snap("06_causeway_fin_stalker.png", 10)
	var mortar := _find_species(d, "abyssal_mortar")
	if is_instance_valid(mortar):
		var fwd := -mortar.global_basis.z
		_aim(mortar.global_position + fwd * 4.6 + mortar.global_basis.x * 2.0 + Vector3.UP * 1.6,
			mortar.global_position + Vector3.UP * 1.1, 50.0)
		await _snap("07_causeway_abyssal_mortar.png", 10)

	# 3. Jump into THE PALE GORGE
	d.admin_goto_detour("pale_gorge")
	for _i in 15: await physics_frame
	var pg_stage: Node3D = d.stage
	var pg_entry: Vector3 = pg_stage.entry_posts(1)[0]
	var pg_mid: Vector3 = pg_stage.midway_point()
	body.global_position = pg_entry
	# Wide stark bright entry view showing glacier arch, sheer ice patches, monoliths, dark enemies
	_aim(pg_entry + Vector3(0.0, 3.8, 5.5), pg_mid + Vector3(0.0, 2.2, -10.0), 62.0)
	await _snap("08_gorge_entry.png", 12)

	# Elevated overview showing shattered ice shelves, chasm voids, sheer ice & monoliths
	_aim(pg_mid + Vector3(-42.0, 28.0, 44.0), pg_mid + Vector3(2.0, 0.5, -2.0), 56.0)
	await _snap("09_gorge_overview.png", 10)

	# Close-up of a Destructible Frozen Monolith + sheer ice patch + chasm edge
	if is_instance_valid(pg_stage.twist) and pg_stage.twist.has_method("monoliths"):
		var monos: Array = pg_stage.twist.monoliths()
		if not monos.is_empty():
			var m0: Node3D = monos[0]
			_aim(m0.global_position + Vector3(6.0, 3.2, 6.5), m0.global_position + Vector3(0.0, 2.0, 0.0), 52.0)
			await _snap("10_gorge_monolith.png", 8)

	# Close-ups of all 3 Frostbound enemies in-engine in The Pale Gorge!
	var ram := _find_species(d, "glacier_ram")
	if is_instance_valid(ram):
		var fwd := -ram.global_basis.z
		_aim(ram.global_position + fwd * 4.4 + ram.global_basis.x * 2.2 + Vector3.UP * 1.9,
			ram.global_position + Vector3.UP * 1.05, 48.0)
		await _snap("11_gorge_glacier_ram.png", 10)
	var hound := _find_species(d, "shard_hound")
	if is_instance_valid(hound):
		var fwd := -hound.global_basis.z
		_aim(hound.global_position + fwd * 2.8 + hound.global_basis.x * 1.5 + Vector3.UP * 1.15,
			hound.global_position + Vector3.UP * 0.55, 48.0)
		await _snap("12_gorge_shard_hound.png", 10)
	var valk := _find_species(d, "frost_valkyrie")
	if is_instance_valid(valk):
		var fwd := -valk.global_basis.z
		_aim(valk.global_position + fwd * 4.6 + valk.global_basis.x * 2.0 + Vector3.UP * 1.2,
			valk.global_position + Vector3.UP * 1.2, 52.0)
		await _snap("13_gorge_frost_valkyrie.png", 10)

	print("BIOME_SHOWCASE_DONE")
	quit(0)
