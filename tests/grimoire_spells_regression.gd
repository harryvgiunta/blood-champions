extends SceneTree
## Real native effects in an isolated physics world; no player loadout or RNG.
const Spells = preload("res://scripts/grimoire_spell.gd")
const Projectile = preload("res://scripts/spell_projectile.gd")
const Ray = preload("res://scripts/fire_ray.gd")
const Fire = preload("res://scripts/warband/demon_fire.gd")
const Rules = preload("res://scripts/ability_rules.gd")
const Shield = preload("res://scripts/shield.gd")
const Mirror = preload("res://scripts/roguelite/infernal_mirror.gd")
var field: Node3D
var failures := 0
var checks := 0

class Caster extends CharacterBody3D:
	var alive := true
	var replica := false
	var resting := false
	var dormant := false
	var targets: Array = []
	func fire_targets() -> Array:
		return targets
	func fire_damage_source() -> int:
		return 93

class Victim extends CharacterBody3D:
	var alive := true
	var downed := false
	var health := 1000.0
	var hits: Array[float] = []
	var shield_up := false
	var shield_forward := Vector3.BACK
	var blocks := 0
	var attacker: Node3D
	func get_aim_position() -> Vector3:
		return global_position + Vector3.UP
	func take_damage(amount: float, _source: int, _headshot := false) -> void:
		health -= amount
		hits.append(amount)
	func receive_ranged(amount: float, source: int, headshot: bool, _incoming: Vector3) -> void:
		take_damage(amount, source, headshot)
	func note_attacker(body: Node3D) -> void:
		attacker = body
	func block_ranged(incoming: Vector3, _source: int, _caster, _at: Vector3) -> bool:
		if shield_up and incoming.normalized().dot(shield_forward) < -0.35:
			blocks += 1
			return true
		return false

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("GRIMOIRE_SPELL_FAIL " + message)

func run() -> void:
	for rehearsal in [_native_projectiles, _beam_and_patch, _membership, _shield_and_blast,
			_cover, _ground_and_size, _mirrors, _replay_ordering, _cancellation]:
		field = Node3D.new()
		root.add_child(field)
		_box(Vector3(0, -0.5, 0), Vector3(80, 1, 80))
		await physics_frame
		await rehearsal.call()
		field.free()
		await process_frame
	print("GRIMOIRE_SPELLS_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _box(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = at
	body.collision_layer = 1
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	field.add_child(body)
	return body

func _caster() -> Caster:
	var body := Caster.new()
	body.collision_layer = 2
	field.add_child(body)
	return body

func _victim(at: Vector3) -> Victim:
	var body := Victim.new()
	body.position = at
	body.collision_layer = 4
	var collision := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.3
	shape.height = 1.8
	collision.shape = shape
	collision.position.y = 0.9
	body.add_child(collision)
	field.add_child(body)
	return body

func _spell(caster: Caster, id: String, target: Vector3, size := 0.8, power := 0.8):
	var spell := Spells.new()
	spell.configure(caster, {"book": true, "spell": id, "cast": 1,
		"at": Vector3.UP, "origin": Vector3.UP, "target": target,
		"forward": Vector3.FORWARD, "row": Spells.row(id, power, size)})
	field.add_child(spell)
	spell.set_physics_process(false)
	return spell

func _events(spell) -> Array:
	var events: Array = []
	spell.stage.connect(func(event: Dictionary) -> void: events.append(event))
	return events

func _fire(spell, origin := Vector3.UP) -> void:
	spell.begin()
	spell.release(origin)
	if is_instance_valid(spell._effect):
		spell._effect.set_physics_process(false)

func _native_projectiles() -> void:
	var caster := _caster()
	var victim := _victim(Vector3(0, 0, -4))
	caster.targets = [victim]
	await physics_frame
	for id in ["fireball", "bone_spear", "cinder_lance", "grave_bloom"]:
		victim.hits.clear()
		var spell = _spell(caster, id, victim.get_aim_position())
		var events := _events(spell)
		spell.begin()
		check(victim.hits.is_empty() and spell._effect == null, id + " tell cannot deal damage")
		spell.release(Vector3.UP)
		var shot = spell._effect
		shot.set_physics_process(false)
		check(shot is Projectile and shot.performance_id == id and shot.hostile_visuals,
			id + " uses the real native projectile and hostile school")
		shot._fly(0.4)
		var amount := 10.0 * float(Rules.by_id(id).effect.damage_scale) * 0.8
		check(victim.hits.size() == 1 and is_equal_approx(victim.hits[0], amount),
			id + " pays one native direct/area share, never both")
		check(victim.attacker == caster, id + " retains actual caster attribution")
		var contacts: Array = events.filter(func(e: Dictionary) -> bool: return e.cue == "contact")
		check(not contacts.is_empty() and contacts[0].book and contacts[0].row == spell._row \
			and int(contacts[0].revision) > 0 and contacts[0].has("flight_age"), id + " contact is self-contained")
		if int(spell._row.pierce) > 0:
			check(shot.flying and contacts[0].continues, id + " native pierce keeps flying")
		else:
			check(not shot.flying and not contacts[0].continues, id + " native explosion is terminal")
		spell.cancel()
		await process_frame

func _beam_and_patch() -> void:
	var caster := _caster()
	var victim := _victim(Vector3(0, 0, -4))
	caster.targets = [victim]
	await physics_frame
	for id in ["fire_ray", "ember_rain"]:
		victim.hits.clear()
		var spell = _spell(caster, id, victim.get_aim_position())
		_fire(spell)
		if id == "fire_ray":
			check(spell._effect is Ray, "book ray uses the native FireRay")
			spell._effect._physics_process(0.01)
			check(spell._effect.beam_origin.is_equal_approx(Vector3.UP), "ray locks the released mouth")
			var locked: Vector3 = spell._effect.beam_direction
			caster.position.x = 4.0
			spell._effect._physics_process(0.01)
			check(spell._effect.beam_direction.is_equal_approx(locked), "held ray never tracks caster movement")
		else:
			check(spell._effect is Fire.Patch, "book rain uses the native timed Patch")
			check(absf(spell._effect.global_position.y) < 0.01, "patch starts on terrain before its first burn")
		check(victim.hits.size() == 1 and is_equal_approx(victim.hits[0], float(Fire.SPELLS[id].damage) * 0.8),
			id + " books the existing hostile tick price once")
		spell.cancel()
		await process_frame

func _membership() -> void:
	var caster := _caster()
	var stranger := _victim(Vector3(0, 0, -2))
	var downed := _victim(Vector3(0, 0, -3))
	downed.downed = true
	var dead := _victim(Vector3(0, 0, -4))
	dead.alive = false
	var victim := _victim(Vector3(0, 0, -6))
	caster.targets = [downed, dead, victim]
	await physics_frame
	var spell = _spell(caster, "bone_spear", victim.get_aim_position())
	_fire(spell)
	spell._effect._fly(0.3)
	check(stranger.hits.is_empty() and downed.hits.is_empty() and dead.hits.is_empty(),
		"shared character layer never authorizes damage to strangers, downed or dead bodies")
	check(victim.hits.size() == 1 and spell._effect.pierce == 2,
		"ignored bodies consume no native pierce budget before the live party")
	spell.cancel()

func _shield_and_blast() -> void:
	var caster := _caster()
	var victim := _victim(Vector3(0, 0, -4))
	var nearby := _victim(Vector3(1.5, 0, -4))
	caster.targets = [victim, nearby]
	var board := Shield.new()
	board.bearer = victim
	field.add_child(board)
	board.position = Vector3(0, 1, -3.5)
	board.rotation.y = PI
	board.set_active(true)
	victim.shield_up = true
	await physics_frame
	var spell = _spell(caster, "fireball", victim.get_aim_position())
	_fire(spell)
	spell._effect._fly(0.3)
	check(victim.blocks == 1 and victim.hits.is_empty(), "physical frontal shield intercept is not charged again by the blast")
	check(nearby.hits.size() == 1, "shield intercept still allows blast damage to other nearby party bodies")
	spell.cancel()
	await process_frame
	board.set_active(false)
	victim.shield_forward = Vector3.FORWARD
	victim.blocks = 0
	nearby.hits.clear()
	await physics_frame
	spell = _spell(caster, "fireball", victim.get_aim_position())
	_fire(spell)
	spell._effect._fly(0.3)
	check(victim.blocks == 0 and victim.hits.size() == 1 and nearby.hits.size() == 1,
		"rear attack bypasses directional guard and direct victim is omitted from blast")
	spell.cancel()

func _cover() -> void:
	var caster := _caster()
	var victim := _victim(Vector3(0, 0, -4.7))
	caster.targets = [victim]
	_box(Vector3(0, 1.5, -4), Vector3(8, 3, 0.2))
	await physics_frame
	for id in ["fireball", "grave_bloom", "fire_ray"]:
		var spell = _spell(caster, id, victim.get_aim_position(), 1.45, 1.2)
		_fire(spell)
		if id == "fire_ray":
			spell._effect._physics_process(0.2)
		else:
			spell._effect._fly(0.5)
		check(victim.hits.is_empty(), id + " respects terrain cover outside practice too")
		spell.cancel()
		await process_frame
	var patch = _spell(caster, "ember_rain", Vector3(0, 0, -3.5), 1.45, 1.2)
	_fire(patch)
	check(victim.hits.is_empty(), "patch tests cover from its own footprint, not the caster")
	patch.cancel()

func _ground_and_size() -> void:
	var caster := _caster()
	var victim := _victim(Vector3(3.3, 0, -4))
	caster.targets = [victim]
	await physics_frame
	var normal = _spell(caster, "ember_rain", Vector3(0, 9, -4))
	_fire(normal, Vector3(0, 6, 0))
	check(normal._effect.global_position.is_equal_approx(Vector3(0, 0, -4)), "airborne book grounds the locked patch, not its mouth")
	check(victim.hits.is_empty(), "normal patch excludes bodies outside its authored scaled footprint")
	normal.cancel()
	var boss = _spell(caster, "ember_rain", Vector3(0, 9, -4), 1.45, 1.2)
	_fire(boss, Vector3(0, 6, 0))
	check(victim.hits.size() == 1 and is_equal_approx(boss._effect.spell.radius, 2.6 * 1.45),
		"boss patch pays its genuinely enlarged configured area")
	boss.cancel()
	var beam = _spell(caster, "fire_ray", Vector3(0, 1, -8), 1.45, 1.2)
	_fire(beam)
	check(is_equal_approx(beam._effect.radius, 0.55 * 1.45) \
		and is_equal_approx(beam._effect._ink.global_basis.x.length(), 1.45), "boss ray collision and visible cross section agree")
	beam.cancel()
	check(not Spells.eligible(10.0, false).has("ember_rain") and Spells.eligible(10.0, true).has("ember_rain"),
		"only supported ground makes rain eligible")
	check(not Spells.eligible(15.0, true).has("fire_ray") and Spells.eligible(15.0, true).has("bone_spear"),
		"picker respects each existing spell's reach")

func _mirrors() -> void:
	var caster := _caster()
	var victim := _victim(Vector3(0, 0, -4))
	caster.targets = [victim]
	await physics_frame
	for id in Spells.IDS:
		var host = _spell(caster, id, victim.get_aim_position(), 1.45, 1.2)
		var events := _events(host)
		_fire(host)
		var receipt: Dictionary = events[-1]
		host.cancel()
		await process_frame
		victim.hits.clear()
		var guest = Spells.mirror(field, receipt, 0.1)
		check(is_instance_valid(guest) and guest.replica and guest.spell_id == id, id + " guest uses copied configured identity")
		guest.set_physics_process(false)
		if str(receipt.row.shape) == "projectile":
			guest._effect.set_physics_process(false)
			check(guest._effect is Projectile and guest._effect.visual_only and not guest._effect.authoritative_damage,
				id + " mirror is native visual-only flight")
			check(guest._effect._skin.scale.is_equal_approx(Vector3.ONE * 1.45), id + " mirror retains boss skin scale")
			guest._effect._fly(0.4)
		else:
			check(not guest._effect is Ray and not guest._effect is Fire.Patch,
				id + " mirror is presentation-only without wound physics")
		check(victim.hits.is_empty(), id + " guest cannot book damage")
		guest.cancel()
		await process_frame
	# The newest piercing receipt is enough to reconstruct its outgoing leg.
	var host = _spell(caster, "bone_spear", victim.get_aim_position())
	var events := _events(host)
	_fire(host)
	host._effect._fly(0.2)
	var contact: Dictionary = events.filter(func(e: Dictionary) -> bool: return e.cue == "contact")[-1]
	var guest = Spells.mirror(field, contact, 0.1)
	guest.set_physics_process(false)
	guest._effect.set_physics_process(false)
	check(guest._effect.global_position.is_equal_approx(contact.resume + contact.velocity * 0.1) and not guest.tail,
		"late piercing contact seeks from reported state without a local collision solve")
	var terminal := contact.duplicate(true)
	terminal.continues = false
	terminal.revision = int(contact.revision) + 1
	guest.apply_contact(terminal, 0.2)
	check(guest.tail and guest._effect == null and is_equal_approx(guest._left, 1.0),
		"final contact stops flight and retains only the remaining native impact tail")
	check(Spells.mirror(field, terminal, Spells.IMPACT_TAIL + 0.01) == null,
		"expired late impact never resurrects a projectile or a new full-duration tail")
	guest.cancel()
	host.cancel()

func _cancellation() -> void:
	var caster := _caster()
	var victim := _victim(Vector3(0, 0, -4))
	caster.targets = [victim]
	await physics_frame
	for id in Spells.IDS:
		var spell = _spell(caster, id, victim.get_aim_position())
		var events := _events(spell)
		spell.begin()
		spell.cancel()
		spell.release(Vector3.UP)
		check(events.size() == 2 and events[-1].cue == "cancel" and events[-1].book and spell._effect == null,
			id + " cancelled windup never releases")
		await process_frame
		spell = _spell(caster, id, victim.get_aim_position())
		_fire(spell)
		victim.hits.clear()
		var effect_id: int = spell._effect.get_instance_id()
		caster.alive = false
		spell._physics_process(0.01)
		await process_frame
		check(not is_instance_id_valid(effect_id) and victim.hits.is_empty(), id + " caster death removes the owned active effect")
		caster.alive = true
	for flag in ["replica", "resting", "dormant"]:
		var spell = _spell(caster, "bone_spear", victim.get_aim_position())
		_fire(spell)
		victim.hits.clear()
		caster.set(flag, true)
		spell._effect._fly(0.3)
		check(victim.hits.is_empty(), flag + " transition disarms damage before the module's next frame")
		var effect_id: int = spell._effect.get_instance_id()
		spell._physics_process(0.01)
		await process_frame
		check(not is_instance_id_valid(effect_id), flag + " transition removes the active flight")
		caster.set(flag, false)

func _replay_ordering() -> void:
	var caster := _caster()
	var first := _victim(Vector3(0, 0, -4))
	var second := _victim(Vector3(0, 0, -8))
	caster.targets = [first, second]
	_box(Vector3(0, 1.5, -13), Vector3(8, 3, 0.2))
	await physics_frame
	var host = _spell(caster, "bone_spear", first.get_aim_position())
	var events := _events(host)
	_fire(host)
	var release: Dictionary = events[-1].merged({"mob": "ReplayBook"})
	host._effect._fly(0.2)
	var contact: Dictionary = events[-1].merged({"mob": "ReplayBook"})
	var receiver := Mirror.new()
	receiver.receive(field, contact, 0.1)
	var slot: Dictionary = receiver._mobs.ReplayBook.casts[1]
	var guest = slot.node
	guest.set_physics_process(false)
	guest._effect.set_physics_process(false)
	check(guest.replica and guest._effect.visual_only and guest._effect.global_position.is_equal_approx(contact.resume + contact.velocity * 0.1),
		"contact-before-release reconstructs the real outgoing leg, not the mouth")
	guest._effect._fly(0.05)
	var advanced: Vector3 = guest._effect.global_position
	receiver.receive(field, contact)
	receiver.receive(field, release)
	check(slot.node == guest and guest._effect.global_position.is_equal_approx(advanced),
		"duplicate contact and reordered release cannot restart or rewind a live spell")
	host._effect._fly(0.2)
	var newer: Dictionary = events[-1].merged({"mob": "ReplayBook"})
	receiver.receive(field, newer)
	check(slot.node == guest and int(slot.revision) == int(newer.revision) and guest._effect.global_position.is_equal_approx(newer.resume),
		"later piercing contacts update the same spell under their own revision")
	var health := Vector2(first.health, second.health)
	guest._effect._fly(0.2)
	check(health.is_equal_approx(Vector2(first.health, second.health)), "guest contact replay cannot wound either party body")
	host._effect._fly(0.2)
	var terminal: Dictionary = events[-1].merged({"mob": "ReplayBook"})
	check(not terminal.continues, "native wall contact ends the piercing projectile")
	receiver.receive(field, terminal)
	var ended := {"book": true, "mob": "ReplayBook", "cast": 1, "spell": "bone_spear", "cue": "end"}
	receiver.receive(field, ended)
	check(slot.node == guest and guest.tail and guest._effect == null, "natural end preserves the real terminal impact tail, not flight")
	receiver.receive(field, newer)
	receiver.receive(field, release)
	check(slot.node == guest and guest._effect == null, "old contact and release cannot resurrect a terminal spell")
	receiver.receive(field, ended.merged({"cue": "cancel"}, true))
	check(not slot.has("node") and guest.is_queued_for_deletion(), "explicit cancellation retires even the impact tail")
	receiver.receive(field, ended.merged({"cast": 2}, true))
	receiver.receive(field, terminal.merged({"cast": 2, "revision": 999}, true))
	check(not receiver._mobs.ReplayBook.casts[2].has("node"), "end-before-contact blocks late reconstruction regardless of revision")
	var other := release.merged({"cast": 3}, true)
	receiver.receive(field, other)
	var retained = receiver._mobs.ReplayBook.casts[3].node
	retained.set_physics_process(false)
	retained._effect.set_physics_process(false)
	receiver.receive(field, ended.merged({"cast": 15}, true))
	check(not retained.is_queued_for_deletion(), "dense mixed volleys cannot evict an earlier still-flying spell at the old eight-cast boundary")
	receiver.clear()
	check(retained.is_queued_for_deletion(), "field teardown retires every remaining native book mirror")
	host.cancel()
