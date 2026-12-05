extends RefCounted
## Offline recipes for the immutable staff and hostile cast pages.
const Atelier := preload("res://scripts/vfx/atelier.gd")
const Furnace := preload("res://scripts/vfx/schools/solar_furnace.gd")
const Bloom := preload("res://scripts/vfx/schools/mourning_bloom.gd")
const Sunbreak := preload("res://scripts/vfx/schools/sunbreak_ray.gd")
const Ember := preload("res://scripts/vfx/schools/ember_mantle.gd")
const Infernal := preload("res://scripts/vfx/schools/infernal_rites.gd")


static func bake(pages: Dictionary) -> void:
	# A FurnaceSkin accumulates vertices; each page starts on a fresh skin.
	for beat in Furnace.PAGES.size():
		pages[Furnace.PAGES[beat]] = Furnace.FurnaceSkin.new().bake(beat)
	pages[&"furnace/wake"] = Furnace.FurnaceSkin.new().wake()
	pages[&"furnace/runoff"] = Furnace.FurnaceSkin.new().runoff()
	for shape: StringName in Bloom.PAGES:
		pages[Bloom.PAGES[shape]] = Bloom._build(shape)
	for stage: StringName in Sunbreak.PAGES:
		pages[Sunbreak.PAGES[stage]] = Sunbreak._build(stage)
	for shape: int in Ember.PAGES:
		pages[Ember.PAGES[shape]] = Ember._build(shape)
	for form: String in Infernal.PAGES:
		_infernal(pages, Infernal.PAGES[form], form, 0.0)
	for degrees: int in Infernal.BREATH_PAGES:
		_infernal(pages, Infernal.BREATH_PAGES[degrees], "breath", deg_to_rad(degrees) * 0.5)


static func _infernal(pages: Dictionary, layers: Array, form: String, half_arc: float) -> void:
	for layer in layers.size():
		pages[layers[layer]] = Atelier.sculpt(Infernal._draw.bind(form, layer == 1, half_arc))
