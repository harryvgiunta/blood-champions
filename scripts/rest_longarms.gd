extends RefCounted
## Post-fit standing carry. Move one rigid bar, then solve the two arms to
## stations on it. Never fade two wrists independently onto a moving prop.

const Staff = preload("res://scripts/staff.gd")
const Grip = preload("res://scripts/melee_hand_contact.gd")

static func apply(r: Node3D, weight: float) -> void:
	if weight <= 0.0:
		return
	var staff: bool = r._staff_shown()
	if not staff and not r.swings_two_handed():
		return
	var right: Transform3D = r._bone_world(r._arms[1][2])
	var left: Transform3D = r._bone_world(r._arms[0][2])
	var rs: Vector3 = r._bone_world(r._arms[1][0]).origin
	var ls: Vector3 = r._bone_world(r._arms[0][0]).origin
	var re: Vector3 = r._bone_world(r._arms[1][1]).origin
	var le: Vector3 = r._bone_world(r._arms[0][1]).origin
	var scale_m := right.basis.z.length()
	var across := (rs-ls).slide(Vector3.UP).normalized()
	var forward := Vector3.UP.cross(across)
	var shoulders := (rs+ls)*0.5
	var grip: Transform3D = r._sword_grip
	var support: Transform3D = r._sword_grip_left
	var base := right*grip
	var base_axis := -base.basis.z.normalized()
	# Use the fitted station as the origin of the exchange (not the
	# animation's wrist joint). Positive span is towards the point.
	var span: float = r.STAFF_SUPPORT_SPAN if staff else -r._rear_grip_depth()
	var base_span := ((left*support.origin)-base.origin).dot(base_axis)/scale_m
	var axis: Vector3
	var midpoint: Vector3
	if staff:
		# Low driving palm, higher guide. The heel passes *outside* the knee
		# and the crown leans slightly in, in front of the off shoulder.
		axis = Vector3.UP-across*0.56+forward*0.13
		midpoint = across*0.10+forward*0.34-Vector3.UP*0.45
		# Staff spells use loose-tool sockets. Just for the weighted rest
		# carry, seat the 24..30 mm shaft outside the palm and close the pads
		# around it. _select_hand_contacts restores both sockets next solve.
		grip.origin = grip.origin.lerp(Grip.socket_center(1,Grip.STEEL),weight)
		support.origin = support.origin.lerp(Grip.socket_center(0,Grip.STEEL),weight)
		r._sword_grip = grip
		r._sword_grip_left = support
	elif r.sword_index == 6:
		# A tall spear carried by its wrapped butt, not a staff gripped in
		# the middle. Right palm ABOVE left, point outside the weapon shoulder.
		axis = Vector3.UP+across*0.37+forward*0.20
		midpoint = across*0.12+forward*0.30-Vector3.UP*0.46
	else:
		# Let the weight hang from low hands. The steel slopes down past the
		# outside of the foot; the shorter, heavy root can hang a little lower.
		axis = across*0.70+forward*0.51-Vector3.UP*(0.79 if r.sword_index == 4 else 0.58)
		midpoint = across*0.11+forward*0.33-Vector3.UP*0.51
	axis = base_axis.slerp(axis.normalized(),weight).normalized()
	span = lerpf(base_span,span,weight)*scale_m
	var centre := (base.origin+base_axis*(0.5*base_span*scale_m)).lerp(shoulders+midpoint*scale_m,weight)
	var station := centre-axis*(0.5*span)

	# -Z points to the head. The staff mesh origin is NOT its grip or its
	# heel: READY translates the mesh by +Z*(length/2+.25), and its heel
	# is at mesh Z=-.09. Pay for that same fixed offset with the arms, not
	# by lowering the wrist until the grounded socket slides along the wood.
	var heel: float
	var nose: float
	if staff:
		var middle := float(r.STAFF_DATA[r.staff_index].length)*0.5+0.25
		heel = middle+Staff.SHAFT_START
		nose = -float(r.active_staff.contact_tip_z)-middle
	else:
		heel = r._rear_grip_depth()+0.10
		nose = -float(r.active_sword.contact_tip_z)
	# Mid-exchange the heel can sweep back even though both endpoints of
	# the crossfade are clear. Only move the whole grasp, never one palm.
	var limits := Vector2(-heel,nose)*scale_m
	var engage := smoothstep(0.0,0.18,weight)
	station = _clear(station,axis,limits,r.head_hitbox_center(),0.28*scale_m,forward,engage)
	var hips: Vector3 = (r._bone_world(r._legs[0][0]).origin+r._bone_world(r._legs[1][0]).origin)*0.5
	station = _clear(station,axis,limits,hips.lerp(shoulders,0.44),0.26*scale_m,forward,engage)
	var floor_y := r.global_position.y+0.08+0.04*scale_m-minf(limits.x*axis.y,limits.y*axis.y)
	station.y += maxf(0.0,floor_y-station.y)*engage

	var rp := (re-rs).normalized().lerp((across*0.42-forward*0.24-Vector3.UP).normalized(),weight)
	var lp := (le-ls).normalized().lerp((-across*0.50-forward*0.20-Vector3.UP).normalized(),weight)
	var other := station+axis*span
	# A round grip fixes direction, not bank. Use the existing coupled
	# shaft fit, which rolls each hand towards its OWN forearm approach.
	var rb: Basis = r._staff_sweep_grasp(right,grip,rs,re,station,axis,rp,weight,1)
	var lb: Basis = r._staff_sweep_grasp(left,support,ls,le,other,axis,lp,weight,0)
	var wrist := station-rb*(grip.origin*right.basis.get_scale())
	var shift := other-lb*(support.origin*left.basis.get_scale())-wrist
	var bend := lerpf(1.0,0.93,weight)
	var rr := (rs.distance_to(re)+re.distance_to(right.origin))*bend-0.001
	var lr := (ls.distance_to(le)+le.distance_to(left.origin))*bend-0.001
	wrist = r._two_hand_wrist_target(wrist,rs,rr,ls-shift,lr,forward)
	r._solve_limb(r._arms[1],wrist,rb,rp)
	r._solve_limb(r._arms[0],wrist+shift,lb,lp)
	if staff:
		r._digit_contact.wrap(1,Grip.STEEL,weight)
		r._digit_contact.wrap(0,Grip.STEEL,weight)

static func _clear(station: Vector3, axis: Vector3, limits: Vector2, body: Vector3,
		radius: float, forward: Vector3, weight: float) -> Vector3:
	var closest := station+axis*clampf((body-station).dot(axis),limits.x,limits.y)
	var away := closest-body
	var distance := away.length()
	if distance >= radius:
		return station
	if distance < 0.001:
		away = forward
	return station+away.normalized()*((radius-distance)*weight)
