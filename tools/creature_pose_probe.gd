extends RefCounted
## Read-only probes of the *displayed* body. A VAT mesh has no runtime bones;
## address its actual vertex texels through imported UV2, just like the shader.
const Blood = preload("res://scripts/roguelite/blood_spawn.gd")
const VAT_JSON := "res://assets/characters/blood_spawn/blood_spawn.json"
const CLIPS := ["idle", "chase", "bite", "fuse", "hit", "death", "stroke"]
static var vat_book: Dictionary = {}
static var vat_cache: Dictionary = {}
var body
var rig
var visual
var landmarks: Array = []
var players: Array = []
var shape: CollisionShape3D

func _init(actor) -> void:
	body = actor
	visual = body.get("_visual")
	rig = body.get("rig")
	if rig == null and visual != null:
		rig = visual.get("rig") if visual.get("rig") != null else visual.get("_rig")
	for item in body.get_children():
		if item is CollisionShape3D and not item.disabled:
			shape = item
			break
	if body is Blood:
		if not vat_cache.has(body.form): _index_form()
		return
	players = body.find_children("*", "AnimationPlayer", true, false)
	for skel: Skeleton3D in body.find_children("*", "Skeleton3D", true, false):
		for index in skel.get_bone_count():
			var label := String(skel.get_bone_name(index)).to_lower()
			for part in ["jaw", "fang", "claw", "nail", "head", "hand", "foot", "paw", "toe", "hoof", "wrist", "wing", "page", "leg", "lid", "pupil"]:
				if part in label:
					landmarks.append([skel, index, "%s:%s" % [body.get_path_to(skel), skel.get_bone_name(index)]])
					break

static func xyz(p: Vector3) -> Array:
	return [snappedf(p.x, 0.0001), snappedf(p.y, 0.0001), snappedf(p.z, 0.0001)]

func _index_form() -> void:
	if vat_book.is_empty(): vat_book = JSON.parse_string(FileAccess.get_file_as_string(VAT_JSON))
	var def: Dictionary = vat_book.forms[body.form]
	var batch = body._handle._form
	var mat: ShaderMaterial = batch.material_override
	var binds: Transform3D = mat.get_shader_parameter("mesh_to_body")
	var texture: Texture2D = mat.get_shader_parameter("poses")
	# Dummy rendering has no GPU readback. Its source is the same linear
	# lossless frame atlas (the upload path is checked on a rendered run).
	var atlas: Image
	if DisplayServer.get_name() == "headless":
		atlas = Image.new()
		if atlas.load_png_from_buffer(FileAccess.get_file_as_bytes(texture.resource_path)) != OK:
			push_error("Cannot decode measurement atlas " + texture.resource_path); return
	else:
		atlas = texture.get_image()
	if atlas.is_compressed(): atlas.decompress()
	var rows := int(def.rows_per_pose)
	var arrays: Array = batch.multimesh.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var ids := {"jaw_lower":int(def.clips.bite.incisors[0]), "jaw_upper":int(def.clips.bite.incisors[1]), "nail":int(def.clips.stroke.contact_vertex)}
	var marked := {}
	var lowest := INF
	for i in vertices.size():
		var pixel := Vector2i(uvs[i] * Vector2(atlas.get_width(), rows))
		var index := pixel.y * atlas.get_width() + pixel.x
		var bind := binds * vertices[i]
		if bind.y < lowest:
			lowest = bind.y
			marked["sole"] = [bind, pixel]
		for key in ids:
			if ids[key] == index: marked[key] = [bind, pixel]
	vat_cache[body.form] = {"atlas":atlas, "rows":rows, "marked":marked, "clips":def.clips}

func _offset(cache: Dictionary, pixel: Vector2i, frame: int) -> Vector3:
	var c: Color = cache.atlas.get_pixel(pixel.x, pixel.y + frame * cache.rows)
	return (Vector3(c.r, c.g, c.b) * 255.0 - Vector3.ONE * 128.0) / 127.0

func _vat(points: Dictionary, played: Dictionary) -> void:
	var slot = body._handle._skin
	if slot.index < 0: return # BURST retires the skin; never report a stale pose.
	var data: Color = slot.data
	var clip: String = CLIPS[roundi(data.r)]
	var cache: Dictionary = vat_cache[body.form]
	var info: Dictionary = cache.clips[clip]
	var count := int(info.count)
	var phase := clampf(data.g, 0, 1)
	var t := phase * (count if info.loop else count - 1)
	if clip == "bite": t = phase * 7.0 / 0.6 if phase < 0.6 else 7.0 + (phase - 0.6) * 10.0
	var a := mini(floori(t), count - 1)
	var b := (a + 1) % count if info.loop else mini(a + 1, count - 1)
	played["vat"] = {"clip": clip, "phase":phase, "frame":int(info.start) + a}
	for key in cache.marked:
		var bind: Vector3 = cache.marked[key][0]
		var pix: Vector2i = cache.marked[key][1]
		var delta := _offset(cache, pix, int(info.start)+a).lerp(_offset(cache, pix, int(info.start)+b), fposmod(t, 1.0))
		if data.b > 0.0 and data.b < 1.0 and phase < 0.18:
			var gait := fposmod((data.b - (0.625 if data.b >= 0.5 else 0.125)) * 4.0, 1.0) * 16
			var old := _offset(cache, pix, 8 + floori(gait)).lerp(_offset(cache, pix, 8 + (floori(gait)+1)%16), fposmod(gait,1.0))
			delta = old.lerp(delta, smoothstep(0.0, 0.18, phase))
		points[key] = slot.at * ((bind + delta) * Vector3(1.0 + 0.14*data.a, 1.0 - 0.34*data.a, 1.0 + 0.14*data.a))

func gait() -> float:
	if body is Blood: return float(body._stride)
	if rig != null and rig.get("_locomotion_phase") != null: return float(rig._locomotion_phase)
	for player: AnimationPlayer in players:
		if player.is_playing() and player.current_animation_length > 0.0:
			var clip := String(player.current_animation).to_lower()
			if "walk" in clip or "run" in clip or "trot" in clip:
				return player.current_animation_position / player.current_animation_length
	return -1.0

## Imported gait metadata is per metre of the *unscaled* rig. Count the
## cycles the visible mixer actually traversed, after the physics body moved.
func native_stride() -> float:
	if body.motion_mode == CharacterBody3D.MOTION_MODE_FLOATING: return 0.0 # wingbeats are time-driven, not planted strides
	if visual == null or visual.get("_instance") == null or visual.get("_player") == null: return 0.0
	var player: AnimationPlayer = visual._player
	var data: Dictionary = visual._data
	for key: String in ["walk","run"]:
		if player.is_playing() and player.current_animation == data.get(key,""):
			return float(visual._rank_size) * float(data.get(key+"_stride",float(data[key+"_speed"])*player.current_animation_length))
	return 0.0

func sample() -> Dictionary:
	var points := {}
	var played := {}
	var bone_frames := {}
	if body is Blood:
		_vat(points, played)
	else:
		for landmark in landmarks:
			var skel: Skeleton3D = landmark[0]
			if not skel.is_visible_in_tree(): continue
			var pose := skel.get_bone_global_pose(landmark[1])
			points[landmark[2]] = skel.to_global(pose.origin)
			var q := pose.basis.orthonormalized().get_rotation_quaternion()
			var s := pose.basis.get_scale()
			bone_frames[landmark[2]] = [q.x, q.y, q.z, q.w, s.x, s.y, s.z]
		for player: AnimationPlayer in players:
			if player.is_playing():
				played[str(body.get_path_to(player))] = {"clip":player.current_animation,"seconds":player.current_animation_position}
		if rig != null and rig.has_method("get_joint_positions"):
			points.merge(rig.get_joint_positions(),true)
		if rig != null and rig.has_method("get_blade_tip") and rig.is_melee():
			points["blade_base"] = rig.get_blade_base()
			points["blade_tip"] = rig.get_blade_tip()
		if rig != null and rig.get("weapon") == "bow": points["arrow_rest"] = rig.get_arrow_origin()
	var world := {}; var local := {}
	for key in points:
		world[key] = xyz(points[key]); local[key] = xyz(body.to_local(points[key]))
	var result := {"state":str(body.state), "feet":xyz(body.global_position), "points_m":world, "body_space_m":local,
		"playing":played, "bone_frames":bone_frames, "gait":gait(), "on_floor":body.is_on_floor(), "script":body.get_script().resource_path}
	if body.has_method("contact_normal"): result["surface_normal"] = xyz(body.contact_normal())
	if visual != null and visual.has_method("get_clip_name"): result["sampler"] = visual.get_clip_name()
	if rig != null and rig.is_melee():
		result["sampled_swing"] = rig.melee_variant("right")
		# A planted diagonal keeps the feet of its guard/idle and solves the
		# sweep above them. Like a staff or spear, its evidence is the held
		# piece's travel and rotation, not the timer's overhead clip name.
		var planted: bool = rig.is_diagonal_swing("right") and rig._swing_stance_valid
		if planted or (rig.weapon == "sword" and (rig.staff_active or rig.sword_index == 6)):
			result["shaft_stroke"] = true
		else:
			result["expected_hand_clip"] = str(rig._melee_clip().name)
	if visual != null and visual.get("_instance") != null and visual.has_method("_attack_entry"):
		result["expected_native_clip"] = str(visual._attack_entry().clip)
	if rig != null: result["hand"] = rig.get("weapon"); result["hand_phase"] = rig.get("phase")
	if shape != null and shape.shape != null and shape.shape.get("radius") != null:
		result["shell_radius"] = shape.shape.radius; result["shell_height"] = shape.shape.height
	return result
