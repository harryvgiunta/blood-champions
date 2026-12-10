extends RefCounted
## Ability definitions shared by every mode.
##
## An ability is data: the weapon family it belongs to, the catalog row its
## damage is priced off, its stamina cost, cooldown, duration, travel,
## animation, sound, icon and the effect the owning scene applies. `AbilityRunner`
## owns the lifecycle; controllers only supply authority and the current base
## movement speed. Add a new entry here, an icon beside it, and the same
## HUD/input/network path works for the next ability.
##
## A skill is opened at game time, by a run: an ABILITY chest stands three and
## keeps one, and the set clears when the run ends (`Warband.run_skills`). No
## skill is ever bought with keys or written to a campaign file. This file owns
## the two rules that make that work: `ABILITY_FAMILIES` tags each ability with
## the weapon families that can perform it, and `fits_rig`/`fits_gear` answer
## whether the hands a body is holding can perform it. A row may carry more than
## one tag and fits when any of them fits;
## `any` is the wildcard the body skills wear. An equipped skill whose tags do
## not fit the current hands is not on the bar; it stays in the equipped list and
## comes back with the other weapon set.
##
## The bar is five keys. The player assigns a skill to a key from the character
## screen's SKILLS page, and that skill fires from that key; the family starters
## its hands earn (Snap Shot, Quick Cut, Heavy Swing, Quick Stab, Fireball, Shield
## Shove, Charge, Focus) fill the first free keys behind the assigned ones. The
## bandage and the healing potion are not on the bar at all: they are the body's
## own two keys (`Z`/`V`), so medicine never costs a skill a slot. `granted` is the
## one layout every HUD, runner and network replica reads.
##
## The action clip is presentation. Uncommitted movement remains under player
## control; a travel window or strike_leap moves the capsule through physics.
## The equipped key performs a separately keyed body and weapon gesture on
## both peers. Bow looses still solve the real reticle on the press, not an
## invented draw time or baked missile path.
##
## `aim` decides where a committed step goes: the dash turns the body onto the
## live crosshair and travels down that line instead of the heading the key was
## pressed from. Every skill that travels (the lunge, the boss shove, the shield
## charge) declares it; a skill that holds its ground needs no direction.

## The hotbar: five keys, fired from the number row (1..5). A run upgrade may buy
## the bar more keys for that session (`MAX_SLOT_COUNT` is the ceiling, keys 6..0),
## and the skills a body may assign are laid exactly on the keys the player chose.
const SLOT_COUNT := 5
## The most keys a bar can ever have: the five it ships with plus five a session's
## legendary upgrade can buy. Nothing past this is drawn, assigned or fired.
const MAX_SLOT_COUNT := 10
const TrinketStats = preload("res://scripts/trinket_stats.gd")
## Budget for a performed bow gesture: instant first release, then recoil and
## recovery over the braced stance. Later authored looses share this window.
const BOW_SHOT_SECONDS := 0.26
## The free starter skill each weapon family carries. A body with hands that fit
## more than one family - a sword and a board, a one-handed sword - draws each
## fitting starter on its bar; the bare-hand Charge is the unarmed starter. A
## starter is automatic: it is never bought, and it is free with the weapon.
const STARTER_BY_FAMILY := {
	TYPE_BOW: "snap_shot",
	TYPE_SWORD: "quick_cut",
	TYPE_TWO_HAND: "heavy_swing",
	TYPE_DAGGER: "quick_stab",
	TYPE_STAFF: "fireball",
	TYPE_SHIELD: "shield_shove",
	TYPE_UNARMED: "charge",
	TYPE_ANY: "focus",
}
## Only equipment has a choice. Charge and Focus remain unconditional defaults.
const ALTERNATE_BY_FAMILY := {
	TYPE_BOW: "twin_nock",
	TYPE_SWORD: "crosscut",
	TYPE_TWO_HAND: "fault_stamp",
	TYPE_DAGGER: "needle_rush",
	TYPE_STAFF: "splinter_bolt",
	TYPE_SHIELD: "rim_hook",
}
## The marker a player body carries so `granted` lays its family starters. An AI
## body without it gets no starter; the bare-hand Charge is its own fallback.
const STARTER_GRANT := "family"
## The weapon families an ability belongs to. This is the "relevant to what the
## body is holding" layer: an ability is only on the bar while the rig carries a
## piece of one of its tag's families. A row may carry several tags and fits when
## any tag fits; `any` is the wildcard (the dash and the body's own wards), and
## `unarmed` is the bare-hand fallback.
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
## The `effect.kind`s an AI body may be issued: the shapes it can aim at another
## body and the scene can resolve off its own blow road. A ward (`stone_skin`,
## `energy_shield`, `ember_ward`) is a body state a mob has no pool for, a
## `backstab` needs a crosshair and a blink preflight a mob never runs, and
## `charge`/`dash` are the player's own legs - none of the three is written onto a
## clone's bar (`RangerClone.CASTABLE_KINDS`) or onto a recruit's
## (`RecruitCatalog.skill_for`).
const AI_KINDS := ["melee_arc", "melee_ring", "melee_wave",
	"barrage", "volley", "piercing_shot", "projectile"]
## Every combat ability's family tags, in catalog order. A row may wear several
## tags; `fits_rig`/`fits_gear` answer yes when any tag fits, so a skill shared by
## two families is usable from either kit. A family is not a grant: the player
## unlocks the ability once, and equips it on a body whose hands fit one of its
## tags.
const ABILITY_FAMILIES := {
	"charge": [TYPE_UNARMED],
	"snap_shot": [TYPE_BOW],
	"quick_cut": [TYPE_SWORD],
	"heavy_swing": [TYPE_TWO_HAND],
	"quick_stab": [TYPE_DAGGER],
	"shield_shove": [TYPE_SHIELD],
	"focus": [TYPE_ANY],
	"barrage": [TYPE_BOW],
	"triple_volley": [TYPE_BOW],
	"piercing_shot": [TYPE_BOW],
	"double_slash": [TYPE_SWORD],
	"lunge_thrust": [TYPE_SWORD],
	"spin_slash": [TYPE_TWO_HAND],
	"backstab": [TYPE_DAGGER],
	"fireball": [TYPE_STAFF],
	"bone_spear": [TYPE_STAFF],
	"shield_bash": [TYPE_SHIELD],
	"shield_charge": [TYPE_SHIELD],
	"shield_slam": [TYPE_SHIELD],
	"dash": [TYPE_ANY],
	"energy_shield": [TYPE_ANY],
	"butchers_cut": [TYPE_SWORD],
	"gut_hook": [TYPE_SWORD],
	"knife_work": [TYPE_DAGGER],
	"ground_breaker": [TYPE_TWO_HAND],
	"wide_sweep": [TYPE_TWO_HAND],
	"executioner": [TYPE_TWO_HAND],
	"rain_of_ash": [TYPE_BOW],
	"skewer": [TYPE_BOW],
	"cinder_lance": [TYPE_STAFF],
	"fire_ray": [TYPE_STAFF],
	"grave_bloom": [TYPE_STAFF],
	"ember_ward": [TYPE_STAFF],
	"rebuke": [TYPE_SHIELD],
	"three_strike": [TYPE_ANY],
	"stone_skin": [TYPE_ANY],
	"twin_nock": [TYPE_BOW],
	"crosscut": [TYPE_SWORD],
	"fault_stamp": [TYPE_TWO_HAND],
	"needle_rush": [TYPE_DAGGER],
	"splinter_bolt": [TYPE_STAFF],
	"rim_hook": [TYPE_SHIELD],
	"heron_flight": [TYPE_BOW],
	"belfry_bolt": [TYPE_BOW],
	"silk_reprise": [TYPE_SWORD],
	"meridian_fall": [TYPE_TWO_HAND],
	"amber_hew": [TYPE_SWORD],
	"cairn_choir": [TYPE_SWORD, TYPE_TWO_HAND],
	"moth_stitch": [TYPE_DAGGER],
	"reedwake": [TYPE_TWO_HAND],
	"orrery_seed": [TYPE_STAFF],
	"tidegate": [TYPE_SHIELD],
}
## The family tags an ability wears. Definitions without a row - a consumable,
## a test stub - ride every kit. The returned copy is safe for a caller to sort or
## join; the table itself stays untouched.
static func families_of(definition: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var raw: Variant = ABILITY_FAMILIES.get(str(definition.get("id", "")), null)
	if raw is Array:
		for family in raw:
			out.append(str(family))
	elif raw != null:
		out.append(str(raw))
	if out.is_empty():
		out.append(TYPE_ANY)
	return out


## The first tag: the family a list sorts by. `families_of` is the fitting answer.
static func type_of(definition: Dictionary) -> String:
	var families := families_of(definition)
	return str(families[0]) if not families.is_empty() else TYPE_ANY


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


## The original pair belongs to the family, even on rigs without a catalog item.
static func starter_options(family: String) -> Array[String]:
	var out: Array[String] = []
	if ALTERNATE_BY_FAMILY.has(family):
		out.append(STARTER_BY_FAMILY[family])
		out.append(ALTERNATE_BY_FAMILY[family])
	return out


## The armory adds the specialty for this particular equipment profile. The
## index is scoped to the starter family: bow 4 is a crossbow, two-hand 4 a limb.
static func starter_options_for_item(item: Dictionary) -> Array[String]:
	var family := starter_family_for_item(item)
	var out := starter_options(family)
	var specialty := _specialty_for(family, item)
	if not specialty.is_empty():
		out.append(specialty)
	return out


static func _specialty_for(family: String, item: Dictionary) -> String:
	var profiles: Dictionary = _specialties.get(family, {})
	return profiles.get(item.get("index"), "")


static func is_valid_item_starter(item: Dictionary, id: String) -> bool:
	var family := starter_family_for_item(item)
	return is_valid_starter_choice(family, id) \
		or (not id.is_empty() and id == _specialty_for(family, item))


static func is_valid_starter_choice(family: String, id: String) -> bool:
	return ALTERNATE_BY_FAMILY.has(family) and (
		id == STARTER_BY_FAMILY[family] or id == ALTERNATE_BY_FAMILY[family])


static func is_starter(id: String) -> bool:
	return STARTER_BY_FAMILY.find_key(id) != null or ALTERNATE_BY_FAMILY.find_key(id) != null \
		or by_id(id).has("starter_profiles")


## The bare-hand fallback and the consumables are automatic; they are not on
## the player's equip list and cannot be locked.
static func is_automatic(id: String) -> bool:
	return is_starter(id) or id == "charge" or CONSUMABLE_IDS.has(id)


static func is_unlockable(id: String) -> bool:
	return not is_automatic(id) and by_id(id).has("id")


## Every combat ability in catalog order, consumables excluded. The starter and
## the bare-hand fallback are in it; the rack and the book mark them automatic.
static func catalog_ids() -> Array[String]:
	var out: Array[String] = []
	for definition in ABILITIES:
		var id := str(definition.get("id", ""))
		if id.is_empty() or CONSUMABLE_IDS.has(id):
			continue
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
			return weapon in ["sword", "dual"] and not bool(rig.get("staff_active")) \
				and bool(rig.swings_two_handed())
		TYPE_SWORD:
			return (weapon == "sword" or (weapon == "dual" and rig.get("main_hand_kind") != "dagger")) \
				and not bool(rig.get("staff_active"))
	return false


## Ordinary tags are alternatives. A specialty also needs its actual weapon
## profile (including for AI that rolls directly from the whole catalog).
static func fits_rig(definition: Dictionary, rig) -> bool:
	for family in families_of(definition):
		if rig_fits_family(family, rig):
			if not definition.has("starter_profiles") or is_valid_item_starter(
					_rig_starter_item(rig, family), str(definition.id)):
				return true
	return false


## Does one family tag fit a catalog kit? `main` and `off` are the worn item rows
## (`{}` for an empty hand), so a roster record with no body can be judged by the
## same rule the rig uses. A two-hander counts as a sword as well as a two-hander.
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
			return str(off.get("category", "")) == "shield"
		TYPE_TWO_HAND:
			return is_sword and category == "2h"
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
	if definition.has("starter_profiles"):
		var hand := off if type_of(definition) == TYPE_SHIELD else main
		return is_valid_item_starter(hand, str(definition.id))
	return fits_any_family(families_of(definition), main, off)


## The catalog row an ability's damage is priced off. The weapon is no longer
## the grant, but the authored base (a shortbow's 30, a greatsword's 50, a
## shield's 18) still prices the skill wherever it is equipped.
static func base_item_of(definition: Dictionary) -> String:
	return str(definition.get("item", ""))


## Base damage per catalog item. A definition's `damage_scale` multiplies it.
const ITEM_DAMAGE := {
	"bow_short": 30.0,
	"bow_recurve": 38.0,
	"bow_long": 50.0,
	"xbow_heavy": 45.0,
	"sword_short": 30.0,
	"sword_arming": 38.0,
	"sword_great": 50.0,
	"axe_makeshift": 14.0,
	"branch_heavy": 15.0,
	"javelin_iron": 24.0,
	"dagger_iron": 14.0,
	"staff_fire": 50.0,
	"staff_bone": 50.0,
	"shield_buckler": 18.0,
	"shield_kite": 18.0,
	"shield_tower": 18.0,
}
const BOW_ITEMS := ["bow_short", "bow_recurve", "bow_long"]
const SWORD_ITEMS := ["sword_short", "sword_arming", "sword_great"]
const STAFF_ITEMS := ["staff_fire", "staff_bone"]
const SHIELD_ITEMS := ["shield_buckler", "shield_kite", "shield_tower"]
## Effect kinds that swing the body's own weapon. They play their authored
## blade clip over the whole skeleton, so the stance has to be upright before
## they start; a cast can layer over a crouch, a cut cannot.
const MELEE_EFFECTS := ["melee_arc", "melee_ring", "melee_wave", "backstab"]
const SPELL_EFFECTS := ["projectile", "beam", "ward"]
## A blade skill performed with an axe pays double. The hafted head carries
## weight a sword's edge does not, which is the same reason the piece lands for
## double when it is thrown (`ItemPassives.throw_scale`); the class, never the
## catalog id, decides it.
const AXE_ABILITY_SCALE := 2.0
## The melee effect kinds the axe's own weight rides. A backstab is the dagger's
## own lesson and stays dagger-priced however the other hand is filled.
const AXE_EFFECTS := ["melee_arc", "melee_ring", "melee_wave"]

## Stamina-priced skills can repeat as soon as their action ends; only free
## actions have a separate cooldown.
const ABILITIES := [
	{
		"id": "charge",
		"name": "CHARGE",
		"item": "",
		"slot": 0,
		"key": "SHIFT + 1",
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
		"id": "barrage",
		"name": "BARRAGE",
		"item": "bow_short",
		"slot": 0,
		"key": "SHIFT + 1",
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
		"id": "triple_volley",
		"name": "TRIPLE FAN VOLLEY",
		"item": "bow_recurve",
		"slot": 0,
		"key": "SHIFT + 1",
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
		"id": "piercing_shot",
		"name": "LONG PIERCING SHOT",
		"item": "bow_long",
		"slot": 0,
		"key": "SHIFT + 1",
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
		"id": "double_slash",
		"name": "DOUBLE SLASH",
		"item": "sword_short",
		"slot": 0,
		"key": "SHIFT + 1",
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
		"id": "lunge_thrust",
		"name": "LUNGING THRUST",
		"item": "sword_arming",
		"slot": 0,
		"key": "SHIFT + 1",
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
		"id": "spin_slash",
		"name": "SPINNING AOE SPIN",
		"item": "sword_great",
		"slot": 0,
		"key": "SHIFT + 1",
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
		"id": "backstab",
		"name": "BACKSTAB",
		"item": "dagger_iron",
		"slot": 0,
		"key": "SHIFT + 1",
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
		"id": "fireball",
		"name": "FIREBALL",
		"item": "staff_fire",
		"slot": 0,
		"key": "SHIFT + 1",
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
		"id": "snap_shot",
		"name": "SNAP SHOT",
		"item": "bow_short",
		"slot": 0,
		"key": "SHIFT + 1",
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
		"id": "quick_cut",
		"name": "QUICK CUT",
		"item": "sword_short",
		"slot": 0,
		"key": "SHIFT + 1",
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
		"id": "heavy_swing",
		"name": "HEAVY SWING",
		"item": "sword_great",
		"slot": 0,
		"key": "SHIFT + 1",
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
		"id": "quick_stab",
		"name": "QUICK STAB",
		"item": "dagger_iron",
		"slot": 0,
		"key": "SHIFT + 1",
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
		"id": "shield_shove",
		"name": "SHIELD SHOVE",
		"item": "shield_buckler",
		"slot": 1,
		"key": "SHIFT + 2",
		"stamina_cost": 12.0,
		"cooldown": 0.0,
		"duration": 0.7,
		"travel_seconds": 0.0,
		"speed_scale": 0.0,
		"sound": "bash",
		"animation": "Shield_Shove",
		"full_body_strike": true,
		"icon": "res://assets/ui/abilities/shield_shove.png",
		"description": "The board's free lesson: a short shove that makes room.",
		"effect": {"kind": "melee_arc", "damage_scale": 0.4,
			"arc_degrees": 90.0, "radius": 1.5, "stagger": 0.2},
		"cues": [{"at": 0.30, "cue": "arc"}],
	},
	{
		"id": "focus",
		"name": "FOCUS",
		"item": "",
		"slot": 0,
		"key": "SHIFT + 1",
		"stamina_cost": 8.0,
		"cooldown": 0.0,
		"duration": 0.5,
		"travel_seconds": 0.0,
		"speed_scale": 0.0,
		"sound": "ward",
		"animation": "Ward_Focus",
		"lean": -0.02,
		"icon": "res://assets/ui/abilities/focus.png",
		"description": "A small ward every body gets for free: a fifth of each blow paid in stamina.",
		"effect": {"kind": "ward", "absorb": 0.2, "stamina_scale": 1.2,
			"seconds": 4.0},
		"cues": [{"at": 0.20, "cue": "ward"}],
	},
	{
		"id": "bone_spear",
		"name": "BONE SPEAR",
		"item": "staff_bone",
		"slot": 0,
		"key": "SHIFT + 1",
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
		"id": "shield_bash",
		"name": "HEADBUTT",
		"item": "shield_buckler",
		"slot": 1,
		"key": "SHIFT + 2",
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
		"id": "shield_charge",
		"name": "SHIELD CHARGE",
		"item": "shield_kite",
		"slot": 1,
		"key": "SHIFT + 2",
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
		"id": "shield_slam",
		"name": "GROUND SHIELD SLAM",
		"item": "shield_tower",
		"slot": 1,
		"key": "SHIFT + 2",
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
		# A body skill: the skill is the player's unlock, not a worn piece's, so it
		# fits any weapon loadout once it is on the bar.
		"id": "dash",
		"name": "DASH",
		"item": "",
		"slot": 2,
		"key": "SHIFT + 3",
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
		"id": "energy_shield",
		"name": "ENERGY SHIELD",
		"item": "",
		"slot": 2,
		"key": "SHIFT + 3",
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
	# --- body skills ---------------------------------------------------------
	# Bought from the ability book like every other skill; their `item` row is
	# only the damage profile. Icons fall back to nothing and the animation falls
	# back to the rig's placeholder, so a skill is playable before its art exists.
	{
		"id": "butchers_cut", "name": "BUTCHER'S CUT", "item": "sword_short",
		"hitem": "", "slot": 0, "key": "SHIFT + 1", "stamina_cost": 25.0,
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
		"id": "gut_hook", "name": "GUT HOOK", "item": "sword_short",
		"hitem": "", "slot": 0, "key": "SHIFT + 1", "stamina_cost": 30.0,
		"cooldown": 0.0, "duration": 0.7, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "slash", "animation": "Sword_Undercut", "full_body_strike": true,
		"icon": "res://assets/ui/abilities/gut_hook.png",
		"description": "One narrow cut straight up under the ribs.",
		"effect": {"kind": "melee_arc", "damage_scale": 1.4, "arc_degrees": 45.0,
			"radius": 2.3, "stagger": 0.2},
		"cues": [{"at": 0.34, "cue": "arc"}],
	},
	{
		"id": "knife_work", "name": "KNIFE WORK", "item": "dagger_iron",
		"hitem": "", "slot": 0, "key": "SHIFT + 1", "stamina_cost": 20.0,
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
		"id": "ground_breaker", "name": "GROUND BREAKER", "item": "sword_great",
		"hitem": "", "slot": 0, "key": "SHIFT + 1", "stamina_cost": 80.0,
		"cooldown": 0.0, "duration": 0.85, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "slam", "animation": "Sword_High_Chop", "full_body_strike": true, "offhand_authored": true,
		"icon": "res://assets/ui/abilities/ground_breaker.png",
		"description": "The haft comes down on the ground and the ring goes out.",
		"effect": {"kind": "melee_ring", "damage_scale": 1.2, "arc_degrees": 360.0,
			"radius": 3.0, "stagger": 1.5},
		"cues": [{"at": 0.42, "cue": "ring"}],
	},
	{
		"id": "wide_sweep", "name": "WIDE SWEEP", "item": "sword_great",
		"hitem": "", "slot": 0, "key": "SHIFT + 1", "stamina_cost": 40.0,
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
		"id": "executioner", "name": "EXECUTIONER", "item": "sword_great",
		"hitem": "", "slot": 0, "key": "SHIFT + 1", "stamina_cost": 60.0,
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
		"id": "rain_of_ash", "name": "RAIN OF ASH", "item": "bow_short",
		"hitem": "", "slot": 0, "key": "SHIFT + 1", "stamina_cost": 40.0,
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
		"id": "skewer", "name": "SKEWER", "item": "bow_long",
		"hitem": "", "slot": 0, "key": "SHIFT + 1", "stamina_cost": 50.0,
		"cooldown": 0.0, "duration": BOW_SHOT_SECONDS, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "pierce", "animation": "Bow_Barrage",
		"lean": 0.0,
		"icon": "res://assets/ui/abilities/skewer.png",
		"description": "One shaft down the line, through whoever is standing in it.",
		"effect": {"kind": "piercing_shot", "damage_scale": 1.9, "pierce": 5},
		"cues": [{"at": 0.0, "cue": "shot"}],
	},
	{
		"id": "cinder_lance", "name": "CINDER LANCE", "item": "staff_fire",
		"hitem": "", "slot": 0, "key": "SHIFT + 1", "stamina_cost": 45.0,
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
		"id": "fire_ray", "name": "FIRE RAY", "item": "staff_fire",
		"slot": 0, "key": "SHIFT + 1", "stamina_cost": 65.0,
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
		"id": "grave_bloom", "name": "GRAVE BLOOM", "item": "staff_bone",
		"hitem": "", "slot": 0, "key": "SHIFT + 1", "stamina_cost": 55.0,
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
		"id": "ember_ward", "name": "EMBER WARD", "item": "staff_fire",
		"hitem": "", "slot": 0, "key": "SHIFT + 1", "stamina_cost": 40.0,
		"cooldown": 0.0, "duration": 0.6, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "ward", "animation": "Staff_Ember_Ward",
		"lean": -0.03,
		"icon": "res://assets/ui/abilities/ember_ward.png",
		"description": "A short ward: four tenths of every blow paid in stamina.",
		"effect": {"kind": "ward", "absorb": 0.4, "stamina_scale": 2.0, "seconds": 6.0},
		"cues": [{"at": 0.30, "cue": "ward"}],
	},
	{
		"id": "rebuke", "name": "REBUKE", "item": "shield_buckler",
		"hitem": "", "slot": 1, "key": "SHIFT + 2", "stamina_cost": 25.0,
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
		"id": "three_strike", "name": "THREE STRIKE", "item": "sword_short",
		"hitem": "", "slot": 0, "key": "SHIFT + 1", "stamina_cost": 35.0,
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
		"id": "stone_skin", "name": "STONE SKIN", "item": "", "hitem": "",
		"slot": 0, "key": "SHIFT + 1", "stamina_cost": 30.0,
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
	# The two consumables. They are not the kit's and not on the bar at all:
	# nothing is worn to grant them, so they are fired from the body's own two
	# keys (`Z` and `V`) and never take a hotbar slot from a skill. The body owns
	# both their channel and their per-medicine clock.
	{
		"id": "bandage",
		"name": "BANDAGE",
		"item": "",
		"slot": 0,
		"key": "Z",
		"stamina_cost": 0.0,
		"cooldown": 9.0,
		"duration": 0.0,
		"consume": "bandage",
		"icon": "res://assets/ui/abilities/bandage.png",
		"description": "Bind a wound: 35 health over three seconds, standing still.",
	},
	{
		"id": "healing_potion",
		"name": "HEALING POTION",
		"item": "",
		"slot": 0,
		"key": "V",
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
		"id": "twin_nock", "name": "TWIN NOCK", "item": "bow_short",
		"slot": 0, "key": "SHIFT + 1", "stamina_cost": 22.0,
		"cooldown": 0.0, "duration": BOW_SHOT_SECONDS, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "volley", "animation": "Bow_Triple_Volley", "signature": "triple_volley",
		"lean": 0.0, "icon": "res://assets/ui/abilities/twin_nock.png",
		"description": "Loose two shafts together, one to each side of the crosshair.",
		"effect": {"kind": "volley", "damage_scale": 0.55, "shots": 2,
			"spread_degrees": 3.0, "vertical_spread_degrees": 0.0, "arrow_speed_scale": 1.0},
		"cues": [{"at": 0.0, "cue": "volley"}],
	},
	{
		"id": "crosscut", "name": "CROSSCUT", "item": "sword_short",
		"slot": 0, "key": "SHIFT + 1", "stamina_cost": 20.0,
		"cooldown": 0.0, "duration": 0.75, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "slash", "animation": "Sword_Double_Slash", "signature": "double_slash",
		"lean": 0.04, "icon": "res://assets/ui/abilities/crosscut.png",
		"description": "Cut across the body and back again. Both cuts can catch the same foe.",
		"effect": {"kind": "melee_arc", "damage_scale": 0.58,
			"arc_degrees": 80.0, "radius": 1.55, "stagger": 0.0},
		"cues": [{"at": 0.195, "cue": "arc"}, {"at": 0.39, "cue": "arc"}],
	},
	{
		"id": "fault_stamp", "name": "FAULT STAMP", "item": "sword_great",
		"slot": 0, "key": "SHIFT + 1", "stamina_cost": 30.0,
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
		"id": "needle_rush", "name": "NEEDLE RUSH", "item": "dagger_iron",
		"slot": 0, "key": "SHIFT + 1", "stamina_cost": 18.0,
		"cooldown": 0.0, "duration": 0.50, "travel_seconds": 0.16, "speed_scale": 1.5,
		"aim": true, "sound": "stab", "animation": "Dagger_Stab", "signature": "quick_stab",
		"lean": 0.08, "icon": "res://assets/ui/abilities/needle_rush.png",
		"description": "Step down the crosshair and drive the point straight ahead.",
		"effect": {"kind": "melee_arc", "damage_scale": 1.2,
			"arc_degrees": 40.0, "radius": 1.2, "stagger": 0.08},
		"cues": [{"at": 0.22, "cue": "arc"}],
	},
	{
		"id": "splinter_bolt", "name": "SPLINTER BOLT", "item": "staff_bone",
		"slot": 0, "key": "SHIFT + 1", "stamina_cost": 24.0,
		"cooldown": 0.0, "duration": 0.70, "travel_seconds": 0.0, "speed_scale": 0.0,
		"sound": "bone", "animation": "Staff_Bone_Spear_Draw", "signature": "bone_spear",
		"lean": 0.0, "icon": "res://assets/ui/abilities/splinter_bolt.png",
		"description": "Send a splinter through the first foe and into the next. No blast.",
		"effect": {"kind": "projectile", "projectile": "bone_spear", "damage_scale": 0.64,
			"speed": 34.0, "radius": 0.0, "pierce": 1},
		"cues": [{"at": 0.28, "cue": "cast"}],
	},
	{
		"id": "rim_hook", "name": "RIM HOOK", "item": "shield_buckler",
		"slot": 1, "key": "SHIFT + 2", "stamina_cost": 17.0,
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
		"id": "heron_flight", "name": "HERON FLIGHT", "item": "bow_recurve",
		"starter_profiles": [0, 1, 2, 3], "slot": 0, "key": "SHIFT + 1",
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
		"id": "belfry_bolt", "name": "BELFRY BOLT", "item": "xbow_heavy",
		"starter_profiles": [4, 5], "slot": 0, "key": "SHIFT + 1",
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
		"id": "silk_reprise", "name": "SILK REPRISE", "item": "sword_arming",
		"starter_profiles": [0, 1], "slot": 0, "key": "SHIFT + 1",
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
		"id": "meridian_fall", "name": "MERIDIAN FALL", "item": "sword_great",
		"starter_profiles": [2], "slot": 0, "key": "SHIFT + 1",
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
		"id": "amber_hew", "name": "AMBER HEW", "item": "axe_makeshift",
		"starter_profiles": [5], "slot": 0, "key": "SHIFT + 1",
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
		"id": "cairn_choir", "name": "CAIRN CHOIR", "item": "branch_heavy",
		"starter_profiles": [3, 4], "slot": 0, "key": "SHIFT + 1",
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
		"id": "moth_stitch", "name": "MOTH STITCH", "item": "dagger_iron",
		"starter_profiles": [0, 1, 2], "slot": 0, "key": "SHIFT + 1",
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
		"id": "reedwake", "name": "REEDWAKE", "item": "javelin_iron",
		"starter_profiles": [6], "slot": 0, "key": "SHIFT + 1",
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
		"id": "orrery_seed", "name": "ORRERY SEED", "item": "staff_fire",
		"starter_profiles": [0, 1], "slot": 0, "key": "SHIFT + 1",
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
		"id": "tidegate", "name": "TIDEGATE", "item": "shield_kite",
		"starter_profiles": [0, 1, 2, 3], "slot": 1, "key": "SHIFT + 2",
		"stamina_cost": 21.0, "cooldown": 0.0, "duration": 0.64,
		"travel_seconds": 0.20, "speed_scale": 0.95, "aim": true, "full_body_strike": true,
		"sound": "bash", "animation": "Shield_Tidegate",
		"icon": "res://assets/ui/abilities/tidegate.png",
		"description": "Step into the line and sweep it back with the broad face of the shield.",
		"effect": {"kind": "melee_arc", "damage_scale": 0.85, "radius": 1.7,
			"arc_degrees": 138.0, "stagger": 0.72},
		"cues": [{"at": 0.26, "cue": "arc"}],
	},
]

static var _icon_cache: Dictionary = {}
static var _starter_grants_cache: Dictionary = {}
static var _by_id: Dictionary = {}
static var _specialties: Dictionary = {} # starter family -> catalog profile index -> ability id


static func _static_init() -> void:
	for ability: Dictionary in ABILITIES:
		_by_id[str(ability.id)] = ability
		if ability.has("starter_profiles"):
			for family in families_of(ability):
				if not _specialties.has(family):
					_specialties[family] = {}
				for profile in ability.starter_profiles:
					_specialties[family][profile] = ability.id


static func by_id(id: String) -> Dictionary:
	return _by_id.get(id, {})


## ID-only presentation events resolve the same art as the performed definition.
## Costs, damage, grants and wire indices always belong to the original id.
static func signature_id(id: String) -> String:
	return str(by_id(id).get("signature", id))


## A melee skill swings the equipped blade, so it can only be performed
## standing: the crouch overlay would replace the authored clip's arms.
static func is_melee(definition: Dictionary) -> bool:
	return MELEE_EFFECTS.has(str(definition.get("effect", {}).get("kind", "")))


## These effects run on the cast clock, independently of the body's current
## action. A bow loose, a melee strike and committed travel still own it.
static func is_spell(definition: Dictionary) -> bool:
	return definition.has("effect") and SPELL_EFFECTS.has(definition.effect.get("kind"))


## Skills that cannot be performed from a crouch. A blade swings over the whole
## skeleton, and a committed dash would slide a folded-over body along the
## floor; only the casts keep the crouch layer.
static func needs_standing(definition: Dictionary) -> bool:
	return is_melee(definition) or float(definition.get("speed_scale", 0.0)) > 0.0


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


## The item the rig is visibly holding in the main hand. Session weapon keys
## change the held mode, so the granted skill follows the hands, not the
## paperdoll's stowed kit.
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
			return SWORD_ITEMS[clampi(int(rig.sword_index), 0, 1)]
	return ""



## The two consumables a body carries beside the bar: a bandage and a healing
## potion are worn by nobody and unlocked by nothing, so they cannot come from a
## piece and the player never assigns them. Each fires from its own body key
## (`Z`, `V`) - the bar is for skills alone.
const CONSUMABLE_IDS := ["bandage", "healing_potion"]


## The starter skills a body's hands earn. A family starter is automatic and
## free: the player never buys it, and a bow body that has never opened a skill
## still has Snap Shot. A body with a board and a one-handed sword wears three
## starters (sword, shield, the any-hand Focus); a greatsword earns only the
## two-hand starter, not the sword one as well.
static func starter_families(rig) -> Array[String]:
	var out: Array[String] = []
	if not is_instance_valid(rig):
		return out
	var weapon := str(rig.get("weapon"))
	if weapon.is_empty() or weapon == "none":
		out.append(TYPE_UNARMED)
	elif weapon == "bow":
		out.append(TYPE_BOW)
	elif weapon == "dagger" or (weapon == "dual" and rig.get("main_hand_kind") == "dagger"):
		out.append(TYPE_DAGGER)
	elif bool(rig.get("staff_active")):
		out.append(TYPE_STAFF)
	elif weapon in ["sword", "dual"]:
		if rig.has_method("swings_two_handed") and bool(rig.swings_two_handed()):
			out.append(TYPE_TWO_HAND)
		else:
			out.append(TYPE_SWORD)
	if bool(rig.get("shield_equipped")) and not out.has(TYPE_SHIELD):
		out.append(TYPE_SHIELD)
	if not out.has(TYPE_ANY):
		out.append(TYPE_ANY)
	return out


## A catalog item has one starter family, even though a two-hander also fits
## sword-tagged chest skills. Axes, clubs and javelins use their catalog grip.
static func starter_family_for_item(item: Dictionary) -> String:
	var category := str(item.get("category", ""))
	match str(item.get("kind", "")):
		"bow": return TYPE_BOW if category == "bow" else ""
		"staff": return TYPE_STAFF if category == "staff" else ""
		"dagger": return TYPE_DAGGER if category == "1h" else ""
		"shield": return TYPE_SHIELD if category == "shield" else ""
		"sword":
			if category == "1h": return TYPE_SWORD
			if category == "2h": return TYPE_TWO_HAND
	return ""


## The same answer for a roster record with no body: the catalog rows.
static func starter_ids_for_gear(main: Dictionary, off: Dictionary, choices: Dictionary = {}) -> Array[String]:
	var ids: Array[String] = []
	var primary := starter_family_for_item(main)
	if main.is_empty():
		ids.append(STARTER_BY_FAMILY[TYPE_UNARMED])
	elif not primary.is_empty() and primary != TYPE_SHIELD:
		ids.append(_starter_pick(primary, choices.get(primary), main))
	if starter_family_for_item(off) == TYPE_SHIELD:
		ids.append(_starter_pick(TYPE_SHIELD, choices.get(TYPE_SHIELD), off))
	ids.append(STARTER_BY_FAMILY[TYPE_ANY])
	return ids


## Only a real matching item can extend the family pair. A stale pick, an
## unknown family choice or a legacy body without item identity gets its default.
static func _starter_pick(family: String, choice: Variant, item: Dictionary) -> String:
	if choice is String and not choice.is_empty():
		if is_valid_starter_choice(family, choice):
			return choice
		if starter_family_for_item(item) == family and choice == _specialty_for(family, item):
			return choice
	return STARTER_BY_FAMILY.get(family, "")


## Archer resolves its held catalog ID against the current pose and index. Do
## not reconstruct it from the mode: that would turn a crossbow into a longbow.
static func _rig_starter_item(rig, family: String) -> Dictionary:
	if is_instance_valid(rig) and rig.has_method("starter_item_for_family"):
		return rig.starter_item_for_family(family)
	return {}


## A player body carries the marker `PlayerState.build_loadout` writes; an AI
## body dressed without it gets no starter and keeps only the bare-hand fallback.
static func starter_enabled(rig) -> bool:
	if not is_instance_valid(rig):
		return false
	var id: Variant = rig.get("starter_ability")
	return id != null and not str(id).is_empty()


## The starter definitions the bar carries, each a copy marked `ai_cast: false`:
## the key is the player's, and an ally that casts it spends its own swing on a
## blast, which is a cadence nobody asked a squad to take up. Built once per id.
static func starter_grants(rig) -> Array:
	var out: Array = []
	if not starter_enabled(rig):
		return out
	var choices: Variant = rig.get("starter_choices")
	for family in starter_families(rig):
		var choice: Variant = choices.get(family) if choices is Dictionary else null
		var item: Dictionary = {}
		if choice is String and not is_valid_starter_choice(family, choice):
			item = _rig_starter_item(rig, family)
		var id := _starter_pick(family, choice, item)
		var definition := by_id(id)
		if definition.is_empty():
			continue
		if not _starter_grants_cache.has(id):
			var copy := definition.duplicate(true)
			copy["ai_cast"] = false
			_starter_grants_cache[id] = copy
		out.append(_starter_grants_cache[id])
	return out


## How many keys this body's bar has: the five the game ships with, plus what the
## run's own upgrades bought it this session (`rig.ability_extra_slots`), never
## past `MAX_SLOT_COUNT`. The screen that draws the bar reads the same number, so
## a placeholder it shows is a key the fight can fire.
static func slots_for(rig) -> int:
	var extra := 0
	if is_instance_valid(rig):
		var raw: Variant = rig.get("ability_extra_slots")
		if raw is int or raw is float:
			extra = clampi(int(raw), 0, MAX_SLOT_COUNT - SLOT_COUNT)
	return SLOT_COUNT + extra


## The bar this body fires: one grant per key, and a skill sits on the key the
## player put it on. A key the player left empty stays empty, the family starters
## its hands earn fill the first free keys behind them, and the bare-hand charge
## takes the first free key when no starter did. A skill whose family tags do not
## fit the hands the body is holding right now is not drawn - switching a weapon
## set swaps the visible row without forgetting what the player assigned.
##
## The bandage and the potion are not on this bar: they have their own two keys on
## the body (`Z`/`V`), so a skill never has to share a key with medicine.
static func granted(rig) -> Array:
	if not is_instance_valid(rig):
		return []
	var out: Array = []
	for _slot in slots_for(rig):
		out.append({})
	var seen: Dictionary = {}
	var assigned := equipped_ids(rig.get("ability_loadout"))
	for index in mini(assigned.size(), out.size()):
		var id := str(assigned[index])
		if id.is_empty() or seen.has(id):
			continue
		var definition := by_id(id)
		if definition.is_empty() or not fits_rig(definition, rig):
			continue
		seen[id] = true
		out[index] = definition
	for starter in starter_grants(rig):
		var id := str(starter.get("id", ""))
		if id.is_empty() or seen.has(id) or not fits_rig(starter, rig):
			continue
		var free := _first_free(out)
		if free < 0:
			break
		seen[id] = true
		out[free] = starter
	# No main hand and no starter grant: the bare-handed charge is the one thing
	# an AI body has left to do.
	if main_item(rig).is_empty():
		var charge := by_id("charge")
		if not charge.is_empty() and not seen.has("charge"):
			var free := _first_free(out)
			if free >= 0:
				seen["charge"] = true
				out[free] = charge
	return out


## The first key in `out` that fires nothing, `-1` when the bar is full.
static func _first_free(out: Array) -> int:
	for index in out.size():
		if (out[index] as Dictionary).is_empty():
			return index
	return -1


## Sanitise an ability-id list: strings or arrays, duplicates and unknown ids
## dropped, order preserved.
static func skill_ids(value: Variant) -> Array[String]:
	var out: Array[String] = []
	var raw: Array = []
	if value is String:
		raw = [value]
	elif value is Array:
		raw = value
	for item in raw:
		var id := str(item)
		if id.is_empty() or out.has(id) or by_id(id).is_empty():
			continue
		out.append(id)
	return out


## The ids a player has assigned to the bar, one per key: real catalog skills
## with the starter, the bare-hand fallback and the consumables removed, and an
## empty string for a key the player left empty - the *position* is the
## assignment, so a hole in the middle of the row is a deliberate empty key and
## never a reason for the skills behind it to slide forward.
static func equipped_ids(value: Variant) -> Array[String]:
	var out: Array[String] = []
	var raw: Array = []
	if value is String:
		raw = [value]
	elif value is Array:
		raw = value
	for item in raw:
		if out.size() >= MAX_SLOT_COUNT:
			break
		var id := str(item)
		if id.is_empty():
			out.append("")
			continue
		if is_automatic(id) or out.has(id) or by_id(id).is_empty():
			# A refused id keeps its key's position: dropping it would move the
			# skills behind it onto keys the player never chose.
			out.append("")
			continue
		out.append(id)
	while not out.is_empty() and out[out.size() - 1].is_empty():
		out.resize(out.size() - 1)
	return out


## The hand a catalog piece occupies when the altar labels it: a shield's is the
## off hand's, every other weapon's the main hand's.
static func hand_slot(entry: Dictionary) -> int:
	return 1 if str(entry.get("category", "")) == "shield" else 0


static func definition_for(rig, slot: int) -> Dictionary:
	var grants := granted(rig)
	if slot < 0 or slot >= grants.size():
		return {}
	return grants[slot]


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


## Only actions with an authored cooldown can benefit from the echo stat.
static func cooldown_scale(rig) -> float:
	if not is_instance_valid(rig):
		return 1.0
	var stats: Variant = rig.get("trinket_stats")
	if stats is Dictionary:
		return TrinketStats.cooldown_scale(stats)
	return 1.0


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
