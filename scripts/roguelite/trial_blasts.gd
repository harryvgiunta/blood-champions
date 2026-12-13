extends RefCounted
## The director commits a place once. Both peers run the same fuse; only the
## host supplies bodies, and only the tick crossing zero can touch them.

const Blast = preload("res://scripts/roguelite/blood_spawn_blast.gd")
const ProcFx = preload("res://scripts/roguelite/proc_fx.gd")
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const Stock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
const Palette = preload("res://scripts/vfx/vfx_palette.gd")
const Sounds = preload("res://scripts/audio/sfx.gd")

const RAIN_FUSE := 1.6
const RAIN_RADIUS := 2.8
const RAIN_DAMAGE := 18.0
const DEATH_FUSE := 1.2
const DEATH_RADIUS := 2.2
const DEATH_DAMAGE := 12.0
const HEIGHT_LIMIT := 1.9
const FALL_HEIGHT := 11.0


class Tell extends Node3D:
	var rain: bool
	var left: float
	var radius: float
	var normal: Vector3
	var colour: Color
	var core: MeshInstance3D
	var sweep: MeshInstance3D

	func sample() -> void:
		# The outside edge stays put. A second ring meets it at impact.
		var progress := 1.0 - left / (RAIN_FUSE if rain else DEATH_FUSE)
		var reach := lerpf(0.14, 1.0, progress)
		sweep.scale = Vector3(reach, 1.0, reach)
		if rain:
			core.position.y = lerpf(FALL_HEIGHT, 0.42, progress)
		else:
			core.scale = Vector3.ONE * lerpf(0.38, 1.0, progress * progress)


var _active: Array[Tell] = []


static func warning(stage: Node3D, at: Vector3, rain: bool) -> Dictionary:
	# Start at the island surface even for an airborne kill. A ray from the
	# top of the fall could pick the cave roof instead of the walkable floor.
	if stage.has_method(&"floor_point"):
		var local := stage.to_local(at)
		at = stage.call(&"floor_point", Vector2(local.x, local.z))
	if not at.is_finite(): return {}
	var support := ProcFx.floor_support(stage, at)
	return {"at": support.get("position", at), "normal": support.get("normal", Vector3.UP),
		"radius": RAIN_RADIUS if rain else DEATH_RADIUS, "rain": rain,
		"left": RAIN_FUSE if rain else DEATH_FUSE}


func show(stage: Node3D, event: Dictionary, lag_seconds: float = 0.0) -> void:
	var raw_left := float(event.get("left", 0.0))
	if raw_left <= 0.0: return
	var fuse := RAIN_FUSE if bool(event.rain) else DEATH_FUSE
	var left := maxf(0.05, raw_left - maxf(0.0, lag_seconds))
	var tell := Tell.new()
	tell.rain = event.rain
	tell.left = left
	tell.radius = event.radius
	tell.normal = event.normal
	tell.colour = Palette.colour("fireball" if tell.rain else "blood_spawn")
	tell.name = "TrialRain" if tell.rain else "TrialRupture"
	tell.top_level = true
	stage.add_child(tell)
	tell.global_transform = Transform3D(Basis.IDENTITY, event.at)
	_active.append(tell)

	# Shear the rings onto the support plane without shrinking the advertised
	# horizontal radius on ramps. The shared boundary has no expiry clock.
	var pose := Transform3D(Basis.IDENTITY, tell.global_position + Vector3.UP * 0.07)
	var rim := Fx.ground(tell, pose, tell.radius, tell.colour)
	var slope := -tell.normal / tell.normal.y
	rim.basis = Basis(Vector3(1, slope.x, 0) * tell.radius, Vector3.UP * 0.3,
		Vector3(0, slope.z, 1) * tell.radius)
	tell.sweep = Stock.node(rim, "tapered_ring", rim.material_override as ShaderMaterial, "FuseSweep")
	var ink := Stock.material(tell.colour)
	ink.set_shader_parameter(&"spin", 5.0)
	ink.set_shader_parameter(&"charge_progress", 1.0)
	ink.set_shader_parameter(&"energy_strength", 1.8)
	tell.core = Stock.node(tell, "fractured_orb", ink, "FallingEmber" if tell.rain else "DeathEmber")
	tell.core.position.y = 0.62
	tell.sample()
	if tell.rain:
		# A vertical fall needs only one local ribbon, not a new path each tick.
		var head := tell.core.global_position
		Fx.line(tell.core, head + Vector3.UP * 3.6, head, Palette.colour("cinder_lance"), 0.32, 0.0, true)
		Fx.particles(tell.core, "sharp_splinter", tell.colour, {"amount": 16, "life": 0.38,
			"size": 0.16, "speed": 1.1, "spread": 35.0, "gravity": Vector3.UP, "one_shot": false})
		if raw_left >= fuse - 0.001: Sounds.rite("fireball", "cast", tell.global_position)
	elif raw_left >= fuse - 0.001:
		Sounds.brood("prime", tell.global_position)


func step(delta: float, targets: Array) -> void:
	for i in range(_active.size() - 1, -1, -1):
		var tell := _active[i]
		if not is_instance_valid(tell) or not tell.is_inside_tree() or tell.get_parent().is_queued_for_deletion():
			_active.remove_at(i)
			Fx.retire(tell)
			continue
		tell.left -= delta
		if tell.left > 0.000001:
			tell.sample()
			continue
		var at := tell.global_position
		Fx.impact(tell.get_parent(), at, tell.colour, tell.radius, tell.normal, true)
		if tell.rain: Sounds.rite("fireball", "impact", at)
		else: Sounds.brood("burst", at)
		if not targets.is_empty():
			_hit(tell, at, targets)
			if _active.is_empty(): return # A lethal hit may synchronously clear the floor.
		_active.remove_at(i)
		Fx.retire(tell)


func _hit(tell: Tell, at: Vector3, targets: Array) -> void:
	var space := tell.get_world_3d().direct_space_state
	var source := at + Vector3.UP * 0.65
	var damage := RAIN_DAMAGE if tell.rain else DEATH_DAMAGE
	for i in targets.size():
		var body: Node3D = targets[i]
		if not Blast.living(body) or targets.find(body) != i: continue
		var offset := body.global_position - at
		if absf(offset.y) > HEIGHT_LIMIT or Vector2(offset.x, offset.z).length_squared() > tell.radius * tell.radius:
			continue
		if Blast.clear_line(space, source, Blast.aim_of(body)):
			body.take_damage(damage, -1, false) # Environmental, like the field keg.
			if _active.is_empty(): return


func active() -> bool:
	return not _active.is_empty()


func clear() -> void:
	for tell in _active:
		Fx.retire(tell)
	_active.clear()


func pending() -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	for tell in _active:
		if is_instance_valid(tell) and tell.is_inside_tree() and tell.left > 0.0:
			events.append({"at": tell.global_position, "normal": tell.normal, "radius": tell.radius,
				"left": tell.left, "rain": tell.rain})
	return events
