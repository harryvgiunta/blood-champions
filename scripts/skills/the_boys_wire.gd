extends RefCounted
## One cast shares a generation, lifetime, origin and kit. Each live body adds
## only its formation index, pose, motion, health and active presentation bits.
## No nested player snapshots (or recursive summon payloads).
const Rules = preload("res://scripts/skills/skill_rules.gd")
const MinionImmolation = preload("res://scripts/skills/minion_immolation.gd")
const HEADER := 26
const ROW := 22
const PHASES := ["READY", "STRAFE", "STAGGER", "DRAWING", "HOLDING", "RELEASE", "RECOVER",
	"T_DRAW", "T_RELEASE", "T_RECOVER", "MELEE", "MELEE_L", "MELEE_DL", "MELEE_DR",
	"MELEE_ST", "MELEE_RI", "MELEE_HW", "ABILITY"]

static func encode(crew) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(HEADER + ROW * (crew.members.size() - crew.members.count(null)))
	data.encode_u16(0, crew.serial)
	data.encode_u16(2, ceili(crew.left * 100.0))
	var origin: Vector3 = crew.caster.global_position
	for k in 3: data.encode_float(4 + 4 * k, origin[k])
	var offset := HEADER
	for i in crew.members.size():
		var boy = crew.members[i]
		if boy == null: continue
		if offset == HEADER:
			data.encode_u32(16, boy.rig.packed_hand_kit)
			data.encode_u32(20, boy.rig.armor_bits())
			var sk_f := Rules.IDS.find(boy.skill_id)
			var sk_g := Rules.IDS.find(boy.skill_f_id)
			data[24] = 255 if sk_f < 0 else sk_f
			data[25] = 255 if sk_g < 0 else sk_g
		var pose: Dictionary = boy.rig.get_animation_state()
		var fx = boy.skill_effects
		data[offset] = i | (int(fx.hidden) << 4) | (int(fx.fly_left > 0.0) << 5) \
			| (int(fx.avatar_left > 0.0) << 6) | (int(boy.ember_edge.left > 0.0) << 7)
		var burning := boy.get_node_or_null(NodePath(MinionImmolation.NODE_NAME)) != null
		data[offset + 1] = (maxi(0, PHASES.find(pose.phase)) & 63) | (int(burning) << 6) | (int(boy.is_on_floor()) << 7)
		var relative: Vector3 = boy.global_position - origin
		for k in 3:
			data.encode_s16(offset + 2 + k * 2, roundi(relative[k] * 100.0))
			data.encode_s8(offset + 8 + k, clampi(roundi(boy.velocity[k] * 4.0), -127, 127))
		var aim: Vector3 = boy.get_aim_position().direction_to(pose.aim)
		data[offset + 11] = roundi(float(pose.yaw) * 256.0 / TAU) & 255
		data[offset + 12] = roundi(atan2(-aim.x, -aim.z) * 256.0 / TAU) & 255
		data.encode_s8(offset + 13, roundi(asin(clampf(aim.y, -1.0, 1.0)) * 80.0))
		data.encode_half(offset + 14, boy.health)
		data.encode_half(offset + 16, pose.time)
		# Paired melee borrows draw for packed integer milliseconds and variant.
		if boy.rig.weapon == "dual" and boy.rig.is_melee():
			data.encode_u16(offset + 18, int(pose.draw))
		else:
			data.encode_half(offset + 18, pose.draw)
		data.encode_s8(offset + 20, clampi(roundi(pose.release_draw * 32.0), -128, 127))
		data[offset + 21] = clampi(roundi(pose.release_charge * 32.0), 0, 255)
		offset += ROW
	return data

static func valid(data: Variant) -> bool:
	return data is PackedByteArray and data.size() >= HEADER + ROW \
		and data.size() <= HEADER + ROW * Rules.MAX_LEVEL and (data.size() - HEADER) % ROW == 0 \
		and (data[24] == 255 or data[24] < Rules.IDS.size()) \
		and (data[25] == 255 or data[25] < Rules.IDS.size())

static func decode(crew, data: PackedByteArray, tick: int) -> void:
	crew.left = data.decode_u16(2) * 0.01
	var origin := Vector3(data.decode_float(4), data.decode_float(8), data.decode_float(12))
	var present := 0
	for offset in range(HEADER, data.size(), ROW):
		var flags := data[offset]
		var i := flags & 15
		var phase := data[offset + 1] & 63
		var burning := bool(data[offset + 1] & 64)
		if i >= crew.members.size() or phase >= PHASES.size(): continue
		present |= 1 << i
		var position := origin
		var velocity := Vector3.ZERO
		for k in 3:
			position[k] += data.decode_s16(offset + 2 + k * 2) * 0.01
			velocity[k] = data.decode_s8(offset + 8 + k) * 0.25
		var boy = crew.members[i]
		if boy == null:
			boy = crew._body(i, position, data.decode_u32(16), data.decode_u32(20))
			boy.skill_id = "" if data[24] == 255 else Rules.IDS[data[24]]
			boy.skill_f_id = "" if data[25] == 255 else Rules.IDS[data[25]]
		boy.health = data.decode_half(offset + 14)
		var speed := Vector2(velocity.x, velocity.z).length()
		var pose := {"position": position, "velocity": velocity, "grounded": bool(data[offset + 1] & 128),
			"movement": "RUNNING" if speed > 6.0 else ("WALKING" if speed > 0.0 else "STANDING"), "progress": 1.0}
		boy._ingest_pose(pose, tick, [], false)
		boy._received_pose = true
		var anim: Dictionary = boy.rig.get_animation_state()
		anim.phase = PHASES[phase]
		anim.yaw = data[offset + 11] * TAU / 256.0
		var pitch := data.decode_s8(offset + 13) / 80.0
		var yaw := data[offset + 12] * TAU / 256.0
		anim.aim = boy.get_aim_position() + Vector3.FORWARD.rotated(Vector3.RIGHT, pitch).rotated(Vector3.UP, yaw) * 20.0
		anim.time = data.decode_half(offset + 16)
		anim.draw = data.decode_u16(offset + 18) if boy.rig.weapon == "dual" and anim.phase.begins_with("MELEE") \
			else data.decode_half(offset + 18)
		anim.release_draw = data.decode_s8(offset + 20) / 32.0
		anim.release_charge = data[offset + 21] / 32.0
		if anim.phase in ["RELEASE", "RECOVER"] and boy.rig.phase not in ["RELEASE", "RECOVER"]:
			# Capture the replica's actual bow sockets at the loose, not a second shot.
			var rig = boy.rig
			anim.release_raise = 1.0
			anim.release_grip = rig.to_local(rig.active_bow.global_position)
			anim.release_contact = rig.to_local(rig.string_hand.global_position)
			anim.release_rotation = (rig.global_basis.inverse() * rig.active_bow.global_basis).get_rotation_quaternion()
		if anim.phase == "ABILITY":
			boy.ability.apply_snapshot({"active": true, "ability": int(anim.draw) >> 1,
				"time": anim.time, "mobile": bool(int(anim.draw) & 1)})
		elif boy.ability.active:
			boy.ability.apply_snapshot({})
		pose.animation = anim
		pose.aim = anim.aim
		boy._apply_remote_pose(pose, velocity, tick)
		boy.skill_effects.receive(boy, bool(flags & 16), float(bool(flags & 32)), float(bool(flags & 64)))
		boy.ember_edge.receive(boy, float(bool(flags & 128)))
		MinionImmolation.sync(boy, crew.caster, MinionImmolation.DEFAULT_BASE_RADIUS, maxf(0.5, float(boy.rig.scale.y)), 1 if burning else 0)
	for i in crew.members.size():
		if crew.members[i] != null and not (present & (1 << i)): crew._drop(i)
