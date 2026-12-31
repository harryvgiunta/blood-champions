extends RefCounted
## The Armory's third choice. These identifiers are independent of the weapon
## starter catalogue, including when two actions share a name (e.g. Barrage).
const MAX_LEVEL := 11
const DEFAULT_F := "fan_of_knives"
# Append only: existing saves and compact co-op snapshots use this order.
const IDS := [
	"throw", "fan_of_knives", "ember_edge", "earthsplitter", "whirling_axe",
	"blade_dance", "earthquake", "impale", "bladestorm", "shield_ricochet",
	"arrow_rain", "barrage", "meteor", "fire_tornado", "fire_nova", "flame_wall",
	"phoenix", "bone_prison", "bone_shrapnel", "raise_dead", "soul_harvest", "corpse_explosion",
	"the_boys", "ambush", "fly", "avatar",
	"big_arrow", "pyromancer", "grapple_hook",
	"fireball", "fire_ray", "bone_spear", "summon_demon",
	"temporal_afterimage", "spectral_orbit",
]

const STEEL := Color("8ce6d7")
const GOLD := Color("f6c980")
const FIRE := Color("ff9458")
const BONE := Color("cbb0ff")
const SKY := Color("94ccff")

const SKILLS := {
	"throw": {"cd": 5.0, "color": GOLD, "sound": "throw",
		"text": "Throw your main weapon for twice its damage. The impact splashes 40% damage within 1.5 m.",
		"growth": "+10% impact and splash damage per level."},
	"fan_of_knives": {"cd": 5.0, "color": STEEL, "sound": "swing_dagger",
		"text": "Fire ten knives in a circle. Each deals 6 damage with +40 points of crit chance. No splash.",
		"growth": "+2 knives and +25% crit damage. Unlock Bleed, rebounds, refunds, extra fans and returning blades."},
	"ember_edge": {"cd": 14.0, "color": FIRE, "sound": "ember_fold",
		"text": "Ignite your attacks for 7 s. Hits add 18 fire damage and burn nearby enemies within 0.7 m.",
		"growth": "+3 fire damage and +0.08 m splash radius per level."},
	"earthsplitter": {"cd": 7.0, "color": GOLD, "sound": "stone_lock",
		"text": "Rip a moving fissure through a line of grounded enemies.",
		"growth": "+1 m length and +0.1 m width per level."},
	"whirling_axe": {"cd": 6.0, "color": GOLD, "sound": "swing_2h",
		"text": "Send a spinning axe out and back. Sidestep to cut across a second line on its return.",
		"growth": "+9% weapon damage per pass, +0.04 m radius and +0.6 m reach per level."},
	"blade_dance": {"cd": 7.0, "color": STEEL, "sound": "swing_1h",
		"text": "Advance through three cuts. Steer between swings to line up the finishing blow.",
		"growth": "+0.1 m reach and +10% finisher damage per level."},
	"earthquake": {"cd": 10.0, "color": GOLD, "sound": "stone_lock",
		"text": "Send three expanding shockwaves out from your feet.",
		"growth": "+0.45 m radius and +5% damage per level."},
	"impale": {"cd": 5.0, "color": STEEL, "sound": "lance_loose",
		"text": "Drive a narrow, fast spear through every enemy in its path for 180% weapon damage.",
		"growth": "+18% weapon damage, +0.01 m radius and +2 m range per level."},
	"bladestorm": {"cd": 10.0, "color": STEEL, "sound": "swing_2h",
		"text": "Move freely while whirling blades repeatedly sweep the area around you.",
		"growth": "+1 sweep and +0.06 m reach per level."},
	"shield_ricochet": {"cd": 6.0, "color": SKY, "sound": "block",
		"text": "Launch a spectral shield that rebounds between up to four enemies. No shield required.",
		"growth": "+1 hit, +0.4 m jump range and +5% weapon damage per level."},
	"arrow_rain": {"cd": 8.0, "color": SKY, "sound": "arrow",
		"text": "Call down successive volleys over the spot you aim at. Lead moving targets.",
		"growth": "+1 volley and +0.15 m radius per level."},
	"barrage": {"cd": 5.0, "color": SKY, "sound": "arrow",
		"text": "Unleash a rapid-fire bow machine gun of 12 arrows with tight, controllable spread at 40% weapon damage (-60% damage penalty). Tracks your crosshair live as you fire.",
		"growth": "+2 arrows and -5% damage penalty (+5% weapon damage per arrow) per level."},
	"meteor": {"cd": 9.0, "color": FIRE, "sound": "cinder_loose",
		"text": "Mark your aim point. A meteor crashes down 1.5 seconds later.",
		"growth": "+22% weapon damage and +0.18 m blast radius per level."},
	"fire_tornado": {"cd": 10.0, "color": FIRE, "sound": "cinder_loose",
		"text": "Send a burning vortex forward. It draws smaller enemies toward its centre.",
		"growth": "+0.35 m/s pull and +0.16 s duration per level."},
	"fire_nova": {"cd": 7.0, "color": FIRE, "sound": "cinder_land",
		"text": "An expanding ring burns nearby enemies and pushes them away from you.",
		"growth": "+0.25 m radius and +0.4 m/s push per level."},
	"flame_wall": {"cd": 8.0, "color": FIRE, "sound": "ember_fold",
		"text": "Raise a wall of fire across your path. Draw pursuing enemies back through it.",
		"growth": "+0.5 m span and +0.2 s duration per level."},
	"phoenix": {"cd": 10.0, "color": FIRE, "sound": "cinder_land",
		"text": "Launch yourself upward in fire and rain embers down on the enemies below.",
		"growth": "+0.25 m/s launch speed and +0.16 m ember radius per level."},
	"bone_prison": {"cd": 10.0, "color": BONE, "sound": "bone_break",
		"text": "Trap enemies in a ring of bones at the spot you aim at.",
		"growth": "+0.13 m radius and +0.18 s containment per level."},
	"bone_shrapnel": {"cd": 5.0, "color": BONE, "sound": "marrow",
		"text": "Fire nine bone shards in a short cone. Get close to land several on one target.",
		"growth": "+2 shards, +0.5 m range and +1.2% weapon damage per level."},
	"raise_dead": {"cd": 14.0, "color": BONE, "sound": "grave_seed",
		"text": "Raise fallen enemies as armed skeletons for 24 s (2 at Lv 1, +1 per level). Each displays an overhead timer and fights beside you with guard, dodge, weapon swaps and abilities.",
		"growth": "+1 skeleton, +2 s duration, +4.5% damage scale and +6% health per level."},
	"soul_harvest": {"cd": 10.0, "color": BONE, "sound": "ray",
		"text": "Shoot up to one siphon link per skill level (N = level) that continuously drains linked foes over 4 s, flowing life (30% of damage) and stamina back into you.",
		"growth": "+1 siphon link, +1.5% weapon damage/tick, +2% life siphon and +4 stamina/s per link per level."},
	"corpse_explosion": {"cd": 8.0, "color": BONE, "sound": "grave",
		"text": "Detonate up to three fallen spirits. Each deals 45% of its former maximum health within 4 m.",
		"growth": "+5 points of damage and +0.2 m per level. One extra corpse every three levels."},
	"the_boys": {"cd": 18.0, "color": GOLD, "sound": "grave_seed",
		"text": "Summon one exact copy of yourself per skill level for 8 s with all of your active spells, gear, and bonuses. They cannot summon more copies.",
		"growth": "+1 copy per level. Recasting replaces the group."},
	"ambush": {"cd": 12.0, "color": BONE, "sound": "ember_fold",
		"text": "Turn invisible and move 10% faster per skill level until you attack. Strike from behind for 200% damage and a violet flash.",
		"growth": "+10% move speed per level, starting at level 1. −0.4 s base cooldown per additional level."},
	"fly": {"cd": 10.0, "color": SKY, "sound": "wind",
		"text": "Fly at run speed for 3 s (+1 s per level). Move with WASD, look up or down to climb or dive, and hold Space to fly upward. Stop moving to hover.",
		"growth": "+1 s flight duration and −0.3 s base cooldown per level."},
	"avatar": {"cd": 20.0, "color": Color("daeaff"), "sound": "stone_lock",
		"text": "Turn silver for 8 s and LOSE CONTROL of your character as an unstoppable autonomous berserker: +300% damage, +25% attack speed, +35% move speed, stagger immunity, and -50% damage taken.",
		"growth": "−0.6 s base cooldown per level."},
	"big_arrow": {"cd": 9.0, "color": SKY, "sound": "lance_loose",
		"text": "Fire a huge, slow arrow up to 90 m. It stuns for 2 s and deals 250% weapon damage, doubled at 20 m and tripled at 40 m.",
		"growth": "+20% weapon damage per level before the distance multiplier."},
	"pyromancer": {"cd": 16.0, "color": FIRE, "sound": "cinder_loose",
		"text": "Stand still for 2.4 s and lob five giant mortars. Aim each with the crosshair. Each lands after a short delay and leaves fire for 3 s.",
		"growth": "+12% weapon damage per impact per level."},
	"grapple_hook": {"cd": 8.0, "color": STEEL, "sound": "throw",
		"text": "Fire a chain hook up to 36 m. Skewer a foe for 300% weapon damage and pull yourself in. Hold to cling to scenery; release to fly free.",
		"growth": "+25% weapon damage per level."},
	"fireball": {"cd": 4.0, "color": FIRE, "sound": "cinder_loose",
		"text": "Hurl an exploding fireball at your aim point. Default Right Click skill on Ember Staff.",
		"growth": "+14% damage and +0.14 m blast radius per level."},
	"fire_ray": {"cd": 1.8, "color": FIRE, "sound": "ray",
		"text": "Hold to channel a continuous beam of fire down your sightline for as long as you hold the key, rapidly draining stamina while active. Pierces up to 3 enemies.",
		"growth": "+10% damage, +0.5 m range, -4% stamina drain per level, and +1 pierce every 3 levels."},
	"bone_spear": {"cd": 2.70, "color": BONE, "sound": "marrow",
		"text": "Fire a high-velocity piercing shard of bone. Default Right Click skill on Bone Staff.",
		"growth": "+18% damage, +1 pierce, and -0.14 s cooldown per level."},
	"summon_demon": {"cd": 24.0, "color": Color("ff4428"), "sound": "cinder_land",
		"text": "Call forth a towering crimson Dreadlord demon wielding a blazing fire greatsword for 30 s. Cleaves enemies with hellfire arcs and infernal ground slams.",
		"growth": "+4 s duration, +18% cleave damage, +15% health, and -0.8 s cooldown per level."},
	"temporal_afterimage": {"cd": 10.0, "color": Color("82e8ff"), "sound": "ember_fold",
		"text": "Leave a stationary ghostly clone of yourself for 6 s. Takes 300% increased damage, deals 25% damage, and fights with your normal attack plus one of your skills chosen at random.",
		"growth": "+0.5 s duration and -0.4 s cooldown per level."},
	"spectral_orbit": {"cd": 8.0, "color": Color("76eaff"), "sound": "swing_dagger",
		"text": "Awaken a 12 s orbital resonance. Every attack, spell, and multishot projectile spawns a piercing spectral weapon on a tilted 3D orbital plane expanding outward like electron shells, shredding both ground and aerial foes.",
		"growth": "+1 s resonance duration, +0.25 s blade orbit lifetime, +4% weapon damage, and -0.25 s cooldown per level."},
}

# Keep old bindings playable without offering them to new loadouts.
static var lectern_ids: Array[String] = []

static func _static_init() -> void:
	for id: String in IDS:
		if id not in ["shield_ricochet", "arrow_rain", "barrage", "fireball", "fire_ray", "bone_spear", "summon_demon", "temporal_afterimage", "spectral_orbit"]:
			lectern_ids.append(id)
	lectern_ids.make_read_only()

static func valid(id: String) -> bool:
	return SKILLS.has(id)

static func title(id: String) -> String:
	return "Fan of Knives" if id == "fan_of_knives" else id.capitalize()

static func description(id: String) -> String:
	return str(SKILLS[id].text) if SKILLS.has(id) else ""

static func growth(id: String) -> String:
	return str(SKILLS[id].growth) if SKILLS.has(id) else ""

static func color(id: String) -> Color:
	return SKILLS[id].color if SKILLS.has(id) else Color.WHITE

static func cooldown(id: String, rank := 1) -> float:
	if not SKILLS.has(id):
		return 0.0
	var reduction := 0.0
	match id:
		"ambush": reduction = 0.4
		"fly": reduction = 0.3
		"avatar": reduction = 0.6
		"bone_spear": reduction = 0.14
		"summon_demon": reduction = 0.8
		"temporal_afterimage": reduction = 0.4
		"spectral_orbit": reduction = 0.25
	var floor_cd := 0.85 if id == "bone_spear" else (8.0 if id == "summon_demon" else (4.0 if id in ["temporal_afterimage", "spectral_orbit"] else 0.0))
	return maxf(floor_cd, float(SKILLS[id].cd) - reduction * float(maxi(0, rank - 1)))

static func level(actor) -> int:
	var run = actor.bonus_run() if (is_instance_valid(actor) and actor.has_method("bonus_run")) else (actor.get("roguelite") if is_instance_valid(actor) else null)
	if is_instance_valid(run): return 1 + int(run.engine.stat("skill_level"))
	return int(actor.get_meta(&"boy_level", 1)) if is_instance_valid(actor) else 1
