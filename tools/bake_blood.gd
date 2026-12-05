extends SceneTree
## Rebuild the game's original deterministic stain art, without rasterizing it
## during a player's session. Run Godot --headless --path . --script res://tools/bake_blood.gd.
const OUT := "res://assets/vfx/blood"

func _initialize() -> void:
	var err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	for variant in 3:
		if err == OK:
			err = _build_texture(0x51A7 + variant * 0x2C1, false).save_png(OUT.path_join("splat_%d.png" % variant))
		if err == OK:
			err = _build_body_texture(0x9E37 + variant * 0x1F3).save_png(OUT.path_join("soak_%d.png" % variant))
	if err == OK:
		err = _build_texture(0xB100D, true).save_png(OUT.path_join("pool.png"))
	if err == OK:
		err = _build_foot_texture().save_png(OUT.path_join("footprint.png"))
	if err != OK:
		push_error("Could not bake blood art: " + error_string(err))
	quit(0 if err == OK else 1)

## Builds a soft, irregular blood splat with a dark core and flung droplets.
## Deterministic per seed so the authored artwork stays stable.
static func _build_texture(seed_value: int, pool: bool) -> Image:
	var size := 192 if pool else 128
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.040 if pool else 0.055
	noise.fractal_octaves = 3
	var center := Vector2(float(size), float(size)) * 0.5
	var reach := float(size) * (0.42 if pool else 0.31)
	for y in size:
		for x in size:
			var point := Vector2(float(x) + 0.5, float(y) + 0.5)
			var radial := clampf(1.0 - point.distance_to(center) / reach, 0.0, 1.0)
			if radial <= 0.0:
				continue
			var grain := (noise.get_noise_2d(float(x), float(y)) + 1.0) * 0.5
			var edge := radial * (0.52 + grain * 0.94)
			var alpha := smoothstep(0.14, 0.68, edge)
			if alpha <= 0.004:
				continue
			var shade := 0.52 + 0.48 * smoothstep(0.0, 1.0, radial)
			var color := Color(0.330 * shade + 0.045 * grain,
				0.0135 * shade + 0.004 * grain, 0.0105 * shade, alpha)
			image.set_pixel(x, y, color)
	var droplets := 88 if pool else 62
	for index in droplets:
		var angle := rng.randf() * TAU
		var distance := reach * rng.randf_range(0.50 if pool else 0.68,
			1.55 if pool else 1.92)
		var at := center + Vector2(cos(angle), sin(angle)) * distance
		var radius := rng.randf_range(0.8, 3.4 if pool else 2.6)
		var shade := rng.randf_range(0.42, 0.80)
		_paint_disc(image, at, radius,
			Color(0.320 * shade + 0.04, 0.013 * shade, 0.010 * shade,
				rng.randf_range(0.35, 0.94)))
	return image

## Soaked cloth, not a dropped blob: a solid flat dye filling most of the patch
## with a thin crisp rim, plus a few faint specks at the edge. No ragged wicking
## or soft alpha ramp — at the centimetre sizes a wound uses, those read as a
## feathered bib rather than blood on the garment.
static func _build_body_texture(seed_value: int) -> Image:
	var size := 192
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.075
	noise.fractal_octaves = 4
	noise.fractal_gain = 0.55
	var warp := FastNoiseLite.new()
	warp.seed = seed_value + 977
	warp.frequency = 0.024
	warp.fractal_octaves = 2
	var center := Vector2(float(size), float(size)) * 0.5
	# The core covers most of the patch: the texture is the stain, not a dot in
	# the middle with vanishing edges.
	var reach := float(size) * 0.46
	for y in size:
		for x in size:
			var point := Vector2(float(x) + 0.5, float(y) + 0.5)
			var offset := point - center
			# A light warp keeps the rim organic without bleeding it into a
			# feathered edge.
			var pull := warp.get_noise_2d(float(x), float(y)) * 0.08
			var radial := clampf(1.0 - offset.length() / reach - pull, 0.0, 1.0)
			if radial <= 0.0:
				continue
			var grain := (noise.get_noise_2d(float(x), float(y)) + 1.0) * 0.5
			# Flat dye, not a feathered bleed: a solid core with a thin, crisp
			# edge. The grain only nudges the rim so the stain is not a perfect
			# disc; it no longer erodes the fill into ragged soft edges.
			var edge := radial * (0.90 + grain * 0.20)
			var alpha := smoothstep(0.0, 0.10, edge)
			if alpha <= 0.004:
				continue
			# A wet core of fresh crimson; the wicking rim dries toward oxblood.
			# Unshaded, so these values are what the eye sees: kept a step below
			# pure saturation so the stain sits on the cloth instead of glowing.
			var shade := 0.65 + 0.35 * smoothstep(0.0, 0.85, radial)
			var color := Color((0.44 + 0.07 * grain) * shade,
				(0.042 + 0.013 * grain) * shade,
				(0.034 + 0.010 * grain) * shade, alpha)
			image.set_pixel(x, y, color)
	# A few small specks at the rim, kept flat and faint so they read as
	# spatter on the cloth, not separate blobs floating off it.
	for index in 24:
		var angle := rng.randf() * TAU
		var distance := reach * rng.randf_range(0.55, 1.0)
		var at := center + Vector2(cos(angle), sin(angle)) * distance
		var radius := rng.randf_range(0.4, 1.0)
		var shade := rng.randf_range(0.42, 0.80)
		_paint_disc(image, at, radius,
			Color(0.390 * shade + 0.02, 0.040 * shade, 0.032 * shade,
				rng.randf_range(0.25, 0.55)))
	return image

## A footprint: a wide rounded forefoot (ball) at the toe and a smaller heel at
## the back, joined by a thin arch. Texture x runs heel-to-toe, y across the
## foot. Tread grooves (shoe lugs) and noise spottiness break up the shape so
## it reads as a real print, not a perfect vector foot.
##
## The canvas is 2.5:1 — the same ratio as the 25 cm x 10 cm patch `footprint`
## lays down — so the drawn foot fills the geometry instead of painting a small
## blob in the middle of a stretched quad, and pixels stay square on the ground.
static func _build_foot_texture() -> Image:
	var size := Vector2i(200, 80)
	var image := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	var blood := Color(0.42, 0.03, 0.025, 1.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xF007
	var tread := FastNoiseLite.new()
	tread.seed = 0x77
	tread.frequency = 0.11
	tread.fractal_octaves = 2
	var spot := FastNoiseLite.new()
	spot.seed = 0x51A7
	spot.frequency = 0.09
	spot.fractal_octaves = 3
	# Three ellipses: forefoot (ball) at the toe, heel at the back, arch between.
	var fore := Vector2(0.70, 0.5)
	var fore_r := Vector2(0.24, 0.46)
	var heel := Vector2(0.20, 0.5)
	var heel_r := Vector2(0.18, 0.36)
	var arch := Vector2(0.45, 0.5)
	var arch_r := Vector2(0.13, 0.22)
	for y in size.y:
		for x in size.x:
			var p := Vector2((float(x) + 0.5) / float(size.x),
				(float(y) + 0.5) / float(size.y))
			var d_fore := ((p - fore) / fore_r).length()
			var d_heel := ((p - heel) / heel_r).length()
			var d_arch := ((p - arch) / arch_r).length()
			var d := minf(minf(d_fore, d_heel), d_arch)
			if d >= 1.0:
				continue
			var alpha := smoothstep(0.0, 0.18, clampf(1.0 - d, 0.0, 1.0))
			# Tread grooves: bands across the foot (varying heel-to-toe) thin the
			# print where a shoe sole has gaps, without cutting it apart.
			var groove := tread.get_noise_2d(float(x) * 0.5, float(y) * 0.12)
			if groove > 0.45:
				alpha *= 0.55
			# Spottiness: blotchy noise so the blood is not a perfect fill.
			var blotch := (spot.get_noise_2d(float(x), float(y)) + 1.0) * 0.5
			alpha *= 0.80 + blotch * 0.30
			# A few random dry specks where the blood did not reach.
			if rng.randf() < 0.015:
				alpha *= 0.5
			if alpha <= 0.01:
				continue
			image.set_pixel(x, y, Color(blood.r, blood.g, blood.b, alpha))
	return image

static func _paint_disc(image: Image, center: Vector2, radius: float, color: Color) -> void:
	var low_x := maxi(0, int(floor(center.x - radius - 1.0)))
	var high_x := mini(image.get_width() - 1, int(ceil(center.x + radius + 1.0)))
	var low_y := maxi(0, int(floor(center.y - radius - 1.0)))
	var high_y := mini(image.get_height() - 1, int(ceil(center.y + radius + 1.0)))
	for y in range(low_y, high_y + 1):
		for x in range(low_x, high_x + 1):
			var distance := Vector2(float(x) + 0.5, float(y) + 0.5).distance_to(center)
			if distance > radius:
				continue
			var alpha := color.a * clampf((radius - distance) / maxf(radius * 0.45, 0.75),
				0.0, 1.0)
			if alpha <= 0.002:
				continue
			var under := image.get_pixel(x, y)
			image.set_pixel(x, y, Color(color.r, color.g, color.b,
				maxf(under.a, alpha)))
