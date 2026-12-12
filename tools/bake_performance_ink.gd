extends SceneTree
## Rebuild the complete resident event atlas. A partial or duplicate school
## must never replace the shipped book. Run in an imported project.
const SCHOOLS := [preload("res://tools/action_direction/lightsteel_ink.gd"),
	preload("res://tools/action_direction/knives_ink.gd"),preload("res://tools/action_direction/quarrysteel_ink.gd"),
	preload("res://tools/action_direction/boards_ink.gd"),preload("res://tools/action_direction/fletchers_ink.gd"),
	preload("res://tools/action_direction/staffworks_ink.gd"),preload("res://tools/action_direction/vestments_ink.gd"),
	preload("res://tools/action_direction/elemental_ink.gd")]
const BRIEFS := "res://tools/action_direction/briefs.json"
const OUT := "res://assets/vfx/action_ink.res"
const SOCKETS := ["blade","left_blade","tip","left_tip","edge","left_edge","hand","left_hand","chest","head","body","shield","rim","rim_aim","boot","support","nock","staff","ray","missile","contact","contact_upright","crossing","scissor","stitch"]

func _initialize() -> void:
	var stock := {}
	for school in SCHOOLS: school.bake(stock)
	var briefs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(BRIEFS))
	var events := {}
	var verts := 0
	var triangles := 0
	var serial := 0
	stock.sort()
	for key: String in stock:
		var parts := key.split("/")
		if parts.size()!=2 or not briefs.has(parts[0]):
			push_error("Unexpected ink key: " + key)
			quit(2)
			return
		var recipe: Dictionary = stock[key]
		var mesh: ArrayMesh = recipe.mesh
		if not SOCKETS.has(recipe.anchor) or mesh == null or mesh.get_surface_count()!=1:
			push_error("Bad anchor or empty surface: "+key)
			quit(2)
			return
		mesh.resource_scene_unique_id = "page_%03d" % serial
		serial += 1
		var n := mesh.surface_get_array_len(0)
		if n > 16000: push_warning("Heavy ink page: %s %d vertices" % [key,n])
		verts += n
		triangles += mesh.surface_get_array_index_len(0)/3
		var names := parts[1].split("@",true,1)
		recipe.tag = names[1] if names.size()==2 else ""
		if not events.has(parts[0]): events[parts[0]] = {}
		if not events[parts[0]].has(names[0]): events[parts[0]][names[0]] = []
		events[parts[0]][names[0]].append(recipe)
	if events.size() != briefs.size():
		push_error("Incomplete performance coverage %d / %d" % [events.size(),briefs.size()])
		quit(2)
		return
	var resource := Resource.new()
	resource.set_meta(&"events",events)
	var err := ResourceSaver.save(resource,OUT,ResourceSaver.FLAG_COMPRESS)
	print("ACTION_INK_BAKE actions=%d pages=%d vertices=%d triangles=%d save=%s" % [events.size(),serial,verts,triangles,error_string(err)])
	quit(0 if err==OK else 1)
