extends SceneTree
## Wheel-down and skill activations are separate inputs even when they borrow
## the same clip. Exercise their own clocks, including the blend back to carry.
const Archer = preload("res://scripts/archer.gd")
const State = preload("res://scripts/player_state.gd")
const Armor = preload("res://scripts/armor_data.gd")
const Looks = preload("res://scripts/warband/warband_looks.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Head = preload("res://tests/overhead_head_solid.gd")
const Faces = preload("res://tests/overhead_weapon_faces.gd")
const ITEMS := ["sword_short","sword_arming","sword_great","club_makeshift","branch_heavy",
	"axe_makeshift","javelin_iron","dagger_iron","staff_fire"]
const SKILLS := {
	"sword_great": ["meridian_fall","heavy_swing","ground_breaker","executioner","fault_stamp"],
	"branch_heavy": ["cairn_choir","heavy_swing","ground_breaker"],
	"club_makeshift": ["cairn_choir"], "axe_makeshift": ["amber_hew"], "sword_short": ["gut_hook"],
}
const STEP := 1.0/120.0
const TAIL := 0.24 # after the attack clock; do not skip the outgoing clip blend
const BARE := "Ranger_Head_SuperHero_Male"
const HELM := "Armor_Plate_Head"
var world := Node3D.new()
var failures := 0
var cases := 0
var samples := 0
var proof_dir := ""
var viewport: SubViewport
var camera: Camera3D

func _initialize() -> void:
	call_deferred("run")

func _fail(message: String) -> void:
	failures += 1
	printerr("OVERHEAD_REGRESSION_FAIL ",message)

func run() -> void:
	var filter_item := OS.get_environment("IRONWOOD_OVERHEAD_ITEM")
	proof_dir = OS.get_environment("IRONWOOD_OVERHEAD_PROOF")
	if not filter_item.is_empty() and filter_item not in ITEMS:
		_fail("Unknown IRONWOOD_OVERHEAD_ITEM: "+filter_item)
	elif not proof_dir.is_empty():
		proof_dir = ProjectSettings.globalize_path(proof_dir)
		if DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(proof_dir) != OK:
			_fail("Capture needs a display and writable IRONWOOD_OVERHEAD_PROOF directory")
		else:
			_stage()
			var item := "sword_great" if filter_item.is_empty() else filter_item
			var worst := _case(item,"overhead",Looks.HEIGHT_MAX,true,false)
			if not worst.is_empty():
				await _replay(item,worst)
	else:
		root.add_child(world)
		for item: String in ITEMS:
			if not filter_item.is_empty() and item != filter_item:
				continue
			# Both mercenary height limits and both imported silhouettes per weapon.
			_case(item,"overhead",Looks.HEIGHT_MIN,false,false)
			_case(item,"overhead",Looks.HEIGHT_MAX,true,false)
			# Break the scale/helmet pairing on the long guard and on a moving
			# one-hand carry. Every other common chop above starts stationary.
			if item in ["sword_great","sword_arming"]:
				_case(item,"overhead",Looks.HEIGHT_MIN,true,item == "sword_arming")
				_case(item,"overhead",Looks.HEIGHT_MAX,false,item == "sword_arming")
			if item in ["sword_great","branch_heavy"]:
				_case(item,"hewing_cut",Looks.HEIGHT_MAX,true,false)
			for skill: String in SKILLS.get(item,[]):
				_case(item,skill,Looks.HEIGHT_MAX,true,false)
				if skill in ["meridian_fall","heavy_swing","ground_breaker","cairn_choir"]:
					_case(item,skill,Looks.HEIGHT_MIN,false,false)
			# Drain the temporary equipment discarded by the real loadout setter.
			await process_frame
	if is_instance_valid(viewport):
		viewport.free()
	elif is_instance_valid(world):
		world.free()
	print("OVERHEAD_CLEARANCE_REGRESSION cases=",cases," samples=",samples," failures=",failures)
	quit(0 if failures == 0 else 1)

func _fixture(item: String, height: float, helmet: bool, moving: bool) -> Archer:
	var rig := Archer.new() # a fresh clip, stride, transition, hands and sockets for every take
	world.add_child(rig)
	rig.set_process(false)
	rig.set_physics_process(false)
	var kit := {}
	for slot in Armor.SLOTS:
		kit[slot] = Armor.SET_IDS.find("leather")
	kit.head = Armor.SET_IDS.find("plate" if helmet else "naked")
	rig.apply_loadout(State.build_loadout(item,"",kit))
	rig.set_body_height(height)
	rig.set_ground_sampler(func(_at: Vector3) -> float: return 0.0)
	rig.set_locomotion(Vector3(0,0,-3.5) if moving else Vector3.ZERO,true)
	rig.aim_at(Vector3(0,1.55*height,-20))
	for i in 24:
		rig.advance_animation(1.0/60.0)
	return rig

func _start(rig: Archer, action: String) -> Dictionary:
	if action in ["overhead","hewing_cut"]:
		if not rig.begin_melee("right",action):
			return {}
		return {"duration": rig.melee_seconds("right"),"window": rig._melee_window("right"),"skill": false}
	var def := Rules.by_id(action)
	if def.is_empty() or def.cues.is_empty():
		return {}
	rig.begin_ability(def,Vector3.FORWARD)
	# Don't inadvertently validate the missing-animation fallback sprint.
	if not rig.is_ability() or rig.ability_id != action or rig.ability_clip != str(def.animation):
		return {}
	return {"duration": float(def.duration),"window": Vector2(float(def.cues[0].at),float(def.cues[-1].at)),"skill": true}

func _phase(t: float, clock: Dictionary) -> String:
	var w: Vector2 = clock.window
	if t >= float(clock.duration):
		return "return_to_carry"
	if clock.skill:
		# Skills have discrete damage cues, not continuous melee windows.
		if t < w.x-0.5*STEP:
			return "pre_cue"
		return "cue" if t <= w.y+0.5*STEP else "post_cue"
	return "windup" if t < w.x else ("live" if t <= w.y else "return")

func _case(item: String, action: String, height: float, helmet: bool, moving: bool) -> Dictionary:
	cases += 1
	var nameplate := "%s/%s %.2fx %s %s" % [item,action,height,"plate" if helmet else "bare","jog" if moving else "stand"]
	var rig := _fixture(item,height,helmet,moving)
	var head := Head.new()
	var faces := Faces.new()
	var held := rig.blood_weapon_anchor("right")
	var model := held.get_node_or_null("Model") as MeshInstance3D if held != null else null
	var piece := rig.find_child(HELM if helmet else BARE,true,false) as MeshInstance3D
	var clock := _start(rig,action)
	if not head.bind(piece,rig.skeleton) or not faces.bind(model) or clock.is_empty():
		_fail(nameplate+": missing visible geometry, named clip, or attack clock")
		rig.free()
		return {}
	var worst_tick := -1
	# A visible but frozen carry is not a clearance pass. Use a point on the
	# rendered mesh and its centre so a rotation about either still registers.
	var start_frame := model.global_transform
	var prop_box := model.mesh.get_aabb()
	var travel := 0.0
	var ticks := ceili((float(clock.duration)+TAIL)/STEP)
	for tick in ticks+1:
		if tick > 0:
			rig.advance_animation(STEP)
		if not model.is_visible_in_tree():
			_fail(nameplate+": measured weapon disappeared at tick "+str(tick))
			rig.free()
			return {}
		head.update()
		if tick*STEP < float(clock.duration):
			for p: Vector3 in [prop_box.position,prop_box.get_center()]:
				travel = maxf(travel,(start_frame*p).distance_to(model.to_global(p)))
		if faces.sample(head):
			worst_tick = tick
		samples += 1
	var t := worst_tick*STEP
	var phase := _phase(t,clock)
	var report := "%s t=%.4f/%.3fs %s shape=%s min=%+.2fmm head_local_m=%s weapon_local=%s %s" % [
		nameplate,t,float(clock.duration),phase,head.label,1000.0*faces.minimum,
		faces.on_head,faces.on_weapon,faces.surface]
	if worst_tick < 0 or not is_finite(faces.minimum) or faces.minimum < Faces.PRECISION or rig.phase != "READY" or travel < 0.05:
		_fail(report+" end=%s weapon_travel=%.3fm" % [rig.phase,travel])
	else:
		print("OVERHEAD_CLEAR ",report)
	rig.free()
	return {"tick":worst_tick,"head_local":faces.on_head,"weapon_local":faces.on_weapon,
		"min_m":faces.minimum,"phase":phase,"report":report}

# Dedicated game-material viewport: no debug solids, collision overlays or HUD.
func _stage() -> void:
	viewport = SubViewport.new()
	viewport.size = Vector2i(960,720)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	viewport.add_child(world)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("35404b")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("e1e8ef")
	env.ambient_light_energy = 0.65
	world.get_world_3d().environment = env
	var key := DirectionalLight3D.new()
	world.add_child(key)
	key.rotation_degrees = Vector3(-52,-32,0)
	key.light_energy = 1.5
	var fill := DirectionalLight3D.new()
	world.add_child(fill)
	fill.rotation_degrees = Vector3(-25,145,0)
	fill.light_energy = 0.7
	camera = Camera3D.new()
	world.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.current = true

func _replay(item: String, worst: Dictionary) -> void:
	var rig := _fixture(item,Looks.HEIGHT_MAX,true,false)
	var held := rig.blood_weapon_anchor("right")
	var model := held.get_node("Model") as MeshInstance3D
	var clock := _start(rig,"overhead")
	var hit := int(worst.tick)
	var ticks := [maxi(0,hit-4),hit,mini(ceili((float(clock.duration)+TAIL)/STEP),hit+4)]
	for tick in int(ticks[-1])+1:
		if tick > 0:
			rig.advance_animation(STEP)
		if tick not in ticks:
			continue
		var skull := rig.skeleton.global_transform*rig.skeleton.get_bone_global_pose(rig.skeleton.find_bone("Head"))
		var centre := skull.origin+Vector3.UP*0.09
		var mark := model.to_global(worst.weapon_local)
		if tick == hit:
			var rest := rig.skeleton.get_bone_global_rest(rig.skeleton.find_bone("Head"))
			var frame := Transform3D((skull.basis*rest.basis.inverse()).orthonormalized(),skull.origin)
			if (frame*(worst.head_local as Vector3)).distance_to(mark) > 0.001:
				_fail("Closest-approach replay did not reproduce the measured pose")
				break
		for angle in ["context","crown"]:
			var focus := centre if angle == "context" else centre.lerp(mark,0.30)
			var eye := Vector3(1.0,0.22,-0.40) if angle == "context" else Vector3(-0.35,0.32,-1.0)
			camera.size = 2.25 if angle == "context" else 0.88
			camera.look_at_from_position(focus+eye.normalized()*3.4,focus)
			await process_frame
			await RenderingServer.frame_post_draw
			var file := "%s_overhead_%s_%04d_%s.png" % [item,"closest" if tick == hit else "adjacent",tick,angle]
			var image := viewport.get_texture().get_image()
			if image == null or image.is_empty() or image.save_png(proof_dir.path_join(file)) != OK:
				_fail("Cannot write "+file)
			else:
				print("OVERHEAD_PROOF ",file," t=",tick*STEP)
	rig.free()
