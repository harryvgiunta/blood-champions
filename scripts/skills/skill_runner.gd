extends RefCounted
## Only the authority chooses an aim point, pays for the release and rolls copies.
## Throw keeps its existing physical item, recovery, prediction and hit receipts.
const Rules = preload("res://scripts/skills/skill_rules.gd")
const Cast = preload("res://scripts/skills/skill_cast.gd")
const Feedback = preload("res://scripts/skills/skill_feedback.gd")
const Projectiles = preload("res://scripts/skills/skill_projectiles.gd")
const Martial = preload("res://scripts/skills/skill_martial.gd")
const Fields = preload("res://scripts/skills/skill_fields.gd")
const Necromancy = preload("res://scripts/skills/skill_necromancy.gd")
const Effects = preload("res://scripts/skills/skill_effects.gd")
const Boys = preload("res://scripts/skills/the_boys.gd")
const Pyromancer = preload("res://scripts/skills/pyromancer.gd")

static func launch(world: Node3D, actor, point: Vector3, secondary := false) -> void:
	if not actor.authoritative or not actor.alive or actor.downed or actor.floor_pending: return
	var id: String = actor.skill_for(secondary)
	if actor.is_boy and id == "the_boys": return
	var run = actor.roguelite
	var stage := world
	var copies := 1
	if is_instance_valid(run):
		var director = run.director
		if not is_instance_valid(director) or director.is_client() or not director.is_running() \
				or not is_instance_valid(director.stage) or not director.spend_skill(run, secondary):
			return
		stage = director.stage
		copies = run.engine.throw_count()
	var level := Rules.level(actor)
	# The horizontal fan must also reach Blood Spawn (0.76 m tall).
	var at: Vector3 = actor.global_position + Vector3.UP * (0.7 if id == "fan_of_knives" else 1.05)
	Feedback.emit(stage, id, "release", at, Vector3.UP, 0.0, 0.0)
	var handler: Script
	match id:
		"ember_edge":
			actor.ember_edge.activate(actor, level, copies)
			return
		"ambush", "fly", "avatar":
			actor.skill_effects.activate(actor, id)
			Feedback.emit(stage, id, "storm" if id == "fly" else "ring", actor.global_position, -actor.rig.global_basis.z, 1.35, 0.58)
			return
		"the_boys":
			Boys.summon(world, stage, actor, level)
			return
		"pyromancer":
			actor.skill_effects.root_left = Pyromancer.CHANNEL
			actor.roll.reset()
			actor.slide.reset()
			handler = Pyromancer
		"grapple_hook":
			actor.slide.reset()
			actor.roll.reset()
			actor.skill_effects.grapple.launch(secondary)
			copies = 1 # Only one tether can control this body.
			handler = Projectiles
		"fan_of_knives", "whirling_axe", "impale", "shield_ricochet", "barrage", "bone_shrapnel", "big_arrow":
			handler = Projectiles
		"earthsplitter", "blade_dance", "earthquake", "bladestorm":
			handler = Martial
		"raise_dead", "soul_harvest", "corpse_explosion":
			handler = Necromancy
		"arrow_rain", "meteor", "fire_tornado", "fire_nova", "flame_wall", "phoenix", "bone_prison":
			handler = Fields
		_:
			return
	# These two effects must claim each spirit once, even for a triple release.
	var shared := id in ["raise_dead", "corpse_explosion"]
	var strike := Effects.commit(actor)
	for i in (1 if shared else copies):
		var cast := Cast.new()
		stage.add_child(cast)
		cast.setup(world, actor, id, handler.new(), at, point, level, i, copies, secondary, strike)
