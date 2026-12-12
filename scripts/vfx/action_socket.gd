extends RefCounted
## A performed beat can arrive with a one-frame signed pose. Resolve the socket
## in THAT frame first; a following piece may then ride the actual visible rig.
const MISS := Transform3D(Basis.IDENTITY, Vector3.INF)
const Imprint = preload("res://scripts/vfx/weapon_impression.gd")

static func axis(forward: Vector3) -> Basis:
	if not forward.is_finite() or forward.is_zero_approx(): return Basis.IDENTITY
	var z := forward.normalized()
	return Basis.looking_at(z, Vector3.UP if absf(z.y) < 0.98 else Vector3.RIGHT)

static func live(sample: Node3D) -> Node3D:
	return sample.get_meta(&"sign_source_rig", sample) as Node3D

static func ground(world: Node3D, at: Vector3, heading: Vector3, reach := 0.54) -> Transform3D:
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP*0.27, at - Vector3.UP*reach, 1)
	var hit := world.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty(): return MISS
	var up: Vector3 = hit.normal
	if up.y < 0.48: return MISS
	var along := heading.slide(up).normalized()
	if along.is_zero_approx(): along = Vector3.FORWARD.slide(up).normalized()
	return Transform3D(Basis.looking_at(along,up), Vector3(hit.position)+up*0.022)

static func _joints(rig: Node3D, ctx: Dictionary) -> Dictionary:
	if not ctx.has(&"joints"):
		var joints: Dictionary = rig.get_meta(&"sign_joints", {})
		if joints.is_empty():
			var src := live(rig)
			if is_instance_valid(src) and src.has_method(&"get_joint_positions"):
				joints = src.call(&"get_joint_positions")
				if src != rig:
					var saved := rig.global_transform * src.global_transform.affine_inverse()
					for joint in joints: joints[joint] = saved * Vector3(joints[joint])
		ctx[&"joints"] = joints
	return ctx[&"joints"]

static func _board(rig: Node3D, facing: Basis) -> Transform3D:
	var board := rig.get_node_or_null(^"Shield") as Node3D
	if board != null and board.is_visible_in_tree():
		var face := board.get_node_or_null(^"Visual") as Node3D
		return (face if face != null else board).global_transform.orthonormalized()
	return Transform3D(facing, rig.global_position + facing * Vector3(-0.36,1.2,-0.40))

static func weapon(rig: Node3D, side: String, forward: Vector3) -> Transform3D:
	var facing := Imprint.facing(forward)
	var valid := rig.has_method(&"get_blade_tip") and (not rig.has_method(&"swing_weapon_class") or not str(rig.call(&"swing_weapon_class",side)).is_empty())
	var grip: Vector3 = rig.call(&"get_blade_base",side) if valid else rig.global_position + facing * Vector3(-0.26 if side == "left" else 0.26,1.15,-0.21)
	var tip: Vector3 = rig.call(&"get_blade_tip",side) if valid else grip - facing.z * 0.74
	# Basis.z encodes the true blade length for all three stations.
	var frame := axis(tip-grip)
	frame.z *= maxf(0.02,grip.distance_to(tip))
	return Transform3D(frame,grip)

static func socket(rig: Node3D, id: String, anchor: String, heading: Vector3, aim: Vector3, origin: Vector3, ctx: Dictionary) -> Transform3D:
	var facing := Imprint.facing(heading)
	var at := rig.global_position
	if anchor == "scissor":
		if rig.has_method(&"swing_weapon_class") and str(rig.call(&"swing_weapon_class","left")).is_empty(): return MISS
		var l := weapon(rig,"left",heading)
		var r := weapon(rig,"right",heading)
		return Transform3D(facing,0.5*(l.origin+r.origin)-0.33*(l.basis.z+r.basis.z))
	if anchor in ["blade","left_blade","tip","left_tip","edge","left_edge","stitch","crossing"]:
		if id in ["focus","dash"]:
			var bearer := live(rig)
			if is_instance_valid(bearer) and bearer.has_method(&"swing_weapon_class") and bearer.call(&"swing_weapon_class","right") not in ["sword","greatsword"]: return MISS
		var blade := weapon(rig,"left" if anchor.begins_with("left") else "right",heading)
		if id == "focus" and anchor == "blade": return blade
		var tip := blade.origin - blade.basis.z
		if anchor == "stitch" or anchor == "crossing":
			var src := live(rig)
			if not is_instance_valid(src) or not src.has_meta(&"stroke_station"): return MISS
			var first: Dictionary = src.get_meta(&"stroke_station")
			if first.id != id or rig.global_position.distance_to(first.feet) > 1.6: return MISS
			if anchor == "crossing": return first.edge
			var line: Vector3 = first.tip-tip
			if line.length_squared() < 0.0001 or line.length_squared() > 5.0: return MISS
			var basis := axis(line)
			basis.z *= line.length()
			return Transform3D(basis, tip)
		if anchor.ends_with("edge"): return Transform3D(facing,blade.origin.lerp(tip,0.56))
		return Transform3D(blade.basis.orthonormalized(),tip if anchor.ends_with("tip") else blade.origin)
	if anchor in ["shield","rim","rim_aim"]:
		var board := _board(rig,facing)
		var face := rig.get_node_or_null(^"Shield")
		var radius := float(face.call(&"radius")) if face != null and face.has_method(&"radius") else 0.38
		if anchor != "shield": board.origin += board.basis.y * 0.8 * radius
		board.origin -= board.basis.z * 0.045
		if anchor == "rim_aim": board.basis = facing
		return board
	if anchor in ["staff","nock","ray","missile"]:
		if origin.is_finite(): at = origin
		elif anchor == "nock" and rig.has_method(&"get_arrow_origin"): at = rig.call(&"get_arrow_origin")
		elif rig.has_method(&"cast_origin"): at = rig.call(&"cast_origin")
		else: at += facing * Vector3(0.25,1.38,-0.34)
		return Transform3D(axis(aim-at if aim.is_finite() and aim.distance_squared_to(at)>0.00001 else heading),at)
	if anchor == "body": return Transform3D(facing,at)
	if anchor == "hand" and id == "healing_potion":
		var bottle := rig.get_node_or_null(^"HealingPotion") as Node3D
		if bottle != null: return bottle.global_transform
	var joints := _joints(rig,ctx)
	var chest: Vector3 = (Vector3(joints.get("right_shoulder",at+Vector3.UP*1.43))+Vector3(joints.get("left_shoulder",at+Vector3.UP*1.43)))*0.5 - Vector3.UP*0.13
	match anchor:
		"head": at = joints.get("head",joints.get("anchor",chest+Vector3.UP*0.39))
		"chest": at = chest
		"hand", "left_hand":
			var side := "left" if anchor == "left_hand" else "right"
			at = joints.get(side+"_wrist",chest+facing*Vector3(0.24 if side == "right" else -0.24,-0.19,-0.24))
			if id == "bandage" and side == "left":
				var elbow: Vector3 = joints.get("left_elbow",at+facing.z*0.25)
				var along := elbow.direction_to(at)
				if not along.is_zero_approx():
					var radial := (-facing.x).slide(along).normalized()
					if radial.is_zero_approx(): radial = Vector3.UP.slide(along).normalized()
					var size := float(rig.call(&"body_scale")) if rig.has_method(&"body_scale") else 1.0
					at = elbow.lerp(at,0.48) + radial*size*0.006
					facing = Basis(radial,along,radial.cross(along)).scaled_local(Vector3.ONE*size)
		"boot", "support":
			# Radial counters spend their ring around the body, not a foot or
			# the board. Short support trace keeps the stamp off empty air.
			if id in ["glacier_crash", "cinder_guard"]:
				return ground(rig, rig.global_position + Vector3.UP * 0.05, heading)
			var step := str(ctx.get("foot","right"))
			at = joints.get(step+"_foot",at)
			if id == "shield_slam": at = _board(rig,facing).origin
			elif id in ["ground_breaker","fault_stamp","meridian_fall","greatsword_overhead"]:
				var fitted := weapon(rig,"right",heading)
				var tip := fitted.origin - fitted.basis.z
				at.x = tip.x
				at.z = tip.z
			var feet := rig.global_position.y
			if id == "shield_slam": at.y = feet + 0.05
			return ground(rig,at,heading)
	return Transform3D(facing, at)
