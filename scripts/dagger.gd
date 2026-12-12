extends Node3D
## Each profile owns a different silhouette, including the guardless knife.
const Art := preload("res://scripts/weapon_art.gd")
const MODELS := ["dagger_iron", "dagger_ironwood", "dagger_throwing"]
var blade_length := 0.34
var dagger_kind := 0
var contact_tip_z := 0.0


func _ready() -> void:
	_build()


func set_dagger_kind(kind: int) -> void:
	if kind == dagger_kind and has_node("Model"):
		return
	dagger_kind = kind
	_build()


func _build() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	var view := Art.mount(self, MODELS[clampi(dagger_kind,0,MODELS.size()-1)])
	var tip := view.get_aabb().position.z
	contact_tip_z = maxf(tip, -0.09-blade_length)
	view.scale.z = contact_tip_z / tip
