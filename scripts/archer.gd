extends Node3D
## Imported humanoid animation, with skeletal aim/terrain corrections and real blade samples.

signal arrow_released(origin: Vector3, direction: Vector3, speed: float, charge: float)
signal weapon_thrown(origin: Vector3, direction: Vector3, speed: float, charge: float, weapon: String, weapon_index: int)
signal loadout_changed()
signal downed_pose_changed(downed: bool)
signal melee_started(hand: String)
signal melee_sweep(hand: String, previous_base: Vector3, previous_tip: Vector3, current_base: Vector3, current_tip: Vector3, radius: float)

const Geo = preload("res://scripts/geo.gd")
const Bow = preload("res://scripts/bow.gd")
const FieldQuiver = preload("res://scripts/field_quiver.gd")
const Sword = preload("res://scripts/sword.gd")
const Dagger = preload("res://scripts/dagger.gd")
const Shield = preload("res://scripts/shield.gd")
const Staff = preload("res://scripts/staff.gd")
const WeaponFlame = preload("res://scripts/weapon_flame.gd")
const FocusItem = preload("res://scripts/focus_item.gd")
const Hitbox = preload("res://scripts/hitbox.gd")
const ArmorData = preload("res://scripts/armor_data.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const StateCatalog = preload("res://scripts/player_state.gd")
const SeatLoadout = preload("res://scripts/seat_loadout.gd")
const TrinketStats = preload("res://scripts/trinket_stats.gd")
const ItemPassives = preload("res://scripts/item_passives.gd")
const EnergyShield = preload("res://scripts/energy_shield.gd")
const DodgeRoll = preload("res://scripts/dodge_roll.gd")
const RollWeaponPose = preload("res://scripts/roll_weapon_pose.gd")
const RestSidearms = preload("res://scripts/rest_sidearms.gd")
const RestLongarms = preload("res://scripts/rest_longarms.gd")
const RestBows = preload("res://scripts/rest_bows.gd")
const ArmorFlair = preload("res://scripts/armor_flair.gd")
const Perf = preload("res://scripts/perf_probe.gd")
const CHARACTER = preload("res://assets/characters/ironwood_ranger.glb")
const PERFORMANCE_PATH := "res://assets/characters/action_performances.res"
const GREAT_OVERHEAD := "performance/greatsword_overhead"
static var _performances: AnimationLibrary
## The warband's authored looks (`WarbandLooks`): eight faces and the hair and
## beards grown off the same head. They live here because the rig is what swaps
## them, and a body that never asks for a look (the frontier ranger, an arena
## fighter, a mob) never instantiates one.
const LOOKS_FACES = preload("res://assets/characters/warband/ironwood_faces.glb")
const LOOKS_HAIR = preload("res://assets/characters/warband/ironwood_hair.glb")
const LOOKS_SKIN = preload("res://assets/characters/warband/warband_skin_basecolor.png")
const LOOKS_SHIRT = preload("res://assets/characters/warband/warband_shirt_basecolor.png")
const LOOKS_SHORTS = preload("res://assets/characters/warband/warband_shorts_basecolor.png")
const LOOKS_HAIR_DYE = preload("res://assets/characters/warband/warband_hair_basecolor.png")
## The five authored iris tones, in the order `WarbandLooks` indexes them.
const LOOKS_EYES = [
	preload("res://assets/characters/warband/warband_eye_0_basecolor.png"),
	preload("res://assets/characters/warband/warband_eye_1_basecolor.png"),
	preload("res://assets/characters/warband/warband_eye_2_basecolor.png"),
	preload("res://assets/characters/warband/warband_eye_3_basecolor.png"),
	preload("res://assets/characters/warband/warband_eye_4_basecolor.png"),
]
## Which surface on the body answers to which tone of the look, and which veiled
## map its tint multiplies. A surface left out of this table - forged plate, mail,
## steel, an eye under a helmet - keeps the artist's own colour, because a
## player equips armour, not skin.
const LOOKS_SURFACES := {
	"Naked_Skin": {"tint": "skin", "texture": LOOKS_SKIN},
	"Naked_Shirt": {"tint": "shirt", "texture": LOOKS_SHIRT, "flax": 0.38},
	"Naked_Shorts": {"tint": "shorts", "texture": LOOKS_SHORTS, "flax": 0.32},
	# The head's own skin is tinted, never retextured.
	"MI_Superhero_Male": {"tint": "skin"},
	"MI_Hair_1": {"tint": "hair_tone"},
	# The neck overlaps the bare chest: use the very same atlas and dye on both.
	"Warband_Skin": {"tint": "skin", "texture": LOOKS_SKIN},
	"Warband_Hair": {"tint": "hair_tone", "texture": LOOKS_HAIR_DYE},
	# Keep the groom's embedded follicle pigment, cutouts, normals and roughness.
	"Warband_Hair_Mass": {"tint": "hair_tone"},
	"Warband_Beard": {"tint": "hair_tone"},
}
## `recover_seconds` is the bow's own retrieval-and-re-nock clock: the row that
## names none plays the authored recovery (`RECOVER_SECONDS`, 0.95 s), and a
## scout bow that keeps the string in motion names half of it. `heal_on_hit` is
## what a landed shaft pays the body that loosed it back, in health.
const BOW_DATA = [
	{"name":"Shortbow", "subtitle":"Quick ashwood scout bow", "draw_seconds":1.0, "speed":66.0,
		"length":1.0, "recover_seconds":0.475, "heal_on_hit":2.0, "attack_rate":3.0},
	{"name":"Recurve", "subtitle":"Balanced horn-and-yew recurve", "draw_seconds":2.0, "speed":84.0, "length":1.4, "attack_rate":2.25},
	{"name":"Longbow", "subtitle":"Heavy heartwood war bow", "draw_seconds":3.0, "speed":102.0, "length":1.8, "attack_rate":1.5},
	# Crossbows start loaded. The whole cycle is recoil followed by reload.
	# Throwing a loaded crossbow still takes a full windup.
	{"name":"Heavy crossbow", "subtitle":"A windlass prod of iron and horn", "draw_seconds":0.0,
		"speed":200.0, "length":1.05, "style":"crossbow", "recover_seconds":0.96,
		"release_seconds":0.14, "throw_seconds":1.35},
	{"name":"Repeater crossbow", "subtitle":"A crank-fed magazine repeater", "draw_seconds":0.0,
		"speed":70.0, "length":0.95, "style":"crossbow", "recover_seconds":0.24,
		"release_seconds":0.14, "throw_seconds":0.20, "recoil":0.38},
	{"name":"Twig bow", "subtitle":"A bent sapling strung with raw sinew", "draw_seconds":1.25,
		"speed":56.0, "length":1.05, "recover_seconds":0.62, "attack_rate":2.1},
]
## Melee profiles in catalog `index` order. The last two are the makeshift tier
## a warband actually carries out of the wood: a club and a whole tree limb, both
## slower and weaker than any forged blade. `length` is the visible blade span,
## so a branch reaches like a greatsword while hitting like nothing.
const SWORD_DATA = [
	{"name":"Shortsword", "seconds":1.0, "length":0.80, "reach":1.8, "damage":30.0, "throw_speed":26.0, "two_handed":false},
	{"name":"Arming sword", "seconds":2.0, "length":1.05, "reach":2.1, "damage":38.0, "throw_speed":28.0, "two_handed":false},
	{"name":"Greatsword", "seconds":3.0, "length":1.40, "reach":2.5, "damage":50.0, "throw_speed":24.0, "two_handed":true},
	{"name":"Club", "seconds":0.9, "length":0.68, "reach":1.7, "damage":6.0, "throw_speed":20.0, "two_handed":false},
	{"name":"Heavy tree branch", "seconds":1.6, "length":1.16, "reach":2.0, "damage":18.0, "throw_speed":16.0, "two_handed":true},
	{"name":"Makeshift axe", "seconds":1.0, "length":0.64, "reach":1.75, "damage":14.0, "throw_speed":28.0, "two_handed":false},
	# The arena's iron javelin: a long hafted shaft with a spear head, swung as a
	# two-hander and thrown as a heavy spear.
	{"name":"Iron javelin", "seconds":1.5, "length":1.30, "reach":2.4, "damage":24.0, "throw_speed":34.0, "two_handed":true},
	{"name":"Makeshift sword", "seconds":1.0, "length":0.76, "reach":1.72, "damage":10.0, "throw_speed":25.0, "two_handed":false},
	# Heavy spiked two-handed maces: crushing blunt swings with big spiked heads.
	{"name":"Spiked morningstar", "seconds":2.2, "length":1.28, "reach":2.35, "damage":46.0, "throw_speed":22.0, "two_handed":true},
	{"name":"Spiked war maul", "seconds":2.65, "length":1.42, "reach":2.55, "damage":58.0, "throw_speed":20.0, "two_handed":true},
]
## Dagger profiles in catalog `index` order: the forged iron blade, then the
## whittled ironwood shiv the makeshift tier fields.
const DAGGER_DATA := [
	{"name":"Iron dagger", "seconds":0.625, "stab_seconds":0.5, "diagonal_seconds":0.525, "length":0.34, "reach":1.2, "damage":14.0, "throw_speed":30.0},
	{"name":"Ironwood shiv", "seconds":0.55, "length":0.30, "reach":1.15, "damage":10.0, "throw_speed":26.0},
	{"name":"Throwing knife", "seconds":0.45, "length":0.32, "reach":1.15, "damage":12.0, "throw_speed":34.0},
]
## Sword thrusts keep their own authored clock, independent of dagger balance.
const SWORD_STAB_SECONDS := 0.5


## One dagger profile by catalog index, clamped: replicas and projectiles carry
## only an index, never an item id, so this is the one lookup they can share.
static func dagger_profile(index: int = 0) -> Dictionary:
	return DAGGER_DATA[clampi(index, 0, DAGGER_DATA.size() - 1)]
const CONSUMABLE_DATA = {
	"bandage": {"name":"Bandage", "seconds":3.0, "heal":35.0, "heal_seconds":3.0, "clip":"Bandage_Wrap", "performance":"performance/bandage", "phase":"BANDAGE"},
	"potion": {"name":"Healing potion", "seconds":0.5, "heal":50.0, "heal_seconds":0.0, "clip":"Potion_Drink", "performance":"performance/healing_potion", "phase":"DRINK"},
}
## Physical staff clocks are the greatsword's ordinary cuts, not its three-second
## overhead. Spells keep their independent ability clock and combat numbers.
const STAFF_MELEE_WEIGHT := 0.60
const STAFF_DATA = [
	{"name":"Ember staff", "length":1.75, "damage":20.0 * STAFF_MELEE_WEIGHT, "seconds":1.02},
	{"name":"Bone staff", "length":1.60, "damage":50.0 * STAFF_MELEE_WEIGHT, "seconds":1.02},
	{"name":"Gnarled staff", "length":1.68, "damage":16.0, "seconds":1.02},
]
## A shield skill presents the disc ahead of the body. These are the minimum
## plane distances in front of the chest and head bones: the skinned chest
## reaches 0.29 m from the spine and every helmet 0.28 m from the head bone, so
## the disc sits just ahead of both and a clip that draws the hand back cannot
## carry the boss through the torso or the helmet.
## Buckler, kite, tower, and the lashed planks of the makeshift tier.
const SHIELD_VARIANTS := 4
const ABILITY_SHIELD_CHEST_CLEAR := 0.34
const ABILITY_SHIELD_HEAD_CLEAR := 0.34
const ABILITY_SHIELD_LEG_CLEAR := 0.60
## Every standard cut starts with a real backswing: the hands cock up behind
## the striking shoulder while the chest winds away from the target, then the
## hilt crosses the centre line and the tip whips through the sector past it.
## One entry per sword profile, in catalog order. The makeshift tier's club is
## the shortest cut and the limb the longest; a profile with no row of its own
## would index past the end of these tables.
const DIAGONAL_SECONDS = [0.60,0.78,1.02,0.55,0.92,0.66,0.86,0.66,0.94,1.04]
## The swing runs on one clock for every weapon: the body loads through 30% of
## the clip, the hips and chest snap the strike through 30-45%, the blade
## overshoots and is cushioned through 45-65%, and the last third eases back
## into the carry.
const SWING_LOAD_END := 0.30
const SWING_FOLLOW_END := 0.65
const SWING_SETTLE_END := 0.75
## The kinetic chain, as clip fractions of the shared strike arc. The pelvis
## turns first, the chest follows it, the clavicle drags the shoulder behind
## the chest, and the hand and blade tip trail everything.
const SWING_CHAIN_PELVIS := 0.034
const SWING_CHAIN_CHEST := 0.022
const SWING_CHAIN_CLAVICLE := 0.011
const SWING_CHAIN_BLADE := -0.014
## One diagonal cut, tuned per blade size. `yaw`/`rad` place the hilt in polar
## form around the body centre, `fwd`/`up` drive it in the swing frame,
## `blade_load`/`blade_cross` aim the blade at the chamber and follow-through
## and `tip_load`/`tip_down` pitch it. The drive carries the hilt across the
## centre line while the tip whips through the sector ahead of it.
const DIAGONAL_BLADE = [
	{"yaw_load":1.78, "yaw_cross":0.80, "rad_load":0.24, "rad_cross":0.38,
		"fwd_load":0.02, "fwd_cross":0.34, "up_load":0.24, "up_cross":-0.30,
		"blade_load":1.74, "blade_cross":1.60, "tip_load":0.58, "tip_down":-0.20,
		"pelvis_load":0.42, "pelvis_cross":0.28, "chest_load":0.84, "chest_cross":0.38,
		"lean_load":0.16, "lean_cross":0.30, "clavicle":0.16},
	{"yaw_load":1.86, "yaw_cross":0.86, "rad_load":0.26, "rad_cross":0.40,
		"fwd_load":0.00, "fwd_cross":0.38, "up_load":0.26, "up_cross":-0.32,
		"blade_load":1.90, "blade_cross":1.70, "tip_load":0.62, "tip_down":-0.22,
		"pelvis_load":0.48, "pelvis_cross":0.32, "chest_load":0.92, "chest_cross":0.44,
		"lean_load":0.16, "lean_cross":0.32, "clavicle":0.18},
	{"yaw_load":1.94, "yaw_cross":0.94, "rad_load":0.32, "rad_cross":0.44,
		"fwd_load":0.12, "fwd_cross":0.44, "up_load":0.40, "up_cross":-0.36,
		"blade_load":2.02, "blade_cross":1.80, "tip_load":0.66, "tip_down":-0.24,
		"pelvis_load":0.54, "pelvis_cross":0.36, "chest_load":0.98, "chest_cross":0.48,
		"lean_load":0.15, "lean_cross":0.34, "clavicle":0.20},
	# A club is short and top-heavy: the hilt stays closer to the body and the
	# head rolls over rather than whipping across.
	{"yaw_load":1.70, "yaw_cross":0.76, "rad_load":0.20, "rad_cross":0.32,
		"fwd_load":0.00, "fwd_cross":0.28, "up_load":0.20, "up_cross":-0.26,
		"blade_load":1.66, "blade_cross":1.56, "tip_load":0.54, "tip_down":-0.18,
		"pelvis_load":0.38, "pelvis_cross":0.26, "chest_load":0.78, "chest_cross":0.34,
		"lean_load":0.14, "lean_cross":0.28, "clavicle":0.14},
	# A whole limb is a two-handed sweep: the widest arc in the table and the
	# longest follow-through, because the far end has a metre and a half to travel.
	{"yaw_load":2.04, "yaw_cross":1.02, "rad_load":0.34, "rad_cross":0.50,
		"fwd_load":0.16, "fwd_cross":0.50, "up_load":0.44, "up_cross":-0.40,
		"blade_load":2.10, "blade_cross":1.88, "tip_load":0.70, "tip_down":-0.26,
		"pelvis_load":0.60, "pelvis_cross":0.40, "chest_load":1.02, "chest_cross":0.52,
		"lean_load":0.16, "lean_cross":0.36, "clavicle":0.22},
	# An axe falls where it is aimed rather than rolling over: the hilt drives out
	# further than a club's and the head drops through the sector, so the wedge
	# bites on the way down instead of sweeping flat across the body.
	{"yaw_load":1.74, "yaw_cross":0.80, "rad_load":0.22, "rad_cross":0.40,
		"fwd_load":0.04, "fwd_cross":0.36, "up_load":0.28, "up_cross":-0.40,
		"blade_load":1.72, "blade_cross":1.62, "tip_load":0.58, "tip_down":-0.34,
		"pelvis_load":0.44, "pelvis_cross":0.30, "chest_load":0.84, "chest_cross":0.38,
		"lean_load":0.15, "lean_cross":0.30, "clavicle":0.16},
]
const STAFF_SUPPORT_SPAN := 0.23
const STAFF_SWEEP_SPAN := 0.46
const STAFF_REACH = [1.60, 1.50, 1.56]
const MELEE_VARIANTS = ["overhead","diagonal_left","diagonal_right","stab"]
# The four entries above are also the two-bit OFF-hand wire alphabet. The two
# player techniques are single-weapon actions; their right phase is the wire ID.
const TECHNIQUE_WINDOW := Vector2(0.32,0.66)
## Both fitted overheads use the same normalised load and descent landmarks;
## _melee_clip_time maps the selected weapon's paid window onto them.
const SHOULDER_CHOP := {"name":"Sword_Shoulder_Chop", "duration":1.0, "strike_start":0.36, "strike_end":0.66}
const HIGH_CHOP := {"name":"Sword_High_Chop", "duration":1.0, "strike_start":0.36, "strike_end":0.66}
const GREAT_CHOP := {"name":GREAT_OVERHEAD, "duration":HIGH_CHOP.duration, "strike_start":HIGH_CHOP.strike_start, "strike_end":HIGH_CHOP.strike_end}
const TECHNIQUE_FINISH := 0.77
# Pose IDs 1..4 are the existing left/right, forehand/backhand diagonals.
const POSE_RETURN := 6
## Downed: the body goes to the ground over this long, then drags itself. The
## lie is not a hit reaction - the pelvis drops to a hand's width off the floor
## and the whole spine lays out along the ground - so a downed body reads from
## fifty metres and never looks like somebody standing very still.
const DOWNED_FALL_SECONDS := 0.5
const DOWNED_LIE_HEIGHT := 0.17
const DOWNED_LIE_PITCH := 1.30
const DOWNED_DRAG_SECONDS := 1.5
## How much of the body's blood has run out, 0..1, written by the owner so the
## drip rate speeds up as the clock runs down. Presentation only.
var blood_loss := 0.0
const RAISE_SECONDS := 0.30
const RELEASE_SECONDS := 0.28
const RECOVER_SECONDS := 0.95
## A crossbow is shot like a gun, so it is held like one: the body is barely
## bladed to the target, the stock is in the shoulder pocket, the eye is behind
## the rail, and both hands stay on the piece through the loose. The stance is
## a third of a bow's side-on turn, the aim is immediate, and the shot
## is a kick - the stock slams back into the shoulder and the muzzle climbs -
## rather than a hand leaving a string.
const CROSSBOW_STANCE_YAW := deg_to_rad(-26.0)
const CROSSBOW_LOWER_SECONDS := 0.12
const CROSSBOW_KICK_DEPTH := 0.055
const CROSSBOW_KICK_RISE := 0.20
const CROSSBOW_CARRY_PITCH := 0.42
## Keep the stock up across held shots and ease it down once on release.
## Negative means this isn't a held-trigger performance (e.g. an ability).
var _repeater_lift := -1.0
var _repeater_held := false
const REPEATER_CONTACT_TAG := -16.0
## READY is still actionable. The last few frames of a re-nock carry across
## that boundary, so a held, queued or quickly re-pressed draw starts high.
const BOW_PAUSE := 0.12
const BOW_LOWER := 0.28
var _bow_link := 0.0
var _fetch_arrow: Node3D
## Magical Nock skips the fetch, not the follow-through or next draw.
const MAGICAL_SETTLE_SECONDS := 0.30
const MAX_ELEVATION := deg_to_rad(25.0)
const STANCE_YAW := deg_to_rad(-80.0)
const MELEE_SAMPLE_SECONDS := 1.0 / 120.0
const BLEND_SECONDS := 0.12
# Both the ground jump and a paid kick crest about halfway through this beat.
# A longer drop goes on into Jump_Loop, never another push off the ground.
const JUMP_DRIVE_SECONDS := 0.64
static var _profile: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/characters/ironwood_ranger.json"))

var bow_index := 1
var sword_index := 1
var meatball_size_mult := 1.0
var meatball_radius_bonus := 0.0
## Which dagger profile the rig is holding (see `DAGGER_DATA`). Replicas carry
## this as the packed dagger index, so two shivs are never the same weapon.
var dagger_index := 0
## Model family for the held blade: "" is forged steel, "makeshift" is the
## salvage cleaver. Clubs and branches pick their own mesh from `sword_kind`.
var sword_skin := ""
## Hand setters pass through intermediate modes while resolving a loadout.
## Only the final visible pair needs its blade surfaces fitted.
var _changing_kit := false
var armor_pieces := {"head":ArmorData.NONE, "chest":ArmorData.NONE, "hands":ArmorData.NONE,
	"legs":ArmorData.NONE, "feet":ArmorData.NONE}
## 5-bit mask (in ArmorData.SLOTS order) marking slots dressed in zero-bonus starter class garb.
var starter_armor_mask: int = 0:
	set(value):
		starter_armor_mask = value
		if _built:
			_apply_armor_visibility()
var weapon := "bow"
## The primary category stays sword or dagger while `weapon` is dual.
## Session mode changes still choose whether that primary is drawn.
var main_hand_kind := "sword"
var phase := "READY"
var draw_amount := 0.0
var charge_frozen := false
var bow_hand: Node3D
var string_hand: Node3D
var active_bow: Bow
var active_sword: Node3D
var active_dagger: Node3D
var active_shield
var shield_equipped := false
var shield_variant := 1
var consumable_kind := ""
var downed_pose := false
## A body that died on the ground is not still dragging itself: the lie is held
## where it fell, with the pull cycle parked and the arm planted.
var corpse_still := false
## Permanent handoff for a mob rig, distinct from a revivable downed ranger.
var _ragdoll_owns_pose := false
var _downed_clock := 0.0
var _downed_blend := 0.0
var _bandage_prop: Node3D
var _potion_prop: Node3D
var active_staff: Node3D
var _edge_flames: Array[WeaponFlame] = []
var active_off_weapon: Node3D
var active_focus: Node3D
var staff_index := 0
var staff_active := false
## Combat supplies the scenery query; previews need only the same pose solver.
var staff_obstructed := Callable()
var _staff_contact_time := -1.0
var _staff_clear_time := 0.0
var _staff_whirlwind := false
## The off hand defaults to the dagger so the established dual-wield mode keeps
## its visible left-hand weapon until a loadout replaces it.
var off_weapon_kind := "dagger"
var off_weapon_index := 0
var off_weapon_active := true
var focus_kind := ""
var focus_index := 0
var focus_active := false
## Keep run bonuses separate from focus IDs so either can be refreshed without
## folding a previous total back into the next dress.
var gear_stats := {}
var trinkets := {"off":""}
var trinket_stats := {}
## Catalog identities from the dress, not inferred from shared mesh indices.
var held_main_id := ""
var player_hands := false
var held_off_id := ""
var packed_hand_kit := 0
## Family -> starter id, already projected onto those exact hands.
var starter_choices: Dictionary = {}
var _ward: EnergyShield
var skeleton: Skeleton3D
var _phase_time := 0.0
var _roll_progress := -1.0
var _roll_weapon: RollWeaponPose
var slide_progress := -1.0
var _slide_direction := Vector3.FORWARD
var _slide_weight := 0.0
var _velocity := Vector3.ZERO
var _grounded := true
var _blocking := false
var _block_forward := Vector3.FORWARD
## The guard's own line, in three dimensions, and its elevation in radians: what
## the eye is doing decides whether the guard is over the head or at the belly
## (`face_block`). A level guard is 0.
var _block_normal := Vector3.FORWARD
var _block_pitch := 0.0
var _crouch_amount := 0.0
var _ground_sampler := Callable()
var _aim_point := Vector3(0,1.5,-20)
var _motion_time := 0.0
var _locomotion_phase := 0.0
## Presentation time only: quiet seconds or (negative) the outgoing hold's
## fraction while starting to walk. READY's existing time slot carries it.
const REST_DELAY := 3.0
const REST_SETTLE := 0.70
const REST_WAKE := 0.18
const REST_SPEED_SQ := 0.07 * 0.07
var _rest_weight := 0.0
var _rest_clock := 0.0:
	set(value):
		_rest_clock = value
		_rest_weight = smoothstep(0.0, 1.0, -value) if value < 0.0 else smoothstep(REST_DELAY, REST_DELAY + REST_SETTLE, value)
var _rest_main: Node3D
var _rest_off: Node3D
var _rest_main_id := ""
var _rest_off_id := ""
var _rest_draw_from := 0.0
var _rest_painted := false
# Full-cycle metres: median backward speed of the lowest skinned boot vertex
# within 25 mm of contact, times clip duration (Male_Ranger_Feet_Boots, 60 Hz).
const WALK_STRIDE := 1.379
const JOG_STRIDE := 5.817
const SPRINT_STRIDE := 5.951
var _gait_velocity := Vector3.ZERO
var _gait_lean := Vector3.ZERO
var _body_yaw := 0.0
var _leg_yaw := 0.0
var _gait_clip := "Walk_Loop"
# Only an uninterrupted gait-to-gait fade keeps sampling its outgoing foot.
# Actions still fade from the exact captured pose, never a later blade key.
var _outgoing_gait := ""
var _outgoing_legs := false
var _leaving_sword_idle := false
var _still_plant := 1.0
var _traveling := false
var _backpedal := false
var _last_gait_origin := Vector3.INF
## Changes only on discontinuities: a following eye must cut even a short blink.
var locomotion_cut := 0
var _shoe_anchors: Array[Vector3] = [Vector3.INF, Vector3.INF]
var _heel_plant := [true,true]
var _plant_gait := false
var _plant_offsets: Array[Vector3] = [Vector3.ZERO,Vector3.ZERO]
var _plant_release := 0.0
var _terrain_step := 0.0
var _terrain_offsets := Vector2.INF
var _slide_exit_pose: Array[Transform3D] = []
var _slide_exit_left := 0.0
var _repeat_takeoff := false
var _air_time := 0.0
var _jump_stride: Animation
var _jump_arm_tracks: Array[Vector2i] = []
var _landing_weight := 0.0
## Set by apply_animation_state(): this rig is posed from the wire, so the one
## clock a sample cannot drive from the pose alone - the flip - runs locally
## between samples. set_roll() clears it for a body that owns its roll clock.
var _pose_from_snapshots := false
## The predicting peer owns its own gait: the wire's motion clock is the host's
## body, and a held host pose re-applied every 20 Hz made a locally moving body
## look like it was running on the spot. Combat, ability and roll state still
## come from the wire; only the locomotion phase and speed stay local.
var local_locomotion := false
## A delayed observer covers its interpolated distance, but (unlike a
## predicting owner) still receives the host's airborne and landing clocks.
var _playout_stride := false
var _release_draw := 0.0
var _release_charge := 0.0
var _release_raise := 0.0
var _release_grip := Vector3.ZERO
var _release_contact := Vector3.ZERO
var _release_bow_rotation := Quaternion.IDENTITY
var last_arrow_visual_origin := Vector3.ZERO
## Damage of the last ordinary volley; charge and flight speed stay independent.
var last_arrow_damage_scale := 1.0
var release_index := 0 # Index of the arrow currently being emitted in this nock.
var release_count := 1
var _model: Node3D
## A per-body look, as `WarbandLooks.profile_for()` builds it. Empty is the
## shipped ranger: every other rig in the game leaves it alone.
##
## A body sets this *before* the rig enters the tree, because the height it
## carries is baked into the model before the rig measures its own legs and
## soles - the same measurements that keep feet on the ground.
var appearance: Dictionary = {}
## A whole-body skin worn instead of the ranger's own body - a GLB skinned to
## this rig's own skeleton, carrying its own cloth and its own silhouette. The
## warband's watchers are the wood's creatures standing on a human's rig: the
## creature's mesh, this rig's 65 bones and its authored clips. A body with a
## skin draws no armour, no naked layer and no shipped head, because the skin
## *is* the body. Set it before the node enters the tree. Keys: `path` (the
## skin scene), `node` (its root name) and `height` (its size relative to the
## authored 1.87 m rig).
var body_skin: Dictionary = {}
## The owner turns this rig itself (a mob has one facing and a quarry, not a
## walk direction): the locomotion cycle may then pose the legs but must not
## snap the whole body onto its velocity.
var heading_locked := false
## A rig that carries one piece and nothing else. The hero rig builds its whole
## arsenal in `_ready` - three bows, five swords, two off-hand swords, two
## staves, four focuses, a dagger, a shield and two consumables, three hundred
## and fifty nodes - because a player may reach for any of them. A mob never
## does: it is handed one catalog piece and keeps it. Built on demand, the same
## body costs fifteen nodes instead of three hundred and fifty.
var sparse_props := false
## Lightweight minion LOD mode (Boys, Raised Skeletons): skips 120 Hz melee
## substeps and 6-raycast foot IK while keeping smooth authored combat poses.
var minion_lod := false
## Physics ticks per pose solve (`set_pose_stride`). A body the eye only sees
## across a room keeps its authored cycle on a coarser clock: the tracks still
## advance by the whole elapsed time, sampled every `_pose_stride` ticks.
var _pose_stride := 1
var _stride_ticks := 0
var _stride_delta := 0.0
## A rig only the eye reads - a watcher's, whose brain lands its blows - also
## follows the camera (`_eye_stride`) and poses from the drawn frame instead of
## the physics tick, set by its owner. The clocks are never short: a coarser
## solve advances them by the whole elapsed time.
var view_paced := false:
	set(value):
		view_paced = value
		if is_inside_tree():
			set_process(value)
const VIEW_NEAR := 20.0
## Frames per solve for a body off the screen (`_eye_stride`).
const VIEW_OFF := 20
const VIEW_OFF_SHADOW := 6
var _view_stride := 1
var _last_view_tick := -1
## The drawn frame this rig's skeleton was last solved in (`pose_is_current`).
var _posed_frame := -1
## Whether this rig's meshes still cast, so a pose off the screen still shows.
var _casts_shadow := true
## The height that was baked in, so head hitboxes and reported heights agree.
var _looks_height := 1.0
var _looks_face: Node3D
var _looks_hair: Node3D
## Immutable imported geometry/skin pairs; a body only instantiates its own cut.
static var _looks_library: Dictionary = {}
## What this body does to the armour it wears (`ArmorFlair`), when its look
## carries a flair. Null for every body without one.
var _flair: ArmorFlair
## The worn body skin's root and its skinned meshes, in draw order.
var _skin_root: Node3D
var _skin_meshes: Array[MeshInstance3D] = []
var _player: AnimationPlayer
var _bows: Array[Bow] = []
var _swords: Array[Node3D] = []
var _off_swords: Array[Node3D] = []
var _off_dagger: Node3D
var _staffs: Array[Node3D] = []
var _focus_items: Dictionary = {}
var _armor_meshes: Dictionary = {}
var _starter_rag_meshes: Dictionary = {}
var _chest: Node3D
var _quiver: Node3D
var _chest_rest_basis := Basis.IDENTITY
var _bones: Dictionary = {}
var _arms: Array[PackedInt32Array] = []
var _hand_rest_inverse: Array[Basis] = []
var _legs: Array[PackedInt32Array] = []
var _leg_lengths := Vector2.ZERO
var _leg_bones := PackedInt32Array()
var _lower_pose: Array[Transform3D] = []
var _runner_ankles: Array[Transform3D] = [Transform3D.IDENTITY, Transform3D.IDENTITY]
var _blend_pose: Array[Transform3D] = []
## How many bones the skeleton has, read once. `get_bone_count()` is a native call
## and the solve walked four loops of sixty-five asking for it every time.
var _bone_count := 0
## Clip lengths by name: `_clip_length(clip)` unwraps a resource
## per call and the solve asked for it two or three times a frame.
var _clip_seconds := {}
var _crouch_pose: Array[Transform3D] = []
var _slide_crouch_pose: Array[Transform3D] = []
var _crouch_lowering := 0.0
var _trunk_bones := PackedInt32Array()
var _guard_bones := PackedInt32Array()
var _guard_pose: Array[Transform3D] = []
var _display_clip := ""
var _display_lower_clip := ""
var _display_lower_weight := 0.0
var _display_full_body := false
var _display_weapon := ""
var _display_drawing := false
var _display_diagonal := 0
var _display_staff_chop := false
var _display_staff_spin := false
var _blend_time := BLEND_SECONDS
var _chop_wrist_key := Quaternion.IDENTITY
var _display_time := 0.0
var _lower_blend_time := BLEND_SECONDS
var _lower_blend_pose: Array[Transform3D] = []
var _palm_left := Vector3.ZERO
var _left_finger_row := Vector3.ZERO
var _palm_right := Vector3.ZERO
const MeleeGrip = preload("res://scripts/melee_hand_contact.gd")
var _digit_contact := MeleeGrip.new()
var _tool_grip := Vector3.ZERO
var _tool_grip_left := Vector3.ZERO
var _support_hold := Vector3.ZERO
var _right_wrap := -1
var _left_wrap := -1
var _jaw_bone := -1
var _jaw_offset := Vector3.ZERO
var _bow_grip_basis := Basis.IDENTITY
var _ranged_fingers: Array[PackedInt32Array] = []
var _sword_grip := Transform3D.IDENTITY
var _sword_grip_left := Transform3D.IDENTITY
var _melee_hand := "right"
var _right_variant := "overhead"
## The welds that ride the steel in one hand (`{main: {...}, off: {...}}`), set by
## `SeatLoadout` off the warband's ledger: `overhead_damage`, `overhead_speed`.
## Where the alternating click cuts are in their chain: `0` is the first cut of a
## pair, `1` the second - the one a greatsword swings off the first's momentum.
## A stab, an overhead or an aborted swing breaks the chain.
var _diagonal_chain := 0
var _left_variant := "overhead"
## Extra arrows pinched between the string fingers beside the one on the string,
## fed by the wheel while a draw is open (`stack_nock`). One to three: the shot
## is a fan of `nock_arrows()`.
const MAX_NOCK_STACK := 3
## How far apart the fan's shafts leave, in degrees.
const NOCK_FAN_DEGREES := 3.0
var nock_stack := 0
var _nock_props: Array[Node3D] = []
var _left_melee_time := -1.0
var _right_melee_time := -1.0
var _left_melee_duration := float(dagger_profile(0).seconds)
var _right_melee_duration := 1.0
var _swing_start_hand: Array[Transform3D] = [Transform3D.IDENTITY,Transform3D.IDENTITY]
var _swing_start_valid: Array[bool] = [false,false]
var _swing_start_elbow: Array[Vector3] = [Vector3.ZERO,Vector3.ZERO]
var _short_carry_frame: Array[Quaternion] = []
var _short_follow_frame: Array[Quaternion] = []
var _short_return := -1.0
var _swing_support_depth := -1.0
var _swing_support_roll := Basis.IDENTITY
var _edge_roll := PackedFloat32Array([0.0,0.0])
var _edge_azimuth := PackedFloat32Array([0.0,0.0])
var _edge_valid := [false,false]
var _edge_previous: Array[Quaternion] = [Quaternion.IDENTITY,Quaternion.IDENTITY]
var _fore_previous: Array[Quaternion] = [Quaternion.IDENTITY,Quaternion.IDENTITY]
var _upper_previous: Array[Quaternion] = [Quaternion.IDENTITY,Quaternion.IDENTITY]
var _bend_previous: Array[Vector3] = [Vector3.ZERO,Vector3.ZERO]
var _last_grasp: Array[Basis] = [Basis.IDENTITY, Basis.IDENTITY]
var _rib_space := Transform3D.IDENTITY
var _rib_start := Vector3.ZERO
var _rib_end := Vector3.ZERO
## World-space plants acquired once on entering a grounded cut. The front
## sole stays put; the rear ankle orbits its tread instead of skating.
var _swing_stance: Array[Transform3D] = [Transform3D.IDENTITY,Transform3D.IDENTITY]
var _swing_stance_offset := Vector3.ZERO
var _swing_rear := 1
var _swing_ball: Array[Transform3D] = [Transform3D.IDENTITY, Transform3D.IDENTITY]
var _swing_stance_valid := false
var strafing := false
var _step_progress := -1.0
var _step_direction := Vector3.RIGHT
var _step_facing_hold := 0.0
var _hit_react := 0.0
var ability_id := ""
var ability_clip := ""
## The catalog source describes the kind of tool contact, not what is played.
var ability_source := ""
var ability_duration := 1.0
## Only the authority runner's optional gesture lends the hands back. Direct
## begin_ability performances (pose tools and committed skills) stay exclusive.
var _spell_pose := false
var _spell_tracks_aim := false
## Bow skills use the bow's live grip, loose and aim solve, even when the
## body and stepping feet come from a discipline-specific clip.
var ability_bow := false
var ability_rate := 1.0
var ability_index := -1
var ability_spin := 0.0
## Committed travel owns the feet through the hit (except a running charge).
var ability_travel := 0.0
## The clip authors the off hand. A two-handed blade fits that keyed
## support palm to its actual handle; a one-hander keeps its free arm.
var ability_offhand_authored := false
## Some native wrist tracks were already fitted around a physical weapon.
## Keep their fit policy separate from ownership of the full-body performance.
var _ability_fitted_arms := false
var _neutral_right_arm: Dictionary = {}
var _offhand_offset := Vector3(0.03,-0.23,0.28)
## Where the off hand rides once the body is running: down beside the hip, level
## with the sword hand, so the pair read as two blades carried by one runner
## instead of one hand at the hip and one folded up at the chest.
const OFFHAND_RUN_OFFSET := Vector3(0.10,-0.40,0.08)
const PAIRED_CARRY_CLASSES := ["sword", "axe"]
var _offhand_weapon_basis := Basis.IDENTITY
var _offhand_pole := Vector3(0.40,-0.20,0.50)
var _foot_height := Vector2.ZERO
var _foot_up: Array[Vector3] = []
var _built := false
## The authored crossfade starts at the previous *clip*, whereas a board or
## staff was physically held by the evaluated arms. Crossfade those six local
## rotations at action boundaries; never feed corrected poses back into a clip.
var _prop_tag := -1
var _prop_fade := 1.0
var _prop_start: Array[Quaternion] = []
var _wake_coupled := false
var _wake_throw := false
var _wake_bar := Transform3D.IDENTITY # primary grip in actor space, not the staff mesh origin
var _wake_palms: Array[Basis] = [Basis.IDENTITY, Basis.IDENTITY]
var _wake_grips: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _wake_span := 0.0
var _board_target := Transform3D.IDENTITY
var _board_from := Basis.IDENTITY
var _board_from_y := 0.0
var _board_hold_y := 0.0

static func _performance_library() -> AnimationLibrary:
	if _performances == null:
		# A runtime load, not a parse-time dependency on the output of the baker.
		var library := load(PERFORMANCE_PATH) as AnimationLibrary
		if library == null:
			push_error("Missing ranger AnimationLibrary: " + PERFORMANCE_PATH)
			return null
		var required := AbilityRules.catalog_ids()
		required.append_array(["bandage", "healing_potion", "greatsword_overhead"])
		for id in required:
			if not library.has_animation(id) or not is_equal_approx(library.get_animation(id).length, 1.0):
				push_error("Missing or non-normalized ranger performance: " + id)
				return null
		_performances = library
	return _performances

func _ready() -> void:
	name = "Archer"
	_model = CHARACTER.instantiate()
	add_child(_model)
	# Height is baked into the model, not the rig node: the rig's own transform is
	# rewritten by turns and teleports, and everything the rig carries - weapons,
	# the quiver, the shield - is placed from *bone* transforms, so a scale here
	# takes the body and its kit together and leaves the capsule alone.
	if not appearance.is_empty():
		_looks_height = clampf(float(appearance.get("height", 1.0)), 0.80, 1.20)
	elif not body_skin.is_empty():
		# An antlered warden stands above a ranger; use the creature's fit scale.
		_looks_height = clampf(float(body_skin.get("height", 1.0)), 0.40, 3.00)
	_model.basis = _model_basis(PI)
	skeleton = _find_node_of_type(_model, "Skeleton3D") as Skeleton3D
	_player = _find_node_of_type(_model, "AnimationPlayer") as AnimationPlayer
	assert(skeleton != null and _player != null, "The ranger asset must contain its rig and authored animation library")
	if not _player.has_animation_library(&"performance"):
		var library := _performance_library()
		if library == null or _player.add_animation_library(&"performance", library) != OK:
			return
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_bone_count = skeleton.get_bone_count()
	for index in _bone_count:
		_bones[skeleton.get_bone_name(index)] = index
		_blend_pose.append(Transform3D.IDENTITY)
		_crouch_pose.append(Transform3D.IDENTITY)
	for side in ["l", "r"]:
		_arms.append(PackedInt32Array([_bones["upperarm_"+side],_bones["lowerarm_"+side],_bones["hand_"+side]]))
		_hand_rest_inverse.append(skeleton.get_bone_rest(_bones["hand_"+side]).basis.orthonormalized().transposed())
		_legs.append(PackedInt32Array([_bones["thigh_"+side],_bones["calf_"+side],_bones["foot_"+side]]))
		for prefix in ["thigh_", "calf_", "foot_", "ball_", "ball_leaf_"]:
			_leg_bones.append(_bones[prefix+side])
	_leg_bones.append(_bones.pelvis)
	_lower_pose.resize(_leg_bones.size())
	_lower_blend_pose.resize(_leg_bones.size())
	for bone_name in ["pelvis","spine_01","spine_02","spine_03","neck_01","Head"]:
		_trunk_bones.append(_bones[bone_name])
	# Measure the authored drop from standing idle before fitting it to the capsule.
	_sample_clip("Idle_Loop",0.0)
	var standing_pelvis := skeleton.get_bone_global_pose(_bones.pelvis).origin.y
	_sample_clip(str(_profile.clips.crouch_idle.name),0.0)
	_crouch_lowering = 0.58-(standing_pelvis-skeleton.get_bone_global_pose(_bones.pelvis).origin.y)
	for bone in _bone_count:
		_slide_crouch_pose.append(skeleton.get_bone_pose(bone))
	_palm_left = _vector(_profile.palms.left)
	_palm_right = _vector(_profile.palms.right)
	_left_finger_row = (skeleton.get_bone_rest(_bones.index_01_l).origin \
		-skeleton.get_bone_rest(_bones.pinky_01_l).origin).normalized()
	_jaw_bone = int(_bones[_profile.bow_anchor.bone])
	_jaw_offset = _vector(_profile.bow_anchor.position)
	var rotation: Array = _profile.sword_grip.rotation
	_sword_grip = Transform3D(Basis(Quaternion(rotation[0],rotation[1],rotation[2],rotation[3]).normalized()),_vector(_profile.sword_grip.position))
	_sword_grip_left = _mirror_transform(_sword_grip)
	_tool_grip = _sword_grip.origin
	_tool_grip_left = _sword_grip_left.origin
	_digit_contact.bind(skeleton)
	_offhand_weapon_basis = Basis.looking_at(Vector3(0.0,-0.25,1.0).normalized(),Vector3.UP)
	for side in 2:
		var rest := skeleton.global_transform * skeleton.get_bone_global_rest(_legs[side][2])
		_foot_height[side] = (rest.origin.y-global_position.y)/_looks_height
		var thigh := skeleton.get_bone_global_rest(_legs[side][0]).origin
		var calf := skeleton.get_bone_global_rest(_legs[side][1]).origin
		_leg_lengths[side] = thigh.distance_to(calf)+calf.distance_to(skeleton.get_bone_global_rest(_legs[side][2]).origin)
		_foot_up.append(rest.basis.orthonormalized().inverse()*Vector3.UP)
	for bone in _bone_count:
		var ancestor := bone
		while ancestor >= 0:
			if ancestor == int(_bones.clavicle_l) or ancestor == int(_bones.clavicle_r):
				_guard_bones.append(bone)
				_guard_pose.append(Transform3D.IDENTITY)
				break
			ancestor = skeleton.get_bone_parent(ancestor)
	_sample_clip("Sword_Idle_OneHand",0.0)
	for bone_name in ["clavicle_r","upperarm_r","lowerarm_r","hand_r"]:
		_neutral_right_arm[int(_bones[bone_name])] = skeleton.get_bone_pose(int(_bones[bone_name]))
	var carry_basis := global_basis * Basis(Vector3.RIGHT,-0.45)
	_bow_grip_basis = _bone_world(_arms[0][2]).basis.orthonormalized().transposed()*carry_basis.orthonormalized()
	for side in ["l","r"]:
		_ranged_fingers.append(PackedInt32Array([_bones["index_01_"+side],_bones["index_02_"+side],_bones["index_04_leaf_"+side]]))
	bow_hand = Node3D.new()
	bow_hand.name = "BowGrip"
	add_child(bow_hand)
	string_hand = Node3D.new()
	string_hand.name = "StringGrip"
	add_child(string_hand)
	if sparse_props:
		# One piece, built when it is handed over: see `sparse_props`.
		weapon = "none"
		main_hand_kind = "none"
		_build_equipment()
		_built = true
		_attach_looks()
		_apply_armor_visibility()
		if not body_skin.is_empty():
			_attach_body_skin()
		_update_pose(0.0)
		set_process(view_paced)
		return
	for index in BOW_DATA.size():
		var bow := create_bow(index)
		add_child(bow)
		_bows.append(bow)
	for index in SWORD_DATA.size():
		var sword := Sword.new()
		sword.sword_kind = index
		sword.blade_length = float(SWORD_DATA[index].length)
		add_child(sword)
		_swords.append(sword)
	var dagger := Dagger.new()
	dagger.dagger_kind = dagger_index
	dagger.blade_length = float(dagger_profile(dagger_index).length)
	add_child(dagger)
	dagger.visible = false
	_ensure_shield()
	active_bow = _bows[bow_index]
	active_sword = _swords[sword_index]
	active_dagger = dagger
	_build_weapon_visuals()
	active_off_weapon = _off_weapon_mesh()
	active_staff = _staffs[0]
	if staff_active:
		active_staff = _staffs[staff_index]
	if focus_active:
		active_focus = _focus_items.get(focus_kind,null)
	_build_equipment()
	_build_consumable_props()
	_built = true
	_attach_looks()
	set_bow(bow_index)
	set_sword(sword_index)
	_apply_armor_visibility()
	if not body_skin.is_empty():
		_attach_body_skin()
	_update_pose(0.0)
	# The drawn-frame clock is this rig's only pose clock where its owner asked
	# for one; a rig posed by the physics tick never pays for it.
	set_process(view_paced)

## The body is on the ground. Called by whichever layer owns the health - the
## arena actor, the frontier body, a warband replica - and idempotent, so a
## snapshot that repeats the flag never restarts the fall.
func set_downed(value: bool) -> void:
	if value == downed_pose:
		return
	downed_pose = value
	_downed_clock = 0.0
	if value:
		# Nothing else may own the skeleton while the body is on the floor: a
		# held draw, a swing or a slide would all be posed on top of the
		# lie and pull it apart.
		_clear_repeater()
		_bow_link = 0.0
		cancel_consumable()
		if is_ability():
			_reset_ability_state()
		_clear_melee()
		_blocking = false
		phase = "READY"
		draw_amount = 0.0
		_roll_progress = -1.0
		set_step(-1.0, Vector3.FORWARD)
		set_slide(-1.0, Vector3.FORWARD)
		_crouch_amount = 0.0
	else:
		_downed_blend = 0.0
		corpse_still = false
	_update_pose(0.0)
	downed_pose_changed.emit(value)


## A body that is not coming back: it keeps the lie it fell in, and the drag cycle
## that kept it moving stops where it is. Cleared by `set_downed(false)` on every
## revive, respawn and scene reset.
func set_corpse(value: bool) -> void:
	corpse_still = value
	if not value:
		return
	set_downed(true)
	# The pull is a cycle: parked at its start, the arm is planted and the body
	# lies still instead of breathing its way through the dirt.
	_downed_clock = 0.0


## True when the body is down or still falling to the floor.
func is_downed_pose() -> bool:
	return downed_pose or _downed_blend > 0.0


func _advance_downed(delta: float) -> void:
	if not corpse_still:
		_downed_clock += maxf(delta, 0.0)
	var target := 1.0 if downed_pose else 0.0
	_downed_blend = move_toward(_downed_blend, target,
		maxf(delta, 0.0) / DOWNED_FALL_SECONDS)


## The lie itself. Runs after every other pose solve, on top of whatever the
## clip and the aim produced, because a body on the ground is doing none of it.
## The fall is a blend of the standing pose into a prone one; the drag cycle
## then pulls with one arm while the other plants, and the legs trail behind.
func _apply_downed_pose() -> void:
	var blend := clampf(_downed_blend, 0.0, 1.0)
	if blend <= 0.0001:
		return
	var body_basis := global_transform.basis.orthonormalized()
	var right := body_basis.x.normalized()
	var forward := -body_basis.z.normalized()
	var drag := fposmod(_downed_clock, DOWNED_DRAG_SECONDS) / DOWNED_DRAG_SECONDS
	var wave := sin(drag * TAU)
	var lie := DOWNED_LIE_PITCH * blend
	# The pelvis leads: pitched over onto the chest and dropped to a hand's
	# width off the floor, creeping forward as the body drags itself.
	var pelvis := _bone_world(_bones.pelvis)
	var target_y := global_position.y + DOWNED_LIE_HEIGHT + 0.02 * wave
	pelvis.basis = Basis(right, -lie) * pelvis.basis
	pelvis.origin.y = lerpf(pelvis.origin.y, target_y, blend)
	pelvis.origin += forward * (0.18 * blend * (0.5 + 0.5 * wave))
	_set_bone_world(_bones.pelvis, pelvis)
	# The head comes up off the dirt and looks where the body is going.
	var head := _bone_world(_bones.Head)
	head.basis = Basis(right, lie * 0.62) * head.basis
	head.basis = Basis(Vector3.UP, -0.20 * blend) * head.basis
	_set_bone_world(_bones.Head, head)
	# Legs: dragged behind, the offbeat knee pulled up under the hip.
	for side in 2:
		var sign := 1.0 if side == 0 else -1.0
		var bend := 0.16 + 0.26 * (0.5 + 0.5 * wave * sign)
		var thigh := _bone_world(_legs[side][0])
		thigh.basis = thigh.basis * Basis(Vector3.RIGHT, -bend * 0.7 * blend)
		_set_bone_world(_legs[side][0], thigh)
		var calf := _bone_world(_legs[side][1])
		calf.basis = calf.basis * Basis(Vector3.RIGHT, bend * 1.3 * blend)
		_set_bone_world(_legs[side][1], calf)
	# Arms: one pulls, the other plants. Elbows stay out, so the shoulders are
	# never under the chest and the silhouette reads as a person, not a log.
	for arm in 2:
		var sign := 1.0 if arm == 0 else -1.0
		var pull := 0.5 + 0.5 * wave * sign
		var upper := _bone_world(_arms[arm][0])
		upper.basis = upper.basis * Basis(Vector3.UP, 0.42 * sign * blend) \
			* Basis(Vector3.RIGHT, lerpf(-0.55, 0.30, pull) * blend)
		_set_bone_world(_arms[arm][0], upper)
		var lower := _bone_world(_arms[arm][1])
		lower.basis = lower.basis * Basis(Vector3.RIGHT, lerpf(1.45, 0.65, pull) * blend)
		_set_bone_world(_arms[arm][1], lower)


## Death hand-off for a corpse ragdoll: the skeleton goes fully limp, so the
## Archer's separately transformed props (bows, swords, shield, quiver,
## consumables) and bone-riding blood attachments can no longer follow it.
## Hide them and stop the physics-clock animation before the skin is simulated.
func enter_corpse_pose() -> void:
	# Stopping both clocks isn't enough: disarming a watcher or cancelling a
	# clone's guard also asks for a synchronous pose solve. From this point the
	# last displayed pose belongs to physics, even after its simulator retires.
	_ragdoll_owns_pose = true
	set_physics_process(false)
	# The drawn-frame clock is a pose clock too: a corpse poses from neither.
	set_process(false)
	for child in get_children():
		if child == _model:
			continue
		if child is Node3D:
			(child as Node3D).visible = false
	if skeleton != null:
		for child in skeleton.get_children():
			if child is BoneAttachment3D:
				(child as BoneAttachment3D).visible = false


func _find_node_of_type(root: Node, type_name: String) -> Node:
	if root.is_class(type_name):
		return root
	for child in root.get_children():
		var found := _find_node_of_type(child,type_name)
		if found != null:
			return found
	return null

func _vector(values: Array) -> Vector3:
	return Vector3(float(values[0]),float(values[1]),float(values[2]))

func _mirror_transform(value: Transform3D) -> Transform3D:
	# The imported skeleton's left side is the exact X mirror of its right side.
	var mirror := Basis(Vector3(-1,0,0),Vector3(0,1,0),Vector3(0,0,1))
	return Transform3D(mirror*value.basis*mirror,mirror*value.origin)

func _build_equipment() -> void:
	_chest = Node3D.new()
	add_child(_chest)
	_chest_rest_basis = (global_transform.affine_inverse() * skeleton.global_transform * skeleton.get_bone_global_rest(_bones.spine_03)).basis
	_quiver = Node3D.new()
	_quiver.position = Vector3(0.06, -0.044, 0.175)
	_quiver.rotation.z = -0.53
	_chest.add_child(_quiver)
	var case_view := MeshInstance3D.new()
	case_view.name = "TravelCase"
	case_view.mesh = FieldQuiver.mesh()
	_quiver.add_child(case_view)
	_build_armor_meshes()
	# A body skin draws no armour at all: the creature's own cloth is the body,
	# and a set of forged pieces under it would be hidden work on eleven bodies
	# a clearing.
	if body_skin.is_empty():
		_attach_external_armor()


## Every set that ships as its own skinned GLB is bound to a copy of this rig's
## skeleton at runtime, so adding a set never means rebuilding the hero asset.
## Each entry names the set, the file, and the node names per slot; a slot the
## file does not carry stays empty, which is how the naked set gets a bare head
## and bare hands instead of a hidden copy of the leather outfit.
const EXTERNAL_ARMOR := {
	"makeshift": {
		"scene": "res://assets/characters/armor/ironwood_makeshift.glb",
		"pieces": {
			"head": "Armor_Makeshift_Head", "chest": "Armor_Makeshift_Chest",
			"hands": "Armor_Makeshift_Hands", "legs": "Armor_Makeshift_Legs",
			"feet": "Armor_Makeshift_Feet",
		},
	},
	"naked": {
		"scene": "res://assets/characters/armor/ironwood_naked.glb",
		"pieces": {
			"chest": "Armor_Naked_Chest", "hands": "Armor_Naked_Hands",
			"legs": "Armor_Naked_Legs", "feet": "Armor_Naked_Feet",
		},
	},
	"briarwood": {
		"scene": "res://assets/characters/armor/ironwood_briarwood.glb",
		"pieces": {
			"head": "Armor_Briarwood_Head", "chest": "Armor_Briarwood_Chest",
			"hands": "Armor_Briarwood_Hands", "legs": "Armor_Briarwood_Legs",
			"feet": "Armor_Briarwood_Feet",
		},
	},
	"hollow": {
		"scene": "res://assets/characters/armor/ironwood_hollow.glb",
		"pieces": {
			"head": "Armor_Hollow_Head", "chest": "Armor_Hollow_Chest",
			"hands": "Armor_Hollow_Hands", "legs": "Armor_Hollow_Legs",
			"feet": "Armor_Hollow_Feet",
		},
	},
	"sanctuary": {
		"scene": "res://assets/characters/armor/ironwood_sanctuary.glb",
		"pieces": {
			"head": "Armor_Sanctuary_Head", "chest": "Armor_Sanctuary_Chest",
			"hands": "Armor_Sanctuary_Hands", "legs": "Armor_Sanctuary_Legs",
			"feet": "Armor_Sanctuary_Feet",
		},
	},
	"causeway": {
		"scene": "res://assets/characters/armor/ironwood_causeway.glb",
		"pieces": {
			"head": "Armor_Causeway_Head", "chest": "Armor_Causeway_Chest",
			"hands": "Armor_Causeway_Hands", "legs": "Armor_Causeway_Legs",
			"feet": "Armor_Causeway_Feet",
		},
	},
	"gorge": {
		"scene": "res://assets/characters/armor/ironwood_gorge.glb",
		"pieces": {
			"head": "Armor_Gorge_Head", "chest": "Armor_Gorge_Chest",
			"hands": "Armor_Gorge_Hands", "legs": "Armor_Gorge_Legs",
			"feet": "Armor_Gorge_Feet",
		},
	},
}


const STARTER_RAGS_SCENE := "res://assets/characters/armor/ironwood_starter_rags.glb"
const STARTER_RAGS_PIECES := {
	"levy": {
		"head": "Rags_Levy_Head", "chest": "Rags_Levy_Chest",
		"hands": "Rags_Levy_Hands", "legs": "Rags_Levy_Legs", "feet": "Rags_Levy_Feet",
	},
	"scout": {
		"head": "Rags_Scout_Head", "chest": "Rags_Scout_Chest",
		"hands": "Rags_Scout_Hands", "legs": "Rags_Scout_Legs", "feet": "Rags_Scout_Feet",
	},
	"mage": {
		"head": "Rags_Mage_Head", "chest": "Rags_Mage_Chest",
		"hands": "Rags_Mage_Hands", "legs": "Rags_Mage_Legs", "feet": "Rags_Mage_Feet",
	},
}


func _attach_external_armor() -> void:
	for set_name: String in EXTERNAL_ARMOR:
		_attach_armor_file(set_name, EXTERNAL_ARMOR[set_name] as Dictionary)
	_attach_starter_rags()


func _attach_starter_rags() -> void:
	if not ResourceLoader.exists(STARTER_RAGS_SCENE):
		return
	var packed := load(STARTER_RAGS_SCENE) as PackedScene
	if packed == null:
		return
	var instance := packed.instantiate() as Node3D
	instance.name = "StarterRags"
	_model.add_child(instance)
	for variant: String in STARTER_RAGS_PIECES:
		_starter_rag_meshes[variant] = {}
		var slots: Dictionary = STARTER_RAGS_PIECES[variant]
		for slot: String in slots:
			var piece := instance.find_child(str(slots[slot]), true, false) as MeshInstance3D
			if piece == null:
				continue
			piece.skeleton = piece.get_path_to(skeleton)
			piece.visible = false
			_starter_rag_meshes[variant][slot] = piece


## Every mesh the ranger's own body is made of, outfit and face included: a
## body that wears a skin must take the whole man off the screen, or a human
## face looks out of a creature's hood.
const RANGER_BODY_MESHES := ["Male_Ranger_Head_Hood", "Male_Ranger_Body",
	"Male_Ranger_Body_Belt_1", "Male_Ranger_Body_Belt_2", "Male_Ranger_Acc_Pauldron",
	"Male_Ranger_Arms", "Male_Ranger_Arms_Bracer", "Male_Ranger_Legs",
	"Ranger_Base_Calf", "Male_Ranger_Feet_Boots", "Ranger_Head_SuperHero_Male",
	"Ranger_Head_Eyebrows", "Ranger_Head_Eyes"]


func _hide_ranger_body() -> void:
	if _model == null:
		return
	for mesh_name in RANGER_BODY_MESHES:
		var shipped := _model.find_child(mesh_name, true, false)
		if shipped is MeshInstance3D:
			(shipped as MeshInstance3D).visible = false


## Wear the body skin: one GLB hung on the model, every skinned mesh repointed at
## the live skeleton - the same hand-off the armour sets use - and the ranger's
## own body taken off the screen.
func _attach_body_skin() -> void:
	var path := str(body_skin.get("path", ""))
	if path.is_empty() or not ResourceLoader.exists(path):
		push_error("Missing body skin: " + path)
		return
	var packed := load(path) as PackedScene
	if packed == null:
		push_error("Body skin is not a scene: " + path)
		return
	if is_instance_valid(_skin_root):
		_skin_root.queue_free()
	_skin_root = packed.instantiate() as Node3D
	_skin_root.name = str(body_skin.get("node", "BodySkin"))
	_model.add_child(_skin_root)
	_skin_meshes.clear()
	for node in _skin_root.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.mesh == null:
			continue
		mesh.skeleton = mesh.get_path_to(skeleton)
		_skin_meshes.append(mesh)
	_hide_ranger_body()
	_apply_armor_visibility()


## The skinned meshes the body skin draws, for whoever dresses them with the
## creature's own materials and paint. Empty for a body with no skin.
func skin_meshes() -> Array[MeshInstance3D]:
	return _skin_meshes


## The root of the worn skin, or null.
func skin_root() -> Node3D:
	return _skin_root if is_instance_valid(_skin_root) else null


## Sets whose asset could not be found, reported once per session: every body in
## the world builds a rig, and a missing file would otherwise be one error per
## body per spawn.
static var _missing_assets: Dictionary = {}


func _attach_armor_file(set_name: String, spec: Dictionary) -> void:
	var set_index := ArmorData.SET_IDS.find(set_name)
	if set_index < 0:
		return
	var path := str(spec.get("scene", ""))
	if path.is_empty() or not ResourceLoader.exists(path):
		if not _missing_assets.has(set_name):
			_missing_assets[set_name] = true
			push_error("Missing armour asset for '%s': %s" % [set_name, path])
		return
	var packed := load(path) as PackedScene
	if packed == null:
		push_error("Armour asset is not a scene: " + path)
		return
	var instance := packed.instantiate() as Node3D
	_model.add_child(instance)
	# The imported pieces hang off their own skeleton node; leave that hierarchy
	# alone (a hidden parent hides the pieces) and only repoint each skin.
	var pieces: Dictionary = spec.get("pieces", {})
	for slot: String in pieces:
		var piece_name := str(pieces[slot])
		var piece := instance.find_child(piece_name, true, false) as MeshInstance3D
		if piece == null:
			push_error("Armour piece is missing: " + piece_name)
			continue
		piece.skeleton = piece.get_path_to(skeleton)
		piece.visible = false
		if _armor_meshes.has(slot):
			_armor_meshes[slot][set_index].append(piece)


## Dress the shipped head and surfaces with this player's look.
##
## Presentation only: the ranger's head, brows and eyes are replaced by a warp of
## themselves, hair and a beard are grafted on, and the handful of skin and cloth
## surfaces a warband actually shows are re-tinted. A body that was never given a
## look returns at once, which is why the frontier, the arena fighters and every
## mob rig keep the body they shipped with.
func _attach_looks() -> void:
	if appearance.is_empty() or _model == null or skeleton == null:
		return
	# The shipped head is replaced, never drawn beside its variant: the two are the
	# same surface at different proportions and would z-fight across the whole face.
	for name in ["Ranger_Head_SuperHero_Male", "Ranger_Head_Eyebrows", "Ranger_Head_Eyes"]:
		var shipped := _model.find_child(name, true, false)
		if shipped is MeshInstance3D:
			(shipped as MeshInstance3D).visible = false
	var face_name := str(appearance.get("face_name", ""))
	if not face_name.is_empty() and LOOKS_FACES != null:
		_looks_face = _looks_instance(LOOKS_FACES, [face_name + "_Skin", face_name + "_Brows",
			face_name + "_Eyes"])
	var hair_name := str(appearance.get("hair_name", ""))
	var beard_name := str(appearance.get("beard_name", ""))
	var groom := []
	if not hair_name.is_empty():
		groom.append(hair_name)
	if not beard_name.is_empty() and beard_name != "Beard_None":
		groom.append(beard_name + "_" + face_name)
	if not groom.is_empty():
		_looks_hair = _looks_instance(LOOKS_HAIR, groom)
	_looks_tint()
	_looks_pick_eyes()
	if _looks_hair != null:
		# Hair belongs under a helmet, not through it.
		_looks_hair.visible = not _slot_covered("head")
	var flair: Dictionary = appearance.get("flair", {})
	if not flair.is_empty():
		_flair = ArmorFlair.new(skeleton, _armor_meshes, flair)


## All look vertices are authored in the ranger's armature space. Hang only the
## worn surfaces in that space with their original named binds. Don't leave an
## idle second skeleton and the whole library of invisible heads on each body.
func _looks_instance(scene: PackedScene, names: Array) -> Node3D:
	if not _looks_library.has(scene):
		var library := {}
		var source := scene.instantiate()
		for node in source.find_children("*", "MeshInstance3D", true, false):
			var part := node as MeshInstance3D
			library[str(part.name)] = [part.mesh, part.skin]
		source.free()
		_looks_library[scene] = library
	var worn := Node3D.new()
	skeleton.add_child(worn)
	for piece: String in names:
		if not _looks_library[scene].has(piece):
			push_error("Missing fitted look: %s in %s" % [piece, scene.resource_path])
			continue
		var asset: Array = _looks_library[scene][piece]
		var mesh := MeshInstance3D.new()
		mesh.name = piece
		mesh.mesh = asset[0]
		mesh.skin = asset[1]
		# These are overlays on the modular body. The open neck casts a false
		# collar on the torso; the cutouts alone cast a second chinstrap through
		# the non-casting jaw. Keep both lit and receiving scene/helmet shadows.
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		worn.add_child(mesh)
		mesh.skeleton = mesh.get_path_to(skeleton)
	return worn


## Re-tint the surfaces a look owns. Materials are duplicated per body so two
## players never share a shirt, and one tone is one `albedo_color`: the veiled
## map carries the weave, the pores and the grime, the colour carries the person.
func _looks_tint() -> void:
	var tinted_by := {}
	for node in _model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.mesh == null:
			continue
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(surface)
			if material == null:
				continue
			var key := str(material.resource_name)
			# glTF permits same-named materials; importers can append a suffix to
			# per-style masks. The selected beard uses the dye, not the brow atlas.
			if key.begins_with("Warband_Beard"):
				key = "Warband_Beard"
			if not LOOKS_SURFACES.has(key):
				continue
			var spec: Dictionary = LOOKS_SURFACES[key]
			var tone := str(appearance.get(str(spec.get("tint", "")), ""))
			if tone.is_empty():
				continue
			# Identically named beard materials can carry different cutout masks.
			var cache_key := material.get_instance_id()
			if not tinted_by.has(cache_key):
				tinted_by[cache_key] = _looks_tinted(material, spec, tone)
			mesh.set_surface_override_material(surface, tinted_by[cache_key])


## Keep the imported surface's normals, roughness, and (for beards) alpha mask.
## BaseMaterial3D's albedo is a source colour: supply the display-space dye,
## rather than gamma-decoding dark fabric a second time.
func _looks_tinted(material: Material, spec: Dictionary, tone: String) -> Material:
	var copy := material.duplicate() as BaseMaterial3D
	if copy == null:
		return material
	if spec.has("texture"):
		copy.albedo_texture = spec["texture"]
	var colour := Color.html(tone)
	if spec.has("flax"):
		# Plant dye over flax: leave the warm fibre visible even with dark dyes.
		colour = colour.lerp(Color("eddbbb"), float(spec["flax"]))
	colour.a = 1.0
	copy.albedo_color = colour
	return copy


## The eyes are one authored mesh with five authored iris tones on disk; a body
## takes its own instead of tinting a brown iris blue.
func _looks_pick_eyes() -> void:
	if _looks_face == null:
		return
	var face_name := str(appearance.get("face_name", ""))
	var eyes := _looks_face.find_child(face_name + "_Eyes", true, false) as MeshInstance3D
	if eyes == null:
		return
	var base := eyes.get_active_material(0)
	if base == null:
		return
	var index := clampi(int(appearance.get("eye", 0)), 0, LOOKS_EYES.size() - 1)
	var material := base.duplicate() as BaseMaterial3D
	if material == null:
		return
	material.albedo_texture = LOOKS_EYES[index]
	eyes.set_surface_override_material(0, material)


## Height relative to the authored rig; 1.0 for a body with no look of its own.
func body_scale() -> float:
	return _looks_height


## Resize a body-skin rig: the skin's own fit scale times the silhouette its
## variant carries. The model basis is rewritten on every pose solve, so the
## body, its kit and its head zone all follow in one call.
func set_body_height(value: float) -> void:
	_looks_height = clampf(value, 0.40, 3.00)
	if _built:
		_update_pose(0.0)


## The model's basis for a stance yaw. Every write to `_model.basis` has to go
## through here: the stance re-writes that basis several times a frame, and a
## bare `Basis(Vector3.UP, yaw)` would stand a 1.6 m ranger back up at the
## authored 1.87 m on his first archery frame.
func _model_basis(yaw: float) -> Basis:
	return Basis(Vector3.UP, yaw).scaled(Vector3.ONE * _looks_height)


func _build_consumable_props() -> void:
	var cloth := Geo.material(Color("ddd6c2"))
	var cloth_edge := Geo.material(Color("b7ad92"))
	_bandage_prop = Node3D.new()
	_bandage_prop.name = "BandageRoll"
	_bandage_prop.visible = false
	add_child(_bandage_prop)
	Geo.cylinder(_bandage_prop,0.036,0.036,0.105,Vector3.ZERO,cloth,12)
	Geo.cylinder(_bandage_prop,0.038,0.038,0.012,Vector3(0,0.049,0),cloth_edge,12)
	Geo.box(_bandage_prop,Vector3(0.085,0.003,0.19),Vector3(0,-0.018,0.09),cloth)
	Geo.sphere(_bandage_prop,0.038,Vector3(0,-0.052,0),cloth,Vector3(1.0,0.6,1.0))
	Geo.bake_parts(_bandage_prop)
	var glass := Geo.material(Color(0.42,0.68,0.64,0.75),0.2,0.25)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var liquid := Geo.material(Color("b73f45"),0.1,0.45)
	var cork := Geo.material(Color("a8814f"))
	_potion_prop = Node3D.new()
	_potion_prop.name = "HealingPotion"
	_potion_prop.visible = false
	add_child(_potion_prop)
	Geo.cylinder(_potion_prop,0.033,0.033,0.085,Vector3(0,0.042,0),liquid,12)
	Geo.cylinder(_potion_prop,0.036,0.030,0.125,Vector3(0,0.062,0),glass,12)
	Geo.cylinder(_potion_prop,0.017,0.017,0.045,Vector3(0,0.145,0),glass,10)
	Geo.cylinder(_potion_prop,0.020,0.020,0.022,Vector3(0,0.176,0),cork,10)
	Geo.sphere(_potion_prop,0.018,Vector3(0,0.09,0),liquid)
	Geo.bake_parts(_potion_prop)

func begin_consumable(kind: String) -> bool:
	if not CONSUMABLE_DATA.has(kind):
		return false
	if not hands_ready_for_action() or _roll_progress >= 0.0 or is_melee():
		return false
	_yield_spell_pose()
	_bow_link = 0.0
	consumable_kind = kind
	phase = str(CONSUMABLE_DATA[kind].phase)
	_phase_time = 0.0
	draw_amount = 0.0
	charge_frozen = false
	_blocking = false
	_update_pose(0.0)
	return true

func end_consumable() -> void:
	if phase not in ["BANDAGE","DRINK"]:
		return
	phase = "READY"
	_phase_time = 0.0
	consumable_kind = ""
	_update_pose(0.0)

func cancel_consumable() -> void:
	if phase in ["BANDAGE","DRINK"]:
		end_consumable()

func is_consuming() -> bool:
	return phase in ["BANDAGE","DRINK"]

## Borrow the pose, not the hands or the locomotion clock. The runner may
## offer it again after a guard, evade or cut, already partway through a cue.
func show_spell_pose(definition: Dictionary, direction: Vector3, elapsed: float) -> void:
	if not _built or phase != "READY" or not AbilityRules.is_spell(definition):
		return
	if _blocking or is_melee() or repeater_shouldered() or downed_pose or _ragdoll_owns_pose \
			or _roll_progress >= 0.0 or _step_progress >= 0.0 or slide_progress >= 0.0 \
			or _slide_weight > 0.0 or _hit_react > 0.0:
		return
	if elapsed >= float(definition.duration):
		return
	_set_ability_definition(definition, AbilityRules.index_of(str(definition.id)), true)
	phase = "ABILITY"
	_phase_time = maxf(elapsed, 0.0)
	if Vector2(direction.x, direction.z).length_squared() > 0.000001:
		global_basis = Basis(Vector3.UP, atan2(-direction.x, -direction.z))
	_update_pose(0.0)

func is_spell_pose() -> bool:
	return phase == "ABILITY" and _spell_pose

func hands_ready_for_action() -> bool:
	return phase == "READY" or is_spell_pose()

func _yield_spell_pose() -> void:
	if is_spell_pose():
		_reset_ability_state() # The incoming action will solve the pose itself.

func begin_ability(definition: Dictionary, direction: Vector3) -> void:
	if not _built or definition.is_empty():
		return
	_clear_repeater()
	_bow_link = 0.0
	_set_ability_definition(definition, AbilityRules.index_of(str(definition.id)))
	phase = "ABILITY"
	_phase_time = 0.0
	draw_amount = 0.0
	charge_frozen = false
	_blocking = false
	_clear_melee()
	# The replacement consumes the whole draw, including the nock stack.
	if weapon == "bow":
		_clear_nock_stack()
	consumable_kind = ""
	var planar := Vector3(direction.x,0.0,direction.z)
	# A blade skill or dash is performed standing, and the controller has already
	# stood the capsule up. Drop the leftover crouch blend so the authored clip
	# owns every bone from the first frame instead of being covered by the crouch
	# pose.
	if AbilityRules.needs_standing(definition):
		_crouch_amount = 0.0
		_slide_weight = 0.0
	if AbilityRules.follows_aim(definition) or ability_bow:
		# Aim-directed skills and every shot are performed down the crosshair,
		# not down the heading carried into the keypress: turn onto the aim
		# before the first frame so the arrow leaves along it.
		var offset := _aim_point-global_position
		if Vector2(offset.x,offset.z).length_squared() > 0.0001:
			planar = Vector3(offset.x,0.0,offset.z)
	if planar.length_squared() > 0.000001:
		global_basis = Basis(Vector3.UP,atan2(-planar.x,-planar.z))
	_update_pose(0.0)

## The same catalog row drives the owning body and the packed replica.
func _set_ability_definition(definition: Dictionary, index: int, spell_pose: bool = false) -> void:
	_spell_pose = spell_pose
	_spell_tracks_aim = spell_pose and definition.effect.kind in ["projectile", "beam"]
	ability_index = index
	ability_id = str(definition.get("id", ""))
	ability_source = str(definition.animation)
	ability_clip = "performance/" + ability_id
	ability_duration = maxf(float(definition.get("duration", 1.0)), 0.01)
	ability_bow = AbilityRules.type_of(definition) == AbilityRules.TYPE_BOW
	ability_spin = float(definition.get("spin", 0.0))
	ability_travel = maxf(float(definition.get("travel_seconds", 0.0)), 0.0)
	ability_offhand_authored = bool(definition.get("offhand_authored", false))
	_ability_fitted_arms = bool(definition.get("full_body_strike", false))

func is_ability() -> bool:
	return phase == "ABILITY"

func ability_progress() -> float:
	return clampf(_phase_time/maxf(ability_duration,0.01),0.0,1.0)

## One equipment pulse per distinct paid loose, never per shaft in a fan.
## x runs from release to reset; y tells the string to come back for a later
## loose. A late packet needs only the cast clock, not previous hand poses.
func _bow_loose_phase() -> Vector2:
	var start := 0.0
	var end := ability_duration
	var another := false
	var cues: Array = AbilityRules.by_index(ability_index).cues
	for cue: Dictionary in cues:
		var beat := float(cue.at)
		if beat > _phase_time + 0.00001:
			end = beat
			another = true
			break
		start = beat
	return Vector2(clampf((_phase_time-start)/maxf(end-start,0.001),0.0,1.0), 1.0 if another else 0.0)

## A release cue fires from the owning scene before this rig's own pose step,
## so a shot would read the previous frame's hand origin. Solve the pose on
## demand after the aim moved, keeping the shaft on the live crosshair.
func refresh_bow_pose() -> void:
	if not _built:
		return
	_update_pose(0.0)

## A completed bow performance has already made its final quiver pass. An
## interruption, by contrast, must not leave a loaded stance behind.
func finish_ability() -> void:
	_reset_ability_state(true)
	_update_pose(0.0)

func cancel_ability() -> void:
	if phase != "ABILITY":
		return
	_reset_ability_state()
	_update_pose(0.0)

func _reset_ability_state(completed := false) -> void:
	if completed and ability_bow and weapon == "bow" and not is_crossbow():
		_bow_link = BOW_PAUSE + BOW_LOWER
	_spell_pose = false
	_spell_tracks_aim = false
	phase = "READY"
	_phase_time = 0.0
	ability_id = ""
	ability_clip = ""
	ability_source = ""
	ability_duration = 1.0
	ability_bow = false
	ability_index = -1
	ability_spin = 0.0
	ability_travel = 0.0
	ability_offhand_authored = false
	_ability_fitted_arms = false

func _update_consumable_props() -> void:
	var consuming := is_consuming()
	if _bandage_prop == null:
		if not consuming: return
		_build_consumable_props() # Sparse rigs build the medicine only on first use.
	_bandage_prop.visible = consuming and consumable_kind == "bandage"
	_potion_prop.visible = consuming and consumable_kind == "potion"
	if not consuming:
		return
	var socket := _bone_world(_arms[1][2]) * _sword_grip
	var prop := _bandage_prop if consumable_kind == "bandage" else _potion_prop
	prop.global_transform = Transform3D(socket.basis * Basis(Vector3.RIGHT,PI*0.5),socket.origin)

func _build_weapon_visuals() -> void:
	for index in STAFF_DATA.size():
		_ensure_staff(index)
	for kind in ["tome", "skull", "skull_life", "skull_death"]:
		_ensure_focus(kind)

## Sparse clones can be issued either of these families too. Keep the same
## slots and models as the hero without baking pieces the kit cannot equip.
func _ensure_staff(index: int) -> void:
	if _staffs.is_empty():
		_staffs.resize(STAFF_DATA.size())
	if _staffs[index] != null:
		return
	var staff := Staff.new()
	staff.staff_kind = index
	staff.blade_length = float(STAFF_DATA[index].length)
	staff.visible = false
	add_child(staff)
	_staffs[index] = staff

func _ensure_focus(kind: String) -> void:
	if _focus_items.has(kind):
		return
	var focus := FocusItem.new()
	focus.focus_kind = kind
	focus.visible = false
	add_child(focus)
	_focus_items[kind] = focus

func set_bow(index: int) -> void:
	cancel_consumable()
	if index != bow_index:
		_clear_repeater()
		_bow_link = 0.0
	bow_index = clampi(index,0,BOW_DATA.size()-1)
	if not _built:
		return
	_ensure_bow(bow_index)
	active_bow = _bows[bow_index]
	_sync_weapon_visibility()
	_update_pose(0.0)
	loadout_changed.emit()


func set_sword(index: int) -> void:
	# A new blade starts its own pair of clicks.
	_diagonal_chain = 0
	cancel_consumable()
	if is_melee():
		_clear_melee()
		phase = "READY"
		_phase_time = 0.0
	# Selecting a sword is the session hand-off away from a staff. The persistent
	# loadout re-activates the staff after this call.
	set_ember_edge(false)
	staff_active = false
	sword_index = clampi(index,0,SWORD_DATA.size()-1)
	if weapon == "dual" and swings_two_handed():
		# The greatsword needs both hands; fall back to the one-handed sword mode.
		weapon = "sword"
	if shield_equipped and not can_equip_shield():
		shield_equipped = false
		_blocking = false
	if not _built:
		return
	_ensure_sword(sword_index)
	active_sword = _swords[sword_index]
	_fit_held_blade_skins()
	_sync_weapon_visibility()
	_update_pose(0.0)
	loadout_changed.emit()

## Swap the held dagger's profile: the forged iron blade or the whittled shiv.
## The two are separate objects, so the mesh is rebuilt rather than retinted.
func set_dagger_index(index: int) -> void:
	dagger_index = clampi(index, 0, DAGGER_DATA.size() - 1)
	if not _built:
		return
	if not is_instance_valid(active_dagger):
		if not sparse_props:
			return
		active_dagger = _make_dagger(dagger_index)
		_sync_weapon_visibility()
	_sync_dagger_model()

func _sync_dagger_model() -> void:
	if active_dagger != null:
		active_dagger.blade_length = float(dagger_profile(dagger_index).length)
		active_dagger.set_dagger_kind(dagger_index)
	if _off_dagger != null and off_weapon_kind == "dagger":
		_off_dagger.blade_length = float(dagger_profile(off_weapon_index).length)
		_off_dagger.set_dagger_kind(off_weapon_index)


func set_dagger_length_scale(hand: String, mult: float) -> void:
	if hand == "left":
		if is_instance_valid(_off_dagger) and _off_dagger.has_method("set_length_scale"):
			_off_dagger.set_length_scale(mult)
	else:
		if is_instance_valid(active_dagger) and active_dagger.has_method("set_length_scale"):
			active_dagger.set_length_scale(mult)


## The piece builders the sparse rig uses on demand: the same construction
## `_ready` uses for the hero rig's whole arsenal.
static func create_bow(index: int) -> Bow:
	var bow := Bow.new()
	bow.bow_kind = index
	bow.bow_length = float(BOW_DATA[index].length)
	bow.style = str(BOW_DATA[index].get("style", "bow"))
	return bow


func _make_bow(index: int) -> Bow:
	var bow := create_bow(index)
	bow.name = "Bow%d" % index
	add_child(bow)
	return bow


func _make_sword(index: int) -> Node3D:
	var sword := Sword.new()
	sword.name = "Sword%d" % index
	sword.sword_kind = index
	sword.blade_length = float(SWORD_DATA[index].length)
	add_child(sword)
	return sword


func _make_dagger(index: int) -> Dagger:
	var dagger := Dagger.new()
	dagger.name = "Dagger"
	dagger.dagger_kind = index
	dagger.blade_length = float(dagger_profile(index).length)
	add_child(dagger)
	return dagger


## Reserve a slot per catalog index and build only the one asked for, so
## `_bows[i]` still means "the catalog's i-th bow" and every loop over the
## arrays skips the empty slots.
func _ensure_bow(index: int) -> void:
	if not sparse_props:
		return
	while _bows.size() < BOW_DATA.size():
		_bows.append(null)
	if _bows[index] == null:
		_bows[index] = _make_bow(index)


func _ensure_sword(index: int) -> void:
	if not sparse_props:
		return
	while _swords.size() < SWORD_DATA.size():
		_swords.append(null)
	if _swords[index] == null:
		_swords[index] = _make_sword(index)

## The cleaver and three axes share combat indices with other sculptures.
func set_blade_skins(sword_family: String) -> void:
	sword_skin = sword_family
	_fit_held_blade_skins()


func _fit_held_blade_skins() -> void:
	if not _built or _changing_kit:
		return
	if main_hand_kind == "sword" and sword_index in [0, 5, 7] and not _staff_shown():
		_set_blade_skin(active_sword, sword_skin)
	if weapon == "dual" and off_weapon_active and off_weapon_kind == "sword" and off_weapon_index in [0, 5, 7]:
		_set_blade_skin(active_off_weapon, Sword.skin_for(held_off_id))


## A stowed replica of the short blade may still wear its previous family.
## Keep the actual Model (and its instance overrides) when nothing changed.
func _set_blade_skin(node: Node3D, family: String) -> void:
	var blade := node as Sword
	if blade != null and blade.skin != family:
		blade.set_skin(family)

func set_weapon(value: String) -> bool:
	cancel_consumable()
	if value not in ["bow","sword","dagger","dual","none"]:
		return false
	if value != "dual":
		main_hand_kind = value
	if value == "dual" and shield_equipped and off_weapon_active:
		# A raised shield is stowed when a legal off-hand weapon enters dual.
		shield_equipped = false
		_blocking = false
	if value == "dual" and not _dual_ready():
		return false
	# A different piece in the hand starts its clicks from the first cut: the
	# pair's momentum belongs to the blade that was swinging.
	if value != weapon:
		set_ember_edge(false)
		_clear_repeater()
		_bow_link = 0.0
		_diagonal_chain = 0
	if value == weapon:
		# The staff shares the sword pose family, but is a distinct equipped item.
		if value == "sword" and staff_active:
			set_staff(staff_index,false)
		return true
	_clear_melee()
	if is_ability():
		_reset_ability_state()
	if phase not in ["RELEASE","RECOVER","T_RELEASE","T_RECOVER"]:
		phase = "READY"
		_phase_time = 0.0
		draw_amount = 0.0
	_melee_hand = "right"
	_blocking = false
	weapon = value
	_sync_dagger_model()
	if shield_equipped and not can_equip_shield():
		shield_equipped = false
	# A sparse rig builds only the family the mode actually carries: a watcher
	# handed a club never pays for a bow, and one being disarmed builds nothing.
	if value == "bow":
		set_bow(bow_index)
	elif not sparse_props or value in ["sword", "dual"]:
		set_sword(sword_index)
	_sync_weapon_visibility()
	return true

## A starter is studied on the catalog piece named by the dress, not guessed
## from its model. Check the live grip and profile too: a local weapon key or
## a malformed replicated loadout can leave the named piece stowed.
func starter_item_for_family(family: String) -> Dictionary:
	var item: Dictionary = StateCatalog.ITEMS.get(held_main_id, {})
	if item.is_empty() or AbilityRules.starter_family_for_item(item) != family \
			or not AbilityRules.rig_fits_family(family, self):
		return {}
	var index := int(item.get("index", -1))
	match family:
		AbilityRules.TYPE_BOW: return item if bow_index == index and not staff_active else {}
		AbilityRules.TYPE_DAGGER: return item if dagger_index == index and not staff_active else {}
		AbilityRules.TYPE_STAFF: return item if staff_index == index and weapon == "sword" else {}
		AbilityRules.TYPE_SWORD, AbilityRules.TYPE_TWO_HAND:
			return item if sword_index == index and swings_two_handed() == (family == AbilityRules.TYPE_TWO_HAND) else {}
	return {}

func apply_loadout(loadout: Dictionary) -> void:
	# Install the full dress before pose setters signal the body's limit sync.
	var prev_hands := [weapon, held_main_id, held_off_id, sword_index, dagger_index, staff_active]
	var mode := str(loadout.get("weapon",""))
	var main_id := str(loadout.get("main",""))
	var off_id := str(loadout.get("off",""))
	_changing_kit = true
	held_main_id = main_id
	held_off_id = off_id
	var choices: Variant = loadout.get("starter_choices")
	starter_choices = {}
	var gear: Variant = loadout.get("gear_stats")
	if not gear is Dictionary:
		gear_stats.clear()
	elif not is_same(gear, gear_stats):
		gear_stats.assign(gear)
	apply_trinkets(loadout.get("trinkets",{}))
	set_blade_skins(Sword.skin_for(main_id))
	var staff_value := int(loadout.get("staff",-1))
	var bow_value := int(loadout.get("bow",0))
	var sword_value := int(loadout.get("sword",0))
	var shield_on := bool(loadout.get("shield",false))
	starter_armor_mask = int(loadout.get("starter_armor_mask", 0))
	set_armor_pieces(loadout.get("armor",{}))
	set_staff(0,false)
	set_off_focus("",0,false)
	set_off_weapon("",0,false)
	set_shield(false)
	set_bow(bow_value)
	set_sword(sword_value)
	set_dagger_index(int(loadout.get("dagger",0)))
	var focus: Dictionary = loadout.get("focus",{})
	if focus.has("kind"):
		set_off_focus(str(focus.get("kind","")),int(focus.get("index",0)),true)
	var off_weapon: Dictionary = loadout.get("off_weapon",{})
	if off_weapon.has("kind"):
		set_off_weapon(str(off_weapon.get("kind","")),int(off_weapon.get("index",0)),true)
	if shield_on:
		set_shield_variant(shield_variant_for(off_id))
	match mode:
		"bow":
			set_weapon("bow")
			set_sword(0)
		"dagger":
			set_weapon("dagger")
			set_sword(0)
			if _dual_ready():
				set_weapon("dual")
		"sword":
			set_weapon("sword")
			if staff_value < 0 and _dual_ready():
				set_weapon("dual")
		"dual":
			set_weapon("sword")
			set_weapon("dual")
		_:
			set_weapon("none")
	if shield_on:
		set_shield(true)
	# Activate the staff after the mode selection: set_sword() intentionally
	# stows a staff, and a fresh loadout must be able to replace that session
	# hand-off with the paperdoll's main-hand staff.
	if staff_value >= 0:
		set_staff(staff_value,true)
	# Seats can arrive over the wire. Keep only legal picks for the finished
	# pose; a stray family or malformed value must not survive this dressing.
	var starter := -1
	if choices is Dictionary and not choices.is_empty():
		var family := AbilityRules.primary_family(self)
		var pick: Variant = choices.get(family)
		if pick is String and AbilityRules.is_valid_item_starter(starter_item_for_family(family), pick, weapon == "dual"):
			starter_choices[family] = pick
			starter = AbilityRules.index_of(pick)
	if player_hands:
		packed_hand_kit = SeatLoadout.pack_hands(main_id, off_id, starter)
	if [weapon, held_main_id, held_off_id, sword_index, dagger_index, staff_active] != prev_hands:
		_edge_valid.fill(false)
	_changing_kit = false
	_fit_held_blade_skins()
	_update_pose(0.0)
	_sync_weapon_visibility()

func set_staff(index: int, active: bool) -> void:
	if is_melee() and (active != staff_active or (active and index != staff_index)):
		end_melee()
	if not active or index != staff_index:
		set_ember_edge(false)
	staff_index = clampi(index,0,STAFF_DATA.size()-1)
	staff_active = active
	if sparse_props and _built and staff_active:
		_ensure_staff(staff_index)
	active_staff = _staffs[staff_index] if not _staffs.is_empty() else null
	if not _built:
		return
	_fit_held_blade_skins()
	_sync_weapon_visibility()
	_update_pose(0.0)
	loadout_changed.emit()


## Bind to physical sockets, not world-space guesses. The cap transforms move
## as the string bends and the shield's Visual follows the rendered guard pose.
func set_ember_edge(active: bool) -> void:
	for flame in _edge_flames:
		if is_instance_valid(flame): flame.set_active(false)
	_edge_flames.clear()
	for staff in _staffs:
		if staff != null:
			staff.set_ember_edge(active and _staff_shown() and staff == active_staff)
	if not active or _staff_shown(): return
	if weapon == "bow":
		for cap in active_bow._tip_caps:
			_light_socket(cap, Vector3.ZERO, 0.0, 0.64)
		_light_socket(active_bow.arrow_tip, Vector3.ZERO, -PI * 0.5, 0.48)
		return
	if weapon in ["sword", "dual", "dagger"]:
		_light_blade(active_dagger if main_hand_kind == "dagger" else active_sword)
		if weapon == "dual": _light_blade(active_off_weapon)
	if shield_equipped:
		_light_socket(active_shield.get_node("Visual"), Vector3(0, Shield.RADIUS * 0.76, -0.055), 0.0, 0.8, 0.44)


func _light_blade(blade: Node3D) -> void:
	var z := float(blade.get("contact_tip_z"))
	var size := clampf(0.4 - z * 0.58, 0.58, 1.0)
	_light_socket(blade, Vector3(0, 0, z), -PI * 0.5, size, maxf(0.0, -z - 0.19))


func _light_socket(socket: Node3D, at: Vector3, pitch: float, size: float, span := 0.0) -> void:
	var flame := socket.get_node_or_null("EmberEdge") as WeaponFlame
	if flame == null:
		flame = WeaponFlame.new()
		flame.name = "EmberEdge"
		flame.position = at
		flame.rotation.x = pitch
		flame.scale = Vector3.ONE * size
		flame.wick = span / size
		socket.add_child(flame)
	flame.set_active(true)
	_edge_flames.append(flame)


func set_off_weapon(kind: String, index: int, active: bool) -> void:
	off_weapon_kind = kind if kind in ["dagger","sword"] else ""
	off_weapon_index = clampi(index, 0, (SWORD_DATA.size() if kind == "sword" else DAGGER_DATA.size()) - 1)
	off_weapon_active = active and not off_weapon_kind.is_empty() \
		and not bool(_off_profile().get("two_handed", false))
	active_off_weapon = _off_weapon_mesh()
	_sync_dagger_model()
	if weapon == "dual" and not _dual_ready():
		_clear_melee()
		weapon = main_hand_kind
		_sync_primary_hand()
	if not _built:
		return
	_fit_held_blade_skins()
	_sync_weapon_visibility()
	_update_pose(0.0)
	loadout_changed.emit()

func set_off_focus(kind: String, index: int, active: bool) -> void:
	focus_kind = kind if kind in ["tome","skull","skull_life","skull_death"] else ""
	focus_index = clampi(index,0,3)
	focus_active = active and not focus_kind.is_empty()
	if sparse_props and _built and focus_active:
		_ensure_focus(focus_kind)
	active_focus = _focus_items.get(focus_kind,null) if focus_active else null
	if focus_active and weapon == "dual":
		_clear_melee()
		weapon = main_hand_kind
		_sync_primary_hand()
	if not _built:
		return
	_sync_weapon_visibility()
	_update_pose(0.0)
	loadout_changed.emit()

func set_shield_variant(index: int) -> void:
	shield_variant = clampi(index,0,SHIELD_VARIANTS-1)
	if active_shield != null and active_shield.has_method("set_variant"):
		active_shield.set_variant(shield_variant)
	if not _built:
		return
	_update_pose(0.0)

## The board's own shape, from the catalog row: buckler 0, kite 1, tower 2, and
## the wooden board the campaign's salvage tier carries last. Public because a
## presenter dressing a body from an id (`watcher_visual.gd`) names a piece, not an
## index.
func shield_variant_for(item_id: String) -> int:
	match item_id:
		"shield_buckler":
			return 0
		"shield_tower":
			return 2
		"shield_wood":
			return SHIELD_VARIANTS - 1
	return 1

func _off_weapon_mesh() -> Node3D:
	if not off_weapon_active:
		return null
	if off_weapon_kind == "sword":
		if _off_swords.size() < SWORD_DATA.size():
			_off_swords.resize(SWORD_DATA.size())
		if _off_swords[off_weapon_index] == null:
			_off_swords[off_weapon_index] = _make_sword(off_weapon_index)
		return _off_swords[off_weapon_index]
	if off_weapon_kind == "dagger":
		if _off_dagger == null:
			_off_dagger = _make_dagger(off_weapon_index)
		return _off_dagger
	return null

func _dual_ready() -> bool:
	return (main_hand_kind == "dagger" or (main_hand_kind == "sword" \
		and not bool(SWORD_DATA[sword_index].two_handed))) and not staff_active \
		and not focus_active and not shield_equipped \
		and off_weapon_active and off_weapon_kind in ["dagger", "sword"]

func _staff_shown() -> bool:
	return staff_active and weapon == "sword"

func _off_profile() -> Dictionary:
	if off_weapon_kind == "sword":
		return SWORD_DATA[off_weapon_index]
	return dagger_profile(off_weapon_index)


## The melee profile one hand swings. The off hand keeps its own dagger index,
## so a shiv in the left hand is a shiv and the iron blade in the right is not.
func profile_for_hand(hand: String) -> Dictionary:
	if hand == "left":
		return _off_profile()
	if main_hand_kind == "dagger":
		return dagger_profile(dagger_index)
	return SWORD_DATA[sword_index]

func _left_blade_node() -> Node3D:
	if active_off_weapon != null:
		return active_off_weapon
	return active_dagger

func _focus_supported() -> bool:
	# A held focus is a two-slot loadout: one-handed main, nothing blocking or
	# dual-wielded, and no action pose that owns the left arm.
	if weapon not in ["sword","dagger"] or swings_two_handed():
		return false
	if shield_equipped or staff_active or _roll_progress >= 0.0:
		return false
	return phase not in ["DRAWING","HOLDING","RELEASE","RECOVER"]

func _sync_weapon_visibility() -> void:
	if _ragdoll_owns_pose:
		return # Cancellation must not show the loose props enter_corpse_pose hid.
	# A thrown weapon leaves the hand for its release frame, then the endless
	# supply restores the same equipped weapon as the recovery begins.
	var hidden := phase == "T_RELEASE"
	var consuming := is_consuming()
	var staff_shown := _staff_shown()
	var left_shown := weapon == "dual" and off_weapon_active and off_weapon_kind in ["dagger","sword"]
	for i in _swords.size():
		if _swords[i] == null:
			continue
		_swords[i].visible = weapon in ["sword", "dual"] and main_hand_kind == "sword" and i == sword_index and not hidden and not staff_shown and not consuming
	for i in _bows.size():
		if _bows[i] == null:
			continue
		_bows[i].visible = weapon == "bow" and i == bow_index and not hidden and not consuming
	for i in _staffs.size():
		if _staffs[i] == null:
			continue
		_staffs[i].visible = staff_shown and i == staff_index and not hidden and not consuming
	if active_dagger != null:
		active_dagger.visible = main_hand_kind == "dagger" and not hidden and not consuming
	if _off_dagger != null:
		_off_dagger.visible = left_shown and off_weapon_kind == "dagger" and not consuming
	for i in _off_swords.size():
		if _off_swords[i] == null:
			continue
		_off_swords[i].visible = left_shown and off_weapon_kind == "sword" and i == off_weapon_index and not consuming
	var focus_shown := focus_active and _focus_supported() and not consuming
	for key: String in _focus_items:
		var item: Node3D = _focus_items[key]
		if item != null:
			item.visible = focus_shown and key == focus_kind
	# The quiver is a piece of kit, not a body part: a prisoner with a club on its
	# shoulder is not carrying arrows. It appears with the bow and leaves with it,
	# and a crossbow carries its kit in its own rail: there is no quiver to fetch
	# from, so nothing rides the back.
	if _quiver != null:
		_quiver.visible = weapon == "bow" and not is_crossbow() and not consuming
	if active_shield != null:
		active_shield.set_active(shield_equipped and not consuming and is_visible_in_tree())


## Hand-above weapon node used for blood coating. Only the weapon actually
## drawn in that hand is stained, so a stowed sword keeps its clean steel.
func blood_weapon_anchor(hand: String = "") -> Node3D:
	if staff_active and is_instance_valid(active_staff) and active_staff.visible:
		return active_staff
	if weapon == "dual" and hand == "left":
		return active_off_weapon if is_instance_valid(active_off_weapon) \
			and active_off_weapon.visible else null
	if main_hand_kind == "dagger":
		return active_dagger if is_instance_valid(active_dagger) \
			and active_dagger.visible else null
	if weapon in ["sword","dual"]:
		return active_sword if is_instance_valid(active_sword) \
			and active_sword.visible else null
	return null

func _build_armor_meshes() -> void:
	# The imported leather outfit is split across the same five slots as the
	# generated shells.  Arrows/head/face/hair stay outside every group.
	var source_slots := {
		"Male_Ranger_Head_Hood": "head",
		"Male_Ranger_Body": "chest",
		"Male_Ranger_Body_Belt_1": "chest",
		"Male_Ranger_Body_Belt_2": "chest",
		"Male_Ranger_Acc_Pauldron": "chest",
		"Male_Ranger_Arms": "chest",
		"Male_Ranger_Arms_Bracer": "hands",
		"Male_Ranger_Legs": "legs",
		# The calf wraps are the leather legs set's own cloth. Left outside every
		# slot they stayed on screen under a prisoner's bare legs, and every bare
		# leg had to be inflated to sit outside them - which is why the warband's
		# legs were lumpy columns instead of legs.
		"Ranger_Base_Calf": "legs",
		"Male_Ranger_Feet_Boots": "feet",
	}
	for slot in ArmorData.SLOTS:
		_armor_meshes[slot] = {}
		for set_index in ArmorData.SET_IDS.size():
			_armor_meshes[slot][set_index] = []
	for node in _model.find_children("*","MeshInstance3D",true,false):
		var mesh_name := str(node.name)
		var slot := str(source_slots.get(mesh_name,""))
		var set_index := 0 if not slot.is_empty() else -1
		if mesh_name.begins_with("Armor_"):
			var parts := mesh_name.split("_")
			if parts.size() >= 3:
				set_index = ArmorData.SET_IDS.find(parts[1].to_lower())
				slot = parts[2].to_lower()
		if set_index >= 0 and _armor_meshes.has(slot):
			_armor_meshes[slot][set_index].append(node)
	var generated: Dictionary = _profile.get("armor",{}).get("generated",{})
	for set_name: String in generated:
		var set_index := ArmorData.SET_IDS.find(set_name)
		if set_index < 0:
			continue
		for slot: String in generated[set_name]:
			if not _armor_meshes.has(slot):
				continue
			for mesh_name: String in generated[set_name][slot]:
				var node := _model.find_child(mesh_name,true,false)
				if node is MeshInstance3D and not _armor_meshes[slot][set_index].has(node):
					_armor_meshes[slot][set_index].append(node)

func _starter_rag_variant(slot: String) -> String:
	if starter_armor_mask == 0 or _starter_rag_meshes.is_empty():
		return ""
	var idx := ArmorData.SLOTS.find(slot)
	if idx < 0 or (starter_armor_mask & (1 << idx)) == 0:
		return ""
	var worn := int(armor_pieces.get(slot, ArmorData.NONE))
	var cloth_idx := ArmorData.SET_IDS.find("cloth")
	if worn < 0:
		return ""
	if worn == cloth_idx or held_main_id == "staff_makeshift":
		return "mage"
	if worn in [4, 5]:
		return "scout"
	if worn == 1:
		return "levy"
	var chest_set := int(armor_pieces.get("chest", ArmorData.NONE))
	var legs_set := int(armor_pieces.get("legs", ArmorData.NONE))
	if chest_set == 1 or legs_set == 1 or held_main_id == "sword_makeshift":
		return "levy"
	return "scout"


func _apply_armor_visibility() -> void:
	# One body layer, and it is the **naked** set: bare skin, the old shirt and
	# the shorts. The imported leather outfit is the *leather* set's own meshes
	# and is never an underlayer - a chest that wore mail, plate or cloth used to
	# put the green leather hood, torso, bracers, calf wraps and boots on screen
	# for every slot that wore nothing, so putting one piece on looked like the
	# body reverting to leather.
	#
	# So a slot draws exactly the set it wears, and the naked region underneath
	# it only while it wears nothing. Two regions bridge two slots: the arms (the
	# naked hands piece) and the feet. Those stay on while *either* neighbour is
	# bare, so a hauberk with bare hands keeps its hands, mail legs with bare feet
	# keep their feet, and no kit can leave a body without a limb.
	var bare := ArmorData.SET_IDS.find("naked")
	for variant: String in _starter_rag_meshes:
		for rag_slot: String in _starter_rag_meshes[variant]:
			var rag_node: Node3D = _starter_rag_meshes[variant][rag_slot]
			if is_instance_valid(rag_node):
				rag_node.visible = false
	if not body_skin.is_empty():
		# The skin is the body: every slot the ranger could draw goes dark, and
		# the naked layer with them, or a human face and bare forearms would
		# stand inside a creature's robe.
		for slot in ArmorData.SLOTS:
			for set_index: int in _armor_meshes.get(slot, {}):
				for node: Node3D in _armor_meshes[slot][set_index]:
					node.visible = false
		_hide_ranger_body()
		if _looks_hair != null:
			_looks_hair.visible = false
		if _looks_face != null:
			_looks_face.visible = false
		return
	var rag_by_slot := {}
	for slot in ArmorData.SLOTS:
		var v := _starter_rag_variant(slot)
		if not v.is_empty() and _starter_rag_meshes.get(v, {}).has(slot):
			rag_by_slot[slot] = v
	var skin_on := {}
	for slot in ArmorData.SLOTS:
		skin_on[slot] = (not _slot_covered(slot)) and not rag_by_slot.has(slot)
	# Ragged short sleeves & fingerless hand wraps keep bare forearms/fingers visible.
	skin_on["hands"] = bool(skin_on["hands"]) or bool(skin_on["chest"]) \
		or rag_by_slot.has("chest") or rag_by_slot.has("hands")
	skin_on["feet"] = bool(skin_on["feet"]) or bool(skin_on["legs"])
	for slot in ArmorData.SLOTS:
		var worn := int(armor_pieces.get(slot, ArmorData.NONE))
		var use_rag := rag_by_slot.has(slot)
		if use_rag:
			var rag_node: Node3D = _starter_rag_meshes[str(rag_by_slot[slot])][slot]
			if is_instance_valid(rag_node):
				rag_node.visible = true
		for set_index: int in _armor_meshes.get(slot, {}):
			for node: Node3D in _armor_meshes[slot][set_index]:
				node.visible = (not use_rag and set_index == worn) \
					or (set_index == bare and bool(skin_on[slot]))
	# A cut grown off the skull belongs under a helmet, not through one.
	# Starter rag headbands & dropped neck scarves leave hair visible.
	if _looks_hair != null:
		_looks_hair.visible = (not _slot_covered("head")) or rag_by_slot.has("head")
	# The body's livery and trophies follow the kit it now wears.
	if _flair != null:
		_flair.dress(armor_pieces)

## True when the slot wears a real armour piece (not `NONE` and not the bare
## `naked` base layer) that draws its own mesh covering the bare skin underneath.
func _slot_covered(slot: String) -> bool:
	var worn := int(armor_pieces.get(slot, ArmorData.NONE))
	if worn < 0 or worn == ArmorData.SET_IDS.find("naked"):
		return false
	return not (_armor_meshes.get(slot, {}).get(worn, []) as Array).is_empty()

func set_armor_piece(slot: String, set_index: int) -> void:
	cancel_consumable()
	if slot not in ArmorData.SLOTS:
		return
	armor_pieces[slot] = clampi(set_index,ArmorData.NONE,ArmorData.SET_IDS.size()-1)
	if _built:
		_apply_armor_visibility()
	loadout_changed.emit()

func set_armor_pieces(pieces: Dictionary) -> void:
	cancel_consumable()
	for slot in ArmorData.SLOTS:
		armor_pieces[slot] = clampi(int(pieces.get(slot,ArmorData.NONE)),ArmorData.NONE,ArmorData.SET_IDS.size()-1)
	if _built:
		_apply_armor_visibility()
	loadout_changed.emit()

func set_armor(index: int) -> void:
	cancel_consumable()
	# Convenience for tests and whole-set loadouts: every slot uses one set.
	var value := clampi(index,0,ArmorData.SET_IDS.size()-1)
	for slot in ArmorData.SLOTS:
		armor_pieces[slot] = value
	if _built:
		_apply_armor_visibility()
	loadout_changed.emit()

func set_armor_bits(bits: int) -> void:
	set_armor_pieces(ArmorData.unpack(bits & ArmorData.PIECE_MASK))

func armor_bits() -> int:
	return ArmorData.pack(armor_pieces)

func armor_piece(slot: String) -> int:
	return int(armor_pieces.get(slot,ArmorData.NONE))

## The armor-only figure for one hit: a head hit resolves the helmet alone,
## every other hit the four body pieces. Trinket guard rides on top in
## `damage_reduction`.
func armor_reduction(headshot: bool = false) -> float:
	if starter_armor_mask == 0:
		return ArmorData.head_reduction(armor_pieces) if headshot \
			else ArmorData.body_reduction(armor_pieces)
	var effective := {}
	for i in ArmorData.SLOTS.size():
		var slot: String = ArmorData.SLOTS[i]
		effective[slot] = ArmorData.NONE if (starter_armor_mask & (1 << i)) != 0 else int(armor_pieces.get(slot, ArmorData.NONE))
	return ArmorData.head_reduction(effective) if headshot \
		else ArmorData.body_reduction(effective)

## True when the held blade needs both hands. Read off the profile, never off the
## index: the makeshift tier puts one-handed pieces at 3 and a two-hander at 4.
func swings_two_handed() -> bool:
	return weapon in ["sword", "dual"] and main_hand_kind == "sword" \
		and bool(SWORD_DATA[clampi(sword_index, 0, SWORD_DATA.size() - 1)].get("two_handed", false))

func is_spear() -> bool:
	return weapon in ["sword", "dual"] and main_hand_kind == "sword" \
		and not _staff_shown() and sword_index == 6

func is_mace() -> bool:
	return weapon in ["sword", "dual"] and main_hand_kind == "sword" \
		and not _staff_shown() and sword_index in [8, 9]

func can_equip_shield() -> bool:
	# A free main hand needs no weapon to carry a shield. A bow, two-hander,
	# staff or second blade still takes the shield's wrist.
	return weapon in ["none", "dagger"] or (weapon == "sword" and not swings_two_handed())

func _ensure_shield() -> void:
	if active_shield != null:
		return
	var board := Shield.new()
	board.name = "Shield"
	board.variant = shield_variant
	board.bearer = get_parent() as Node3D
	add_child(board)
	active_shield = board

func set_shield(active: bool) -> bool:
	cancel_consumable()
	var allowed := active and can_equip_shield()
	if allowed and _built:
		_ensure_shield()
	if shield_equipped == allowed:
		return shield_equipped
	shield_equipped = allowed
	if not allowed:
		_blocking = false
	_sync_weapon_visibility()
	_update_pose(0.0)
	loadout_changed.emit()
	return shield_equipped

func is_melee() -> bool:
	return has_melee("left") or has_melee("right")

func has_melee(hand: String) -> bool:
	return (_left_melee_time >= 0.0) if hand == "left" else (_right_melee_time >= 0.0)

func melee_progress_for(hand: String) -> float:
	var time := _left_melee_time if hand == "left" else _right_melee_time
	if time < 0.0:
		return 1.0
	var duration := _left_melee_duration if hand == "left" else _right_melee_duration
	return clampf(time/maxf(duration,0.001),0.0,1.0)

func is_heavy_overhead() -> bool:
	return has_melee("right") and _right_variant == "overhead" and swings_two_handed() \
		and not _staff_shown() and sword_index != 6

## The branch shares the paid hop, but not the greatsword choreography or ink.
func is_greatsword_overhead() -> bool:
	return weapon == "sword" and sword_index == 2 and is_heavy_overhead()

## The blade becomes live at window.x. Keep a long blade's deliberate load,
## not a three-second jump. Very fast kits shorten the arc, never the window.
func chop_flight_window() -> Vector2:
	var contact := _melee_window("right").x
	return Vector2(contact - minf(0.33, contact * 0.72), contact)

func chop_clock() -> float:
	# A view-paced rig can have unsampled physics ticks banked for its next pose.
	return _right_melee_time + _stride_delta

func _right_phase() -> String:
	match _right_variant:
		"diagonal_left":
			return "MELEE_DL"
		"diagonal_right":
			return "MELEE_DR"
		"stab":
			return "MELEE_ST"
		"rising_return":
			return "MELEE_RI"
		"hewing_cut":
			return "MELEE_HW"
	return "MELEE"

func _sync_primary_hand() -> void:
	if _right_melee_time >= 0.0:
		phase = _right_phase()
		_melee_hand = "right"
		_phase_time = _right_melee_time
	elif _left_melee_time >= 0.0:
		phase = "MELEE_L"
		_melee_hand = "left"
		_phase_time = _left_melee_time
	else:
		_staff_whirlwind = false
		phase = "READY"
		_melee_hand = "right"
		_phase_time = 0.0

func swing_interval(hand: String, variant: String) -> float:
	var dagger := off_weapon_kind != "sword" if hand == "left" else main_hand_kind == "dagger"
	var size := off_weapon_index if hand == "left" else sword_index
	var base: float
	if hand != "left" and _staff_shown():
		base = float(STAFF_DATA[staff_index].seconds)
	elif dagger:
		base = float(profile_for_hand(hand).get("diagonal_seconds", 0.42))
	else:
		base = float(DIAGONAL_SECONDS[clampi(size, 0, DIAGONAL_SECONDS.size() - 1)])
	# Every melee attack style on a weapon shares one unified base attack speed.
	# Native style bonuses (e.g. dagger stabs, sword slashes, greatsword rolling cuts)
	# come strictly from weapon class implicits in `ItemPassives` (`variant_attack_rate`).
	return base/maxf(attack_rate(hand)*variant_attack_rate(hand,variant),0.01)

## The makeshift cleaver uses the same profile, but not the forged blade skin.
func is_one_hand_shortsword() -> bool:
	return weapon == "sword" and main_hand_kind == "sword" and not _staff_shown() \
		and sword_index == 0 and sword_skin.is_empty()

## One intention per grip. Dual wield keeps its independent left/right clicks;
## a shaft's middle grip keeps its own staff sweep rather than borrowing a hew.
func player_technique() -> String:
	if weapon == "dagger":
		return "rising_return"
	if weapon != "sword" or _staff_shown() or is_one_hand_shortsword():
		return ""
	return "hewing_cut" if swings_two_handed() else "rising_return"

func accepts_melee_variant(hand: String, variant: String) -> bool:
	if player_hands and hand == "right" and variant == "stab" and ((swings_two_handed() and not is_spear()) or _staff_shown()):
		return false
	if variant in MELEE_VARIANTS:
		return true
	return hand == "right" and not variant.is_empty() and variant == player_technique()

func melee_variant(hand: String) -> String:
	return _left_variant if hand == "left" else _right_variant

func is_diagonal_swing(hand: String) -> bool:
	return has_melee(hand) and melee_variant(hand) in ["diagonal_left","diagonal_right"]

## Fraction of the strike arc the blade has travelled. The load holds it at
## zero, the release is front-loaded (about three quarters of the arc inside
## its own 15% slice) and the follow-through decelerates into the overshoot.
func _swing_drive(progress: float) -> float:
	var p := (progress-SWING_LOAD_END)/(SWING_FOLLOW_END-SWING_LOAD_END)
	if p <= 0.0:
		return 0.0
	if p >= 1.0:
		return 1.0
	# A whip, not a hinge: the arc is front-loaded so the stroke clears most of
	# its travel inside the release slice, while the blended smoothstep keeps
	# the peak speed near the centre line and the acceleration ramped.
	var whip := 1.0-pow(1.0-p,2.6)
	return (whip*0.62+smoothstep(0.0,1.0,p)*0.38)*smoothstep(0.0,0.10,p)

## A joint that leads the blade by `lead` clip fractions; a negative lead trails.
func _swing_chain(progress: float, lead: float) -> float:
	return _swing_drive(progress-lead)

func melee_cut_progress(hand: String) -> float:
	var time := _left_melee_time if hand == "left" else _right_melee_time
	return clampf(time/maxf(melee_seconds(hand),0.001),0.0,1.0)

## The rig's own elapsed animation time, in seconds. Every clip, every pose and
## every recovery runs on this clock, so `Combat` measures a swing's tail on it
## instead of on the frame delta of whoever stepped the body: a frame that never
## reached the sim cannot hold the rig's clock still.
func motion_seconds() -> float:
	return _motion_time

func melee_cut_curve(hand: String) -> float:
	return _swing_chain(melee_cut_progress(hand),SWING_CHAIN_BLADE)

func melee_half_angle(hand: String) -> float:
	var dagger := off_weapon_kind != "sword" if hand == "left" else main_hand_kind == "dagger"
	var size := off_weapon_index if hand == "left" else sword_index
	return deg_to_rad(75.0 if dagger else 80.0+5.0*size)

func can_begin_melee(hand: String) -> bool:
	if is_consuming():
		return false
	if hand == "left":
		if weapon != "dual" or _left_melee_time >= 0.0:
			return false
		return hands_ready_for_action() or (phase.begins_with("MELEE") and phase != "MELEE_L")
	if weapon not in ["sword","dagger","dual"] or _right_melee_time >= 0.0:
		return false
	return hands_ready_for_action() or phase == "MELEE_L"

func begin_melee(hand: String = "right", variant: String = "overhead") -> bool:
	var key := "left" if hand == "left" else "right"
	if not can_begin_melee(key) or not accepts_melee_variant(key,variant):
		return false
	_yield_spell_pose()
	# A second hand joining an overlapping dual cut keeps the stance it inherited.
	if not is_melee():
		_swing_stance_valid = false
	if key == "left":
		_left_variant = variant
		_left_melee_duration = swing_interval(key,variant)
		_left_melee_time = 0.0
	else:
		_right_variant = variant
		_right_melee_duration = swing_interval(key,variant)
		_right_melee_time = 0.0
	_mark_blade_carry(0 if key == "left" else 1)
	# The chain this swing belongs to is spent here: the clock above already read
	# it, so the next click is the other cut of the pair (or the first cut again,
	# when this one was a stab or an overhead and broke the rhythm).
	commit_swing_variant(variant)
	_sync_primary_hand()
	melee_started.emit(key)
	_update_pose(0.0)
	return true

## Where the next click cut stands in its pair. `0` is the first cut (the one
## that loads the weight), `1` the second - and only the second is sped by the
## greatsword/staff momentum passive. A stab or an overhead breaks the pair, as does
## putting a different piece in the hand.
func commit_swing_variant(variant: String) -> void:
	if variant in ["diagonal_left","diagonal_right"]:
		_diagonal_chain = 0 if _diagonal_chain == 1 else 1
	else:
		_diagonal_chain = 0


func abort_melee(hand: String) -> void:
	if hand == "left":
		_left_melee_time = -1.0
	else:
		_right_melee_time = -1.0
	_sync_primary_hand()
	_update_pose(0.0)


## Stretch the swing a hand is already in onto a clock the caller owns. A
## creature's telegraph is not a weapon's speed: a mob commits to a windup, a
## strike and a recovery that are its own profile's numbers, and the blade has
## to be at full extension on the frame its damage resolves. The elapsed share
## is preserved, so the retime itself never moves the blade.
func retime_melee(hand: String, seconds: float) -> void:
	var duration := maxf(0.08, seconds)
	if hand == "left":
		if _left_melee_time < 0.0:
			return
		_left_melee_time = clampf(_left_melee_time / maxf(_left_melee_duration, 0.0001), 0.0, 1.0) * duration
		_left_melee_duration = duration
	else:
		if _right_melee_time < 0.0:
			return
		_right_melee_time = clampf(_right_melee_time / maxf(_right_melee_duration, 0.0001), 0.0, 1.0) * duration
		_right_melee_duration = duration
	_update_pose(0.0)

func _clear_melee() -> void:
	_staff_whirlwind = false
	_left_melee_time = -1.0
	_right_melee_time = -1.0
	_swing_start_valid.fill(false)
	_swing_stance_valid = false

func melee_seconds(hand: String = "") -> float:
	var key := hand if hand in ["left","right"] else _melee_hand
	if key == "left":
		if _left_melee_time >= 0.0:
			return _left_melee_duration
		if off_weapon_kind != "sword":
			return float(_off_profile().get("diagonal_seconds", 0.42))
		return float(DIAGONAL_SECONDS[clampi(off_weapon_index, 0, DIAGONAL_SECONDS.size() - 1)])
	if _right_melee_time >= 0.0:
		return _right_melee_duration
	if main_hand_kind == "dagger":
		return float(profile_for_hand(key).get("diagonal_seconds", 0.42))
	if _staff_shown():
		return float(STAFF_DATA[staff_index].seconds)
	return float(DIAGONAL_SECONDS[clampi(sword_index, 0, DIAGONAL_SECONDS.size() - 1)])

## The authored damage of one hand's piece, before trinkets, the flat bonus and
## the variant's own rule. A staff carries its own row: it shares the greatsword's
## index and none of its weight, and a mob priced off the hand it swings has to
## read the same figure the body does.
func melee_base_damage(hand: String = "") -> float:
	var key := hand if hand in ["left","right"] else _melee_hand
	if key == "left":
		return float(_off_profile().damage)
	if main_hand_kind == "dagger":
		return float(profile_for_hand(key).damage)
	if _staff_shown():
		return float(STAFF_DATA[staff_index].damage)
	return float(SWORD_DATA[sword_index].damage)

func melee_damage(hand: String = "") -> float:
	var flat := flat_bonus("flat_melee")
	if hand != "left" and _staff_shown():
		flat *= STAFF_MELEE_WEIGHT
	return (melee_base_damage(hand) + flat) * melee_scale()

## The damage one committed swing carries: the hand's own profile scaled by the
## body's trinkets and flat welds, then by whatever this piece names for the
## variant it is swinging (a club's `overhead_damage` weld). An item skill asks
## `melee_damage` instead - a sigil is its own blow, not an overhand.
func swing_damage(hand: String = "") -> float:
	var key := hand if hand in ["left","right"] else _melee_hand
	return melee_damage(key)*variant_damage_scale(key,melee_variant(key))

func apply_trinkets(kit: Dictionary) -> void:
	trinkets = TrinketStats.kit(kit)
	trinket_stats = TrinketStats.sum(trinkets, gear_stats)

func melee_scale() -> float:
	return TrinketStats.damage_scale(trinket_stats,"melee_damage")

func ranged_scale() -> float:
	return TrinketStats.damage_scale(trinket_stats,"ranged_damage")

## Spells are their own damage channel: a staff's fireball scales with the robe
## on the body, never with the arrows the other hand might be able to loose.
func spell_scale() -> float:
	return TrinketStats.damage_scale(trinket_stats,"spell_damage")

## Flat points join the matching melee, ranged or spell base before scaling.
func flat_bonus(key: String) -> float:
	return TrinketStats.flat_damage(trinket_stats,key)

## The arena's rate layer: the run's own fire-rate and attack-speed mods, and the
## profile of the piece in the hand. Worn trinkets still compose beside it, so a
## ring of haste means in a run exactly what it means in the wood.
var run_rate_scale := 1.0
var run_off_rate_scale := 1.0
var run_spell_rate_scale := 1.0
## Draw and swing durations already include this trade via run_rate_scale.
## The release / reload tail runs on its own clip clock instead.
var run_compact_rate := 1.0
## Serial bonus attacks use this independent factor, never mutate normal haste.
var extra_attack_rate := 1.0
var avatar_rate := 1.0
## The bow's own draw channel: Quick Draw writes the scale and Magical Nock the
## no-nock flag in a run. A campaign body leaves them at the authored 1.0 / false.
var bow_draw_scale := 1.0
var bow_no_nock := false

## Rate multiplier: a 1.0 s draw becomes `1.0 / attack_rate()` seconds.
func attack_rate(hand: String = "right") -> float:
	var rate := run_off_rate_scale if hand == "left" and player_hands and weapon == "dual" else run_rate_scale
	return TrinketStats.attack_rate(trinket_stats) * maxf(rate, 0.01) * extra_attack_rate * avatar_rate

func spell_attack_rate() -> float:
	return TrinketStats.attack_rate(trinket_stats) * maxf(run_spell_rate_scale, 0.01) * extra_attack_rate * avatar_rate

## The weapon class one hand is actually swinging, or "" when that hand is
## empty or holding a bow. The class — not the catalog id — decides a passive,
## because it is the level every replica already knows from the wire.
func swing_weapon_class(hand: String) -> String:
	if hand == "left":
		if not off_weapon_active:
			return ""
		return ItemPassives.sword_class(off_weapon_index) \
			if off_weapon_kind == "sword" else off_weapon_kind
	if main_hand_kind == "dagger":
		return "dagger"
	if weapon == "sword" or weapon == "dual":
		return ItemPassives.sword_class(sword_index,staff_active)
	return ""

## The swung weapon's attack-rate multiplier for one melee variant (1.0 when it
## grants nothing). `attack_rate()` composes with it as a second rate.
##
## Three class rules ride here with it: a matched pair of one-handed swords is
## quicker than either blade (`dual_rate`), and a greatsword's second click comes
## round off the first cut's momentum (`combo_rate`, `_diagonal_chain`). They
## multiply, so a trinket's haste still stacks on top of all of it.
func variant_attack_rate(hand: String, variant: String) -> float:
	var gained := ItemPassives.variant_rate(swing_weapon_class(hand),variant)
	if weapon == "dual":
		gained *= ItemPassives.dual_rate(swing_weapon_class("right"),
			swing_weapon_class("left"))
	if variant in ["diagonal_left","diagonal_right"] and _diagonal_chain == 1:
		gained *= ItemPassives.combo_rate(swing_weapon_class(hand))
	return gained


## The pairing's passive guard: the share of what reaches a body a matched pair
## of one-handed swords turns without a raised hand. `0.0` for every other kit,
## which is what `Combat` reads.
func dual_block_chance() -> float:
	if weapon != "dual":
		return 0.0
	return ItemPassives.dual_block_chance(swing_weapon_class("right"),
		swing_weapon_class("left"))


## Weapon passives and the two-handed overhead's extra weight.
func variant_damage_scale(hand: String, variant: String) -> float:
	var scale := maxf(0.0, ItemPassives.variant_damage_scale(swing_weapon_class(hand),variant))
	if hand == "right" and variant == "overhead" and swings_two_handed() and not _staff_shown():
		scale *= 2.0
	return scale


func move_scale() -> float:
	return TrinketStats.move_scale(trinket_stats)

func damage_reduction(headshot: bool = false) -> float:
	return TrinketStats.damage_reduction(armor_reduction(headshot),trinket_stats)

## While the real ward is up its school remains readable even to a late join.
func set_ward(active: bool, id: String = "energy_shield") -> void:
	if active and not is_instance_valid(_ward):
		_ward = EnergyShield.new()
		add_child(_ward)
	if active:
		_ward.dress(id)
	if is_instance_valid(_ward):
		_ward.visible = active

func melee_reach(hand: String = "") -> float:
	var key := hand if hand in ["left","right"] else _melee_hand
	if key == "left":
		return float(_off_profile().reach)
	if main_hand_kind == "dagger":
		return float(profile_for_hand(key).reach)
	if _staff_shown():
		return float(STAFF_REACH[clampi(staff_index, 0, STAFF_REACH.size() - 1)])
	var base := float(SWORD_DATA[sword_index].reach)
	if is_mace() and meatball_size_mult > 1.0:
		base *= clampf(meatball_size_mult, 1.0, 2.2)
	return base

func melee_radius(hand: String = "") -> float:
	var key := hand if hand in ["left","right"] else _melee_hand
	if key == "left":
		return (0.035 + 0.011 * off_weapon_index) if off_weapon_kind == "sword" else 0.022
	if main_hand_kind == "dagger":
		return 0.022
	if _staff_shown():
		return Staff.SHAFT_RADIUS*active_staff.global_basis.z.length()
	if sword_index in [8, 9]:
		var mace_base := 0.095 if sword_index == 8 else 0.115
		return mace_base + maxf(0.0, meatball_radius_bonus)
	return 0.035 + 0.011 * sword_index

func begin_draw() -> void:
	if weapon != "bow" or not hands_ready_for_action() or _roll_progress >= 0.0:
		return
	_yield_spell_pose()
	_rest_draw_from = _rest_weight
	# Combat can commit a loaded shot on this same tick, including the
	# validated aim, volley cost and ability roll.
	var loaded := is_crossbow()
	if loaded:
		_repeater_lift = 1.0
	draw_amount = 1.0 if loaded else 0.0
	charge_frozen = false
	_clear_nock_stack()
	phase = "HOLDING" if loaded else "DRAWING"
	_phase_time = 0.0
	_update_pose(0.0)

func can_prepare_throw() -> bool:
	# Quick Throw can refresh before the previous follow-through finishes.
	return weapon != "none" and _roll_progress < 0.0 \
		and (hands_ready_for_action() or phase in ["T_RELEASE", "T_RECOVER"])

func begin_throw() -> bool:
	if not can_prepare_throw():
		return false
	_yield_spell_pose()
	_clear_repeater()
	_bow_link = 0.0
	draw_amount = 0.0
	charge_frozen = false
	phase = "T_DRAW"
	_phase_time = 0.0
	_update_pose(0.0)
	return true

func charge_seconds() -> float:
	var base := float(SWORD_DATA[sword_index].seconds)
	var rate := attack_rate()
	if weapon == "bow":
		var profile: Dictionary = BOW_DATA[bow_index]
		base = float(profile.get("throw_seconds", profile.draw_seconds) if phase.begins_with("T_") else profile.draw_seconds)
		rate *= maxf(bow_draw_scale, 0.01) * float(profile.get("attack_rate", 1.0))
	elif _staff_shown():
		base = float(STAFF_DATA[staff_index].seconds)
	elif main_hand_kind == "dagger":
		base = float(profile_for_hand("right").seconds)
	return base/maxf(rate,0.01)

## This bow's retrieval-and-re-nock clock, in seconds: the release's own
## follow-through plus the delay before the next draw is allowed. A row that
## names no `recover_seconds` plays the authored `RECOVER_SECONDS`; the scout
## bow names half of it, which is what makes it the rapid-fire piece while its
## draw stays the 1.0 s every scout bow draws. A Magical Nock bow has no
## retrieval and no re-nock to wait for: it only settles out of its release.
## A crossbow's own recovery is the windlass it winds or the drum it feeds.
func recover_seconds() -> float:
	var profile: Dictionary = BOW_DATA[clampi(bow_index,0,BOW_DATA.size()-1)]
	var seconds := MAGICAL_SETTLE_SECONDS if bow_no_nock and not is_crossbow() else maxf(0.0, float(profile.get("recover_seconds", RECOVER_SECONDS)))
	return seconds / float(profile.get("attack_rate", 1.0))


## The thump of this piece's trigger: the clock its loose plays on. A drawn bow
## spends it watching the string and the hand come off; a crossbow spends it on
## the kick, so its trigger is shorter than a bow's follow-through.
func release_seconds() -> float:
	var profile: Dictionary = BOW_DATA[clampi(bow_index,0,BOW_DATA.size()-1)]
	return maxf(0.02, float(profile.get("release_seconds", RELEASE_SECONDS))) / float(profile.get("attack_rate", 1.0))


static func crossbow_profile(index: int) -> bool:
	return BOW_DATA[clampi(index,0,BOW_DATA.size()-1)].get("style","bow") == "crossbow"

func is_crossbow() -> bool:
	return crossbow_profile(bow_index)

## Both crossbows repeat on a held trigger. Ordinary bows still charge.
func is_automatic() -> bool:
	return weapon == "bow" and is_crossbow()

## Crossbow haste belongs to the reload, not to a nonexistent draw. The
## attack rate already includes compact and bonus speed, each exactly once.
func bow_cycle_rate() -> float:
	return attack_rate() if is_automatic() else run_compact_rate * extra_attack_rate * avatar_rate

func set_repeater_held(held: bool) -> void:
	_repeater_held = held and is_automatic() and not is_ability()

func _clear_repeater() -> void:
	_repeater_held = false
	_repeater_lift = -1.0

## Includes the momentarily READY feed and the single ease back to recent ready.
func repeater_shouldered() -> bool:
	return _repeater_lift >= 0.0 and is_automatic() and not downed_pose and not _blocking \
		and _roll_progress < 0.0 and phase in ["READY", "DRAWING", "HOLDING", "RELEASE", "RECOVER"]

func _advance_repeater(delta: float) -> void:
	if not repeater_shouldered():
		_clear_repeater()
		return
	var held := _repeater_held or extra_attack_rate > 1.0 or phase in ["HOLDING", "RELEASE"]
	_repeater_lift = move_toward(_repeater_lift, 1.0 if held else 0.0, delta * extra_attack_rate / CROSSBOW_LOWER_SECONDS)
	# Stay in the burst branch at zero if the last paid recovery is still playing.
	if not held and _repeater_lift <= 0.0 and phase == "READY":
		_clear_repeater()


## The turn the stance takes off the aim: a bow is shot side-on with the shoulder
## to the target, a shouldered crossbow is barely bladed behind the stock. Every
## bone that reads the archery weight reads this with it, so the feet, the pelvis
## and the head agree on which piece is in the hands.
func _archery_stance_yaw() -> float:
	return CROSSBOW_STANCE_YAW if is_crossbow() else STANCE_YAW


## One authored beat of the recovery, mapped onto this bow's own nock clock: a
## bow that re-nocks in half the time plays the same retrieval at twice the
## speed, so the hand still goes to the shoulder, the quiver and the nock.
func recover_beat(seconds: float) -> float:
	return seconds*recover_seconds()/RECOVER_SECONDS


## What a landed shaft from this bow pays its shooter back, in health. Zero for
## every bow that names nothing.
func bow_heal_on_hit() -> float:
	return maxf(0.0, float(BOW_DATA[clampi(bow_index,0,BOW_DATA.size()-1)] \
		.get("heal_on_hit",0.0)))

func throw_weapon_name() -> String:
	return "staff" if _staff_shown() else main_hand_kind

func throw_weapon_index() -> int:
	match throw_weapon_name():
		"bow": return bow_index
		"staff": return staff_index
		"dagger": return dagger_index
	return sword_index

func throw_speed() -> float:
	# Apply the boost at release, never again when a peer replays the velocity.
	# Bows and staves travel like a heavy two-hander, not their ammunition.
	var base := 24.0 if weapon == "bow" or _staff_shown() else float(profile_for_hand("right").throw_speed)
	return base * 2.0

func main_hand_prop() -> Node3D:
	match throw_weapon_name():
		"bow": return active_bow
		"staff": return active_staff
		"dagger": return active_dagger
		"sword": return active_sword
	return null

## The flying copy inherits the exact held orientation, including a partial
## wind-up. This is visual information only; launch still uses the validated ray.
func throw_visual_basis() -> Basis:
	var held := main_hand_prop()
	return held.global_basis if is_instance_valid(held) else global_basis

func get_throw_origin() -> Vector3:
	var held := main_hand_prop()
	return held.global_position if is_instance_valid(held) else global_position

func cast_origin() -> Vector3:
	# The staff mesh runs down its local -Z from the grip; the live ember/bone
	# head sits near the far end. Spells leave from there instead of the wrist.
	if _staff_shown() and active_staff != null:
		# The staff mesh runs from local z=-0.09 down its blade length; the
		# socket already carries the middle-grip offset, so the live head is
		# only ~0.7 m in front of the hand.
		var head := -0.09-float(active_staff.blade_length)
		return active_staff.to_global(Vector3(0.0, 0.0, head))
	if weapon == "bow" and active_bow != null:
		return active_bow.get_arrow_origin()
	return get_throw_origin()

func get_recovery_progress() -> float:
	# The bow's own nock clock is the one a loose plays; a thrown blade keeps
	# the authored recovery, which is why the two are read from their own phase.
	var recover := recover_seconds() if phase in ["RELEASE","RECOVER"] else RECOVER_SECONDS
	var loose := RELEASE_SECONDS if phase in ["T_RELEASE","T_RECOVER"] else release_seconds()
	var duration := loose + recover
	if phase in ["RELEASE","T_RELEASE"]:
		return clampf(_phase_time/duration,0,1)
	if phase in ["RECOVER","T_RECOVER"]:
		return clampf((loose+_phase_time)/duration,0,1)
	return 1.0

func release_string(override_origin: Vector3 = Vector3.INF, override_direction: Vector3 = Vector3.ZERO) -> void:
	if phase not in ["DRAWING","HOLDING"]:
		return
	charge_frozen = false
	_release_charge = 1.0 if is_crossbow() else clampf(draw_amount,0,1)
	_release_draw = _release_charge
	_release_raise = _archery_weight()
	_release_grip = to_local(active_bow.global_position)
	_release_contact = to_local(string_hand.global_position)
	_release_bow_rotation = (global_basis.inverse()*active_bow.global_basis).get_rotation_quaternion()
	var visual_origin := get_arrow_origin()
	var origin := visual_origin
	var direction := (_aim_point-origin).normalized()
	if override_origin.is_finite() and override_direction.length_squared() > 0.5:
		origin = override_origin
		direction = override_direction.normalized()
	elif direction.length_squared() < 0.0001:
		direction = active_bow.get_arrow_direction()
	# The rendered arrow leaves from the bow; the physics arrow leaves along the
	# validated crosshair ray. Arrow blends one to the other over a few frames.
	last_arrow_visual_origin = visual_origin
	phase = "RELEASE"
	_phase_time = 0.0
	active_bow.set_arrow_visible(false)
	var speed := float(BOW_DATA[bow_index].speed)*lerpf(0.45,1.0,_release_charge)
	var shafts := nock_arrows()
	release_count = shafts
	release_index = 0
	last_arrow_damage_scale = 1.0 - 0.1 * nock_stack
	_clear_nock_stack()
	if shafts <= 1:
		arrow_released.emit(origin,direction,speed,_release_charge)
	else:
		# A symmetric arc about the aim ray, including when aiming straight up.
		var fan := deg_to_rad(NOCK_FAN_DEGREES)
		var right_axis := direction.cross(Vector3.UP)
		if right_axis.length_squared() < 0.0001:
			right_axis = global_basis.x
		var fan_axis := right_axis.cross(direction).normalized()
		for index in shafts:
			release_index = index
			var offset := float(index) - float(shafts - 1) * 0.5
			arrow_released.emit(origin,direction.rotated(fan_axis,offset * fan),speed,_release_charge)
	_update_pose(0.0)

func release_throw() -> void:
	if phase not in ["T_DRAW","T_HOLD"] or weapon == "none":
		return
	charge_frozen = false
	_release_charge = 1.0
	_release_draw = draw_amount # Preserve the visible pose, not a speed penalty.
	var origin := get_throw_origin()
	var direction := (_aim_point-origin).normalized()
	if direction.length_squared() < 0.0001:
		direction = -global_basis.z
	phase = "T_RELEASE"
	_phase_time = 0.0
	weapon_thrown.emit(origin, direction, throw_speed(), _release_charge, throw_weapon_name(), throw_weapon_index())
	_update_pose(0.0)

func cancel_draw() -> void:
	_bow_link = 0.0
	charge_frozen = false
	cancel_consumable()
	_clear_nock_stack()
	# A draw is a draw. A cut already swinging is not this function's to end:
	# the feet take the string away on a leap or a roll, and they have no
	# business taking the blade with it. The one caller that aborts everything
	# ends the swing itself (`end_melee`).
	if phase not in ["DRAWING", "HOLDING", "T_DRAW", "T_HOLD"]:
		return
	phase = "READY"
	draw_amount = 0.0
	_phase_time = 0.0
	_update_pose(0.0)


## End the recovery tail of a released throw or a loosed arrow so the hands are
## free this frame. The piece has already left the hand; only the animation was
## still playing. Melee and skills end through `end_melee`/`cancel_ability`,
## which own their own state - this only closes what those leave behind.
func finish_recovery() -> void:
	if phase not in ["RELEASE","RECOVER","T_RELEASE","T_RECOVER"]:
		return
	phase = "READY"
	_phase_time = 0.0
	draw_amount = 0.0
	_update_pose(0.0)


## End a swing outright, hands and phase together. This is the "stop everything"
## half that `cancel_draw` used to do for melee: `Combat.abort_melee_to_neutral`
## and a body being reset are its callers, never a jump, a roll or a hand swap.
func end_melee() -> void:
	_clear_melee()
	if phase.begins_with("MELEE"):
		phase = "READY"
		_phase_time = 0.0
		draw_amount = 0.0
		_update_pose(0.0)


## How many shafts are on the string: the nocked one plus the pinched extras.
func nock_arrows() -> int:
	return 1 + nock_stack


## The wheel while a draw is open: forward pulls one more shaft out of the quiver
## and pinches it between the fingers (`delta` +1), back puts one away. Only a
## bow with the string back has anything to stack, and the fan is capped at
## `MAX_NOCK_STACK` extras + 1. Answers the shafts now on the string.
func stack_nock(delta: int) -> int:
	if weapon != "bow" or phase not in ["DRAWING","HOLDING"]:
		return nock_arrows()
	nock_stack = clampi(nock_stack + delta,0,MAX_NOCK_STACK)
	_apply_nock_stack()
	return nock_arrows()


## Extra shafts share the real arrow's nock frame, not the string-hand bone's
## differently oriented axes. Each bow caches only the extras it has used.
func _apply_nock_stack() -> void:
	for prop in _nock_props:
		prop.visible = false
	if nock_stack == 0 or weapon != "bow" or is_consuming():
		return
	var rest: Node3D = active_bow.nock
	if not _nock_props.is_empty() and _nock_props[0].get_parent() != rest:
		_nock_props.clear()
	for index in nock_stack:
		if index >= _nock_props.size():
			var prop_name := "StackedArrow%d" % index
			var extra := rest.get_node_or_null(prop_name) as Node3D
			if extra == null:
				# Duplicate nodes only; the immutable arrow/bolt mesh stays shared.
				extra = active_bow.nocked_arrow.duplicate(0) as Node3D
				extra.name = prop_name
				rest.add_child(extra)
			_nock_props.append(extra)
		var prop := _nock_props[index]
		var side := 1.0 if index % 2 == 0 else -1.0
		var offset := float(index / 2 + 1)
		prop.position = Vector3(side * 0.018 * offset, 0.0, 0.0)
		prop.rotation = Vector3(0.0, side * deg_to_rad(NOCK_FAN_DEGREES) * offset, 0.0)
		prop.visible = true


func _clear_nock_stack() -> void:
	nock_stack = 0
	_apply_nock_stack()

## A revived body must attack on its first click. A draw, a swing, a release,
## a recovery, a raised guard or a consumable channel that was running when the
## ranger died would otherwise outlive the death (those release and recovery
## phases are the ones `cancel_draw()` leaves alone) and block `can_draw()` and
## `begin_melee()`.
func reset_attack_state() -> void:
	_clear_repeater()
	_bow_link = 0.0
	_rest_clock = 0.0
	_rest_draw_from = 0.0
	charge_frozen = false
	cancel_consumable()
	_clear_melee()
	draw_amount = 0.0
	_release_draw = 0.0
	_release_charge = 0.0
	_phase_time = 0.0
	if is_ability():
		_reset_ability_state()
	phase = "READY"
	_update_pose(0.0)

## Face the pose at `world_point`. A drawing or swinging rig re-solves at once,
## so an owner reading the hand this tick reads it on the new line. `solve`
## false leaves the turn to the rig's own clock: for a presenter whose rig ticks
## after it in the same frame, the solve here would be thrown away.
func aim_at(world_point: Vector3, solve: bool = true) -> void:
	_aim_point = world_point
	if solve and _built and (phase != "READY" or _bow_link > 0.0 or repeater_shouldered()):
		_update_pose(0.0)

func set_roll(progress: float, direction: Vector3) -> void:
	# An authoritative roll clock: this body is posed locally, so a snapshot may
	# not advance it a second time.
	_pose_from_snapshots = false
	# Owners hand the clock over every tick. With no roll before or after there
	# is nothing new to pose, and the rig's own step solves this tick anyway.
	var idle := progress < 0.0 and _roll_progress < 0.0
	_roll_progress = progress
	if progress >= 0.0:
		_bow_link = 0.0
		_yield_spell_pose()
		global_basis = Basis(Vector3.UP,atan2(-direction.x,-direction.z))
	if not idle:
		_update_pose(0.0)

func set_hit_react(seconds: float) -> void:
	if seconds <= 0.0:
		_hit_react = 0.0
	else:
		_hit_react = maxf(_hit_react,seconds)
		_bow_link = 0.0
		cancel_consumable()
	_update_pose(0.0)

func set_step(progress: float, direction: Vector3) -> void:
	var idle := progress < 0.0 and _step_progress < 0.0
	_step_progress = clampf(progress,0.0,1.0) if progress >= 0.0 else -1.0
	if _step_progress >= 0.0:
		_yield_spell_pose()
		var planar := Vector3(direction.x,0.0,direction.z)
		if not planar.is_zero_approx():
			_step_direction = planar.normalized()
		# The step's own momentum is still decaying on the next few ticks.
		# Keep the facing latched so the exit does not snap the root into the
		# step direction and undo the whole side-step silhouette.
		_step_facing_hold = 0.20
	# Like the roll: no step before or after is nothing new to pose.
	if not idle:
		_update_pose(0.0)

func set_slide(progress: float, direction: Vector3) -> void:
	slide_progress = clampf(progress,0.0,1.0) if progress >= 0.0 else -1.0
	if slide_progress >= 0.0:
		_yield_spell_pose()
		var planar := Vector3(direction.x,0.0,direction.z)
		if not planar.is_zero_approx():
			_slide_direction = planar.normalized()
		if phase == "READY" and _roll_progress < 0.0:
			global_basis = Basis(Vector3.UP,atan2(-_slide_direction.x,-_slide_direction.z))
	elif _crouch_amount <= 0.0:
		_slide_weight = 0.0

func set_crouch(amount: float) -> void:
	_crouch_amount = clampf(amount,0.0,1.0)

## A bare main hand can defend with its actual shield, not with a bare fist.
func can_guard() -> bool:
	return weapon in ["sword", "dagger", "dual"] or (weapon == "none" and shield_equipped)

func set_blocking(active: bool, forward: Vector3 = Vector3.ZERO) -> void:
	_blocking = active and can_guard()
	if _blocking:
		_yield_spell_pose()
		face_block(forward)
	_update_pose(0.0)

func face_block(forward: Vector3) -> void:
	if not _blocking:
		return
	var planar := Vector3(forward.x,0.0,forward.z)
	if planar.length_squared() > 0.000001:
		_block_forward = planar.normalized()
		global_basis = Basis(Vector3.UP,atan2(-planar.x,-planar.z))
	# The guard follows the eye, not just its yaw: looking up sets it over the
	# head, looking down sets it low, and the body keeps facing the way the feet
	# were already turned. `_block_pitch` is that elevation in radians.
	if forward.is_finite() and forward.length_squared() > 0.000001:
		_block_normal = forward.normalized()
		_block_pitch = clampf(asin(clampf(_block_normal.y,-1.0,1.0)),-1.30,1.30)

func is_blocking() -> bool:
	return _blocking

func in_strike_window(hand: String = "") -> bool:
	if hand in ["left","right"]:
		if hand == "right" and _staff_contact_time >= 0.0:
			return false # The clock is still running, but the staff is recoiling.
		var time := _left_melee_time if hand == "left" else _right_melee_time
		if time < 0.0:
			return false
		if hand == "left" and weapon != "dual":
			return false
		if hand == "right" and weapon not in ["sword","dagger","dual"]:
			return false
		var window := _melee_window(hand)
		return time >= window.x-0.000001 and time <= window.y+0.000001
	return (has_melee("left") and in_strike_window("left")) \
		or (has_melee("right") and in_strike_window("right"))

## Only an accepted airborne impulse restarts the authored kick. Its clock
## already travels in snapshots; there is no second jump or fake grounded tick.
func relaunch_air_pose() -> void:
	_air_time = 0.0
	_landing_weight = 0.0
	_repeat_takeoff = true

func cut_locomotion() -> void:
	locomotion_cut += 1
	_bow_link = 0.0
	_rest_clock = 0.0
	_rest_draw_from = 0.0
	_outgoing_gait = ""
	_plant_release = 0.0
	_plant_gait = false
	_terrain_offsets = Vector2.INF
	_velocity = Vector3.ZERO
	_playout_stride = false
	_shoe_anchors[0] = Vector3.INF
	_shoe_anchors[1] = Vector3.INF
	_last_gait_origin = global_position
	_gait_velocity = Vector3.ZERO
	_gait_lean = Vector3.ZERO
	_display_clip = ""
	_display_lower_clip = ""
	_display_lower_weight = 0.0
	_display_full_body = false
	_swing_stance_valid = false
	_traveling = false
	_backpedal = false
	_slide_exit_left = 0.0
	_repeat_takeoff = false
	_air_time = 0.0
	_landing_weight = 0.0

func set_playout_travel(travel: Vector3) -> void:
	set_locomotion(travel,_grounded,Vector3.ZERO)
	_playout_stride = true

func receive_locomotion(travel: Vector3, grounded: bool) -> void:
	set_locomotion(_velocity if _playout_stride else travel,grounded,Vector3.ZERO)

## `world_velocity` is the ground the body actually covered, and it drives the
## gait. It is *displacement*, not intent: a blow the guard stopped shoves the
## body a step backwards, and a rig turned onto that shove ends the block facing
## away from the attacker it just stopped. `facing` is the travel the body asked
## for, so a shove, a clash bounce or a crowd push never steers it. Left out, it
## answers the displacement - what a mob sampler whose walk *is* its travel wants.
func set_locomotion(world_velocity: Vector3, grounded: bool, facing: Vector3 = Vector3.INF) -> void:
	if _last_gait_origin.is_finite() and global_position.distance_squared_to(_last_gait_origin) > 4.0:
		cut_locomotion()
		_grounded = grounded # A new floor is not a landing at the old address.
	_last_gait_origin = global_position
	if grounded and not _grounded and _velocity.y < -1.0:
		_landing_weight = 1.0
	if not grounded and _grounded:
		# Stepping off a ledge has no upward impulse to animate.
		_air_time = JUMP_DRIVE_SECONDS if world_velocity.y < 0.0 else 0.0
	_velocity = world_velocity
	_grounded = grounded
	var heading := facing if facing.is_finite() else world_velocity
	var follows_travel := (phase == "READY" and _bow_link <= 0.0) or (is_spell_pose() and not _spell_tracks_aim)
	if not heading_locked and not _blocking and not is_consuming() and follows_travel and _roll_progress < 0.0 and slide_progress < 0.0 and _step_progress < 0.0 and _step_facing_hold <= 0.0 and Vector2(heading.x,heading.z).length_squared() > 0.01:
		# A quick step keeps the original facing; its travel is applied by the
		# hips and shoulders below instead of snapping the whole body sideways.
		global_basis = Basis(Vector3.UP,atan2(-heading.x,-heading.z))

func set_ground_sampler(sampler: Callable) -> void:
	_ground_sampler = sampler

## Wire order of the replicated animation state. The snapshot carries the
## values positionally: eighteen key strings cost more than the fields they
## name, and one fighter datagram must stay inside the clamped payload.
const ANIMATION_KEYS := ["phase","draw","charge_frozen","time","aim",
	"release_draw","release_charge","release_raise","release_grip","release_contact",
	"release_rotation","yaw","roll","slide","motion_time","locomotion_phase",
	"air_time","landing","extra_rate"]
## Position of "roll" in ANIMATION_KEYS, read per replica without a search.
const ANIM_ROLL := 12
## A replicated flip this far from the local roll progress is a new roll, not
## one 20 Hz sample of drift (one sample of the 0.68 s flip is 0.074).
const REPLICATED_ROLL_SLACK := 0.15

func pack_animation_state(state: Dictionary) -> Array:
	var packed: Array = []
	packed.resize(ANIMATION_KEYS.size())
	for index in ANIMATION_KEYS.size():
		packed[index] = state.get(ANIMATION_KEYS[index])
	return packed

static func unpack_animation_state(packed: Array) -> Dictionary:
	var state := {}
	for index in mini(ANIMATION_KEYS.size(),packed.size()):
		state[ANIMATION_KEYS[index]] = packed[index]
	return state

## The roll clock of a wire state or a local dictionary.
static func animation_roll(state: Variant) -> float:
	if typeof(state) == TYPE_ARRAY:
		var packed: Array = state
		return float(packed[ANIM_ROLL]) if packed.size() > ANIM_ROLL else -1.0
	if typeof(state) == TYPE_DICTIONARY:
		return float((state as Dictionary).get("roll",-1.0))
	return -1.0

func get_animation_state() -> Dictionary:
	# Roll facing already travels in yaw; compact slide state also fits maximum-length names.
	# Guard rides in the presentation phase instead of another payload field:
	# gameplay still sees READY, while replicas show the sword guard pose.
	# The idle draw scalar packs left variant (2 bits) and elapsed milliseconds.
	# Zero elapsed code means inactive; right phase/time remains full precision.
	var melee_secondary := draw_amount
	if has_melee("right") and (_staff_shown() or is_heavy_overhead()):
		# These grips have no left swing to pack. A negative draw carries
		# the committed duration, including haste and proc cuts.
		melee_secondary = -_right_melee_duration
	elif is_melee():
		var variant_code := MELEE_VARIANTS.find(_left_variant)
		var elapsed_code := int(round(_left_melee_time*1000.0))+1 if _left_melee_time >= 0.0 else 0
		melee_secondary = float((elapsed_code << 2) | variant_code)
	elif is_ability():
		# Catalog entry and whether this gesture lends the hands back.
		melee_secondary = float((ability_index << 1) | int(_spell_pose))
	elif _blocking:
		# Yaw already carries facing. Only GUARD borrows this scalar; an old
		# neutral guard sent zero, i.e. a level board.
		melee_secondary = _block_normal.y
	var presentation := "GUARD" if _blocking else phase
	var presentation_time := _phase_time
	if _hit_react > 0.0001 and phase == "READY" and not _blocking:
		# STAGGER rides in the existing phase string; time carries the remaining
		# reaction, so the flinch costs no extra snapshot key. An attack that is
		# already active owns the pose instead.
		presentation = "STAGGER"
		presentation_time = _hit_react
	elif _step_progress >= 0.0 and phase == "READY" and not _blocking:
		# The quick step also rides in the phase string. Time carries its
		# progress, so replicas get the shoulder turn with no extra payload key.
		presentation = "STEP"
		presentation_time = _step_progress
	elif presentation == "READY":
		if strafing:
			presentation = "STRAFE"
		# Exact binary fractions keep a single-precision time on the wire.
		presentation_time = roundf(_rest_clock * 1024.0) / 1024.0
	# Both repeater hands are solved from live stock sockets. Its otherwise
	# unused captured string contact carries the exact first/late/settling lift,
	# including whether to advance or retreat between packets. No new wire key.
	var contact := _release_contact
	if repeater_shouldered():
		contact = Vector3(REPEATER_CONTACT_TAG - _repeater_lift, float(_repeater_held), 0.0)
	# A paired melee pose cannot be releasing a bow. Its idle release scalars
	# carry each committed clock, including run haste and per-hand retiming.
	var paired := player_hands and weapon == "dual" and is_melee()
	# While drawing, the previous release's charge is idle; carry the nock count
	# there, just as paired melee uses the same release scalars for its clocks.
	var release_charge := float(nock_stack) if weapon == "bow" and phase in ["DRAWING", "HOLDING"] else _release_charge
	# A staff cannot be releasing a bow. Mark the earned follow-through in
	# that unused slot; late snapshots use the same committed attack clock.
	var release_draw := _right_melee_duration if paired else _release_draw
	if _staff_whirlwind and has_melee("right"):
		release_draw = -1.0
	# No launch is in progress at brace. Its unused raise slot carries the
	# remaining handoff even if the next packet skips READY entirely.
	var raise := _bow_link if weapon == "bow" and not is_crossbow() and phase in ["READY","DRAWING"] else _release_raise
	return {"phase":presentation,"draw":melee_secondary,"charge_frozen":charge_frozen,"time":presentation_time,"aim":_aim_point,
		"release_draw":release_draw,
		"release_charge":_left_melee_duration if paired else release_charge,"release_raise":raise,
		"release_grip":_release_grip,"release_contact":contact,"release_rotation":_release_bow_rotation,
		"yaw":global_rotation.y,"roll":_roll_progress,
		"slide":Vector4(slide_progress,_slide_direction.x,_slide_direction.z,_slide_weight),
		"motion_time":_motion_time,"locomotion_phase":_locomotion_phase,"air_time":_air_time,"landing":_landing_weight,
		"extra_rate":extra_attack_rate}

func apply_animation_state(state: Variant) -> void:
	# The wire carries the packed values; local callers and tests hand in the
	# dictionary get_animation_state() builds.
	if typeof(state) == TYPE_ARRAY:
		state = unpack_animation_state(state)
	extra_attack_rate = float(state.get("extra_rate", 1.0))
	var replicated_phase := str(state.phase)
	strafing = replicated_phase == "STRAFE"
	if strafing:
		replicated_phase = "READY"
	if replicated_phase == "DRAWING" and phase == "READY":
		_rest_draw_from = _rest_weight
	if is_ability() and replicated_phase != "ABILITY":
		_reset_ability_state()
	var guard_phase := replicated_phase == "GUARD"
	var step_phase := replicated_phase == "STEP"
	var consume_phase := replicated_phase in ["BANDAGE","DRINK"]
	_blocking = guard_phase and can_guard()
	var stack := clampi(int(state.release_charge),0,MAX_NOCK_STACK) if weapon == "bow" and replicated_phase in ["DRAWING", "HOLDING"] else 0
	if nock_stack != stack:
		nock_stack = stack
		_apply_nock_stack()
	if replicated_phase.begins_with("MELEE"):
		var paired := player_hands and weapon == "dual"
		var committed_duration := -float(state.draw) if _staff_shown() or swings_two_handed() else 0.0
		var packed := 0 if committed_duration > 0.0 else int(state.draw)
		var incoming_left: String = MELEE_VARIANTS[packed & 3]
		if incoming_left != _left_variant and (packed >> 2) > 0:
			_mark_blade_carry(0)
			_swing_stance_valid = false
		_left_variant = incoming_left
		_left_melee_duration = float(state.release_charge) if paired else swing_interval("left",_left_variant)
		var elapsed_code := packed >> 2
		if elapsed_code > 0 and (_left_melee_time < 0.0 or float(elapsed_code-1)/1000.0 < _left_melee_time-0.02):
			_mark_blade_carry(0)
			_swing_stance_valid = false
		if replicated_phase == "MELEE_L":
			_left_melee_time = float(state.time)
			_right_melee_time = -1.0
		else:
			var incoming_variant := "overhead"
			if replicated_phase == "MELEE_DL":
				incoming_variant = "diagonal_left"
			elif replicated_phase == "MELEE_DR":
				incoming_variant = "diagonal_right"
			elif replicated_phase == "MELEE_ST":
				incoming_variant = "stab"
			elif replicated_phase == "MELEE_RI":
				incoming_variant = "rising_return"
			elif replicated_phase == "MELEE_HW":
				incoming_variant = "hewing_cut"
			if _right_melee_time < 0.0 or incoming_variant != _right_variant or float(state.time) < _right_melee_time-0.02:
				_mark_blade_carry(1)
				_swing_stance_valid = false
			_right_variant = incoming_variant
			if paired:
				_right_melee_duration = float(state.release_draw)
			else:
				_right_melee_duration = committed_duration if committed_duration > 0.0 else swing_interval("right",_right_variant)
			_right_melee_time = float(state.time)
			_left_melee_time = float(elapsed_code-1)/1000.0 if elapsed_code > 0 else -1.0
		_sync_primary_hand()
		draw_amount = 0.0
		_hit_react = 0.0
	elif replicated_phase == "ABILITY":
		var packed := int(round(float(state.draw)))
		var incoming_index := packed >> 1
		var definition := AbilityRules.by_index(incoming_index)
		_set_ability_definition(definition, incoming_index, (packed & 1) == 1)
		phase = "ABILITY"
		_phase_time = float(state.time)
		draw_amount = 0.0
		consumable_kind = ""
		_hit_react = 0.0
		_clear_melee()
	elif replicated_phase == "STAGGER":
		_left_melee_time = -1.0
		_right_melee_time = -1.0
		phase = "READY"
		_melee_hand = "right"
		_phase_time = 0.0
		draw_amount = 0.0
		_hit_react = maxf(float(state.time),0.0)
	else:
		_left_melee_time = -1.0
		_right_melee_time = -1.0
		_swing_stance_valid = false
		phase = "READY" if guard_phase or step_phase else replicated_phase
		_melee_hand = "right"
		_phase_time = 0.0 if guard_phase or step_phase else float(state.time)
		draw_amount = 0.0 if guard_phase else float(state.draw)
		_hit_react = 0.0
		consumable_kind = ("bandage" if replicated_phase == "BANDAGE" else "potion") if consume_phase else ""
	charge_frozen = bool(state.charge_frozen)
	_aim_point = state.aim
	_staff_whirlwind = _staff_shown() and has_melee("right") and float(state.release_draw) < 0.0
	_release_draw = 0.0 if _staff_whirlwind else float(state.release_draw)
	_release_charge = float(state.release_charge)
	_release_raise = float(state.release_raise)
	_bow_link = _release_raise if weapon == "bow" and not is_crossbow() and replicated_phase in ["READY","DRAWING"] else 0.0
	_release_grip = state.release_grip
	_release_contact = state.release_contact
	if is_automatic() and _release_contact.x <= REPEATER_CONTACT_TAG:
		_repeater_lift = clampf(REPEATER_CONTACT_TAG - _release_contact.x, 0.0, 1.0)
		_repeater_held = _release_contact.y > 0.5
		_release_contact = Vector3.ZERO
	else:
		_clear_repeater()
	_release_bow_rotation = state.release_rotation
	global_basis = Basis(Vector3.UP,float(state.yaw))
	if _blocking:
		_block_forward = -global_basis.z
		var lift := clampf(float(state.get("draw",0.0)),-1.0,1.0)
		_block_normal = _block_forward*sqrt(maxf(0.0,1.0-lift*lift))+Vector3.UP*lift
		_block_pitch = clampf(asin(lift),-1.30,1.30)
	if step_phase:
		_step_progress = clampf(float(state.time),0.0,1.0)
		# Replicas have no separate step payload; the snapshot velocity is the
		# same world travel the owner collided into.
		var travel := Vector3(_velocity.x,0.0,_velocity.z)
		_step_direction = travel.normalized() if travel.length_squared() > 0.0625 else global_basis.x
	else:
		_step_progress = -1.0
	# This pose arrived on the wire. The flip is the one clock that has to keep
	# turning between samples: the roll pose is a single continuous turn, so
	# holding the last 20 Hz value froze the body for two frames in three. The
	# loops (motion, stride, air, landing) already advance in _advance_motion(),
	# and the wire stays their authority.
	_pose_from_snapshots = true
	var replicated_roll := float(state.roll)
	_roll_progress = replicated_roll if replicated_roll < 0.0 \
		or replicated_roll < _roll_progress-REPLICATED_ROLL_SLACK \
		else maxf(_roll_progress, replicated_roll)
	var slide: Vector4 = state.slide
	slide_progress = slide.x
	_slide_direction = Vector3(slide.y,0.0,slide.z)
	_slide_weight = slide.w
	if not local_locomotion:
		_motion_time = float(state.motion_time)
		if not _playout_stride:
			_locomotion_phase = float(state.locomotion_phase)
		var air := float(state.air_time)
		if not _grounded and air < _air_time-0.08 and air < 0.15:
			_repeat_takeoff = true
		_air_time = air
		_landing_weight = float(state.landing)
	if replicated_phase == "READY" and (not local_locomotion or Vector2(_velocity.x, _velocity.z).length_squared() <= REST_SPEED_SQ):
		_check_rest_equipment()
		_set_quiet_time(clampf(float(state.time), -1.0, REST_DELAY + REST_SETTLE))
	# The owning actor supplies the crouch amount before this solve.
	_update_pose(0.0)

func get_arrow_origin() -> Vector3:
	return active_bow.get_arrow_origin()

func get_stance_forward() -> Vector3:
	var pose := _bone_world(_bones.spine_03)
	return (pose.basis * skeleton.get_bone_global_rest(_bones.spine_03).basis.inverse()).z.normalized()

## Range budget from the frontier: a clone past the shadow distance stops
## casting into the four directional splits. Only the clone's own rig is
## affected; the player's rig never receives this call.
func set_shadow_casting(casting: bool) -> void:
	# Same setting, nothing to write: a band that flickers at its boundary (a
	# fight at thirty metres) otherwise walks the whole rig and flips every mesh's
	# shadow variant on every frame either side of it.
	if casting == _casts_shadow:
		return
	Perf.begin("rig.shadow")
	_casts_shadow = casting
	var setting := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if casting \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for node in find_children("*", "GeometryInstance3D", true, false):
		if node is MeshInstance3D or node is MultiMeshInstance3D:
			(node as GeometryInstance3D).cast_shadow = setting
	Perf.end()


func head_hitbox_center() -> Vector3:
	if not _built:
		return global_position + Vector3(0, Hitbox.HUMAN_HEAD_OFFSET + 1.6, 0)
	return _bone_world(_bones.Head) * Vector3(0, Hitbox.HUMAN_HEAD_OFFSET, 0)

func head_hit_profile() -> Vector2:
	# A tall body's head is a tall body's head: the authored zone is scaled with
	# the surface that draws it, so an arrow stops where the skull is.
	return Vector2(Hitbox.HUMAN_HEAD_RADIUS, Hitbox.HUMAN_HEAD_HALF_HEIGHT) * _looks_height

## Whether the rig's authored library carries `clip`. A presenter that promises
## its scene a clip (- a body skin driving the rig from a mob's state machine)
## is answered by the asset, not by a table.
func has_clip(clip: String) -> bool:
	return _player != null and not clip.is_empty() and _player.has_animation(clip)


## The authored clip the rig is playing now, for whoever reads the presentation.
func current_clip() -> String:
	return _player.current_animation if _player != null else ""


func get_joint_positions() -> Dictionary:
	var result: Dictionary = {}
	for side in 2:
		var prefix := "left" if side == 0 else "right"
		result[prefix+"_shoulder"] = _bone_world(_arms[side][0]).origin
		result[prefix+"_elbow"] = _bone_world(_arms[side][1]).origin
		result[prefix+"_wrist"] = _bone_world(_arms[side][2]).origin
		result[prefix+"_hip"] = _bone_world(_legs[side][0]).origin
		result[prefix+"_knee"] = _bone_world(_legs[side][1]).origin
		var foot := _bone_world(_legs[side][2])
		result[prefix+"_ankle"] = foot.origin
		result[prefix+"_foot"] = foot.origin - foot.basis*_foot_up[side]*_foot_height[side]
	result["anchor"] = _jaw_anchor()
	return result

## The weapon nodes actually drawn in the hands, for a presentation that lights
## them (the necklace's three-strike). Invisible stowed pieces are left out, so a
## one-hander with an empty off hand lights one blade and a dual pair lights two;
## a board is a defence, not a weapon, and never takes the glow.
func held_weapon_nodes() -> Array:
	var out: Array = []
	for node in [active_sword, active_dagger, active_staff, active_off_weapon]:
		if node is Node3D and is_instance_valid(node) and (node as Node3D).visible:
			out.append(node)
	return out


func get_blade_base(hand: String = "") -> Vector3:
	var key := hand if hand in ["left","right"] else _melee_hand
	if key == "left":
		return _left_blade_node().to_global(Vector3(0,0,-0.09))
	if main_hand_kind == "dagger" and is_instance_valid(active_dagger):
		return active_dagger.to_global(Vector3(0,0,-0.09))
	if _staff_shown() and is_instance_valid(active_staff):
		return active_staff.to_global(Vector3(0,0,Staff.SHAFT_START))
	if not is_instance_valid(active_sword):
		return get_joint_positions()["right_wrist"]
	return active_sword.to_global(Vector3(0,0,-0.09))

func get_blade_tip(hand: String = "") -> Vector3:
	var key := hand if hand in ["left","right"] else _melee_hand
	if key == "left":
		var held := _left_blade_node()
		var tip := (held as Sword).contact_tip_z if held is Sword else (held as Dagger).contact_tip_z
		return held.to_global(Vector3(0,0,tip))
	if main_hand_kind == "dagger" and is_instance_valid(active_dagger):
		return active_dagger.to_global(Vector3(0,0,(active_dagger as Dagger).contact_tip_z))
	if _staff_shown() and is_instance_valid(active_staff):
		return active_staff.to_global(Vector3(0,0,(active_staff as Staff).contact_tip_z))
	if not is_instance_valid(active_sword):
		return get_joint_positions()["right_wrist"]
	return active_sword.to_global(Vector3(0,0,(active_sword as Sword).contact_tip_z))

func _physics_process(delta: float) -> void:
	Perf.begin("rig.anim")
	_stride_delta += delta
	_stride_ticks += 1
	# A rig only the eye reads poses once per drawn frame instead (`_process`):
	# a slow frame that runs several physics ticks pays one solve for all of them.
	if not view_paced:
		_solve_due()
	Perf.end()

func _process(_delta: float) -> void:
	# Only a view-paced rig runs this clock, and only while its physics clock is
	# on: past the animate band, parked or a corpse, both are stopped.
	if not view_paced or not is_physics_processing():
		return
	Perf.begin("rig.anim")
	var tick := Engine.get_physics_frames()
	if _last_view_tick == tick:
		Perf.end()
		return # no new pose time to spend between two submitted images
	_last_view_tick = tick
	_view_stride = _eye_stride()
	_solve_due()
	Perf.end()

## The pose, once the ticks since the last solve reach the stride: the clocks
## advance by all of their time in one step.
func _solve_due() -> void:
	if _stride_ticks >= maxi(_pose_stride,_view_stride):
		advance_animation(_stride_delta)
		_posed_frame = Engine.get_process_frames()
		_stride_ticks = 0
		_stride_delta = 0.0


## Whether the skeleton was solved in this drawn frame: what a cue that reads a
## hand, an arrow rest or a blade tip asks before it trusts the answer. A strike
## resolves on the physics tick of a frame, whose solves ran in the frame before
## it, so one frame back is current.
func pose_is_current() -> bool:
	return Engine.get_process_frames() - _posed_frame <= 1

## Frames per solve the camera asks of a `view_paced` rig. What is off the screen
## is not posed every frame - but a body still casting a shadow is, because its
## shadow is on the screen even when it is behind the eye. Nothing goes stale for
## long: the authored cycle is a clock, so a solve that comes back samples the
## phase the body would have been at anyway.
func _eye_stride() -> int:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return 1
	var chest := global_position+Vector3.UP*(1.2*_looks_height)
	if not camera.is_position_in_frustum(chest):
		# Off the screen: the shadow is the only thing of it that can still show,
		# so it keeps a near clock while it casts and rests when it does not. The
		# look is taken every drawn frame, so the frame it comes back into view it
		# is solved from the clocks at the phase it would have been at.
		return VIEW_OFF_SHADOW if _casts_shadow else VIEW_OFF
	if camera.global_position.distance_squared_to(chest) > VIEW_NEAR*VIEW_NEAR:
		return 2
	return 1

func set_shadow_cast(enabled: bool) -> void:
	if _casts_shadow == enabled:
		return
	_casts_shadow = enabled
	var setting := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if enabled \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for node in find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi != null:
			mi.cast_shadow = setting


## Solve the pose every `ticks` physics ticks instead of every one. A change
## spreads the rigs that share a stride over its ticks, so a room of them never
## solves on the same one.
func set_pose_stride(ticks: int) -> void:
	ticks = maxi(ticks,1)
	if ticks == _pose_stride:
		return
	_pose_stride = ticks
	_stride_ticks = get_instance_id()%ticks

## Seconds in a clip, cached. A clip the library does not carry answers 0, which
## the callers already treat as "no time base" by falling back to 0.
func _clip_length(clip: String) -> float:
	var cached: Variant = _clip_seconds.get(clip)
	if cached != null:
		return float(cached)
	var length := 0.0
	if _player != null and _player.has_animation(clip):
		length = _player.get_animation(clip).length
	_clip_seconds[clip] = length
	return length


func advance_animation(delta: float) -> void:
	if not _built:
		return
	_hit_react = maxf(0.0,_hit_react-delta)
	if _repeater_lift >= 0.0:
		_advance_repeater(delta)
	if not is_melee():
		_advance_step(delta)
		return
	# Each hand owns its elapsed time. Both weapons can damage in the same
	# frame; the right sword animation is the body clip whenever it is active.
	# Chronological substeps prevent a long frame from skipping either downswing.
	# They exist for whoever reads the sweeps (a body's `Combat`): a rig nobody
	# listens to - a watcher, whose brain lands its own blows - draws the same
	# swing from one solve a tick instead of two.
	var sample := MELEE_SAMPLE_SECONDS if (melee_sweep.has_connections() and not minion_lod) else INF
	var remaining := maxf(delta,0.0)
	while remaining > 0.000001 and is_melee():
		var step := minf(remaining,sample)
		var previous_left := _left_melee_time
		var previous_right := _right_melee_time
		var left_window := _melee_window("left") if previous_left >= 0.0 else Vector2.ZERO
		var right_window := _melee_window("right") if previous_right >= 0.0 else Vector2.ZERO
		var fitted := sample != INF
		if fitted and previous_left >= 0.0:
			step = _blade_sample_step(previous_left,left_window,step)
		if fitted and previous_right >= 0.0:
			step = _blade_sample_step(previous_right,right_window,step)
		var previous_left_base := Vector3.ZERO
		var previous_left_tip := Vector3.ZERO
		var previous_right_base := Vector3.ZERO
		var previous_right_tip := Vector3.ZERO
		if previous_left >= 0.0:
			previous_left_base = get_blade_base("left")
			previous_left_tip = get_blade_tip("left")
		if previous_right >= 0.0:
			previous_right_base = get_blade_base("right")
			previous_right_tip = get_blade_tip("right")
		_advance_melee_step(step)
		# The sweep lands whatever the feet are doing: a cut thrown mid-roll is
		# still a cut, and a body in the air keeps the blade it swung.
		if previous_left >= 0.0 and _left_melee_time >= 0.0:
			if _live_blade_sample(previous_left,_left_melee_time,left_window,fitted):
				melee_sweep.emit("left",previous_left_base,previous_left_tip,
					get_blade_base("left"),get_blade_tip("left"),melee_radius("left"))
		if previous_right >= 0.0 and _right_melee_time >= 0.0 and _staff_contact_time < 0.0:
			if _live_blade_sample(previous_right,_right_melee_time,right_window,fitted):
				melee_sweep.emit("right",previous_right_base,previous_right_tip,
					get_blade_base("right"),get_blade_tip("right"),melee_radius("right"))
		if _left_melee_time >= _left_melee_duration-0.000001:
			_left_melee_time = -1.0
		if _right_melee_time >= _right_melee_duration-0.000001:
			_right_melee_time = -1.0
		_sync_primary_hand()
		remaining -= step
	if remaining > 0.000001:
		_advance_step(remaining)

## Split on the actual contact boundaries, even when a five-speed follow-up
## fits most of its strike in a single physics frame. Never sweep a chord
## from the chamber to a point beyond the window.
func _blade_sample_step(clock: float, window: Vector2, step: float) -> float:
	if clock < window.x-0.000001:
		return minf(step,window.x-clock)
	if clock < window.y-0.000001:
		return minf(step,minf(window.y-clock,(window.y-window.x)/6.0))
	return step

func _live_blade_sample(start: float, finish: float, window: Vector2, fitted: bool) -> bool:
	if fitted:
		return start >= window.x-0.000001 and finish <= window.y+0.000001
	return finish >= window.x and start <= window.y

func _advance_melee_step(delta: float) -> void:
	_advance_motion(delta)
	if _left_melee_time >= 0.0:
		_left_melee_time += delta
	if _right_melee_time >= 0.0:
		_right_melee_time += delta
	_sync_primary_hand()
	_update_pose(delta)

## Only the animation clock spends time. Aim, equipment and repeated snapshot
## solves use zero dt; a real action can reclaim its bones on that first key.
func _allows_equipped_rest() -> bool:
	return true # Fitted performers also have a mob-owned spell/strike clock.

func _hands_at_ease() -> bool:
	return phase == "READY" and not _blocking and _grounded \
		and _crouch_amount <= 0.0 and _roll_progress < 0.0 and _step_progress < 0.0 \
		and slide_progress < 0.0 and _slide_weight <= 0.0 and _hit_react <= 0.0 \
		and not downed_pose and _downed_blend <= 0.0 and not corpse_still \
		and not repeater_shouldered() and _allows_equipped_rest()

func _set_quiet_time(value: float) -> void:
	if _rest_clock <= REST_DELAY and _rest_clock >= 0.0 and value > REST_DELAY \
			and weapon in ["sword", "dagger", "dual"] and not _staff_shown():
		# A stroke can start from rest, but must recover to the alert grip.
		_cache_swing_start(0)
		_cache_swing_start(1)
		if not swings_two_handed(): _read_short_arm(_short_carry_frame)
	_rest_clock = value

func _advance_weapon_rest(delta: float) -> void:
	if not _hands_at_ease():
		_rest_clock = 0.0
		return
	var moving := Vector2(_velocity.x, _velocity.z).length_squared() > REST_SPEED_SQ
	if moving or _rest_clock < 0.0:
		var remaining := -_rest_clock if _rest_clock < 0.0 else clampf((_rest_clock - REST_DELAY) / REST_SETTLE, 0.0, 1.0)
		_rest_clock = minf(0.0, delta / REST_WAKE - remaining)
	elif _rest_clock < REST_DELAY + REST_SETTLE:
		_set_quiet_time(minf(REST_DELAY + REST_SETTLE, _rest_clock + delta))

func _check_rest_equipment() -> void:
	# A bulk dress temporarily stows every piece. Compare the completed
	# loadout so an identical network refresh doesn't wake a quiet body.
	var main := main_hand_prop()
	var off: Node3D = active_off_weapon if weapon == "dual" else (active_shield if shield_equipped else active_focus)
	if main != _rest_main or off != _rest_off or _rest_main_id != held_main_id or _rest_off_id != held_off_id:
		_rest_clock = 0.0
		_rest_draw_from = 0.0
		_rest_main = main
		_rest_off = off
		_rest_main_id = held_main_id
		_rest_off_id = held_off_id

func _advance_motion(delta: float) -> void:
	_advance_weapon_rest(delta)
	_motion_time += delta
	if downed_pose or _downed_blend > 0.0:
		_advance_downed(delta)
	if _roll_progress >= 0.0 and _pose_from_snapshots:
		# A flip is one continuous turn. Run it on the frame clock so the pose
		# moves every frame; the next snapshot only corrects the value.
		_roll_progress = minf(1.0,_roll_progress+delta/DodgeRoll.DURATION)
	var slide_target := 1.0 if slide_progress >= 0.0 else 0.0
	_slide_weight = move_toward(_slide_weight,slide_target,delta/BLEND_SECONDS) if _grounded and _roll_progress < 0.0 else 0.0
	var travel := Vector3(_velocity.x,0.0,_velocity.z)
	var speed := travel.length()
	# The lagging velocity gives the direction of acceleration, including braking
	# and the inward load on a turn. Neither the aim nor the capsule is banked.
	if speed > 0.0 or not _gait_velocity.is_zero_approx() or not _gait_lean.is_zero_approx():
		var response := 1.0-exp(-delta*12.0)
		_gait_velocity = _gait_velocity.lerp(travel,response)
		var lean := (travel*0.006+(travel-_gait_velocity)*0.038).limit_length(0.115)
		_gait_lean = _gait_lean.lerp(lean if _grounded else Vector3.ZERO,response)
	if _grounded and slide_progress < 0.0 and speed > 0.0:
		# Roll the shoes backwards instead of twisting a pelvis 180 degrees
		# underneath fixed shoulders. Hysteresis keeps a pure strafe stable.
		if body_skin.is_empty() and (strafing or _blocking or phase != "READY"):
			var along := travel.dot(-global_basis.z)/speed
			_backpedal = along < (0.18 if _backpedal else -0.18)
		else:
			_backpedal = false
		var stride := _stride_for(_locomotion_clip(speed))
		if not _outgoing_gait.is_empty():
			var clock := _lower_blend_time if _outgoing_legs else _blend_time
			stride = lerpf(_stride_for(_outgoing_gait),stride,smoothstep(0.0,BLEND_SECONDS,clock))
		stride = lerpf(stride,float(_profile.clips.crouch_forward.stride),_crouch_amount)*_looks_height
		_locomotion_phase = fposmod(_locomotion_phase+delta*speed/stride*(-1.0 if _backpedal else 1.0),1.0)
	_air_time += delta if not _grounded else 0.0
	_landing_weight = move_toward(_landing_weight,0.0,delta*4.0)

func _advance_step(delta: float) -> void:
	if phase == "READY" and _bow_link > 0.0:
		_bow_link = maxf(0.0, _bow_link-delta)
	if phase in ["RELEASE", "RECOVER"]:
		_phase_time += delta * bow_cycle_rate()
	elif phase in ["T_RELEASE", "T_RECOVER"]:
		_phase_time += delta * run_compact_rate * extra_attack_rate * avatar_rate
	elif phase == "ABILITY":
		_phase_time += delta * ability_rate
	else:
		_phase_time += delta
	_advance_motion(delta)
	match phase:
		"DRAWING":
			if not charge_frozen:
				draw_amount = minf(1.0,draw_amount+delta/maxf(charge_seconds(),0.001))
			if draw_amount >= 1.0-0.000001:
				draw_amount = 1.0
				phase = "HOLDING"
				_phase_time = 0.0
		"T_DRAW":
			if not charge_frozen:
				draw_amount = minf(1.0,draw_amount+delta/charge_seconds())
			if draw_amount >= 1.0-0.000001:
				draw_amount = 1.0
				phase = "T_HOLD"
				_phase_time = 0.0
		"RELEASE":
			var loose := release_seconds() if weapon == "bow" else RELEASE_SECONDS
			draw_amount = _release_draw*(1.0-smoothstep(0.0,loose*0.27,_phase_time))
			if _phase_time >= loose:
				draw_amount = 0.0
				phase = "RECOVER"
				_phase_time -= loose
		"T_RELEASE":
			draw_amount = _release_draw*(1.0-smoothstep(0.0,0.075,_phase_time))
			if _phase_time >= RELEASE_SECONDS:
				draw_amount = 0.0
				phase = "T_RECOVER"
				_phase_time -= RELEASE_SECONDS
		"BANDAGE","DRINK":
			var consume_length := float(CONSUMABLE_DATA.get(consumable_kind, {}).get("seconds", 0.0))
			_phase_time = minf(_phase_time, consume_length)
		"ABILITY":
			_phase_time = minf(_phase_time, ability_duration)
	if phase == "ABILITY" and _phase_time >= ability_duration-0.000001:
		_reset_ability_state(true)
	# A loose ends on the bow's own retrieval clock; a throw keeps the authored
	# recovery, which is the same phase family and a different piece in hand.
	if phase in ["RECOVER","T_RECOVER"]:
		var recover := recover_seconds() if phase == "RECOVER" else RECOVER_SECONDS
		if _phase_time >= recover-0.000001:
			if phase == "RECOVER" and weapon == "bow" and not is_crossbow() and _roll_progress < 0.0:
				_bow_link = maxf(0.0,BOW_PAUSE+BOW_LOWER-(_phase_time-recover))
			phase = "READY"
			_phase_time = 0.0
	_update_pose(delta)

const WeaponMotion = preload("res://scripts/weapon_motion.gd")

func _melee_motion_keys(hand: String) -> Array:
	if hand == "left":
		if off_weapon_kind != "sword": return WeaponMotion.DAGGERS[off_weapon_index]
		return WeaponMotion.sword(off_weapon_index, held_off_id, false)
	if _staff_shown(): return WeaponMotion.STAVES[clampi(staff_index, 0, WeaponMotion.STAVES.size() - 1)]
	if main_hand_kind == "dagger": return WeaponMotion.DAGGERS[dagger_index]
	return WeaponMotion.sword(sword_index, held_main_id, sword_skin == "makeshift")

# Phrase the intact baked pose, never the hand clock. The live interval is
# identity, as is the full flight of a jumping chop (including toe-off).
func _melee_pose_time(window: Vector2, duration: float) -> float:
	var t := _phase_time
	# A dual's off arm can be in contact anywhere on the primary clock.
	# Leave the shared track alone; phrase those arms independently below.
	if weapon == "dual": return t
	if is_heavy_overhead(): window.x = chop_flight_window().x
	if t >= window.x and t <= window.y: return t
	var rhythm: Vector4 = _melee_motion_keys(_melee_hand)[WeaponMotion.RHYTHM]
	if t < window.x:
		return window.x * WeaponMotion.phrase(t / window.x, rhythm.x)
	var back := clampf((t - window.y) / maxf(duration - window.y, 0.001), 0.0, 1.0)
	return lerpf(window.y, duration, WeaponMotion.phrase(back, rhythm.y))

# Carry both fitted arms, head and grip together around the upper spine.
# Leave the foot and hip tracks underneath, including the heavy landing.
func _pose_melee_shoulders() -> void:
	# The off-hand thrust and both diagonal solves already own their arms.
	# On a dual overhead move only the chopping arm, not the other shoulder.
	var dual := weapon == "dual"
	if dual and (_melee_hand == "left" or _right_variant != "overhead"): return
	if _display_staff_chop:
		# Bring the support shoulder forward so the hands can extend together
		# outside the right ribs instead of pulling the heel into the body.
		var p := melee_progress_for("right")
		var turn := 0.56 * smoothstep(0.12, 0.47, p) * (1.0 - smoothstep(0.63, 0.91, p))
		var spine := _bone_world(_bones.spine_02)
		spine.basis = Basis(Vector3.UP, -turn) * spine.basis
		_set_bone_world(_bones.spine_02, spine)
		var head := _bone_world(_bones.Head)
		head.basis = Basis(Vector3.UP, turn * 0.8) * head.basis
		_set_bone_world(_bones.Head, head)
		return
	var window := _melee_window()
	if is_heavy_overhead(): window.x = chop_flight_window().x
	var beat := WeaponMotion.beat(_phase_time, window, melee_seconds())
	if beat == 0.0: return
	var keys := _melee_motion_keys(_melee_hand)
	var rhythm: Vector4 = keys[WeaponMotion.RHYTHM]
	var motion := WeaponMotion.sample(keys, beat)
	var side := -1.0 if _right_variant == "diagonal_left" else 1.0
	var yaw := side * signf(beat) * deg_to_rad(rhythm.z) * WeaponMotion.envelope(absf(beat))
	var pivot: int = _arms[1][0] if dual else _bones.spine_02
	var pose := _bone_world(pivot)
	var share := 0.45 if dual else 1.0
	pose.basis = Basis(Vector3.UP, yaw * share) * Basis(global_basis.z, -side * motion.x * share) \
		* Basis(global_basis.x, (motion.y + 0.20 * motion.w) * share) * pose.basis
	_set_bone_world(pivot, pose)

func _melee_clip_for(hand: String, variant: String) -> Dictionary:
	var key := "left" if hand == "left" else "right"
	if variant in ["diagonal_left","diagonal_right"]:
		# Reuse the grounded load, drive and recovery of the authored heavy
		# overhead, not the one-hand finisher's airborne leg kick.
		return _profile.clips.overhead
	if key == "right" and variant == "overhead" and not _staff_shown():
		if weapon == "sword" and sword_index == 2: return GREAT_CHOP
		if swings_two_handed() and sword_index != 6: return HIGH_CHOP
		if not swings_two_handed() and body_skin.is_empty(): return SHOULDER_CHOP
	if variant == "overhead" and main_hand_kind == "dagger":
		return _profile.clips.overhead_one_hand
	if key == "left" or main_hand_kind == "dagger" or variant == "stab":
		return _profile.clips.stab
	return _profile.clips.overhead if swings_two_handed() or _staff_shown() else _profile.clips.overhead_one_hand

func _melee_clip() -> Dictionary:
	return _melee_clip_for(_melee_hand,melee_variant(_melee_hand))

func _melee_window(hand: String = "") -> Vector2:
	var key := hand if hand in ["left","right"] else _melee_hand
	if is_diagonal_swing(key):
		return Vector2(SWING_LOAD_END,SWING_FOLLOW_END)*melee_seconds(key)
	if key == "right" and (_right_variant == "rising_return" or _right_variant == "hewing_cut"):
		return TECHNIQUE_WINDOW*melee_seconds(key)
	if key == "left" or main_hand_kind == "dagger" or (key == "right" and _right_variant == "stab"):
		# The authored stab is sampled across the hand's actual swing, so a
		# haste trinket or a weapon passive carries its strike window with it
		# instead of leaving the drive running past the recovery.
		var clip: Dictionary = _profile.clips.stab
		var hand_seconds := _left_melee_duration if key == "left" else melee_seconds(key)
		return Vector2(float(clip.strike_start),float(clip.strike_end)) \
			* (hand_seconds/maxf(float(clip.duration),0.0001))
	var duration := melee_seconds(key)
	var cut_seconds := 0.22+0.04*mini(sword_index, 4)
	# A staff's overhead contact was 0.30 of its 3.0 seconds. Scale the
	# whole gesture, including contact, with the committed staff clock.
	if _staff_shown():
		cut_seconds = 0.10 * duration
	elif cut_seconds > duration * 0.42:
		# Even a quick/ranked blade needs a real chamber and recovery.
		cut_seconds = duration * 0.42
	var windup := (duration-cut_seconds)*0.55
	return Vector2(windup,windup+cut_seconds)

## The fitted high chop's keys are in source seconds: bent knees at .22,
## blade behind the crown at .36, edge contact at .52, low catch at .66.
## Hold the chamber through the apex rather than spending the whole flight
## lowering the blade. Keep all sampling on the paid hand/cast clock.
func _high_chop_time(t: float, toe: float, hit: float, catch_end: float, end: float) -> float:
	var apex := lerpf(toe, hit, 0.51)
	var drive := lerpf(toe, hit, 0.70)
	if t < toe: return remap(t, 0.0, toe, 0.0, 0.22)
	if t < apex: return remap(t, toe, apex, 0.22, 0.36)
	if t < drive: return remap(t, apex, drive, 0.36, 0.41)
	if t < hit: return remap(t, drive, hit, 0.41, 0.52)
	if t < catch_end: return remap(t, hit, catch_end, 0.52, 0.66)
	return lerpf(0.66, 1.0, clampf((t - catch_end) / maxf(0.001, end - catch_end), 0.0, 1.0))

func _melee_clip_time() -> float:
	var clip := _melee_clip()
	var window := _melee_window()
	var duration := melee_seconds()
	var t := _phase_time if is_diagonal_swing(_melee_hand) else _melee_pose_time(window, duration)
	if is_heavy_overhead():
		var hit := window.x + minf(0.055, (window.y - window.x) * 0.28)
		var toe := chop_flight_window().x
		var slam := _high_chop_time(t, toe, hit, window.y, duration)
		var acquired := minf(BLEND_SECONDS, window.x)
		if toe < acquired and _phase_time < hit:
			# A short windup can launch while the clavicles are still crossing
			# from carry. Keep the fitted chop's original chamber speed during
			# that handoff; racing the hilt past the approaching rear elbow
			# reverses the wrist. Catch up on the way down, not at the grip.
			var chamber := float(clip.strike_start) * minf(_phase_time / window.x, 1.0)
			return lerpf(chamber, slam, smoothstep(acquired, hit, _phase_time))
		return slam
	if t < window.x:
		return lerpf(0.0,float(clip.strike_start),clampf(t/window.x,0,1))
	if t < window.y:
		return lerpf(float(clip.strike_start),float(clip.strike_end),(t-window.x)/(window.y-window.x))
	return lerpf(float(clip.strike_end),float(clip.duration),clampf((t-window.y)/(duration-window.y),0,1))

## The throw uses the authored overhead load and weight transfer. Only the
## dedicated pieces change how the wrist takes that load: a shaft points over
## the shoulder, a short throwing blade cocks above it. Rotate about the real
## grip, not the wrist, so the launch ray still starts at the authored socket.
func _pose_throw_kit() -> void:
	var spear := weapon == "sword" and sword_index == 6
	if not spear and not (main_hand_kind == "dagger" and dagger_index == 2) and not (main_hand_kind == "sword" and sword_index == 5):
		return
	var weight := 1.0
	if phase == "T_DRAW":
		weight = smoothstep(0.0,0.85,draw_amount)
	elif phase == "T_RECOVER":
		weight = 1.0-smoothstep(0.0,RECOVER_SECONDS,_phase_time)
	if weight <= 0.0:
		return
	var hand := _bone_world(_arms[1][2])
	var socket := hand*_sword_grip
	var shoulder := _bone_world(_arms[1][0]).origin
	var elbow := _bone_world(_arms[1][1]).origin
	var forward := -global_basis.z
	var right := global_basis.x
	var aim := (_aim_point-socket.origin).normalized()
	# The raised javelin clears the temple even at the lowest eye angle. Its
	# airborne copy tips into the actual velocity; the camera ray isn't bent.
	var axis := (forward+Vector3.UP*clampf(aim.y,0.06,0.85)+right*0.08).normalized() if spear else (Vector3.UP-right*0.07-forward*0.42).normalized()
	# A thrown piece can roll in the fingers. Start from the forearm's own
	# neutral hand and spend swing, not an arbitrary half turn of wrist roll,
	# in aiming it. The flight copy completes the tilt once it is free.
	var lower := _bone_world(_arms[1][1])
	var neutral := lower.basis.orthonormalized()*skeleton.get_bone_rest(_arms[1][2]).basis.orthonormalized()
	var natural_axis := -(neutral*_sword_grip.basis).z
	var swing := _arc(natural_axis,axis)
	var arc_limit := deg_to_rad(90.0)
	var basis := Basis(Quaternion.IDENTITY.slerp(swing,minf(1.0,arc_limit/maxf(swing.get_angle(),0.001))))*neutral
	var scale_hand := hand.basis.get_scale()
	# Both poses are within a wrist's range of this neutral forearm. Blend
	# inside that hemisphere rather than taking a different half-turn when
	# a replica arrives either side of two nearly opposed wrist frames.
	var home := neutral.get_rotation_quaternion()
	var authored := hand.basis.get_rotation_quaternion()
	var loaded := basis.get_rotation_quaternion()
	if authored.dot(home)<0.0:
		authored = -authored
	if loaded.dot(home)<0.0:
		loaded = -loaded
	var turn := Basis((authored*(1.0-weight)+loaded*weight).normalized())
	var wrist := socket.origin-turn.scaled_local(scale_hand)*_sword_grip.origin
	var reach := shoulder.distance_to(elbow)+elbow.distance_to(hand.origin)-0.001
	# A fully extended arm cannot rotate freely about the hilt. Keep its
	# authored reach rather than letting the visual correction move the origin.
	if shoulder.distance_squared_to(wrist) > reach*reach:
		var lo := 0.0
		var hi := weight
		for attempt in 6:
			var mid := (lo+hi)*0.5
			var trial := Basis((authored*(1.0-mid)+loaded*mid).normalized())
			if shoulder.distance_to(socket.origin-trial.scaled_local(scale_hand)*_sword_grip.origin) <= reach:
				lo = mid
			else:
				hi = mid
		if lo <= 0.001:
			turn = hand.basis.orthonormalized()
		else:
			turn = Basis((authored*(1.0-lo)+loaded*lo).normalized())
		wrist = socket.origin-turn.scaled_local(scale_hand)*_sword_grip.origin
	_transport_throw_wrist(wrist,turn)
	if spear:
		# The greatsword chamber welded both fists to the short pommel. Release
		# the guiding hand deliberately, in front of its own shoulder.
		var lead := _bone_world(_arms[0][0]).origin
		var free := _bone_world(_arms[0][2])
		# The guide releases as the shaft rises, not when the *throw* has
		# charged. On a slow javelin the latter kept both wrists converging on
		# the old pommel through the first 20 Hz packet. Sweep out around the
		# loaded arm on the phase clock before settling in front to sight.
		var guide := weight
		var outside := 0.0
		if phase=="T_DRAW":
			var travel := clampf(_phase_time/BLEND_SECONDS,0.0,1.0)
			guide = smoothstep(0.0,1.0,travel)
			outside = 0.12*sin(PI*travel)*_looks_height
		var target := lead+forward*0.31-right*(0.07+outside)-Vector3.UP*0.08
		_solve_limb(_arms[0],target,free.basis,-right-forward*0.15-Vector3.UP*0.55,guide)
		# Once the hand leaves the spear it has no reason to keep the old
		# overhand grip turned against its now-extended forearm.
		var rest := skeleton.get_bone_rest(_arms[0][2]).basis.get_rotation_quaternion()
		var fingers := skeleton.get_bone_pose_rotation(_arms[0][2])
		skeleton.set_bone_pose_rotation(_arms[0][2],fingers.slerp(rest,guide))

## The javelin's rear hand becomes a free guide, not a pommel grip. At the
## start of a throw the carried frame can still have its knuckles folded
## over the ulna, particularly on the first incoming packet. Let them turn
## about the same palm contact once the final arm crossfade has been applied.
func _unfold_javelin_guide() -> void:
	var hand := _bone_world(_arms[0][2])
	var forearm := (hand.origin-_bone_world(_arms[0][1]).origin).normalized()
	var knuckles := (_bone_world(_bones.middle_01_l).origin-hand.origin).normalized()
	var bend := knuckles.angle_to(forearm)
	var natural := deg_to_rad(96.0)
	if bend <= natural:
		return
	var turn := Basis(Quaternion.IDENTITY.slerp(_arc(knuckles,forearm),(bend-natural)/bend))*hand.basis
	var wrist := hand*_palm_left-turn*_palm_left
	_transport_throw_wrist(wrist,turn.orthonormalized(),0)

func _clear_heavy_throw_return() -> void:
	# The throw's recovery borrows a chop, but a newly returned greatsword
	# has actual steel on the fist again. Roll the piece clear of the dirt
	# about that fist, *after* the loose, never shortening its launch line.
	var hand := _bone_world(_arms[1][2])
	var socket := hand*_sword_grip
	# The javelin has a socketed point beyond the end of the ash; the
	# steel sword terminates 9 cm beyond its nominal blade segment.
	var end_cap := 0.50 if sword_index==6 else 0.09
	var tip := socket*Vector3(0,0,-end_cap-float(SWORD_DATA[sword_index].length))
	var floor_y := global_position.y+0.055
	if tip.y >= floor_y:
		return
	var reach := tip-hand.origin
	var down := clampf((floor_y-hand.origin.y)/reach.length(),-1.0,1.0)
	var along := Vector3(reach.x,0,reach.z).normalized()
	if along.is_zero_approx():
		along = -global_basis.z
	var clear := along*sqrt(maxf(0.0,1.0-down*down))+Vector3.UP*down
	var relax := Basis(_arc(reach.normalized(),clear))
	if sword_index != 6:
		# Unlike a javelin's released guide hand, the sword/branch return
		# has both fists on one handle. Move the support around the same
		# pivot so tipping the long end up doesn't lift it out of the fist.
		var support := _bone_world(_arms[0][2])
		var wrist := hand.origin+relax*(support.origin-hand.origin)
		_transport_throw_wrist(wrist,relax*support.basis.orthonormalized(),0)
	hand.basis = relax*hand.basis
	_set_bone_world(_arms[1][2],hand)

## Transport the authored bend plane to the wrist that seats the same hilt.
## Projecting the old elbow onto the new aim line would reverse the bend at
## full extension; constructing a new hinge also loses the source skin roll.
func _transport_throw_wrist(wrist: Vector3, turn: Basis, side: int = 1) -> void:
	var arm := _arms[side]
	var upper := _bone_world(arm[0])
	var lower := _bone_world(arm[1])
	var hand := _bone_world(arm[2])
	var a := lower.origin-upper.origin
	var b := hand.origin-lower.origin
	var old_axis := (hand.origin-upper.origin).normalized()
	var new_axis := (wrist-upper.origin).normalized()
	var distance := clampf(wrist.distance_to(upper.origin),absf(a.length()-b.length())+0.0001,a.length()+b.length()-0.0001)
	var lateral := a.slide(old_axis)
	if lateral.length_squared()<0.000001:
		lateral = upper.basis.z.slide(old_axis)
	var bend := Basis(_arc(old_axis,new_axis))*lateral.normalized()
	var along := (distance*distance+a.length_squared()-b.length_squared())/(2.0*distance)
	var elbow := upper.origin+new_axis*along+bend*sqrt(maxf(0.0,a.length_squared()-along*along))
	wrist = upper.origin+new_axis*distance
	upper.basis = Basis(_arc(a.normalized(),(elbow-upper.origin).normalized()))*upper.basis
	lower.basis = Basis(_arc(b.normalized(),(wrist-elbow).normalized()))*lower.basis
	lower.origin = elbow
	_set_bone_world(arm[0],upper)
	_set_bone_world(arm[1],lower)
	_set_bone_world(arm[2],Transform3D(turn.scaled_local(hand.basis.get_scale()),wrist))

## A throw still needs its original release and resupply frames, not the
## fitted close-combat chop. Only the melee wrist carries a blade back.
func _throw_clip() -> Dictionary:
	return _profile.clips.overhead if weapon == "bow" or swings_two_handed() or _staff_shown() else _profile.clips.overhead_one_hand

func _throw_clip_time() -> float:
	# A released throw starts at the strike. Replaying the entire chamber after
	# launch compresses the overhead lift into a few frames and snaps the elbows.
	var clip := _throw_clip()
	var strike_start := float(clip.strike_start)
	var strike_end := float(clip.strike_end)
	match phase:
		"T_DRAW":
			return lerpf(0.0,strike_start,clampf(_phase_time/charge_seconds(),0,1))
		"T_HOLD":
			return strike_start
	var elapsed := _phase_time+(RELEASE_SECONDS if phase=="T_RECOVER" else 0.0)
	var follow := RELEASE_SECONDS+0.20
	if elapsed < follow:
		return lerpf(strike_start,strike_end,smoothstep(0.0,follow,elapsed))
	return lerpf(strike_end,float(clip.duration),smoothstep(follow,RELEASE_SECONDS+RECOVER_SECONDS,elapsed))

func _archery_weight() -> float:
	# A skill starts on its release key. Don't unwind the firing shoulder
	# between Heron's looses; the whole-body recovery has its own clock.
	if phase == "ABILITY" and ability_bow:
		return 1.0 - smoothstep(0.72, 1.0, ability_progress()) if is_crossbow() else 1.0
	if repeater_shouldered():
		return smoothstep(0.0, 1.0, _repeater_lift)
	if phase == "READY":
		return smoothstep(0.0,BOW_LOWER,_bow_link)
	if phase == "DRAWING":
		var rate := extra_attack_rate * float(BOW_DATA[bow_index].get("attack_rate", 1.0))
		var raise := RAISE_SECONDS / rate
		var lift := smoothstep(0.0, minf(raise, charge_seconds()), _phase_time)
		return lerpf(smoothstep(0.0,BOW_LOWER,_bow_link), 1.0, lift)
	if phase == "HOLDING":
		return 1.0
	if phase == "RELEASE":
		return _release_raise
	if phase == "RECOVER":
		if not is_crossbow():
			return lerpf(_release_raise,1.0,smoothstep(0.0,recover_beat(0.46),_phase_time))
		return _release_raise*(1.0-smoothstep(recover_beat(0.18),recover_beat(0.72),_phase_time))
	return 0.0

func _sample_clip(clip: String, time: float) -> void:
	skeleton.reset_bone_poses()
	if _player.current_animation != clip:
		_player.play(clip,0.0)
	_player.seek(clampf(time,0.0,_clip_length(clip)),true)

func _stride_for(clip: String) -> float:
	match clip:
		"Walk_Loop": return WALK_STRIDE
		"Jog_Fwd_Loop": return JOG_STRIDE
		"Sprint_Loop": return SPRINT_STRIDE
	return 0.0

func _locomotion_clip_time(clip: String) -> float:
	# Align the loaded shoe crossing under the hips: left boot at .21 in walk,
	# .12 in jog, .11 in sprint and .31 in crouch. Do not flip support feet.
	var offset := 0.09 if clip == "Walk_Loop" else (0.19 if clip == "Crouch_Fwd_Loop" else 0.0)
	return fposmod(_locomotion_phase+offset,1.0)*_clip_length(clip)

func _locomotion_clip(speed: float) -> String:
	# The snapshot path can solve at delta zero. Choose from its current speed,
	# with a small dead band so noise doesn't keep restarting the crossfade.
	if speed > (6.7 if _gait_clip == "Sprint_Loop" else 7.1):
		return "Sprint_Loop"
	if speed > (2.8 if _gait_clip != "Walk_Loop" else 3.1):
		return "Jog_Fwd_Loop"
	return "Walk_Loop"

# Borrow one counter-swing from the sprint, not a running cycle in midair.
# Keep the jump's spine and hip frames: a sprinter leans much farther
# forward, so copying its local leg rotations straightens the tucked knee.
func _bind_jump_arms() -> void:
	_jump_stride = _player.get_animation(&"Sprint_Loop")
	var path := _player.get_node(_player.root_node).get_path_to(skeleton)
	for part in ["clavicle_l", "clavicle_r", "upperarm_l", "upperarm_r", "lowerarm_l", "lowerarm_r"]:
		var bone: int = _bones[part]
		var track := _jump_stride.find_track(NodePath("%s:%s" % [path, part]), Animation.TYPE_ROTATION_3D)
		assert(track >= 0, "Missing sprint rotation for " + part)
		_jump_arm_tracks.append(Vector2i(bone, track))

func _sample_jump(clip: String, time: float) -> void:
	var length := _clip_length(clip)
	var p := time / length
	if clip == "Jump_Start":
		# Frame 5 is toe-off, 20–25 the tuck, 80 the falling pose. The
		# compression before toe-off belongs on the floor, not after launch.
		time = lerpf(5.0 / 60.0, length, p * p)
	_sample_clip(clip, time)
	if clip == _display_lower_clip:
		# A draw, throw or cast owns its arms; it only borrows these legs.
		return
	if _jump_stride == null:
		_bind_jump_arms()
	# Lead with the left arm, drive the right past the raised knee, then
	# ease into a smaller balancing motion on a sustained fall.
	var swing := lerpf(0.52, 1.22, p) if clip == "Jump_Start" else \
		0.22 + 0.12 * smoothstep(0.0, 1.0, 1.0 - absf(2.0 * p - 1.0))
	var stride_time := fposmod(swing, 1.0) * _jump_stride.length
	for pair in _jump_arm_tracks:
		var arm := skeleton.get_bone_pose_rotation(pair.x)
		var stride := _jump_stride.rotation_track_interpolate(pair.y, stride_time)
		skeleton.set_bone_pose_rotation(pair.x, arm.slerp(stride, 0.86))

func _sample_body_clip(clip: String, time: float) -> void:
	if clip == "Jump_Start" or clip == "Jump_Loop":
		_sample_jump(clip, time)
		return
	_sample_clip(clip,time)
	# The jog's loaded boot still hovers 14–30 mm above the sole plane. Seat
	# the authored cycle as a whole; never pin the airborne foot or erase its roll.
	if clip == "Jog_Fwd_Loop":
		var pelvis: int = _bones.pelvis
		var position_in_root := skeleton.get_bone_pose_position(pelvis)
		position_in_root.z -= 0.020 # root's local +Z is skeleton up
		skeleton.set_bone_pose_position(pelvis,position_in_root)

# The ankle is not the sole. These are the inverse-bind positions of heel,
# tread edges and toe vertices of Male_Ranger_Feet_Boots on their main joints.
# Used to preserve tread contact during blends and grounded landings.
func _boot_low_point(side: int) -> float:
	var sign_x := 1.0 if side == 0 else -1.0
	var foot := skeleton.get_bone_global_pose(_legs[side][2])
	var ball := skeleton.get_bone_global_pose(_leg_bones[5*side+3])
	var tip := skeleton.get_bone_global_pose(_leg_bones[5*side+4])
	var heel := (foot*Vector3(-0.026*sign_x,0.029,0.086)).y
	var outside := (foot*Vector3(0.042*sign_x,0.079,0.060)).y
	var inside := (foot*Vector3(-0.033*sign_x,0.092,0.054)).y
	var tread := (ball*Vector3(-0.062*sign_x,0.048,-0.018)).y
	var toe := (tip*Vector3(-0.007*sign_x,0.034,-0.003)).y
	return minf(minf(heel,minf(outside,inside)),minf(tread,toe))

func _clear_blended_soles(blend_time: float) -> void:
	# Interpolating two bent leg chains can extend them right through the
	# floor, even when both endpoint shoes are planted. Correct penetration
	# only: a stride in flight keeps all its authored clearance and toe roll.
	var lift := -minf(_boot_low_point(0),_boot_low_point(1))
	if lift > 0.0:
		var t := blend_time/BLEND_SECONDS
		var pelvis: int = _bones.pelvis
		var pos := skeleton.get_bone_pose_position(pelvis)
		pos.z += lift*smoothstep(0.0,0.12,t)*(1.0-smoothstep(0.88,1.0,t))
		skeleton.set_bone_pose_position(pelvis,pos)

func _turn_gait(from: float, to: float, delta: float) -> float:
	var arc := angle_difference(from,to)
	return wrapf(from+clampf(arc*(1.0-exp(-18.0*delta)),-12.0*delta,12.0*delta),-PI,PI)

# The authored layers are still available when a transition starts. Rebuild
# their last sample then, not a 65-bone snapshot on every steady-state frame.
# No crouch, terrain IK, bank or weapon correction ever enters a blend source.
func _capture_authored_transition(whole_body: bool) -> void:
	_sample_body_clip(_display_clip,_display_time)
	_compose_authored(_display_diagonal)
	_blend_authored_legs()
	if whole_body:
		_blend_authored_body()
		for bone in _bone_count:
			_blend_pose[bone] = skeleton.get_bone_pose(bone)
	else:
		# A new gait under a draw or a thrust cannot restart that action's fade.
		for index in _leg_bones.size():
			_lower_blend_pose[index] = skeleton.get_bone_pose(_leg_bones[index])

func _compose_authored(diagonal_id: int) -> void:
	var diagonal_chop: bool = _display_clip == _profile.clips.overhead.name and diagonal_id != 0 and diagonal_id != POSE_RETURN
	if _display_staff_spin or _display_staff_chop or diagonal_chop:
		if diagonal_chop and diagonal_id % 2 == 0:
			for index in 5:
				var left_pose := skeleton.get_bone_pose(_leg_bones[index])
				var right_pose := skeleton.get_bone_pose(_leg_bones[index+5])
				skeleton.set_bone_pose(_leg_bones[index],_mirror_transform(right_pose))
				skeleton.set_bone_pose(_leg_bones[index+5],_mirror_transform(left_pose))
			for bone in _trunk_bones:
				skeleton.set_bone_pose(bone,_mirror_transform(skeleton.get_bone_pose(bone)))
		for index in _guard_bones.size():
			skeleton.set_bone_pose(_guard_bones[index],_guard_pose[index])
	if _display_lower_weight > 0.0:
		for index in _leg_bones.size():
			var bone := _leg_bones[index]
			if _display_full_body and bone == _bones.pelvis:
				continue # Keep the entire authored hip turn, even across a half-turn.
			var pose := _lower_pose[index]
			if _display_lower_weight < 1.0:
				pose = skeleton.get_bone_pose(bone).interpolate_with(pose, _display_lower_weight)
			skeleton.set_bone_pose(bone, pose)

func _blend_authored_legs() -> void:
	if _lower_blend_time >= BLEND_SECONDS:
		return
	var weight := smoothstep(0.0,BLEND_SECONDS,_lower_blend_time)
	for index in _leg_bones.size():
		var bone := _leg_bones[index]
		if _display_full_body and bone == _bones.pelvis:
			continue
		skeleton.set_bone_pose(bone,_lower_blend_pose[index].interpolate_with(skeleton.get_bone_pose(bone),weight))

func _blend_authored_body() -> void:
	if _blend_time >= BLEND_SECONDS:
		return
	var weight := smoothstep(0.0,BLEND_SECONDS,_blend_time)
	var wrist := _arms[1][2] if _display_clip == SHOULDER_CHOP.name else -1
	for bone in _bone_count:
		var goal := skeleton.get_bone_pose(bone)
		var blended := _blend_pose[bone].interpolate_with(goal,weight)
		if bone == wrist:
			# This clip can turn through 180 degrees from the fitted carry
			# during the fade. Keep adjacent KEYS in the same hemisphere;
			# picking the shortest arc from carry each tick flips the hand.
			var key := goal.basis.get_rotation_quaternion()
			_chop_wrist_key = -key if key.dot(_chop_wrist_key) < 0.0 else key
			var from := _blend_pose[bone].basis.get_rotation_quaternion()
			blended.basis = Basis(from.slerpni(_chop_wrist_key,weight)).scaled_local(blended.basis.get_scale())
		skeleton.set_bone_pose(bone,blended)

## At speed, keep taking strides under an uncommitted blow. Ease their share
## down around real contact cues rather than replacing a keyed plant with a
## jog. A charge (or a ballistic takeoff) owns its plant through impact; a
## runner can stride back out of it in recovery without moving the capsule.
func _strike_stride_weight(speed: float, airborne: bool) -> float:
	var definition := AbilityRules.by_index(ability_index)
	var last_contact := ability_travel
	var contact := 0.0
	for cue: Dictionary in definition.get("cues", []):
		var beat := float(cue.get("at", 0.0))
		last_contact = maxf(last_contact, beat)
		contact = maxf(contact, 1.0 - smoothstep(0.035, 0.15, absf(_phase_time - beat)))
	var stride := 0.82 if airborne else lerpf(0.48, 0.90, smoothstep(0.2, 5.0, speed))
	if ability_travel > 0.0 or definition.has("strike_leap"):
		return stride * smoothstep(last_contact, maxf(last_contact + 0.12, ability_duration * 0.90), _phase_time)
	return stride * lerpf(1.0, 0.42, contact)

const FittedStroke = preload("res://scripts/blade_trail.gd")
var _sampling_strokes := false

func _update_pose(delta: float) -> void:
	if _ragdoll_owns_pose:
		return
	Perf.begin("rig.pose")
	if _built and _staff_shown() and has_melee("right") and staff_obstructed.is_valid():
		_pose_staff_against_world(delta)
	else:
		_staff_contact_time = -1.0
		_staff_clear_time = 0.0
		_solve_pose(delta)
	# After the final fit, including obstruction rollback. Both a paid substep
	# and a posed snapshot take this path; the damage window is never advanced.
	if FittedStroke.enabled and _built:
		if (_left_melee_time >= 0.0 or _right_melee_time >= 0.0 or phase == "ABILITY") \
				and not downed_pose and not _blocking and is_visible_in_tree():
			_sampling_strokes = true
			FittedStroke.pose(self, "right")
			FittedStroke.pose(self, "left")
		elif _sampling_strokes:
			_sampling_strokes = false
			FittedStroke.close(self, "right", true)
			FittedStroke.close(self, "left", true)
	Perf.end()

## The clock still spends the full attack. Only its pose runs back along the
## clear part of the stroke when either end hits scenery. This moves both hands
## with the rigid shaft, not the actor's capsule or just the rendered mesh.
func _pose_staff_against_world(delta: float) -> void:
	var clock := _right_melee_time
	if _staff_contact_time < 0.0:
		var heel := get_blade_base("right")
		var head := get_blade_tip("right")
		_solve_pose(delta)
		if not staff_obstructed.call(heel,head,get_blade_base("right"),get_blade_tip("right"),melee_radius("right")):
			_staff_clear_time = clock
			return
		_staff_contact_time = clock
		delta = 0.0 # the attempted pose already advanced the authored blends
	var left := maxf(0.001,_right_melee_duration-_staff_contact_time)
	var recover := smoothstep(0.0,left,clock-_staff_contact_time)
	_right_melee_time = _staff_clear_time*(1.0-recover)
	_phase_time = _right_melee_time
	_solve_pose(delta)
	_right_melee_time = clock
	_phase_time = clock

func _solve_pose(delta: float) -> void:
	if not _built:
		return
	if not _changing_kit:
		if delta == 0.0: _check_rest_equipment()
		if _rest_clock != 0.0 and not _hands_at_ease(): _rest_clock = 0.0
	_short_return = -1.0
	var short_arm := not _short_carry_frame.is_empty() and weapon in ["sword", "dagger", "dual"] and not _staff_shown() and not swings_two_handed() and body_skin.is_empty()
	var authored_chop := short_arm and has_melee("right") and _right_variant == "overhead"
	# The fitted overhead has a low return to its own ready clasp. Only the
	# procedural diagonal needs a captured follow-through to blend out of.
	if short_arm and weapon != "dual" and is_diagonal_swing("right"):
		var p := melee_progress_for("right")
		var back := SWING_FOLLOW_END
		if p > back:
			if _short_follow_frame.is_empty():
				_read_short_arm(_short_follow_frame)
			_short_return = smoothstep(back, 1.0, p)
	_select_hand_contacts()
	var roll_grip := false
	if _roll_progress >= 0.0 or _roll_weapon != null:
		var occupied := weapon in ["sword","dagger","dual"] and (phase == "READY" or is_melee()) \
			and not downed_pose and _downed_blend <= 0.0
		if _roll_weapon != null and (not occupied or not _roll_weapon.matches(self)):
			_roll_weapon = null
		roll_grip = occupied and _roll_progress >= 0.0
		if roll_grip and _roll_weapon == null:
			_roll_weapon = RollWeaponPose.new()
			_roll_weapon.acquire(self) # before the empty-hand Roll replaces the equipped arms
	if weapon in ["dagger","sword","dual"]:
		for arm in 2:
			_edge_previous[arm] = skeleton.get_bone_pose_rotation(_arms[arm][2])
			_fore_previous[arm] = skeleton.get_bone_pose_rotation(_arms[arm][1])
			_upper_previous[arm] = skeleton.get_bone_pose_rotation(_arms[arm][0])
			_bend_previous[arm] = _bone_world(_arms[arm][1]).origin-_bone_world(_arms[arm][0]).origin
			if swings_two_handed():
				_last_grasp[arm] = _bone_world(_arms[arm][2]).basis.orthonormalized()
	_begin_kit_transition(delta)
	_step_facing_hold = maxf(0.0,_step_facing_hold-delta)
	var speed := Vector2(_velocity.x,_velocity.z).length()
	# The run carry is its own eased clock: a piece that snapped down the instant a
	# body jogged would read as a dropped weapon, so it settles over a fifth of a
	# second and comes back up the same way.
	_carry_blend = move_toward(_carry_blend, _carry_target(speed), delta * CARRY_RATE)
	var sliding := _grounded and _roll_progress < 0.0 and (slide_progress >= 0.0 or _slide_weight > 0.0)
	var stepping := _grounded and _step_progress >= 0.0 and _roll_progress < 0.0 and not sliding
	# The quick step owns its own planted lunge; the forward locomotion cycle
	# would read as a sprint in the step direction instead of a side step.
	var ability := phase == "ABILITY"
	var consuming := is_consuming()
	var full_body := ability or consuming
	var bow_ability := ability and ability_bow
	# Running charges key the torso on the paid clock, the stride on achieved
	# travel. A lunge's authored launch and landing must not become a jog.
	var running_skill := ability and ability_source == "Sprint_Loop"
	var moving_ability := ability and (running_skill or ability_travel <= 0.0 or _phase_time >= ability_travel)
	_traveling = speed > (0.07 if _traveling else 0.16)
	var moving := _grounded and _traveling and _roll_progress < 0.0 and not sliding and not stepping
	_gait_clip = _locomotion_clip(speed)
	var burst := repeater_shouldered() or (phase == "READY" and _bow_link > 0.0)
	var drawing := weapon == "bow" and (phase in ["DRAWING","HOLDING","RELEASE","RECOVER"] or burst)
	var aim_bow := drawing or bow_ability
	var throwing := phase in ["T_DRAW","T_HOLD","T_RELEASE","T_RECOVER"]
	var traveling_knife := moving and phase == "READY" and weapon == "dagger" and not _blocking and body_skin.is_empty()
	var coupled_carry := weapon == "sword" and (swings_two_handed() or _staff_shown()) and not is_melee() and not throwing and not consuming
	var guarding := (coupled_carry or _blocking) and _grounded and _roll_progress < 0.0
	var arm_overlay := coupled_carry and not guarding and not ability
	var heavy_thrust := has_melee("right") and _right_variant == "stab" and swings_two_handed() and not _staff_shown()
	arm_overlay = (arm_overlay or heavy_thrust) and not roll_grip
	var action := is_melee() or drawing or throwing or guarding or consuming or moving_ability
	var layer_lower_body := action and (not ability or moving_ability) and (moving or ((guarding or _spell_pose) and _grounded and _landing_weight > 0.0))
	var spear_cut := weapon == "sword" and not _staff_shown() and sword_index == 6 and has_melee("right") \
		and (_right_variant == "overhead" or is_diagonal_swing("right"))
	var high_chop := is_heavy_overhead()
	var great_overhead := is_greatsword_overhead()
	if high_chop and layer_lower_body:
		# The keyed hips and both boots push and catch as one; jogging legs
		# must not straighten them on the first grounded frame of the slam.
		var window := _melee_window("right")
		if _right_melee_time >= chop_flight_window().x - 0.10 and _right_melee_time < window.y:
			layer_lower_body = false
	var authored_grasp := high_chop or spear_cut or phase == "MELEE_HW" or (ability and ability_offhand_authored and swings_two_handed() and not _staff_shown())
	var diagonal_body := not spear_cut and is_diagonal_swing(_melee_hand)
	var staff_sweep := diagonal_body and _staff_shown()
	var staff_thrust := _staff_shown() and has_melee("right") and _right_variant == "stab"
	var diagonal_id := 0
	if diagonal_body:
		diagonal_id = (1 if _melee_hand == "right" else 3)+(1 if melee_variant(_melee_hand) == "diagonal_left" else 0)
	elif phase == "MELEE_RI":
		diagonal_id = POSE_RETURN # A precision stroke, not the ordinary cut's damage sector.
	if roll_grip:
		# No upright diagonal coil, guard overlay or planted staff sweep on
		# the flipping trunk. The paid hand window still drives the side cut.
		diagonal_id = 0
		staff_sweep = false
		staff_thrust = false
	var lower_clip := (_gait_clip if moving else "Jump_Land") if layer_lower_body else ""
	# Aim is an upper-body lock, not another pair of feet planted in mid-air.
	# Committed full-body strikes, skills and rolls retain their authored legs.
	var air_clip := ""
	var air_sample := 0.0
	if not _grounded and _roll_progress < 0.0:
		if _air_time < JUMP_DRIVE_SECONDS:
			air_clip = "Jump_Start"
			air_sample = _air_time / JUMP_DRIVE_SECONDS * _clip_length(air_clip)
		else:
			air_clip = "Jump_Loop"
			air_sample = fposmod(_air_time - JUMP_DRIVE_SECONDS, _clip_length(air_clip))
		if drawing or throwing or bow_ability or full_body:
			layer_lower_body = true
			lower_clip = air_clip
	var lower_weight := 1.0 if layer_lower_body else 0.0
	if running_skill and _grounded and _roll_progress < 0.0:
		# A wall stops the shoes as well as the capsule. Keep the authored hip
		# load; replace only the leg chains with a stride or a planted stance.
		layer_lower_body = true
		lower_clip = _gait_clip if moving else "Idle_Loop"
		# The wide heel catch is an authored plant, not another late jog
		# stride. Keep the wall/air checks and use achieved gait up to it.
		lower_weight = 1.0 - smoothstep(0.66 if moving else 0.78,0.80 if moving else 1.0,ability_progress())
	elif running_skill and layer_lower_body:
		lower_weight = 0.82 # In free flight there is no ground stride to advance.
	elif ability and not _spell_pose and layer_lower_body:
		lower_weight = _strike_stride_weight(speed, not _grounded) if moving or not _grounded else 0.0
		if lower_weight <= 0.0:
			lower_clip = ""
			layer_lower_body = false
	# Only the legacy branch chop borrows Meridian's folded knees. Named
	# performances and the greatsword bake already key their own toe-off.
	if not _grounded and _roll_progress < 0.0 and high_chop and not great_overhead:
		var flight := chop_flight_window()
		var p := inverse_lerp(flight.x, flight.y, _phase_time)
		if p > 0.0 and p < 1.0:
			lower_clip = "Sword_Meridian_Fall"
			air_sample = lerpf(0.14, 0.47, p)
			lower_weight = smoothstep(0.0, 0.18, p) * (1.0 - smoothstep(0.72, 1.0, p))
			layer_lower_body = true
	# A free strafe uses the same traveling legs as an aimed shot, without
	# taking either hand out of its normal locomotion pose.
	var turning_legs := moving and (layer_lower_body or (strafing and phase == "READY"))
	var archery := _archery_weight() if aim_bow else 0.0
	if _roll_progress < 0.0 and not consuming and not ability and (phase != "READY" or burst):
		var offset := _aim_point-global_position
		if Vector2(offset.x,offset.z).length_squared() > 0.0001:
			global_basis = Basis(Vector3.UP,atan2(-offset.x,-offset.z))
	# Every shot rides the crosshair: the body turns onto it on every pose solve,
	# so each shaft leaves from the stance the player is looking through instead
	# of the heading the skill began with.
	if _ability_tracks_aim() and _roll_progress < 0.0:
		var aim_offset := _aim_point-global_position
		if Vector2(aim_offset.x,aim_offset.z).length_squared() > 0.0001:
			global_basis = Basis(Vector3.UP,atan2(-aim_offset.x,-aim_offset.z))
	# These nodes are rotation-only. Repeated Euler setters preserve extracted
	# scale and accumulate float drift until weapon/foot slerps cease to be rotations.
	var facing_yaw := global_rotation.y
	var free_stance := phase == "READY" and not burst and not _blocking and _grounded \
		and _roll_progress < 0.0 and not sliding and not stepping and not downed_pose and _downed_blend <= 0.0
	if free_stance and not heading_locked and not _display_clip.is_empty():
		_body_yaw = _turn_gait(_body_yaw,facing_yaw,delta)
	else:
		_body_yaw = facing_yaw
	var stance_yaw := _body_yaw+_archery_stance_yaw()*archery
	_model.basis = _model_basis(PI+angle_difference(facing_yaw,stance_yaw)+_ability_spin_yaw())
	_model.position = Vector3.ZERO
	var clip := ("Sword_Idle_OneHand" if weapon in ["sword","dagger"] or weapon == "dual" else "Idle_Loop")
	if weapon == "sword" and (swings_two_handed() or _staff_shown()):
		clip = "Sword_Idle"
	var time := fposmod(_motion_time,_clip_length(clip))
	if _roll_progress >= 0.0:
		clip = "Roll"
		time = clampf(_roll_progress,0,1)*_clip_length(clip)
	elif is_melee():
		if spear_cut:
			var window := _melee_window("right")
			var spear_time := _melee_pose_time(window, _right_melee_duration)
			if _right_variant == "overhead":
				clip = "Spear_Overhand"
				if spear_time < window.x:
					time = 0.35 * spear_time / maxf(window.x,0.001)
				elif spear_time <= window.y:
					time = remap(spear_time,window.x,window.y,0.35,0.67)
				else:
					time = lerpf(0.67,1.0,clampf((spear_time-window.y)/maxf(_right_melee_duration-window.y,0.001),0.0,1.0))
			else:
				clip = "Spear_Sweep_Right" if _right_variant == "diagonal_right" else "Spear_Sweep_Left"
				time = spear_time / _right_melee_duration * _clip_length(clip)
		elif staff_sweep or staff_thrust or (diagonal_body and _can_plant_strike()):
			# A standing cut departs and regains the SAME stance. Borrowing the
			# overhead's travelling legs slid both boots forward in recovery.
			clip = "Sword_Block_Loop" if swings_two_handed() or _staff_shown() else "Sword_Idle_OneHand"
			if not _grounded:
				clip = "Sword_Idle"
			time = fposmod(_motion_time,_clip_length(clip))
		elif phase == "MELEE_HW":
			clip = "Sword_Cross_Hew"
			time = melee_progress_for("right") * _clip_length(clip)
		elif diagonal_id == POSE_RETURN:
			time = fposmod(_motion_time,_clip_length(clip))
		else:
			clip = str(_melee_clip().name)
			time = _melee_clip_time()
	elif throwing:
		clip = str(_throw_clip().name)
		time = _throw_clip_time()
	elif consuming:
		var dose: Dictionary = CONSUMABLE_DATA[consumable_kind]
		clip = str(dose.performance)
		time = clampf(_phase_time / float(dose.seconds), 0.0, 1.0)
	elif ability:
		clip = ability_clip
		time = ability_progress() # Named leaps already map the paid cue into their bake.
	elif drawing:
		time = 0.0
	elif guarding:
		clip = "Sword_Block_Loop" if weapon == "sword" and (swings_two_handed() or _staff_shown()) else "Sword_Block_Loop_OneHand"
		time = fposmod(_motion_time,_clip_length(clip))
	elif not _grounded:
		clip = air_clip
		time = air_sample
	elif _landing_weight > 0.0 and not moving and not sliding:
		clip = "Jump_Land"
		time = (1.0-_landing_weight)*_clip_length(clip)
	elif moving:
		clip = _gait_clip
		time = _locomotion_clip_time(clip)
	var relaxed_body := free_stance and not moving and _rest_clock > REST_DELAY and not _changing_kit
	if relaxed_body:
		clip = "Idle_Loop"
		time = fposmod(_motion_time, _clip_length(clip))
	if lower_clip == clip:
		# The base clip already supplies these legs.
		lower_clip = ""
		layer_lower_body = false
		lower_weight = 0.0
	var first_pose := _display_clip.is_empty()
	var new_body := clip != _display_clip or weapon != _display_weapon or drawing != _display_drawing or diagonal_id != _display_diagonal
	new_body = new_body or (_repeat_takeoff and clip == "Jump_Start")
	var restart_lower := _repeat_takeoff and lower_clip == "Jump_Start"
	_repeat_takeoff = false
	if new_body or lower_clip != _display_lower_clip or restart_lower:
		# A loaded shot needs the braced shoulders on its first key. Keeping
		# the outgoing jog's arm swing here can put the stock out of reach.
		# The lower layer still samples the runner's current stride.
		var instant := first_pose or (drawing and not _display_drawing and is_crossbow()) \
			or (ability and (bow_ability or ability_id == "fire_ray") and clip != _display_clip) or _roll_progress >= 0.0
		_outgoing_gait = ""
		if not full_body and not _display_full_body and not instant and body_skin.is_empty() and _blend_time >= BLEND_SECONDS and _lower_blend_time >= BLEND_SECONDS:
			_outgoing_legs = not new_body
			var from_gait := _display_lower_clip if _outgoing_legs else _display_clip
			var to_gait := lower_clip if _outgoing_legs else clip
			if _stride_for(from_gait) > 0.0 and _stride_for(to_gait) > 0.0 and weapon == _display_weapon:
				_outgoing_gait = from_gait
		if not instant and _outgoing_gait.is_empty():
			# The authored carry alone does not know where the previous
			# two-handed IK left the clavicles, elbows or fingers on this kit.
			var carried_arms: Array[Transform3D] = []
			var leaving_drag := _display_clip == "performance/dash" and _display_weapon == weapon and _dash_has_blade()
			if new_body and (authored_grasp or leaving_drag or (_rest_painted and not relaxed_body)):
				for side in 2:
					carried_arms.append(skeleton.get_bone_pose(skeleton.get_bone_parent(_arms[side][0])))
					for bone in _arms[side]: carried_arms.append(skeleton.get_bone_pose(bone))
			_capture_authored_transition(new_body)
			if not carried_arms.is_empty():
				for side in 2:
					_blend_pose[skeleton.get_bone_parent(_arms[side][0])] = carried_arms[side*4]
					for i in 3: _blend_pose[_arms[side][i]] = carried_arms[side*4+i+1]
			if new_body and (authored_chop or traveling_knife):
				# Source only the sword arm from its painted pose. The ordinary
				# crossfade reconstructs the *clip*, which has no fitted carry.
				var chain := _arms[1]
				_blend_pose[chain[0]].basis = Basis(_upper_previous[1])
				_blend_pose[chain[1]].basis = Basis(_fore_previous[1])
				_blend_pose[chain[2]].basis = Basis(_edge_previous[1])
				_chop_wrist_key = _blend_pose[chain[2]].basis.get_rotation_quaternion()
		if new_body:
			_leaving_sword_idle = moving and clip == _gait_clip and _display_clip == "Sword_Idle_OneHand" \
				and _display_diagonal == 0 and swing_weapon_class("right") == "sword"
			_blend_time = BLEND_SECONDS if instant else 0.0
		_lower_blend_time = BLEND_SECONDS if new_body or instant else 0.0
		_display_clip = clip
		_display_lower_clip = lower_clip
		_display_weapon = weapon
		_display_drawing = drawing
		_display_diagonal = diagonal_id
	_display_time = time
	# Borrow the authored body and pivot, never the sword wrists, including
	# when rebuilding the outgoing pose for the transition back to guard.
	_display_staff_chop = not roll_grip and _staff_shown() and has_melee("right") and _right_variant == "overhead"
	_display_staff_spin = ability and _staff_shown() and ability_id == "spin_slash"
	# A spell in motion borrows the entire gait, including its pelvis. Its
	# torso and arms still come from the authored performance above it.
	_display_full_body = (full_body and not _spell_pose) or great_overhead or (high_chop and lower_clip == "Sword_Meridian_Fall")
	_display_lower_weight = lower_weight
	# A blade skill or dash is performed standing. A replicated crouch that has
	# not finished clearing yet must not cover its authored clip.
	if _crouch_amount > 0.0 and _ability_needs_standing():
		_crouch_amount = 0.0
	var crouching := _crouch_amount > 0.0 and _roll_progress < 0.0
	if crouching and (not full_body or _spell_pose):
		var crouch_moving := moving or (sliding and slide_progress < 0.0 and speed > 0.1)
		var crouch_clip := str(_profile.clips.crouch_forward.name if crouch_moving else _profile.clips.crouch_idle.name)
		var crouch_time := _locomotion_clip_time(crouch_clip) if crouch_moving else fposmod(_motion_time,_clip_length(crouch_clip))
		_sample_clip(crouch_clip,crouch_time)
		var slide_blend := smoothstep(0.0,1.0,_slide_weight)
		for bone in _bone_count:
			var pose := skeleton.get_bone_pose(bone)
			_crouch_pose[bone] = pose.interpolate_with(_slide_crouch_pose[bone],slide_blend) if sliding else pose
	if arm_overlay or _display_staff_chop or _display_staff_spin or (diagonal_body and not staff_sweep and clip == _profile.clips.overhead.name):
		var carry_clip := "Sword_Idle"
		if diagonal_body or _display_staff_chop or _display_staff_spin:
			carry_clip = "Sword_Block_Loop" if weapon == "sword" and (swings_two_handed() or _staff_shown()) else "Sword_Idle_OneHand"
		_sample_clip(carry_clip,fposmod(_motion_time,_clip_length(carry_clip)))
		for index in _guard_bones.size():
			_guard_pose[index] = skeleton.get_bone_pose(_guard_bones[index])
	if not _outgoing_gait.is_empty():
		# At 7 m/s a frozen source pose skates 84 cm during a 120 ms fade.
		# Sample both clips at today's corresponding contact phase instead.
		_sample_body_clip(_outgoing_gait,_locomotion_clip_time(_outgoing_gait))
		if _outgoing_legs:
			for i in _leg_bones.size():
				_lower_blend_pose[i] = skeleton.get_bone_pose(_leg_bones[i])
		else:
			for bone in _bone_count:
				_blend_pose[bone] = skeleton.get_bone_pose(bone)
	if layer_lower_body:
		var lower_time := _locomotion_clip_time(lower_clip) if moving else (1.0-_landing_weight)*_clip_length(lower_clip)
		if not _grounded:
			lower_time = air_sample
		_sample_body_clip(lower_clip,lower_time)
		if running_skill and _grounded:
			for side in 2: _runner_ankles[side] = _bone_world(_legs[side][2])
		for index in _leg_bones.size():
			_lower_pose[index] = skeleton.get_bone_pose(_leg_bones[index])
	_sample_body_clip(clip,time)
	_compose_authored(0 if staff_sweep else diagonal_id)
	_lower_blend_time = minf(BLEND_SECONDS,_lower_blend_time+delta)
	var body_blend_delta := delta
	if is_melee() and not _staff_shown() and _blend_time < BLEND_SECONDS:
		# Finish taking over the arms by contact, even for a very fast blade.
		body_blend_delta *= BLEND_SECONDS/clampf(_melee_window().x,0.001,BLEND_SECONDS)
	_blend_time = minf(BLEND_SECONDS,_blend_time+body_blend_delta)
	if relaxed_body and weapon in ["sword", "dual", "dagger"]:
		_blend_time = BLEND_SECONDS * clampf((_rest_clock - REST_DELAY) / REST_SETTLE, 0.0, 1.0)
	if full_body or (new_body and is_melee() and _pose_from_snapshots and (great_overhead or _staff_whirlwind or _rest_painted)):
		# A first packet can arrive in the strike, not at the keypress.
		_blend_time = maxf(_blend_time, minf(BLEND_SECONDS, _phase_time))
	_blend_authored_legs()
	_blend_authored_body()
	if not _outgoing_gait.is_empty() and (_lower_blend_time if _outgoing_legs else _blend_time) >= BLEND_SECONDS:
		_outgoing_gait = ""
	var gait_fade := minf(_blend_time,_lower_blend_time)
	var planted_fade := free_stance or (_spell_pose and _grounded and not moving)
	if gait_fade < BLEND_SECONDS and planted_fade and not crouching and body_skin.is_empty() and _landing_weight <= 0.0:
		_clear_blended_soles(gait_fade)
	if arm_overlay:
		for index in _guard_bones.size():
			skeleton.set_bone_pose(_guard_bones[index],_guard_pose[index])
	if crouching:
		if drawing and archery < 1.0:
			_blend_bow_crouch_upper(_crouch_amount*(1.0-archery))
		_apply_crouch(drawing or is_melee() or throwing or coupled_carry or _blocking or weapon == "dual" or consuming or _spell_pose, full_body and not _spell_pose)
	# The gait legs may change direction under a fixed aim, but never turn a
	# committed action's plant. At a stop unwind with the lower-body crossfade.
	var settling_legs := action and not moving and _lower_blend_time < BLEND_SECONDS
	if turning_legs or settling_legs:
		var target_yaw := atan2(-_velocity.x,-_velocity.z) if turning_legs else stance_yaw
		if turning_legs and body_skin.is_empty():
			target_yaw += PI if _backpedal else 0.0
			target_yaw = stance_yaw+clampf(angle_difference(stance_yaw,target_yaw),-1.20,1.20)
		if full_body:
			target_yaw = lerp_angle(stance_yaw, target_yaw, lower_weight)
		# The keyed bow loose turns side-on on the press. Its bounded stride
		# share already eases around the looses; use that heading directly so
		# a late shot packet doesn't twist the hips using pre-shot gait history.
		_leg_yaw = target_yaw if first_pose or (bow_ability and full_body) else _turn_gait(_leg_yaw,target_yaw,delta)
		var spine_pose := _bone_world(_bones.spine_01)
		var pelvis := _bone_world(_bones.pelvis)
		var travel := angle_difference(stance_yaw,_leg_yaw)
		if settling_legs:
			travel *= 1.0-smoothstep(0.0,BLEND_SECONDS,_lower_blend_time)
		pelvis.basis = Basis(Vector3.UP,travel)*pelvis.basis
		_set_bone_world(_bones.pelvis,pelvis)
		var corrected_spine := _bone_world(_bones.spine_01)
		corrected_spine.basis = spine_pose.basis
		_set_bone_world(_bones.spine_01,corrected_spine)
	else:
		_leg_yaw = stance_yaw
	if running_skill and _grounded and layer_lower_body:
		# Local gait rotations alone would take the soles down with the
		# lowered driving hip. Bend the legs onto the achieved stride's own
		# two ankle frames before applying the normal terrain corrections.
		var stride_turn := Basis(Vector3.UP, angle_difference(stance_yaw,_leg_yaw))
		var share := lower_weight*smoothstep(0.0,BLEND_SECONDS,minf(_blend_time,_lower_blend_time))
		for side in 2:
			var ankle := _bone_world(_legs[side][2])
			var gait := _runner_ankles[side]
			var goal := global_position + stride_turn*(gait.origin-global_position)
			_solve_limb(_legs[side], ankle.origin.lerp(goal,share), _turn_toward(ankle.basis,stride_turn*gait.basis,share))
	if free_stance and _gait_lean.length_squared() > 0.000001:
		# Tilt the trunk from its fresh authored frame, above the planted hips.
		var spine := _bone_world(_bones.spine_01)
		var load := _gait_lean*(1.0-_crouch_amount)
		spine.basis = Basis(Quaternion(Vector3.UP,(Vector3.UP+load).normalized()))*spine.basis
		_set_bone_world(_bones.spine_01,spine)
	var cut: Variant
	if not roll_grip and is_melee() and (spear_cut or melee_variant(_melee_hand) in ["overhead", "stab"]):
		_pose_melee_shoulders()
	if diagonal_id != 0:
		cut = _return_timeline() if diagonal_id == POSE_RETURN else _diagonal_swing_timeline(_melee_hand)
		_apply_melee_swing_path(_melee_hand,cut)
	elif is_melee() and melee_variant(_melee_hand) == "stab":
		# The short authored stab holds its hips throughout the chamber. The
		# staff thrust previously played a breathing guard from end to end.
		# Drive the point from a smaller weight transfer on its OWN window.
		if _can_plant_strike():
			var window := _melee_window()
			var t := _phase_time
			var load := smoothstep(0.0, window.x, t)
			var drive := smoothstep(window.x, window.y, t)
			var release := smoothstep(window.y, melee_seconds(), t)
			_capture_strike_stance()
			_drive_strike_stance(load, drive, release, 0.0, 0.48)
		else:
			_swing_stance_valid = false
	# A two-hander's raised block is solved, not authored: the socket puts the
	# blade wherever the main hand is, and an authored wrist can hold a metre and
	# a half of steel across its owner's own chest. A staff is the same problem
	# doubled - 1.75 m of shaft gripped below its middle - so it gets its own
	# solve rather than the one-handed guard the level pose would send through
	# the ribs.
	if _blocking and _staff_shown():
		_pose_staff_guard()
	elif _blocking and swings_two_handed():
		_pose_two_hand_guard()
	elif _blocking:
		_pose_one_hand_guard()
	_apply_hit_react_pose()
	# Let an aimed runner step out of (and back into) the planted stance.
	# Zero-delta snapshot solves consume none of the transition twice.
	var plant_target := 0.0 if moving else 1.0
	_still_plant = move_toward(_still_plant,plant_target,delta/BLEND_SECONDS) if aim_bow and not sliding and not stepping else plant_target
	if _grounded and _roll_progress < 0.0:
		if aim_bow and not full_body and _still_plant > 0.0:
			_plant_archery_feet(archery*_still_plant*(1.0-_slide_weight) if sliding else archery*_still_plant)
		if sliding:
			_apply_slide_pose(aim_bow or is_melee() or throwing or coupled_carry or _blocking or weapon == "dual" or full_body)
		if _step_progress >= 0.0 and not is_melee() and not throwing:
			_apply_step_pose()
		if moving and free_stance and _landing_weight > 0.0 and not crouching:
			_absorb_moving_landing()
	_blend_slide_exit(sliding,delta)
	if _grounded and _roll_progress < 0.0:
		var keep_plant := free_stance and not crouching and body_skin.is_empty()
		if _plant_gait and not keep_plant:
			_plant_release = BLEND_SECONDS
		_plant_release = maxf(0.0,_plant_release-delta)
		if full_body and _pose_from_snapshots:
			# Arrival can skip the entire fade out of the preceding boot plant.
			_plant_release = minf(_plant_release, maxf(0.0, BLEND_SECONDS - _phase_time))
		_plant_gait = keep_plant
		_terrain_step = 2.8*delta*_looks_height
		if great_overhead or (ability and ability_source in [HIGH_CHOP.name, "Sword_Meridian_Fall"]):
			# A roof can refuse takeoff, or a stair can return support before
			# the keyed catch. Don't show both boots hovering over a grounded
			# capsule. Leave the tuck and toe roll alone in actual flight.
			var gap := minf(_boot_low_point(0), _boot_low_point(1))
			if gap > 0.005:
				var pelvis: int = _bones.pelvis
				var pos := skeleton.get_bone_pose_position(pelvis)
				pos.z -= gap # Root local +Z is skeleton up. Terrain follows below.
				skeleton.set_bone_pose_position(pelvis, pos)
		_place_feet()
	else:
		_terrain_offsets = Vector2.INF
		_plant_gait = false
		_plant_release = 0.0
		_shoe_anchors[0] = Vector3.INF
		_shoe_anchors[1] = Vector3.INF
	if aim_bow:
		var head := _bone_world(_bones.Head)
		head.basis = Basis(Vector3.UP,-_archery_stance_yaw()*archery)*head.basis
		_set_bone_world(_bones.Head,head)
	# The paired stance owns only the hands that are carrying. A striking
	# hand still leaves from its captured socket and runs on its own clock.
	var paired_carry := _uses_paired_carry() and (phase == "READY" or is_melee()) and _grounded \
		and not sliding and not stepping and _roll_progress < 0.0 and not downed_pose and _downed_blend <= 0.0
	var carry_left := paired_carry and _paired_carry_owns("left")
	var carry_right := paired_carry and _paired_carry_owns("right")
	if weapon == "dual" and not carry_left and not consuming and not ability:
		_pose_dual_arms(moving,paired_carry)
	if staff_thrust:
		_pose_staff_thrust()
	elif not roll_grip and not carry_right and _right_melee_time >= 0.0 and _right_variant == "stab":
		_aim_thrust()
	if staff_sweep:
		_pose_staff_sweep(cut)
	elif diagonal_id != 0 and not (carry_left if _melee_hand == "left" else carry_right):
		_apply_diagonal_arm_path(_melee_hand,cut)
	# An overlapping off-hand diagonal still solves its own path when the
	# primary hand owns the body (even if the primary is a precision stab).
	if not roll_grip and not carry_left and _melee_hand == "right" and is_diagonal_swing("left"):
		_apply_diagonal_arm_path("left",_diagonal_swing_timeline("left"))
	if paired_carry:
		var stride := 0.0
		if moving and not is_melee() and not _blocking:
			# Sample the authored arm swing before either carry replaces it.
			var drive := skeleton.get_bone_global_pose(_arms[1][2]).origin - skeleton.get_bone_global_pose(_arms[1][0]).origin
			stride = clampf(drive.z,-0.20,0.20)*_carry_blend
		if carry_left:
			_pose_paired_carry(0,-stride,delta)
		if carry_right and not _blocking:
			_pose_paired_carry(1,stride,delta)
	# The downed lie is written before the weapon and chest solve, so the club in
	# the hand and the quiver on the back go down with the body instead of
	# hovering where a standing rig left them.
	if downed_pose or _downed_blend > 0.0:
		_apply_downed_pose()
	# The staff rides the final planted body, not the pre-foot-placement
	# wrists. Spell clips own both hands, including their deliberately open
	# casting gestures; never clamp those palms onto the shaft.
	var coupled_rest := phase == "READY" and swings_two_handed() and not _staff_shown() and not _blocking \
		and _roll_progress < 0.0 and not downed_pose and _downed_blend <= 0.0
	if coupled_rest:
		_pose_two_hand_carry(speed)
	# Keep a settled greatsword on the hilt both arms just reached. A second
	# edge fit pivots about the wrists instead: the next chop can inherit a
	# different hilt position just because the previous weapon was one-handed.
	# A resting sample has its own fitted grips. Don't feed its elbow/wrist
	# back through the combat edge transport on a repeated zero-dt packet.
	var carry_fitted := relaxed_body or (coupled_rest and (_wears_cowl() or (sword_index == 2 and not moving)))
	if _staff_shown() and phase == "READY" and _roll_progress < 0.0 and not downed_pose and _downed_blend <= 0.0:
		_fit_staff_support()
	if _staff_shown() and ability and (ability_source == "Staff_Fireball_Sling" or _ability_fitted_arms):
		_relieve_staff_sling_roll()
	if throwing:
		_pose_throw_kit()
	# Throw/guard already crossfade from the visible equipped arm. Never
	# put a second, differently phased IK blend over their wrist.
	# A second piece in the left hand doesn't change how the right grips
	# its one-hander. Dropping back to the raw idle wrist here swept that
	# forearm from in front of the ribs through the waist on equip.
	var free_primary := not carry_right and (phase == "READY" or (weapon == "dual" and has_melee("left") and not has_melee("right")))
	if weapon in ["dagger", "sword", "dual"] and not swings_two_handed() and not _staff_shown() and body_skin.is_empty() and free_primary and not _blocking and _grounded and not sliding and not stepping and _roll_progress < 0.0 and not downed_pose:
		# The jog directly blends from the worn knife frame. Once the
		# stride owns the arms don't fit the stationary grasp a second time.
		# Preserve the walking/running shoulder cycle, not a stationary elbow
		# riding a jog. The existing gait response also owns the handoff.
		var ready := 1.0 - smoothstep(0.12, 1.5, _gait_velocity.length())
		if _leaving_sword_idle and _blend_time < BLEND_SECONDS:
			# Acceleration can cross both speed thresholds in two ticks. Let
			# the outgoing clasp fade with the incoming locomotion clip.
			ready = maxf(ready, 1.0 - smoothstep(0.0, BLEND_SECONDS, _blend_time))
		if not traveling_knife and ready > 0.0:
			_pose_short_blade_carry(ready)
	_update_shield_pose(free_stance)
	# Use the current spine sample for the quiver, not the previous frame's
	# chest. This matters on stairs, on a turn and on a late snapshot.
	var chest_pose := global_transform.affine_inverse()*_bone_world(_bones.spine_03)
	_chest.transform = Transform3D(chest_pose.basis*_chest_rest_basis.inverse(),chest_pose.origin)
	if _fetch_arrow != null: _fetch_arrow.visible = false
	if weapon == "bow":
		if consuming:
			_update_hand_contacts() # Hidden stock/string must not reposition the medicine hands.
		elif bow_ability:
			_pose_bow_skill()
		else:
			_update_bow_pose(drawing)
	elif weapon != "none":
		if not authored_grasp and not carry_fitted and swings_two_handed() and not _staff_shown() and not throwing and not consuming \
				and _roll_progress < 0.0 and not downed_pose and _downed_blend <= 0.0 \
				and (not ability or (not _ability_fitted_arms and not ability_offhand_authored and ability_source.begins_with("Sword_"))):
			_seat_rear_palm(diagonal_id != 0)
		if not paired_carry and not full_body and _carry_blend > 0.0 and not swings_two_handed() and not _staff_shown():
			_pose_blade_carry(1)
			if weapon == "dual":
				_pose_blade_carry(0)
		# The one-hand overhead already keys the elbow, wrist and edge for the
		# entire chop. Its wrist doesn't also need to solve an aimed IK shaft.
		var fit_edge := not carry_fitted and not _ability_fitted_arms and not traveling_knife and (weapon == "dual" or (not authored_chop and _short_return < 0.0)) and not throwing and not consuming and not _blocking and _roll_progress < 0.0 \
			and not downed_pose and _downed_blend <= 0.0 and (not ability or ability_source.begins_with("Sword_") or ability_source.begins_with("Dagger_"))
		var fit_right := not authored_chop and not carry_right
		var fit_left := not carry_left and (swings_two_handed() or weapon == "dual")
		if fit_edge and not _staff_shown() and not authored_grasp:
			if fit_left:
				_transport_elbow(0,delta)
			if fit_right:
				_transport_elbow(1,delta)
				var socket := _bone_world(_arms[1][2])*_sword_grip
				var support_at := socket.affine_inverse()*(_bone_world(_arms[0][2])*_support_hold) if swings_two_handed() else Vector3.ZERO
				_fit_edge_wrist(1,-socket.basis.z.normalized(),_sword_grip,delta)
				if swings_two_handed() and Vector2(support_at.x,support_at.y).length() < 0.04:
					var current := _bone_world(_arms[1][2])*_sword_grip
					var left_grip := Transform3D(_sword_grip_left.basis,_support_hold)
					_fit_edge_wrist(0,-current.basis.z.normalized(),left_grip,delta,current*support_at)
			else:
				_edge_valid[1] = false
			if not fit_left:
				_edge_valid[0] = false
			elif weapon == "dual":
				var left_axis := -(_bone_world(_arms[0][2]).basis*_sword_grip_left.basis).z.normalized()
				_fit_edge_wrist(0,left_axis,_sword_grip_left,delta)
		else:
			_edge_valid.fill(false)
		if _prop_fade < 1.0:
			_finish_kit_transition()
		if throwing and weapon=="sword" and sword_index==6:
			_unfold_javelin_guide()
		if shield_equipped and not _ability_fitted_arms and (_blocking or (ability and ability_source.begins_with("Shield_")) or (_prop_fade<1.0 and phase=="READY")):
			_relax_shield_sword_wrist()
		if _grounded and phase in ["T_RELEASE","T_RECOVER"] and swings_two_handed() and not _staff_shown():
			_clear_heavy_throw_return()
		if not authored_grasp and not carry_fitted and swings_two_handed() and not _staff_shown() and not downed_pose and not throwing and not consuming \
				and (not ability or (not _ability_fitted_arms and ability_source.begins_with("Sword_"))) and _roll_progress < 0.0:
			_separate_gripping_arms(delta)
		if not authored_grasp and not throwing and not consuming and not downed_pose and _roll_progress < 0.0 \
				and (fit_edge or (_blocking and swings_two_handed())) and (not _staff_shown() or (is_melee() and not staff_sweep)):
			if fit_right:
				_balance_ulna_roll(1)
			if fit_left:
				_balance_ulna_roll(0)
		if _short_return >= 0.0:
			_return_short_arm()
		if _display_staff_spin:
			_pose_staff_spin()
		elif _display_staff_chop:
			_pose_staff_overhead()
		elif not roll_grip and _staff_shown() and throwing:
			_fit_staff_support()
		if authored_grasp and not downed_pose and _roll_progress < 0.0:
			_fit_baked_grasp()
		if _roll_weapon != null and not _roll_weapon.apply(self,delta):
			_roll_weapon = null
		if _rest_weight > 0.0 and not _changing_kit:
			if swings_two_handed() or _staff_shown(): RestLongarms.apply(self, _rest_weight)
			else: RestSidearms.apply(self, _rest_weight)
		if _wake_coupled and _prop_fade < 1.0: _fit_waking_bar()
		if ability and ability_id == "dash" and _grounded and not downed_pose and _roll_progress < 0.0 and _dash_has_blade():
			_fit_dash_edge(speed)
		if _staff_whirlwind:
			# Turn the finished pose before sampling its sockets. The feet
			# and hands travel together, never the camera or the attack sector.
			var follow := staff_whirlwind_progress()
			if follow > 0.0:
				var side := -1.0 if _right_variant == "diagonal_left" else 1.0
				var turn := Basis(Vector3.UP, side * TAU * smoothstep(0.0, 1.0, follow))
				_model.basis = turn * _model.basis
				_chest.transform = Transform3D(turn, Vector3.ZERO) * _chest.transform
		_update_hand_contacts()
		_wrap_melee_fingers()
		var right_hand := _bone_world(_arms[1][2])
		if _staff_shown():
			# A staff is gripped around its middle: the right hand sits just
			# below the shaft centre and the support hand above it.
			active_staff.global_transform = _weapon_socket(right_hand)
		else:
			var main_blade: Node3D = active_dagger if main_hand_kind == "dagger" else active_sword
			var mount := right_hand * _sword_grip
			if main_hand_kind == "sword" and sword_index == ItemPassives.AXE_INDEX:
				# The right sword socket points +X back toward the wrist. Turn
				# the single-edged model about its shaft, never the solved hand.
				mount.basis = Basis(-mount.basis.x,-mount.basis.y,mount.basis.z)
			main_blade.global_transform = mount
			if weapon == "dual" and active_off_weapon != null:
				active_off_weapon.global_transform = _bone_world(_arms[0][2]) * _sword_grip_left
		if active_focus != null:
			active_focus.global_transform = _bone_world(_arms[0][2]) * _sword_grip_left
	elif full_body or shield_equipped:
		if shield_equipped and _prop_fade < 1.0:
			_finish_kit_transition()
		_update_hand_contacts() # A shield or cast can have an empty main hand.
	elif held_off_id == "torch_hand" and _rest_weight > 0.0 and not _changing_kit:
		RestSidearms.apply(self, _rest_weight)
	_update_consumable_props()
	_sync_weapon_visibility()
	_rest_painted = _rest_weight > 0.0 and not _changing_kit

## The two-hander's held guard. The authored clip carries the stance, the plant
## and the breathing; the arms are solved here, because the socket hangs the
## sword off the main hand and a metre of blade across the chest is a metre of
## blade through the ribs. Both hands ride one hilt in front of the sternum, the
## blade stands up over the face and the flat is turned to the blow.
func _pose_two_hand_guard() -> void:
	var grip := _sword_grip
	var forward := _block_forward
	forward.y = 0.0
	if forward.length_squared() < 0.000001:
		forward = -global_basis.z
	forward = forward.normalized()
	var right := forward.cross(Vector3.UP).normalized()
	# A guard breathes: the hilt rises and drifts a centimetre over the loop and
	# the blade leans with it, so a held guard reads as weight held up rather
	# than a statue with a sword welded to its fist.
	var breath := sin(_motion_time*TAU/maxf(_clip_length("Sword_Block_Loop"),0.001))
	var pivot := (_bone_world(_arms[0][0]).origin+_bone_world(_arms[1][0]).origin)*0.5
	# The eye decides the height of the guard: looking up tilts the blade back over
	# the head and lifts the hilt with it, looking down drops the whole line toward
	# the knees. The tilt is a share of the eye's and not all of it, so the guard
	# stays a diagonal instead of flattening into a point.
	var tilt := -_block_pitch
	var blade := (Vector3.UP+forward*(GUARD_LEAN+GUARD_BREATH_LEAN*breath) \
		+right*GUARD_CANT).normalized()
	blade = blade.rotated(right,tilt*GUARD_PITCH_SHARE)
	pivot += Vector3.UP*(maxf(_block_pitch,0.0)*0.24)
	var wanted_lift := GUARD_HILT_LIFT+GUARD_BREATH*breath+maxf(_block_pitch,0.0)*0.16
	# `looking_at` puts the weapon's -Z on the blade and its +Y on the flat, and
	# the flat faces the same way the body is blocking.
	var blade_up := blade.cross(right).normalized()
	if blade_up.length_squared() < 0.000001:
		blade_up = forward
	var guard_frame := Basis.looking_at(blade,blade_up)
	# The flat still meets the blow; a slight roll sends the knuckles
	# forwards instead of folding them back over the raised wrist.
	var blade_basis := Basis(blade,0.74)*guard_frame
	var support_basis := (Basis(blade,-0.68)*guard_frame*_sword_grip_left.basis.inverse()).scaled_local(Vector3.ONE*_looks_height)
	# Where the support wrist sits once the main hand holds the hilt: fixed by the
	# blade frame, which lets the hilt be drawn into both arms' reach before
	# either arm is solved instead of after.
	var fore := (blade_basis*grip.basis.inverse()).scaled_local(Vector3.ONE*_looks_height)
	var rear := _rear_grip_depth()
	var support_shift := fore*grip.origin+blade_basis.z*(rear*_looks_height)-support_basis*_support_hold
	var right_shoulder := _bone_world(_arms[1][0]).origin
	var right_elbow := _bone_world(_arms[1][1]).origin
	var right_reach := right_shoulder.distance_to(right_elbow) \
		+right_elbow.distance_to(_bone_world(_arms[1][2]).origin)
	var left_shoulder := _bone_world(_arms[0][0]).origin
	var left_elbow := _bone_world(_arms[0][1]).origin
	var left_reach := left_shoulder.distance_to(left_elbow) \
		+left_elbow.distance_to(_bone_world(_arms[0][2]).origin)
	var wanted := pivot+(forward*GUARD_HILT_FORWARD+Vector3.UP*wanted_lift \
		+right*(0.10+GUARD_BREATH*0.6*breath))*_looks_height-fore*grip.origin
	var hilt := _two_hand_wrist_target(wanted,right_shoulder,right_reach*0.94,
		left_shoulder-support_shift,left_reach*0.94,forward)
	# Both elbows hang under the hilt and outside the ribs.
	_solve_limb(_arms[1],hilt,blade_basis*grip.basis.inverse(),
		(right*0.9+forward*0.25-Vector3.UP*0.75).normalized())
	var sword_hand := _bone_world(_arms[1][2])
	var handle := sword_hand*grip
	var support_target := handle*Vector3(0,0,rear) \
		- support_basis*_support_hold
	_solve_limb(_arms[0],support_target,support_basis,
		(-right*0.9+forward*0.25-Vector3.UP*0.75).normalized())

## A one-handed guard, solved from the eye. The authored clip has no idea where
## the crosshair is pointing and a wrist alone cannot lift a guard, so the hilt is
## placed in front of the sternum and the blade laid across the body: up and over
## toward the off shoulder, out in front, with the flat turned to the blow. Steel
## offered straight down the guard line reads as a thrust, not a block, and a blade
## laid flat across the chest cuts the owner. The eye still sets the height - a
## raised guard lays the blade back over the head, a dropped one puts the whole
## line at the legs.
func _pose_one_hand_guard() -> void:
	var forward := _block_forward
	forward.y = 0.0
	if forward.length_squared() < 0.000001:
		forward = -global_basis.z
	forward = forward.normalized()
	var right := forward.cross(Vector3.UP).normalized()
	var chest := _bone_world(_bones.spine_03).origin
	var dagger := weapon == "dagger"
	var across := DAGGER_GUARD_ACROSS if dagger else ONE_HAND_GUARD_ACROSS
	var lean := DAGGER_GUARD_LEAN if dagger else ONE_HAND_GUARD_LEAN
	var reach := DAGGER_GUARD_REACH if dagger else ONE_HAND_GUARD_REACH
	var blade := (Vector3.UP-right*across+forward*lean).normalized()
	blade = blade.rotated(right,-_block_pitch*GUARD_PITCH_SHARE)
	# The eye lifts or drops the hilt, but the fist keeps its distance: a guard
	# dropped against a low blow would otherwise swing the blade back through its
	# owner's own hip, so the whole line steps out as it comes down.
	var high := maxf(_block_pitch,0.0)
	var low := maxf(-_block_pitch,0.0)
	var lift := ONE_HAND_GUARD_LIFT+high*0.22-low*0.10
	var hilt := chest+forward*(reach+high*0.10+low*0.18) \
		+right*ONE_HAND_GUARD_SIDE+Vector3.UP*lift
	# The flat of the blade is what faces the blow, so the socket's +Y is the
	# guard's own forward pushed off the blade axis.
	var flat := forward-blade*forward.dot(blade)
	if flat.length_squared() < 0.0001:
		flat = Vector3.UP-blade*blade.y
	var palm := Basis.looking_at(blade,flat.normalized())*_sword_grip.basis.inverse()
	if _uses_paired_carry():
		palm = _bar_hand_basis(blade,1,hilt-_bone_world(_arms[1][0]).origin,right)
	_solve_limb(_arms[1],hilt,palm,
		(right*0.55-forward*0.20-Vector3.UP*0.80).normalized())

## Start a new transition only when a different kit action takes ownership.
func _begin_kit_transition(delta: float) -> void:
	var key := 0
	if shield_equipped:
		key = 10 + (1 if _blocking else (2 if phase == "ABILITY" else 0))
	elif _staff_shown():
		# All physical staff attacks leave from and regain the coupled carry.
		key = 20 + (1 if _blocking else (2 if is_ability() and ability_id != "spin_slash" else 0))
	elif phase.begins_with("T_"):
		# An instant launch takes over the carry just once. Only a hand that
		# actually posed a wind-up needs a second transition into the strike.
		key = 30 if phase in ["T_DRAW","T_HOLD"] or _release_draw == 0.0 else 31
	elif _blocking and _uses_paired_carry():
		key = 40 # Ease both into and out of the raised guard.
	var taking_rest := _rest_painted and not _changing_kit and weapon in ["sword","dagger","dual"] \
		and (is_melee() or _blocking or phase in ["T_DRAW", "T_RELEASE"])
	if key != _prop_tag or taking_rest:
		# Don't borrow a previous bow/sword pose for a completely unrelated
		# kit. The normal authored transition already handles that exchange.
		var acquire := taking_rest or (_prop_tag >= 0 and (key != 0 or _prop_tag >= 30))
		_wake_coupled = taking_rest and not phase.begins_with("T_") and (_staff_shown() or swings_two_handed())
		if _wake_coupled:
			_capture_waking_bar()
		_wake_throw = taking_rest and phase.begins_with("T_")
		if _wake_throw:
			# A throwing hand selects the loose tool socket, not the fitted
			# steel/slim wrap. Move the socket with the wrist, not on the press.
			var primary := blood_weapon_anchor("right")
			_wake_grips[1] = _bone_world(_arms[1][2]).affine_inverse()*primary.global_position
			if weapon == "dual":
				_wake_grips[0] = _bone_world(_arms[0][2]).affine_inverse()*active_off_weapon.global_position
		_prop_fade = 0.0 if acquire and ability_id != "fire_ray" else 1.0
		_prop_tag = key
		if _prop_fade == 0.0:
			_prop_start.resize(8)
			for side in 2:
				for joint in 3:
					var bone := _arms[side][joint]
					# The collar was protracted to reach the raised board. A
					# shoulder rotation relative to that collar alone still snaps
					# the elbow across the chest when the clip resets the collar.
					_prop_start[side*3+joint] = skeleton.get_bone_global_pose(bone).basis.get_rotation_quaternion() if joint==0 else skeleton.get_bone_pose_rotation(bone)
				var collar: int = _bones.clavicle_l if side==0 else _bones.clavicle_r
				_prop_start[6+side] = skeleton.get_bone_global_pose(collar).basis.get_rotation_quaternion()
			if shield_equipped:
				_board_from = active_shield.visible_basis()
				_board_from_y = _board_hold_y
	_prop_fade = minf(1.0,_prop_fade+delta/BLEND_SECONDS)
	if is_melee() and _prop_fade < 1.0:
		# A fast blade still reaches its ordinary contact pose on the paid tick.
		_prop_fade = maxf(_prop_fade,minf(1.0,_phase_time / maxf(0.001,minf(BLEND_SECONDS,_melee_window().x))))
	elif not _blocking:
		_wake_coupled = false
	if is_ability() or is_consuming():
		_prop_fade = maxf(_prop_fade, minf(1.0, _phase_time / BLEND_SECONDS))
	# When a packet replaces a 60 Hz advance, delta is zero but the host
	# has already advanced the throw. Read its actual phase clock rather
	# than holding the arm blend on every third frame and catching up later.
	if key==30 or key==31:
		var elapsed := _phase_time if phase!="T_RECOVER" else RELEASE_SECONDS+_phase_time
		_prop_fade = 1.0 if phase=="T_HOLD" else maxf(_prop_fade,minf(1.0,elapsed/BLEND_SECONDS))

func _capture_waking_bar() -> void:
	var staff := _staff_shown()
	var bar := active_staff.global_transform if staff else active_sword.global_transform
	if staff:
		bar.origin = bar * Vector3(0,0,-(float(STAFF_DATA[staff_index].length)*0.5+0.25))
	_wake_bar = global_transform.affine_inverse()*bar
	_wake_span = STAFF_SUPPORT_SPAN if staff else -_rear_grip_depth()
	for arm in 2:
		var palm := _bone_world(_arms[arm][2])
		_wake_palms[arm] = (global_basis.inverse()*palm.basis).orthonormalized()
		var station := bar.origin if arm == 1 else bar*Vector3(0,0,-_wake_span)
		_wake_grips[arm] = palm.affine_inverse()*station

## Both fists must stay on the same bar as it turns. Fading two independent
## arm rotations leaves the rear fist suspended between the two shaft lines.
func _fit_waking_bar() -> void:
	var w := smoothstep(0.0,1.0,_prop_fade)
	var from := global_transform*_wake_bar
	var right := _bone_world(_arms[1][2])
	var left := _bone_world(_arms[0][2])
	var goal := right*_sword_grip
	var axis := (-from.basis.z.normalized()).slerp(-goal.basis.z.normalized(),w).normalized()
	var station := from.origin.lerp(goal.origin,w)
	var scale_m := goal.basis.z.length()
	var goal_span := -(goal.affine_inverse()*(left*_sword_grip_left.origin)).z
	var span := lerpf(_wake_span,goal_span,w)*scale_m
	var staff := _staff_shown()
	var middle := float(STAFF_DATA[staff_index].length)*0.5+0.25 if staff else 0.0
	var limits := Vector2(-(middle+Staff.SHAFT_START) if staff else -_rear_grip_depth()-0.10,
		-float(active_staff.contact_tip_z)-middle if staff else -float(active_sword.contact_tip_z))*scale_m
	var clear := minf(1.0,minf(w,1.0-w)*8.0)
	station = RestLongarms._clear(station,axis,limits,head_hitbox_center(),0.29*scale_m,-global_basis.z,clear)
	# Interpolate banks about the shaft; share one axis, not one wrist frame.
	var rb := _waking_palm(1,right,_sword_grip,axis,w)
	var lb := _waking_palm(0,left,_sword_grip_left,axis,w)
	_sword_grip.origin = _wake_grips[1].lerp(_sword_grip.origin,w)
	_sword_grip_left.origin = _wake_grips[0].lerp(_sword_grip_left.origin,w)
	var wrist := station-rb*(_sword_grip.origin*scale_m)
	var shift := station+axis*span-lb*(_sword_grip_left.origin*scale_m)-wrist
	var rs := _bone_world(_arms[1][0]).origin
	var ls := _bone_world(_arms[0][0]).origin
	var re := _bone_world(_arms[1][1]).origin
	var le := _bone_world(_arms[0][1]).origin
	wrist = _two_hand_wrist_target(wrist,rs,rs.distance_to(re)+re.distance_to(right.origin)-0.001,
		ls-shift,ls.distance_to(le)+le.distance_to(left.origin)-0.001,-global_basis.z)
	_solve_limb(_arms[1],wrist,rb,_waking_pole(1,re-rs,w))
	_solve_limb(_arms[0],wrist+shift,lb,_waking_pole(0,le-ls,w))
	if staff:
		_digit_contact.wrap(0,MeleeGrip.STEEL,1.0-w)
		_digit_contact.wrap(1,MeleeGrip.STEEL,1.0-w)

func _waking_palm(arm: int, hand: Transform3D, grip: Transform3D, axis: Vector3, w: float) -> Basis:
	var palm := (global_basis*_wake_palms[arm]).orthonormalized().slerp(hand.basis.orthonormalized(),w)
	return Basis(_arc(-(palm*grip.basis).z.normalized(),axis))*palm

func _waking_pole(arm: int, goal: Vector3, w: float) -> Vector3:
	var carried := skeleton.global_basis*(_prop_start[arm*3]*skeleton.get_bone_pose_position(_arms[arm][1]))
	return carried.normalized().slerp(goal.normalized(),w)

func _finish_kit_transition() -> void:
	if _prop_fade >= 1.0 or _wake_coupled:
		return
	var weight := smoothstep(0.0,1.0,_prop_fade)
	if shield_equipped:
		# A buckler leads with the fist. The tower follows the shoulder.
		# Bring the arm and bar along the same arc; the physical guard still
		# answers on the press. Both curves meet the same end pose at rest.
		var heft := (Shield.RADIUS - float(active_shield.radius())) * 3.2
		weight += heft * weight * (1.0-weight)
	if _wake_throw:
		_sword_grip.origin = _wake_grips[1].lerp(_sword_grip.origin,weight)
		if weapon == "dual": _sword_grip_left.origin = _wake_grips[0].lerp(_sword_grip_left.origin,weight)
	for side in 2:
		var upper := _arms[side][0]
		var collar: int = _bones.clavicle_l if side==0 else _bones.clavicle_r
		var goal := skeleton.get_bone_global_pose(upper).basis.get_rotation_quaternion()
		var mount := skeleton.get_bone_global_pose(collar)
		mount.basis = Basis(_prop_start[6+side].slerp(mount.basis.get_rotation_quaternion(),weight)).scaled_local(mount.basis.get_scale())
		skeleton.set_bone_global_pose(collar,mount)
		var parent := skeleton.get_bone_global_pose(skeleton.get_bone_parent(upper)).basis.get_rotation_quaternion()
		skeleton.set_bone_pose_rotation(upper,parent.inverse()*_prop_start[side*3].slerp(goal,weight))
		for joint in range(1,3):
			var bone := _arms[side][joint]
			var to := skeleton.get_bone_pose_rotation(bone)
			skeleton.set_bone_pose_rotation(bone,_prop_start[side*3+joint].slerp(to,weight))
	if shield_equipped:
		# The actual blocker can be raised on the press. As the painted arm
		# gets there, keep the painted bar in its fingers, not at the end of
		# the blend's *requested* wrist. Only the mesh takes this offset.
		var hand := _bone_world(_arms[0][2])*_sword_grip_left
		var board := _board_from.slerp(_board_target.basis,weight)
		var bank := 4.0*weight*(1.0-weight)*(0.26-float(active_shield.radius())*0.38)
		board = board * Basis(Vector3.UP, bank if _blocking else -bank)
		var axis := -hand.basis.z.normalized()
		board = Basis(_arc(board.y,axis))*board
		# Slide from the balanced carry to the reachable part of the raised bar.
		_board_hold_y = lerpf(_board_from_y,_board_hold_y,weight)
		var center := hand.origin-board*Vector3(0,_board_hold_y,float(active_shield.grip_depth()))
		active_shield.present_offset(_board_target.affine_inverse()*Transform3D(board,center))


## In the overhead fireball the arm winds palm-down, past a half turn and
## back. Preserve the baked elbow, wrist, grip, gesture and muzzle exactly;
## share excessive pronation with the wrist instead of inverting the bracer.
func _relieve_staff_sling_roll() -> void:
	var bone := _arms[1][1]
	var rest := skeleton.get_bone_rest(bone).basis.orthonormalized()
	var pose := skeleton.get_bone_pose(bone)
	var arm := pose.basis.orthonormalized()
	var untwisted := Basis(_arc(rest.y,arm.y))*rest
	var residual := untwisted.transposed()*arm
	# Measure on the palm-down branch: +170 here is -190 in the continuous
	# overhand motion, not a request to whip back in the other direction.
	var roll := wrapf(atan2(residual.z.x,residual.x.x),-1.5*PI,0.5*PI)
	var give := maxf(0.0,-roll-deg_to_rad(105.0))*0.66
	if give <= 0.0:
		return
	var hand := _bone_world(_arms[1][2])
	pose.basis = (arm*Basis(Vector3.UP,give)).scaled_local(pose.basis.get_scale())
	skeleton.set_bone_pose(bone,pose)
	_set_bone_world(_arms[1][2],hand)

## A landed Whirlwind roll gets one turn in the unused recovery, even when
## several victims proc. Never replace a paid contact or a performed skill.
func show_staff_whirlwind() -> void:
	if _staff_shown() and has_melee("right") and _right_variant != "stab" and _roll_progress < 0.0:
		_staff_whirlwind = true

func staff_whirlwind_progress() -> float:
	if not _staff_whirlwind or not has_melee("right") or _roll_progress >= 0.0:
		return 0.0
	var end := _melee_window("right").y
	return clampf(inverse_lerp(end, _right_melee_duration, _right_melee_time), 0.0, 1.0)

static func _staff_extension(p: float) -> float:
	return smoothstep(0.0, 0.21, p) * (1.0 - smoothstep(0.77, 1.0, p))

## Spin Slash already turns the model once. Ride the rotating shoulder
## line, sweep low to high and draw the long end back in at the brake.
func _pose_staff_spin() -> void:
	var p := ability_progress()
	var across := (_bone_world(_arms[1][0]).origin - _bone_world(_arms[0][0]).origin).slide(Vector3.UP).normalized()
	var forward := Vector3.UP.cross(across)
	var drive := smoothstep(0.15, 0.73, p)
	var pivot := forward * 0.40 - across * 0.18 - Vector3.UP * lerpf(0.22, 0.09, drive)
	var axis := (-across + forward * 0.12 + Vector3.UP * lerpf(-0.19, 0.15, drive)).normalized()
	_grip_staff(pivot, axis, 0.28, _staff_extension(p), 0.38)

## The high blow leads with the heel. The return sits on the rear leg, then
## drives the head up from below. Both depart from the same two-hand guard.
## Turn the hips before the shoulders, and let the bar overtake both.
func _staff_sweep_timeline(p: float, side: float) -> Dictionary:
	var low := side < 0.0
	var load := smoothstep(0.0, 0.20 if low else 0.25, p)
	var hips := smoothstep(0.19 if low else 0.22, 0.46, p)
	var shoulders := smoothstep(0.26, 0.56 if low else 0.51, p)
	var drive := smoothstep(0.30 if low else 0.24, 0.55 if low else 0.48, p)
	var release := smoothstep(SWING_FOLLOW_END, 1.0, p)
	var chest := side * lerpf((-0.58 if low else -0.80) * load, 1.12, shoulders)
	var lean := lerpf(0.24, -0.04, drive) if low else lerpf(-0.04, 0.13, drive)
	var beat := WeaponMotion.beat(p, Vector2(SWING_LOAD_END, SWING_FOLLOW_END), 1.0)
	return {
		"load":load, "drive":drive, "release":release, "side":side,
		"cut":_swing_chain(p, SWING_CHAIN_BLADE), "beat":beat,
		"pelvis":side * lerpf(-0.46 * load, 0.55, hips), "chest":chest,
		"chest_pitch":lean, "head_yaw":-0.74 * chest, "head_pitch":-0.72 * lean * load,
		"clavicle":0.14,
		"forward_transfer":(0.12 if low else 0.07) * drive,
	}

func _pose_staff_sweep(swing: Dictionary) -> void:
	var side := float(swing.side)
	var low := side < 0.0
	var cut := float(swing.cut)
	var beat := float(swing.beat)
	var motion := WeaponMotion.sample(_melee_motion_keys("right"), beat)
	var weight := smoothstep(-1.0, -0.24, beat) * (1.0 - smoothstep(0.28, 1.0, beat))
	var collect := smoothstep(0.0, 0.82, beat)
	# A centre grip cannot swing like a sword: aiming the head straight out
	# from the sternum puts the other half through the ribs. Orbit the palms
	# on the OUTSIDE of the turn, with the shaft tangent to that orbit.
	var turn := lerpf(-0.38 if low else -0.61, 1.57 if low else 1.66, cut)
	turn = lerpf(turn, 0.0, collect)
	var outside := global_basis.x.normalized() * side
	var forward := -global_basis.z.normalized()
	var along := outside * cos(turn) + forward * sin(turn)
	var outward := forward * cos(turn) - outside * sin(turn)
	# The heel falls across the shoulder line and checks short. The low
	# return reaches farther, then rises into a diagonal guard on the pullback.
	var pitch := lerpf(-0.36, 0.12, cut) if low else lerpf(0.35, -0.21, cut)
	pitch = lerpf(pitch, side * -0.49, collect) + motion.w * 0.45
	if _staff_whirlwind:
		pitch *= 1.0 - _staff_extension(staff_whirlwind_progress())
	var axis := -side * (along * cos(pitch) + Vector3.UP * sin(pitch))
	var lift := lerpf(-0.34, -0.26, cut) if low else lerpf(0.025, -0.10, cut)
	var extension := lerpf(-0.05, 0.19 if low else 0.12, float(swing.drive))
	var offset := outward * (0.37 + 0.055 * sin(PI * cut) + motion.z) \
		+ along * (lerpf(extension, -0.06, collect) + motion.x) \
		+ Vector3.UP * (lerpf(lift, -0.14, collect) + motion.y)
	_grip_staff(offset, axis, (0.15 if low else 0.64) * (1.0 - cut), weight, STAFF_SWEEP_SPAN)

## The authored overhead supplies the weight transfer. Key the short clasp
## and the direction of the whole bar instead of rotating about a sword hilt.
func _pose_staff_overhead() -> void:
	var p := melee_progress_for("right")
	var window := _melee_window("right") / _right_melee_duration
	var load := smoothstep(0.09, 0.40, p) * (1.0 - smoothstep(window.y, 0.89, p))
	var fall := smoothstep(window.x - 0.045, window.y + 0.01, p)
	var take := smoothstep(0.0, 0.21, p) * (1.0 - smoothstep(0.77, 1.0, p))
	var right := global_basis.x.normalized()
	var forward := -global_basis.z.normalized()
	var guard := (-right * 0.94 + Vector3.UP * 0.32 + forward * 0.12).normalized()
	var elevation := lerpf(2.13, -0.42, fall)
	# Lead with the downward motion. Turning inward too early sweeps the
	# heel across the driving cuff while the arm is still extending.
	var close := fall * fall * fall
	var arc := forward * cos(elevation) + Vector3.UP * sin(elevation) + right * lerpf(0.22, -0.30, close)
	var axis := guard.slerp(arc.normalized(), load)
	var gather := forward * 0.41 - Vector3.UP * 0.23 - right * 0.04
	var reach := right * 0.21 + forward * lerpf(0.33, 0.36, fall) + Vector3.UP * lerpf(0.21, -0.09, fall)
	_grip_staff(gather.lerp(reach, load), axis, load * (1.0 - fall), take, STAFF_SUPPORT_SPAN)

## Close on the wood before extending either arm. The loose casting socket
## sits back by the wrist; rotating there drags the bar through the cuffs.
func _grip_staff(offset: Vector3, axis: Vector3, elbow: float, weight: float, span: float) -> void:
	var clasp := smoothstep(0.0, 0.24, weight)
	_sword_grip.origin = _tool_grip.lerp(MeleeGrip.socket_center(1, MeleeGrip.STEEL), clasp)
	_sword_grip_left.origin = _tool_grip_left.lerp(MeleeGrip.socket_center(0, MeleeGrip.STEEL), clasp)
	_seat_staff(offset, axis, elbow, weight, span)
	_digit_contact.wrap(1, MeleeGrip.STEEL, clasp)
	_digit_contact.wrap(0, MeleeGrip.STEEL, clasp)

func _pose_staff_thrust() -> void:
	var window := _melee_window("right")
	var drive := smoothstep(window.x,window.y,_right_melee_time)
	var weight := smoothstep(0.0,window.x,_right_melee_time) \
		*(1.0-smoothstep(window.y,_right_melee_duration,_right_melee_time))
	var shoulders := (_bone_world(_arms[0][0]).origin+_bone_world(_arms[1][0]).origin)*0.5
	var chamber := global_basis*Vector3(0.12,-0.14,-0.22)
	var axis := (_aim_point-shoulders-chamber*_looks_height).normalized()
	if axis.is_zero_approx():
		axis = -global_basis.z
	var beat := WeaponMotion.beat(_right_melee_time, window, _right_melee_duration)
	var motion := WeaponMotion.sample(_melee_motion_keys("right"), beat)
	chamber += global_basis * Vector3(motion.x, motion.y, -motion.z)
	axis = axis.rotated(global_basis.x, motion.w * 0.5)
	# Chamber on the aim line; extend *during* contact, not during the load.
	_seat_staff(chamber+axis*(0.32*drive),axis,drive,weight)

func _seat_staff(offset_from_shoulders: Vector3, axis: Vector3, drive: float, weight: float, support_span := 0.29) -> void:
	if weight < 1.0:
		_fit_staff_support()
		if weight <= 0.0:
			return
	var right := global_basis.x.normalized()
	var forward := -global_basis.z.normalized()
	var main := _bone_world(_arms[1][2])
	var support := _bone_world(_arms[0][2])
	var rs := _bone_world(_arms[1][0]).origin
	var ls := _bone_world(_arms[0][0]).origin
	var re := _bone_world(_arms[1][1]).origin
	var le := _bone_world(_arms[0][1]).origin
	var scale_m := main.basis.z.length()
	var centre := (rs+ls)*0.5+scale_m*offset_from_shoulders
	var span := lerpf(STAFF_SUPPORT_SPAN,support_span,weight)*scale_m
	var handle := main*_sword_grip
	var carry_axis := -handle.basis.z.normalized()
	var shaft := axis if weight >= 1.0 else carry_axis.slerp(axis,weight).normalized()
	var carry_centre := handle.origin-handle.basis.z*(0.5*STAFF_SUPPORT_SPAN)
	centre = carry_centre.lerp(centre,weight)
	if is_diagonal_swing("right") or _display_staff_spin:
		# The blended carry has its own angle, particularly over a running
		# stride. Keep the entire line outside the posed chest, not just the
		# two grip points. Bend the elbows in the turning shoulder frame.
		var normal := shaft.cross(Vector3.UP).normalized()
		var ribs := _bone_world(_bones.spine_03).origin
		var waist := _bone_world(_bones.spine_01).origin
		var depth := minf(normal.dot(centre-ribs), normal.dot(centre-waist))
		centre += normal * maxf(0.0, 0.32 * scale_m - depth)
		right = (rs-ls).slide(Vector3.UP).normalized()
	var rp := (re-rs).normalized().lerp((right-Vector3.UP*(1.0-drive)).normalized(),weight)
	var lp := (le-ls).normalized().lerp((-right*0.82-Vector3.UP*0.72).normalized(),weight)
	var front := shaft*(span*0.5)
	var r_basis := _staff_sweep_grasp(main,_sword_grip,rs,re,centre-front,shaft,rp,weight,1)
	if _display_staff_chop:
		# As the head comes down, the heel travels back along the driving
		# forearm. Roll the wrist and elbow under it together; the grip axis
		# and the hand stations are unchanged by this rotation.
		var p := melee_progress_for("right")
		var tuck := smoothstep(0.46, 0.55, p) * (1.0 - smoothstep(0.73, 0.86, p))
		if tuck > 0.0:
			# Keep the elbow out until the staff is nearly level. Folding
			# straight down while it is still upright traps the sleeve.
			var lower := smoothstep(0.535, 0.59, p)
			var under := (right * (1.0 - 0.72 * lower) - Vector3.UP * lower).slide(shaft).normalized()
			var wrist := (r_basis * (-_sword_grip.origin)).slide(shaft)
			r_basis = Basis(shaft, wrist.signed_angle_to(under, shaft) * tuck) * r_basis
			rp = rp.lerp(under, tuck)
	var l_basis := _staff_sweep_grasp(support,_sword_grip_left,ls,le,centre+front,shaft,lp,weight,0)
	var rear := centre-shaft*(span*0.5)-r_basis*(_sword_grip.origin*main.basis.get_scale())
	var lead := centre+shaft*(span*0.5)-l_basis*(_sword_grip_left.origin*support.basis.get_scale())
	var offset := lead-rear
	var rr := rs.distance_to(re)+re.distance_to(main.origin)
	var lr := ls.distance_to(le)+le.distance_to(support.origin)
	var reach := lerpf(1.0,0.94,weight)
	rear = _two_hand_wrist_target(rear,rs,rr*reach,ls-offset,lr*reach,forward)
	_solve_limb(_arms[1],rear,r_basis,rp)
	_solve_limb(_arms[0],rear+offset,l_basis,lp)

func _staff_sweep_grasp(hand: Transform3D, grip: Transform3D, shoulder: Vector3, elbow: Vector3,
		station: Vector3, shaft: Vector3, pole: Vector3, weight: float, arm: int) -> Basis:
	# A cylinder fixes the socket axis, not its bank. Estimate the bend plane
	# from the requested station and use the rotation *nearest a straight
	# wrist*. The final two-hand solve accounts for the actual socket offsets.
	var reach := station-shoulder
	var line := reach.normalized()
	var bend := pole.slide(line).normalized()
	var hinge := bend.cross(line).normalized()
	var a := shoulder.distance_to(elbow)
	var b := elbow.distance_to(hand.origin)
	var d := clampf(reach.length(),absf(a-b)+0.001,(a+b)*0.94)
	var along := (a*a-b*b+d*d)/(2.0*d)
	var ulna := (line*(d-along)-bend*sqrt(maxf(0.0,a*a-along*along))).normalized()
	var rest := Basis(hinge,ulna,hinge.cross(ulna))*_hand_rest_inverse[arm].transposed()
	# Fit two measured transverse axes. Give knuckle direction priority over
	# pronation (a round shaft is free to roll, not to fold the palm back).
	var socket := rest*grip.basis
	var x := (ulna*(2.0 if arm == 0 else -2.0)+shaft.cross(socket.y)).slide(shaft).normalized()
	var target := Basis(x,(-shaft).cross(x),-shaft)
	if weight < 1.0:
		var carry := (hand.basis*grip.basis).orthonormalized()
		var seated := Basis(_arc(-carry.z,shaft))*carry
		target = Basis(shaft,seated.x.signed_angle_to(target.x,shaft)*smoothstep(0.0,1.0,weight))*seated
	return target*grip.basis.inverse()

func _fit_staff_support() -> void:
	var hand := _bone_world(_arms[1][2])
	var handle := hand*_sword_grip
	var axis := -handle.basis.z.normalized()
	var support := _bone_world(_arms[0][2])
	var shoulder := _bone_world(_arms[0][0]).origin
	var elbow := _bone_world(_arms[0][1]).origin
	var span := STAFF_GUARD_SUPPORT if _blocking else STAFF_SUPPORT_SPAN
	var contact := handle.origin+axis*span*handle.basis.z.length()
	var approach := contact-elbow
	var basis := _bar_hand_basis(axis,0,approach,-global_basis.z)
	var offset := contact-hand.origin-basis.scaled_local(support.basis.get_scale())*_sword_grip_left.origin
	var primary := _bone_world(_arms[1][0]).origin
	var primary_elbow := _bone_world(_arms[1][1]).origin
	var right_reach := primary.distance_to(primary_elbow)+primary_elbow.distance_to(hand.origin)
	var left_reach := shoulder.distance_to(elbow)+elbow.distance_to(support.origin)
	var shared := _two_hand_wrist_target(hand.origin,primary,right_reach-0.004,
		shoulder-offset,left_reach-0.004,-global_basis.z)
	if shared.distance_squared_to(hand.origin) > 0.000001:
		_solve_limb(_arms[1],shared,hand.basis,primary_elbow-primary)
	_solve_limb(_arms[0],_bone_world(_arms[1][2]).origin+offset,basis,
		-global_basis.x*0.65-global_basis.z*0.25-Vector3.UP*0.40)

## Lay the shaft across the sternum, head over the off shoulder, butt clear
## of the hip. The eye sets its elevation; the actual shaft seats the support.
func _pose_staff_guard() -> void:
	var forward := _block_forward
	forward.y = 0.0
	if forward.length_squared() < 0.000001:
		forward = -global_basis.z
	forward = forward.normalized()
	var right := forward.cross(Vector3.UP).normalized()
	var chest := _bone_world(_bones.spine_03).origin
	var shaft := (Vector3.UP-right*STAFF_GUARD_ACROSS+forward*STAFF_GUARD_LEAN).normalized()
	shaft = shaft.rotated(right,-_block_pitch*GUARD_PITCH_SHARE)
	var high := maxf(_block_pitch,0.0)
	var low := maxf(-_block_pitch,0.0)
	var lift := STAFF_GUARD_LIFT+high*0.22-low*0.10
	var grip := chest+forward*(STAFF_GUARD_FORWARD+high*0.10+low*0.18) \
		+right*STAFF_GUARD_SIDE+Vector3.UP*lift
	var flat := forward-shaft*forward.dot(shaft)
	if flat.length_squared() < 0.0001:
		flat = right
	var basis := Basis.looking_at(shaft,flat.normalized())
	var wrist_basis := basis*_sword_grip.basis.inverse()
	_solve_limb(_arms[1],grip-wrist_basis.scaled_local(_bone_world(_arms[1][2]).basis.get_scale())*_sword_grip.origin,
		wrist_basis,(right*0.55-forward*0.20-Vector3.UP*0.80).normalized())

func _uses_paired_carry() -> bool:
	return weapon == "dual" and body_skin.is_empty() and (swing_weapon_class("left") in PAIRED_CARRY_CLASSES \
		or swing_weapon_class("right") in PAIRED_CARRY_CLASSES)

func _paired_carry_owns(hand: String) -> bool:
	if not has_melee(hand):
		return true
	var clock := _left_melee_time if hand == "left" else _right_melee_time
	return clock > maxf(SWING_SETTLE_END*melee_seconds(hand),_melee_window(hand).y)

## Each wrist rides its own shoulder. Keep the elbow behind the fist and the
## knuckles in the forearm's plane instead of rolling a fixed sword flat upright.
func _pose_paired_carry(arm: int, lead: float, delta: float) -> void:
	var chain := _arms[arm]
	var facing := Basis(Vector3.UP,_body_yaw)
	var forward := -facing.z
	var out := facing.x if arm == 1 else -facing.x
	var offset := out*0.13 + forward*(lerpf(0.24,0.08,_carry_blend)+lead*0.45) \
		- Vector3.UP*lerpf(0.30,0.40,_carry_blend)
	var wrist := _bone_world(chain[0]).origin + offset*_looks_height
	# Lower the longer points at a run without rolling either fist around
	# its hilt. Limit the pitch swing so the tips stay above the ground.
	var sword := swing_weapon_class("left" if arm == 0 else "right") == "sword"
	var lift := lerpf(1.05,-0.24 if sword else 0.15,_carry_blend) + lead*(0.8 if sword else 1.35)
	var axis := (forward + out*0.30 + Vector3.UP*lift).normalized()
	var palm := _bar_hand_basis(axis,arm,Vector3.DOWN,forward)
	_solve_limb(chain,wrist,palm,out*0.48-forward-Vector3.UP*0.45)
	# Collect the visible joints in parent space. Transporting the old edge
	# instead can leave a full swivel in the upper arm at the last swing key.
	# Spend only this step's share of the remaining return, including zero dt.
	var clock := _left_melee_time if arm == 0 else _right_melee_time
	if clock < 0.0:
		return
	var remaining := (_left_melee_duration if arm == 0 else _right_melee_duration)-clock
	if remaining > 0.000001:
		var w := delta/(remaining+delta)
		skeleton.set_bone_pose_rotation(chain[0],_upper_previous[arm].slerp(skeleton.get_bone_pose_rotation(chain[0]),w))
		skeleton.set_bone_pose_rotation(chain[1],_fore_previous[arm].slerp(skeleton.get_bone_pose_rotation(chain[1]),w))
		skeleton.set_bone_pose_rotation(chain[2],_edge_previous[arm].slerp(skeleton.get_bone_pose_rotation(chain[2]),w))

func _pose_dual_arms(moving: bool, paired_carry: bool) -> void:
	# Precision strikes extend the left hand along the crosshair. Diagonal
	# paths take over that arm after this neutral offhand solve. An inactive
	# right hand keeps its neutral local pose instead of copying a left stab.
	# Keep the authored tucked roll arms intact.
	if _roll_progress >= 0.0:
		return
	var left_melee := _left_melee_time >= 0.0
	var right_melee := _right_melee_time >= 0.0
	var restore_right := left_melee and not right_melee
	if left_melee and not is_diagonal_swing("left"):
		var shoulder_l := _bone_world(_arms[0][0]).origin
		var offset := _aim_point-shoulder_l
		var direction := -global_basis.z
		if offset.length_squared() > 0.1225:
			direction = offset.normalized()
		var up := Vector3.UP
		if absf(direction.dot(up)) > 0.98:
			up = global_basis.x
		var aim_basis := Basis.looking_at(direction,up)
		var elbow := _bone_world(_arms[0][1]).origin
		var arm_reach := shoulder_l.distance_to(elbow)+elbow.distance_to(_bone_world(_arms[0][2]).origin)
		var aim_along := 0.35
		if offset.length_squared() > 0.1225:
			aim_along = maxf(0.10,offset.length()-float(_off_profile().length)-0.09)
		var extended := shoulder_l+direction*minf(aim_along,arm_reach-0.01)
		var window := _melee_window("left")
		# Scale all four beats with the real swing. The old fixed 60 ms
		# approach could finish the poke *before* the active window opened.
		var extend := smoothstep(window.x*0.55,lerpf(window.x,window.y,0.78),_left_melee_time)
		var retract := smoothstep(window.y,_left_melee_duration,_left_melee_time)
		var strike := extend*(1.0-retract)
		# Draw the elbow back from guard, drive to the same strike point, then
		# settle the steel back to guard instead of holding an aimed wrist.
		var chamber := smoothstep(0.0,window.x*0.60,_left_melee_time)*(1.0-extend)
		var guard := shoulder_l+skeleton.global_basis*_offhand_offset
		var guard_basis := skeleton.global_basis*_offhand_weapon_basis
		var pole := skeleton.global_basis*_offhand_pole
		if paired_carry and _swing_start_valid[0]:
			# Start the offhand thrust in the actual paired grasp. Replacing
			# it with the low dagger pose on press flips the elbow and wrist.
			var start := global_transform*_swing_start_hand[0]
			guard = start.origin
			guard_basis = start.basis*_sword_grip_left.basis
			var initial := to_global(_swing_start_elbow[0])-shoulder_l
			pole = initial.normalized().slerp(pole.normalized(),strike)
		var target := guard.lerp(extended,strike)-direction*(0.07*chamber)
		var socket := _turn_toward(guard_basis,aim_basis,strike)
		var beat := WeaponMotion.beat(_left_melee_time, window, _left_melee_duration)
		var motion := WeaponMotion.sample(_melee_motion_keys("left"), beat)
		target += global_basis * Vector3(-motion.x, motion.y, -motion.z) * _looks_height
		socket = Basis(global_basis.x, motion.w) * socket
		socket = Basis(direction,_anatomical_roll(direction,socket*_sword_grip_left.basis.inverse(),
			target-elbow)*strike)*socket
		_solve_limb(_arms[0],target,socket*_sword_grip_left.basis.inverse(),pole)
		if restore_right:
			for bone: int in _neutral_right_arm:
				skeleton.set_bone_pose(bone,_neutral_right_arm[bone])
	else:
		var shoulder := skeleton.get_bone_global_pose(_arms[0][0])
		var target_skel := shoulder.origin+_offhand_offset.lerp(OFFHAND_RUN_OFFSET,_carry_blend)
		# The off arm runs too: it counter-swings against the sword hand's own
		# authored swing, so a jog reads as a body working and not as one arm
		# carrying a weight beside a body that is moving on its own.
		if moving:
			var drive := skeleton.get_bone_global_pose(_arms[1][2]).origin \
				-skeleton.get_bone_global_pose(_arms[1][0]).origin
			target_skel += Vector3(0.0,0.0,clampf(-drive.z*0.9,-0.14,0.14))
		_solve_limb(_arms[0],skeleton.global_transform*target_skel,
			skeleton.global_basis*_offhand_weapon_basis*_sword_grip_left.basis.inverse(),
			skeleton.global_basis*_offhand_pole)
		if restore_right:
			for bone: int in _neutral_right_arm:
				skeleton.set_bone_pose(bone,_neutral_right_arm[bone])

func _apply_crouch(lower_only: bool, preserve_strike: bool) -> void:
	# Authored crouch steps replace standing strides; aim and sword grips keep their upper-body pose.
	if not preserve_strike:
		if lower_only:
			for bone in _leg_bones:
				skeleton.set_bone_pose(bone,skeleton.get_bone_pose(bone).interpolate_with(_crouch_pose[bone],_crouch_amount))
		else:
			for bone in _bone_count:
				skeleton.set_bone_pose(bone,skeleton.get_bone_pose(bone).interpolate_with(_crouch_pose[bone],_crouch_amount))
	var left := _bone_world(_legs[0][2])
	var right := _bone_world(_legs[1][2])
	var pelvis := _bone_world(_bones.pelvis)
	# A crouch-legal keyed shot/cast lowers its hips under the capsule but
	# bends onto its OWN heels rather than replacing its hips and boots.
	var drop := _crouch_lowering * _looks_height
	if preserve_strike:
		drop = clampf(pelvis.origin.y - global_position.y - 0.24 * _looks_height, 0.0, 0.58 * _looks_height)
	pelvis.origin.y -= drop * _crouch_amount
	_set_bone_world(_bones.pelvis,pelvis)
	_solve_limb(_legs[0],left.origin,left.basis)
	_solve_limb(_legs[1],right.origin,right.basis)

func _absorb_moving_landing() -> void:
	# Keep the incoming stride and both ankle targets; the knees, not the
	# root or the soles, absorb the landing and return to extension.
	var left := _bone_world(_legs[0][2])
	var right := _bone_world(_legs[1][2])
	var pelvis := _bone_world(_bones.pelvis)
	pelvis.origin.y -= 0.085*_looks_height*sin(PI*_landing_weight)
	_set_bone_world(_bones.pelvis,pelvis)
	_solve_limb(_legs[0],left.origin,left.basis)
	_solve_limb(_legs[1],right.origin,right.basis)

func _blend_slide_exit(sliding: bool, delta: float) -> void:
	# The slide is solved IK, not a clip. Cache only its folded legs, before
	# terrain, for the first airborne/standing frames after a hard cancel.
	if sliding and _slide_weight > 0.0 and _crouch_amount > 0.0:
		if _slide_exit_pose.is_empty():
			_slide_exit_pose.resize(_leg_bones.size())
		for i in _leg_bones.size():
			_slide_exit_pose[i] = skeleton.get_bone_pose(_leg_bones[i])
		_slide_exit_left = BLEND_SECONDS*_slide_weight*_crouch_amount
	elif _slide_exit_left > 0.0:
		_slide_exit_left = maxf(0.0,_slide_exit_left-delta) if _roll_progress < 0.0 else 0.0
		var keep := smoothstep(0.0,BLEND_SECONDS,_slide_exit_left)
		for i in _leg_bones.size():
			var bone := _leg_bones[i]
			skeleton.set_bone_pose(bone,skeleton.get_bone_pose(bone).interpolate_with(_slide_exit_pose[i],keep))

func _apply_slide_pose(lower_only: bool) -> void:
	# Slide offsets are measured against the imported leg chains. Only fixed-length
	# limb rotations follow the targets; the actor owns the physical crouch.
	var weight := smoothstep(0.0,1.0,_slide_weight)*_crouch_amount
	if weight <= 0.0:
		return
	var stance := Basis(Vector3.UP,atan2(-_slide_direction.x,-_slide_direction.z))
	var spine := _bone_world(_bones.spine_01)
	var pelvis := _bone_world(_bones.pelvis)
	var travel := atan2(-_slide_direction.x,-_slide_direction.z)-global_rotation.y-_archery_stance_yaw()*_archery_weight()
	pelvis.basis = Basis(Vector3.UP,wrapf(travel,-PI,PI)*weight)*pelvis.basis
	var leg_length := (_leg_lengths.x+_leg_lengths.y)*0.5*_looks_height
	pelvis.origin += (stance.z*0.08-Vector3.UP*0.08)*leg_length*weight
	_set_bone_world(_bones.pelvis,pelvis)
	var corrected_spine := _bone_world(_bones.spine_01)
	# Keep action/guard orientation and both grips intact; ready stance leans back
	# slightly over the tucked trailing knee instead of pitching the whole mesh.
	corrected_spine.basis = spine.basis if lower_only else Basis(stance.x,0.16*weight)*spine.basis
	_set_bone_world(_bones.spine_01,corrected_spine)
	for side in 2:
		var sign_x := -1.0 if side == 0 else 1.0
		var foot := _bone_world(_legs[side][2])
		var reach := 0.70 if side == 0 else -0.22
		var target := global_position+stance*Vector3(sign_x*0.19*_leg_lengths[side],_foot_height[side],-reach*_leg_lengths[side])*_looks_height
		var rest_basis := stance*Basis(Vector3.UP,PI)*skeleton.get_bone_global_rest(_legs[side][2]).basis
		if side == 0:
			rest_basis = Basis(stance.x,0.14)*rest_basis
		var pole := stance*Vector3(sign_x*0.18,0.25,-1.0)
		_solve_limb(_legs[side],foot.origin.lerp(target,weight),_turn_toward(foot.basis,rest_basis,weight),pole)

## The one-handed return comes out of a low pocket and climbs to the
## opposite cheek. The two-handed hew has its own keyed clasp and stance.
func _return_timeline() -> Dictionary:
	var p := melee_progress_for("right")
	var load := smoothstep(0.0,TECHNIQUE_WINDOW.x*0.88,p)
	var drive := smoothstep(TECHNIQUE_WINDOW.x,TECHNIQUE_WINDOW.y,p)
	var follow := smoothstep(TECHNIQUE_WINDOW.y,TECHNIQUE_FINISH,p)
	var recovery := smoothstep(TECHNIQUE_FINISH,1.0,p)
	var wrist := _bezier(Vector3(0.22,-0.34,0.11),Vector3(0.14,-0.25,0.60),Vector3(-0.19,0.16,0.32),drive)
	wrist += Vector3(-0.04,0.03,-0.08)*follow
	var blade_yaw := lerpf(1.52,-0.78,drive)-0.28*follow
	var blade_pitch := lerpf(-0.60,0.78,drive)+0.10*follow
	wrist *= _looks_height
	var hips := -lerpf(0.32*load,-0.27,smoothstep(0.28,0.59,p))
	var chest := -lerpf(0.62*load,-0.54,smoothstep(0.30,0.64,p))
	var lean := lerpf(0.22*load,-0.07,drive)
	return {"load":load,"drive":drive,"cut":drive,"release":recovery,
		"pelvis":hips,"chest":chest,"chest_pitch":lean,"clavicle":0.18,
		"head_yaw":-chest*0.62,"head_pitch":lean*0.72,"side":1.0,"cross_body":false,
		"yaw":PI*0.5,"radius":wrist.x,"fwd":wrist.z,"up":wrist.y,
		"blade_yaw":blade_yaw,"blade_pitch":blade_pitch}

func _diagonal_swing_timeline(hand: String) -> Dictionary:
	var duration := melee_seconds(hand)
	var time := _left_melee_time if hand == "left" else _right_melee_time
	var progress := clampf(time/maxf(duration,0.001),0.0,1.0)
	var side := 1.0 if melee_variant(hand) == "diagonal_right" else -1.0
	if _staff_shown():
		return _staff_sweep_timeline(progress, side)
	var size := off_weapon_index if hand == "left" else sword_index
	var dagger := off_weapon_kind != "sword" if hand == "left" else main_hand_kind == "dagger"
	var spec: Dictionary = DIAGONAL_BLADE[
		0 if dagger else (4 if size in [8, 9] else clampi(size, 0, DIAGONAL_BLADE.size() - 1))]
	# Every joint runs the same strike curve on its own clock offset, so the
	# coil unwinds from the ground up and the blade arrives last.
	var load := smoothstep(0.0,SWING_LOAD_END*0.92,progress)
	var pelvis := _swing_chain(progress,SWING_CHAIN_PELVIS)
	var chest := _swing_chain(progress,SWING_CHAIN_CHEST)
	var clavicle := _swing_chain(progress,SWING_CHAIN_CLAVICLE)
	var drive := _swing_drive(progress)
	var blade_drive := _swing_chain(progress,SWING_CHAIN_BLADE)
	var recover := smoothstep(SWING_SETTLE_END,1.0,progress)
	# Momentum is absorbed at the end of the arc: the blade rebounds a few
	# degrees and settles instead of stopping dead at the centre line.
	var cushion := 0.0
	if progress > SWING_FOLLOW_END and progress < SWING_SETTLE_END:
		cushion = sin((progress-SWING_FOLLOW_END)/(SWING_SETTLE_END-SWING_FOLLOW_END)*PI)
	var cross_body := (side < 0.0) == (hand == "right")
	var fwd_load := float(spec.fwd_load)+0.12*cushion
	var up_load := float(spec.up_load)
	var blade_load := float(spec.blade_load)
	if cross_body:
		# A backhand chamber crosses the chest, so it is pulled back and cocked
		# harder: the blade passes over the far shoulder instead of through the
		# face, and the shoulder girdle's own turn does not drag it forward.
		fwd_load -= 0.10
		up_load += 0.04
		blade_load += 0.22
	if hand == "left" and weapon == "dual" and not dagger:
		# A full-length offhand blade needs room to pass the outside shoulder
		# on the way forward; don't start the return with its tip over the ribs.
		blade_load += 0.13
	# The crossed wrist clears the opposite shoulder elbow-first. Take a
	# broader path around the ribs rather than pulling the point through
	# before the knuckles have rounded the chest.
	var hilt_drive := drive + (0.40 * drive * (1.0 - drive) if cross_body else 0.0)
	var hand_yaw := side*lerpf(lerpf(0.25,float(spec.yaw_load),load),-float(spec.yaw_cross),hilt_drive)
	# The blade holds the cocked aim through the load: how the weapon travels
	# there is the arm path's business, so the tip never sweeps forward first.
	var blade_yaw := side*lerpf(blade_load,-(float(spec.blade_cross)+0.10*cushion),blade_drive)
	if hand == "left" and weapon == "dual" and not dagger:
		# The offhand works from the nearer side of the ribs. Finish on a
		# forward diagonal, not a side-on bar disappearing behind the hips.
		blade_yaw += side * 0.12 * blade_drive
	# The chest finishes the strike turned past the target with the leading
	# shoulder forward; the hips are already through by then.
	var pelvis_yaw := -side*lerpf(float(spec.pelvis_load)*load,-float(spec.pelvis_cross),pelvis)
	var chest_yaw := -side*lerpf(float(spec.chest_load)*load,-float(spec.chest_cross),chest)
	if cross_body and hand == "right" and swings_two_handed():
		# Bring the guard past the face with the shoulders still open. Coiling
		# early takes the off shoulder away from its own wrist-reach sphere.
		chest_yaw *= smoothstep(0.50,1.0,load)
	var chest_pitch := lerpf(float(spec.lean_load),float(spec.lean_cross),chest)-0.05*cushion
	var wrist_forward := lerpf(fwd_load,float(spec.fwd_cross),hilt_drive)
	var wrist_up := lerpf(up_load,float(spec.up_cross),drive)
	var tip_pitch := lerpf(float(spec.tip_load),float(spec.tip_down),blade_drive)
	var forward_transfer := 0.0
	if hand == "right" and is_one_hand_shortsword():
		# Reach out from the loaded shoulder and slice across the torso. The
		# point levels out through contact; the fist doesn't scoop past the hip.
		wrist_forward += 0.22 * 4.0 * hilt_drive * (1.0 - hilt_drive)
		wrist_up = lerpf(up_load, -0.12, drive)
		tip_pitch = lerpf(0.48, -0.08, blade_drive * (2.0 - blade_drive))
		# At melee distance the aim height is a contact height. Keep the high
		# chamber, then reach down with the shoulder, wrist and point together.
		# A distant patch of ground under the reticle is not a low opponent.
		var focus := (_aim_point - global_position) / _looks_height
		var distance := Vector2(focus.x, focus.z).length()
		var nearby := 1.0 - smoothstep(2.4, 4.0, distance)
		var drop := clampf(1.30 - focus.y, 0.0, 1.12) * nearby * smoothstep(0.0, 0.36, blade_drive)
		# A distant low body needs the edge projected forward, not the same
		# steep angle as a body at the feet. Reach from the planted lead leg.
		forward_transfer = 0.22 * drop * smoothstep(0.7, 1.8, distance)
		chest_pitch += 0.34 * drop
		wrist_up -= 0.50 * drop
		tip_pitch -= atan2(drop, maxf(distance - 0.20, 0.60))
	# Separate the shoulder's gather from the delayed rotation of the grip.
	# Both settle onto the unmodified paid path before its first sample.
	var beat := WeaponMotion.beat(progress, Vector2(SWING_LOAD_END, SWING_FOLLOW_END), 1.0)
	var motion := Vector4.ZERO
	var drag := 0.0
	if beat != 0.0:
		var keys := _melee_motion_keys(hand)
		var rhythm: Vector4 = keys[WeaponMotion.RHYTHM]
		motion = WeaponMotion.sample(keys, beat)
		var u := beat + 1.0 if beat < 0.0 else beat
		drag = -signf(beat) * rhythm.w * WeaponMotion.envelope(WeaponMotion.phrase(u, -rhythm.w))
		if weapon != "dual":
			var coil := signf(beat) * WeaponMotion.envelope(u)
			chest_yaw += side * deg_to_rad(rhythm.z) * coil * (0.35 if cross_body else 0.8)
			chest_pitch -= motion.y * 0.55
	return {
		"load":load, "drive":drive, "cut":blade_drive, "release":recover,
		"motion":motion, "drag":drag,
		# The gather and first part of the descent share an exterior lane. Fade
		# it on the hilt clock, not on the lagging edge or the recovery clock.
		"chamber":smoothstep(0.0,0.25,load)*(1.0-smoothstep(0.24,0.72,drive)),
		"pelvis":pelvis_yaw, "chest":chest_yaw, "chest_pitch":chest_pitch,
		"forward_transfer":forward_transfer,
		"clavicle":float(spec.clavicle),
		"head_yaw":-chest_yaw*0.62, "head_pitch":chest_pitch*0.72,
		"yaw":hand_yaw,
		"radius":lerpf(float(spec.rad_load),float(spec.rad_cross),drive),
		"fwd":wrist_forward, "up":wrist_up+0.05*cushion,
		"side":side, "cross_body":cross_body, "blade_yaw":blade_yaw,
		"blade_pitch":tip_pitch+0.12*cushion,
	}

func _can_plant_strike() -> bool:
	return _grounded and _velocity.length_squared() < 0.01 and _crouch_amount < 0.01 \
		and _slide_weight < 0.01 and _roll_progress < 0.0 and _step_progress < 0.0

func _capture_strike_stance() -> void:
	if _swing_stance_valid:
		return
	for side in 2:
		_swing_stance[side] = _bone_world(_legs[side][2])
		_swing_ball[side] = _bone_world(_leg_bones[5 * side + 3])
	var across := _swing_stance[1].origin - _swing_stance[0].origin
	_swing_rear = 1 if across.dot(global_basis.z) > 0.0 else 0
	_swing_stance_offset = _bone_world(_bones.pelvis).origin - (_swing_stance[0].origin + _swing_stance[1].origin) * 0.5
	_swing_stance_valid = true

## Solve from the captured foot frames, never the previous corrected sample.
## The rear foot has two joints: the heel lifts around the ball while the
## ball keeps the front tread down. Yaw pivots about that patch of leather.
func _drive_strike_stance(load: float, drive: float, release: float, yaw: float, amplitude: float, forward_transfer := 0.0) -> void:
	var weight := load * (1.0 - release)
	if weight <= 0.0:
		return
	var rear := _swing_stance[_swing_rear].origin
	var lead := _swing_stance[1 - _swing_rear].origin
	var transfer := (lead - rear).slide(Vector3.UP).normalized()
	var pelvis := _bone_world(_bones.pelvis)
	var unshifted := pelvis.origin
	# Cock over the back leg, then go through AND down toward the front knee.
	var travel := transfer * lerpf(-0.074, 0.106, drive) - global_basis.z * (0.035 * drive + forward_transfer)
	var rear_height := 0.024
	if _staff_shown() and is_diagonal_swing("right"):
		rear_height = -0.156 if _right_variant == "diagonal_left" else -0.031
	travel.y = lerpf(rear_height, -0.132, drive) - 0.30 * forward_transfer
	pelvis.origin += travel * weight * amplitude * _looks_height
	var turn := Basis(Vector3.UP, yaw)
	pelvis.basis = turn * pelvis.basis
	_set_bone_world(_bones.pelvis, pelvis)
	var forward_pole := global_basis * Vector3(0.0, 0.2, -1.0)
	# During the handoff target the actual carry boots, not a copy already
	# dragged through the floor by this frame's procedural pelvis turn.
	var undo := Transform3D(turn.transposed(), unshifted - turn.transposed() * pelvis.origin)
	for side in 2:
		var foot := _swing_stance[side]
		var ball := _swing_ball[side]
		if side == _swing_rear:
			var toe := (ball.origin - foot.origin).slide(Vector3.UP).normalized()
			if toe.is_zero_approx():
				toe = -global_basis.z
			var tread := ball * Vector3(-0.062 if side == 0 else 0.062, 0.048, -0.018)
			var swivel := Basis(Vector3.UP, yaw * 0.84)
			var heel := Basis(toe.cross(Vector3.UP), -lerpf(0.10, 0.58, drive) * weight * amplitude)
			foot.origin = tread + swivel * (ball.origin - tread + heel * (foot.origin - ball.origin))
			foot.basis = swivel * heel * foot.basis
			ball.basis = swivel * ball.basis
		var ball_bone := _leg_bones[5 * side + 3]
		if release > 0.0:
			foot = foot.interpolate_with(undo * _bone_world(_legs[side][2]), release)
			ball.basis = _turn_toward(ball.basis, undo.basis * _bone_world(ball_bone).basis, release)
		var pole := (_bone_world(_legs[side][1]).origin - _bone_world(_legs[side][0]).origin).normalized()
		pole = pole.lerp(forward_pole, weight)
		_solve_limb(_legs[side], foot.origin, foot.basis, pole)
		ball.origin = _bone_world(ball_bone).origin # Retain bind length even at the reach limit.
		_set_bone_world(ball_bone, ball)

func _apply_melee_swing_path(hand: String, swing: Dictionary) -> void:
	var fade := 1.0-float(swing.release)
	var pelvis_yaw := float(swing.pelvis)*fade
	var chest_yaw := float(swing.chest)*fade
	var pitch := float(swing.chest_pitch)*fade
	if absf(pelvis_yaw)+absf(chest_yaw)+absf(pitch) <= 0.0001:
		return
	# The hips lead, the chest follows, the shoulder drags behind the chest.
	# A planted, stationary actor can rotate the pelvis and re-solve the feet.
	# While locomotion, crouch or a slide owns the lower body, lock the pelvis
	# and move the whole coil into the spine and clavicle.
	var stationary := _can_plant_strike()
	var spine_yaw := chest_yaw
	if stationary and _display_diagonal != POSE_RETURN:
		_capture_strike_stance()
		_drive_strike_stance(float(swing.load), float(swing.drive), float(swing.release), pelvis_yaw,
			1.0, float(swing.get("forward_transfer", 0.0)))
		pitch += lerpf(-0.045, 0.125, float(swing.drive)) * float(swing.load) * fade
	elif stationary:
		_capture_strike_stance()
		var pelvis := _bone_world(_bones.pelvis)
		pelvis.basis = Basis(Vector3.UP,pelvis_yaw)*pelvis.basis
		# Keep both plants under the rising precision stroke.
		var anchor := (_swing_stance[0].origin+_swing_stance[1].origin)*0.5+_swing_stance_offset
		var shift := (pelvis.origin-anchor).slide(Vector3.UP).limit_length(0.08)
		var sink := 1.0-float(swing.drive)
		pelvis.origin = Vector3(anchor.x,pelvis.origin.y,anchor.z)+shift
		pelvis.origin.y -= 0.07*_looks_height*float(swing.load)*sink*fade
		_set_bone_world(_bones.pelvis,pelvis)
		var stance_pole := global_basis*Vector3(0.0,0.2,-1.0)
		for side in 2:
			_solve_limb(_legs[side],_swing_stance[side].origin,_swing_stance[side].basis,stance_pole)
	else:
		_swing_stance_valid = false # Don't reacquire stale world plants after running or jumping.
		if not _staff_shown(): # Staff shoulders already follow the whole orbit.
			spine_yaw += pelvis_yaw
	# Rebuild the torso in the character frame independently of the hips:
	# the shoulder winds back, then the chest drives over the leading leg.
	var up := Vector3.UP
	var sideways := global_basis.x
	var rest := skeleton.global_transform
	for share in [[_bones.spine_01,0.34],[_bones.spine_02,0.68],[_bones.spine_03,1.0]]:
		var pose := _bone_world(int(share[0]))
		var rest_basis := (rest*skeleton.get_bone_global_rest(int(share[0]))).basis
		# Positive pitch leans the chest forward, i.e. a negative turn about the
		# character's own right axis.
		var strike_basis := Basis(up,spine_yaw*float(share[1])) \
			* Basis(sideways,-pitch*float(share[1])) * rest_basis
		if stationary or _display_diagonal == POSE_RETURN or _staff_shown() or (body_skin.is_empty() and not swings_two_handed()):
			# Leave and regain the exact carry orientation, including its lean.
			pose.basis = _turn_toward(pose.basis,strike_basis,minf(float(swing.load),fade))
		else:
			pose.basis = strike_basis
		_set_bone_world(int(share[0]),pose)
	# The striking clavicle carries the shoulder farther into the swing without
	# moving the whole chest. It is re-solved with the arm afterwards.
	var clavicle_bone: int = _bones.clavicle_l if hand == "left" else _bones.clavicle_r
	var clavicle := _bone_world(clavicle_bone)
	clavicle.basis = Basis(up,spine_yaw*float(swing.clavicle)*0.35)*clavicle.basis
	_set_bone_world(clavicle_bone,clavicle)
	# The gaze stays on the target: the head gives back most of the chest yaw
	# and of the strike's pitch, so the wind-up reads as a coil without the
	# character staring at the ground through the cut.
	var head := _bone_world(_bones.Head)
	head.basis = Basis(up,float(swing.head_yaw)*fade) \
		* Basis(sideways,-float(swing.head_pitch)*fade) * head.basis
	_set_bone_world(_bones.Head,head)

## Roll about the steel, not about the wrist. With the flat held horizontal
## throughout a forehand, the knuckles point back toward the elbow at both
## ends of the arc. Cock thumb-up and turn the knuckles over at the low finish.
## A backhand already crosses the chest and needs much less turnover.
func _cut_bank(cross_body: bool, drive: float) -> float:
	return deg_to_rad(lerpf(-50.0,-28.0,drive) if cross_body else lerpf(105.0,-133.0,drive))

## The exact worn frames at both ends of a loose blade's recovery. Release
## contact IK once the paid cut is over: forcing the forearm to keep chasing
## the backward-travelling shaft on the way down winds it through the wrist.
func _read_short_arm(frames: Array[Quaternion]) -> void:
	frames.resize(3)
	var arm := _arms[1]
	frames[0] = skeleton.get_bone_global_pose(arm[0]).basis.get_rotation_quaternion()
	frames[1] = skeleton.get_bone_pose_rotation(arm[1])
	frames[2] = skeleton.get_bone_pose_rotation(arm[2])

func _return_short_arm() -> void:
	var arm := _arms[1]
	var parent := skeleton.get_bone_global_pose(skeleton.get_bone_parent(arm[0])).basis.get_rotation_quaternion()
	var rhythm: Vector4 = _melee_motion_keys("right")[WeaponMotion.RHYTHM]
	for i in 3:
		# Collect elbow first and let the wrist finish the old arc. Keep
		# interpolating the captured joints, never feed them back into IK.
		var u := WeaponMotion.phrase(_short_return, rhythm.y + (1 - i) * rhythm.w * 0.55)
		var turn := _short_follow_frame[i].slerp(_short_carry_frame[i], u)
		skeleton.set_bone_pose_rotation(arm[i], parent.inverse() * turn if i == 0 else turn)

func _mark_blade_carry(arm: int) -> void:
	if arm == 1:
		_staff_whirlwind = false
		_staff_clear_time = 0.0
		_staff_contact_time = -1.0
	if not _built or _staff_shown():
		_swing_start_valid[arm] = false
		return
	if arm == 1:
		_short_follow_frame.clear()
		if weapon in ["sword", "dagger", "dual"] and body_skin.is_empty() and not swings_two_handed():
			if not _rest_painted or _short_carry_frame.is_empty():
				_read_short_arm(_short_carry_frame)
		else:
			_short_carry_frame.clear()
		_swing_support_depth = -1.0
		if swings_two_handed():
			var carry := _bone_world(_arms[1][2])*_sword_grip
			var left := _bone_world(_arms[0][2])
			var hold := carry.affine_inverse()*(left*_support_hold)
			if Vector2(hold.x,hold.y).length() < 0.035 and hold.z > 0.07:
				_swing_support_depth = hold.z
				_swing_support_roll = (carry.basis.inverse()*left.basis).orthonormalized()
	# A stab (and a coupled diagonal) retraces this frame at recovery too.
	# On wake the kit fade supplies the low departure; retain the alert frame
	# cached when this body began to relax, even on partial-rest input.
	if not _rest_painted or not _swing_start_valid[arm]:
		_cache_swing_start(arm)

func _cache_swing_start(arm: int) -> void:
	_swing_start_hand[arm] = global_transform.affine_inverse()*_bone_world(_arms[arm][2])
	_swing_start_elbow[arm] = to_local(_bone_world(_arms[arm][1]).origin)
	_swing_start_valid[arm] = true

## Plane separating the high grip from the moving head. Choose its normal at
## an *exterior guide*, not at the intersection: nearest-point depenetration
## there can choose opposite sides of the face on consecutive frames.
func _diagonal_chamber_wrist(wrist: Vector3, axis: Vector3, lane: Vector3, grip: Transform3D,
		held: Node3D, weight: float) -> Vector3:
	if weight <= 0.0 or held == null:
		return wrist
	var model := held.get_node_or_null("Model") as MeshInstance3D
	if model == null:
		return wrist
	# Radial, lower, upper and spherical bounds in the imported Head frame,
	# about (0,.09,.01). Includes the hood skirt, plate ridge and branch cap;
	# the gameplay headshot volume is much wider than these silhouettes.
	const BARE := Vector4(0.123,0.142,0.096,0.184)
	const SHELLS := {"leather":Vector4(0.187,0.167,0.175,0.225),
		"mail":Vector4(0.199,0.261,0.210,0.327), "plate":Vector4(0.186,0.196,0.235,0.260),
		"cloth":Vector4(0.264,0.356,0.281,0.429), "makeshift":Vector4(0.196,0.142,0.287,0.334),
		"briarwood":Vector4(0.1761,0.2522,0.2349,0.2987), "hollow":Vector4(0.1711,0.1648,0.2241,0.2752),
		"sanctuary":Vector4(0.1698,0.0408,0.2205,0.2217), "causeway":Vector4(0.1657,0.0848,0.2144,0.2168),
		"gorge":Vector4(0.1669,0.0660,0.1916,0.2117)}
	var worn := int(armor_pieces.head)
	var shell := BARE
	if worn >= 0 and worn < ArmorData.SET_IDS.size() and body_skin.is_empty():
		shell = SHELLS.get(ArmorData.SET_IDS[worn],BARE)
	var head := _bone_world(_bones.Head)
	var centre := head*Vector3(0.0,0.09,0.01)
	var scale_m := _looks_height
	var box := model.get_aabb()
	# Work about the wrist axis. The final anatomical roll can put the grip
	# anywhere on this small circle about it, but cannot change its station.
	var local_axis := -grip.basis.z.normalized()
	var socket := wrist+axis*(grip.origin.dot(local_axis)*scale_m)
	var butt := box.end.z
	var tip := -box.position.z
	var guide := socket+lane*(0.38*scale_m)
	var station := clampf((centre-guide).dot(axis),-butt*scale_m,tip*scale_m)
	var away := guide+axis*station-centre
	# Even a shaft aimed straight at the guide has a prescribed passing
	# side. Keep a small component in that lane rather than normalizing a
	# vanishing perpendicular and flipping the correction across the face.
	away += lane*maxf(0.0,0.035*scale_m-away.dot(lane))
	# Round the temple rather than ducking UNDER the cheek at the cock.
	# The profile, not clearance against the visor, owns the descent.
	away.y = maxf(0.0,away.y)
	var normal := away.normalized()
	var vertical := clampf(normal.dot(head.basis.y.normalized()),-1.0,1.0)
	var room := minf(shell.w,shell.x*sqrt(maxf(0.0,1.0-vertical*vertical))
		+(shell.z if vertical > 0.0 else shell.y)*absf(vertical))
	# Axial support of the drawn model, including the material *behind* the
	# palm. Don't extrude a greatsword's wide quillons down the entire blade.
	var along := clampf(normal.dot(axis),-1.0,1.0)
	var radial := sqrt(maxf(0.0,1.0-along*along))
	var breadth := Vector2(maxf(absf(box.position.x),absf(box.end.x)),
		maxf(absf(box.position.y),absf(box.end.y))).length()
	var length_room := maxf(butt*along,-tip*along)
	var steel := held as Sword
	var steel_guard := steel != null and steel.sword_kind < 3 and steel.skin.is_empty()
	var prop_room := length_room+breadth*radial
	if steel_guard:
		prop_room = maxf(length_room+0.09*radial,
			-0.075*along+0.033*absf(along)+breadth*radial)
	var needed := (room+prop_room+grip.origin.slide(local_axis).length()*radial+0.012)*scale_m
	return wrist+normal*(maxf(0.0,needed-(socket-centre).dot(normal))*weight)

func _apply_diagonal_arm_path(hand_key: String, swing: Dictionary) -> void:
	var arm := 0 if hand_key == "left" else 1
	var hand_side := -1.0 if arm == 0 else 1.0
	var grip := _sword_grip_left if arm == 0 else _sword_grip
	var two_hand := hand_key == "right" and weapon == "sword" and swings_two_handed()
	var chamber := float(swing.get("chamber",0.0))
	var short_cut := arm == 1 and not two_hand and weapon in ["sword", "dagger"] and body_skin.is_empty() and _display_diagonal != POSE_RETURN
	if short_cut and _short_return >= 0.0:
		return # The captured forearm and hand own the return, below the planted trunk.
	# Transition waypoints follow the shoulder line rather than the spine base,
	# including crouched and elevated actors.
	var pivot := (_bone_world(_arms[0][0]).origin+_bone_world(_arms[1][0]).origin)*0.5
	var forward := -global_basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.000001:
		return
	forward = forward.normalized()
	var offset := _aim_point-global_position
	offset.y = 0.0
	if offset.length_squared() > 0.04:
		forward = offset.normalized()
	var right := forward.cross(Vector3.UP).normalized()
	var yaw := float(swing.yaw)
	# A one-handed wrist works in front of its own shoulder. A shared hilt
	# works between both shoulders: centering it on the sword arm forces the
	# support forearm across the chest even when both wrists are reachable.
	var shoulder := _bone_world(_arms[arm][0]).origin
	var hand_centre := pivot if two_hand else shoulder
	# The hilt orbits the shoulder (one hand) or the shoulder line (two hands)
	# while its own piston drives it forward and its height comes from the
	# strike arc, so the hand leads the torso instead of sliding around the
	# belly. Heights are actor-relative, never clamped against the floor.
	var radial := forward*cos(yaw)+right*sin(yaw)
	var target := hand_centre+radial*float(swing.radius)
	target += forward*float(swing.fwd)+Vector3.UP*float(swing.up)
	var body_scale := _looks_height
	if _display_diagonal != POSE_RETURN:
		target = hand_centre+(target-hand_centre)*body_scale
	# A shared hilt lives between the shoulders: pulled behind the chest it
	# buries the hands in the torso, so it keeps a working clearance in front.
	if two_hand:
		var ahead := (target-pivot).dot(forward)
		target += forward*maxf(0.0,0.30*body_scale-ahead)
	var elbow := _bone_world(_arms[arm][1]).origin
	var wrist_origin := _bone_world(_arms[arm][2]).origin
	var arm_reach := shoulder.distance_to(elbow)+elbow.distance_to(wrist_origin)
	var reach := target-shoulder
	if reach.length() > arm_reach*0.90:
		target = shoulder+reach.normalized()*arm_reach*0.90
	# The blade axis is radial from the body, so the whole 1.4 m greatsword
	# sweeps around the swing centre rather than translating forward. The tip
	# leads the hilt: it is already inside the sector while the hands still
	# finish their coil, and it passes the centre line before they do.
	var blade_azimuth := float(swing.blade_yaw)
	var blade_dir := forward*cos(blade_azimuth)+right*sin(blade_azimuth)
	blade_dir = (blade_dir*cos(float(swing.blade_pitch))+Vector3.UP*sin(float(swing.blade_pitch))).normalized()
	var hand := _bone_world(_arms[arm][2])
	# The resting carry is held in root space, not chest space: the authored
	# wind-up twists the chest, and a chest-relative carry would be dragged
	# behind the back where the sword arm cannot follow it.
	var root_xf := Transform3D(global_basis,global_position)
	if not _swing_start_valid[arm]:
		_swing_start_hand[arm] = root_xf.affine_inverse()*hand
		_swing_start_elbow[arm] = to_local(elbow)
		_swing_start_valid[arm] = true
	var start := root_xf*_swing_start_hand[arm]
	var raise := float(swing.load)
	var release := float(swing.release)
	# The hand leaves the carry along an arc that bows out in front of the
	# chest, not a straight line through it: a linear blend to a cross-body
	# wind-up passed the wrist through the shoulder and the elbow flipped
	# halfway there. The control point sits in the swing frame, so the path
	# stays in front of the body while the torso winds under it.
	var via := pivot+(right*(0.34*hand_side)+forward*0.20-Vector3.UP*0.22)*body_scale
	# Leave the carry outward before turning into the swing plane. A hand can
	# rest anywhere around the body after the previous action; a direct arc
	# toward the swing centre would drag the forearm through the ribs.
	var start_out := start.origin-pivot
	start_out.y = 0.0
	if start_out.length_squared() < 0.0001:
		start_out = right*hand_side
	var leave := start.origin+(start_out.normalized()*0.26+Vector3.UP*0.16-forward*0.04)*body_scale
	# The windup bows outward and up toward the cocked pose. Reusing the low
	# forward recovery control would push the hands away from the body before
	# the cut and erase the backswing.
	var load_via := pivot+(right*(0.30*hand_side)-forward*0.08+Vector3.UP*0.16)*body_scale
	if chamber > 0.0 and bool(swing.cross_body):
		# Cross in front of the visor BEFORE drawing back at the far shoulder.
		# A rearward control here strands the shaft across the face mid-gather.
		load_via += forward*(0.44*body_scale)
		if two_hand:
			# Carry both hands across below the visor; lift up the far side.
			# This leaves the reach to carry the rear fist in front of the chest
			# while the crossguard turns edge-on to the helmet.
			load_via += (-right*0.64-Vector3.UP*0.57+forward*0.12)*body_scale
	if _display_diagonal == POSE_RETURN:
		load_via = pivot+right*(0.35*_looks_height)-Vector3.UP*(0.32*_looks_height)
	var hand_path := target
	if raise < 1.0:
		hand_path = _hand_arc(start.origin,leave,load_via,hand_path,raise)
	var start_sword := (start.basis*grip.basis).orthonormalized()
	var target_sword := Basis.looking_at(blade_dir,Vector3.UP)
	# The cut owns the blade directly. During the load the weapon leaves the
	# carry where it already is and pulls out and back around the striking
	# shoulder, so the tip never travels forward across the body first.
	var cut_sword := target_sword
	if raise < 0.999:
		var start_dir: Vector3 = -start_sword.z
		var strike_side := float(swing.side)
		var loaded := start_dir
		if two_hand or bool(swing.cross_body):
			# A shared hilt or crossed chamber travels in front with the point
			# upright on the carrying side. Roll it back only as the wrist
			# rounds the far shoulder; otherwise the shaft crosses the visor.
			var lift := (Vector3.UP+right*(0.22*hand_side)-forward*0.18).normalized()
			if two_hand:
				# The rear wrist is already a fist behind the guard. Keep the
				# haft on the starting side as the coupled hands cross in front.
				lift = (Vector3.UP+right*0.86-forward*0.06).normalized()
			loaded = start_dir.slerp(lift,smoothstep(0.0,0.55,raise))
			loaded = loaded.slerp(blade_dir,smoothstep(0.30,1.0,raise)).normalized()
		else:
			var loft := -0.35 if _display_diagonal == POSE_RETURN else 0.62
			var outward := (right*(0.55*strike_side)-forward*0.55+Vector3.UP*loft).normalized()
			loaded = start_dir.slerp(outward,smoothstep(0.0,0.5,raise))
			loaded = loaded.slerp(blade_dir,smoothstep(0.34,1.0,raise)).normalized()
		# Carry the whole frame over the shoulder; world-up becomes
		# ambiguous when the point passes overhead. Keep the authored
		# tip path but don't switch the knuckles to a new up vector.
		var lifted := start_sword.slerp(target_sword,raise)
		cut_sword = Basis(_arc(-lifted.z,loaded))*lifted
	# The hand comes up to the carry before the blade turns back into it, so the
	# tip does not drag through the floor while the low follow-through rotates
	# up toward the resting carry.
	var turned := smoothstep(0.30,1.0,release)
	# The cut recovers to a front guard rather than dragging the hand back to
	# the hip: a low hand beside a lunging body folds the forearm through the
	# belly. The carry is the opening pose only.
	var guard_height := shoulder.y-0.32*body_scale
	var guard := pivot+(forward*0.34+right*(0.12*hand_side))*body_scale+Vector3.UP*((guard_height-pivot.y)*0.6)
	if release > 0.0:
		hand_path = _bezier(hand_path,via,guard,release)
	# Ease out of the authored arm over the same window the rig blends clips.
	# That arm pose is valid for its body; taking the arm over in one frame
	# while the torso is still blending would fold the forearm into the ribs.
	var time := _left_melee_time if arm == 0 else _right_melee_time
	var engage := smoothstep(0.0,minf(BLEND_SECONDS,_melee_window(hand_key).x),time)
	var hand_position := hand_path
	var sword_basis := cut_sword.slerp(start_sword,turned)
	if _display_diagonal != POSE_RETURN and swing.motion != Vector4.ZERO:
		# Bend the existing exterior arc; never change its hemisphere or
		# steer the measured socket independently of the actual grasp.
		var motion: Vector4 = swing.motion
		var room := 0.45 if two_hand or bool(swing.cross_body) else 1.0
		var nudge := right * (motion.x * hand_side) + forward * motion.z + Vector3.UP * motion.y
		hand_position += nudge * (room * body_scale)
		var drag := -float(swing.side) * float(swing.drag) * room
		sword_basis = Basis(Vector3.UP, drag) * Basis(right, motion.w * room) * sword_basis
	var hand_basis := sword_basis*grip.basis.inverse()
	var bank_weight := raise*engage*(1.0-release)
	var cross_body := bool(swing.cross_body)
	# A backhand already leads with the knuckles: banking that socket
	# displaces the wrist behind the tip. Two wrists on one hilt lift as a
	# pair and only start their turnover as the shaft leaves the chamber.
	var turnover := bank_weight*(float(swing.drive) if two_hand else 1.0)
	var bank := 0.0 if cross_body else _cut_bank(false,float(swing.drive))*hand_side*turnover
	if two_hand:
		# The independent one-hand forehand turns the wrist over by more
		# than half a revolution. The pommel fixes a second fist behind
		# this one; use modest edge bank and let the shoulders turn them.
		bank = lerpf(0.32,-0.52,float(swing.drive))*float(swing.side)*bank_weight
	var banked := Basis(-sword_basis.z.normalized(),bank)*hand_basis
	var bank_axis := -sword_basis.z.normalized()
	if two_hand:
		# Lift the rear-shoulder chamber above the collar before driving
		# across. This vanishes through the strike; no extra tip reach.
		var lift := 0.125 if cross_body else 0.17 + 0.035 * smoothstep(1.16, 1.40, float(SWORD_DATA[sword_index].length))
		hand_position += Vector3.UP*(lift*body_scale*raise*(1.0-float(swing.drive)))
	var settle := _anatomical_roll(bank_axis,banked,hand_position-elbow)*bank_weight
	bank += settle
	banked = Basis(bank_axis,settle)*banked
	# Rotate *around the socket*. Rotating around the wrist instead moves the
	# hilt and its sampled tip in a little circle as the fingers turn over.
	hand_position += hand_basis*grip.origin-banked*grip.origin
	if _display_diagonal == POSE_RETURN:
		# Banking around the socket offsets the wrist after the arc's reach
		# limit. Keep bend room even at the extremes of the scaled track.
		hand_position = shoulder+(hand_position-shoulder).limit_length(arm_reach*0.92)
	hand_basis = banked
	# Use one exterior bend plane throughout the cut. Interpolating pole
	# directions by wrist distance could cross the arm axis and flip the elbow.
	var pole := right*(1.4*hand_side)+forward*0.9-Vector3.UP*0.25
	if short_cut:
		# Keep bend room *across* the line as the cut finishes. With a level
		# elbow the returning short sword and ulna can become nearly coaxial.
		pole = right + forward * 0.45 - Vector3.UP * 1.10
		if is_one_hand_shortsword():
			var drive := float(swing.drive)
			pole.y += 0.82 * 4.0 * drive * (1.0 - drive)
		if cross_body:
			# The hilt is already above the opposite shoulder at full load;
			# leaving its elbow low behind the ribs cuts the collar on the
			# way over. Raise the elbow with the hilt, then unwind both.
			pole = pole.lerp(right * 1.25 + Vector3.UP * 0.90 + forward * 0.28, raise * (1.0 - float(swing.drive)))
	var solve_weight := engage*(1.0-release)
	# Blend positions in the reachable workspace. Interpolating the
	# upper and lower *rotations* independently can reverse the elbow
	# hinge half way between two perfectly valid end poses.
	var wrist := hand.origin.lerp(hand_position,solve_weight)
	if two_hand and _swing_support_depth > 0.0 and release > 0.0:
		wrist = hand_position.lerp(start.origin,smoothstep(0.2,1.0,release))
	var blend := smoothstep(0.0,0.90,raise)
	var initial := (to_global(_swing_start_elbow[arm])-shoulder).normalized()
	var elbow_plane := initial.slerp(pole.normalized(),blend*(1.0-release))
	if raise < 1.0:
		# Take the first chamber point from the visible wrist rather than
		# using the one-hand clip's wrist under a freshly turned chest.
		wrist = hand_path.lerp(hand_position,engage)
		if short_cut:
			# In a cross-body chamber the hilt passes *around* the broad part
			# of the chest, then above it. The shoulder line follows the turned
			# ribs; using actor-right here cuts the forearm across the torso.
			var across := (shoulder - pivot).slide(Vector3.UP).normalized()
			var front := Vector3.UP.cross(across)
			var depth := (wrist - pivot).dot(front) / body_scale
			var height := (wrist.y - shoulder.y) / body_scale
			var around := (1.0 - smoothstep(0.10, 0.22, absf(depth))) * (1.0 - smoothstep(-0.04, 0.13, height))
			var side_room := (shoulder - pivot).dot(across) + 0.045 * body_scale
			wrist += across * maxf(0.0, side_room - (wrist - pivot).dot(across)) * around
	# Around the near temple (across the visor for a backhand), then forward
	# as the fist descends. This only supplies the missing clearance; the
	# profile still owns the wrist height, edge direction and paid sweep.
	var chamber_lane := forward
	var held: Node3D
	# The opposite arm keeps its own clock. Under a simultaneous chop its
	# shoulder rises into the returning quillons after the paid cut, too.
	if arm == 0 and has_melee("right"):
		chamber = maxf(chamber,raise*(1.0-smoothstep(0.45,1.0,release)))
	if chamber > 0.0:
		held = _left_blade_node() if arm == 0 else (active_dagger if main_hand_kind == "dagger" else active_sword)
		var lane_yaw := hand_side*(lerpf(1.14,-0.85,smoothstep(0.22,0.88,raise)) if cross_body else 1.38)
		lane_yaw *= (0.32 if two_hand else 1.0)*(1.0-smoothstep(0.0,0.54,float(swing.drive)))
		chamber_lane = forward*cos(lane_yaw)+right*sin(lane_yaw)
		if not two_hand or _swing_support_depth <= 0.0:
			wrist = _diagonal_chamber_wrist(wrist,bank_axis,chamber_lane,grip,held,chamber)
			wrist = shoulder+(wrist-shoulder).limit_length(arm_reach*0.97)
	_solve_limb(_arms[arm],wrist,hand_basis,elbow_plane)
	if two_hand:
		# A hilt is one rigid constraint shared by both arms. Solve its position
		# inside both wrist-reach spheres instead of clamping the support wrist
		# away from the handle when the primary hand takes it out of reach.
		var sword_hand := _bone_world(_arms[1][2])
		# Support depth is measured from the right hand along the hilt's +Z.
		var handle := sword_hand*_sword_grip
		var left := _bone_world(_arms[0][2])
		# When switching from a one-handed carry, the blade initially remains
		# beside the right hip while the authored guard blends in. Do not pull
		# the left arm through the torso to grasp that still-rearward hilt.
		# Acquire it after the outward lift, completing before the active cut.
		var load_end := _melee_window(hand_key).x
		# Close the support grip through the first part of the load. Waiting
		# until the top leaves the authored cross-chest arm in place while the
		# chest has already coiled, which drives the forearm through the ribs.
		var support_attach := smoothstep(load_end*0.35,load_end,time)
		var maintained := _swing_support_depth > 0.0
		if maintained:
			support_attach = 1.0 # the pommel was already in the rear fist
		var support_shoulder := _bone_world(_arms[0][0]).origin
		var support_elbow := _bone_world(_arms[0][1]).origin
		var support_length := support_shoulder.distance_to(support_elbow)+support_elbow.distance_to(left.origin)
		# The other palm meets the same shaft from the opposite shoulder; it
		# need not corkscrew through the primary hand's forehand turnover.
		var support_bank := -_cut_bank(not cross_body,float(swing.drive))*turnover
		var support_target := Basis(-handle.basis.z.normalized(),support_bank-bank) \
			* handle.basis*_sword_grip_left.basis.inverse()
		var axis := -handle.basis.z.normalized()
		var ulna := handle*Vector3(0,0,_rear_grip_depth())-support_elbow
		support_target = Basis(axis,_anatomical_roll(axis,support_target,ulna))*support_target
		var support_basis := _blend_basis(left.basis,support_target,solve_weight)
		if maintained:
			var attached := handle.basis.orthonormalized()*_swing_support_roll
			support_basis = attached
		var support_palm := _support_hold*left.basis.get_scale()
		if chamber > 0.0:
			# Curl the rear fingers around the shaft from the chest side.
			# Holding the carry's axial roll as steel crosses the visor puts
			# the rear wrist in front of both fists and uses up its reach.
			var around := (support_basis*support_palm).slide(axis)
			var toward := (handle.origin-support_shoulder).slide(axis)
			if minf(around.length_squared(),toward.length_squared()) > 0.00001:
				var roll := around.signed_angle_to(toward,axis)
				support_basis = Basis(axis,roll*chamber)*support_basis
		var carry_depth := clampf((handle.affine_inverse()*(left*_support_hold)).z,0.06,0.29)
		# The sword's support hand slides toward the pommel as the cut drives out.
		if maintained:
			carry_depth = _swing_support_depth
		# The two rows of knuckles are ~8 cm wide. At a 5 cm
		# chamber depth both fists occupied the same patch of hilt.
		var grip_depth := lerpf(carry_depth,_rear_grip_depth(),solve_weight)
		var support_offset := handle*Vector3(0,0,grip_depth)-sword_hand.origin-support_basis*support_palm
		var reach_weight := lerpf(0.998,0.90,solve_weight)
		reach_weight = lerpf(reach_weight,0.98,chamber)
		# Bone-pose recovery may pull the primary wrist back before the torso
		# has unwound. Keep the shared hilt ahead of the chest while solving,
		# then hand its depth back to the authored carry with the same blend.
		var carry_handoff := 1.0-smoothstep(0.65,1.0,release)
		# A cocked hilt may sit close to the chest line, but never inside it.
		# Restore the 0.40 m front clearance as soon as the cut drives out.
		var clearance_floor := lerpf(0.36,0.46,smoothstep(0.0,0.30,float(swing.cut)))*body_scale
		var front_clearance := lerpf((hand.origin-pivot).dot(forward),clearance_floor,engage*carry_handoff)
		var hilt_target := sword_hand.origin+forward*maxf(0.0,front_clearance-(sword_hand.origin-pivot).dot(forward))
		if chamber > 0.0:
			if cross_body:
				# Give the guard its breadth at the far end of the gather. The
				# shared reach projection shortens this last lateral excursion.
				hilt_target -= right*(0.055*body_scale*smoothstep(0.68,1.0,raise)*chamber)
			hilt_target = _diagonal_chamber_wrist(hilt_target,axis,chamber_lane,grip,held,chamber)
		var coupled := _two_hand_wrist_target(hilt_target,shoulder,arm_reach*reach_weight,
			support_shoulder-support_offset,support_length*reach_weight,forward)
		coupled = sword_hand.origin.lerp(coupled,support_attach)
		if coupled.distance_squared_to(sword_hand.origin) > 0.00000001:
			var right_pole := _bone_world(_arms[1][1]).origin-shoulder
			_shift_grip_hand(1,coupled,right_pole)
			sword_hand = _bone_world(_arms[1][2])
			handle = sword_hand*_sword_grip
		var authored_support_pole := (support_elbow-support_shoulder).normalized()
		var exterior_pole := (-right*2.0+forward*1.1-Vector3.UP*0.30).normalized()
		# Keep the exterior bend until the hilt has returned to the front guard;
		# restoring the carry elbow earlier cuts across the still-turned ribs.
		# Drive the support elbow outward from the start of the acquisition.
		# Waiting for full attachment leaves the authored down/in bend in place
		# while the wrist is already crossing the chest.
		var elbow_weight := engage*smoothstep(0.0,load_end*0.82,time)*carry_handoff
		var support_pole := authored_support_pole.lerp(exterior_pole,elbow_weight)
		var wrist_target := handle*Vector3(0,0,grip_depth)-support_basis*support_palm
		if support_attach < 1.0:
			# Approach around the front-left of the ribs, then cross onto the
			# hilt. Blending solved bone rotations followed a different wrist
			# path and straightened the forearm through the chest mid-catch.
			var approach := support_shoulder+(-right*0.12+forward*0.34-Vector3.UP*0.10)*body_scale
			wrist_target = _bezier(left.origin,approach,wrist_target,support_attach)
			# Preserve bend room while the two hands are not yet coupled. At
			# acquisition's end the shared reach solver supplies this same limit.
			var acquire_reach := lerpf(support_shoulder.distance_to(left.origin),support_length*reach_weight,support_attach)
			wrist_target = support_shoulder+(wrist_target-support_shoulder).limit_length(acquire_reach)
			support_basis = _blend_basis(left.basis,support_basis,support_attach)
		_solve_limb(_arms[0],wrist_target,support_basis,support_pole)
	elif hand_key == "right" and weapon != "dual" and not shield_equipped and not focus_active:
		# A free off hand reaches forward as a counterbalance during the coil
		# and returns with the recovery; shield and focus hands keep their guard.
		var balance := float(swing.load) * (1.0 - float(swing.drive))
		if short_cut and float(swing.load) < 1.0:
			# The counterhand must clear the ribs as the hilt crosses them,
			# rather than waiting for the wrist to reach the far shoulder.
			balance = maxf(balance, smoothstep(0.0, 0.38, float(swing.load)))
		_pose_counterbalance_arm(balance, forward, right)

func _pose_counterbalance_arm(weight: float, forward: Vector3, right: Vector3) -> void:
	if weight <= 0.0001:
		return
	var shoulder := _bone_world(_arms[0][0]).origin
	var hand := _bone_world(_arms[0][2])
	var elbow := _bone_world(_arms[0][1]).origin
	var arm_reach := shoulder.distance_to(elbow)+elbow.distance_to(hand.origin)
	var target := shoulder+forward*0.42-right*0.14+Vector3.UP*0.04
	var offset := target-shoulder
	if offset.length() > arm_reach*0.90:
		target = shoulder+offset.normalized()*arm_reach*0.90
	var pole := (-right*1.2+forward*0.2-Vector3.UP*0.5).normalized()
	_solve_limb(_arms[0],target,hand.basis,pole,weight)

func _two_hand_wrist_target(target: Vector3, primary: Vector3, primary_radius: float,
		support: Vector3, support_radius: float, forward: Vector3) -> Vector3:
	# Closest point in the intersection of the two reachable balls. If either
	# sphere projection lies in the other ball, it is already the solution.
	var projected := primary+(target-primary).limit_length(primary_radius)
	if projected.distance_squared_to(support) <= support_radius*support_radius:
		return projected
	projected = support+(target-support).limit_length(support_radius)
	if projected.distance_squared_to(primary) <= primary_radius*primary_radius:
		return projected
	# Otherwise both constraints bind, so project onto their intersection
	# circle. Neither arm needs scaling, and the support palm stays on the hilt.
	var between := support-primary
	var distance := between.length()
	if distance < 0.000001:
		return primary+(target-primary).limit_length(minf(primary_radius,support_radius))
	var axis := between/distance
	var along := (primary_radius*primary_radius-support_radius*support_radius+distance*distance)/(2.0*distance)
	var centre := primary+axis*along
	var radial := target-centre
	radial -= axis*radial.dot(axis)
	if radial.length_squared() < 0.000001:
		radial = forward-axis*forward.dot(axis)
	var radius := sqrt(maxf(0.0,primary_radius*primary_radius-along*along))
	return centre+radial.normalized()*radius

## Shots and projected spells turn toward the crosshair independently of the
## feet. A replicated spell already received that yaw with its action clock.
## A committed charge, on the other hand, keeps its original line.
func _ability_tracks_aim() -> bool:
	return phase == "ABILITY" and ((weapon == "bow" and ability_bow) or (_spell_tracks_aim and not _pose_from_snapshots))

func _ability_needs_standing() -> bool:
	return phase == "ABILITY" and AbilityRules.needs_standing(AbilityRules.by_id(ability_id))

func _ability_spin_yaw() -> float:
	# The spin is presentation-only and derived from the phase clock, so a
	# replica reproduces the same turn without extra network state. The clip
	# carries the stance and the blade extension; the model turns underneath it.
	if phase != "ABILITY" or ability_spin == 0.0:
		return 0.0
	var progress := ability_progress()
	var turn := smoothstep(0.10,0.86,progress)
	return TAU*ability_spin*turn

func _apply_hit_react_pose() -> void:
	if _hit_react <= 0.0001 or _roll_progress >= 0.0 or phase != "READY" or _blocking:
		return
	var weight := clampf(_hit_react/0.42,0.0,1.0)
	var spine := _bone_world(_bones.spine_01)
	spine.basis = Basis(global_basis.x,0.22*weight)*spine.basis
	_set_bone_world(_bones.spine_01,spine)
	var head := _bone_world(_bones.Head)
	head.basis = Basis(global_basis.x,0.14*weight)*head.basis
	_set_bone_world(_bones.Head,head)
	var pelvis := _bone_world(_bones.pelvis)
	pelvis.origin += global_basis.z*0.035*weight
	_set_bone_world(_bones.pelvis,pelvis)

func _apply_step_pose() -> void:
	# A planted lateral lunge. The root keeps its facing while the hips open
	# toward the travel, the chest turns further and the head stays on target.
	# That is the side step; snapping the whole body to the velocity read as a
	# one-beat sideways sprint instead.
	var weight := sin(clampf(_step_progress,0.0,1.0)*PI)
	if weight <= 0.0:
		return
	var travel := Vector3(_step_direction.x,0.0,_step_direction.z)
	if travel.length_squared() < 0.0001:
		return
	travel = travel.normalized()
	var face := -global_basis.z
	var turn := clampf(atan2(face.cross(travel).y,face.dot(travel)),-PI*0.5,PI*0.5)
	var side := signf(turn)
	var pelvis := _bone_world(_bones.pelvis)
	pelvis.basis = Basis(Vector3.UP,turn*0.30*weight) \
		* Basis(face,-side*0.12*weight) \
		* Basis(global_basis.x,-0.16*weight) * pelvis.basis
	pelvis.origin += travel*(0.10*weight) - Vector3.UP*0.05*weight
	_set_bone_world(_bones.pelvis,pelvis)
	var spine := _bone_world(_bones.spine_01)
	spine.basis = Basis(Vector3.UP,turn*0.22*weight) \
		* Basis(face,side*0.05*weight) \
		* Basis(global_basis.x,-0.06*weight) * spine.basis
	_set_bone_world(_bones.spine_01,spine)
	var chest := _bone_world(_bones.spine_02)
	chest.basis = Basis(Vector3.UP,turn*0.08*weight)*chest.basis
	_set_bone_world(_bones.spine_02,chest)
	var head := _bone_world(_bones.Head)
	head.basis = Basis(Vector3.UP,-turn*0.42*weight)*head.basis
	_set_bone_world(_bones.Head,head)

## Keep the authored sockets for loose tools, casting, throwing and the bow.
## During a blade grasp every arm solve and the visible prop use the same grip.
func _select_hand_contacts() -> void:
	_right_wrap = -1
	_left_wrap = -1
	_sword_grip.origin = _tool_grip
	_sword_grip_left.origin = _tool_grip_left
	_support_hold = _palm_left
	if weapon not in ["sword","dagger","dual"] or _staff_shown() or phase.begins_with("T_") or is_consuming():
		return
	if is_ability() and not (_ability_fitted_arms or ability_source.begins_with("Sword_") or ability_source.begins_with("Dagger_")):
		return
	_right_wrap = MeleeGrip.STEEL
	if main_hand_kind == "dagger":
		_right_wrap = MeleeGrip.SLIM
	elif sword_index == 4:
		_right_wrap = MeleeGrip.BRANCH
	elif sword_index >= 3 or sword_skin == "makeshift":
		_right_wrap = MeleeGrip.HIDE
	_sword_grip.origin = MeleeGrip.socket_center(1,_right_wrap)
	if swings_two_handed():
		_left_wrap = _right_wrap
	elif weapon == "dual":
		_left_wrap = MeleeGrip.SLIM if off_weapon_kind == "dagger" else MeleeGrip.STEEL
		if off_weapon_kind == "sword" and active_off_weapon != null and (off_weapon_index >= 3 or active_off_weapon.get("skin") == "makeshift"):
			_left_wrap = MeleeGrip.HIDE
	if _left_wrap >= 0:
		_sword_grip_left.origin = MeleeGrip.socket_center(0,_left_wrap)
		_support_hold = _sword_grip_left.origin

func _wrap_melee_fingers() -> void:
	if _right_wrap < 0:
		return
	_digit_contact.wrap(1,_right_wrap)
	if _left_wrap < 0:
		return
	var weight := 1.0
	if swings_two_handed():
		var handle := _bone_world(_arms[1][2])*_sword_grip
		var point := handle.affine_inverse()*(_bone_world(_arms[0][2])*_support_hold)
		weight -= smoothstep(0.012,0.065,Vector2(point.x,point.y).length())
	if weight > 0.0:
		_digit_contact.wrap(0,_left_wrap,weight)


func _update_hand_contacts() -> void:
	var left := _bone_world(_arms[0][2])
	var right := _bone_world(_arms[1][2])
	# A closed shield hand contacts the bar in the finger crease, not at the
	# loose palm midpoint used by the bow and casting poses.
	var contact := _sword_grip_left.origin if shield_equipped and not is_consuming() else _palm_left
	bow_hand.global_transform = Transform3D(left.basis,left*contact)
	string_hand.global_transform = Transform3D(right.basis,right*_palm_right)

func _aim_thrust() -> void:
	var shoulder := _bone_world(_arms[1][0]).origin
	var hand := _bone_world(_arms[1][2])
	var offset := _aim_point-shoulder
	if Vector2(offset.x,offset.z).length() < 0.35 or offset.length_squared() < 0.0001:
		return
	var direction := offset.normalized()
	var along := (hand.origin-shoulder).dot(direction)
	var elbow := _bone_world(_arms[1][1]).origin
	var arm_reach := shoulder.distance_to(elbow)+elbow.distance_to(hand.origin)
	var blade_length := float(SWORD_DATA[sword_index].length)
	if main_hand_kind == "dagger":
		blade_length = float(dagger_profile(dagger_index).length)
	if body_skin.is_empty() and not swings_two_handed() and _swing_start_valid[1]:
		_pose_short_thrust(shoulder, direction, offset.length(), blade_length, arm_reach)
		return
	var aim_along := offset.length()-blade_length-0.09
	var window := _melee_window("right")
	var thrust := smoothstep(window.x*0.6,window.y,_right_melee_time)
	along = lerpf(along,clampf(aim_along,along,arm_reach-0.01),thrust)
	along = maxf(along,arm_reach*0.38)
	var up := Vector3.UP
	if absf(direction.dot(up)) > 0.98:
		up = global_basis.x
	var aim_basis := Basis.looking_at(direction,up)
	# Only the live stroke belongs to the aim line. The authored clip draws
	# the hand back to load it and folds the elbow after contact. Pinning the
	# wrist to full reach for the whole tail erased both of those poses.
	var weight := smoothstep(0.0,window.x,_right_melee_time) \
		* (1.0-smoothstep(window.y,melee_seconds("right"),_right_melee_time))
	var target := hand.origin.lerp(shoulder+direction*along,weight)
	var basis := _turn_toward(hand.basis,aim_basis*_sword_grip.basis.inverse(),weight)
	var beat := WeaponMotion.beat(_right_melee_time, window, melee_seconds("right"))
	var motion := WeaponMotion.sample(_melee_motion_keys("right"), beat)
	target += global_basis * Vector3(motion.x, motion.y, -motion.z) * _looks_height
	basis = Basis(global_basis.x, motion.w * 0.5) * basis
	basis = Basis(direction,_anatomical_roll(direction,basis,target-elbow)*weight)*basis
	if swings_two_handed():
		_pose_heavy_thrust(hand,basis,target,direction,shoulder,elbow,arm_reach,weight,thrust)
		return
	# The clip's elbow can lie directly on the shoulder->target line.
	var bent := global_basis.x*0.9-global_basis.y*0.65-global_basis.z*0.10
	_solve_limb(_arms[1],target,basis,bent)

## The ANY-hand dash owns no prop. Only the actual sword in the striking
## hand drags an edge; club, axe, javelin and staff also use sword rig slots.
func _dash_has_blade() -> bool:
	return weapon in ["sword", "dual"] and not _staff_shown() and is_instance_valid(active_sword) \
		and active_sword.is_visible_in_tree() and (active_sword as Sword).sword_kind in [0,1,2]

func _fit_dash_edge(speed: float) -> void:
	var weight := smoothstep(0.46,0.74,ability_progress())*smoothstep(0.04,1.2,speed)
	if weight <= 0.0: return
	var chain := _arms[1]
	var hand := _bone_world(chain[2])
	var scale_xyz := hand.basis.get_scale()
	# Work from wrist to the model's measured point, not from the grip marker
	# with a nominal blade length: the socket translates AND rotates the steel.
	var tip_local := scale_xyz*(_sword_grip*Vector3(0,0,(active_sword as Sword).contact_tip_z))
	var reach := tip_local.length()
	var trail := (global_basis.z+global_basis.x*0.21).normalized()
	# Keep the keyed shoulder and the hand's trailing line. If the blade is
	# short, lower the wrist enough to leave a visible rake, rather than a
	# vertical point under the hip. The actual elbow limits the reach.
	var wrist := hand.origin
	wrist.y = minf(wrist.y,global_position.y + 0.08 + 0.77*reach)
	if wrist.y < hand.origin.y:
		var pole := _bone_world(chain[1]).origin-_bone_world(chain[0]).origin
		_solve_limb(chain,wrist,hand.basis,pole,weight)
		hand = _bone_world(chain[2])
	var floor_y := global_position.y
	var axis := trail
	# Pitch changes where the point meets a slope. Refine the floor at that
	# point, keeping the shaft rigid. A drop outside the blade's reach is not
	# a contact; neither stretch the arm nor translate the body to fake one.
	for i in 3:
		var vertical := clampf((floor_y+0.08-hand.origin.y)/reach,-0.98,0.0)
		axis = trail*sqrt(1.0-vertical*vertical)+Vector3.UP*vertical
		if not _ground_sampler.is_valid() or i == 2: break
		var sampled := float(_ground_sampler.call(hand.origin+axis*reach))
		if not is_finite(sampled) or absf(sampled-floor_y)<0.001: break
		floor_y = sampled
	var elbow := _bone_world(chain[1]).origin
	var palm := _bar_hand_basis(axis,1,hand.origin-elbow,global_basis.x)
	palm = Basis(_arc((palm*tip_local).normalized(),axis))*palm
	var grip := _sword_grip.basis
	hand.basis = (_blend_basis(hand.basis*grip,palm*grip,weight)*grip.inverse()).scaled_local(scale_xyz)
	_set_bone_world(chain[2],hand)

## Fit the carrying arm, not just the prop: its final wrist and finger pose
## also owns the visible hilt and the start of the next cut.
func _pose_short_blade_carry(weight: float) -> void:
	var chain := _arms[1]
	var shoulder := _bone_world(chain[0]).origin
	var left := _bone_world(_arms[0][0]).origin
	var width := shoulder.distance_to(left)
	var facing := Basis(Vector3.UP, _body_yaw)
	var wrist: Vector3
	var axis: Vector3
	if swing_weapon_class("right") == "sword":
		# The bladed stance draws the right shoulder back. Measuring forward
		# from that shoulder buried the pommel and gauntlet in the breastplate.
		var chest := (shoulder + left) * 0.5
		wrist = chest + facing * Vector3(0.88, -0.43, -0.71) * width
		axis = facing * Vector3(0.43, 0.82, -0.75)
	else:
		wrist = shoulder + facing * Vector3(0.18, -0.68, -0.64) * width
		axis = facing * Vector3(0.23, 0.28, -1.0)
	if _wears_cowl(): wrist += (facing.x * 0.14 - Vector3.UP * 0.12) * width
	var palm := Basis.looking_at(axis.normalized(), Vector3.UP) * _sword_grip.basis.inverse()
	_solve_limb(chain, wrist, palm, facing.x * 0.8 - Vector3.UP * 0.6, weight)

func _wears_cowl() -> bool:
	return int(armor_pieces.head) == ArmorData.SET_IDS.find("cloth")

## A short point leaves from its actual carry. Interpolating a moving clip
## wrist against a moving IK wrist crossed the shoulder line twice during a
## haste stab. Take one bowed path outside the ribs, straighten along the
## aim in the paid interval, then retrace the line into that same carry.
func _pose_short_thrust(shoulder: Vector3, direction: Vector3, distance: float, length: float, reach: float) -> void:
	var carry := global_transform * _swing_start_hand[1]
	var window := _melee_window("right")
	var clock := _right_melee_time
	var end := melee_seconds("right")
	var extension := clampf(distance - (length + 0.09) * _looks_height, reach * 0.60, reach * 0.96)
	var lead := smoothstep(0.0, window.y, clock)
	if clock > window.y:
		lead = 1.0 - smoothstep(window.y, end, clock)
	var contact := shoulder + direction * extension
	var via := carry.origin.lerp(contact, 0.42) + global_basis.x * reach * 0.12
	var wrist := _bezier(carry.origin, via, contact, lead)
	# Transport the grip as a frame; don't lerp a wrist roll against the
	# changing up vector of the authored dagger clip.
	var grip := (carry.basis * _sword_grip.basis).orthonormalized()
	var orient := smoothstep(0.0, window.y * 0.86, clock)
	if clock > window.y:
		orient = lead
	var rotation := Quaternion.IDENTITY.slerp(_arc(-grip.z, direction), orient)
	var palm := Basis(rotation) * carry.basis
	var beat := WeaponMotion.beat(clock, window, end)
	var motion := WeaponMotion.sample(_melee_motion_keys("right"), beat)
	wrist += global_basis * Vector3(motion.x, motion.y, -motion.z) * _looks_height
	palm = Basis(global_basis.x, motion.w) * palm
	# The short point can already be in front of the eye while its pommel
	# is still under the cheek. Carry the whole grip past the outside of
	# the visor as the authored head drops into the lunge.
	var axis := -(palm*_sword_grip.basis).z.normalized()
	var held := active_dagger if main_hand_kind == "dagger" else active_sword
	var head := head_hitbox_center()
	var hilt := wrist+palm*_sword_grip.origin
	var close := Geometry3D.get_closest_point_to_segment(head,hilt-axis*(0.20*_looks_height),hilt+axis*(length*_looks_height))
	if close.distance_squared_to(head) < pow(0.42*_looks_height,2):
		wrist = _diagonal_chamber_wrist(wrist,axis,(global_basis.x-global_basis.z).normalized(),_sword_grip,held,lead)
	var initial := to_global(_swing_start_elbow[1]) - shoulder
	var outside := (global_basis.x * 0.8 - Vector3.UP * 0.6).normalized()
	var bend := initial.normalized().slerp(outside, lead)
	_solve_limb(_arms[1], wrist, palm, bend)

## The ranger's row of proximal knuckles runs across the shaft; hand +Y
## runs from wrist to knuckles (the measured palm centre is 53 mm along it).
## Roll that line toward the ulna without changing the shaft direction. A
## stronger prior than the projected forearm keeps the turn finite even at
## full extension or when the two lines briefly oppose one another.
func _anatomical_roll(axis: Vector3, hand: Basis, forearm: Vector3) -> float:
	var knuckles := hand.y.normalized().slide(axis)
	var ulna := forearm.normalized().slide(axis)
	return atan2(axis.dot(knuckles.cross(ulna)),1.15+knuckles.dot(ulna))

## The stab clip owns body weight and the feet. Both hands ride one physical
## hilt; the support elbow mustn't collapse into the one-hand stab's free arm.
func _pose_heavy_thrust(hand: Transform3D, basis: Basis, wanted: Vector3, direction: Vector3,
		shoulder: Vector3, elbow: Vector3, reach: float, weight: float, drive: float) -> void:
	if weight <= 0.0001:
		return
	var left := _bone_world(_arms[0][2])
	var left_shoulder := _bone_world(_arms[0][0]).origin
	var left_elbow := _bone_world(_arms[0][1]).origin
	var left_reach := left_elbow.distance_to(left_shoulder)+left_elbow.distance_to(left.origin)
	var carry := hand*_sword_grip
	var carry_depth := clampf((carry.affine_inverse()*(left*_support_hold)).z,0.075,_rear_grip_depth())
	var support_depth := lerpf(carry_depth,_rear_grip_depth(),weight)
	var socket := basis*_sword_grip.basis
	var support := socket*_sword_grip_left.basis.inverse()
	var roll := _anatomical_roll(-socket.z.normalized(),support,wanted-left_elbow)
	support = _turn_toward(left.basis,Basis(-socket.z.normalized(),roll)*support,weight)
	var shift := basis*_sword_grip.origin+socket.z*support_depth-support*_support_hold
	var chamber := direction*(0.07*_looks_height*weight*(1.0-drive))
	var wrist := _two_hand_wrist_target(wanted-chamber,shoulder,reach*0.94,
		left_shoulder-shift,left_reach*0.95,direction)
	var right := global_basis.x.normalized()
	var pole := (elbow-shoulder).normalized().lerp((right-Vector3.UP*0.65).normalized(),weight)
	var support_pole := (left_elbow-left_shoulder).normalized().lerp((-right-Vector3.UP*0.65).normalized(),weight)
	_solve_limb(_arms[1],wrist,basis,pole)
	_solve_limb(_arms[0],wrist+shift,support,support_pole)

## A palm at the right point can still grip *backwards*: the guard clip
## has the pinky closer to the blade than the index. Restore the measured
## finger row around the grip, not a world-up Euler roll. On repurposed
## one-hand skill clips bring the shared hilt within both arms' real reach.
func _seat_rear_palm(acquiring: bool) -> void:
	var hand := _bone_world(_arms[1][2])
	var hilt := hand*_sword_grip
	var left := _bone_world(_arms[0][2])
	var grip := hilt.affine_inverse()*(left*_support_hold)
	var gap := Vector2(grip.x,grip.y).length()
	if acquiring and gap > 0.045:
		return # let the support arm approach round the ribs on a diagonal
	var axis := -hilt.basis.z.normalized()
	var row := (left.basis*_left_finger_row).normalized()
	var depth := clampf(grip.z,0.08,_rear_grip_depth())
	if not is_melee() and phase != "ABILITY" and row.dot(axis) > 0.995 and gap < 0.008 and absf(depth-grip.z) < 0.004:
		return
	var left_shoulder := _bone_world(_arms[0][0]).origin
	var left_elbow := _bone_world(_arms[0][1]).origin
	var left_reach := left_shoulder.distance_to(left_elbow)+left_elbow.distance_to(left.origin)
	var orient := Basis(_arc(row,axis))*left.basis
	if phase == "ABILITY":
		# A free arm may start anywhere. Derive its grip from the socket
		# instead of rotating it through a changing antipode.
		orient = hilt.basis*_sword_grip_left.basis.inverse()
		orient = Basis(axis,_anatomical_roll(axis,orient,hilt.origin-left_elbow))*orient
	var wrist := hilt*Vector3(0,0,depth)-orient*_support_hold
	var delta_wrist := wrist-hand.origin
	var right_shoulder := _bone_world(_arms[1][0]).origin
	var sternum := (left_shoulder+right_shoulder)*0.5
	var forward := -global_basis.z.normalized()
	# A swap can leave a two-handed chop starting from a one-hand hip
	# carry; do not ask the rear elbow to reach through the chest.
	var shift := 0.0
	if acquiring and _display_diagonal != POSE_RETURN:
		# Work in the winding chest's frame, not the cylinder's aim frame.
		# Otherwise a cross-body chamber can be 40 cm in front of the aim
		# origin yet only a few cm from this shoulder's skinned ribs.
		var hips := (_bone_world(_legs[0][0]).origin+_bone_world(_legs[1][0]).origin)*0.5
		var spine := (sternum-hips).normalized()
		forward = spine.cross(right_shoulder-left_shoulder).normalized()
		var front := minf((wrist-sternum).dot(forward),(hand.origin-sternum).dot(forward))
		# Only the gathering wrists need this room. Once the cut has
		# crossed, the established follow-through must not be displaced
		# under the travelling elbows as the torso turns past them.
		var chamber := 1.0-smoothstep(0.365,0.46,melee_progress_for("right"))
		# Preserve a small forward component as the shared hilt goes
		# through the centre of the turned chest, also at the finish.
		chamber = maxf(chamber,0.40*(1.0-smoothstep(0.13,0.20,front/_looks_height)))
		shift = maxf(0.0,0.275*_looks_height-front)*chamber
	elif has_melee("right") and not acquiring:
		var front := minf((wrist-sternum).dot(forward),(hand.origin-sternum).dot(forward))
		shift = maxf(0.0,0.25*_looks_height-front)
	if shift > 0.0001 or wrist.distance_to(left_shoulder) > left_reach*0.995:
		var shoulder := _bone_world(_arms[1][0]).origin
		var elbow := _bone_world(_arms[1][1]).origin
		var reach := shoulder.distance_to(elbow)+elbow.distance_to(hand.origin)
		var coupled := _two_hand_wrist_target(hand.origin+forward*shift,shoulder,reach*0.995,
			left_shoulder-delta_wrist,left_reach*0.985,-global_basis.z)
		_shift_grip_hand(1,coupled,elbow-shoulder)
		wrist = coupled+delta_wrist
	var pole := _rear_elbow_plane(wrist-left_shoulder)
	if not is_melee() and phase != "ABILITY":
		pole = left_elbow-left_shoulder
	_solve_limb(_arms[0],wrist,orient,pole)

## With the pommel in the left hand, a blade aimed across the body to the
## left puts the right hand *left* of that hand. At rest and at a jog carry
## the steel up the weapon side instead. Both hands stay in front of the
## trunk; the legs and the moving shoulder line still belong to the gait.
func _pose_two_hand_carry(speed: float) -> void:
	# A new travel bearing is instantaneous in gameplay. The planted
	# shoulders turn over several frames: keep the hilt in *their* frame.
	var body := Basis(Vector3.UP,_body_yaw)
	var right := body.x
	var forward := -body.z
	var move := smoothstep(1.0,5.5,speed)
	var shoulder := _bone_world(_arms[1][0]).origin
	var left_shoulder := _bone_world(_arms[0][0]).origin
	var width := (shoulder-left_shoulder).slide(Vector3.UP).length()
	var mid := (shoulder+left_shoulder)*0.5
	var breath := sin(_motion_time*2.2)*0.008
	var rise := lerpf(0.72,-0.20,move)+breath
	var cowl := _wears_cowl()
	if cowl: rise = lerpf(0.72, 0.48, move) + breath
	var axis := (right*lerpf(0.83,0.52,move)+forward*lerpf(0.30,0.84,move)+Vector3.UP*rise).normalized()
	var socket := Basis.looking_at(axis,Vector3.UP)
	var hilt := mid+right*width*0.22+(forward*0.34+Vector3.UP*(-0.21+breath))*_looks_height
	var rear_socket := socket
	if cowl or sword_index == 2:
		# The rear wrist closes round the pommel from the other shoulder,
		# at the same axial bank as the authored two-handed chop.
		rear_socket = Basis(axis, deg_to_rad(110.0)) * socket
	if cowl:
		hilt += (right * 0.025 + forward * 0.030 - Vector3.UP * 0.065) * _looks_height
	var lead := _bone_world(_arms[1][2])
	var rear := _bone_world(_arms[0][2])
	var basis := (socket*_sword_grip.basis.inverse()).scaled_local(lead.basis.get_scale())
	var support := (rear_socket*_sword_grip_left.basis.inverse()).scaled_local(rear.basis.get_scale())
	var depth := _rear_grip_depth()
	var wrist := hilt-basis*_sword_grip.origin
	var shift := hilt-axis*(depth*_looks_height)-support*_support_hold-wrist
	var elbow := _bone_world(_arms[1][1]).origin
	var left_elbow := _bone_world(_arms[0][1]).origin
	var reach := elbow.distance_to(shoulder)+elbow.distance_to(lead.origin)
	var left_reach := left_elbow.distance_to(left_shoulder)+left_elbow.distance_to(rear.origin)
	wrist = _two_hand_wrist_target(wrist,shoulder,reach*0.91,left_shoulder-shift,left_reach*0.91,forward)
	_solve_limb(_arms[1],wrist,basis,right-forward*0.15-Vector3.UP*0.82)
	_solve_limb(_arms[0],wrist+shift,support,_rear_elbow_plane(wrist+shift-left_shoulder))

## Pick the wrist side of the shaft using the *resulting* elbow bend.
## Simply rolling the fist onto the old forearm can move its wrist root
## by 16 cm around a held grip. At the cross or the recoil that can put
## the knuckles behind the new elbow, or the rear fingers in the lead arm.
func _fit_coupled_palm_roll(arm: int, delta: float, finish: bool = false) -> void:
	var chain := _arms[arm]
	var other := _arms[1-arm]
	var shoulder := _bone_world(chain[0]).origin
	var elbow := _bone_world(chain[1]).origin
	var hand := _bone_world(chain[2])
	var far_shoulder := _bone_world(other[0]).origin
	var far_elbow := _bone_world(other[1]).origin
	var far_hand := _bone_world(other[2])
	var knuckles := 2.0*(_palm_left if arm == 0 else _palm_right)
	var far_knuckles := far_hand*(2.0*(_palm_right if arm == 0 else _palm_left))
	var knuckle := hand*knuckles
	var fold := (knuckle-hand.origin).normalized().dot((hand.origin-elbow).normalized())
	var local_step := skeleton.get_bone_pose_rotation(chain[2]).angle_to(_edge_previous[arm])
	if finish and fold > -0.14 and local_step < 0.90 and _rib_gap(elbow,hand.origin) > 1.10:
		return
	var spacing := _arm_clearance(shoulder,elbow,hand.origin,knuckle,far_shoulder,far_elbow,far_hand.origin,far_knuckles)
	var torso := _rib_gap(elbow,hand.origin)
	var clearance := _looks_height*0.15
	var local_grip := _support_hold if arm == 0 else _sword_grip.origin
	var anchor := hand*local_grip
	var blade := _bone_world(_arms[1][2])*_sword_grip
	var axis := -blade.basis.z.normalized()
	var upper := shoulder.distance_to(elbow)
	var lower := elbow.distance_to(hand.origin)
	var bind := _sword_grip_left if arm == 0 else _sword_grip
	var current := hand.basis.orthonormalized()
	var fore := _bone_world(chain[1]).basis.orthonormalized()
	# The steel has free axial roll, but not an instantaneous turn in the
	# world when the forearm underneath it changes bend plane.
	var rolling := not _blocking and ((has_melee("right") and not is_diagonal_swing("right")) or phase == "ABILITY")
	var previous := _last_grasp[arm] if rolling else fore*Basis(_edge_previous[arm])
	var carried := _transport_roll(previous,current,-bind.basis.z.normalized(),0.0)
	var old := current.y.slide(axis).signed_angle_to(carried.y.slide(axis),axis)
	var slew := maxf(0.025,delta*32.0)
	var side := 1.0 if arm == 1 else -1.0
	var across := (shoulder-far_shoulder).normalized()*side
	var crossing := smoothstep(-0.30,0.25,-axis.dot(across))
	# Before a returning forehand traverses the opposite shoulder,
	# the lead sleeve clears above the pumping rear sleeve. Use the
	# shaft's normal plane: this cannot move a contact along the steel.
	var plane := (Vector3.UP-global_basis.z*0.40).slide(axis).normalized()*side
	if fold > 0.05 and spacing > clearance and torso > 1.10 and absf(old) <= slew and crossing < 0.01 and local_step < 0.90:
		return
	var best := -INF
	var chosen := 0.0
	var target := hand.origin
	var selected_pole := elbow-shoulder
	var pole := elbow-shoulder
	# Follow the preceding visible palm around the *new shaft*. In
	# particular do not jump across the two equally valid palm normals
	# at vertical. Impose the angular bound on the grasp, not the blade.
	for k in range(-6,7):
		var turn := wrapf(old+float(k)*PI/6.0,-PI,PI)
		if k == 0:
			turn = wrapf(old+clampf(angle_difference(old,0.0),-slew,slew),-PI,PI)
		var basis := Basis(axis,turn)*hand.basis
		var wrist := anchor-basis*local_grip
		var ray := wrist-shoulder
		var d := ray.length()
		if d > upper+lower-0.004 or d < absf(upper-lower)+0.008: continue
		ray /= d
		var tangent := pole.slide(ray)
		if tangent.length_squared() < 0.000001: continue
		var along := (upper*upper-lower*lower+d*d)/(2.0*d)
		# At the rib surface vary the elbow and the grasp together: the
		# rotation that clears one wrist can otherwise fold the ulna inward.
		for lane in (5 if finish and torso < 1.14 else 1):
			const SWIVELS := [0.0,-0.66,0.66,-1.25,1.25]
			var swivel: float = SWIVELS[lane]
			var bend := shoulder+ray*along+tangent.normalized().rotated(ray,swivel)*sqrt(maxf(0.0,upper*upper-along*along))
			var fingers := wrist+basis*knuckles
			var posture := (fingers-wrist).normalized().dot((wrist-bend).normalized())
			var room := _arm_clearance(shoulder,bend,wrist,fingers,far_shoulder,far_elbow,far_hand.origin,far_knuckles)
			var advance := absf(angle_difference(old,turn))
			var order := (wrist-far_hand.origin).dot(plane)/_looks_height
			var elbow_order := (bend-far_elbow).dot(plane)/_looks_height
			var cost := maxf(0.0,0.16-posture)*2.2+absf(turn)*0.065+advance*0.11
			# Rolling around a real (off-centre) grasp changes the elbow. The
			# angular travel relevant to the skin is the new local wrist in
			# that relocated ulna frame, not just the turn about the shaft.
			var next_fore := Basis(_arc((hand.origin-elbow).normalized(),(wrist-bend).normalized()))*fore
			var local := next_fore.transposed()*basis.orthonormalized()
			var travel := local.get_rotation_quaternion().angle_to(_edge_previous[arm])
			cost += (7.0 if finish else 2.5)*maxf(0.0,travel-0.90)
			cost += maxf(0.0,advance-slew)*(1.75 if rolling else 0.22)
			cost += (maxf(0.0,0.13-order)*4.0+maxf(0.0,0.075-elbow_order))*crossing
			if finish:
				# The crossing elbow may have consumed the bend room of a
				# constrained rear wrist. Enforce a supported knuckle direction
				# on the achieved ulna, still at the very same grip centre.
				cost += 8.0*maxf(0.0,0.04-posture)
			# A preferred bend is never worth passing skin through skin.
			# Once the received pose is within the torso envelope, choose
			# a clear reachable branch before comparing its smoothness.
			var rib := _rib_gap(bend,wrist)
			cost += maxf(0.0,1.14-rib)*(10.0 if finish else 3.5)
			if finish:
				cost += 40.0*maxf(0.0,1.07-rib)+36.0*maxf(0.0,0.113-room/_looks_height)
			cost += absf(swivel)*0.085
			var score := minf(room/clearance,1.0)-cost
			if score > best:
				best = score
				chosen = turn
				target = wrist
				selected_pole = bend-shoulder
	if absf(chosen) > 0.00001 or selected_pole.distance_squared_to(pole) > 0.000001:
		_shift_grip_hand(arm,target,selected_pole)
		hand.origin = _bone_world(chain[2]).origin
		hand.basis = Basis(axis,chosen)*hand.basis
		_set_bone_world(chain[2],hand)

## A fitted clip's two wrists already grasp their authored shaft. Their
## independent crossfade, or a shorter weapon handle than the reference,
## is the only adjustment. Preserve the authored bank and elbow bend.
func _fit_baked_grasp() -> void:
	var main := _bone_world(_arms[1][2])
	var hilt := main * _sword_grip
	var support := _bone_world(_arms[0][2])
	var held := support * _sword_grip_left
	var desired := hilt * Vector3(0, 0, _rear_grip_depth())
	var acquiring := is_heavy_overhead() and _blend_time < BLEND_SECONDS and _swing_support_depth > 0.0
	if acquiring:
		# Independent arm fades can point the two sockets in opposite
		# directions before their clavicles settle. Roll the captured rear
		# clasp around the *same hilt* toward the authored 110-degree bank.
		var finish := Basis(Vector3.FORWARD,deg_to_rad(110.0))*_sword_grip_left.basis.inverse()
		var bank := _swing_support_roll.slerp(finish,smoothstep(0.0,BLEND_SECONDS,_blend_time))
		support.basis = (hilt.basis.orthonormalized()*bank).scaled_local(support.basis.get_scale())
	else:
		if desired.distance_squared_to(held.origin) < 0.000036 and held.basis.z.normalized().dot(hilt.basis.z.normalized()) > 0.997:
			return
		support.basis = Basis(_arc(held.basis.z.normalized(), hilt.basis.z.normalized())) * support.basis
	var wrist := desired - support.basis * _support_hold
	var ls := _bone_world(_arms[0][0]).origin
	var le := _bone_world(_arms[0][1]).origin
	var reach := ls.distance_to(le) + le.distance_to(support.origin)
	if wrist.distance_to(ls) > reach*0.995:
		var rs := _bone_world(_arms[1][0]).origin
		var re := _bone_world(_arms[1][1]).origin
		var offset := wrist-main.origin
		var coupled := _two_hand_wrist_target(main.origin,rs,(rs.distance_to(re)+re.distance_to(main.origin))*0.997,
			ls-offset,reach*0.995,-global_basis.z)
		_shift_grip_hand(1,coupled,re-rs)
		wrist = coupled+offset
	var pole := le-ls
	if acquiring:
		# While the authored clavicles crossfade, their provisional elbow
		# can lie directly on the new wrist ray. Transport the visible bend
		# on that ray; never let its projection switch sides in one sample.
		var line := (wrist-ls).normalized()
		var prior := _bend_previous[0].slide(line)
		var next := pole.slide(line)
		if prior.length_squared() > 0.0001 and next.length_squared() > 0.0001:
			var swivel := clampf(prior.signed_angle_to(next,line), -0.32, 0.32)
			pole = prior.rotated(line,swivel)
	_shift_grip_hand(0,wrist,pole)
	support.origin = _bone_world(_arms[0][2]).origin
	_set_bone_world(_arms[0][2],support)

## Both wrists are rigidly on one object. Their elbow circles still have
## a free coordinate: slide around those circles where the sleeves cross,
## not the hands along the handle. Rotation about shoulder->wrist leaves
## the tool, wrist centres and fixed segment lengths exactly unchanged.
func _separate_gripping_arms(delta: float) -> void:
	# The shoulders rotate independently of the capsule. A world-forward
	# offset from the sternum will not clear the turning rib cage.
	var left_shoulder := _bone_world(_arms[0][0]).origin
	var right_shoulder := _bone_world(_arms[1][0]).origin
	var mid := (left_shoulder+right_shoulder)*0.5
	var hips := (_bone_world(_legs[0][0]).origin+_bone_world(_legs[1][0]).origin)*0.5
	var up := (mid-hips).normalized()
	var transverse := (right_shoulder-left_shoulder).slide(up).normalized()
	var ribs := Basis(transverse,up,transverse.cross(up)).scaled_local(Vector3(0.216,0.145,0.182)*_looks_height)
	_rib_space = Transform3D(ribs,hips).affine_inverse()
	_rib_start = _rib_space*(hips.lerp(mid,0.22))
	_rib_end = _rib_space*(hips.lerp(mid,1.04))
	# Clearance is not always attainable by elbow swivel alone. The rear
	# hand can also roll on its cylindrical patch, without moving the hilt.
	# Do this before the elbow-circle solve so neither correction spends the
	# clearance just gained by the other.
	_fit_coupled_palm_roll(0,delta)
	if not _blocking:
		_fit_coupled_palm_roll(1,delta)
	var left := _bone_world(_arms[0][2])
	var right := _bone_world(_arms[1][2])
	var le := _bone_world(_arms[0][1]).origin
	var re := _bone_world(_arms[1][1]).origin
	var ls := _bone_world(_arms[0][0]).origin
	var rs := _bone_world(_arms[1][0]).origin
	var left_end := left*(2.0*_palm_left)
	var right_end := right*(2.0*_palm_right)
	var clearance := 0.135*_looks_height
	var blade_axis := -(right.basis*_sword_grip.basis).z.normalized()
	var crossing := smoothstep(-0.30,0.25,-blade_axis.dot((rs-ls).normalized()))
	var plane := (Vector3.UP-global_basis.z*0.40).slide(blade_axis).normalized()
	var gap := _arm_clearance(ls,le,left.origin,left_end,rs,re,right.origin,right_end)
	for arm in 2:
		var wrist := left if arm == 0 else right
		var shoulder := _bone_world(_arms[arm][0])
		var elbow := le if arm == 0 else re
		var axis := (wrist.origin-shoulder.origin).normalized()
		var offset := elbow-shoulder.origin
		var prior := _bend_previous[arm].slide(axis)
		var bend := offset.slide(axis)
		if minf(prior.length_squared(),bend.length_squared()) < 0.00001:
			continue
		# An angular offset relative to the provisional IK can change sign
		# at full extension. Carry the *visible elbow direction* onto this
		# frame's reachable circle; no hand, grip point or tip moves.
		var old := bend.signed_angle_to(prior,axis)
		var palm := (left_end-wrist.origin if arm == 0 else right_end-wrist.origin).normalized()
		var knuckle := (wrist.origin-elbow).normalized().dot(palm)
		var old_wrist := _edge_previous[arm]
		var fore := _bone_world(_arms[arm][1]).basis.orthonormalized()
		var wrist_basis := wrist.basis.orthonormalized()
		var step := (fore.transposed()*wrist_basis).get_rotation_quaternion().angle_to(old_wrist)
		var chosen := 0.0
		if gap < clearance or knuckle < -0.10 or crossing > 0.01 or step > 0.90 or _rib_gap(elbow,wrist.origin) < 1.10:
			var best := -INF
			for k in range(-5,6):
				var allowed := maxf(0.025,delta*25.0)
				var angle := old+clampf(angle_difference(old,float(k)*0.47),-allowed,allowed)
				var candidate := shoulder.origin+offset.rotated(axis,angle)
				var spacing := _arm_clearance(ls,candidate,left.origin,left_end,rs,re,right.origin,right_end) if arm == 0 else _arm_clearance(ls,le,left.origin,left_end,rs,candidate,right.origin,right_end)
				var folding := (wrist.origin-candidate).normalized().dot(palm)
				var rearward := (candidate-elbow).dot(global_basis.z)
				var inward := (candidate-elbow).dot(global_basis.x)*(1.0 if arm == 0 else -1.0)
				var cost := (0.008*absf(angle)+0.016*absf(angle_difference(old,angle)))*_looks_height
				cost += maxf(0.0,rearward+inward)*0.15+maxf(0.0,-0.10-folding)*0.14*_looks_height
				var local := (Basis(axis,angle)*fore).transposed()*wrist_basis
				cost += maxf(0.0,local.get_rotation_quaternion().angle_to(old_wrist)-0.90)*0.38*_looks_height
				var over := (re-candidate).dot(plane) if arm == 0 else (candidate-le).dot(plane)
				cost += maxf(0.0,0.16*_looks_height-over)*crossing*0.70
				cost += maxf(0.0,1.14-_rib_gap(candidate,wrist.origin))*0.46*_looks_height
				var score := minf(spacing,clearance)-cost
				if score > best:
					best = score
					chosen = angle
		var turn := wrapf(old+clampf(angle_difference(old,chosen),-delta*25.0,delta*25.0),-PI,PI)
		if absf(turn) < 0.0001:
			continue
		var rotate := Basis(axis,turn)
		shoulder.basis = rotate*shoulder.basis
		_set_bone_world(_arms[arm][0],shoulder)
		_set_bone_world(_arms[arm][2],wrist)
		if arm == 0:
			le = shoulder.origin+rotate*offset
			gap = _arm_clearance(ls,le,left.origin,left_end,rs,re,right.origin,right_end)

	_fit_coupled_palm_roll(0,delta,true)
	if not _blocking:
		_fit_coupled_palm_roll(1,delta,true)

	if not _blocking:
		_continuous_hilt_contact(1,delta)
	_continuous_hilt_contact(0,delta)

## For a chosen forearm and wrist rotation the grip and shaft are two
## fixed vectors in upper-arm space. The shoulder can carry them to the
## actual steel iff the grip has the right length and projection on the
## shaft. Solve those two scalar constraints nearest the preceding local
## angles, then reconstruct the shoulder frame from the two vectors. No
## damping of the *weapon* and no change to either segment length.
func _continuous_hilt_contact(arm: int, delta: float) -> void:
	var chain := _arms[arm]
	var hand := _bone_world(chain[2])
	var lower := _bone_world(chain[1])
	var upper := _bone_world(chain[0])
	var old_h := _edge_previous[arm]
	var old_l := _fore_previous[arm]
	var goal_h := skeleton.get_bone_pose_rotation(chain[2])
	var goal_l := skeleton.get_bone_pose_rotation(chain[1])
	var h_step := old_h.angle_to(goal_h)
	var l_step := old_l.angle_to(goal_l)
	var budget := clampf(delta*42.0,0.02,0.79)
	var prev_elbow := upper.origin+_bend_previous[arm]
	var moved := lower.origin.distance_to(prev_elbow)/_looks_height
	var travel := maxf(0.015,delta*10.8)
	if maxf(h_step,l_step) <= budget and moved <= travel: return
	var bind := _sword_grip_left if arm == 0 else _sword_grip
	var hold := _support_hold if arm == 0 else _sword_grip.origin
	var scale3 := hand.basis.get_scale()
	var anchor := hand*hold
	var axis := -(hand.basis*bind.basis).z.normalized()
	var grip := hold*scale3
	var humerus := upper.affine_inverse()*lower.origin*scale3
	var ulna := lower.affine_inverse()*hand.origin*scale3
	var collar_id := skeleton.get_bone_parent(chain[0])
	var collar := _bone_world(collar_id)
	var reach := upper.origin-collar.origin
	var other := _arms[1-arm]
	var os := _bone_world(other[0]).origin
	var oe := _bone_world(other[1]).origin
	var oh := _bone_world(other[2])
	var fingers := 2.0*(_palm_left if arm == 0 else _palm_right)*scale3
	var okn := oh*(2.0*_palm_right if arm == 0 else 2.0*_palm_left)
	var min_clear := minf(0.15*_looks_height,_arm_clearance(upper.origin,lower.origin,hand.origin,hand.origin+hand.basis.orthonormalized()*fingers,os,oe,oh.origin,okn))
	var hand_rest := _hand_rest_inverse[arm].transposed().get_rotation_quaternion()
	var fore_rest := skeleton.get_bone_rest(chain[1]).basis.get_rotation_quaternion()
	var best := 5.0*maxf(0.0,maxf(h_step,l_step)-budget)+8.0*maxf(0.0,moved-travel)+0.02
	var rolling := not _blocking and ((has_melee("right") and not is_diagonal_swing("right")) or phase == "ABILITY")
	var continuity := 3.0 if rolling else 0.0
	var carried := Quaternion.IDENTITY
	if rolling:
		var palm_frame := hand.basis.orthonormalized()
		carried = _transport_roll(_last_grasp[arm],palm_frame,-bind.basis.z.normalized(),0.0).get_rotation_quaternion()
		best += continuity*maxf(0.0,carried.angle_to(palm_frame.get_rotation_quaternion())-budget)
	var solved := false
	var result_u: Transform3D
	var result_l: Transform3D
	var result_h: Transform3D
	var uh := minf(1.0,budget/maxf(0.001,h_step))
	var ul := minf(1.0,budget/maxf(0.001,l_step))
	for sample in 7:
		var h := old_h.slerp(goal_h,uh*(0.20 if sample%2==0 else 0.88))
		var l := old_l.slerp(goal_l,ul*(0.20 if sample%3==0 else 0.88))
		if sample > 2:
			var side := 1.0 if sample%2 == 0 else -1.0
			h = Quaternion(Vector3.BACK if sample > 4 else Vector3.RIGHT,0.37*side)*h
		var mount := reach
		for it in 7:
			var shoulder := collar.origin+mount
			var p := anchor-shoulder
			var hand_q := l*h
			var t := hand_q*(-bind.basis.z.normalized())
			var b := hand_q*grip
			var offset := l*ulna+b
			var k := humerus+offset
			var d := 0.5*(k.length_squared()-p.length_squared())
			var z := t.dot(k)-axis.dot(p)
			if absf(d)<0.000008*_looks_height*_looks_height and absf(z)<0.00002*_looks_height:
				var x := k.slide(t).normalized()
				var y := p.slide(axis).normalized()
				if minf(x.length_squared(),y.length_squared()) < 0.5: break
				var ub := Basis(y,axis.cross(y),axis)*Basis(x,t.cross(x),t).transposed()
				var elbow := shoulder+ub*humerus
				var lb := ub*Basis(l)
				var wrist := elbow+lb*ulna
				var hb := lb*Basis(h)
				var f := wrist+hb*fingers
				if (wrist-elbow).normalized().dot((f-wrist).normalized()) < -0.16: break
				if absf(h.dot(hand_rest)) < 0.24 or absf(l.dot(fore_rest)) < 0.105: break
				if _arm_clearance(shoulder,elbow,wrist,f,os,oe,oh.origin,okn) < min_clear-0.0003 or _rib_gap(elbow,wrist)<1.08: break
				var cost := 5.0*maxf(0.0,maxf(old_h.angle_to(h),old_l.angle_to(l))-budget)
				if rolling:
					cost += continuity*maxf(0.0,carried.angle_to(hb.get_rotation_quaternion())-budget)
				cost += 8.0*maxf(0.0,elbow.distance_to(prev_elbow)/_looks_height-travel)
				cost += 0.10*(goal_h.angle_to(h)+goal_l.angle_to(l))+1.3*mount.distance_to(reach)/_looks_height
				if cost < best:
					best = cost
					solved = true
					result_u = Transform3D(ub.scaled_local(scale3),shoulder)
					result_l = Transform3D(lb.scaled_local(scale3),elbow)
					result_h = Transform3D(hb.scaled_local(scale3),wrist)
				break
			# Two constraint gradients over forearm, wrist and clavicle
			# rotations. The collar has lower mobility than either hinge.
			var df := offset.cross(k)
			var dh := b.cross(k)
			var dc := mount.cross(p)
			var zf := t.cross(humerus)
			var zh := t.cross(k-b)
			var zc := mount.cross(axis)
			var a00 := df.length_squared()+dh.length_squared()+0.45*dc.length_squared()+0.000001
			var a11 := zf.length_squared()+zh.length_squared()+0.45*zc.length_squared()+0.000001
			var a01 := df.dot(zf)+dh.dot(zh)+0.45*dc.dot(zc)
			var det := a00*a11-a01*a01
			if det < 0.000000001: break
			var m := (z*a01-d*a11)/det
			var n := (d*a01-z*a00)/det
			var dcq := _hilt_increment((dc*m+zc*n)*0.45)
			mount = dcq*mount
			if mount.distance_to(reach) > 0.075*_looks_height: break
			h = l.inverse()*_hilt_increment(dh*m+zh*n)*l*h
			l = _hilt_increment(df*m+zf*n)*l
		if solved and best < 0.08: break
	if solved:
		collar.basis = Basis(_arc(reach.normalized(),(result_u.origin-collar.origin).normalized()))*collar.basis
		_set_bone_world(collar_id,collar)
		_set_bone_world(chain[0],result_u)
		_set_bone_world(chain[1],result_l)
		_set_bone_world(chain[2],result_h)

func _hilt_increment(v: Vector3) -> Quaternion:
	var angle := v.length()
	return Quaternion(v/angle,minf(angle,0.38)) if angle>0.0000005 else Quaternion.IDENTITY

func _rib_gap(elbow: Vector3, wrist: Vector3) -> float:
	return _sleeve_gap(_rib_space*elbow,_rib_space*wrist,_rib_start,_rib_end)

func _arm_clearance(ls: Vector3, le: Vector3, lw: Vector3, lh: Vector3, rs: Vector3, re: Vector3, rw: Vector3, rh: Vector3) -> float:
	# The wrist is a joint, not the centre of a straight elbow->knuckle
	# capsule: its flexion can expose a patch of ulna that chord never sees.
	var fore := _sleeve_gap(le,lw,re,rw)
	var upper := minf(_sleeve_gap(ls,le,re,rw),_sleeve_gap(le,lw,rs,re))
	var hands := minf(_sleeve_gap(lw,lh,re,rw),_sleeve_gap(le,lw,rw,rh))
	hands = minf(hands,minf(_sleeve_gap(lw,lh,rs,re),_sleeve_gap(ls,le,rw,rh))-0.020*_looks_height)
	return minf(fore,minf(upper,hands))

func _sleeve_gap(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> float:
	# Segment/segment distance without allocating an array of witnesses
	# inside the bend-plane search. Arms have nonzero import lengths.
	var u := b-a
	var v := d-c
	var w := a-c
	var uu := u.length_squared()
	var vv := v.length_squared()
	var uv := u.dot(v)
	var uw := u.dot(w)
	var vw := v.dot(w)
	var denom := uu*vv-uv*uv
	var s := clampf((uv*vw-vv*uw)/denom,0.0,1.0) if denom > 0.00000001 else 0.0
	var t := clampf((uv*s+vw)/maxf(vv,0.0000001),0.0,1.0)
	s = clampf((uv*t-uw)/maxf(uu,0.0000001),0.0,1.0)
	return (w+u*s-v*t).length()

## The support elbow works out and down from its shoulder. World-up crossed
## with the wrist line alone would change sides as the grip passes overhead.
func _rear_elbow_plane(to_wrist: Vector3) -> Vector3:
	var axis := to_wrist.normalized()
	var outward := -global_basis.x.normalized()
	var plane := (outward*0.85+Vector3.UP.cross(axis)*0.6-Vector3.UP*0.6).slide(axis)
	return plane if plane.length_squared() > 0.001 else (-global_basis.z).slide(axis)

## A hilt fixes its centre and axis but not its roll. Resolve the shaft
## into elevation and azimuth in the elbow hinge frame: elevation flexes
## the wrist, azimuth is shared with the ulna. Near a vertical in this
## frame the shaft has no unique azimuth. Carry that roll through the pole
## rather than letting an almost zero projection reverse the hand.
func _fit_edge_wrist(arm: int, axis: Vector3, grip: Transform3D, delta: float,
		contact := Vector3.INF) -> void:
	var chain := _arms[arm]
	var upper := _bone_world(chain[0])
	var lower := _bone_world(chain[1])
	var hand := _bone_world(chain[2])
	var ulna := (hand.origin-lower.origin).normalized()
	var hinge := upper.basis.x.slide(ulna).normalized()
	if hinge.length_squared() < 0.5:
		hinge = lower.basis.x.slide(ulna).normalized()
	var forearm := Basis(hinge,ulna,hinge.cross(ulna))
	var rest := _hand_rest_inverse[arm].transposed()
	var neutral_axis := -(forearm*rest*grip.basis).z.normalized()
	var across := axis.slide(ulna)
	var yaw := atan2(ulna.dot(neutral_axis.cross(across)),neutral_axis.dot(across))
	if not _edge_valid[arm]:
		_edge_azimuth[arm] = yaw
		_edge_roll[arm] = clampf(yaw*0.58,-1.44,1.44)
		_edge_valid[arm] = true
	var separation := absf(angle_difference(_edge_azimuth[arm],yaw))
	var stride := minf(separation,delta*(14.0+29.0*across.length()))
	_edge_azimuth[arm] = rotate_toward(_edge_azimuth[arm],yaw,stride)
	var plane := Basis(ulna,_edge_azimuth[arm])*forearm*rest
	var level := -(plane*grip.basis).z.normalized()
	var incline := asin(clampf(axis.dot(ulna),-1.0,1.0))-asin(clampf(level.dot(ulna),-1.0,1.0))
	var worn := Basis(level.cross(ulna).normalized(),incline)*plane
	worn = Basis(_arc(-(worn*grip.basis).z.normalized(),axis))*worn
	var wanted := clampf(_edge_azimuth[arm]*0.58,-1.44,1.44)
	_edge_roll[arm] = move_toward(_edge_roll[arm],wanted,delta*25.0)
	forearm = forearm*Basis(Vector3.UP,_edge_roll[arm])
	lower.basis = forearm.scaled_local(lower.basis.get_scale())
	_set_bone_world(chain[1],lower)
	# Twist is the only free coordinate of a rigid grip. Damping an entire
	# wrist quaternion here also damps the edge direction -- it makes the
	# tip lead during the chamber and leaves replica steel behind on contact.
	# Transport both frames onto their solved axes before sharing roll.
	var fore_local := skeleton.get_bone_pose_rotation(chain[1])
	var old_lower := Basis(_fore_previous[arm])
	var fitted_fore := _transport_roll(old_lower,Basis(fore_local),Vector3.UP,delta*26.0)
	skeleton.set_bone_pose_rotation(chain[1],fitted_fore.get_rotation_quaternion())
	var mount := _bone_world(chain[1]).basis.orthonormalized()
	var hand_local := mount.transposed()*worn
	var shaft_local := -grip.basis.z.normalized()
	var fitted := _transport_roll(Basis(_edge_previous[arm]),hand_local,shaft_local,delta*32.0)
	# Avoid a knuckle line facing back up the forearm. Treat the two
	# projection lengths as leverage: at full extension a shaft along the
	# ulna imposes a right angle on the palm without requiring any roll.
	var local_axis := (fitted*shaft_local).normalized()
	var knuckles := fitted.y.normalized()
	var desired := Vector3.UP.slide(local_axis)
	var actual := knuckles.slide(local_axis)
	var base := knuckles.dot(local_axis)*Vector3.UP.dot(local_axis)
	var amplitude := desired.length()*actual.length()
	if knuckles.dot(Vector3.UP) < -0.16 and amplitude > 0.001:
		var angle := actual.signed_angle_to(desired,local_axis)
		var permitted := acos(clampf((-0.16-base)/amplitude,-1.0,1.0))
		fitted = Basis(local_axis,signf(angle)*maxf(0.0,absf(angle)-permitted))*fitted
	# Give excessive axial twist back to the forearm without moving the
	# hand or its steel. For q relative to rest, the scalar component after
	# an ulna turn a is w*cos(a/2)+y*sin(a/2). Pick the smallest transfer
	# attaining the wrist limit. Wrist flexion does not change.
	var relative := (fitted*rest.transposed()).get_rotation_quaternion()
	if relative.w < 0.0:
		relative = -relative
	const WRIST_MARGIN := 0.300706 # cos(145 degrees / 2)
	if relative.w < WRIST_MARGIN:
		var span := Vector2(relative.y,relative.w).length()
		if span > WRIST_MARGIN:
			var peak := atan2(relative.y,relative.w)
			var tolerance := acos(WRIST_MARGIN/span)
			var transfer := signf(peak)*maxf(0.0,absf(peak)-tolerance)*2.0
			var extra := Basis(Vector3.UP,transfer)
			skeleton.set_bone_pose_rotation(chain[1],(fitted_fore*extra).get_rotation_quaternion())
			fitted = extra.transposed()*fitted
	skeleton.set_bone_pose_rotation(chain[2],fitted.get_rotation_quaternion())
	if contact != Vector3.INF:
		hand = _bone_world(chain[2])
		var wrist := contact-hand.basis*grip.origin
		var reach := upper.origin.distance_to(lower.origin)+lower.origin.distance_to(hand.origin)
		if upper.origin.distance_to(wrist) > reach*0.992:
			var primary := _bone_world(_arms[1][2])
			var shoulder := _bone_world(_arms[1][0]).origin
			var elbow := _bone_world(_arms[1][1]).origin
			var span := elbow.distance_to(shoulder)+elbow.distance_to(primary.origin)
			var shift := wrist-primary.origin
			var coupled := _two_hand_wrist_target(primary.origin,shoulder,span*0.995,upper.origin-shift,reach*0.992,-global_basis.z)
			_shift_grip_hand(1,coupled,elbow-shoulder)
			wrist = coupled+shift
		if wrist.distance_squared_to(hand.origin) > 0.00000025:
			_shift_grip_hand(0,wrist,_rear_elbow_plane(wrist-upper.origin))

## Moving a shared grip a few millimetres may require a new IK bend but
## not a fresh forearm twist. Re-solving the other hand alone used to reset
## its skin roll at the two-reach boundary, even at a stationary hilt.
func _shift_grip_hand(arm: int, wrist: Vector3, pole: Vector3) -> void:
	var chain := _arms[arm]
	var lower := _bone_world(chain[1])
	var hand := _bone_world(chain[2])
	var direction := (hand.origin-lower.origin).normalized()
	_solve_limb(chain,wrist,hand.basis,pole)
	var bent := _bone_world(chain[1])
	var settled := _bone_world(chain[2])
	bent.basis = Basis(_arc(direction,(settled.origin-bent.origin).normalized()))*lower.basis
	_set_bone_world(chain[1],bent)
	_set_bone_world(chain[2],settled)

## Longitudinal roll is free at the two arm segments: U*A, A^-1*L*B,
## B^-1*H have exactly the original wrist, elbow and weapon frame. The
## imported elbow/wrist translations are along local +Y. Share the roll
## along the whole chain instead of flipping a nearly reversed wrist.
func _balance_ulna_roll(arm: int) -> void:
	var chain := _arms[arm]
	var fore := skeleton.get_bone_pose_rotation(chain[1])
	var hand := skeleton.get_bone_pose_rotation(chain[2])
	var fore_rest := skeleton.get_bone_rest(chain[1]).basis.get_rotation_quaternion()
	var hand_rest := _hand_rest_inverse[arm].transposed().get_rotation_quaternion()
	if absf(fore.dot(_fore_previous[arm])) > .95 and absf(hand.dot(_edge_previous[arm])) > .95 \
			and absf(fore.dot(fore_rest)) > .18 and absf(hand.dot(hand_rest)) > .30:
		return
	var upper := skeleton.get_bone_pose_rotation(chain[0])
	var upper_rest := skeleton.get_bone_rest(chain[0]).basis.get_rotation_quaternion()
	var a := _share_axial(upper,fore,_upper_previous[arm],_fore_previous[arm],upper_rest,fore_rest,.09,.18)
	upper = upper*a
	fore = a.inverse()*fore
	var b := _share_axial(fore,hand,_fore_previous[arm],_edge_previous[arm],fore_rest,hand_rest,.18,.30)
	fore = fore*b
	hand = b.inverse()*hand
	# A transfer away from the palm can be carried by the shoulder even
	# when the elbow is already near the end of its comfortable arc.
	var c := _share_axial(upper,fore,_upper_previous[arm],_fore_previous[arm],upper_rest,fore_rest,.09,.18)
	skeleton.set_bone_pose_rotation(chain[0],upper*c)
	skeleton.set_bone_pose_rotation(chain[1],c.inverse()*fore)
	skeleton.set_bone_pose_rotation(chain[2],hand)


## Exact 1-D maximin on an axial twist. For Q(a)=(0,sin(a/2),0,cos(a/2)),
## closeness to each reference is |w*cos(a/2) +/- y*sin(a/2)|. The least
## satisfied constraint peaks either at its own maximum or where two
## constraints meet. No angle wrapping, discrete roll choices or IK retries.
static func _share_axial(p: Quaternion, d: Quaternion, old_p: Quaternion, old_d: Quaternion,
		rest_p: Quaternion, rest_d: Quaternion, p_floor: float, d_floor: float) -> Quaternion:
	var q0 := old_p.inverse()*p
	var q1 := d*old_d.inverse()
	var q2 := rest_p.inverse()*p
	var q3 := d*rest_d.inverse()
	var xx := Vector4(q0.w/.94, q1.w/.94, q2.w/p_floor, q3.w/d_floor)
	var yy := Vector4(-q0.y/.94, q1.y/.94, -q2.y/p_floor, q3.y/d_floor)
	var base := xx.abs()
	var best := base[base.min_axis_index()]
	if best >= 1.0:
		return Quaternion.IDENTITY
	var solution := Vector2.RIGHT
	for i in 4:
		for j in range(i,4):
			for sign_index in (1 if j == i else 2):
				var v := Vector2(xx[i],yy[i])
				if j != i:
					var sign_j := 1.0 if sign_index == 0 else -1.0
					v = (v + sign_j*Vector2(xx[j],yy[j])).orthogonal()
				if v.length_squared() < .0000001:
					continue
				v = v.normalized()
				var margins := (xx*v.x + yy*v.y).abs()
				var score := minf(1.03,margins[margins.min_axis_index()]) - absf(v.y)*.008
				if score > best:
					best = score
					solution = v
	return Quaternion(0.0,solution.y,0.0,solution.x)

## Limit only elbow swivel. A fast change in the projected IK pole can
## otherwise swap sides while the wrist has hardly moved. Transporting a
## bend around the shoulder-to-wrist line costs no reach or blade travel.
func _transport_elbow(arm: int, delta: float) -> void:
	var chain := _arms[arm]
	var shoulder := _bone_world(chain[0])
	var wrist := _bone_world(chain[2])
	var span := wrist.origin-shoulder.origin
	if span.length_squared() < 0.00001:
		return
	var axis := span.normalized()
	var bend := (_bone_world(chain[1]).origin-shoulder.origin).slide(axis)
	var prior := _bend_previous[arm].slide(axis)
	if minf(bend.length_squared(),prior.length_squared()) < 0.000025:
		return
	var advance := prior.signed_angle_to(bend,axis)
	var limit := delta*34.0
	if absf(advance) <= limit:
		return
	shoulder.basis = Basis(axis,clampf(advance,-limit,limit)-advance)*shoulder.basis
	_set_bone_world(chain[0],shoulder)
	_set_bone_world(chain[2],wrist)

func _transport_roll(prior: Basis, goal: Basis, axis: Vector3, max_roll: float) -> Basis:
	var line := (goal*axis).normalized()
	var carried := Basis(_arc((prior*axis).normalized(),line))*prior
	var witness := Vector3.RIGHT if absf(axis.x) < 0.8 else Vector3.UP
	var turn := (carried*witness).slide(line).signed_angle_to((goal*witness).slide(line),line)
	return Basis(line,clampf(turn,-max_roll,max_roll))*carried

## Rear palm centres on usable material, not on an imaginary common pommel:
## leather to +Z .27 on steel, wood to .20 on the branch, .15 on the spear.
func _rear_grip_depth() -> float:
	match sword_index:
		# In the raised guard the little finger rolls toward the sawn end.
		# Seat it a centimetre farther along the shaft, not on the end cap.
		4: return 0.145 if _blocking else 0.16
		# The pinky pad sits another 50 mm behind this centre. The leather
		# ends at +150 mm; the knob beyond it is not a gripping surface.
		6: return 0.098
	return 0.195

## The gait clips swing an empty arm right past the hip. Keep the loaded
## elbow bent and take only a little of that swing, in the visible body's
## frame (the movement heading can turn before the shoulders do).
func _pose_shield_carry() -> void:
	var facing := Basis(Vector3.UP,_body_yaw)
	var shoulder := _bone_world(_arms[0][0]).origin
	var hand := _bone_world(_arms[0][2]).origin
	var swing := (shoulder-hand).dot(facing.z)/_looks_height
	var offset := Vector3(-0.13,-0.30,-0.22).lerp(Vector3(-0.13,-0.43,-0.11),_rest_weight)
	offset += Vector3(0,0.055,-0.14)*swing
	# The forearm drops at ease. Tip the bar with it instead of folding the
	# wrist to keep the rim vertical, and turn the face out past the thigh.
	var arm := facing*Basis(Vector3.RIGHT,-0.08-0.24*_rest_weight+0.18*swing)
	var board := arm*Basis(Vector3.UP,deg_to_rad(52.0+24.0*_rest_weight))
	var palm := _bar_hand_basis(board.y,0,-arm.z,-arm.x)
	_solve_limb(_arms[0],shoulder+facing*(offset*_looks_height),palm,facing*Vector3(-0.28,-0.55,1.0))
	# Seat the actual variant on the solved fist. Unlike a raised guard the
	# carry has no fixed plane to reach, so the fist can balance the centre.
	var grip := _bone_world(_arms[0][2])*_sword_grip_left.origin
	_board_hold_y = 0.0
	_place_shield(board,grip-board.z*float(active_shield.grip_depth()))

func _update_shield_pose(free_stance: bool) -> void:
	if active_shield == null:
		return
	if not shield_equipped:
		active_shield.set_active(false)
		return
	active_shield.set_active(true)
	var shield_radius := float(active_shield.radius())
	if not is_consuming():
		# The board scales by variant, but fingers scale with the wearer.
		var bar_radius := Shield.GRIP_RADIUS*shield_radius/(Shield.RADIUS*_looks_height)
		var wrap := MeleeGrip.STEEL if bar_radius > 0.024 else MeleeGrip.SLIM
		_sword_grip_left.origin = MeleeGrip.socket_center(0,wrap)
		_digit_contact.wrap(0,wrap)
	if free_stance:
		_pose_shield_carry()
		return
	var size_delta := shield_radius-Shield.RADIUS
	# A shield skill presents the boss toward the target.
	if is_ability() and ability_source.begins_with("Shield_"):
		var forward := _aim_point-global_position
		forward.y = 0.0
		if forward.length_squared() < 0.0001:
			forward = -global_basis.z
			forward.y = 0.0
		forward = forward.normalized()
		var hand := _bone_world(_arms[0][2])
		var basis := Basis.looking_at(forward,Vector3.UP)
		var center := hand.origin+forward*(0.10+size_delta*0.4)+Vector3.UP*0.03
		# The shove is driven from the body, not from the wrist: a clip that
		# draws the hand back to the chest would carry the disc through the
		# torso and the helmet. Push the disc out until its plane clears the
		# chest and head, and solve the arm onto the pushed wrist.
		var chest := _bone_world(_bones.spine_03).origin
		var head := _bone_world(_bones.Head).origin
		var needed := maxf((chest-global_position).dot(forward)+ABILITY_SHIELD_CHEST_CLEAR,
			(head-global_position).dot(forward)+ABILITY_SHIELD_HEAD_CLEAR)
		# A low shield (the ground slam) passes the legs, not the head, so the
		# bones that actually share its height set the clearing distance.
		var gated := shield_radius*0.8+0.15
		var torso_clear := needed
		var painted_clear := torso_clear
		var clear_start := gated-0.08
		var clear_end := gated+0.08
		if ability_id == "shield_slam" and shield_variant == 2 and _phase_time < float(AbilityRules.by_index(ability_index).cues[0].at):
			# The tower drops over a metre on its way to contact. It crosses
			# a knee-width in one frame: lead with the rim, bringing the real
			# grip forward over the board radius, not all at once at the knee.
			clear_start = gated
			clear_end = gated+shield_radius
		for side in 2:
			for joint in 2:
				var leg := _bone_world(_legs[side][joint]).origin
				var gap := absf(center.y-leg.y)
				var leg_clear := (leg-global_position).dot(forward)+ABILITY_SHIELD_LEG_CLEAR
				# Keep the passive barrier's existing threshold. The painted
				# arm must not instantly retract by the full knee clearance as
				# the rim passes that height. Let the fist draw back over the
				# thickness of a knee, with the same extremes above and below.
				var near_leg := 1.0-smoothstep(clear_start,clear_end,gap)
				painted_clear = maxf(painted_clear,lerpf(torso_clear,leg_clear,near_leg))
				if gap <= gated:
					needed = maxf(needed,leg_clear)
		var ahead := (center-global_position).dot(forward)
		var physical := center+forward*maxf(0.0,needed-ahead)
		center += forward*maxf(0.0,painted_clear-ahead)
		_fit_shield_hand(basis,center,physical)
		return
	if _blocking:
		var forward := _block_forward
		forward.y = 0.0
		if forward.length_squared() < 0.0001:
			forward = -global_basis.z
		forward = forward.normalized()
		var right := global_basis.x
		var chest := _bone_world(_bones.spine_03).origin
		# Keep the shield clear of the weapon hand behind it: the one-handed
		# guard bracer reaches almost to the face, so a close carry clips it.
		# Crouching brings that hand further forward relative to the chest.
		var reach := 0.58+size_delta+0.06*_crouch_amount
		# The board goes where the eye is: raised overhead against a blow coming
		# down, level against one from the front (`Combat.block_normal`).
		var guard := _block_normal
		if guard.length_squared() < 0.0001:
			guard = forward
		guard = guard.normalized()
		var center := chest+guard*reach+Vector3.UP*0.02-right*0.08
		# The route owns the guard ray; the feet can still face the strike.
		# Preserve -Z exactly and project the rim into the plane of the board.
		# Body right also stays well defined looking straight up or down.
		var rim := right.slide(guard)
		if rim.length_squared() < 0.000001:
			var up_hint := Vector3.UP if absf(guard.y) < 0.9 else Vector3.FORWARD
			rim = guard.cross(up_hint)
		rim = rim.normalized()
		_fit_shield_hand(Basis(rim, rim.cross(guard), -guard), center)
	else:
		# Other actions own the arm path. Keep the face outside the wrist.
		var hand := _bone_world(_arms[0][2])
		var outward := -global_basis.x
		var basis := Basis.looking_at(outward,Vector3.UP)
		var carry := 0.18+size_delta*0.5
		_fit_shield_hand(basis,hand.origin+outward*carry+Vector3.UP*0.02)

func _relax_shield_sword_wrist() -> void:
	# With a raised board the sword is not the striking hand. Let the palm
	# give toward the forearm instead of folding the wrist over the bracer.
	var hand := _bone_world(_arms[1][2])
	var forearm := (hand.origin-_bone_world(_arms[1][1]).origin).normalized()
	var palm := (_bone_world(_bones.middle_01_r).origin-hand.origin).normalized()
	var bend := palm.angle_to(forearm)
	if bend > PI*0.5:
		var ease := (bend-PI*0.5)/bend
		hand.basis = Basis(Quaternion.IDENTITY.slerp(_arc(palm,forearm),ease))*hand.basis
		_set_bone_world(_arms[1][2],hand)

func _place_shield(board: Basis, center: Vector3, physical: Vector3 = Vector3.INF) -> void:
	_board_target = Transform3D(board,physical if physical.is_finite() else center)
	active_shield.global_transform = _board_target
	var offset := _board_target.affine_inverse()*center if physical.is_finite() else Vector3.ZERO
	active_shield.present_offset(Transform3D(Basis.IDENTITY,offset))

## Keep the physical blocker on the guard plane and reach the real handle
## behind it. The bar permits a little travel toward the nearer shoulder.
func _fit_shield_hand(board: Basis, center: Vector3, physical: Vector3 = Vector3.INF) -> void:
	_place_shield(board,center,physical)
	if is_consuming():
		return
	var handle := center+board.z*float(active_shield.grip_depth())
	var shoulder := _bone_world(_arms[0][0]).origin
	var elbow := _bone_world(_arms[0][1]).origin
	var hand := _bone_world(_arms[0][2])
	var half_travel := Shield.GRIP_LENGTH*0.5*float(active_shield.radius())/Shield.RADIUS-0.042
	_board_hold_y = clampf((shoulder-handle).dot(board.y),-half_travel,half_travel)
	handle += board.y*_board_hold_y
	var basis := _bar_hand_basis(board.y,0,handle-elbow,-board.z)
	var wrist := handle-basis.scaled_local(hand.basis.get_scale())*_sword_grip_left.origin
	# At full extension a wrist solve alone clamps short of the bar. Let the
	# clavicle reach only as much as needed, without lengthening either bone or
	# pulling the board and its collision plane back toward a short character.
	var reach := shoulder.distance_to(elbow)+elbow.distance_to(hand.origin)-0.003
	if shoulder.distance_squared_to(wrist) > reach*reach:
		var collar := _bone_world(_bones.clavicle_l)
		var span := shoulder-collar.origin
		var dest := wrist-collar.origin
		var angle := span.angle_to(dest)
		if angle > 0.001 and span.length_squared() > 0.0001 and dest.length_squared() > 0.0001:
			var cosine := (span.length_squared()+dest.length_squared()-reach*reach)/(2.0*span.length()*dest.length())
			var need := clampf(angle-acos(clampf(cosine,-1.0,1.0)),0.0,deg_to_rad(45.0))
			collar.basis = Basis(Quaternion.IDENTITY.slerp(_arc(span.normalized(),dest.normalized()),need/angle))*collar.basis
			_set_bone_world(_bones.clavicle_l,collar)
	var pole := elbow-shoulder
	if _blocking or (is_ability() and ability_source.begins_with("Shield_") and not _ability_fitted_arms):
		# During a punch the wrist crosses the old dangling elbow's line on
		# the small board. Use a forward-action bend plane throughout.
		pole = -global_basis.x*0.80+global_basis.z*0.15-Vector3.UP*0.28
	_solve_limb(_arms[0],wrist,basis,pole)

## A round bar fixes the grip axis but not its roll. Turn the measured
## wrist-to-knuckle direction into the plane of approach rather than assigning
## a prop's axes directly to an anatomically unrelated wrist frame.
func _bar_hand_basis(axis: Vector3, side: int, approach: Vector3, fallback: Vector3) -> Basis:
	var across := approach.slide(axis)
	if across.length_squared() < 0.0004:
		across = fallback.slide(axis)
	if across.length_squared() < 0.000001:
		across = global_basis.x.slide(axis) if absf(global_basis.x.dot(axis)) < 0.9 else global_basis.y.slide(axis)
	var x := across.normalized()*(1.0 if side == 0 else -1.0)
	var grip := _sword_grip_left if side == 0 else _sword_grip
	return Basis(x,(-axis).cross(x),-axis)*grip.basis.inverse()

## READY wears the whole authored crouch. Keep that upper-body base at the
## instant of the press, then hand it over to the raise (and back on recovery).
## The pelvis and legs still get exactly one crouch correction downstream.
func _blend_bow_crouch_upper(amount: float) -> void:
	for bone in _bone_count:
		if bone not in _leg_bones:
			skeleton.set_bone_pose(bone,skeleton.get_bone_pose(bone).interpolate_with(_crouch_pose[bone],amount))


func _ranged_carry_weight() -> float:
	if phase == "READY": return _rest_weight
	if phase in ["DRAWING", "HOLDING", "RELEASE", "RECOVER"]:
		var residual := _rest_draw_from * (1.0 - _archery_weight())
		if phase == "RECOVER": residual *= 1.0 - smoothstep(0.0, recover_seconds(), _phase_time)
		return residual
	return 0.0

## Fit the equipped piece to the current performance, not a captured HOLDING
## pose. The release anchor follows this sample's body and the aim is solved
## from it, so a canted bow still sends its real shaft down the sight line.
func _pose_bow_skill() -> void:
	var beat := _bow_loose_phase()
	var kick := smoothstep(0.0,0.13,beat.x)*(1.0-smoothstep(0.19,0.72,beat.x))
	var tension := 1.0 - smoothstep(0.0,0.16,beat.x) + beat.y*smoothstep(0.48,1.0,beat.x)
	var left := _bone_world(_arms[0][2])
	var girth := left.basis.get_scale()
	if is_crossbow():
		# The stock solves both wrists and recoils into the shoulder. Never
		# fit a string elbow to a crossbow, even for a shared bow-family skill.
		_pose_crossbow(true,girth,"RELEASE",beat.x*release_seconds(),tension)
		return
	var fit := girth.y
	var anchor := _jaw_anchor()
	var cant := 0.0
	var depth := 0.038
	match ability_id:
		"snap_shot":
			anchor -= Vector3.UP * (0.30 * fit)
			cant = -0.62
		"piercing_shot":
			anchor -= Vector3.UP * (0.07 * fit)
			cant = 0.34
			depth = 0.085
		"twin_nock": cant = 0.22
		"rain_of_ash": anchor += Vector3.UP * (0.055 * fit)
	var frame := _bow_aim(anchor)*Basis(Vector3.FORWARD,cant)
	var grip := anchor - frame.z * ((Bow.DRAW_DISTANCE-depth*kick)*fit)
	# Only the last distinct beat reloads. A simultaneous fan and a rapid
	# series keep their authored cues, without inventing extra projectiles.
	if beat.y == 0.0 and beat.x >= 0.20:
		_pose_bow_reload((beat.x-0.20)/0.80,girth,frame,grip,anchor+frame.z*((0.11-depth)*kick*fit),1.0)
		return
	var left_pole := _bone_world(_arms[0][1]).origin - _bone_world(_arms[0][0]).origin
	_ranged_palm(0,grip,left_pole,frame.y+frame.x*0.32,1.0)
	active_bow.global_transform = Transform3D(frame.scaled_local(girth),_bone_world(_arms[0][2])*_palm_left)
	active_bow.set_draw(tension)
	var contact := active_bow.get_nock_position() + frame.z*((1.0-tension)*(Bow.DRAW_DISTANCE-Bow.BRACE_DISTANCE)+0.11*kick)*fit
	var right_pole := _bone_world(_arms[1][1]).origin - _bone_world(_arms[1][0]).origin
	_ranged_palm(1,contact,right_pole+frame.x*(kick*0.16*fit),frame.y,1.0)
	_ranged_fingertip(0,active_bow.get_support_finger_position(),-frame.x,1.0)
	_ranged_fingertip(1,active_bow.get_nock_position()+active_bow.get_hook_offset(),frame.x,tension)
	active_bow.set_arrow_visible(false)
	_update_hand_contacts()

# Short ash, curved horn and heartwood have different wrist actions.
const DRAW_CANT: Array[float] = [0.21, -0.16, 0.085, 0.0, 0.0, 0.18]
const LOOSE_RISE: Array[float] = [0.055, 0.075, 0.105, 0.0, 0.0, 0.065]

## A braced bow stays forward of the chest with some bend in the elbow.
## At full tension the string still meets the imported cheek landmark.
func _brace_grip(shoulder: Vector3, side: Vector3, front: Vector3, aim: Basis, fit: float) -> Vector3:
	# Locate the nock in the draw arm's workspace first. Offsetting the grip
	# from the cheek can put the nock beyond the wrist on the far shoulder.
	var nock := shoulder+(front*0.36-side*0.24+Vector3.UP*0.07)*fit
	return nock-aim.z*(Bow.BRACE_DISTANCE*fit)

func _bow_aim(anchor: Vector3) -> Basis:
	var offset := _aim_point-anchor
	var elevation := clampf(atan2(offset.y,maxf(Vector2(offset.x,offset.z).length(),0.001)),-MAX_ELEVATION,MAX_ELEVATION)
	var yaw := atan2(-offset.x,-offset.z)
	return Basis(Vector3.UP,yaw)*Basis(Vector3.RIGHT,elevation)

## One recovery clock for the two arms and the visible shaft. The hand
## reaches behind the shoulder, draws the shaft clear, then seats the nock.
func _pose_bow_reload(u: float, girth: Vector3, released: Basis, grip: Vector3, hand: Vector3, charge: float) -> void:
	var fit := girth.y
	var shoulder := _bone_world(_arms[1][0]).origin
	var side := (shoulder-_bone_world(_arms[0][0]).origin).slide(Vector3.UP).normalized()
	var front := Vector3.UP.cross(side)
	var anchor := _jaw_anchor()
	var aim := _bow_aim(anchor)
	var settle := smoothstep(0.025,0.64,u)
	var frame := released.slerp(aim*Basis(Vector3.FORWARD,DRAW_CANT[bow_index]),settle)
	grip = grip.lerp(_brace_grip(shoulder,side,front,aim,fit),settle)
	# A tap can release while the arm is still down by the hip. Carry the
	# grip around the turning ribs, not on the chord through the chest.
	if phase == "RECOVER" and _release_raise < 1.0:
		grip -= aim.z*(1.12*fit*settle*(1.0-settle)*(1.0-_release_raise))
	var weight := _archery_weight()
	var load := charge*(1.0-smoothstep(0.10,0.52,u))
	var collar := _bone_world(_bones.clavicle_l)
	collar.basis = Basis(front,-0.16*load*weight)*collar.basis
	_set_bone_world(_bones.clavicle_l,collar)
	var pole := (_bone_world(_arms[0][1]).origin-_bone_world(_arms[0][0]).origin)/fit
	_ranged_palm(0,grip,pole.lerp(-frame.x*0.65-frame.y*0.45,weight),frame.y+frame.x*0.32,weight)
	active_bow.global_transform = Transform3D(frame.scaled_local(girth),_bone_world(_arms[0][2])*_palm_left)
	active_bow.set_draw(0.0)
	var nock := active_bow.get_nock_position()
	var hook := smoothstep(FieldQuiver.CLEAR,FieldQuiver.SEATED,u)
	var bend := side*0.65+front*0.40+Vector3.UP*0.12
	var draw_pole := bend.lerp(frame.z*0.72+frame.x*0.40,load)
	var twist := 1.0
	if bow_no_nock:
		# Magical Nock supplies the arrow immediately. Only the fingers return.
		hook = smoothstep(0.52,1.0,u)
		hand = hand.lerp(nock,hook)
	else:
		hand = FieldQuiver.reach(_quiver.global_transform,hand,nock,shoulder,side,front,fit,u)
		var outside := smoothstep(0.04,0.36,u)*(1.0-hook)
		draw_pole = draw_pole.lerp(side*0.75-Vector3.UP*0.48,outside)
		# The wrist is free of the bow during pickup. Release its roll toward
		# the elbow plane before the forearm passes the vertical thumb axis.
		twist -= 0.8*smoothstep(0.0,0.14,u)*(1.0-hook)
	var right_pole := (_bone_world(_arms[1][1]).origin-shoulder)/fit
	_ranged_palm(1,hand,right_pole.lerp(draw_pole,weight),frame.y,weight,twist)
	_ranged_fingertip(0,active_bow.get_support_finger_position(),-frame.x,1.0)
	if hook > 0.0:
		_ranged_fingertip(1,hand+active_bow.get_hook_offset(),frame.x,hook)
	_update_hand_contacts()
	var seated := bow_no_nock or u >= FieldQuiver.SEATED
	active_bow.set_arrow_visible(seated and _roll_progress < 0.0)
	if not seated and _roll_progress < 0.0:
		if _fetch_arrow == null:
			_fetch_arrow = Bow.create_arrow_visual()
			_fetch_arrow.name = "QuiverArrow"
			_quiver.add_child(_fetch_arrow)
		_fetch_arrow.global_transform = FieldQuiver.arrow_pose(_quiver.global_transform, string_hand.global_position,
			Transform3D(active_bow.global_basis,nock),u)
		_fetch_arrow.visible = true

func _update_bow_pose(drawing: bool) -> void:
	var pose_phase := phase
	var pose_time := _phase_time
	var pose_draw := draw_amount
	if not is_crossbow() and not _changing_kit:
		var rest := _ranged_carry_weight()
		if rest > 0.0: RestBows.bow(self, rest)
	var left := _bone_world(_arms[0][2])
	var right := _bone_world(_arms[1][2])
	var carry_grip: Vector3 = left*_palm_left
	var carry_contact: Vector3 = right*_palm_right
	var bow_basis := left.basis*_bow_grip_basis
	if _spell_pose or phase.begins_with("T_"):
		# A cast or throw moves the arms; the bow rides the keyed support palm. In
		# particular a crossbow's normal two-hand stock fit must not pin them.
		var grip_at := carry_grip - bow_basis * Bow.CB_FOREND if is_crossbow() else carry_grip
		active_bow.global_transform = Transform3D(bow_basis, grip_at)
		active_bow.set_draw(0.0)
		active_bow.set_arrow_visible(false)
		_update_hand_contacts()
		return
	# `Basis.slerp` interpolates a rotation and refuses a scaled basis, and the
	# watcher rigs wear their variant's scale - the cave's archers are the same
	# hollow warden bodies drawn at 1.0-1.3 (the wood's trail archers walk the same
	# path). The girth is held aside so the draw is solved on rotations, and put
	# back on the bow the hand actually holds.
	var girth := bow_basis.get_scale()
	var fit := girth.y
	bow_basis = bow_basis.orthonormalized()
	var grip := carry_grip
	var contact := carry_contact
	if is_crossbow():
		# A crossbow is not drawn: it is shouldered, and the shot is its kick.
		_pose_crossbow(drawing,girth,pose_phase,pose_time,pose_draw)
		return
	if drawing:
		if pose_phase == "RECOVER":
			var loose := global_basis*Basis(_release_bow_rotation)
			var follow := to_global(_release_contact)+loose.z*(0.12*fit*_release_raise*_release_charge)
			_pose_bow_reload(pose_time/recover_seconds(),girth,loose,to_global(_release_grip),follow,_release_charge)
			return
		var shoulder := _bone_world(_arms[1][0]).origin
		var body_right := (shoulder-_bone_world(_arms[0][0]).origin).slide(Vector3.UP).normalized()
		var body_forward := Vector3.UP.cross(body_right)
		var anchor := _jaw_anchor()
		var aim_basis := _bow_aim(anchor)
		var weight := _archery_weight()
		# Push the bow out while pulling the string back; a fully extended bow
		# at zero tension puts its brace point beyond the drawing arm's reach.
		var grip_distance := lerpf(Bow.BRACE_DISTANCE+0.12,Bow.DRAW_DISTANCE,pose_draw)*fit
		var target := anchor-aim_basis.z*grip_distance
		if _bow_link > 0.0 and pose_draw < 1.0:
			var brace := _brace_grip(shoulder,body_right,body_forward,aim_basis,fit)
			var linked := brace.lerp(anchor-aim_basis.z*Bow.DRAW_DISTANCE*fit,pose_draw)
			target = target.lerp(linked,smoothstep(0.0,BOW_LOWER,_bow_link))
			target -= aim_basis.z*(0.24*fit*(1.0-weight))
		grip = carry_grip.lerp(target,weight)
		# Turn the grip into the draw, then straighten it against the jaw.
		# Rolling about the sight line keeps the nock and arrow on that line.
		var cant := DRAW_CANT[bow_index] * (1.0-smoothstep(0.28,0.94,pose_draw))
		bow_basis = bow_basis.slerp(aim_basis * Basis(Vector3.FORWARD,cant),weight)
		var support_weight := weight
		var hook_weight := weight
		if pose_phase == "RELEASE":
			# A quick loose, a much smaller counterturn, then settle. Sample
			# the captured release frame, never the last corrected pose.
			var u := clampf(pose_time/release_seconds(),0.0,1.0)
			var impulse := smoothstep(0.0,0.19,u)*(1.0-smoothstep(0.19,0.56,u))
			impulse -= 0.28*smoothstep(0.40,0.65,u)*(1.0-smoothstep(0.65,1.0,u))
			impulse *= _release_charge*_release_raise
			var frame := global_basis*Basis(_release_bow_rotation)
			grip = to_global(_release_grip) + frame.z*(0.010*fit*impulse)
			bow_basis = frame*Basis(Vector3.RIGHT,LOOSE_RISE[bow_index]*impulse) \
				* Basis(Vector3.FORWARD,-0.42*DRAW_CANT[bow_index]*impulse)
		# Keep the elbow outside the string plane as the shoulders turn side-on.
		# Settle the bow-side shoulder as the load comes on. Rotate the actual
		# clavicle so the elbow keeps a little spring without losing the jaw anchor.
		var load_weight := _release_charge if pose_phase == "RELEASE" else pose_draw
		var collar := _bone_world(_bones.clavicle_l)
		collar.basis = Basis(body_forward,-0.16*load_weight*support_weight)*collar.basis
		_set_bone_world(_bones.clavicle_l,collar)
		var left_pole := (_bone_world(_arms[0][1]).origin-_bone_world(_arms[0][0]).origin)/fit
		left_pole = left_pole.lerp(-bow_basis.x*0.65-bow_basis.y*0.45,support_weight)
		_ranged_palm(0,grip,left_pole,bow_basis.y+bow_basis.x*0.32,support_weight)
		left = _bone_world(_arms[0][2])
		active_bow.global_transform = Transform3D(bow_basis.scaled_local(girth),left*_palm_left)
		active_bow.set_draw(pose_draw)
		contact = active_bow.get_nock_position()
		if pose_phase in ["DRAWING","READY"] and weight < 1.0:
			var chest := _bone_world(_bones.spine_03).origin
			var front_gate := shoulder+(body_forward*0.32+body_right*0.12+Vector3.UP*0.10)*fit
			var hip_gate := chest+(body_forward*0.35+body_right*0.28-Vector3.UP*0.20)*fit
			contact = _hand_arc(carry_contact,hip_gate,front_gate,contact,weight)
		elif pose_phase == "RELEASE":
			var follow := smoothstep(0.0,release_seconds()*0.74,pose_time)
			var away := global_basis*Basis(_release_bow_rotation)
			var recoil := away.z*(0.12*follow) + away.x*(0.034*sin(PI*follow))
			contact = to_global(_release_contact)+recoil*(fit*_release_raise*_release_charge)
		var draw_pole := (body_right*0.65+body_forward*0.40+Vector3.UP*0.12).lerp(
			bow_basis.z*0.72+bow_basis.x*0.40,smoothstep(0.0,1.0,load_weight))
		var right_pole := _bone_world(_arms[1][1]).origin-shoulder
		_ranged_palm(1,contact,(right_pole/fit).lerp(draw_pole,hook_weight),bow_basis.y,hook_weight)
		var curl := hook_weight
		if pose_phase == "RELEASE":
			curl *= 1.0-smoothstep(0.0,release_seconds() * (0.075 / RELEASE_SECONDS),pose_time)
		if curl > 0.0:
			_ranged_fingertip(1,contact+active_bow.get_hook_offset(),bow_basis.x,curl)
	else:
		active_bow.global_transform = Transform3D(bow_basis.scaled_local(girth),grip)
		active_bow.set_draw(0.0)
	_ranged_fingertip(0,active_bow.get_support_finger_position(),-bow_basis.x,1.0)
	active_bow.set_arrow_visible(_roll_progress < 0.0 and phase in ["READY","DRAWING","HOLDING"])
	_update_hand_contacts()

## The crossbow's own solve. Both hands stay on the piece from the carry to the
## loose: the support hand on the fore-end, the firing hand on the grip behind
## the trigger, the butt in the shoulder pocket and the muzzle on the crosshair.
## Nothing in it fetches a shaft or plays a nock, because a latched crossbow has
## neither - the trigger only spends what the rail already holds, and the arm
## that would have pulled a string works the winch instead.
func _pose_crossbow(drawing: bool, girth: Vector3, pose_phase: String, pose_time: float, pose_draw: float) -> void:
	var shoulder := _bone_world(_arms[1][0]).origin
	var body_right := shoulder-_bone_world(_arms[0][0]).origin
	body_right.y = 0.0
	body_right = body_right.normalized()
	var body_forward := Vector3.UP.cross(body_right).normalized()
	# Start and end the raise at the same stock, not a bow's one-handed carry.
	var low := Basis.looking_at(body_forward*cos(CROSSBOW_CARRY_PITCH)-Vector3.UP*sin(CROSSBOW_CARRY_PITCH),Vector3.UP)
	var pocket := shoulder-(body_right*0.13+Vector3.UP*0.035)*girth.y
	var rest := _ranged_carry_weight()
	if rest > 0.0 and not _changing_kit:
		var carry := RestBows.crossbow(rest, low, pocket, girth)
		low = carry.basis
		pocket = carry.origin
	var bow_basis := low
	var tension := 1.0
	if drawing:
		var anchor := _jaw_anchor()
		var aim_basis := _bow_aim(anchor)
		var weight := _archery_weight()
		# The butt rides the shoulder pocket and the piece lies down the aim, so
		# the piece's own origin - the support hand - falls where the fore-end
		# really is. The kick then walks the whole piece back into the shoulder.
		var raised := shoulder+(body_forward*0.035-body_right*0.026+Vector3.UP*0.016)*girth.y
		var kick := _crossbow_kick(pose_time) if pose_phase == "RELEASE" else 0.0
		pocket = pocket.lerp(raised,weight)+aim_basis.z*(CROSSBOW_KICK_DEPTH*girth.y*kick)
		var strike_aim := is_ability() and ability_bow
		bow_basis = aim_basis if strike_aim else low.slerp(aim_basis,weight)
		if not strike_aim and pose_phase == "RELEASE":
			var u := pose_time/release_seconds()
			var brake := smoothstep(0.35,0.64,u)*(1.0-smoothstep(0.64,1.0,u))
			var roll := 0.036*(kick-0.25*brake)
			bow_basis = bow_basis*Basis(Vector3.RIGHT,CROSSBOW_KICK_RISE*(kick-0.16*brake))
			bow_basis = bow_basis*Basis(Vector3.FORWARD,roll)
		tension = _crossbow_tension(pose_phase,pose_time,pose_draw)
	var stock_basis := bow_basis.scaled_local(girth)
	var fore := pocket+stock_basis*(Bow.CB_FOREND-Bow.CB_BUTT)
	# Cup the fore-end from below; the firing hand has a separate thumb-up grip.
	_ranged_palm(0,fore,-body_right*0.30-Vector3.UP*0.80,bow_basis.y*0.55-bow_basis.x,1.0)
	var left := _bone_world(_arms[0][2])
	active_bow.global_transform = Transform3D(stock_basis,left*_palm_left-stock_basis*Bow.CB_FOREND)
	active_bow.set_draw(tension)
	# The firing hand rides the grip off the piece's own transform, so the kick
	# takes both hands back together instead of leaving one in the air.
	var trigger := active_bow.global_transform*Bow.CB_TRIGGER
	_ranged_palm(1,trigger,body_right*0.55-Vector3.UP*0.55,bow_basis.y,1.0)
	_ranged_fingertip(0,active_bow.get_support_finger_position(),-bow_basis.x,1.0)
	_ranged_fingertip(1,active_bow.to_global(Bow.CB_TRIGGER_FACE),bow_basis.x,1.0)
	# Feed the next bolt during reload, never before the shot.
	active_bow.set_arrow_visible(_roll_progress < 0.0 and (phase in ["READY","HOLDING"] \
		or (phase == "RECOVER" and tension > 0.55)))
	_update_hand_contacts()


## +Y runs from wrist to knuckles, +Z from pinky toward index. Include the
## palm in forearm reach to find a neutral wrist line, even on the quiver arc;
## only then roll toward the desired thumb edge. No prior solved pose is used.
func _ranged_palm(side: int, contact: Vector3, pole: Vector3, thumb: Vector3, weight: float, twist := 1.0) -> void:
	if weight <= 0.0:
		return
	var arm := _arms[side]
	var shoulder := _bone_world(arm[0]).origin
	var elbow := _bone_world(arm[1]).origin
	var hand := _bone_world(arm[2])
	var palm := _palm_left if side == 0 else _palm_right
	var scale_xyz := hand.basis.get_scale()
	var upper := shoulder.distance_to(elbow)
	var lower := elbow.distance_to(hand.origin)+(scale_xyz*palm).length()
	var offset := contact-shoulder
	var axis := offset.normalized() if offset.length_squared() > 0.000001 else Vector3.DOWN
	var bend := pole.slide(axis)
	if bend.length_squared() < 0.000001:
		bend = hand.basis.z.slide(axis)
		if bend.length_squared() < 0.000001:
			bend = hand.basis.x.slide(axis)
	bend = bend.normalized()
	var reach := clampf(shoulder.distance_to(contact),absf(upper-lower)+0.001,upper+lower-0.001)
	var along := (upper*upper-lower*lower+reach*reach)/(2.0*reach)
	var joint := axis*along+bend*sqrt(maxf(0.0,upper*upper-along*along))
	var ulna := joint.direction_to(axis*reach)
	var hinge := bend.cross(axis).normalized()
	var neutral := hinge.cross(ulna)
	# Limit pronation continuously, including when the thumb target is
	# parallel to the ulna or directly opposite the neutral edge.
	thumb = thumb.normalized()
	var roll := 2.0*atan2(thumb.dot(hinge),1.35+thumb.dot(neutral))
	var edge := neutral.rotated(ulna,roll*twist)
	var basis := Basis(ulna.cross(edge),ulna,edge)
	if weight < 1.0:
		basis = hand.basis.orthonormalized().slerp(basis,weight)
	basis = basis.scaled_local(scale_xyz)
	_solve_limb(arm,contact-basis*palm,basis,pole)


## Bend at the knuckle and middle joint, preserving the distal pad's length.
func _ranged_fingertip(side: int, contact: Vector3, pole: Vector3, weight: float) -> void:
	var finger := _ranged_fingers[side]
	var pad := _bone_world(finger[2])
	_solve_limb(finger,pad.origin.lerp(contact,weight),pad.basis,pole)


## Both stocks start loaded. Tension changes only after firing.
func _crossbow_tension(pose_phase: String, pose_time: float, pose_draw: float) -> float:
	match pose_phase:
		"RELEASE":
			return pose_draw
		"RECOVER":
			return smoothstep(0.0,recover_seconds()*0.65,pose_time)
	return 1.0


## The kick, as a 0..1 weight over the trigger's own clock: the stock is moving
## back on the frame the loose lands, holds at the top for a beat and is back on
## the rail before the recovery ends.
func _crossbow_kick(time: float) -> float:
	var clock := maxf(release_seconds(),0.02)
	var kick := smoothstep(0.0,clock*0.22,time)*(1.0-smoothstep(clock*0.26,clock,time))
	return kick * float(BOW_DATA[bow_index].get("recoil",1.0))


func _jaw_anchor() -> Vector3:
	return _bone_world(_jaw_bone)*_jaw_offset

func _hand_arc(start: Vector3, control_a: Vector3, control_b: Vector3, finish: Vector3, t: float) -> Vector3:
	var u := 1.0-t
	return start*(u*u*u)+control_a*(3.0*u*u*t)+control_b*(3.0*u*t*t)+finish*(t*t*t)

func _staff_mesh_offset(grip: Transform3D) -> float:
	# Carry and casts retain their authored station. A physical sweep spreads
	# both palms around the shaft centre instead of crowding its striking head.
	var length := float(STAFF_DATA[staff_index].length)
	var middle := length*0.5+0.25
	if _display_staff_spin:
		return lerpf(middle, -Staff.SHAFT_START + 0.11, _staff_extension(ability_progress()))
	if not is_melee() and phase != "READY":
		return middle # Authored cast and its muzzle.
	var offset := middle
	if is_diagonal_swing("right"):
		var support := grip.affine_inverse()*(_bone_world(_arms[0][2])*_sword_grip_left.origin)
		var span := -support.z
		var spread := clampf(inverse_lerp(STAFF_SUPPORT_SPAN,STAFF_SWEEP_SPAN,span),0.0,1.0)
		offset = lerpf(middle,length*0.5-Staff.SHAFT_START-span*0.5,spread)
		if _staff_whirlwind:
			# Slide toward the trailing end so the leading end traces a wide arc.
			var rear := length - span - 0.11 if _right_variant == "diagonal_right" else 0.11
			offset = lerpf(offset, rear - Staff.SHAFT_START, _staff_extension(staff_whirlwind_progress()))
	if has_melee("right") and melee_variant("right") in ["overhead","stab"]:
		# Grip just inside the heel on the descent: a half palm plus 2 cm
		# of exposed wood. A longer tail catches the rear bracer on the way down.
		var chop := _right_variant == "overhead"
		var depth := 0.065 if chop else GUARD_SUPPORT_DEPTH
		var duration := melee_seconds("right")
		var slide := smoothstep(0.0, duration * (0.32 if chop else 0.20), _right_melee_time)
		var restore := smoothstep(duration*0.78,duration,_right_melee_time)
		offset = lerpf(middle, -Staff.SHAFT_START + depth, slide * (1.0 - restore))
	if not _grounded:
		return offset
	var carried_offset := offset
	# Apply the same clearance on both sides of the READY/melee boundary;
	# changing grip station on the press would teleport the ends of the bar.
	var rise := grip.basis.z.y
	var gap := grip.origin.y-global_position.y-0.08
	if rise > 0.001:
		offset = maxf(offset,-(active_staff as Staff).contact_tip_z-gap/rise)
	elif rise < -0.001:
		offset = minf(offset,-Staff.SHAFT_START-gap/rise)
	if _roll_weapon != null:
		# The floor fit can run a whole inverted bar through a stationary
		# fist. Keep the occupied attack station through the flip, then
		# restore the ordinary grounded fit with the same wrist handoff.
		return lerpf(clampf(offset,-Staff.SHAFT_START,length-Staff.SHAFT_START),carried_offset,_roll_weapon.tuck_weight())
	return clampf(offset,-Staff.SHAFT_START,length-Staff.SHAFT_START)

## The world socket of the off hand, for a prop that is not a weapon - a burning
## brand. The grip point is the authored, mirrored off-hand grip in the left-hand
## bone, so the fist closes around the piece exactly where a dagger's hilt would
## sit; only the orientation is the actor's own upright, because a brand's flame
## has to stand above the hand, not roll over with the wrist.
func offhand_anchor() -> Transform3D:
	if not _built or skeleton == null:
		return global_transform
	var grip := _bone_world(_arms[0][2]) * _sword_grip_left
	var up := global_basis.y.normalized()
	var right := global_basis.x.normalized()
	var basis := Basis(right, up, right.cross(up).normalized())
	# Cant the head a hand's width away from the body so the stick clears the hip
	# and the flame does not sit in the shoulder line.
	basis = basis * Basis(Vector3.BACK, deg_to_rad(10.0))
	return Transform3D(basis, grip.origin)

## How far in front of the sternum a two-handed guard holds its hilt, how far
## above the shoulder line (negative is below it, which is where both hands drive
## from), how far the blade leans off vertical, which way it cants, and how much
## of the breath reaches the steel.
const GUARD_HILT_FORWARD := 0.34
const GUARD_HILT_LIFT := -0.18
const GUARD_LEAN := 0.24
const GUARD_CANT := 0.70
const GUARD_BREATH := 0.010
const GUARD_BREATH_LEAN := 0.030
## How much of the eye's elevation reaches the held line. The whole of it lays a
## diagonal guard flat the moment the player looks up - the blade swings from a
## bar across the chest to a spear pointed at the sky - so the eye tilts the guard
## and never flattens it.
const GUARD_PITCH_SHARE := 0.40
## How far down the handle the support hand sits, in metres along the weapon's
## own +Z (toward the pommel). The greatsword's grip is 0.31 m long and the
## branch's is gripped 0.20 m up, so this lands on both.
const GUARD_SUPPORT_DEPTH := 0.12

## The one-handed guard is a bar held across the body, not a point offered at it:
## the fist sits in front of the sternum (`REACH`) and `SIDE` of it, `LIFT` high,
## with the blade running up and across toward the off shoulder (`ACROSS`) and
## leaning at the attacker (`LEAN`). The shiv guards closer and flatter because
## there is less of it to lay across the chest.
const ONE_HAND_GUARD_REACH := 0.34
const ONE_HAND_GUARD_SIDE := 0.10
const ONE_HAND_GUARD_LIFT := -0.10
const ONE_HAND_GUARD_ACROSS := 0.66
const ONE_HAND_GUARD_LEAN := 0.30
const DAGGER_GUARD_REACH := 0.28
const DAGGER_GUARD_ACROSS := 0.58
const DAGGER_GUARD_LEAN := 0.36

## A staff is 1.75 m of shaft gripped below its middle, so a level line from the
## fist puts a metre of butt through its owner's chest. The guard lays it on the
## diagonal in front of the sternum - head end up over the off shoulder, butt end
## down and outside the hip - and the support hand closes on the shaft `SUPPORT`
## metres up it. `ACROSS` and `LEAN` are the two ends of the same line, the way
## the blade's are for a sword.
const STAFF_GUARD_FORWARD := 0.34
const STAFF_GUARD_SIDE := 0.02
const STAFF_GUARD_LIFT := -0.06
const STAFF_GUARD_ACROSS := 1.30
const STAFF_GUARD_LEAN := 0.30
const STAFF_GUARD_SUPPORT := 0.34

## A carried piece hangs forward from the fist: below the horizontal by
## `CARRY_PITCH`, out from the body by `CARRY_CANT`, with its flat rolled
## `CARRY_ROLL` off the outward axis so a blade is not a paddle seen edge-on.
## The tip leads the runner, so the hilt sits behind the hand where the fist
## grips it and the piece reads as held rather than inverted; the outward cant
## keeps it off the near leg and the two hands mirror each other. Pointing a
## one-metre arming sword at the ground would bury it — a fist rides a hip at
## about 0.9 m — so the drop is held to `CARRY_PITCH`, which leaves the longest
## one-hander's tip a hand's width above the dirt at every stride phase.
const CARRY_PITCH := -24.0
const CARRY_CANT := 16.0
const CARRY_ROLL := 14.0
const CARRY_RATE := 5.0

## The piece dropped into the run carry while the body is moving. `_carry_blend`
## rides the speed: standing or fighting it is 0 and the piece is held ready, at a
## jog and a sprint it climbs to 1 and the whole weapon settles out of the way.
## A two-hander shouldered through a sprint reaches over the head and through it.
var _carry_blend := 0.0

## Where the blade points in the run carry, in the actor's own frame.
func _carry_basis(side: float) -> Basis:
	var facing := Basis(Vector3.UP,_body_yaw)
	var forward := -facing.z
	var out := facing.x*side
	var cant := deg_to_rad(CARRY_CANT)
	var pitch := deg_to_rad(CARRY_PITCH)
	var roll := deg_to_rad(CARRY_ROLL)
	var level := forward*cos(cant)+out*sin(cant)
	var blade := level*cos(pitch)+Vector3.UP*sin(pitch)
	var flat := (out*cos(cant)-forward*sin(cant))*cos(roll)+Vector3.UP*sin(roll)
	return Basis.looking_at(blade.normalized(),flat.normalized())


## Run carry belongs to the wrist. Turning just the prop leaves the fingers
## gripping an invisible hilt while the real one cuts across the back of hand.
func _pose_blade_carry(arm: int) -> void:
	var left := arm == 0
	var hand_key := "left" if left else "right"
	var grip := _sword_grip_left if left else _sword_grip
	var hand := _bone_world(_arms[arm][2])
	var weight := _carry_blend
	if has_melee(hand_key):
		var clock := _left_melee_time if left else _right_melee_time
		weight *= 1.0-smoothstep(0.0,_melee_window(hand_key).x,clock)
	if weight <= 0.0001:
		return
	if weapon == "dagger" and phase == "READY" and arm == 1 and body_skin.is_empty():
		# A long sword must clear the head. The short knife can travel with
		# the ulna: locking it to a world-space angle as the elbow swings
		# behind the hip requires a half-turn in the wrist at toe-off.
		var wrist := _arms[1][2]
		var relaxed := skeleton.get_bone_rest(wrist).basis.get_rotation_quaternion() * Quaternion(Vector3.RIGHT, -0.18)
		skeleton.set_bone_pose_rotation(wrist, skeleton.get_bone_pose_rotation(wrist).slerp(relaxed, weight))
		return
	var basis := _blend_basis(hand.basis*grip.basis,_carry_basis(-1.0 if left else 1.0),weight)
	hand.basis = (basis*grip.basis.inverse()).scaled_local(hand.basis.get_scale())
	_set_bone_world(_arms[arm][2],hand)

## Where the carry should be this frame: running only. A swing, a guard, a roll,
## a slide or a consumable holds the piece where the pose put it.
func _carry_target(speed: float) -> float:
	if not _grounded or phase != "READY" or weapon == "none":
		return 0.0
	if _blocking or _roll_progress >= 0.0 or slide_progress >= 0.0:
		return 0.0
	# A piece held by two hands, or a shaft wedged under one arm, is owned by the
	# hands: turning it in the actor's frame would pull it out of its own grip.
	# The carry is the single-hand carry.
	if swings_two_handed() or _staff_shown():
		return 0.0
	if is_melee() or is_consuming() or _step_progress >= 0.0:
		return 0.0
	return smoothstep(1.2, 4.0, speed)


func _weapon_socket(hand_xf: Transform3D) -> Transform3D:
	var grip := hand_xf*_sword_grip
	if _staff_shown():
		return grip*Transform3D(Basis(),Vector3(0,0,_staff_mesh_offset(grip)))
	return grip

func _bone_world(index: int) -> Transform3D:
	return skeleton.global_transform*skeleton.get_bone_global_pose(index)

## Turn a world frame toward another by `weight`. A world frame carries the
## rig's uniform scale (a look's height, a watcher's fit), which `Basis.slerp`
## refuses: it reports an error and blends from the identity instead. So the
## rotations are blended alone and the first frame keeps its own scale.
func _turn_toward(from: Basis, to: Basis, weight: float) -> Basis:
	return Basis(from.get_rotation_quaternion().slerp(to.get_rotation_quaternion(),weight)).scaled(from.get_scale())

func _set_bone_world(index: int, pose: Transform3D) -> void:
	skeleton.set_bone_global_pose(index,skeleton.global_transform.affine_inverse()*pose)

func _bezier(start: Vector3, control: Vector3, finish: Vector3, weight: float) -> Vector3:
	var inverse := 1.0-weight
	return start*(inverse*inverse)+control*(2.0*inverse*weight)+finish*(weight*weight)

func _arc(from: Vector3, to: Vector3) -> Quaternion:
	# A 180-degree vector pair has no unique rotation axis, and Godot's from/to
	# quaternion then flips axis between frames. Nudge the target just off the
	# antipode toward a stable side so the arc stays continuous.
	if from.dot(to) < -0.9995:
		var side := from.cross(Vector3.UP)
		if side.length_squared() < 0.0001:
			side = from.cross(Vector3.RIGHT)
		to = (to+side.normalized()*0.02).normalized()
	return Quaternion(from,to)

func _blend_basis(from: Basis, to: Basis, weight: float) -> Basis:
	# Interpolate orientation as two independent vector arcs instead of slerping
	# whole bases. A basis slerp between a changing authored hand pose and the
	# cut target flips its rotation axis when the pair approaches 180 degrees,
	# which snapped the sword through the body mid-swing. Direction and up are
	# stable vectors here, and the result reconstructs `from` exactly at 0.
	# A ranger's height scales its world socket, not the unit vectors used
	# by a from-to quaternion. Keep scale out of this rotation-only blend.
	if weight <= 0.0:
		return from.orthonormalized()
	if weight >= 1.0:
		return to.orthonormalized()
	from = from.orthonormalized()
	to = to.orthonormalized()
	var dir := (Basis(Quaternion.IDENTITY.slerp(_arc(-from.z,-to.z),weight))*(-from.z)).normalized()
	var up := (Basis(Quaternion.IDENTITY.slerp(_arc(from.y,to.y),weight))*from.y).normalized()
	if absf(dir.dot(up)) > 0.985:
		up = to.y if absf(dir.dot(to.y)) < 0.985 else Vector3.UP
	return Basis.looking_at(dir,up)

## Blend the segment's *direction* independently of its skin roll. Blending
## whole local shoulder quaternions can swing the elbow to the other side of
## the ribs when the two rolls cross a half-turn in mid-recovery.
func _fade_segment(source: Basis, goal: Basis, weight: float) -> Basis:
	var swing := _arc(source.y,goal.y)
	var aligned := Basis(swing.inverse())*goal
	var roll := source.get_rotation_quaternion().slerp(aligned.get_rotation_quaternion(),weight)
	return Basis(Quaternion.IDENTITY.slerp(swing,weight)*roll)

func _solve_limb(chain: PackedInt32Array, target: Vector3, endpoint_basis: Basis, pole: Vector3 = Vector3.ZERO, weight: float = 1.0) -> void:
	if weight <= 0.0:
		return
	var upper := _bone_world(chain[0])
	var lower := _bone_world(chain[1])
	var end := _bone_world(chain[2])
	var upper_length := upper.origin.distance_to(lower.origin)
	var lower_length := lower.origin.distance_to(end.origin)
	var offset := target-upper.origin
	var axis := offset.normalized() if offset.length_squared() > 0.000001 else Vector3.DOWN
	var distance := clampf(offset.length(),absf(upper_length-lower_length)+0.001,upper_length+lower_length-0.001)
	var bend := lower.origin-upper.origin if pole.is_zero_approx() else pole
	bend -= axis*bend.dot(axis)
	if bend.length_squared() < 0.000001:
		bend = upper.basis.z.slide(axis)
		if bend.length_squared() < 0.000001:
			bend = upper.basis.x.slide(axis)
	bend = bend.normalized()
	var along := (upper_length*upper_length-lower_length*lower_length+distance*distance)/(2.0*distance)
	var elbow := upper.origin+axis*along+bend*sqrt(maxf(0.0,upper_length*upper_length-along*along))
	var wrist := upper.origin+axis*distance
	if chain[0] == _arms[0][0] or chain[0] == _arms[1][0]:
		# Both imported upper arms run down +Y and flex toward local +Z.
		# Two independent shortest arcs can reach the exact same wrist with
		# the elbow crease facing *out of* the bend. Use the actual bend plane
		# to close the hinge, including when the pole is the authored elbow.
		var hinge := bend.cross(axis).normalized()
		var humerus := (elbow-upper.origin).normalized()
		var ulna := (wrist-elbow).normalized()
		var upper_frame := Basis(hinge,humerus,hinge.cross(humerus))
		var lower_frame := Basis(hinge,ulna,hinge.cross(ulna))
		# No twist bones: share palm roll with the forearm. The X/Z columns
		# of the rest-relative palm measure twist about the ulna independently
		# of wrist flexion. Bias toward the hinge so an opposed palm can't
		# switch the sign of a half-turn from one frame to the next.
		# The IK target supplies orientation, never the hand's size.
		endpoint_basis = endpoint_basis.orthonormalized()
		var relative := lower_frame.transposed()*endpoint_basis \
			* _hand_rest_inverse[0 if chain[0] == _arms[0][0] else 1]
		var roll := atan2(relative.z.x-relative.x.z,2.05+relative.x.x+relative.z.z)
		lower_frame = lower_frame*Basis(Vector3.UP,roll)
		if weight < 1.0:
			upper_frame = _fade_segment(upper.basis.orthonormalized(),upper_frame,weight)
			lower_frame = _fade_segment(lower.basis.orthonormalized(),lower_frame,weight)
			elbow = upper.origin+upper_frame.y*upper_length
			wrist = elbow+lower_frame.y*lower_length
			endpoint_basis = Basis(end.basis.get_rotation_quaternion().slerp(endpoint_basis.get_rotation_quaternion(),weight))
		_set_bone_world(chain[0],Transform3D(upper_frame.scaled_local(upper.basis.get_scale()),upper.origin))
		_set_bone_world(chain[1],Transform3D(lower_frame.scaled_local(lower.basis.get_scale()),elbow))
		_set_bone_world(chain[2],Transform3D(endpoint_basis.scaled_local(end.basis.get_scale()),wrist))
		return
	# Retain the authored roll of the legs when planting an ankle.
	var upper_turn := Basis(Quaternion((lower.origin-upper.origin).normalized(),(elbow-upper.origin).normalized()))
	var lower_turn := Basis(Quaternion((end.origin-lower.origin).normalized(),(wrist-elbow).normalized()))
	_set_bone_world(chain[0],Transform3D(upper_turn*upper.basis,upper.origin))
	_set_bone_world(chain[1],Transform3D(lower_turn*lower.basis,elbow))
	_set_bone_world(chain[2],Transform3D(endpoint_basis,wrist))

func _plant_archery_feet(weight: float) -> void:
	var stance := global_basis*Basis(Vector3.UP,_archery_stance_yaw()*weight)
	for side in 2:
		var sign_x := -1.0 if side == 0 else 1.0
		var foot := _bone_world(_legs[side][2])
		var planted := global_position+stance*Vector3(sign_x*0.18,_foot_height[side],0.0)*_looks_height
		var basis := skeleton.global_basis*skeleton.get_bone_global_rest(_legs[side][2]).basis
		_solve_limb(_legs[side],foot.origin.lerp(planted,weight),_turn_toward(foot.basis,basis,weight),stance*Vector3(sign_x*0.08,0,-1))

func _step_foot_offset(side: int) -> Vector3:
	# Widen the stance toward the step: the leading foot reaches out and lifts,
	# the trailing foot braces. The pelvis shift is deliberately smaller than
	# the lead reach so the silhouette stays a step, not a slide.
	if _step_progress < 0.0:
		return Vector3.ZERO
	var travel := Vector3(_step_direction.x,0.0,_step_direction.z)
	if travel.length_squared() < 0.0001:
		return Vector3.ZERO
	travel = travel.normalized()
	var local := travel.dot(global_basis.x)
	if absf(local) < 0.1:
		return Vector3.ZERO
	var weight := sin(clampf(_step_progress,0.0,1.0)*PI)
	var lead := 0 if local < 0.0 else 1
	if side == lead:
		return travel*(0.26*weight)+Vector3.UP*(0.075*weight)
	return travel*(-0.07*weight)

## Heel and tread are two measured boot vertices in their respective joint
## frames. Follow the *same* patch of leather until it rolls off, not the
## lowest vertex of a different part of the shoe on every frame. Never pull
## the swing leg to the dirt or overextend a leg on a pivot.
func _shoe_contact_offset(side: int, foot: Transform3D) -> Vector3:
	var mirror := 1.0 if side == 0 else -1.0
	var heel := foot*Vector3(-0.026*mirror,0.029,0.086)
	var tread := _bone_world(_leg_bones[5*side+3])*Vector3(-0.062*mirror,0.048,-0.018)
	if not _shoe_anchors[side].is_finite():
		if minf(heel.y,tread.y)-global_position.y > 0.035*_looks_height:
			return Vector3.ZERO
		_heel_plant[side] = heel.y < tread.y
		_shoe_anchors[side] = heel if _heel_plant[side] else tread
	var contact := heel if _heel_plant[side] else tread
	var gap := (contact.y-global_position.y)/_looks_height
	if gap >= 0.075:
		_shoe_anchors[side] = Vector3.INF
		return Vector3.ZERO
	var correction := _shoe_anchors[side]-contact
	correction.y = 0.0
	correction = correction.limit_length(0.085*_looks_height)
	_shoe_anchors[side] = contact+correction
	# Seat the last centimetres of contact, never the airborne stride.
	correction.y = clampf(-minf(heel.y,tread.y)+global_position.y,-0.026*_looks_height,0.026*_looks_height)
	return correction*(1.0-smoothstep(0.015,0.075,gap))

func _place_feet() -> void:
	if minion_lod or not _ground_sampler.is_valid():
		return
	var offset_l := _step_foot_offset(0)
	var offset_r := _step_foot_offset(1)
	var left := _bone_world(_legs[0][2])
	var right := _bone_world(_legs[1][2])
	if _plant_gait:
		_plant_offsets[0] = _shoe_contact_offset(0,left)
		_plant_offsets[1] = _shoe_contact_offset(1,right)
		offset_l += _plant_offsets[0]
		offset_r += _plant_offsets[1]
	else:
		# Don't yank a loaded shoe sideways on the frame an action takes over.
		if _plant_release > 0.0:
			var left_over := smoothstep(0.0,BLEND_SECONDS,_plant_release)
			offset_l += _plant_offsets[0]*left_over
			offset_r += _plant_offsets[1]*left_over
		_shoe_anchors[0] = Vector3.INF
		_shoe_anchors[1] = Vector3.INF
	if _landing_weight > 0.0 and body_skin.is_empty():
		# The extended boot of Jump_Loop sits 156 mm below the rig origin.
		# Carry the air pose into the landing but not through the new floor:
		# bend the offending knee rather than raising the whole body and its
		# other (still lifted) shoe. Never feed this IK back into a gait fade.
		var contact := smoothstep(0.0,0.2,_landing_weight)*_looks_height
		offset_l.y = maxf(offset_l.y,-_boot_low_point(0)*contact)
		offset_r.y = maxf(offset_r.y,-_boot_low_point(1)*contact)
	var left_floor := left.origin+Vector3(offset_l.x,0.0,offset_l.z)
	var right_floor := right.origin+Vector3(offset_r.x,0.0,offset_r.z)
	var sampled := Vector2(float(_ground_sampler.call(left_floor)),float(_ground_sampler.call(right_floor)))
	# A neighbouring stair lip, wall cap or the floor of a deep pit is not
	# supporting ground. Keep the corrections inside actual leg reach.
	var reach := 0.32*_looks_height
	var target := (sampled-Vector2.ONE*global_position.y).clampf(-reach,reach)
	# Relative to this body's floor, never absolute world height. Follow a
	# normal slope immediately; don't snap the pelvis up to a passing lip.
	if _terrain_offsets.is_finite():
		_terrain_offsets.x = move_toward(_terrain_offsets.x,target.x,_terrain_step)
		_terrain_offsets.y = move_toward(_terrain_offsets.y,target.y,_terrain_step)
	else:
		_terrain_offsets = target
	var floors := _terrain_offsets+Vector2.ONE*global_position.y
	var base_floor := minf(floors.x,floors.y)
	_model.position.y = base_floor-global_position.y
	for side in 2:
		var foot := _bone_world(_legs[side][2])
		var offset := offset_l if side == 0 else offset_r
		var ankle := foot.origin+offset+Vector3.UP*(floors[side]-base_floor)
		var centre := left_floor if side == 0 else right_floor
		var toe := centre-global_basis.z*0.15
		var edge := centre+global_basis.x*0.08
		var rise := float(_ground_sampler.call(toe))-sampled[side]
		var cross_rise := float(_ground_sampler.call(edge))-sampled[side]
		# A vertical riser or drop-off isn't the plane under the boot.
		var forward := -global_basis.z*0.15+Vector3.UP*(rise if absf(rise) < 0.16 else 0.0)
		var across := global_basis.x*0.08+Vector3.UP*(cross_rise if absf(cross_rise) < 0.085 else 0.0)
		var normal := across.cross(forward).normalized()
		# Terrain adds slope; do not erase authored heel lift or toe push-off.
		var basis := Basis(Quaternion(Vector3.UP,normal))*foot.basis
		_solve_limb(_legs[side],ankle,basis)
