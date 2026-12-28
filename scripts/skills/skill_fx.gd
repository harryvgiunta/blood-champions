extends RefCounted
## Receipt-only playback for all F and G skill VFX. All positions are in world metres.
## Each silhouette draws in at most two MultiMesh passes:
##   1. solid (skill_ink.gdshader): closed beveled 3D steel/rock/bone/radiant geometry
##   2. energy (skill_energy.gdshader): volumetric fire, wakes, fissures & rune discs
## Hero spells also trigger capped companion 3D domes, smoke plumes, debris & lights.
const Rules = preload("res://scripts/skills/skill_rules.gd")
const Forms = preload("res://scripts/skills/skill_tableaux.gd")
const SolidShader = preload("res://scripts/skills/skill_ink.gdshader")
const EnergyShader = preload("res://scripts/skills/skill_energy.gdshader")
const Accents = preload("res://scripts/skills/skill_accents.gd")
const Pyromancer = preload("res://scripts/skills/pyromancer.gd")
const NOISE_TEX = preload("res://assets/vfx/seamless_noise.png")
const RUNE_TEX = preload("res://assets/vfx/rune_ring.png")

const KINDS := ["bolt", "tell", "impact", "ring", "slash", "line", "beam", "storm", "wall", "summon", "mortar", "chain"]
# A top-level Knife Storm with Triple Skill has five fans of thirty knives.
const RESERVE := 32 # Keep room for fields and warnings during triple volleys.
const VOLLEY_LIMIT := 150
const LIMIT := VOLLEY_LIMIT + RESERVE

static var _mesh_pairs := {}
static var _solid_paints := {}
static var _energy_paints := {}


class Mark:
	var pose: Transform3D
	var travel: Vector3
	var size: float
	var span: float
	var age := 0.0
	var life: float
	var lift := 0.0


class Batch extends MultiMeshInstance3D:
	static var _live := 0
	var marks: Array[Mark] = []
	var count_budget := true

	func append(mark: Mark) -> void:
		var local_mark := Mark.new()
		local_mark.pose = mark.pose
		local_mark.pose.origin -= global_position
		local_mark.travel = mark.travel
		local_mark.size = mark.size
		local_mark.span = mark.span
		local_mark.age = mark.age
		local_mark.life = mark.life
		local_mark.lift = mark.lift
		var pad := maxf(local_mark.size * 2.4, 2.5)
		var bounds := AABB(local_mark.pose.origin, Vector3.ZERO).expand(local_mark.pose.origin + local_mark.travel)
		# Include shader displacement, falling shafts and parabolic lifts.
		bounds = bounds.grow(pad + local_mark.span + local_mark.lift + 7.0)
		multimesh.custom_aabb = bounds if marks.is_empty() else multimesh.custom_aabb.merge(bounds)
		multimesh.set_instance_color(marks.size(), Color.WHITE)
		_write(marks.size(), local_mark)
		marks.append(local_mark)
		multimesh.visible_instance_count = marks.size()
		if count_budget:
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
		multimesh.set_instance_transform(index, pose)
		multimesh.set_instance_custom_data(index, Color(t, clock, mark.size, mark.span))

	func _process(delta: float) -> void:
		var i := 0
		while i < marks.size():
			var mark := marks[i]
			mark.age += delta
			if mark.age >= mark.life:
				marks[i] = marks.back()
				marks.pop_back()
				if count_budget:
					_live -= 1
				continue
			_write(i, mark)
			i += 1
		if marks.size() != multimesh.visible_instance_count:
			multimesh.visible_instance_count = marks.size()
		if marks.is_empty():
			queue_free()

	func _exit_tree() -> void:
		if count_budget:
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

	var form := Forms.profile(id, kind)
	if not _mesh_pairs.has(form):
		_mesh_pairs[form] = Forms.new().build_pair(form)
	var pair: Dictionary = _mesh_pairs[form]
	var solid_mesh: ArrayMesh = pair["solid"]
	var energy_mesh: ArrayMesh = pair["energy"]

	var mark := Mark.new()
	mark.life = seconds
	mark.size = size
	var axis := Basis.IDENTITY
	var path := to - at
	var accent_at := at
	var accent_to := to
	var emit_accent := true

	match kind:
		"bolt", "beam", "wall", "line", "mortar", "chain":
			mark.span = path.length()
			axis = _aim(path)
			if kind == "bolt" or kind == "mortar":
				mark.travel = path
				if kind == "mortar":
					var fraction := minf(1.0, seconds / Pyromancer.FLIGHT)
					mark.lift = Pyromancer.HEIGHT * fraction * fraction
			elif kind == "wall" or kind == "line":
				axis.y = Vector3.UP
				at.y += 0.045
			elif kind == "chain":
				# Chain receipts re-emit every 0.08 s while held; never stack accents.
				emit_accent = false
		"summon":
			mark.travel = path
			axis = _flat(path)
			emit_accent = false
		"impact":
			axis = _aim(to)
		"slash":
			axis = _flat(to)
		"tell", "storm", "ring":
			at.y += 0.055
			accent_at = at
			if kind == "storm" and id == "fire_tornado":
				mark.travel = path
			elif kind == "storm" and id in ["phoenix", "fly"]:
				axis = _flat(to)
			else:
				axis = _slope(parent, at, size)
	mark.pose = Transform3D(axis, at)

	var budgeted := false
	if solid_mesh != null:
		var s_batch := _get_batch(parent, id, kind, "S", solid_mesh, _solid_paint(id), true)
		if s_batch != null:
			if kind == "summon":
				_handoff_summon(s_batch, at, path, mark)
			s_batch.append(mark)
			budgeted = true
	if energy_mesh != null:
		var e_batch := _get_batch(parent, id, kind, "E", energy_mesh, _energy_paint(id), not budgeted)
		if e_batch != null:
			if kind == "summon":
				_handoff_summon(e_batch, at, path, mark)
			e_batch.append(mark)

	if emit_accent:
		Accents.spawn(parent, id, kind, accent_at, accent_to, size, seconds, mark.lift)


static func _handoff_summon(batch: Batch, at: Vector3, path: Vector3, mark: Mark) -> void:
	for previous in batch.marks:
		var end := batch.global_position + previous.pose.origin + previous.travel
		if previous.age > previous.life * 0.7 and end.distance_squared_to(at) < 0.001:
			if path.is_zero_approx():
				mark.pose.basis = previous.pose.basis
			previous.age = previous.life
			break


static func _get_batch(parent: Node3D, id: String, kind: String, suffix: String,
		mesh: ArrayMesh, paint: ShaderMaterial, count_budget: bool) -> Batch:
	var key := "SkillFX_" + id + "_" + kind + "_" + suffix
	var batch := parent.get_node_or_null(NodePath(key)) as Batch
	if batch == null or batch.is_queued_for_deletion():
		if batch != null:
			batch.name = "Retired_" + str(batch.get_instance_id())
		var draw := MultiMesh.new()
		draw.transform_format = MultiMesh.TRANSFORM_3D
		draw.use_colors = true
		draw.use_custom_data = true
		draw.mesh = mesh
		draw.instance_count = VOLLEY_LIMIT if id == "fan_of_knives" else 96 if kind == "bolt" else 24
		draw.visible_instance_count = 0
		batch = Batch.new()
		batch.multimesh = draw
		batch.material_override = paint
		batch.count_budget = count_budget
		batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		batch.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		batch.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		batch.name = key
		batch.top_level = true
		parent.add_child(batch)
		batch.global_transform = Transform3D(Basis.IDENTITY, Vector3.ZERO)
	if batch.marks.size() >= batch.multimesh.instance_count:
		return null
	return batch


static func _solid_paint(id: String) -> ShaderMaterial:
	if not _solid_paints.has(id):
		var paint := ShaderMaterial.new()
		paint.shader = SolidShader
		paint.set_shader_parameter(&"tint", Rules.color(id))
		paint.set_shader_parameter(&"shadow_ink", Forms.shadow(id))
		paint.set_shader_parameter(&"noise_tex", NOISE_TEX)
		_solid_paints[id] = paint
	return _solid_paints[id]


static func _energy_paint(id: String) -> ShaderMaterial:
	if not _energy_paints.has(id):
		var paint := ShaderMaterial.new()
		paint.shader = EnergyShader
		paint.set_shader_parameter(&"tint", Rules.color(id))
		paint.set_shader_parameter(&"shadow_ink", Forms.shadow(id))
		paint.set_shader_parameter(&"noise_tex", NOISE_TEX)
		paint.set_shader_parameter(&"rune_tex", RUNE_TEX)
		_energy_paints[id] = paint
	return _energy_paints[id]


static func _aim(direction: Vector3) -> Basis:
	if direction.is_zero_approx(): return Basis.IDENTITY
	var forward := direction.normalized()
	return Basis.looking_at(forward, Vector3.RIGHT if absf(forward.y) > 0.99 else Vector3.UP)


static func _flat(direction: Vector3) -> Basis:
	return _aim(Vector3(direction.x, 0.0, direction.z))


## The same analytic surface used for spawns; shear rather than tilt so the
## footprint keeps its exact XZ radius.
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
