extends RefCounted
## Batched animated leaves and sparks. No particle simulation, lights, per-frame
## scripts or hidden gameplay RNG draws. The shader moves up to 7 m from base.
const DRIFT := preload("res://scripts/world/shaders/arena_drift.gdshader")


static func scatter(parent: Node3D, origins: PackedVector3Array, seed_value: int, sparks: bool) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ 0x44ec
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.034, 0.094) if sparks else Vector2(0.11, 0.18)
	var paint := ShaderMaterial.new()
	paint.shader = DRIFT
	paint.set_shader_parameter("sparks", sparks)
	var drops: Array[Dictionary] = []
	for origin in origins:
		for i in (32 if sparks else 4):
			var offset := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 0.6), rng.randf_range(-1, 1))
			var colour := Color("ff7934").lerp(Color("ffeaa4"), rng.randf()) if sparks else \
				Color("b57c34").lerp(Color("e5ce6a"), rng.randf())
			colour.a = rng.randf()
			var at := origin + offset * (0.39 if sparks else 2.1)
			drops.append({"transform": Transform3D(Basis.IDENTITY, at), "color": colour})
	var label := "CressetEmbers" if sparks else "Windfall"
	WorldScatter.cluster(parent, label, mesh, paint, drops)
	var stand := parent.get_node(label) as MultiMeshInstance3D
	stand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stand.extra_cull_margin = 8.0
