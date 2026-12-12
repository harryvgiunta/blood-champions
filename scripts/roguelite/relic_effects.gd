extends RefCounted
## Gameplay only. The host manager spends the relic before calling resolve;
## neither hit receipts nor a guest's shatter presentation resolve an effect.

const Blast = preload("res://scripts/roguelite/blood_spawn_blast.gd")
const Elements = preload("res://scripts/elements.gd")

const KEG_RADIUS := 5.5
const KEG_LIFT := 0.65
const KEG_ENEMY_DAMAGE := 35.0
const KEG_PARTY_DAMAGE := 16.0
const LIFE_RADIUS := 4.0
const LIFE_HEAL := 35.0
const WIND_RADIUS := 6.0
const WIND_STAMINA := 240.0
const CACHE_GOLD := 24


## Both endpoints are world positions already lifted off their respective floors.
## Cast from the high end: even a one-sided walkable mesh between levels must
## be tested from above. The shared blast ray sees world solids, not actors.
static func visible(director, from: Vector3, to: Vector3) -> bool:
	var stage: Node3D = director.stage
	if not is_instance_valid(stage) or not stage.is_inside_tree():
		return false
	var space := stage.get_world_3d().direct_space_state
	if from.y < to.y:
		return Blast.clear_line(space, to, from)
	return Blast.clear_line(space, from, to)


static func resolve(manager, kind: String, at: Vector3, source: int) -> void:
	var director = manager.director
	if director._client or not director.run_active:
		return
	match kind:
		"powder_keg":
			_detonate(director, at, source)
			manager.chain_kegs(at, source)
		"life_font", "wind_font":
			_pulse(director, at, kind == "life_font")
		"guild_cache":
			director._earn_gold(CACHE_GOLD, director._run_of_slot(source))
		"breach_seal":
			if director.level_cleared or not director.wave_active:
				director._status("The spent seal falls silent.", 2.0)
			elif director.summon_breach(at) == 0:
				director._status("Nothing found passage through the breach.", 2.0)


static func _reaches(director, body: Node3D, at: Vector3, radius: float) -> bool:
	if not is_instance_valid(body) or not body.is_inside_tree() or body.is_queued_for_deletion():
		return false
	if body.global_position.distance_squared_to(at) > radius * radius:
		return false
	return visible(director, at + Vector3.UP * KEG_LIFT, Blast.aim_of(body))


static func _detonate(director, at: Vector3, source: int) -> void:
	# live_mobs is a snapshot: a kill may synchronously remove its own entry.
	for mob in director.live_mobs():
		if _reaches(director, mob, at, KEG_RADIUS) and mob.alive:
			mob.take_damage(KEG_ENEMY_DAMAGE * Elements.exposure(mob, Elements.FIRE), source, false)
	for body in director._standing_bodies():
		if _reaches(director, body, at, KEG_RADIUS) and body.alive and not body.downed:
			# Environmental source: the body that broke the keg isn't immune to it.
			body.take_damage(KEG_PARTY_DAMAGE, -1, false)


static func _pulse(director, at: Vector3, life: bool) -> void:
	var radius := LIFE_RADIUS if life else WIND_RADIUS
	# Host owns *every* WarbandBody, including remote seats. Body snapshots
	# carry both pools; a second guest-side application would pay twice.
	for body in director._standing_bodies():
		if not _reaches(director, body, at, radius):
			continue
		if life:
			body.health = minf(body.max_health, body.health + LIFE_HEAL)
		else:
			body.stamina = minf(body.max_stamina, body.stamina + WIND_STAMINA)
