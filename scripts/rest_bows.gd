extends RefCounted
## Carry endpoints for Archer's existing ranged solve. `weight` is the eased
## rest contribution to the *starting* pose, never a modifier of shot tension.

const Bow = preload("res://scripts/bow.gd")
const BOW_PITCH := -1.14
const STOCK_HAND_CENTER := (Bow.CB_FOREND + Bow.CB_TRIGGER) * 0.5

## Before carry_grip/carry_contact are sampled, on string bows only. Keep
## Idle_Loop's spare arm and fingers: the hand isn't holding the cord. The
## READY shaft stays displayed on its existing nock at brace, pointing down
## beside the leg; neither it nor a Magical Nock is a projectile here.
static func bow(r: Node3D, weight: float) -> void:
	if weight <= 0.0:
		return
	var shoulder: Vector3 = r._bone_world(r._arms[0][0]).origin
	var side: Vector3 = r._bone_world(r._arms[1][0]).origin - shoulder
	side.y = 0.0
	side = side.normalized()
	var front := Vector3.UP.cross(side)
	# Keep the full plane outside the thigh, not just the middle of the grip.
	# Tilting in that plane clears both the longbow's lower limb and the
	# display shaft. Wrist, wood and string all share the measured grip frame.
	var weapon_basis := Basis(side, Vector3.UP, -front) * Basis(Vector3.RIGHT, BOW_PITCH)
	var wrist_basis: Basis = weapon_basis * r._bow_grip_basis.transposed()
	var scale_xyz: Vector3 = r._bone_world(r._arms[0][2]).basis.get_scale()
	var grip := shoulder + (-side * 0.145 + front * 0.150 - Vector3.UP * 0.470) * scale_xyz.y
	var wrist: Vector3 = grip - wrist_basis * (scale_xyz * r._palm_left)
	r._solve_limb(r._arms[0], wrist, wrist_basis, -side * 0.55 - front * 0.85, weight)

## Supply one (rotation, butt position) pair BEFORE the existing raise and
## kick. The decorated fore-end and trigger keep their actual separation on
## the one stock; neither wrist gets an independently interpolated target.
static func crossbow(weight: float, low: Basis, pocket: Vector3, girth: Vector3) -> Transform3D:
	if weight <= 0.0:
		return Transform3D(low, pocket)
	var side := low.x # horizontal in the existing carry, independent of pitch
	var front := Vector3.UP.cross(side)
	var across := Basis.looking_at((-side * 0.91 + front * 0.36 - Vector3.UP * 0.16).normalized(), Vector3.UP)
	var basis := low.slerp(across, weight)
	var to_hands := girth * (STOCK_HAND_CENTER - Bow.CB_BUTT)
	# Ease the supported mass across the waist, not around the old shoulder
	# pocket. Then derive the butt from that center on the blended stock.
	var start := pocket + low * to_hands
	var finish := pocket + (front * 0.26 - Vector3.UP * 0.345 - side * 0.05) * girth.y
	return Transform3D(basis, start.lerp(finish, weight) - basis * to_hands)
