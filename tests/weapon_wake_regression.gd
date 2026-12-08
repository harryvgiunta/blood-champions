extends SceneTree
## Sample the press itself (zero elapsed time) AND the next moving frames.
## A phase change alone won't catch a low rear fist left behind by the blade.
const Body = preload("res://scripts/warband/warband_body.gd")
const Archer = preload("res://scripts/archer.gd")
const Kit = preload("res://scripts/player_state.gd")
const Armor = preload("res://scripts/armor_data.gd")
const Head = preload("./overhead_head_solid.gd")
const Faces = preload("./overhead_weapon_faces.gd")
const STEP := 1.0/120.0
var body: Body
var r: Archer
var failures := 0
var cases := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func advance(dt: float) -> void:
	r.advance_animation(dt)
	body.combat.advance(dt)

func observe() -> PackedVector3Array:
	var joints := r.get_joint_positions()
	var points := PackedVector3Array([joints.right_wrist,joints.left_wrist,r.get_blade_base("right"),r.get_blade_tip("right")])
	if r.weapon == "dual":
		points.append(r.get_blade_base("left"))
		points.append(r.get_blade_tip("left"))
	return points

func displacement(a: PackedVector3Array, b: PackedVector3Array) -> float:
	var largest := 0.0
	for i in a.size(): largest = maxf(largest,a[i].distance_to(b[i]))
	return largest

func take(item: String, off: String, hand: String, action: String, partial: bool) -> void:
	cases += 1
	var label := "%s/%s %s %s partial=%s" % [item,off,hand,action,partial]
	r.apply_loadout(Kit.build_loadout(item,off,{"head":Armor.SET_IDS.find("plate")}))
	r.set_locomotion(Vector3.FORWARD*2.0,true)
	for i in 10: advance(0.05)
	r.set_locomotion(Vector3.ZERO,true)
	for i in 48: advance(0.05)
	var alert := observe()
	for i in (19 if partial else 30): advance(0.05)
	check(r._rest_weight > 0.35 and r._rest_weight < 0.70 if partial else r._rest_weight > 0.99,label+" failed to reach starting weight")
	var low := observe()
	var head := Head.new()
	var shell := r.find_child("Armor_Plate_Head",true,false) as MeshInstance3D
	if not head.bind(shell,r.skeleton):
		check(false,label+" missing visible helmet")
		return
	var faces: Array[Faces] = []
	for key: String in (["right","left"] if r.weapon == "dual" else ["right"]):
		var model := r.blood_weapon_anchor(key).get_node("Model") as MeshInstance3D
		var sampler := Faces.new()
		if not sampler.bind(model):
			check(false,label+" missing geometry for "+key)
			return
		faces.append(sampler)
	var ok: bool
	match action:
		"guard": ok = body.combat.start_block(Vector3(0,0.35,-1)) and r.is_blocking()
		"throw": ok = body.combat.begin_throw() and r.phase == "T_DRAW"
		_: ok = body.combat.begin_melee(hand,action) and r.has_melee(hand)
	if not ok:
		check(false,label+" rejected first press")
		return
	var immediate := displacement(low,observe())
	check(immediate < 0.035,label+" zero-time wrist or tip jump %.3f m" % immediate)
	var gap := 0.0
	var worst_ticks := [0,0]
	var ticks := mini(20,ceili(r.melee_seconds(hand)/STEP)-1) if r.is_melee() else 20
	for tick in ticks:
		head.update()
		for i in faces.size():
			if faces[i].sample(head): worst_ticks[i] = tick
		if r.swings_two_handed() and action != "throw" and tick*STEP < Archer.BLEND_SECONDS:
			var held := r.blood_weapon_anchor("right")
			var guide := held.to_local(r._bone_world(r._arms[0][2])*r._sword_grip_left.origin)
			gap = maxf(gap,Vector2(guide.x,guide.y).length())
		advance(STEP)
		if tick == 5:
			check(displacement(low,observe()) > 0.008,label+" weapon and wrists still frozen 50 ms after press")
	for i in faces.size():
		check(faces[i].minimum > Faces.PRECISION,label+" helmet clearance %.4f m at %.3fs" % [faces[i].minimum,worst_ticks[i]*STEP])
	check(gap < 0.022,label+" support misses shaft by %.3f m" % gap)
	if action == "guard": body.combat.stop_block()
	elif action == "throw": body.combat.release_throw()
	elif item in ["dagger_iron","sword_short"] and off.is_empty():
		# Look INSIDE the paid return, not only at the READY writer after it.
		while r.has_melee(hand) and r.melee_seconds(hand)-r._phase_time > 2.0*STEP: advance(STEP)
		check(r.has_melee(hand),label+" did not observe the paid return")
		var restored := observe()
		check(restored[0].distance_to(alert[0]) < restored[0].distance_to(low[0]),label+" recovered to the low wrist")
	for i in 85:
		if r.phase == "READY": break
		advance(0.05)
	for i in 57: advance(0.05)
	var ready := observe()
	check(r.phase == "READY" and r._rest_weight < 0.001 and displacement(ready,alert) < displacement(ready,low),
		label+" after recovery: phase=%s rest=%.3f distance to alert/low=%.3f/%.3f" % [r.phase,r._rest_weight,displacement(ready,alert),displacement(ready,low)])

func run() -> void:
	body = Body.new()
	body.authoritative = true
	root.add_child(body)
	r = body.rig
	r.set_physics_process(false)
	body.set_process(false)
	r.set_ground_sampler(func(_at: Vector3) -> float: return 0.0)
	body.combat.set_motion(Vector3.ZERO,false,true)
	body.combat.set_aim(Vector3(0,1.5,-16))
	take("sword_short","","right","diagonal_left",false)
	take("dagger_iron","","right","stab",true)
	take("sword_short","dagger_iron","left","stab",false)
	take("sword_short","dagger_iron","right","overhead",true)
	take("sword_arming","shield_tower","right","guard",false)
	take("sword_great","","right","overhead",true)
	take("branch_heavy","","right","diagonal_right",false)
	take("staff_fire","","right","diagonal_left",false)
	take("staff_bone","","right","guard",true)
	take("javelin_iron","","right","throw",false)
	body.free()
	print("WEAPON_WAKE_REGRESSION cases=",cases," failures=",failures)
	quit(int(failures != 0))
