extends RefCounted
## Compact binary snapshot codec for active raised skeleton squads.
## Keeps each skeleton to 21 bytes so even a tripled max-rank cast fits cleanly
## inside a single unreliable datagram beside the owner snapshot.

const Skeleton = preload("res://scripts/skills/raised_skeleton.gd")
const MinionImmolation = preload("res://scripts/skills/minion_immolation.gd")
const HEADER := 16
const ROW := 21
const MAX_COUNT := 16
const PHASES := ["READY", "STRAFE", "STAGGER", "DRAWING", "HOLDING", "RELEASE", "RECOVER",
	"T_DRAW", "T_RELEASE", "T_RECOVER", "MELEE", "MELEE_L", "MELEE_DL", "MELEE_DR",
	"MELEE_ST", "MELEE_RI", "MELEE_HW", "ABILITY"]
const WEAPONS := ["sword", "bow", "dagger", "none"]


static func encode(crew) -> PackedByteArray:
	var live := 0
	for skel in crew.members:
		if skel != null and skel.alive:
			live += 1
	if live == 0:
		return PackedByteArray()
	var data := PackedByteArray()
	data.resize(HEADER + ROW * live)
	data.encode_u16(0, crew.serial)
	data.encode_u16(2, ceili(maxf(0.0, crew.left) * 100.0))
	var origin: Vector3 = crew.caster.global_position if is_instance_valid(crew.caster) else crew.global_position
	for k in 3:
		data.encode_float(4 + 4 * k, origin[k])
	var offset := HEADER
	for i in crew.members.size():
		var skel = crew.members[i]
		if skel == null or not skel.alive:
			continue
		var pose: Dictionary = skel.rig.get_animation_state()
		var w_idx := maxi(0, WEAPONS.find(str(skel.rig.weapon)))
		var burning := skel.get_node_or_null(NodePath(MinionImmolation.NODE_NAME)) != null
		data[offset] = (i & 15) | (int(skel.is_on_floor()) << 4) | ((w_idx & 3) << 5) | (int(burning) << 7)
		data[offset + 1] = skel.kit_index & 127
		data[offset + 2] = maxi(0, PHASES.find(str(pose.phase)))
		var rel: Vector3 = skel.global_position - origin
		for k in 3:
			data.encode_s16(offset + 3 + k * 2, roundi(rel[k] * 100.0))
			data.encode_s8(offset + 9 + k, clampi(roundi(skel.velocity[k] * 4.0), -127, 127))
		var aim: Vector3 = skel.get_aim_position().direction_to(pose.aim)
		data[offset + 12] = roundi(float(skel.rotation.y) * 256.0 / TAU) & 255
		data[offset + 13] = roundi(atan2(-aim.x, -aim.z) * 256.0 / TAU) & 255
		data.encode_s8(offset + 14, roundi(asin(clampf(aim.y, -1.0, 1.0)) * 80.0))
		data.encode_half(offset + 15, skel.health)
		data.encode_half(offset + 17, pose.time)
		data.encode_u16(offset + 19, int(pose.draw) if pose.phase == "ABILITY" else clampi(roundi(float(pose.draw) * 1000.0), 0, 65535))
		offset += ROW
	return data


static func valid(data: Variant) -> bool:
	return data is PackedByteArray and data.size() >= HEADER + ROW \
		and data.size() <= HEADER + ROW * MAX_COUNT and (data.size() - HEADER) % ROW == 0


static func decode(crew, data: PackedByteArray) -> void:
	crew.left = data.decode_u16(2) * 0.01
	var origin := Vector3(data.decode_float(4), data.decode_float(8), data.decode_float(12))
	var present := 0
	for offset in range(HEADER, data.size(), ROW):
		var flags := data[offset]
		var i := flags & 15
		var grounded := bool(flags & 16)
		var w_idx := (flags >> 5) & 3
		var burning := bool(flags & 128)
		var kit_idx := data[offset + 1] & 127
		var phase_idx := data[offset + 2]
		if i >= crew.members.size() or kit_idx >= Skeleton.KITS.size() or phase_idx >= PHASES.size():
			continue
		present |= 1 << i
		var pos := origin
		var vel := Vector3.ZERO
		for k in 3:
			pos[k] += data.decode_s16(offset + 3 + k * 2) * 0.01
			vel[k] = data.decode_s8(offset + 9 + k) * 0.25
		var skel = crew.members[i]
		if skel == null:
			skel = crew._spawn_member(i, pos, Vector3.FORWARD, kit_idx, 0.0, 0.0, Vector3.ZERO)
		var yaw := data[offset + 12] * TAU / 256.0
		var aim_yaw := data[offset + 13] * TAU / 256.0
		var aim_pitch := data.decode_s8(offset + 14) / 80.0
		var hp := data.decode_half(offset + 15)
		var anim: Dictionary = skel.rig.get_animation_state()
		anim.phase = PHASES[phase_idx]
		anim.yaw = yaw
		anim.aim = skel.get_aim_position() + Vector3.FORWARD.rotated(Vector3.RIGHT, aim_pitch).rotated(Vector3.UP, aim_yaw) * 20.0
		anim.time = data.decode_half(offset + 17)
		var raw_draw := data.decode_u16(offset + 19)
		anim.draw = raw_draw if anim.phase == "ABILITY" else raw_draw * 0.001
		skel.apply_replica_state(pos, vel, yaw, grounded, hp, WEAPONS[w_idx], anim)
		skel.set_time_left(crew.left)
		MinionImmolation.sync(skel, crew.caster, MinionImmolation.DEFAULT_BASE_RADIUS, 1.0, 1 if burning else 0)
	for i in crew.members.size():
		if crew.members[i] != null and not (present & (1 << i)):
			crew._drop(i)
