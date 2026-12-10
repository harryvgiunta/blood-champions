extends SceneTree
## Real receiver, volley and physics bodies; receipt order never grants authority.
const Mirror = preload("res://scripts/roguelite/infernal_mirror.gd")
const Spell = preload("res://scripts/flying_spell.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const DT := 1.0 / 60.0
var field: Node3D
var effects: Node3D
var mirror
var audio
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("SONAR_ECHO_FAIL " + message)

func run() -> void:
	audio = root.get_node("Audio")
	for rehearsal in [_revision_order, _slot_snapshots, _late_join, _terminal_order, _retention, _visual_only]:
		field = Node3D.new()
		root.add_child(field)
		effects = Node3D.new()
		field.add_child(effects)
		mirror = Mirror.new()
		await rehearsal.call()
		mirror.clear()
		field.free()
		await process_frame
	await audio.finish_playback()
	print("SONAR_ECHO_REPLICATION_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _packet(revision := 1, serial := 1) -> Dictionary:
	var returning := revision > 0
	return {"mob": "SonarReplay", "cast": serial, "cue": "echo" if returning else "release",
		"revision": revision, "spell": Spell.SOUNDWAVE, "boss": false,
		"at": Vector3(0, 1, 0), "shots": [{"slot": 3, "at": Vector3(0, 1, -8) if returning else Vector3(0, 1, 0),
			"velocity": Vector3.BACK * 10.0 if returning else Vector3.FORWARD * 10.0,
			"radius": 0.8 if returning else 0.38, "damage": 19.0,
			"travelled": 8.0 if returning else 0.0, "segment_distance": 0.0,
			"energy": 0.65 if returning else 1.0,
			"reflections": 1 if returning else 0, "echo": returning,
			"age": 0.8 if returning else 0.0, "spent": false}]}

func _group(serial := 1):
	return mirror._mobs.get("SonarReplay", {}).get("casts", {}).get(serial, {}).get("node")

func _pulses(group) -> Array:
	var pulses := []
	if not is_instance_valid(group):
		return pulses
	for child in group.get_children():
		if child is Spell and not child.is_queued_for_deletion():
			child.set_physics_process(false)
			pulses.append(child)
	return pulses

func _revision_order() -> void:
	var echo := _packet(2)
	audio.last_event = ""
	mirror.receive(effects, echo)
	var group = _group()
	var pulses := _pulses(group)
	check(pulses.size() == 1, "echo before release constructs one actual return front")
	if pulses.size() != 1: return
	var pulse = pulses[0]
	check(pulse.replica and pulse.echo and pulse.reflections == 1
		and pulse.global_position.is_equal_approx(echo.shots[0].at)
		and pulse.velocity.is_equal_approx(echo.shots[0].velocity),
		"first echo restores the reflected position and direction, not the mouth")
	check(audio.last_event == "", "echo-only construction never plays the launch sound")
	pulse._flight(0.1)
	var advanced: Vector3 = pulse.global_position
	var radius: float = pulse.radius
	var energy: float = pulse.energy
	mirror.receive(effects, echo)
	mirror.receive(effects, _packet(1))
	mirror.receive(effects, _packet(0))
	check(_group() == group and _pulses(group) == [pulse] and effects.get_child_count() == 1,
		"duplicates, older echoes and delayed release keep the original volley and pulse")
	check(pulse.global_position.is_equal_approx(advanced) and is_equal_approx(pulse.radius, radius)
		and is_equal_approx(pulse.energy, energy), "reordered receipts cannot rewind a moving wave")
	check(audio.last_event == "", "duplicate echoes and late release remain silent")
	var newer := _packet(3)
	newer.shots[0].merge({"at": Vector3(2, 1, -5), "velocity": Vector3.LEFT * 12.0,
		"radius": 1.3, "energy": 0.41, "travelled": 14.0, "age": 1.4, "reflections": 2}, true)
	mirror.receive(effects, newer)
	check(_group() == group and _pulses(group) == [pulse], "a newer echo updates live nodes in place")
	check(pulse.global_position.is_equal_approx(newer.shots[0].at)
		and pulse.velocity.is_equal_approx(newer.shots[0].velocity)
		and is_equal_approx(pulse.radius, 1.3) and is_equal_approx(pulse.energy, 0.41)
		and is_equal_approx(pulse.travelled, 14.0) and pulse.reflections == 2,
		"new revision applies pose, radius, energy and accumulated travel")
	var next := _packet(4)
	next.shots[0].merge({"at": Vector3(2, 1, -4), "velocity": Vector3.BACK * 10.0,
		"travelled": 15.0, "age": 1.5, "radius": 1.4, "energy": 0.38}, true)
	mirror.receive(effects, next, 0.1)
	check(_group() == group and pulse.global_position.distance_to(Vector3(2, 1, -3)) < 0.01
		and pulse.wave_radius() > 1.4 and pulse.visible_energy() < 0.38,
		"updating an existing volley integrates only the age of the new echo")
	check(audio.last_event == "", "new echo revisions do not replay the call sound")
	var group_ref: WeakRef = weakref(group)
	var pulse_ref: WeakRef = weakref(pulse)
	mirror.clear()
	check(group.is_queued_for_deletion() and not group.visible, "clear immediately hides and retires live waves")
	await process_frame
	await process_frame
	check(group_ref.get_ref() == null and pulse_ref.get_ref() == null and effects.get_child_count() == 0,
		"clear frees both the volley and its pulse")

func _slot_snapshots() -> void:
	var echo := _packet(1)
	var second: Dictionary = echo.shots[0].duplicate()
	second.slot = 8
	second.at = Vector3(4, 1, -8)
	echo.shots.append(second)
	mirror.receive(effects, echo)
	var group = _group()
	var pulses := _pulses(group)
	check(pulses.size() == 2, "a self-contained multi-shot echo restores both live fronts")
	if pulses.size() != 2: return
	var retired = pulses[0] if pulses[0].global_position.x == 0.0 else pulses[1]
	var survivor = pulses[1] if retired == pulses[0] else pulses[0]
	var newer := echo.duplicate(true)
	newer.revision = 2
	newer.shots[0].spent = true
	newer.shots[1].merge({"at": Vector3(5, 1, -7), "radius": 1.2, "energy": 0.4}, true)
	newer.shots.reverse()
	mirror.receive(effects, newer)
	check(_group() == group and _pulses(group) == [survivor] and retired.is_queued_for_deletion(),
		"reordered snapshot rows update by slot and retire only the spent sibling")
	check(survivor.global_position.is_equal_approx(Vector3(5, 1, -7))
		and is_equal_approx(survivor.radius, 1.2) and is_equal_approx(survivor.energy, 0.4),
		"the surviving slot receives its own pose and energy after array reorder")
	mirror.receive(effects, newer)
	mirror.receive(effects, echo)
	check(_pulses(group) == [survivor], "duplicate and older snapshots cannot revive a spent sibling")

func _late_join() -> void:
	var echo := _packet(4)
	echo.shots[0].merge({"at": Vector3(12, 1, -8), "age": 3.0, "travelled": 65.0}, true)
	mirror.receive(effects, echo, 0.2)
	var pulses := _pulses(_group())
	check(pulses.size() == 1, "late join accepts a still-live sonar older than ordinary missile lifetime")
	if pulses.size() == 1:
		var pulse = pulses[0]
		check(pulse.global_position.distance_to(Vector3(12, 1, -6)) < 0.01
			and is_equal_approx(pulse.travelled, 67.0),
			"late join advances from the latest echo snapshot instead of the mouth or original release")
		check(pulse.wave_radius() > float(echo.shots[0].radius) and pulse.visible_energy() < float(echo.shots[0].energy),
			"late join continues expansion and dissipation during transport age")
	var spent := _packet(5, 2)
	spent.shots[0].spent = true
	check(Spell.mirror(effects, spent, 0.0) == null, "an all-spent snapshot has no mirror volley")
	mirror.receive(effects, spent)
	mirror.receive(effects, _packet(0, 2))
	check(not is_instance_valid(_group(2)), "spent latest snapshot also fences out the delayed release")
	var expired := _packet(5, 3)
	expired.shots[0].age = 4.95
	check(Spell.mirror(effects, expired, 0.1) == null, "snapshot age plus transport age expires at five seconds")
	mirror.receive(effects, expired, 0.1)
	check(not is_instance_valid(_group(3)), "expired late join does not restart an echo")

func _terminal_order() -> void:
	for cue in ["end", "cancel"]:
		var serial := 1 if cue == "end" else 2
		var terminal := {"mob": "SonarReplay", "cast": serial, "spell": Spell.SOUNDWAVE, "cue": cue}
		mirror.receive(effects, terminal)
		mirror.receive(effects, _packet(9, serial))
		mirror.receive(effects, _packet(0, serial))
		check(not is_instance_valid(_group(serial)) and effects.get_child_count() == 0,
			cue + " before echo blocks reconstruction regardless of revision")
	var launch := _packet(0, 3)
	audio.last_event = ""
	mirror.receive(effects, launch)
	var group = _group(3)
	var pulses := _pulses(group)
	check(pulses.size() == 1 and audio.last_event == "bat_screech", "fresh release still plays its one call cue")
	audio.last_event = ""
	mirror.receive(effects, launch)
	mirror.receive(effects, _packet(1, 3))
	check(_group(3) == group and _pulses(group) == pulses and audio.last_event == "",
		"release then echo keeps its volley without repeating the call")
	mirror.receive(effects, {"mob": "SonarReplay", "cast": 3, "spell": Spell.SOUNDWAVE, "cue": "end"})
	mirror.receive(effects, _packet(99, 3))
	mirror.receive(effects, {"mob": "SonarReplay", "cast": 3, "spell": Spell.SOUNDWAVE, "cue": "cancel"})
	check(not is_instance_valid(_group(3)) and group.is_queued_for_deletion(),
		"end retires a live echo and cancel stays terminal after newer reordered contacts")
	await process_frame
	await process_frame
	check(effects.get_child_count() == 0, "terminal receipts leave no live volley")

func _retention() -> void:
	mirror.receive(effects, _packet(1))
	var sonar = _group()
	_pulses(sonar)
	var fireball := {"mob": "SonarReplay", "cast": 2, "cue": "release", "spell": "fireball",
		"at": Vector3(0, 1, 0), "target": Vector3(0, 1, -14), "forward": Vector3.FORWARD}
	mirror.receive(effects, fireball, 0.1)
	var ordinary_group = _group(2)
	mirror.receive(effects, {"mob": "SonarReplay", "cast": 10, "spell": "fireball", "cue": "end"})
	check(_group() == sonar and not sonar.is_queued_for_deletion(),
		"nine later casts cannot evict a still-flying sonar")
	check(ordinary_group.is_queued_for_deletion() and not is_instance_valid(_group(2)),
		"ordinary hostile fire retains its eight-cast window")
	mirror.receive(effects, _packet(2))
	check(_group() == sonar, "a retained sonar still accepts a new reflection")
	var spray_backlog := 1 + ceili(Spell.SONAR_LIFE / 0.10)
	mirror.receive(effects, {"mob": "SonarReplay", "cast": spray_backlog, "spell": Spell.SOUNDWAVE, "cue": "end"})
	check(_group() == sonar and not sonar.is_queued_for_deletion(),
		"a sustained spray cannot evict a still-flying call or its echo")
	mirror.receive(effects, {"mob": "SonarReplay", "cast": Mirror.SONAR_WINDOW, "spell": Spell.SOUNDWAVE, "cue": "end"})
	check(_group() == sonar, "the oldest in-window sonar remains live")
	mirror.receive(effects, {"mob": "SonarReplay", "cast": Mirror.SONAR_WINDOW + 1, "spell": Spell.SOUNDWAVE, "cue": "end"})
	mirror.receive(effects, _packet(100))
	check(sonar.is_queued_for_deletion() and not is_instance_valid(_group()),
		"history eviction stays bounded and a stale echo cannot resurrect it")

func _visual_only() -> void:
	var target := Body.new()
	target.authoritative = true
	field.add_child(target)
	target.configure(0, "SonarTarget", Vector3(0, 0, -2))
	target.set_physics_process(false)
	target.rig.set_physics_process(false)
	var wall := StaticBody3D.new()
	wall.position = Vector3(0, 1, -4)
	wall.collision_layer = 1
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(5, 3, 0.2)
	collider.shape = box
	wall.add_child(collider)
	field.add_child(wall)
	await physics_frame
	var health: float = target.health
	var stamina: float = target.stamina
	var launch := _packet(0)
	launch.shots[0].velocity = Vector3.FORWARD * 27.0
	mirror.receive(effects, launch, 0.1)
	var group = _group()
	var pulses := _pulses(group)
	check(pulses.size() == 1, "visual-only launch creates a real sonar beside actual body and wall colliders")
	if pulses.size() != 1: return
	var pulse = pulses[0]
	for i in 12:
		if not pulse.spent: pulse._flight(DT)
	check(target.health == health and target.stamina == stamina,
		"guest flight across a real party body and wall cannot book damage or shield cost without echo receipts")
	var echo := _packet(1)
	echo.shots[0].merge({"at": Vector3(0, 1, -3.4), "velocity": Vector3.BACK * 27.0,
		"radius": 0.7, "travelled": 4.0, "age": 0.4}, true)
	mirror.receive(effects, echo, 0.1)
	pulses = _pulses(_group())
	check(pulses.size() == 1, "observed reflected snapshot reconstructs or updates its visual front")
	if pulses.size() == 1:
		for i in 6:
			if not pulses[0].spent: pulses[0]._flight(DT)
	mirror.receive(effects, echo)
	check(target.health == health and target.stamina == stamina,
		"receiving, integrating and duplicating a reflected contact never grants guest damage authority")
