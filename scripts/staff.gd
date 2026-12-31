extends Node3D
## Two-handed staff. The heel is at SHAFT_START; the head runs down local -Z.
## The actor seats this whole rigid mesh at the current station between its palms.

const Art = preload("res://scripts/weapon_art.gd")
const WeaponFlame = preload("res://scripts/weapon_flame.gd")
## Limits of the physical shaft, shared with the grounded carry socket.
const SHAFT_START := -0.09
const SHAFT_RADIUS := 0.030
var staff_kind := 0
var blade_length := 1.75
var contact_tip_z := 0.0
var _ember_edge_active := false
var _ember_edge: Node3D
var _ember_heel: WeaponFlame
var _ember_head: WeaponFlame

func _ready() -> void:
	_build()
	visibility_changed.connect(_sync_ember_edge)
	_sync_ember_edge()


## Presentation only: no timer, proc roll, cast or contact geometry lives here.
func set_ember_edge(active: bool) -> void:
	_ember_edge_active = active
	if is_node_ready():
		_sync_ember_edge()


func _sync_ember_edge() -> void:
	var burning := _ember_edge_active and is_visible_in_tree()
	if _ember_edge == null:
		if not burning:
			return
		_ember_edge = Node3D.new()
		_ember_edge.name = "EmberEdge"
		add_child(_ember_edge)
		_ember_heel = WeaponFlame.new()
		_ember_heel.name = "Heel"
		_ember_heel.scale = Vector3.ONE * 0.74
		_ember_heel.wick = 0.36
		_ember_heel.rotation.x = PI * 0.5
		_ember_edge.add_child(_ember_heel)
		_ember_head = WeaponFlame.new()
		_ember_head.name = "Head"
		_ember_head.wick = 0.52
		_ember_head.rotation.x = -PI * 0.5
		_ember_edge.add_child(_ember_head)
		_place_ember_edge()
	_ember_edge.visible = burning
	_ember_heel.set_active(burning)
	_ember_head.set_active(burning)


func _place_ember_edge() -> void:
	_ember_heel.position = Vector3(0.0, 0.0, SHAFT_START)
	_ember_head.position = Vector3(0.0, 0.0, contact_tip_z)


func _build() -> void:
	# Ember Edge stays separate: neither flame card may extend the shaft sweep.
	var model := get_node_or_null("Model") as MeshInstance3D
	var id := "staff_fire" if staff_kind == 0 else ("staff_bone" if staff_kind == 1 else "staff_makeshift")
	if model == null:
		model = Art.mount(self, id)
	else:
		model.mesh = Art.model(id)
	contact_tip_z = model.get_aabb().position.z
	if _ember_edge != null:
		_place_ember_edge()
		_sync_ember_edge()
