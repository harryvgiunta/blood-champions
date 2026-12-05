extends RefCounted
## Placement of a performed weapon cue. A network SignPose answers the same
## socket queries as the fitted rig; keep the resulting world frame, not the rig.

static func facing(forward: Vector3) -> Basis:
	var flat := Vector3(forward.x, 0.0, forward.z)
	return Basis.looking_at(flat.normalized(), Vector3.UP) if flat.length_squared() > 0.000001 else Basis.IDENTITY

static func blade_frame(rig: Node3D, forward: Vector3) -> Transform3D:
	var frame := facing(forward)
	var grip := rig.global_position + frame * Vector3(0.25, 1.10, -0.16)
	if rig.has_method(&"get_blade_base"):
		grip = rig.call(&"get_blade_base", "right")
	return Transform3D(frame, grip)

static func blade_tip(rig: Node3D, forward: Vector3) -> Vector3:
	if rig.has_method(&"get_blade_tip"):
		return rig.call(&"get_blade_tip", "right")
	return blade_frame(rig, forward) * Vector3.FORWARD

static func floor_frame(rig: Node3D, forward: Vector3) -> Transform3D:
	var up := Vector3.UP
	if rig.has_meta(&"sign_floor_up"):
		up = rig.get_meta(&"sign_floor_up")
	else:
		var body := rig.get_parent() as CharacterBody3D
		if is_instance_valid(body) and body.is_on_floor():
			up = body.get_floor_normal()
	if not up.is_finite() or up.y < 0.48: up = Vector3.UP
	# Shear the drawing onto the supporting plane without shortening its XZ
	# coverage. Combat measures radius and sector in the horizontal plane.
	var frame := facing(forward)
	frame.x.y = -up.dot(frame.x) / up.y
	frame.z.y = -up.dot(frame.z) / up.y
	frame.y = up.normalized()
	return Transform3D(frame, rig.global_position)
