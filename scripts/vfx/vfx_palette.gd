extends RefCounted
## Element/faction pigment and silhouette, independent of damage simulation aliases.
const COLOURS := {
	"proc_blood": Color(0.95, 0.22, 0.16), "proc_spark": Color(1.0, 0.72, 0.36),
	"proc_heal": Color(0.56, 0.94, 0.62), "proc_gold": Color(1.0, 0.84, 0.40),
	"proc_steel": Color("e9f2ff"),
	"fireball": Color("ff5b18"), "cinder_lance": Color("ffad35"), "bone_spear": Color("d4bd82"),
	"grave_bloom": Color("8ade36"), "splinter_bolt": Color("36e5a1"), "orrery_seed": Color("d47aff"),
	"fire_ray": Color("ffcf52"), "hellfire_breath": Color("ffb127"), "ember_rain": Color("f45127"),
	"snap_shot": Color("79df48"), "twin_nock": Color("ffc34f"), "barrage": Color("ff9b32"),
	"triple_volley": Color("39dc96"), "piercing_shot": Color("389fff"), "rain_of_ash": Color("f77439"),
	"skewer": Color("ae66ff"), "heron_flight": Color("48e2ed"), "belfry_bolt": Color("f3ba3e"),
	"quick_cut": Color("e9a879"), "crosscut": Color("ff8755"), "double_slash": Color("ff6479"),
	"silk_reprise": Color("db74eb"), "lunge_thrust": Color("37e6cf"), "butchers_cut": Color("ed3b65"),
	"gut_hook": Color("87d345"), "three_strike": Color("ca87f4"), "heavy_swing": Color("f6aa3b"),
	"ground_breaker": Color("ff9a1f"), "fault_stamp": Color("bc9451"), "executioner": Color("ff4261"),
	"meridian_fall": Color("e9b948"), "wide_sweep": Color("54c6b0"), "spin_slash": Color("e9ad3c"),
	"cairn_choir": Color("7da68d"), "amber_hew": Color("f69c20"), "reedwake": Color("64d176"),
	"greatsword_overhead": Color("e4aa54"), "quick_stab": Color("b875e8"), "needle_rush": Color("a965ff"),
	"knife_work": Color("d66be3"), "moth_stitch": Color("c66ae0"), "backstab": Color("9e47d9"),
	"shield_shove": Color("4badda"), "shield_bash": Color("51adf0"), "shield_charge": Color("5de5eb"),
	"shield_slam": Color("d89d32"), "rim_hook": Color("3da8b7"), "tidegate": Color("36c5de"), "rebuke": Color("d3d547"),
	"charge": Color("ef9e4c"), "dash": Color("55bce9"), "focus": Color("9d79f3"),
	"energy_shield": Color("438dff"), "ember_ward": Color("ff7f2f"), "stone_skin": Color("5082ae"),
	"bandage": Color("78ce83"), "healing_potion": Color("4be1a1"),
	"sunspokes": Color("ffcb3e"), "rime_javelins": Color("3bc8ff"), "thorn_stair": Color("a5d83c"),
	"comet_steps": Color("ff7e36"), "lantern_cages": Color("db6fea"), "cinder_tempest": Color("ff7022"),
	"vitriol_cloud": Color("bcdf32"), "slag_causeway": Color("ff9b35"), "black_bells": Color("9065ef"),
	"kiln_jaws": Color("ff4935"), "counterwheels": Color("32d6f1"), "returning_falx": Color("ce76f3"),
	"glass_march": Color("51d7bb"), "scissor_gates": Color("ff527b"), "gambler_tiles": Color("b790f8"),
	"blood_spawn": Color("f63258"), "brood_birth": Color("e9599c")}
const CORES := {
	"fireball": "fractured_orb", "cinder_lance": "energy_spike", "bone_spear": "crystal_shard",
	"grave_bloom": "fractured_orb", "splinter_bolt": "sharp_splinter", "orrery_seed": "warped_torus",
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
