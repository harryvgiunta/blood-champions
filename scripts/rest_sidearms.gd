extends RefCounted
## Rest only: the caller samples Idle_Loop and supplies its eased weight. Each
## occupied arm rides the breathing shoulders; a free arm stays in the clip.
## No mesh queries: contact_tip_z is measured once when a blade is built.

const Grip = preload("res://scripts/melee_hand_contact.gd")

static func _one_hander(r: Node3D) -> bool:
	return (r.weapon == "dagger" or r.weapon == "sword" or r.weapon == "dual") \
		and not r._staff_shown() and not r.swings_two_handed()

static func _frame(r: Node3D) -> Transform3D:
	var left: Vector3 = r._bone_world(r._arms[0][0]).origin
	var right: Vector3 = r._bone_world(r._arms[1][0]).origin
	var side := (right-left).slide(Vector3.UP).normalized()
	return Transform3D(Basis(side,Vector3.UP,side.cross(Vector3.UP)),(left+right)*0.5)

## Immediately BEFORE _update_shield_pose. Lower its source wrist, then let
## _fit_shield_hand seat it on the real variant's bar and place the blocker.
## Never write the shield arm again at the final weapon-socket stage.
static func apply_off(r: Node3D, weight: float) -> void:
	if weight <= 0.0 or r.phase != "READY" or r._blocking:
		return
	if r.weapon == "none" and r.held_off_id == "torch_hand":
		_torch(r,_frame(r),weight) # external torch still follows offhand_anchor
	elif r.shield_equipped and r.active_shield != null and r.can_equip_shield():
		var frame := _frame(r)
		var hand: Transform3D = r._bone_world(r._arms[0][2])
		var m := hand.basis.y.length()
		var wrist := frame * (Vector3(-0.34,-0.46,-0.09)*m)
		r._solve_limb(r._arms[0],wrist,hand.basis,frame.basis.z-frame.basis.x*0.30,weight)
		# _select_hand_contacts restores the loose tool socket each pose. As
		# the fingers close, the bar moves from that anchor into their crease.
		r._sword_grip_left.origin = r._tool_grip_left.lerp(Grip.socket_center(0,Grip.SLIM),weight)
		r._digit_contact.wrap(0,Grip.SLIM,weight)

## After the normal wrist/swap layers, BEFORE _update_hand_contacts and
## _wrap_melee_fingers. Those same measured grips seat the visible blades.
static func apply(r: Node3D, weight: float) -> void:
	if weight <= 0.0 or r.phase != "READY" or r._blocking or not _one_hander(r):
		return
	var main: Node3D = r.active_dagger if r.main_hand_kind == "dagger" else r.active_sword
	var frame := _frame(r)
	if main != null:
		_blade(r,frame,1,r._sword_grip,main,weight)
	if r.weapon == "dual" and r.off_weapon_active and r.active_off_weapon != null:
		_blade(r,frame,0,r._sword_grip_left,r.active_off_weapon,weight)
	elif r.shield_equipped:
		return
	elif r.focus_active and r.active_focus != null and r._focus_supported():
		_focus(r,frame,weight)
	elif r.held_off_id == "torch_hand":
		_torch(r,frame,weight)

static func _blade(r: Node3D, frame: Transform3D, arm: int, grip: Transform3D, piece: Node3D, weight: float) -> void:
	var side := 1.0 if arm == 1 else -1.0
	var out := frame.basis.x*side
	var along := (-frame.basis.z + out*0.22).normalized()
	# A short shiv can hang more steeply than the 1.14 m of arming steel.
	# Cap vertical travel of the entire blade, not just its nominal profile.
	var drop := clampf(0.47/maxf(0.01,-float(piece.contact_tip_z)),0.38,0.62)
	var axis := along*sqrt(1.0-drop*drop) - Vector3.UP*drop
	# The crossguard is socket X. Stand it in the blade's pitch plane (not
	# across the thigh), with the rising quillon in FRONT of the bracer.
	# Mirroring both X and the bind keeps both wrists knuckles-down.
	var guard := Vector3.UP.slide(axis).normalized()*side
	var socket := Basis(guard,(-axis).cross(guard),-axis)
	var hand: Transform3D = r._bone_world(r._arms[arm][2])
	var m := hand.basis.y.length()
	var hilt := frame*(Vector3(side*0.38,-0.59,-0.10)*m)
	var palm := socket*grip.basis.inverse()
	var wrist := hilt-palm*(grip.origin*m)
	r._solve_limb(r._arms[arm],wrist,palm,frame.basis.z+out*0.32,weight)

static func _focus(r: Node3D, frame: Transform3D, weight: float) -> void:
	var skull: bool = r.focus_kind != "tome"
	var hand: Transform3D = r._bone_world(r._arms[0][2])
	var m := hand.basis.y.length()
	var socket: Basis
	var wrist: Vector3
	var seat: Vector3 # actual point on the prop that lies against the palm
	if skull:
		# Cradle the bone palm-up at belt height, its face turned away from
		# the belly. The sphere is centred 19 cm in front of the prop origin.
		socket = frame.basis*Basis.looking_at(Vector3(-0.80,-0.06,-0.60).normalized(),Vector3.UP)
		wrist = Vector3(-0.35,-0.40,-0.16)
		seat = Vector3(0.02,-0.062,-0.18)
	else:
		# Pinch the closed book at its side edge, cover out, not at the
		# empty space 8.5 cm behind the boards in the original weapon mount.
		socket = frame.basis*Basis.looking_at(Vector3(-0.12,-0.43,0.89).normalized(),Vector3.LEFT)
		wrist = Vector3(-0.36,-0.49,-0.10)
		seat = Vector3(0.05,-0.009,-0.15)
	var grip: Transform3D = r._sword_grip_left
	var palm := socket*grip.basis.inverse()
	r._solve_limb(r._arms[0],frame*(wrist*m),palm,frame.basis.z-frame.basis.x*0.30,weight)
	# The final focus writer consumes hand * grip. Bind its actual underside
	# to the palm surface. Start from the loose-tool mount, NOT last frame's
	# derived origin; an action/kit change restores that mount in the rig.
	var pad := Vector3(0.029,0.089,0.008)
	r._sword_grip_left.origin = r._tool_grip_left.lerp(pad-grip.basis*seat,weight)
	r._digit_contact.wrap(0,Grip.BRANCH,weight*(0.32 if skull else 0.50))

static func _torch(r: Node3D, frame: Transform3D, weight: float) -> void:
	# The torch, unlike a blade, owns its upright cant. Bring the fist to
	# ITS shaft rather than tilting the flame with a wrist rotation.
	var axis: Vector3 = r.offhand_anchor().basis.y
	var hand: Transform3D = r._bone_world(r._arms[0][2])
	var m := hand.basis.y.length()
	var palm: Basis = r._bar_hand_basis(axis,0,-frame.basis.z,-frame.basis.x)
	var wrist := frame*(Vector3(-0.36,-0.45,-0.17)*m)
	r._solve_limb(r._arms[0],wrist,palm,frame.basis.z-frame.basis.x*0.30,weight)
	r._sword_grip_left.origin = r._tool_grip_left.lerp(Grip.socket_center(0,Grip.HIDE),weight)
	r._digit_contact.wrap(0,Grip.HIDE,weight)
