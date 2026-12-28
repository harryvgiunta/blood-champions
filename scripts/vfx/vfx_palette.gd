extends RefCounted
## Element/faction pigment and silhouette, independent of damage simulation aliases.
const COLOURS := {
	"proc_blood": Color(0.95, 0.22, 0.16), "proc_spark": Color(1.0, 0.72, 0.36),
	"proc_heal": Color(0.56, 0.94, 0.62), "proc_gold": Color(1.0, 0.84, 0.40),
	"proc_steel": Color("e9f2ff"),
	"fireball": Color("ff5b18"), "cinder_lance": Color("ffad35"), "bone_spear": Color("e8dec4"),
	"grave_bloom": Color("8ade36"), "splinter_bolt": Color("58caff"), "orrery_seed": Color("72dd46"),
	"thorn_lance": Color("38ef64"), "sporeburst": Color("bbeb24"),
	"frost_shard": Color("35caff"), "winter_star": Color("84e6ff"),
	"sun_cinder": Color("ff8314"), "blood_needle": Color("fa1338"),
	"rime_fan": Color("52cfff"), "briar_volley": Color("74ef32"),
	"searing_arc": Color("ff6414"), "glacier_crash": Color("42abff"),
	"viper_fangs": Color("9aee20"), "cinder_guard": Color("ff4f0c"),
	"fire_ray": Color("ffcf52"), "hellfire_breath": Color("ffb127"), "ember_rain": Color("f45127"),
	"snap_shot": Color("79df48"), "twin_nock": Color("ffc34f"), "barrage": Color("ff9b32"),
	"triple_volley": Color("39dc96"), "piercing_shot": Color("389fff"), "rain_of_ash": Color("f77439"),
	"skewer": Color("ae66ff"), "heron_flight": Color("48e385"), "belfry_bolt": Color("53bdff"),
	"quick_cut": Color("e9a879"), "crosscut": Color("ff8755"), "double_slash": Color("ff6479"),
	"silk_reprise": Color("47cbfa"), "lunge_thrust": Color("37e6cf"), "butchers_cut": Color("ed3b65"),
	"gut_hook": Color("87d345"), "three_strike": Color("ca87f4"), "heavy_swing": Color("f6aa3b"),
	"ground_breaker": Color("ff9a1f"), "fault_stamp": Color("bc9451"), "executioner": Color("ff4261"),
	"meridian_fall": Color("5ba9ff"), "wide_sweep": Color("54c6b0"), "spin_slash": Color("e9ad3c"),
	"cairn_choir": Color("7da68d"), "amber_hew": Color("f69c20"), "reedwake": Color("64d176"),
	"greatsword_overhead": Color("e4aa54"), "quick_stab": Color("b875e8"), "needle_rush": Color("a965ff"),
	"knife_work": Color("d66be3"), "moth_stitch": Color("91eb58"), "backstab": Color("9e47d9"),
	"shield_shove": Color("4badda"), "shield_bash": Color("51adf0"), "shield_charge": Color("5de5eb"),
	"shield_slam": Color("d89d32"), "rim_hook": Color("3da8b7"), "tidegate": Color("36c5de"), "rebuke": Color("d3d547"),
	"charge": Color("ef9e4c"), "dash": Color("55bce9"), "focus": Color("58c7ff"),
	"energy_shield": Color("438dff"), "ember_ward": Color("ff7f2f"), "stone_skin": Color("5082ae"),
	"bandage": Color("78ce83"), "healing_potion": Color("4be1a1"),
	"sunspokes": Color("ffcb3e"), "rime_javelins": Color("3bc8ff"), "thorn_stair": Color("a5d83c"),
	"comet_steps": Color("ff7e36"), "lantern_cages": Color("db6fea"), "cinder_tempest": Color("ff7022"),
	"vitriol_cloud": Color("bcdf32"), "slag_causeway": Color("ff9b35"), "black_bells": Color("9065ef"),
	"kiln_jaws": Color("ff4935"), "counterwheels": Color("32d6f1"), "returning_falx": Color("ce76f3"),
	"glass_march": Color("51d7bb"), "scissor_gates": Color("ff527b"), "gambler_tiles": Color("b790f8"),
	"blood_spawn": Color("f63258"), "brood_birth": Color("e9599c"),
	"lich_soul_volley": Color("28f0b0"), "lich_grave_eruption": Color("24d89e"),
	"lich_blight_nova": Color("44ffc8"), "lich_summon": Color("32e6a8"),
	"lich_phase_pulse": Color("69ffe8")}
const CORES := {
	"fireball": "fractured_orb", "cinder_lance": "energy_spike", "bone_spear": "crystal_shard",
	"grave_bloom": "fractured_orb", "splinter_bolt": "sharp_splinter", "orrery_seed": "warped_torus",
	"thorn_lance": "sharp_splinter", "sporeburst": "fractured_orb", "frost_shard": "crystal_shard",
	"winter_star": "flash_star", "sun_cinder": "spiral_bolt", "blood_needle": "energy_spike",
	"rime_fan": "crystal_shard", "briar_volley": "energy_spike", "glacier_crash": "crystal_shard",
	"viper_fangs": "sharp_splinter", "cinder_guard": "warped_torus",
	"fire_ray": "spiral_bolt", "hellfire_breath": "twisted_funnel", "ember_rain": "diamond_ember",
	"sunspokes": "spiral_bolt", "rime_javelins": "crystal_shard", "thorn_stair": "energy_spike",
	"comet_steps": "fractured_orb", "lantern_cages": "diamond_ember", "cinder_tempest": "radial_shell",
	"vitriol_cloud": "twisted_funnel", "slag_causeway": "energy_spike", "black_bells": "warped_torus",
	"kiln_jaws": "crystal_shard", "counterwheels": "warped_torus", "returning_falx": "slash_arc",
	"glass_march": "crystal_shard", "scissor_gates": "energy_spike", "gambler_tiles": "diamond_ember",
	"blood_spawn": "fractured_orb", "brood_birth": "twisted_funnel", "energy_shield": "warped_torus",
	"ember_ward": "twisted_funnel", "stone_skin": "crystal_shard", "focus": "diamond_ember",
	"charge": "muzzle_burst", "dash": "spiral_bolt", "bandage": "diamond_ember", "healing_potion": "diamond_ember"}

static func colour(id: String) -> Color:
	assert(COLOURS.has(id), "No authored VFX palette: " + id)
	return COLOURS[id]

static func core(id: String) -> String:
	return CORES.get(id, "slash_arc")
