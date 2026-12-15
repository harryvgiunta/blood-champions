extends RefCounted
## One stance drives the real capsule, the rig's blend and the replicated pose.
const STANCE_SPEED := 6.0
const CROUCH_HEIGHT := 1.12
const STAND_HEIGHT := 1.8
const HEADROOM_GRACE := 0.1

var crouch_requested := false
var crouched := false
var crouch_amount := 0.0
var _headroom_blocked := 0.0
var _body: CharacterBody3D
var _collider: CollisionShape3D
var _capsule: CapsuleShape3D

func _init(body: CharacterBody3D, collider: CollisionShape3D) -> void:
	_body = body
	_collider = collider
	_capsule = collider.shape as CapsuleShape3D

func reset() -> void:
	crouch_requested = false
	crouched = false
	_headroom_blocked = 0.0
	crouch_amount = 0.0
	_apply_height()

func camera_height() -> float:
	return lerpf(1.5, 0.95, crouch_amount)

## Sweep the whole shoulder through the added volume, including sloped lintels.
## At full height use the last move's ceiling contact, not a resting wall overlap.
func can_stand() -> bool:
	if is_equal_approx(_capsule.height, STAND_HEIGHT):
		return not _body.is_on_ceiling()
	var rise := STAND_HEIGHT - _capsule.height
	return not _body.test_move(_body.global_transform, Vector3.UP * rise, null, _body.safe_margin)

func prepare_jump() -> bool:
	if not can_stand(): return false
	reset()
	return true

func force_stand() -> bool:
	if not crouched and not crouch_requested and crouch_amount <= 0.0: return true
	return prepare_jump()

func step(delta: float) -> void:
	var blocked := not crouch_requested and not can_stand()
	_headroom_blocked = _headroom_blocked + delta if blocked else 0.0
	# Grace delays a new duck, never an unsafe rise through a ceiling.
	crouched = crouch_requested or (blocked and (crouched or _headroom_blocked >= HEADROOM_GRACE))
	if crouched or not blocked:
		crouch_amount = move_toward(crouch_amount, 1.0 if crouched else 0.0, STANCE_SPEED * delta)
		_apply_height()

func _apply_height() -> void:
	var height := lerpf(STAND_HEIGHT, CROUCH_HEIGHT, crouch_amount)
	if not is_equal_approx(_capsule.height, height):
		_capsule.height = height
		_collider.position.y = height * 0.5

func snapshot() -> Vector3:
	return Vector3(float(crouch_requested), float(crouched), crouch_amount)

func apply_snapshot(state: Vector3) -> void:
	crouch_requested = bool(state.x)
	crouched = bool(state.y)
	crouch_amount = state.z
	_apply_height()
