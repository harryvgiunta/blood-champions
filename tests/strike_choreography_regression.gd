extends SceneTree
## Consumer test: spend the equipped key, step the two real clocks, and read the
## final skeleton and held prop. No clip seeks, recipe reads, or simulated hits.
const Body = preload("res://scripts/warband/warband_body.gd")
const Archer = preload("res://scripts/archer.gd")
const Looks = preload("res://scripts/warband/warband_looks.gd")
const State = preload("res://scripts/player_state.gd")
const START := Vector3(7, 0, -4)
const DT := 0.01

var body: Body
var rig: Archer
var peer: Archer
var height: float
var soles: Array[BootTread] = []
var beats: Array[float] = []
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _start(id: String, item: String, choices: Dictionary, recruit: int, walking := false) -> bool:
	body = Body.new()
	body.appearance = Looks.profile_for(recruit)
	height = body.appearance.height
	body.authoritative = true
	root.add_child(body)
	body.configure(1, "Ranger", START)
	# Revive spawns 8 cm above the floor. This is a grounded pose fixture,
	# not a falling capsule: seat the body before either rig samples terrain.
	body.global_position = START
	body.set_physics_process(false)
	body.combat.grounded = true
	rig = body.rig
	peer = Archer.new()
	peer.appearance = body.appearance
	peer.transform = rig.global_transform
	root.add_child(peer)
	var kit := State.build_loadout(item, "", {"chest": 0, "legs": 0, "feet": 0}, {}, true)
	kit["starter_choices"] = choices
	for actor: Archer in [rig, peer]:
		actor.set_physics_process(false)
		actor.set_ground_sampler(func(_p: Vector3) -> float: return START.y)
		actor.apply_loadout(kit)
		actor.set_ability_loadout([id] if id == "dash" else [])
		actor.set_cover(false, Vector3.ZERO, 1.0 if walking else 0.0, false, Vector3.ZERO)
		actor.set_locomotion(Vector3.FORWARD * (1.7 if walking else 0.0), true, Vector3.FORWARD)
		actor.advance_animation(0.35)
	peer.apply_animation_state(rig.pack_animation_state(rig.get_animation_state()))
	for side in ["l", "r"]:
		soles.append(BootTread.new(rig, side))
	body.combat.aim_point = START + Vector3(0, 5, -14)
	rig.aim_at(body.combat.aim_point)
	beats.clear()
	body.ability.cue.connect(func(skill: String, cue: String, _index: int):
		if skill == id and cue in ["shot", "arc"]:
			beats.append(body.ability.elapsed))
	var stamina := body.stamina
	var result := body.try_ability(0)
	var ok: bool = result.ok and body.ability.active_id == id and body.stamina < stamina
	check(ok, "%s: equipped slot 0 must start and pay for the intended action (%s)" % [id, result])
	return ok

func _step() -> void:
	peer.advance_animation(DT) # Normal playout, including before the late first ability packet.
	rig.advance_animation(DT)
	body.ability.advance(DT)

func _end() -> void:
	soles.clear()
	peer.free()
	body.free()

func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)

func _hips(j: Dictionary) -> Vector3:
	return (j.left_hip + j.right_hip) * 0.5

# The hip line in skeleton space excludes *both* the capsule and visual-model
# heading. Rotating the model over a frozen pair of legs cannot earn a turn.
func _yaw(actor: Archer, j: Dictionary) -> float:
	var axis: Vector3 = actor.skeleton.global_basis.inverse() * (j.right_hip - j.left_hip)
	return atan2(axis.z, axis.x)

# Fixed material points on the actual leather outsole. Skin the bottom band
# of bind vertices, including mixed ball/foot weights. Keep its centroid for
# planar drift and its lowest point for contact (heel-to-toe roll is legal).
class BootTread:
	var points := PackedVector3Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var stride: int

	func _init(actor: Archer, side: String) -> void:
		var boot := actor.find_child("Male_Ranger_Feet_Boots", true, false) as MeshInstance3D
		var sk := actor.skeleton
		for surface in boot.mesh.get_surface_count():
			var arrays := boot.mesh.surface_get_arrays(surface)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var ids: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var w: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			stride = ids.size() / verts.size()
			var candidates := PackedInt32Array()
			var bottom := INF
			for v in verts.size():
				var k := v * stride
				var best := k
				for i in range(1, stride):
					if w[k + i] > w[best]: best = k + i
				if not String(boot.skin.get_bind_name(ids[best])).ends_with("_" + side): continue
				candidates.append(v)
				bottom = minf(bottom, verts[v].y)
			for v in candidates:
				if verts[v].y > bottom + 0.035: continue
				for i in stride:
					var k := v * stride + i
					bones.append(sk.find_bone(boot.skin.get_bind_name(ids[k])))
					points.append(boot.skin.get_bind_pose(ids[k]) * verts[v])
					weights.append(w[k])

	func measure(actor: Archer) -> Vector3:
		var sk := actor.skeleton
		var poses: Array[Transform3D] = []
		for i in sk.get_bone_count():
			poses.append(sk.global_transform * sk.get_bone_global_pose(i))
		var center := Vector3.ZERO
		var floor_y := INF
		for k in range(0, weights.size(), stride):
			var p := Vector3.ZERO
			for i in range(k, k + stride):
				if weights[i] > 0.0: p += (poses[bones[i]] * points[i]) * weights[i]
			center += p
			floor_y = minf(floor_y, p.y)
		center /= float(weights.size()) / stride
		center.y = floor_y
		return center

func _boot(actor: Archer, side: int) -> Vector3:
	return (soles[side].measure(actor) - START) / height

func _attachments(actor: Archer, label: String) -> void:
	var sk := actor.skeleton
	var worst := 0.0
	for side in ["l", "r"]:
		for digit in ["thumb", "index", "middle", "ring", "pinky"]:
			for joint in ["01", "02", "03", "04_leaf"]:
				var b := sk.find_bone("%s_%s_%s" % [digit, joint, side])
				if b < 0:
					check(false, "%s: missing %s %s %s" % [label, digit, joint, side])
					return
				var parent := sk.get_bone_parent(b)
				var length_now := sk.get_bone_global_pose(b).origin.distance_to(sk.get_bone_global_pose(parent).origin)
				worst = maxf(worst, absf(length_now - sk.get_bone_rest(b).origin.length()))
	check(worst < 0.005, "%s: posed fingers remain joined to the hand (worst length error %.3f m)" % [label, worst])
	var bow := actor.weapon == "bow"
	var prop: Node3D = actor.active_bow if bow else actor.active_sword
	var wrist: Vector3 = actor.get_joint_positions()["left_wrist" if bow else "right_wrist"]
	check(is_instance_valid(prop) and prop.is_visible_in_tree() and prop.global_position.distance_to(wrist) < 0.20 * height,
		"%s: the visible grip must ride the posed weapon wrist" % label)

func _snapshot(label: String) -> void:
	# The body packet supplies stance, motion and placement before its anim.
	peer.global_position = rig.global_position
	peer.receive_locomotion(rig._velocity, rig._grounded)
	peer.set_cover(false, Vector3.ZERO, rig._crouch_amount, false, Vector3.ZERO)
	peer.apply_animation_state(rig.pack_animation_state(rig.get_animation_state()))
	var a := rig.get_joint_positions()
	var b := peer.get_joint_positions()
	var error := _hips(a).distance_to(_hips(b)) / height
	var angle := absf(angle_difference(_yaw(rig, a), _yaw(peer, b)))
	check(error < 0.035 and angle < deg_to_rad(8), "%s: peer hip error %.3f m / %.1f deg" % [label, error, rad_to_deg(angle)])
	if rig.weapon != "bow":
		var shoe_error := maxf(_boot(rig, 0).distance_to(_boot(peer, 0)), _boot(rig, 1).distance_to(_boot(peer, 1)))
		var tip_error := rig.get_blade_tip().distance_to(peer.get_blade_tip()) / height
		check(shoe_error < 0.04 and tip_error < 0.10, "%s: peer boots/weapon error %.3f / %.3f m" % [label, shoe_error, tip_error])
	_attachments(peer, label)

func _amber() -> void:
	if not _start("amber_hew", "axe_makeshift", {"sword": "amber_hew"}, 15):
		return
	var facing := rig.global_basis.z
	var capsule := body.global_transform
	var prev := _yaw(rig, rig.get_joint_positions())
	var turn := 0.0
	var low := 0.0
	var high := 0.0
	var root_turn := 0.0
	var support_frames := [0, 0]
	var anchors := [Vector2.ZERO, Vector2.ZERO]
	var loaded: Array[int] = []
	var readbacks := 0
	for frame in int(ceil(body.ability.duration / DT)):
		_step()
		if not rig.is_ability(): break
		var yaw := _yaw(rig, rig.get_joint_positions())
		turn += angle_difference(prev, yaw)
		prev = yaw
		low = minf(low, turn)
		high = maxf(high, turn)
		root_turn = maxf(root_turn, facing.angle_to(rig.global_basis.z))
		check(body.global_transform.is_equal_approx(capsule), "Amber: the capsule stays put, frame %d" % frame)
		var shoes := [_boot(rig, 0), _boot(rig, 1)]
		for side in 2:
			var boot: Vector3 = shoes[side]
			var other: Vector3 = shoes[1 - side]
			if absf(boot.y) > 0.035 or other.y < boot.y + 0.03:
				support_frames[side] = 0
				continue
			if support_frames[side] == 0 or _flat(boot).distance_to(anchors[side]) > 0.035:
				anchors[side] = _flat(boot)
				support_frames[side] = 0
			support_frames[side] += 1
			if support_frames[side] == 4 and (loaded.is_empty() or loaded.back() != side):
				loaded.append(side)
		if not beats.is_empty() and readbacks < 2 and body.ability.elapsed >= beats[0] + 0.05 * readbacks:
			_snapshot("Amber impact + %.2f" % (readbacks * 0.05))
			_attachments(rig, "Amber impact")
			readbacks += 1
	check(high - low >= TAU - deg_to_rad(6) and absf(turn) > deg_to_rad(310) and root_turn < deg_to_rad(1),
		"Amber: one continuous pelvis revolution, not a turn and rewind or a rig spin (span/net/root %.1f/%.1f/%.1f deg)" % [rad_to_deg(high-low), rad_to_deg(turn), rad_to_deg(root_turn)])
	check(loaded.size() >= 2, "Amber: both boots take sustained support in turn; loaded sequence %s" % str(loaded))
	check(beats.size() == 1 and readbacks == 2, "Amber: late first packet on the paid arc and a second packet through the finish")

func _extension(j: Dictionary, side: String) -> float:
	var hip: Vector3 = j[side + "_hip"]
	var knee: Vector3 = j[side + "_knee"]
	var ankle: Vector3 = j[side + "_ankle"]
	return hip.distance_to(ankle) / (hip.distance_to(knee) + knee.distance_to(ankle))

func _meridian() -> void:
	if not _start("meridian_fall", "sword_great", {"two_hand": "meridian_fall"}, 189):
		return
	# Feed just the rig's air/landing inputs. air_jump_regression owns the
	# capsule trajectory. Distances here are measured ABOVE its foot plane.
	var tucked := 0
	var landing: Array[Vector3] = []
	var floor_error := 0.0
	var drift := 0.0
	var samples := 0
	for frame in 62:
		var time := (frame + 1) * DT
		var airborne := time > 0.14 and time < 0.46
		var velocity := Vector3.UP * (2.0 if time < 0.30 else -2.0) if airborne else Vector3.ZERO
		rig.set_locomotion(velocity, not airborne)
		peer.set_locomotion(velocity, not airborne)
		_step()
		var j := rig.get_joint_positions()
		var l := _boot(rig, 0)
		var r := _boot(rig, 1)
		if airborne and minf(l.y, r.y) > 0.065 and maxf(_extension(j, "left"), _extension(j, "right")) < 0.95:
			tucked += 1
		if beats.is_empty(): continue
		if landing.is_empty():
			_snapshot("Meridian landing arc")
			_attachments(rig, "Meridian landing arc")
			landing.assign([l, r])
		floor_error = maxf(floor_error, maxf(absf(l.y), absf(r.y)))
		drift = maxf(drift, maxf(_flat(l - landing[0]).length(), _flat(r - landing[1]).length()))
		samples += 1
	check(tucked >= 4, "Meridian: both boots clear the capsule plane on folded legs (%d air frames)" % tucked)
	check(beats.size() == 1 and samples >= 8 and floor_error < 0.04 and drift < 0.045,
		"Meridian: two grounded soles hold the landing through compression (%d frames, floor %.3f, drift %.3f m)" % [samples, floor_error, drift])

func _high_chop() -> void:
	if not _start("heavy_swing", "sword_great", {}, 189): return
	var loaded_edge := Vector3.ZERO
	var loaded_hips := 0.0
	var caught := false
	var tucked := 0
	for frame in 54:
		var t := (frame + 1) * DT
		var airborne := t >= 0.06 and t < 0.36
		var v := Vector3.UP * (3.0 if t < 0.21 else -3.0) if airborne else Vector3.ZERO
		rig.set_locomotion(v, not airborne)
		peer.set_locomotion(v, not airborne)
		_step()
		var j := rig.get_joint_positions()
		var edge := (rig.get_blade_tip() - rig.get_blade_base()).normalized()
		if airborne and minf(_boot(rig, 0).y, _boot(rig, 1).y) > 0.055:
			tucked += 1
		if frame == 21:
			loaded_edge = edge
			loaded_hips = _hips(j).y
			_snapshot("Heavy Swing: loaded above the floor")
		if frame == 47:
			caught = loaded_edge.angle_to(edge) > deg_to_rad(55) and loaded_hips - _hips(j).y > 0.045 * height
			_snapshot("Heavy Swing: weight caught below the loaded hips")
	check(tucked >= 3 and caught and beats.size() == 1,
		"Heavy Swing folds both legs, swings the blade and bends into a lower catch on one paid beat")

func _quick_cut() -> void:
	if not _start("quick_cut", "sword_short", {}, 189): return
	var windup: Array[Dictionary] = []
	for frame in 50:
		_step()
		var j := rig.get_joint_positions()
		if beats.is_empty():
			# Don't credit a transition out of the preceding equipment stance.
			if body.ability.elapsed >= 0.14:
				windup.append(j)
			continue
		# The SAME chamber must differ from contact in both orientation and
		# horizontal weight transfer. An idle bob or a waving arm won't do.
		var drive := false
		for chamber in windup:
			var twist := absf(angle_difference(_yaw(rig, chamber), _yaw(rig, j)))
			if twist > deg_to_rad(32) and _flat(_hips(chamber) - _hips(j)).length() > 0.075 * height:
				drive = true
		check(drive and minf(absf(_boot(rig, 0).y), absf(_boot(rig, 1).y)) < 0.035,
			"Quick Cut: grounded chamber-to-paid-cut hip drive (>32 deg and >7.5 cm)")
		_snapshot("Quick Cut paid arc")
		_attachments(rig, "Quick Cut paid arc")
		break
	check(beats.size() == 1, "Quick Cut: sampled the equipped starter's paid arc")

func _aim(actor: Archer, label: String) -> void:
	var sight: Vector3 = (body.combat.aim_point - actor.get_arrow_origin()).normalized()
	var dot := actor.active_bow.get_arrow_direction().dot(sight)
	check(dot > 0.985, "%s: visible bow on the live crosshair (dot %.3f)" % [label, dot])

func _heron(walking: bool) -> Vector3:
	if not _start("heron_flight", "bow_short", {"bow": "heron_flight"}, 15, walking): return Vector3.ZERO
	var contact: Array[Vector3] = []
	for frame in 24:
		if frame > 0:
			if walking:
				body.position += Vector3.FORWARD * 1.7 * DT
				peer.global_position = rig.global_position
			if frame == 13:
				body.combat.aim_point = body.position + Vector3(0, -3, -14)
				rig.aim_at(body.combat.aim_point)
			_step()
		if beats.size() <= contact.size(): continue
		var label := "Heron shot %d (moving crouch %s)" % [beats.size(), walking]
		# Skeleton frame removes actor travel, crosshair yaw and bow stance yaw.
		contact.append(rig.skeleton.to_local(_hips(rig.get_joint_positions())))
		_aim(rig, label)
		_attachments(rig, label)
		if contact.size() >= 2:
			_snapshot(label)
			_aim(peer, label + " peer")
	check(contact.size() == 3, "Heron: sampled all three paid looses")
	if contact.size() != 3: return Vector3.ZERO
	var shift := contact[2] - contact[1]
	check(_flat(shift).length() > 0.045 and _flat(contact[1] - contact[0]).dot(_flat(shift)) < 0.0,
		"Heron: hips counter-shift between looses, even as the bow tracks a new elevation (%.3f m)" % _flat(shift).length())
	return Vector3(shift.x, contact[2].y, shift.z)

func _dash_floor(at: Vector3) -> float:
	return START.y + (at.z-START.z)*0.16

func _dash_brake(item: String, recruit: int) -> void:
	if not _start("dash", item, {}, recruit): return
	var heading := -rig.global_basis.z
	for actor: Archer in [rig, peer]: actor.set_ground_sampler(_dash_floor)
	var low := INF
	var high := -INF
	var trailing := INF
	for frame in 95:
		var speed := lerpf(11.0,2.0,smoothstep(0.72,0.95,frame*DT))
		body.global_position += heading*speed*DT
		body.position.y = _dash_floor(body.global_position)
		rig.set_locomotion(heading*speed,true)
		_step()
		if frame < 75: continue
		peer.global_position = rig.global_position
		peer.receive_locomotion(heading*speed,true)
		peer.apply_animation_state(rig.pack_animation_state(rig.get_animation_state()))
		for actor: Archer in [rig,peer]:
			check(actor.current_clip() == "performance/dash" and is_equal_approx(actor._player.current_animation_position,(frame+1)*DT),
				item+": brake stays on the paid performance clock")
			var tip := actor.get_blade_tip("right")
			var gap := tip.y-_dash_floor(tip)
			low = minf(low,gap)
			high = maxf(high,gap)
			trailing = minf(trailing,(actor.active_sword.global_position-tip).dot(heading))
	check(low >= 0.04 and high <= 0.12 and trailing > 0.25*height,
		"%s: measured tip trails the hilt %.3f m and skims the slope at %.3f..%.3f m" % [item,trailing,low,high])
	print("DASH_BRAKE ",item," gap=",low,"..",high," trail=",trailing)

func run() -> void:
	for item in ["sword_short","sword_arming","sword_great"]:
		_dash_brake(item,15 if item == "sword_great" else 189)
		_end()
	_amber()
	_end()
	_meridian()
	_end()
	_high_chop()
	_end()
	_quick_cut()
	_end()
	var standing := _heron(false)
	_end()
	var crouching := _heron(true)
	_end()
	check(standing.y - crouching.y > 0.15 and _flat(standing - crouching).length() < 0.04,
		"Moving crouch lowers the hips without replacing Heron's keyed recoil (drop %.3f, recoil difference %.3f m)" % [standing.y - crouching.y, _flat(standing - crouching).length()])
	print("STRIKE_CHOREOGRAPHY_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
