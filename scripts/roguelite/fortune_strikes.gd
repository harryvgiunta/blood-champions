extends RefCounted
## Per-shooter physics clock. A volley keeps an aim point, not a homing lock:
## a later beat must physically meet the original body at that point again.

const Bow = preload("res://scripts/bow.gd")
const ProcFx = preload("res://scripts/roguelite/proc_fx.gd")
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const Palette = preload("res://scripts/vfx/vfx_palette.gd")
const INTERVAL := 0.12
const MISSILE_REACH := 120.0
const CONTACT_MASK := 1 | 2 | 4 | 8  # terrain, hostile bodies, party, raised shields

var pending: Array[Dictionary] = []


func clear() -> void:
	pending.clear()


func enqueue(run, request: Dictionary) -> void:
	var target = request.target
	var field: int = run.director.fortune_field(run, target)
	if field < 0 or run.is_downed() or not target is CollisionObject3D:
		return
	var aimed: Vector3 = target.get_aim_position() if target.has_method("get_aim_position") \
		else target.global_position + Vector3.UP
	pending.append({"victim": weakref(target), "field": field, "seed": run.director.run_seed,
		"aim": aimed, "style": request.style, "reach": request.reach, "damage": request.damage,
		"beats": clampi(int(request.count), 1, 3), "beat": 0, "due": INTERVAL})


func advance(run, delta: float) -> void:
	var director = run.director
	if not is_instance_valid(director) or run.is_downed() or not run.body.is_inside_tree():
		clear()
		return
	var i := 0
	while i < pending.size():
		var volley := pending[i]
		var target = volley.victim.get_ref()
		if director.fortune_field(run, target) != int(volley.field) or director.run_seed != volley.seed:
			pending.remove_at(i)
			continue
		volley.due -= delta
		if volley.due <= 0.000001:
			volley.beat += 1
			volley.due += INTERVAL
			if volley.beat == volley.beats:
				pending.remove_at(i)
			else:
				i += 1
			_strike(run, target, volley)
		else:
			i += 1


func _strike(run, target: CollisionObject3D, volley: Dictionary) -> void:
	var body: CollisionObject3D = run.body
	var stage = run.director.stage
	if not body.is_inside_tree() or not target.is_inside_tree() or body.get_world_3d() != target.get_world_3d() \
			or not stage.contains(body.global_position) or not stage.contains(target.global_position):
		return
	var start := body.global_position + Vector3.UP * 1.1
	var line: Vector3 = volley.aim - start
	if line.length_squared() < 0.0001:
		return
	# A body may evade sideways or retreat beyond the stamped aim point. A
	# closer body or shield stops the blow; it never collects a substitute hit.
	var stop := start + line.normalized() * minf(line.length() + 0.30, float(volley.reach) + 0.45)
	var ray := PhysicsRayQueryParameters3D.create(start, stop, CONTACT_MASK, [body.get_rid()])
	ray.hit_from_inside = true
	var hit := body.get_world_3d().direct_space_state.intersect_ray(ray)
	run.director.fortune_fx(volley.style, start, hit.get("position", stop), volley.beat)
	if hit.get("collider") != target:
		return
	if target.has_method("note_attacker"):
		target.note_attacker(body)
	var before := float(target.get("health"))
	if volley.style != "shaft" and volley.style != "thrown" and target.has_method("receive_melee"):
		target.receive_melee(volley.damage, body.get("slot"), body.global_position, false)
	else:
		target.take_damage(volley.damage, body.get("slot"), false)
	# Damage and its number are the receiver's. Only the kill receipt returns
	# to the shooter, never an on-hit, a new roll, a wound, or another volley.
	if is_instance_valid(target) and target.get("alive") == false:
		var paid := before - float(target.get("health"))
		if paid > 0.0:
			run.proc_hit(target, true, paid)


## Pure presentation, called locally or by the director's reliable FX event.
## Both ends are world points even if the stage is offset or the victim moved.
static func draw(stage: Node3D, style: String, start: Vector3, stop: Vector3, beat: int) -> void:
	var axis := stop - start
	if not axis.is_finite() or axis.length_squared() < 0.0001:
		return
	var direction := axis.normalized()
	var from := stop - direction * minf(2.4, axis.length())
	if style == "thrown":
		ProcFx.arc_blade(stage, from, stop, Palette.colour("proc_steel"))
	elif style == "shaft" or style in ["fireball", "cinder_lance", "bone_spear", "grave_bloom", "splinter_bolt", "orrery_seed"]:
		var spur := ProcFx.Echo.new()
		spur.name = "FortuneSpur"
		spur.start = from
		spur.stop = stop
		spur.seconds = 0.055
		stage.add_child(spur)
		spur.global_position = from
		spur.look_at(from + direction, Vector3.RIGHT if absf(direction.y) > 0.98 else Vector3.UP)
		var colour := Palette.colour("snap_shot" if style == "shaft" else style)
		if style == "shaft":
			var shaft := Bow.create_arrow_visual()
			spur.add_child(shaft)
			shaft.position.z = Bow.ARROW_LENGTH
			Fx.cast(spur, from, direction, colour)
		else:
			spur.core = Fx.flight(spur, colour, Palette.core(style))
		spur.trail = Fx.line(spur, from, from, colour, 0.12, 0.0, true)
		spur.trail.top_level = true
	else:
		# A compact, tilted edge sweeping through the contact, rather than a
		# circle at the player's feet. Keep fists short and a greatsword broad.
		var radius := 0.95 if style == "two_hand" else (0.45 if style in ["dagger", "unarmed", "shield"] else 0.72)
		var facing := Vector3(direction.x, 0.0, direction.z).normalized()
		if facing == Vector3.ZERO:
			facing = Vector3.FORWARD
		var pose := Transform3D(Basis.looking_at(facing, Vector3.UP)
			* Basis(Vector3.FORWARD, deg_to_rad(-38.0 if beat % 2 == 1 else 32.0)), stop - facing * radius)
		Fx.slash(stage, pose, Palette.colour("proc_steel"), radius)
