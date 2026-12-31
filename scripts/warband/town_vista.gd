extends RefCounted
## The waterfall is part of the *distant* south rim, beyond the forest's
## collision boundary. Its height and cascades are fixed in town coordinates.
const CANOPY = preload("res://scripts/world/shaders/town_canopy.gdshader")
const FALLS := "res://assets/world/hearthstead_falls.res"
const NOISE = preload("res://assets/world/textures/terrain_noise.png")


static func install(town: Node3D) -> void:
	var ridge := MeshInstance3D.new()
	ridge.name = "KingfisherFalls"
	ridge.mesh = load(FALLS)
	ridge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	town.add_child(ridge)

	# The scatterer's materials are shared with other maps. Only replace
	# the town instances; reuse one new pigment for each atlas and wind pair.
	var pigments: Dictionary[ShaderMaterial, ShaderMaterial] = {}
	for stand in town.get_node("TownWood").get_children():
		if not stand is MultiMeshInstance3D or not stand.material_override is ShaderMaterial:
			continue
		var source: ShaderMaterial = stand.material_override
		if not pigments.has(source):
			var leaves := ShaderMaterial.new()
			leaves.shader = CANOPY
			for parameter in [&"albedo_texture", &"wind_speed", &"wind_strength"]:
				leaves.set_shader_parameter(parameter, source.get_shader_parameter(parameter))
			leaves.set_shader_parameter(&"mottling", NOISE)
			pigments[source] = leaves
		stand.material_override = pigments[source]
		# GroundShade already bakes soft forest tree shadows onto the terrain;
		# keeping outer-wall TownWood out of real-time shadow cascades halves Town GPU cost.
		stand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
