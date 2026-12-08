extends RefCounted
## Shared rehearsal hand. Captured runs steer by relative mouse motion; headless
## and pointer-free windows aim the draft with right-stick input. Neither sends
## a cursor to a reward or changes the selected index.
const PointerGate = preload("res://scripts/pointer_gate.gd")

static func turn(world, yaw: float, pitch: float) -> void:
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := InputEventMouseMotion.new()
		motion.relative = Vector2(-yaw, pitch) / 0.004
		motion.screen_relative = motion.relative
		world.get_viewport().push_input(motion, true)
	elif not PointerGate.enabled or PointerGate.preview_aim:
		world.controller.camera_rig.rotate_view(yaw, pitch)

static func face(world, yaw: float, pitch: float) -> void:
	var rig: PossessionCamera = world.controller.camera_rig
	turn(world, angle_difference(rig.yaw, yaw), pitch - rig.pitch)

static func key(world, code: Key) -> void:
	key_edge(world, code, true)
	key_edge(world, code, false)

static func key_edge(world, code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	world.get_viewport().push_input(event, true)

static func click(world, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.position = world.get_viewport().get_visible_rect().get_center()
	world.get_viewport().push_input(event, true)

static func stick(world, strength: Vector2) -> void:
	for axis in [JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y]:
		var event := InputEventJoypadMotion.new()
		event.axis = axis
		event.axis_value = strength.x if axis == JOY_AXIS_RIGHT_X else strength.y
		world.get_viewport().push_input(event, true)

## Independent witness: moving a focus index without moving the camera must
## never satisfy an aim rehearsal. Intersect the drawn solid with the actual
## playing viewport's centre ray; the live picker additionally checks cover.
static func under_reticle(cam: Camera3D, exhibit) -> bool:
	var centre := cam.get_viewport().get_visible_rect().get_center()
	var origin := cam.project_ray_origin(centre)
	var ray := cam.project_ray_normal(centre)
	var hit: Variant = exhibit.pick_box.intersects_ray(exhibit.to_local(origin), exhibit.global_basis.inverse() * ray)
	return hit is Vector3 and ray.dot(exhibit.to_global(hit) - origin) > 0.0

## The eye is on an orbit, not a tripod: turning changes its position. Close
## the loop on the live centre ray instead of jumping a cursor to a projection.
static func aim(world, index: int) -> bool:
	var rig: PossessionCamera = world.controller.camera_rig
	var hud = world.roguelite_hud
	var until := Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < until:
		await world.get_tree().process_frame
		if index < 0 or index >= hud.draft_count():
			return false
		var exhibit = hud._draft.exhibits[index]
		if hud.draft_highlighted() == index and under_reticle(rig.camera, exhibit):
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				stick(world, Vector2.ZERO)
			return true
		var at: Vector3 = exhibit.to_global(exhibit.pick_box.get_center())
		var ray := rig.camera.global_position.direction_to(at)
		# If the body or cover hides the middle, aim for a visible part of the
		# solid. The helper only supplies a direction, not a picked index.
		var exposed: Vector2 = hud.draft_screen_point(index)
		if exposed.is_finite():
			ray = rig.camera.project_ray_normal(exposed)
		if not ray.is_zero_approx():
			var yaw := angle_difference(rig.yaw, atan2(-ray.x, -ray.z))
			var pitch := -asin(clampf(ray.y, -1.0, 1.0)) - rig.pitch
			if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
				turn(world, clampf(yaw * 1.4, -0.4, 0.4), clampf(pitch * 1.4, -0.3, 0.3))
			else:
				var err := Vector2(-yaw, pitch)
				stick(world, err.normalized() * clampf(0.21 + err.length() * 4.0, 0.0, 1.0))
	stick(world, Vector2.ZERO)
	push_error("Cannot aim the live centre ray at reward %d (highlight=%d, yaw=%.2f, pitch=%.2f, screen=%s)" % [index, hud.draft_highlighted(), rig.yaw, rig.pitch, hud.draft_screen_point(index)])
	return false
