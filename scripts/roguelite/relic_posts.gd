extends RefCounted
## Event-driven surveys at floor opening and seal rupture. Only the host
## queries the registered physics world; replicas consume world positions.

const KINDS := ["powder_keg", "life_font", "wind_font", "guild_cache", "breach_seal"]
const GRID := 16
const WALK_GAP := 3.4
const CHAIN_REACH := 5.5
const MAX_BONUS_POSTS := 10


static func bonus_posts(director) -> int:
	return clampi(roundi(float(director._party_stat("relic_extra"))), 0, MAX_BONUS_POSTS)


static func _survey(director) -> Survey:
	if not is_instance_valid(director) or not director.run_active or director._client \
			or not director.wave_active or director.shop_level or director.level_cleared:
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
	var box: Rect2
	var margin: float
	var hub: Vector2
	var approach: Vector2
	var lanes: Array[Vector2] = []  # Each segment begins at the reward hub.
	var static_lanes := 0
	var seats := Vector2i.ZERO
	var party: Array[Vector2] = []
	var hostiles: Array[Vector2] = []
	var rock_cells: Dictionary = {}  # Four-metre grid; a probe never walks the whole forest.
	var candidates: Array[Vector2] = []
	var occupied: Array[Vector2] = []
	var rows: Array[Dictionary] = []

	func prepare(director, island: RogueliteStage) -> bool:
		stage = island
		var chamber := stage.is_chamber()
		if stage.biome_id == "caves" and not chamber:
			return false
		# Wall/prop/terrace compound bodies are on the SAME layer as the
		# floor. A level-looking ray hit on one is not a ground origin.
		var path := ^"Dressing/CaveChamber/Room/WalkableFloor" if chamber else ^"IslandGround"
		var floor_root := stage.get_node_or_null(path)
		if floor_root == null:
			return false
		var floor_exclusions: Array[RID] = []
		if chamber:
			# WalkableFloor owns one body per terrain patch. A post straddling
			# the seam must ignore both floor chunks, not any rock or furniture.
			for chunk in floor_root.get_children():
				if chunk is StaticBody3D:
					floor_exclusions.append(chunk.get_rid())
		elif floor_root is StaticBody3D:
			floor_exclusions.append(floor_root.get_rid())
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
		if not chamber:
			reserve_scattered_rocks()
		return true

	## Floor RIDs, visual boulders and the cave service solver are static. Keep
	## them for this field only. A rupture still checks today's party, props,
	## standing enemies, and physics space, never the opening actor snapshot.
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
		# Every kind gets its first site before any gets a second independent site.
		for _cycle in 2:
			for kind: String in KINDS:
				var at := next_site()
				if not at.is_finite():
					return extend_layout(bonus)
				add(kind, at)
				if kind == "powder_keg":
					pair_keg(at)
		return extend_layout(bonus)

	## The ordinary deal is a stable prefix. Extra coffers/fountains don't
	## replace a baseline post, reroll placements, or add another keg chain.
	func extend_layout(bonus: int) -> Array[Dictionary]:
		if bonus <= 0:
			return rows
		var start := rng.randi_range(0, KINDS.size() - 1)
		var resampled := false
		for i in bonus:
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
			add(KINDS[(start + i) % KINDS.size()], at)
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
		var at := feet(p)
		if not at.is_finite():
			return false
		occupied.append(p)
		out.append(at)
		return true

	func local_xz(at: Vector3) -> Vector2:
		return Vector2(at.x - stage.global_position.x, at.z - stage.global_position.z)

	func reserve_services(director, entry: Vector3) -> void:
		# Keep a walk from the reset point and each entry to the eventual
		# boxes/doors. Reward props themselves are Node3Ds, not physics bodies.
		lanes.append(Vector2.ZERO)
		for point in stage.entry_posts(maxi(1, director.players.size())):
			lanes.append(local_xz(point))
		if not stage.is_chamber():
			hub = Vector2(0.0, stage.radius * 0.34)
			for slot in 3:
				lanes.append(local_xz(stage.gate_point(slot, director.GATE_FAN, director.GATE_REACH)))
			return
		hub = local_xz(entry) * 0.55
		# A cave settles a blocked fixture onto the nearest clear patch,
		# potentially well off its nominal ring. Preview the possible clear
		# payouts with the room's real solver on *scratch* reservations. Asking
		# stage.reward_point/gate_point would consume slots before the clear.
		var room: CaveRoom = stage._cave
		var souls := maxi(1, director.player_peers().size())
		var spec: Dictionary = director._active_chest_spec()
		var copies := 1 if director.boss_level else maxi(1, int(spec.get("mult", 1)))
		# _clear_level adds up to two optional boxes per soul; its actual
		# chance roll belongs to the director, never to the relic survey.
		for extras in 3:
			var count := (copies + extras) * souls
			var ring := minf(7.0, 4.5 + 0.7 * count)
			var taken := stage._cave_taken.duplicate()
			for slot in count:
				var key := "%d|%d|%.2f" % [slot, count, ring]
				if stage._cave_rewards.has(key):
					reserve_endpoint(local_xz(stage._cave_rewards[key]))
				else:
					reserve_endpoint(room.reward_local(slot, count, ring, taken))
			for slot in 3:
				if stage._cave_gates.has(slot):
					reserve_endpoint(local_xz(stage._cave_gates[slot]))
				else:
					reserve_endpoint(room.gate_local(slot, taken))

	func reserve_endpoint(p: Vector2) -> void:
		if not lanes.has(p):
			lanes.append(p)

	func reserve_scattered_rocks() -> void:
		# The wood's boulders and pit cobbles are batched meshes, not shapes.
		for node in stage.get_node("Dressing").get_children():
			if not (node is MultiMeshInstance3D and str(node.name).begins_with("Rocks_")):
				continue
			var batch := node as MultiMeshInstance3D
			var multi := batch.multimesh
			var bounds := multi.mesh.get_aabb()
			for i in multi.instance_count:
				var rock := batch.global_transform * multi.get_instance_transform(i) * bounds
				var rect := Rect2(local_xz(rock.position), Vector2(rock.size.x, rock.size.z)).grow(1.4)
				var first := rock_cell(rect.position)
				var last := rock_cell(rect.end)
				for x in range(first.x, last.x + 1):
					for z in range(first.y, last.y + 1):
						var cell := Vector2i(x, z)
						if not rock_cells.has(cell): rock_cells[cell] = []
						rock_cells[cell].append(rect)

	func rock_cell(p: Vector2) -> Vector2i:
		return Vector2i((p / 4.0).floor())

	func eligible(p: Vector2) -> bool:
		if not box.has_point(p) or not stage.crowd_ground(p, margin):
			return false
		# On open islands a full co-op clear can stand a seven-metre ring.
		if not stage.is_chamber() and p.distance_squared_to(hub) < 11.0 * 11.0:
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
		var cell := rock_cell(p)
		if rock_cells.has(cell):
			for rock: Rect2 in rock_cells[cell]:
				if rock.has_point(p):
					return false
		return true

	func ground_hit(guess: Vector3) -> Vector3:
		ray.from = guess + Vector3.UP * 1.5
		ray.to = guess - Vector3.UP * 1.5
		var hit := space.intersect_ray(ray)
		if hit.is_empty() or not floor_rids.has(hit.rid) or hit.normal.y < 0.92:
			return Vector3.INF
		return hit.position

	func feet(p: Vector2) -> Vector3:
		var at := ground_hit(stage.floor_point(p))
		if not at.is_finite() or not stage.contains(at):
			return Vector3.INF
		clearance.transform.origin = at + Vector3.UP * 1.65
		if not space.intersect_shape(clearance, 1).is_empty():
			return Vector3.INF
		if stage.is_chamber():
			# Analytic floor_point seeds the cast; the one-metre collision grid
			# owns contact. Reject rims/knobs that only support the centre.
			for side: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
				var edge := ground_hit(at + side * 0.85)
				if not edge.is_finite() or absf(edge.y - at.y) > 0.18:
					return Vector3.INF
		return at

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
