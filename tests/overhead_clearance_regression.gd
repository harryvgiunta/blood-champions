extends SceneTree
## Wheel-down and skill activations are separate inputs even when they borrow
## the same clip. Exercise their own clocks, including the blend back to carry.
const Archer = preload("res://scripts/archer.gd")
const State = preload("res://scripts/player_state.gd")
const Armor = preload("res://scripts/armor_data.gd")
const Looks = preload("res://scripts/warband/warband_looks.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Head = preload("./overhead_head_solid.gd")
const Faces = preload("./overhead_weapon_faces.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const Controller = preload("res://scripts/warband/possession_controller.gd")
const Eye = preload("res://scripts/warband/possession_camera.gd")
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
# Each row names the user's take; `action` is the expected result of the press,
# never a variant injected into the field rig. LMB alternates on accepted cuts.
const FIELD := {
	"hatchet-backhand": {"item":"hatchet_makeshift", "action":"diagonal_left", "head":"plate", "move":true},
	"hatchet-forehand": {"item":"hatchet_makeshift", "action":"diagonal_right", "head":"naked", "move":true},
	"short-backhand": {"item":"sword_short", "action":"diagonal_left", "head":"plate", "move":true},
	"short-forehand": {"item":"sword_short", "action":"diagonal_right", "head":"naked", "move":true},
	"great-off-shoulder": {"item":"sword_great", "action":"diagonal_left", "head":"plate"},
	"roll-chop": {"item":"hatchet_makeshift", "action":"overhead", "head":"plate"},
	"dual-chop": {"item":"sword_short", "off":"sword_arming", "action":"overhead", "head":"plate"},
	"guard-release": {"item":"sword_arming", "action":"overhead", "head":"plate"},
	"cloth-chop": {"item":"sword_great", "action":"overhead", "head":"cloth", "move":true},
	"cloth-staff": {"item":"staff_fire", "action":"overhead", "head":"cloth", "move":true},
	"cloth-javelin": {"item":"javelin_iron", "action":"overhead", "head":"cloth"},
}
var field_id := ""
var field: Dictionary = {}
var body: Body
var controller: Controller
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
	var selected := OS.get_environment("IRONWOOD_OVERHEAD_CASE")
	proof_dir = OS.get_environment("IRONWOOD_OVERHEAD_PROOF")
	if not selected.is_empty() and (not FIELD.has(selected) or (not filter_item.is_empty() and FIELD[selected].item != filter_item)):
		_fail("Unknown or incompatible IRONWOOD_OVERHEAD_CASE: "+selected)
	elif not filter_item.is_empty() and filter_item not in ITEMS and filter_item != "hatchet_makeshift":
		_fail("Unknown IRONWOOD_OVERHEAD_ITEM: "+filter_item)
	elif not proof_dir.is_empty():
		proof_dir = ProjectSettings.globalize_path(proof_dir)
		if DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(proof_dir) != OK:
			_fail("Capture needs a display and writable IRONWOOD_OVERHEAD_PROOF directory")
		else:
			_stage()
			if not selected.is_empty():
				_install_floor()
				await _field_case(selected)
			else:
				var item := "sword_great" if filter_item.is_empty() else filter_item
				var worst := await _case(item,"overhead",Looks.HEIGHT_MAX,true,false)
				if not worst.is_empty():
					await _replay(item,worst)
	else:
		root.add_child(world)
		_install_floor()
		for item: String in ITEMS:
			if not selected.is_empty():
				break
			if not filter_item.is_empty() and item != filter_item:
				continue
			# Both mercenary height limits and both imported silhouettes per weapon.
			await _case(item,"overhead",Looks.HEIGHT_MIN,false,false)
			await _case(item,"overhead",Looks.HEIGHT_MAX,true,false)
			# Break the scale/helmet pairing on the long guard and on a moving
			# one-hand carry. Every other common chop above starts stationary.
			if item in ["sword_great","sword_arming"]:
				await _case(item,"overhead",Looks.HEIGHT_MIN,true,item == "sword_arming")
				await _case(item,"overhead",Looks.HEIGHT_MAX,false,item == "sword_arming")
			if item in ["sword_great","branch_heavy"]:
				await _case(item,"hewing_cut",Looks.HEIGHT_MAX,true,false)
			for skill: String in SKILLS.get(item,[]):
				await _case(item,skill,Looks.HEIGHT_MAX,true,false)
				if skill in ["meridian_fall","heavy_swing","ground_breaker","cairn_choir"]:
					await _case(item,skill,Looks.HEIGHT_MIN,false,false)
			# Drain the temporary equipment discarded by the real loadout setter.
			await process_frame
		for id: String in FIELD:
			if (selected.is_empty() or selected == id) and (filter_item.is_empty() or filter_item == FIELD[id].item):
				await _field_case(id)
	if is_instance_valid(viewport):
		viewport.free()
	elif is_instance_valid(world):
		world.free()
	print("OVERHEAD_CLEARANCE_REGRESSION cases=",cases," samples=",samples," failures=",failures)
	quit(0 if failures == 0 else 1)

func _install_floor() -> void:
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(100,1,100)
	shape.shape = box
	shape.position.y = -0.5
	floor_body.add_child(shape)
	world.add_child(floor_body)

func _field_case(id: String) -> void:
	field_id = id
	field = FIELD[id]
	var worst := await _case(field.item,field.action,float(Looks.profile_for(1).height),field.head != "naked",field.get("move",false))
	if not proof_dir.is_empty() and not worst.is_empty():
		await _replay(field.item,worst)

func _fixture(item: String, height: float, helmet: bool, moving: bool) -> Archer:
	if not field.is_empty():
		return await _field_fixture()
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

func _mouse(button: MouseButton, pressed := true) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	if pressed:
		controller._mouse_press(event)
	else:
		controller._mouse_release(event)

func _field_fixture() -> Archer:
	body = Body.new()
	body.appearance = Looks.profile_for(1)
	body.authoritative = true
	body.is_local = true
	world.add_child(body)
	var rig: Archer = body.rig
	rig.set_process(false)
	rig.set_physics_process(false)
	var kit := {"head":Armor.SET_IDS.find(field.head),"feet":0,"chest":0,"hands":1,"legs":0}
	rig.apply_loadout(State.build_loadout(field.item,field.get("off",""),kit))
	controller = Controller.new()
	body.add_child(controller)
	controller.set_physics_process(false)
	controller.input_enabled = false # no desktop events mixed into this take
	controller.active_actor = body
	controller.camera_rig = Eye.new()
	body.get_parent().add_child(controller.camera_rig)
	controller.camera_rig.set_process(false)
	controller.camera_rig.pitch = -0.40 if field_id == "guard-release" else 0.0
	controller.camera_rig.follow(body,true)
	if field_id == "guard-release":
		_mouse(MOUSE_BUTTON_RIGHT)
	# Establish genuine floor contact and a settled stride/guard, not a pose flag.
	for tick in range(1,49):
		await _advance(rig,tick,false)
	return rig

# Body.step integrates move_and_slide on a real 60 Hz physics frame. Inspect the
# rig twice per body step: the animator and geometry proof keep their 120 Hz clock.
func _advance(rig: Archer, tick: int, attacking := true) -> void:
	if body != null and tick % 2 == 1:
		await physics_frame
		var t := tick*STEP if attacking else 0.0
		var direction := Vector2.ZERO
		if field.get("move",false):
			direction = Vector2(3.8,4).normalized() if t < 0.35 else Vector2(1,-2).normalized()
		if attacking and field.action != "overhead" and t < 0.25:
			controller.camera_rig.rotate_view(-0.025,0.0)
		controller.camera_rig.update(2.0*STEP)
		var aim := controller.aim_sample()
		controller._aim(body,aim.point,aim.origin)
		body.accept_network_input(direction,false)
		body.step(2.0*STEP,[])
	rig.advance_animation(STEP)

func _dispose(rig: Archer) -> void:
	if body == null:
		rig.free()
	else:
		controller.camera_rig.free()
		body.free()
		body = null
		controller = null

func _field_press(rig: Archer, action: String) -> bool:
	if not body.is_on_floor() or (field.get("move",false) and body.velocity.slide(Vector3.UP).length() < 1.0):
		return false
	if action == "diagonal_left":
		_mouse(MOUSE_BUTTON_LEFT)
		if not rig.has_melee("right") or rig.melee_variant("right") != "diagonal_right":
			return false
		# Earn the backhand by completing the first click; never seed the toggle.
		for tick in range(1,ceili(rig.melee_seconds("right")/STEP)+3):
			await _advance(rig,tick,false)
	if field_id == "roll-chop":
		var key := InputEventKey.new()
		key.keycode = KEY_SPACE
		key.shift_pressed = true
		key.pressed = true
		controller._command(key)
		for tick in range(1,5):
			await _advance(rig,tick,false)
		if not body.roll.active or rig._roll_progress <= 0.0:
			return false
	elif field_id == "dual-chop":
		_mouse(MOUSE_BUTTON_LEFT)
		for tick in range(1,13):
			await _advance(rig,tick,false)
		if not rig.has_melee("left") or rig.melee_variant("left") != "diagonal_left":
			return false
	elif field_id == "guard-release":
		if not body.combat.blocking:
			return false
		_mouse(MOUSE_BUTTON_RIGHT,false)
		if body.combat.blocking:
			return false
	if action != "overhead":
		controller.camera_rig.rotate_view(-1.25,0.0)
	_mouse(MOUSE_BUTTON_WHEEL_DOWN if action == "overhead" else MOUSE_BUTTON_LEFT)
	return rig.has_melee("right") and rig.melee_variant("right") == action \
		and (field_id != "roll-chop" or body.roll.active) \
		and (field_id != "dual-chop" or rig.has_melee("left"))

func _start(rig: Archer, action: String) -> Dictionary:
	if not field.is_empty():
		if not await _field_press(rig,action):
			return {}
		return {"duration":rig.melee_seconds("right"),"window":rig._melee_window("right"),"skill":false}
	if action in ["overhead","hewing_cut"]:
		if not rig.begin_melee("right",action):
			return {}
		return {"duration": rig.melee_seconds("right"),"window": rig._melee_window("right"),"skill": false}
	var def := Rules.by_id(action)
	if def.is_empty() or def.cues.is_empty():
		return {}
	rig.begin_ability(def,Vector3.FORWARD)
	# Measure the blade and helmet of the played performance, not its source.
	if not rig.is_ability() or rig.ability_id != action or rig.current_clip() != "performance/" + action:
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

# One independent minimum and witness per drawn piece. A right-hand minimum
# must never prune the left blade before its own worst frame is recorded.
class Blade:
	var hand: String
	var model: MeshInstance3D
	var faces := Faces.new()
	var tick := -1
	var start: Transform3D
	var box: AABB
	var travel := 0.0

func _model(rig: Archer, hand: String) -> MeshInstance3D:
	var anchor := rig.blood_weapon_anchor(hand)
	return anchor.get_node_or_null("Model") as MeshInstance3D if anchor != null else null

func _case(item: String, action: String, height: float, helmet: bool, moving: bool) -> Dictionary:
	cases += 1
	var nameplate := "%s/%s %.2fx %s %s" % [item,action,height,"plate" if helmet else "bare","jog" if moving else "stand"]
	var rig := await _fixture(item,height,helmet,moving)
	var part_name := HELM if helmet else BARE
	if not field.is_empty():
		nameplate = "%s %s%s/%s %.2fx %s" % [field_id,item,"+"+str(field.off) if field.has("off") else "",action,height,field.head]
		part_name = {"plate":HELM,"cloth":"Armor_Cloth_Head","naked":str(rig.appearance.face_name)+"_Skin"}[field.head]
	var head := Head.new()
	var piece := rig.find_child(part_name,true,false) as MeshInstance3D
	var clock := await _start(rig,action)
	if not head.bind(piece,rig.skeleton) or clock.is_empty():
		_fail(nameplate+": missing visible "+part_name+" or expected input/attack clock")
		_dispose(rig)
		return {}
	var blades: Array[Blade] = []
	for hand: String in (["right","left"] if field.has("off") else ["right"]):
		var blade := Blade.new()
		blade.hand = hand
		blade.model = _model(rig,hand)
		if not blade.faces.bind(blade.model) or (not blades.is_empty() and blades[0].model == blade.model):
			_fail(nameplate+": missing distinct visible weapon in "+hand)
			_dispose(rig)
			return {}
		blade.box = blade.model.mesh.get_aabb()
		blade.start = rig.global_transform.affine_inverse()*blade.model.global_transform
		blades.append(blade)
	var ticks := ceili((float(clock.duration)+TAIL)/STEP)
	for tick in ticks+1:
		if tick > 0:
			await _advance(rig,tick)
		if body != null and tick*STEP < float(clock.duration)-STEP and not rig.has_melee("right"):
			_fail(nameplate+": right-hand action ended early at tick "+str(tick))
			_dispose(rig)
			return {}
		# This is inside the diagnostic's tucked/overlapping interval, not just
		# the input frame when both clocks started. Don't pass a cancelled pose.
		if tick == 24 and ((field_id == "roll-chop" and (not body.roll.active or rig._roll_progress <= 0.0 or body.is_on_floor())) \
				or (field_id == "dual-chop" and not rig.has_melee("left"))):
			_fail(nameplate+": lost overlap at t=0.2s")
			_dispose(rig)
			return {}
		if not piece.is_visible_in_tree():
			_fail(nameplate+": measured head disappeared at tick "+str(tick))
			_dispose(rig)
			return {}
		head.update()
		for blade in blades:
			if not blade.model.is_visible_in_tree():
				_fail(nameplate+": "+blade.hand+" weapon disappeared at tick "+str(tick))
				_dispose(rig)
				return {}
			if tick*STEP < float(clock.duration):
				# Moving the whole body cannot pass the frozen-weapon check.
				var local := rig.global_transform.affine_inverse()*blade.model.global_transform
				for p: Vector3 in [blade.box.position,blade.box.get_center()]:
					blade.travel = maxf(blade.travel,(blade.start*p).distance_to(local*p))
			if blade.faces.sample(head):
				blade.tick = tick
			samples += 1
	var worst: Dictionary = {}
	for blade in blades:
		var faces := blade.faces
		var t := blade.tick*STEP
		var phase := _phase(t,clock)
		var report := "%s %s t=%.4f/%.3fs %s shape=%s min=%+.2fmm head_local_m=%s weapon_local=%s %s" % [
			nameplate,blade.hand,t,float(clock.duration),phase,head.label,1000.0*faces.minimum,
			faces.on_head,faces.on_weapon,faces.surface]
		if blade.tick < 0 or not is_finite(faces.minimum) or faces.minimum < Faces.PRECISION or rig.phase != "READY" or blade.travel < 0.05:
			_fail(report+" end=%s weapon_travel=%.3fm" % [rig.phase,blade.travel])
		else:
			print("OVERHEAD_CLEAR ",report)
		if blade.tick >= 0 and faces.minimum < float(worst.get("min_m",INF)):
			worst = {"tick":blade.tick,"hand":blade.hand,"head_local":faces.on_head,"weapon_local":faces.on_weapon,
				"min_m":faces.minimum,"phase":phase,"report":report}
	_dispose(rig)
	return worst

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
	var rig := await _fixture(item,Looks.HEIGHT_MAX,true,false)
	var model := _model(rig,worst.hand)
	var clock := await _start(rig,field.get("action","overhead"))
	if clock.is_empty() or model == null:
		_fail("Cannot replay "+str(worst.report))
		_dispose(rig)
		return
	var hit := int(worst.tick)
	var ticks := [maxi(0,hit-4),hit,mini(ceili((float(clock.duration)+TAIL)/STEP),hit+4)]
	for tick in int(ticks[-1])+1:
		if tick > 0:
			await _advance(rig,tick)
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
		for angle in (["context","crown","shoulder"] if body != null else ["context","crown"]):
			if angle == "shoulder":
				controller.camera_rig.camera.make_current()
			else:
				camera.make_current()
				var focus := centre if angle == "context" else centre.lerp(mark,0.30)
				var eye := Vector3(1.0,0.22,-0.40) if angle == "context" else Vector3(-0.35,0.32,-1.0)
				camera.size = 2.25 if angle == "context" else 0.88
				camera.look_at_from_position(focus+rig.global_basis*eye.normalized()*3.4,focus)
			await process_frame
			await RenderingServer.frame_post_draw
			var prefix := item+"_overhead" if field.is_empty() else item+"_"+field_id+"_"+str(worst.hand)
			var file := "%s_%s_%04d_%s.png" % [prefix,"closest" if tick == hit else "adjacent",tick,angle]
			var image := viewport.get_texture().get_image()
			if image == null or image.is_empty() or image.save_png(proof_dir.path_join(file)) != OK:
				_fail("Cannot write "+file)
			else:
				print("OVERHEAD_PROOF ",file," t=",tick*STEP)
	_dispose(rig)
