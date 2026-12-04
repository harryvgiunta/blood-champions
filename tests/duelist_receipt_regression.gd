extends SceneTree
## A performed stroke and the shoulder left at a blink belong to the sending
## pose, even when the sign is parented to a differently oriented replica.
const Abilities = preload("res://scripts/warband/warband_abilities.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Archer = preload("res://scripts/archer.gd")
const Saber = preload("res://scripts/vfx/schools/saber_calligraphy.gd")
const Veil = preload("res://scripts/vfx/schools/veil_knives.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func run() -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	stage.rotation.y = -.35
	var replica := Archer.new()
	stage.add_child(replica)
	replica.position = Vector3(-14, 4, 1)
	replica.rotation.y = -1.4
	var sign := Abilities.SignPose.new()
	replica.add_child(sign)
	sign.set_meta(&"sign_source_rig", replica)
	sign.global_transform = Transform3D(Basis(Vector3.UP, 1.17), Vector3(972, 15, -318))
	var heading := -sign.global_basis.z
	var grip := sign.to_global(Vector3(.04, 1.27, -.40))
	var definition := Rules.by_id("double_slash")
	for beat in 2:
		var direction := -1.0 if beat == 0 else 1.0
		var tip := sign.to_global(Vector3(.41 * direction, 1.27 + .24 * direction, -.91))
		sign.event = {"right": [grip, tip]}
		Saber.cue(stage, sign, definition, "arc", beat, heading, Vector3.INF)
		var mark := stage.get_child(-1) as MeshInstance3D
		var mat := mark.material_override as ShaderMaterial
		var a: Vector3 = mat.get_shader_parameter(&"start")
		var b: Vector3 = mat.get_shader_parameter(&"finish")
		check((b.x - a.x) * direction > .2, "Cross-body pass reversed its received stroke")
		check(mark.to_global(b).distance_to(grip.lerp(tip,.79)) < .002, "Pressure front missed the sampled steel")

	sign.event = {} # no right blade in this receipt; base == tip == sampled foot
	var frame := Veil._weapon_frame(sign, Vector3.ZERO)
	check(frame.is_finite() and frame.basis.determinant() > .99 and frame.origin.distance_to(sign.global_position) > .8, "Degenerate blade lost its fallback grip or frame")
	var joints: Dictionary = replica.get_joint_positions()
	var shoulder_mid: Vector3 = (joints.left_shoulder + joints.right_shoulder) * .5
	Veil.cue(stage, sign, Rules.by_id("backstab"), "reentry", 0, heading, Vector3.INF)
	var cowl := stage.get_child(-1) as MeshInstance3D
	check(cowl.global_position.distance_to(sign.to_global(replica.to_local(shoulder_mid))) < .002, "Blink fitting drifted to the delayed replica")
	var gravity: Vector3 = (cowl.material_override as ShaderMaterial).get_shader_parameter(&"fall_dir")
	check((cowl.global_basis * gravity).distance_to(Vector3.DOWN) < .001, "Hem sag is not world-down")
	print("DUELIST_RECEIPT_REGRESSION failures=", failures)
	quit(1 if failures else 0)
