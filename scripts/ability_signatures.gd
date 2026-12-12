extends RefCounted
## Dispatch a performed action by catalog id. Physical carriers and persistent
## body states own their separate lifetimes.
const Rules = preload("res://scripts/ability_rules.gd")
const Staff = preload("res://scripts/staff_ink.gd")
const ActionInk = preload("res://scripts/vfx/action_ink.gd")
const Medicine = preload("res://scripts/vfx/schools/apothecary.gd")
const Quarry = preload("res://scripts/vfx/schools/hammer_quarry.gd")
const MeridianFall = preload("res://scripts/vfx/schools/meridian_fall.gd")
const MothStitch = preload("res://scripts/vfx/schools/moth_stitch.gd")
const Reedwake = preload("res://scripts/vfx/schools/reedwake.gd")
const SilkReprise = preload("res://scripts/vfx/schools/silk_reprise.gd")
const Sanctum = preload("res://scripts/vfx/schools/sanctum_wards.gd")
## Exact catalog IDs routed to their pre-ActionInk school sculptures.
const LEGACY_ACTIONS := {
	"ground_breaker": Quarry,
	"meridian_fall": MeridianFall,
	"moth_stitch": MothStitch,
	"reedwake": Reedwake,
	"silk_reprise": SilkReprise,
	"focus": Sanctum,
}
const MEDICINE_IDS := {"bandage": "bandage", "potion": "healing_potion"}

static func signature_ids() -> Array:
	var ids: Array = []
	for id in Rules.performed_ids():
		if has_signature(id): ids.append(id)
	return ids + MEDICINE_IDS.values()

static func has_signature(id: String) -> bool:
	return LEGACY_ACTIONS.has(id) or Staff.is_legacy_staff(id) or ActionInk.has_id(id)

static func missing_signatures() -> Array[String]:
	var out: Array[String] = []
	for id in Rules.performed_ids():
		if not has_signature(id): out.append(id)
	return out

## Equal authored release times mean one pull of the string, regardless of
## the number of paid shafts. Never fold beats merely in the same render tick.
static func folded_bow(definition: Dictionary, index: int) -> bool:
	if index <= 0 or Rules.type_of(definition) != Rules.TYPE_BOW: return false
	var cues: Array = definition.get("cues", [])
	return index < cues.size() and cues[index].at == cues[index - 1].at

## Only a named contact page opts into target ink. The shield boss has one
## additional, non-geometric receipt for the wielding player's camera.
static func contact_event(id: String, index: int) -> String:
	if LEGACY_ACTIONS.has(id): return ""
	if id == "shield_bash": return "boss_contact"
	# These slams have an impact@earth page for supported ground at the
	# caster's stroke. Don't fire it a second time on every body in the arc.
	if id in ["ground_breaker", "fault_stamp", "meridian_fall"]: return ""
	var event := "hit" if id == "shield_charge" else "impact"
	return event if ActionInk.has_event(id, event, index) else ""

static func consume_start(parent: Node3D, rig: Node3D, kind: String) -> void:
	if MEDICINE_IDS.has(kind) and is_instance_valid(parent):
		ActionInk.consume_start(parent, rig, MEDICINE_IDS[kind])

## Reliable receipts and pose snapshots take different paths. An older pose
## arriving after the release must not rekindle a wind-up on that same rig.
static func note_receipt(rig: Node3D, id: String, tick: int) -> void:
	var receipts: Dictionary = rig.get_meta(&"ink_receipt_ticks") if rig.has_meta(&"ink_receipt_ticks") else {}
	receipts[id] = maxi(tick, int(receipts.get(id, -1)))
	rig.set_meta(&"ink_receipt_ticks", receipts)

## A spell can outlive its visible gesture. Its replicated runner clock still
## owns the wind-up; snapshots never replay a release or activate a second cast.
static func observe_pose(parent: Node3D, rig: Node3D, tick: int, runner: Node = null) -> void:
	var id := ""
	var clock := 0.0
	var can_load := false
	var active_def: Dictionary = {}
	var spell := is_instance_valid(runner) and bool(runner.casting_spell)
	if spell or rig.is_ability():
		id = runner.active_id if spell else rig.ability_id
		clock = runner.elapsed if spell else rig._phase_time
		active_def = runner.active_definition if spell else Rules.by_id(id)
		var cues: Array = active_def.get("cues", [])
		can_load = not cues.is_empty() and Rules.type_of(active_def) != Rules.TYPE_BOW
		if can_load:
			can_load = clock < float(cues[0].at) or float(cues[0].at) == 0.0
	elif rig.is_greatsword_overhead():
		id = ActionInk.ORDINARY
		clock = rig.chop_clock()
		can_load = clock < rig.chop_flight_window().x
	elif rig.is_consuming():
		id = MEDICINE_IDS.get(rig.consumable_kind, "")
		clock = rig._phase_time
		can_load = not id.is_empty()
	var previous := str(rig.get_meta(&"ink_pose_id", ""))
	var restart := not id.is_empty() and id == previous and clock + 0.01 < float(rig.get_meta(&"ink_pose_time", 0.0))
	if previous != id or restart:
		var receipts: Dictionary = rig.get_meta(&"ink_receipt_ticks", {})
		if tick >= 0 and tick <= int(receipts.get(id, -1)):
			can_load = false
		if not previous.is_empty():
			ActionInk.cancel_load(rig, previous)
			if Staff.is_legacy_staff(previous):
				Staff.cancel_gather(rig, previous)
		if can_load:
			if not spell and rig.is_consuming():
				consume_start(parent, rig, rig.consumable_kind)
			elif Staff.is_legacy_staff(id):
				Staff.gather(rig, runner if spell else null, active_def, not spell)
			elif not LEGACY_ACTIONS.has(id):
				ActionInk.prepare(parent, rig, id, runner if spell else null, runner.direction if spell else -rig.global_basis.z)
		rig.set_meta(&"ink_pose_id", id)
	if not id.is_empty(): rig.set_meta(&"ink_pose_time", clock)

static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		index: int, forward: Vector3, aim: Vector3 = Vector3.INF) -> bool:
	if not is_instance_valid(parent) or not is_instance_valid(rig): return false
	var id := str(definition.get("id", ""))
	var art := str(definition.get("signature", id))
	var heading := forward.normalized()
	if heading.is_zero_approx(): heading = -rig.global_basis.z
	if folded_bow(definition, index): return true # Acknowledged, no second muzzle.
	if LEGACY_ACTIONS.has(id):
		var flat := Vector3(forward.x, 0.0, forward.z)
		if flat.is_zero_approx(): flat = -rig.global_basis.z
		flat = flat.normalized()
		LEGACY_ACTIONS[id].cue(parent, rig, definition, cue_name, index, flat, aim)
		return true
	# A release may borrow audio from a different school. The performed id
	# alone selects the mounted projectile and its atlas pages.
	if not Staff.FLIGHTS.has(id) and not Staff.SEALS.has(art):
		ActionInk.cancel_load(rig, id)
		return ActionInk.beat(parent, rig, id, cue_name, index, heading, aim)
	# The release happens at the head. No target art until the actual ray or
	# missile meets something; echoes and expiry must not manufacture a hit.
	var expected := "beam" if art == "fire_ray" else ("ward" if art == "ember_ward" else "cast")
	if cue_name != expected: return false
	ActionInk.cancel_load(rig, id)
	var at: Vector3 = rig.cast_origin() if rig.has_method("cast_origin") else rig.global_position + Vector3.UP * 1.2
	Staff.release(parent, rig, id, at, aim - at if aim.is_finite() and not aim.is_equal_approx(at) else heading)
	return true

static func consume(parent: Node3D, rig: Node3D, kind: String) -> bool:
	if not MEDICINE_IDS.has(kind) or not is_instance_valid(parent) or not is_instance_valid(rig): return false
	var id := str(MEDICINE_IDS[kind])
	ActionInk.cancel_load(rig, id)
	Medicine.cue(parent, rig, Rules.by_id(id), "complete", 0, -rig.global_basis.z, Vector3.INF)
	ActionInk.beat(parent, rig, id, "complete", 0, -rig.global_basis.z)
	return true
