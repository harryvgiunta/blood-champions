extends RefCounted
## Receipt-only playback. All positions are in world metres. A complete volley
## (heads, filigree, contrails and all) is one surface and one MultiMesh draw.
const Rules = preload("res://scripts/skills/skill_rules.gd")
const Forms = preload("res://scripts/skills/skill_tableaux.gd")
const Ink = preload("res://scripts/skills/skill_ink.gdshader")
const Pyromancer = preload("res://scripts/skills/pyromancer.gd")
const KINDS := ["bolt", "tell", "impact", "ring", "slash", "line", "beam", "storm", "wall", "summon", "mortar", "chain"]
# A top-level Knife Storm with Triple Skill has five fans of thirty knives.
const RESERVE := 32 # Keep room for fields and warnings during triple volleys.
const VOLLEY_LIMIT := 150
const LIMIT := VOLLEY_LIMIT + RESERVE
static var _meshes := {}
static var _paints := {}


class Mark:
	var pose: Transform3D
	var travel: Vector3
	var size: float
	var span: float
	var age := 0.0
	var life: float
	var lift := 0.0
	var glow: OmniLight3D


class Batch extends MultiMeshInstance3D:
	static var _live := 0
	var marks: Array[Mark] = []

	func append(mark: Mark) -> void:
		mark.pose.origin -= global_position
		var pad := maxf(mark.size * 2.0, 2.0)
		var bounds := AABB(mark.pose.origin, Vector3.ZERO).expand(mark.pose.origin + mark.travel)
		# Include shader displacement, even the high origin of falling shafts.
		bounds = bounds.grow(pad + mark.span + 6.0)
		multimesh.custom_aabb = bounds if marks.is_empty() else multimesh.custom_aabb.merge(bounds)
		multimesh.set_instance_color(marks.size(), Color.WHITE)
		_write(marks.size(), mark)
		marks.append(mark)
		multimesh.visible_instance_count = marks.size()
		_live += 1

	func _write(index: int, mark: Mark) -> void:
		var t := mark.age / mark.life
		var pose := mark.pose
		pose.origin += mark.travel * t
		var clock := mark.age
		if mark.lift > 0.0:
			pose.origin.y += 4.0 * t * (1.0 - t) * mark.lift
			# Comet strokes need the same parabola to sample earlier positions.
			clock = mark.lift
		if mark.glow != null:
			mark.glow.light_energy = (1.16 + 0.12 * sin(mark.age * 19.0)) * (1.0 - smoothstep(0.85, 1.0, t))
		multimesh.set_instance_transform(index, pose)
		multimesh.set_instance_custom_data(index, Color(t, clock, mark.size, mark.span))

	func light_patch(mark: Mark) -> void:
		# Echoes on one spot share the most recent patch's light. Limit the
		# whole batch to one spread of five small, shadowless pools.
		for other in marks:
			if other.glow != null and other.pose.origin.distance_to(mark.pose.origin) < mark.size * 0.6:
				mark.glow = other.glow
				other.glow = null
				break
		if mark.glow == null:
			if get_child_count() >= 5: return
			mark.glow = OmniLight3D.new()
			mark.glow.light_color = Rules.FIRE
			mark.glow.shadow_enabled = false
			add_child(mark.glow)
		mark.glow.position = mark.pose.origin + Vector3.UP * 0.72
		mark.glow.omni_range = mark.size * 1.34 + 0.72

	func _process(delta: float) -> void:
		var i := 0
		while i < marks.size():
			var mark := marks[i]
			mark.age += delta
			if mark.age >= mark.life:
				if mark.glow != null: mark.glow.queue_free()
				marks[i] = marks.back()
				marks.pop_back()
				_live -= 1
				continue
			_write(i, mark)
			i += 1
		if marks.size() != multimesh.visible_instance_count:
			multimesh.visible_instance_count = marks.size()
		if marks.is_empty():
			queue_free()

	func _exit_tree() -> void:
		_live -= marks.size()
		marks.clear()


static func play(parent: Node3D, id: String, kind: String, at: Vector3, to: Vector3,
		size: float, seconds: float) -> void:
	if DisplayServer.get_name() == "headless" or not is_instance_valid(parent) or not parent.is_inside_tree():
		return
	if Batch._live >= LIMIT or (Batch._live >= LIMIT - RESERVE and kind in ["impact", "beam", "bolt", "mortar"]):
		return
	if not Rules.valid(id) or kind not in KINDS or not at.is_finite() or not to.is_finite() \
			or not is_finite(size) or not is_finite(seconds) or size <= 0.0 or seconds <= 0.0:
		return
	var key := "SkillFX_" + id + "_" + kind
	var batch := parent.get_node_or_null(NodePath(key)) as Batch
	if batch == null or batch.is_queued_for_deletion():
		if batch != null:
			batch.name = "Retired_" + str(batch.get_instance_id())
		batch = _batch(id, kind)
		batch.name = key
		batch.top_level = true
		parent.add_child(batch)
		batch.global_transform = Transform3D(Basis.IDENTITY, at)
	if batch.marks.size() >= batch.multimesh.instance_count:
		return
	var mark := Mark.new()
	mark.life = seconds
	mark.size = size
	var axis := Basis.IDENTITY
	var path := to - at
	match kind:
		"bolt", "beam", "wall", "line", "mortar", "chain":
			mark.span = path.length()
			axis = _aim(path)
			if kind == "bolt" or kind == "mortar":
				mark.travel = path
				if kind == "mortar":
					# A clipped chord has less lift, quadratic in the time flown.
					var fraction := minf(1.0, seconds / Pyromancer.FLIGHT)
					mark.lift = Pyromancer.HEIGHT * fraction * fraction
			elif kind == "wall" or kind == "line":
				axis.y = Vector3.UP
				at.y += 0.055
		"summon":
			mark.travel = path
			axis = _flat(path)
			# Preserve facing at a stop and retire the old pose on hand-off.
			for previous in batch.marks:
				var end := batch.global_position + previous.pose.origin + previous.travel
				if previous.age > previous.life * 0.7 and end.distance_squared_to(at) < 0.001:
					if path.is_zero_approx(): axis = previous.pose.basis
					previous.age = previous.life
					break
		"impact":
			axis = _aim(to)
		"slash":
			axis = _flat(to)
		"tell", "storm", "ring":
			at.y += 0.065
			if kind == "storm" and id == "fire_tornado":
				mark.travel = path
			elif kind == "storm" and id in ["phoenix", "fly"]:
				axis = _flat(to)
			else:
				axis = _slope(parent, at, size)
	mark.pose = Transform3D(axis, at)
	batch.append(mark)
	if kind == "storm" and id == "pyromancer":
		batch.light_patch(mark)


static func _aim(direction: Vector3) -> Basis:
	if direction.is_zero_approx(): return Basis.IDENTITY
	var forward := direction.normalized()
	return Basis.looking_at(forward, Vector3.RIGHT if absf(forward.y) > 0.99 else Vector3.UP)


static func _flat(direction: Vector3) -> Basis:
	return _aim(Vector3(direction.x, 0.0, direction.z))


## The same analytic surface used for spawns; no physics queries or per-frame
## sampling. Shear rather than tilt so the footprint keeps its exact XZ radius.
static func _slope(parent: Node3D, at: Vector3, radius: float) -> Basis:
	var world: Node = parent
	while world != null and not world.has_method(&"_grounded_post"):
		world = world.get_parent()
	if world == null: return Basis.IDENTITY
	var basis := Basis.IDENTITY
	for i: int in [0, 2]:
		var step: Vector3 = basis[i] * radius
		var a: Vector3 = world.call(&"_grounded_post", at + step)
		var b: Vector3 = world.call(&"_grounded_post", at - step)
		if a.is_finite() and b.is_finite():
			basis[i].y = clampf((a.y - b.y) / (2.0 * radius), -0.45, 0.45)
	return basis


static func _batch(id: String, kind: String) -> Batch:
	var form := Forms.profile(id, kind)
	if not _meshes.has(form):
		_meshes[form] = Forms.new().build(form)
	if not _paints.has(id):
		var paint := ShaderMaterial.new()
		paint.shader = Ink
		paint.set_shader_parameter(&"tint", Rules.color(id))
		paint.set_shader_parameter(&"shadow_ink", Forms.shadow(id))
		_paints[id] = paint
	var draw := MultiMesh.new()
	draw.transform_format = MultiMesh.TRANSFORM_3D
	# GLES3 packs both channels into one attribute. Keep the mesh's stroke
	# pigment and opacity independent of age, scale and travel distance.
	draw.use_colors = true
	draw.use_custom_data = true
	draw.mesh = _meshes[form]
	draw.instance_count = VOLLEY_LIMIT if id == "fan_of_knives" else 96 if kind == "bolt" else 24
	draw.visible_instance_count = 0
	var batch := Batch.new()
	batch.multimesh = draw
	batch.material_override = _paints[id]
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	batch.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	batch.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	return batch
