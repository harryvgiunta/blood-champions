extends RefCounted
## The Roll clip owns the trunk and feet. Only the occupied arm chains follow
## this frame, after body sampling but before fingers, sockets and sweep reads.

const Staff = preload("res://scripts/staff.gd")
const ENTRY_END := 0.18 # fraction of the flip; a late replica starts seated
const EXIT_TIME := 0.18 # seconds, independent of the strike clock
var _previous: Array[Transform3D] = [Transform3D.IDENTITY, Transform3D.IDENTITY]
var _bend: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _entry := 0.0
var _exit := 0.0
var _progress := -1.0
var _main: Node3D
var _off: Node3D
var _staff := false
var _coupled := false

static func _frame(r: Node3D, ls: Vector3, rs: Vector3) -> Transform3D:
	var side := (rs-ls).normalized()
	var chest: Transform3D = r._bone_world(r._bones.spine_03)
	var back := side.cross(chest.basis.y).normalized()
	return Transform3D(Basis(side,back.cross(side),back),(rs+ls)*0.5)

func acquire(r: Node3D) -> void:
	_main = _main_piece(r)
	_off = r.active_off_weapon if r.weapon == "dual" else null
	_staff = r._staff_shown()
	_coupled = _staff or r.swings_two_handed()
	var ls: Vector3 = r._bone_world(r._arms[0][0]).origin
	var rs: Vector3 = r._bone_world(r._arms[1][0]).origin
	var into := _frame(r,ls,rs).inverse()
	for arm in 2:
		var grip: Transform3D = r._sword_grip if arm == 1 else r._sword_grip_left
		_previous[arm] = into * r._bone_world(r._arms[arm][2]) * grip
		var elbow: Vector3 = r._bone_world(r._arms[arm][1]).origin
		_bend[arm] = into.basis*((rs if arm == 1 else ls).direction_to(elbow))

func matches(r: Node3D) -> bool:
	return _main == _main_piece(r) and _off == (r.active_off_weapon if r.weapon == "dual" else null) \
		and _staff == r._staff_shown() and _coupled == (_staff or r.swings_two_handed())

static func _main_piece(r: Node3D) -> Node3D:
	if r._staff_shown():
		return r.active_staff
	return r.active_dagger if r.main_hand_kind == "dagger" else r.active_sword

## Advance a finite crossfade from the *last seated socket*. Interpolating
## each time from a fixed source can exchange quaternion hemispheres beneath
## a wrist when the destination is a fast-moving overhead. Zero dt spends none.
func _step(r: Node3D, delta: float) -> float:
	var progress: float = r._roll_progress
	var last: float
	var next: float
	if progress >= 0.0:
		if progress < _progress or _exit > 0.0:
			_entry = 0.0
		_exit = 0.0
		last = _entry
		_entry = smoothstep(0.0,ENTRY_END,progress)
		next = _entry
	else:
		last = smoothstep(0.0,EXIT_TIME,_exit)
		_exit = minf(EXIT_TIME,_exit+delta)
		next = smoothstep(0.0,EXIT_TIME,_exit)
	_progress = progress
	return 1.0 if next >= 1.0 else clampf((next-last)/(1.0-last),0.0,1.0)

func tuck_weight() -> float:
	return _entry*(1.0-smoothstep(0.0,EXIT_TIME,_exit))

func _station(r: Node3D, arm: int, frame: Transform3D, scale_m: float) -> Transform3D:
	var hand := "right" if arm == 1 else "left"
	var load := 0.0
	var drive := 0.0
	if r.has_melee(hand):
		var window: Vector2 = r._melee_window(hand)
		var t: float = r._right_melee_time if arm == 1 else r._left_melee_time
		var paid := 1.0-smoothstep(window.y,r.melee_seconds(hand),t)
		load = smoothstep(0.0,window.x,t)*paid
		drive = smoothstep(window.x,window.y,t)*paid
	# The whole length, including a staff's heel, runs parallel to the side
	# plane. A cut chambers and falls IN that plane, including a late press.
	var pitch := 0.28 + 1.12*load - 2.14*drive
	var shaft := -frame.basis.z*cos(pitch)+frame.basis.y*sin(pitch)
	var socket := Basis(frame.basis.x,(-shaft).cross(frame.basis.x),-shaft)
	var side := 1.0 if arm == 1 else -1.0
	var offset := Vector3(side*(0.32 if _coupled else 0.36), -0.19+0.23*load-0.30*drive,-0.20-0.10*drive)
	var station := frame*(offset*scale_m)
	if _coupled:
		# Put the pair's midpoint here: don't ask the far shoulder to
		# reach an additional full support span beyond an outboard hand.
		var span: float = r.STAFF_SUPPORT_SPAN if _staff else -r._rear_grip_depth()
		station -= shaft*(0.5*span*scale_m)
	return Transform3D(socket,station)

## During the exchanges a straight chord between two clear grips can still
## take the tip (or the heel) across the helmet. Slide the grip and its mate
## together, using the nearest occupied station, not a per-frame mesh query.
func _clear_line(station: Vector3, axis: Vector3, crown: Vector3, out: Vector3,
		front: Vector3, limits: Vector2, radius: float, weight: float) -> Vector3:
	var along := clampf((crown-station).dot(axis),limits.x,limits.y)
	var normal := station+axis*along-crown
	var gap := normal.length()
	if gap >= radius:
		return station
	if gap < 0.001:
		normal = out.slide(axis) if absf(out.dot(axis)) < 0.9 else front.slide(axis)
	return station+normal.normalized()*((radius-gap)*weight)

func apply(r: Node3D, delta: float) -> bool:
	var weight := _step(r,delta)
	if _exit >= EXIT_TIME:
		return false # the normal, fully fitted wrists are already on the rig
	var ls: Vector3 = r._bone_world(r._arms[0][0]).origin
	var rs: Vector3 = r._bone_world(r._arms[1][0]).origin
	var frame := _frame(r,ls,rs)
	var crown: Vector3 = r.head_hitbox_center()
	_solve(r,1,rs,ls,frame,crown,weight)
	if not _coupled and r.weapon == "dual":
		_solve(r,0,ls,rs,frame,crown,weight)
	return true

func _solve(r: Node3D, arm: int, shoulder: Vector3, mate: Vector3, frame: Transform3D,
		crown: Vector3, weight: float) -> void:
	var chain: PackedInt32Array = r._arms[arm]
	var hand: Transform3D = r._bone_world(chain[2])
	var elbow: Vector3 = r._bone_world(chain[1]).origin
	var scale_m := hand.basis.z.length()
	var grip: Transform3D = r._sword_grip if arm == 1 else r._sword_grip_left
	var live := hand*grip
	var out := frame.basis.x*(1.0 if arm == 1 else -1.0)
	var rolling := _progress >= 0.0
	var goal := _station(r,arm,frame,scale_m) if rolling else live.orthonormalized()
	var prior := frame*_previous[arm]
	var socket := prior.orthonormalized().interpolate_with(goal,weight)
	var axis := -socket.basis.z
	var pole := out-frame.basis.y*0.72 if rolling else elbow-shoulder
	pole = (frame.basis*_bend[arm]).lerp(pole.normalized(),weight)
	var hand_key := "right" if arm == 1 else "left"
	var limits := Vector2(-0.31,float(r.profile_for_hand(hand_key).length)+0.18)
	if _staff:
		var heel: float = r._staff_mesh_offset(socket.scaled_local(Vector3.ONE*scale_m)) + Staff.SHAFT_START
		limits = Vector2(-heel,-heel-r.active_staff.contact_tip_z+Staff.SHAFT_START)
	var protection := 1.0 if rolling else 1.0-smoothstep(r.BLEND_SECONDS,EXIT_TIME,_exit)
	socket.origin = _clear_line(socket.origin,axis,crown,out,-frame.basis.z,limits*scale_m,0.27*scale_m,protection)
	var orient := socket.basis*grip.basis.inverse()
	var wrist := socket.origin-orient*(grip.origin*scale_m)
	var reach := shoulder.distance_to(elbow)+elbow.distance_to(hand.origin)
	# Keep a little bend in the tucked arms. Return the entire reachable
	# ball to the normal pose so a straight authored finish isn't shortened.
	var reach_share := 1.0-0.035*tuck_weight()
	if _coupled:
		var left: Transform3D = r._bone_world(r._arms[0][2])
		var le: Vector3 = r._bone_world(r._arms[0][1]).origin
		var lg: Transform3D = r._sword_grip_left
		var l_live := left*lg
		var old_left := frame*_previous[0]
		# Transport the support's bank WITH the driving socket, then turn
		# around that one shaft; never independently slerp two grip axes.
		var transported := socket.basis*prior.basis.orthonormalized().transposed()*old_left.basis.orthonormalized()
		var goal_left := goal.basis if rolling else l_live.basis.orthonormalized()
		var left_bank := socket.basis*goal.basis.transposed()*goal_left
		var x := Basis(r._arc(transported.z,-axis))*transported.x
		var wanted := Basis(r._arc(left_bank.z,-axis))*left_bank.x
		x = x.rotated(axis,x.signed_angle_to(wanted,axis)*weight)
		var support := Basis(x,(-axis).cross(x),-axis)*lg.basis.inverse()
		var span: float = r.STAFF_SUPPORT_SPAN if _staff else -r._rear_grip_depth()
		if not rolling:
			span = (l_live.origin-live.origin).dot(-live.basis.z.normalized())/scale_m
		var old_span := (old_left.origin-prior.origin).dot(-prior.basis.z.normalized())/scale_m
		if rolling:
			old_span = clampf(old_span,0.14,r.STAFF_GUARD_SUPPORT) if _staff else clampf(old_span,span,-0.08)
		var offset := socket.origin+axis*(lerpf(old_span,span,weight)*scale_m)-support*(lg.origin*scale_m)-wrist
		var lr := mate.distance_to(le)+le.distance_to(left.origin)
		wrist = r._two_hand_wrist_target(wrist,shoulder,reach*reach_share-0.001,mate-offset,lr*reach_share-0.001,-frame.basis.z)
		var lp := -frame.basis.x-frame.basis.y*0.72 if rolling else le-mate
		lp = (frame.basis*_bend[0]).lerp(lp.normalized(),weight)
		r._solve_limb(r._arms[0],wrist+offset,support,lp)
		_remember(r,0,mate,lg,frame)
	else:
		wrist = shoulder+(wrist-shoulder).limit_length(reach*reach_share-0.001)
	r._solve_limb(chain,wrist,orient,pole)
	_remember(r,arm,shoulder,grip,frame)

func _remember(r: Node3D, arm: int, shoulder: Vector3, grip: Transform3D, frame: Transform3D) -> void:
	var into := frame.inverse()
	_previous[arm] = into*r._bone_world(r._arms[arm][2])*grip
	_bend[arm] = into.basis*(r._bone_world(r._arms[arm][1]).origin-shoulder).normalized()
