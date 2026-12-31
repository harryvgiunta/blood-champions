extends RefCounted
## A double gate draws once, when the board is dealt. Sixteen challenges travel
## anywhere; four name an extra elite native to the destination. In particular,
## the Pit still fields only duelists, and never imports a forest flying mob.
const COMMON := [
	{"id": "swarm", "label": "Swarm", "budget_mult": 1.5, "live_cap_add": 6},
	{"id": "life", "label": "Enemy life +50%", "life": 1.5},
	{"id": "damage", "label": "Enemy damage +50%", "damage": 1.5},
	{"id": "speed", "label": "Enemy speed +50%", "speed": 1.5},
	{"id": "rain", "label": "Explosive rain"},
	{"id": "respawn", "label": "Foes return once"},
	{"id": "rupture", "label": "Explode on death"},
	{"id": "twins", "label": "Two extra elites", "bonus_elites": 2},
	{"id": "tide", "label": "Blood Spawn +50%"},
	{"id": "volatile", "label": "Volatile brood"},
	{"id": "hunters", "label": "Swift brood"},
	{"id": "regen", "label": "Enemy regeneration"},
	{"id": "giants", "label": "Elite life +100%", "elite_life": 2.0},
	{"id": "glass", "label": "Glass cannons", "damage": 2.0, "life": 0.7},
	{"id": "juggernauts", "label": "Juggernauts", "life": 2.0, "speed": 0.75},
	{"id": "frenzy", "label": "Frenzy", "damage": 1.3, "speed": 1.3},
]

const CHAMPIONS := {
	"wilderness": [
		{"id": "runt", "label": "Elite runt", "champion": {"kind": "watcher", "species": "hollow_runt"}},
		{"id": "warden", "label": "Elite warden", "champion": {"kind": "watcher", "species": "hollow_warden"}},
		{"id": "archer", "label": "Elite archer", "champion": {"kind": "archer", "species": "hollow_warden"}},
		{"id": "grimoire", "label": "Elite grimoire", "champion": {"kind": "flying", "species": "cursed_grimoire"}},
	],
	"caves": [
		{"id": "bat", "label": "Elite bat", "champion": {"kind": "flying", "species": "screech_bat"}},
		{"id": "beast", "label": "Elite hell beast", "champion": {"kind": "devil", "species": "beast"}},
		{"id": "gargoyle", "label": "Elite gargoyle", "champion": {"kind": "devil", "species": "gargoyle"}},
		{"id": "succubus", "label": "Elite succubus", "champion": {"kind": "devil", "species": "succubus"}},
	],
	"sanctuary": [
		{"id": "ram", "label": "Elite Brimstone Ram", "champion": {"kind": "sanctuary", "species": "brimstone_ram"}},
		{"id": "ashen", "label": "Elite Ashen Gargoyle", "champion": {"kind": "flying", "species": "ashen_gargoyle"}},
		{"id": "iron_ram", "label": "Armoured Brimstone Ram", "champion": {"kind": "sanctuary", "species": "brimstone_ram", "life": 1.5}},
		{"id": "swift_ashen", "label": "Swift Ashen Gargoyle", "champion": {"kind": "flying", "species": "ashen_gargoyle", "speed": 1.5}},
	],
	"arena": [
		{"id": "iron", "label": "Elite iron clone", "champion": {"kind": "clone", "life": 1.5}},
		{"id": "swift", "label": "Elite swift clone", "champion": {"kind": "clone", "speed": 1.5}},
		{"id": "vicious", "label": "Elite vicious clone", "champion": {"kind": "clone", "damage": 1.5}},
		{"id": "veteran", "label": "Elite veteran", "champion": {"kind": "clone", "veteran": true}},
	],
	"drowned_causeway": [
		{"id": "anchor", "label": "Elite Anchor Brute", "champion": {"kind": "tideborn", "species": "anchor_brute"}},
		{"id": "stalker", "label": "Elite Fin Stalker", "champion": {"kind": "tideborn", "species": "fin_stalker"}},
		{"id": "iron_anchor", "label": "Armoured Anchor Brute", "champion": {"kind": "tideborn", "species": "anchor_brute", "life": 1.5}},
		{"id": "swift_stalker", "label": "Swift Fin Stalker", "champion": {"kind": "tideborn", "species": "fin_stalker", "speed": 1.5}},
	],
	"pale_gorge": [
		{"id": "glacier_ram", "label": "Elite Glacier Ram", "champion": {"kind": "frostbound", "species": "glacier_ram"}},
		{"id": "valkyrie", "label": "Elite Frost Valkyrie", "champion": {"kind": "flying", "species": "frost_valkyrie"}},
		{"id": "iron_glacier_ram", "label": "Armoured Glacier Ram", "champion": {"kind": "frostbound", "species": "glacier_ram", "life": 1.5}},
		{"id": "swift_valkyrie", "label": "Swift Frost Valkyrie", "champion": {"kind": "flying", "species": "frost_valkyrie", "speed": 1.5}},
	],
}


static func roll(dice: RandomNumberGenerator, biome: String) -> Dictionary:
	var champions: Array = CHAMPIONS[biome]
	var index := dice.randi_range(0, COMMON.size() + champions.size() - 1)
	if index < COMMON.size(): return COMMON[index]
	return champions[index - COMMON.size()]
