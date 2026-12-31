class_name InventoryArt
extends RefCounted
## A portrait and its casting share a catalog id, never a generic family motif.
const Items = preload("res://scripts/player_state.gd")
const ATLAS = preload("res://assets/ui/inventory/motifs.png")
const EQUIPMENT = preload("res://assets/ui/inventory/equipment.png")
const ART_DIR := "res://assets/ui/inventory/"

static var _regions: Dictionary = {}
static var _equipment_regions: Dictionary = {}
static var _items: Dictionary[String, Texture2D] = {}
static var _icons: Dictionary[String, Texture2D] = {}


static func mod_icon(id: String) -> Texture2D:
	if _icons.has(id):
		return _icons[id]
	if _regions.is_empty():
		_regions = _layout("motifs")
	if _regions.has(id):
		_icons[id] = _slice(ATLAS, _regions[id])
	else:
		return null
	return _icons[id]


## Equipped, carried and corpse items use the same catalog portraits.
static func item_icon(id: String) -> Texture2D:
	if not Items.ITEMS.has(id):
		return null
	if _items.has(id):
		return _items[id]
	var icon_key := str((Items.ITEMS[id] as Dictionary).get("icon_id", id))
	var path := "res://assets/ui/items/%s.png" % icon_key
	var texture: Texture2D
	if ResourceLoader.exists(path):
		texture = load(path) as Texture2D
	elif icon_key in ["mace_iron", "mace_maul"]:
		texture = _mace_icon(icon_key == "mace_maul")
	elif icon_key == "staff_makeshift":
		texture = _gnarled_staff_icon()
	else:
		if _equipment_regions.is_empty():
			_equipment_regions = _layout("equipment")
		if _equipment_regions.has(icon_key):
			texture = _slice(EQUIPMENT, _equipment_regions[icon_key])
		elif _equipment_regions.has("bow_short"):
			texture = _slice(EQUIPMENT, _equipment_regions["bow_short"])
	_items[id] = texture
	return texture


static func _mace_icon(is_maul: bool) -> ImageTexture:
	var sz := 64
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var outline := Color("120e0b")
	var wood := Color("593f2b")
	var wood_hi := Color("7a583d")
	var iron := Color("4b525c")
	var iron_dark := Color("2e323a")
	var steel := Color("c6cfd8")
	var steel_hi := Color("eef4fa")
	var set_px := func(x: int, y: int, c: Color) -> void:
		if x >= 0 and x < sz and y >= 0 and y < sz:
			img.set_pixel(x, y, c)
	var draw_disc := func(cx: float, cy: float, r: float, c: Color) -> void:
		var r2 := r * r
		for y in range(maxi(0, int(floor(cy - r))), mini(sz, int(ceil(cy + r)) + 1)):
			for x in range(maxi(0, int(floor(cx - r))), mini(sz, int(ceil(cx + r)) + 1)):
				var dx := float(x) - cx
				var dy := float(y) - cy
				if dx * dx + dy * dy <= r2:
					img.set_pixel(x, y, c)
	var draw_seg := func(a: Vector2, b: Vector2, r: float, c: Color) -> void:
		var steps := maxi(1, int(ceil(a.distance_to(b) * 2.0)))
		for i in steps + 1:
			var p := a.lerp(b, float(i) / float(steps))
			draw_disc.call(p.x, p.y, r, c)
	var draw_spike := func(base: Vector2, tip: Vector2, base_r: float) -> void:
		var steps := maxi(1, int(ceil(base.distance_to(tip) * 2.5)))
		for i in steps + 1:
			var t := float(i) / float(steps)
			var p := base.lerp(tip, t)
			var rad := lerpf(base_r + 1.0, 0.8, t)
			draw_disc.call(p.x, p.y, rad, outline)
		for i in steps + 1:
			var t := float(i) / float(steps)
			var p := base.lerp(tip, t)
			var rad := lerpf(base_r, 0.4, t)
			draw_disc.call(p.x, p.y, rad, steel_hi if t > 0.55 else steel)
	# Long diagonal 2H haft from bottom-left (10, 54) to top-right (46, 18)
	var pommel := Vector2(10, 54)
	var head := Vector2(44, 20)
	draw_seg.call(pommel, head, 3.6, outline)
	draw_seg.call(pommel, head, 2.3, wood)
	draw_seg.call(pommel + Vector2(-0.6, -0.6), head + Vector2(-0.6, -0.6), 1.0, wood_hi)
	# Iron pommel & shaft bands
	draw_disc.call(pommel.x, pommel.y, 4.4, outline)
	draw_disc.call(pommel.x, pommel.y, 3.0, iron)
	for frac in [0.28, 0.58, 0.78]:
		var bp := pommel.lerp(head, frac)
		draw_disc.call(bp.x, bp.y, 3.6, outline)
		draw_disc.call(bp.x, bp.y, 2.5, steel)
	if is_maul:
		# Colossal double-headed spiked war maul perpendicular to shaft
		var perp := Vector2(1.0, 1.0).normalized()
		var diag := Vector2(1.0, -1.0).normalized()
		var left_end := head - perp * 13.0
		var right_end := head + perp * 13.0
		draw_seg.call(left_end, right_end, 8.2, outline)
		draw_seg.call(left_end, right_end, 6.6, iron_dark)
		draw_seg.call(left_end + diag * 1.5, right_end + diag * 1.5, 4.2, iron)
		# Spikes jutting out of both maul faces + crown spike
		draw_spike.call(left_end, left_end - perp * 8.0, 2.4)
		draw_spike.call(left_end + diag * 4.5, left_end + diag * 4.5 - perp * 7.0, 2.0)
		draw_spike.call(left_end - diag * 4.5, left_end - diag * 4.5 - perp * 7.0, 2.0)
		draw_spike.call(right_end, right_end + perp * 8.0, 2.4)
		draw_spike.call(right_end + diag * 4.5, right_end + diag * 4.5 + perp * 7.0, 2.0)
		draw_spike.call(right_end - diag * 4.5, right_end - diag * 4.5 + perp * 7.0, 2.0)
		draw_spike.call(head + diag * 4.0, head + diag * 15.0, 3.0)
		draw_disc.call(head.x, head.y, 5.0, iron)
		set_px.call(int(head.x - 1), int(head.y - 2), steel_hi)
	else:
		# Heavy studded spiked morningstar ball
		for i in 8:
			var ang := TAU * float(i) / 8.0
			var dir := Vector2(cos(ang), sin(ang))
			draw_spike.call(head + dir * 7.5, head + dir * 18.0, 2.5)
		draw_disc.call(head.x, head.y, 11.2, outline)
		draw_disc.call(head.x, head.y, 9.6, iron_dark)
		draw_disc.call(head.x - 1.5, head.y - 1.5, 7.2, iron)
		draw_disc.call(head.x - 3.0, head.y - 3.0, 3.2, steel)
		draw_disc.call(head.x + 2.5, head.y + 1.5, 1.8, steel_hi)
	return ImageTexture.create_from_image(img)


static func _gnarled_staff_icon() -> ImageTexture:
	var sz := 64
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var outline := Color("120e0b")
	var wood_dark := Color("3d2c1e")
	var wood := Color("634932")
	var wood_hi := Color("876747")
	var twine := Color("a89066")
	var draw_disc := func(cx: float, cy: float, r: float, c: Color) -> void:
		var r2 := r * r
		for y in range(maxi(0, int(floor(cy - r))), mini(sz, int(ceil(cy + r)) + 1)):
			for x in range(maxi(0, int(floor(cx - r))), mini(sz, int(ceil(cx + r)) + 1)):
				var dx := float(x) - cx
				var dy := float(y) - cy
				if dx * dx + dy * dy <= r2:
					img.set_pixel(x, y, c)
	var draw_seg := func(a: Vector2, b: Vector2, r: float, c: Color) -> void:
		var steps := maxi(1, int(ceil(a.distance_to(b) * 2.5)))
		for i in steps + 1:
			var p := a.lerp(b, float(i) / float(steps))
			draw_disc.call(p.x, p.y, r, c)
	var pts: Array[Vector2] = [
		Vector2(10, 56), Vector2(21, 44), Vector2(30, 36),
		Vector2(41, 24), Vector2(48, 18), Vector2(54, 10),
	]
	for i in range(pts.size() - 1):
		draw_seg.call(pts[i], pts[i + 1], 4.2, outline)
	# Snapped twig forks near the head
	draw_seg.call(pts[3], Vector2(36, 13), 2.8, outline)
	draw_seg.call(pts[4], Vector2(57, 20), 2.8, outline)
	draw_disc.call(pts[4].x, pts[4].y, 6.2, outline)
	for i in range(pts.size() - 1):
		draw_seg.call(pts[i], pts[i + 1], 2.7, wood_dark)
		draw_seg.call(pts[i] + Vector2(-0.6, -0.6), pts[i + 1] + Vector2(-0.6, -0.6), 1.5, wood)
		draw_seg.call(pts[i] + Vector2(-1.1, -1.1), pts[i + 1] + Vector2(-1.1, -1.1), 0.7, wood_hi)
	draw_seg.call(pts[3], Vector2(36, 13), 1.6, wood)
	draw_seg.call(pts[4], Vector2(57, 20), 1.6, wood)
	draw_disc.call(pts[4].x, pts[4].y, 4.6, wood_dark)
	draw_disc.call(pts[4].x - 1.0, pts[4].y - 1.0, 2.8, wood)
	# Hemp twine wraps
	for frac in [0.32, 0.56, 0.80]:
		var idx := mini(pts.size() - 2, int(floor(frac * float(pts.size() - 1))))
		var p := pts[idx].lerp(pts[idx + 1], 0.5)
		draw_disc.call(p.x, p.y, 3.8, outline)
		draw_disc.call(p.x, p.y, 2.7, twine)
	return ImageTexture.create_from_image(img)


static func _layout(sheet: String) -> Dictionary:
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ART_DIR + sheet + ".json"))
	return manifest.regions


static func _slice(atlas: Texture2D, rect: Array) -> AtlasTexture:
	var slice := AtlasTexture.new()
	slice.atlas = atlas
	slice.region = Rect2(rect[0], rect[1], rect[2], rect[3])
	slice.filter_clip = true
	return slice
