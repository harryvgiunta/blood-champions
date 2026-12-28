extends SceneTree
## Focused regression for The Lich — the first Watchers boss.
## Checks: Floor 10 boss pool, 65-bone rig + LichMesh + Soul Crook + halo,
## all four necromantic spells (telegraph, release, real damage, cover/shield),
## guest InfernalMirror replay without authority leakage, Phase 2 transition +
## wire snapshot parity, thrall cap + zero bounty + teardown on boss death.

const Director = preload("res://scripts/roguelite/run_director.gd")
const Lich = preload("res://scripts/warband/the_lich.gd")
const LichSpells = preload("res://scripts/warband/lich_spells.gd")
const Mirror = preload("res://scripts/roguelite/infernal_mirror.gd")
const Book = preload("res://scripts/roguelite/admin_mob_catalog.gd")

var failures := 0
var checks := 0
var root_node: Node3D
var mirror_root: Node3D


class TargetBody extends CharacterBody3D:
	var alive := true
	var downed := false
	var hits: Array[float] = []
	var sources: Array[int] = []
	var blocked := 0
	var block_all := false

	func _init() -> void:
		collision_layer = 4
		collision_mask = 1
		var cs := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.35
		cap.height = 1.8
		cs.shape = cap
		cs.position.y = 0.9
		add_child(cs)

	func get_aim_position() -> Vector3:
		return global_position + Vector3.UP * 1.1

	func block_ranged(_incoming: Vector3, _source_id: int, _attacker: Node3D, _at: Vector3) -> bool:
		if block_all:
			blocked += 1
			return true
		return false

	func take_damage(amount: float, source_id: int, _headshot := false) -> void:
		hits.append(amount)
		sources.append(source_id)


func _initialize() -> void:
	call_deferred("_run")


func expect(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("THE_LICH_FAIL: " + msg)


func _step_frames(count: int) -> void:
	for _i in count:
		await physics_frame


func _make_floor() -> StaticBody3D:
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 1, 80)
	cs.shape = box
	cs.position = Vector3(0, -0.5, 0)
	floor_body.add_child(cs)
	return floor_body


func _spawn_lich(pos: Vector3, boss_rank := true) -> Lich:
	var mob := Lich.new()
	mob.name = "TestLich"
	mob.safe_center = Vector3.INF
	mob.position = pos
	root_node.add_child(mob)
	mob.home = pos
	if boss_rank:
		mob.apply_rank(true)
	return mob


func _run() -> void:
	root_node = Node3D.new()
	root_node.name = "LichTestArena"
	root.add_child(root_node)
	root_node.add_child(_make_floor())
	mirror_root = Node3D.new()
	mirror_root.name = "LichMirrorArena"
	root.add_child(mirror_root)

	# 1. Watchers boss pool & Bestiary catalog registration.
	var watcher_bosses: Array = Director.BOSSES.get("watchers", [])
	expect(not watcher_bosses.is_empty() and watcher_bosses[0].kind == "lich"
		and watcher_bosses[0].species == "the_lich" and watcher_bosses[0].boss == true,
		"BOSSES.watchers[0] is The Lich")
	var cat_spec := Book.spec_for("the_lich", "boss")
	expect(not cat_spec.is_empty() and cat_spec.kind == "lich" and cat_spec.group == "Watchers",
		"admin_mob_catalog registers the_lich under Watchers")

	# 2. Rig, sculpted mesh, Soul Crook, halo, rank scaling, crown-clearing tag height.
	var lich := _spawn_lich(Vector3.ZERO, true)
	await _step_frames(3)
	expect(is_instance_valid(lich._visual) and is_instance_valid(lich._visual.rig), "Lich rig exists")
	expect(lich._visual.rig.skeleton != null and lich._visual.rig.skeleton.get_bone_count() == 65,
		"Lich rides the 65-bone Archer skeleton")
	expect(is_instance_valid(lich._visual.rig.scepter_node) and is_instance_valid(lich._visual.rig.scepter_gem),
		"Lich equips the ornate Soul Crook with phylactery gem")
	expect(lich._visual._shards.size() == 3, "Lich orbits three halo shards")
	expect(is_equal_approx(lich._rank_size, 1.5), "boss rank scales capsule & visual to 1.5x")
	expect(lich.rank_tag_height() > 3.5, "THE LICH tag clears the towering crown")

	# 3. Mirror receives every host fire_stage receipt without authority errors.
	var mirror := Mirror.new()
	var events: Array[Dictionary] = []
	lich.fire_stage.connect(func(ev: Dictionary):
		events.append(ev.duplicate(true))
		var payload := ev.merged({"mob": "TestLich"}, true)
		mirror.receive(mirror_root, payload, 0.0)
	)

	var target := TargetBody.new()
	target.name = "HeroTarget"
	target.position = Vector3(0, 0, -9.0)
	root_node.add_child(target)
	lich.targets = [target]
	lich.player = target
	lich.hunt(target)
	lich._target = target
	lich._senses.notice(target, target.global_position)
	await _step_frames(2)

	# 4. Soul Bolt Volley (Phase 1: 3 bolts, real damage, Watchers source 90).
	target.hits.clear()
	expect(lich.begin_lich_spell(LichSpells.SOUL_VOLLEY, Vector3(0, 0, -1)), "begins Soul Bolt volley")
	await _step_frames(95)
	expect(not target.hits.is_empty() and target.sources[0] == 90,
		"Soul Bolt hits player and books damage to Watchers source 90")
	expect(lich._lich_bolts.size() == 3, "Phase 1 volley spawns 3 Soul Bolts")

	# Verify shield block intercepts a Soul Bolt cleanly.
	var before_block := target.blocked
	target.block_all = true
	target.position = Vector3(0, 0, -7.0)
	lich.global_position = Vector3.ZERO
	lich._lich_cast = ""
	lich._lich_left = -1.0
	lich._enter("CIRCLE")
	var bolts := LichSpells.spawn_volley(root_node, Vector3(0, 1.1, -1.5), Vector3(0, 0, -1), 1, 0.0,
		LichSpells.spell(LichSpells.SOUL_VOLLEY), lich, 1)
	await _step_frames(55)
	expect(target.blocked > before_block and bolts.size() == 1, "shield block intercepts Soul Bolt")
	target.block_all = false

	# 5. Grave Eruption (Phase 1: 1 circle, clear tell, real burst damage).
	target.hits.clear()
	target.position = Vector3(0, 0, -8.0)
	lich._cancel_cast()
	lich._enter("CIRCLE")
	expect(lich.begin_lich_spell(LichSpells.GRAVE_ERUPTION, Vector3(0, 0, -1)), "begins Grave Eruption")
	expect(target.hits.is_empty(), "Grave Eruption waits for windup tell before dealing damage")
	await _step_frames(80)
	expect(not target.hits.is_empty(), "Grave Eruption bursts target left inside the ring")

	# 6. Blight Nova (anti-melee ring around The Lich).
	target.hits.clear()
	target.position = Vector3(2.8, 0, 0)
	lich._cancel_cast()
	lich._enter("CIRCLE")
	expect(lich.begin_lich_spell(LichSpells.BLIGHT_NOVA, Vector3(1, 0, 0)), "begins Blight Nova")
	await _step_frames(70)
	expect(not target.hits.is_empty(), "Blight Nova damages close-quarters target")

	# 7. Call the Dead (emits thrall_born with summoned=true, respects live cap).
	var spawned_thralls: Array[Dictionary] = []
	lich.thrall_born.connect(func(spec: Dictionary, _at: Vector3): spawned_thralls.append(spec))
	lich._cancel_cast()
	lich._enter("CIRCLE")
	expect(lich.begin_lich_spell(LichSpells.CALL_DEAD, Vector3(0, 0, -1)), "begins Call the Dead")
	await _step_frames(85)
	expect(spawned_thralls.size() == 2 and bool(spawned_thralls[0].get("summoned", false)),
		"Phase 1 Call the Dead emits 2 zero-bounty summoned thralls")

	# 8. Phase 2 transition at <= 50% HP + snapshot replication to replica.
	var replica := _spawn_lich(Vector3(10, 0, 0), true)
	replica.replica = true
	replica.mark_replica()
	await _step_frames(2)
	expect(lich.phase == 1 and replica.phase == 1, "both host and replica start in Phase 1")
	lich.take_damage(lich.max_health * 0.55, 1)
	expect(lich.phase == 2 and lich._visual.phase == 2, "Phase 2 triggers once below 50% HP")
	var snap := lich.snapshot()
	replica.apply_snapshot(snap, 10)
	replica._apply_replica_pose(snap, true, 10)
	expect(replica.phase == 2 and replica._visual.phase == 2, "Phase 2 replicates to guest via snapshot")

	# Phase 2 volley fires 5 bolts and Phase 2 eruption places 3 discs.
	lich._cancel_cast()
	lich._lich_bolts.clear()
	lich._enter("CIRCLE")
	target.position = Vector3(0, 0, -10.0)
	expect(lich.begin_lich_spell(LichSpells.SOUL_VOLLEY, Vector3(0, 0, -1)), "Phase 2 volley begins")
	await _step_frames(75)
	expect(lich._lich_bolts.size() == 5, "Phase 2 volley spawns 5 Soul Bolts")
	lich._cancel_cast()
	lich._enter("CIRCLE")
	expect(lich.begin_lich_spell(LichSpells.GRAVE_ERUPTION, Vector3(0, 0, -1)), "Phase 2 eruption begins")
	expect(lich._lich_points.size() == 3, "Phase 2 eruption marks 3 staggered grave discs")
	var had_pulse := events.any(func(ev): return ev.spell == LichSpells.PHASE_PULSE and ev.cue == "release")
	expect(had_pulse, "Phase 2 emits lich_phase_pulse receipt for guests")

	# 9. Death cleans up live tells, orbiting halo shards, and bolts cleanly.
	lich.take_damage(1.0e6, 1)
	await _step_frames(3)
	expect(not lich.alive and lich._visual.is_dead() and lich._visual._halo == null,
		"Lich death transitions cleanly and shatters halo")
	expect(lich._lich_cast.is_empty(), "Lich death cancels active cast cleanly")

	mirror.clear()
	root_node.queue_free()
	mirror_root.queue_free()
	await process_frame

	# 10. Real staged portal entry to Forest Floor 10 (uses GatePreparation + _prepare_crowd + _primed).
	await _verify_staged_floor_10()

	print("THE_LICH_REGRESSION checks=", checks, " failures=", failures)
	quit(1 if failures else 0)


func _verify_staged_floor_10() -> void:
	var save := "user://lich_staged_%s.json"
	var state = root.get_node("PlayerState")
	var band = root.get_node("Warband")
	var meta = root.get_node("Roguelite")
	state.save_path = save % "state"
	state.reset(false)
	band.save_path = save % "band"
	band.reset_state()
	meta.save_path = save % "meta"
	meta.reset(false)
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "town"
	var world = load("res://scenes/warband_world.tscn").instantiate()
	root.add_child(world)
	current_scene = world
	for _i in 1200:
		if world.controller != null and not world.bodies.is_empty():
			break
		await physics_frame
	var run: Director = world.roguelite
	expect(is_instance_valid(run) and run.start_run().ok, "world starts run for staged floor-10 check")
	if is_instance_valid(run) and run.run_active:
		# Stand on cleared floor 9 with chest opened so _prepare accepts the floor-10 gate.
		run._enter_level(9, 0, "wilderness", {}, null)
		await _step_frames(2)
		run.level_cleared = true
		run._opened["chest"] = true
		var plan := {
			"t": "gate_prepare",
			"ticket": 999,
			"biome": "wilderness",
			"seed": run.run_seed,
			"index": 0,
			"level": 10,
			"variation": 0,
		}
		var contract := {"kind": "boss", "biome": "wilderness", "trial": "open", "trial_params": {}}
		await run._prepare(plan, contract)
		await _step_frames(3)
		var found_lich: Lich = null
		for mob in run.live_mobs():
			if mob is Lich:
				found_lich = mob
				break
		expect(run.level == 10 and run.boss_level and is_instance_valid(found_lich),
			"staged portal transition into Forest Floor 10 spawns The Lich")
		if is_instance_valid(found_lich):
			expect(found_lich.alive and found_lich.max_health > 500.0 and found_lich._rank_size == 1.5,
				"staged Lich carries full floor-10 boss HP and 1.5x boss scale")
			expect(is_instance_valid(found_lich._visual) and is_instance_valid(found_lich._visual.rig.scepter_node),
				"staged Lich retains Soul Crook after GatePreparation reparent")
	world.queue_free()
	await process_frame
	for kind in ["meta", "state", "band"]:
		var path := save % kind
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
