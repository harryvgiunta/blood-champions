extends SceneTree
## Read-only resource inspection in an empty temporary project. No gameplay scripts
## are instantiated, no scene is imported, and no retained resource is saved.
var object_hashes := {}
var failures: Array[String] = []

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		push_error("Expected input JSON and output JSON")
		quit(2)
		return
	var request: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if request.has("pack") and not ProjectSettings.load_resource_pack(str(request.pack), true):
		failures.append("Cannot mount pack: " + str(request.pack))
	var output := {"banks": {}, "scripts": {}, "script_hashes": {}, "script_storage": {}, "failures": failures}
	for entry: Dictionary in request.get("banks", []):
		var path := str(entry.path)
		if not FileAccess.file_exists(path):
			output.banks[entry.key] = {"status": "absent"}
			continue
		var resource := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP)
		if resource == null:
			output.banks[entry.key] = {"status": "load_failed"}
			failures.append("Cannot load " + path)
			continue
		var members := {}
		var kind := "unknown"
		if resource is AnimationLibrary:
			kind = "animations"
			for name in resource.get_animation_list():
				var animation: Animation = resource.get_animation(name)
				members[str(name)] = {"sha256": _hash(animation), "tracks": animation.get_track_count(), "length": animation.length}
		elif resource.has_meta(&"events"):
			kind = "action_events"
			var events: Dictionary = resource.get_meta(&"events")
			for action in events:
				var beats := {}
				for beat in events[action]:
					beats[str(beat)] = _hash(events[action][beat])
				members[str(action)] = {"sha256": _hash(events[action]), "beats": beats}
		elif resource.has_meta(&"meshes"):
			kind = "meshes"
			var meshes: Dictionary = resource.get_meta(&"meshes")
			for name in meshes:
				var mesh: Mesh = meshes[name]
				members[str(name)] = {"sha256": _hash(mesh), "surfaces": mesh.get_surface_count()}
		else:
			failures.append("Unknown bank shape: " + path)
		output.banks[entry.key] = {"status": "loaded", "kind": kind, "members": members, "content_sha256": _hash(resource)}
	for path: String in request.get("scripts", []):
		var resource_path := "res://" + path
		if FileAccess.file_exists(resource_path):
			output.scripts[path] = FileAccess.get_file_as_string(resource_path)
			output.script_hashes[path] = FileAccess.get_sha256(resource_path)
			output.script_storage[path] = resource_path
		elif FileAccess.file_exists(resource_path + ".remap"):
			var remap := ConfigFile.new()
			if remap.load(resource_path + ".remap") == OK:
				var stored := str(remap.get_value("remap", "path", ""))
				if not stored.is_empty() and FileAccess.file_exists(stored):
					output.script_hashes[path] = FileAccess.get_sha256(stored)
					output.script_storage[path] = stored
	if request.has("motion_scene"):
		output.base_animations = _scene_animations(str(request.motion_scene))
	output.asset_hashes = {}
	for path: String in request.get("assets", []):
		var resource_path := "res://" + path
		if FileAccess.file_exists(resource_path):
			output.asset_hashes[path] = FileAccess.get_sha256(resource_path)
	var file := FileAccess.open(args[1], FileAccess.WRITE)
	if file == null:
		push_error("Cannot write requested metadata output")
		quit(2)
		return
	file.store_string(JSON.stringify(output))
	print("RESOURCE_FINGERPRINT banks=%d scripts=%d failures=%d" % [output.banks.size(), output.scripts.size(), failures.size()])
	quit(0 if failures.is_empty() else 1)

func _scene_animations(path: String) -> Dictionary:
	var packed_path := ""
	for suffix in [".remap", ".import"]:
		if not FileAccess.file_exists(path + suffix): continue
		var mapping := ConfigFile.new()
		if mapping.load(path + suffix) == OK:
			var candidate := str(mapping.get_value("remap", "path", ""))
			if candidate.ends_with(".scn") and FileAccess.file_exists(candidate): packed_path = candidate
	if packed_path.is_empty():
		return {"status": "no_readable_imported_scene", "members": {}}
	var packed := ResourceLoader.load(packed_path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as PackedScene
	if packed == null: return {"status": "scene_load_failed", "members": {}}
	var scene := packed.get_state()
	var clips := {}
	for node in scene.get_node_count():
		for property in scene.get_node_property_count(node):
			var value: Variant = scene.get_node_property_value(node, property)
			if value is AnimationLibrary:
				var property_name := str(scene.get_node_property_name(node, property))
				var prefix := property_name.trim_prefix("libraries/") if property_name.begins_with("libraries/") else ""
				_append_library(clips, value, prefix)
			elif value is Dictionary:
				for key in value:
					if value[key] is AnimationLibrary:
						_append_library(clips, value[key], str(key))
	return {"status": "loaded" if not clips.is_empty() else "no_animation_libraries_found",
		"members": clips, "resource_path": packed_path, "resource_sha256": FileAccess.get_sha256(packed_path)}

func _append_library(clips: Dictionary, library: AnimationLibrary, prefix: String) -> void:
	for name in library.get_animation_list():
		var animation: Animation = library.get_animation(name)
		var clip_name := str(name) if prefix.is_empty() else prefix + "/" + str(name)
		clips[clip_name] = {"sha256": _hash(animation), "tracks": animation.get_track_count(),
			"length": animation.length, "algorithm": "godot-animation-storage-v1"}

func _hash(value: Variant) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(var_to_bytes(_canonical(value)))
	return context.finish().hex_encode()

func _canonical(value: Variant) -> Variant:
	if value is Resource:
		var identity: int = value.get_instance_id()
		if object_hashes.has(identity):
			return {"resource_class": value.get_class(), "content_sha256": object_hashes[identity]}
		var properties := {}
		# Storage properties include actual mesh buffers, animation keyframes,
		# timing, tracks, materials and metadata. Ignore only serialization IDs.
		for descriptor in value.get_property_list():
			var name := str(descriptor.name)
			if int(descriptor.usage) & PROPERTY_USAGE_STORAGE == 0:
				continue
			if name in ["resource_path", "resource_name", "resource_local_to_scene", "resource_scene_unique_id", "script"]:
				continue
			properties[name] = _canonical(value.get(name))
		var sha := _hash(properties)
		object_hashes[identity] = sha
		return {"resource_class": value.get_class(), "content_sha256": sha}
	if value is Dictionary:
		var keys: Array = value.keys()
		keys.sort_custom(func(a, b): return str(a) < str(b))
		var pairs := []
		for key in keys:
			pairs.append([_canonical(key), _canonical(value[key])])
		return {"dictionary": pairs}
	if value is Array:
		var items := []
		for item in value:
			items.append(_canonical(item))
		return items
	# Native math and packed arrays retain full binary precision and type.
	return value
