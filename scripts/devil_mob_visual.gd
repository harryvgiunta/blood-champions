extends Node3D

## Presentation for the devils, worn on the warband's own body.
##
## A devil is no longer a puppet on six clips. It stands on the ranger's 65
## bones, in the ranger's authored idle, walk, run, swing, guard, flinch and fall,
## wearing its own mesh as a body skin: `tools/prepare_devil_skins.py` fits that
## mesh onto this skeleton - the creature *is* the body, the clips are a human's -
## and `SPECIES` names the four bipeds whose skin is on disk, with the fit scale
## the tool measured. It is the same presentation `scripts/warband/watcher_visual.gd`
## gives the wood's wardens, for the same reason: six creature clips at a coarse
## clock read as stop-motion the moment a body closes on a ranger.
##
## The fitted path is per species, not per mobset. A body whose species names no
## skin - the quadruped Hell beast, a forest mobset overriding `_scenes()` - keeps
## the imported GLB and the authored creature clips it always had, sampled here by
## the same node, and nothing outside this file learns which path a body is on.
## A fitted body's death is the shared ragdoll (`CorpsePhysics`) exactly as a
## ranger's is.
##
## Gameplay owns root motion, damage and death. On the imported path this node
## samples the authored GLB clips, maps the six gameplay states onto
## idle/walk/run/attack/hit/death, and adjusts the physics-clock attack playback
## so the authored impact frame always coincides with the gameplay strike. On the
## fitted path the same states drive the rig: a windup opens the authored swing
## and stretches it onto the mob's own telegraph, so the claw crosses the target
## on the frame its damage resolves.
##
## The table entry may name more than the six: `attacks` is a dictionary of
## named swings (each with its own clip, duration and impact, so a lunge and a
## sweep each land on their own frame), `block` a guard loop, `stagger` the
## one-shot a heavy blow drives the body back onto and `crouch` the stance it
## rests in. A body that names none of them is the same single-swing mob it was,
## and the sampler is the only place that knows the difference - controllers say
## what the body is doing (`set_attack`, `set_poise`) and the table decides how
## that looks. A catalog piece in the hand (`set_held_weapon`) and the body's own
## paint (`set_tint`) are the other two things a variant can change without
## forking any of this.

const MobLod = preload("res://scripts/mob_lod.gd")
const CorpsePhysics = preload("res://scripts/corpse_physics.gd")
const Sword = preload("res://scripts/sword.gd")
const Dagger = preload("res://scripts/dagger.gd")
const Bow = preload("res://scripts/bow.gd")
## The catalog, so a mob holds the piece its id names rather than a shape that
## only resembles it, and the rig's own weapon dimensions, so the club in a
## warden's hand is the club the warband swings.
const Catalog = preload("res://scripts/player_state.gd")
const Archer = preload("res://scripts/archer.gd")
const Perf = preload("res://scripts/perf_probe.gd")

const SCENES := {
	"hell_goat": "res://assets/characters/devils/ironwood_hell_goat.glb",
	"succubus": "res://assets/characters/devils/ironwood_succubus.glb",
	"spawn": "res://assets/characters/devils/ironwood_spawn.glb",
	"beast": "res://assets/characters/devils/ironwood_beast.glb",
	"gargoyle": "res://assets/characters/devils/ironwood_gargoyle.glb",
}

## Clip inventory, measured playback speeds and head-zone extents.
## These mirror the adjacent GLB metadata; tests/devil_mobs_regression.gd
## compares them against the imported assets.
const DATA := {
	"hell_goat": {
		"idle": "HellGoat_Idle_Loop", "walk": "HellGoat_Walk_Loop",
		"run": "HellGoat_Run_Loop", "attack": "HellGoat_Attack",
		"hit": "HellGoat_Hit", "death": "HellGoat_Death",
		"walk_speed": 1.50, "run_speed": 4.00, "run_threshold": 2.15,
		"impact": 0.62, "duration": 1.45,
		"head_offset": Vector3.ZERO,
		"head_radius": 0.20, "head_half": 0.15, "organic": true, "hover": 0.0,
	},
	"succubus": {
		"idle": "Succubus_Idle_Loop", "walk": "Succubus_Walk_Loop",
		"run": "Succubus_Run_Loop", "attack": "Succubus_Attack",
		"hit": "Succubus_Hit", "death": "Succubus_Death",
		"walk_speed": 1.40, "run_speed": 4.20, "run_threshold": 2.00,
		"impact": 0.58, "duration": 1.35,
		"head_offset": Vector3.ZERO,
		"head_radius": 0.135, "head_half": 0.095, "organic": true, "hover": 0.0,
	},
	"spawn": {
		"idle": "Spawn_Idle_Loop", "walk": "Spawn_Walk_Loop",
		"run": "Spawn_Run_Loop", "attack": "Spawn_Attack",
		"hit": "Spawn_Hit", "death": "Spawn_Death",
		"walk_speed": 1.30, "run_speed": 4.60, "run_threshold": 1.95,
		"impact": 0.48, "duration": 1.10,
		"head_offset": Vector3.ZERO,
		"head_radius": 0.165, "head_half": 0.13, "organic": true, "hover": 0.0,
	},
	"beast": {
		"idle": "Beast_Idle_Loop", "walk": "Beast_Walk_Loop",
		"run": "Beast_Run_Loop", "attack": "Beast_Attack",
		"hit": "Beast_Hit", "death": "Beast_Death",
		"walk_speed": 1.40, "run_speed": 3.80, "run_threshold": 2.40,
		# Both takes are the same wolf trot, exported at 1.35x.
		"walk_stride": 1.15 * 1.35, "run_stride": 1.15 * 1.35,
		"impact": 0.82, "duration": 1.60,
		"head_offset": Vector3.ZERO,
		"head_radius": 0.38, "head_half": 0.20, "organic": true, "hover": 0.0,
	},
	"gargoyle": {
		"idle": "Gargoyle_Idle_Loop", "walk": "Gargoyle_Walk_Loop",
		"run": "Gargoyle_Run_Loop", "attack": "Gargoyle_Attack",
		"hit": "Gargoyle_Hit", "death": "Gargoyle_Death",
		"walk_speed": 1.00, "run_speed": 2.80, "run_threshold": 1.80,
		"impact": 0.95, "duration": 1.80,
		"head_offset": Vector3.ZERO,
		"head_radius": 0.30, "head_half": 0.20, "organic": false, "hover": 0.0,
	},
}

const MOVE_THRESHOLD := 0.22

## The species worn on the warband's rig: the skin the fit tool exported, the
## creature GLB whose PBR atlases it borrows (a skin ships no images of its own),
## the node, and the measured fit scale - the creature's neck height over the
## ranger's, which is both how the skin was authored and how tall the body stands.
## The goat's tiled undercoat sits beneath the skinned guard hairs. The latter
## use the native palette's own cutout material, like the succubus's locks.
const SPECIES := {
	"hell_goat": {
		"skin": "res://assets/characters/devils/fitted/ironwood_devil_hell_goat.glb",
		"materials": "res://assets/characters/devils/ironwood_hell_goat.glb",
		"node": "Devil_HellGoat",
		"fit": 1.0800,
		"fur": {
			"material": "Skin_HellGoat",
			"albedo": "res://assets/characters/devils/ironwood_devil_fur.png",
			"normal": "res://assets/characters/devils/ironwood_devil_fur_n.png",
			"roughness": 0.88, "specular": 0.22, "tiles": 2.0,
		},
	},
	"succubus": {
		"skin": "res://assets/characters/devils/fitted/ironwood_devil_succubus.glb",
		"materials": "res://assets/characters/devils/ironwood_succubus.glb",
		"node": "Devil_Succubus",
		"fit": 0.9766,
	},
	"spawn": {
		"skin": "res://assets/characters/devils/fitted/ironwood_devil_spawn.glb",
		"materials": "res://assets/characters/devils/ironwood_spawn.glb",
		"node": "Devil_Spawn",
		"fit": 0.5664,
	},
	"gargoyle": {
		"skin": "res://assets/characters/devils/fitted/ironwood_devil_gargoyle.glb",
		"materials": "res://assets/characters/devils/ironwood_gargoyle.glb",
		"node": "Devil_Gargoyle",
		"fit": 1.6200,
	},
}

## Explicit choices from the controller. The rig solves the two diagonals from
## opposite chambers on the same heavy clip; `slash` is the older forehand key.
const SWINGS := {"overhead": "overhead", "diagonal_left": "diagonal_left",
	"diagonal_right": "diagonal_right", "slash": "diagonal_right", "stab": "stab"}

## Nominal rig duration. The actual contact sample is mapped through the
## selected hand's cut window, not assumed to be 55% into every clip.
const BLADE_IMPACT_SHARE := 0.55
const STRIKE_DAMAGE_SHARE := 0.34
## The rig's flinch is a pose, not a clip: `Archer._apply_hit_react_pose` runs for
## this long and eases out over 0.42 s.
const FLINCH_SECONDS := 0.34
## How far into the rig's crouch a crouch-armed body folds. The authored pose is a
## full squat; a devil that hunts from a crouch wants a hunch that keeps its
## height, so a partial crouch is the stance.
const CROUCH_AMOUNT := 0.62
## Where a body is aimed at and where a shaft would leave it: the chest of the
## authored rig, in metres, times the drawn height. Every skin is fitted onto that
## same rig, so one fraction is honest for a goat and a gargoyle alike.
const CHEST_HEIGHT := 1.50
const FRONT_RANGE := 5.0

## One manual animation player, one pose solve. These hooks feed a mob's gait
## and strike clock into Archer *before* its terrain, hand and guard solves;
## nothing samples the skeleton again after those corrections or a ragdoll.
class FittedRig extends Archer:
	var _walk_speed := 1.5
	var _jog_start := 1.8
	var _jog_full := 2.8
	var _pace := 1.0
	var _target_travel := Vector3.ZERO
	var _filtered_travel := Vector3.ZERO
	var _move_weight := 0.0
	var _jog_weight := 0.0
	var _last_facing := Vector3.ZERO
	var _gait_source: Array[Transform3D] = []
	var _sample_pending := false
	var _sample_state := ""
	var _guard_release := 0.0
	var _guard_exit: Array[Quaternion] = []
	# Baked cue times, not player abilities: sampling these never fires a spell.
	const INVOCATIONS := ["Staff_Bone_Spear_Draw", "Staff_Fireball_Sling", "Ward_Energy_Shield"]
	const CUES := [0.46, 0.50, 0.42]
	var _invocation := 0
	var _invoke_time := 0.0
	var _invoke_weight := 0.0
	var _invoking := false
	var _action_owns_stance := false
	var _contact_pitch := 0.0
	var _cast_base: Array[Transform3D] = []
	var _support_normal := Vector3.UP
	# Extreme sole/talon vertices transformed by each skin's own inverse binds.
	# Columns: ankle/ball anchor, distal skin joint and its local tip. The
	# warden's hand is not a devil's finger, and a stalker's toe is ankle-bound.
	const CONTACTS := {
		"hell_goat": [Vector3(.0074,.0181,.0949), "ball", Vector3(.0148,.0035,-.0247), "middle_03_r", Vector3(-.0307,.0954,.0221)],
		"gargoyle": [Vector3(.0074,.0181,.0949), "ball", Vector3(.0148,.0035,-.0247), "middle_03_r", Vector3(-.0368,.1353,.0482)],
		"spawn": [Vector3(.0032,.1422,.0322), "ball", Vector3(.0266,.1177,-.0321), "middle_04_leaf_r", Vector3(.0264,.1022,-.0040)],
		"succubus": [Vector3(.0032,.1422,.0322), "ball", Vector3(.0234,.0524,-.0205), "middle_03_r", Vector3(-.0281,.1364,.0264)],
		"hollow_warden": [Vector3(-.0044,.0941,.0664), "ball", Vector3(-.0008,.0322,-.0240), "hand_r", Vector3(-.0216,.2988,-.0071)],
		"ossuary_stalker": [Vector3(-.0035,.0573,.0860), "foot", Vector3(-.0089,.1715,.0108), "hand_r", Vector3(.0085,.2284,.0072)],
		"gallowsroot": [Vector3(-.0036,.1387,.0384), "foot", Vector3(-.0046,.1820,.0103), "hand_r", Vector3(.0082,.3166,.0019)],
	}
	var _soles := PackedVector3Array()
	var _sole_joints := PackedInt32Array()
	var _talon := Vector3.ZERO
	var _talon_joint := -1
	var _arm_span := 0.0
	var _reverse_steps := false
	var _stance_angle := 0.0
	var bare_claws := false
	var _swing_entry: Array[Quaternion] = []
	var _swing_offset: Array[Quaternion] = []
	var _opening_mob_stroke := false
	var _entry_share := 1.0
	var _capture_entry_delta := false
	var _chamber_joints := PackedInt32Array()
	var _chamber_entry: Array[Transform3D] = []

	# Archer owns the actual mesh-to-skeleton binding. Its load(path) below is a
	# cache hit, even for the first body to arrive ahead of the town worker.
	func _attach_body_skin() -> void:
		if CrowdFiles.take(str(body_skin.get("path", "")), "PackedScene") is PackedScene:
			super()

	func fit_contacts(species: String) -> void:
		for key in ["spine_01", "spine_02", "spine_03", "neck_01", "Head", "clavicle_l", "clavicle_r"]:
			_chamber_joints.append(_bones[key])
		_chamber_entry.resize(_chamber_joints.size())
		var row: Array = CONTACTS["hollow_warden" if species == "hollow_runt" else species]
		for side in ["l", "r"]:
			var mirror := Vector3(-1 if side == "r" else 1, 1, 1)
			_sole_joints.append(_bones["foot_" + side])
			_soles.append(Vector3(row[0]) * mirror)
			_sole_joints.append(_bones[str(row[1]) + "_" + side])
			# Both extremes on the spawn's wide toes are on the same side.
			_soles.append(Vector3(row[2]) if species == "spawn" else Vector3(row[2]) * mirror)
		_talon_joint = _bones[row[3]]
		_talon = row[4]
		var elbow := skeleton.get_bone_global_rest(_arms[1][1]).origin
		_arm_span = elbow.distance_to(skeleton.get_bone_global_rest(_arms[1][0]).origin) + elbow.distance_to(skeleton.get_bone_global_rest(_arms[1][2]).origin)

	func contact_length(armed: bool) -> float:
		var end := float(profile_for_hand("right").get("length", 0.0)) + 0.09 if armed else 0.24
		return (_arm_span + end) * _looks_height

	func talon_position() -> Vector3:
		return _bone_world(_talon_joint) * _talon

	func sole_clearance() -> float:
		var distance := INF
		for i in _soles.size():
			var point := _bone_world(_sole_joints[i]) * _soles[i]
			distance = minf(distance, (point - global_position).dot(_support_normal) / _support_normal.y)
		return distance

	func _allows_equipped_rest() -> bool:
		return not bare_claws and not _action_owns_stance and _invoke_weight <= 0.0 and _guard_release <= 0.0

	func sample_invocation(state: String, elapsed: float, row: Dictionary) -> void:
		_action_owns_stance = state in ["CAST", "WINDUP", "STRIKE", "RECOVER", "STAGGER", "DEAD"]
		_invoking = state == "CAST"
		if _invoking:
			_invocation = clampi(int(row.get("cast_style", 0)), 0, INVOCATIONS.size() - 1)
			var windup := maxf(0.05, float(row.get("cast_windup", 0.65)))
			var cue := float(CUES[_invocation])
			# Carry through the cue, then hold the channel instead of throwing again.
			_invoke_time = cue * clampf(elapsed / windup, 0.0, 1.0) + clampf(elapsed - windup, 0.0, 0.08)
			_invoke_weight = smoothstep(0.0, minf(0.16, windup * 0.4), elapsed)
		elif state in ["STAGGER", "DEAD", "WINDUP", "STRIKE"]:
			_invoke_weight = 0.0
		if state in ["CAST", "WINDUP", "STRIKE", "RECOVER"]:
			_contact_pitch = float(row.get("pose_pitch", 0.0))

	func set_support_normal(normal: Vector3) -> void:
		_support_normal = normal if normal.y > 0.6 else Vector3.UP

	func _place_feet() -> void:
		# Use the capsule's actual support plane. No render-thread rays into a
		# neighbouring fighter; preserve the authored ankle lift above this plane.
		if _support_normal.y < 0.9999:
			var turn := Basis(Quaternion(Vector3.UP, _support_normal))
			for side in 2:
				var foot := _bone_world(_legs[side][2])
				var planar := foot.origin - global_position
				var rise := -(planar.x * _support_normal.x + planar.z * _support_normal.z) / _support_normal.y
				_solve_limb(_legs[side], foot.origin + Vector3.UP * clampf(rise, -0.24 * _looks_height, 0.24 * _looks_height), turn * foot.basis)
		if not _soles.is_empty():
			# Only seat a hovering foot at a standstill. Don't erase either shoe's
			# authored flight during a stride or follow a ground surface in midair.
			var down := 0.055 * (1.0 - _move_weight)
			_model.position.y += clampf(-sole_clearance(), -down * _looks_height, 0.065 * _looks_height)

	func configure_gait(walk_speed: float, run_speed: float, run_threshold: float, actor_seed: int) -> void:
		_walk_speed = maxf(0.2, walk_speed)
		_jog_start = maxf(_walk_speed, run_threshold * 0.82)
		_jog_full = maxf(_jog_start + 0.2, minf(run_speed, run_threshold * 1.23))
		var bits := hash(actor_seed)
		_locomotion_phase = float(bits & 65535) / 65536.0
		_motion_time = _locomotion_phase * 2.5
		_pace = lerpf(0.95, 1.05, float((bits >> 16) & 65535) / 65535.0)

	func set_blocking(active: bool, forward: Vector3 = Vector3.ZERO) -> void:
		# The guard clip crossfades; its solved wrists don't. Carry the last
		# six arm rotations back into the stance, only on a real guard drop.
		if _blocking and not active and phase == "READY" and _hit_react <= 0.0:
			_guard_exit.resize(6)
			for side in 2:
				for joint in 3:
					_guard_exit[side * 3 + joint] = skeleton.get_bone_pose_rotation(_arms[side][joint])
			_guard_release = 1.0
		elif active:
			_guard_release = 0.0
		super.set_blocking(active, forward)

	func set_locomotion(world_velocity: Vector3, grounded: bool, facing: Vector3 = Vector3.INF) -> void:
		_target_travel = Vector3(world_velocity.x, 0.0, world_velocity.z)
		# Keep vertical velocity unfiltered for the rig's landing edge.
		super.set_locomotion(Vector3(_filtered_travel.x, world_velocity.y, _filtered_travel.z), grounded, facing)

	func _advance_motion(delta: float) -> void:
		if not _invoking and _invoke_weight > 0.0:
			_invoke_time += delta
			_invoke_weight = maxf(0.0, _invoke_weight - delta / 0.27)
		_guard_release = maxf(0.0, _guard_release - delta / 0.16)
		var forward := -get_parent_node_3d().global_basis.z.normalized()
		if _blocking:
			face_block(forward)
		var next_phase := _advance_fitted_gait(delta, forward)
		_last_facing = forward
		super._advance_motion(delta) # Common landing, lean and air clocks.
		if _grounded and slide_progress < 0.0:
			_backpedal = _reverse_steps
			_locomotion_phase = next_phase

	# The ordinary fitted devil rolls a forward take backwards and opens its hips.
	# A watcher has authored facing-relative steps instead; only this part differs.
	func _advance_fitted_gait(delta: float, forward: Vector3) -> float:
		var travel := _target_travel
		if _blocking:
			# Guard IK keeps a WORLD direction. Refresh it as the owner turns;
			# at a standstill let the feet replant under a sustained pivot.
			if _grounded and not _last_facing.is_zero_approx() and delta > 0.0:
				var yaw_rate := absf(_last_facing.signed_angle_to(forward, Vector3.UP)) / delta
				var pivot_speed := minf(yaw_rate * 0.22 * _looks_height, _walk_speed * 0.48)
				if pivot_speed > travel.length():
					travel = forward * pivot_speed
		var braking := travel.dot(_filtered_travel) < _filtered_travel.length_squared()
		_filtered_travel = _filtered_travel.lerp(travel, 1.0 - exp(-delta * (16.0 if braking else 11.0)))
		_velocity.x = _filtered_travel.x
		_velocity.z = _filtered_travel.z
		var speed := _filtered_travel.length()
		_move_weight = smoothstep(0.1, _walk_speed * 0.78, speed)
		_jog_weight = smoothstep(_jog_start, _jog_full, speed)
		if _grounded and slide_progress < 0.0:
			# Advance by distance, not elapsed time times the latest speed. Match
			# the blended stride (and the fitted leg length) across both clips.
			var stride := lerpf(WALK_STRIDE, JOG_STRIDE, _jog_weight)
			stride = lerpf(stride, float(_profile.clips.crouch_forward.stride), _crouch_amount)
			if speed > 0.05:
				var along := _filtered_travel.dot(forward) / speed
				_reverse_steps = along < (0.12 if _reverse_steps else -0.12)
			var facing := forward.signed_angle_to(_filtered_travel.normalized() * (-1.0 if _reverse_steps else 1.0), Vector3.UP) if speed > 0.05 else 0.0
			_stance_angle = lerpf(_stance_angle, clampf(facing, -0.95, 0.95) * _move_weight, 1.0 - exp(-12.0 * delta))
			return fposmod(_locomotion_phase + delta * speed * _pace * (-1.0 if _reverse_steps else 1.0) / (stride * _looks_height), 1.0)
		return _locomotion_phase

	func _turn_gait(from: float, to: float, delta: float) -> float:
		# A side step opens the hips, but never turns them backwards through
		# shoulders that are still squared up to the opponent.
		if _reverse_steps:
			to += PI
		var yaw := global_rotation.y
		return super._turn_gait(from, yaw + clampf(angle_difference(yaw, to), -1.05, 1.05), delta)

	func _locomotion_clip(_speed: float) -> String:
		return "Jog_Fwd_Loop" if _jog_weight >= 0.5 else "Walk_Loop"

	func _sample_body_clip(clip: String, time: float) -> void:
		if _invoke_weight > 0.0 and phase == "READY" and clip != _display_lower_clip:
			var cast_clip: String = INVOCATIONS[_invocation]
			if _invoke_weight >= 1.0:
				super._sample_body_clip(cast_clip, _invoke_time)
				return
			_sample_gait(clip, time, _move_weight)
			if _cast_base.size() != _bone_count:
				_cast_base.resize(_bone_count)
			for joint in _bone_count:
				_cast_base[joint] = skeleton.get_bone_pose(joint)
			super._sample_body_clip(cast_clip, _invoke_time)
			for joint in _bone_count:
				skeleton.set_bone_pose(joint, _cast_base[joint].interpolate_with(skeleton.get_bone_pose(joint), _invoke_weight))
			return
		_sample_gait(clip, time, _move_weight)

	func _sample_gait(clip: String, time: float, move_weight: float) -> void:
		if clip != "Walk_Loop" and clip != "Jog_Fwd_Loop":
			super._sample_body_clip(clip, time)
			return
		var other := ""
		var weight := 0.0
		var other_time := 0.0
		if move_weight < 1.0:
			other = "Sword_Idle_OneHand" if weapon == "sword" or weapon == "dagger" else "Idle_Loop"
			other_time = fposmod(_motion_time, _clip_length(other))
			weight = 1.0 - move_weight
		elif _jog_weight > 0.0 and _jog_weight < 1.0:
			other = "Jog_Fwd_Loop" if clip == "Walk_Loop" else "Walk_Loop"
			other_time = _locomotion_clip_time(other)
			weight = _jog_weight if clip == "Walk_Loop" else 1.0 - _jog_weight
		if other.is_empty():
			super._sample_body_clip(clip, time)
			return
		# Only the transition band needs a second sample. Blend authored poses
		# (aligned by Archer's shoe-contact offsets), never the last IK result.
		super._sample_body_clip(other, other_time)
		if _gait_source.size() != _bone_count:
			_gait_source.resize(_bone_count)
		var legs_only := clip == _display_lower_clip
		var count := _leg_bones.size() if legs_only else _bone_count
		for i in count:
			var bone := _leg_bones[i] if legs_only else i
			_gait_source[bone] = skeleton.get_bone_pose(bone)
		super._sample_body_clip(clip, time)
		for i in count:
			var bone := _leg_bones[i] if legs_only else i
			skeleton.set_bone_pose(bone, skeleton.get_bone_pose(bone).interpolate_with(_gait_source[bone], weight))

	func _blend_authored_body() -> void:
		# Cast already blends from equip on its own network clock. Don't also
		# hide a near-release sample behind the rig's landing fade on late join.
		if not _invoking or _invoke_weight < 1.0:
			super._blend_authored_body()

	func _update_pose(delta: float) -> void:
		if not _opening_mob_stroke:
			super._update_pose(delta)

	func _apply_melee_swing_path(hand: String, swing: Dictionary) -> void:
		super._apply_melee_swing_path(hand, swing)
		if _entry_share >= 1.0 or hand != "right" or not is_diagonal_swing(hand):
			return
		# The procedural coil rebuilds the ribs in their rest frame. Enter it
		# from the *worn* rib and shoulder frames, before the shared arm solve;
		# an idle one-hand shoulder is not its bind/T-pose shoulder.
		for i in _chamber_joints.size():
			var joint := _chamber_joints[i]
			var goal := skeleton.get_bone_pose(joint)
			skeleton.set_bone_pose(joint, _chamber_entry[i].interpolate_with(goal, _entry_share))

	func sample_mob_melee(variant: String, state: String, elapsed: float, windup: float, strike: float, recover: float) -> void:
		# A late STRIKE packet can open directly on the moving blade. A lone
		# RECOVER packet cannot invent a blow the guest never saw.
		if state != "WINDUP" and state != "STRIKE" and state != "RECOVER":
			return
		if has_melee("right") and ((state == "WINDUP" and _sample_state != state) or melee_variant("right") != variant):
			abort_melee("right")
		_sample_state = state
		if not has_melee("right"):
			if state == "RECOVER":
				return
			if variant in ["diagonal_left", "diagonal_right"]:
				for i in _chamber_joints.size():
					_chamber_entry[i] = skeleton.get_bone_pose(_chamber_joints[i])
			else:
				_swing_entry.resize(6)
				_swing_offset.resize(6)
				for side in 2:
					for joint in 3:
						var idx := _arms[side][joint]
						_swing_entry[side * 3 + joint] = _bone_world(idx).basis.get_rotation_quaternion() if joint == 2 else skeleton.get_bone_pose_rotation(idx)
				_capture_entry_delta = true
			_entry_share = 0.0 if state == "WINDUP" else 1.0
			# Archer normally poses immediately on the player's press. A mob's
			# clock (especially a late STRIKE) is not installed until below. Don't
			# let the shared wrist/edge transport learn a spurious first pose.
			_opening_mob_stroke = true
			var opened := begin_melee("right", variant)
			_opening_mob_stroke = false
			if not opened:
				return
			_right_melee_duration = maxf(0.08, (windup + strike * STRIKE_DAMAGE_SHARE) / BLADE_IMPACT_SHARE)
		var window := _melee_window("right")
		_entry_share = smoothstep(0.0, minf(0.18, windup * 0.55), elapsed) if state == "WINDUP" else 1.0
		# Diagonals unwind early and cross the centre before the other shoulder;
		# the thrust is almost extended on contact, the chop partway down.
		var contact := 0.30 if is_diagonal_swing("right") else (0.90 if _right_variant == "stab" else 0.56)
		var impact := lerpf(window.x, window.y, contact)
		# Start the descent on the last beat of the warning. A fast fitted
		# sweep (44 ms on the stalker) needs time for the shoulder to uncoil
		# before the strike. Slow sweeps already have it. All arrive at the
		# original impact sample on the exact same gameplay tick.
		var contact_delay := strike * STRIKE_DAMAGE_SHARE
		var lead := minf(0.11, windup * 0.32) if variant == "overhead" else 0.0
		if is_diagonal_swing("right"):
			lead = clampf(0.080 - contact_delay, 0.0, windup * 0.14)
		var early := lerpf(window.x, impact, lead / maxf(0.001, lead + contact_delay))
		match state:
			"WINDUP":
				if lead > 0.0 and elapsed > windup - lead:
					_right_melee_time = lerpf(window.x, early, clampf((elapsed - windup + lead) / lead, 0.0, 1.0))
				else:
					_right_melee_time = window.x * clampf(elapsed / maxf(windup - lead, 0.01), 0.0, 1.0)
			"STRIKE":
				var t := clampf(elapsed / maxf(strike, 0.01), 0.0, 1.0)
				if t <= STRIKE_DAMAGE_SHARE:
					_right_melee_time = lerpf(early, impact, t / STRIKE_DAMAGE_SHARE)
				else:
					_right_melee_time = lerpf(impact, window.y, (t - STRIKE_DAMAGE_SHARE) / (1.0 - STRIKE_DAMAGE_SHARE))
			"RECOVER":
				_right_melee_time = lerpf(window.y, _right_melee_duration, clampf(elapsed / maxf(recover, 0.01), 0.0, 1.0))
		_sync_primary_hand()
		_sample_pending = true

	func _advance_melee_step(delta: float) -> void:
		if not _sample_pending:
			super._advance_melee_step(delta)
			return
		_sample_pending = false
		# The newest sample already includes this tick. Advance blend/feet
		# clocks, not the hand's clock a second time. Between packets the rig
		# continues normally, still at its own view/LOD solve cadence.
		_advance_motion(delta)
		_update_pose(delta)

	func _diagonal_chamber_wrist(wrist: Vector3, axis: Vector3, lane: Vector3, grip: Transform3D,
			held: Node3D, weight: float) -> Vector3:
		# Fitted bodies don't wear Ranger helmets. Projecting the whole
		# bounding box against the face could displace a wrist by a quarter
		# metre in a single frame as the piece turned. Test the
		# nearest station on the carried piece against the rounded hood instead.
		# Empty claws have no visible piece to steer around the head.
		if bare_claws or weight <= 0.0 or held == null:
			return wrist
		var model := held.get_node_or_null("Model") as MeshInstance3D
		if model == null:
			return wrist
		var box := model.get_aabb()
		var centre := _bone_world(_bones.Head) * Vector3(0.0, 0.09, 0.01)
		var offset := (wrist - centre) / _looks_height + axis * grip.origin.dot(-grip.basis.z.normalized())
		var closest := offset + axis * clampf(-offset.dot(axis), -box.end.z, -box.position.z)
		var radius := 0.165 + 0.5 * maxf(box.size.x, box.size.y)
		var gap := radius - closest.length()
		if gap <= 0.0:
			return wrist
		# Bias the normal towards the authored passing side before the
		# closest point reaches the centre. Never flip the bend plane there.
		var outward := closest + lane * maxf(0.0, 0.075 - closest.dot(lane))
		return wrist + outward.normalized() * (gap * weight * _looks_height)

	func _fit_edge_wrist(arm: int, axis: Vector3, grip: Transform3D, delta: float,
			contact := Vector3.INF) -> void:
		if not bare_claws:
			super._fit_edge_wrist(arm, axis, grip, delta, contact)
			return
		# The concealed prop selects the cut; it isn't something the talons
		# hold. Let the hand extend from the ulna's actual bind frame instead
		# of rotating the skin around an imaginary hilt at full extension.
		var joint := _arms[arm][2]
		var rest := _hand_rest_inverse[arm].transposed().get_rotation_quaternion()
		var flex := 0.13
		if has_melee("right"):
			var window := _melee_window("right")
			var load := smoothstep(0.0, window.x, _right_melee_time)
			var drive := smoothstep(window.x, window.y, _right_melee_time)
			var recover := smoothstep(window.y, _right_melee_duration, _right_melee_time)
			flex += (0.23 * load - 0.48 * drive) * (1.0 - recover)
		var pose := rest * Quaternion(Vector3.RIGHT, flex)
		if _invoke_weight > 0.0:
			pose = pose.slerp(skeleton.get_bone_pose_rotation(joint), _invoke_weight)
		skeleton.set_bone_pose_rotation(joint, pose)

	func _balance_ulna_roll(arm: int) -> void:
		if not bare_claws:
			super._balance_ulna_roll(arm)

	func _wrap_melee_fingers() -> void:
		# Keep the fingers keyed by the clip; don't close them around air.
		if not bare_claws:
			super._wrap_melee_fingers()

	func _update_hand_contacts() -> void:
		# Finish the rake on the creature's actual talon, not on the invisible
		# sword whose clip it borrowed. Swing the forearm and hand together:
		# no extra axial twist or length is written into the wrist joint.
		if bare_claws and has_melee("right") and _talon_joint >= 0:
			var cut := _melee_window("right")
			var t := _right_melee_time
			var reach := smoothstep(cut.x * 0.7, cut.x + (cut.y - cut.x) * 0.32, t) * (1.0 - smoothstep(cut.y, _right_melee_duration, t))
			if reach > 0.001:
				var forearm := _bone_world(_arms[1][1])
				var ray := (talon_position() - forearm.origin).normalized()
				var aim := (-global_basis.z + Vector3.UP * tan(_contact_pitch)).normalized()
				var arc := _arc(ray, aim)
				var angle := arc.get_angle()
				# A modest hinge correction only: retain the authored sweep, even
				# if this particular claw curls back toward the shoulder.
				var axis := Vector3(arc.x, arc.y, arc.z)
				if angle > 0.001 and axis.length_squared() > 1.0e-12:
					forearm.basis = Basis(axis.normalized(), minf(angle, 0.24) * reach) * forearm.basis
					_set_bone_world(_arms[1][1], forearm)
		# Diagonals already solve a parent-space trajectory from the captured
		# wrist and elbow. Never reapply local rotations over that solved arm.
		if _entry_share < 1.0 and has_melee("right") and not is_diagonal_swing("right") and not _swing_entry.is_empty():
			# Inertialize a *fixed* rotation error measured on the first solved
			# frame. Re-slerping the old arm to a moving target switches arcs as
			# that pair crosses 180 degrees, even when both poses are smooth.
			# Fade the hand separately in world space: the two upstream hinge
			# fades must not wind another half-turn into a metre of blade.
			for side in 2:
				var wrist := _arms[side][2]
				var hand_goal := _bone_world(wrist).basis.get_rotation_quaternion()
				for joint in 3:
					var idx := _arms[side][joint]
					var slot := side * 3 + joint
					var goal := hand_goal if joint == 2 else skeleton.get_bone_pose_rotation(idx)
					var settled: Quaternion
					if _entry_share <= 0.0:
						# Packet and view clocks can both request the initial sample.
						# Neither has progressed the chamber, so preserve the actual
						# carry until the first advancing sample measures its offset.
						settled = _swing_entry[slot]
					else:
						if _capture_entry_delta:
							_swing_offset[slot] = (_swing_entry[slot] * goal.inverse()).normalized()
						settled = _swing_offset[slot].slerp(Quaternion.IDENTITY, _entry_share) * goal
					if joint == 2:
						var frame := _bone_world(wrist)
						frame.basis = Basis(settled).scaled_local(frame.basis.get_scale())
						_set_bone_world(wrist, frame)
					else:
						skeleton.set_bone_pose_rotation(idx, settled)
			if _entry_share > 0.0:
				_capture_entry_delta = false
		super._update_hand_contacts()

	# Every pose reaches this hook after the directional cut and guard solves,
	# but before floor placement. The cut hook itself is diagonal-only; neither
	# a settling guard nor a straight thrust passes through it.
	func _apply_hit_react_pose() -> void:
		super._apply_hit_react_pose()
		if phase == "READY" and _grounded and not _blocking and _invoke_weight <= 0.0 and not swings_two_handed() and absf(_stance_angle) > 0.001:
			var hips_turn := _bone_world(_bones.pelvis)
			var chest := _bone_world(_bones.spine_01)
			hips_turn.basis = Basis(Vector3.UP, _stance_angle) * hips_turn.basis
			_set_bone_world(_bones.pelvis, hips_turn)
			var lifted := _bone_world(_bones.spine_01)
			lifted.basis = chest.basis
			_set_bone_world(_bones.spine_01, lifted)
		if _invoke_weight > 0.0 or has_melee("right"):
			# Share elevation between the rib cage and gaze, not the wrist.
			var effort := _invoke_weight
			if has_melee("right"):
				var p := melee_progress_for("right")
				effort = smoothstep(0.0, 0.35, p) * (1.0 - smoothstep(0.72, 1.0, p))
				if not is_diagonal_swing("right"):
					# The shoulder opens before a thrust/chop; ribs drive through it
					# and the head counterturns so the eyes keep the committed line.
					var window := _melee_window("right")
					var load := smoothstep(0.0, window.x, _right_melee_time)
					var drive := smoothstep(window.x, window.y, _right_melee_time)
					var yaw := (0.15 * load - 0.35 * drive) * (1.0 - smoothstep(window.y, _right_melee_duration, _right_melee_time))
					var rib := _bone_world(_bones.spine_02)
					rib.basis = Basis(Vector3.UP, yaw) * rib.basis
					_set_bone_world(_bones.spine_02, rib)
					var gaze := _bone_world(_bones.Head)
					gaze.basis = Basis(Vector3.UP, -0.72 * yaw) * gaze.basis
					_set_bone_world(_bones.Head, gaze)
			var pitch := clampf(_contact_pitch, -0.80, 0.80) * effort
			if absf(pitch) > 0.001:
				var spine := _bone_world(_bones.spine_01)
				spine.basis = Basis(global_basis.x, pitch * 0.65) * spine.basis
				_set_bone_world(_bones.spine_01, spine)
				var head := _bone_world(_bones.Head)
				head.basis = Basis(global_basis.x, pitch * 0.25) * head.basis
				_set_bone_world(_bones.Head, head)
		if _guard_release > 0.0:
			if phase == "READY" and _hit_react <= 0.0 and not _blocking and _grounded:
				var weight := smoothstep(0.0, 1.0, _guard_release)
				for side in 2:
					for joint in 3:
						var bone: int = _arms[side][joint]
						var authored := skeleton.get_bone_pose_rotation(bone)
						skeleton.set_bone_pose_rotation(bone, authored.slerp(_guard_exit[side * 3 + joint], weight))
			else:
				_guard_release = 0.0 # Never cover a real flinch or the next windup.
		if not has_melee("right") or _right_variant != "stab" or not _grounded or _crouch_amount > 0.01:
			return
		# A standing thrust steps off the rear foot; when the lunge already
		# travels, the actual moving gait owns the step. Never move the root.
		var plant := 1.0 - smoothstep(0.10, 0.65, _filtered_travel.length())
		if plant <= 0.0:
			return
		var progress := melee_progress_for("right")
		var step := smoothstep(0.14, 0.50, progress) * (1.0 - smoothstep(0.65, 1.0, progress))
		var left := _bone_world(_legs[0][2])
		var rear := _bone_world(_legs[1][2])
		var hips := _bone_world(_bones.pelvis)
		var reach := -global_basis.z * (step * _looks_height * plant)
		hips.origin += reach * 0.055
		_set_bone_world(_bones.pelvis, hips)
		var lift := sin(step * PI) * 0.035 * _looks_height * plant
		_solve_limb(_legs[0], left.origin + reach * 0.16 + Vector3.UP * lift, left.basis)
		_solve_limb(_legs[1], rear.origin, rear.basis)


var mob_id := "hell_goat"
var profile: Dictionary = {}
var _rank_size := 1.0

## Whether this body wears the warband's rig, and the species whose skin it is.
var _fitted := false
var _species := ""
var _spec: Dictionary = {}
## The rig wearing the skin.
var _rig
## The state machine's own answer, kept for the fitted path's edge detection.
var _state := ""
var _state_time := 0.0
## Render budget: the band the body is being presented in, whether it is close
## enough to pose every frame, and whether the culler has parked it.
var _band := -1
var _near := true
var _parked := false
## One read-only palette per source GLB. Watchers address the first mesh by
## slot; devils address materials across the creature by their authored names.
class SourcePalette:
	var slots: Array[StandardMaterial3D] = []
	var named: Dictionary[String, StandardMaterial3D] = {}

static var _palettes: Dictionary[String, SourcePalette] = {}

## Main-thread bookkeeping for imported resources, not instances. The queue is
## ordered by first use; one worker at a time leaves room for the rest of town.
class CrowdFiles:
	static var held := {}
	static var queued: Dictionary[String, String] = {} # path -> type, insertion order
	static var active := ""
	static var declined := {}

	static func enqueue(path: String, hint: String) -> void:
		if path.is_empty() or held.has(path) or path == active or queued.has(path) or declined.has(path):
			return
		queued[path] = hint

	static func poll() -> void:
		if not active.is_empty():
			var status := ResourceLoader.load_threaded_get_status(active)
			if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				return
			_collect(status)
		if queued.is_empty():
			return
		for path in queued:
			active = path
			break
		var hint: String = queued[active]
		queued.erase(active)
		# Another reader (e.g. a native forest mob) may already own this GLB.
		var cached := ResourceLoader.get_cached_ref(active)
		if cached != null:
			held[active] = cached
			active = ""
		elif ResourceLoader.load_threaded_request(active, hint) != OK:
			_decline()
		else:
			# This cache survives scene changes. The root, not the current field,
			# owns the last chance to release a threaded ticket at application exit.
			var root := (Engine.get_main_loop() as SceneTree).root
			if not root.tree_exiting.is_connected(_finish_pending):
				root.tree_exiting.connect(_finish_pending, CONNECT_ONE_SHOT)

	static func _finish_pending() -> void:
		if not active.is_empty():
			ResourceLoader.load_threaded_get(active)
			active = ""

	static func _collect(status: int) -> void:
		# A failed request still has a threaded ticket to release; an invalid one
		# does not. Never call get on a progressing request from poll().
		if status != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			var result := ResourceLoader.load_threaded_get(active)
			if result != null:
				held[active] = result
				active = ""
				return
		_decline()

	static func _decline() -> void:
		push_warning("Could not prefetch crowd resource: " + active)
		declined[active] = true
		active = ""

	static func take(path: String, hint: String) -> Resource:
		if path.is_empty():
			return null
		if path == active:
			# Demand only: join this body's ticket, not the rest of the queue.
			_collect(ResourceLoader.load_threaded_get_status(path))
		if not held.has(path):
			queued.erase(path)
			# A declined prefetch gets one ordinary load on actual use, never in
			# poll. Cache even a null demand result so broken files cannot loop.
			held[path] = ResourceLoader.load(path, hint)
		return held[path]

var _data: Dictionary
var _instance: Node3D
var _player: AnimationPlayer
var _skeleton: Skeleton3D
var _head_bone := -1
var _strike_bone := -1
var _clip := ""
var _speed := 0.0
var _grounded := true
var _native_neck := -1
var _native_reverse := false
var _native_entry: Array[Transform3D] = []
var _attack_playing := false
var _combat_state := ""
var _combat_time := 0.0
var _last_state := ""
var _hit_playing := false
var _hit_time := 0.0
var _hit_duration := 0.5
var _dead := false
var _hover_time := 0.0
## The named swing the next windup plays ("" is the body's single attack).
var _attack := ""
## The stance the controller asked for: a held guard, a crouched rest.
var _blocking := false
var _crouched := false
## The per-body paint. Every surface material is duplicated for this instance in
## `_tune_materials`, so tinting one warden cannot repaint the one beside it.
var _tint := Color.WHITE
var _paint: Array[StandardMaterial3D] = []
var _paint_base: Array[Color] = []
## The catalog piece in the hand, the bone attachment that follows the hand and
## the fitted grip under it.
## The swing the sampler lays over the clip. The mobset's attack clips raise the
## weapon arm and then hold it up: played straight they read as a statue with a
## club over its head, and the piece in the hand never travels. So the sampler
## owns the arc - a cock-back through the windup, a fast whip that peaks on the
## frame the blow lands, and a settle through the recovery - applied on top of
## whatever the clip did, on the same clock the damage uses.
##
## Axes are bone-local, measured on the warden's rig: `clavicle_r` +Y lifts the
## arm overhead, +X drops it forward, +Z crosses it behind the body.
const SWING_COCK := {
	"clavicle_r": Vector3(0.0, -60.0, -60.0),
	"upperarm_r": Vector3(0.0, 0.0, -60.0),
	"lowerarm_r": Vector3(-10.0, 0.0, 0.0),
	"hand_r": Vector3(-40.0, 0.0, 40.0),
	"spine_02": Vector3(0.0, 0.0, 10.0),
	"spine_03": Vector3(0.0, 0.0, 14.0),
}
const SWING_THROUGH := {
	"clavicle_r": Vector3(-70.0, 10.0, 30.0),
	"upperarm_r": Vector3(30.0, 0.0, 40.0),
	"lowerarm_r": Vector3(18.0, 0.0, 0.0),
	"hand_r": Vector3(60.0, 0.0, -24.0),
	"spine_02": Vector3(0.0, 0.0, -14.0),
	"spine_03": Vector3(0.0, 0.0, -18.0),
}
## How far into the strike state the blow lands. The mob resolves its damage at
## 34% of the strike window, and the weapon is at full extension on that frame.
const SWING_IMPACT_SHARE := 0.34
## How far past the through pose the follow-through carries the arm before it
## settles: a swing that stops dead on the target reads as a pose, not a blow.
const SWING_OVERSHOOT := 0.18
## The rest pose every other table is interpolated against.
const ZERO_SWING := {}

var _held_item := ""
var _held: Node3D
var _hold: BoneAttachment3D
var _grip: Node3D
var _grip_scale := 1.0
var _swing_bones: Dictionary = {}
## The pose each swing bone had when the windup opened. The arc is authored on
## top of that snapshot and *replaces* the clip's own arm pose while the swing
## runs: the mobset's attack clips raise the arm and hold it, so adding to them
## pushed the arm past vertical and the club dropped during the windup instead of
## travelling on the strike.
var _swing_base: Dictionary = {}


func _ready() -> void:
	var spec := _fitted_spec()
	if not spec.is_empty():
		_build_fitted(spec)
		return
	_build_sampler()


## The species this body wears on the warband's rig, or `{}` for a body that
## keeps its imported creature.
func _fitted_spec() -> Dictionary:
	if not SPECIES.has(str(mob_id)):
		return {}
	return SPECIES[str(mob_id)] as Dictionary


## The imported creature, sampled on its own clips. Every devil that has no
## fitted skin of its own - and every mobset that inherits this node - lands here.
func _build_sampler() -> void:
	var scenes := _scenes()
	if not scenes.has(mob_id):
		push_error("Unknown mob: " + mob_id)
		return
	_data = _data_table()[mob_id]
	# The weapon models are authored for a ranger's palm; a body whose hand is
	# bigger says so in its own entry rather than every call passing it in.
	_grip_scale = maxf(0.1, float(_data.get("grip_scale", 1.0)))
	var packed: PackedScene = resident(str(scenes[mob_id]))
	if packed == null:
		push_error("Missing mob scene: " + str(scenes[mob_id]))
		return
	_instance = packed.instantiate()
	add_child(_instance)
	_player = _instance.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_skeleton = _instance.find_child("Skeleton3D", true, false) as Skeleton3D
	if _player == null or _skeleton == null:
		push_error("Mob visual is missing its AnimationPlayer or Skeleton3D: " + mob_id)
		return
	_head_bone = _skeleton.find_bone("head")
	_native_neck = _skeleton.find_bone("neck_01")
	if _native_neck < 0:
		_native_neck = _head_bone
	# The swing's own bones, resolved once: a body whose rig names none of them
	# simply gets the clip it always had.
	for key in SWING_COCK:
		var index := _skeleton.find_bone(str(key))
		if index >= 0:
			_swing_bones[str(key)] = index
	# The overlay has to land after the AnimationPlayer has written this frame's
	# pose, or the clip erases it: a later process priority is later in the frame.
	process_priority = 20
	# The beast's attack is a wolf bite, not a paw swipe.
	_strike_bone = _skeleton.find_bone("hand_r")
	if _strike_bone < 0:
		_strike_bone = _skeleton.find_bone("jaw")
	if _strike_bone < 0:
		_strike_bone = _head_bone
	for key in ["idle", "walk", "run", "attack", "hit", "death"]:
		if key == "hit" and not _data.has("hit"):
			continue # The wolf authors no hit take; never alias a different animation.
		if not _player.has_animation(str(_data[key])):
			push_error("Mob visual is missing clip %s for %s" % [_data[key], mob_id])
			return
	for key in ["idle", "walk", "run"]:
		_player.get_animation(str(_data[key])).loop_mode = Animation.LOOP_LINEAR
	for key in ["attack", "hit", "death"]:
		if _data.has(key):
			_player.get_animation(str(_data[key])).loop_mode = Animation.LOOP_NONE
	# The optional vocabulary: a body that authors several swings, a guard, a
	# stagger or a crouch names them in its own table entry. A body that names
	# none - the Hell beast, the stalker, the root - stays the single-swing mob it
	# always was, and the loop semantics are set here because the importer does
	# not carry them.
	for name in attack_names():
		if has_clip(attack_clip(name)):
			_player.get_animation(attack_clip(name)).loop_mode = Animation.LOOP_NONE
	for clip in [block_clip(), crouch_clip()]:
		if has_clip(clip):
			_player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	if has_clip(stagger_clip()):
		_player.get_animation(stagger_clip()).loop_mode = Animation.LOOP_NONE
	if _data.has("hit"):
		_hit_duration = _player.get_animation(str(_data["hit"])).length
	_clip = str(_data["idle"])
	_player.play(_clip, 0.0)
	_player.speed_scale = 1.0
	_tune_materials()


## Virtual so a second mobset reuses this sampler instead of forking it:
## scripts/forest_mob_visual.gd overrides both tables.
func _scenes() -> Dictionary:
	return SCENES


func _data_table() -> Dictionary:
	return DATA


## Used by native skeleton/clip readers and fitted material-source readers.
static func resident(path: String) -> PackedScene:
	return CrowdFiles.take(path, "PackedScene") as PackedScene


static func warm_fitted(spec: Dictionary) -> void:
	CrowdFiles.enqueue(str(spec.skin), "PackedScene")
	CrowdFiles.enqueue(str(spec.materials), "PackedScene")
	var fur: Dictionary = spec.get("fur", {})
	for key in ["albedo", "normal"]:
		if fur.has(key):
			CrowdFiles.enqueue(str(fur[key]), "Texture2D")


static func warm_native(path: String) -> void:
	CrowdFiles.enqueue(path, "PackedScene")


static func poll() -> void:
	CrowdFiles.poll()


## Unique files still queued or in flight, not the number of bodies or species.
static func waiting() -> int:
	return CrowdFiles.queued.size() + int(not CrowdFiles.active.is_empty())


# --- the fitted body --------------------------------------------------------

## Build the body on the warband's rig: the ranger's 65 bones and authored
## library, the creature's own mesh fitted onto that skeleton as a skin, and the
## same distance budget every other rig in the wood lives on.
func _build_fitted(spec: Dictionary) -> void:
	_fitted = true
	_species = str(mob_id)
	_spec = spec
	_data = _data_table().get(mob_id, {})
	_rig = FittedRig.new()
	_rig.configure_gait(float(profile.get("walk_speed", _data.walk_speed)),
		float(profile.get("run_speed", _data.run_speed)), float(_data.run_threshold), get_instance_id())
	_rig.name = "DevilRig"
	# One facing, one quarry: the mob turns this body itself, and the walk cycle
	# may pose the legs but must not snap it onto its velocity while it circles.
	_rig.heading_locked = true
	# Nothing is built in the hand up front: a devil carries nothing, and the one
	# piece the rig needs to open a cut is made on demand (`_dress_claws`).
	_rig.sparse_props = true
	# Its pose is only ever looked at - the brain owns the blows - so the rig may
	# pose on the drawn frame, and more coarsely where the camera cannot see it.
	_rig.view_paced = true
	_rig.body_skin = {"path": str(spec.get("skin", "")),
		"node": str(spec.get("node", "DevilSkin")), "height": fit_scale()}
	add_child(_rig)
	_rig.fit_contacts(_species)
	_dress_skin()
	_dress_claws()


## Whether this body wears the warband's rig rather than its imported creature.
func is_fitted() -> bool:
	return _fitted


## The measured fit scale of the skin this body wears: the creature's neck height
## over the ranger's. The rig stands at that scale, so it is also the number every
## measurement taken off the body multiplies by.
func fit_scale() -> float:
	return float(_spec.get("fit", 1.0))


## The height the body is drawn at, relative to the authored ranger rig.
func drawn_height() -> float:
	return _rig.body_scale() if is_instance_valid(_rig) else fit_scale()


func set_rank_size(size: float) -> void:
	_rank_size = size
	if _fitted:
		_rig.set_body_height(fit_scale() * size)
	else:
		# Scale the sampler, not the gameplay root or a bone's rest transform.
		scale = Vector3.ONE * size


func rank_chest_position() -> Vector3:
	if _fitted:
		return _rig._chest.global_position
	var chest := _skeleton.find_bone("chest")
	if chest >= 0:
		return _skeleton.to_global(_skeleton.get_bone_global_pose(chest).origin)
	return global_position + Vector3.UP * float(profile.aim)


## Every surface of the skin wears the creature's own material, copied so this
## body's paint is its own. A skin ships no images: the PBR atlases come from the
## creature's shipped GLB, matched by the material names the fit tool carried
## across. The goat's undercoat tile only replaces the skin, not the guard hairs.
func _dress_skin() -> void:
	_paint.clear()
	_paint_base.clear()
	if not is_instance_valid(_rig):
		return
	var sources := source_palette(str(_spec.materials)).named
	var fur: Dictionary = _spec.get("fur", {})
	for mesh in _rig.skin_meshes():
		if mesh == null or mesh.mesh == null:
			continue
		for surface in mesh.mesh.get_surface_count():
			var named := mesh.mesh.surface_get_material(surface) as StandardMaterial3D
			var key := named.resource_name if named != null else ""
			var source: StandardMaterial3D = sources.get(key, named)
			if source == null:
				continue
			var tuned := source.duplicate() as StandardMaterial3D
			if tuned == null:
				continue
			tuned.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			if not fur.is_empty() and str(fur.get("material", "")) == key:
				_dress_fur(tuned, fur)
			_balance_devil_surface(tuned, key)
			mesh.set_surface_override_material(surface, tuned)
			_paint.append(tuned)
			_paint_base.append(tuned.albedo_color)
			tuned.albedo_color *= _tint


## The pigments are already in the maps. Scale the diffuse response rather
## than adding light to the shaded side. In particular the goat's occupied
## skull texels are around 14/255, almost the same as the strand tile (13/255).
## Separate worn skull, ridged horn and charcoal coat; sockets stay untouched.
static func _balance_devil_surface(mat: StandardMaterial3D, key: String) -> void:
	match key:
		"Skin_HellGoat": mat.albedo_color *= Color(3.7, 3.6, 3.45)
		"Bone_HellGoat": mat.albedo_color *= Color(9.8, 9.1, 8.2)
		"Horn_HellGoat": mat.albedo_color *= Color(6.8, 6.55, 6.30)
		"Stone_Gargoyle": mat.albedo_color *= Color(1.65, 1.68, 1.75)
		"HornStone_Gargoyle": mat.albedo_color *= Color(2.25, 2.15, 2.08)
		"Fur_Beast": mat.albedo_color *= Color(1.6, 1.58, 1.54)
		"Skin_Succubus", "Skin_Spawn": mat.albedo_color *= Color(1.1, 1.12, 1.15)
		"Membrane_Succubus": mat.albedo_color *= Color(1.95, 2.7, 2.55)
		"Leather_Succubus", "Leather_Spawn": mat.albedo_color *= Color(1.46, 1.8, 1.8)
		"Cloth_Spawn": mat.albedo_color *= Color(2.05, 2.2, 2.25)
		"Horn_Succubus", "Horn_Spawn", "Horn_Beast": mat.albedo_color *= Color(1.30, 1.32, 1.36)
		"Metal_Spawn":
			mat.albedo_color = Color(0.48, 0.45, 0.42)
			mat.metallic = 0.60 # Oxidised iron keeps some diffuse response in the cave.
	if mat.emission_enabled:
		mat.emission_energy_multiplier = 0.72


## The coat: a tiling strand tile where the body's atlas used to be, with hair's
## roughness and no metallic push, so the hide reads as black fur rather than a
## black plastic shell. The relief is the tile's own normal map, and the atlas's
## vertex tint is turned off - the coat is the tile's colour, not the old one's.
func _dress_fur(tuned: StandardMaterial3D, fur: Dictionary) -> void:
	tuned.albedo_color = Color.WHITE
	tuned.albedo_texture = _tile(str(fur.get("albedo", "")))
	tuned.vertex_color_use_as_albedo = false
	tuned.vertex_color_is_srgb = false
	tuned.metallic = 0.0
	tuned.metallic_specular = float(fur.get("specular", 0.22))
	tuned.roughness = float(fur.get("roughness", 0.88))
	var normal := _tile(str(fur.get("normal", "")))
	if normal != null:
		tuned.normal_enabled = true
		tuned.normal_texture = normal
		tuned.normal_scale = 0.8
	var tiles := maxf(1.0, float(fur.get("tiles", 1.0)))
	tuned.uv1_scale = Vector3(tiles, tiles, 1.0)


## Shared imported texture; use the same ticket as the town prefetched.
static func _tile(path: String) -> Texture2D:
	return CrowdFiles.take(path, "Texture2D") as Texture2D


## Read the imported mesh and active-material precedence from the packed scene
## state. No temporary creature, skeleton, animation player or render instances.
static func source_palette(path: String) -> SourcePalette:
	if _palettes.has(path):
		return _palettes[path]
	var palette := SourcePalette.new()
	_palettes[path] = palette
	var packed := resident(path)
	if packed == null:
		return palette
	var state := packed.get_state()
	var first_mesh := true
	for node in state.get_node_count():
		if state.get_node_type(node) != &"MeshInstance3D":
			continue
		var mesh: Mesh
		var whole: Material
		var surfaces: Dictionary[int, Material] = {}
		for prop in state.get_node_property_count(node):
			var key := String(state.get_node_property_name(node, prop))
			if key == "mesh":
				mesh = state.get_node_property_value(node, prop) as Mesh
			elif key == "material_override":
				whole = state.get_node_property_value(node, prop) as Material
			elif key.begins_with("surface_material_override/"):
				surfaces[int(key.get_slice("/", 1))] = state.get_node_property_value(node, prop) as Material
		if mesh != null:
			for slot in mesh.get_surface_count():
				var active := whole
				if active == null:
					active = surfaces.get(slot)
				if active == null:
					active = mesh.surface_get_material(slot)
				var mat := active as StandardMaterial3D
				if first_mesh:
					palette.slots.append(mat)
				if mat != null and not mat.resource_name.is_empty():
					palette.named[mat.resource_name] = mat
		first_mesh = false
	return palette


# --- the claw in the hand ---------------------------------------------------

## The claw stance: hands empty and the body still able to cut. `Archer` opens a
## melee only for a hand that carries a piece, so the lightest sword is built and
## kept out of every render pass: the arm solves the authored overhead - which on
## an empty hand is the slam a devil attacks with - and nothing is drawn. A
## devil's fist is its weapon; nothing here deals or takes a point of damage.
func _dress_claws() -> void:
	if not is_instance_valid(_rig):
		return
	_rig.bare_claws = true
	_rig.set_staff(0, false)
	_rig.set_off_focus("", 0, false)
	_rig.set_off_weapon("", 0, false)
	_rig.set_shield(false)
	_rig.set_sword(0)
	_rig.set_weapon("sword")
	_set_drawn(_rig.active_sword, false)


## The piece in the hand when one is asked for: the catalog model through the
## rig's own weapon slots, so it is gripped by the hand bones and follows every
## clip. `""` is the claw stance.
func _dress_weapon() -> void:
	if not is_instance_valid(_rig):
		return
	var item: Dictionary = Catalog.ITEMS.get(_held_item, {})
	var kind := str(item.get("kind", ""))
	if kind.is_empty():
		_dress_claws()
		return
	_rig.bare_claws = false
	var index := int(item.get("index", 0))
	_rig.set_staff(0, false)
	_rig.set_off_focus("", 0, false)
	_rig.set_off_weapon("", 0, false)
	_rig.set_shield(false)
	match kind:
		"sword":
			_rig.set_sword(index)
			_rig.set_weapon("sword")
			_set_drawn(_rig.active_sword, true)
		"dagger":
			_rig.set_dagger_index(index)
			_rig.set_weapon("dagger")
			_set_drawn(_rig.active_dagger, true)
		"bow":
			_rig.set_bow(index)
			_rig.set_weapon("bow")
			_set_drawn(_rig.active_bow, true)
		_:
			_dress_claws()


## Whether a piece of kit is drawn. A hidden piece still solves, follows the hand
## and takes a stain; only the draw call goes away.
func _set_drawn(node: Node3D, drawn: bool) -> void:
	if node == null or not is_instance_valid(node):
		return
	for child in node.find_children("*", "MeshInstance3D", true, false):
		(child as MeshInstance3D).layers = 1 if drawn else 0


## The rig clip a named swing plays, for whoever promises a scene it will be
## shown. A diagonal reuses the authored heavy clip (`Archer._melee_clip_for`).
func _clip_for(variant: String) -> String:
	if not is_instance_valid(_rig):
		return ""
	return str(_rig._melee_clip_for("right", variant).name)


# --- the fitted fight -------------------------------------------------------

## The states the rig answers, on the mob's own clock: a windup opens a swing, a
## stagger breaks one, and the rest is the rig finishing the arc it started.
func _fitted_combat(state: String, time: float) -> void:
	var previous := _state
	_state = state
	_state_time = time
	_combat_state = state
	_combat_time = time
	_rig.sample_invocation(state, time, profile)
	if _dead:
		return
	if state == "DEAD":
		die()
		return
	if state == "STAGGER":
		if previous != state:
			_flinch()
		return
	if not is_instance_valid(_rig):
		return
	if _rig.weapon == "bow":
		if state == "WINDUP" and previous != state:
			_rig.begin_draw()
		return
	if state == "WINDUP" or state == "STRIKE" or state == "RECOVER":
		_rig.sample_mob_melee(str(SWINGS.get(_attack, "overhead")), state, time,
			float(profile.get("effective_windup", profile.get("windup", 0.45))), float(profile.get("strike", 0.18)),
			float(profile.get("recover", 0.55)))
	elif previous in ["WINDUP", "STRIKE", "RECOVER"] and _rig.has_melee("right"):
		_rig.abort_melee("right")


## A real blow breaks the swing and the guard: the body takes the recoil instead
## of finishing the cut.
func _flinch() -> void:
	if not is_instance_valid(_rig):
		return
	_rig.cancel_draw()
	_rig.abort_melee("right")
	_rig.set_hit_react(FLINCH_SECONDS)


## A point in front of the body at chest height: what the rig's own aim solve
## turns the chest onto, so a devil holds its quarry instead of its walk
## direction.
func _forward_point() -> Vector3:
	var forward := -global_basis.z
	return global_position + forward * FRONT_RANGE + Vector3.UP * (CHEST_HEIGHT * drawn_height() + FRONT_RANGE * tan(float(profile.get("pose_pitch", 0.0))))


## Range budget, on the same bands every body in the wood uses: past
## `MobLod.ANIMATE_DISTANCE` the rig stops evaluating tracks, past
## `SHADOW_DISTANCE` it stops casting, and a parked body stops posing at all.
func _apply_clock() -> void:
	if not _fitted or not is_instance_valid(_rig) or _dead:
		return
	# A body that has not been banded yet is drawn at full detail, not ignored:
	# the last thing this node may do is leave a rig unposed because nobody has
	# measured it since it spawned.
	var band := maxi(_band, 0)
	_rig.set_physics_process(not _parked and band < 2)
	_rig.set_pose_stride(1 if _near else 2 if band <= 0 else MobLod.MID_FRAMES)
	_rig.set_shadow_casting(not _parked and band <= 0)


# --- the authored vocabulary ----------------------------------------------

## The swings this body authors, by name. Empty for a mob that has one swing:
## the table's single `attack` is then the whole of its vocabulary. A fitted body
## authors whatever the rig can cut with, because the rig is what swings it.
func attack_names() -> Array[String]:
	if _fitted:
		var swings: Array[String] = []
		for name in SWINGS.keys():
			swings.append(str(name))
		swings.sort()
		return swings
	var out: Array[String] = []
	for name in (_data.get("attacks", {}) as Dictionary).keys():
		out.append(str(name))
	out.sort()
	return out


## The clip a named swing plays, or "" when the body does not author it.
func attack_clip(name: String) -> String:
	if _fitted:
		return _clip_for(str(SWINGS[name])) if SWINGS.has(name) else ""
	var authored: Dictionary = _data.get("attacks", {})
	return str((authored.get(name, {}) as Dictionary).get("clip", ""))


## The guard loop this body holds, or "" when it has no guard of its own.
func block_clip() -> String:
	if _fitted:
		return "Sword_Block_Loop" if is_instance_valid(_rig) and _rig.sword_index == 2 \
			else "Sword_Block_Loop_OneHand"
	return str(_data.get("block", ""))


## The one-shot a heavy blow drives the body back onto. A mob with no stagger of
## its own takes the hit react: the same recoil, shorter. On the rig the recoil is
## a pose rather than a clip, so a fitted body names none.
func stagger_clip() -> String:
	if _fitted:
		return ""
	return str(_data.get("stagger", _data.get("hit", "")))


## The stance this body rests in, or "" when it never crouches.
func crouch_clip() -> String:
	if _fitted:
		return "Crouch_Idle_Loop"
	return str(_data.get("crouch", ""))


## Whether the imported player carries `clip` at all. The table promises the
## names; this is the asset keeping the promise. Playback falls back on its own,
## so nothing silent happens at runtime - the regression is what fails when a
## promised clip is not baked. A fitted body is answered by the rig's own library.
func has_clip(clip: String) -> bool:
	if _fitted:
		return is_instance_valid(_rig) and _rig.has_clip(clip)
	return _player != null and not clip.is_empty() and _player.has_animation(clip)


## Choose what the next windup plays: "" is the body's single authored attack,
## a name from `attack_names()` is one of several.
func set_attack(name: String) -> void:
	_attack = name


func current_attack() -> String:
	return _attack


## The stance the controller wants: a held guard and a crouched rest.
## `_select_locomotion` picks the authored clip for both, so a controller only
## says what the body is doing and the sampler decides how it looks. A fitted
## body is asked the same question and answers it on the rig: the authored guard
## loop, and a partial crouch rather than the full squat the ranger authors.
func set_poise(blocking: bool, crouched: bool) -> void:
	if blocking == _blocking and crouched == _crouched:
		return
	_blocking = blocking
	_crouched = crouched
	if _dead:
		return
	if _fitted:
		if not is_instance_valid(_rig):
			return
		_rig.set_blocking(blocking, -global_basis.z)
		_rig.set_cover(false, Vector3.ZERO,
			CROUCH_AMOUNT if crouched and not blocking else 0.0, false, Vector3.ZERO)
		return
	if _attack_playing or _hit_playing or _combat_state == "CAST":
		return
	_select_locomotion()


## The paint this body wears. Each instance owns duplicates of its surfaces, so a
## tint is the body's own and the body beside it keeps its colour.
func set_tint(tint: Color) -> void:
	_tint = tint
	for index in _paint.size():
		_paint[index].albedo_color = _paint_base[index] * tint


func tint() -> Color:
	return _tint


# --- the piece in the hand -------------------------------------------------

## Put a catalog piece in this body's right hand. The model is the one the
## warband holds - `Sword`/`Dagger`/`Bow` built from the catalog's own kind and
## index - hung off the hand bone so it follows every authored clip, and the
## physical bones the corpse becomes. `""` leaves the hand empty: on the
## imported path that is the arm hanging, and on the fitted path it is the claw
## stance the rig cuts with (`_dress_claws`).
func set_held_weapon(item_id: String) -> void:
	if item_id == _held_item:
		return
	_held_item = item_id
	if _fitted:
		_dress_weapon()
		return
	if _held != null and is_instance_valid(_held):
		_held.queue_free()
	_held = null
	if item_id.is_empty():
		return
	var item: Dictionary = Catalog.ITEMS.get(item_id, {})
	if item.is_empty():
		return
	var kind := str(item.get("kind", ""))
	var piece: Node3D = _weapon_node(kind, int(item.get("index", 0)))
	if piece == null:
		return
	var hand := _hand(kind)
	if hand == null:
		piece.queue_free()
		return
	hand.add_child(piece)
	piece.scale = Vector3.ONE * _grip_scale
	# A piece in a mob's hand is carried, not used: a bow is not nocked until it
	# is drawn, and nothing here draws one.
	if piece.has_method("set_arrow_visible"):
		piece.set_arrow_visible(false)
	_held = piece


## The catalog id the hand is actually holding, or "" when it is empty.
func held_item() -> String:
	if _fitted:
		return _held_item if _rig_holds_piece() else ""
	return _held_item if _held != null else ""


## Whether the rig is in the mode the catalog piece needs: a body told to hold a
## club is only holding it if the rig is carrying one.
func _rig_holds_piece() -> bool:
	if _held_item.is_empty() or not is_instance_valid(_rig):
		return false
	var item: Dictionary = Catalog.ITEMS.get(_held_item, {})
	var kind := str(item.get("kind", ""))
	match kind:
		"bow":
			return _rig.weapon == "bow"
		"dagger":
			return _rig.weapon == "dagger"
		"sword":
			return _rig.weapon == "sword"
	return false


func _weapon_node(kind: String, index: int) -> Node3D:
	match kind:
		"sword":
			var sword = Sword.new()
			sword.sword_kind = index
			sword.blade_length = float(Archer.SWORD_DATA[
				clampi(index, 0, Archer.SWORD_DATA.size() - 1)].length)
			return sword
		"dagger":
			var dagger = Dagger.new()
			dagger.dagger_kind = index
			dagger.blade_length = float(Archer.dagger_profile(index).length)
			return dagger
		"bow":
			var bow = Bow.new()
			bow.bow_kind = index
			bow.bow_length = float(Archer.BOW_DATA[
				clampi(index, 0, Archer.BOW_DATA.size() - 1)].length)
			bow.style = str(Archer.BOW_DATA[
				clampi(index, 0, Archer.BOW_DATA.size() - 1)].get("style", "bow"))
			return bow
	return null


## The hand bone's attachment and the grip under it, built on first use.
##
## A `BoneAttachment3D` rewrites its own transform from the bone every frame, so
## a rotation set on it is discarded: the grip therefore lives on a child. The
## attachment follows the hand (including the limp physical bones the corpse
## becomes) and the grip owns the rotation and offset that put a catalog piece -
## authored for the warband's socket, haft down its own -Z with the grip at the
## origin - into this creature's fist, aimed by its own table entry.
func _hand(kind: String) -> Node3D:
	if _grip == null or not is_instance_valid(_grip):
		if _skeleton == null or _strike_bone < 0:
			return null
		_hold = BoneAttachment3D.new()
		_hold.name = "HeldWeapon"
		_hold.bone_name = _skeleton.get_bone_name(_strike_bone)
		_skeleton.add_child(_hold)
		_grip = Node3D.new()
		_grip.name = "Grip"
		_hold.add_child(_grip)
	_apply_grip(kind)
	return _grip


## The grip the entry gives this kind of piece: the flat `grip_*` keys are every
## piece's, and `grips` overrides them per catalog kind - a bow's limbs are its
## own +Y, so it cannot share the aim that puts a club's haft down the fist.
func _apply_grip(kind: String) -> void:
	var override: Dictionary = (_data.get("grips", {}) as Dictionary).get(kind, {})
	_grip.position = override.get("offset", _data.get("grip_offset", Vector3.ZERO))
	var degrees: Vector3 = override.get("rotation", _data.get("grip_rotation", Vector3.ZERO))
	_grip.basis = Basis.from_euler(Vector3(deg_to_rad(degrees.x), deg_to_rad(degrees.y),
		deg_to_rad(degrees.z)), EULER_ORDER_XYZ)


## The swing the current windup plays, with its authored impact and length. A
## body with one attack falls back to its single entry, so nothing that never
## asked for a named swing changes.
func _attack_entry() -> Dictionary:
	var authored: Dictionary = _data.get("attacks", {})
	var entry: Dictionary = authored.get(_attack, {})
	if entry.is_empty() or not has_clip(str(entry.get("clip", ""))):
		return {"clip": _data["attack"], "duration": _data["duration"],
			"impact": _data["impact"]}
	return entry


func _block_target() -> String:
	return block_clip() if has_clip(block_clip()) else str(_data["idle"])


func _crouch_target() -> String:
	return crouch_clip() if has_clip(crouch_clip()) else str(_data["idle"])


func _stagger_target() -> String:
	return stagger_clip() if has_clip(stagger_clip()) else str(_data["hit"])


func _tune_materials() -> void:
	if _instance == null:
		return
	_paint.clear()
	_paint_base.clear()
	for mesh_instance in _instance.find_children("*", "MeshInstance3D", true, false):
		var node := mesh_instance as MeshInstance3D
		for surface in node.mesh.get_surface_count():
			var material := node.get_active_material(surface)
			if material is StandardMaterial3D:
				var tuned := (material as StandardMaterial3D).duplicate() as StandardMaterial3D
				if mob_id == "beast":
					_balance_devil_surface(tuned, material.resource_name)
				else: # Imported forest creatures keep their own tuning.
					tuned.emission_energy_multiplier = 1.35
				tuned.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
				var mat_name := tuned.resource_name.to_lower()
				var fleshy := mat_name.contains("skin") or mat_name.contains("membrane") \
						or mat_name.contains("fur") or mat_name.contains("flesh")
				if bool(_data.get("organic", false)) and fleshy \
						and RenderingServer.get_current_rendering_method() == "forward_plus":
					tuned.subsurf_scatter_enabled = true
					tuned.subsurf_scatter_strength = 0.06
				node.set_surface_override_material(surface, tuned)
				_paint.append(tuned)
				_paint_base.append(tuned.albedo_color)
				tuned.albedo_color *= _tint


## Range budget for this body: animation tracks stop past
## `MobLod.ANIMATE_DISTANCE`, the shadow pass past `MobLod.SHADOW_DISTANCE`.
## Called only when the band flips, never per frame.
func set_distance(distance: float) -> void:
	if _dead:
		return # LOD must neither park a collapse nor restart a pinned mixer.
	if not _fitted:
		MobLod.present(_instance, _player, distance)
		return
	var band := MobLod.band(distance)
	var near := distance <= MobLod.POSE_NEAR
	if band == _band and near == _near:
		return
	_band = band
	_near = near
	_apply_clock()


## Parked by the culler: the body is hidden and parked, so the rig must stop
## posing too - an invisible rig that keeps sampling tracks costs the same as a
## visible one.
func set_parked(parked: bool) -> void:
	if parked == _parked:
		return
	_parked = parked
	_apply_clock()


func set_support_normal(normal: Vector3) -> void:
	if _fitted:
		_rig.set_support_normal(normal)


func set_motion(velocity: Vector3, grounded: bool) -> void:
	if _fitted:
		if not is_instance_valid(_rig):
			return
		# A view-paced rig poses from the drawn frame, after this tick, so its
		# turn is taken there (`Archer._process`).
		_rig.aim_at(_forward_point(), not _rig.view_paced)
		_rig.set_locomotion(velocity, grounded)
		return
	# Imported clip speeds are authored in unscaled metres per second.
	_speed = Vector2(velocity.x, velocity.z).length() / _rank_size
	_grounded = grounded
	if _speed > MOVE_THRESHOLD:
		var along := -global_basis.z.normalized().dot(velocity) / (_speed * _rank_size)
		_native_reverse = along < (0.12 if _native_reverse else -0.12)


func set_combat(state: String, time: float) -> void:
	if _fitted:
		_fitted_combat(state, time)
		return
	if _player == null:
		return
	var previous := _last_state
	_last_state = state
	_combat_state = state
	_combat_time = time
	if _dead:
		return
	if state == "DEAD":
		die()
		return
	if state == "CAST":
		# The creature authors its own brace, jaw and neck. Use its load in
		# place of a human spell take; don't plant a quadruped on two legs.
		_hit_playing = false
		_attack_playing = false
		_clip = str(_data.attack)
		if previous != "CAST":
			_start_native_take()
		_player.speed_scale = 0.0
		return
	if state == "STAGGER":
		if previous != "STAGGER":
			_attack_playing = false
			_hit_playing = true
			_hit_time = 0.0
			_clip = _stagger_target()
			_hit_duration = _player.get_animation(_clip).length
			_player.speed_scale = 1.0
			_player.play(_clip, 0.06)
		return
	if state in ["WINDUP", "STRIKE", "RECOVER"]:
		if _hit_playing:
			_hit_playing = false
		if not _attack_playing or _clip != str(_attack_entry()["clip"]):
			_attack_playing = true
			_clip = str(_attack_entry()["clip"])
			_player.speed_scale = 0.0 # Only _seek_attack owns the attack sample.
			_start_native_take()
			_snapshot_swing_base()
		return
	if _attack_playing:
		_attack_playing = false
	_select_locomotion()


func _start_native_take() -> void:
	# seek() supplies the action time; a speed-zero mixer cannot age its
	# normal crossfade. Blend the actual entry pose over the first few ticks.
	_native_entry.resize(_skeleton.get_bone_count())
	for joint in _native_entry.size():
		_native_entry[joint] = _skeleton.get_bone_pose(joint)
	_player.play(_clip, 0.0)


func _blend_native_entry(w: float) -> void:
	if _native_entry.is_empty():
		return
	if w >= 1.0:
		_native_entry.clear()
		return
	for joint in _native_entry.size():
		_skeleton.set_bone_pose(joint, _native_entry[joint].interpolate_with(_skeleton.get_bone_pose(joint), w))


func cast_origin() -> Vector3:
	if _fitted:
		_rig._update_pose(0.0)
		return _rig.bow_hand.global_position
	_animate(0.0)
	return strike_hand_position()


## One synchronous landmark solve on an authoritative payment. A skipped
## display frame can't leave the fang or held piece in last frame's chamber.
func refresh_strike_pose() -> void:
	if _fitted:
		_rig._update_pose(0.0)
	elif _attack_playing:
		_seek_attack()
		_apply_swing()


func die(direction: Vector3 = Vector3.ZERO) -> void:
	if _dead:
		return
	if _fitted:
		_dead = true
		_state = "DEAD"
		_blocking = false
		_crouched = false
		if is_instance_valid(_rig):
			_rig.enter_corpse_pose()
			Perf.begin("corpse.limp")
			CorpsePhysics.start_limp(_rig, direction)
			Perf.end()
		return
	if _player == null:
		return
	_dead = true
	_attack_playing = false
	_hit_playing = false
	# No authored collapse on this path: the imported player and the overlay
	# both release the frame the body was actually showing (including at LOD).
	set_process(false)
	_player.pause()
	CorpsePhysics.start_limp(self, direction)


func head_hitbox_center() -> Vector3:
	if _fitted:
		# The skull the rig is actually holding: the fit carries the creature's
		# head rigidly on the neck, so its bone is the hit zone.
		if is_instance_valid(_rig):
			return _rig.head_hitbox_center()
		return global_position + Vector3.UP * drawn_height()
	if _skeleton == null or _head_bone < 0:
		return global_position + Vector3(0.0, 1.0, 0.0)
	var pose := _skeleton.get_bone_global_pose(_head_bone)
	var offset: Vector3 = _data.get("head_offset", Vector3.ZERO)
	return _skeleton.global_transform * (pose.origin + pose.basis * offset)


func head_hit_profile() -> Vector2:
	var authored := Vector2(float(_data.get("head_radius", 0.25)),
		float(_data.get("head_half", 0.12)))
	if _fitted:
		# The zone is measured on the creature's own skull and the body is drawn at
		# the fit scale, so the zone is that measurement times it.
		return authored * drawn_height()
	return authored * _rank_size


## Skinned body the blood field measures: the imported GLB root owns the
## Skeleton3D and the skinned mesh, so stains are placed on the real cloth - and
## on the fitted path the creature's own cloth over the live skeleton.
func blood_anchor() -> Node3D:
	if _fitted:
		var root: Node3D = _rig.skin_root() if is_instance_valid(_rig) else null
		return root if root != null else self
	if is_instance_valid(_instance):
		return _instance
	return self


func contact_length() -> float:
	if _fitted:
		return _rig.contact_length(not _held_item.is_empty())
	# Rest-space forward extreme of the beast's jaw-bound tooth, not its tail.
	return 1.397 * _rank_size if mob_id == "beast" else 0.0


## The equipped blade or the actual end of the fitted talon that takes blood.
func strike_hand_position() -> Vector3:
	if _fitted:
		if not is_instance_valid(_rig):
			return global_position
		return _rig.talon_position() if _held_item.is_empty() else _rig.get_blade_tip("right")
	if _skeleton == null:
		return global_position
	var index := _strike_bone if _strike_bone >= 0 else _head_bone
	if index < 0:
		return global_position
	var point := Vector3(0.0, 0.3195, -0.0089) if mob_id == "beast" else Vector3.ZERO
	return _skeleton.global_transform * (_skeleton.get_bone_global_pose(index) * point)


func get_clip_name() -> String:
	if _fitted:
		return _rig.current_clip() if is_instance_valid(_rig) else ""
	return _clip


func is_dead() -> bool:
	return _dead


func _process(delta: float) -> void:
	# A fitted body is posed by its own rig on the drawn frame; the sampler below
	# is the only clock this node owns.
	if _fitted:
		return
	Perf.begin("mob.anim")
	_animate(delta)
	Perf.end()


func _animate(delta: float) -> void:
	if _dead or _player == null:
		return
	_hover_time += delta
	if _instance != null:
		var hover := float(_data.get("hover", 0.0))
		if hover > 0.0:
			var target_height := hover + sin(_hover_time * 2.2) * 0.025
			_instance.position.y = lerpf(_instance.position.y, target_height,
				minf(1.0, delta * 8.0))
	if _combat_state == "CAST":
		var progress := clampf(_combat_time / maxf(0.05, float(profile.get("cast_windup", 0.65))), 0.0, 1.0)
		_player.seek(float(_data.impact) * lerpf(0.12, 1.0, progress), true)
		if _native_neck >= 0:
			var neck := _skeleton.get_bone_global_pose(_native_neck)
			var axis := (_skeleton.global_basis.inverse() * global_basis.x).normalized()
			neck.basis = Basis(axis, float(profile.get("pose_pitch", 0.0)) * progress * 0.7) * neck.basis
			_skeleton.set_bone_global_pose(_native_neck, neck)
		_blend_native_entry(smoothstep(0.0, 0.09, _combat_time))
		return
	if _attack_playing:
		_seek_attack()
		_apply_swing()
		_blend_native_entry(smoothstep(0.0, 0.09, _combat_time) if _combat_state == "WINDUP" else 1.0)
		return
	if _hit_playing:
		_hit_time += delta
		if _hit_time >= _hit_duration:
			_hit_playing = false
			_select_locomotion()
		return
	_select_locomotion()


## The stance the arc is measured from: whatever pose the clip had on the frame
## the windup opened.
func _snapshot_swing_base() -> void:
	_swing_base.clear()
	if _attack.is_empty() or _held_item.is_empty() or _skeleton == null:
		return
	for bone_name in _swing_bones:
		var index := int(_swing_bones[bone_name])
		_swing_base[bone_name] = _skeleton.get_bone_pose_rotation(index)


## How far through the swing the body is: 0 at the start of the windup, 1 at the
## end of the recovery, with the impact on its own share of the strike window.
func _swing_phase() -> Dictionary:
	var windup := maxf(0.01, float(profile.get("effective_windup", profile.get("windup", 0.45))))
	var strike := maxf(0.01, float(profile.get("strike", 0.18)))
	var recover := maxf(0.01, float(profile.get("recover", 0.55)))
	var impact := windup + strike * SWING_IMPACT_SHARE
	var stagger_end := windup + strike
	var total := windup + strike + recover
	var elapsed := 0.0
	match _combat_state:
		"WINDUP":
			elapsed = minf(_combat_time, windup)
		"STRIKE":
			elapsed = windup + minf(_combat_time, strike)
		"RECOVER":
			elapsed = windup + strike + minf(_combat_time, recover)
		_:
			return {}
	return {"elapsed": elapsed, "windup": windup, "impact": impact,
		"stagger_end": stagger_end, "total": total}


## Where the weapon is on its arc: 0 is the stance the windup opened in, 1 is
## fully cocked, 2 is through the target, and the follow-through overshoots to
## `SWING_OVERSHOOT` before settling home.
func _swing_arc(phase: Dictionary) -> float:
	var elapsed := float(phase["elapsed"])
	var windup := float(phase["windup"])
	var impact := float(phase["impact"])
	var stagger_end := float(phase["stagger_end"])
	var total := float(phase["total"])
	if elapsed <= windup:
		return smoothstep(0.0, 1.0, clampf(elapsed / windup, 0.0, 1.0))
	if elapsed <= impact:
		# The whip is front-loaded: most of the arc is crossed in the first frames
		# of the strike window, so the piece is already coming down on the frame the
		# blow lands - a slow linear whip would still be at the cock when the damage
		# resolved, and the swing would read as happening after the hit.
		var share := clampf((elapsed - windup) / maxf(0.001, impact - windup), 0.0, 1.0)
		return 1.0 + pow(share, 0.45)
	if elapsed <= stagger_end:
		var share := clampf((elapsed - impact) / maxf(0.001, stagger_end - impact), 0.0, 1.0)
		return 2.0 + SWING_OVERSHOOT * share
	var settle := smoothstep(0.0, 1.0,
		clampf((elapsed - stagger_end) / maxf(0.01, total - stagger_end), 0.0, 1.0))
	return (2.0 + SWING_OVERSHOOT) * (1.0 - settle)


## Layer the cock-back, the whip and the follow-through over the clip: a body
## with the swing bones and a named attack arc gets one, the single-swing mobs keep
## their authored clip untouched.
func _apply_swing() -> void:
	if _attack.is_empty() or _held_item.is_empty() or _swing_bones.is_empty() or _skeleton == null:
		return
	var phase := _swing_phase()
	if phase.is_empty():
		return
	var arc := _swing_arc(phase)
	for bone_name in _swing_bones:
		var index := int(_swing_bones[bone_name])
		var cock: Vector3 = SWING_COCK.get(bone_name, Vector3.ZERO)
		var through: Vector3 = SWING_THROUGH.get(bone_name, Vector3.ZERO)
		var angles: Vector3
		if arc <= 1.0:
			angles = cock * arc
		elif arc <= 2.0:
			angles = cock.lerp(through, arc - 1.0)
		else:
			angles = through * (1.0 + (arc - 2.0))
		var base: Quaternion = _swing_base.get(bone_name,
			_skeleton.get_bone_pose_rotation(index))
		# Set, not add: the arc is the arm's whole pose for as long as the swing
		# lasts, so the clip cannot drag the club back up behind the head.
		var extra := Quaternion(Vector3.RIGHT, deg_to_rad(angles.x)) \
			* Quaternion(Vector3.UP, deg_to_rad(angles.y)) \
			* Quaternion(Vector3.BACK, deg_to_rad(angles.z))
		_skeleton.set_bone_pose_rotation(index, base * extra)


func _seek_attack() -> void:
	if profile.is_empty():
		return
	var entry := _attack_entry()
	var impact := float(entry.get("impact", 0.6))
	# The clip's own length is the timeline the strike pose is authored on, so a
	# short lunge and a long sweep each land on their own impact frame.
	var total := maxf(0.05, _player.get_animation(_clip).length)
	var windup := maxf(0.01, float(profile.get("effective_windup", profile.get("windup", 0.45))))
	var strike := maxf(0.05, float(profile.get("strike", 0.18)))
	var recover := maxf(0.05, float(profile.get("recover", 0.55)))
	var before := windup + strike * STRIKE_DAMAGE_SHARE
	var after := strike * (1.0 - STRIKE_DAMAGE_SHARE) + recover
	var elapsed := clampf(_combat_time, 0.0, windup)
	if _combat_state == "STRIKE":
		elapsed = windup + clampf(_combat_time, 0.0, strike)
	elif _combat_state == "RECOVER":
		elapsed = windup + strike + clampf(_combat_time, 0.0, recover)
	var t := impact * elapsed / before if elapsed <= before else impact + (total - impact) * (elapsed - before) / after
	_player.seek(clampf(t, 0.0, total), true)


func _select_locomotion() -> void:
	var target := str(_data["idle"])
	var rate := 1.0
	if _blocking:
		# The guard is a stance, not a step: the authored block loop holds while
		# the window is open, and the feet are the body's business.
		target = _block_target()
	elif _speed > MOVE_THRESHOLD:
		var mode := "run" if _speed >= float(_data.run_threshold) else "walk"
		target = str(_data[mode])
		rate = _gait_rate(mode, target)
	elif _crouched:
		target = _crouch_target()
	if _clip != target:
		var phase := -1.0
		if (_clip == _data.walk or _clip == _data.run) and (target == _data.walk or target == _data.run):
			phase = fposmod(_player.current_animation_position / _player.get_animation(_clip).length, 1.0)
		_clip = target
		_player.play(target, 0.18)
		if phase >= 0.0:
			_player.seek(phase * _player.get_animation(target).length, true)
	_player.speed_scale = rate


func _gait_rate(mode: String, clip: String) -> float:
	var duration := _player.get_animation(clip).length
	var stride := float(_data.get(mode + "_stride", float(_data[mode + "_speed"]) * duration))
	return _speed * duration * (-1.0 if _native_reverse else 1.0) / maxf(0.01, stride) if _grounded else 0.0
