extends Node3D
## One owned field, one continuous emitter, one expiry clock. Ground surfaces
## require support; the booked radius and damage centre are never resampled.
const Stock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const FADE := 0.45
var _colour := Color(0.62, 0.89, 0.72)
var _radius := 3.0
var _seconds := 3.0
var _elapsed := 0.0
var _core: MeshInstance3D
var _ring: Fx.Boundary
var _disc: MeshInstance3D
var emitters: Array[GPUParticles3D] = []


func configure(colour: Color, radius: float, seconds: float) -> void:
	_colour = colour
	_radius = maxf(radius, 0.01)
	_seconds = maxf(seconds, 0.01)


func _ready() -> void:
	name = "ProcAura"
	add_to_group(Fx.EFFECTS)
	_core = Stock.node(self, "warped_torus", Stock.material(_colour), "FieldVolume")
	_core.scale = Vector3(_radius * 0.9, 0.4, _radius * 0.9)
	(_core.material_override as ShaderMaterial).set_shader_parameter(&"spin", -0.32)
	var ray := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 0.3,
		global_position + Vector3.DOWN * 6.0, 1)
	var support := get_world_3d().direct_space_state.intersect_ray(ray)
	if not support.is_empty() and (support.normal as Vector3).y >= 0.5:
		var normal: Vector3 = support.normal
		var pose := Transform3D(Basis(Quaternion(Vector3.UP, normal)), support.position + normal * 0.035)
		_ring = Fx.ground(self, pose, _radius, _colour)
		emitters.append(_ring.motes)
		var paint := Stock.material(_colour, Stock.RING)
		paint.set_shader_parameter(&"inner_radius", 0.0)
		paint.set_shader_parameter(&"ground_stamp", true)
		_disc = Stock.node(self, "rune_disc", paint, "SupportedRunes")
		_disc.global_transform = pose
		_disc.scale *= Vector3.ONE * _radius * 0.78
	var motes := Fx.particles(self, "diamond_ember", _colour, {"amount": 16,
		"size": 0.12, "radius": _radius * 0.85, "ring": true, "speed": 0.8,
		"gravity": Vector3.UP * 0.2, "one_shot": false, "life": 0.65})
	emitters.append(motes)
	Fx.cast(self, global_position, Vector3.UP, _colour)
	_process(0.0)


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= _seconds:
		queue_free()
		return
	var tail := minf(FADE, _seconds * 0.4)
	var erosion := Fx.Timing.out_expo((_elapsed - (_seconds - tail)) / tail)
	var punch := Fx.Timing.punch(_elapsed / minf(_seconds, 0.65))
	var paint := _core.material_override as ShaderMaterial
	paint.set_shader_parameter(&"scale_punch", punch)
	paint.set_shader_parameter(&"dissolve_progress", erosion)
	if _ring != null:
		(_ring.material_override as ShaderMaterial).set_shader_parameter(&"dissolve_progress", erosion)
	if _disc != null:
		(_disc.material_override as ShaderMaterial).set_shader_parameter(&"dissolve_progress", erosion)
	for emitter in emitters:
		emitter.amount_ratio = 1.0 - erosion
		if _elapsed >= _seconds - minf(emitter.lifetime, _seconds * 0.4):
			emitter.emitting = false
