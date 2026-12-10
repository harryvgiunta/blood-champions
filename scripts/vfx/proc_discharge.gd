extends RefCounted
## Booked links only. Each continuous extruded conductor has a full mesh flash,
## churning return stroke and GPU accents, never a camera-facing endpoint bead.
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const MAX_LINKS := 9
const HOP_SECONDS := 0.055
const LINK_SECONDS := 0.34


static func draw(parent: Node3D, label: String, origin: Vector3, points: Array,
		colour: Color) -> void:
	if not is_instance_valid(parent) or not origin.is_finite(): return
	var root: Node3D
	var cursor := origin
	var hops := 0
	for entry in points:
		if not entry is Vector3: continue
		var contact: Vector3 = entry
		if not contact.is_finite() or contact.distance_squared_to(cursor) < 0.0001: continue
		if root == null:
			root = Node3D.new()
			root.name = label
			parent.add_child(root)
			root.add_to_group(Fx.EFFECTS)
		var from := cursor
		var to := contact
		if hops == 0:
			_link(root, from, to, colour)
		else:
			var clock := root.create_tween()
			clock.tween_interval(hops * HOP_SECONDS)
			clock.tween_callback(_link.bind(root, from, to, colour))
		cursor = contact
		hops += 1
		if hops >= MAX_LINKS: break
	if root != null: Fx.expire(root, (hops - 1) * HOP_SECONDS + 1.2)


static func _link(root: Node3D, from: Vector3, to: Vector3, colour: Color) -> void:
	var axis := to - from
	Fx.line(root, from, to, colour, clampf(axis.length() * 0.025, 0.035, 0.10), LINK_SECONDS)
	Fx.cast(root, from, axis, colour)
	Fx.impact(root, to, colour, 0.35, -axis.normalized())
