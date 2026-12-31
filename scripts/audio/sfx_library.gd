class_name SfxLibrary
extends RefCounted
## The one table of one-shots: which built files an event plays, how loud, and
## how wide the take-to-take spread is.
##
## The forge bank is built by `tools/forge_combat_foley.py` (three mono takes
## per material); `tools/slice_game_audio.py` supplies the legacy close cuts.
##
## A row may name its own `dir` (default `DIR`) and a `pool`: `step` for boots
## and `voice` for a line somebody says. `VoiceLibrary` registers the spoken
## rows at run time - the take, the level and the pitch spread are rows here;
## chance, cooldown and threshold belong to that table.

const DIR := "res://assets/audio/sfx/"
## `AudioStreamPlayer3D.AttenuationModel` as this engine numbers it: inverse
## distance is 0 and inverse square is 1, which is the falloff an entry asks for
## when it wants to be heard only up close.
const ATTENUATION_INVERSE_SQUARE := 1

## event -> folder, stem, takes, level (dB on the SFX bus), pitch spread.
## Levels follow the mix hierarchy: a landed blow is the loudest thing in a
## fight, a whoosh is information, steel-on-steel is punctuation.
##
## A row may name a `bus`. The manager routes that event to it instead of `SFX`;
## `Reverb` returns into `SFX`, so the effects slider still owns the menu thud.
const EVENTS := {
	"swing_1h": {"folder": "forge", "stem": "edge_air", "count": 3,
		"db": -10.0, "pitch": [0.92, 1.08]},
	# A dagger's air is a whisper, not a sword's whoosh: the impact below is the
	# event a stab is heard as, so the flick only says "something moved".
	"swing_dagger": {"folder": "swing", "stem": "dagger_whoosh", "count": 6,
		"db": -22.0, "pitch": [1.04, 1.14]},
	"stab_dagger": {"folder": "swing", "stem": "dagger_whoosh", "count": 6,
		"db": -26.0, "pitch": [0.9, 1.0]},
	"swing_2h": {"folder": "forge", "stem": "heavy_air", "count": 3,
		"db": -7.0, "pitch": [0.94, 1.04]},
	"swing_haft": {"folder": "forge", "stem": "heavy_air", "count": 3,
		"db": -11.0, "pitch": [1.09, 1.18]},
	"staff_air": {"folder": "forge", "stem": "staff_air", "count": 3,
		"db": -10.0, "pitch": [0.95, 1.05], "unit_size": 4.0, "max_distance": 27.0},
	"staff_knock": {"folder": "forge", "stem": "staff_knock", "count": 3,
		"db": -4.0, "pitch": [0.94, 1.04], "unit_size": 5.0, "max_distance": 35.0},
	"hit_blade": {"folder": "forge", "stem": "edge_land", "count": 3,
		"db": -3.0, "pitch": [0.96, 1.06]},
	"hit_blunt": {"folder": "forge", "stem": "haft_land", "count": 3,
		"db": -1.0, "pitch": [0.94, 1.04]},
	# The stab's own impact is the loud half of the pair: the flick that led to
	# it is nearly silent, this is a blade going into a body.
	"hit_dagger": {"folder": "impact", "stem": "slit", "count": 8,
		"db": -1.5, "pitch": [0.88, 0.98]},
	"block": {"folder": "defense", "stem": "clash", "count": 4,
		"db": -4.0, "pitch": [0.96, 1.04]},
	# A club, a branch or a staff taking a blow: the blunt take, low and short.
	"block_wood": {"folder": "impact", "stem": "blunt", "count": 3,
		"db": -12.0, "pitch": [0.78, 0.9]},
	# A dagger stopping a blade: a bright tink with nothing behind it.
	"block_dagger": {"folder": "defense", "stem": "parry", "count": 4,
		"db": -24.0, "pitch": [1.1, 1.2]},
	"parry": {"folder": "defense", "stem": "parry", "count": 4,
		"db": -3.0, "pitch": [0.98, 1.06]},
	"arrow": {"folder": "bow", "stem": "arrow", "count": 1,
		"db": -4.0, "pitch": [0.97, 1.05]},
	"arrow_land": {"folder": "forge", "stem": "edge_land", "count": 3,
		"db": -9.0, "pitch": [1.07, 1.18], "unit_size": 4.0, "max_distance": 36.0},
	# A seal opening at the hand is not the missile reaching its mark. The
	# held ray is one bellows stroke at ignition, not a voice on every tick.
	"cinder_loose": {"folder": "forge", "stem": "cinder_loose", "count": 3,
		"db": -6.0, "pitch": [0.93, 1.05]},
	"cinder_land": {"folder": "forge", "stem": "cinder_land", "count": 3,
		"db": -3.0, "pitch": [0.9, 1.05]},
	"grimoire_cast": {"folder": "flying", "stem": "grimoire", "count": 3,
		"db": -8.0, "pitch": [0.94, 1.06], "unit_size": 5.0, "max_distance": 36.0},
	"bat_screech": {"folder": "flying", "stem": "screech", "count": 3,
		"db": -8.0, "pitch": [0.94, 1.07], "unit_size": 6.0, "max_distance": 40.0},
	"bat_screech_boss": {"folder": "flying", "stem": "screech", "count": 3,
		"db": -6.0, "pitch": [0.58, 0.65], "unit_size": 8.0, "max_distance": 52.0},
	"marrow": {"folder": "forge", "stem": "marrow", "count": 3,
		"db": -5.0, "pitch": [0.94, 1.08]},
	"grave": {"folder": "forge", "stem": "grave", "count": 3,
		"db": -4.0, "pitch": [0.88, 1.04]},
	"ray": {"folder": "forge", "stem": "ray", "count": 3,
		"db": -6.0, "pitch": [0.95, 1.04]},
	"ward": {"folder": "forge", "stem": "ward", "count": 3,
		"db": -8.0, "pitch": [0.92, 1.07]},
	"lance_loose": {"folder": "forge", "stem": "lance_loose", "count": 3,
		"db": -6.0, "pitch": [0.95, 1.05], "unit_size": 5.0, "max_distance": 44.0},
	"lance_stop": {"folder": "forge", "stem": "lance_stop", "count": 3,
		"db": -4.0, "pitch": [0.94, 1.06], "unit_size": 5.5, "max_distance": 42.0},
	# A short, higher metallic snap above the attack's ordinary impact.
	"ambush_hit": {"folder": "forge", "stem": "lance_stop", "count": 3,
		"db": -6.0, "pitch": [1.28, 1.40], "unit_size": 6.0, "max_distance": 48.0},
	"bone_break": {"folder": "forge", "stem": "bone_break", "count": 3,
		"db": -4.0, "pitch": [0.92, 1.05], "unit_size": 5.5, "max_distance": 42.0},
	# A graze is readable nearby but never carries as far as the terminal.
	"lance_chip": {"folder": "forge", "stem": "lance_chip", "count": 3,
		"db": -12.0, "pitch": [0.95, 1.09], "unit_size": 3.5, "max_distance": 23.0},
	"bone_chip": {"folder": "forge", "stem": "bone_chip", "count": 3,
		"db": -11.0, "pitch": [0.93, 1.07], "unit_size": 3.5, "max_distance": 24.0},
	"grave_seed": {"folder": "forge", "stem": "grave_seed", "count": 3,
		"db": -6.0, "pitch": [0.93, 1.06], "unit_size": 5.0, "max_distance": 38.0},
	"ember_fold": {"folder": "forge", "stem": "ember_fold", "count": 3,
		"db": -7.0, "pitch": [0.94, 1.05], "unit_size": 4.5, "max_distance": 33.0},
	"focus_lock": {"folder": "forge", "stem": "focus_lock", "count": 3,
		"db": -9.0, "pitch": [0.97, 1.04], "unit_size": 4.0, "max_distance": 28.0},
	"stone_lock": {"folder": "forge", "stem": "stone_lock", "count": 3,
		"db": -7.0, "pitch": [0.93, 1.06], "unit_size": 4.5, "max_distance": 33.0},
	# Brood attacks are close reads. The hiss and rupture carry further so
	# they still cue a dodge when the body's silhouette is behind the player.
	"jaw": {"folder": "forge", "stem": "jaw", "count": 3, "db": -10.0,
		"pitch": [0.91, 1.09], "unit_size": 4.0, "max_distance": 30.0},
	"claw": {"folder": "forge", "stem": "claw", "count": 3, "db": -10.0,
		"pitch": [0.93, 1.08], "unit_size": 4.0, "max_distance": 30.0},
	"body": {"folder": "forge", "stem": "body", "count": 3, "db": -9.0,
		"pitch": [0.9, 1.05], "unit_size": 4.5, "max_distance": 32.0},
	"prime": {"folder": "forge", "stem": "prime", "count": 3, "db": -6.0,
		"pitch": [0.95, 1.04], "max_distance": 46.0},
	"burst": {"folder": "forge", "stem": "burst", "count": 3, "db": -3.0,
		"pitch": [0.92, 1.06], "max_distance": 52.0},
	# These are terminal receipts only. Intact wood, stone and iron have a
	# small dry knock below; a cache never spills coins because it was tapped.
	"keg": {"folder": "forge", "stem": "keg", "count": 3, "db": -3.0,
		"pitch": [0.91, 1.05], "max_distance": 56.0},
	"water": {"folder": "forge", "stem": "water", "count": 3, "db": -6.0,
		"pitch": [0.94, 1.08], "max_distance": 40.0},
	"wind": {"folder": "forge", "stem": "wind", "count": 3, "db": -6.0,
		"pitch": [0.92, 1.06], "max_distance": 40.0},
	"coins": {"folder": "forge", "stem": "coins", "count": 3, "db": -7.0,
		"pitch": [0.94, 1.07], "max_distance": 32.0},
	"rift": {"folder": "forge", "stem": "rift", "count": 3, "db": -4.0,
		"pitch": [0.91, 1.04], "max_distance": 50.0},
	"tap_stone": {"folder": "forge", "stem": "haft_land", "count": 3, "db": -13.0,
		"pitch": [1.08, 1.18], "unit_size": 3.0, "max_distance": 22.0},
	"tap_iron": {"folder": "defense", "stem": "clash", "count": 4, "db": -14.0,
		"pitch": [0.76, 0.85], "unit_size": 3.0, "max_distance": 22.0},
	# A padlock and its chain being worked open: the camp's four latches. It is
	# an interaction, so it sits forward of the combat bed and only a few metres
	# of range - the sound of your own hand at the bars.
	"cage_latch": {"folder": "cage", "stem": "cage_latch", "count": 4,
		"db": -7.0, "pitch": [0.94, 1.04],
		"unit_size": 4.0, "max_distance": 30.0, "cutoff": 9000.0},
	"throw": {"folder": "thrown", "stem": "blade", "count": 3,
		"db": -7.0, "pitch": [0.94, 1.06]},
	# The one menu/UI tick: the latch transient cut small, pitched bright and sat
	# well under everything, because a click is the player's own hand, not an
	# event in the world.
	"ui_click": {"folder": "cage", "stem": "cage_latch", "count": 4,
		"db": -12.0, "pitch": [1.34, 1.48], "bus": "UI"},
	# The four campaign doors. A blunt take pitched down into the floor and sent
	# through the reverb bus: the weight of a door closing, not a drum.
	"menu_thud": {"folder": "impact", "stem": "blunt", "count": 3,
		"db": -2.0, "pitch": [0.62, 0.72], "bus": "Reverb"},
	# A piece lifted off the ground: the latch transient, bright and small, at
	# the drop's own position and only inside a room's reach.
	"pickup": {"folder": "cage", "stem": "cage_latch", "count": 4,
		"db": -10.0, "pitch": [1.08, 1.2],
		"unit_size": 4.0, "max_distance": 26.0, "cutoff": 9000.0},
	# Boots, deliberately the quietest thing in the mix and on their own voice
	# pool: a footfall is texture, and it must never steal a voice from a blow.
	# The local player's step is close to the ear and carries the walk.
	"footstep": {"folder": "step", "stem": "footstep", "count": 12,
		"db": -16.0, "pitch": [0.9, 1.08], "pool": "step",
		"unit_size": 5.0, "max_distance": 40.0, "cutoff": 7000.0},
	# Anybody else's boot: the same takes, far quieter, duller and gone by ten
	# metres (inverse-square falloff). A camp of eight fighters must not sound
	# like a brigade walking through the player's ear.
	"footstep_far": {"folder": "step", "stem": "footstep", "count": 12,
		"db": -30.0, "pitch": [0.86, 1.02], "pool": "step",
		"unit_size": 2.0, "max_distance": 11.0, "cutoff": 3000.0,
		"attenuation": ATTENUATION_INVERSE_SQUARE},
	# Drowned Causeway synthesized biome, creature, and spatial environmental foley.
	"anchor_slam": {"folder": "biome", "stem": "anchor_slam", "count": 5,
		"db": -3.0, "pitch": [0.90, 1.06], "unit_size": 6.5, "max_distance": 52.0, "cutoff": 4800.0},
	"fin_lunge": {"folder": "biome", "stem": "fin_lunge", "count": 5,
		"db": -6.5, "pitch": [0.91, 1.08], "unit_size": 4.5, "max_distance": 34.0, "cutoff": 4400.0,
		"attenuation": ATTENUATION_INVERSE_SQUARE},
	"acid_lob": {"folder": "biome", "stem": "acid_lob", "count": 5,
		"db": -7.0, "pitch": [0.90, 1.08], "unit_size": 5.0, "max_distance": 42.0, "cutoff": 4200.0},
	"acid_burst": {"folder": "biome", "stem": "acid_burst", "count": 5,
		"db": -4.5, "pitch": [0.91, 1.06], "unit_size": 5.5, "max_distance": 44.0, "cutoff": 4600.0},
	"surge_warn": {"folder": "biome", "stem": "surge_warn", "count": 4,
		"db": -4.0, "pitch": [0.94, 1.04], "unit_size": 14.0, "max_distance": 110.0, "cutoff": 3800.0},
	"surge_crash": {"folder": "biome", "stem": "surge_crash", "count": 4,
		"db": -3.0, "pitch": [0.93, 1.05], "unit_size": 14.0, "max_distance": 110.0, "cutoff": 4200.0},
	"tide_lap": {"folder": "biome", "stem": "tide_lap", "count": 4,
		"db": -16.5, "pitch": [0.88, 1.10], "unit_size": 7.0, "max_distance": 44.0, "cutoff": 2600.0},
	"hull_creak": {"folder": "biome", "stem": "hull_creak", "count": 4,
		"db": -17.0, "pitch": [0.88, 1.10], "unit_size": 6.5, "max_distance": 42.0, "cutoff": 2400.0},
	"harbor_chain": {"folder": "biome", "stem": "harbor_chain", "count": 4,
		"db": -17.5, "pitch": [0.90, 1.10], "unit_size": 6.0, "max_distance": 40.0, "cutoff": 3000.0},
	"crab_pinch": {"folder": "biome", "stem": "crab_pinch", "count": 3,
		"db": -6.5, "pitch": [0.90, 1.10], "unit_size": 4.2, "max_distance": 30.0, "cutoff": 4200.0,
		"attenuation": ATTENUATION_INVERSE_SQUARE},
	"crab_shell_clank": {"folder": "biome", "stem": "crab_shell_clank", "count": 3,
		"db": -5.5, "pitch": [0.90, 1.12], "unit_size": 4.5, "max_distance": 32.0, "cutoff": 4600.0,
		"attenuation": ATTENUATION_INVERSE_SQUARE},
	# Drowned Causeway — Rotten Sea Captain Boss spatial foley & attack cues.
	"captain_whistle": {"folder": "biome", "stem": "captain_whistle", "count": 3,
		"db": -5.0, "pitch": [0.95, 1.05], "unit_size": 10.0, "max_distance": 82.0, "cutoff": 4800.0},
	"captain_cannon": {"folder": "biome", "stem": "captain_cannon", "count": 4,
		"db": -2.5, "pitch": [0.92, 1.06], "unit_size": 11.0, "max_distance": 90.0, "cutoff": 4600.0},
	"captain_cannon_lock": {"folder": "biome", "stem": "captain_cannon_lock", "count": 3,
		"db": -5.5, "pitch": [0.96, 1.04], "unit_size": 9.0, "max_distance": 72.0, "cutoff": 4800.0},
	"captain_mine_bounce": {"folder": "biome", "stem": "captain_mine_bounce", "count": 4,
		"db": -5.0, "pitch": [0.91, 1.08], "unit_size": 6.5, "max_distance": 52.0, "cutoff": 4600.0},
	"captain_mine_blast": {"folder": "biome", "stem": "captain_mine_blast", "count": 4,
		"db": -2.0, "pitch": [0.91, 1.06], "unit_size": 12.0, "max_distance": 96.0, "cutoff": 4400.0},
	"captain_chain_yank": {"folder": "biome", "stem": "captain_chain_yank", "count": 4,
		"db": -4.0, "pitch": [0.92, 1.07], "unit_size": 8.0, "max_distance": 64.0, "cutoff": 4800.0},
	"captain_maelstrom": {"folder": "biome", "stem": "captain_maelstrom", "count": 3,
		"db": -3.0, "pitch": [0.94, 1.05], "unit_size": 13.0, "max_distance": 100.0, "cutoff": 4200.0},
	"captain_emerge": {"folder": "biome", "stem": "captain_emerge", "count": 2,
		"db": -2.5, "pitch": [0.95, 1.04], "unit_size": 13.0, "max_distance": 100.0, "cutoff": 4600.0},
	# Pale Gorge synthesized glacier, creature, and spatial environmental foley.
	"ram_skid": {"folder": "biome", "stem": "ram_skid", "count": 5,
		"db": -5.5, "pitch": [0.90, 1.06], "unit_size": 6.0, "max_distance": 46.0, "cutoff": 4400.0},
	"shard_shatter": {"folder": "biome", "stem": "shard_shatter", "count": 5,
		"db": -6.5, "pitch": [0.90, 1.08], "unit_size": 4.8, "max_distance": 36.0, "cutoff": 4600.0,
		"attenuation": ATTENUATION_INVERSE_SQUARE},
	"lance_throw": {"folder": "biome", "stem": "lance_throw", "count": 5,
		"db": -7.0, "pitch": [0.92, 1.08], "unit_size": 5.0, "max_distance": 40.0, "cutoff": 4600.0},
	"lance_pin": {"folder": "biome", "stem": "lance_pin", "count": 5,
		"db": -4.5, "pitch": [0.91, 1.07], "unit_size": 6.0, "max_distance": 46.0, "cutoff": 4600.0},
	"monolith_shatter": {"folder": "biome", "stem": "monolith_shatter", "count": 5,
		"db": -2.5, "pitch": [0.91, 1.06], "unit_size": 8.5, "max_distance": 62.0, "cutoff": 4800.0},
	"ice_sling": {"folder": "biome", "stem": "ice_sling", "count": 5,
		"db": -6.5, "pitch": [0.93, 1.08], "unit_size": 5.0, "max_distance": 34.0, "cutoff": 4800.0},
	"glacier_creak": {"folder": "biome", "stem": "glacier_creak", "count": 4,
		"db": -16.0, "pitch": [0.86, 1.08], "unit_size": 8.0, "max_distance": 52.0, "cutoff": 2200.0},
	"chasm_gust": {"folder": "biome", "stem": "chasm_gust", "count": 4,
		"db": -17.0, "pitch": [0.88, 1.12], "unit_size": 8.0, "max_distance": 52.0, "cutoff": 2400.0},
	"crystal_shift": {"folder": "biome", "stem": "crystal_shift", "count": 4,
		"db": -18.5, "pitch": [0.90, 1.12], "unit_size": 6.0, "max_distance": 38.0, "cutoff": 3000.0},
	"rime_whip": {"folder": "biome", "stem": "rime_whip", "count": 5,
		"db": -5.0, "pitch": [0.90, 1.08], "unit_size": 5.5, "max_distance": 42.0, "cutoff": 4800.0},
	"rime_swipe": {"folder": "biome", "stem": "rime_swipe", "count": 4,
		"db": -7.5, "pitch": [0.91, 1.09], "unit_size": 4.5, "max_distance": 32.0, "cutoff": 4200.0,
		"attenuation": ATTENUATION_INVERSE_SQUARE},
	# Pale Gorge — Glacier Sovereign Boss spatial foley & attack cues.
	"sovereign_spear_rise": {"folder": "biome", "stem": "sovereign_spear_rise", "count": 4,
		"db": -4.0, "pitch": [0.92, 1.06], "unit_size": 10.0, "max_distance": 84.0, "cutoff": 4600.0},
	"sovereign_spear_lock": {"folder": "biome", "stem": "sovereign_spear_lock", "count": 3,
		"db": -5.0, "pitch": [0.96, 1.04], "unit_size": 9.5, "max_distance": 76.0, "cutoff": 4800.0},
	"sovereign_spear_fire": {"folder": "biome", "stem": "sovereign_spear_fire", "count": 4,
		"db": -2.5, "pitch": [0.92, 1.06], "unit_size": 11.5, "max_distance": 92.0, "cutoff": 4800.0},
	"sovereign_monolith_roll": {"folder": "biome", "stem": "sovereign_monolith_roll", "count": 4,
		"db": -2.5, "pitch": [0.91, 1.06], "unit_size": 11.5, "max_distance": 92.0, "cutoff": 4500.0},
	"sovereign_black_ice": {"folder": "biome", "stem": "sovereign_black_ice", "count": 3,
		"db": -3.5, "pitch": [0.94, 1.05], "unit_size": 12.5, "max_distance": 98.0, "cutoff": 4700.0},
	"sovereign_chakram_bounce": {"folder": "biome", "stem": "sovereign_chakram_bounce", "count": 4,
		"db": -4.5, "pitch": [0.92, 1.08], "unit_size": 7.5, "max_distance": 62.0, "cutoff": 4800.0},
	"sovereign_chasm_split": {"folder": "biome", "stem": "sovereign_chasm_split", "count": 3,
		"db": -2.0, "pitch": [0.93, 1.05], "unit_size": 14.0, "max_distance": 110.0, "cutoff": 4400.0},
	"sovereign_prism_core": {"folder": "biome", "stem": "sovereign_prism_core", "count": 3,
		"db": -2.5, "pitch": [0.94, 1.05], "unit_size": 13.5, "max_distance": 105.0, "cutoff": 4700.0},
	# Briarwood (Wilderness) spatial forest ambience & native mob foley.
	"timber_creak": {"folder": "biome", "stem": "timber_creak", "count": 4,
		"db": -17.0, "pitch": [0.88, 1.10], "unit_size": 7.0, "max_distance": 46.0, "cutoff": 2400.0},
	"briar_rustle": {"folder": "biome", "stem": "briar_rustle", "count": 4,
		"db": -18.0, "pitch": [0.90, 1.12], "unit_size": 6.0, "max_distance": 38.0, "cutoff": 2800.0},
	"wood_call": {"folder": "biome", "stem": "wood_call", "count": 4,
		"db": -18.5, "pitch": [0.90, 1.10], "unit_size": 8.5, "max_distance": 56.0, "cutoff": 1900.0},
	"root_slam": {"folder": "biome", "stem": "root_slam", "count": 4,
		"db": -4.0, "pitch": [0.90, 1.06], "unit_size": 6.0, "max_distance": 46.0, "cutoff": 4200.0},
	"warden_scrape": {"folder": "biome", "stem": "warden_scrape", "count": 4,
		"db": -9.0, "pitch": [0.91, 1.08], "unit_size": 4.8, "max_distance": 34.0, "cutoff": 3800.0,
		"attenuation": ATTENUATION_INVERSE_SQUARE},
	"stalker_hiss": {"folder": "biome", "stem": "stalker_hiss", "count": 4,
		"db": -9.5, "pitch": [0.92, 1.10], "unit_size": 4.5, "max_distance": 32.0, "cutoff": 4000.0,
		"attenuation": ATTENUATION_INVERSE_SQUARE},
	# Hollow Beneath (Caves) spatial cavern ambience & ocular/demon foley.
	"cave_drip": {"folder": "biome", "stem": "cave_drip", "count": 5,
		"db": -16.5, "pitch": [0.85, 1.16], "unit_size": 6.5, "max_distance": 44.0, "cutoff": 3000.0},
	"rock_tumble": {"folder": "biome", "stem": "rock_tumble", "count": 4,
		"db": -17.0, "pitch": [0.88, 1.12], "unit_size": 6.5, "max_distance": 44.0, "cutoff": 2600.0},
	"cave_moan": {"folder": "biome", "stem": "cave_moan", "count": 4,
		"db": -16.5, "pitch": [0.88, 1.08], "unit_size": 8.0, "max_distance": 52.0, "cutoff": 1800.0},
	"ocular_chitter": {"folder": "biome", "stem": "ocular_chitter", "count": 5,
		"db": -9.5, "pitch": [0.90, 1.12], "unit_size": 4.5, "max_distance": 34.0, "cutoff": 4200.0,
		"attenuation": ATTENUATION_INVERSE_SQUARE},
	"ocular_gaze": {"folder": "biome", "stem": "ocular_gaze", "count": 4,
		"db": -7.0, "pitch": [0.92, 1.08], "unit_size": 5.5, "max_distance": 42.0, "cutoff": 4200.0},
	"ocular_leap": {"folder": "biome", "stem": "ocular_leap", "count": 4,
		"db": -8.0, "pitch": [0.90, 1.10], "unit_size": 4.8, "max_distance": 36.0, "cutoff": 4000.0,
		"attenuation": ATTENUATION_INVERSE_SQUARE},
	"demon_snarl": {"folder": "biome", "stem": "demon_snarl", "count": 5,
		"db": -11.5, "pitch": [0.88, 1.08], "unit_size": 4.5, "max_distance": 32.0, "cutoff": 3400.0,
		"attenuation": ATTENUATION_INVERSE_SQUARE},
	# Black Sanctuary (Volcanic Cathedral) spatial magma/obsidian ambience & caldera foley.
	"magma_bubble": {"folder": "biome", "stem": "magma_bubble", "count": 5,
		"db": -15.5, "pitch": [0.86, 1.12], "unit_size": 7.5, "max_distance": 48.0, "cutoff": 2200.0},
	"obsidian_crack": {"folder": "biome", "stem": "obsidian_crack", "count": 4,
		"db": -16.0, "pitch": [0.88, 1.10], "unit_size": 7.0, "max_distance": 46.0, "cutoff": 3200.0},
	"sanctuary_toll": {"folder": "biome", "stem": "sanctuary_toll", "count": 4,
		"db": -16.5, "pitch": [0.92, 1.06], "unit_size": 10.0, "max_distance": 66.0, "cutoff": 2000.0},
	"brimstone_charge": {"folder": "biome", "stem": "brimstone_charge", "count": 4,
		"db": -5.5, "pitch": [0.90, 1.06], "unit_size": 6.0, "max_distance": 46.0, "cutoff": 4000.0},
	"magma_erupt": {"folder": "biome", "stem": "magma_erupt", "count": 4,
		"db": -5.5, "pitch": [0.90, 1.08], "unit_size": 6.5, "max_distance": 50.0, "cutoff": 3800.0},
	"salamander_hiss": {"folder": "biome", "stem": "salamander_hiss", "count": 4,
		"db": -10.5, "pitch": [0.90, 1.10], "unit_size": 4.2, "max_distance": 30.0, "cutoff": 4000.0,
		"attenuation": ATTENUATION_INVERSE_SQUARE},
	# Blood Pit (Arena) spatial pit ambience & warhorn.
	"chain_rattle": {"folder": "biome", "stem": "chain_rattle", "count": 4,
		"db": -16.5, "pitch": [0.88, 1.10], "unit_size": 7.0, "max_distance": 46.0, "cutoff": 3000.0},
	"pit_draft": {"folder": "biome", "stem": "pit_draft", "count": 4,
		"db": -17.5, "pitch": [0.88, 1.10], "unit_size": 8.0, "max_distance": 50.0, "cutoff": 2000.0},
	"brazier_pop": {"folder": "biome", "stem": "brazier_pop", "count": 4,
		"db": -18.0, "pitch": [0.90, 1.12], "unit_size": 6.0, "max_distance": 38.0, "cutoff": 2800.0},
	"arena_horn": {"folder": "biome", "stem": "arena_horn", "count": 3,
		"db": -7.5, "pitch": [0.94, 1.04], "unit_size": 16.0, "max_distance": 120.0, "cutoff": 3200.0},
}

## Rows registered at run time. The voice table lives in `VoiceLibrary` because
## a voice is more than a take count - it has a chance, a cooldown and a
## threshold - but which file plays and at what level is this table's business,
## so a voice registers the same row shape an event does and the one mixer below
## plays both.
static var _registered: Dictionary = {}
## Indexed takes for each event. The arrays hold the canonical resources by
## strong reference; rows sharing a path keep the same stream, not copies.
static var _takes: Dictionary = {}
static var _prepared := false


## Add one event the const table does not carry. Re-registering the same name
## replaces the row, because a voice table rebuilt (or injected by a regression)
## must not leave the previous counts behind.
static func register(event: String, row: Dictionary) -> void:
	if event.is_empty() or row.is_empty():
		return
	_registered[event] = row
	_takes.erase(event)
	if _prepared:
		_fill_row(event)


static func has(event: String) -> bool:
	return EVENTS.has(event) or _registered.has(event)


static func entry(event: String) -> Dictionary:
	var row: Dictionary = EVENTS.get(event, {})
	return row if not row.is_empty() else _registered.get(event, {})


static func path(event: String, index: int = 0) -> String:
	var row := entry(event)
	if row.is_empty():
		return ""
	var take := clampi(index, 0, int(row.get("count", 1)) - 1)
	return "%s%s/%s_%02d.ogg" % [str(row.get("dir", DIR)), row.get("folder", ""),
		row.get("stem", ""), take + 1]


## Walk only declared rows and their take counts, never the asset directory.
## Do not select a variant or start a voice during setup: the first actual
## cue must get the same take policy, pitch and player as any other.
static func prepare_bank() -> void:
	if _prepared:
		return
	for event in events():
		_fill_row(event)
	_prepared = true


static func _slots(event: String) -> Array[AudioStream]:
	if not _takes.has(event):
		var slots: Array[AudioStream] = []
		slots.resize(int(entry(event).get("count", 1)))
		_takes[event] = slots
	return _takes[event]


static func _fill_row(event: String) -> void:
	var slots := _slots(event)
	for i in slots.size():
		if slots[i] == null:
			slots[i] = _read_take(path(event, i))


static func _read_take(file: String) -> AudioStream:
	# Aliases (near/far steps, material hits, etc.) reuse the canonical path.
	var resident := ResourceLoader.get_cached_ref(file) as AudioStream
	if resident != null:
		return resident
	if not ResourceLoader.exists(file):
		push_warning("SfxLibrary: missing one-shot %s" % file)
		return null
	return load(file) as AudioStream


static func stream(event: String, index: int = 0) -> AudioStream:
	if not has(event):
		return null
	var slots := _slots(event)
	if slots.is_empty():
		return null
	var take := clampi(index, 0, slots.size() - 1)
	# Headless asset audits may explicitly request individual streams without
	# opening a device or preparing the bank. Live cues only read their slot,
	# including a null slot if setup already diagnosed a missing delivery.
	if not _prepared and slots[take] == null:
		slots[take] = _read_take(path(event, take))
	return slots[take]


static func events() -> Array:
	var names: Array = EVENTS.keys()
	for event in _registered.keys():
		if not names.has(event):
			names.append(event)
	return names
