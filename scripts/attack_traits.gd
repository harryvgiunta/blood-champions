extends RefCounted
## Equipment families answer who may carry a skill. These traits answer what
## its payload can do; hit events independently decide which procs may follow.

enum Trait {
	DAMAGE = 1 << 0,
	MELEE = 1 << 1,
	PROJECTILE = 1 << 2,
	ARROW = 1 << 3,
	BLAST = 1 << 4,
	BEAM = 1 << 5,
	WARD = 1 << 6,
	MOVEMENT = 1 << 7,
	MEDICINE = 1 << 8,
	PERIODIC = 1 << 9,
	REPEAT = 1 << 10,
	CLEAVE = 1 << 11,
	PIERCE = 1 << 12,
	BOUNCE = 1 << 13,
	SPLIT = 1 << 14,
	HOMING = 1 << 15,
	RADIUS = 1 << 16,
}
enum Hit { MELEE, PROJECTILE, AREA, TICK, PROC }
enum Trigger { ON_HIT = 1, FORTUNE = 2, MELEE_HIT = 4, KILL = 8 }

const ARROW_TRAITS := Trait.PROJECTILE | Trait.ARROW | Trait.PIERCE | Trait.BOUNCE | Trait.SPLIT | Trait.HOMING
const SHAPES := {
	"melee_arc": Trait.MELEE | Trait.CLEAVE,
	"melee_ring": Trait.MELEE | Trait.CLEAVE,
	"melee_wave": Trait.MELEE | Trait.CLEAVE,
	"backstab": Trait.MELEE,
	"weapon_imbue": Trait.MELEE,
	"barrage": ARROW_TRAITS,
	"volley": ARROW_TRAITS,
	"piercing_shot": ARROW_TRAITS,
	"projectile": Trait.PROJECTILE | Trait.PIERCE | Trait.BOUNCE,
	"beam": Trait.BEAM | Trait.PERIODIC,
	"ward": Trait.WARD,
}
const MODIFIERS := {
	"skill_power": Trait.DAMAGE,
	"ability_recast_chance": Trait.REPEAT,
	"ability_cleave": Trait.CLEAVE,
	"ability_pierce": Trait.PIERCE,
	"projectile_bounce": Trait.BOUNCE,
	"arrow_split": Trait.SPLIT,
	"extra_arrow_chance": Trait.SPLIT,
	"arrow_homing": Trait.HOMING,
	"bow_spiral": Trait.ARROW,
	"ability_radius": Trait.RADIUS,
	"ability_speed_mult": Trait.PROJECTILE,
}
const HIT_TRIGGERS := {
	Hit.MELEE: Trigger.ON_HIT | Trigger.FORTUNE | Trigger.MELEE_HIT | Trigger.KILL,
	Hit.PROJECTILE: Trigger.ON_HIT | Trigger.FORTUNE | Trigger.KILL,
	Hit.AREA: Trigger.ON_HIT | Trigger.KILL,
	Hit.TICK: Trigger.ON_HIT | Trigger.KILL,
	Hit.PROC: Trigger.KILL,
}
const EMPTY_EFFECT := {}

static func of(definition: Dictionary) -> int:
	if definition.has("consume"):
		return Trait.MEDICINE
	var effect: Dictionary = definition.get("effect", EMPTY_EFFECT)
	var traits: int = SHAPES.get(effect.get("kind", ""), 0)
	if traits & (Trait.MELEE | Trait.PROJECTILE | Trait.BEAM) and (effect.has("damage") or effect.has("damage_scale")):
		traits |= Trait.DAMAGE
		if definition.get("trigger", "") != "melee_hit":
			traits |= Trait.REPEAT
	if float(effect.get("radius", 0.0)) > 0.0:
		if traits & Trait.PROJECTILE:
			traits |= Trait.BLAST | Trait.RADIUS
		elif traits & Trait.BEAM:
			traits |= Trait.RADIUS
	if float(effect.get("poison_dps", 0.0)) > 0.0:
		traits |= Trait.PERIODIC
	if float(definition.get("speed_scale", 0.0)) > 0.0 or definition.has("strike_leap"):
		traits |= Trait.MOVEMENT
	return traits

static func supports(definition: Dictionary, modifier: String) -> bool:
	return (of(definition) & int(MODIFIERS.get(modifier, 0))) != 0

static func triggers(hit: int) -> int:
	return int(HIT_TRIGGERS.get(hit, 0))
