extends SceneTree
## Scoped, deterministic rehearsals of the real flight hooks and swept missiles.
## Run after importing the two authored GLBs; there is no substitute visual.
const Flying = preload("res://scripts/flying_mob.gd")
const Sonar = preload("res://scripts/sonar_pulse.gd")
const Spell = preload("res://scripts/flying_spell.gd")
const BookSpell = preload("res://scripts/grimoire_spell.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const Mirror = preload("res://scripts/roguelite/infernal_mirror.gd")
const ArenaNav = preload("res://scripts/roguelite/arena_navigation.gd")
const DT := 1.0 / 60.0
var field: Node3D
var failures := 0
var checks := 0

class Victim extends CharacterBody3D:
	var alive := true
	var downed := false
	var hits: Array[float] = []
	var attacker: Node3D
	func get_aim_position() -> Vector3:
		return global_position + Vector3.UP
	func take_damage(amount: float, _source: int) -> void:
		hits.append(amount)
	func note_attacker(body: Node3D) -> void:
		attacker = body

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, text: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FLYING_FAIL " + text)

func run() -> void:
	for rehearsal in [_range_and_spread, _flight_band, _spray_windows, _bosses, _books, _book_limits,
			_book_interruptions, _interruptions, _wall_bounce, _pillar_bounce, _side_wall_echo,
			_damage, _mob_echo, _shield, _replication, _death]:
		field = Node3D.new()
		root.add_child(field)
		_box(Vector3(0, -0.5, 0), Vector3(100, 1, 100))
		await physics_frame
		await rehearsal.call()
		field.free()
		await process_frame
	print("FLYING_MOBS_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _box(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = at
	body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	field.add_child(body)
	return body

func _victim(at: Vector3) -> Victim:
	var body := Victim.new()
	body.position = at
	body.collision_layer = 4
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.3
	capsule.height = 1.8
	shape.shape = capsule
	shape.position.y = 0.9
	body.add_child(shape)
	field.add_child(body)
	return body

func _mob(id: String, target: CharacterBody3D, ranked := false):
	var mob := Flying.new()
	mob.mob_id = id
	mob.player = target
	mob.targets = [target]
	mob.safe_center = Vector3(10000, 0, 10000)
	mob.wave_pursuit = true
	field.add_child(mob)
	if ranked: mob.apply_rank(true)
	mob.place_in_flight(Vector3.ZERO)
	mob.set_physics_process(false)
	mob._target = target
	mob._senses.target = target
	mob._senses.seen = true
	mob._attack_cooldown = 0.0
	mob._enter("CIRCLE")
	return mob

func _begin(mob) -> void:
	mob._attack_cooldown = 0.0
	mob._enter("CIRCLE")
	mob._cast_step(mob.global_position.distance_to(mob._target.global_position), Vector3.FORWARD)
	check(mob.casting(), "visible quarry starts a real CAST through the shared brain hook")

func _events(mob) -> Array:
	var events: Array = []
	mob.fire_stage.connect(func(event: Dictionary) -> void:
		events.append(event)
		if event.cue == "release" and not event.get("book", false):
			for child in mob._volleys[event.cast].get_children():
				child.set_physics_process(false))
	return events

func _releases(events: Array) -> Array:
	return events.filter(func(e: Dictionary) -> bool: return e.cue == "release")

func _flight_band() -> void:
	# Real arena ownership activates the shared steering support checks. A
	# flyer must still cross freely several metres above that ground navmesh.
	var navigation := ArenaNav.new()
	var mesh := NavigationMesh.new()
	mesh.set_vertices(PackedVector3Array([Vector3(-40, 0, -40), Vector3(-40, 0, 40),
		Vector3(40, 0, 40), Vector3(40, 0, -40)]))
	mesh.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	navigation.navigation_mesh = mesh
	field.add_child(navigation)
	var target := _victim(Vector3(0, 0, -11))
	for ranked in [false, true]:
		var mob = _mob("screech_bat", target, ranked)
		mob._rng.seed = 419
		await physics_frame
		var wing: Vector3 = mob.get_aim_position() + Vector3.RIGHT * 0.4 * mob._rank_size
		var ray := PhysicsRayQueryParameters3D.create(wing + Vector3.BACK * 4.0, wing + Vector3.FORWARD * 4.0, 2)
		check(field.get_world_3d().direct_space_state.intersect_ray(ray).get("collider") == mob,
			"bat rank=%s takes a shot through the inner wing, clear of the torso" % ranked)
		var first: Vector3 = mob.position
		var previous := first
		var minimum := first
		var maximum := first
		var travelled := 0.0
		var casting_travel := 0.0
		for i in 720:
			# Movement remains live through every attack phase, not just CIRCLE.
			mob.state = ["CIRCLE", "CAST", "RECOVER"][int(i / 120) % 3]
			mob._drive(DT)
			var at: Vector3 = mob.position
			travelled += Vector2(at.x - previous.x, at.z - previous.z).length()
			if mob.state == "CAST": casting_travel += at.distance_to(previous)
			minimum = minimum.min(at)
			maximum = maximum.max(at)
			previous = at
		check(travelled > 24.0 and Vector2(maximum.x - minimum.x, maximum.z - minimum.z).length() > 8.0,
			"bat rank=%s travels real crossing distances through the arena" % ranked)
		check(maximum.y - minimum.y > 0.8 and minimum.y >= mob.flight_clearance() - 0.15,
			"bat rank=%s changes its hittable root altitude by metres above terrain" % ranked)
		check(casting_travel > 1.5, "bat keeps flying throughout sustained CAST rather than parking")
		check(mob.scale.is_equal_approx(Vector3.ONE), "flight never scales the physics root")
		mob.free()
	# A low roof and an arena-spanning wall constrain actual capsule motion.
	_box(Vector3(4, 10, 0), Vector3(0.3, 20, 100))
	_box(Vector3(0, 8, 0), Vector3(100, 0.4, 100))
	await physics_frame
	for ranked in [false, true]:
		var mob = _mob("screech_bat", target, ranked)
		mob.flight_goal = Vector3(12, 20, -15)
		mob.flight_goal_left = 100.0
		var start: Vector3 = mob.position
		var wall_clear := true
		var roof_clear := true
		for i in 240:
			mob._drive(DT)
			wall_clear = wall_clear and mob.position.x + float(mob.profile.radius) <= 3.87
			roof_clear = roof_clear and mob.position.y + float(mob.profile.height) <= 7.82
		check(wall_clear and roof_clear, "bat rank=%s stays below the ceiling and cannot cross a wall" % ranked)
		check(mob.position.distance_to(start) > 5.0, "blocked flight steers along cover instead of parking")
		mob.free()
	var mob = _mob("screech_bat", target)
	_box(Vector3(0, 0.5, 0), Vector3(8, 1, 8))
	mob.position = Vector3(0, 2.5, 0)
	mob.state = "STAGGER"
	await physics_frame
	for i in 70: mob._drive(DT)
	check(absf(mob.position.y - 2.1) < 0.12, "flight clearance follows a raised terrain deck")
	check(mob.head_hitbox_center().y > mob.position.y and mob.head_hit_profile().x >= 0.19,
		"flight keeps a reachable authored head zone above its body")

func _advance_to(mob, seconds: float) -> void:
	while mob.state == "CAST" and mob._state_time < seconds - 0.0000001:
		mob._advance_cast(minf(0.01, seconds - mob._state_time))

func _spray_windows() -> void:
	var target := _victim(Vector3(0, 0, -11))
	for ranked in [false, true]:
		var mob = _mob("screech_bat", target, ranked)
		mob._rng.seed = 751
		var selected: Array[float] = []
		for i in 12:
			_begin(mob)
			selected.append(mob.spray_duration)
			check(mob.spray_duration >= (2.5 if ranked else 0.3) and mob.spray_duration <= (4.0 if ranked else 2.0),
				"authority chooses each spray inside its rank's duration interval")
			mob._cancel_cast()
		check(selected.max() - selected.min() > 0.5, "successive attacks select different active windows")
		mob.free()
		for duration: float in ([2.5, 4.0] if ranked else [0.3, 2.0]):
			mob = _mob("screech_bat", target, ranked)
			mob._rng.seed = 751
			var events := _events(mob)
			var times: Array[float] = []
			var yaw_offsets: Array[float] = []
			var pitch_offsets: Array[float] = []
			mob.fire_stage.connect(func(event: Dictionary) -> void:
				if event.cue != "release": return
				times.append(mob._state_time)
				var aim := (target.get_aim_position() - Vector3(event.at)).normalized()
				var flat_aim := Vector3(aim.x, 0, aim.z).normalized()
				for shot: Dictionary in event.shots:
					var v := Vector3(shot.velocity).normalized()
					yaw_offsets.append(flat_aim.signed_angle_to(Vector3(v.x, 0, v.z).normalized(), Vector3.UP))
					pitch_offsets.append(asin(v.y) - asin(aim.y))
					if not ranked:
						check(v.dot(aim) > 0.72, "ordinary spray aims at the live quarry, not its original position"))
			_begin(mob)
			mob.spray_duration = duration
			mob._advance_cast(0.499)
			check(times.is_empty() and mob.state == "CAST", "the entire 0.5s anticipation remains shot-free")
			mob._advance_cast(0.001)
			check(times.size() == 1 and absf(times[0] - 0.5) < 0.00001, "spray starts at the exact tell boundary")
			# Turn the quarry ninety degrees after release; every later group aims afresh.
			target.position = Vector3(11, 0, 0)
			_advance_to(mob, 0.5 + duration - 0.001)
			check(mob.state == "CAST" and mob.casting(), "CAST includes all %.2fs of the selected active window" % duration)
			mob._advance_cast(0.001)
			check(mob.state == "RECOVER" and not mob.casting(), "%.2fs active boundary enters RECOVER, not CIRCLE" % duration)
			var count := times.size()
			mob._advance_cast(1.0)
			check(times.size() == count, "finished spray never releases another group")
			mob._advance_strike(0.349)
			check(mob.state == "RECOVER", "recovery holds for the full 0.35s")
			mob._advance_strike(0.001001)
			check(mob.state == "CIRCLE", "recovery returns to ordinary flight at 0.35s")
			var max_gap := 0.36 if ranked else 0.32
			check(times[-1] < 0.5 + duration and times[-1] >= 0.5 + duration - max_gap - 0.011,
				"spray spans the selected duration without any shot on or beyond its closing boundary")
			var gaps: Array[float] = []
			for i in range(1, times.size()):
				var gap := times[i] - times[i - 1]
				gaps.append(gap)
				check(gap >= (0.24 if ranked else 0.20) - 0.011 and gap <= max_gap + 0.011,
					"release cadence stays sparse and within its randomized interval")
			if duration >= 2.0:
				check(gaps.max() - gaps.min() >= 0.02, "cadence varies during one sustained spray")
				check(yaw_offsets.max() - yaw_offsets.min() > (4.8 if ranked else 0.5)
					and pitch_offsets.max() - pitch_offsets.min() > 0.25, "spray varies both yaw and pitch across its active span")
			for event: Dictionary in _releases(events):
				check(event.shots.size() == (3 if ranked else 1), "each release is one normal wave or a sparse three-wave boss batch")
				for shot: Dictionary in event.shots:
					check(is_equal_approx(Vector3(shot.velocity).length(), 23.0 if ranked else 27.0),
						"randomized direction preserves the acoustic flight speed")
			if ranked:
				check(times[-1] - times[0] > 2.0, "even the shortest boss spray lasts longer than any ordinary spray")
				check(yaw_offsets.min() >= deg_to_rad(-165.01) and yaw_offsets.max() <= deg_to_rad(165.01),
					"boss batches sample the 330-degree sector while leaving the rear escape gap")
			mob.rest(true)
			mob.free()
			target.position = Vector3(0, 0, -11)
	# A delayed physics tick after the whole window cannot burst stale shots.
	var late = _mob("screech_bat", target)
	var events := _events(late)
	_begin(late)
	late.spray_duration = 0.3
	late._advance_cast(0.81)
	check(_releases(events).is_empty() and late.state == "RECOVER", "a skipped active window emits no post-window backlog")
	_begin(late)
	late.spray_duration = 2.0
	late._advance_cast(1.0)
	check(_releases(events).size() == 1, "a delayed active tick releases one sparse group, not a catch-up burst")
	late._advance_cast(0.001)
	check(_releases(events).size() == 1, "late release cadence starts from actual firing time without a backlog")
	late.fire_stage.connect(func(event: Dictionary) -> void:
		if event.cue == "release": late.stagger(0.5))
	late._advance_cast(0.32)
	late._advance_cast(1.0)
	check(_releases(events).size() == 2 and late.state == "STAGGER",
		"an interruption during the release callback cannot schedule further spray groups")

func _bosses() -> void:
	var target := _victim(Vector3(0, 0, -11))
	for species in ["screech_bat", "cursed_grimoire"]:
		var mob = _mob(species, target, true)
		var size := 5.0 if species == "screech_bat" else 3.0
		var base: Dictionary = Flying.FLYING_PROFILES[species]
		check(mob.scale.is_equal_approx(Vector3.ONE) and mob._visual.scale.is_equal_approx(Vector3.ONE * size),
			"boss %s scales only its visual subtree" % species)
		check(is_equal_approx(mob._collision.shape.radius, float(base.radius) * size)
			and is_equal_approx(mob._collision.shape.height, float(base.height) * size),
			"boss %s explicitly enlarges its collision volume" % species)
		mob.apply_rank(true)
		check(is_equal_approx(mob._collision.shape.radius, float(base.radius) * size), "repeated boss setup cannot compound size")
		var events := _events(mob)
		_begin(mob)
		mob._advance_cast(0.5)
		var releases := _releases(events)
		if species == "screech_bat":
			check(releases.size() == 1, "boss bat starts one grouped volley")
			if not releases.is_empty():
				var shots: Array = releases[0].shots
				check(shots.size() == 3, "boss starts its sustained spray with a sparse three-wave batch")
				for shot: Dictionary in shots:
					check(float(shot.radius) > 0.38, "boss bat emits larger expanding wavefronts")
		else:
			check(releases.size() >= 4 and releases.size() <= 6, "boss book releases four to six existing spells together")
			var enlarged := 0
			for event: Dictionary in releases:
				if is_equal_approx(float(event.row.size), 1.45): enlarged += 1
				else: check(is_equal_approx(float(event.row.size), 1.0), "remaining boss spells retain their ordinary authored size")
			check(enlarged == ceili(float(releases.size()) * 0.5), "half the boss selection is visibly enlarged")
		mob.rest(true)
		mob.free()

func _books() -> void:
	var target := _victim(Vector3(0, 0, -11))
	for ranked in [false, true]:
		var first_sequence: Array = []
		var seen: Dictionary = {}
		var combinations: Dictionary = {}
		for replay in 2:
			var mob = _mob("cursed_grimoire", target, ranked)
			mob._rng.seed = 7129
			# Exercise the owner's difficulty damage and elite multiplier rather
			# than only the unscaled catalog defaults.
			mob.profile.damage = 20.0
			if not ranked: mob._rank_power = 1.35
			var events := _events(mob)
			for opening in 16:
				events.clear()
				_begin(mob)
				var tells := events.filter(func(e: Dictionary) -> bool: return e.cue == "begin")
				check(tells.size() >= (4 if ranked else 2) and tells.size() <= (6 if ranked else 3),
					"book rank=%s selects its distinct spell count at commitment" % ranked)
				var ids: Array[String] = []
				var casts: Dictionary = {}
				var aims: Dictionary = {}
				var projectile_aims: Array[Vector3] = []
				var power := 2.0 * (1.2 if ranked else 0.8 * 1.35)
				for event: Dictionary in tells:
					check(event.book and event.spell in BookSpell.IDS and not ids.has(event.spell),
						"each tell identifies a distinct existing spell, never the private volley marker")
					ids.append(event.spell)
					seen[event.spell] = true
					check(not casts.has(event.cast), "each selected spell owns an independent replication serial")
					casts[event.cast] = true
					var base := BookSpell.row(event.spell, 1.0, 1.0)
					check(is_equal_approx(float(event.row.damage), float(base.damage) * power),
						"book damage applies the profile and elite power exactly once")
					aims[event.cast] = event.target
					if event.row.shape == "projectile": projectile_aims.append(event.target)
					if event.spell == "fire_ray":
						check(Vector3(event.target).is_equal_approx(target.get_aim_position()), "ray locks the quarry lane at commitment")
					if event.spell == "ember_rain":
						check(absf(Vector3(event.target).y) < 0.01, "rain locks the actual floor rather than the player's chest")
					if not ranked:
						check(is_equal_approx(float(event.row.size), 0.8), "ordinary book uses smaller existing spell visuals")
				if projectile_aims.size() > 1:
					check(projectile_aims[0].distance_to(projectile_aims[-1]) > 1.8,
						"projectiles fan across the player region rather than stacking on one point")
				if replay == 0: first_sequence.append(ids.duplicate())
				else: check(ids == first_sequence[opening], "the same authority seed reproduces mixed selections")
				ids.sort()
				combinations[",".join(ids)] = true
				target.position.x = 3.0
				mob.position.x = 0.35
				mob._advance_cast(0.499)
				check(_releases(events).is_empty(), "book preserves the full half-second opening before launching spells")
				mob._advance_cast(0.001)
				var released := _releases(events)
				check(released.size() == tells.size() and mob._book_pending.is_empty(), "one opening releases every selected spell together")
				for event: Dictionary in released:
					check(Vector3(event.origin).is_equal_approx(mob._throw_point()), "every release uses the current posed mouth")
					check(Vector3(event.target).is_equal_approx(aims[event.cast]), "moving quarry cannot retarget a committed spell")
				check(mob._volleys.is_empty(), "book never creates a sonar volley")
				mob._advance_cast(0.7)
				check(mob.state == "CIRCLE" and not mob.casting(), "book opening ends at the existing 1.2-second animation boundary")
				mob._release_fire()
				target.position.x = 0.0
				mob.position.x = 0.0
			mob.free()
		check(seen.size() == BookSpell.IDS.size() and combinations.size() > 3,
			"seeded repeated openings vary combinations across all eligible existing spells")

func _book_limits() -> void:
	var target := _victim(Vector3(0, 0, -16))
	var mob = _mob("cursed_grimoire", target, true)
	var events := _events(mob)
	_begin(mob)
	check(mob._book_pending.size() == 4, "far boss volley clamps its requested count to four eligible projectiles")
	for event: Dictionary in events:
		check(event.spell != "fire_ray" and event.spell != "ember_rain", "short-range ray and rain cannot be chosen beyond their reach")
	mob._cancel_cast()
	events.clear()
	mob.place_in_flight(Vector3(70, 0, 0))
	target.position = Vector3(70, 0, -11)
	for i in 8:
		_begin(mob)
		check(mob._book_pending.size() >= 4 and mob._book_pending.size() <= 5, "unsupported rain is excluded from the no-floor pool")
		mob._cancel_cast()
	for event: Dictionary in events:
		check(event.spell != "ember_rain", "no floating rain is committed where the world ray finds no floor")
	mob.place_in_flight(Vector3.ZERO)
	target.position = Vector3(0, 0, -26)
	mob.profile.reach = 30.0
	events.clear()
	var rng_state: int = mob._rng.state
	mob._attack_cooldown = 0.0
	mob._cast_step(26.0, Vector3.FORWARD)
	check(events.is_empty() and mob._rng.state == rng_state and not mob.casting(), "an empty eligible pool consumes no authority RNG and starts no cast")
	target.position = Vector3(0, 0, -11)
	mob.replica = true
	_begin_replica(mob)
	check(events.is_empty() and mob._rng.state == rng_state and mob._book_active.is_empty(), "replica books cannot choose or begin damaging modules")
	mob.replica = false
	_box(Vector3(0, 2, -5), Vector3(8, 4, 0.3))
	await physics_frame
	mob._attack_cooldown = 0.0
	mob._cast_step(11.0, Vector3.FORWARD)
	check(events.is_empty() and mob._rng.state == rng_state, "cover blocks the whole book commitment before random selection")

func _book_interruptions() -> void:
	var target := _victim(Vector3(0, 0, -11))
	for at: float in [0.25, 0.6]:
		for interrupt in ["stagger", "rest", "death", "sleep", "exit"]:
			var mob = _mob("cursed_grimoire", target, true)
			var events := _events(mob)
			_begin(mob)
			mob._advance_cast(at)
			var released := _releases(events).size()
			var rng_state: int = mob._rng.state
			match interrupt:
				"stagger": mob.stagger(0.5)
				"rest": mob.rest(true)
				"death": mob.take_damage(10000.0, -1)
				"sleep": mob.mob_sleep()
				"exit": field.remove_child(mob)
			if interrupt != "exit": mob._advance_cast(2.0)
			check(mob._book_pending.is_empty() and _releases(events).size() == released and mob._rng.state == rng_state,
				"%s stops unreleased book modules without consuming RNG" % interrupt)
			if interrupt == "stagger" and at > Flying.RELEASE:
				check(mob._book_active.size() == released, "stagger cancels only the opening, not already launched spells")
			else:
				check(mob._book_active.is_empty(), "%s retires every owned pending or active book effect" % interrupt)
			mob.free()
	# Starting a new opening must not replace a previous opening's live effects.
	var mob = _mob("cursed_grimoire", target, true)
	var events := _events(mob)
	_begin(mob)
	mob._advance_cast(0.5)
	var first: Array = mob._book_active.keys()
	mob._advance_cast(0.7)
	_begin(mob)
	for serial in first:
		check(mob._book_active.has(serial) and not mob._book_pending.has(serial), "later openings retain prior live spells under their original serials")
	mob._cancel_cast()
	check(mob._book_active.size() == first.size(), "cancelling the second opening leaves the first effects owned")
	var effect = mob._book_active[first[0]]
	effect.cancel()
	check(not mob._book_active.has(first[0]), "finished removes exactly its own active spell entry")
	mob._release_fire()
	check(mob._book_active.is_empty(), "full teardown retires effects from every overlapping opening")
	mob.free()
	for cue in ["begin", "release"]:
		mob = _mob("cursed_grimoire", target, true)
		events = _events(mob)
		mob.fire_stage.connect(func(event: Dictionary) -> void:
			if event.cue == cue: mob.stagger(0.5))
		mob._attack_cooldown = 0.0
		mob._cast_step(11.0, Vector3.FORWARD)
		mob._advance_cast(0.5)
		check(mob._book_pending.is_empty() and mob.state == "STAGGER" and _releases(events).size() == (1 if cue == "release" else 0),
			"interruption in a %s callback cancels the remainder of the opening" % cue)
		mob.free()

func _interruptions() -> void:
	var target := _victim(Vector3(0, 0, -11))
	for ranked in [false, true]:
		var duration := 4.0 if ranked else 2.0
		for at: float in [0.25, 0.61, 0.5 + duration - 0.1]:
			for interrupt in ["stagger", "rest", "death", "sleep", "downed", "rite", "replica"]:
				var mob = _mob("screech_bat", target, ranked)
				var events := _events(mob)
				_begin(mob)
				mob.spray_duration = duration
				_advance_to(mob, at)
				var count := _releases(events).size()
				match interrupt:
					"stagger": mob.stagger(0.5)
					"rest": mob.rest(true)
					"death": mob.take_damage(10000.0, -1)
					"sleep": mob.mob_sleep()
					"downed": target.downed = true
					"rite": mob._rite_held = true
					"replica": mob.replica = true
				var rng_state: int = mob._rng.state
				for i in 60: mob._advance_cast(0.1)
				check(_releases(events).size() == count and not mob.casting(),
					"%s at %.2fs cancels the remaining rank=%s spray" % [interrupt, at, ranked])
				check(mob._rng.state == rng_state, "cancelled spray consumes no random directions or cadence")
				if interrupt in ["rest", "death", "sleep"]:
					check(mob._volleys.is_empty(), interrupt + " also retires all live projectile groups")
				target.downed = false
				mob.free()

func _projectile(mob, at: Vector3, speed: Vector3, visual_only := false):
	var shot = Spell.make()
	shot.spell = Spell.SOUNDWAVE
	shot.caster = mob
	shot.replica = visual_only
	shot.position = at
	shot.velocity = speed
	shot.radius = 0.18
	shot.damage = 9.0
	field.add_child(shot)
	shot.set_physics_process(false)
	return shot

func _range_and_spread() -> void:
	var target := _victim(Vector3(200, 0, 200))
	var mob = _mob("screech_bat", target)
	var shot = _projectile(mob, Vector3(0, 20, 0), Vector3(0, 0, -27))
	var start_radius: float = shot.wave_radius()
	shot._flight(1.0)
	var near_radius: float = shot.wave_radius()
	var near_energy: float = shot.visible_energy()
	check(not shot.echo and near_radius > start_radius + 2.0, "directed call rings expand across metres, not as a rigid projectile")
	shot._flight(1.5)
	check(not shot.spent and shot.travelled > 60.0 and shot.wave_radius() > near_radius,
		"calls remain in flight well beyond the former missile lifetime and continue spreading")
	check(shot.visible_energy() < near_energy and shot._front._progress > 0.6,
		"long-range wavefronts lose intensity and disperse rather than retaining a solid shape")
	shot._flight(2.0)
	check(shot.spent and is_equal_approx(shot.travelled, Sonar.MAX_DISTANCE),
		"the whole path stops exactly at its finite hundred-metre budget without overshoot")


func _wall_bounce() -> void:
	var target := _victim(Vector3(20, 0, 20))
	var mob = _mob("screech_bat", target)
	_box(Vector3(0, 2, -3), Vector3(8, 4, 0.2))
	_box(Vector3(0, 2, 3), Vector3(8, 4, 0.2))
	await physics_frame
	var shot = _projectile(mob, Vector3(0, 1.5, 0), Vector3(0, 0, -27))
	shot._flight(0.12)
	check(not shot.spent and shot.reflections == 1 and shot.echo and shot.velocity.z > 0.0 and is_instance_valid(shot._trail),
		"thin wall returns a green echo while the incident call remains to blend at contact")
	shot._flight(0.25)
	check(not shot.spent and shot.reflections >= 2 and shot.energy < Sonar.ECHO_GAIN,
		"another wall reflects and weakens the echo rather than deleting it on the second contact")

func _pillar_bounce() -> void:
	var target := _victim(Vector3(20, 0, 20))
	var mob = _mob("screech_bat", target)
	var pillar := StaticBody3D.new()
	pillar.position = Vector3(0, 2, -3)
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 0.6
	cylinder.height = 4.0
	shape.shape = cylinder
	pillar.add_child(shape)
	field.add_child(pillar)
	_box(Vector3(0, 2, 3), Vector3(8, 4, 0.2))
	await physics_frame
	var shot = _projectile(mob, Vector3(0, 1.5, 0), Vector3(0, 0, -27))
	shot._flight(0.1)
	check(not shot.spent and shot.reflections == 1 and shot.velocity.z > 0,
		"a real cylindrical pillar reflects the first soundwave contact")
	var reflected: Vector3 = shot.position
	shot._flight(0.02)
	check(not shot.spent and shot.position.distance_to(reflected) > 0.4,
		"reflection clears the same surface instead of sticking or immediately re-bouncing")
	shot._flight(0.25)
	check(not shot.spent and shot.reflections >= 2, "pillar echo can reflect again from the next wall")

func _side_wall_echo() -> void:
	var target := _victim(Vector3(200, 0, 200))
	var mob = _mob("screech_bat", target)
	_box(Vector3(1.0, 3.0, -10), Vector3(0.25, 2.0, 0.25))
	await physics_frame
	var shot = _projectile(mob, Vector3(0, 3, 0), Vector3(0, 0, -27))
	shot._flight(0.45)
	check(shot.echo and shot.reflections >= 1 and shot.energy < 1.0,
		"a side of the expanding ring reflects from scenery even when its centre ray misses")

func _damage() -> void:
	var target := _victim(Vector3(0, 0, -3))
	var mob = _mob("screech_bat", target)
	_box(Vector3(0, 2, 4), Vector3(8, 4, 0.2))
	await physics_frame
	var shot = _projectile(mob, Vector3(0, 1, 0), Vector3(0, 0, -50))
	shot._flight(0.1)
	shot._flight(0.35)
	check(target.hits == [9.0] and target.attacker == mob and shot.echo and shot.reflections >= 2,
		"a call and its returning echoes book only one attributed wound on the same body")
	var replica = _projectile(mob, Vector3(0, 1, 0), Vector3(0, 0, -50), true)
	replica._flight(0.1)
	check(target.hits == [9.0], "replica projectile cannot book party damage")
	target.downed = true
	var downed = _projectile(mob, Vector3(0, 1, 0), Vector3(0, 0, -50))
	downed._flight(0.1)
	check(target.hits == [9.0], "downed party members cannot be finished by a flying spell")

func _mob_echo() -> void:
	var target := _victim(Vector3(0, 0, -30))
	var obstacle := _victim(Vector3(1.0, 2.0, -10))
	obstacle.collision_layer = 2
	var mob = _mob("screech_bat", target)
	await physics_frame
	var shot = _projectile(mob, Vector3(0, 3, 0), Vector3(0, 0, -27))
	shot._flight(0.45)
	check(shot.echo and shot.reflections == 1 and shot.velocity.z > 0.0,
		"the expanding front catches an off-axis mob and returns an echo")
	check(obstacle.hits.is_empty() and target.hits.is_empty(),
		"mob reflection does not invent friendly damage or hit the party through the reflecting body")

func _shield() -> void:
	var shield := Body.new()
	shield.authoritative = true
	field.add_child(shield)
	shield.configure(0, "Shield", Vector3(0, 0, -3))
	shield.rig.set_sword(1)
	shield.rig.set_weapon("sword")
	shield.rig.set_shield(true)
	shield.set_block(true, Vector3.BACK)
	shield.set_physics_process(false)
	var mob = _mob("screech_bat", shield)
	await physics_frame
	var health: float = shield.health
	var stamina: float = shield.stamina
	var front = _projectile(mob, Vector3(0, 1, 0), Vector3(0, 0, -50))
	front._flight(0.1)
	check(front.echo and front.reflections == 1 and shield.health == health and shield.stamina == stamina - Body.Combat.SHIELD_BLOCK_STAMINA,
		"directional guard reflects the call and pays one shield block")
	var rear = _projectile(mob, Vector3(0, 1, -6), Vector3(0, 0, 50))
	rear._flight(0.1)
	check(rear.echo and shield.health < health, "a rear call still wounds and echoes off the unguarded body")

func _replication() -> void:
	var target := _victim(Vector3(0, 0, -3))
	var mob = _mob("screech_bat", target)
	var event := {"mob": "FlyingTest", "cast": 1, "cue": "release", "spell": Spell.SOUNDWAVE,
		"at": Vector3(0, 1, 0), "shots": [{"velocity": Vector3(0, 0, -27), "radius": 0.38, "damage": 99.0}]}
	var mirror := Mirror.new()
	mirror.receive(field, event, 0.16)
	mirror.receive(field, event, 0.16)
	check(target.hits.is_empty(), "late mirrored swept flight never damages the local party")
	check(mirror._mobs.FlyingTest.casts.size() == 1, "duplicate shot delivery does not create another cast")
	var group = mirror._mobs.FlyingTest.casts[1].node
	check(group.get_child(0).position.z < -4.0, "late mirror ages the real projectile forward rather than replaying it at the mouth")
	mirror.receive(field, {"mob": "FlyingTest", "cast": 1, "cue": "end", "spell": Spell.SOUNDWAVE})
	mirror.receive(field, event)
	check(not mirror._mobs.FlyingTest.casts[1].has("node"), "end-before-duplicate cannot resurrect a finished projectile")
	var expired := event.merged({"cast": 2}, true)
	mirror.receive(field, expired, Spell.SONAR_LIFE + 0.1)
	check(not is_instance_valid(mirror._mobs.FlyingTest.casts[2].get("node")), "expired late join does not replay a completed volley")
	mirror.clear()
	mob.replica = true
	var rng_state: int = mob._rng.state
	var position_before: Vector3 = mob.position
	_begin_replica(mob)
	mob._drive(1.0)
	check(mob._volleys.is_empty() and mob._rng.state == rng_state,
		"replica controller never rolls duration, flight goals or authoritative projectiles")
	check(mob.position == position_before, "replica motion remains exclusively snapshot-owned")

func _begin_replica(mob) -> void:
	mob._attack_cooldown = 0.0
	mob._enter("CIRCLE")
	mob._cast_step(10.0, Vector3.FORWARD)
	mob._advance_cast(1.0)

func _death() -> void:
	var target := _victim(Vector3(0, 0, -11))
	var mob = _mob("screech_bat", target)
	var events := _events(mob)
	var rewards := [0]
	var death_states: Array[Dictionary] = []
	mob.defeated.connect(func(_body: Node3D, _gold: int) -> void:
		rewards[0] += 1
		death_states.append(mob.snapshot()))
	_begin(mob)
	mob.spray_duration = 2.0
	await physics_frame
	for i in 55:
		mob.state = "CIRCLE"
		mob._drive(DT)
	var airborne: Vector3 = mob.position
	var motion: Vector3 = mob._achieved_motion
	check(airborne.y > 1.4 and Vector2(motion.x, motion.z).length() > 2.2,
		"death fixture kills a genuinely moving airborne physics body")
	mob.state = "CAST"
	mob._advance_cast(0.5)
	mob.take_damage(10000, -1)
	check(mob.velocity.dot(motion) > 0.0 and Vector2(mob.velocity.x, mob.velocity.z).length() > 1.2,
		"death preserves achieved forward flight momentum before shared gravity takes over")
	mob.take_damage(10000, -1)
	check(death_states.size() == 1 and Vector3(death_states[0].v).is_equal_approx(mob.velocity),
		"the reliable snapshot inside defeated already contains the corpse's flight drift")
	var guest = _mob("screech_bat", target)
	guest.replica = true
	guest.apply_snapshot(death_states[0], 1)
	check(not guest.alive and guest.velocity.is_equal_approx(mob.velocity),
		"replica death consumes transmitted momentum without scaling it twice")
	guest.apply_snapshot(death_states[0], 2)
	check(guest.velocity.is_equal_approx(mob.velocity), "a repeated death snapshot does not compound drift")
	guest.free()
	await physics_frame # deferred collision shutdown belongs to the shared base
	for i in 150:
		mob._physics_process(DT)
		mob._advance_cast(DT)
	check(not mob.alive and mob.state == "DEAD" and mob.position.y < 0.12 and mob.is_on_floor(),
		"a killed airborne body falls onto the real floor and stays dead")
	var settled: Vector3 = mob.position
	var drift := Vector2(settled.x - airborne.x, settled.z - airborne.z).length()
	check(drift > 0.12,
		"the corpse drifts forwards physically instead of dropping from a frozen hover (drift=%.3f)" % drift)
	var rng_state: int = mob._rng.state
	for i in 60: mob._physics_process(DT)
	check(mob.position.is_equal_approx(settled) and mob.velocity.is_zero_approx() and mob._rng.state == rng_state,
		"settled corpse has no flight AI or further movement")
	check(rewards[0] == 1, "repeated killing damage awards the shared death bookkeeping exactly once")
	check(mob._visual.is_dead() and mob._visual.get_clip_name() == "ScreechBat_Death",
		"authored death replaces flight without reviving the animation state")
	check(mob._volleys.is_empty() and _releases(events).size() == 1,
		"death removes existing shots and cannot finish a pending spray")
