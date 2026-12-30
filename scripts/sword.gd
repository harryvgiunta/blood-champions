extends Node3D
## Stowed, held and flying copies share their sculpture but never their paint
## overrides. +X is the leading edge and -Z the long axis from the primary fist.
const Art := preload("res://scripts/weapon_art.gd")
const MODELS := ["sword_short", "sword_arming", "sword_great", "club_makeshift",
	"branch_heavy", "axe_makeshift", "javelin_iron", "sword_makeshift",
	"mace_iron", "mace_maul"]
const AXE_SKINS := ["hatchet_makeshift", "throwing_axe"]
var blade_length := 0.8
var sword_kind := 0
var skin := ""
var contact_tip_z := 0.0


static func skin_for(item_id: String) -> String:
	if item_id == "sword_makeshift": return "makeshift"
	return item_id if item_id in AXE_SKINS else ""


func _ready() -> void:
	_build()


func set_skin(value: String) -> void:
	if skin == value and has_node("Model"):
		return
	skin = value
	_build()


func _build() -> void:
	# A change of piece also retires its per-copy stains and overrides.
	for child in get_children():
		remove_child(child)
		child.queue_free()
	var id: String = MODELS[clampi(sword_kind, 0, MODELS.size()-1)]
	if sword_kind == 0 and skin == "makeshift":
		id = "sword_makeshift"
	elif sword_kind == 5 and skin in AXE_SKINS:
		id = skin
	var view := Art.mount(self, id)
	# Some creature rigs use a shorter fit. The hand stays at the same pivot.
	var tip := view.get_aabb().position.z
	contact_tip_z = maxf(tip, -0.09-blade_length)
	view.scale.z = contact_tip_z / tip
