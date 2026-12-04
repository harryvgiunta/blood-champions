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
## A drop is a thing on the ground: a blade lies on its side, a shield lies flat,
## a bundle lies folded, and a name plate stands over it. Nothing here bobs,
## floats or turns - a piece of steel spinning on its point in the dirt was never
## what an enemy dropped, and it is the only thing a player ever had to aim at
## twice.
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

## Seconds a disarmed drop stays locked to the mercenary that dropped it.
const ARM_DELAY := 0.75
## How high the name plate floats over a piece lying on the floor.
const LABEL_HEIGHT := 0.42
const LABEL_SIZE := 42
## The command point is normally at a body's feet. Allow a step uphill or a
## short fall; a missed probe leaves the visual at that point, not on a distant
## floor. The 46-degree limit matches the band's walkable terrain.
const STEP_UP := 0.65
const SHORT_FALL := 1.25
const FLOOR_Y := 0.69465837 # cos(46 degrees)
const SKIN := 0.002
## A warm iron-gold so a drop reads as loot on dark ground.
const LOOT_ALBEDO := Color(0.78, 0.66, 0.36)
## Steel, haft and cloth, so a drop reads as the thing it is even at a glance.
const STEEL_ALBEDO := Color(0.66, 0.71, 0.73)
const HAFT_ALBEDO := Color(0.34, 0.23, 0.15)
const CLOTH_ALBEDO := Color(0.46, 0.40, 0.31)
## The wolf's salvage and the wardens' reagent: a briar hide, sun-bleached bone,
## and the flat black-green of the ichor that is still moving in its vial.
const HIDE_ALBEDO := Color(0.40, 0.31, 0.22)
const BONE_ALBEDO := Color(0.80, 0.76, 0.64)
const ICHOR_ALBEDO := Color(0.16, 0.22, 0.18)

## The catalog id this drop is worth; '' for an unbound drop.
var item_id := ""
## True when the drop is open to everyone. A disarmed drop is locked against
## `dropper_peer` alone.
var armed := true
## The peer that let the piece go; 0 for spoils nobody owns.
var dropper_peer := 0
## True once the piece has left the world, so a second collect cannot pay twice.
var collected := false
var _label: Label3D = null
var _arm_timer: Timer = null
var _flame: MeshInstance3D

# Shared by identical catalogue drops. This is a query shape, never a body in
# the physics world. The name, fire cards and light aren't load-bearing parts.
class Footprint:
	var hull := ConvexPolygonShape3D.new()
	var probes := PackedVector3Array([Vector3.ZERO])
	var bottom := INF

static var _footprints: Dictionary[String, Footprint] = {}

## Bind the catalog id and put the visible drop in place. Safe to call again:
## a second call only re-dresses the label, so a reused pickup does not build a
## second heap of geometry.
func setup(id: String, label: String = "") -> void:
	item_id = id
	if _label == null:
		_build()
	_set_label(label if not label.is_empty() else item_name(id))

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
	return "" if _label == null else _label.text

## Whether this drop is locked against `peer_id`. Only the dropper of a disarmed
## drop is ever refused; a second collector may always take it.
func blocked_for(peer_id: int) -> bool:
	return not armed and dropper_peer != 0 and peer_id == dropper_peer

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
	if collected or _label == null:
		return
	var footprint := _footprint()
	var yaw := Basis(Vector3.UP, deg_to_rad(float(absi(item_id.hash()) % 360)))
	var pose := _rest_pose(footprint, yaw)
	# Only the dressing moves. The root is still the exact position used for
	# commands, reach, take notifications and spawning a copy on another peer.
	for part in get_children():
		if part is MeshInstance3D and part != _flame:
			part.global_transform = pose * part.transform
	if _flame != null:
		_flame.global_position = pose * _flame.position
		get_node("TorchLight").global_position = _flame.global_position + Vector3.UP * 0.145
	_label.global_position = pose.origin + Vector3.UP * LABEL_HEIGHT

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

## Build in a floor-local frame. Placement fits this dressing to the world
## without changing the command point supplied by the scene.
func _build() -> void:
	var category := item_category(item_id)
	# The wolf's salvage and the wardens' ichor are drawn as themselves - a folded
	# hide, a splinter, a fang, a clawed paw, a stoppered vial - because a killing
	# field full of the same anonymous bundle says nothing about what was killed.
	# Everything else keeps the silhouette its category is drawn with.
	if not _build_salvage():
		match category:
			"1h", "2h":
				_build_blade(category == "2h")
			"bow":
				_build_bow()
			"staff":
				_build_pole()
			"shield":
				_build_shield()
			"focus":
				if item_id == TorchScript.ITEM_ID:
					_build_torch()
				else:
					_build_bundle(0.20, 0.06, 0.26)
			"jewelry":
				_build_ring()
			"armor", "armor_bundle":
				_build_bundle(0.32, 0.11, 0.26)
			_:
				_build_bundle(0.22, 0.09, 0.22)
	# Placement puts the mesh parts in their final pose without turning the root.
	# The label is the only way a drop names itself in a pile, so it always
	# billboards toward the camera and keeps a dark outline for readability.
	_label = Label3D.new()
	_label.position = Vector3(0.0, LABEL_HEIGHT, 0.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = LABEL_SIZE
	_label.outline_size = 8
	_label.modulate = LOOT_ALBEDO
	add_child(_label)

## A blade lying on its side: point along +X, grip at the -X end, a hand's width
## off the ground on its own guard.
func _build_blade(two_handed: bool) -> void:
	var length := 0.78 if two_handed else 0.50
	var half_width := 0.026 if two_handed else 0.018
	var centre_x := length * 0.5 - 0.16
	_box(Vector3(length, 0.012, half_width * 2.0),
		Vector3(centre_x, 0.012, 0.0), STEEL_ALBEDO, 0.75)
	# The cross-section of a laid blade is its width across the dirt, so the
	# guard lies flat and reads as the widest point of the piece.
	_box(Vector3(0.028, 0.012 if not two_handed else 0.020, 0.15 if two_handed else 0.11),
		Vector3(centre_x - length * 0.5 + 0.01, 0.016, 0.0), LOOT_ALBEDO, 0.65)
	_cylinder(0.021, 0.20 if two_handed else 0.15,
		Vector3(centre_x - length * 0.5 - 0.09 - (0.04 if two_handed else 0.0), 0.021, 0.0),
		HAFT_ALBEDO, 0.05)

## A bow lies curved: the belly is off the ground, the tips rest on it. Three
## short segments are enough at the distance a drop is read from.
func _build_bow() -> void:
	_box(Vector3(0.34, 0.016, 0.026), Vector3(0.0, 0.026, 0.0), HAFT_ALBEDO, 0.05)
	for side in [-1.0, 1.0]:
		var tip := MeshInstance3D.new()
		var limb := BoxMesh.new()
		limb.size = Vector3(0.30, 0.016, 0.022)
		tip.mesh = limb
		tip.material_override = _material(HAFT_ALBEDO, 0.05)
		tip.position = Vector3(side * 0.30, 0.020, 0.0)
		tip.rotation.z = side * 0.16
		add_child(tip)
	_box(Vector3(0.62, 0.004, 0.004), Vector3(0.0, 0.008, -0.012), CLOTH_ALBEDO, 0.0)

## A stave on the dirt, its own length along +X.
func _build_pole() -> void:
	_cylinder(0.020, 1.04, Vector3(0.0, 0.020, 0.0), HAFT_ALBEDO, 0.05, true)

## A shield face down on the ground: no boss, no rim standing up, nothing to
## look like a plate on a stand.
func _build_shield() -> void:
	var disc := CylinderMesh.new()
	disc.top_radius = 0.30
	disc.bottom_radius = 0.30
	disc.height = 0.045
	disc.radial_segments = 24
	disc.rings = 1
	var face := MeshInstance3D.new()
	face.mesh = disc
	face.material_override = _material(LOOT_ALBEDO, 0.55)
	face.position = Vector3(0.0, 0.023, 0.0)
	add_child(face)

## Cloth, leather and a scrap of lashing folded on the ground.
func _build_bundle(w: float, h: float, d: float) -> void:
	_box(Vector3(w, h, d), Vector3(0.0, h * 0.5, 0.0), CLOTH_ALBEDO, 0.0)
	_box(Vector3(w * 0.45, h * 0.45, d * 0.7),
		Vector3(w * 0.16, h * 1.14, 0.02), LOOT_ALBEDO, 0.3, 0.22)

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

## A ring or a bead: one small loop on the dirt.
func _build_ring() -> void:
	var ring := TorusMesh.new()
	ring.inner_radius = 0.045
	ring.outer_radius = 0.072
	ring.rings = 18
	ring.ring_segments = 8
	var band := MeshInstance3D.new()
	band.mesh = ring
	band.material_override = _material(LOOT_ALBEDO, 0.9)
	# Laid flat: the loop's own axis points at the sky, so it reads as a ring
	# lying on the ground and not as one stood up on its edge.
	band.position = Vector3(0.0, 0.016, 0.0)
	add_child(band)


## The salvage drops, one small shape each, all of them lying under the name plate
## that floats at `LABEL_HEIGHT`. False for every other id, so `_build()` falls
## through to the category silhouette.
func _build_salvage() -> bool:
	match item_id:
		"wolf_pelt":
			# A hide folded twice where it was cut free: the broad slab and the
			# fold lying across it.
			_box(Vector3(0.30, 0.032, 0.22), Vector3(0.0, 0.016, 0.0), HIDE_ALBEDO, 0.0)
			_box(Vector3(0.22, 0.030, 0.15), Vector3(0.030, 0.045, 0.010), HIDE_ALBEDO, 0.0, 0.45)
		"wolf_bone":
			# A splinter: the shank, and the knuckle it broke away from.
			_box(Vector3(0.22, 0.030, 0.046), Vector3(0.0, 0.015, 0.0), BONE_ALBEDO, 0.0, 0.30)
			_box(Vector3(0.055, 0.034, 0.075), Vector3(-0.095, 0.017, -0.030), BONE_ALBEDO, 0.0, 0.30)
		"wolf_tooth":
			# A fang on its side: root at -X, the point away from it, and a scrap
			# of the gum still on the root.
			_cone(0.026, 0.13, Vector3(0.0, 0.026, 0.0), BONE_ALBEDO, 5, -PI * 0.5)
			_box(Vector3(0.030, 0.028, 0.030), Vector3(-0.062, 0.014, 0.0), HIDE_ALBEDO, 0.0)
		"wolf_paw":
			# The pad, and three toes hooked into the dirt.
			_box(Vector3(0.105, 0.032, 0.085), Vector3(0.0, 0.016, 0.0), HIDE_ALBEDO, 0.0)
			for side in [-1.0, 0.0, 1.0]:
				_prism(Vector3(0.026, 0.024, 0.058),
					Vector3(0.070, 0.012, side * 0.030), BONE_ALBEDO, side * 0.25)
		"ichor_vial":
			_build_vial()
		_:
			return false
	return true


## The wardens' own blood, drawn off a body: a glass body lying where it rolled and
## the cork still in the neck. Six sides keep it a vial and not a bottle.
func _build_vial() -> void:
	var glass := CylinderMesh.new()
	glass.top_radius = 0.030
	glass.bottom_radius = 0.030
	glass.height = 0.15
	glass.radial_segments = 6
	glass.rings = 0
	var body_part := MeshInstance3D.new()
	body_part.mesh = glass
	body_part.material_override = _material(ICHOR_ALBEDO, 0.15)
	body_part.position = Vector3(0.0, 0.030, 0.0)
	body_part.rotation.z = PI * 0.5
	add_child(body_part)
	_box(Vector3(0.030, 0.048, 0.048), Vector3(-0.082, 0.030, 0.0), HAFT_ALBEDO, 0.0)

## A tapered piece on its own axis, then laid over by `tilt` - a fang's point, so
## a tooth is not a stick with a name plate over it.
func _cone(radius: float, length: float, at: Vector3, color: Color,
		sides: int, tilt: float) -> void:
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = radius
	cone.height = length
	cone.radial_segments = sides
	cone.rings = 0
	var part := MeshInstance3D.new()
	part.mesh = cone
	part.material_override = _material(color, 0.0)
	part.position = at
	part.rotation.z = tilt
	add_child(part)


## A wedge: eight triangles, so three toes on a paw cost less than one box each.
func _prism(size: Vector3, at: Vector3, color: Color, yaw: float) -> void:
	var wedge := PrismMesh.new()
	wedge.size = size
	var part := MeshInstance3D.new()
	part.mesh = wedge
	part.material_override = _material(color, 0.0)
	part.position = at
	part.rotation.y = yaw
	add_child(part)

func _box(size: Vector3, at: Vector3, color: Color, metallic: float,
		yaw: float = 0.0) -> void:
	var box := BoxMesh.new()
	box.size = size
	var part := MeshInstance3D.new()
	part.mesh = box
	part.material_override = _material(color, metallic)
	part.position = at
	part.rotation.y = yaw
	add_child(part)

## A shaft laid along +X (a blade's grip, a stave) or standing in its own axis.
func _cylinder(radius: float, length: float, at: Vector3, color: Color,
		metallic: float, along_x: bool = true) -> void:
	var shaft := CylinderMesh.new()
	shaft.top_radius = radius
	shaft.bottom_radius = radius
	shaft.height = length
	shaft.radial_segments = 8
	var part := MeshInstance3D.new()
	part.mesh = shaft
	part.material_override = _material(color, metallic)
	part.position = at
	if along_x:
		part.rotation.z = PI * 0.5
	add_child(part)

func _material(color: Color, metallic: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = 0.52
	# A little of the piece's own colour, so a drop in deep shade still reads as
	# loot under the lamps without glowing like a spell effect.
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 0.12
	return material

func _set_label(text: String) -> void:
	if _label != null:
		_label.text = text
