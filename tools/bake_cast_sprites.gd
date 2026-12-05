extends SceneTree
## The original procedural soft sprites, with their original RGBA8 mip chain.
## Godot --headless --path . --script res://tools/bake_cast_sprites.gd
func _initialize() -> void:
	# Preserve straight RGB even under zero alpha, including each mip level.
	ProjectSettings.set_setting("rendering/textures/lossless_compression/force_png", true)
	var err := _save(_dot(), "res://assets/vfx/soft_dot.res")
	if err == OK:
		err = _save(_smoke(), "res://assets/vfx/soft_smoke.res")
	if err != OK:
		push_error("Could not save soft cast sprites: " + error_string(err))
	else:
		print("BAKED_CAST_SPRITES 64px soft dot, 128px seeded smoke; lossless with mipmaps")
	quit(0 if err == OK else 1)

static func _save(image: Image, path: String) -> Error:
	var texture := PortableCompressedTexture2D.new()
	texture.keep_compressed_buffer = true
	texture.create_from_image(image, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)
	return ResourceSaver.save(texture, path)

static func _dot() -> Image:
	var size := 64
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(1.0, 1.0, 1.0, 0.0))
	var centre := (float(size) - 1.0) * 0.5
	for y in size:
		for x in size:
			var offset := Vector2(float(x) - centre, float(y) - centre) / centre
			var radial := clampf(1.0 - offset.length(), 0.0, 1.0)
			var alpha := radial * radial * (3.0 - 2.0 * radial)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha * alpha))
	image.generate_mipmaps()
	return image

static func _smoke() -> Image:
	var size := 128
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(1.0, 1.0, 1.0, 0.0))
	var noise := FastNoiseLite.new()
	noise.seed = 0x5106E
	noise.frequency = 0.055
	noise.fractal_octaves = 3
	noise.fractal_gain = 0.55
	var centre := (float(size) - 1.0) * 0.5
	for y in size:
		for x in size:
			var offset := Vector2(float(x) - centre, float(y) - centre) / centre
			var radial := clampf(1.0 - offset.length(), 0.0, 1.0)
			if radial <= 0.0:
				continue
			var grain := (noise.get_noise_2d(float(x), float(y)) + 1.0) * 0.5
			var edge := smoothstep(0.0, 1.0, radial)
			var alpha := clampf(edge * (0.34 + 0.96 * grain), 0.0, 1.0)
			var shade := 0.78 + 0.22 * grain
			image.set_pixel(x, y, Color(shade, shade, shade, alpha))
	image.generate_mipmaps()
	return image
