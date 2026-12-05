extends RefCounted
## Blood presentation shared by the frontier, arena and delve.
##
## The project renders with the GL Compatibility backend, which does not draw
## `Decal` nodes. Ground blood is therefore a small mesh patch conformed to the
## surface by physics rays, while body and weapon blood are bone- or
## weapon-parented wet blotches. A per-scene `BloodField` owns the 60-second
## spatter lifetime, the five-minute death pools, the fade and the render
## budget. Damage authority never changes: every call here is cosmetic and safe
## to skip on a peer that did not apply the damage.

const Field = preload("res://scripts/blood_field.gd")
const Palette = preload("res://scripts/blood_palette.gd")

# --- public entry points ---------------------------------------------------

static func impact(parent: Node, at: Vector3, direction: Vector3, amount: float,
		headshot: bool = false) -> void:
	if amount <= 0.0:
		return
	var field := field_for(parent)
	if field != null:
		field.impact(at, direction, amount, headshot)

static func wound(parent: Node, rig: Node3D, at: Vector3, amount: float,
		headshot: bool = false, lethal: bool = false, scale: float = 1.0) -> void:
	if amount <= 0.0 and not lethal:
		return
	var field := field_for(parent)
	if field != null:
		field.wound(rig, at, amount, headshot, lethal, scale)

## A decapitation: the neck's fountain, with the floor around it soaked. Used
## once when a head leaves and again by the spurts that follow it.
static func arterial(parent: Node, at: Vector3, direction: Vector3,
		amount: float, scale: float = 1.0) -> void:
	if amount <= 0.0:
		return
	var field := field_for(parent)
	if field != null:
		field.arterial(at, direction, amount, scale)

## Blood from someone else landing on this body: the limb of a clawed or fanged
## attacker, with no second floor decal under it.
static func bloodied(parent: Node, rig: Node3D, at: Vector3, amount: float,
		scale: float = 1.0) -> void:
	if amount <= 0.0:
		return
	var field := field_for(parent)
	if field != null:
		field.bloodied(rig, at, amount, scale)

## A melee kill throws the victim's blood back over the killer: chest and face
## are doused, scaled by how close the blow landed. Only a real melee kill calls
## this — a distant arrow or throw leaves the shooter clean.
static func spatter_kill(attacker: Node3D, rig: Node3D, contact: Vector3,
		amount: float) -> void:
	if not is_instance_valid(attacker) or not is_instance_valid(rig) \
			or amount <= 0.0:
		return
	var field := field_for(attacker)
	if field == null:
		return
	var offset := contact - attacker.global_position
	offset.y = 0.0
	var distance := offset.length()
	var forward := offset / distance if distance > 0.001 \
		else -attacker.global_basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		forward = Vector3.FORWARD
	forward = forward.normalized()
	var reach := clampf(1.7 / maxf(distance, 0.35), 0.5, 1.0)
	var scale := 1.0
	if attacker.has_method("blood_scale"):
		scale = float(attacker.blood_scale())
	var chest: Vector3 = attacker.global_position + Vector3.UP * 1.15 \
		+ forward * 0.22
	var face: Vector3 = attacker.global_position + Vector3.UP * 1.62 \
		+ forward * 0.14
	field.bloodied(rig, chest, amount * reach, scale)
	field.bloodied(rig, face, amount * reach * 0.65, scale)

## The mob that landed the blow wears the result. A held blade takes a coating
## through `blood_weapon_anchor`; a natural weapon takes a soak on the claw,
## paw or muzzle that struck.
static func stain_attacker(attacker: Node, amount: float) -> void:
	if not is_instance_valid(attacker) or amount <= 0.0:
		return
	var scale := 1.0
	if attacker.has_method("blood_scale"):
		scale = float(attacker.blood_scale())
	if attacker.has_method("blood_weapon_anchor"):
		var weapon: Node3D = attacker.blood_weapon_anchor()
		if is_instance_valid(weapon):
			stain_weapon_node(weapon, amount, scale)
			return
	if not attacker.has_method("blood_rig") \
			or not attacker.has_method("blood_strike_point"):
		return
	var rig = attacker.blood_rig()
	if not is_instance_valid(rig):
		return
	bloodied(attacker, rig, attacker.blood_strike_point(), amount * 0.85, scale)

static func stain_weapon(rig: Node, amount: float, hand: String = "") -> void:
	if not is_instance_valid(rig) or amount <= 0.0:
		return
	if not rig.has_method("blood_weapon_anchor"):
		return
	var anchor: Node3D = rig.blood_weapon_anchor(hand)
	if not is_instance_valid(anchor):
		return
	var scale := 0.8
	if rig.has_method("blood_scale"):
		scale = float(rig.blood_scale())
	stain_weapon_node(anchor, amount, scale)

static func stain_weapon_node(anchor: Node3D, amount: float, scale: float = 1.0) -> void:
	if not is_instance_valid(anchor) or amount <= 0.0 or not anchor.is_inside_tree():
		return
	var field := field_for(anchor)
	if field != null:
		field.stain_weapon(anchor, amount, clampf(scale, 0.3, 2.5))

static func stain_projectile(node: Node3D, amount: float) -> void:
	if not is_instance_valid(node) or amount <= 0.0 or not node.is_inside_tree():
		return
	var field := field_for(node)
	if field != null:
		field.stain_projectile(node, amount)

## Finds the per-scene blood owner, creating it under the current scene root on
## the first wound. Called only from real damage events.
static func field_for(parent: Node) -> Node:
	if not is_instance_valid(parent):
		return null
	var tree := parent.get_tree()
	if tree == null:
		return null
	var root := tree.current_scene
	if root == null:
		root = tree.root
	if root == null:
		return null
	var existing := root.get_node_or_null("BloodField")
	if existing != null:
		return existing
	var field := Field.new()
	field.name = "BloodField"
	root.add_child(field)
	return field

## Prepare the small shared material palette before combat. Its mipmapped stain
## textures ship pre-baked by tools/bake_blood.gd; entry never walks their pixels.
static func prewarm() -> void:
	Palette.prepare()

