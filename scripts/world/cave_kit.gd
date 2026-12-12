class_name CaveKit
extends RefCounted
## The Weeping Hollow's authored kit at runtime: the tileable rock sets, the
## formation and fauna meshes and the web from `assets/world/cave/` (built by
## `python tools/build_cave_kit.py` in Blender from CC0 Poly Haven scans), and the
## look each area of the cave dresses them in.
##
## Imports are polled only while their threaded tickets are outstanding. A missing
## file is a loud error naming the rebuild command, never a silent stand-in.

const DIR := "res://assets/world/cave/"
const FORMATIONS := "cave_formations.glb"
const FLORA := "cave_flora.glb"
const FAUNA := "cave_fauna.glb"
const ROCK_SHADER: Shader = preload("res://scripts/world/shaders/cave_rock.gdshader")
const SILT_SHADER: Shader = preload("res://scripts/world/shaders/cave_silt.gdshader")
const FORMATION_SHADER: Shader = preload("res://scripts/world/shaders/cave_formation.gdshader")
const FAUNA_SHADER: Shader = preload("res://scripts/world/shaders/cave_fauna.gdshader")
const GLOW_SHADER: Shader = preload("res://scripts/world/shaders/cave_glow.gdshader")
const SHAFT_SHADER: Shader = preload("res://scripts/world/shaders/light_shaft.gdshader")

## The wall scan describes metre-scale clefts; the floor scan describes grit
## between the ledges. They must not print at the same scale from the shoulder.
const SET_METRES := {"limestone": 6.2, "strata": 7.8, "basalt": 6.7, "silt": 1.15}

## How each area of the floor is dressed. `set` is the wall rock; `rock` and
## `floor` tint the rock and the silt; `formation` tints the dripstone and the
## breakdown; `wet` darkens and glosses (pools on the floor when `pools`),
## `streaks` is water down the walls, `growth` the film on damp stone near the
## floor (in `growth_tint`), `stain` what the water leaves behind. `fog`, `haze`
## (exponential density) and `ambient` are the air the eye breathes there.
const AREAS := {
	"mouth": {"set": "limestone", "rock": Color(0.86, 0.83, 0.77), "floor": Color(0.86, 0.83, 0.77),
		"formation": Color(0.81, 0.83, 0.78), "wet": 0.12, "streaks": 0.45, "growth": 0.0, "pools": 0.0,
		"stain": Color(0.66, 0.54, 0.42), "growth_tint": Color(0.24, 0.3, 0.18),
		"fog": Color(0.19, 0.30, 0.40), "haze": 0.042, "ambient": Color(0.57, 0.67, 0.79)},
	"den": {"set": "limestone", "rock": Color(0.78, 0.77, 0.72), "floor": Color(0.86, 0.81, 0.73),
		"formation": Color(0.76, 0.74, 0.69), "wet": 0.05, "streaks": 0.3, "growth": 0.0, "pools": 0.0,
		"stain": Color(0.6, 0.48, 0.36), "growth_tint": Color(0.24, 0.3, 0.18),
		"fog": Color(0.24, 0.27, 0.29), "haze": 0.037, "ambient": Color(0.64, 0.67, 0.70)},
	"gallery": {"set": "basalt", "rock": Color(0.80, 1.00, 1.00), "floor": Color(0.74, 0.93, 0.99),
		"formation": Color(0.64, 0.83, 0.88), "wet": 0.7, "streaks": 0.85, "growth": 0.25, "pools": 0.8,
		"stain": Color(0.5, 0.62, 0.62), "growth_tint": Color(0.12, 0.26, 0.26),
		"fog": Color(0.14, 0.31, 0.40), "haze": 0.05, "ambient": Color(0.50, 0.69, 0.85)},
	"ossuary": {"set": "limestone", "rock": Color(0.83, 0.82, 0.77), "floor": Color(0.91, 0.87, 0.81),
		"formation": Color(0.96, 0.94, 0.90), "wet": 0.04, "streaks": 0.25, "growth": 0.0, "pools": 0.0,
		"stain": Color(0.7, 0.62, 0.5), "growth_tint": Color(0.24, 0.3, 0.18),
		"fog": Color(0.23, 0.31, 0.40), "haze": 0.04, "ambient": Color(0.62, 0.69, 0.83)},
	"garden": {"set": "limestone", "rock": Color(0.81, 0.97, 0.93), "floor": Color(0.74, 0.88, 0.87),
		"formation": Color(0.75, 0.89, 0.84), "wet": 0.35, "streaks": 0.55, "growth": 0.6, "pools": 0.3,
		"stain": Color(0.55, 0.62, 0.46), "growth_tint": Color(0.2, 0.32, 0.14),
		"fog": Color(0.14, 0.29, 0.32), "haze": 0.049, "ambient": Color(0.51, 0.70, 0.76)},
	"mere": {"set": "basalt", "rock": Color(0.86, 0.92, 1.00), "floor": Color(0.78, 0.82, 0.95),
		"formation": Color(0.76, 0.81, 0.95), "wet": 0.55, "streaks": 0.75, "growth": 0.12, "pools": 0.65,
		"stain": Color(0.56, 0.6, 0.66), "growth_tint": Color(0.14, 0.24, 0.24),
		"fog": Color(0.16, 0.23, 0.38), "haze": 0.036, "ambient": Color(0.53, 0.61, 0.84)},
	"chapel": {"set": "limestone", "rock": Color(0.94, 0.92, 1.00), "floor": Color(0.80, 0.87, 0.96),
		"formation": Color(0.91, 0.89, 0.88), "wet": 0.05, "streaks": 0.3, "growth": 0.0, "pools": 0.0,
		"stain": Color(0.66, 0.5, 0.36), "growth_tint": Color(0.24, 0.3, 0.18),
		"fog": Color(0.22, 0.27, 0.41), "haze": 0.041, "ambient": Color(0.62, 0.64, 0.83)},
	"rooted": {"set": "strata", "rock": Color(0.85, 0.79, 0.69), "floor": Color(0.84, 0.81, 0.72),
		"formation": Color(0.76, 0.74, 0.63), "wet": 0.25, "streaks": 0.4, "growth": 0.4, "pools": 0.1,
		"stain": Color(0.60, 0.40, 0.25), "growth_tint": Color(0.25, 0.31, 0.20),
		"fog": Color(0.24, 0.29, 0.30), "haze": 0.037, "ambient": Color(0.66, 0.70, 0.72)},
	"workings": {"set": "strata", "rock": Color(0.80, 0.71, 0.66), "floor": Color(0.85, 0.80, 0.75),
		"formation": Color(0.77, 0.74, 0.71), "wet": 0.05, "streaks": 0.25, "growth": 0.0, "pools": 0.0,
		"stain": Color(0.62, 0.48, 0.34), "growth_tint": Color(0.24, 0.3, 0.18),
		"fog": Color(0.27, 0.24, 0.25), "haze": 0.036, "ambient": Color(0.68, 0.64, 0.65)},
	"ring": {"set": "strata", "rock": Color(0.76, 0.68, 0.71), "floor": Color(0.83, 0.79, 0.75),
		"formation": Color(0.81, 0.74, 0.85), "wet": 0.2, "streaks": 0.55, "growth": 0.0, "pools": 0.05,
		"stain": Color(0.46, 0.22, 0.18), "growth_tint": Color(0.24, 0.3, 0.18),
		"fog": Color(0.22, 0.23, 0.36), "haze": 0.043, "ambient": Color(0.58, 0.58, 0.78)},
	"lair": {"set": "strata", "rock": Color(0.77, 0.61, 0.57), "floor": Color(0.84, 0.73, 0.68),
		"formation": Color(0.84, 0.71, 0.80), "wet": 0.15, "streaks": 0.5, "growth": 0.0, "pools": 0.1,
		"stain": Color(0.5, 0.24, 0.2), "growth_tint": Color(0.24, 0.3, 0.18),
		"fog": Color(0.28, 0.21, 0.23), "haze": 0.034, "ambient": Color(0.69, 0.60, 0.61)},
}

static var _textures: Dictionary = {}
static var _scenes: Dictionary = {}
static var _materials: Dictionary = {}
static var _reported: Dictionary = {}
static var _requests: Dictionary = {}
static var _arrived: Dictionary[String, Resource] = {}


## While the party is choosing a gate, start just the shared imports. Once
## its actual chamber is known, add that rock's maps, not the whole cave kit.
static func begin_room_load(area := "") -> Array[String]:
	var pending: Array[String] = []
	for file: String in [FORMATIONS, FLORA, FAUNA]:
		if not _scenes.has(file):
			_request(DIR + file, "PackedScene", pending)
	if not _textures.has("cave_web"):
		_request(_texture_path("cave_web"), "Texture2D", pending)
	var sets := ["silt"]
	if not area.is_empty():
		sets.append(AREAS.get(area, AREAS["mouth"])["set"])
	for set_id: String in sets:
		for map: String in ["albedo", "orh", "normal"]:
			var id := "cave_%s_%s" % [set_id, map]
			if not _textures.has(id):
				_request(_texture_path(id), "Texture2D", pending)
	# The reader may disappear with a cancelled gate. Reap its tickets even
	# if there is no longer a director or chamber to poll them.
	var tree := Engine.get_main_loop() as SceneTree
	if not pending.is_empty() and tree != null and not tree.process_frame.is_connected(_reap_room_loads):
		tree.process_frame.connect(_reap_room_loads)
	return pending


static func _request(path: String, type_hint: String, pending: Array[String]) -> void:
	if _requests.has(path):
		pending.append(path)
		return
	if _arrived.has(path) or ResourceLoader.has_cached(path) or not ResourceLoader.exists(path):
		return
	if ResourceLoader.load_threaded_request(path, type_hint) == OK:
		_requests[path] = true
		pending.append(path)


static func room_load_pending(paths: Array[String]) -> bool:
	for path in paths:
		if _requests.has(path): return true
	return false


## Keep finished tickets usable without reacquiring them at the door. If the
## party took another route, only the shared models, web and silt stay primed.
static func poll_room_loads() -> void:
	if _requests.is_empty(): return
	for path: String in _requests.keys():
		var state := ResourceLoader.load_threaded_get_status(path)
		if state == ResourceLoader.THREAD_LOAD_IN_PROGRESS: continue
		_requests.erase(path)
		if state == ResourceLoader.THREAD_LOAD_LOADED:
			_arrived[path] = ResourceLoader.load_threaded_get(path)
		elif state == ResourceLoader.THREAD_LOAD_FAILED:
			ResourceLoader.load_threaded_get(path)


static func _reap_room_loads() -> void:
	poll_room_loads()
	if _requests.is_empty():
		var tree := Engine.get_main_loop() as SceneTree
		if tree != null and tree.process_frame.is_connected(_reap_room_loads):
			tree.process_frame.disconnect(_reap_room_loads)


static func _load_path(path: String) -> Resource:
	if _arrived.has(path):
		var result := _arrived[path]
		_arrived.erase(path)
		return result
	if _requests.erase(path):
		return ResourceLoader.load_threaded_get(path)
	return load(path) if ResourceLoader.exists(path) else null


# --- meshes ------------------------------------------------------------------------

## A formation piece by name (`StalagmiteTall`, `StalactiteCarrot`, `Column`,
## `BoulderA` ... see `cave_kit.json`): floor pieces stand on their origin, roof
## pieces hang from it. Empty when the kit is missing.
static func formation(piece: String) -> Mesh:
	return _mesh(FORMATIONS, "Formation_" + piece)


## A fungus piece by name: `CapGiant` (about 2.6 m to the cap's crown) and
## `CapCluster` stand on their origin; a `Shelf` (three brackets) has its back on
## the origin's XY plane and grows out along +Z.
static func flora(piece: String) -> Mesh:
	return _mesh(FLORA, "Flora_" + piece)


## A fauna mesh by name (`Bat`, `Rat`, `Spider`, `Moth`), facing -Z.
static func fauna(piece: String) -> Mesh:
	return _mesh(FAUNA, "Fauna_" + piece)


static func _mesh(file: String, node_name: String) -> Mesh:
	var entry: Dictionary = _scene(file).get(node_name, {})
	if entry.is_empty():
		_report("CaveKit: %s has no '%s'. Rebuild with: python tools/build_cave_kit.py" % [file, node_name])
		return ArrayMesh.new()
	return entry["mesh"]


static func _scene(file: String) -> Dictionary:
	if _scenes.has(file):
		return _scenes[file]
	var out := {}
	var path := DIR + file
	var packed := _load_path(path) as PackedScene
	if packed == null:
		_report("CaveKit: missing %s. Rebuild with: python tools/build_cave_kit.py" % path)
	else:
		var root := packed.instantiate()
		for node in root.find_children("*", "MeshInstance3D", true, false):
			var holder := node as MeshInstance3D
			out[str(holder.name)] = {"mesh": holder.mesh, "material": holder.get_active_material(0)}
		root.free()
	_scenes[file] = out
	return out


# --- materials -----------------------------------------------------------------------

## Cached by area and part. Walls and vaults use triplanar rock; the walkable
## heightfield uses its natural XZ projection.
static func rock_material(area: String, part: String) -> ShaderMaterial:
	var key := "rock:%s:%s" % [area, part]
	if _materials.has(key):
		return _materials[key]
	var spec: Dictionary = AREAS.get(area, AREAS["mouth"])
	var set_id := str(spec["set"])
	var material := ShaderMaterial.new()
	material.shader = SILT_SHADER if part == "floor" else ROCK_SHADER
	material.set_shader_parameter("rock_albedo", texture("cave_%s_albedo" % set_id))
	material.set_shader_parameter("rock_orh", texture("cave_%s_orh" % set_id))
	material.set_shader_parameter("rock_normal", texture("cave_%s_normal" % set_id))
	material.set_shader_parameter("floor_albedo", texture("cave_silt_albedo"))
	material.set_shader_parameter("noise_texture", TextureLibrary.texture("terrain_noise"))
	material.set_shader_parameter("rock_tile", 1.0 / float(SET_METRES[set_id]))
	material.set_shader_parameter("floor_tile", 1.0 / float(SET_METRES["silt"]))
	material.set_shader_parameter("rock_tint", spec["rock"])
	material.set_shader_parameter("floor_tint", spec["floor"])
	material.set_shader_parameter("growth_tint", spec["growth_tint"])
	material.set_shader_parameter("wetness", float(spec["wet"]))
	material.set_shader_parameter("growth", float(spec["growth"]))
	match part:
		"floor":
			material.set_shader_parameter("pools", float(spec["pools"]))
			material.set_shader_parameter("floor_orh", texture("cave_silt_orh"))
			material.set_shader_parameter("floor_normal", texture("cave_silt_normal"))
		"roof":
			material.set_shader_parameter("stain_tint", spec["stain"])
			material.set_shader_parameter("sediment", 0.0)
			material.set_shader_parameter("streaks", 0.0)
		_:
			material.set_shader_parameter("stain_tint", spec["stain"])
			material.set_shader_parameter("streaks", float(spec["streaks"]))
			material.set_shader_parameter("sediment", 0.65)
	_materials[key] = material
	return material


## The kit's baked fungus material, its gills glowing `glow` at `energy`. Shares
## the atlas; the baked emission map says where the light is, `glow` its colour.
static func flora_material(glow: Color, energy: float) -> Material:
	var key := "flora:%s:%.2f" % [glow.to_html(false), energy]
	if _materials.has(key):
		return _materials[key]
	var source: Material = _scene(FLORA).get("Flora_CapGiant", {}).get("material")
	var material: StandardMaterial3D = null
	if source is StandardMaterial3D:
		material = (source as StandardMaterial3D).duplicate()
	else:
		_report("CaveKit: the flora kit has no baked material. Rebuild with: python tools/build_cave_kit.py")
		material = StandardMaterial3D.new()
	material.emission_enabled = true
	material.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	material.emission = glow
	material.emission_energy_multiplier = energy
	# The baked caps are pale: under the fungus's own light they read as pallid
	# flesh at this, not as white plastic.
	material.albedo_color = Color(0.6, 0.63, 0.58)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_materials[key] = material
	return material


## The kit's baked dripstone/breakdown material, tinted for an area (wet areas
## glossier). Shares the atlas; only the parameters are the area's.
static func formation_material(area: String) -> Material:
	var key := "formation:%s" % area
	if _materials.has(key):
		return _materials[key]
	var source: Material = _scene(FORMATIONS).get("Formation_StalagmiteTall", {}).get("material")
	var material: StandardMaterial3D = null
	if source is StandardMaterial3D:
		material = (source as StandardMaterial3D).duplicate()
	else:
		_report("CaveKit: the formation kit has no baked material. Rebuild with: python tools/build_cave_kit.py")
		material = StandardMaterial3D.new()
	var spec: Dictionary = AREAS.get(area, AREAS["mouth"])
	material.albedo_color = spec["formation"]
	material.roughness = lerpf(1.0, 0.55, float(spec["wet"]))
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	# The imported kit shares roughness and metal. Godot may extract AO
	# separately even though all three channels came from one glTF image.
	if material.ao_enabled and material.normal_enabled \
			and material.ao_texture != null and material.roughness_texture != null \
			and material.roughness_texture == material.metallic_texture \
			and material.ao_texture_channel == BaseMaterial3D.TEXTURE_CHANNEL_RED \
			and material.roughness_texture_channel == BaseMaterial3D.TEXTURE_CHANNEL_GREEN \
			and material.metallic_texture_channel == BaseMaterial3D.TEXTURE_CHANNEL_BLUE \
			and material.cull_mode == BaseMaterial3D.CULL_DISABLED:
		var packed := ShaderMaterial.new()
		packed.shader = FORMATION_SHADER
		packed.set_shader_parameter("pigment", material.albedo_texture)
		packed.set_shader_parameter("relief", material.normal_texture)
		packed.set_shader_parameter("finish", material.roughness_texture)
		packed.set_shader_parameter("cavities", material.ao_texture)
		packed.set_shader_parameter("separate_ao", material.ao_texture != material.roughness_texture or material.ao_on_uv2)
		packed.set_shader_parameter("ao_uv2", material.ao_on_uv2)
		packed.set_shader_parameter("tint", material.albedo_color)
		packed.set_shader_parameter("gloss_roughness", material.roughness)
		packed.set_shader_parameter("metallic", material.metallic)
		packed.set_shader_parameter("specular", material.metallic_specular)
		packed.set_shader_parameter("normal_depth", material.normal_scale)
		packed.set_shader_parameter("ao_light_affect", material.ao_light_affect)
		_materials[key] = packed
		return packed
	_materials[key] = material
	return material


## The fauna's vertex-coloured, vertex-animated material for one kind (0 bat,
## 1 rat, 2 spider, 3 moth).
static func fauna_material(kind: int) -> ShaderMaterial:
	var key := "fauna:%d" % kind
	if _materials.has(key):
		return _materials[key]
	var material := ShaderMaterial.new()
	material.shader = FAUNA_SHADER
	material.set_shader_parameter("kind", kind)
	_materials[key] = material
	return material


## Glowworm threads: a cold point of light at the roof, a beaded thread below.
static func glow_material(colour: Color) -> ShaderMaterial:
	var key := "glow:%s" % colour.to_html(false)
	if _materials.has(key):
		return _materials[key]
	var material := ShaderMaterial.new()
	material.shader = GLOW_SHADER
	material.set_shader_parameter("glow", colour)
	_materials[key] = material
	return material


## The light that falls down a shaft: an additive cone, brightest at the hole.
static func shaft_material(colour: Color, height: float) -> ShaderMaterial:
	var key := "shaft:%s:%.2f" % [colour.to_html(false), height]
	if _materials.has(key):
		return _materials[key]
	var material := ShaderMaterial.new()
	material.shader = SHAFT_SHADER
	material.set_shader_parameter("colour", colour)
	material.set_shader_parameter("height", height)
	material.set_shader_parameter("noise_texture", TextureLibrary.texture("terrain_noise"))
	_materials[key] = material
	return material


## Old silk across a corner: the rendered web, lit by whatever torch finds it.
static func web_material() -> StandardMaterial3D:
	var key := "web"
	if _materials.has(key):
		return _materials[key]
	var material := StandardMaterial3D.new()
	material.albedo_texture = texture("cave_web")
	material.albedo_color = Color(0.86, 0.85, 0.8, 0.8)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.roughness = 0.55
	material.emission_enabled = true
	material.emission_texture = texture("cave_web")
	material.emission = Color(0.1, 0.1, 0.1)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_materials[key] = material
	return material


# --- textures ---------------------------------------------------------------------------

static func _texture_path(id: String) -> String:
	return DIR + "textures/" + id + ".png"


static func texture(id: String) -> Texture2D:
	if _textures.has(id):
		return _textures[id]
	var path := _texture_path(id)
	var tex := _load_path(path) as Texture2D
	if tex == null:
		_report("CaveKit: missing texture %s. Rebuild with: python tools/build_cave_kit.py" % path)
		tex = TextureLibrary.texture("")
	_textures[id] = tex
	return tex


static func _report(message: String) -> void:
	if _reported.has(message):
		return
	_reported[message] = true
	push_error(message)
