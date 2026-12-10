extends SceneTree
## Co-op players keep distinct appearances across the field, snapshots and previews.
## A look is a pure function of the persistent player id: every peer and every
## reload dresses the same character identically. Eight consecutive players get
## distinct faces and hairstyles inside the authored height band. The rig applies the
## look: the shipped head is replaced by its variant, one hairstyle and one beard
## are drawn, the shirt and skin are tinted from the veiled maps, hair goes under
## a helmet and head hitboxes follow the height.
##
##     godot --headless --path . --script res://tests/warband_appearance_regression.gd

const Looks = preload("res://scripts/warband/warband_looks.gd")
const Archer = preload("res://scripts/archer.gd")
const ActorScript = preload("res://scripts/warband/warband_body.gd")
const ArmorData = preload("res://scripts/armor_data.gd")
const Controller = preload("res://scripts/warband/possession_controller.gd")
const Band = preload("res://scripts/warband/warband_state.gd")
const Preview = preload("res://scripts/character_preview.gd")
const SkinSurface = preload("res://scripts/blood_surface.gd")
const State = preload("res://scripts/player_state.gd")

const FACES_PATH := "res://assets/characters/warband/ironwood_faces.glb"
const HAIR_PATH := "res://assets/characters/warband/ironwood_hair.glb"
const SKIN_PATH := "res://assets/characters/warband/warband_skin_basecolor.png"
const SHIRT_PATH := "res://assets/characters/warband/warband_shirt_basecolor.png"
const SHORTS_PATH := "res://assets/characters/warband/warband_shorts_basecolor.png"
const DEPLOYED_BODIES := 8

var checks := 0
var failures := 0

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("WARBAND_LOOK_FAIL  ", message)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	check_table()
	check_determinism()
	check_distinct_bodies()
	check_assets()
	await check_rig()
	await check_untouched_rig()
	await check_actor()
	await check_cast()
	print("WARBAND_APPEARANCE_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)


# --- the authored table -----------------------------------------------------

func check_table() -> void:
	var table := Looks.data()
	check(not table.is_empty(), "the look table loads")
	var faces: Array = table.get("faces", [])
	var hairs: Array = table.get("hair", [])
	var beards: Array = table.get("beards", [])
	var tones: Dictionary = table.get("tones", {})
	var eyes: Array = table.get("eye_tones", [])
	check(faces.size() >= DEPLOYED_BODIES, "there is a face per deployable body (%d)" % faces.size())
	check(hairs.size() >= DEPLOYED_BODIES, "there is a hairstyle per deployable body (%d)"
		% hairs.size())
	check(beards.size() >= 3, "the beards are authored (%d)" % beards.size())
	check(eyes.size() >= 4, "the iris tones are authored (%d)" % eyes.size())
	for key in ["skin", "shirt", "shorts", "hair"]:
		var palette: Array = tones.get(key, [])
		check(palette.size() >= 4, "the %s palette carries variation (%d)" % [key, palette.size()])
		var valid := true
		for entry in palette:
			valid = valid and _is_hex(str(entry))
		check(valid, "every %s tone is a #rrggbb colour" % key)
	# Palette entry 0 is the measured base of the shipped texture: that is what
	# makes an untinted player look exactly as he shipped, and it is a claim the
	# authoring tool makes in its own metadata.
	var veil: Dictionary = table.get("veil", {})
	for key in ["skin", "shirt", "shorts"]:
		var palette: Array = tones.get(key, [])
		check(not palette.is_empty() and _same_tone(str(palette[0]), veil.get(key)),
			"the %s palette starts at the measured base colour" % key)

func _is_hex(value: String) -> bool:
	if value.length() != 7 or not value.begins_with("#"):
		return false
	for index in range(1, 7):
		if not value[index] in "0123456789abcdefABCDEF":
			return false
	return true


## The palettes are sRGB hex and `veil` is the same measured base as linear RGB
## floats, because that is the space `albedo_color` multiplies in. One tone in two
## encodings: compare them in one space, at half an 8-bit step of slack.
func _same_tone(hex: String, linear: Variant) -> bool:
	if not (linear is Array) or not _is_hex(hex):
		return false
	var measured: Array = linear
	if measured.size() != 3:
		return false
	var tone := Color(hex).srgb_to_linear()
	return absf(tone.r - float(measured[0])) <= 0.006 \
		and absf(tone.g - float(measured[1])) <= 0.006 \
		and absf(tone.b - float(measured[2])) <= 0.006


# --- determinism ------------------------------------------------------------

func check_determinism() -> void:
	var first := Looks.profile_for(3).duplicate()
	var again := Looks.profile_for(3)
	check(first == again, "a look is the same every time it is asked for")
	Looks._profiles.clear()
	var rebuilt := Looks.profile_for(3)
	check(rebuilt == first, "a look does not depend on having been asked for before")
	# Order must not matter either: an id looked at alone answers the same as one
	# looked at after the rest of the roster.
	var alone := Looks.profile_for(7).duplicate()
	Looks._profiles.clear()
	for id in range(1, 13):
		Looks.profile_for(id)
	check(Looks.profile_for(7) == alone, "a look does not depend on the order bodies spawn in")
	check(Looks.profile_for(0) == Looks.profile_for(1), "id 0 uses the first player profile")


# --- eight different men ----------------------------------------------------

func check_distinct_bodies() -> void:
	var faces := {}
	var hairs := {}
	var heights := {}
	var skins := {}
	var shirts := {}
	var shorts := {}
	var lowest := 2.0
	var highest := 0.0
	for id in range(1, DEPLOYED_BODIES + 1):
		var profile := Looks.profile_for(id)
		faces[int(profile["face"])] = true
		hairs[str(profile["hair_name"])] = true
		skins[str(profile["skin"])] = true
		shirts[str(profile["shirt"])] = true
		shorts[str(profile["shorts"])] = true
		var height := float(profile["height"])
		heights[snappedf(height, 0.001)] = true
		lowest = minf(lowest, height)
		highest = maxf(highest, height)
		check(height >= Looks.HEIGHT_MIN - 0.001 and height <= Looks.HEIGHT_MAX + 0.001,
			"player %d is inside the height band (%.3f)" % [id, height])
		check(float(profile["height"]) >= 0.80 and float(profile["height"]) <= 1.20,
			"player %d height is a legal rig scale" % id)
		check(int(profile["beard"]) >= 0 and int(profile["beard"])
			< (Looks.data().get("beards", []) as Array).size(),
			"player %d wears an authored beard" % id)
		check(int(profile["eye"]) >= 0 and int(profile["eye"])
			< (Looks.data().get("eye_tones", []) as Array).size(),
			"player %d has an authored iris" % id)
		var tones: Dictionary = Looks.data().get("tones", {})
		for key in ["skin", "shirt", "shorts", "hair_tone"]:
			check((tones.get(key.substr(0, key.length() - 5) if key == "hair_tone" else key,
				[]) as Array).has(str(profile[key])),
				"player %d %s is a palette entry" % [id, key])
	check(faces.size() == DEPLOYED_BODIES, "eight bodies, eight different faces")
	check(skins.size() == DEPLOYED_BODIES, "eight bodies, eight different skins")
	check(shirts.size() == DEPLOYED_BODIES, "eight bodies, eight different shirts")
	check(shorts.size() == DEPLOYED_BODIES, "eight bodies, eight different shorts")
	# The finite palette wraps for later player ids.
	check(Looks.profile_for(DEPLOYED_BODIES + 1)["shirt"]
		== Looks.profile_for(1)["shirt"], "the ninth body reuses the first shirt")
	check(hairs.size() == DEPLOYED_BODIES, "eight bodies, eight different haircuts")
	check(heights.size() >= 4, "the band is at four or more distinct heights (%d)" % heights.size())
	check(highest - lowest >= 0.10, "the tallest man is a hand above the shortest (%.2f m to %.2f m)"
		% [highest * 1.869, lowest * 1.869])


# --- the authored assets ----------------------------------------------------

func check_assets() -> void:
	check(ResourceLoader.exists(FACES_PATH), "the faces asset imports")
	check(ResourceLoader.exists(HAIR_PATH), "the hair asset imports")
	check(ResourceLoader.exists(SKIN_PATH), "the veiled skin map imports")
	check(ResourceLoader.exists(SHIRT_PATH), "the veiled shirt map imports")
	var faces := load(FACES_PATH) as PackedScene
	var hair := load(HAIR_PATH) as PackedScene
	if faces == null or hair == null:
		check(false, "the look assets load as scenes")
		return
	var face_root := faces.instantiate() as Node3D
	var hair_root := hair.instantiate() as Node3D
	var face_names := {}
	var hair_names := {}
	for node in face_root.find_children("*", "MeshInstance3D", true, false):
		face_names[str(node.name)] = true
		var mesh := (node as MeshInstance3D).mesh
		check(mesh != null, "%s carries a mesh" % node.name)
		if mesh != null:
			var skinned := false
			for surface in mesh.get_surface_count():
				var material := mesh.surface_get_material(surface)
				skinned = skinned or (material != null and not str(material.resource_name).is_empty())
			check(skinned, "%s carries a named material" % node.name)
	for node in hair_root.find_children("*", "MeshInstance3D", true, false):
		hair_names[str(node.name)] = true
	# Every name the table hands the rig has to exist in the files, or a body
	# would silently spawn bald and faceless.
	for index in (Looks.data().get("faces", []) as Array).size():
		var face_name := "Face%d" % (index + 1)
		check(face_names.has(face_name + "_Skin"), "%s has a skin mesh" % face_name)
		check(face_names.has(face_name + "_Brows"), "%s has brows" % face_name)
		check(face_names.has(face_name + "_Eyes"), "%s has eyes" % face_name)
	var authored := 0
	for style in Looks.data().get("hair", []):
		var style_name := str((style as Dictionary).get("name", ""))
		if bool((style as Dictionary).get("bare", false)):
			continue
		authored += 1
		check(hair_names.has("Hair_" + style_name), "the %s hairstyle is in the asset" % style_name)
	check(authored == (Looks.data().get("hair", []) as Array).size() - 1,
		"exactly one hairstyle is the shaved head")
	for style in Looks.data().get("beards", []):
		var beard_name := str((style as Dictionary).get("name", ""))
		if beard_name == "None":
			continue
		for index in Looks.data().faces.size():
			var face := "Face%d" % (index + 1)
			var fitted := "Beard_%s_%s" % [beard_name, face]
			check(hair_names.has(fitted), "%s is fitted to %s" % [beard_name, face])
			if hair_names.has(fitted):
				check_fit(hair_root.find_child(fitted, true, false), face_root.find_child(face + "_Skin", true, false), true)
	for id in Looks.data().hair.size():
		var p := Looks.profile_for(id + 1)
		if not str(p.hair_name).is_empty() and hair_names.has(str(p.hair_name)):
			check_fit(hair_root.find_child(p.hair_name, true, false), face_root.find_child(p.face_name + "_Skin", true, false), false)
	face_root.free()
	hair_root.free()

## Distances to the actual warped face triangles in shared bind space. A beard
## floating off the mouth or a cap displaced from the skull fails even if its
## name, materials and triangle count are all correct. Longer tips need not be
## at the roots. Stratify across the exported vertex buffer rather than only
## testing its first primitive's first triangle.
func check_fit(part: MeshInstance3D, face: MeshInstance3D, beard: bool) -> void:
	if face == null:
		check(false, "no face for fit check: " + str(part.name))
		return
	var skin := face.mesh.get_faces()
	var box := part.mesh.get_aabb()
	var skull := face.mesh.get_aabb()
	var eyes_y := float(Looks.data().head.eye_centre[1])
	if beard:
		check(box.end.y < eyes_y + 0.012 and box.position.z > skull.get_center().z - 0.050,
			"%s is on the lower front of the head" % part.name)
	else:
		check(box.end.y >= skull.end.y - 0.004 and box.position.z < skull.get_center().z,
			"%s covers the crown and back" % part.name)
	var nearest := INF
	var farthest := 0.0
	for surface in part.mesh.get_surface_count():
		var points: PackedVector3Array = part.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
		for sample in mini(16, points.size()):
			var point := points[int((sample + 0.5) * points.size() / mini(16, points.size()))]
			var hit := SkinSurface._closest_on_triangles(skin, point)
			if not hit.is_empty():
				nearest = minf(nearest, float(hit.distance))
				farthest = maxf(farthest, float(hit.distance))
	check(nearest < (0.015 if beard else 0.045) and farthest < (0.065 if beard else 0.10),
		"%s has roots on its own face and tips near the head (%.1f..%.1f mm)" % [part.name, nearest * 1000, farthest * 1000])


# --- the rig ----------------------------------------------------------------

func check_rig() -> void:
	var rig = Archer.new()
	rig.appearance = Looks.profile_for(2)
	root.add_child(rig)
	await process_frame
	var profile: Dictionary = rig.appearance
	var height := float(profile["height"])
	check(absf(rig.body_scale() - height) < 0.0001, "the rig reports its own height")
	check(rig._model.scale.is_equal_approx(Vector3.ONE * height),
		"the height is baked into the model (%.2f)" % rig._model.scale.y)
	check(absf(rig.head_hit_profile().x - 0.34 * height) < 0.001,
		"the head zone is the height's head zone")
	# The shipped head is replaced by its variant.
	for name in ["Ranger_Head_SuperHero_Male", "Ranger_Head_Eyebrows", "Ranger_Head_Eyes"]:
		var shipped := rig._model.find_child(name, true, false) as MeshInstance3D
		check(shipped != null and not shipped.visible, "the shipped %s is replaced" % name)
	check(rig._looks_face != null, "a face variant is attached")
	var face_name := str(profile["face_name"]) + "_"
	var visible_faces := 0
	var stray_faces := 0
	for node in rig._looks_face.find_children("*", "MeshInstance3D", true, false):
		if not (node as MeshInstance3D).visible:
			continue
		if str(node.name).begins_with(face_name):
			visible_faces += 1
		else:
			stray_faces += 1
	check(visible_faces == 3, "the whole chosen face is drawn (%d meshes)" % visible_faces)
	check(stray_faces == 0, "no other man's face is drawn beside it (%d stray)" % stray_faces)

	# Hair and beard.
	var hair_name := str(profile["hair_name"])
	var beard_name := "%s_%s" % [profile.beard_name, profile.face_name]
	var visible_hair := 0
	var visible_beard := 0
	for node in rig._looks_hair.find_children("*", "MeshInstance3D", true, false):
		if not (node as MeshInstance3D).visible:
			continue
		if str(node.name) == hair_name:
			visible_hair += 1
		elif str(node.name) == beard_name:
			visible_beard += 1
		else:
			check(false, "unselected groom drawn: " + str(node.name))
		check_groom_material(node, profile)
	check(visible_hair == 1, "the chosen hairstyle is drawn once")
	check(visible_beard == 1, "the chosen beard is drawn once")
	check_head_turn(rig)

	# Tints: the naked set is the body a warband starts in.
	var naked: int = ArmorData.SET_IDS.find("naked")
	rig.set_armor(naked)
	await process_frame
	var skin_ok := false
	var shirt_ok := false
	var shorts_ok := false
	for node in rig._model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		for surface in mesh.mesh.get_surface_count():
			var override := mesh.get_surface_override_material(surface)
			if override == null:
				continue
			var key := str(override.resource_name)
			var material := override as BaseMaterial3D
			if material == null:
				continue
			if key == "Naked_Skin":
				skin_ok = material.albedo_texture == load(SKIN_PATH) \
					and material.albedo_color.is_equal_approx(Color(profile["skin"]))
			if key == "Naked_Shirt":
				shirt_ok = material.albedo_texture == load(SHIRT_PATH) \
					and _reads_as_dye(material.albedo_color, Color(profile["shirt"]))
			if key == "Naked_Shorts":
				shorts_ok = material.albedo_texture == load(SHORTS_PATH) \
					and _reads_as_dye(material.albedo_color, Color(profile["shorts"]))
	check(skin_ok, "the field skin keeps the body's own source colour")
	check(shirt_ok, "the painted shirt keeps its dye and unbleached fibre")
	check(shorts_ok, "the bound breeches retain their own painted fabric and dye")
	check(rig._looks_hair.visible, "hair is drawn while the head is bare")
	rig.set_armor_piece("head", 0)
	await process_frame
	check(not rig._looks_hair.visible, "hair goes under a helmet")
	rig.set_armor_piece("head", naked)
	await process_frame
	check(rig._looks_hair.visible, "hair comes back when the helmet does")
	rig.queue_free()
	await process_frame


## A lighter dye on flax, not a second gamma conversion or a generic beige
## shirt on every body. Check the colour family without pinning an art knob.
func _reads_as_dye(colour: Color, dye: Color) -> bool:
	var start := Vector3(dye.r, dye.g, dye.b)
	var flax := Color("eddbbb")
	var direction := Vector3(flax.r, flax.g, flax.b) - start
	var actual := Vector3(colour.r, colour.g, colour.b) - start
	var lift := actual.dot(direction) / maxf(direction.length_squared(), 0.0001)
	return lift > 0.0 and lift < 0.65 and (actual - lift * direction).length() < 0.02


func check_groom_material(part: MeshInstance3D, profile: Dictionary) -> void:
	for surface in part.mesh.get_surface_count():
		var source := part.mesh.surface_get_material(surface) as BaseMaterial3D
		var active := part.get_active_material(surface) as BaseMaterial3D
		check(source != null and active != null and source != active, "%s has a private dyed surface" % part.name)
		if source == null or active == null:
			continue
		check(active.albedo_color.is_equal_approx(Color(profile.hair_tone)) and active.albedo_texture != null and active.albedo_texture == source.albedo_texture,
			"%s retains the cut's pigment under the body's own dye" % part.name)
		check(active.normal_enabled and active.normal_texture != null and active.normal_texture == source.normal_texture and active.roughness_texture == source.roughness_texture,
			"%s retains the groom's relief and finish" % part.name)
		check(active.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED and not active.disable_receive_shadows and active.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR,
			"%s is a lit cutout, not glowing or alpha-sorted" % part.name)


## Skin one exported landmark per visible component on the rig it is actually
## bound to. A second, idle copy of the skeleton cannot pass the turn. Select a
## peripheral vertex weighted to the head so there is a measurable lever arm.
func head_marker(part: MeshInstance3D) -> Vector3:
	var skel := part.get_node_or_null(part.skeleton) as Skeleton3D
	if skel == null or part.skin == null:
		return Vector3.INF
	var arrays := part.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var stride := joints.size() / points.size()
	var best := -1.0
	var chosen := -1
	for i in points.size():
		for j in stride:
			var k := i * stride + j
			if weights[k] > 0.99 and part.skin.get_bind_name(joints[k]) == &"Head":
				var arm := Vector2(points[i].x, points[i].z).length_squared()
				if arm > best:
					best = arm
					chosen = i
	if chosen < 0:
		return Vector3.INF
	var point := Vector3.ZERO
	for j in stride:
		var k := chosen * stride + j
		if weights[k] <= 0:
			continue
		var bind := joints[k]
		var bone := skel.find_bone(part.skin.get_bind_name(bind))
		if bone < 0:
			return Vector3.INF
		point += (skel.get_bone_global_pose(bone) * part.skin.get_bind_pose(bind) * points[chosen]) * weights[k]
	return skel.to_global(point)


func check_head_turn(rig) -> void:
	var parts := []
	for group in [rig._looks_face, rig._looks_hair]:
		if group != null:
			parts.append_array(group.find_children("*", "MeshInstance3D", true, false))
	var skel: Skeleton3D = rig.skeleton
	var head := skel.find_bone("Head")
	var before := skel.global_transform * skel.get_bone_global_pose(head)
	var markers := []
	for part in parts:
		markers.append(head_marker(part))
	var pose := skel.get_bone_pose_rotation(head)
	skel.set_bone_pose_rotation(head, pose * Quaternion(Vector3.UP, 0.52))
	var delta := skel.global_transform * skel.get_bone_global_pose(head) * before.affine_inverse()
	for i in parts.size():
		var at := head_marker(parts[i])
		var old: Vector3 = markers[i]
		check(old.is_finite() and at.is_finite() and old.distance_to(at) > 0.004 and at.distance_to(delta * old) < 0.0015,
			"%s follows the living head through a turn" % parts[i].name)
	skel.set_bone_pose_rotation(head, pose)


# --- a body with no look is untouched ---------------------------------------

func check_untouched_rig() -> void:
	var rig = Archer.new()
	root.add_child(rig)
	await process_frame
	check(rig.body_scale() == 1.0, "a body with no look is the authored height")
	check(rig._model.scale.is_equal_approx(Vector3.ONE), "a body with no look is not scaled")
	check(rig._looks_face == null and rig._looks_hair == null,
		"a body with no look instantiates no look assets")
	var shipped := rig._model.find_child("Ranger_Head_SuperHero_Male", true, false) as MeshInstance3D
	check(shipped != null and shipped.visible, "a body with no look keeps the shipped head")
	check(absf(rig.head_hit_profile().x - 0.34) < 0.001, "a body with no look keeps the authored head zone")
	rig.queue_free()
	await process_frame


# --- the arena body carries the look into the world ------------------------

func check_actor() -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	var actor = ActorScript.new()
	actor.slot = 0
	actor.appearance = Looks.profile_for(4)
	holder.add_child(actor)
	await process_frame
	var height := float(actor.appearance["height"])
	check(absf(actor.body_scale() - height) < 0.0001, "the body reports the look's height")
	check(is_instance_valid(actor.rig) and absf(actor.rig.body_scale() - height) < 0.0001,
		"the body's rig wears the look")
	var aim: Vector3 = actor.get_aim_position() - actor.global_position
	check(absf(aim.y - 1.2 * height) < 0.001, "aim points at the body's own chest")
	check(actor._label != null and actor._label.global_position.y > actor.rig.head_hitbox_center().y \
		and actor._label.global_position.y - actor.global_position.y < 2.4 * height,
		"the ally's name clears the head without hanging far above the body")
	holder.queue_free()
	await process_frame


## Exercise two connected players, a non-authoritative snapshot receiver and the
## character preview. Disconnecting a guest must not change the host's look.
func check_cast() -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	var band := Band.new()
	holder.add_child(band)
	var hero_id := band.ensure_host_player()
	var guest_id := band.enlist_player("Fitted guest", [hero_id])
	var controller := Controller.new()
	holder.add_child(controller)
	controller.setup(band, null, holder)
	var hero = controller.spawn_player(1, hero_id, Vector3.ZERO, true)
	var visitor = controller.spawn_player(347, guest_id, Vector3.RIGHT * 3, true)
	check(controller.active_body() == hero and controller.body_for_peer(347) == visitor,
		"each connected player owns the field rig wearing their appearance")
	if hero == null or visitor == null:
		check(false, "both field rigs exist")
		holder.free()
		return
	var guest := ActorScript.new()
	guest.appearance = Looks.profile_for(hero_id)
	guest.authoritative = false
	holder.add_child(guest)
	var preview := Preview.new()
	holder.add_child(preview)
	preview.set_bust(true)
	preview.set_appearance(hero.appearance)
	for head in [ArmorData.NONE, ArmorData.SET_IDS.find("plate"), ArmorData.NONE]:
		hero.rig.set_armor_piece("head", head)
		guest.apply_snapshot(bytes_to_var(var_to_bytes(hero.snapshot())))
		apply_portrait_kit(preview, band, hero_id, hero.rig.armor_pieces)
		for rig in [hero.rig, guest.rig, preview.rig]:
			check_drawn(rig, hero.appearance, head != ArmorData.NONE)
		check_drawn(visitor.rig, Looks.profile_for(guest_id), false)
	preview.set_appearance(visitor.appearance)
	apply_portrait_kit(preview, band, guest_id, visitor.rig.armor_pieces)
	check_drawn(preview.rig, Looks.profile_for(guest_id), false)
	preview.apply_kit(State.build_loadout("dagger_throwing", "sword_makeshift", visitor.rig.armor_pieces))
	var portrait = preview.rig
	check(portrait.weapon == "dual" and is_instance_valid(portrait.active_off_weapon)
		and portrait.active_off_weapon.is_visible_in_tree() and portrait.active_off_weapon.skin == "makeshift"
		and portrait.active_dagger.is_visible_in_tree() and portrait.active_dagger.dagger_kind == 2,
		"The sparse portrait builds the cleaver and throwing knife on their own hands")
	controller.remove_player(347)
	check(controller.active_body() == hero and controller.body_for_peer(347) == null,
		"the host keeps the same body after the guest disconnects")
	check_drawn(hero.rig, Looks.profile_for(hero_id), false)
	holder.queue_free()
	await process_frame


## The seat snapshot packs its slots into a wire integer; the HUD and gear
## page use the paperdoll loadout builder with the actual per-slot dictionary.
func apply_portrait_kit(preview, band, id: int, armor: Dictionary) -> void:
	var gear: Dictionary = band.roster.equipped_of(id)
	var off := str(gear.get("off", ""))
	preview.apply_kit(State.build_loadout(str(gear.get("main", "")), off, armor))


func check_drawn(rig, profile: Dictionary, helmet: bool) -> void:
	var expected: Array = []
	for suffix in ["_Skin", "_Brows", "_Eyes"]:
		expected.append(str(profile.face_name) + suffix)
	if not helmet:
		if not str(profile.hair_name).is_empty():
			expected.append(str(profile.hair_name))
		if str(profile.beard_name) not in ["", "Beard_None"]:
			expected.append(str(profile.beard_name) + "_" + str(profile.face_name))
	var actual: Array = []
	for subtree in [rig._looks_face, rig._looks_hair]:
		if subtree == null:
			continue
		for node in subtree.find_children("*", "MeshInstance3D", true, false):
			if node.is_visible_in_tree():
				actual.append(str(node.name))
	expected.sort()
	actual.sort()
	check(actual == expected, "face %s headwear=%s draws %s (wanted %s)" % [profile.face_name, helmet, actual, expected])
	var helm := false
	for set_index: int in rig._armor_meshes.head:
		for mesh in rig._armor_meshes.head[set_index]:
			if set_index != ArmorData.SET_IDS.find("naked") and mesh.is_visible_in_tree():
				helm = true
	check(helm == helmet, "a real head piece, not just a visibility flag, covers the groom")
