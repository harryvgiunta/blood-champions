extends "res://tools/attack_history/enemy_capture.gd"
## Read-only, windowless PLAYER metadata. No actor/controller is instantiated,
## no attack is selected, no VFX is invoked and no movie is recorded.
func _initialize() -> void:
	call_deferred("_inspect_player")

func _inspect_player() -> void:
	var report := {"schema": 1, "mode": "read_only_native_player_metadata", "scripts": {}}
	for path in ["scripts/archer.gd", "scripts/combat.gd", "scripts/warband/warband_body.gd",
			"scripts/player_state.gd", "scripts/arrow.gd", "scripts/thrown_weapon.gd",
			"scripts/blade_trail.gd", "scripts/item_passives.gd", "scripts/warband/air_jump_state.gd"]:
		if not ResourceLoader.exists("res://" + path):
			report.scripts[path] = {"available": false}
			continue
		var script = load("res://" + path)
		var constants: Dictionary = script.get_script_constant_map()
		var selected := {}
		for name in ["ITEMS", "MELEE_VARIANTS", "MAX_NOCK_STACK", "SWORD_DATA", "DAGGER_DATA", "BOW_DATA", "STAFF_DATA",
				"SHOULDER_CHOP", "HIGH_CHOP", "GREAT_CHOP", "GREAT_OVERHEAD", "PARRY_WINDOW"]:
			if constants.has(name): selected[name] = constants[name]
		report.scripts[path] = {"available": true, "methods": script.get_script_method_list(),
			"constants": selected, "lexical": packed_authored_methods("res://" + path)}
	var file := FileAccess.open(OS.get_environment("IRONWOOD_PLAYER_METADATA_OUT"), FileAccess.WRITE)
	if file == null:
		push_error("Cannot write native player metadata")
		quit(2)
		return
	file.store_string(JSON.stringify(report, "\t"))
	file.close()
	print("PLAYER_NATIVE_METADATA_OK")
	quit(0)
