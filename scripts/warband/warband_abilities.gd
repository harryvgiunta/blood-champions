class_name WarbandAbilities
extends Node
## The scene half of the item skills: turns one body's ability cues into
## arrows, spells, blinks and blade beats.
##
## `AbilityRunner` owns *when* a skill fires; the scene owns *what a beat does*.
## The warband therefore has exactly one of these for the whole possession
## campaign, playing the part `main.gd` plays for the frontier: `setup()` keeps
## the world it spawns into, `bind_body()` wires one spawned `ArenaActor` once,
## and every cue is resolved from that body's own active definition, so a looted
## weapon changes the effect without a second ability table.
##
## Only the authoritative, standing body acts. A replica learns its ability from
## the wire and must never spawn a second arrow for the same beat.

const AbilityRules = preload("res://scripts/ability_rules.gd")
const Boys = preload("res://scripts/skills/the_boys.gd")
const Raised = preload("res://scripts/skills/raised_skeletons.gd")
const Elements = preload("res://scripts/elements.gd")
const AbilityFx = preload("res://scripts/ability_fx.gd")
const AbilitySignatures = preload("res://scripts/ability_signatures.gd")
const ActionInk = preload("res://scripts/vfx/action_ink.gd")
const StaffInk = preload("res://scripts/staff_ink.gd")
const EnemyAbilityVfx = preload("res://scripts/vfx/enemy_ability_vfx.gd")
const Sounds = preload("res://scripts/audio/sfx.gd")
const Archer = preload("res://scripts/archer.gd")
const Arrow = preload("res://scripts/arrow.gd")
const NetReplication = preload("res://scripts/net_replication.gd")
const SpellProjectile = preload("res://scripts/spell_projectile.gd")
const FireRay = preload("res://scripts/fire_ray.gd")
const BackstabAbility = preload("res://scripts/backstab_ability.gd")
const SIGN_JOINTS := ["left_wrist", "right_wrist", "left_elbow", "right_elbow", "left_foot", "right_foot", "left_shoulder", "right_shoulder"]
const SIGN_FEET := ["left_foot", "right_foot"]
const SIGN_SHOULDERS := ["left_shoulder", "right_shoulder"]

## World plus bodies: a shot stops on terrain and on the wood's mobs, the same
## pair the possession camera's crosshair ray aims through.
const TARGET_MASK := 1 | 2
## A backstab needs a live body under the crosshair, at the frontier's reach,
## before its blink means anything.
const BACKSTAB_RANGE := 8.0
## Missiles are real damage nodes owned by the authority. The cap is a leak
## guard, not a gameplay limit: the oldest shot goes before the tree grows.
const MAX_MISSILES := 32
## Held beams are counted separately: a beam outlives the cue that made it
## for the length of the cast.
const MAX_BEAMS := 8

var _world: Node3D
var _controller
var _bodies: Array = []
var _missiles: Array = []
## Standing rays, `fire_ray.gd`: their own clock and the caster's ability state
## end them, so this list is only what the scene and its regression can see.
var _beams: Array = []
## Training has no RunPlayer and cannot earn gold or trigger an attack chain.
var practice_elements := Elements.new()
## Positive sequence per released missile or ray. The release identifies the
## caster's activation by its negative sequence.
var _next_staff_object := 0
var _staff_mirrors: Dictionary = {}
var _sign_serial := 0
var _signs := NetReplication.ReceiptWindow.new()


## Wire the node to the world it spawns into. The controller is kept because a
## cue resolves its aim from the body the soul is actually inside.
func setup(world: Node3D, controller) -> void:
	_world = world
	_controller = controller


## The possession bridge this node was set up with. Exposed so a scene does not
## have to keep a second reference to it.
func controller():
	return _controller


## Wire one spawned body. Idempotent: the world may bind the same body again
## after a re-seat, and a second connection would fire every beat twice.
func bind_body(actor) -> void:
	if actor == null or not is_instance_valid(actor):
		return
	_prune_bodies()
	if _bodies.has(actor):
		return
	var runner = actor.get("ability")
	if runner == null or not is_instance_valid(runner):
		return
	_bind_runner(runner, actor)
	actor.practice_elements = practice_elements
	runner.layer_started.connect(_bind_runner.bind(actor))
	if actor.has_signal("consume_completed"):
		actor.connect("consume_completed", _on_consume_completed.bind(actor))
	if actor.has_signal("overhead_landed"):
		actor.connect("overhead_landed", _on_overhead_land.bind(actor, false))
	var imbue = actor.get("ember_edge")
	if imbue != null:
		imbue.burst.connect(_on_ember_burst.bind(actor))
	_bodies.append(actor)


func _bind_runner(runner, actor) -> void:
	runner.cue.connect(_on_cue.bind(actor, runner))
	runner.activated.connect(_on_activated.bind(actor, runner))


## Bodies with live cue wiring, for tests and for a scene that wants to rescan.
func bound_bodies() -> Array:
	_prune_bodies()
	return _bodies.duplicate()


## The shots and spells still flying, for tests and for a scene's cleanup.
func missiles() -> Array:
	_prune_missiles()
	return _missiles.duplicate()


## The held rays still burning, for tests and for a scene's cleanup.
func beams() -> Array:
	_prune_beams()
	return _beams.duplicate()


# --- cues ------------------------------------------------------------------

## Resolve only the performance whose cue fired, including parallel staff layers.
func _on_cue(id: String, cue: String, index: int, actor, runner) -> void:
	if not _can_act(actor):
		return
	if runner == null or not is_instance_valid(runner) or not runner.active:
		return
	if str(runner.active_id) != id:
		return
	var definition: Dictionary = runner.active_definition
	if definition.is_empty():
		return
	var rig = actor.rig
	if rig == null or not is_instance_valid(rig):
		return
	var effect: Dictionary = definition.get("effect", {})
	var damage: float = AbilityRules.damage_for(definition, rig) * runner.power
	# A staff release belongs on the obstruction-tested line, not blindly on
	# a head that might already be sticking through a wall.
	var kind := str(effect.get("kind", ""))
	match kind:
		"projectile":
			_launch_spell(actor, runner, definition, damage)
			return
		"beam":
			_open_beam(actor, runner, definition, damage)
			return
	# The beat's own art first, from the shared signature table: every skill draws
	# its own shape on the line the scene has already solved, before the damage
	# branch below spends the hit. A skill with no signature is reported by
	# `AbilitySignatures.missing_signatures()`, never silently skipped.
	var aim: Vector3
	var forward: Vector3
	if kind in ["melee_arc", "melee_wave"]:
		forward = runner.direction
		aim = actor.global_position + forward * float(effect.radius)
	else:
		aim = runner.combat.aim_point if is_instance_valid(runner.combat) else rig.global_position - rig.global_basis.z
		forward = aim - actor.global_position
		forward.y = 0.0
		if forward.length_squared() < 0.0001:
			forward = -rig.global_basis.z
			forward.y = 0.0
	var bow := kind in ["barrage", "volley", "piercing_shot"]
	# Bow sockets are sampled below once the live pose is refreshed. Blink is
	# presented only at the two positions the successful move actually used.
	if not bow and not (id == "backstab" and cue == "blink"):
		var heading: Vector3 = runner.direction if cue == "dash" else forward.normalized()
		_present(actor, definition, cue, index, heading, aim)
	if StaffInk.STAFF_IDS.has(definition.get("signature", id)):
		_send_release(actor, id, aim, forward, false)
	elif cue == "ward":
		# Focus, Stone Skin and Energy Shield don't open a staff seal. Spend
		# their sound on the performed ward, not the keypress or state snapshot.
		var at: Vector3 = rig.global_position
		Sounds.rite(id, cue, at)
		var header := _staff_header(actor, id)
		if not header.is_empty():
			_staff_send(header, "ward", {"at": at})
	match kind:
		"barrage", "volley", "piercing_shot":
			_fire_arrows(actor, runner, definition, cue, index, damage)
		"backstab":
			_backstab(actor, runner, cue, index, damage)
		"melee_arc", "melee_ring":
			_melee(actor, runner, definition, cue, index, damage)
		"melee_wave":
			_melee_wave(actor, runner, definition, cue, index, damage)
	# A travelling skill's lane is swept by `ArenaActor._sweep_ability_path`;
	# a ward is a body state the runner has already started. Neither needs a
	# beat here, and neither may be applied twice.


## The preflight for the one skill that moves the body: resolve the body behind
## which the dagger will land and keep it on the actor. An empty crosshair drops
## any target from a previous activation instead of blinking behind a corpse.
func _on_activated(id: String, definition: Dictionary, actor, runner) -> void:
	if not _can_act(actor):
		return
	if actor.has_meta("backstab_target"):
		actor.remove_meta("backstab_target")
	var effect: Dictionary = definition.get("effect", {})
	var kind := str(effect.get("kind", ""))
	# Instant bows prepare on the first paid shaft, never on an empty quiver.
	if runner.layered:
		var gather := _layer_gather(actor, definition, runner, runner.direction, actor.combat.aim_point)
		var header := _staff_header(actor, id, true)
		if not header.is_empty():
			_staff_send(header, "gather", {"direction": runner.direction, "aim": actor.combat.aim_point})
		if gather != null or not header.is_empty():
			var retire := _end_gather.bind({"node": gather, "header": header})
			runner.cue.connect(retire.unbind(3), CONNECT_ONE_SHOT)
			runner.finished.connect(retire.unbind(1), CONNECT_ONE_SHOT)
	elif AbilityRules.type_of(definition) != AbilityRules.TYPE_BOW:
		if StaffInk.is_legacy_staff(id):
			StaffInk.gather(actor.rig, runner, definition, false)
		elif not AbilitySignatures.LEGACY_ACTIONS.has(id):
			ActionInk.prepare(_fx_parent(), actor.rig, id, runner, runner.direction)
	if kind != "backstab":
		return
	var target := _backstab_target(actor)
	if target != null:
		actor.set_meta("backstab_target", target)


func _layer_gather(actor, definition: Dictionary, runner, heading: Vector3, aim: Vector3) -> Node3D:
	if StaffInk.is_legacy_staff(definition.id):
		return StaffInk.gather(actor.rig, runner, definition, runner == null, false)
	return ActionInk.layer_load(_fx_parent(), actor.rig, definition.id, heading, aim)


func _end_gather(state: Dictionary) -> void:
	if state.is_empty(): return
	_retire_staff(state.node)
	if not state.header.is_empty(): _staff_send(state.header, "end")
	state.clear()


## Only a body that owns its own simulation and is still standing may put a
## hit into the world.
func _can_act(actor) -> bool:
	return actor != null and is_instance_valid(actor) \
		and bool(actor.get("authoritative")) and bool(actor.get("alive")) \
		and not bool(actor.get("downed"))


# --- ranged ----------------------------------------------------------------

## Barrage / fan volley / piercing shot: one arrow per beat (a volley spawns its
## fan from a single cue), aimed down the live crosshair with the authored
## spread. The arrow's own `pierce` budget carries the piercing shot through
## three bodies.
static func _bonus_run(actor):
	if not is_instance_valid(actor):
		return null
	return actor.bonus_run() if actor.has_method("bonus_run") else actor.get("roguelite")


func _fire_arrows(actor, runner, definition: Dictionary, cue: String, index: int, damage: float) -> void:
	var effect: Dictionary = definition.get("effect", {})
	var kind := str(effect.get("kind", ""))
	var rig = actor.rig
	var aim: Vector3 = runner.combat.aim_point
	# The cue lands before this rig's own pose step, so aim and resample the bow
	# before reading the hand: the arrow leaves on the live crosshair line.
	rig.aim_at(aim)
	rig.refresh_bow_pose()
	var origin: Vector3 = rig.get_arrow_origin()
	var base := aim - origin
	if base.length_squared() < 0.0001:
		base = -rig.global_basis.z
	var profile: Dictionary = Archer.BOW_DATA[
		clampi(int(rig.bow_index), 0, Archer.BOW_DATA.size() - 1)]
	var family := AbilityRules.type_of(definition)
	var run = _bonus_run(actor)
	var is_copy := bool(actor.get("is_boy"))
	var base_damage: float = damage * runner.charge
	var speed := float(profile.speed) * lerpf(0.45, 1.0, runner.charge) * float(effect.get("arrow_speed_scale", 1.0))
	var pierce := int(effect.get("pierce", 0))
	var shots := int(effect.get("shots", 1)) if kind == "volley" else 1
	var split := 0
	var bounces := 0
	var homing := 0.0
	var spiral := false
	var plan: Dictionary = {}
	if run != null:
		plan = run.spell_plan(base_damage, family)
		base_damage = float(plan.get("damage", base_damage))
		speed *= float(plan.get("speed", 1.0))
		pierce += int(plan.get("pierce", 0))
		bounces = int(plan.get("bounces", 0))
		homing = float(plan.get("homing", 0.0))
		split = int(run.ability_arrow_split(family)) if run.has_method("ability_arrow_split") else 0
		spiral = run.has_method("ability_spiral") and run.ability_spiral(family)
	var total := shots + split
	var seconds := float(effect.get("poison_seconds", Elements.LIFE))
	var poison: float = float(effect.get("poison_dps", 0.0)) * seconds * runner.power * runner.charge
	var on_hit := projectile_hook(actor, definition.element, poison, seconds)
	var excluded: Array[RID] = []
	if actor is CollisionObject3D:
		excluded.append(actor.get_rid())
	for shot in total:
		# A skill looses arrows like a bow does: one shaft out of the party quiver
		# each. A volley that outruns the quiver fires only what is left in it, so
		# no skill can spend the count past zero.
		if not _take_arrow():
			break
		if shot == 0 and run != null and not is_copy:
			run.roll_extra_arrow(family)
		# A barrage spreads by beat, a volley by arrow in the same beat.
		var pattern_index := index if kind == "barrage" else shot
		var offsets: Vector2 = AbilityFx.shot_offsets(definition, pattern_index)
		var direction := AbilityFx.rotate_direction(base, offsets.x, offsets.y)
		if shot == 0 and not AbilitySignatures.folded_bow(definition, index):
			if index == 0:
				ActionInk.prepare(_fx_parent(), rig, str(definition.id), runner, base.normalized())
			_present(actor, definition, cue, index, base.normalized(), aim)
		var arrow_damage := base_damage
		# Split Fletching's static extra shafts keep their authored 25% damage.
		if shot >= shots:
			arrow_damage *= 0.25
		var arrow := Arrow.new()
		arrow.ability_id = str(definition.id)
		arrow.strike = runner.strike
		arrow.element = definition.element
		arrow.ability_index = pattern_index
		arrow.source_id = int(actor.slot)
		arrow.shooter = actor
		arrow.hit_mask = TARGET_MASK
		arrow.authoritative_damage = true
		# A bow skill looses the bow's shafts, so the bow's own health-on-hit
		# rides them too: one rule for every shaft the hand lets go.
		arrow.heal_on_hit = rig.bow_heal_on_hit()
		arrow.crit = bool(plan.get("crit", false))
		arrow.proc_coeff = float(plan.get("proc", 1.0))
		arrow.bounces = bounces
		arrow.bounce_scale = run.engine.hop_scale() if run != null else 0.9
		arrow.homing = homing
		arrow.spiral = 4.0 if spiral else 0.0
		arrow.on_hit = projectile_hook(actor, arrow.element, poison * 0.25, seconds) if shot >= shots and poison > 0.0 else on_hit
		if run != null and run.director != null:
			arrow.bounce_provider = Callable(run.director, "bounce_target")
			arrow.homing_provider = Callable(run.director, "nearest_enemy")
		if run != null and not is_copy and not arrow.impacted.is_connected(run.note_shot_impact):
			arrow.impacted.connect(run.note_shot_impact)
		if is_instance_valid(_world) and _world.has_method("_arm_projectile"):
			_world.call("_arm_projectile", arrow, actor)
		if shot == 0 and int(actor.get("pending_shot_seq")) > 0:
			arrow.shot_seq = int(actor.pending_shot_seq)
			arrow.shooter_peer = int(actor.peer_id)
			actor.pending_shot_seq = 0
		add_child(arrow)
		arrow.launch(origin, direction, speed, arrow_damage, excluded, origin, pierce)
		_track(arrow)

## One shaft out of the party quiver, through the world's own spend funnel so the
## co-op peers are told about it too. A node with no world behind it - a harness
## that stands this one up on its own - looses free rather than guessing at a
## quiver it was never handed.
func _take_arrow() -> bool:
	if _world == null or not _world.has_method("spend_arrow"):
		return true
	return bool(_world.call("spend_arrow"))


## Fireball / bone spear: the projectile owns its flight and presentation, and
## the owning combat resolves the blast so armour, blocks and blood behave like
## every other hit.
func _launch_spell(actor, runner, definition: Dictionary, damage: float) -> void:
	var effect: Dictionary = definition.get("effect", {})
	var rig = actor.rig
	var excluded: Array[RID] = [actor.get_rid()]
	var ray := SpellProjectile.cast_ray(actor, runner.combat.aim_point, excluded,
		TARGET_MASK, runner.combat.launch_direction)
	ActionInk.cancel_load(rig, str(definition.id))
	StaffInk.release(_fx_parent(), rig, str(definition.id), ray.at, ray.direction)
	_send_release_ray(actor, str(definition.id), ray.at, ray.direction, false)
	var family := AbilityRules.type_of(definition)
	var run = _bonus_run(actor)
	var spell_damage := damage
	var speed := float(effect.get("speed", 22.0))
	var pierce := int(effect.get("pierce", 0))
	if str(definition.id) == "bone_spear":
		pierce += maxi(0, int(runner.active_level) - 1)
	var radius := float(effect.get("radius", 0.0))
	var bounces := 0
	var plan: Dictionary = {}
	if run != null:
		plan = run.spell_plan(spell_damage, family)
		spell_damage = float(plan.get("damage", spell_damage))
		speed *= float(plan.get("speed", 1.0))
		pierce += int(plan.get("pierce", 0))
		radius += float(plan.get("radius", 0.0))
		bounces = int(plan.get("bounces", 0))
	var spell := SpellProjectile.new()
	spell.performance_id = str(definition.id)
	spell.strike = runner.strike
	spell.element = definition.element
	spell.on_hit = projectile_hook(actor, spell.element)
	spell.kind = str(effect.get("projectile", "fireball"))
	spell.hit_mask = TARGET_MASK
	spell.shooter = actor
	spell.source_id = int(actor.slot)
	spell.authoritative_damage = true
	spell.crit = bool(plan.get("crit", false))
	spell.proc_coeff = float(plan.get("proc", 1.0))
	spell.bounces = bounces
	if run != null:
		spell.bounce_scale = run.engine.hop_scale()
		if run.director != null:
			spell.bounce_provider = Callable(run.director, "bounce_target")
	if is_instance_valid(_world) and _world.has_method("_arm_projectile"):
		_world.call("_arm_projectile", spell, actor)
	add_child(spell)
	spell.launch(ray.at, ray.direction, speed, spell_damage,
		excluded, spell.hit_mask, true, rig.global_position,
		radius, pierce)
	spell.source_rig = rig
	spell.set_meta("stagger", float(effect.get("stagger", 0.0)))
	spell.detonated.connect(_on_spell_detonated.bind(spell, actor.combat))
	_track(spell)
	_wire_flight(spell, actor, false)

func _on_spell_detonated(centre: Vector3, _direction: Vector3, spell, combat_ref) -> void:
	if not is_instance_valid(spell) or not is_instance_valid(combat_ref):
		return
	if spell.blast_radius <= 0.0:
		return
	combat_ref.ability_blast(centre, spell.blast_radius, spell.damage,
		float(spell.get_meta("stagger", 0.0)), spell._victims, spell.element, spell.strike)


## Fire Ray: a held beam rather than a shot. The node re-reads the staff head and
## the live crosshair every frame, stops at terrain, and pays its damage on the
## authored tick until the cast's own clock runs out. The run's spell plan is
## rolled once here - one crit decision for the whole ray instead of a fresh one
## per tick.
func _open_beam(actor, runner, definition: Dictionary, damage: float) -> void:
	var effect: Dictionary = definition.get("effect", {})
	var rig = actor.rig
	var body_combat = actor.combat
	if rig == null or not is_instance_valid(rig) or body_combat == null \
			or not is_instance_valid(body_combat):
		return
	var family := AbilityRules.type_of(definition)
	var run = _bonus_run(actor)
	var dps := damage
	var radius := float(effect.get("radius", 0.55))
	var plan: Dictionary = {}
	if run != null:
		plan = run.spell_plan(dps, family)
		dps = float(plan.get("damage", dps))
		radius += float(plan.get("radius", 0.0))
	var life := maxf((float(definition.duration) - float(runner.elapsed)) / float(runner.playback_rate), 0.05)
	var ray := FireRay.new()
	ray.name = "FireRay"
	add_child(ray)
	ray.ability_id = str(definition.id)
	ray.strike = runner.strike
	ray.set_hold_source(func() -> bool: return is_instance_valid(runner) and runner.active and _can_act(actor))
	ray.launch(actor, body_combat, rig, dps * runner.playback_rate, life,
		float(effect.get("tick_seconds", 0.2)) / runner.playback_rate,
		float(effect.get("range", 16.0)), maxf(radius, 0.05),
		float(effect.get("stagger", 0.0)))
	ActionInk.cancel_load(rig, str(definition.id))
	ray.open_ink(ray.beam_origin, ray.beam_direction)
	_track_beam(ray)
	# A reset and second press of the same key need not leave a physics
	# frame between the two. Retire this activation's ray on its own end.
	runner.finished.connect(_on_beam_finished.bind(runner, ray), CONNECT_ONE_SHOT)
	var header := _staff_header(actor, str(definition.id), true)
	if not header.is_empty():
		_staff_send(header, "beam", {"aim": body_combat.aim_point,
			"life": life, "reach": ray.reach, "radius": ray.radius,
			"at": ray.beam_origin, "direction": ray.beam_direction,
			"tick": _controller.sim_tick()})
		ray.tree_exiting.connect(_on_beam_exit.bind(ray, header), CONNECT_ONE_SHOT)


func _on_beam_finished(_id: String, runner, ray) -> void:
	if is_instance_valid(ray): ray._stop(not runner.finished_normally)


func _on_beam_exit(ray, header: Dictionary) -> void:
	_staff_send(header, "end", {"interrupted": ray.interrupted})


## Active Lectern/RMB spell cast (`fireball`, `bone_spear`, `fire_ray`) launched
## through `SkillRunner`: reuses the exact same `SpellProjectile`, `FireRay`,
## `ability_blast`, `run.spell_plan`, `StaffInk`, and ENet guest mirror wire as
## performed staff cues so blast AoE, piercing, beams, and guest visuals all stay unified.
func launch_skill_spell(actor, id: String, rank: int, aim_point: Vector3, strike = null,
		origin_override: Vector3 = Vector3.INF) -> Node3D:
	if not _can_act(actor):
		return null
	var definition := AbilityRules.by_id(id)
	if definition.is_empty():
		return null
	var rig = actor.rig
	var body_combat = actor.combat
	if rig == null or not is_instance_valid(rig) or body_combat == null or not is_instance_valid(body_combat):
		return null
	var effect: Dictionary = definition.get("effect", {})
	var kind := str(effect.get("kind", ""))
	var bonus := maxi(0, rank - 1)
	var per_level_dmg := 0.09 if id == "bone_spear" else (0.05 if id == "fire_ray" else 0.07)
	var base_damage: float = AbilityRules.damage_for(definition, rig) * (1.0 + per_level_dmg * float(bonus))
	var element := str(definition.get("element", Elements.FIRE))
	var run = _bonus_run(actor)
	if run != null and run.has_method("weapon_base_damage"):
		var spell_wep_base := float(run.weapon_base_damage("right"))
		if spell_wep_base > 0.0:
			var is_staff: bool = str(run.active_profile().get("item_kind", "")) == "staff"
			var eff_spell_base := spell_wep_base if is_staff else minf(spell_wep_base, 34.0)
			base_damage *= clampf(eff_spell_base / 50.0, 0.28, 1.35)
	if kind == "projectile":
		var excluded: Array[RID] = [actor.get_rid()]
		var launch_at: Vector3
		var launch_dir: Vector3
		var wake_from: Vector3
		if origin_override.is_finite():
			launch_at = origin_override
			launch_dir = launch_at.direction_to(aim_point)
			if launch_dir.is_zero_approx():
				launch_dir = -rig.global_basis.z
			wake_from = launch_at
		else:
			var ray := SpellProjectile.cast_ray(actor, aim_point, excluded, TARGET_MASK, body_combat.launch_direction)
			launch_at = ray.at
			launch_dir = ray.direction
			wake_from = rig.global_position
		ActionInk.cancel_load(rig, id)
		StaffInk.release(_fx_parent(), rig, id, launch_at, launch_dir)
		_send_release_ray(actor, id, launch_at, launch_dir, false)
		var spell_damage := base_damage
		var speed := float(effect.get("speed", 22.0))
		var base_pierce := int(effect.get("pierce", 0))
		var pierce := base_pierce + (bonus if id == "bone_spear" else 0)
		var base_radius := float(effect.get("radius", 0.0))
		var radius := (base_radius + 0.14 * float(bonus)) if base_radius > 0.0 else 0.0
		var bounces := 0
		var plan: Dictionary = {}
		if run != null:
			plan = run.spell_plan(spell_damage, "staff", element)
			spell_damage = float(plan.get("damage", spell_damage))
			speed *= float(plan.get("speed", 1.0))
			pierce += int(plan.get("pierce", 0))
			if radius > 0.0:
				radius += float(plan.get("radius", 0.0))
			bounces = int(plan.get("bounces", 0))
		var spell := SpellProjectile.new()
		spell.performance_id = id
		spell.strike = strike
		spell.element = element
		spell.on_hit = projectile_hook(actor, spell.element)
		spell.kind = str(effect.get("projectile", id))
		spell.hit_mask = TARGET_MASK
		spell.shooter = actor
		spell.source_id = int(actor.slot)
		spell.authoritative_damage = true
		spell.crit = bool(plan.get("crit", false))
		spell.proc_coeff = float(plan.get("proc", 1.0))
		spell.bounces = bounces
		if run != null:
			spell.bounce_scale = run.engine.hop_scale()
			if run.director != null:
				spell.bounce_provider = Callable(run.director, "bounce_target")
		if is_instance_valid(_world) and _world.has_method("_arm_projectile"):
			_world.call("_arm_projectile", spell, actor)
		add_child(spell)
		spell.launch(launch_at, launch_dir, speed, spell_damage,
			excluded, spell.hit_mask, true, wake_from, radius, pierce)
		spell.source_rig = rig
		spell.set_meta("stagger", float(effect.get("stagger", 0.0)))
		if radius > 0.0:
			spell.detonated.connect(_on_spell_detonated.bind(spell, body_combat))
		_track(spell)
		_wire_flight(spell, actor, false)
		return spell
	if kind == "beam":
		# Focused, pierce-capped Fire Ray: tighter beam width, lower DPS, capped pierce.
		var dps := base_damage * 0.90
		var radius := 0.34 + 0.02 * float(bonus)
		var max_targets := 3 + floori(float(bonus) / 3.0)
		var plan: Dictionary = {}
		if run != null:
			plan = run.spell_plan(dps, "staff", element)
			dps = float(plan.get("damage", dps))
			radius += float(plan.get("radius", 0.0)) * 0.5
			max_targets += int(plan.get("pierce", 0))
		var held_channel: bool = not bool(actor.get("is_boy")) and not origin_override.is_finite() \
			and not str(actor.get("fire_ray_held_slot")).is_empty()
		if held_channel and float(actor.get("stamina")) < FireRay.CHANNEL_MIN_STAMINA:
			return null
		var life := FireRay.CHANNEL_MAX_SECONDS if held_channel else (1.05 + 0.08 * float(bonus))
		var tick := float(effect.get("tick_seconds", 0.2))
		var reach := 13.5 + 0.50 * float(bonus)
		var stagger := float(effect.get("stagger", 0.0))
		var ray := FireRay.new()
		ray.name = "FireRay"
		add_child(ray)
		ray.ability_id = id
		ray.strike = strike
		if held_channel:
			var drain_rate := FireRay.CHANNEL_STAMINA_PER_SECOND * maxf(0.50, 1.0 - 0.04 * float(bonus))
			ray.set_channel_mode(drain_rate)
			actor.set("fire_ray_channeling", true)
			ray.tree_exiting.connect(func() -> void:
				if is_instance_valid(actor):
					actor.set("fire_ray_channeling", false), CONNECT_ONE_SHOT)
			ray.set_hold_source(func() -> bool:
				return _can_act(actor) and is_instance_valid(body_combat) and body_combat.stagger_time <= 0.0 \
					and (actor.roll == null or not actor.roll.active) \
					and not str(actor.get("fire_ray_held_slot")).is_empty() \
					and float(actor.get("stamina")) > 0.0)
		else:
			ray.set_hold_source(func() -> bool: return _can_act(actor) and is_instance_valid(body_combat) and body_combat.stagger_time <= 0.0)
		ray.launch(actor, body_combat, rig, dps, life, tick, reach, maxf(radius, 0.05), stagger, max_targets)
		ActionInk.cancel_load(rig, id)
		ray.open_ink(ray.beam_origin, ray.beam_direction)
		_track_beam(ray)
		var header := _staff_header(actor, id, true)
		if not header.is_empty():
			_staff_send(header, "beam", {"aim": body_combat.aim_point,
				"life": life, "reach": ray.reach, "radius": ray.radius,
				"at": ray.beam_origin, "direction": ray.beam_direction,
				"tick": _controller.sim_tick()})
			ray.tree_exiting.connect(_on_beam_exit.bind(ray, header), CONNECT_ONE_SHOT)
		return ray
	return null


# --- performed signs (players and hostile clones) ----------------------------

func _present(actor, definition: Dictionary, cue: String, index: int,
		heading: Vector3, aim: Vector3) -> void:
	var drew := AbilitySignatures.cue(_fx_parent(), actor.rig, definition, cue, index, heading, aim)
	if drew and not StaffInk.STAFF_IDS.has(definition.get("signature", definition.id)):
		_send_sign(actor, definition, cue, index, heading, aim, false)


## A clone draws its own cue. Mirror that exact sample, without connecting
## its runner to the party body's damage handler.
func bind_clone(actor) -> void:
	if not is_instance_valid(actor):
		return
	var listener := _on_clone_sign.bind(actor)
	if not actor.sign_performed.is_connected(listener):
		actor.sign_performed.connect(listener)
		actor.sign_contact.connect(_on_clone_contact.bind(actor))
		actor.spell_released.connect(_wire_flight.bind(actor, true))
		actor.overhead_landed.connect(_on_overhead_land.bind(actor, true))


func bind_skeleton(actor) -> void:
	if not is_instance_valid(actor):
		return
	var listener := _on_skeleton_sign.bind(actor)
	if not actor.sign_performed.is_connected(listener):
		actor.sign_performed.connect(listener)
		actor.sign_contact.connect(_on_skeleton_contact.bind(actor))
		actor.spell_released.connect(_wire_flight.bind(actor, false))


func _on_skeleton_sign(definition: Dictionary, cue: String, index: int,
		heading: Vector3, aim: Vector3, actor) -> void:
	if not actor.replica and not StaffInk.STAFF_IDS.has(definition.get("signature", definition.id)):
		_send_sign(actor, definition, cue, index, heading, aim, false)


func _on_skeleton_contact(id: String, cue: String, index: int, at: Vector3, normal: Vector3, actor) -> void:
	if not actor.replica:
		_send_sign(actor, {"id": id}, cue, index, normal, at, false, true)


# Only the authority's completed downstroke can send this sign. The ordinary
# input is not a catalog ability and cannot grant a guest a jump or a hit.
func _on_overhead_land(actor, clone: bool) -> void:
	if not actor.rig.is_greatsword_overhead(): return
	var heading: Vector3 = -actor.rig.global_basis.z
	_send_sign(actor, {"id": ActionInk.ORDINARY}, "land", 0, heading, actor.rig.global_position + heading, clone)


func _on_clone_sign(definition: Dictionary, cue: String, index: int,
		heading: Vector3, aim: Vector3, actor) -> void:
	# Clone missiles report their release from spell_released, at the solved
	# muzzle. They never need a second sign from the casting pose.
	if not actor.replica and not StaffInk.STAFF_IDS.has(definition.get("signature", definition.id)):
		_send_sign(actor, definition, cue, index, heading, aim, true)


func _on_clone_contact(id: String, cue: String, index: int, at: Vector3, normal: Vector3, actor) -> void:
	if not actor.replica:
		_send_sign(actor, {"id": id}, cue, index, normal, at, true, true)


func _on_consume_completed(kind: String, actor) -> void:
	if not _can_act(actor) or kind not in ["potion", "bandage"]:
		return
	var id := "healing_potion" if kind == "potion" else "bandage"
	var heading: Vector3 = -actor.rig.global_basis.z
	_send_sign(actor, {"id": id}, "complete", 0, heading, actor.rig.global_position + heading, false)


func _send_sign(actor, definition: Dictionary, cue: String, index: int,
		heading: Vector3, aim: Vector3, clone: bool, contact: bool = false) -> void:
	var director = _staff_director()
	if director == null or not is_instance_valid(_controller):
		return
	var event := {"t": "sign_fx", "id": str(definition.id), "cue": cue,
		"index": index, "tick": _controller.sim_tick()}
	if clone:
		event["clone"] = str(actor.name)
		event["hostile"] = true
		if actor.has_meta(&"admin_practice"):
			event["practice_epoch"] = director.practice.run_seed
	else:
		var is_skel: bool = actor.get("skeleton_index") != null
		var is_boy: bool = bool(actor.get("is_boy"))
		var owner_actor = actor.caster if is_skel else (actor.get_parent().caster if is_boy else actor)
		event["player_id"] = _controller.player_of(owner_actor)
		if is_boy: event["boy"] = Boys.tag(actor)
		elif is_skel: event["skeleton"] = Raised.tag(actor)
		if int(event.player_id) <= 0:
			return
	if contact:
		event["at"] = aim
		event["normal"] = heading
		if str(definition.id) in ["executioner","amber_hew"]:
			event["right"] = [actor.rig.get_blade_base("right"),actor.rig.get_blade_tip("right")]
	else:
		event["pose"] = actor.rig.global_transform
		event["direction"] = heading
		event["aim"] = aim
		if clone:
			event["reach"] = actor._beat_radius(definition.get("effect", {}))
		_stamp_sockets(event, actor, definition, cue)
	_sign_serial += 1
	event["seq"] = _sign_serial
	director._broadcast(event)


func _stamp_sockets(event: Dictionary, actor, definition: Dictionary, cue: String) -> void:
	if cue == "complete": return # The actual receiving wrist wears the dressing.
	var rig = actor.rig
	var family := AbilityRules.type_of(definition)
	if actor is CharacterBody3D:
		var up: Vector3 = actor.get_floor_normal() if actor.is_on_floor() else Vector3.ZERO
		event["up"] = up.normalized() if up.y > 0.5 else Vector3.ZERO
	# A signed shot already has its muzzle and nock. Only the few bows that
	# actually dress the feet or shoulders need anything from the skeleton.
	var keys := SIGN_JOINTS
	if family == AbilityRules.TYPE_BOW:
		match str(definition.id):
			"heron_flight", "triple_volley", "skewer": keys = SIGN_FEET
			"piercing_shot": keys = SIGN_SHOULDERS
			_: keys = []
	if not keys.is_empty() and rig.has_method("get_joint_positions"):
		var joints: Dictionary = rig.get_joint_positions()
		var signed_joints := {}
		for key in keys:
			if joints.has(key): signed_joints[key] = joints[key]
		if family != AbilityRules.TYPE_BOW and rig.has_method("head_hitbox_center"):
			signed_joints["head"] = rig.head_hitbox_center()
		event["joints"] = signed_joints
	if family == AbilityRules.TYPE_BOW:
		event["tip"] = rig.get_arrow_origin()
		event["nock"] = rig.active_bow.get_nock_position()
	elif family in [AbilityRules.TYPE_SWORD, AbilityRules.TYPE_TWO_HAND, AbilityRules.TYPE_DAGGER] \
			or str(definition.id) in ["three_strike", ActionInk.ORDINARY]:
		for hand in ["right", "left"]:
			if not str(rig.swing_weapon_class(hand)).is_empty():
				event[hand] = [rig.get_blade_base(hand), rig.get_blade_tip(hand)]
		if family == AbilityRules.TYPE_DAGGER and cue not in ["blink", "reentry"]:
			var grip := rig.blood_weapon_anchor() as Node3D
			if is_instance_valid(grip):
				event["grip"] = grip.global_position
	elif family == AbilityRules.TYPE_SHIELD:
		var board := rig.get_node_or_null(^"Shield") as Node3D
		if board != null and board.is_visible_in_tree():
			var face := board.get_node_or_null(^"Visual") as Node3D
			event["board"] = (face if face != null else board).global_transform.orthonormalized()
			event["radius"] = board.call("radius")


## Short-lived pose sample for world-space impressions. A delayed/interpolated
## replica is not the origin of a teleport, a string release or a blade stroke.
class SignPose extends Node3D:
	var event: Dictionary
	var active_bow: Node3D # The sampled nock below, not a second live weapon.

	func melee_reach(_hand: String = "right") -> float:
		return float(event.get("reach", 0.0))

	func get_arrow_origin() -> Vector3:
		return event.tip

	func get_nock_position() -> Vector3:
		return event.nock

	func blood_weapon_anchor() -> Node3D:
		if not event.has("grip"):
			return null
		var grip := Node3D.new()
		add_child(grip)
		grip.global_position = event.grip
		return grip

	func swing_weapon_class(hand: String) -> String:
		return "blade" if event.has(hand) else ""

	func get_blade_base(hand: String = "right") -> Vector3:
		return event[hand][0] if event.has(hand) else global_position

	func get_blade_tip(hand: String = "right") -> Vector3:
		return event[hand][1] if event.has(hand) else global_position


class SignBoard extends Node3D:
	var board_radius: float

	func radius() -> float:
		return board_radius


func apply_sign(event: Dictionary) -> void:
	if not _signs.accept(int(event.seq)):
		return
	var parent: Node3D = _world.effect_root(event) if event.has("practice_epoch") else _fx_parent()
	if not is_instance_valid(parent):
		return
	var actor = null
	if event.has("clone"):
		actor = parent.get_node_or_null(NodePath(str(event.clone)))
	elif is_instance_valid(_controller):
		actor = _controller.body_of(int(event.player_id))
		if event.has("boy"): actor = Boys.mirror(actor, event.boy)
		elif event.has("skeleton"): actor = Raised.mirror(actor, event.skeleton)
	var rig: Node3D = actor.rig if is_instance_valid(actor) else null
	var id := str(event.id)
	var cue := str(event.cue)
	var hostile := bool(event.get("hostile", false))
	if cue == "complete":
		# The dressing follows the receiving arm, not a point on the floor. A
		# despawned patient has no arm to dress; never create another patient.
		if is_instance_valid(rig):
			AbilitySignatures.note_receipt(rig, id, int(event.get("tick", -1)))
			AbilitySignatures.consume(parent, rig, "potion" if id == "healing_potion" else id)
		return
	var definition := AbilityRules.by_id(id)
	var landing := id == ActionInk.ORDINARY and cue == "land"
	if event.has("at") and event.has("normal"):
		if hostile:
			EnemyAbilityVfx.impact(parent, id, event.at, event.normal, 0.55, int(event.index), cue)
		elif cue == "boss_contact" and id == "shield_bash":
			_kick_bash(actor)
		elif cue == AbilitySignatures.contact_event(id, int(event.index)) and not cue.is_empty():
			var edge: Vector3 = event.right[1] if event.has("right") else Vector3.INF
			ActionInk.impact(parent, id, event.at, event.normal, cue, 1.0, false, int(event.index), edge)
		return
	if definition.is_empty() and not landing:
		return
	if is_instance_valid(rig):
		if hostile:
			EnemyAbilityVfx.note_receipt(rig, id, int(event.get("tick", -1)))
		else:
			AbilitySignatures.note_receipt(rig, id, int(event.get("tick", -1)))
			if AbilityRules.type_of(definition) == AbilityRules.TYPE_BOW and int(event.index) == 0 and rig.is_ability() and rig.ability_id == id:
				ActionInk.prepare(parent, rig, id, null, event.direction)
			ActionInk.cancel_load(rig, id)
	var sample := SignPose.new()
	sample.event = event
	if event.has("joints"): sample.set_meta(&"sign_joints", event.joints)
	if event.has("nock"): sample.active_bow = sample
	if event.has("up"):
		sample.set_meta("sign_floor_up", event.up)
	if is_instance_valid(rig):
		sample.set_meta("sign_source_rig", rig)
	(rig if is_instance_valid(rig) else parent).add_child(sample)
	sample.global_transform = event.pose
	if landing:
		ActionInk.beat(parent, sample, id, cue, 0, event.direction, event.aim)
		sample.queue_free()
		return
	var board: SignBoard
	if event.has("board"):
		board = SignBoard.new()
		board.name = "Shield"
		board.board_radius = float(event.radius)
		sample.add_child(board)
		board.global_transform = event.board
	if hostile:
		EnemyAbilityVfx.cue(parent, sample, definition, cue, int(event.index), event.direction, event.aim)
	else:
		AbilitySignatures.cue(parent, sample, definition, cue, int(event.index), event.direction, event.aim)
	# ActionInk retains world samples or follows sign_source_rig; no proxy
	# weapon or runner outlives this dispatch.
	sample.queue_free()


# --- staff presentation wire ------------------------------------------------


func _send_release(actor, id: String, aim: Vector3, heading: Vector3, clone: bool) -> void:
	var origin: Vector3 = actor.rig.cast_origin()
	var direction := aim - origin
	_send_release_ray(actor, id, origin, direction if direction.length_squared() > 0.00001 else heading, clone)


func _send_release_ray(actor, id: String, at: Vector3, direction: Vector3, clone: bool) -> void:
	var header := _staff_header(actor, id, false, clone)
	if not header.is_empty():
		_staff_send(header, "release", {"at": at, "direction": direction, "tick": _controller.sim_tick()})


func _wire_flight(spell, actor, clone: bool) -> void:
	var id := str(spell.performance_id)
	if clone or actor.get("skeleton_index") != null:
		_send_release_ray(actor, id, spell.global_position, spell.velocity.normalized(), clone)
	var header := _staff_header(actor, id, true, clone)
	if not header.is_empty():
		_staff_send(header, "flight", {"at": spell.global_position, "velocity": spell.velocity})
		spell.ink_contact.connect(_staff_contact.bind(header, spell))
		spell.tree_exiting.connect(_staff_flight_exit.bind(spell, header), CONNECT_ONE_SHOT)


func _staff_director():
	if not is_instance_valid(_world):
		return null
	var director = _world.get("roguelite")
	if not is_instance_valid(director):
		return null
	var session = director._session()
	if session == null or session.role() != "host" or session.peer_count() <= 1:
		return null
	return director


func _staff_header(actor, id: String, travelling: bool = false, clone: bool = false) -> Dictionary:
	if _staff_director() == null or not is_instance_valid(_controller):
		return {}
	# Hostile clone keys cannot collide with positive player record IDs.
	var skel: bool = not clone and actor.get("skeleton_index") != null
	var boy: bool = not clone and not skel and bool(actor.get("is_boy"))
	var owner_actor = actor.caster if skel else (actor.get_parent().caster if boy else actor)
	var caster := -1 - int(actor.clone_id) if clone else int(_controller.player_of(owner_actor))
	if not clone and caster <= 0:
		return {}
	var seq := -int(actor.ability.activation_serial)
	if skel and not travelling:
		seq = -100000 - int(actor.skeleton_index) * 1000 - int(actor.ability.activation_serial)
	if travelling:
		_next_staff_object += 1
		seq = _next_staff_object
	var header := {"t": "staff_fx", "player_id": caster, "seq": seq, "id": id, "hostile": clone}
	if boy: header["boy"] = Boys.tag(actor)
	elif skel: header["skeleton"] = Raised.tag(actor)
	if clone:
		header["clone"] = str(actor.name)
		if actor.has_meta(&"admin_practice"):
			header["practice_epoch"] = _world.roguelite.practice.run_seed
	return header


func _staff_send(header: Dictionary, beat: String, fields: Dictionary = {}) -> void:
	# A guest may have left while this missile was airborne.
	var director = _staff_director()
	if director != null:
		var event := header.merged(fields)
		event["beat"] = beat
		director._broadcast(event)


func _on_ember_burst(at: Vector3, normal: Vector3, radius: float, actor) -> void:
	if not _can_act(actor):
		return
	StaffInk.contact(_fx_parent(), "ember_edge", at, normal, radius, false)
	var header := _staff_header(actor, "ember_edge", true)
	if not header.is_empty():
		_staff_send(header, "contact", {"at": at, "normal": normal, "radius": radius})


func _staff_contact(at: Vector3, normal: Vector3, radius: float, continues: bool,
		resume: Vector3, outgoing: Vector3, header: Dictionary, spell) -> void:
	var fields := {"at": at, "normal": normal, "radius": radius}
	if spell.contact_terrain: fields["terrain"] = true
	if continues:
		fields["resume"] = resume
		fields["velocity"] = outgoing
	_staff_send(header, "contact", fields)


func _staff_flight_exit(spell, header: Dictionary) -> void:
	if spell.flying: # Timeout, fall or cap eviction; no fictitious impact.
		_staff_send(header, "end")


## Reliable, ordered, authority-only envelope. Never activate a runner, replay
## combat cues, predict a contact, or bind a gameplay callback on this path.
func apply_staff_fx(event: Dictionary) -> void:
	var training := event.has("practice_epoch")
	var parent: Node3D = _world.effect_root(event) if training else _fx_parent()
	if not is_instance_valid(parent):
		return
	# Practice clones can deliberately share a kit seed; their node names,
	# not those seeds, identify the hands that opened the seals.
	var key: Variant = ("%s/%d" % [event.clone, event.seq]) if training else Vector2i(int(event.player_id), int(event.seq))
	var id := str(event.id)
	var hostile := bool(event.get("hostile", false))
	var node = _staff_mirrors.get(key)
	match str(event.beat):
		"ward":
			Sounds.rite(id, "ward", event.at)
		"release", "beam", "gather":
			var actor = null
			if event.has("clone"):
				actor = parent.get_node_or_null(NodePath(str(event.clone)))
			elif is_instance_valid(_controller):
				actor = _controller.body_of(int(event.player_id))
				if event.has("boy"): actor = Boys.mirror(actor, event.boy)
				elif event.has("skeleton"): actor = Raised.mirror(actor, event.skeleton)
			if not is_instance_valid(actor) or not is_instance_valid(actor.rig):
				return
			match str(event.beat):
				"gather":
					var gather := _layer_gather(actor, AbilityRules.by_id(id), null, event.direction, event.aim)
					if gather != null: _remember_staff(key, gather)
				"release":
					if hostile:
						EnemyAbilityVfx.note_receipt(actor.rig, id, int(event.get("tick", -1)))
						EnemyAbilityVfx.release(parent, actor.rig, id, event.at, event.direction)
					else:
						AbilitySignatures.note_receipt(actor.rig, id, int(event.get("tick", -1)))
						ActionInk.cancel_load(actor.rig, id)
						StaffInk.release(parent, actor.rig, id, event.at, event.direction)
				"beam":
					var ray := FireRay.new()
					ray.ability_id = id
					(parent if training else self).add_child(ray)
					ray.launch_mirror(actor, event.aim, event.life, event.reach, event.radius)
					AbilitySignatures.note_receipt(actor.rig, id, int(event.get("tick", -1)))
					ActionInk.cancel_load(actor.rig, id)
					if event.has("at") and event.has("direction"):
						ray.open_ink(event.at, event.direction)
					_remember_staff(key, ray)
		"flight":
			var spell := SpellProjectile.new()
			spell.performance_id = id
			spell.hostile_visuals = hostile
			spell.mirror_school = AbilityRules.signature_id(id)
			spell.kind = str(AbilityRules.by_id(id).get("effect", {}).get("projectile", spell.kind))
			(parent if training else self).add_child(spell)
			var v: Vector3 = event.velocity
			spell.launch(event.at, v.normalized(), v.length(), 0.0, [], 0, false,
				event.at, 0.0, 0, true)
			_remember_staff(key, spell)
		"contact":
			# A true impact stands even if the flight has expired or the caster
			# has left the field. Only the authority knows its normal and radius.
			if hostile:
				EnemyAbilityVfx.impact(parent, id, event.at, event.normal, maxf(0.55, float(event.radius)), 0, "pass" if event.has("resume") else "impact")
			else:
				StaffInk.contact(parent, id, event.at, event.normal, event.radius, event.has("resume"), bool(event.get("terrain", false)))
			if event.has("resume"):
				if is_instance_valid(node):
					node.resume_flight(event.resume, event.velocity, event.at)
			else:
				if is_instance_valid(node): node.end_wake(event.at)
				_retire_staff(node)
		"end":
			if is_instance_valid(node) and node is FireRay:
				node._stop(bool(event.get("interrupted", false)))
			else:
				_retire_staff(node)


func _remember_staff(key: Variant, node: Node3D) -> void:
	_staff_mirrors[key] = node
	node.tree_exiting.connect(_forget_staff.bind(key, node), CONNECT_ONE_SHOT)


func _forget_staff(key: Variant, node: Node3D) -> void:
	if _staff_mirrors.get(key) == node:
		_staff_mirrors.erase(key)


func _retire_staff(node) -> void:
	if is_instance_valid(node):
		node.hide()
		node.set_physics_process(false)
		node.queue_free()


# --- backstab --------------------------------------------------------------

## Both ends of a successful blink are real positions. A failed preflight
## pays no departure or arrival; the later stab still follows the normal rules.
func _backstab(actor, runner, cue: String, index: int, damage: float) -> void:
	var target: Node3D = null
	if actor.has_meta("backstab_target"):
		var resolved = actor.get_meta("backstab_target")
		if is_instance_valid(resolved) and resolved is Node3D:
			target = resolved
	if cue == "blink":
		if target == null or actor.skill_effects.root_left > 0.0:
			return
		var spot: Dictionary = BackstabAbility.behind_spot(_space(), target)
		if not bool(spot.get("ok", false)):
			return
		var landing: Vector3 = spot.position
		var toward: Vector3 = actor.rig.global_position.direction_to(landing)
		_present(actor, runner.active_definition, "blink", index, toward, landing)
		BackstabAbility.blink(actor, spot.position, float(spot.yaw))
		_present(actor, runner.active_definition, "reentry", index,
			-actor.rig.global_basis.z, target.global_position)
		return
	if cue != "stab":
		return
	if target == null:
		target = _backstab_target(actor)
	if target != null and target.get("alive") != false:
		var run = _bonus_run(actor)
		if run != null:
			damage *= run.ability_damage_multiplier("dagger") \
				* run.engine.melee_damage_multiplier()
		# The paid stab is a direct dagger contact even though its special
		# move bypasses the front guard. Slow Cut banks its usual wound.
		var element: String = runner.active_definition.element
		damage *= Elements.multiplier(target, element, actor)
		var event := AbilityRules.Traits.Hit.MELEE
		var bonus: float = actor.melee_contact_bonus("right", event) if damage > 0.0 else 0.0
		if runner.strike != null:
			var factor: float = runner.strike.factor(target)
			damage *= factor
			bonus *= factor
		var fire := bonus * Elements.multiplier(target, Elements.FIRE, actor) if bonus > 0.0 else 0.0
		var at: Vector3 = target.get_aim_position() if target.has_method("get_aim_position") else target.global_position
		var paid := BackstabAbility.strike(actor, target, damage + fire, int(actor.slot))
		if paid > 0.0:
			if runner.strike != null: runner.strike.landed(target, paid, at)
			actor.note_attack_landed(target, "right", paid, false, event, at, bonus, element, fire / (damage + fire))
	if actor.has_meta("backstab_target"):
		actor.remove_meta("backstab_target")


func _backstab_target(actor) -> Node3D:
	var exclude: Array[RID] = []
	if actor is CollisionObject3D:
		exclude.append(actor.get_rid())
	var target := BackstabAbility.find_target(_space(), actor.global_position,
		actor.combat.aim_point, TARGET_MASK, BACKSTAB_RANGE, exclude)
	if target != null or actor.combat == null or actor.combat.lag_ticks <= 0 \
			or not is_instance_valid(actor.combat.lag_rewind):
		return target
	var frame: Dictionary = actor.combat.lag_rewind.frame_for(actor.combat.lag_tick - actor.combat.lag_ticks)
	if frame.is_empty():
		return null
	var eye: Vector3 = actor.global_position + Vector3.UP * 1.2
	var to_aim: Vector3 = actor.combat.aim_point - eye
	if to_aim.length_squared() < 0.0001:
		return null
	var ray_end := eye + to_aim.normalized() * BACKSTAB_RANGE
	var space := _space()
	var los_query := PhysicsRayQueryParameters3D.new()
	los_query.collision_mask = 1
	los_query.exclude = exclude
	var best: Node3D = null
	var best_dist := INF
	var nodes: Array = frame.nodes
	for row in nodes.size():
		var candidate = nodes[row]
		if not is_instance_valid(candidate) or not candidate is CollisionObject3D or candidate == actor:
			continue
		if candidate.get("alive") != true or (actor.combat.lag_rewind.row_layer(frame, row, candidate) & TARGET_MASK) == 0:
			continue
		if not actor.combat.lag_rewind.segment_hits_row(frame, row, eye, ray_end, 0.35):
			continue
		var hist_pos: Vector3 = frame.pos[row]
		var dist := eye.distance_to(hist_pos)
		if dist >= best_dist or dist > BACKSTAB_RANGE:
			continue
		los_query.from = eye
		los_query.to = hist_pos + frame.offset[row]
		if space != null and not space.intersect_ray(los_query).is_empty():
			continue
		best_dist = dist
		best = candidate
	return best


# --- melee -----------------------------------------------------------------

## The blade beats. The hit itself goes through the body's own combat so blocks,
## armour, blood and damage numbers are the authored swing's; the art is
## `AbilitySignatures`, drawn on the same cue before this function spends the hit.
func _melee(actor, runner, definition: Dictionary, cue: String, index: int,
		damage: float) -> void:
	var effect: Dictionary = definition.get("effect", {})
	var radius := float(effect.get("radius", 1.7))
	var arc := float(effect.get("arc_degrees", 360.0))
	var ring := str(effect.get("kind", "")) == "melee_ring" or arc >= 359.0
	var require_sight := bool(effect.get("require_sight", not ring))
	# The greatsword's wind-up and the lunge's takeoff are presentation only: the
	# blade gathers speed before the ring cue spends the hit, and the thrust cue,
	# not the dash, is the blow.
	if cue == "wind" or cue == "dash":
		return
	# A travelling skill already swept its lane, so the closing beat shares that
	# victim set and never hits a body the dash passed through twice.
	var victims: Dictionary = {}
	if bool(effect.get("path_damage", false)):
		victims = runner.active_victims
	var run = _bonus_run(actor)
	var family := AbilityRules.type_of(definition)
	var strike_damage := damage
	var extra := 0
	if run != null:
		strike_damage *= run.ability_damage_multiplier(family) \
			* run.engine.melee_damage_multiplier()
		extra = run.ability_cleave(family)
	var id := str(definition.id)
	var event := AbilitySignatures.contact_event(id, index)
	var contact := Callable() if event.is_empty() else _on_melee_contact.bind(actor, id, event, index)
	runner.combat.ability_strike_cleave(radius, arc, strike_damage,
		float(effect.get("stagger", 0.0)), ring, require_sight, victims, extra, contact, runner.direction, definition.element, runner.strike)

func _on_melee_contact(at: Vector3, normal: Vector3, actor, id: String, cue: String, index: int) -> void:
	if cue == "boss_contact":
		_kick_bash(actor)
	else:
		var edge: Vector3 = actor.rig.get_blade_tip("right") if id in ["executioner","amber_hew"] else Vector3.INF
		ActionInk.impact(_fx_parent(), id, at, normal, cue, 1.0, false, index, edge)
	_send_sign(actor, {"id": id}, cue, index, normal, at, false, true)


func _kick_bash(actor) -> void:
	if is_instance_valid(actor) and actor.get("is_local") == true and is_instance_valid(_controller):
		var camera = _controller.get("camera_rig")
		if is_instance_valid(camera): camera.kick_on_contact(actor)


# --- the three-strike wave -------------------------------------------------

## One wave of the necklace's three-strike. Every cue is its own cut with its own
## victim list, so the skill reaches across a rank instead of re-cutting one body:
## the wave stops at `victims_per_wave` (three), the three waves together stop at
## `ABILITY_MAX_VICTIMS` as every activation does. `wave_scales` is the authored
## damage per wave and `wave_sides` says which hand throws it - right, left, then
## both, which is the authored reading of the skill.
func _melee_wave(actor, runner, definition: Dictionary, cue: String, index: int,
		damage: float) -> void:
	if cue != "wave":
		return
	var effect: Dictionary = definition.get("effect", {})
	var scales: Array = effect.get("wave_scales", [])
	var share := float(scales[index]) if index < scales.size() else 1.0
	var radius := float(effect.get("radius", 2.4))
	var arc := float(effect.get("arc_degrees", 130.0))
	var per_wave := int(effect.get("victims_per_wave", 3))
	var run = _bonus_run(actor)
	var family := AbilityRules.type_of(definition)
	var strike_damage := damage * share
	var extra := 0
	if run != null:
		strike_damage *= run.ability_damage_multiplier(family) \
			* run.engine.melee_damage_multiplier()
		extra = run.ability_cleave(family)
	runner.combat.ability_strike(radius, arc, strike_damage,
		float(effect.get("stagger", 0.0)), false, true, {}, per_wave + extra, 0, Callable(), runner.direction, definition.element, runner.strike)


## Bind at release: a projectile may land during another spell or after a
## weapon swap. RunPlayer also binds the floor to reject old receipts.
func projectile_hook(actor, element := Elements.PHYSICAL, poison := 0.0, seconds := Elements.LIFE) -> Callable:
	var run = _bonus_run(actor)
	if run != null and is_instance_valid(run.director):
		return run.hit_hook({}, element, poison, seconds, 0.0, "ranged", actor)
	var source := int(actor.slot)
	var no_innate_bleed := element == Elements.PHYSICAL and is_instance_valid(actor) \
		and is_instance_valid(actor.get("rig")) \
		and (str(actor.rig.get("weapon")) == "bow" or bool(actor.rig.get("staff_active")))
	return func(target, _at: Vector3, paid: float, _crit: bool, _proc: float, fire_share := 0.0) -> void:
		if target.has_meta(&"admin_practice") or poison > 0.0:
			var fire := paid * fire_share
			if not no_innate_bleed:
				practice_elements.apply(target, element, paid - fire, source, null, poison, seconds)
			if fire > 0.0: practice_elements.apply(target, Elements.FIRE, fire, source)


func _physics_process(delta: float) -> void:
	practice_elements.advance(delta)


# --- helpers ---------------------------------------------------------------

func _fx_parent() -> Node3D:
	if _world != null and is_instance_valid(_world):
		return _world
	return get_parent() as Node3D


func _space() -> PhysicsDirectSpaceState3D:
	var parent := _fx_parent()
	if parent == null or not parent.is_inside_tree():
		return null
	var world: World3D = parent.get_world_3d()
	if world == null:
		return null
	return world.direct_space_state


## Keep the missile list valid and bounded: a shot that freed itself (an impact,
## a timeout) is dropped, and the oldest still-listed shot pays for a new one.
func _track(missile: Node) -> void:
	_prune_missiles()
	_missiles.append(missile)
	while _missiles.size() > MAX_MISSILES:
		var oldest = _missiles.pop_front()
		if is_instance_valid(oldest):
			oldest.queue_free()


func _prune_missiles() -> void:
	for index in range(_missiles.size() - 1, -1, -1):
		if not is_instance_valid(_missiles[index]):
			_missiles.remove_at(index)


## Keep the beam list valid and bounded the same way the missile list is: a ray
## that spent its cast (or its caster) has already freed itself.
func _track_beam(ray: Node) -> void:
	_prune_beams()
	_beams.append(ray)
	while _beams.size() > MAX_BEAMS:
		var oldest = _beams.pop_front()
		if is_instance_valid(oldest):
			oldest._stop(true)


func _prune_beams() -> void:
	for index in range(_beams.size() - 1, -1, -1):
		if not is_instance_valid(_beams[index]):
			_beams.remove_at(index)


func _prune_bodies() -> void:
	for index in range(_bodies.size() - 1, -1, -1):
		if not is_instance_valid(_bodies[index]):
			_bodies.remove_at(index)
