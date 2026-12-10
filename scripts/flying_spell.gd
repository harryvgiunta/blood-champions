extends Node3D
## Shared acoustic pulse fields and volley lifecycle. Sonar owns flight/rendering.
signal finished

const Fire = preload("res://scripts/warband/demon_fire.gd")
const AudioCue = preload("res://scripts/audio/sfx.gd")
const SOUNDWAVE := "flying_soundwave"
const SONAR_LIFE := 5.0
const SKIN := 0.015

var spell := SOUNDWAVE
var velocity := Vector3.ZERO
var radius := 0.16
var damage := 9.0
var caster: Node3D
var slot := 0
var replica := false
var spent := false
var life := SONAR_LIFE
var _sweep: ShapeCast3D

class Volley extends Node3D:
	signal finished
	signal echoed(event: Dictionary)
	var remaining := 0
	var ended := false
	var replica := false
	var caster: Node3D
	var spell := SOUNDWAVE
	var boss := false
	var revision := 0
	var origin := Vector3.ZERO
	var shots: Array[Node3D] = []
	var projectile_script: Script
	var _echo_pending := false
	var _assembling := true

	func child_finished() -> void:
		remaining -= 1
		if remaining == 0 and not _assembling: finish()

	func note_echo() -> void:
		if replica or ended or _echo_pending: return
		_echo_pending = true
		flush_echo.call_deferred()

	func flush_echo() -> void:
		_echo_pending = false
		if ended: return
		revision += 1
		var states: Array[Dictionary] = []
		for i in shots.size():
			var shot = shots[i]
			states.append(shot.acoustic_state() if is_instance_valid(shot) and not shot.spent else {"slot": i, "spent": true})
		echoed.emit({"cue": "echo", "spell": spell, "revision": revision,
			"at": origin, "boss": boss, "shots": states})

	func apply_echo(event: Dictionary, elapsed: float) -> void:
		if not replica or ended: return
		revision = int(event.get("revision", 0))
		_assembling = true
		for row: Dictionary in event.shots:
			var index := int(row.slot)
			var shot = shots[index] if index < shots.size() else null
			if bool(row.get("spent", false)) or float(row.get("age", 0.0)) + elapsed >= SONAR_LIFE:
				if is_instance_valid(shot): shot.finish()
				continue
			if not is_instance_valid(shot) or shot.spent:
				shot = add_shot(row)
			else:
				shot.apply_acoustic_state(row)
			shot.advance_mirror(elapsed)
		_assembling = false
		if remaining == 0: finish()

	func add_shot(row: Dictionary):
		var shot = projectile_script.new()
		shot.slot = int(row.get("slot", shots.size()))
		shot.spell = spell
		shot.velocity = row.velocity
		shot.radius = float(row.radius)
		shot.damage = float(row.damage)
		shot.caster = caster
		shot.replica = replica
		shot.position = row.get("at", origin)
		shot.finished.connect(child_finished)
		shot.echoed.connect(note_echo)
		if shots.size() <= shot.slot: shots.resize(shot.slot + 1)
		shots[shot.slot] = shot
		remaining += 1
		add_child(shot)
		shot.global_position = row.get("at", origin)
		shot.apply_acoustic_state(row)
		return shot

	func finish() -> void:
		if ended: return
		ended = true
		for child in get_children(): child.set_physics_process(false)
		finished.emit()
		queue_free()

static func launch_volley(parent: Node3D, event: Dictionary, owner_body: Node3D,
		visual_only := false, audible := true) -> Volley:
	var group := Volley.new()
	group.name = "FlyingVolley"
	group.top_level = true
	group.replica = visual_only
	group.caster = owner_body
	group.spell = str(event.spell)
	group.projectile_script = load("res://scripts/sonar_pulse.gd")
	group.boss = bool(event.get("boss", false))
	group.origin = event.at
	group.revision = int(event.get("revision", 0))
	parent.add_child(group)
	var cue := "bat_screech_boss" if group.boss else "bat_screech"
	if audible: AudioCue.play(cue, event.at)
	for index in event.shots.size():
		var row: Dictionary = event.shots[index]
		if bool(row.get("spent", false)): continue
		group.add_shot(row.merged({"slot": index}) if not row.has("slot") else row)
	group._assembling = false
	if group.remaining == 0: group.finish()
	return group

static func mirror(parent: Node3D, event: Dictionary, age: float) -> Node3D:
	if age >= SONAR_LIFE: return null
	var group := launch_volley(parent, event, null, true, event.cue == "release" and age <= 0.08)
	for child in group.get_children(): child.advance_mirror(age)
	return null if group.ended else group

static func make():
	return load("res://scripts/sonar_pulse.gd").new()


func finish() -> void:
	if spent:
		return
	spent = true
	_retire()

func _retire() -> void:
	set_physics_process(false)
	finished.emit()
	queue_free()

func _face() -> void:
	if velocity.length_squared() > 0.000001:
		look_at(global_position + velocity, Vector3.RIGHT if absf(velocity.normalized().y) > 0.99 else Vector3.UP)


