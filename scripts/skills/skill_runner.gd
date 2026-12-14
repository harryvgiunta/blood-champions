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

static func launch(world: Node3D, actor, point: Vector3) -> void:
	var id: String = actor.skill_id
	var run = actor.roguelite
	var stage := world
	var copies := 1
	if is_instance_valid(run):
		var director = run.director
		if not is_instance_valid(director) or director.is_client() or not director.is_running() \
				or not is_instance_valid(director.stage) or not director.spend_skill(run):
			return
		stage = director.stage
		copies = run.engine.throw_count()
	var level := Rules.level(actor)
	# The horizontal fan must also reach Blood Spawn (0.76 m tall).
	var at: Vector3 = actor.global_position + Vector3.UP * (0.7 if id == "fan_of_knives" else 1.05)
	Feedback.emit(stage, id, "release", at, Vector3.UP, 0.0, 0.0)
	if id == "ember_edge":
		actor.ember_edge.activate(actor, level, copies)
		return
	var handler: Script
	match id:
		"fan_of_knives", "whirling_axe", "impale", "shield_ricochet", "barrage", "bone_shrapnel":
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
	for i in (1 if shared else copies):
		var cast := Cast.new()
		stage.add_child(cast)
		cast.setup(world, actor, id, handler.new(), at, point, level, i, copies)
