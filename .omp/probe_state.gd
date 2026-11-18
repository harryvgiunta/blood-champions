extends SceneTree
## Prints what the game's own save readers see, without adopting or writing any of
## it: the campaign ledger, the meta ledger, the bound campaign's warband, and the
## purse. Used to check a state reset; deletes nothing.

const SaveFile = preload("res://scripts/save_file.gd")

const INDEX := "user://saves/index.json"
const META := "user://roguelite_meta.json"


func _initialize() -> void:
	var index := SaveFile.inspect(INDEX)
	print("INDEX ok=", index.get("ok", false), " problem=", index.get("problem", ""))
	var ledger: Variant = index.get("data", {})
	if ledger is Dictionary:
		var d: Dictionary = ledger
		print("  active=", d.get("active", ""), " slots=", d.get("slots", []))

	var meta := SaveFile.inspect(META)
	print("META ok=", meta.get("ok", false), " problem=", meta.get("problem", ""))
	var body: Variant = meta.get("data", {})
	if body is Dictionary:
		var m: Dictionary = body
		print("  keys=", m.get("keys", 0), " runs=", m.get("runs", 0),
			" best_level=", m.get("best_level", 0),
			" unlocked=", m.get("unlocked", []), " abilities=", m.get("abilities", []))

	var active := ""
	if ledger is Dictionary:
		active = str((ledger as Dictionary).get("active", ""))
	if active.is_empty():
		print("WARBAND (no active campaign)")
		print("PURSE (no active campaign)")
		quit(0)
		return
	var base := "user://saves".path_join(active)
	var warband := SaveFile.inspect(base.path_join("warband_state.json"))
	print("WARBAND ok=", warband.get("ok", false), " problem=", warband.get("problem", ""))
	var wbody: Variant = warband.get("data", {})
	if wbody is Dictionary:
		var w: Dictionary = wbody
		var roster: Variant = w.get("roster", {})
		var mercs: Array = []
		if roster is Dictionary:
			mercs = (roster as Dictionary).get("mercenaries", [])
		print("  version=", w.get("version", "?"), " mercs=", mercs.size(),
			" checkpoint=", w.get("checkpoint", ""), " credits=", w.get("credits", "?"))
	var purse := SaveFile.inspect(base.path_join("player_state.json"))
	print("PURSE ok=", purse.get("ok", false), " problem=", purse.get("problem", ""),
		" credits=", (purse.get("data", {}) as Dictionary).get("credits", "?"))
	quit(0)
