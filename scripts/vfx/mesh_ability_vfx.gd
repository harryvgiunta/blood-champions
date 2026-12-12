extends RefCounted
## Catalog choreography over shared Blender volumes. Only the owner books hits.
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const Stock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
const Palette = preload("res://scripts/vfx/vfx_palette.gd")
const Frames = preload("res://scripts/vfx/action_socket.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Ribbon = preload("res://scripts/vfx/flight_ribbon.gd")
const Spells = preload("res://scripts/vfx/spell_signatures.gd")
const ACTIVE := &"action_impressions"
const MOVERS := ["charge", "dash", "shield_charge", "silk_reprise", "lunge_thrust", "needle_rush"]
const EARTH := ["ground_breaker", "fault_stamp", "meridian_fall", "greatsword_overhead"]
const POINTS := ["quick_stab", "knife_work", "needle_rush", "backstab", "lunge_thrust", "moth_stitch", "reedwake", "viper_fangs"]
const EVENTS := ["load", "wind", "dash", "shot", "volley", "arc", "wave", "ring", "stab", "blink",
	"reentry", "ward", "cast", "beam", "impact", "pass", "hit", "step", "brake", "heel", "complete", "descent", "land", "interrupt"]

class Framed extends Node3D:
	var rig: Node3D
	var id: String
	var anchor: String
	var heading: Vector3
	var aim: Vector3
	var effect: Node3D
	var context := {}

	func _process(_delta: float) -> void:
		if not is_instance_valid(rig) or not rig.is_visible_in_tree() or not is_instance_valid(effect):
			queue_free()
			return
		context.erase(&"joints")
		var pose := Frames.socket(rig, id, anchor, heading, aim, Vector3.INF, context)
		if not pose.origin.is_finite():
			queue_free()
			return
		global_transform = pose.orthonormalized()

class Movement extends Node3D:
	var rig: Node3D
	var trail: Ribbon.Streak
	var age := 0.0
	var previous := Vector3.ZERO
	func _process(delta: float) -> void:
		if not is_instance_valid(rig) or not rig.is_visible_in_tree():
			queue_free()
			return
		age += delta
		var at := rig.global_position + Vector3.UP * 0.75
		if is_instance_valid(trail):
			if at.distance_squared_to(previous) > 4.0: trail.clear_history()
			trail.sample(at, age)
		previous = at
		global_position = at
	func _exit_tree() -> void:
		if is_instance_valid(trail): trail.finish()

static func supports(id: String) -> bool:
	return not Rules.by_id(id).is_empty() or id in ["bandage", "healing_potion", "greatsword_overhead"]

static func colour(id: String) -> Color:
	return Palette.colour(id)

static func has_event(id: String, event: String) -> bool:
	return supports(id) and event in EVENTS

static func stamp(node: Node3D, id: String, event: String, index := 0) -> Node3D:
	node.add_to_group(ACTIVE)
	node.set_meta(&"ability_id", id)
	node.set_meta(&"ability_event", event)
	node.set_meta(&"ability_index", index)
	return node

static func _charge(parent: Node3D, rig: Node3D, id: String, heading: Vector3, aim: Vector3, clock) -> void:
	var definition := Rules.by_id(id)
	var elapsed := 0.0
	if clock != null and is_instance_valid(clock.runner): elapsed = float(clock.runner.elapsed)
	elif rig.has_method(&"ability_progress"): elapsed = float(rig.get("_phase_time"))
	var end := 0.0
	for cue: Dictionary in definition.get("cues", []):
		if str(cue.cue) not in ["wind", "dash"]:
			end = float(cue.at)
			break
	if clock != null and clock.medicine_length > 0.0: end = clock.medicine_length
	if id == "greatsword_overhead": end = float(rig.chop_flight_window().x)
	var seconds := end - elapsed
	if seconds <= 0.0: return
	var family := Rules.type_of(definition)
	var anchor := "hand" if family == Rules.TYPE_STAFF else "blade"
	if family == Rules.TYPE_SHIELD: anchor = "shield"
	elif id in ["bandage", "healing_potion"]: anchor = "left_hand" if id == "bandage" else "hand"
	elif family in [Rules.TYPE_ANY, Rules.TYPE_UNARMED] or id == "backstab": anchor = "chest"
	if id in Spells.WARDS: anchor = "chest"
	elif id in Spells.STAFF or definition.get("effect", {}).get("kind") == "projectile": anchor = "staff"
	var pose := Frames.socket(rig, id, anchor, heading, aim, Vector3.INF, {})
	if not pose.origin.is_finite(): return
	var mount := Framed.new()
	mount.name = "MeshAbilityGather"
	mount.rig = Frames.live(rig)
	mount.id = id
	mount.anchor = anchor
	mount.heading = heading
	mount.aim = aim
	mount.process_priority = 3
	parent.add_child(mount)
	mount.global_transform = pose.orthonormalized()
	if id in Spells.STAFF or id in Spells.WARDS:
		mount.effect = Spells.cast(mount, id, pose, seconds)
	else:
		mount.effect = Fx.charge(mount, pose.origin, colour(id), seconds, Palette.core(id))
	stamp(mount, id, "load")
	if clock != null: clock.load_pieces.append(mount)
	var effect: Dictionary = definition.get("effect", {})
	if str(effect.get("kind", "")) == "melee_ring" or id in EARTH:
		var ground := Frames.ground(rig, rig.global_position + Vector3.UP * 0.05, heading)
		if ground.origin.is_finite():
			var warning := Fx.ground(parent, ground, float(effect.get("radius", 1.4)), colour(id), seconds)
			stamp(warning, id, "load")
			if clock != null: clock.load_pieces.append(warning)

static func _movement(parent: Node3D, rig: Node3D, id: String, heading: Vector3, clock) -> void:
	if clock == null: return
	var mount := Movement.new()
	mount.rig = Frames.live(rig)
	mount.name = "MeshMovementWake"
	parent.add_child(mount)
	mount.global_transform = Transform3D(Frames.axis(heading), rig.global_position + Vector3.UP * 0.75)
	mount.previous = mount.global_position
	var core := Fx.flight(mount, colour(id), "spiral_bolt")
	core.scale = Vector3(0.45, 0.45, 0.8)
	mount.trail = Ribbon.take(parent, colour(id), Color.BLACK, Ribbon.Style.SPELL, 0, id)
	stamp(mount, id, "dash")
	clock.motion_pieces.append(mount)

static func _earth(parent: Node3D, rig: Node3D, id: String, heading: Vector3, aim: Vector3,
		origin: Vector3, ctx: Dictionary, index: int) -> void:
	var support := Frames.socket(rig, id, "support", heading, aim, origin, ctx)
	if not support.origin.is_finite(): return
	var radius := float(Rules.by_id(id).get("effect", {}).get("radius", 1.4))
	var impact := Fx.impact(parent, support.origin, colour(id), radius, support.basis.y, true)
	impact.core.scale.y *= 0.55
	var centre := Frames.ground(rig, rig.global_position + Vector3.UP * 0.05, heading)
	if centre.origin.is_finite(): impact.wave.global_position = centre.origin + centre.basis.y * 0.045
	stamp(impact, id, "impact", index)

static func beat(parent: Node3D, rig: Node3D, id: String, event: String, heading: Vector3,
		aim: Vector3, origin: Vector3, clock, index := 0, ctx := {}) -> void:
	if event == "load":
		_charge(parent, rig, id, heading, aim, clock)
		return
	if event == "wind": return # The live gather owns anticipation until the actual release.
	if event == "dash" and id in MOVERS:
		_movement(parent, rig, id, heading, clock)
		return
	if event in ["impact", "land"] and id in EARTH:
		_earth(parent, rig, id, heading, aim, origin, ctx, index)
		return
	if event in ["step", "heel", "brake"]:
		var foot := Frames.socket(rig, id, "boot", heading, aim, origin, ctx)
		if foot.origin.is_finite():
			stamp(Fx.impact(parent, foot.origin, colour(id), 0.4 if event == "step" else 0.65, foot.basis.y, true), id, event, index)
		return
	var definition := Rules.by_id(id)
	var family := Rules.type_of(definition)
	var pigment := colour(id)
	if id in Spells.STAFF or id in Spells.WARDS:
		var spell_anchor := "chest" if id in Spells.WARDS else "staff"
		var socket := Frames.socket(rig, id, spell_anchor, heading, aim, origin, ctx)
		if socket.origin.is_finite():
			stamp(Spells.cast(parent, id, socket, 0.0, event == "interrupt"), id, event, index)
		return
	if family in [Rules.TYPE_STAFF, Rules.TYPE_BOW] or event in ["ward", "complete"]:
		var anchor := "nock" if family == Rules.TYPE_BOW else "staff"
		if event == "ward": anchor = "chest"
		elif event == "complete": anchor = "left_hand" if id == "bandage" else "head"
		var muzzle := Frames.socket(rig, id, anchor, heading, aim, origin, ctx)
		if not muzzle.origin.is_finite(): return
		var release := Fx.cast(parent, muzzle.origin, -muzzle.basis.z, pigment)
		if event == "interrupt":
			release.core.mesh = Stock.mesh("twisted_funnel")
			release.age = 0.13 # Start in decay, not another firing punch.
		elif id in ["thorn_lance", "sporeburst", "frost_shard", "winter_star", "sun_cinder", "blood_needle", "rime_fan", "briar_volley"]:
			release.core.mesh = Stock.mesh(Palette.core(id))
		elif event in ["ward", "complete"]:
			release.core.mesh = Stock.mesh(Palette.core(id))
			release.core.scale = Vector3.ONE * 0.45
		stamp(release, id, event, index)
		return
	if event in ["blink", "reentry"]:
		var at := Frames.socket(rig, id, "chest", heading, aim, origin, ctx).origin
		var portal := Fx.cast(parent, at, heading, pigment)
		portal.core.mesh = Stock.mesh("warped_torus")
		portal.core.rotation.x = PI * 0.5
		portal.core.scale = Vector3.ONE * 0.65
		stamp(portal, id, event, index)
		return
	if id in ["shield_slam", "cinder_guard", "glacier_crash"] and event == "ring":
		_earth(parent, rig, id, heading, aim, origin, ctx, index)
	var anchor := "edge"
	if family == Rules.TYPE_SHIELD: anchor = "rim_aim"
	elif id == "crosscut" and index > 0: anchor = "crossing"
	elif id == "three_strike" and index == 1: anchor = "left_edge"
	var frame := Frames.socket(rig, id, anchor, heading, aim, origin, ctx)
	if not frame.origin.is_finite(): return
	if id in POINTS:
		var blade := Frames.weapon(rig, "right", heading)
		var thrust := Fx.cast(parent, blade.origin, -blade.basis.z, pigment)
		thrust.core.mesh = Stock.mesh("energy_spike")
		thrust.core.scale = Vector3(0.22, 0.22, blade.basis.z.length())
		thrust.core.position.z = -blade.basis.z.length() * 0.5
		thrust.flash.position.z = -blade.basis.z.length()
		stamp(thrust, id, event, index)
		if id == "moth_stitch" and index > 0:
			var stitch := Frames.socket(rig, id, "stitch", heading, aim, origin, ctx)
			if stitch.origin.is_finite():
				stamp(Fx.line(parent, stitch.origin - stitch.basis.z, stitch.origin, pigment, 0.07, 0.3, true), id, event, index)
		return
	var tilt := (-0.65 if index % 2 == 0 else 0.65)
	if id in EARTH or id in ["heavy_swing", "executioner", "amber_hew", "glacier_crash"]: tilt = PI * 0.5
	if id == "spin_slash": tilt = 0.0
	frame.basis *= Basis(Vector3.FORWARD, tilt)
	var blade := Frames.weapon(rig, "right", heading)
	var cut := Fx.slash(parent, frame, pigment, clampf(blade.basis.z.length() * 0.7, 0.45, 1.4))
	if id == "spin_slash":
		cut.core.scale = Vector3.ONE * float(definition.effect.radius) * 0.75
		cut.sweep = TAU
	elif id == "wide_sweep": cut.sweep = PI
	elif id == "searing_arc": cut.sweep = deg_to_rad(160.0)
	elif family == Rules.TYPE_SHIELD:
		cut.core.mesh = Stock.mesh("warped_torus")
		cut.core.scale = Vector3.ONE * 0.65
		cut.core.rotation.x = PI * 0.5
	stamp(cut, id, event, index)

static func contact(parent: Node3D, id: String, at: Vector3, outward: Vector3,
		radius: float, continues: bool, terrain: bool, index := 0, event := "") -> void:
	if id in Spells.STAFF:
		stamp(Spells.contact(parent, id, at, outward, radius, continues, terrain), id,
			event if not event.is_empty() else ("pass" if continues else "impact"), index)
		return
	var impact := Fx.impact(parent, at, colour(id), 0.45 if continues else maxf(0.55, radius), outward, terrain and not continues)
	stamp(impact, id, event if not event.is_empty() else ("pass" if continues else "impact"), index)
