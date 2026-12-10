extends SceneTree
## Observable optical timing and lifetime of the shared reference compositions.
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
var world := Node3D.new()
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("MESH_VFX_FAIL " + why)

func run() -> void:
	root.add_child(world)
	var impact := Fx.impact(world, Vector3(2,0,3), Color("ff5b18"), 3.0, Vector3.UP, true)
	impact.set_process(false)
	var paint := impact.core.material_override as ShaderMaterial
	check(impact.core.mesh.get_aabb().size.y > 0.5, "impact core has real depth, not a card")
	check(is_zero_approx(float(paint.get_shader_parameter(&"scale_punch"))), "core begins collapsed without a singular node transform")
	check(impact.flash != null and impact.flash.visible and impact.lamp != null and impact.lamp.light_energy > 1.0,
		"first frame has a full-intensity 3D flash and grounded light")
	check((impact.lamp.global_position - impact.global_position).dot(impact.global_basis.y) >= 0.39,
		"impact light stands off the plane so it illuminates surrounding geometry")
	impact._process(0.065)
	check(impact.flash == null, "flash collapses within 0.08 seconds")
	check(float(paint.get_shader_parameter(&"scale_punch")) > 1.10, "core overshoots its held scale on the snap")
	check(impact.wave.scale.x > 1.8, "shockwave opens faster than linear travel")
	impact._process(0.15)
	check(impact.lamp == null, "world flash light is gone by 0.25 seconds")
	check(is_equal_approx(float(paint.get_shader_parameter(&"scale_punch")), 1.0), "punch settles without accumulating size")
	check(float(paint.get_shader_parameter(&"dissolve_progress")) > 0.0, "held volume enters erosion, not opacity fade")
	impact._process(0.5)
	check(is_equal_approx(float(paint.get_shader_parameter(&"dissolve_progress")), 1.0), "core fully erodes while accents decay")
	check(impact.mark != null and impact.mark.is_visible_in_tree(), "heavy supported contact leaves a brief ground mark")
	impact._process(0.5)
	check(impact.is_queued_for_deletion(), "whole impact has a finite deadline independent of GPU culling")
	await process_frame
	var wall := Fx.impact(world, Vector3.UP, Color.CYAN, 1.0, Vector3.RIGHT, true)
	check(wall.mark == null and wall.global_basis.y.dot(Vector3.RIGHT) > 0.999, "wall contact faces the wall and does not invent a floor stamp")
	wall.queue_free()
	var inside := Fx.impact(world, Vector3.ZERO, Color.CYAN, 1.0, Vector3.ZERO)
	check(inside.global_basis.is_equal_approx(Basis.IDENTITY), "inside-solid zero normal has a finite outward frame")
	inside.queue_free()
	var held := Fx.line(world, Vector3.UP, Vector3(0,1,-8), Color.CYAN, 0.2)
	Fx.seek(held, 0.8)
	check(not held.is_queued_for_deletion() and held.points[1].is_equal_approx(Vector3(0,0,-8)),
		"late reconstruction cannot expire a caller-owned held line")
	held.set_endpoints(Vector3.UP, Vector3.UP)
	check(not held.visible, "a fully clipped beam has no false length")
	held.queue_free()
	var bearer := Node3D.new()
	world.add_child(bearer)
	Fx.charge(bearer, Vector3.UP, Color.CYAN, 0.5)
	Fx.flight(bearer, Color.CYAN)
	bearer.queue_free()
	await process_frame
	await process_frame
	check(get_node_count_in_group(Fx.EMITTERS) == 0, "removing the charge/flight bearer removes its continuous emitters")
	var peak := 0
	for wave in 12:
		for i in 4: Fx.impact(world, Vector3(i,0,wave%2), Color("ff5b18"), 0.75, Vector3.UP, true)
		peak = maxi(peak, get_node_count_in_group(Fx.EMITTERS))
		check(get_node_count_in_group(Fx.LAMPS) <= Fx.MAX_LIGHTS, "overlapping bursts respect the shared light budget")
		await create_timer(0.06).timeout
	await create_timer(1.35).timeout
	check(get_node_count_in_group(Fx.EMITTERS) == 0 and get_node_count_in_group(Fx.EFFECTS) == 0,
		"repeated waves drain themselves without clearing their world")
	world.queue_free()
	await process_frame
	print("MESH_VFX_REGRESSION checks=%d failures=%d peak_emitters=%d" % [checks, failures, peak])
	quit(1 if failures else 0)
