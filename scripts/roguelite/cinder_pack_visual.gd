extends "res://scripts/roguelite/wildkin_visual.gd"
## The pack devil's seven authored clips, including the left-hand bow hold
## and right-hand draw in Cinder_Shoot. Weapons are the original catalogue
## models in the sizes worn by this skeleton, not ranger skins.

const CINDER_SCENE := "res://assets/characters/devils/ironwood_cinder_devil.glb"
const CINDER_DATA := {"idle":"Cinder_Idle", "walk":"Cinder_Walk", "run":"Cinder_Run",
	"attack":"Cinder_Attack", "hit":"Cinder_Hit", "death":"Cinder_Death",
	"attacks":{"bow":{"clip":"Cinder_Shoot", "duration":0.55, "impact":0.30}},
	"impact":0.38, "duration":0.80, "walk_speed":1.30, "run_speed":4.20,
	"run_threshold":1.60, "walk_stride":0.78, "run_stride":1.62, "organic":true,
	"head_offset":Vector3(0.0, 0.04, -0.10), "head_radius":0.26, "head_half":0.16}

var bow_pitch := 0.0
var loosed := false


func _scenes() -> Dictionary:
	return {"cinder_devil": CINDER_SCENE}


func _data_table() -> Dictionary:
	return {"cinder_devil": CINDER_DATA}


func _tune_materials() -> void:
	super()
	for material in _paint:
		if material.resource_name.begins_with("Cinder_Ember"):
			material.emission_energy_multiplier = 3.4
		elif material.resource_name.begins_with("Cinder_Char"):
			material.emission_energy_multiplier = 2.0


func _weapon_node(kind: String, index: int) -> Node3D:
	var piece = super(kind, index)
	match kind:
		"sword":
			piece.blade_length = 0.68
			piece.position.z = -0.05
		"dagger":
			piece.blade_length = 0.34
			piece.position.z = -0.04
		"bow":
			piece.bow_length = 1.0
	return piece


func _hand(kind: String) -> Node3D:
	var grip := super(kind)
	_hold.bone_name = "hand_l" if kind == "bow" else "hand_r"
	return grip


func weapon_anchor() -> Node3D:
	return _held if is_instance_valid(_held) and _held.visible and not _held is Bow else null


func bow_origin() -> Vector3:
	# Attachment notifications can lag a manual physics-clock seek. Compose
	# the socket from the pose we just sampled and the bow's actual arrow tip.
	var bow := _held as Bow
	var fist := _skeleton.global_transform * _skeleton.get_bone_global_pose(_hold.bone_idx)
	return fist * _grip.transform * bow.transform * bow.to_local(bow.get_arrow_origin())


func loose() -> void:
	loosed = true
	var bow := _held as Bow
	bow.set_arrow_visible(false)
	bow.set_draw(0.0)


func set_combat(state: String, time: float) -> void:
	if state == "WINDUP":
		loosed = false
	super(state, time)
	if not _held is Bow or _dead:
		return
	var bow := _held as Bow
	var drawing := _clip == "Cinder_Shoot" and state in ["WINDUP", "STRIKE"] and not loosed
	bow.set_arrow_visible(drawing)
	bow.set_draw(clampf(_player.current_animation_position / 0.30, 0.0, 1.0) if drawing else 0.0)
	if _clip == "Cinder_Shoot":
		# Leave the authored draw hand alone. The socket follows the support
		# fist's position; aim the bow's own -Z down the committed shot lane.
		var hand_frame := _skeleton.global_basis * _skeleton.get_bone_global_pose(_hold.bone_idx).basis
		var line := global_basis.orthonormalized() * Basis(Vector3.RIGHT, bow_pitch)
		_grip.basis = hand_frame.orthonormalized().inverse() * line
	else:
		_grip.basis = Basis.IDENTITY
