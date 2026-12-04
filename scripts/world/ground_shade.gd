extends RefCounted
## One build-time light field in local XZ. Red stores light left, not opacity, so
## an unpainted texel is white and the outer band's standard AO can share it.

const SIZE := 256
const MIN_LIGHT := 135
const MAX_CAST := 11.0
var _light := PackedByteArray()
var _half_span: float
var _pixels_per_metre: float
var _down: Vector2
var _across: Vector2
var _slope: float


func _init(place: String, half_span: float) -> void:
	_half_span = half_span
	_pixels_per_metre = SIZE / (2.0 * half_span)
	var toward: Vector3 = WorldEnvironmentKit.OUTDOORS[place].toward
	var horizontal := -Vector2(toward.x, toward.z)
	_down = horizontal.normalized()
	_across = _down.orthogonal()
	_slope = horizontal.length() / toward.y
	_light.resize(SIZE * SIZE)
	_light.fill(255)


func tree(at: Vector3, height: float, root_radius: float, crown_radius: float, leafy: bool) -> void:
	var foot := Vector2(at.x, at.z)
	var root := clampf(root_radius * 2.2, 1.05, 2.3)
	# Compress the long low-sun projections to keep the play lanes legible.
	var reach := clampf(height * _slope * 0.38, 2.0, MAX_CAST)
	_stamp(foot, root * 1.15, root, 0.82)
	_stamp(foot + _down * (reach * 0.39), reach * 0.50, root * 0.70, 0.55)
	if not leafy:
		return
	# Overlapping, offset boughs rather than a solid ellipse. Vary the crown
	# silhouette without drawing from the RNG that places the island's props.
	var crown := clampf(crown_radius, 1.15, 4.0)
	var phase := sin(foot.dot(Vector2(3.7, 1.9))) * PI
	for i in 5:
		var angle := phase + TAU * i / 5.0
		var centre := foot + _down * (reach * 0.73 + cos(angle) * crown * 0.58) \
			+ _across * (sin(angle) * crown * 0.68)
		_stamp(centre, crown * 1.01, crown * 0.65, 0.37)


func column(at: Vector3, height: float, half_width: float) -> void:
	var foot := Vector2(at.x, at.z)
	var reach := minf(height * _slope * 0.55, MAX_CAST)
	_stamp(foot, half_width + 0.95, half_width + 0.75, 0.87)
	_stamp(foot + _down * (reach * 0.46), reach * 0.59, half_width + 0.64, 0.73)


# Rasterise only the bounding box of a brush. Quadratic edges and bounded
# accumulation preserve the ground pigment even in overlapping stands.
func _stamp(centre: Vector2, length: float, width: float, strength: float) -> void:
	var c := (centre + Vector2.ONE * _half_span) * _pixels_per_metre - Vector2.ONE * 0.5
	var bounds := (_down.abs() * length + _across.abs() * width) * _pixels_per_metre
	var along := _down / (length * _pixels_per_metre)
	var side := _across / (width * _pixels_per_metre)
	var left := maxi(0, ceili(c.x - bounds.x))
	var right := mini(SIZE - 1, floori(c.x + bounds.x))
	for y in range(maxi(0, ceili(c.y - bounds.y)), mini(SIZE - 1, floori(c.y + bounds.y)) + 1):
		var delta := Vector2(left - c.x, y - c.y)
		var u := delta.dot(along)
		var v := delta.dot(side)
		for x in range(left, right + 1):
			var fade := 1.0 - u * u - v * v
			if fade > 0.0:
				var index := y * SIZE + x
				_light[index] -= roundi((_light[index] - MIN_LIGHT) * strength * fade * fade)
			u += along.x
			v += side.x


func bind(material: ShaderMaterial, world_centre: Vector3) -> ImageTexture:
	var image := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_R8, _light)
	image.generate_mipmaps()
	var mask := ImageTexture.create_from_image(image)
	material.set_shader_parameter("ground_light", mask)
	material.set_shader_parameter("ground_light_region", Vector3(world_centre.x - _half_span,
		world_centre.z - _half_span, 0.5 / _half_span))
	return mask
