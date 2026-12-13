extends "res://scripts/flying_mob.gd"
## The Sanctuary's air escort holds a lateral course through the cast. The
## shared flyer still owns placement, elevation, stagger, ranks and retirement.
const Art := preload("res://scripts/sanctuary_mob_visual.gd")
const Ember := preload("res://scripts/sanctuary_ember.gd")
const PROFILE := {
	"ashen_gargoyle": {
		"display": "Ashen Gargoyle", "kind": 103,
		"health": 42.0, "damage": 7.0, "reach": 17.0,
		"walk_speed": 2.7, "run_speed": 4.4, "orbit": 11.0,
		"sight": 35.0, "gold": 10, "radius": 0.42, "height": 1.74, "aim": 1.246,
		"windup": 0.6, "strike": 0.2, "recover": 0.4,
		"cooldown": 5.2, "lunge": 0.0, "turn": 8.5,
		"behaviour": "flyer", "strafe": 1.0, "blood": 0.55,
	},
}

func _init() -> void:
	mob_id = "ashen_gargoyle"

func _profiles() -> Dictionary:
	return PROFILE

func _visual_script():
	return Art

func voice_id() -> String:
	return "gargoyle"

func _ready() -> void:
	super()
	_steering.require_support = false
	_attack_cooldown = _rng.randf_range(1.0, 3.2)

func _drive(delta: float) -> void:
	# Use the shared route along the narrow bridges. Only bank around the
	# quarry once it really is visible on the other side of the ward.
	var desired := _move_intent * _move_speed
	if state == "STAGGER":
		desired = Vector3.ZERO
	elif state in ["CIRCLE", "CAST"] and _senses.seen and is_instance_valid(_target):
		var offset := _target.global_position - global_position
		offset.y = 0.0
		var axis := offset.normalized()
		var radial := clampf((offset.length() - float(profile.orbit)) / 4.0, -1.0, 1.0)
		var flank := Vector3(-axis.z, 0, axis.x) * _strafe_dir
		var course := (axis * radial + flank * (1.0 - absf(radial) * 0.85)).normalized()
		desired = _steer(course) * float(profile.run_speed)
	var height := _ground_y + flight_clearance() + (0.85 if state == "CAST" else 0.0)
	desired.y = clampf((height - global_position.y) * 4.0, -3.0, 3.0)
	velocity = velocity.move_toward(desired, 16.0 * delta)
	MobLod.slide_at_rate(self, _motion_rate, true)
	_achieved_motion = get_real_velocity()

func _cast_step(distance: float, direction: Vector3) -> void:
	if state != "CIRCLE" or _attack_cooldown > 0.0 or not _senses.seen or distance > float(profile.reach): return
	if not _is_hostile(_target) or DemonFireScript.cover_clips(self, get_aim_position(), _target.global_position + Vector3.UP): return
	_cast_facing = direction
	_cast_spell = Ember.ID
	_cast_left = profile.windup
	profile["cast_windup"] = _cast_left
	_enter("CAST")
	_attack_cooldown = _cooldown_seconds() * _rng.randf_range(0.9, 1.15)

func _advance_cast(delta: float) -> void:
	if state != "CAST": return
	if not _is_hostile(_target):
		_cancel_cast()
		_enter("CIRCLE")
		return
	_state_time += delta
	if _cast_left > 0.0:
		_cast_left -= delta
		if _cast_left <= 0.0:
			# Both hands open on the same authored frame. Each coal then owns
			# its original quarry; another player can intercept it, not retarget it.
			_visual.set_combat(state, _state_time)
			_visual._animate(0.0)
			var hand: Vector3 = _visual.strike_hand_position()
			var side := global_basis.x * global_basis.x.dot(hand - global_position)
			SfxScript.rite("fireball", "cast", hand, true)
			for sign_x in [-1.0, 1.0]:
				_fire_serial += 1
				var shot := Ember.new()
				_volleys[_fire_serial] = shot
				shot.finished.connect(_ember_finished.bind(_fire_serial))
				shot.launch(self, _target, hand - side + side * sign_x, sign_x, _fire_serial, _strike_damage(), _ground_y)
	if _state_time >= CAST_SECONDS:
		_cancel_cast()
		_enter("CIRCLE")

func _ember_finished(serial: int) -> void:
	_volleys.erase(serial)
