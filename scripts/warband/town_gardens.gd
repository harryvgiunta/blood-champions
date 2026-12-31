extends RefCounted
## Hearthstead's borders. Each of four indexed sprigs is built once, then
## planted in drifts. All positions (including ground samples) are town local.
const PAINT := preload("res://scripts/world/shaders/town_gardens.gdshader")
const POPPY := Color("ff4731")
const TANGERINE := Color("ff8730")
const IVORY := Color("fff2bd")
const VIOLET := Color("ac76ff")
const JADE := Color("449d63")
const LIME := Color("9fc94b")
const GOLDEN_ANGLE := 2.399963


static func plant(town: Node3D) -> void:
	var beds := Borders.new(town)
	beds.compose()
	var garden := Node3D.new()
	garden.name = "TownGardens"
	var paint := ShaderMaterial.new()
	paint.shader = PAINT
	beds.crowns.mount(garden, "LordsMantle", Sprig.new().mantle(), paint)
	beds.grasses.mount(garden, "Sedge", Sprig.new().sedge(), paint, false)
	beds.spires.mount(garden, "Bellspires", Sprig.new().spire(), paint)
	beds.flowers.mount(garden, "Windflowers", Sprig.new().windflowers(), paint)
	town.add_child(garden)


class Batch:
	var poses: Array[Transform3D] = []
	var dye := PackedColorArray()

	func mount(parent: Node3D, label: String, mesh: ArrayMesh, paint: ShaderMaterial,
			shadows := false) -> void:
		var field := MultiMesh.new()
		field.transform_format = MultiMesh.TRANSFORM_3D
		field.use_custom_data = true
		field.mesh = mesh
		field.instance_count = poses.size()
		for i in poses.size():
			field.set_instance_transform(i, poses[i])
			field.set_instance_custom_data(i, dye[i])
		var view := MultiMeshInstance3D.new()
		view.name = label
		view.multimesh = field
		view.material_override = paint
		view.extra_cull_margin = 0.22 # wind at full extension
		view.visibility_range_end = 36.0
		if not shadows:
			view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(view)


class Borders:
	var town
	var rng := RandomNumberGenerator.new()
	var crowns := Batch.new()
	var grasses := Batch.new()
	var spires := Batch.new()
	var flowers := Batch.new()
	var services := PackedVector2Array()
	var guards := PackedVector2Array()
	var portal: Vector2

	func _init(hub: Node3D) -> void:
		town = hub
		rng.seed = 57631
		portal = _xz(town.run_portal.position)
		for desk: Node3D in [town.quartermaster_desk, town.vendor_orla, town.vendor_brann, town.vendor_vey]:
			services.append(_xz(desk.position))
		for post: Dictionary in town.GUARD_POSTS:
			guards.append(_xz(post.at))

	func _xz(v: Vector3) -> Vector2:
		return Vector2(v.x, v.z)

	func compose() -> void:
		# The 4 m waygate trigger wraps both feet. Plant the OUTSIDE of
		# the stone only; the entire open span and through route stay bare.
		for side: float in [-1.0, 1.0]:
			var foot := portal + Vector2(side * 3.24, side * 0.12)
			_drift(foot, Vector2(-0.52 * side, 1), 1.07, POPPY, VIOLET)
			_put(spires, foot + Vector2(-side * 0.23, -0.24), 1.18, IVORY)
			_put(flowers, foot + Vector2(-side * 0.23, 0.57), 0.96, TANGERINE)
			_drift(foot + Vector2(side * 0.97, -0.34), Vector2(side, -0.44),
				0.77 if side > 0.0 else 0.91, IVORY, POPPY)

		# Door gaps face the fire. Lay the border along each wall in its
		# own frame, not along the world-aligned box of a turned building.
		for row: Dictionary in town.BUILDINGS:
			var plot := town.get_node(NodePath(row.name)) as Node3D
			var across := _xz(plot.transform.basis.x)
			var outside := _xz(plot.transform.basis.z)
			var origin := _xz(plot.position)
			if row.kind == "keeper":
				var sill := origin - outside * 3.88
				_drift(sill - across * 2.79, across, 0.87, IVORY, VIOLET)
				_drift(sill + across * 2.62, -across, 0.76, TANGERINE)
			elif row.kind == "wattle":
				var radial := (outside + across * 1.25).normalized()
				_drift(origin + radial * 2.78, radial.orthogonal(), 0.78, POPPY, IVORY)
			else: # market frame: one low bank on the outer end of the rail
				_drift(origin + across * 2.18 - outside * 1.94, outside, 0.61, IVORY)

		# Islands tied to lantern stones and the fingerboard, with clear
		# passages between. The other side of each alley remains walkable.
		for lamp: Vector3 in town.DressingScript.LANTERN_POSTS:
			var p := _xz(lamp)
			var inward := -p.normalized()
			_drift(p + inward * 0.46, inward.orthogonal(), 0.74, POPPY, IVORY)
		_drift(_xz(town.DressingScript.SIGN_POST) + Vector2(-0.50, 0.08),
			Vector2(0.86, -0.50), 0.72, IVORY, VIOLET)

		# Breaks of colour along the 15 by 13 m paving ellipse and the
		# bank against the west stakes. Don't trace a hedge round the court.
		_drift(Vector2(-14.62, -3.56), Vector2(0.23, -1), 1.04, TANGERINE, IVORY)
		_drift(Vector2(-13.86, -5.05), Vector2(0.33, -1), 0.66, POPPY)
		_drift(Vector2(-9.68, -9.86), Vector2(1, -0.71), 0.75, IVORY)
		_drift(Vector2(4.94, 12.70), Vector2(1, -0.34), 0.82, POPPY, VIOLET)
		_drift(Vector2(-20.65, 2.87), Vector2(0.14, 1), 1.06, IVORY, POPPY)
		_drift(Vector2(-20.68, -1.42), Vector2(0.12, -1), 0.85, TANGERINE)

		# Inside the ends of the stockade and on the masonry returns,
		# never across the guildhall opening or on the exhibit floor.
		var door := Vector2(town.ARMORY_DOOR_X, town.ARMORY_LANE_Z)
		_drift(door + Vector2(-2.77, -4.48), Vector2(-0.4, -1), 0.88, POPPY, IVORY)
		_drift(door + Vector2(-2.00, 4.72), Vector2(-0.16, 1), 1.0, IVORY, VIOLET)
		for hand: float in [-1.0, 1.0]:
			_drift(door + Vector2(-0.62, hand * 4.54), Vector2(0, hand), 0.76, TANGERINE, VIOLET)

	# An uneven three-lobed bank, with flowers standing proud of the big
	# leaves and several smaller outliers at the edge of the grass skirt.
	func _drift(at: Vector2, direction: Vector2, size: float, bloom: Color,
			spire: Color = Color.TRANSPARENT) -> void:
		var along := direction.normalized() * size
		var front := along.orthogonal()
		if front.dot(at) > 0.0:
			front = -front
		_put(crowns, at, size, JADE.lerp(LIME, rng.randf_range(0.03, 0.34)))
		_put(crowns, at - along * 0.63 - front * 0.09, size * 0.78, JADE)
		_put(crowns, at + along * 0.65 + front * 0.13, size * 0.62, JADE.lerp(LIME, 0.45))
		if spire.a > 0.0:
			_put(spires, at - along * 0.19 - front * 0.14, size, spire)
			_put(spires, at + along * 0.12 - front * 0.24, size * 0.81, spire)
			_put(spires, at - along * 0.48 + front * 0.06, size * 0.70, spire)
		_put(flowers, at + along * 0.29 + front * 0.25, size * 1.07, bloom)
		_put(flowers, at - along * 0.52 + front * 0.28, size * 0.84, bloom)
		for i in 9:
			var a := (i + rng.randf_range(-0.32, 0.32)) * TAU / 9.0
			var p := at + (along * cos(a) + front * sin(a) * 0.54) * rng.randf_range(0.76, 1.15)
			_put(grasses, p, size * rng.randf_range(0.57, 1.18), JADE.lerp(LIME, rng.randf_range(0.23, 1.0)))

	func _put(batch: Batch, point: Vector2, size: float, tint: Color) -> void:
		# Include the spread and wind travel, not just each plant's origin.
		var radius := 0.39
		if batch == crowns:
			radius = 0.64
		elif batch == flowers:
			radius = 0.48
		elif batch == spires:
			radius = 0.34
		if not _clear(point, radius * size):
			return
		var root: Vector3 = town._ground_at(point.x, point.y)
		var frame := Basis(Vector3.UP, rng.randf() * TAU)
		frame.y *= rng.randf_range(0.92, 1.12)
		batch.poses.append(Transform3D(frame.scaled(Vector3.ONE * size), root))
		batch.dye.append(Color(tint, rng.randf()))

	func _clear(p: Vector2, radius: float) -> bool:
		# Includes fire, seating, woodpile and all eight muster points.
		if p.length() < 6.0 + radius:
			return false
		if p.y > 5.0 and absf(p.x) < town.NORTH_GATE_HALF * 0.6 + radius:
			return false
		if p.y < -5.0 and absf(p.x - portal.x) < 2.50 + radius:
			return false
		if p.x > 7.0:
			var half_lane := 3.30 if p.x > 19.0 else 2.30
			if p.x + radius > town.ARMORY_DOOR_X or absf(p.y - town.ARMORY_LANE_Z) < half_lane + radius:
				return false
		for desk in services:
			if p.distance_to(desk) < town.SERVICE_REACH + radius:
				return false
		for guard in guards:
			if p.distance_to(guard) < 1.55 + radius:
				return false
		return true


## The small library of silhouettes. Metres, Y up. Each organ owns its
## normals and gradients, sharing vertices along its folds and stem rings.
class Sprig:
	var surface := SurfaceTool.new()
	var count := 0
	var wind := Vector2.ZERO

	func _init() -> void:
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)

	func _point(pos: Vector3, normal: Vector3, colour: Color, uv := Vector2.ZERO) -> void:
		surface.set_normal(normal.normalized())
		surface.set_color(colour)
		surface.set_uv(uv)
		surface.set_uv2(wind)
		surface.add_vertex(pos)
		count += 1

	func _tri(a: int, b: int, c: int) -> void:
		surface.add_index(a)
		surface.add_index(b)
		surface.add_index(c)

	# Stitch the last two rows; close the seam only for tubular forms.
	func _join(width: int, closed := false) -> void:
		var start := count - 2 * width
		for i in (width if closed else width - 1):
			var a := start + i
			var b := start + (i + 1) % width
			_tri(a, b, b + width)
			_tri(a, b + width, a + width)

	func _ray(a: float) -> Vector3:
		return Vector3(cos(a), 0, sin(a))

	func mantle() -> ArrayMesh:
		# A dark scalloped moss cushion hides the roots between the setts.
		var moss := Color("354e29", 0.0)
		_point(Vector3.UP * 0.13, Vector3.UP, moss)
		for tier in 2:
			for i in 16:
				var ray := _ray(i * TAU / 16.0)
				var r := 0.28 + 0.055 * sin(4.3 * i) + tier * 0.09
				_point(ray * r + Vector3.UP * (0.075 - tier * 0.14), Vector3.UP + ray, moss)
				if tier == 0:
					_tri(0, 1 + i, 1 + (i + 1) % 16)
		_join(16, true)
		for i in 13:
			var rise := float(i) / 12.0
			var ray := _ray(GOLDEN_ANGLE * i)
			var side := ray.cross(Vector3.UP)
			var reach := 0.53 - 0.35 * rise
			var height := 0.24 + 0.39 * rise + 0.05 * sin(i * 2.2)
			var twist := sin(i * 4.1) * 0.51
			for j in 6:
				var t := j * 0.2
				var arc := t * (2.68 - rise)
				var centre := ray * (0.04 + reach * t * t) + Vector3.UP * (0.05 + height * sin(arc))
				var width := (0.013 + 0.114 * sin(PI * pow(t, 1.33))) * (1.0 - 0.31 * rise)
				var tangent := ray * (2.0 * reach * t) + Vector3.UP * height * cos(arc) * (2.68 - rise)
				var roll := side.rotated(tangent.normalized(), twist * t)
				var n := roll.cross(tangent).normalized()
				wind = Vector2(i * 0.137, 0.052 * t * t)
				var value := 0.51 + 0.44 * t + 0.05 * sin(i * 3.4)
				var ink := Color(value, value, value, 0.33)
				if j == 5:
					_point(centre, n + Vector3.UP * 0.54, ink, Vector2(0, 1))
					_tri(count - 4, count - 3, count - 1)
					_tri(count - 3, count - 2, count - 1)
					break
				for k in range(-1, 2):
					var fold := n * absf(k) * width * (0.28 + 0.15 * sin(i + j * 2.5))
					var normal := n - roll * k * 0.46 + Vector3.UP * 0.54
					_point(centre + roll * k * width + fold, normal, ink, Vector2(k, t))
				if j > 0:
					_join(3)
		return surface.commit()

	func sedge() -> ArrayMesh:
		for i in 17:
			var ray := _ray(i * GOLDEN_ANGLE)
			var side := ray.cross(Vector3.UP)
			var spread := float(i) / 17.0
			var height := 0.37 - spread * 0.18 + 0.068 * sin(i * 1.88)
			var n := Vector3.UP + ray * 0.45
			for j in 4:
				var t := float(j) / 3.0
				var centre := ray * (0.095 * spread + t * t * (0.065 + spread * 0.14))
				centre.y = -0.035 + height * t * (1.63 - 0.63 * t)
				wind = Vector2(i * 0.19, 0.061 * t * t)
				var value := 0.52 + 0.41 * t + 0.07 * sin(i * 1.7)
				var ink := Color(value, value, value, 0.67)
				if j == 3:
					_point(centre, n, ink)
					_tri(count - 3, count - 2, count - 1)
				else:
					var edge := side * (0.023 - 0.016 * t)
					_point(centre - edge, n, ink)
					_point(centre + edge, n, ink)
					if j > 0:
						_join(2)
		return surface.commit()

	func _stalk(root: Vector3, lean: Vector3, height: float, thickness: float) -> void:
		for i in 6:
			var t := i * 0.2
			wind.y = 0.088 * height * t * t
			var p := root + lean * t * t + Vector3.UP * height * t
			for j in 4:
				var normal := _ray(j * PI * 0.5)
				_point(p + normal * thickness * (1.0 - 0.55 * t), normal + Vector3.UP * 0.45,
					Color("6d9936", 0.0))
			if i > 0:
				_join(4, true)

	func spire() -> ArrayMesh:
		# A tapering raceme of individual bells, open at the bottom of
		# the spike, furled at its tip. Each lip has five projecting lobes.
		var lean := Vector3(0.083, 0, 0.024)
		_stalk(Vector3.ZERO, lean, 1.19, 0.018)
		for i in 19:
			var progress := float(i) / 18.0
			var t := 0.54 + 0.46 * progress
			var foot := lean * t * t + Vector3.UP * 1.19 * t
			var ray := _ray(i * GOLDEN_ANGLE)
			var side := ray.cross(Vector3.UP)
			var axis := ray.rotated(side, 0.05 + 1.16 * progress)
			var up := side.cross(axis)
			var reach := 0.125 - 0.052 * progress
			var wide := 0.057 * (1.0 - 0.66 * progress * progress)
			wind.y = 0.088 * 1.19 * t * t
			var base := count
			_point(foot, up, Color(0.45, 0.31, 0.54))
			for j in 5:
				var a := j * TAU / 5.0
				var n := up * cos(a) + side * sin(a)
				_point(foot + axis * reach * 0.57 + n * wide * 0.77, n + axis * 0.42,
					Color(0.93, 0.74, 0.91))
				_tri(base, base + 1 + j, base + 1 + (j + 1) % 5)
			for j in 10:
				var a := j * TAU / 10.0
				var n := up * cos(a) + side * sin(a)
				var lobe := float(j % 2)
				_point(foot + axis * reach * (0.82 + 0.18 * lobe) + n * wide * (0.88 + 0.23 * lobe),
					n + axis + Vector3.UP * 0.38, Color.WHITE)
				var neck := base + 1 + floori(j * 0.5)
				var lip := base + 6 + j
				_tri(neck, lip, base + 6 + (j + 1) % 10)
				if j % 2 == 1:
					_tri(neck, base + 1 + (floori(j * 0.5) + 1) % 5, base + 6 + (j + 1) % 10)
			var throat := count
			_point(foot + axis * reach * 0.44, axis, Color("8d3e26", 0.0))
			for j in 10:
				_tri(throat, base + 6 + j, base + 6 + (j + 1) % 10)
		return surface.commit()

	func windflowers() -> ArrayMesh:
		for i in 3:
			var ray := _ray(i * 2.17)
			var root := ray * 0.078
			var lean := ray * (0.08 + 0.041 * i)
			var height := 0.76 - 0.099 * i
			wind.x = 0.31 * i
			_stalk(root, lean, height, 0.012)
			var centre := root + lean + Vector3.UP * height
			var tilt := Basis(ray.cross(Vector3.UP), -0.39 - i * 0.20)
			var up := tilt.y
			for j in 6:
				var toward := tilt * _ray(j * TAU / 6.0 + i)
				var side := toward.cross(up)
				var lift := 0.044 + 0.016 * sin(j * 4.4)
				for row in 3:
					var t := row * 0.5
					var width := 0.011 + 0.051 * sin(t * 2.04)
					for k in range(-1, 2):
						var curl := float(k * k) * t
						var p := centre + toward * (0.113 * t - 0.021 * curl) + side * width * k
						p += up * (lift * t + 0.014 * curl + 0.008 * k * t)
						var colour := Color(0.58, 0.24, 0.29).lerp(Color.WHITE, sqrt(t))
						_point(p, up - side * 0.36 * k - toward * 0.31, colour)
					if row > 0:
						_join(3)
			var start := count
			_point(centre + up * 0.043, up, Color("ffe18a", 0.0))
			for ring in 2:
				for j in 9:
					var out := tilt * _ray(j * TAU / 9.0)
					var p := centre + up * (0.035 - ring * 0.03) + out * (0.026 + ring * 0.007)
					_point(p, up + out, Color("ffad16", 0.0) if ring == 0 else Color("72231e", 0.0))
					if ring == 0:
						_tri(start, start + 1 + j, start + 1 + (j + 1) % 9)
			_join(9, true)
		return surface.commit()
