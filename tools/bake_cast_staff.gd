extends RefCounted
## Offline recipes for the immutable player staff pages. Hostile stock is Blender-authored.
const Furnace := preload("res://scripts/vfx/schools/solar_furnace.gd")
const Bloom := preload("res://scripts/vfx/schools/mourning_bloom.gd")
const Sunbreak := preload("res://scripts/vfx/schools/sunbreak_ray.gd")
const Ember := preload("res://scripts/vfx/schools/ember_mantle.gd")


static func bake(pages: Dictionary) -> void:
	for beat in Furnace.PAGES.size():
		pages[Furnace.PAGES[beat]] = Furnace.KilnMesh.new().bake(beat)
	pages[&"furnace/gas"] = Furnace._build_gas()
	for shape: StringName in Bloom.PAGES:
		pages[Bloom.PAGES[shape]] = Bloom._build(shape)
	for stage: StringName in Sunbreak.PAGES:
		pages[Sunbreak.PAGES[stage]] = Sunbreak._build(stage)
	for shape: int in Ember.PAGES:
		pages[Ember.PAGES[shape]] = Ember._build(shape)
