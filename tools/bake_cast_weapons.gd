extends RefCounted
## Offline recipes for the weapon, movement and support cast meshes.
const Atelier := preload("res://scripts/vfx/atelier.gd")
const Rules := preload("res://scripts/ability_rules.gd")
const Aegis := preload("res://scripts/vfx/schools/aegis_order.gd")
const Apothecary := preload("res://scripts/vfx/schools/apothecary.gd")
const Steel := preload("res://scripts/vfx/schools/dancing_steel.gd")
const Falcon := preload("res://scripts/vfx/schools/falcon_volley.gd")
const Gale := preload("res://scripts/vfx/schools/gale_runner.gd")
const Quarry := preload("res://scripts/vfx/schools/hammer_quarry.gd")
const Saber := preload("res://scripts/vfx/schools/saber_calligraphy.gd")
const Sanctum := preload("res://scripts/vfx/schools/sanctum_wards.gd")
const Thorn := preload("res://scripts/vfx/schools/thorn_arrow.gd")
const Veil := preload("res://scripts/vfx/schools/veil_knives.gd")


static func bake(pages: Dictionary) -> void:
	pages[&"aegis/piston"] = Atelier.sculpt(Aegis._piston)
	pages[&"aegis/split_boss"] = Atelier.sculpt(Aegis._split_boss)
	pages[&"aegis/bow_wave"] = Atelier.sculpt(Aegis._bow_wave)
	pages[&"aegis/heaving_fault"] = Atelier.sculpt(Aegis._heaving_fault)
	pages[&"aegis/vault"] = Atelier.sculpt(Aegis._vault)

	pages[&"apothecary/linen"] = Apothecary._binding()
	pages[&"apothecary/cordial"] = Apothecary._last_sip()

	pages[&"dancing_steel/shoulder_banks"] = Atelier.sculpt(Steel._banks)
	pages[&"dancing_steel/thrust_spill"] = Atelier.sculpt(Steel._spill)
	pages[&"dancing_steel/loaded_lip"] = Atelier.sculpt(Steel._roller.bind(true))
	pages[&"dancing_steel/breaker"] = Atelier.sculpt(Steel._roller.bind(false))
	var wave: Dictionary = Rules.by_id("three_strike")["effect"]
	for beat in Steel.FOLD_KEYS.size():
		var side := signi(int(wave["wave_sides"][beat]))
		var scale := float(wave["wave_scales"][beat])
		pages[Steel.FOLD_KEYS[beat]] = Atelier.sculpt(Steel._fold.bind(beat, side, scale))

	for style in Falcon.FOLD_KEYS.size():
		pages[Falcon.FOLD_KEYS[style]] = Atelier.sculpt(Falcon._sculpt.bind(style))

	pages[&"gale_runner/charge"] = Gale._sculpt(true, false)
	pages[&"gale_runner/charge_scuff"] = Gale._sculpt(true, true)
	pages[&"gale_runner/dash"] = Gale._sculpt(false, false)
	pages[&"gale_runner/dash_scuff"] = Gale._sculpt(false, true)

	pages[Quarry.ROCK_KEYS[Quarry.WHEEL]] = Atelier.sculpt(Quarry._wheel)
	pages[Quarry.SILT_KEYS[Quarry.WHEEL]] = Atelier.sculpt(Quarry._kick_dust)
	pages[Quarry.ROCK_KEYS[Quarry.FAULT]] = Atelier.sculpt(Quarry._fault)
	pages[Quarry.SILT_KEYS[Quarry.FAULT]] = Atelier.sculpt(Quarry._fault_dust)
	pages[Quarry.ROCK_KEYS[Quarry.SWEEP]] = Atelier.sculpt(Quarry._swept_grit)
	pages[Quarry.SILT_KEYS[Quarry.SWEEP]] = Atelier.sculpt(Quarry._pressure)
	pages[Quarry.ROCK_KEYS[Quarry.CLEFT]] = Atelier.sculpt(Quarry._cleft)
	pages[Quarry.SILT_KEYS[Quarry.CLEFT]] = Atelier.sculpt(Quarry._vent)

	for cut in Saber.PACKET_KEYS.size():
		pages[Saber.PACKET_KEYS[cut]] = Saber._packet(cut)

	pages[&"sanctum/bellows"] = Atelier.sculpt(Sanctum._breath)
	pages[&"sanctum/cleavage"] = Atelier.sculpt(Sanctum._stone)
	pages[&"sanctum/vault"] = Atelier.sculpt(Sanctum._glass)
	pages[&"sanctum_wards/focus/intake"] = Atelier.sculpt(Sanctum._ink_v2.bind(true))
	pages[&"sanctum_wards/focus/breath"] = Atelier.sculpt(Sanctum._ink_v2.bind(false))

	for kind in Thorn.IDS.size():
		pages[Thorn.STRING_KEYS[kind]] = Atelier.sculpt(Thorn._draw.bind(kind, false))
		pages[Thorn.SHAFT_KEYS[kind]] = Atelier.sculpt(Thorn._draw.bind(kind, true))

	pages[&"veil_knives/peel"] = Atelier.sculpt(Veil._mantle.bind(true))
	pages[&"veil_knives/gather"] = Atelier.sculpt(Veil._mantle.bind(false))
	pages[&"veil_knives/bellows"] = Atelier.sculpt(Veil._bellows)
	pages[&"veil_knives/intake"] = Atelier.sculpt(Veil._intake)
