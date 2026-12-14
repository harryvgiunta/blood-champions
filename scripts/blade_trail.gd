extends RefCounted
## Select the fitted piece and the *driving* part of its action. There is only
## one renderer per wrist, shared by performed poses and confirmed contacts.
const Wake = preload("res://scripts/vfx/steel_wake.gd")
const Dagger = preload("res://scripts/dagger.gd")
const Sword = preload("res://scripts/sword.gd")
const Staff = preload("res://scripts/staff.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const RIGHT := ^"SteelWakeRight"
const LEFT := ^"SteelWakeLeft"
static var enabled := DisplayServer.get_name() != "headless"

static func _existing(rig: Node3D, hand: String) -> Wake:
	return rig.get_node_or_null(LEFT if hand == "left" else RIGHT) as Wake

static func _take(rig: Node3D, hand: String) -> Wake:
	var wake := _existing(rig, hand)
	if wake != null: return wake
	var eye := rig.get_viewport().get_camera_3d()
	if eye == null or eye.global_position.distance_squared_to(rig.global_position) > Wake.DRAW_RANGE * Wake.DRAW_RANGE: return null
	wake = Wake.new()
	wake.name = &"SteelWakeLeft" if hand == "left" else &"SteelWakeRight"
	rig.add_child(wake)
	return wake

static func close(rig: Node3D, hand: String, hard := false) -> void:
	var wake := _existing(rig, hand)
	if wake == null: return
	if hard: wake.stop()
	else: wake.beat = -1 # let the last moving steel evaporate without joining the next cut

## Read the selected clip key, not a damage timer. A high chop can be held
## through the apex of a leap and still sweep from behind the crown (.36)
## through contact (.52) to the low brake (.66) before the hands recover.
static func _high_chop_beat(source_time: float) -> int:
	return 0 if source_time >= 0.35 and source_time <= 0.685 else -1

static func _skill_beat(rig, hand: String) -> int:
	# These performances supply the complete moving edge or point. A wide
	# generic wake turns a puncture into a slash and masks the second wrist.
	if rig.ability_id in ["crosscut","double_slash","silk_reprise","three_strike","butchers_cut","gut_hook",
			"quick_stab","knife_work","needle_rush","moth_stitch","backstab","reedwake","lunge_thrust","executioner"]: return -1
	if not rig.ability_source.begins_with("Sword_") and not rig.ability_source.begins_with("Dagger_"): return -1
	if hand == "left" and (rig.weapon != "dual" or rig.ability_id != "three_strike"): return -1
	var p: float = rig.ability_progress()
	# Named leaps are baked on the cast timeline. These are the chamber and
	# low-brake keys on each take, not seconds in the old one-second high chop.
	match rig.ability_id:
		"heavy_swing": return 0 if p >= 0.215 and p <= 0.655 else -1
		"ground_breaker": return 0 if p >= 0.248 and p <= 0.688 else -1
		"fault_stamp": return 0 if p >= 0.399 and p <= 0.670 else -1
		"executioner": return 0 if p >= 0.292 and p <= 0.737 else -1
		"meridian_fall": return 0 if p >= 0.31 and p <= 0.61 else -1
		"spin_slash": return 0 if p >= 0.09 and p <= 0.88 else -1
		"amber_hew": return 0 if p >= 0.12 and p <= 0.70 else -1
	var def := Rules.by_id(rig.ability_id)
	if def.is_empty(): return -1
	var duration := float(def.duration)
	var at := p * duration
	var best := -1
	var distance := INF
	var cues: Array = def.cues
	for i in cues.size():
		var cue: Dictionary = cues[i]
		if cue.cue not in ["arc", "wave", "stab", "ring"]: continue
		var gap := at - float(cue.at)
		if gap < -minf(0.18, duration * 0.21) or gap > minf(0.15, duration * 0.17): continue
		if absf(gap) < distance:
			distance = absf(gap)
			best = i
	if rig.ability_id == "three_strike" and rig.weapon == "dual":
		if (hand == "left" and best == 0) or (hand == "right" and best == 1): return -1
	return best

static func pose(rig, hand: String) -> void:
	var cut := -1
	var time := 0.0
	var skill := ""
	var key := ""
	if rig.has_melee(hand):
		time = rig._left_melee_time if hand == "left" else rig._right_melee_time
		if hand == "right" and rig._display_clip in ["Sword_High_Chop", rig.GREAT_OVERHEAD]:
			cut = _high_chop_beat(rig._display_time)
		else:
			var span: Vector2 = rig._melee_window(hand)
			if time >= span.x - 0.00001 and time <= span.y + 0.00001 \
					and not (hand == "right" and rig._staff_contact_time >= 0.0): cut = 0
		key = rig.melee_variant(hand)
		if hand == "right" and rig.staff_active and rig._staff_contact_time < 0.0 and rig.staff_whirlwind_progress() > 0.0:
			cut = 1
			skill = "spin_slash"
	elif rig.phase == "ABILITY":
		cut = _skill_beat(rig, hand)
		time = rig._phase_time
		skill = rig.ability_id
		key = skill
	if cut < 0:
		close(rig, hand)
		return
	var held: Node3D = rig.blood_weapon_anchor(hand)
	if held == null or not held.is_visible_in_tree():
		close(rig, hand, true)
		return
	var wake := _take(rig, hand)
	if wake == null: return
	# On the high staff cut the right hand drives the heel, not the crown.
	var heel := held is Staff and key == "diagonal_right"
	var base: Vector3 = rig.get_blade_tip(hand) if heel else rig.get_blade_base(hand)
	var tip: Vector3 = rig.get_blade_base(hand) if heel else rig.get_blade_tip(hand)
	var inner := base.lerp(tip, 0.53 if skill.is_empty() else 0.28)
	var wood := held is Staff
	var heavy: bool = rig.swings_two_handed() or wood
	# Most weapons' physical socket already ends in the visible point. On
	# hafted pieces mark just the striking head, not a glowing metre of haft.
	if held is Staff:
		inner = tip.move_toward(base, 0.38 if skill == "spin_slash" else (0.11 if heel else 0.20))
	elif held is Sword:
		var sword := held as Sword
		match sword.sword_kind:
			3, 4:
				wood = true
				if sword.sword_kind == 4: tip += held.global_basis * Vector3(0.045, 0.02, 0.015)
				inner = tip.move_toward(base, 0.18 if sword.sword_kind == 3 else 0.28)
			5:
				# Follow the exposed bevel, not the centre of the haft.
				var edge := Vector2(0.121, -0.502)
				if sword.skin == "hatchet_makeshift": edge = Vector2(0.106, -0.529)
				if sword.skin == "throwing_axe": edge = Vector2(0.137, -0.469)
				inner = held.to_global(Vector3(edge.x, 0, edge.y))
				tip = held.to_global(Vector3(edge.x, 0, sword.contact_tip_z))
			6: inner = tip.move_toward(base, 0.35)
	elif held is Dagger:
		wood = (held as Dagger).dagger_kind == 1
	# A point driven straight down its own axis sweeps no area on a pure
	# centreline strip. Pick the nearer shoulder of the point on its actual
	# local blade face: the cross-section stays attached even on a thrust.
	if key in ["stab", "quick_stab", "needle_rush", "backstab", "reedwake", "lunge_thrust", "moth_stitch"]:
		inner += held.global_basis.x * (0.012 if held is Dagger else 0.025)
	wake.sample(held, key, cut, time, inner, tip, rig.global_position, skill, wood, heavy)

static func landed(rig: Node3D, hand: String) -> void:
	var wake := _existing(rig, hand)
	if wake != null: wake.accent()

static func pigment(rig: Node3D, hand: String, seconds: float, color: Color) -> void:
	if not enabled or not rig.is_inside_tree() or not rig.has_method("has_melee"): return
	if not rig.call("has_melee", hand) and not rig.call("is_ability"): return
	var held: Node3D = rig.call("blood_weapon_anchor", hand)
	if held == null or not held.is_visible_in_tree(): return
	var wake := _take(rig, hand)
	if wake != null: wake.tint(color, clampf(seconds, 0.05, 3.0))
