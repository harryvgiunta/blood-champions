extends RefCounted
## Event-driven surveys at floor opening and seal rupture. Only the host
## queries the registered physics world; replicas consume world positions.

const KINDS := ["powder_keg", "guild_cache", "breach_seal"]
const WELL_KINDS := ["life_font", "wind_font"]
const MARKET_KINDS: Array[String] = []
const WELL_CHANCE := 0.08
const GRID := 16
const WALK_GAP := 3.4
const CHAIN_REACH := 5.5
const MAX_BONUS_POSTS := 10


static func bonus_posts(director) -> int:
	return clampi(roundi(float(director._party_stat("relic_extra"))), 0, MAX_BONUS_POSTS)


static func can_survey(director) -> bool:
	return is_instance_valid(director) and director.run_active and not director._client \
		and not director.level_cleared and (director.market_level if director.shop_level else director.wave_active)


static func _survey(director) -> Survey:
	if not can_survey(director):
		return null
	var stage := director.stage as RogueliteStage
	if not is_instance_valid(stage) or not stage.is_inside_tree() or stage.is_queued_for_deletion():
		return null
	var survey := Survey.new()
	return survey if survey.prepare(director, stage) else null


class Survey:
	var stage: RogueliteStage
	var floor_rids: Dictionary[RID, bool] = {}
	var space: PhysicsDirectSpaceState3D
	var ray := PhysicsRayQueryParameters3D.new()
	var clearance := PhysicsShapeQueryParameters3D.new()
	var rng := RandomNumberGenerator.new()
	var layout_seed := 0
	var market := false
	var box: Rect2
	var margin: float
	var hub: Vector2
	var approach: Vector2
	var lanes: Array[Vector2] = []  # Each segment begins at the reward hub.
	var static_lanes := 0
	var seats := Vector2i.ZERO
	var party: Array[Vector2] = []
	var hostiles: Array[Vector2] = []
	var candidates: Array[Vector2] = []
	var occupied: Array[Vector2] = []
	var rows: Array[Dictionary] = []

	func prepare(director, island: RogueliteStage) -> bool:
		stage = island
		market = director.market_level
		# The same exported floor bodies support the player, the crowd and these
		# surveys. Cover and perimeter collision must never qualify as a floor.
		var floor_exclusions: Array[RID] = []
		for body in stage.floor_bodies():
			floor_exclusions.append(body.get_rid())
		for rid in floor_exclusions:
			floor_rids[rid] = true
		if floor_rids.is_empty():
			return false
		space = stage.get_world_3d().direct_space_state
		ray.collision_mask = 1
		ray.hit_from_inside = true
		var cylinder := CylinderShape3D.new()
		cylinder.height = 3.3  # Including the breach seal; leave a stride around its foot.
		cylinder.radius = 1.65
		clearance.shape = cylinder
		clearance.collision_mask = 1 | 2 | 4
		clearance.collide_with_areas = true
		clearance.exclude = floor_exclusions
		layout_seed = int(director.run_seed) ^ (int(director.level) * 104729) ^ stage.biome_id.hash() ^ 0x52454c49
		rng.seed = layout_seed
		# The pit's cauldron and burning bowls, unlike its pillars, have no
		# body. Leave the furnished perimeter alone, not just its colliders.
		margin = 9.0 if stage.biome_id == "arena" else 2.5
		box = stage.crowd_box(margin)
		var entry := stage.entry_posts(1)[0]
		approach = local_xz(entry + Vector3.FORWARD.rotated(Vector3.UP, stage.entry_yaw()) * 14.0)
		refresh(director)
		return true

	## Floor RIDs are immutable for this field. A rupture still checks today's
	## party, props and hostiles, never the opening actor snapshot.
	func refresh(director) -> void:
		space = stage.get_world_3d().direct_space_state
		var composition := Vector2i(director.players.size(), director.player_peers().size())
		if composition != seats or static_lanes == 0:
			seats = composition
			lanes.clear()
			reserve_services(director, stage.entry_posts(1)[0])
			static_lanes = lanes.size()
		lanes.resize(static_lanes)
		for prop in director._props:
			if is_instance_valid(prop):
				lanes.append(local_xz(prop.global_position))
		party.clear()
		hostiles.clear()
		for point: Vector3 in director._party_ground():
			party.append(local_xz(point))
		# Opening spawns can still be above their landing place. A volume
		# test alone only sees where the body is this instant.
		for body in director._mobs:
			if is_instance_valid(body) and body is Node3D and not body.is_queued_for_deletion():
				hostiles.append(local_xz(body.global_position))

	func sample_ground(count: int) -> void:
		for z in count:
			for x in count:
				var cell := Vector2(x + rng.randf(), z + rng.randf()) / count
				var p := box.position + cell * box.size
				if eligible(p):
					candidates.append(p)

	func layout(bonus: int) -> Array[Dictionary]:
		sample_ground(GRID)
		if market:
			# Markets roll their own supply, independent of Rich Ground and combat wells.
			return extend_layout(rng.randi_range(1, 4), MARKET_KINDS)
		# Ordinary relics keep two sites each; wells get one separate floor roll.
		for _cycle in 2:
			for kind: String in KINDS:
				var at := next_site()
				if not at.is_finite():
					return extend_layout(bonus)
				add(kind, at)
				if kind == "powder_keg":
					pair_keg(at)
		if rng.randf() < WELL_CHANCE:
			var kind: String = WELL_KINDS[rng.randi_range(0, WELL_KINDS.size() - 1)]
			var at := next_site()
			if at.is_finite():
				add(kind, at)
		return extend_layout(bonus)

	## Additional sites keep the same footing and lane checks as the opening deal.
	func extend_layout(count: int, kinds: Array = KINDS) -> Array[Dictionary]:
		if count <= 0 or kinds.is_empty():
			return rows
		var start := rng.randi_range(0, kinds.size() - 1) if kinds.size() > 1 else 0
		var resampled := false
		for i in count:
			var at := next_site()
			if not at.is_finite() and not resampled:
				# Small cave chambers can use up the first stratified sample;
				# try the gaps once. Never relax the footing or corridor rules.
				candidates.clear()
				sample_ground(GRID + 4)
				resampled = true
				at = next_site()
			if not at.is_finite():
				break
			add(kinds[(start + i) % kinds.size()], at)
		return rows

	func cluster(at: Vector3, count: int, held: Array[Vector3]) -> Array[Vector3]:
		var out: Array[Vector3] = []
		var origin := local_xz(at)
		occupied.clear()  # Survivors, not the relics present at floor opening.
		occupied.append(origin)  # Never spawn inside the broken seal, even on fallback.
		for relic in held:
			occupied.append(local_xz(relic))
		var reserved := occupied.size()
		rng.seed = layout_seed ^ hash(origin)
		var anchor := origin
		for sweep in 3:
			var angle := rng.randf_range(0.0, TAU)
			for i in 16:
				var heading := Vector2.from_angle(angle + i * TAU / 16.0)
				var p := anchor + heading * rng.randf_range(3.7, 5.0 + 2.0 * sweep)
				if try_breach(p, out) and out.size() == count:
					return out
			if not out.is_empty():
				anchor = local_xz(out[0])
		if out.size() >= 2:
			return out
		# Local ring occupied: sample the already surveyed stage candidates.
		# No new floor scan, cave random-point solver or 40 x 24 nested search
		# on a failed kill. Probe at most 12 anchors and 6 neighbours per anchor.
		var alternatives: Array[Vector2] = []
		var n := candidates.size()
		var start := rng.randi_range(0, maxi(0, n - 1))
		for i in mini(12, n):
			alternatives.append(candidates[(start + int(i * n / mini(12, n))) % n])
		alternatives.sort_custom(func(a: Vector2, b: Vector2) -> bool:
			return a.distance_squared_to(origin) < b.distance_squared_to(origin))
		for p in alternatives:
			occupied.resize(reserved)
			out.clear()
			if not try_breach(p, out):
				continue
			for i in 6:
				if out.size() == count:
					break
				var heading := Vector2.from_angle(i * TAU / 6.0)
				try_breach(p + heading * rng.randf_range(3.7, 6.5), out)
			if out.size() >= mini(2, count):
				return out
		return []

	func try_breach(p: Vector2, out: Array[Vector3]) -> bool:
		if free_distance_sq(p) < WALK_GAP * WALK_GAP or not eligible(p):
			return false
		var at := feet(p, true)
		if not at.is_finite():
			return false
		occupied.append(p)
		out.append(at)
		return true

	func local_xz(at: Vector3) -> Vector2:
		return Vector2(at.x - stage.global_position.x, at.z - stage.global_position.z)

	func reserve_services(director, _entry: Vector3) -> void:
		lanes.append(local_xz(stage.middle()))
		for point in stage.entry_posts(maxi(1, director.players.size())):
			lanes.append(local_xz(point))
		hub = local_xz(stage.reward_point(0, 1, 0.0))
		for slot in 3:
			reserve_endpoint(local_xz(stage.gate_point(slot, director.GATE_FAN, director.GATE_REACH)))

	func reserve_endpoint(p: Vector2) -> void:
		if not lanes.has(p):
			lanes.append(p)

	func eligible(p: Vector2) -> bool:
		if not box.has_point(p) or not stage.crowd_ground(p, margin):
			return false
		# Every authored reward patch holds the full co-op reward ring.
		if p.distance_squared_to(hub) < 9.0 * 9.0:
			return false
		for end in lanes:
			var near := hub if end.is_equal_approx(hub) else Geometry2D.get_closest_point_to_segment(p, hub, end)
			if p.distance_squared_to(near) < 4.5 * 4.5:
				return false
		for body in party:
			if p.distance_squared_to(body) < 4.5 * 4.5:
				return false
		for hostile in hostiles:
			if p.distance_squared_to(hostile) < 2.5 * 2.5:
				return false
		return true

	func ground_hit(guess: Vector3) -> Vector3:
		ray.from = guess + Vector3.UP * 1.5
		ray.to = guess - Vector3.UP * 1.5
		var hit := space.intersect_ray(ray)
		if hit.is_empty() or not floor_rids.has(hit.rid) or hit.normal.y < 0.92:
			return Vector3.INF
		return hit.position

	func feet(p: Vector2, encounter_member := false) -> Vector3:
		var at := ground_hit(stage.floor_point(p))
		if not at.is_finite() or not stage.contains(at):
			return Vector3.INF
		var foot := stage.mob_foot(p) if encounter_member else at
		var hull := clearance.shape as CylinderShape3D
		# Check the *final* raised post at ranked height. The shorter survey
		# for a relic still starts exactly on the centre ray's floor hit.
		hull.height = 4.6 if encounter_member else 3.3
		clearance.transform.origin = foot + Vector3.UP * hull.height * 0.5
		if not space.intersect_shape(clearance, 1).is_empty():
			return Vector3.INF
		if stage.arena_layout != null:
			# Relic furniture needs a flat footprint, even on a traversable ramp.
			for side: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
				var edge := ground_hit(at + side * 0.85)
				if not edge.is_finite() or absf(edge.y - at.y) > 0.18:
					return Vector3.INF
		return foot

	func free_distance_sq(p: Vector2) -> float:
		var distance := INF
		for other in occupied:
			distance = minf(distance, p.distance_squared_to(other))
		return distance

	func next_site() -> Vector3:
		# First discovery near the party's sightline; later sites maximize
		# unused ground. Only pay for physics on the best remaining choice.
		while not candidates.is_empty():
			var best := -1
			var score := -INF
			for i in candidates.size():
				var p := candidates[i]
				var d := free_distance_sq(p)
				if d < WALK_GAP * WALK_GAP:
					continue
				var rank := -p.distance_squared_to(approach) if occupied.is_empty() else d
				# Keep the fountains near the stalls, outside the reserved reward ring.
				if market: rank = -p.distance_squared_to(hub)
				if rank > score:
					score = rank
					best = i
			if best < 0:
				break
			var p := candidates[best]
			candidates[best] = candidates.back()
			candidates.pop_back()
			var at := feet(p)
			if at.is_finite():
				return at
		return Vector3.INF

	func add(kind: String, at: Vector3) -> void:
		rows.append({"kind": kind, "at": at})
		occupied.append(local_xz(at))

	func pair_keg(anchor: Vector3) -> void:
		var phase_angle := rng.randf_range(0.0, TAU)
		for i in 16:
			var angle := phase_angle + i * TAU / 16.0
			var p := local_xz(anchor) + Vector2.from_angle(angle) * rng.randf_range(3.5, 4.9)
			if free_distance_sq(p) < WALK_GAP * WALK_GAP or not eligible(p):
				continue
			var at := feet(p)
			if not at.is_finite() or anchor.distance_squared_to(at) >= CHAIN_REACH * CHAIN_REACH:
				continue
			ray.from = anchor + Vector3.UP * 0.65
			ray.to = at + Vector3.UP * 0.65
			if space.intersect_ray(ray).is_empty():
				add("powder_keg", at)
				return
