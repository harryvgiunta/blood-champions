extends RefCounted
## Presentation only. The same absolute footprint goes to both players;
## neither a moving caster nor a delayed replay can drag it over the floor.
const Fx := preload("res://scripts/vfx/mesh_vfx.gd")
const Sfx := preload("res://scripts/audio/sfx.gd")
const PAINT := preload("res://scripts/world/shaders/magma_mark.gdshader")
const FLUX := "res://assets/world/sanctuary/magma.png"
const WAKE := "magma_wake"
const POOL := "magma_pool"

static func draw(parent: Node3D, event: Dictionary, age := 0.0) -> Node3D:
	var lane: bool = event.spell == WAKE
	var life: float = event.life
	if not lane and age >= life: return null
	var radius: float = event.radius
	var reach: float = event.get("length", 0.0)
	var axis: Vector3 = event.get("forward", Vector3.FORWARD)
	var mark := MeshInstance3D.new()
	mark.name = "BrimstoneWake" if lane else "MagmaPool"
	mark.top_level = true
	var sheet := PlaneMesh.new()
	sheet.size = Vector2(radius * 2.0, reach if lane else radius * 2.0)
	mark.mesh = sheet
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ink := ShaderMaterial.new()
	ink.shader = PAINT
	ink.set_shader_parameter(&"flux", load(FLUX))
	ink.set_shader_parameter(&"length_m", reach)
	mark.material_override = ink
	parent.add_child(mark)
	mark.global_transform = Transform3D(Basis.looking_at(axis), event.at + axis * (reach * 0.5) + Vector3.UP * 0.042)
	var t := mark.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	t.tween_method(func(value: float): ink.set_shader_parameter(&"progress", value), 0.0, 1.0, life)
	# A frozen ram keeps its warning until it really charges or is interrupted.
	if not lane: t.tween_callback(mark.queue_free)
	if age > 0.0: t.custom_step(age)
	if lane:
		if age < 0.35: Sfx.play("stone_lock", event.at)
	else:
		Fx.particles(mark, "diamond_ember", Color("ff7520"), {"amount": 12, "life": 0.64,
			"radius": radius * 0.78, "size": 0.11, "speed": 1.0, "gravity": Vector3.UP * 0.7, "one_shot": false})
	return mark
