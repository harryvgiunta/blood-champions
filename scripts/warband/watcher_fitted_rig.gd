extends "res://scripts/devil_mob_visual.gd".FittedRig
## Directional steps for the fitted watchmen only. Gameplay owns the heading;
## clips are in-place, with the anatomical left foot loaded on the SAME beat.

const TRAVEL_LIBRARY := preload("res://assets/characters/watchers/watcher_locomotion.res")
const WALK := "watcher/Watcher_Walk"
const SIDE_L := "watcher/Watcher_Side_Left"
const SIDE_R := "watcher/Watcher_Side_Right"
const BACK := "watcher/Watcher_Backstep"
const FAST := {WALK: WALK + "_Fast", SIDE_L: SIDE_L + "_Fast", SIDE_R: SIDE_R + "_Fast", BACK: BACK + "_Fast"}
# Align every take to Archer's left midstance at .12, even as the time in
# support contracts from double support to a true run with a flight phase.
const LOADED := 0.12

var read_playout := false
var _playout_origin := Vector3.INF
var _meter_bank := 0.0
var _time_bank := 0.0
var _along_clip := WALK
var _side_clip := SIDE_R
var _side_share := 0.0
var _primary := WALK
var _along_turn := 0.0
var _side_turn := 0.0
var _stride_lengths := {}
var _support: Vector2
var _contact_offset: float
var _axis_source: Array[Transform3D] = []
var _axis_feet := PackedVector3Array([Vector3.ZERO, Vector3.ZERO])
var _support_cycle := 0.0
var _plant_ids := PackedInt64Array([-1, -1])
var _planted_points := PackedInt32Array([0, 2])
var _plants := PackedVector3Array([Vector3.ZERO, Vector3.ZERO])
var _strike_plant_origin := Vector3.ZERO


func _ready() -> void:
	super()
	_player.add_animation_library(&"watcher", TRAVEL_LIBRARY)
	_support = TRAVEL_LIBRARY.get_meta(&"support")
	_contact_offset = float(TRAVEL_LIBRARY.get_meta(&"midstance")) - LOADED
	for clip: String in FAST:
		_stride_lengths[clip] = Vector2(_player.get_animation(clip).get_meta(&"stride"),
			_player.get_animation(FAST[clip]).get_meta(&"stride"))
	_axis_source.resize(_bone_count)
	_gait_source.resize(_bone_count)


func cut_locomotion() -> void:
	super()
	_playout_origin = Vector3.INF
	_meter_bank = 0.0
	_time_bank = 0.0
	_filtered_travel = Vector3.ZERO
	_move_weight = 0.0
	_jog_weight = 0.0
	_plant_ids.fill(-1)


func set_gait_clock(active: bool) -> void:
	if active != is_physics_processing():
		cut_locomotion()
		_stride_delta = 0.0
		_stride_ticks = 0
		set_physics_process(active)


func _physics_process(delta: float) -> void:
	# Pose LOD skips samples, not the metres between them. The host supplies
	# get_real_velocity() *after* move_and_slide, once per physics tick.
	if not read_playout:
		_time_bank += delta
		if _grounded:
			_meter_bank += _target_travel.length() * delta
	super(delta)


func _advance_fitted_gait(delta: float, forward: Vector3) -> float:
	if delta <= 0.0:
		return _locomotion_phase
	var travel := _target_travel
	var meters := travel.length() * delta
	if read_playout:
		# Owner timeline has already chosen the displayed transform. A delayed
		# packet, a frozen buffer or a teleport isn't another running stride.
		var here := global_position
		var step := here - _playout_origin if _playout_origin.is_finite() else Vector3.ZERO
		_playout_origin = here
		step.y = 0.0
		meters = step.length()
		if meters > maxf(0.35, delta * 14.0):
			meters = 0.0
			step = Vector3.ZERO
			_plant_ids.fill(-1)
		travel = step / delta
	elif _time_bank > 0.000001:
		# A melee clock may divide its sample at the end of a recovery.
		meters = _meter_bank * minf(1.0, delta / _time_bank)
		_meter_bank -= meters
		_time_bank = maxf(0.0, _time_bank - delta)
	var braking := travel.dot(_filtered_travel) < _filtered_travel.length_squared()
	_filtered_travel = _filtered_travel.lerp(travel, 1.0 - exp(-delta * (19.0 if braking else 13.0)))
	if travel.length_squared() < 0.0001 and (_action_owns_stance or _blocking):
		# Don't carry the filter's tail under a planted cut, board or cast.
		# Archer crossfades out the outgoing stride on its normal action clock.
		_filtered_travel = Vector3.ZERO
	_velocity.x = _filtered_travel.x
	_velocity.z = _filtered_travel.z
	var speed := _filtered_travel.length()
	_move_weight = smoothstep(0.06, 0.40, speed)
	# Collision braking crosses the entire walk/jog band in just a few ticks.
	# Slew the pose share as well as the velocity: the two imported takes have
	# very different stride lengths, and the supporting heel must not traverse
	# the difference in a single frame. Cadence below uses this same share.
	var jog := smoothstep(maxf(_jog_start, 1.65 * _looks_height), maxf(_jog_full, 2.75 * _looks_height), speed)
	_jog_weight = move_toward(_jog_weight, jog, 6.0 * delta)
	if not _grounded or slide_progress >= 0.0:
		_plant_ids.fill(-1)
		return _locomotion_phase
	var stride := _update_axes(forward, speed)
	# Direction and pose weight ease, cadence doesn't coast. A blocked capsule
	# pays exactly zero metres even while the final swing leg is settling.
	var advance := meters / (stride * _looks_height)
	_support_cycle = floorf(_support_cycle) + _locomotion_phase + advance
	return fposmod(_support_cycle, 1.0)


func _update_axes(forward: Vector3, speed: float) -> float:
	if speed < 0.05:
		return _stride_for(_primary)
	# Anatomical left is +X in the imported skeleton. Aim BOTH takes down
	# the achieved lane before blending. An unwarped 45-degree mix shortens
	# a stride by at least 29%, turning a diagonal pursuit into a scurry.
	var left := _filtered_travel.dot(Vector3.UP.cross(forward))
	var along := _filtered_travel.dot(forward)
	var angle := atan2(left, along)
	_along_clip = BACK if along < 0.0 else WALK
	_side_clip = SIDE_L if left > 0.0 else SIDE_R
	_along_turn = angle_difference(PI if along < 0.0 else 0.0, angle)
	_side_turn = angle_difference(PI * 0.5 if left > 0.0 else -PI * 0.5, angle)
	_side_share = smoothstep(0.42, 1.15, absf(_along_turn))
	var was_side := _primary == SIDE_L or _primary == SIDE_R
	_primary = _side_clip if _side_share > (0.42 if was_side else 0.58) else _along_clip
	return lerpf(_stride_for(_along_clip), _stride_for(_side_clip), _side_share)


func _locomotion_clip(_speed: float) -> String:
	return _primary


func _stride_for(clip: String) -> float:
	if not _stride_lengths.has(clip):
		return super._stride_for(clip)
	var lengths: Vector2 = _stride_lengths[clip]
	return lerpf(lengths.x, lengths.y, _jog_weight)


func _locomotion_clip_time(clip: String) -> float:
	if FAST.has(clip):
		return fposmod(_locomotion_phase + _contact_offset, 1.0) * _clip_length(clip)
	return super._locomotion_clip_time(clip)


func _turn_gait(_from: float, _to: float, _delta: float) -> float:
	# Also called for the LOWER body beneath a moving guard or bow. Steering
	# the keyed side-step onto velocity here would turn it into a forward slide.
	return get_parent_node_3d().global_rotation.y


func _sample_gait(clip: String, time: float, _weight: float) -> void:
	# Rebuilding the outgoing authored pose at an axis crossover must still
	# mix both axes, not capture a suddenly pure (and frozen) side or walk.
	if clip != _side_clip and clip != _along_clip:
		super._sample_gait(clip, time, 1.0)
		return
	var legs_only := clip == _display_lower_clip
	var other := _along_clip if clip == _side_clip else _side_clip
	var other_share := 1.0 - _side_share if clip == _side_clip else _side_share
	if other_share > 0.0:
		_sample_direction(other, time, legs_only)
		_capture_axis(_axis_source, legs_only)
		for side in 2:
			_axis_feet[side] = _bone_world(_legs[side][2]).origin
	# Archer crossfades to/from idle at the travel edge. A second idle blend
	# driven by today's speed would reconstruct yesterday's side-step with the
	# wrong weight on reversal, moving a boot by almost the width of its stance.
	_sample_direction(clip, time, legs_only)
	if other_share > 0.0:
		# Crossfading local rotations alone cuts inside the arc, shortening
		# both legs' signed travel. Interpolate the two warped endpoints in
		# world space instead, preserving the blended knee plane and foot roll.
		for side in 2:
			_axis_feet[side] = _bone_world(_legs[side][2]).origin.lerp(_axis_feet[side], other_share)
		_mix_axis(_axis_source, other_share, legs_only)
		for side in 2:
			_solve_limb(_legs[side], _axis_feet[side], _bone_world(_legs[side][2]).basis)


func _sample_direction(clip: String, time: float, legs_only: bool) -> void:
	# Only the transition band needs two samples. Sample the dominant one
	# last so current_clip() still reports the take we actually see.
	var fast: String = FAST[clip]
	var running := _jog_weight >= 0.5
	var other_weight := 1.0 - _jog_weight if running else _jog_weight
	if other_weight > 0.0:
		_sample_clip(clip if running else fast, time)
		_capture_axis(_gait_source, legs_only)
	_sample_clip(fast if running else clip, time)
	if other_weight > 0.0:
		_mix_axis(_gait_source, other_weight, legs_only)
	var turn := _side_turn if clip == _side_clip else _along_turn
	if absf(turn) < 0.001:
		return
	# Rotate the pelvis about the root, not the hip: the weight shift has
	# to follow the tread. Counter the yaw above the belt so eyes stay on
	# target. A guard or draw supplies its own torso on the upper layer.
	var pelvis := skeleton.get_bone_global_pose(_bones.pelvis)
	var chest := skeleton.get_bone_global_pose(_bones.spine_01).basis
	skeleton.set_bone_global_pose(_bones.pelvis, pelvis.rotated(Vector3.UP, turn))
	if not legs_only:
		var spine := skeleton.get_bone_global_pose(_bones.spine_01)
		spine.basis = chest
		skeleton.set_bone_global_pose(_bones.spine_01, spine)


func _capture_axis(buffer: Array[Transform3D], legs_only: bool) -> void:
	for i in (_leg_bones.size() if legs_only else _bone_count):
		var bone := _leg_bones[i] if legs_only else i
		buffer[bone] = skeleton.get_bone_pose(bone)


func _mix_axis(buffer: Array[Transform3D], weight: float, legs_only: bool) -> void:
	for i in (_leg_bones.size() if legs_only else _bone_count):
		var bone := _leg_bones[i] if legs_only else i
		skeleton.set_bone_pose(bone, skeleton.get_bone_pose(bone).interpolate_with(buffer[bone], weight))


func _can_plant_strike() -> bool:
	# A diagonal loads on planted boots, then the controller drives a short
	# lunge on STRIKE. Losing the plant on its first moving tick also switches
	# the whole clip from the loaded stance to Sword_Overhead. Carry an acquired
	# plant through this stroke; an already travelling stroke still walks.
	return super() or (_swing_stance_valid and _grounded and has_melee("right")
		and _crouch_amount < 0.01 and _slide_weight < 0.01 and _roll_progress < 0.0 and _step_progress < 0.0)


func _capture_strike_stance() -> void:
	if not _swing_stance_valid:
		_strike_plant_origin = global_position
	super()


func _drive_strike_stance(load: float, drive: float, release: float, yaw: float, amplitude: float, forward_transfer := 0.0) -> void:
	# Keep the tread at the chamber's world point within leg reach. A long
	# shove carries the excess with the body, not a second lunge of either boot.
	# The shared solver rolls the rear heel and releases to gait in recovery.
	var offset := global_position - _strike_plant_origin
	var excess := offset - offset.limit_length(0.20 * _looks_height)
	if not excess.is_zero_approx():
		for side in 2:
			_swing_stance[side].origin += excess
			_swing_ball[side].origin += excess
		_strike_plant_origin += excess
	super(load, drive, release, yaw, amplitude, forward_transfer)


func _apply_cover_crouch(lower_only: bool, preserve_strike: bool) -> void:
	if not _grounded or not _traveling or preserve_strike:
		super(lower_only, preserve_strike)
		return
	# The crouch take only travels forward. Keep the hunch and bend onto the
	# directional take's own ankle targets instead of walking ahead underneath it.
	if not lower_only:
		for bone in _cover_bones:
			if bone != _bones.pelvis:
				skeleton.set_bone_pose(bone, skeleton.get_bone_pose(bone).interpolate_with(_crouch_pose[bone], _crouch_amount))
	super(true, true)


func _place_feet() -> void:
	super()
	if _soles.is_empty() or _move_weight <= 0.01 or _invoking or _invoke_weight > 0.0 or is_melee() or _hit_react > 0.0:
		_plant_ids.fill(-1)
		return
	# Residual only: the fitted animal has different sole/talon lengths from
	# the authoring rig. Lock the lower of its measured sole points, on the
	# support plane, through load; never drag a planted ankle through a pivot.
	var duty := lerpf(_support.x, _support.y, _jog_weight)
	for side in 2:
		var phase_at := _support_cycle - LOADED + 0.5 * (duty + side)
		var cycle_id := floori(phase_at)
		var p := fposmod(phase_at, 1.0)
		if p >= duty:
			_plant_ids[side] = -1
			continue
		var k := side * 2
		if cycle_id != _plant_ids[side]:
			_plant_ids[side] = cycle_id
			var a := _bone_world(_sole_joints[k]) * _soles[k]
			var b := _bone_world(_sole_joints[k + 1]) * _soles[k + 1]
			var heel := a.dot(_support_normal) <= b.dot(_support_normal)
			_planted_points[side] = k if heel else k + 1
			var sole := a if heel else b
			_plants[side] = sole - _support_normal * (sole - global_position).dot(_support_normal)
			continue
		var joint := _planted_points[side]
		var contact := _bone_world(_sole_joints[joint]) * _soles[joint]
		var error := (_plants[side] - contact).limit_length(0.065 * _looks_height)
		_plants[side] = contact + error
		var stance := p / duty
		error *= smoothstep(0.0, 0.16, stance) * (1.0 - smoothstep(0.70, 1.0, stance)) * _move_weight
		if error.length_squared() > 0.000004:
			var foot := _bone_world(_legs[side][2])
			_solve_limb(_legs[side], foot.origin + error, foot.basis)
