extends SceneTree
## Rehearse the wave's fire on the actual watcher AI, from the spawn order
## through the tell, release and wound. Only the receiving party records hits.

const DemonFireScript = preload("res://scripts/warband/demon_fire.gd")
const InfernalMirror = preload("res://scripts/roguelite/infernal_mirror.gd")
const Director = preload("res://scripts/roguelite/run_director.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const START := Vector3(0.0, 0.05, 0.0)

class Field extends Node3D:
	var bodies: Array = []
	var guards: Array = []

var world_root: Field
var director = Director.new()
var failures := 0
var checks := 0


## Every hit is recorded separately: an instant hit, a doubled tick and guest
## damage must remain distinguishable from the spell doing its proper damage.
class Target extends CharacterBody3D:
	var alive := true
	var downed := false
	var health := 100.0
	var hits: Array[float] = []
	var sources: Array[int] = []
	var attacker: Node3D

	func take_damage(amount: float, source_id: int, _headshot: bool = false) -> void:
		hits.append(amount)
		sources.append(source_id)
		health = maxf(0.0, health - amount)

	func note_attacker(who: Node3D) -> void:
		attacker = who

	func get_aim_position() -> Vector3:
		return global_position + Vector3.UP * 1.2

	func total() -> float:
		var sum := 0.0
		for hit in hits:
			sum += hit
		return sum


func _initialize() -> void:
	call_deferred("run")


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("FIRE_FAIL  ", message)


func run() -> void:
	_check_table()
	# A failed prerequisite returns from its rehearsal. Tear down that whole
	# field (including sibling effects) before moving on to the next one.
	for rehearsal in [_check_fireball, _check_wall_fireball, _check_breath, _check_embers, _check_ray,
			_check_ranked_embers, _check_stagger, _check_replica, _check_cavern_boss,
			_check_lost_quarry, _check_displaced_archer, _check_bridge_exchange]:
		world_root = Field.new()
		root.add_child(world_root)
		director.world = world_root
		_build_floor()
		await rehearsal.call()
		world_root.queue_free()
		await process_frame
	director.free()
	print("DEMON_FIRE_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)


# --- the table ------------------------------------------------------------

## Every number the kit fights on, stated once: a cast is only fair if its tell,
## its reach and its cooldown are the numbers the fight was tuned on.
func _check_table() -> void:
	var ball := DemonFireScript.spell("fireball")
	check(is_equal_approx(float(ball.get("damage", 0.0)), 18.0)
		and is_equal_approx(float(ball.get("speed", 0.0)), 12.0)
		and is_equal_approx(float(ball.get("radius", 0.0)), 1.6)
		and is_equal_approx(float(ball.get("cooldown", 0.0)), 9.0)
		and is_equal_approx(float(ball.get("windup", 0.0)), 0.7),
		"the fireball is 18 damage at 12 m/s in a 1.6 m blast, 0.7 s tell, 9 s clock")
	var breath := DemonFireScript.spell("hellfire_breath")
	check(is_equal_approx(float(breath.get("damage", 0.0)), 14.0)
		and is_equal_approx(float(breath.get("radius", 0.0)), 7.0)
		and is_equal_approx(float(breath.get("arc_degrees", 0.0)), 50.0)
		and is_equal_approx(float(breath.get("windup", 0.0)), 1.25)
		and is_equal_approx(float(breath.get("cooldown", 0.0)), 11.0),
		"hellfire is 14 damage through a 7 m 50 degree cone, 1.25 s tell, 11 s clock")
	var embers := DemonFireScript.spell("ember_rain")
	check(is_equal_approx(float(embers.get("damage", 0.0)), 6.0)
		and is_equal_approx(float(embers.get("tick", 0.0)), 0.6)
		and is_equal_approx(float(embers.get("duration", 0.0)), 3.0)
		and is_equal_approx(float(embers.get("radius", 0.0)), 2.6)
		and is_equal_approx(float(embers.get("windup", 0.0)), 1.2)
		and is_equal_approx(float(embers.get("cooldown", 0.0)), 14.0),
		"ember rain is 6 a tick every 0.6 s for 3 s in a 2.6 m patch, 1.2 s bloom, 14 s clock")
	check(int(DemonFireScript.DAMAGE_SOURCE) == 93,
		"fire is booked to the demon family, beside the watchers, the cultists and the wood")
	var ray := DemonFireScript.spell("fire_ray")
	check(str(ray.get("shape", "")) == "beam"
		and is_equal_approx(float(ray.get("damage", 0.0)), 5.0)
		and is_equal_approx(float(ray.get("tick", 0.0)), 0.2)
		and is_equal_approx(float(ray.get("duration", 0.0)), 1.2)
		and is_equal_approx(float(ray.get("radius", 0.0)), 0.55)
		and is_equal_approx(float(ray.get("windup", 0.0)), 0.85)
		and is_equal_approx(float(ray.get("cooldown", 0.0)), 11.0),
		"the caster's ray is 5 a tick every 0.2 s for 1.2 s, 0.85 s tell, 11 s clock")
	# Every row names a shape the state machine can resolve, and each answers for
	# its own reach. The three demon casts are the old shapes; the watcher caster
	# added the beam.
	for spell_id in DemonFireScript.SPELLS.keys():
		var row: Dictionary = DemonFireScript.SPELLS[spell_id]
		check(str(row.get("shape", "")) in ["projectile", "cone", "hazard", "beam"],
			"%s is one of the shapes a cast resolves" % spell_id)
		var reach := float(row.get("range", 0.0))
		check(DemonFireScript.in_range(row, reach)
			and not DemonFireScript.in_range(row, reach + 0.5),
			"%s begins inside its %.0f m and never outside it" % [spell_id, reach])


## The director gives a caster one rite *after* building its rig and orders it
## to hunt. Never manufacture a kit on a base devil or call _begin_cast by hand.
func _caster(id: String):
	var mob = director._build_watcher({"kind": "caster", "species": "hollow_warden",
		"spell": id}, START, 1.0, 1.0, 1.0, false, true)
	check(mob.fire_spells() == [id], "the wave caster carries exactly " + id)
	return mob


## Observe the decision, not just a table lookup. The chest coal and ground
## ring must be there before anything hurts, and persist into the windup.
func _windup(mob, id: String, frames: int = 30) -> bool:
	var began := await _wait_until(func() -> bool: return mob.casting(), frames)
	check(began, "%s starts inside reach (state=%s, kit=%s)" % [id, mob.state, mob.fire_spells()])
	if not began:
		return false
	var row := DemonFireScript.spell(id)
	check(mob.state == "CAST" and mob.fire_cooldown(id) >= float(row.cooldown) - 0.2,
		id + " spends its cooldown as the windup opens")
	var tell: Node3D = mob._cast_tell
	check(is_instance_valid(tell) and tell.is_visible_in_tree()
		and not tell.find_children("*", "GPUParticles3D", true, false).is_empty()
		and tell.get_node_or_null("VfxDecal") is MeshInstance3D,
		id + " warns with charged mesh particles and a ground boundary")
	for frame in floori(float(row.windup) * Engine.physics_ticks_per_second * 0.75):
		await physics_frame
	check(mob.casting() and is_instance_valid(tell), id + " holds its tell before release")
	for body in world_root.bodies:
		check(body.hits.is_empty(), id + " does no damage during the tell")
	return true


func _check_fireball() -> void:
	var target := _target(Vector3(0, 0, -24))
	var mob = _caster("fireball")
	var land := _watch_landing(mob)
	# The enemy is free to close; only the part of the approach actually
	# outside 16 m must be quiet. A spent cooldown catches a missed windup.
	for frame in 24:
		await physics_frame
	check(mob.global_position.distance_to(target.position) > 16.0
		and not mob.casting() and mob.fire_cooldown("fireball") == 0.0,
		"the quarry is seen but no fireball is spent beyond its reach")
	if not await _windup(mob, "fireball", 180):
		return
	var gap := Vector2(mob.position.x - target.position.x, mob.position.z - target.position.z).length()
	check(gap <= 16.0 and gap > 15.0, "the charge opens fire at spell range, not club range (%.2f m)" % gap)
	var impact := target.position
	var standing := _target(impact + Vector3.RIGHT * 0.6)
	var downed := _target(impact - Vector3.RIGHT * 0.6)
	mob.targets.append(standing)
	mob.targets.append(downed)
	var shield := Body.new()
	shield.authoritative = true
	world_root.add_child(shield)
	shield.configure(2, "Shield", impact + Vector3.RIGHT * 0.8)
	shield.rig.set_sword(1)
	shield.rig.set_weapon("sword")
	shield.rig.set_shield(true)
	shield.set_block(true, Vector3.BACK)
	shield.set_physics_process(false)
	var shield_hp := shield.health
	var shield_wind := shield.stamina
	mob.targets.append(shield)
	downed.downed = true
	target.position.x += 4.0
	var launched := await _wait_until(func() -> bool: return is_instance_valid(mob._cast_missile), 40)
	check(launched, "the fireball tell releases a projectile")
	if not launched:
		return
	var shot = mob._cast_missile
	var start: Vector3 = shot.global_position
	for frame in 6:
		await physics_frame
	check(is_instance_valid(shot) and is_equal_approx(shot.velocity.length(), 12.0)
		and shot.global_position.distance_to(start) > 0.8 and shot.aim.is_equal_approx(impact),
		"the projectile flies toward the original ground at 12 m/s")
	check(standing.hits.is_empty(), "no blast while the projectile is still in flight")
	check(await _wait_until(func() -> bool: return not standing.hits.is_empty(), 100),
		"the projectile reaches a bystander at maximum cast range")
	check(standing.hits == [18.0] and standing.sources == [90] and standing.attacker == mob,
		"the blast books one 18-damage watcher hit at the point aimed at")
	check(shield.health == shield_hp and shield.stamina == shield_wind - Body.Combat.SHIELD_BLOCK_STAMINA,
		"a raised shield catches the incoming fireball without shielding its neighbour")
	DemonFireScript.burn(shield.global_position, DemonFireScript.spell("ember_rain"), mob)
	check(shield.health < shield_hp, "a shield cannot turn burning ground under its wearer")
	check(target.hits.is_empty() and downed.hits.is_empty(), "the dodger and the downed body are untouched")
	_check_landing(land, impact, Vector3.UP)
	await physics_frame
	check(not is_instance_valid(shot), "the arrived fireball frees itself")


func _check_wall_fireball() -> void:
	var dummy := _target(Vector3(0, 0, -8))
	var mob = _caster("fireball")
	mob.set_meta(&"admin_practice", true)
	var land := _watch_landing(mob)
	if not await _windup(mob, "fireball"):
		return
	# Insert cover after the lock. The dummy is inside the blast radius, but on
	# the far side of the face. Its normal is neither flight-reversed nor axis-aligned.
	var wall := StaticBody3D.new()
	wall.position = Vector3(0, 1, -7)
	wall.rotation.y = deg_to_rad(31.0)
	var box := BoxShape3D.new()
	box.size = Vector3(4, 3, 0.2)
	var shape := CollisionShape3D.new()
	shape.shape = box
	wall.add_child(shape)
	world_root.add_child(wall)
	var launched := await _wait_until(func() -> bool: return is_instance_valid(mob._cast_missile), 40)
	check(launched, "the locked shot launches despite late cover")
	if not launched:
		return
	var origin: Vector3 = mob._cast_missile.global_position
	var normal := wall.global_basis.z
	var face := wall.global_position + normal * box.size.z * 0.5
	var contact: Vector3 = Plane(normal, face).intersects_segment(origin, dummy.position)
	check(await _wait_until(func() -> bool: return not land.is_empty(), 60), "fireball lands on practice cover")
	_check_landing(land, contact + normal * 0.02, normal)
	check(dummy.hits.is_empty(), "the nearby dummy behind the oblique wall takes no blast")


func _watch_landing(mob) -> Dictionary:
	var land := {}
	mob.fire_stage.connect(func(event: Dictionary) -> void:
		if event.cue == "land":
			land.merge(event)
			land.mob = str(mob.name))
	return land


func _check_landing(land: Dictionary, at: Vector3, normal: Vector3) -> void:
	check(not land.is_empty() and Vector3(land.at).distance_to(at) < 0.01
		and Vector3(land.get("normal", Vector3.ZERO)).is_equal_approx(normal),
		"land receipt preserves the solved point and outward normal")
	_check_impact_skins(world_root, at, normal)
	# A fresh receiver only has the land receipt, not the missile or its query.
	for age: float in [0.0, 0.25]:
		var guest := Node3D.new()
		world_root.add_child(guest)
		var mirror := InfernalMirror.new()
		mirror.receive(guest, land, age)
		_check_impact_skins(guest, at, normal)
		mirror.clear()
		guest.queue_free()


func _check_impact_skins(parent: Node3D, at: Vector3, normal: Vector3) -> void:
	var impact := parent.find_child("MeshImpact", true, false) as Node3D
	check(impact != null and impact.global_position.distance_to(at) < 0.01
		and impact.global_basis.y.normalized().dot(normal) > 0.9999,
		"the burst spreads across the solved contact plane (+Y out)")
	if impact != null:
		var particles := impact.find_children("*", "GPUParticles3D", true, false)
		check(not particles.is_empty() and particles.all(func(p): return p.one_shot and p.draw_pass_1 is ArrayMesh),
			"solved contact releases authored GPU accents")
		var core := impact.get_node("Core") as MeshInstance3D
		var wave := impact.get_node("Shockwave") as MeshInstance3D
		check((core.material_override as ShaderMaterial).shader == preload("res://scripts/vfx/mesh_vfx_materials.gd").VOLUME
			and (wave.material_override as ShaderMaterial).shader == preload("res://scripts/vfx/mesh_vfx_materials.gd").RING,
			"physical contact composes a churning volume and a ground-plane shockwave")


func _check_breath() -> void:
	var front := _target(Vector3(0, 0, -6))
	var mob = _caster("hellfire_breath")
	var side := _target(Vector3(4, 0, -2))
	var behind := _target(Vector3(0, 0, 3))
	mob.targets.append(side)
	mob.targets.append(behind)
	if not await _windup(mob, "hellfire_breath"):
		return
	check(await _wait_until(func() -> bool: return not mob.casting(), 40), "the cone releases")
	check(front.hits == [14.0] and side.hits.is_empty() and behind.hits.is_empty(),
		"the breath burns once down its line and nowhere beside or behind it")


func _check_embers() -> void:
	var target := _target(Vector3(0, 0, -8))
	var mob = _caster("ember_rain")
	if not await _windup(mob, "ember_rain"):
		return
	var bloomed := await _wait_until(func() -> bool: return is_instance_valid(mob._hazard), 40)
	check(bloomed, "the tell ends in a burning patch")
	if not bloomed:
		return
	var patch: Node3D = mob._hazard
	check(patch.position.is_equal_approx(target.position), "the patch blooms on the threatened ground")
	check(await _wait_until(func() -> bool: return target.hits.size() >= 3, 90),
		"the standing body takes the bloom and two more ticks")
	check(target.hits == [6.0, 6.0, 6.0], "each tick deals the patch's own six damage")
	target.position.x += 4.0
	var count := target.hits.size()
	var pool: WeakRef = weakref(patch)
	check(await _wait_until(func() -> bool: return not patch.is_physics_processing(), 150),
		"the last paid tick stops before visual erosion")
	for frame in ceili(DemonFireScript.Patch.FADE * Engine.physics_ticks_per_second * 0.5):
		await physics_frame
	var burning := patch.get_node("BurningVolume") as MeshInstance3D
	var erosion := float((burning.material_override as ShaderMaterial).get_shader_parameter(&"dissolve_progress"))
	check(erosion > 0.5 and erosion < 1.0 and target.hits.size() == count,
		"private patch paint erodes nonlinearly without booking another tick")
	check(await _wait_until(func() -> bool: return pool.get_ref() == null, 180),
		"the burning ground fades and frees itself")
	check(target.hits.size() == count, "walking clear stops every remaining tick")


func _check_ranked_embers() -> void:
	var target := _target(Vector3(0, 0, -4.6))
	var mob = _caster("ember_rain")
	mob.apply_rank(false)
	var cues := {}
	var blows: Array[Vector3] = []
	mob.fire_stage.connect(func(event: Dictionary) -> void:
		if event.cue in ["begin", "release"]:
			cues[event.cue] = Engine.get_physics_frames()
			if event.cue == "begin":
				cues.tell = event.merged({"mob": str(mob.name)})
				cues.weapon_left = mob._attack_cooldown)
	mob.attacked.connect(func(_source, amount, victim):
		if amount > 0.0 and victim == target and is_instance_valid(mob._hazard) and not mob._hazard.is_queued_for_deletion():
			blows.append(mob.global_position))
	var lit := await _wait_until(func(): return cues.has("release"), 100)
	check(lit and cues.has("begin"), "ranked watcher's ordinary spell casts on its own AI")
	if not lit or not cues.has("begin"): return
	var elapsed := float(int(cues.release) - int(cues.begin)) / Engine.physics_ticks_per_second
	check(elapsed >= 0.4 and elapsed < 0.6 and absf(elapsed - float(cues.tell.windup)) <= 1.01 / Engine.physics_ticks_per_second,
		"native ranked windup took %.3f s and publishes the same tell to peers" % elapsed)
	check(mob._attack_cooldown <= float(cues.weapon_left) + 0.001 and mob.fire_cooldown("ember_rain") > 12.5,
		"native release spends its own spell cooldown, not a fresh melee recovery")
	var guest := Node3D.new()
	world_root.add_child(guest)
	var mirror := InfernalMirror.new()
	mirror.receive(guest, cues.tell, elapsed + 0.02)
	check(guest.get_child_count() == 0, "late native begin does not paint the obsolete longer warning")
	mirror.clear()
	var planted: Vector3 = mob.global_position
	var patch: Node3D = mob._hazard
	var hit := await _wait_until(func(): return not blows.is_empty(), 175)
	check(hit and planted.distance_to(blows[0]) > 0.5 and not target.hits.is_empty() and is_instance_valid(patch)
		and patch.global_position.is_equal_approx(target.global_position),
		"ranked caster closes and lands a normal club blow during its grounded, damaging ember rain")


func _check_ray() -> void:
	# The other casting role is the bow watcher (also its faction's boss). It
	# gets only a rite that can reach its bow ring, and books it to family 91.
	var front := _target(Vector3(0, 0, -8.5))
	var spec: Dictionary = {"kind": "archer", "species": "hollow_warden", "cost": Director.BOSS_COST, "boss": true}
	spec["spell"] = "fire_ray"
	var mob = director._build_watcher(spec, START, 1.0, 1.0, 1.0, true)
	check(spec.kind == "archer" and mob.elite and mob.fire_spells() == ["fire_ray"],
		"the boss bow watcher carries the ranged rite from its wave")
	var side := _target(Vector3(3, 0, -10))
	var beyond := _target(Vector3(0, 0, -19))
	mob.targets.append(side)
	mob.targets.append(beyond)
	# The target is in the open, but the same lane would cross a wall just
	# behind it. A full-range warning would tell a sheltered player to dodge.
	var wall := StaticBody3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(6, 5, 0.2)
	var shape := CollisionShape3D.new()
	shape.shape = box
	wall.add_child(shape)
	wall.position = Vector3(0, 2, -11)
	world_root.add_child(wall)
	if not await _windup(mob, "fire_ray"):
		return
	var warning := (mob._cast_tell as Node3D).get_node_or_null("VfxDecal") as MeshInstance3D
	check(warning != null and warning.is_visible_in_tree() and _on_beam_mark(warning, front.position)
		and not _on_beam_mark(warning, side.position) and not _on_beam_mark(warning, Vector3(0, 0, -12.5)),
		"the beam warns the locked lane up to cover, not the safe flank or the ground behind the wall")
	var lit := await _wait_until(func() -> bool: return is_instance_valid(mob.cast_beam()), 40)
	check(lit, "the ray tell ends in a live beam")
	if not lit:
		return
	var beam: WeakRef = weakref(mob.cast_beam())
	check(await _wait_until(func() -> bool: return beam.get_ref() == null, 90), "the ray expires")
	check(front.hits.size() == 6 and is_equal_approx(front.total(), 30.0)
		and front.sources.all(func(source: int) -> bool: return source == 91)
		and side.hits.is_empty() and beyond.hits.is_empty(),
		"the held line pays six ticks but never burns past its reach or beside it")


func _on_beam_mark(mark: MeshInstance3D, feet: Vector3) -> bool:
	var p := mark.to_local(Vector3(feet.x, mark.global_position.y, feet.z))
	var bounds := mark.get_aabb()
	return bounds.position.x <= p.x and p.x <= bounds.end.x and bounds.position.z <= p.z and p.z <= bounds.end.z


func _check_stagger() -> void:
	var target := _target(Vector3(0, 0, -6))
	for id in DemonFireScript.RITE_POOL:
		var mob = _caster(id)
		if not await _windup(mob, id):
			return
		var tell: Node3D = mob._cast_tell
		mob.take_damage(12.0, 0) # A real nonlethal hit above the watcher's stagger threshold.
		check(mob.state == "STAGGER" and not mob.casting() and mob.fire_cooldown(id) > 0.0,
			id + " is interrupted without refunding the rite")
		# Past the release time and the stagger, with the victim still in range.
		for frame in 45:
			await physics_frame
		check(not is_instance_valid(tell) and not is_instance_valid(mob._cast_missile)
			and not is_instance_valid(mob._hazard) and not is_instance_valid(mob.cast_beam())
			and target.hits.is_empty(), id + " leaves no tell, cast effect or wound")
		mob.queue_free()
		await process_frame


func _check_replica() -> void:
	var target := _target(Vector3(0, 0, -6))
	director._spawn_replica({"name": "GuestCaster", "at": START,
		"spec": {"kind": "caster", "species": "hollow_warden", "spell": "fireball"}})
	var mob = world_root.get_node_or_null("GuestCaster")
	check(mob != null and mob.replica and mob.fire_spells() == ["fireball"],
		"the guest receives the host caster and rite")
	if mob == null:
		return
	mob.player = target
	var pose: Dictionary = mob.snapshot()
	pose.s = "CAST"
	mob.apply_snapshot(pose, 1)
	await physics_frame
	check(mob.state == "CAST" and not mob.casting(), "the guest displays the host windup without arming it")
	# Give it a target, a ready rite and the same decision state that made the
	# authority cast. A replica left in CAST forever could pass without a brain gate.
	pose.s = "CIRCLE"
	mob.apply_snapshot(pose, 2)
	for frame in 100:
		await physics_frame
	check(mob.state == "CIRCLE" and not mob.casting() and mob.fire_cooldown("fireball") == 0.0,
		"only a host decision may spend the guest caster's ready rite")
	check(not is_instance_valid(mob._cast_missile) and not is_instance_valid(mob._hazard)
		and not is_instance_valid(mob.cast_beam()) and target.hits.is_empty(),
		"the guest spawns no damaging effect and books no wound")


func _check_cavern_boss() -> void:
	var target := _target(Vector3(0, 0, -2.2))
	# Exercise the gargoyle member of the cavern boss pool, not the flying bat.
	var spec: Dictionary = Director.BOSSES["demons"][0]
	var mob = director._build_devil(spec, START, 3.1, 1.15, 1.35)
	check(spec.kind == "devil" and mob.mob_id == "gargoyle" and mob.fire_spells().is_empty(),
		"the gargoyle boss keeps its melee kit")
	var blows: Array = []
	mob.attacked.connect(func(_who, amount, victim) -> void:
		if victim == target:
			blows.append(amount))
	var landed := await _wait_until(func() -> bool: return not blows.is_empty(), 180)
	check(landed, "the cavern boss lands its melee swing")
	if landed:
		var base: Dictionary = mob.PROFILES[spec.species]
		check(is_equal_approx(float(blows[0]), float(base.damage) * 1.35),
			"the boss lands the species' blow with the wave's damage scale")


## Sight has already retired the opening hunt. Moving the quarry out of
## view must change the mob's course, even before the next director beat.
func _check_lost_quarry() -> void:
	var first := _target(Vector3(0, 0, -6))
	var mob = director._build_devil({"species": "hell_goat"}, START, 1.0, 1.0, 1.0)
	if not await _wait_until(func(): return mob._senses.seen, 45):
		check(false, "the wave goat first sees the nearby ranger")
		return
	var x: float = mob.position.x
	first.position = Vector3(x + 65.0, 0, 0)
	check(await _wait_until(func():
		return mob.position.x > x + 1.0 and mob.velocity.x > 0.9 * float(mob.profile.run_speed), 100),
		"after a sighting the goat runs at the ranger's new position, not the old sighting")
	# Downed warband bodies still have alive=true. The director must replace
	# this quarry even though the goat still has positive pursuit memory.
	first.downed = true
	var second := _target(Vector3(x - 65.0, 0, 0))
	director._mobs.append(mob)
	director._retarget_mobs()
	check(mob.player == second and await _wait_until(func():
		return mob.velocity.x < -0.9 * float(mob.profile.run_speed), 100),
		"a still-living downed quarry yields the chase to the standing party member")
	director._mobs.erase(mob)


func _check_displaced_archer() -> void:
	var ranger := _target(Vector3(0, 0, -10))
	var bow = director._build_watcher({"species": "hollow_warden"}, START, 1.0, 1.0, 1.0, true)
	if not await _wait_until(func(): return bow.shots_fired > 0, 240):
		check(false, "the wave archer first looses from its original post")
		return
	var shots: int = bow.shots_fired
	bow.global_position = Vector3(30, 0.05, 0)
	ranger.position = Vector3(30, 0, -12)
	# The ranger's head is visible above this slab. The bow-to-chest lane
	# ends below its lip, so mere sight and range aren't a firing position.
	var wall := StaticBody3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(8, 1.36, 0.2)
	var shape := CollisionShape3D.new()
	shape.shape = box
	wall.add_child(shape)
	wall.position = ranger.position + Vector3(0, 0.68, 0.55)
	world_root.add_child(wall)
	check(await _wait_until(func():
		return bow._senses.seen and bow.position.z < -1.0 and -bow.velocity.z > 0.9 * float(bow.profile.run_speed), 100) and bow.shots_fired == shots,
		"a displaced wave bow runs to clear its blocked shot instead of returning to its post")
	wall.queue_free()
	check(await _wait_until(func(): return bow.shots_fired > shots, 300),
		"the same archer looses again once the new lane is open")


## The quarry gets onto a low deck *after* the tell. Both its head and the
## planar gap are still good; neither authorizes a hit through the deck.
func _check_bridge_exchange() -> void:
	var ranger := _target(Vector3(0, 0, -1.8))
	var mob = director._build_devil(Director.BOSSES.demons[0], START, 1.0, 1.0, 1.0)
	mob.attacked.connect(func(_who, amount, victim): victim.take_damage(amount, 0))
	if not await _wait_until(func(): return mob.state == "WINDUP", 120):
		check(false, "the gargoyle commits its ordinary swing on level ground")
		return
	var deck := StaticBody3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(2.0, 0.2, 1.2)
	var shape := CollisionShape3D.new()
	shape.shape = slab
	deck.add_child(shape)
	deck.position = ranger.position + Vector3.UP * 0.9
	world_root.add_child(deck)
	ranger.position.y += 1.0
	check(await _wait_until(func(): return mob.state == "RECOVER", 120)
		and mob._senses.seen and ranger.hits.is_empty(),
		"the gargoyle spends the committed swing without hitting onto another floor")


# --- the test world -------------------------------------------------------

func _build_floor() -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var box := BoxShape3D.new()
	box.size = Vector3(400.0, 1.0, 400.0)
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position = Vector3(0.0, -0.5, 0.0)
	body.add_child(shape)
	world_root.add_child(body)


func _target(at: Vector3) -> Target:
	var body := Target.new()
	body.collision_layer = 4
	body.collision_mask = 0
	body.position = at
	world_root.add_child(body)
	world_root.bodies.append(body)
	return body


## Frame-waits until `test` answers true, at most `frames` of them.
func _wait_until(test: Callable, frames: int) -> bool:
	for frame in frames:
		if bool(test.call()):
			return true
		await physics_frame
	return false
