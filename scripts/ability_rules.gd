extends RefCounted
## Shared definitions for automatic player attack procs and authored enemy actions.
const Kit = preload("res://scripts/weapon_classes.gd")
const Traits = preload("res://scripts/attack_traits.gd")
const MAX_PROC_LEVEL := 10
## Budget for a performed bow gesture: instant first release, then recoil and
## recovery over the braced stance. Later authored looses share this window.
const BOW_SHOT_SECONDS := 0.26
## The default primary proc for each equipment family.
const STARTER_BY_FAMILY := {
	TYPE_BOW: "snap_shot",
	TYPE_SWORD: "quick_cut",
	TYPE_TWO_HAND: "heavy_swing",
	TYPE_DAGGER: "quick_stab",
	TYPE_STAFF: "fireball",
	TYPE_UNARMED: "charge",
}
## Equipment families with a choice of starter.
const ALTERNATE_BY_FAMILY := {
	TYPE_BOW: "twin_nock",
	TYPE_SWORD: "crosscut",
	TYPE_TWO_HAND: "fault_stamp",
	TYPE_DAGGER: "needle_rush",
	TYPE_STAFF: "splinter_bolt",
}
const TYPE_ANY := "any"
const TYPE_UNARMED := "unarmed"
const TYPE_BOW := "bow"
const TYPE_SWORD := "sword"
const TYPE_TWO_HAND := "two_hand"
const TYPE_DAGGER := "dagger"
const TYPE_STAFF := "staff"
const TYPE_SHIELD := "shield"
## Every family tag an ability may wear, in the rack's display order. A row's
## tags are checked against this list; a typo must not silently make a skill
## unusable.
const FAMILIES := [TYPE_ANY, TYPE_UNARMED, TYPE_BOW, TYPE_SWORD, TYPE_TWO_HAND,
	TYPE_DAGGER, TYPE_STAFF, TYPE_SHIELD]
## Effect shapes an enemy can aim and resolve against a body.
const AI_KINDS := ["melee_arc", "melee_ring", "melee_wave",
	"barrage", "volley", "piercing_shot", "projectile"]
static func families_of(definition: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for family in definition.get("families", []):
		out.append(str(family))
	return out


## Performed attacks and shield blocks use a rank-scaled chance. On-hit
## abilities author their fixed chance; staff base casts bypass the roll.
static func proc_chance(id: String, level: int) -> float:
	var definition := by_id(id)
	if level <= 0 or definition.is_empty() or CONSUMABLE_IDS.has(id):
		return 0.0
	if on_melee_hit(definition):
		return float(definition.proc_chance)
	var rank := mini(level, MAX_PROC_LEVEL)
	return 0.60 * rank / (rank + 3.0)


static func proc_power(id: String, level: int) -> float:
	if level <= 0 or by_id(id).is_empty() or CONSUMABLE_IDS.has(id):
		return 0.0
	return 1.0 + 0.15 * (mini(level, MAX_PROC_LEVEL) - 1)


## The first tag: the family a list sorts by. `families_of` is the fitting answer.
static func type_of(definition: Dictionary) -> String:
	var families := families_of(definition)
	return str(families[0]) if not families.is_empty() else ""



static func on_shield_block(definition: Dictionary) -> bool:
	return TYPE_SHIELD in definition.get("families", [])


static func on_melee_hit(definition: Dictionary) -> bool:
	return definition.get("trigger", "") == "melee_hit"

static func type_label(family: String) -> String:
	match family:
		TYPE_BOW: return "BOW"
		TYPE_SWORD: return "SWORD"
		TYPE_TWO_HAND: return "TWO-HAND"
		TYPE_DAGGER: return "DAGGER"
		TYPE_STAFF: return "STAFF"
		TYPE_SHIELD: return "SHIELD"
		TYPE_UNARMED: return "UNARMED"
	return "ANY HAND"


## Every tag on one line, for the rack's row and the paperdoll's card.
static func family_labels(families: Array) -> String:
	var labels := PackedStringArray()
	for family in families:
		labels.append(type_label(str(family)))
	return "  ·  ".join(labels)


static func family_label(definition: Dictionary) -> String:
	return family_labels(families_of(definition))


## The hands the player has to hold to equip this row, for a refusal message:
## "STAFF", "SWORD or SHIELD". A wildcard tag needs no hold.
static func requirement_label(definition: Dictionary) -> String:
	var families := families_of(definition)
	if families.has(TYPE_ANY):
		return "ANY KIT"
	var labels := PackedStringArray()
	for family in families:
		labels.append(type_label(str(family)))
	return " or ".join(labels)


## Family-wide choices also work on rigs without a catalog item.
static func starter_options(family: String) -> Array[String]:
	var out: Array[String] = []
	if ALTERNATE_BY_FAMILY.has(family):
		out.append(STARTER_BY_FAMILY[family])
		out.append(ALTERNATE_BY_FAMILY[family])
	return out


## Add the specialties for this particular equipment profile in catalog order.
## The index is scoped to the starter family: bow 3 is a crossbow, two-hand 4 a limb.
static func starter_options_for_item(item: Dictionary) -> Array[String]:
	var family := starter_family_for_item(item)
	var out := starter_options(family)
	out.append_array(_specialties_for(family, item))
	return out


static func _specialties_for(family: String, item: Dictionary) -> Array:
	var profiles: Dictionary = _specialties.get(family, {})
	return profiles.get(item.get("index"), [])


static func is_valid_item_starter(item: Dictionary, id: String) -> bool:
	var family := starter_family_for_item(item)
	return is_valid_starter_choice(family, id) \
		or id in _specialties_for(family, item)


static func is_valid_starter_choice(family: String, id: String) -> bool:
	return ALTERNATE_BY_FAMILY.has(family) and (
		id == STARTER_BY_FAMILY[family] or id == ALTERNATE_BY_FAMILY[family])


static func is_starter(id: String) -> bool:
	return STARTER_BY_FAMILY.find_key(id) != null or ALTERNATE_BY_FAMILY.find_key(id) != null \
		or by_id(id).has("starter_profiles")


## Starters and consumables are not part of the ordinary discovery pool.
static func is_automatic(id: String) -> bool:
	return is_starter(id) or id == "charge" or CONSUMABLE_IDS.has(id)


static func is_unlockable(id: String) -> bool:
	return not is_automatic(id) and by_id(id).has("id")


## Combat abilities in stable catalog order, excluding medicine.
static func catalog_ids() -> Array[String]:
	var out: Array[String] = []
	for definition in ABILITIES:
		var id := str(definition.get("id", ""))
		if id.is_empty() or CONSUMABLE_IDS.has(id):
			continue
		out.append(id)
	return out


## Only these combat abilities own an authored performance and action signature.
static func performed_ids() -> Array[String]:
	var out: Array[String] = []
	for definition in ABILITIES:
		var id := str(definition.id)
		if not CONSUMABLE_IDS.has(id) and not on_melee_hit(definition):
			out.append(id)
	return out


## The ids a run can open: every skill that is not a family starter, the
## bare-hand fallback or a consumable, in catalog order.
static func unlockable_ids() -> Array[String]:
	var out: Array[String] = []
	for id in catalog_ids():
		if is_unlockable(id):
			out.append(id)
	return out


## Does one family tag fit the hands currently on `rig`? The rig is the authority
## in a fight; the roster asks `gear_fits_family` with the catalog rows instead.
static func rig_fits_family(family: String, rig) -> bool:
	if family == TYPE_ANY:
		return true
	if not is_instance_valid(rig):
		return false
	var mode := str(rig.get("weapon"))
	var weapon: String = mode if not mode.is_empty() else "none"
	match family:
		TYPE_UNARMED:
			return weapon == "none"
		TYPE_BOW:
			return weapon == "bow"
		TYPE_DAGGER:
			return weapon == "dagger" or (weapon == "dual" and rig.get("main_hand_kind") == "dagger")
		TYPE_STAFF:
			return weapon == "sword" and bool(rig.get("staff_active"))
		TYPE_SHIELD:
			return bool(rig.get("shield_equipped"))
		TYPE_TWO_HAND:
			return weapon in ["sword", "dual"] and (bool(rig.get("player_hands")) \
				if bool(rig.get("staff_active")) else bool(rig.swings_two_handed()))
		TYPE_SWORD:
			return (weapon == "sword" or (weapon == "dual" and rig.get("main_hand_kind") != "dagger")) \
				and not bool(rig.get("staff_active"))
	return false


## Ordinary tags are alternatives. A specialty also needs its actual weapon
## profile (including for AI that rolls directly from the whole catalog).
static func fits_rig(definition: Dictionary, rig) -> bool:
	var primary := primary_family(rig)
	var held := Kit.for_family(primary)
	# Hostile staff users retain their authored spell kit, not player hybrids.
	if primary == TYPE_STAFF and not bool(rig.get("player_hands")):
		held = Kit.STAFF
	if not Kit.fits(int(definition.get("weapon_classes", 0)), held):
		return false
	for family in definition.get("families", []):
		if rig_fits_family(family, rig):
			if not definition.has("starter_profiles") or is_valid_item_starter(
					_rig_starter_item(rig, family), str(definition.id)):
				return true
	return false


## Equipment subfamilies narrow the primary class; shields require a free wrist.
static func gear_fits_family(family: String, main: Dictionary, off: Dictionary) -> bool:
	if family == TYPE_ANY:
		return true
	var category := str(main.get("category", ""))
	var kind := str(main.get("kind", ""))
	var is_sword := kind == "sword" and category in ["1h", "2h"]
	match family:
		TYPE_UNARMED:
			return main.is_empty()
		TYPE_BOW:
			return category == "bow"
		TYPE_DAGGER:
			return kind == "dagger"
		TYPE_STAFF:
			return category == "staff"
		TYPE_SHIELD:
			return (main.is_empty() or category == "1h") and str(off.get("category", "")) == "shield"
		TYPE_TWO_HAND:
			return category == "staff" or (is_sword and category == "2h")
		TYPE_SWORD:
			return is_sword
	return false


## The tag set as an answer: true when the gear fits any one of these families.
## `fits_gear` is the catalog row's own tag list passed through here.
static func fits_any_family(families: Array, main: Dictionary, off: Dictionary) -> bool:
	for family in families:
		if gear_fits_family(str(family), main, off):
			return true
	return false


## A roster record has no live pose; use the same specialty check on its worn row.
static func fits_gear(definition: Dictionary, main: Dictionary, off: Dictionary) -> bool:
	var family := TYPE_UNARMED if main.is_empty() and on_shield_block(definition) else starter_family_for_item(main)
	if not Kit.fits(int(definition.get("weapon_classes", 0)), Kit.for_family(family)):
		return false
	if definition.has("starter_profiles") and not is_valid_item_starter(main, str(definition.id)):
		return false
	return fits_any_family(definition.get("families", []), main, off)


## The catalog row an ability's damage is priced off. The weapon is no longer
## the grant, but the authored base (a shortbow's 30, a greatsword's 50, a
## shield's 18) still prices the skill wherever it is equipped.
static func base_item_of(definition: Dictionary) -> String:
	return str(definition.get("item", ""))


## Base damage per catalog item. A definition's `damage_scale` multiplies it.
const ITEM_DAMAGE := {
	"bow_short": 30.0,
	"bow_recurve": 38.0,
	"bow_long": 60.0,
	"xbow_heavy": 45.0,
	"xbow_auto": 16.0,
	"sword_short": 30.0,
	"sword_arming": 38.0,
	"sword_great": 50.0,
	"axe_makeshift": 14.0,
	"branch_heavy": 18.0,
	"javelin_iron": 24.0,
	"dagger_iron": 14.0,
	"staff_fire": 50.0,
	"staff_bone": 50.0,
	"shield_buckler": 18.0,
	"shield_kite": 18.0,
	"shield_tower": 18.0,
}
const BOW_ITEMS := ["bow_short", "bow_recurve", "bow_long", "xbow_heavy", "xbow_auto"]
const SWORD_ITEMS := ["sword_short", "sword_arming", "sword_great"]
const STAFF_ITEMS := ["staff_fire", "staff_bone"]
const SHIELD_ITEMS := ["shield_buckler", "shield_kite", "shield_tower"]
## A blade skill performed with an axe pays double. The hafted head carries
## weight a sword's edge does not, which is the same reason the piece lands for
## double when it is thrown (`ItemPassives.throw_scale`); the class, never the
## catalog id, decides it.
const AXE_ABILITY_SCALE := 2.0
## The melee effect kinds the axe's own weight rides. A backstab is the dagger's
## own lesson and stays dagger-priced however the other hand is filled.
const AXE_EFFECTS := ["melee_arc", "melee_ring", "melee_wave"]

## Every player activation pays stamina; hostile AI and medicine also use cooldowns.
const ABILITIES := [
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_UNARMED],
		"id": "charge",
		"name": "CHARGE",
		"item": "",
		"stamina_cost": 10.0,
		"cooldown": 0.0,
		"duration": 1.0,
		"travel_seconds": 1.0,
		"speed_scale": 2.0,
		"sound": "charge",
		"animation": "Sprint_Loop",
		"lean": 0.18,
		"icon": "res://assets/ui/abilities/charge.png",
		"description": "Lunge forward at double speed for one second.",
		# A body-only skill: the beat is presentation. The signature reads it as a
		# shoulder-first wedge and a footfall of dust, so a charge is never the
		# dash's clean sprint line.
		"cues": [{"at": 0.0, "cue": "dash"}],
	},
	{
		"weapon_classes": Kit.RANGED, "families": [TYPE_BOW],
		"id": "barrage",
		"name": "BARRAGE",
		"item": "bow_short",
		"stamina_cost": 44.0,
		"cooldown": 0.0,
		"duration": 1.15,
		"travel_seconds": 0.0,
		"speed_scale": 0.0,
		"sound": "barrage",
		"animation": "Bow_Barrage",
		"lean": 0.0,
		"icon": "res://assets/ui/abilities/barrage.png",
		"description": "Rapid fire six half-damage arrows with a spread.",
		"effect": {"kind": "barrage", "damage_scale": 0.5, "shots": 6,
			"spread_degrees": 4.0, "vertical_spread_degrees": 1.4,
			"arrow_speed_scale": 1.05},
		"cues": [
			{"at": 0.22, "cue": "shot"},
			{"at": 0.34, "cue": "shot"},
			{"at": 0.46, "cue": "shot"},
			{"at": 0.58, "cue": "shot"},
			{"at": 0.70, "cue": "shot"},
			{"at": 0.82, "cue": "shot"},
		],
	},
	{
		"weapon_classes": Kit.RANGED, "families": [TYPE_BOW],
		"id": "triple_volley",
		"name": "TRIPLE FAN VOLLEY",
		"item": "bow_recurve",
		"stamina_cost": 32.0,
		"cooldown": 0.0,
		"duration": BOW_SHOT_SECONDS,
		"travel_seconds": 0.0,
		"speed_scale": 0.0,
		"sound": "volley",
		"animation": "Bow_Triple_Volley",
		"lean": 0.0,
		"icon": "res://assets/ui/abilities/triple_volley.png",
		"description": "Loose three arrows in one wide fan.",
		"effect": {"kind": "volley", "damage_scale": 0.7, "shots": 3,
			"spread_degrees": 5.0, "vertical_spread_degrees": 0.5,
			"arrow_speed_scale": 1.0},
		"cues": [{"at": 0.0, "cue": "volley"}],
	},
	{
		"weapon_classes": Kit.RANGED, "families": [TYPE_BOW],
		"id": "piercing_shot",
		"name": "LONG PIERCING SHOT",
		"item": "bow_long",
		"stamina_cost": 32.0,
		"cooldown": 0.0,
		"duration": BOW_SHOT_SECONDS,
		"travel_seconds": 0.0,
		"speed_scale": 0.0,
		"sound": "pierce",
		"animation": "Bow_Piercing_Shot",
		"lean": 0.0,
		"icon": "res://assets/ui/abilities/piercing_shot.png",
		"description": "A heavy arrow that punches through three bodies.",
		"effect": {"kind": "piercing_shot", "damage_scale": 1.3, "pierce": 3,
			"arrow_speed_scale": 1.5},
		"cues": [{"at": 0.0, "cue": "shot"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_SWORD],
		"id": "double_slash",
		"name": "DOUBLE SLASH",
		"item": "sword_short",
		"stamina_cost": 28.0,
		"cooldown": 0.0,
		"duration": 1.0,
		"travel_seconds": 0.0,
		"speed_scale": 0.0,
		"sound": "slash",
		"animation": "Sword_Double_Slash",
		"lean": 0.05,
		"icon": "res://assets/ui/abilities/double_slash.png",
		"description": "Two fast cuts across the front arc.",
		"effect": {"kind": "melee_arc", "damage_scale": 0.9, "arc_degrees": 150.0,
			"radius": 1.9, "stagger": 0.0},
		"cues": [
			{"at": 0.26, "cue": "arc"},
			{"at": 0.52, "cue": "arc"},
		],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_SWORD],
		"id": "lunge_thrust",
		"name": "LUNGING THRUST",
		"item": "sword_arming",
		"stamina_cost": 38.0,
		"cooldown": 0.0,
		"duration": 0.95,
		"travel_seconds": 0.24,
		"speed_scale": 4.05,
		"sound": "lunge",
		"aim": true,
		"animation": "Sword_Lunge_Thrust",
		"lean": 0.12,
		"icon": "res://assets/ui/abilities/lunge_thrust.png",
		"description": "A long dash that cuts through everything in its lane.",
		# The dash sweeps its lane every tick it travels, so a body it passes
		# through is hit once; the thrust at the end measures the old 2.45 m
		# reach with the same shared victim set.
		"effect": {"kind": "melee_arc", "damage_scale": 1.8, "arc_degrees": 55.0,
			"radius": 2.45, "stagger": 0.25, "path_damage": true,
			"path_radius": 1.35, "path_arc_degrees": 170.0,
			"dash_distance": 5.34},
		"cues": [
			{"at": 0.0, "cue": "dash"},
			{"at": 0.42, "cue": "arc"},
		],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_TWO_HAND],
		"id": "spin_slash",
		"name": "SPINNING AOE SPIN",
		"item": "sword_great",
		"stamina_cost": 48.0,
		"cooldown": 0.0,
		"duration": 0.3166667,
		"travel_seconds": 0.0,
		"speed_scale": 0.0,
		"sound": "spin",
		"animation": "Sword_Spin_Slash",
		"lean": 0.04,
		"spin": 1.0,
		"icon": "res://assets/ui/abilities/spin_slash.png",
		"description": "One full turn that cuts everything around you.",
		"effect": {"kind": "melee_ring", "damage_scale": 1.4, "radius": 2.9,
			"stagger": 0.2},
		# The wind-up gathers the blade before the ring cue spends the hit. The
		# whole turn lasts a third of its old time, so the beats crowd the start.
		"cues": [
			{"at": 0.06, "cue": "wind"},
			{"at": 0.16, "cue": "ring"},
		],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_DAGGER],
		"id": "backstab",
		"name": "BACKSTAB",
		"item": "dagger_iron",
		"stamina_cost": 30.0,
		"cooldown": 0.0,
		"duration": 0.9,
		"travel_seconds": 0.0,
		"speed_scale": 0.0,
		"sound": "backstab",
		"animation": "Dagger_Backstab",
		"lean": 0.16,
		"icon": "res://assets/ui/abilities/backstab.png",
		"description": "Blink behind a foe and drive the dagger through its back.",
		# The owning scene preflights the target before spending the cost; the
		# skill needs a live body under the crosshair to step behind.
		"effect": {"kind": "backstab", "damage_scale": 2.0, "radius": 1.2,
			"stagger": 0.35},
		"cues": [
			{"at": 0.20, "cue": "blink"},
			{"at": 0.50, "cue": "stab"},
		],
	},
	{
		"weapon_classes": Kit.STAFF, "families": [TYPE_STAFF],
		"id": "fireball",
		"name": "FIREBALL",
		"item": "staff_fire",
		"stamina_cost": 35.0,
		"cooldown": 0.0,
		"duration": 1.2,
		"travel_seconds": 0.0,
		"speed_scale": 0.0,
		"sound": "fire",
		"animation": "Staff_Fireball_Sling",
		"lean": -0.04,
		"icon": "res://assets/ui/abilities/fireball.png",
		"description": "Hurl a burning orb that bursts in a three-metre blast.",
		"effect": {"kind": "projectile", "projectile": "fireball",
			"damage_scale": 0.72, "radius": 3.0, "speed": 22.0, "pierce": 0},
		"cues": [{"at": 0.50, "cue": "cast"}],
	},
	{
		"weapon_classes": Kit.RANGED, "families": [TYPE_BOW],
		"id": "snap_shot",
		"name": "SNAP SHOT",
		"item": "bow_short",
		"stamina_cost": 18.0,
		"cooldown": 0.0,
		"duration": BOW_SHOT_SECONDS,
		"travel_seconds": 0.0,
		"speed_scale": 0.0,
		"sound": "barrage",
		"animation": "Bow_Barrage",
		"lean": 0.0,
		"icon": "res://assets/ui/abilities/snap_shot.png",
		"description": "The cheapest shot in the wood: one light arrow, loosed at "
			+ "once, whose head keeps working after it lands - 5 damage a second "
			+ "for 5 s.",
		# The starter's one edge is the poison: the shaft is cheap, but the body
		# it opens keeps paying. `warband_abilities` lays the dose on the body the
		# arrow found, so the figure is the body's loss each second.
		"effect": {"kind": "barrage", "damage_scale": 0.35, "shots": 1,
			"spread_degrees": 1.5, "vertical_spread_degrees": 0.0,
			"arrow_speed_scale": 0.9,
			"poison_dps": 5.0, "poison_seconds": 5.0},
		"cues": [{"at": 0.0, "cue": "shot"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_SWORD],
		"id": "quick_cut",
		"name": "QUICK CUT",
		"item": "sword_short",
		"stamina_cost": 14.0,
		"cooldown": 0.0,
		"duration": 0.7,
		"travel_seconds": 0.0,
		"speed_scale": 0.0,
		"sound": "slash",
		"animation": "Sword_Quick_Cut",
		"full_body_strike": true,
		"icon": "res://assets/ui/abilities/quick_cut.png",
		"description": "One plain cut across the front arc. The sword's first lesson.",
		"effect": {"kind": "melee_arc", "damage_scale": 0.8,
			"arc_degrees": 90.0, "radius": 1.6, "stagger": 0.0},
		"cues": [{"at": 0.30, "cue": "arc"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_TWO_HAND],
		"id": "heavy_swing",
		"name": "HEAVY SWING",
		"item": "sword_great",
		"stamina_cost": 24.0,
		"cooldown": 0.0,
		"duration": 0.9,
		"travel_seconds": 0.0,
		"speed_scale": 0.0,
		"sound": "slam",
		"animation": "Sword_High_Chop", "strike_leap": 0.06,
		"full_body_strike": true, "offhand_authored": true,
		"icon": "res://assets/ui/abilities/heavy_swing.png",
		"description": "The greatsword's first lesson: a slow, wide, honest swing.",
		"effect": {"kind": "melee_arc", "damage_scale": 0.8,
			"arc_degrees": 120.0, "radius": 1.9, "stagger": 0.1},
		"cues": [{"at": 0.38, "cue": "arc"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_DAGGER],
		"id": "quick_stab",
		"name": "QUICK STAB",
		"item": "dagger_iron",
		"stamina_cost": 12.0,
		"cooldown": 0.0,
		"duration": 0.55,
		"travel_seconds": 0.0,
		"speed_scale": 0.0,
		"sound": "stab",
		"animation": "Dagger_Quick_Stab",
		"full_body_strike": true,
		"icon": "res://assets/ui/abilities/quick_stab.png",
		"description": "A short forward stab. The narrow answer a dagger gets for free.",
		"effect": {"kind": "melee_arc", "damage_scale": 0.9,
			"arc_degrees": 55.0, "radius": 1.3, "stagger": 0.0},
		"cues": [{"at": 0.22, "cue": "arc"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_SHIELD],
		"id": "shield_shove",
		"name": "SHIELD SHOVE",
		"item": "shield_buckler",
		"stamina_cost": 12.0,
		"cooldown": 0.0,
		"duration": 0.7,
		"travel_seconds": 0.0,
		"speed_scale": 0.0,
		"sound": "bash",
		"animation": "Shield_Shove",
		"full_body_strike": true,
		"icon": "res://assets/ui/abilities/shield_shove.png",
		"description": "Push the foe back with a short shove after your shield stops a blow.",
		"effect": {"kind": "melee_arc", "damage_scale": 0.4,
			"arc_degrees": 90.0, "radius": 1.5, "stagger": 0.2},
		"cues": [{"at": 0.30, "cue": "arc"}],
	},
	{
		"weapon_classes": Kit.ALL, "families": [TYPE_ANY],
		"id": "focus",
		"name": "FOCUS",
		"item": "",
		"stamina_cost": 8.0,
		"cooldown": 0.0,
		"duration": 0.5,
		"travel_seconds": 0.0,
		"speed_scale": 0.0,
		"sound": "ward",
		"animation": "Ward_Focus",
		"lean": -0.02,
		"icon": "res://assets/ui/abilities/focus.png",
		"description": "For four seconds, a fifth of each blow is paid in stamina.",
		"effect": {"kind": "ward", "absorb": 0.2, "stamina_scale": 1.2,
			"seconds": 4.0},
		"cues": [{"at": 0.20, "cue": "ward"}],
	},
	{
		"weapon_classes": Kit.STAFF, "families": [TYPE_STAFF],
		"id": "bone_spear",
		"name": "BONE SPEAR",
		"item": "staff_bone",
		"stamina_cost": 32.0,
		"cooldown": 0.0,
		"duration": 1.15,
		"travel_seconds": 0.0,
		"speed_scale": 0.0,
		"sound": "bone",
		"animation": "Staff_Bone_Spear_Draw",
		"lean": 0.0,
		"icon": "res://assets/ui/abilities/bone_spear.png",
		"description": "A spectral bone lance that impales three bodies.",
		"effect": {"kind": "projectile", "projectile": "bone_spear",
			"damage_scale": 1.1, "radius": 0.0, "speed": 28.0, "pierce": 3},
		"cues": [{"at": 0.46, "cue": "cast"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_SHIELD],
		"id": "shield_bash",
		"name": "HEADBUTT",
		"item": "shield_buckler",
		"stamina_cost": 22.0,
		"cooldown": 0.0,
		"duration": 0.8,
		"travel_seconds": 0.16,
		"speed_scale": 0.55,
		"sound": "bash",
		"aim": true,
		"animation": "Shield_Bash",
		"lean": 0.10,
		"icon": "res://assets/ui/abilities/shield_bash.png",
		"description": "A short head-first shove that staggers the front arc.",
		"effect": {"kind": "melee_arc", "damage_scale": 1.5, "arc_degrees": 100.0,
			"radius": 1.7, "stagger": 0.55},
		"cues": [{"at": 0.26, "cue": "arc"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_SHIELD],
		"id": "shield_charge",
		"name": "SHIELD CHARGE",
		"item": "shield_kite",
		"stamina_cost": 35.0,
		"cooldown": 0.0,
		"duration": 1.15,
		"travel_seconds": 0.48,
		"speed_scale": 1.65,
		"aim": true,
		"sound": "charge",
		"animation": "Shield_Charge",
		"lean": 0.14,
		"icon": "res://assets/ui/abilities/shield_charge.png",
		"description": "Drive forward behind the shield face and bowl them over.",
		"effect": {"kind": "melee_arc", "damage_scale": 1.0, "arc_degrees": 130.0,
			"radius": 1.8, "stagger": 0.45},
		"cues": [
			{"at": 0.34, "cue": "arc"},
			{"at": 0.58, "cue": "arc"},
		],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_SHIELD],
		"id": "shield_slam",
		"name": "GROUND SHIELD SLAM",
		"item": "shield_tower",
		"stamina_cost": 40.0,
		"cooldown": 0.0,
		"duration": 1.1,
		"travel_seconds": 0.0,
		"speed_scale": 0.0,
		"sound": "slam",
		"animation": "Shield_Ground_Slam",
		"lean": 0.16,
		"icon": "res://assets/ui/abilities/shield_slam.png",
		"description": "Slam the tower shield down and shake everyone nearby.",
		"effect": {"kind": "melee_ring", "damage_scale": 2.2, "radius": 2.9,
			"stagger": 0.65},
		"cues": [{"at": 0.50, "cue": "ring"}],
	},
	{
		# A movement replacement for close-quarters attacks.
		"weapon_classes": Kit.MELEE, "families": [TYPE_ANY],
		"id": "dash",
		"name": "DASH",
		"item": "",
		"stamina_cost": 10.0,
		"cooldown": 0.0,
		"duration": 1.0,
		"travel_seconds": 1.0,
		"speed_scale": 2.0,
		"aim": true,
		"sound": "charge",
		"animation": "Sprint_Loop",
		"lean": 0.18,
		"icon": "res://assets/ui/abilities/dash.png",
		"description": "Sprint down the crosshair at double speed for one second.",
		# Presentation only, like the charge: the dash's own beat is the sprint
		# line, the afterimage and the takeoff ring.
		"cues": [{"at": 0.0, "cue": "dash"}],
	},
	{
		"weapon_classes": Kit.ALL, "families": [TYPE_ANY],
		"id": "energy_shield",
		"name": "ENERGY SHIELD",
		"item": "",
		"stamina_cost": 30.0,
		"cooldown": 0.0,
		"duration": 0.9,
		"travel_seconds": 0.0,
		"speed_scale": 0.0,
		"sound": "ward",
		"animation": "Ward_Energy_Shield",
		"lean": -0.03,
		"icon": "res://assets/ui/abilities/energy_shield.png",
		"description": "For nine seconds, the ward absorbs half of each blow at two stamina per damage absorbed.",
		# The ward is a timed body state, not a beat of damage: `absorb` is the
		# share of a hit moved onto stamina at `stamina_scale` times the cost.
		"effect": {"kind": "ward", "absorb": 0.5, "stamina_scale": 2.0,
			"seconds": 9.0},
		"cues": [{"at": 0.42, "cue": "ward"}],
	},
	# Additional skills discovered during a run.
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_SWORD],
		"id": "butchers_cut", "name": "BUTCHER'S CUT", "item": "sword_short",
		"stamina_cost": 25.0,
		"cooldown": 0.0, "duration": 0.6, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "slash", "animation": "Sword_Double_Slash",
		"lean": 0.04,
		"icon": "res://assets/ui/abilities/butchers_cut.png",
		"description": "A hooked cut that opens the body up.",
		"effect": {"kind": "melee_arc", "damage_scale": 0.9, "arc_degrees": 100.0,
			"radius": 2.2, "stagger": 0.15},
		"cues": [{"at": 0.30, "cue": "arc"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_SWORD],
		"id": "gut_hook", "name": "GUT HOOK", "item": "sword_short",
		"stamina_cost": 30.0,
		"cooldown": 0.0, "duration": 0.7, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "slash", "animation": "Sword_Undercut", "full_body_strike": true,
		"icon": "res://assets/ui/abilities/gut_hook.png",
		"description": "One narrow cut straight up under the ribs.",
		"effect": {"kind": "melee_arc", "damage_scale": 1.4, "arc_degrees": 45.0,
			"radius": 2.3, "stagger": 0.2},
		"cues": [{"at": 0.34, "cue": "arc"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_DAGGER],
		"id": "knife_work", "name": "KNIFE WORK", "item": "dagger_iron",
		"stamina_cost": 20.0,
		"cooldown": 0.0, "duration": 0.36, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "stab", "animation": "Sword_Double_Slash",
		"lean": 0.03,
		"icon": "res://assets/ui/abilities/knife_work.png",
		"description": "Three fast stabs thrown from the hip.",
		"effect": {"kind": "melee_arc", "damage_scale": 0.8, "arc_degrees": 70.0,
			"radius": 1.35, "stagger": 0.1},
		"cues": [{"at": 0.10, "cue": "arc"}, {"at": 0.20, "cue": "arc"},
			{"at": 0.30, "cue": "arc"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_TWO_HAND],
		"id": "ground_breaker", "name": "GROUND BREAKER", "item": "sword_great",
		"stamina_cost": 80.0,
		"cooldown": 0.0, "duration": 0.85, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "slam", "animation": "Sword_High_Chop", "full_body_strike": true, "offhand_authored": true,
		"icon": "res://assets/ui/abilities/ground_breaker.png",
		"description": "The haft comes down on the ground and the ring goes out.",
		"effect": {"kind": "melee_ring", "damage_scale": 1.2, "arc_degrees": 360.0,
			"radius": 3.0, "stagger": 1.5},
		"cues": [{"at": 0.42, "cue": "ring"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_TWO_HAND],
		"id": "wide_sweep", "name": "WIDE SWEEP", "item": "sword_great",
		"stamina_cost": 40.0,
		"cooldown": 0.0, "duration": 0.75, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "slash", "animation": "Sword_Wide_Sweep",
		"lean": 0.10, "offhand_authored": true,
		"icon": "res://assets/ui/abilities/wide_sweep.png",
		"description": "Everything in front of you, all at once.",
		"effect": {"kind": "melee_arc", "damage_scale": 0.8, "arc_degrees": 220.0,
			"radius": 2.7, "stagger": 0.3},
		"cues": [{"at": 0.38, "cue": "arc"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_TWO_HAND],
		"id": "executioner", "name": "EXECUTIONER", "item": "sword_great",
		"stamina_cost": 60.0,
		"cooldown": 0.0, "duration": 0.9, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "slash", "animation": "Sword_High_Chop", "full_body_strike": true, "offhand_authored": true,
		"strike_leap": 0.12,
		"icon": "res://assets/ui/abilities/executioner.png",
		"description": "A deliberate overhead that ends a wounded body.",
		"effect": {"kind": "melee_arc", "damage_scale": 2.2, "arc_degrees": 60.0,
			"radius": 2.2, "stagger": 0.4},
		"cues": [{"at": 0.46, "cue": "arc"}],
	},
	{
		"weapon_classes": Kit.RANGED, "families": [TYPE_BOW],
		"id": "rain_of_ash", "name": "RAIN OF ASH", "item": "bow_short",
		"stamina_cost": 40.0,
		"cooldown": 0.0, "duration": BOW_SHOT_SECONDS, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "barrage", "animation": "Bow_Barrage",
		"lean": 0.0,
		"icon": "res://assets/ui/abilities/rain_of_ash.png",
		"description": "Loose eight shafts in a broad, rising spread.",
		"effect": {"kind": "barrage", "damage_scale": 0.5, "shots": 8,
			"spread_degrees": 6.0, "vertical_spread_degrees": 2.0,
			"arrow_speed_scale": 1.1},
		"cues": [
			{"at": 0.0, "cue": "shot"}, {"at": 0.0, "cue": "shot"},
			{"at": 0.0, "cue": "shot"}, {"at": 0.0, "cue": "shot"},
			{"at": 0.0, "cue": "shot"}, {"at": 0.0, "cue": "shot"},
			{"at": 0.0, "cue": "shot"}, {"at": 0.0, "cue": "shot"},
		],
	},
	{
		"weapon_classes": Kit.RANGED, "families": [TYPE_BOW],
		"id": "skewer", "name": "SKEWER", "item": "bow_long",
		"stamina_cost": 50.0,
		"cooldown": 0.0, "duration": BOW_SHOT_SECONDS, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "pierce", "animation": "Bow_Barrage",
		"lean": 0.0,
		"icon": "res://assets/ui/abilities/skewer.png",
		"description": "One shaft down the line, through whoever is standing in it.",
		"effect": {"kind": "piercing_shot", "damage_scale": 1.9, "pierce": 5},
		"cues": [{"at": 0.0, "cue": "shot"}],
	},
	{
		"weapon_classes": Kit.STAFF, "families": [TYPE_STAFF],
		"id": "cinder_lance", "name": "CINDER LANCE", "item": "staff_fire",
		"stamina_cost": 45.0,
		"cooldown": 0.0, "duration": 0.55, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "fire", "animation": "Staff_Cinder_Lance",
		"lean": 0.02,
		"icon": "res://assets/ui/abilities/cinder_lance.png",
		"description": "A lance of fire down the crosshair, straight through a rank.",
		"effect": {"kind": "projectile", "damage_scale": 1.4, "radius": 0.0,
			"speed": 26.0, "pierce": 4, "projectile": "fireball"},
		"cues": [{"at": 0.26, "cue": "cast"}],
	},
	{
		# A held ray, not a bolt: the scene spawns one beam for the length of the
		# cast and it burns every body its line crosses on a fixed tick. The
		# authored `damage_scale` is the share of the staff's base a body loses
		# each **second**, which is why this row's price is read as DPS rather
		# than as one blow - 50 damage a second off the Ember Staff's 50.
		"weapon_classes": Kit.STAFF, "families": [TYPE_STAFF],
		"id": "fire_ray", "name": "FIRE RAY", "item": "staff_fire",
		"stamina_cost": 65.0,
		"cooldown": 0.0, "duration": 2.4, "travel_seconds": 0.0,
		"speed_scale": 0.0,
		"sound": "fire", "animation": "Staff_Fire_Ray",
		"lean": -0.02,
		"icon": "res://assets/ui/abilities/fire_ray.png",
		"description": "Hold fire on a sixteen-metre line. The burn stops if the channel breaks.",
		"effect": {"kind": "beam", "damage_scale": 1.0, "range": 16.0,
			"radius": 0.55, "tick_seconds": 0.2, "stagger": 0.0},
		"cues": [{"at": 0.0, "cue": "beam"}],
	},
	{
		"weapon_classes": Kit.STAFF, "families": [TYPE_STAFF],
		"id": "grave_bloom", "name": "GRAVE BLOOM", "item": "staff_bone",
		"stamina_cost": 55.0,
		"cooldown": 0.0, "duration": 0.7, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "bone", "animation": "Staff_Grave_Bloom",
		"lean": 0.0,
		"icon": "res://assets/ui/abilities/grave_bloom.png",
		"description": "A bloom of bone that opens where the aim point lands.",
		"effect": {"kind": "projectile", "damage_scale": 1.0, "radius": 4.0,
			"speed": 14.0, "pierce": 0, "projectile": "bone"},
		"cues": [{"at": 0.34, "cue": "cast"}],
	},
	{
		"weapon_classes": Kit.STAFF, "families": [TYPE_STAFF],
		"id": "ember_ward", "name": "EMBER WARD", "item": "staff_fire",
		"stamina_cost": 40.0,
		"cooldown": 0.0, "duration": 0.6, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "ward", "animation": "Staff_Ember_Ward",
		"lean": -0.03,
		"icon": "res://assets/ui/abilities/ember_ward.png",
		"description": "A short ward: four tenths of every blow paid in stamina.",
		"effect": {"kind": "ward", "absorb": 0.4, "stamina_scale": 2.0, "seconds": 6.0},
		"cues": [{"at": 0.30, "cue": "ward"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_SHIELD],
		"id": "rebuke", "name": "REBUKE", "item": "shield_buckler",
		"stamina_cost": 25.0,
		"cooldown": 0.0, "duration": 0.65, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "bash", "animation": "Shield_Bash",
		"lean": 0.0,
		"icon": "res://assets/ui/abilities/rebuke.png",
		"description": "Catch the front rank with the rim of the board and stagger it for a second.",
		"effect": {"kind": "melee_arc", "damage_scale": 1.3, "arc_degrees": 90.0,
			"radius": 2.0, "stagger": 1.0},
		"cues": [{"at": 0.32, "cue": "arc"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_ANY],
		"id": "three_strike", "name": "THREE STRIKE", "item": "sword_short",
		"stamina_cost": 35.0,
		"cooldown": 0.0, "duration": 0.8, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "slash", "animation": "Sword_Three_Strike",
		# The clip authors its own weight shift and lean, and both of its wrists:
		# `Sword_Three_Strike` is the one clip where a dual pair swings two
		# blades, so the rig must not re-solve the off arm to the carry pose.
		"lean": 0.0, "offhand_authored": true,
		"icon": "res://assets/ui/abilities/three_strike.png",
		"description": "Three sweeping cuts: right blade, left blade, then both together.",
		# One wave per cue, each on the frame its cut lands in the clip (0.20,
		# 0.50 and 0.80 of it). Each wave is its own cut through the front arc and
		# stops at `victims_per_wave` bodies, so the skill reaches at most nine -
		# three waves of three, never one blade re-cutting the same rank. Each
		# wave also sends out its own ripple.
		"effect": {"kind": "melee_wave", "damage_scale": 0.8, "radius": 2.4,
			"arc_degrees": 130.0, "stagger": 0.18, "victims_per_wave": 3,
			"wave_scales": [0.7, 0.7, 1.5], "wave_sides": [1.0, -1.0, 0.0],
			"glow_seconds": 0.8},
		"cues": [
			{"at": 0.16, "cue": "wave"},
			{"at": 0.40, "cue": "wave"},
			{"at": 0.64, "cue": "wave"},
		],
	},
	{
		"weapon_classes": Kit.ALL, "families": [TYPE_ANY],
		"id": "stone_skin", "name": "STONE SKIN", "item": "",
		"stamina_cost": 30.0,
		"cooldown": 0.0, "duration": 0.5, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "ward", "animation": "Ward_Stone_Skin",
		"lean": -0.02,
		"icon": "res://assets/ui/abilities/stone_skin.png",
		"description": "A ward off the cord: a third of every blow is paid in stamina.",
		# `item` is empty on purpose: the cord is the ward, so the skill is the
		# same on a bare body as on a blade and its damage figure is never read.
		"effect": {"kind": "ward", "absorb": 0.33, "stamina_scale": 1.6, "seconds": 5.0},
		"cues": [{"at": 0.20, "cue": "ward"}],
	},
	# Medicine uses the body's own channels.
	{
		"weapon_classes": Kit.ALL, "families": [TYPE_ANY],
		"id": "bandage",
		"name": "BANDAGE",
		"item": "",
		"stamina_cost": 0.0,
		"cooldown": 9.0,
		"duration": 0.0,
		"consume": "bandage",
		"icon": "res://assets/ui/abilities/bandage.png",
		"description": "Bind a wound: 35 health over three seconds, standing still.",
	},
	{
		"weapon_classes": Kit.ALL, "families": [TYPE_ANY],
		"id": "healing_potion",
		"name": "HEALING POTION",
		"item": "",
		"stamina_cost": 0.0,
		"cooldown": 12.0,
		"duration": 0.0,
		"consume": "potion",
		"icon": "res://assets/ui/abilities/healing_potion.png",
		"description": "Drink a healing potion: 50 health at once.",
	},
	# Append only: the rig and runner replicate the index, including the two
	# consumables above. The signature selects art, never a skill or its clock.
	{
		"weapon_classes": Kit.RANGED, "families": [TYPE_BOW],
		"id": "twin_nock", "name": "TWIN NOCK", "item": "bow_short",
		"stamina_cost": 22.0,
		"cooldown": 0.0, "duration": BOW_SHOT_SECONDS, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "volley", "animation": "Bow_Triple_Volley", "signature": "triple_volley",
		"lean": 0.0, "icon": "res://assets/ui/abilities/twin_nock.png",
		"description": "Loose two shafts together, one to each side of the crosshair.",
		"effect": {"kind": "volley", "damage_scale": 0.55, "shots": 2,
			"spread_degrees": 3.0, "vertical_spread_degrees": 0.0, "arrow_speed_scale": 1.0},
		"cues": [{"at": 0.0, "cue": "volley"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_SWORD],
		"id": "crosscut", "name": "CROSSCUT", "item": "sword_short",
		"stamina_cost": 20.0,
		"cooldown": 0.0, "duration": 0.75, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "slash", "animation": "Sword_Double_Slash", "signature": "double_slash",
		"lean": 0.04, "icon": "res://assets/ui/abilities/crosscut.png",
		"description": "Cut across the body and back again. Both cuts can catch the same foe.",
		"effect": {"kind": "melee_arc", "damage_scale": 0.58,
			"arc_degrees": 80.0, "radius": 1.55, "stagger": 0.0},
		"cues": [{"at": 0.195, "cue": "arc"}, {"at": 0.39, "cue": "arc"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_TWO_HAND],
		"id": "fault_stamp", "name": "FAULT STAMP", "item": "sword_great",
		"stamina_cost": 30.0,
		"cooldown": 0.0, "duration": 0.82, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "slam", "animation": "Sword_High_Chop", "full_body_strike": true, "offhand_authored": true, "signature": "ground_breaker",
		"strike_leap": 0.15,
		"icon": "res://assets/ui/abilities/fault_stamp.png",
		"description": "Strike the ground at your feet to stagger foes on every side.",
		"effect": {"kind": "melee_ring", "damage_scale": 0.55,
			"arc_degrees": 360.0, "radius": 2.0, "stagger": 0.36, "require_sight": true},
		"cues": [{"at": 0.49, "cue": "ring"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_DAGGER],
		"id": "needle_rush", "name": "NEEDLE RUSH", "item": "dagger_iron",
		"stamina_cost": 18.0,
		"cooldown": 0.0, "duration": 0.50, "travel_seconds": 0.16, "speed_scale": 1.5,
		"aim": true, "sound": "stab", "animation": "Dagger_Stab", "signature": "quick_stab",
		"lean": 0.08, "icon": "res://assets/ui/abilities/needle_rush.png",
		"description": "Step down the crosshair and drive the point straight ahead.",
		"effect": {"kind": "melee_arc", "damage_scale": 1.2,
			"arc_degrees": 40.0, "radius": 1.2, "stagger": 0.08},
		"cues": [{"at": 0.22, "cue": "arc"}],
	},
	{
		"weapon_classes": Kit.STAFF, "families": [TYPE_STAFF],
		"id": "splinter_bolt", "name": "SPLINTER BOLT", "item": "staff_bone",
		"stamina_cost": 24.0,
		"cooldown": 0.0, "duration": 0.70, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "bone", "animation": "Staff_Bone_Spear_Draw", "signature": "bone_spear",
		"lean": 0.0, "icon": "res://assets/ui/abilities/splinter_bolt.png",
		"description": "Send a splinter through the first foe and into the next. No blast.",
		"effect": {"kind": "projectile", "projectile": "bone_spear", "damage_scale": 0.64,
			"speed": 34.0, "radius": 0.0, "pierce": 1},
		"cues": [{"at": 0.28, "cue": "cast"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_SHIELD],
		"id": "rim_hook", "name": "RIM HOOK", "item": "shield_buckler",
		"stamina_cost": 17.0,
		"cooldown": 0.0, "duration": 0.65, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "bash", "animation": "Shield_Bash", "signature": "shield_bash",
		"lean": 0.07, "icon": "res://assets/ui/abilities/rim_hook.png",
		"description": "Catch a foe with the shield rim. A narrower blow with a longer stagger.",
		"effect": {"kind": "melee_arc", "damage_scale": 0.75,
			"arc_degrees": 48.0, "radius": 1.4, "stagger": 0.65},
		"cues": [{"at": 0.22, "cue": "arc"}],
	},
	# A specialty lists the PlayerState profile indices within its starter family.
	# `item` is the damage price and the actual kit worn in rehearsal.
	{
		"weapon_classes": Kit.RANGED, "families": [TYPE_BOW],
		"id": "heron_flight", "name": "HERON FLIGHT", "item": "bow_recurve",
		"starter_profiles": [0, 1, 2],
		"stamina_cost": 26.0, "cooldown": 0.0, "duration": BOW_SHOT_SECONDS,
		"travel_seconds": 0.0, "speed_scale": 0.0, "lean": 0.0,
		"sound": "barrage", "animation": "Bow_Heron_Flight", "full_body_strike": true,
		"icon": "res://assets/ui/abilities/heron_flight.png",
		"description": "Loose three light arrows in succession, tracing a shallow fan.",
		"effect": {"kind": "barrage", "damage_scale": 0.35, "shots": 3,
			"spread_degrees": 2.5, "arrow_speed_scale": 1.05},
		"cues": [{"at": 0.0, "cue": "shot"}, {"at": 0.09, "cue": "shot"},
			{"at": 0.18, "cue": "shot"}],
	},
	{
		"weapon_classes": Kit.RANGED, "families": [TYPE_BOW],
		"id": "belfry_bolt", "name": "BELFRY BOLT", "item": "xbow_heavy",
		"starter_profiles": [3, 4],
		"stamina_cost": 27.0, "cooldown": 0.0, "duration": BOW_SHOT_SECONDS,
		"travel_seconds": 0.0, "speed_scale": 0.0, "lean": 0.0,
		"sound": "pierce", "animation": "Bow_Belfry_Bolt", "full_body_strike": true,
		"icon": "res://assets/ui/abilities/belfry_bolt.png",
		"description": "Send one heavy bolt through the front rank and into the next.",
		"effect": {"kind": "piercing_shot", "damage_scale": 0.92,
			"pierce": 1, "arrow_speed_scale": 1.35},
		"cues": [{"at": 0.0, "cue": "shot"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_SWORD],
		"id": "silk_reprise", "name": "SILK REPRISE", "item": "sword_arming",
		"starter_profiles": [0, 1],
		"stamina_cost": 22.0, "cooldown": 0.0, "duration": 0.80,
		"travel_seconds": 0.0, "speed_scale": 0.0, "full_body_strike": true,
		"sound": "slash", "animation": "Sword_Silk_Reprise",
		"icon": "res://assets/ui/abilities/silk_reprise.png",
		"description": "Brush the guard aside with a light cut, then turn the edge back hard.",
		"effect": {"kind": "melee_wave", "damage_scale": 1.0, "radius": 1.75,
			"arc_degrees": 76.0, "stagger": 0.12, "victims_per_wave": 2,
			"wave_scales": [0.32, 0.85], "wave_sides": [1.0, -1.0]},
		"cues": [{"at": 0.20, "cue": "wave"}, {"at": 0.42, "cue": "wave"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_TWO_HAND],
		"id": "meridian_fall", "name": "MERIDIAN FALL", "item": "sword_great",
		"starter_profiles": [2],
		"stamina_cost": 32.0, "cooldown": 0.0, "duration": 1.02,
		"travel_seconds": 0.0, "speed_scale": 0.0, "lean": 0.04,
		"sound": "slam", "animation": "Sword_High_Chop", "full_body_strike": true, "offhand_authored": true,
		"icon": "res://assets/ui/abilities/meridian_fall.png",
		"description": "Raise the greatsword high and drop its weight across the front rank.",
		"effect": {"kind": "melee_arc", "damage_scale": 1.15, "radius": 2.25,
			"arc_degrees": 115.0, "stagger": 0.30},
		"cues": [{"at": 0.48, "cue": "arc"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_SWORD],
		"id": "amber_hew", "name": "AMBER HEW", "item": "axe_makeshift",
		"starter_profiles": [5],
		"stamina_cost": 27.0, "cooldown": 0.0, "duration": 0.96,
		"travel_seconds": 0.0, "speed_scale": 0.0, "full_body_strike": true,
		"sound": "slam", "animation": "Sword_Amber_Hew",
		"icon": "res://assets/ui/abilities/amber_hew.png",
		"description": "Hook the axe head across their line and bring it down to break their footing.",
		"effect": {"kind": "melee_arc", "damage_scale": 1.30, "radius": 1.95,
			"arc_degrees": 125.0, "stagger": 0.72},
		"cues": [{"at": 0.52, "cue": "arc"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_SWORD, TYPE_TWO_HAND],
		"id": "cairn_choir", "name": "CAIRN CHOIR", "item": "branch_heavy",
		"starter_profiles": [3, 4],
		"stamina_cost": 28.0, "cooldown": 0.0, "duration": 0.92,
		"travel_seconds": 0.0, "speed_scale": 0.0, "full_body_strike": true, "offhand_authored": true,
		"sound": "slam", "animation": "Sword_Cairn_Choir",
		"icon": "res://assets/ui/abilities/cairn_choir.png",
		"description": "Strike the earth. Two close aftershocks rattle exposed foes on every side.",
		"effect": {"kind": "melee_ring", "damage_scale": 0.85, "radius": 2.15,
			"arc_degrees": 360.0, "stagger": 0.20, "require_sight": true},
		"cues": [{"at": 0.42, "cue": "ring"}, {"at": 0.68, "cue": "ring"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_DAGGER],
		"id": "moth_stitch", "name": "MOTH STITCH", "item": "dagger_iron",
		"starter_profiles": [0, 1, 2],
		"stamina_cost": 16.0, "cooldown": 0.0, "duration": 0.44,
		"travel_seconds": 0.0, "speed_scale": 0.0, "lean": 0.06,
		"sound": "stab", "animation": "Dagger_Stab",
		"icon": "res://assets/ui/abilities/moth_stitch.png",
		"description": "Slip the point in and out twice through the same narrow opening.",
		"effect": {"kind": "melee_arc", "damage_scale": 0.82, "radius": 1.35,
			"arc_degrees": 36.0, "stagger": 0.05},
		"cues": [{"at": 0.12, "cue": "arc"}, {"at": 0.24, "cue": "arc"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_TWO_HAND],
		"id": "reedwake", "name": "REEDWAKE", "item": "javelin_iron",
		"starter_profiles": [6],
		"stamina_cost": 23.0, "cooldown": 0.0, "duration": 0.68,
		"travel_seconds": 0.18, "speed_scale": 1.65, "aim": true, "full_body_strike": true, "offhand_authored": true,
		"sound": "lunge", "animation": "Sword_Reedwake",
		"icon": "res://assets/ui/abilities/reedwake.png",
		"description": "Step down the crosshair and thrust to the full reach of the shaft.",
		"effect": {"kind": "melee_arc", "damage_scale": 1.32, "radius": 2.85,
			"arc_degrees": 30.0, "stagger": 0.23},
		"cues": [{"at": 0.0, "cue": "dash"}, {"at": 0.23, "cue": "arc"}],
	},
	{
		"weapon_classes": Kit.STAFF, "families": [TYPE_STAFF],
		"id": "orrery_seed", "name": "ORRERY SEED", "item": "staff_fire",
		"starter_profiles": [0, 1],
		"stamina_cost": 31.0, "cooldown": 0.0, "duration": 0.86,
		"travel_seconds": 0.0, "speed_scale": 0.0, "full_body_strike": true,
		"sound": "fire", "animation": "Staff_Orrery_Seed",
		"icon": "res://assets/ui/abilities/orrery_seed.png",
		"description": "Cast a turning seed through one body. Its next impact opens a small starburst.",
		"effect": {"kind": "projectile", "projectile": "orrery_seed", "damage_scale": 0.60,
			"speed": 17.0, "pierce": 1, "radius": 2.4},
		"cues": [{"at": 0.36, "cue": "cast"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_SHIELD],
		"id": "tidegate", "name": "TIDEGATE", "item": "shield_kite",
		"stamina_cost": 21.0, "cooldown": 0.0, "duration": 0.64,
		"travel_seconds": 0.20, "speed_scale": 0.95, "aim": true, "full_body_strike": true,
		"sound": "bash", "animation": "Shield_Tidegate",
		"icon": "res://assets/ui/abilities/tidegate.png",
		"description": "Step into the line and sweep it back with the broad face of the shield.",
		"effect": {"kind": "melee_arc", "damage_scale": 0.85, "radius": 1.7,
			"arc_degrees": 138.0, "stagger": 0.72},
		"cues": [{"at": 0.26, "cue": "arc"}],
	},
	{
		"weapon_classes": Kit.MELEE, "families": [TYPE_STAFF],
		"id": "ember_edge", "name": "EMBER EDGE", "item": "staff_fire",
		"starter_profiles": [0],
		"stamina_cost": 18.0,
		"trigger": "melee_hit", "proc_chance": 0.5,
		"icon": "res://assets/ui/abilities/ember_edge.png",
		"description": "Ember Staff only. Melee hits: 50% chance to ignite both ends for 7s; success refreshes. " +
			"While lit, hits burst for 18 fire (rank 1) in 0.7m, scaling with melee and spell damage. Right click casts Fireball.",
		"effect": {"kind": "weapon_imbue", "seconds": 7.0, "damage": 18.0, "splash_radius": 0.7},
	},
]

static var _icon_cache: Dictionary = {}
static var _by_id: Dictionary = {}
static var _specialties: Dictionary = {} # starter family -> catalog profile index -> ability ids


static func _static_init() -> void:
	for ability: Dictionary in ABILITIES:
		_by_id[str(ability.id)] = ability
		if ability.has("starter_profiles"):
			for family in families_of(ability):
				if not _specialties.has(family):
					_specialties[family] = {}
				for profile in ability.starter_profiles:
					if not _specialties[family].has(profile):
						_specialties[family][profile] = []
					_specialties[family][profile].append(str(ability.id))


static func by_id(id: String) -> Dictionary:
	return _by_id.get(id, {})


## ID-only presentation events resolve the same art as the performed definition.
## Costs, damage, grants and wire indices always belong to the original id.
static func signature_id(id: String) -> String:
	return str(by_id(id).get("signature", id))


## Payload classification, independent of whether the ability owns a performance.
static func is_melee(definition: Dictionary) -> bool:
	return (Traits.of(definition) & Traits.Trait.MELEE) != 0


## These effects run on the cast clock, independently of the body's current
## action. A bow loose, a melee strike and committed travel still own it.
static func is_spell(definition: Dictionary) -> bool:
	var traits := Traits.of(definition)
	return (traits & (Traits.Trait.BEAM | Traits.Trait.WARD)) != 0 \
		or ((traits & Traits.Trait.PROJECTILE) != 0 and (traits & Traits.Trait.ARROW) == 0)


## Skills that cannot be performed from a crouch. A blade swings over the whole
## skeleton, and a committed dash would slide a folded-over body along the
## floor; only the casts keep the crouch layer.
static func needs_standing(definition: Dictionary) -> bool:
	return not on_melee_hit(definition) and (is_melee(definition) or float(definition.get("speed_scale", 0.0)) > 0.0)


## A committed step travels down the crosshair instead of the body's heading.
static func follows_aim(definition: Dictionary) -> bool:
	return bool(definition.get("aim", false))


## Compact wire code for the animation/replication scalars. Index 0 is the
## first authored ability, so a packed zero never means a real ability.
static func index_of(id: String) -> int:
	for index in ABILITIES.size():
		if str(ABILITIES[index].id) == id:
			return index
	return -1


static func by_index(index: int) -> Dictionary:
	if index < 0 or index >= ABILITIES.size():
		return {}
	return ABILITIES[index]


## Catalog damage baseline for the rig currently performing the effect.
static func main_item(rig) -> String:
	if not is_instance_valid(rig):
		return ""
	match str(rig.weapon):
		"bow":
			return BOW_ITEMS[clampi(int(rig.bow_index), 0, BOW_ITEMS.size() - 1)]
		"dagger":
			return "dagger_iron"
		"sword":
			if bool(rig.staff_active):
				return STAFF_ITEMS[clampi(int(rig.staff_index), 0, STAFF_ITEMS.size() - 1)]
			return SWORD_ITEMS[clampi(int(rig.sword_index), 0, SWORD_ITEMS.size() - 1)]
		"dual":
			if rig.get("player_hands") and not str(rig.held_main_id).is_empty():
				return str(rig.held_main_id)
			return SWORD_ITEMS[clampi(int(rig.sword_index), 0, 1)]
	return ""



## Medicine has dedicated controls and never enters a proc roll.
const CONSUMABLE_IDS := ["bandage", "healing_potion"]


static func primary_family(rig) -> String:
	if not is_instance_valid(rig):
		return ""
	match str(rig.get("weapon")):
		"bow": return TYPE_BOW
		"dagger": return TYPE_DAGGER
		"sword", "dual":
			if bool(rig.get("staff_active")): return TYPE_STAFF
			if rig.get("main_hand_kind") == "dagger": return TYPE_DAGGER
			return TYPE_TWO_HAND if rig.has_method("swings_two_handed") and rig.swings_two_handed() else TYPE_SWORD
		"none", "": return TYPE_UNARMED
	return ""


static func primary_starter(rig) -> String:
	var family := primary_family(rig)
	if family.is_empty() or family == TYPE_UNARMED:
		return ""
	return _rig_choice(rig, family)


## RMB always has a base cast, even when the selected staff starter is on-hit.
static func staff_cast(rig) -> String:
	if primary_family(rig) != TYPE_STAFF:
		return ""
	var starter := primary_starter(rig)
	return starter if is_spell(by_id(starter)) else str(STARTER_BY_FAMILY[TYPE_STAFF])


static func _rig_choice(rig, family: String) -> String:
	var choices: Variant = rig.get("starter_choices")
	var choice: Variant = choices.get(family) if choices is Dictionary else null
	if not choice is String:
		return str(STARTER_BY_FAMILY.get(family, ""))
	if is_valid_starter_choice(family, choice):
		return choice
	return _starter_pick(family, choice, _rig_starter_item(rig, family))


## The same selection without a pose, for the canonical run inventory.
static func starter_for_item(item: Dictionary, choices: Dictionary) -> String:
	var family := starter_family_for_item(item)
	return _starter_pick(family, choices.get(family), item)


## A catalog item has one starter family: staff keeps its own choice even when
## it fits two-hand skills. Axes, clubs and javelins use their catalog grip.
static func starter_family_for_item(item: Dictionary) -> String:
	var category := str(item.get("category", ""))
	match str(item.get("kind", "")):
		"bow": return TYPE_BOW if category == "bow" else ""
		"staff": return TYPE_STAFF if category == "staff" else ""
		"dagger": return TYPE_DAGGER if category == "1h" else ""
		"sword":
			if category == "1h": return TYPE_SWORD
			if category == "2h": return TYPE_TWO_HAND
	return ""


## Only a real matching item can extend the family pair. A stale pick, an
## unknown family choice or a legacy body without item identity gets its default.
static func _starter_pick(family: String, choice: Variant, item: Dictionary) -> String:
	if choice is String and not choice.is_empty():
		if is_valid_starter_choice(family, choice):
			return choice
		if starter_family_for_item(item) == family and choice in _specialties_for(family, item):
			return choice
	return STARTER_BY_FAMILY.get(family, "")


## Archer resolves its held catalog ID against the current pose and index. Do
## not reconstruct it from the mode: that would turn a crossbow into a longbow.
static func _rig_starter_item(rig, family: String) -> Dictionary:
	if is_instance_valid(rig) and rig.has_method("starter_item_for_family"):
		return rig.starter_item_for_family(family)
	return {}




static func damage_for(definition: Dictionary, rig) -> float:
	var effect: Dictionary = definition.get("effect", {})
	if effect.is_empty() or str(effect.get("kind", "")) == "ward":
		return 0.0 # A dash or a ward never spends a hit from the held weapon.
	var item := str(definition.get("item", ""))
	if item.is_empty():
		item = main_item(rig)
	# A definition may author its own damage instead of a share of the item's, for
	# a skill whose price is not the piece it is fired from. Every ability in the
	# kit prices off its item: the base times `damage_scale`, then the rig's
	# channel (ranged, melee or spell) scales the result.
	var base := float(effect.get("damage", ITEM_DAMAGE.get(item, 0.0)))
	var share := float(effect.get("damage_scale", 1.0))
	if not is_instance_valid(rig):
		return base * share
	# Ranged trinkets scale arrows; melee trinkets scale blade skills and the
	# backstab; robe trinkets scale the staff's spells. The *item* the skill is
	# fired from decides which of the two ranged channels it rides, because a
	# bow's damage and a spell's damage are separate pools of modifiers. Every
	# scene reads this one function, so the frontier, the arena and the delve
	# cannot drift apart.
	match str(effect.get("kind", "")):
		"barrage", "volley", "piercing_shot", "projectile", "beam":
			if STAFF_ITEMS.has(item):
				return base * spell_scale(rig) * share
			# A flat weld belongs to the weapon. A fractional shaft takes that
			# same fraction, not a full basic strike's weld on each of six arrows.
			return (base * ranged_scale(rig) + flat_bonus(rig, "flat_ranged")) * share
		"melee_arc", "melee_ring", "melee_wave", "backstab":
			var melee := (base * melee_scale(rig) + flat_bonus(rig, "flat_melee")) * share
			if AXE_EFFECTS.has(str(effect.get("kind", ""))) and swings_an_axe(rig):
				melee *= AXE_ABILITY_SCALE
			return melee
	return base * share


## True when the swinging hand holds an axe. The class is the rig's own answer -
## `swing_weapon_class` is the level every replica knows from the wire - so a
## skin that swaps the mesh keeps the rule, exactly as the throw's multiplier
## reads it.
static func swings_an_axe(rig) -> bool:
	if not is_instance_valid(rig) or not rig.has_method("swing_weapon_class"):
		return false
	return str(rig.swing_weapon_class("right")) == "axe"


static func ranged_scale(rig) -> float:
	if not is_instance_valid(rig) or not rig.has_method("ranged_scale"):
		return 1.0
	return float(rig.ranged_scale())


static func melee_scale(rig) -> float:
	if not is_instance_valid(rig) or not rig.has_method("melee_scale"):
		return 1.0
	return float(rig.melee_scale())


## The robe channel: a staff's spells scale with `spell_damage` and with nothing
## the bow wears.
static func spell_scale(rig) -> float:
	if not is_instance_valid(rig) or not rig.has_method("spell_scale"):
		return 1.0
	return float(rig.spell_scale())


## Flat damage, additive after every multiplier, in the weapon's own class.
static func flat_bonus(rig, key: String) -> float:
	if not is_instance_valid(rig) or not rig.has_method("flat_bonus"):
		return 0.0
	var value: Variant = rig.flat_bonus(key)
	return float(value) if value != null else 0.0


## The ward block of a definition, or {} for every other skill.
static func ward(definition: Dictionary) -> Dictionary:
	var effect: Dictionary = definition.get("effect", {})
	if str(effect.get("kind", "")) != "ward":
		return {}
	return effect


static func icon_texture(id: String) -> Texture2D:
	if _icon_cache.has(id):
		return _icon_cache[id]
	var path := str(by_id(id).get("icon", ""))
	var texture: Texture2D = null
	if not path.is_empty() and ResourceLoader.exists(path):
		texture = load(path) as Texture2D
	_icon_cache[id] = texture
	return texture
