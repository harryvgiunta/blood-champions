extends RefCounted
## A receipt contains presentation only. Guests never run the targeting,
## movement or damage code, even for skills that continue over many frames.
const Rules = preload("res://scripts/skills/skill_rules.gd")
const Fx = preload("res://scripts/skills/skill_fx.gd")
const Receipts = preload("res://scripts/warband/combat_receipts.gd")
const Sounds = preload("res://scripts/audio/sfx.gd")

static func emit(parent: Node3D, id: String, kind: String, at: Vector3, to: Vector3, size: float, seconds: float) -> void:
	play(parent, at, id, kind, to, size, seconds)
	if Receipts.recording:
		Receipts.record_fx("skill", at, [id, kind, to, size, seconds])

static func play(parent: Node3D, at: Vector3, id: String, kind: String, to: Vector3, size: float, seconds: float) -> void:
	if not is_instance_valid(parent): return
	if kind == "release":
		Sounds.play(Rules.SKILLS[id].sound, at)
		return
	if kind == "impact":
		match id:
			"ambush": Sounds.play("ambush_hit", at)
			"meteor": Sounds.play("cinder_land", at)
			"corpse_explosion": Sounds.play("burst", at)
	if DisplayServer.get_name() != "headless":
		Fx.play(parent, id, kind, at, to, size, seconds)
