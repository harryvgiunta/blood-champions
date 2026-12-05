extends SubViewportContainer
## An isolated stage for a mercenary's bust or standing figure. Neither the
## viewport nor a rig is needed until a consumer actually has somebody to show.

const Archer = preload("res://scripts/archer.gd")

const RIM_COLOR := Color("e9bf76")
## Where the portrait camera aims when the rig cannot answer: a standing ranger's
## head is about this high.
const HEAD_FALLBACK := Vector3(0.0, 1.62, 0.0)
## How far off the head the bust camera stands, in head half-heights (the head is
## two of those tall), and how far above its centre it sits: a portrait looks
## slightly down on the face.
const BUST_STANDOFF := 8.8
const BUST_LIFT := 0.5
## How far the look target sits below the skull's centre, in head half-heights:
## the shoulders belong in the frame under it.
const BUST_DROP := 0.55
## How far round the head the camera stands, in degrees. The rig's own presentation
## pose turns the face a little; the camera turns with it so the portrait is a
## three-quarter view and not a profile.
const BUST_YAW := 16.0

## Where the standing shot's camera sits, and how much of the box the body fills.
## The portrait is a tall, narrow box: with `KEEP_WIDTH` the vertical field of view
## widens with the box's aspect and the ranger shrinks to a distant figure. The
## standing camera therefore keeps the *height* and stands back by the figure's
## own measure, so a 210 x 430 portrait frames the same man a wide stage would.
const FULL_BODY_HEIGHT := 2.0
const FULL_BODY_FILL := 0.88
const FULL_BODY_FOV := 26.0

var rig
var viewport: SubViewport
var camera: Camera3D
var platform: MeshInstance3D
var _built := false
## Head-and-shoulders instead of the whole figure (the HUD's portrait), and the
## frames a one-shot render still owes after `flash()`.
var _bust := false
var _flash := 0
var _active := false
var _requested := false
var _loadout := {"weapon": "bow", "bow": 1} # Undressed, standalone lookbook pose.
var _appearance: Dictionary = {}

func _ready() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)
	if _requested:
		present(_appearance, _loadout)


## Render the frames a one-shot still owes and stop again. A portrait of a man who
## is standing still only changes when he is re-dressed, so it must not keep a
## whole 3D pass running: `flash()` draws it and the viewport goes back to sleep.
func _process(_delta: float) -> void:
	if _flash <= 0:
		return
	_flash -= 1
	if _flash == 0:
		set_process(false)
		if not _active:
			viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _build() -> void:
	if _built:
		return
	_built = true
	viewport = SubViewport.new()
	viewport.name = "CharacterViewport"
	viewport.transparent_bg = true
	viewport.own_world_3d = true
	viewport.handle_input_locally = false
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.msaa_3d = Viewport.MSAA_4X
	add_child(viewport)
	camera = Camera3D.new()
	camera.fov = 28.0
	camera.near = 0.04
	camera.far = 30.0
	camera.look_at_from_position(Vector3(0.52,1.14,-4.02),Vector3(0.0,1.03,0.0),Vector3.UP)
	viewport.add_child(camera)
	camera.current = true
	_add_lights()
	if not _bust:
		_add_stage()


func _add_lights() -> void:
	var key := DirectionalLight3D.new()
	key.name = "PreviewKey"
	key.rotation_degrees = Vector3(-34.0,-28.0,0.0)
	key.light_energy = 2.0
	key.light_color = Color("ffe9c8")
	key.shadow_enabled = true
	viewport.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.name = "PreviewFill"
	fill.rotation_degrees = Vector3(-12.0,142.0,0.0)
	fill.light_energy = 0.8
	fill.light_color = Color("9dc6cc")
	viewport.add_child(fill)
	var rim := OmniLight3D.new()
	rim.name = "PreviewRim"
	rim.position = Vector3(-1.4,1.9,0.9)
	rim.light_energy = 1.4
	rim.light_color = RIM_COLOR
	rim.omni_range = 4.0
	viewport.add_child(rim)
	var environment := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0,0,0,0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("6d8e93")
	env.ambient_light_energy = 1.25
	environment.environment = env
	viewport.add_child(environment)


func _add_stage() -> void:
	platform = MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 0.62
	disc.bottom_radius = 0.68
	disc.height = 0.07
	disc.radial_segments = 48
	platform.mesh = disc
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("263a3d")
	material.roughness = 0.92
	material.metallic = 0.05
	platform.material_override = material
	platform.position = Vector3(0.0,-0.04,0.0)
	viewport.add_child(platform)


## Commit both inputs together: a handoff never dresses the next body in the
## previous one's kit. Standalone callers can still change either input alone.
func present(profile: Dictionary, loadout: Dictionary) -> void:
	var replace := rig == null or profile != _appearance
	if not replace and loadout == _loadout:
		return
	_requested = true
	if profile != _appearance:
		_appearance = profile.duplicate(true)
	if loadout != _loadout:
		_loadout = loadout.duplicate(true)
	if not is_inside_tree():
		return
	_build()
	if replace:
		if rig != null:
			rig.free()
		rig = PreviewRig.new()
		rig.sparse_props = true
		rig.appearance = _appearance
		rig.set_armor_pieces(_loadout.get("armor", {}))
		viewport.add_child(rig)
		rig.set_process(false)
		rig.set_physics_process(_active)
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if _active \
			else SubViewport.UPDATE_DISABLED
	rig.dress(_loadout)
	_frame_camera()


func apply_kit(loadout: Dictionary) -> void:
	present(_appearance, loadout)


func set_appearance(profile: Dictionary) -> void:
	present(profile, _loadout)


func set_active(active: bool) -> void:
	_active = active
	if not _built:
		return
	_flash = 0
	set_process(false)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active \
		else SubViewport.UPDATE_DISABLED
	rig.set_physics_process(active)


## Head and shoulders instead of the whole figure: the HUD's portrait is a bust,
## the gear page's stage is a man. The camera hangs off the head bone, so a taller
## mercenary is framed by his own skull rather than by a constant.
func set_bust(on: bool) -> void:
	if _bust == on:
		return
	_bust = on
	if _built and not on and platform == null:
		_add_stage()
	_frame_camera()


func flash(frames: int = 3) -> void:
	if not _built:
		return
	_flash = maxi(frames, 1)
	set_process(true)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS


func _frame_camera() -> void:
	if not _built:
		return
	if platform != null:
		# A bust hangs in the frame the HUD draws behind it; the stage disc
		# belongs to the standing figure on the gear page.
		platform.visible = not _bust
	if not _bust:
		camera.keep_aspect = Camera3D.KEEP_HEIGHT
		camera.fov = FULL_BODY_FOV
		var half := deg_to_rad(FULL_BODY_FOV) * 0.5
		var distance: float = (FULL_BODY_HEIGHT * 0.5) / (FULL_BODY_FILL * tan(half))
		camera.look_at_from_position(Vector3(0.16, 1.02, -distance),
			Vector3(0.0, 0.97, 0.0), Vector3.UP)
		return
	var head := _head_centre()
	var half_height: float = maxf(_head_half_height(), 0.08)
	# The camera stands off the head by the head's own size and turns with the
	# pose, so a taller or broader mercenary is framed by his own skull.
	var distance: float = half_height * BUST_STANDOFF
	var yaw := deg_to_rad(BUST_YAW)
	var stand := Vector3(sin(yaw), 0.0, -cos(yaw)) * distance
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.fov = 34.0
	camera.look_at_from_position(head + Vector3(0.0, half_height * BUST_LIFT, 0.0) + stand,
		head + Vector3(0.0, -half_height * BUST_DROP, 0.0), Vector3.UP)


## Where the head is: the rig's own head point, the one an arrow is stopped by.
## A bone's origin sits at the neck, so it is the rig that knows where the skull
## ended up once its height and its pose are applied.
func _head_centre() -> Vector3:
	if rig != null and is_instance_valid(rig) and rig.has_method("head_hitbox_center"):
		return rig.head_hitbox_center()
	return HEAD_FALLBACK


func _head_half_height() -> float:
	if rig != null and is_instance_valid(rig) and rig.has_method("head_hit_profile"):
		return float((rig.head_hit_profile() as Vector2).y)
	return 0.14


## Keep Archer's legality, sockets, groom, armour flair and idle pose solver.
## Its session loadout normally prepares backup weapons and solves after each
## setter. A stage only ever displays the final pair, never those handoffs.
class PreviewRig extends Archer:
	var _dressing := true # The first pose is the dressed one, not a throwaway neutral.
	var _mounted_sets := {}

	# These two external sets, like the fitted heads, are in ranger armature
	# space. Use Archer's shared named mesh/skin library; don't add another
	# imported skeleton to each stage just to repoint its skins to ours.
	func _attach_external_armor() -> void:
		_mount_set("naked") # Skin and cloth must exist before the look is tinted.

	func _mount_set(set_name: String) -> void:
		if _mounted_sets.has(set_name):
			return
		_mounted_sets[set_name] = true
		var spec: Dictionary = EXTERNAL_ARMOR[set_name]
		var sheet := load(str(spec.scene)) as PackedScene
		if sheet == null:
			push_error("Missing preview armour: " + str(spec.scene))
			return
		var pieces: Dictionary = spec.pieces
		var set_index := ArmorData.SET_IDS.find(set_name)
		var fitted := _looks_instance(sheet, pieces.values())
		for slot: String in pieces:
			var part := fitted.get_node_or_null(str(pieces[slot])) as MeshInstance3D
			if part != null:
				# Heads are non-casting overlays; these are the body itself.
				part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
				_armor_meshes[slot][set_index].append(part)

	func _apply_armor_visibility() -> void:
		for index: int in armor_pieces.values():
			if index >= 0 and EXTERNAL_ARMOR.has(ArmorData.SET_IDS[index]):
				_mount_set(ArmorData.SET_IDS[index])
		super._apply_armor_visibility()

	func set_armor_pieces(pieces: Dictionary) -> void:
		if pieces != armor_pieces:
			super.set_armor_pieces(pieces)

	func dress(kit: Dictionary) -> void:
		# Let the same loadout transaction as the world resolve legality and
		# choose both hands. Its calls to prepare session backup weapons must
		# not forge those weapons here (the three factories below).
		_dressing = true
		apply_loadout(kit)
		_dressing = false
		if weapon == "bow":
			_ensure_bow(bow_index)
			active_bow = _bows[bow_index]
		elif _staff_shown():
			_staffs.resize(STAFF_DATA.size())
			if _staffs[staff_index] == null:
				var staff := Staff.new()
				staff.staff_kind = staff_index
				staff.blade_length = float(STAFF_DATA[staff_index].length)
				add_child(staff)
				_staffs[staff_index] = staff
			active_staff = _staffs[staff_index]
		elif weapon in ["sword", "dual"]:
			_ensure_sword(sword_index)
			active_sword = _swords[sword_index]
			_set_blade_skin(active_sword, sword_skin if sword_index == 0 else "")
		if weapon == "dagger" or (weapon == "dual" and off_weapon_kind == "dagger"):
			if active_dagger == null:
				active_dagger = _make_dagger(off_weapon_index if weapon == "dual" else dagger_index)
			_sync_dagger_model()
		if weapon == "dual":
			if off_weapon_kind == "sword":
				_off_swords.resize(2)
				if _off_swords[off_weapon_index] == null:
					_off_swords[off_weapon_index] = _make_sword(off_weapon_index)
				_set_blade_skin(_off_swords[off_weapon_index],
					"makeshift" if kit.get("off") == "sword_makeshift" else "")
			active_off_weapon = _off_weapon_mesh()
		if focus_active and _focus_supported():
			if not _focus_items.has(focus_kind):
				var focus := FocusItem.new()
				focus.focus_kind = focus_kind
				add_child(focus)
				_focus_items[focus_kind] = focus
			active_focus = _focus_items[focus_kind]
		_update_pose(0.0)

	func _make_bow(index: int) -> Bow:
		return null if _dressing else super._make_bow(index)

	func _make_sword(index: int) -> Node3D:
		return null if _dressing else super._make_sword(index)

	func _make_dagger(index: int) -> Dagger:
		return null if _dressing else super._make_dagger(index)

	func _update_pose(delta: float) -> void:
		if not _dressing:
			super._update_pose(delta)

	func _sync_weapon_visibility() -> void:
		if not _dressing:
			super._sync_weapon_visibility()
