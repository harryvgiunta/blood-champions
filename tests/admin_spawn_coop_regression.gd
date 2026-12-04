extends "res://tests/warband_coop_campaign_regression.gd"
## The existing two-process campaign fixture supplies real ENet peers, possession,
## terrain, latency and lossy pose streaming. The training requests are made only
## in the host process; the guest probes the actual mirrors and tries to dismiss.

const Posts = preload("res://scripts/roguelite/admin_spawn_posts.gd")
const Codex = preload("res://scripts/roguelite/admin_mob_catalog.gd")

func _play_with_guest(peer: int, _roster: Array[int]) -> void:
	if not await _wait_until(func(): return reports.has("gear"), 16.0):
		check(false, "Guest did not finish seating and equipping its campaign body")
		return
	var d = world.roguelite
	var guest = world.controller.body_for_peer(peer)
	var host = world.controller.body_for_peer(1)
	var purse: int = warband.gold()
	# The saved checkpoint sits on a narrow trail: partial refusal is correct
	# there. Find a real two-post lane in the town instead, on the authoritative
	# guest body, with the host still 90 metres away at the trail bookmark.
	var spec := Codex.spec_for("blood_hook_swift_volatile", "elite")
	var placed := false
	for x in range(-12, 13, 3):
		for z in range(-12, 13, 3):
			var post: Vector3 = world._grounded_post(world.town.global_position + Vector3(x, 0, z))
			guest.teleport_to(post + Vector3.UP * 0.06, 0.0)
			if world.town.in_square(guest) and guest.global_position.distance_to(host.global_position) > 22.0 \
				and Posts.plan(d, guest, spec.radius, spec.height, 2).positions.size() == 2:
				placed = true
				break
		if placed: break
	check(placed, "Found two unobstructed training posts beside the guest on real town terrain")
	if not placed: return
	var guest_feet: Vector3 = guest.global_position
	var batch: Dictionary = d.admin_spawn_mob("blood_hook_swift_volatile", "elite", peer, 2)
	check(batch.ok and int(batch.count) == 2, "Two full variants stand beside the remote peer: %s" % batch.message)
	if not batch.ok or int(batch.count) != 2: return
	for label in batch.names:
		var actor = d.practice._replicas[label]
		check(actor.global_position.distance_to(guest_feet) <= 10.5 and actor.global_position.distance_to(host.global_position) > 12.0,
			"Practice used the selected guest's feet, not the host's")
		check(not actor.replica and actor.fast and actor.volatile_body and actor.form == 1 and actor.body_size > 1.0,
			"Host constructed the selected swift volatile ranked Hook")
	# A real late-join request, even though no run has been opened. Sending it
	# twice must not stand another copy, spend another slot or roll a variant.
	d.handle_request(peer, {"t": "sync"})
	report.probe.rpc_id(peer, "training_pair")
	if not await _receipt("training_pair"): return
	check(reports.training_pair.labels == batch.names and reports.training_pair.denied, "Guest rendered the matching living variants and could not dismiss or spawn")
	check(not d.is_running() and d._queue.is_empty() and d._mob_specs.is_empty() and d.admin_spawned_count() == 2,
		"Guest admin requests cannot mutate the field or start a run")
	var victim = d.practice._replicas[batch.names[0]]
	victim.take_damage(victim.max_health * 2.0, guest.slot)
	report.probe.rpc_id(peer, "training_terminal")
	if not await _receipt("training_terminal"): return
	check(reports.training_terminal.labels == [batch.names[1]], "Reliable death retires exactly the fallen variant on the guest")
	var cleared: Dictionary = d.admin_clear_spawned()
	report.probe.rpc_id(peer, "training_gone")
	if not await _receipt("training_gone"): return
	check(cleared.ok and int(cleared.count) == 1 and reports.training_gone.gone and reports.training_gone.labels.is_empty(),
		"Dismiss removes remaining actors and effects on both seats")
	check(d.total_kills == 0 and warband.gold() == purse and not d.run_active, "The real terminal books no campaign rewards or run")
	required_peer = 0
	report.finish.rpc_id(peer)
	check(await _wait_until(func(): return flow.session.peer_count() == 1, 5.0), "Guest cleanly leaves training")

func _receipt(tag: String) -> bool:
	var received := await _wait_until(func(): return reports.has(tag), 5.0)
	check(received, "Co-op guest answered " + tag)
	return received

func _on_probe(tag: String) -> void:
	if not tag.begins_with("training_"):
		await super(tag)
		return
	var d = world.roguelite
	var expected := 2 if tag == "training_pair" else (1 if tag == "training_terminal" else 0)
	await _wait_until(func(): return d.admin_spawned_count() == expected, 2.0)
	var labels: Array[String] = []
	for actor in world.guards:
		if actor.has_meta(&"admin_practice") and actor.alive and actor.replica and actor.form == 1 \
			and actor.fast and actor.volatile_body and actor.body_size > 1.0:
			labels.append(str(actor.name))
	var denied: bool = not d.admin_clear_spawned().ok and not d.admin_spawn_mob("wild_wolf", "normal", _own_peer()).ok
	if tag == "training_pair":
		d.send_request({"t": "admin_spawn_mob", "id": "maw_matriarch", "rank": "boss", "count": 8})
		d.send_request({"t": "admin_clear_spawned"})
	_submit({"tag": tag, "labels": labels, "denied": denied, "gone": not is_instance_valid(d.practice.stage)})
