class_name WarbandPickup
extends Node3D
## One piece of battlefield loot, lying in the world where it fell.
##
## Loot is a physical thing the warband walks up to, not an entry appended to a
## list: the player's quick-loot and the end-of-battle sweep both act on this
## node, and the node leaving the tree is what proves the piece moved. Nothing
## is stored here that the shared stash does not already own, so there is never a
## second, mode-local inventory to reconcile.
##
## Only the item is drawn. The local soul's HUD owns the one focused name and
## action; neither a remote player nor a nearby squadmate can light up a label.
##
## `armed` is the re-collect interlock. A mercenary who lets go of a piece
## disarms the drop against themselves for `ARM_DELAY` seconds (`disarm`, then
## `WarbandLoot` re-arms it), so the same body cannot scoop it straight back up;
## every other collector may take it that instant.

## Emitted once, right before the node leaves the world, so a battle log can
## record the pick without holding a reference to a freed node.
signal taken(pickup: WarbandPickup)

const State = preload("res://scripts/player_state.gd")
const CampKit = preload("res://scripts/world/camp_kit.gd")
const FireFx = preload("res://scripts/world/fire_fx.gd")
## The worn torch's own constants, so a brand on the dirt burns exactly like the
## one that was carried: one colour, one energy, one reach, no second tuning.
const TorchScript = preload("res://scripts/warband/torch_light.gd")
const Goods = preload("res://scripts/warband/armory_goods.gd")
const Exhibits = preload("res://scripts/warband/armory_exhibits.gd")
const Bow = preload("res://scripts/bow.gd")
const Radiance = preload("res://scripts/world/item_radiance.gd")

## Seconds a disarmed drop stays locked to the mercenary that dropped it.
const ARM_DELAY := 0.75
## The command point is normally at a body's feet. Allow a step uphill or a
## short fall; a missed probe leaves the visual at that point, not on a distant
## floor. The 46-degree limit matches the band's walkable terrain.
const STEP_UP := 0.65
const SHORT_FALL := 1.25
const FLOOR_Y := 0.69465837 # cos(46 degrees)
const SKIN := 0.002
const LOOT_TINT := Color("deb97c")
static var _palette := {}
## Surface resources and floor-local transforms only; no dormant display rigs.
static var _pieces := {}

## The catalog id this drop is worth; '' for an unbound drop.
var item_id := ""
## True when the drop is open to everyone. A disarmed drop is locked against
## `dropper_peer` alone.
var armed := true
## The peer that let the piece go; 0 for spoils nobody owns.
var dropper_peer := 0
## True once the piece has left the world, so a second collect cannot pay twice.
var collected := false
## The host's unique identity for this physical copy (never a position hash).
var drop_id := 0
var _display_name := ""
var _arm_timer: Timer = null
var _flame: MeshInstance3D
var _model_bounds := AABB()
var _rest_local := Transform3D.IDENTITY

# Shared by identical catalogue drops. This is a query shape, never a body in
# the physics world. The name, fire cards and light aren't load-bearing parts.
class Footprint:
	var hull := ConvexPolygonShape3D.new()
	var probes := PackedVector3Array([Vector3.ZERO])
	var bottom := INF

static var _footprints: Dictionary[String, Footprint] = {}

## The command/replication identity stays on the root. Only the visible piece
## is laid on the terrain. A pickup never changes catalog identity in flight.
func setup(id: String, label: String = "") -> void:
	if not item_id.is_empty() and item_id != id:
		push_error("Cannot rebind a live drop")
		return
	_display_name = label if not label.is_empty() else item_name(id)
	if not item_id.is_empty():
		return
	item_id = id
	if id == TorchScript.ITEM_ID:
		_build_torch()
	else:
		_build_model()
	Radiance.apply(self, LOOT_TINT, _palette)
	var first := true
	for part in get_children():
		if part is MeshInstance3D and part != _flame:
			var box: AABB = part.transform * part.mesh.get_aabb()
			_model_bounds = box if first else _model_bounds.merge(box)
			first = false
	_model_bounds = _model_bounds.grow(0.035) # A little purchase on a shaft, not a loot radius.

## Depth on the local player's *visible* reticle segment, in the resting
## model's frame. No collider is added to movement or combat for an item.
func aim_depth(from: Vector3, to: Vector3) -> float:
	var frame := global_transform * _rest_local
	var inv := frame.affine_inverse()
	var hit: Variant = _model_bounds.intersects_segment(inv * from, inv * to)
	return from.distance_squared_to(frame * (hit as Vector3)) if hit is Vector3 else INF

## The catalog name, falling back to the raw id for a drop whose id is unknown.
static func item_name(id: String) -> String:
	var item: Dictionary = State.ITEMS.get(id, {})
	return str(item.get("name", id))

## The catalogue's own word for what this piece is, so a drop can be drawn as a
## blade, a bow, a shield or a bundle instead of one anonymous block.
static func item_category(id: String) -> String:
	var item: Dictionary = State.ITEMS.get(id, {})
	var category := str(item.get("category", ""))
	if not category.is_empty():
		return category
	if id.begins_with("shield_"):
		return "shield"
	if id.begins_with("staff_"):
		return "staff"
	if id.begins_with("focus_") or id.begins_with("torch_"):
		return "focus"
	if id.begins_with("ring_") or id.begins_with("neck_"):
		return "jewelry"
	if id.begins_with("armor_"):
		return "armor_bundle"
	if id.begins_with("bow_"):
		return "bow"
	if id.begins_with("sword_") or id.begins_with("club_") or id.begins_with("branch_"):
		return "1h"
	if id.begins_with("dagger_"):
		return "1h"
	return "misc"

## A blade, a haft or a bundle: what a squad wants in its hands beats what it
## would only carry. The squad's own arming rule reads this, never a hard list.
static func is_weapon(id: String) -> bool:
	return item_category(id) in ["1h", "2h", "bow", "staff"]

func label_text() -> String:
	return _display_name

## Whether this drop is locked against `peer_id`. Only the dropper of a disarmed
## drop is ever refused; a second collector may always take it.
func blocked_for(peer_id: int) -> bool:
	return not armed and dropper_peer != 0 and peer_id == dropper_peer

func lock_remaining() -> float:
	if armed:
		return 0.0
	return _arm_timer.time_left if _arm_timer != null else ARM_DELAY

func mirror_lock(peer_id: int, remaining: float) -> void:
	if peer_id > 0 and remaining > 0.0:
		disarm(peer_id)
		_arm_timer.start(clampf(remaining, 0.001, ARM_DELAY))

func arm() -> void:
	armed = true
	if _arm_timer != null:
		_arm_timer.stop()

## Lock the drop against the mercenary that just let go of it. The lock is timed,
## so a dropper can take the piece back once they have walked away from it.
func disarm(peer_id: int) -> void:
	armed = false
	dropper_peer = peer_id
	if is_inside_tree():
		_start_arm_timer()

## A drop disarmed before it entered the tree (the normal spawn order) starts its
## lock the moment it lands in the world.
func _ready() -> void:
	if not armed and not collected:
		_start_arm_timer()
	# spawn() has installed the world position by the first physics tick. Do the
	# one space query batch there, also for spawns from input/network callbacks.
	set_physics_process(true)

func _physics_process(_delta: float) -> void:
	set_physics_process(false)
	if collected or item_id.is_empty():
		return
	var footprint := _footprint()
	var yaw := Basis(Vector3.UP, deg_to_rad(float(absi(item_id.hash()) % 360)))
	var pose := _rest_pose(footprint, yaw)
	_rest_local = global_transform.affine_inverse() * pose
	# Only the dressing moves. The root is still the exact position used for
	# commands, reach, take notifications and spawning a copy on another peer.
	for part in get_children():
		if part is MeshInstance3D and part != _flame:
			part.global_transform = pose * part.transform
	if _flame != null:
		_flame.global_position = pose * _flame.position
		get_node("TorchLight").global_position = _flame.global_position + Vector3.UP * 0.145

func _footprint() -> Footprint:
	if _footprints.has(item_id):
		return _footprints[item_id]
	var result := Footprint.new()
	var vertices := PackedVector3Array()
	for part in get_children():
		if not part is MeshInstance3D or part == _flame:
			continue
		var mesh: Mesh = part.mesh
		for surface in mesh.get_surface_count():
			var verts: PackedVector3Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			for vertex in verts:
				var point: Vector3 = part.transform * vertex
				vertices.append(point)
				result.bottom = minf(result.bottom, point.y)
	result.hull.margin = SKIN
	if vertices.is_empty():
		push_error("No catalog surface for " + item_id)
		result.bottom = 0.0
		return result
	result.hull.points = vertices
	# Probe the outline of the actual piece, not the corners of an enclosing
	# box (on a round shield those corners would be over empty ground).
	for i in 8:
		var direction := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 8.0)
		var tip := vertices[0]
		for vertex in vertices:
			if direction.dot(vertex) > direction.dot(tip):
				tip = vertex
		tip.y = 0.0
		if not result.probes.has(tip):
			result.probes.append(tip)
	_footprints[item_id] = result
	return result

func _rest_pose(footprint: Footprint, yaw: Basis) -> Transform3D:
	var at := global_position
	var space := get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.new()
	ray.collision_mask = 1 # World only, not the corpse, party or triggers.
	var best_height := -INF
	var pose := Transform3D(yaw, at)
	for sample in footprint.probes:
		var offset := yaw * sample
		var column := at + offset
		ray.from = column + Vector3.UP * STEP_UP
		ray.to = column + Vector3.DOWN * SHORT_FALL
		var hit := space.intersect_ray(ray)
		if hit.is_empty():
			continue
		var normal: Vector3 = hit.normal
		if normal.y < FLOOR_Y:
			continue
		var contact: Vector3 = hit.position
		# Compare planes at one XZ. Otherwise the uphill tip always wins,
		# even on one slab. Prefer the centre on a tie, the upper deck at a lip.
		var height := contact.y + normal.dot(offset) / normal.y
		if height < at.y - SHORT_FALL or height > at.y + STEP_UP:
			continue
		if height <= best_height + SKIN:
			continue
		best_height = height
		pose.basis = Basis(Quaternion(Vector3.UP, normal)) * yaw
		# Tip the silhouette about the support we actually found. Rotating a
		# stave about its unsupported centre could pull its end off the ledge.
		pose.origin = contact - pose.basis * sample
		pose.origin.y += (SKIN - footprint.bottom) / normal.y
	if best_height == -INF:
		pose.origin.y -= footprint.bottom
		return pose # No local floor: park at the announced point, with no retries.
	# A plane is enough for a slab; the short final sweep seats the *whole*
	# silhouette on ridges, seams and overhangs rather than burying its ends.
	var sweep := PhysicsShapeQueryParameters3D.new()
	sweep.shape = footprint.hull
	sweep.collision_mask = 1
	sweep.transform = pose.translated(Vector3.UP * 0.18)
	sweep.motion = Vector3.DOWN * 0.30
	var fraction := space.cast_motion(sweep)[0]
	if fraction < 1.0:
		pose.origin.y = sweep.transform.origin.y + sweep.motion.y * fraction + SKIN
	return pose

## Take the piece out of the world. Idempotent, so two loot paths racing for the
## same drop can never pay the warband twice.
func collect() -> void:
	if collected:
		return
	collected = true
	if _arm_timer != null:
		_arm_timer.stop()
	taken.emit(self)
	var host := get_parent()
	if host != null:
		host.remove_child(self)
	queue_free()

## The lock timer lives on the pickup so it dies with the drop; a coroutine
## awaiting a scene timer would outlive the node it belongs to.
func _start_arm_timer() -> void:
	if _arm_timer == null:
		_arm_timer = Timer.new()
		_arm_timer.one_shot = true
		_arm_timer.wait_time = ARM_DELAY
		_arm_timer.timeout.connect(arm)
		add_child(_arm_timer)
	_arm_timer.start()

## Cache the manufacturer's surfaces, not a pedestal or a duplicate ranger.
## Hands and armour have a +Z display face: lay it skyward and the long axis
## along X. Small goods rest on their authored base; arrows use the flight mesh.
func _build_model() -> void:
	if not _pieces.has(item_id):
		var row: Dictionary = State.ITEMS[item_id]
		var model: Node3D
		var pose := Transform3D.IDENTITY
		if row.slot in ["main", "off"]:
			model = Exhibits.build_hand(item_id, row, false)
		elif row.kind == "arrow":
			model = Bow.create_arrow_visual()
		else:
			model = Goods.build(item_id)
			if model != null and row.category != "armor":
				# The small catalog goods share an atlas with their specimen cases.
				# Keep the article itself at authored scale, not the velvet tray,
				# support pegs or the armory's display enlargement.
				var sample := model.get_child(0) as MeshInstance3D
				sample.mesh = _loose_specimen(sample.mesh, item_id)
				sample.transform = Transform3D.IDENTITY
		if model == null:
			return
		if row.slot in ["main", "off"] or row.category == "armor" \
				or item_id in ["wolf_pelt", "wolf_tooth", "wolf_paw", "ichor_vial", "healing_potion"]:
			pose.basis = Basis(Vector3.UP, -PI / 2.0) * Basis(Vector3.RIGHT, -PI / 2.0)
		var parts: Array = []
		_gather(model, pose, parts)
		model.free()
		var bounds := AABB()
		var first := true
		for part: Dictionary in parts:
			var box: AABB = part.pose * part.mesh.get_aabb()
			bounds = box if first else bounds.merge(box)
			first = false
		var foot := Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z)
		for part: Dictionary in parts:
			part.pose = (part.pose as Transform3D).translated(-foot)
		_pieces[item_id] = parts
	for part: Dictionary in _pieces[item_id]:
		var view := MeshInstance3D.new()
		view.mesh = part.mesh
		view.material_override = part.mat
		view.transform = part.pose
		add_child(view)

static func _gather(node: Node3D, parent_pose: Transform3D, parts: Array) -> void:
	var pose := parent_pose * node.transform
	if node is MeshInstance3D and node.mesh != null:
		parts.append({"mesh": node.mesh, "mat": node.material_override, "pose": pose})
	for child in node.get_children():
		if child is Node3D and child.visible:
			_gather(child, pose, parts)

## prepare_armory_goods.py packs each sculpted patch wholly inside one of 16
## material tiles. Select by that semantic field, never imported triangle order:
## the velvet and wooden case are not loot. Vessels keep their cork and copper
## (the highest case stud is at .047 m; the lowest vial fitting starts at .060).
static func _loose_specimen(mesh: Mesh, id: String) -> ArrayMesh:
	var vessel := id in ["ichor_vial", "healing_potion"]
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for face in range(0, indices.size(), 3):
		var i := indices[face]
		var tile := Vector2i(uvs[i] * 4.0)
		var field := tile.x + 4 * tile.y
		if field in [0, 1, 2] and not (vessel and field != 1 and vertices[i].y > 0.05):
			continue
		if id == "wolf_pelt" and field == 3: # The stretcher lashing.
			continue
		for j in 3:
			i = indices[face + j]
			tool.set_normal(normals[i])
			tool.set_uv(uvs[i])
			tool.add_vertex(vertices[i])
	tool.index()
	tool.generate_tangents()
	tool.set_material(mesh.surface_get_material(0))
	return tool.commit()

## A lit hand torch on the dirt. The stick lies where it fell along the drop's
## own +X, the world's flame cards stand on its head, and an omni light of the
## worn torch's exact colour, energy and reach sits over the fire. A brand does
## not go out because it left a hand: the drop is light for whoever walks past.
func _build_torch() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 907 + absi(item_id.hash()) % 97
	var mats: Dictionary = CampKit.materials()
	var batch := CampKit.Merged.new()
	var head := Vector3(0.02, 0.055, 0.0)
	# Just off the dirt at both ends, so the stick reads as lying on it.
	CampKit.add_beam(batch, Vector3(-0.44, 0.045, 0.0), head,
		0.032, mats["drift_dark"], 5, 0.028)
	# The flame rises from the head, along the world's own up, not along the
	# stick: a fire is never laid on its side.
	batch.commit(self, "TorchBrand", false)
	batch = CampKit.Merged.new()
	FireFx.flame_cards(batch, mats["flame"], rng, 0.24, 0.0)
	_flame = batch.commit(self, "TorchFlame", false)
	_flame.position = head
	var light := OmniLight3D.new()
	light.name = "TorchLight"
	light.position = Vector3(0.02, 0.20, 0.0)
	light.light_color = TorchScript.LIGHT_COLOR
	light.light_energy = TorchScript.LIGHT_ENERGY
	light.omni_range = TorchScript.LIGHT_RANGE
	light.omni_attenuation = 1.0
	light.shadow_enabled = false
	add_child(light)

