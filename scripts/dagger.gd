extends Node3D
## Each profile owns a different silhouette, including the guardless knife.
const Art := preload("res://scripts/weapon_art.gd")
const MODELS := ["dagger_iron", "dagger_ironwood", "dagger_throwing"]
var blade_length := 0.34
var dagger_kind := 0
var contact_tip_z := 0.0
var length_scale := 1.0
var _base_tip_z := -0.43
var _base_scale_z := 1.0


func _ready() -> void:
	_build()


func set_dagger_kind(kind: int) -> void:
	if kind == dagger_kind and has_node("Model"):
		return
	dagger_kind = kind
	_build()


## Uncapped blade growth (e.g. "The Liar"): stretches the blade smoothly along -Z
## out of the player's grip and thickens it into an imposing slab of steel!
func set_length_scale(mult: float) -> void:
	length_scale = maxf(1.0, mult)
	_apply_length_scale()


func _apply_length_scale() -> void:
	contact_tip_z = _base_tip_z * length_scale
	var view := get_node_or_null("Model") as Node3D
	if view == null:
		return
	view.scale.z = _base_scale_z * length_scale
	# Gently widen & thicken the steel slab sub-linearly as it grows to 50ft+
	var slab := 1.0 + log(length_scale) * 0.55 if length_scale > 1.001 else 1.0
	view.scale.x = slab
	view.scale.y = 1.0 + (slab - 1.0) * 0.65


func _build() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	var view := Art.mount(self, MODELS[clampi(dagger_kind,0,MODELS.size()-1)])
	var tip := view.get_aabb().position.z
	_base_tip_z = maxf(tip, -0.09-blade_length)
	_base_scale_z = _base_tip_z / tip
	_apply_length_scale()
