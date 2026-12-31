class_name WorldEnvironmentKit
extends WorldEnvironment
## The campaign has one camera world, even while the island sits above the town.
## Change that world's sky and key together; never leave a town sun shining into
## the cave. Local fires still light the people and stone immediately beside them.

const OUTDOORS := {
	"town": {"sky": preload("res://assets/world/skies/hearthstead.png"), "toward": Vector3(-0.613365, 0.681998, 0.398324),
		"key": Color("ffeac7"), "energy": 0.84, "fill": Color("9cc6ec"),
		"ambient": 0.55, "haze": Color("94d8eb"), "depth": Vector2(13, 121)},
	"wilderness": {"sky": preload("res://assets/world/skies/briarwood.png"), "toward": Vector3(0.354197, 0.325568, -0.876670),
		"key": Color("fff1cc"), "energy": 0.90, "fill": Color("b3c6d1"),
		"ambient": 0.84, "haze": Color("7b9695"), "depth": Vector2(26, 235)},
	"arena": {"sky": preload("res://assets/world/skies/blood_pit.png"), "toward": Vector3(-0.217286, 0.258819, -0.941169),
		"key": Color("ffce9e"), "energy": 1.04, "fill": Color("c5b6c9"),
		"ambient": 0.78, "haze": Color("927584"), "depth": Vector2(26, 200)},
}

## A private staging viewport applies its selected biome instead of the town.
var initial_place := "town"
static var _skies: Dictionary[String, Sky] = {} # Immutable panoramas, also used by the loading eye.
var _key := DirectionalLight3D.new()

func _ready() -> void:
	_key.name = "PaintedSkyKey"
	_key.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	# Single crisp orthogonal shadow pass for the town square keeps draw calls
	# and vertex submissions low while preserving grounded architectural shadows.
	_key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	_key.directional_shadow_blend_splits = false
	_key.directional_shadow_max_distance = 18.0
	_key.directional_shadow_fade_start = 0.78
	_key.shadow_normal_bias = 1.35
	_key.shadow_bias = 0.035
	_key.shadow_blur = 0.75
	add_child(_key)
	if not initial_place.is_empty():
		outdoors(initial_place)

func indoors(air: Environment) -> void:
	_key.shadow_enabled = false
	_key.hide()
	environment = air

static func sky_for(place: String) -> Sky:
	if not _skies.has(place):
		var paint := PanoramaSkyMaterial.new()
		paint.panorama = OUTDOORS[place].sky
		var sky := Sky.new()
		sky.sky_material = paint
		sky.radiance_size = Sky.RADIANCE_SIZE_64
		# Amortize the radiance layers instead of blocking the first frame.
		sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
		_skies[place] = sky
	return _skies[place]

func outdoors(place: String, tint: Color = Color.WHITE, haze_scale: float = 1.0) -> void:
	var look: Dictionary = OUTDOORS[place]
	var air := Environment.new()
	air.background_mode = Environment.BG_SKY
	air.sky = sky_for(place)
	# A cool fill keeps faces readable under the awnings. The town gets
	# a reflected sky on glass and metals; enemy arenas retain matte fill.
	var town := place == "town"
	air.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.ambient_light_color = look.fill
	air.ambient_light_energy = look.ambient
	air.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	air.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	air.tonemap_exposure = 1.06
	air.fog_enabled = true
	# Disable multi-pass Compatibility fullscreen bloom by default: emissive
	# spell rims & additive halos carry the pop at a fraction of the GPU cost.
	air.glow_enabled = false
	air.fog_mode = Environment.FOG_MODE_DEPTH
	var depth: Vector2 = look.depth
	air.fog_depth_begin = depth.x
	air.fog_depth_end = depth.y / maxf(haze_scale, 0.5)
	air.fog_depth_curve = 1.05
	air.fog_light_color = look.haze
	air.fog_light_energy = 0.91
	air.fog_sky_affect = 0.0
	air.fog_aerial_perspective = 0.0 # the fog pigment already matches the painted ridge
	air.fog_density = 0.86 # the mode setter resets density; write it last
	if town:
		air.background_energy_multiplier = 0.81
		air.tonemap_exposure = 0.90
		air.fog_light_energy = 0.82
		air.fog_sun_scatter = 0.12
		air.adjustment_enabled = false
	environment = air
	_key.shadow_enabled = town
	var source: Vector3 = look.toward
	_key.basis = Basis.looking_at(-source.normalized(), Vector3.UP)
	_key.light_color = Color(look.key) * tint
	_key.light_energy = look.energy
	_key.show()


## Under an open sky, the flame is the distant cue. Fade the *light on its
## surroundings* during the approach instead of shading the entire island by
## lamps across the ring. The cave and portrait have independent lighting.
static func budget_practicals(place: Node3D) -> void:
	for node in place.find_children("*", "OmniLight3D", true, false):
		var lamp := node as OmniLight3D
		if lamp.get_world_3d() != place.get_world_3d():
			continue
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = clampf(lamp.omni_range, 7.0, 14.0)
		lamp.distance_fade_length = 8.0
