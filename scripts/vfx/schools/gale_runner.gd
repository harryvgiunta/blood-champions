extends RefCounted
## The dust follows displaced ground, not the dash heading or intended speed.
## One cached skin bends over the last few metres; the two foot scuffs stay put.

const Atelier := preload("res://scripts/vfx/atelier.gd")
const INK = preload("res://scripts/vfx/schools/gale_runner.gdshader")
const KNOTS := 12
const STEP := 0.24


static func cue(parent: Node3D, rig: Node3D, definition: Dictionary, cue_name: String,
		_index: int, _forward: Vector3, _aim: Vector3) -> void:
	var id := str(definition.get("id", ""))
	if cue_name != "dash" or id not in ["charge", "dash"]:
		return
	if not is_instance_valid(rig) or not is_instance_valid(parent) or not rig.is_inside_tree():
		return
	var heavy := id == "charge"
	var wake := Wake.new()
	wake.name = "PressureBow" if heavy else "HeelSlipstream"
	wake.top_level = true
	wake.visible = false
	wake.mesh = Atelier.mesh(&"gale_runner/charge" if heavy else &"gale_runner/dash")
	wake.scuff = Atelier.mesh(&"gale_runner/charge_scuff" if heavy else &"gale_runner/dash_scuff")
	wake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wake.custom_aabb = AABB(Vector3(-3.5, -3.0, -3.5), Vector3(7.0, 7.0, 7.0))
	wake.ink = ShaderMaterial.new()
	wake.ink.shader = INK
	wake.ink.set_shader_parameter(&"settle", 0.0)
	wake.material_override = wake.ink
	parent.add_child(wake)
	wake.begin(rig, id, float(definition["travel_seconds"]))


class Wake extends MeshInstance3D:
	var ink: ShaderMaterial
	var scuff: Mesh
	var source: Node3D
	var body: CharacterBody3D
	var runner: Node
	var proxy := false
	var matched := false
	var id: String
	var knots := PackedVector3Array()
	var ups := PackedVector3Array()
	var spine := PackedVector3Array()
	var normals := PackedVector3Array()
	var newest := 0
	var origin: Vector3
	var last: Vector3
	var last_up := Vector3.UP
	var sampled_up := Vector3.ZERO
	var aft := Vector3.BACK
	var remainder := 0.0
	var distance := 0.0
	var still := 0.0
	var elapsed := 0.0
	var deadline := 0.0
	var phase := 0.0
	var retiring := false
	var launch_grounded := true
	var wall := Vector4.ZERO

	func begin(sample: Node3D, skill: String, seconds: float) -> void:
		id = skill
		deadline = seconds
		# A SignPose is the host pose parented to the drawn replica. Its offset
		# can orbit when the receiver turns in place. Use the live feet for
		# travel, not that angular motion and not a tween to the host pose.
		proxy = sample.has_meta(&"sign_source_rig")
		source = sample.get_meta(&"sign_source_rig") as Node3D if proxy else sample
		if sample.has_meta(&"sign_floor_up"):
			sampled_up = sample.get_meta(&"sign_floor_up")
		var node := source as Node
		while node != null:
			if body == null and node is CharacterBody3D:
				body = node as CharacterBody3D
			if runner == null:
				runner = node.get("ability") as Node
			node = node.get_parent()
		if is_instance_valid(runner):
			matched = runner.get("active_id") == id
			if matched and runner.has_signal(&"finished"):
				runner.connect(&"finished", _on_finished, CONNECT_ONE_SHOT)
		origin = source.global_position
		last = origin
		global_transform = Transform3D(Basis.IDENTITY, origin)
		last_up = _support(Vector3.ZERO)
		launch_grounded = _grounded()
		knots.resize(KNOTS)
		knots.fill(origin)
		ups.resize(KNOTS)
		ups.fill(last_up)
		spine.resize(KNOTS)
		normals.resize(KNOTS)
		process_physics_priority = 100 # after the committed slide or proxy pose

	func _grounded() -> bool:
		# Locomotion already replicated this bit; no additional floor probe.
		if not is_instance_valid(source):
			return false
		var grounded: Variant = source.get("_grounded")
		return grounded == null or bool(grounded)

	func _support(step: Vector3) -> Vector3:
		if is_instance_valid(body) and body.is_on_floor():
			var up := body.get_floor_normal()
			if up.y > 0.48:
				return up.normalized()
		if sampled_up.y > 0.48:
			return sampled_up.normalized()
		# An interpolated proxy needn't have a local contact manifold. Its
		# achieved rise/run still tells us the slope along the stroke.
		if step.is_zero_approx():
			return Vector3.UP
		var up := Vector3.UP.slide(step.normalized())
		return up.normalized() if up.y > 0.25 else last_up

	func _on_finished(skill: String) -> void:
		if skill == id:
			_retire(true)

	func _physics_process(delta: float) -> void:
		if retiring:
			return
		if not is_instance_valid(source) or not source.is_inside_tree() or source.is_queued_for_deletion():
			_retire(false)
			return
		if is_instance_valid(runner):
			if runner.get("active_id") == id:
				matched = true
				if float(runner.get("elapsed")) > float(runner.get("travel_seconds")):
					_retire(true)
					return
			elif matched:
				_retire(true)
				return
		# The sign can precede the first active snapshot. Wait through this
		# window without demanding that a guest start its own ability.
		_observe(source.global_position, delta)
		elapsed += delta
		if elapsed >= deadline:
			_retire(true)

	func _process(delta: float) -> void:
		if not visible:
			return
		phase += delta
		ink.set_shader_parameter(&"age", phase)

	func _observe(pos: Vector3, delta: float) -> void:
		var step := pos - last
		var length := step.length()
		if length > 2.2 or not _grounded():
			_retire(false) # never join a correction, blink or fall to an old footprint
			return
		if is_instance_valid(body) and body.is_on_wall():
			# Cached solver contacts only. Trim even the outward-rolling lip on
			# a glancing slide. Keep the plane while this short wake dissolves.
			for i in mini(body.get_slide_collision_count(), 4):
				var hit := body.get_slide_collision(i)
				var n := hit.get_normal()
				if absf(n.y) < 0.55:
					wall = Vector4(n.x, n.y, n.z, -n.dot(hit.get_position()))
					ink.set_shader_parameter(&"wall", wall)
					break
		if Vector2(step.x, step.z).length_squared() < 0.000016:
			still += delta
			if visible and still >= (0.15 if proxy else 0.055):
				_retire(true)
			return
		still = 0.0
		var dir := step / length
		var up := _support(step)
		var at := STEP - remainder
		while at <= length:
			newest = (newest + 1) % KNOTS
			knots[newest] = last + dir * at
			ups[newest] = last_up.lerp(up, at / length).normalized()
			at += STEP
		remainder = fposmod(remainder + length, STEP)
		distance += length
		aft = -dir
		last_up = up
		last = pos
		global_position = pos
		if not visible and distance >= 0.035:
			visible = true
			if launch_grounded:
				_print_scuff(origin, dir, ups[0], minf(length, distance), false)
		if visible:
			normals[0] = up
			for k in range(1, KNOTS):
				var j := posmod(newest + 1 - k, KNOTS)
				spine[k] = knots[j] - pos
				normals[k] = ups[j]
			ink.set_shader_parameter(&"spine", spine)
			ink.set_shader_parameter(&"ups", normals)
			ink.set_shader_parameter(&"first_span", remainder / STEP)
			ink.set_shader_parameter(&"travel", distance)
			ink.set_shader_parameter(&"aft", aft)

	func _retire(stopping: bool) -> void:
		if retiring:
			return
		retiring = true
		set_physics_process(false)
		if not visible:
			queue_free()
			return
		if stopping and _grounded():
			_print_scuff(last, aft, last_up, distance, true)
		var clock := create_tween()
		clock.tween_property(ink, "shader_parameter/settle", 1.0, 0.46 if id == "charge" else 0.34)
		clock.tween_callback(queue_free)

	func _print_scuff(point: Vector3, into_lane: Vector3, up: Vector3, span: float, brake: bool) -> void:
		var z := into_lane.slide(up).normalized()
		if z.is_zero_approx():
			return
		var mat := ShaderMaterial.new()
		mat.shader = INK
		mat.set_shader_parameter(&"settle", 0.0)
		mat.set_shader_parameter(&"wall", wall)
		mat.set_shader_parameter(&"brake", 1.0 if brake else 0.0)
		var mark := MeshInstance3D.new()
		mark.name = "BrakeDust" if brake else "ToeDust"
		mark.top_level = true
		mark.mesh = scuff
		mark.material_override = mat
		mark.custom_aabb = AABB(Vector3(-1.3,-0.15,-0.1), Vector3(2.6,1.15,1.0))
		mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		get_parent().add_child(mark)
		# Launch opens into the first achieved step; braking throws back over
		# visited ground. Neither needs the nominal dash length.
		mark.global_transform = Transform3D(Basis(up.cross(z), up, z * clampf(span / 0.42, 0.02, 1.0)), point)
		var clock := mark.create_tween()
		clock.tween_property(mat, "shader_parameter/settle", 1.0, 0.64 if id == "charge" else 0.48)
		clock.tween_callback(mark.queue_free)


# Smooth, closed kidney sections. A re-entrant fold winds around each roll;
# the transverse leading bank bends at its ends rather than forming a curtain.
enum { BANK, SLIP, BOW, SCUFF, GRIT }

static func _sculpt(heavy: bool, burst: bool) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var next := 0
	if not burst:
		for side in [-1.0, 1.0]:
			next = _shell(surface, next, BANK if heavy else SLIP, side, 0.17 if side < 0.0 else 0.71, heavy, 26, 14)
		if heavy:
			_shell(surface, next, BOW, 1.0, 0.46, true, 20, 14)
	else:
		for side in [-1.0, 1.0]:
			next = _shell(surface, next, SCUFF, side, 0.31 if side < 0.0 else 0.69, heavy, 14, 12)
		for k in (6 if heavy else 4):
			next = _shell(surface, next, GRIT, -1.0 if k % 2 == 0 else 1.0, fposmod(0.39 + k*0.618,1.0), heavy, 4, 5)
	surface.generate_normals()
	return surface.commit()


static func _shell(st: SurfaceTool, start: int, kind: int, side: float, seed: float, heavy: bool, rows: int, sides: int) -> int:
	for i in range(rows + 1):
		var u := float(i) / rows
		var belly := pow(maxf(0.0, sin(PI * u)), 0.62)
		var c: Vector3
		var rx: float
		var ry: float
		match kind:
			BANK, SLIP:
				var width := 0.22 if heavy else 0.13
				var swell := 0.81 + 0.19*cos(u*13.0 + seed*TAU) + 0.09*sin(u*21.0 - seed*4.0)
				rx = width * swell * belly
				ry = rx * (0.96 if heavy else 0.70)
				c = Vector3(side * (0.30 + 0.23*belly + u*(0.15 if heavy else 0.06)),
					0.048 + ry + (0.050 if heavy else 0.10+0.13*seed)*belly,
					0.04 + u*(1.64 if heavy else 2.03)*(0.84+0.16*seed))
			BOW:
				var bend := u * 2.0 - 1.0
				rx = 0.17 * belly
				ry = 0.15 * belly
				c = Vector3(bend*0.70, 0.042+ry, 0.20 + bend*bend*0.61)
			SCUFF:
				var scale_factor := 1.0 if heavy else 0.73
				rx = 0.12 * scale_factor * belly
				ry = 0.11 * scale_factor * belly
				c = Vector3(side * (0.09 + u*0.37*scale_factor), 0.024+ry,
					0.04 + u*(0.25 + seed*0.12))
			_: # little irregular gravel kernels, not a spray of spark quads
				var size := (0.014 + 0.016*seed) * (1.0 if heavy else 0.82)
				rx = size * belly
				ry = size * 0.67 * belly
				c = Vector3(side*(0.10 + seed*0.20), 0.014, 0.05 + seed*0.20 + size*2.5*u)
		var pole := i == 0 or i == rows
		for j in (1 if pole else sides):
			var a := TAU * float(j) / sides
			var twist := side * (0.48 + u * 5.2 + seed * 1.4)
			# Pinch a concave pocket into one flank, leaving a crest that
			# hooks over it. The pocket changes azimuth along the bank.
			var hollow := pow(0.5+0.5*cos(a+twist), 6.0)
			var lobe := 0.89 + 0.15*cos(2.0*a-twist) - 0.47*hollow
			var dx := 0.0 if pole else rx * cos(a) * lobe
			var dy := 0.0 if pole else ry * sin(a) * lobe
			if kind == BANK or kind == SLIP:
				dx += side * rx * 0.22 * sin(a) * sin(a)
				dy += ry * 0.11 * sin(a*2.0+twist)
			st.set_uv(Vector2(u, side))
			st.set_uv2(Vector2(float(kind), seed))
			# Centre of rotation for the material carrying this vertex.
			st.set_color(Color(0.5+0.5*c.x, c.y, 0.0, 1.0))
			st.add_vertex(c + (Vector3(0, dy, -dx) if kind == BOW else Vector3(dx, dy, 0)))
	for j in sides:
		var k := (j + 1) % sides
		_index(st, start, start+1+j, start+1+k)
		for i in range(rows-2):
			var r := start+1+i*sides
			_index(st, r+j, r+j+sides, r+k)
			_index(st, r+k, r+j+sides, r+k+sides)
		var r := start+1+(rows-2)*sides
		_index(st, r+j, r+sides, r+k)
	return start + 2 + (rows-1)*sides


static func _index(st: SurfaceTool, a: int, b: int, c: int) -> void:
	st.add_index(a)
	st.add_index(b)
	st.add_index(c)
