extends Resource
## Authored panel key -> bone name -> measured rest-space carrier.
@export var panels: Dictionary = {}
@export var panel_transforms: Dictionary = {}


## Importer-generated ::Mesh/Skin suffixes aren't persistent identities. The
## GLB paths and authored names survive a clean import and Archer's rebinding.
static func panel_key(part: MeshInstance3D) -> String:
	if part.mesh == null or part.skin == null:
		return ""
	var mesh_path := part.mesh.resource_path.get_slice("::", 0)
	var skin_path := part.skin.resource_path.get_slice("::", 0)
	if not mesh_path.begins_with("res://") or not skin_path.begins_with("res://"):
		return ""
	return "%s|%s|%s|%s|%s" % [mesh_path, skin_path, part.name,
		part.mesh.resource_name, part.skin.resource_name]
