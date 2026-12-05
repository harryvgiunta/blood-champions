extends RefCounted
## A steady, tinted lift on a display copy of a catalog model. Keep the actual
## albedo, relief, ORM and authored glow maps. No lamp, overlay pass or tick.
## The caller owns the palette's lifetime (e.g. one hall, floor or batch).

static func apply(model: Node3D, colour: Color, palette: Dictionary) -> void:
	if model is MeshInstance3D:
		var part := model as MeshInstance3D
		if part.mesh != null:
			if part.material_override != null:
				part.material_override = _lit(part.material_override, colour, palette)
			else:
				for surface in part.mesh.get_surface_count():
					var source := part.get_active_material(surface)
					var lit := _lit(source, colour, palette)
					if lit != source:
						part.set_surface_override_material(surface, lit)
	for child in model.get_children():
		if child is Node3D:
			apply(child, colour, palette)


static func _lit(source: Material, colour: Color, palette: Dictionary) -> Material:
	var pbr := source as BaseMaterial3D
	if pbr == null or pbr.emission_enabled or pbr.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
		return source # Shader-driven fire and authored luminous insets keep their own light.
	if not palette.has(source):
		palette[source] = {}
	var tints: Dictionary = palette[source]
	if not tints.has(colour):
		var lit := pbr.duplicate(false) as BaseMaterial3D
		lit.emission_enabled = true
		lit.emission = colour * pbr.albedo_color.lightened(0.22)
		lit.emission_energy_multiplier = 0.56
		if pbr.albedo_texture != null:
			lit.emission_texture = pbr.albedo_texture
			lit.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
		tints[colour] = lit
	return tints[colour]
