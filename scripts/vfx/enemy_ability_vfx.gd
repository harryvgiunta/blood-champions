extends RefCounted
## Hostile receipts use the shared MeshAbility art, independent of player ActionInk.
const Rules = preload("res://scripts/ability_rules.gd")
const Sounds = preload("res://scripts/audio/sfx.gd")
const Clock = preload("res://scripts/vfx/action_ink_clock.gd")
const Frames = preload("res://scripts/vfx/action_socket.gd")
const MeshAbility = preload("res://scripts/vfx/mesh_ability_vfx.gd")
const DRAW_RANGE := 84.0

class InkProxy extends RefCounted:
	static func _clock(rig: Node3D) -> Clock:
		return rig.get_meta(&"enemy_performance_clock") as Clock if is_instance_valid(rig) and rig.has_meta(&"enemy_performance_clock") else null

const Ink = InkProxy

static func color_for(id: String) -> Color:
	return MeshAbility.colour(id)

static func _stage(rig: Node3D) -> Node3D:
	if not is_instance_valid(rig) or rig.get_parent() == null: return null
	var parent := rig.get_parent().get_parent()
	while parent != null and not parent is Node3D: parent = parent.get_parent()
	return parent as Node3D

static func _near(parent: Node3D, at: Vector3) -> bool:
	if not is_instance_valid(parent) or not parent.is_inside_tree() or DisplayServer.get_name() == "headless": return false
	var eye := parent.get_viewport().get_camera_3d()
	return is_instance_valid(eye) and eye.global_position.distance_squared_to(at) <= DRAW_RANGE * DRAW_RANGE

static func _cancel_load(rig: Node3D, id: String) -> void:
	var current := Ink._clock(Frames.live(rig))
	if current != null and current.id == id: current.release_load()

static func cancel(rig: Node3D) -> void:
	var clock := Ink._clock(rig)
	if clock != null: clock.retire()

static func _beat(parent: Node3D, rig: Node3D, id: String, event: String, index: int, heading: Vector3, aim := Vector3.INF, origin := Vector3.INF) -> bool:
	if not MeshAbility.has_event(id, event): return false
	if not is_instance_valid(rig) or not _near(parent, rig.global_position): return true
	var source := Frames.live(rig)
	var clock := Ink._clock(source)
	if event not in ["load", "wind", "dash", "step", "brake", "heel"] and clock != null: clock.release_load()
	var left := (event in ["step", "brake"] and index == 1) or (event == "brake" and id == "shield_charge") or event == "heel" or id in ["needle_rush", "shield_shove", "tidegate", "skewer"]
	var ctx := {"foot": "left" if left else "right"}
	MeshAbility.beat(parent, rig, id, event, heading, aim, origin, clock, index, ctx)
	if (event == "ring" and id in ["ground_breaker", "fault_stamp"]) or (id == "meridian_fall" and event == "arc"):
		if clock != null and not rig.has_meta(&"sign_source_rig"):
			clock.earth_armed = true
		else:
			MeshAbility.beat(parent, rig, id, "impact", heading, aim, origin, clock, index, ctx)
	return true

static func prepare(rig: Node3D, id: String, runner: Node = null) -> void:
	var stage := _stage(rig)
	if stage == null or not is_instance_valid(rig) or not _near(stage, rig.global_position) or not MeshAbility.supports(id): return
	var old := Ink._clock(rig)
	if old != null: old.retire()
	var heading: Vector3 = runner.direction if is_instance_valid(runner) else -rig.global_basis.z
	var clock := Clock.new()
	clock.name = &"EnemyActionInkClock"
	clock.attach(stage, rig, id, runner, heading, _beat)
	rig.set_meta(&"enemy_performance_clock", clock)
	var aim := Vector3.INF
	if is_instance_valid(runner) and is_instance_valid(runner.get("combat")): aim = runner.combat.aim_point
	_beat(stage, rig, id, "load", 0, heading, aim)

static func note_receipt(rig: Node3D, id: String, tick: int) -> void:
	if tick >= int(rig.get_meta(&"enemy_ink_receipt_tick", -1)):
		rig.set_meta(&"enemy_ink_receipt_id", id)
		rig.set_meta(&"enemy_ink_receipt_tick", tick)
	_cancel_load(rig, id)

static func observe_pose(rig: Node3D, tick: int) -> void:
	var stage := _stage(rig)
	if stage == null or not is_instance_valid(rig): return
	var id := ""
	var clock := 0.0
	var can_load := false
	if rig.is_ability():
		id = rig.ability_id
		clock = rig._phase_time
		var definition := Rules.by_id(id)
		var cues: Array = definition.get("cues", [])
		can_load = not cues.is_empty() and Rules.type_of(definition) != Rules.TYPE_BOW
		if can_load: can_load = clock < float(cues[0].at) or float(cues[0].at) == 0.0
	var previous := str(rig.get_meta(&"enemy_ink_pose_id", ""))
	var restart := not id.is_empty() and id == previous and clock + 0.01 < float(rig.get_meta(&"enemy_ink_pose_time", 0.0))
	if previous != id or restart:
		if tick >= 0 and tick <= int(rig.get_meta(&"enemy_ink_receipt_tick", -1)) and rig.get_meta(&"enemy_ink_receipt_id", "") == id:
			can_load = false
		if not previous.is_empty(): _cancel_load(rig, previous)
		if can_load: prepare(rig, id, null)
		rig.set_meta(&"enemy_ink_pose_id", id)
	if not id.is_empty(): rig.set_meta(&"enemy_ink_pose_time", clock)

static func release(parent: Node3D, rig: Node3D, id: String, at: Vector3, heading: Vector3) -> void:
	_cancel_load(rig, id)
	Sounds.rite(Rules.signature_id(id), "cast", at)
	_beat(parent, rig, id, "cast", 0, heading.normalized(), at + heading.normalized(), at)

static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		index: int, heading: Vector3, aim: Vector3) -> bool:
	if not is_instance_valid(parent) or not is_instance_valid(rig): return false
	if str(definition.get("effect", {}).get("kind", "")) not in Rules.AI_KINDS: return false
	var id := str(definition.get("id", ""))
	var h := heading.normalized()
	if h.is_zero_approx(): h = -rig.global_basis.z
	if cue_name not in ["wind", "dash"]: _cancel_load(rig, id)
	return _beat(parent, rig, id, cue_name, index, h, aim)

static func impact(parent: Node3D, id: String, at: Vector3, normal: Vector3, radius := 0.55, index := 0, event := "impact") -> void:
	if not is_instance_valid(parent): return
	MeshAbility.contact(parent, id, at, normal, radius, event == "pass", false, index, event)
