extends SceneTree
## The two old landmarks (palm on hilt; tip on arc) cannot distinguish a
## forward grip from a backwards one. Measure the *actual posed knuckles*
## against the *visible model*, including the fist's back and the rear hand.
const Archer = preload("res://scripts/archer.gd")
const Kit = preload("res://scripts/player_state.gd")
const Skills = preload("res://scripts/ability_rules.gd")
const SAMPLES := 120
var skin := preload("res://tests/melee_skin_samples.gd").new()
var rig: Archer
var checks := 0
var failures := 0
var traces := 0
var strikes := 0
var travel := 0.0
var off_window := false
var min_row := 1.0
var min_back := 1.0
var max_gap := 0.0
var max_turn := 0.0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func sweep(hand: String, _a: Vector3, before: Vector3, _b: Vector3, after: Vector3, _r: float) -> void:
	strikes += 1
	travel += before.distance_to(after)
	off_window = off_window or not rig.in_strike_window(hand)

func joints(names: Array, side: String) -> Array[Vector3]:
	var points: Array[Vector3] = []
	for name: String in names:
		var bone := rig.skeleton.find_bone(name+side)
		points.append((rig.skeleton.global_transform*rig.skeleton.get_bone_global_pose(bone)).origin)
	return points

func fresh() -> Dictionary:
	return {"row":1.0,"back":1.0,"gap":0.0,"opposition":-1.0,"rear_min":INF,"rear_max":-INF,"turn":0.0,"previous":{}}

func observe(m: Dictionary, side: String, model: Node3D, rear: bool, closed: bool) -> void:
	var p := joints(["hand_","index_01_","middle_01_","ring_01_","pinky_01_"],side)
	var row := (p[1]-p[4]).normalized()
	var palm := (p[1]+p[2]+p[3]+p[4])*0.25-p[0]
	var dorsal := palm.cross(row).normalized()*(1.0 if side == "r" else -1.0)
	var axis := -model.global_basis.z.normalized()
	if closed:
		var measured := skin.sample(rig,model,side)
		m.row = minf(m.row,row.dot(axis))
		m.gap = maxf(m.gap,measured.x)
		m.opposition = maxf(m.opposition,measured.y)
		if rear:
			m.rear_min = minf(m.rear_min,measured.z)
			m.rear_max = maxf(m.rear_max,measured.z)
		else:
			m.back = minf(m.back,dorsal.dot(-model.global_basis.y.normalized()))
	# Roll must be continuous relative to the forearm, even in acquisition
	# and recovery where the rear palm need not yet be on the same handle.
	var hand := rig.skeleton.find_bone("hand_"+side)
	var q := rig.skeleton.get_bone_pose_rotation(hand)
	if m.previous.has(side):
		var jump := rad_to_deg(q.angle_to(m.previous[side]))
		if jump > m.turn:
			m.turn = jump
			m.worst = "%s %s t=%.4f" % [side,rig.phase,rig._phase_time]
	m.previous[side] = q

func result(label: String, m: Dictionary, rear_limit: float) -> void:
	traces += 1
	min_row = minf(min_row,m.row)
	min_back = minf(min_back,m.back)
	max_gap = maxf(max_gap,m.gap)
	max_turn = maxf(max_turn,m.turn)
	check(m.row > 0.78 and m.back > 0.85,"%s: forward index / back of fist dot %.3f / %.3f" % [label,m.row,m.back])
	check(m.gap < 0.028,"%s: deformed pads to actual hilt %.3f m" % [label,m.gap])
	check(m.opposition < 0.0,"%s: opposed thumb/finger pads dot %.3f" % [label,m.opposition])
	if rear_limit > 0.0:
		check(m.rear_min >= 0.068 and m.rear_max <= rear_limit,
			"%s: rear fist occupies %.3f..%.3f m along the grip (limit %.3f)" % [label,m.rear_min,m.rear_max,rear_limit])
	check(m.turn < 100.0,"%s: wrist snaps %.1f degrees in 1/%d action (%s)" % [label,m.turn,SAMPLES,m.get("worst","")])

func weapon_samples(m: Dictionary, closed: bool) -> void:
	var right: Node3D = rig.active_dagger if rig.weapon == "dagger" else rig.active_sword
	observe(m,"r",right,false,true)
	if rig.swings_two_handed():
		observe(m,"l",right,true,closed)
	elif rig.weapon == "dual":
		observe(m,"l",rig.active_off_weapon,false,true)

func bounds(label: String, hand: String) -> void:
	var model: Node3D = rig.active_off_weapon if hand == "left" else (
		rig.active_dagger if rig.weapon == "dagger" else rig.active_sword)
	var mesh := model.get_node("Model") as MeshInstance3D
	var tip := model.to_local(rig.get_blade_tip(hand))
	check(tip.z >= mesh.get_aabb().position.z-0.002 and tip.z < -0.20,
		"%s: sampled tip %.3f is not real material (model ends %.3f)" % [label,tip.z,mesh.get_aabb().position.z])

func exercise(main: String, off: String, height: float, rate: float, ranked: bool = false) -> void:
	rig.apply_loadout(Kit.build_loadout(main,off,{}))
	rig.set_body_height(height)
	rig.run_rate_scale = rate
	rig.set_locomotion(Vector3.ZERO,true)
	rig.advance_animation(0.4)
	var rear_limit := 0.0
	if rig.swings_two_handed():
		rear_limit = 0.27 if main == "sword_great" else (0.20 if main == "branch_heavy" else 0.15)
	var id := "%s/%s h%.2f x%.2f" % [main,off,height,rate]
	bounds(id,"right")
	if rig.weapon == "dual":
		bounds(id,"left")
	var idle := fresh()
	weapon_samples(idle,true)
	result(id+" idle",idle,rear_limit)
	rig.set_blocking(true,Vector3(0.12,0.25 if ranked else -0.21,-1.0).normalized())
	rig.advance_animation(0.4)
	var guard := fresh()
	for frame in 8:
		rig.advance_animation(1.0/60.0)
		weapon_samples(guard,true)
	result(id+" held guard",guard,rear_limit)
	rig.set_blocking(false)
	rig.advance_animation(0.4)
	var carry := fresh()
	for frame in 64:
		rig.set_locomotion(Vector3.FORWARD*6.4,true)
		rig.advance_animation(1.0/120.0)
		weapon_samples(carry,true)
	result(id+" carry",carry,rear_limit)
	rig.set_locomotion(Vector3.ZERO,true)
	rig.advance_animation(0.4)
	for hand: String in (["right","left"] if rig.weapon == "dual" else ["right"]):
		var variants := ["diagonal_right","diagonal_left","stab","overhead"]
		if hand == "right" and not rig.player_technique().is_empty():
			variants.append(rig.player_technique())
		for variant: String in variants:
			var label := "%s %s %s" % [id,hand,variant]
			if not rig.begin_melee(hand,variant):
				check(false,label+" refused")
				continue
			if ranked:
				rig.retime_melee(hand,rig.melee_seconds(hand)*0.73)
			strikes = 0
			travel = 0.0
			off_window = false
			var m := fresh()
			var step := rig.melee_seconds(hand)/SAMPLES
			for frame in SAMPLES:
				rig.advance_animation(step)
				weapon_samples(m,rig.in_strike_window(hand) or variant in ["stab","overhead"])
			result(label,m,rear_limit)
			check(strikes >= 5 and travel > 0.035*height and not off_window,
				"%s: %d live sweeps, tip travel %.3f m, outside window %s" % [label,strikes,travel,off_window])
			rig.advance_animation(0.25)

func action(id: String, kit: String) -> void:
	rig.apply_loadout(Kit.build_loadout(kit,"",{}))
	rig.advance_animation(0.3)
	var definition := Skills.by_id(id)
	rig.begin_ability(definition,Vector3.FORWARD)
	check(rig.phase == "ABILITY" and rig.current_clip() == "performance/" + id,id+" plays its equipped skill clip")
	var m := fresh()
	for frame in SAMPLES:
		rig.advance_animation(float(definition.duration)/SAMPLES)
		weapon_samples(m,true)
	result(id,m,0.27 if rig.swings_two_handed() else 0.0)

func exchange() -> void:
	rig.apply_loadout(Kit.build_loadout("sword_short","dagger_ironwood",{}))
	rig.advance_animation(0.4)
	check(rig.begin_melee("left","diagonal_left"),"left hand loads before swap")
	rig.advance_animation(rig.melee_seconds("left")*0.43)
	var before := rig._bone_world(rig._arms[0][2])
	rig.set_sword(4)
	var after := rig._bone_world(rig._arms[0][2])
	check(not rig.is_melee() and before.basis.get_rotation_quaternion().angle_to(after.basis.get_rotation_quaternion()) < 0.1,
		"dropping a live offhand cut doesn't snap the wrist or transfer its hit")
	rig.advance_animation(0.2)
	var m := fresh()
	weapon_samples(m,true)
	result("branch acquired after active dual",m,0.20)

func run() -> void:
	rig = Archer.new()
	root.add_child(rig)
	rig.set_physics_process(false)
	skin.bind(rig)
	rig.aim_at(Vector3(0,1.2,-10))
	rig.melee_sweep.connect(sweep)
	for kit in ["sword_short","sword_makeshift","sword_arming","club_makeshift","throwing_axe",
			"dagger_iron","dagger_ironwood","dagger_throwing","sword_great","branch_heavy","javelin_iron"]:
		exercise(kit,"",0.86,0.5)
		exercise(kit,"",1.14,1.5,true)
	for off in ["sword_arming","sword_makeshift","dagger_iron","dagger_ironwood"]:
		exercise("sword_short",off,1.0,1.5)
	action("backstab","dagger_ironwood")
	action("butchers_cut","sword_short")
	action("wide_sweep","sword_great")
	action("ground_breaker","branch_heavy")
	exchange()
	rig.queue_free()
	await process_frame
	print("MELEE_GRIP_REGRESSION traces=%d checks=%d failures=%d min_forward=%.3f min_back=%.3f max_gap=%.4f max_turn_deg=%.1f" % [traces,checks,failures,min_row,min_back,max_gap,max_turn])
	quit(1 if failures else 0)
