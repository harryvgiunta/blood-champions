extends RefCounted
## Named, performed beats only. Travel and damage are owned by their physical
## actors; each school is a presentation with its own silhouette and material.
const Rules = preload("res://scripts/ability_rules.gd")
const Staff = preload("res://scripts/staff_ink.gd")
const Falcon = preload("res://scripts/vfx/schools/falcon_volley.gd")
const Thorn = preload("res://scripts/vfx/schools/thorn_arrow.gd")
const Saber = preload("res://scripts/vfx/schools/saber_calligraphy.gd")
const Quarry = preload("res://scripts/vfx/schools/hammer_quarry.gd")
const Veil = preload("res://scripts/vfx/schools/veil_knives.gd")
const Steel = preload("res://scripts/vfx/schools/dancing_steel.gd")
const Aegis = preload("res://scripts/vfx/schools/aegis_order.gd")
const Gale = preload("res://scripts/vfx/schools/gale_runner.gd")
const Sanctum = preload("res://scripts/vfx/schools/sanctum_wards.gd")
const Medicine = preload("res://scripts/vfx/schools/apothecary.gd")
const ACTIONS := {
	"barrage": Falcon, "triple_volley": Falcon, "rain_of_ash": Falcon,
	"snap_shot": Thorn, "piercing_shot": Thorn, "skewer": Thorn,
	"quick_cut": Saber, "double_slash": Saber, "butchers_cut": Saber, "gut_hook": Saber,
	"heavy_swing": Quarry, "ground_breaker": Quarry, "wide_sweep": Quarry, "executioner": Quarry,
	"quick_stab": Veil, "knife_work": Veil, "backstab": Veil,
	"lunge_thrust": Steel, "spin_slash": Steel, "three_strike": Steel,
	"shield_shove": Aegis, "shield_bash": Aegis, "shield_charge": Aegis, "shield_slam": Aegis, "rebuke": Aegis,
	"charge": Gale, "dash": Gale, "focus": Sanctum, "energy_shield": Sanctum, "stone_skin": Sanctum,
	"heron_flight": preload("res://scripts/vfx/schools/heron_flight.gd"),
	"belfry_bolt": preload("res://scripts/vfx/schools/belfry_bolt.gd"),
	"silk_reprise": preload("res://scripts/vfx/schools/silk_reprise.gd"),
	"meridian_fall": preload("res://scripts/vfx/schools/meridian_fall.gd"),
	"amber_hew": preload("res://scripts/vfx/schools/amber_hew.gd"),
	"cairn_choir": preload("res://scripts/vfx/schools/cairn_choir.gd"),
	"moth_stitch": preload("res://scripts/vfx/schools/moth_stitch.gd"),
	"reedwake": preload("res://scripts/vfx/schools/reedwake.gd"),
	"tidegate": preload("res://scripts/vfx/schools/tidegate.gd"),
}
const MEDICINE_IDS := {"bandage": "bandage", "potion": "healing_potion"}

static func signature_ids() -> Array:
	var ids: Array = []
	for id in Rules.catalog_ids():
		if has_signature(id): ids.append(id)
	return ids + MEDICINE_IDS.values()

static func has_signature(id: String) -> bool:
	var art := Rules.signature_id(id)
	return ACTIONS.has(art) or Staff.SEALS.has(art) or id in MEDICINE_IDS.values()

static func missing_signatures() -> Array[String]:
	var out: Array[String] = []
	for id in Rules.catalog_ids():
		if not has_signature(id): out.append(id)
	return out

static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		index: int, forward: Vector3, aim: Vector3 = Vector3.INF) -> bool:
	if not is_instance_valid(parent) or not is_instance_valid(rig): return false
	var id := str(definition.get("id", ""))
	var art := str(definition.get("signature", id))
	var heading := Vector3(forward.x, 0.0, forward.z)
	if heading.is_zero_approx(): heading = -rig.global_basis.z
	heading = heading.normalized()
	if ACTIONS.has(art):
		ACTIONS[art].cue(parent, rig, definition, cue_name, index, heading, aim)
		return true
	if not Staff.SEALS.has(art): return false
	# The release happens at the head. No target art until the actual ray or
	# missile meets something; echoes and expiry must not manufacture a hit.
	var expected := "beam" if art == "fire_ray" else ("ward" if art == "ember_ward" else "cast")
	if cue_name != expected: return false
	var at: Vector3 = rig.cast_origin() if rig.has_method("cast_origin") else rig.global_position + Vector3.UP * 1.2
	Staff.release(parent, rig, id, at, aim - at if aim.is_finite() and not aim.is_equal_approx(at) else heading)
	return true

static func consume(parent: Node3D, rig: Node3D, kind: String) -> bool:
	if not MEDICINE_IDS.has(kind) or not is_instance_valid(parent) or not is_instance_valid(rig): return false
	Medicine.cue(parent, rig, Rules.by_id(MEDICINE_IDS[kind]), "complete", 0, -rig.global_basis.z, Vector3.INF)
	return true
