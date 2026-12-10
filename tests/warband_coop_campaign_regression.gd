extends SceneTree
## Two real processes play one campaign from one warband: the host opens its own
## world with `GameFlow.host_campaign()`, a guest child joins it with
## `join_campaign()`, and everything the shared pool promises has to hold.
##
## Nothing is built by hand. The host writes a warband save holding a two-body
## squad on the trail bookmark and opens it; the guest has a campaign of its own
## on disk (one mercenary called Own Man) and must get it back untouched when the
## session ends. The guest is sent the host's warband, fields the host's bodies,
## and is seated by the host in the first free one.
##
## Then the rule the whole mode hangs on: with one body left, the soul already
## inside it keeps it and the other soul watches it. The guest's body is finished,
## the host keeps its own, the guest's panel says who it is watching, and a body
## that comes free afterwards goes to the soul that had been waiting.
##
## The host leg runs by default; the guest is the same script started with
## `-- --coop-client <port> <savepath>`.

const WORLD_SCENE := "res://scenes/warband_world.tscn"
const RewardAim = preload("res://tools/reward_aim_driver.gd")
const DollScript = preload("res://scripts/warband/warband_paperdoll.gd")
const Watcher = preload("res://scripts/warband/cage_watcher.gd")
const DUMMY_NAME := "CoopDummy"
const State = preload("res://scripts/player_state.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Skills = preload("res://scripts/ability_rules.gd")
const REPORT_NAME := "CoopReport"
const TRAIL_POINT := Vector3(6.0, 0.0, -90.0)
## The two bodies the host's save stands on the trail.
const SQUAD_NAMES := ["Aldous", "Brine"]
## The body a third mercenary brings onto the field while the guest waits for one.
const LATE_NAME := "Bren"
## Whole-run budget: two real world builds and a handful of waits.
const WATCHDOG_SECONDS := 55.0

## Specialized campaign scenarios can arrange the real host before the ENet
## child even starts, e.g. when exercising a late join into an occupied room.
signal before_guest_join

var checks := 0
var failures := 0
var warband
var state
var flow
var world
var report
var child_pid := -1
var host_save := ""
var client_save := ""
var host_purse := ""
var client_purse := ""
var deadline_ms := 0
var reports: Dictionary = {}
var guest_left := false
var required_peer := 0
var peer_lost := false
var host_closing := false
## Every failed guest check, carried home in the report so the host's log shows it.
var failed_checks: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		failed_checks.append(message)
		push_error(message)
		print("WARBAND_COOP_CAMPAIGN_FAIL  ", message)

# --- the shared RPC node ---------------------------------------------------

class Report:
	extends Node
	signal submitted(payload: Dictionary)
	signal probe_requested(tag: String)
	signal strike_requested(feet: Vector3, first_tick: int)
	signal finish_requested()

	@rpc("any_peer", "call_remote", "reliable")
	func submit(payload: Dictionary) -> void:
		submitted.emit(payload)

	@rpc("authority", "call_remote", "reliable")
	func probe(tag: String) -> void:
		probe_requested.emit(tag)

	@rpc("authority", "call_remote", "reliable")
	func strike(feet: Vector3, first_tick: int) -> void:
		strike_requested.emit(feet, first_tick)

	@rpc("authority", "call_remote", "reliable")
	func finish() -> void:
		finish_requested.emit()

# --- small shared helpers --------------------------------------------------

func _abs(path: String) -> String:
	return path if path.is_absolute_path() else ProjectSettings.globalize_path(path)

func _remove(path: String) -> void:
	if path.is_empty():
		return
	var full := _abs(path)
	if FileAccess.file_exists(full):
		DirAccess.remove_absolute(full)

func _new_temp(tag: String) -> String:
	return OS.get_temp_dir().path_join("warband_coop_%d_%d_%s.json" % [
		OS.get_process_id(), Time.get_ticks_usec(), tag])

func _world_is_ready() -> bool:
	var scene := current_scene
	return scene != null and str(scene.scene_file_path) == WORLD_SCENE \
		and scene.has_method("stats")

## A tip left on the screen from the opening would follow a bodiless soul into
## its first fight: put it away.
func _close_any_card() -> void:
	if world == null or not is_instance_valid(world):
		return
	var tips = world.get("tips")
	if tips != null and is_instance_valid(tips):
		tips.hide()

func _wait_until(predicate: Callable, timeout: float) -> bool:
	var limit := int(timeout * 1000.0)
	if deadline_ms > 0:
		limit = mini(limit, deadline_ms - Time.get_ticks_msec())
	var until := Time.get_ticks_msec() + maxi(limit, 0)
	while Time.get_ticks_msec() < until:
		if peer_lost:
			return false
		_close_any_card()
		if bool(predicate.call()):
			return true
		await process_frame
	_close_any_card()
	return not peer_lost and bool(predicate.call())

# --- entry -----------------------------------------------------------------

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--coop-client"):
		await _client_run()
	else:
		await _host_run()

# --- host ------------------------------------------------------------------

func _host_run() -> void:
	deadline_ms = Time.get_ticks_msec() + int(WATCHDOG_SECONDS * 1000.0)
	# Independent of the scenario coroutine: even an unexpected script error
	# must reap the guest and produce a nonzero result, not stall the gate.
	create_timer(WATCHDOG_SECONDS, true, false, true).timeout.connect(_on_host_timeout)
	warband = root.get_node_or_null("Warband")
	state = root.get_node_or_null("PlayerState")
	flow = root.get_node_or_null("GameFlow")
	check(warband != null and state != null and flow != null,
		"The Warband, PlayerState and GameFlow autoloads exist")
	if warband == null or state == null or flow == null:
		await _host_done()
		return

	host_save = _new_temp("host_save")
	root.get_node("Roguelite").save_path = host_save + ".run"
	client_save = _new_temp("client_save")
	host_purse = host_save + ".purse"
	client_purse = client_save + ".purse"
	_remove(host_save)
	_remove(client_save)
	state.save_path = host_purse
	state.reset(false)
	warband.save_path = host_save
	warband.reset_state()
	flow.active = false

	for merc_name in SQUAD_NAMES:
		var merc_id: int = warband.add_mercenary(str(merc_name))
		var equipped: Dictionary = warband.roster.equip(merc_id, "main", "sword_short")
		check(bool(equipped.get("ok", false)),
			"Mercenary %s takes its shortsword" % str(merc_name))
	# A spare on the shelf: the guest's own press is what has to wear it. And one
	# warden's ichor beside it: the guest's press at the altar spends the pool the
	# whole party shares.
	warband.stash.add("sword_arming", 1)
	warband.stash.add("ichor_vial", 1)
	warband.save_checkpoint("trail_start", "trail", TRAIL_POINT, "COOP")
	check(warband.has_checkpoint(), "The host's save holds the trail bookmark")
	check(FileAccess.file_exists(host_save), "The host save was written")
	var host_roster: Array[int] = warband.roster.ids()
	check(host_roster.size() == SQUAD_NAMES.size(), "The save holds the two-body squad (%d)"
		% host_roster.size())

	# The whole session runs over a link that is not instantaneous. Localhost is
	# the one link on which prediction, interpolation and the hitbox rewind can
	# all be wrong and still agree: at 0.1 ms the past and the present are the
	# same frame. 60 ms each way with 20 ms of jitter is a cable or a Tailscale
	# path, and it is the only way this test measures netcode rather than luck.
	# Set before the socket opens, because the session reads it on `setup`, and
	# inherited by the guest process this test spawns.
	OS.set_environment("IRONWOOD_COOP_LAG", "0.06")
	OS.set_environment("IRONWOOD_COOP_JITTER", "0.02")
	# And it loses pose packets, the way a bad link does: the streams marked
	# `lossy` are exactly the ones the wire already sends unreliably (snapshots,
	# the mob stream, missiles, move frames), so a death, a leave or a combat verb
	# is still never thrown away. Loss is what a `stale` copy, a re-sync and a
	# replayed input frame are for; latency alone does not exercise them.
	OS.set_environment("IRONWOOD_COOP_DROP", "0.05")

	var probe := PacketPeerUDP.new()
	check(probe.bind(0) == OK, "The fixture gets an available UDP port")
	var port := probe.get_local_port()
	probe.close()
	if port <= 0:
		await _host_done()
		return

	flow.active = true
	flow.host_campaign(port, "Host", flow.HOST_CHECKPOINT)
	var opened := await _wait_until(func(): return _world_is_ready() and flow.session != null \
		and str(flow.warband_role()) == "host", 25.0)
	check(opened, "HOST GAME opens the campaign world as the host")
	if not opened:
		await _host_done()
		return
	world = current_scene
	_close_any_card()
	check(str(world.get("start_area")) == "checkpoint",
		"The host opens on the saved bookmark (%s)" % str(world.get("start_area")))
	var host_bodies: Array = world.get("bodies") if world.get("bodies") is Array else []
	check(host_bodies.size() == SQUAD_NAMES.size(),
		"The host fields the saved squad (%d)" % host_bodies.size())
	check(flow.session.world == world, "The session is attached to the campaign world")
	check(flow.session.shared_warband, "The campaign session shares one warband")
	before_guest_join.emit()

	report = Report.new()
	report.name = REPORT_NAME
	report.submitted.connect(_store_report)
	root.add_child(report)

	var child_args := PackedStringArray(["--headless", "--path",
		ProjectSettings.globalize_path("res://"), "--script", get_script().resource_path,
		"--", "--coop-client", str(port), client_save])
	# Opt-in rendered evidence uses the same guest and reliable requests; the
	# normal regression still needs neither a GPU nor a desktop.
	if not OS.get_environment("IRONWOOD_DRAFT_PROOF").is_empty() and DisplayServer.get_name() != "headless":
		child_args.remove_at(0)
		child_args.append("--no-mouse-capture")
	child_pid = OS.create_process(OS.get_executable_path(), child_args)
	check(child_pid > 0, "The guest process starts")
	if child_pid <= 0:
		await _host_done()
		return

	var joined := await _wait_until(
		func(): return flow.session != null and flow.session.peer_count() == 2, 30.0)
	check(joined, "A real guest process joins the campaign session")
	if not joined:
		await _host_done()
		return
	var guest_peer := _client_peer()
	check(guest_peer > 1, "The host sees the guest's peer id (%d)" % guest_peer)
	if guest_peer <= 1:
		await _host_done()
		return
	required_peer = guest_peer
	flow.session.peer_left.connect(_on_peer_left)
	await _play_with_guest(guest_peer, host_roster)
	if required_peer != 0 and failures == 0:
		check(false, "The campaign stopped before the guest's expected departure")
	await _host_done()

func _on_peer_left(peer: int) -> void:
	if peer == required_peer:
		peer_lost = true
		check(false, "Guest %d disconnected before the host finished the scenario" % peer)

func _play_with_guest(guest_peer: int, host_roster: Array[int]) -> void:

	# --- one pool between them ---------------------------------------------
	var seated := await _wait_until(
		func(): return int(flow.session.ownership().get(guest_peer, 0)) > 0, 30.0)
	check(seated, "HOST GAME seats the guest in a body")
	if not seated:
		return
	var guest_merc := int(flow.session.ownership().get(guest_peer, -1))
	check(guest_merc > 0, "HOST GAME seats the guest in a body (%d)" % guest_merc)
	check(not host_roster.has(guest_merc),
		"and it is not one of the host's mercenaries (%s of %s)" % [
			str(guest_merc), str(host_roster)])
	check(warband.roster.is_player(guest_merc),
		"it is the guest's own character")
	check(warband.roster.name_of(guest_merc) == "Guest",
		"named after the player who joined (%s)" % warband.roster.name_of(guest_merc))
	check(not warband.roster.is_reserve(guest_merc),
		"and on the field whatever the band's cap says")
	check(warband.band_field_count() == SQUAD_NAMES.size(),
		"the recruiter's oath count is untouched (%d)" % warband.band_field_count())
	check(str(warband.roster.equipped_of(guest_merc).get("main", "")) == warband.STARTING_RANGED,
		"their hands hold the pair a new game opens with (%s)" % str(
			warband.roster.equipped_of(guest_merc).get("main", "")))
	check(int(flow.session.ownership().get(1, 0)) > 0
		and int(flow.session.ownership().get(1, 0)) != guest_merc,
		"The host keeps a body of its own")
	var host_merc := int(flow.session.ownership().get(1, -1))
	check(flow.session.controller.body_for_peer(guest_peer) != null,
		"The host's field holds the guest's body")

	# The host's map is one reliable RPC in front of the guest's own controller:
	# wait until the seat has actually landed there before asking that soul to
	# press a key, or the press is made by a spectator with no body.
	report.probe.rpc_id(guest_peer, "seat")
	var guest_ready := await _wait_until(func(): return reports.has("seat") \
		and bool((reports["seat"] as Dictionary).get("own_body", false)), 10.0)
	check(guest_ready, "The guest's own world seats it in the body the host gave it")
	if not guest_ready:
		return

	# --- the recruiter's board is the host's -------------------------------
	# A guest plays a lent warband: the board closes on its own page, and the verb
	# behind it refuses even if something presses it.
	check(bool(warband.lent) == false and bool(flow.session.shared_warband),
		"the campaign session shares one warband")
	report.probe.rpc_id(guest_peer, "recruiter")
	var board := await _wait_until(func(): return reports.has("recruiter"), 10.0)
	if peer_lost:
		return
	check(board, "The guest answers for the recruiter's board")
	if board:
		var view: Dictionary = reports["recruiter"]
		check(bool(view.get("hides_hires", false)),
			"and its hire rows are closed to a guest")
		check(not bool(view.get("hired", true)),
			"a hire asked for anyway is refused (%s)" % str(view.get("message", "")))

	# --- the purse moves without the books ---------------------------------
	# A kill's gold changes nothing in the roster or the stash, so it must not cost
	# every guest a whole campaign reload: one number goes out on its own.
	warband.award_gold(37)
	await create_timer(0.4).timeout
	if peer_lost:
		return
	report.probe.rpc_id(guest_peer, "purse")
	var purse_seen := await _wait_until(func(): return reports.has("purse"), 10.0)
	check(purse_seen, "The guest answers for the host's purse")
	if purse_seen:
		check(int((reports["purse"] as Dictionary).get("gold", -1)) == warband.gold(),
			"The guest's purse is the host's (%s vs %s)" % [
				str((reports["purse"] as Dictionary).get("gold", -1)), str(warband.gold())])

	# --- a guest's press wears gear on the host's books --------------------
	# The character screen on a guest is the host's warband: the verb travels as a
	# request, the host runs the same verb on its own books, and the guest sees
	# the result when the copy comes back. The page's slot press only ever puts a
	# piece on - there is no unequip press any more - so this is the equip request
	# and its mirror; here the host checks that the request landed on its books.
	var geared := await _wait_until(func(): return reports.has("gear"), 20.0)
	check(geared, "The guest reports its gear press")
	if geared:
		var data: Dictionary = reports["gear"]
		var geared_merc := int(data.get("merc", 0))
		check(geared_merc == guest_merc and warband.roster.is_player(geared_merc),
			"The guest dressed its own character (%d of %s)" % [
				geared_merc, str(host_roster)])
		check(str(warband.roster.equipped_of(geared_merc).get("main", "")) == "sword_arming",
			"and the host wore the spare on its own books (%s)"
				% str(warband.roster.equipped_of(geared_merc).get("main", "")))
		check(warband.stash.pooled_count("sword_arming") == 0,
			"with the spare off the host's shelf (%d)"
				% warband.stash.pooled_count("sword_arming"))
	else:
		return

	await _check_guest_chests(guest_peer)
	if failures > 0:
		return

	# The rest of the test measures the wire, not the wood: a cultist that happens
	# to stand inside its reach would stagger the body between a press and its
	# blow, and the band's own sweep would claim the corpse and the drop before
	# the guest's press. Replicas still snapshot; they just do not think, and the
	# escort holds its ground.
	for guard in world.get("guards"):
		if is_instance_valid(guard):
			guard.set("replica", true)
	var squad = world.get("squad")
	if squad != null:
		squad.following = false
	# The band's own unpossessed bodies keep their errands, and one of those is
	# steel on the ground: an ally walks to a drop and takes it for the stash. The
	# drops below are the guest's own press, so the allies stand well clear first.
	for merc_id in warband.roster.ids():
		if int(merc_id) == host_merc or int(merc_id) == guest_merc:
			continue
		var ally = flow.session.controller.body_of(int(merc_id))
		if ally != null and is_instance_valid(ally):
			(ally as Node3D).global_position += Vector3(0.0, 0.0, 90.0)

	# --- the guest's verbs land on the host's field ------------------------
	# A body the host alone fields stands in front of the guest. The guest
	# presses its own attack, and the host resolves the blow, books the corpse
	# and drops the steel; then the guest's K and its corpse screen take a piece
	# each. This is the whole guest half of the campaign in one pass: an intent
	# becomes a hit, a death becomes a record, and a record becomes a take.
	# The body the host fields for the guest: the guest's own world seated it in
	# the host's warband, and every press below is made from it.
	var combat_actor = flow.session.controller.body_for_peer(guest_peer)
	check(combat_actor != null and is_instance_valid(combat_actor),
		"The guest's body stands before the fight")
	if not is_instance_valid(combat_actor):
		return
	# Returning from the island restores the saved bodies and dresses their
	# rigs again. Use the sword the guest actually equipped, not a host re-equip.
	var steel := await _wait_until(func(): return _sword_ready(combat_actor) \
		and warband.roster.equipped_of(guest_merc).get("main") == "sword_arming" \
		and flow.session.controller.body_for_peer(guest_peer) == combat_actor, 5.0)
	check(steel, "The guest's equipped blade is ready on the authority (%s)"
		% str(combat_actor.rig.weapon if is_instance_valid(combat_actor) else "gone"))
	if not steel:
		return
	var dummy = null
	var drop = null
	var corpse_id := 0
	if combat_actor != null and is_instance_valid(combat_actor):
		# An empty stretch of the bookmark, away from the host and the escort.
		# The reticle rides the right shoulder; the body root is NOT the aim ray.
		var stand: Vector3 = world._grounded_post(TRAIL_POINT + Vector3.FORWARD * 8.0)
		combat_actor.global_position = stand
		combat_actor.velocity = Vector3.ZERO
		var feet: Vector3 = world._grounded_post(stand + Vector3(0.70, 0, -1.25))
		dummy = _field_target(feet, false)
		dummy.defeated.connect(Callable(world, "_on_enemy_defeated"))
		var history = flow.session.controller.lag_history
		var recorded := await _wait_until(func(): return is_instance_valid(dummy) \
			and history.candidates(history.latest_tick()).has(dummy), 3.0)
		check(recorded, "The host recorded the live target in the guest's rewind history")
		if not recorded:
			return
		reports.erase("strike")
		report.strike.rpc_id(guest_peer, feet, history.latest_tick())
		var press_seen := await _wait_until(func(): return reports.has("strike"), 7.0)
		var press: Dictionary = reports.get("strike", {})
		var sent := bool(press.get("sent", false)) and int(press.get("active", -1)) == guest_merc
		check(press_seen and sent, "The seated guest presses attack with the target in its sights: %s" % press)
		if not sent:
			return
		# The tick a guest names is read back by the host against the bodies that
		# guest was looking at. Its clock has to trail the newest snapshot by the
		# delay its own eye draws a remote body at, or every correction is short:
		# a blow that looked landed is refused, a body is hit where it had already
		# stopped being. Left on the clock's default this read 1.5 ticks against
		# the body's 7.2 - a hundred milliseconds of the wrong moment.
		if press_seen:
			var seen: Dictionary = reports.get("strike", {})
			var clock_delay := float(seen.get("clock_delay", -1.0))
			var replica_delay := float(seen.get("replica_delay", -1.0))
			var newest := int(seen.get("newest", -1))
			var view := int(seen.get("view", -1))
			check(replica_delay > 0.0 and absf(clock_delay - replica_delay) < 1.0,
				"The tick a guest names is the tick it draws (%.2f vs %.2f)"
					% [clock_delay, replica_delay])
			check(newest >= 0 and view >= 0 and float(newest - view) >= 5.0,
				"and it trails the newest snapshot by that delay (%d vs %d, %.2f ticks)"
					% [newest, view, clock_delay])
			# The link really was on, both ways: the guest's intents sat in its
			# uplink queue and were released, or this run proves nothing about
			# latency. The host's own count is checked with the same intent.
			# At 60 Hz the press lands about two-thirds of a second in: the town
			# has no warcamp to walk through before the fight now, so the floor
			# only has to prove a steady stream went through the link.
			check(int(seen.get("uplink", 0)) > 30,
				"The guest's intents ran through the simulated link (%d released)"
					% int(seen.get("uplink", 0)))
			# One release per owned body per tick, and the warcamp's guards are
			# gone: the count follows the three bodies the host fields, so the
			# floor is well under the old warband-of-ten number.
			check(int(flow.session._link.released) > 50,
				"The host's poses ran through the simulated link too (%d released)"
					% int(flow.session._link.released))
			# Passing through a queue is not the same as being delayed by it: the
			# hold time is what the game felt.
			var wait := float(flow.session._link.mean_wait())
			check(wait >= 0.06 and wait <= 0.10,
				"The host's poses were held for the delay asked for (%.3f s)" % wait)
			check(int(flow.session._link.discarded) > 0,
				"And the link lost pose packets, as an unreliable one does (%d)"
					% int(flow.session._link.discarded))
			check(float(flow.session._link.drop) > 0.0,
				"with the losses typed: deaths and leaves are reliable and never drop")
		# A queued intent is not a hit. Only this guest's kill on this exact mob
		# permits the corpse and pickup portions of the scenario to proceed.
		var struck := await _wait_until(func(): return is_instance_valid(dummy) and not dummy.alive, 3.0)
		var credited: bool = struck and is_instance_valid(combat_actor) and dummy.last_hitter == combat_actor.slot
		check(credited, "The guest's swing kills the host target (hp=%s hitter=%s)" % [
			str(dummy.health if is_instance_valid(dummy) else "gone"),
			str(dummy.last_hitter if is_instance_valid(dummy) else "gone")])
		if not credited:
			return
		var vacuum = world.get("loot")
		corpse_id = _target_corpse(vacuum)
		check(corpse_id > 0, "The guest's kill leaves its own body to search")
		if corpse_id <= 0:
			return
		report.probe.rpc_id(guest_peer, "corpse")
		var seen := await _wait_until(func(): return reports.has("corpse"), 10.0)
		check(seen, "The guest's corpse screen lists the host's body")
		if seen:
			check(int((reports["corpse"] as Dictionary).get("corpses", 0)) > 0,
				"The guest imported the corpse record")
		var emptied := await _wait_until(func(): return corpse_id > 0 \
			and not vacuum.has_corpse(corpse_id), 10.0)
		check(emptied, "The guest's take empties the host's body")
		if not emptied or not is_instance_valid(combat_actor):
			return
		# And a drop on the host's ground is a drop the guest's K can take.
		var at: Vector3 = (combat_actor as Node3D).global_position + Vector3(0.8, 0.0, 0.0)
		drop = world.spawn_pickup("sword_short", at)
		check(drop != null, "The host drops a piece beside the guest")
		# Knowing the host's drop id grants neither its reach nor another copy.
		var distant_at: Vector3 = at + Vector3(30.0, 0.0, 0.0)
		var distant = world.spawn_pickup("sword_short", distant_at)
		check(distant != null, "The host also drops a piece across the field")
		if distant != null:
			check(not bool(world.loot_for_peer(guest_peer, "quick", distant.drop_id)),
				"an exact drop id outside the guest body's reach is refused")
			check(is_instance_valid(distant) and not bool(distant.get("collected")),
				"and that piece stays on the host's ground")
		report.probe.rpc_id(guest_peer, "drop")
		var taken := await _wait_until(func(): return not is_instance_valid(drop) or drop.collected, 10.0)
		check(taken, "The guest's K takes the host's drop")
		var confirmed := await _wait_until(func(): return reports.has("drop"), 5.0)
		check(confirmed and reports.drop.get("cleared", false), "the guest retires that exact ground copy")
		# The booking happens on the host, so the guest's own looted list can only
		# be fed from the wire: the list is how a guest reads what the warband is
		# winning, and an empty one for a whole session is the "no loot stream"
		# report.
		var piece_name := str(State.ITEMS.get("sword_short", {}).get("name", "sword_short"))
		var fed := await _wait_until(func(): return world.loot_feed != null \
			and " ".join(world.loot_feed.lines()).to_upper().contains(
				piece_name.to_upper()), 5.0)
		check(fed, "the guest's looted list carries the host's booking (%s)" % str(
			world.loot_feed.lines() if world.loot_feed != null else []))
	# --- the square raises its own, either way round ----------------------
	# A party may fight in the town; that is allowed. What may not happen is a
	# player losing the session to it: a body that goes down on the square's ground
	# is picked up by the other soul's own five seconds, and never bleeds out.
	if peer_lost:
		return
	var host_body = flow.session.controller.body_of(host_merc)
	var both_seated: bool = is_instance_valid(host_body) and is_instance_valid(combat_actor) \
		and host_body == flow.session.controller.body_for_peer(1) \
		and combat_actor == flow.session.controller.body_for_peer(guest_peer)
	check(both_seated, "Both souls still own their live bodies before the square revive")
	if not both_seated:
		return
	var host_at: Vector3 = (host_body as Node3D).global_position
	var guest_at: Vector3 = (combat_actor as Node3D).global_position
	var square: Vector3 = world.town.global_position
	(host_body as Node3D).global_position = square + Vector3(-1.0, 0.2, 2.0)
	(combat_actor as Node3D).global_position = square + Vector3(1.0, 0.2, 2.0)
	for _beat in 10:
		await physics_frame
	if peer_lost or not is_instance_valid(host_body) or not is_instance_valid(combat_actor):
		check(false, "Lost a participant on the way to the square")
		return
	check(world.town.in_square(host_body) and world.town.in_square(combat_actor),
		"both souls stand on the square's ground")
	# The guest's body goes down: the host holds its revive.
	combat_actor.enter_downed(1)
	check(bool(combat_actor.get("downed")), "a blow puts the guest's body on the floor")
	check(bool(combat_actor.get("home_ground")),
		"and the town marks the ground it fell on as its own")
	var host_channel := bool(world._revive_from(host_body, true))
	check(host_channel, "the host opens a revive on the guest's body")
	var guest_up := await _wait_until(
		func(): return is_instance_valid(combat_actor) and not combat_actor.downed, 8.0)
	check(guest_up, "five seconds of the host's hands stands the guest up")
	if not guest_up or not is_instance_valid(host_body):
		return
	# And the other way round: the guest's own G on the host's body.
	host_body.enter_downed(2)
	check(bool(host_body.get("downed")), "the host's body goes down on the square")
	report.probe.rpc_id(guest_peer, "revive")
	var host_up := await _wait_until(func(): return is_instance_valid(host_body) and not host_body.downed, 10.0)
	check(host_up, "and the guest's own press stands the host back up")
	if not host_up or not is_instance_valid(combat_actor):
		return
	check(bool(host_body.get("alive")) and bool(combat_actor.get("alive")),
		"neither soul lost a body to the scrap")
	# Back out to the trail for the rest of the run: the square's rule is the
	# square's, and the road is the campaign's.
	(host_body as Node3D).global_position = host_at
	(combat_actor as Node3D).global_position = guest_at
	for _beat in 10:
		await physics_frame
	if peer_lost or not is_instance_valid(host_body):
		check(false, "Lost a participant on the way back from the square")
		return
	check(not world.town.in_square(host_body), "the party is back on the road")

	# --- killing the guest's body with the last one left -------------------
	# A blow on a downed campaign body finishes it. The soul inside is ejected,
	# and with the host's own body the only one left standing, the guest watches.
	var guest_actor = flow.session.controller.body_of(guest_merc)
	var host_actor = flow.session.controller.body_of(host_merc)
	check(guest_actor != null and is_instance_valid(guest_actor), "The guest's body stands")
	check(host_actor != null and is_instance_valid(host_actor), "The host's body stands")
	if guest_actor != null and is_instance_valid(guest_actor) and host_actor != null:
		guest_actor.enter_downed(host_actor.slot)
		guest_actor.take_damage(200.0, host_actor.slot)
		if not bool(guest_actor.get("alive")):
			check(true, "The guest's body is finished")
		else:
			check(false, "The guest's body is finished (%s health, downed %s)"
				% [str(guest_actor.get("health")), str(guest_actor.get("downed"))])
	var ejected := await _wait_until(
		func(): return int(flow.session.ownership().get(guest_peer, -1)) == 0, 15.0)
	check(ejected, "The finished body's soul is let go (%s)"
		% str(flow.session.ownership().get(guest_peer, -1)))
	if not ejected:
		return
	check(int(flow.session.ownership().get(1, 0)) == host_merc,
		"The soul already inside the last body keeps it")
	check(host_actor != null and is_instance_valid(host_actor) and bool(host_actor.alive),
		"The last body is still standing with its soul inside")
	check(flow.session.controller.merc_for_peer(guest_peer) <= 0,
		"The host's field no longer seats the guest")
	check(not flow.session.controller.possessing_peers().has(guest_peer),
		"The guest is a watcher on the host's field")

	report.probe.rpc_id(guest_peer, "watch")
	var watch_seen := await _wait_until(func(): return reports.has("watch"), 15.0)
	check(watch_seen, "The guest reports what it is watching")
	if watch_seen:
		var data: Dictionary = reports["watch"]
		check(int(data.get("own_merc", 1)) <= 0,
			"The guest's soul is in no body (%s)" % str(data.get("own_merc")))
		check(int(data.get("watching", -1)) == host_merc,
			"The guest watches the body somebody else is inside (%s)" % str(data.get("watching")))
		check(str(data.get("watching_holder", "")) == "Host",
			"The guest's panel names who has it (%s)" % str(data.get("watching_holder")))
		check(bool(data.get("mission_watch", false)),
			"The guest's panel identifies the body and player being watched (%s)" % str(data.get("body_lines", [])))
		check(str(data.get("role", "")) == "client" and bool(data.get("lent", false)),
			"The guest is still playing the host's lent warband")
		check(int(data.get("failures", 1)) == 0,
			"The guest's own checks all pass (%d failed): %s"
				% [int(data.get("failures", 1)), str(data.get("failed", []))])
	else:
		return

	# --- a name sworn after the guest fell is the host's ally --------------
	# The soul that waits is not owed a mercenary the recruiter hired: the new
	# body stands up as the band's own and nobody is moved into it.
	var late_id: int = warband.add_mercenary(LATE_NAME)
	warband.roster.equip(late_id, "main", "sword_short")
	check(not warband.roster.is_reserve(late_id), "The third name has a place on the field")
	var fielded := await _wait_until(
		func(): return flow.session.controller.body_of(late_id) != null, 5.0)
	check(fielded, "The host's world fields the third body")
	var host_field: Array = world.get("bodies") if world.get("bodies") is Array else []
	check(fielded and host_field.has(flow.session.controller.body_of(late_id)),
		"and wires it with the rest of the band")
	check(warband.roster.has(late_id), "The warband takes a third body (%d)" % late_id)
	for _beat in 30:
		await physics_frame
	if peer_lost:
		return
	check(int(flow.session.ownership().get(guest_peer, 0)) == 0,
		"the waiting soul is not handed the band's new body (%s)"
			% str(flow.session.ownership().get(guest_peer, 0)))
	check(warband.souls.occupied_by(late_id) == 0,
		"the new body is the squad's own (%d)" % warband.souls.occupied_by(late_id))
	check(int(flow.session.ownership().get(1, 0)) == host_merc,
		"The host was never moved out of its body")
	report.probe.rpc_id(guest_peer, "late")
	var late_seen := await _wait_until(func(): return reports.has("late"), 15.0)
	check(late_seen, "The guest reports the field it is watching")
	if late_seen:
		var late: Dictionary = reports["late"]
		check(int(late.get("own_merc", 1)) <= 0,
			"The guest's soul is still in no body (%s)" % str(late.get("own_merc")))
		check(bool(late.get("fields_late", false)),
			"and its world stands the host's new body up as a replica")
	else:
		return

	# --- the guest leaves, its own campaign comes back ---------------------
	required_peer = 0 # From here on the leave is intentional.
	report.finish.rpc_id(guest_peer)
	var left := await _wait_until(
		func(): return flow.session != null and flow.session.peer_count() == 1, 20.0)
	check(left, "The host is alone again after the guest leaves")
	if left and flow.session != null and flow.session.controller != null:
		check(not flow.session.connected_peers().has(guest_peer),
			"The departed peer is gone from the session")
		var freed := await _wait_until(
			func(): return flow.session == null or flow.session.controller == null \
				or flow.session.controller.body_for_peer(guest_peer) == null, 5.0)
		check(freed, "The departed guest no longer owns a body on the host")
		check(warband.souls.occupied_by(late_id) == 0, "The router frees the departed body")
		check(warband.roster.has(late_id), "The host's warband keeps the body it took on")
		# Restoration is checked by the child after the socket is closed. A
		# disconnect alone cannot tell the host those assertions passed.
		var code := OS.get_process_exit_code(child_pid)
		var until := mini(deadline_ms, Time.get_ticks_msec() + 5000)
		while code < 0 and Time.get_ticks_msec() < until:
			await process_frame
			code = OS.get_process_exit_code(child_pid)
		check(code == 0, "The guest exits after checking its restored campaign (exit %d)" % code)

func _sword_ready(actor) -> bool:
	return is_instance_valid(actor) and actor.alive and not actor.downed \
		and actor.rig.weapon in ["sword", "dual"] and actor.combat.stagger_time <= 0.0 \
		and actor.combat.attack_progress >= 0.999 \
		and actor.combat.melee_progress_for("right") >= 1.0 - 0.000001 and actor.rig.can_begin_melee("right")

func _field_target(feet: Vector3, replica: bool):
	var target := Watcher.new()
	target.name = DUMMY_NAME
	target.mob_id = "hollow_warden"
	target.health_pool = 8.0
	target.position = feet
	world.add_child(target)
	world.guards.append(target)
	# This encounter checks an authored pickup next, not a random weapon that
	# could land closer. The watcher still wears the loot its corpse books.
	target.take_weapon_item()
	target.take_off_item()
	if replica:
		target.mark_replica() # Not visible or solid until the real host snapshot arrives.
	else:
		target.set_physics_process(false) # Stationary, but still an authoritative hurtbox.
	return target

func _target_corpse(vacuum) -> int:
	if vacuum != null:
		for id in vacuum.corpse_ids():
			if vacuum.corpse_name(id) == DUMMY_NAME:
				return int(id)
	return 0

## The guest aims at one of its replicated offers and confirms that choice. Check the
## result on both machines, including the run-only key row for a fitting skill.
func _check_guest_chests(peer: int) -> void:
	var run = world.roguelite
	var guest = world.controller.body_for_peer(peer)
	var trail_seat: Vector3 = guest.global_position
	guest.teleport_to(world.town.service_point("roguelite_portal") + Vector3.RIGHT * 2, 0.0)
	# The guest sends the real start request twice, then pumps only the wire:
	# the host must finish without that guest contributing even one build frame.
	report.probe.rpc_id(peer, "slow_gate_start")
	var pending := await _wait_until(func(): return run.is_preparing(), 8.0)
	check(pending, "The host accepted one preparation from the guest")
	var first_hint: Dictionary = run._door.duplicate(true)
	var opened := await _wait_until(func(): return run.run_active and not run.is_preparing(), 15.0)
	check(opened, "The host completed the seated guest's portal request without waiting for its renderer")
	report.probe.rpc_id(peer, "resume_gate:%d" % run.pose_field())
	if not opened or not await _check_linked_floor(peer, 1): return
	# Let the real stage reach physics and the first extra pack hatch. Re-send
	# the late-join constructor log over ENet to an already participating guest:
	# a sync must neither duplicate a beast nor lose its rolled form/pace/pool.
	await _wait_until(func(): return run._blood_live() >= 2, 5.0)
	var expected := _blood_signatures()
	check(expected.size() >= 2, "the co-op host fields an additional Blood Spawn pack")
	var relics = run.field_relics
	var coffer = null
	for fixture in relics._live.values():
		if fixture.kind == "guild_cache":
			coffer = fixture
			break
	check(is_instance_valid(coffer), "the co-op floor includes a real gold coffer")
	if not is_instance_valid(coffer):
		return
	coffer.receive_relic_hit(9, world.controller.active_body().slot)
	var expected_relics := _relic_signatures()
	run.handle_request(peer, {"t": "sync"})
	report.probe.rpc_id(peer, "brood_sync")
	await _wait_until(func(): return reports.has("brood_sync"), 8.0)
	var observed: Dictionary = reports.get("brood_sync", {}).get("bodies", {})
	for id in expected:
		check(observed.get(id) == expected[id], "the guest builds the same Blood Spawn: " + str(id))
	check(not observed.has("duplicate"), "sync does not stand a second replica")
	check(reports.get("brood_sync", {}).get("relics", {}) == expected_relics,
		"a live sync preserves every field relic's actual position, type and remaining pool")
	var coins: int = run.gold()
	coffer.receive_relic_hit(coffer.health, world.controller.active_body().slot)
	run.handle_request(peer, {"t": "sync"})
	report.probe.rpc_id(peer, "cache_spent")
	await _wait_until(func(): return reports.has("cache_spent"), 4.0)
	var spent: Dictionary = reports.get("cache_spent", {})
	check(int(spent.get("gold", -1)) == run.gold() and run.gold() == coins + 24
		and spent.get("relics", {}) == _relic_signatures(), "the real guest keeps the coffer spent and shares one payout")
	# A new elite stands on a real constructor in both processes. Sync during
	# its tell; the guest must not display it twice or miss the locked release.
	var target = world.controller.body_for_peer(peer)
	var at: Vector3 = run.stage.entry_posts(1)[0]
	run._spawn_spec({"kind":"watcher", "species":"hollow_warden", "elite":true}, at + Vector3.LEFT * 4.0)
	var ranked = run._mobs.back()
	var ice = run.elite_rites.begin(ranked, target, "rime_javelins")
	if is_instance_valid(ice):
		run.handle_request(peer, {"t": "sync"})
		report.probe.rpc_id(peer, "ranked_ice")
		await _wait_until(func(): return reports.has("ranked_ice"), 5.0)
		var displayed: Dictionary = reports.get("ranked_ice", {})
		check(displayed.get("school", "") == "rime_javelins" and int(displayed.get("copies", 0)) == 1
			and bool(displayed.get("remote", false)) and float(displayed.get("size", 0.0)) > 1.15,
			"the peer shows one released ice volley on the larger ranked body after a live resync")
	else:
		check(false, "the live elite can begin its tell")
	run.admin_kill_all()
	run.tick(0.2)
	for tag in ["skill_chest", "mod_chest"]:
		if tag == "mod_chest":
			run.active_contract["chest"]["surface"] = Mods.CHEST_ATTACK
			run.admin_stand_chests()
		var chest := _chest_for(peer)
		check(chest != null, "The host deals the guest its own %s" % tag)
		if chest == null:
			break
		var serial := int(chest.get_meta("serial"))
		var offers: Array = run.offers_of(Props.payload_of(chest), peer)
		var actor = world.controller.body_for_peer(peer)
		check(is_instance_valid(actor), "The guest has a live seat for the chest")
		if not is_instance_valid(actor):
			return
		var host_body = world.controller.active_body()
		var observer_bar := _visible_hotbar()
		# The watching host cannot stand between the guest's shoulder and the
		# rewards: the centre ray still respects characters and world cover.
		var turn := _chest_approach(chest)
		check(turn >= 0, "No clear shoulder view of the guest's chest")
		if turn < 0: return
		var yaw := turn * TAU / 8.0
		actor.teleport_to(_chest_stand(chest, yaw), yaw)
		host_body.teleport_to(chest.global_position + Vector3.LEFT.rotated(Vector3.UP, yaw) * 4.5, yaw - PI / 2)
		report.probe.rpc_id(peer, "%s:%d:%d" % [tag, serial, turn])
		await _wait_until(func(): return reports.has(tag + "_open") or reports.has(tag), 6.0)
		check(reports.has(tag + "_open") and world.roguelite_hud.draft_count() == 0,
			"The guest's open lid draws no private signs in the host's view")
		if reports.has(tag + "_open"):
			await _capture_chest("host-" + tag)
			report.probe.rpc_id(peer, tag + "_ready")
		await _wait_until(func(): return reports.has(tag), 8.0)
		if peer_lost:
			return
		var reply: Dictionary = reports.get(tag, {})
		var picked := str(reply.get("id", ""))
		check(int(reply.get("blood_live", -1)) == 0, "no living replica survives the clear")
		check(offers.has(picked) and bool(reply.get("applied", false)),
			"The guest sees the reward it aimed at (%s: %s)" % [tag, reply])
		check(_visible_hotbar() == observer_bar, "a guest reward leaves the observing host's hotbar alone")
		var runner = run.player_of_peer(peer)
		check(is_instance_valid(runner), "The guest still has a run player for the reward")
		if not is_instance_valid(runner):
			return
		var booked: bool = warband.assigned_keys(int(runner.merc_id)).has(picked) if tag == "skill_chest" \
			else int(runner.engine.stacks_of(picked)) == 1
		check(booked and not run._props_by_serial.has(serial) and _chest_for(1) != null,
			"The host grants the guest's pick and spends only the guest's chest")
		check(_gate_count() == 0 and int(reply.get("gates", -1)) == 0,
			"neither view shows exits while the host still owes a reward")
	var last := _chest_for(1)
	var soul = world.controller.active_body()
	soul.global_position = last.global_position + Vector3.BACK
	var last_serial := int(last.get_meta("serial"))
	run._open_chest(last_serial, soul)
	check(bool(run.choose_draft(1, last_serial, 0).ok), "the last human settles the deal")
	report.probe.rpc_id(peer, "gates_open")
	await _wait_until(func(): return reports.has("gates_open"), 4.0)
	check(_gate_count() == 3 and int(reports.get("gates_open", {}).get("gates", -1)) == 3,
		"both seats see exactly three new physical doors after the last pick")
	# Consecutive Forest gates each prepare a new physical floor on both peers.
	for next_level in [2, 3]:
		if next_level == 3:
			run.admin_kill_all()
			run.tick(0.05)
			for serial in run._owed_chests.keys():
				var owner := int(run._owed_chests[serial])
				var actor = run.players[owner].body
				actor.global_position = run.prop_for_serial(serial).global_position + Vector3.BACK
				run._open_chest(serial, actor)
				if not run._offers_for(serial, owner).is_empty():
					run.choose_draft(owner, serial, 0)
		var previous_stage: int = run.stage.get_instance_id()
		for prop in run._props:
			if Props.prop_kind(prop) == "portal" and Props.payload_of(prop).get("biome") == "wilderness":
				soul.global_position = prop.global_position + Vector3.RIGHT
				run.handle_request(1, {"t": "use", "serial": prop.get_meta("serial")})
				break
		check(run.is_preparing(), "The connected host prepares every chosen stage")
		var crossed := await _wait_until(func(): return not run.is_preparing() and run.level == next_level, 12.0)
		check(crossed and run.biome_id == "wilderness" and run.stage.get_instance_id() != previous_stage,
			"Host activates a fresh Forest floor for each contract")
		if not crossed or not await _check_linked_floor(peer, next_level): return
	check(reports["linked_floor:1"].stage_id != reports["linked_floor:2"].stage_id and
		reports["linked_floor:2"].stage_id != reports["linked_floor:3"].stage_id,
		"The guest replaces its actual stage on every next floor")
	# Replay a consumed preparation hint; it cannot reopen old ground.
	flow.session.send_roguelite_to(peer, first_hint)
	report.probe.rpc_id(peer, "old_gate_hint")
	await _wait_until(func(): return reports.has("old_gate_hint"), 4.0)
	check(reports.get("old_gate_hint", {}).get("stage_id", 0) == reports["linked_floor:3"].stage_id,
		"An obsolete preparation ticket reopened a consumed gate")
	await _check_guest_compact(peer)
	run.admin_goto_town()
	guest.teleport_to(trail_seat, 0.0)

## Compare the live mirrors before requesting any late-join re-sync. Extra
## Blood Spawn have their own birth clock and a separate assertion below.
func _linked_floor() -> Dictionary:
	var run: RunDirector = world.roguelite
	var stage := run.stage as RogueliteStage
	if not is_instance_valid(stage): return {}
	var crowd := PackedStringArray()
	var mobs: Array = run._replicas.values() if run._client else run._mobs
	for mob in mobs:
		if is_instance_valid(mob) and not mob is RunDirector.BloodSpawn:
			crowd.append("%s|%s|%s|%s" % [mob.name, mob.get_script().resource_path,
				mob.get("mob_id"), mob.has_node(RunDirector.CorpseHold.RANK_TAG)])
	crowd.sort()
	return {"seed": stage.seed_value, "index": stage.stage_index, "biome": stage.biome_id,
		"variation": stage._variation, "level": run.level, "field": run.pose_field(),
		"room": stage.arena_layout.id if stage.arena_layout != null else "", "crowd": crowd,
		"contract": run.active_contract.duplicate(true)}

func _check_linked_floor(peer: int, level: int) -> bool:
	var expected := _linked_floor()
	check(expected.crowd.size() == world.roguelite._roster.size() and not expected.crowd.is_empty(),
		"Host presented the entire faction roster at activation")
	var tag := "linked_floor:%d" % level
	report.probe.rpc_id(peer, tag)
	var arrived := await _wait_until(func(): return reports.has(tag), 12.0)
	var reply: Dictionary = reports.get(tag, {})
	var ok: bool = arrived and reply.get("floor") == expected and reply.get("failures", -1) == 0
	check(ok, "Guest did not activate the exact prepared floor and ordered constructors: expected %s, got %s" % [expected, reply])
	return ok

## Called deferred, outside an RPC handler: with no SceneTree frames the
## staged build cannot finish. ENet still delivers the actual prepare, state
## and constructors, then the host's reliable delimiter on the same channel.
func _slow_gate_start() -> void:
	var run: RunDirector = world.roguelite
	check(run.request_start_run().get("ok", false), "Guest start press reached the request path")
	run.request_start_run()
	var until := Time.get_ticks_msec() + 15000
	while not reports.has("resume_gate") and Time.get_ticks_msec() < until:
		root.multiplayer.poll()
		OS.delay_msec(1)
	check(reports.has("resume_gate") and run.is_preparing() and not run.run_active
		and run.pose_field() == 0 and not is_instance_valid(run.stage) and run._replicas.is_empty(),
		"Slow guest applied a state or constructor before it had ground")
	var plan: Dictionary = run._door
	var state_receipt: Dictionary = {} if run._held.is_empty() else run._held.front()
	check(plan.get("t") == "gate_prepare" and state_receipt.get("t") == "state" and run._encounter_sent
		and plan.get("biome") == "wilderness" and plan.get("level") == 1 and plan.get("index") == 0
		and plan.get("variation") == 0 and plan.get("seed", -1) == state_receipt.get("seed", -2)
		and plan.get("ticket", -1) == state_receipt.get("gate_ticket", -2),
		"Linked guest did not receive the prepared ticket, matching state, and encounter fence in order")
	_reject_off_field_pose(int(reports.get("resume_gate", -1)), RogueliteStage.centre_for(0))

func _reject_off_field_pose(field: int, wrong_position: Vector3) -> void:
	var body = world.controller.body_for_peer(_own_peer())
	if not is_instance_valid(body):
		check(false, "Lost guest seat during the field change")
		return
	var position: Vector3 = body.global_position
	var previous_tick: int = body._last_snapshot_tick
	var pose: Dictionary = body.snapshot()
	pose.position = wrong_position
	flow.session.receive_snapshot(previous_tick + 1, [[_own_merc(), pose]], field)
	check(body._last_snapshot_tick == previous_tick and body.global_position == position,
		"Off-field pose was ingested by the seated guest")

## Visit the first actual stop in this seed selling the intentionally bad deal.
## Do not inject it into a chest or grant its id. The two processes exercise
## the merchant panel, shared purse, sender attribution and signature mirror.
func _check_guest_compact(peer: int) -> void:
	var run = world.roguelite
	var ids := Mods.compact_ids()
	var offset := posmod(ids.find("black_contract") - int(run.run_seed), ids.size())
	var stop := floori(float(offset) / run.COMPACTS_PER_STOP)
	var floor_number: int = floori(stop / 2.0) * run.BOSS_EVERY + (run.MARKET_LEVEL if stop % 2 == 0 else run.SHOP_LEVEL)
	var price := Mods.stall_price(Mods.RARITY_GREED, floor_number)
	warband.award_gold(price * 2)
	run.admin_goto_level(floor_number)
	var stalls: Array = run.shop_wares.keys()
	check(stalls.size() == 1, "the stop stands one public counter")
	if stalls.size() != 1:
		return
	var serial := int(stalls[0])
	var wares: Array = run.shop_wares[serial]
	var index := wares.find_custom(func(w): return w.id == "black_contract")
	check(index >= 0, "the bad deal is really for sale at this stop")
	if index < 0:
		return
	var runner = run.player_of_peer(peer)
	runner.body.global_position = run.prop_for_serial(serial).global_position + Vector3.BACK * 0.8
	var before := int(run.gold())
	# The guest cannot sign for the body on the host's ring, even with a valid
	# quote from its book. Only the wire's sender id selects a buyer.
	run.handle_request(peer, {"t": "buy", "serial": serial, "index": index, "peer": 1,
		"quote": run.shop_quote(wares[index], 1)})
	check(run.gold() == before and runner.engine.stacks_of("black_contract") == 0,
		"a quote bound to another soul cannot spend or grant")
	report.probe.rpc_id(peer, "sign_compact")
	await _wait_until(func(): return reports.has("sign_compact"), 6.0)
	var reply: Dictionary = reports.get("sign_compact", {})
	check(reply.get("applied", false) and run.gold() == before - price and reply.get("gold", -1) == run.gold(),
		"the guest deliberately signs Black Contract for the displayed shared price: %s" % reply)
	for seat in run.players:
		check(run.players[seat].engine.stacks_of("black_contract") == (1 if seat == peer else 0),
			"the contract binds only the buying carrier, never the host or AI")
	var synced: Dictionary = Props.payload_of(run.prop_for_serial(serial)).wares[index]
	check(synced.get("signers", []) == [int(runner.merc_id)] and not synced.get("sold", false),
		"a late join reads one signature; all other bodies are still free to choose")
	var replay: Dictionary = run.buy(serial, index, peer, run.shop_quote(wares[index], peer))
	check(not replay.ok and run.gold() == before - price, "a replay cannot sell the same body a second copy")


func _click_guest_compact() -> void:
	var run = world.roguelite
	var hud = world.roguelite_hud
	var applied := false
	var nearby := await _wait_until(func():
		var actor = world.controller.active_body()
		return is_instance_valid(actor) and Props.prop_kind(run.nearest_prop(actor.global_position)) == "shop", 3.0)
	if nearby:
		world._try_interact()
		var turn: Button = hud._overlay_body.get_node_or_null("TurnLedger")
		if is_instance_valid(turn):
			turn.pressed.emit()
			for card in hud._shop_buttons:
				if card._name.text != Mods.name_of("black_contract"):
					continue
				var row := Mods.get_mod("black_contract")
				var terms := str(card._body.text)
				if not card.disabled and terms.contains(str(row.benefit)) and terms.contains(str(row.cost)):
					card.pressed.emit()
					applied = await _wait_until(func(): return run.player_of_peer(_own_peer()).engine.stacks_of("black_contract") == 1, 2.0)
				break
	_submit({"tag": "sign_compact", "applied": applied, "gold": run.gold()})


func _blood_signatures() -> Dictionary:
	var signatures := {}
	for mob in world.guards:
		if not is_instance_valid(mob) or not mob.is_in_group("blood_spawn") or not mob.alive:
			continue
		var id := str(mob.name)
		if signatures.has(id) or not id.begins_with("RogueB_"):
			signatures["duplicate"] = true
		signatures[id] = [mob.form, mob.fast, mob.volatile_body, mob.phase_seed, mob.max_health]
	return signatures

func _relic_signatures() -> Dictionary:
	var result := {}
	for prop in world.roguelite.field_relics._live.values():
		result[prop.serial] = [prop.kind, prop.global_position, prop.health]
	return result


func _gate_count() -> int:
	var n := 0
	for prop in world.roguelite._props:
		if Props.prop_kind(prop) == "portal":
			n += 1
	return n


func _chest_for(peer: int) -> Node3D:
	for prop in world.roguelite._props:
		if Props.prop_kind(prop) == "chest" and int(Props.payload_of(prop).get("owner", 0)) == peer:
			return prop
	return null

func _chest_stand(chest: Node3D, yaw: float) -> Vector3:
	return chest.global_position + (Vector3.BACK * 2.2 + Vector3.LEFT * PossessionCamera.SHOULDER_OFFSET).rotated(Vector3.UP, yaw)

func _chest_approach(chest: Node3D) -> int:
	var space := chest.get_world_3d().direct_space_state
	for turn in 8:
		var yaw := turn * TAU / 8.0
		var back := Vector3.BACK.rotated(Vector3.UP, yaw)
		var eye := chest.global_position + back * (2.2 + PossessionCamera.FOLLOW_DISTANCE) + Vector3.UP * 3.1
		var lid := chest.global_position + Vector3.UP * 2.4
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, lid, 1 | 2)).is_empty():
			return turn
	return -1

## Read the drawn keys and icons, not a prediction from the roster.
func _visible_hotbar() -> Array[String]:
	var ids: Array[String] = []
	for tile in world.hud.ability_tiles():
		if not tile.is_visible_in_tree():
			continue
		var id := str(tile._definition.get("id", ""))
		var key := str((ids.size() + 1) % 10)
		var drawn: bool = not id.is_empty() and tile._key.is_visible_in_tree() and tile._key.text == key \
			and tile._icon.is_visible_in_tree() and tile._icon.texture != null
		ids.append(id if drawn and tile._icon.texture == Skills.icon_texture(id) else "")
	return ids

func _aim_chest_reward(tag: String, serial: int, turn: int) -> void:
	var peer := _own_peer()
	var run = world.roguelite
	var yaw := turn * TAU / 8.0
	var camera: PossessionCamera = world.controller.camera_rig
	camera.rotate_view(yaw - camera.yaw, 0.33 - camera.pitch)
	var in_reach := await _wait_until(func():
		var chest := _chest_for(peer)
		var body = world.controller.active_body()
		if not is_instance_valid(chest) or chest.get_meta("serial") != serial or not is_instance_valid(body):
			return false
		var error: Vector3 = body.global_position - _chest_stand(chest, yaw)
		return Vector2(error.x, error.z).length() < 0.6 and run._local_prop(body, false) == chest, 3.0)
	var picked := ""
	var applied := false
	if in_reach:
		var chest := _chest_for(peer)
		var actor = world.controller.active_body()
		var locator: Control = world.roguelite_hud.find_child("ChestLocator", true, false)
		RewardAim.PointerGate.preview_aim = true # the ENet child never takes the host desktop's pointer
		RewardAim.key(world, KEY_G)
		var hud = world.roguelite_hud
		var offers: Array = run.offers_of(Props.payload_of(chest), peer)
		var index := offers.size() - 1
		if tag == "skill_chest":
			var kit: Dictionary = warband.roster.equipped_of(_own_merc())
			index = -1
			for i in offers.size():
				if Skills.fits_gear(Skills.by_id(offers[i]), State.ITEMS.get(kit.get("main"), {}),
						State.ITEMS.get(kit.get("off"), {})):
					index = i
					break
		var opened := await _wait_until(func(): return hud.draft_count() == offers.size() and index >= 0, 3.0)
		check(opened, "%s: guest could not open serial %d (offers=%s index=%d, drawn=%d, feet=%s)" % [
			tag, serial, offers, index, hud.draft_count(), actor.global_position])
		if opened:
			_submit({"tag": tag + "_open"})
			await _wait_until(func(): return reports.has(tag + "_ready"), 3.0)
		if opened and await RewardAim.aim(world, index):
			picked = str(offers[index])
			check(hud.draft_highlighted() == index and world.hud._reticle.is_visible_in_tree(),
				"guest's centre ray inspects its own specimen")
			await _capture_chest("guest-" + tag)
			RewardAim.click(world, true)
			RewardAim.click(world, false)
			check(hud.draft_count() == offers.size() and hud._draft.pending and hud.draft_highlighted() == -1,
				"sending a guest pick locks input and clears its inspection before the host replies")
			if is_instance_valid(hud._draft):
				for exhibit in hud._draft.exhibits:
					check(not exhibit.detail.is_visible_in_tree(), "no stale detail on a pending guest")
				# A second complete confirm reaches the pending state, not the host book.
				RewardAim.key(world, KEY_G)
			if await _wait_until(func(): return _chest_for(peer) == null, 3.0):
				await process_frame
				check(is_instance_valid(locator) and not locator.is_visible_in_tree(),
					"the guest has no unpaid locator while the host still has its own chest")
				if tag == "skill_chest":
					applied = await _wait_until(func(): return actor.rig.ability_loadout.has(picked) \
						and _visible_hotbar().has(picked), 2.0)
					if applied:
						await _capture_chest("guest-granted-skill")
				else:
					applied = int(run.player_of_peer(peer).engine.stacks_of(picked)) == 1
	else:
		check(false, "%s: guest seat never reached and resolved chest %d" % [tag, serial])
	_submit({"tag": tag, "id": picked, "applied": applied, "blood_live": run._blood_live(), "gates": _gate_count()})

func _capture_chest(tag: String) -> void:
	var folder := OS.get_environment("IRONWOOD_DRAFT_PROOF")
	if folder.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(folder)
	var path := folder.path_join(tag + ".png")
	check(root.get_texture().get_image().save_png(path) == OK, "saved actual co-op view: " + path)

func _client_peer() -> int:
	if flow == null or flow.session == null:
		return 0
	for peer_id in flow.session.connected_peers():
		if int(peer_id) != 1:
			return int(peer_id)
	return 0

func _store_report(payload: Dictionary) -> void:
	var tag := str(payload.get("tag", payload.get("kind", "report")))
	reports[tag] = payload
	if str(payload.get("kind", "")) == "error":
		print("WARBAND_COOP_CLIENT_ERROR  ", str(payload.get("detail", "")), "  (tag=", tag, ")")

func _on_host_timeout() -> void:
	if not host_closing:
		check(false, "Campaign exceeded its %.0fs watchdog" % WATCHDOG_SECONDS)
		peer_lost = true
		await _host_done()

func _host_done() -> void:
	if host_closing:
		return
	host_closing = true
	if required_peer > 0 and _client_peer() == required_peer:
		report.finish.rpc_id(required_peer)
	required_peer = 0
	if child_pid > 0:
		var grace := Time.get_ticks_msec() + 1500
		while OS.is_process_running(child_pid) and Time.get_ticks_msec() < grace:
			await create_timer(0.05).timeout
		if OS.is_process_running(child_pid):
			OS.kill(child_pid)
			var reaped := Time.get_ticks_msec() + 2000
			while OS.is_process_running(child_pid) and Time.get_ticks_msec() < reaped:
				await create_timer(0.05).timeout
	if flow != null and flow.session != null:
		flow.leave_warband()
	if current_scene != null:
		current_scene.queue_free()
	_remove(host_save)
	_remove(client_save)
	_remove(host_purse)
	_remove(client_purse)
	_remove(host_save + ".run")
	_remove(client_save + ".run")
	await process_frame
	print("WARBAND_COOP_CAMPAIGN_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)

# --- client ----------------------------------------------------------------

func _client_run() -> void:
	deadline_ms = Time.get_ticks_msec() + int((WATCHDOG_SECONDS - 4.0) * 1000.0)
	var args := OS.get_cmdline_user_args()
	var index := args.find("--coop-client")
	check(index >= 0 and args.size() >= index + 2, "The guest leg was given a port and a save path")
	if index < 0 or args.size() < index + 2:
		quit(1)
		return
	var port := int(args[index + 1])
	client_save = args[index + 2]
	client_purse = client_save + ".purse"
	root.get_node("Roguelite").save_path = client_save + ".run"
	warband = root.get_node_or_null("Warband")
	state = root.get_node_or_null("PlayerState")
	flow = root.get_node_or_null("GameFlow")
	check(warband != null and state != null and flow != null,
		"The guest's autoloads exist")
	if warband == null or state == null or flow == null:
		quit(1)
		return

	# A campaign of its own, on disk: the guest must get exactly this back.
	state.save_path = client_purse
	state.reset(false)
	warband.save_path = client_save
	warband.reset_state()
	warband.add_mercenary("Own Man")
	warband.save_state()
	check(FileAccess.file_exists(client_save), "The guest's own campaign was written")
	var own_bytes := FileAccess.get_file_as_bytes(client_save)

	flow.active = true
	flow.join_campaign("127.0.0.1", port, "Guest")

	report = Report.new()
	report.name = REPORT_NAME
	report.probe_requested.connect(_on_probe)
	report.strike_requested.connect(_on_strike)
	report.finish_requested.connect(_on_finish)
	root.add_child(report)

	var opened := await _wait_until(func(): return _world_is_ready(), 25.0)
	check(opened, "The guest's campaign world opens on the host's warband")
	if not opened:
		_submit({"kind": "error", "tag": "fatal", "detail": "the world never opened"})
		await _client_done(1)
		return
	world = current_scene
	_close_any_card()

	check(str(flow.warband_role()) == "client", "The guest reports the client role (%s)"
		% str(flow.warband_role()))
	check(str(world.get("start_area")) == "guest", "The guest opens as a guest (%s)"
		% str(world.get("start_area")))
	check(bool(warband.lent), "The guest plays the host's lent warband")
	check(warband.roster.count() >= SQUAD_NAMES.size(),
		"The guest fields the host's roster (%d)" % warband.roster.count())
	check(FileAccess.get_file_as_bytes(client_save) == own_bytes,
		"The borrowed warband never touches the guest's own save")
	var bodies: Array = world.get("bodies") if world.get("bodies") is Array else []
	check(bodies.size() >= SQUAD_NAMES.size(),
		"The guest fields the host's bodies (%d)" % bodies.size())
	var guest_guards: Array = world.get("guards") if world.get("guards") is Array else []
	# The town seeds no mobs of its own and the wire never invents one, so an
	# empty list is the right answer here; what must never stand on a guest is a
	# mob that runs its own brain.
	var all_replicas := true
	for guard in guest_guards:
		if not bool(guard.get("replica")):
			all_replicas = false
	check(all_replicas, "Every mob the guest fields is a replica (%d)" % guest_guards.size())

	var seated := await _wait_until(func(): return _own_merc() > 0, 25.0)
	check(seated, "The host seats the guest's soul in a body (%s)" % str(_own_merc()))
	if not seated:
		_submit({"kind": "error", "tag": "seat", "detail": "no body after the host's map: %s"
			% str(_probe_payload("seat"))})
		await _client_done(1)
		return
	check(_own_merc() != -1 and int(flow.session.ownership().get(_own_peer(), 0)) == _own_merc(),
		"The guest's map agrees with its own body")

	# --- the guest's own gear press wears the host's spare ------------------
	# Driven the way a player drives it: open the character screen, click the worn
	# main slot for the pieces the warband owns and choose the spare. On a lent copy
	# the press is a request; the piece moves when the host's copy comes back.
	var gear_merc := _own_merc()
	var worn_before := str(warband.roster.equipped_of(gear_merc).get("main", ""))
	check(worn_before != "sword_arming" and warband.stash.pooled_count("sword_arming") == 1,
		"The guest sees the host's spare on the shelf (%d)" % warband.stash.pooled_count("sword_arming"))
	var doll = DollScript.new()
	doll.name = "GuestDoll"
	root.add_child(doll)
	doll.configure(warband)
	doll.open(gear_merc)
	await process_frame
	doll.open_slot_menu("main")
	var spare_row: Variant = null
	for child in doll._menu_rows.get_children():
		if str(child.get_meta("item_id", "")) == "sword_arming":
			spare_row = child
	check(spare_row is Button, "the guest's gear page lists the spare blade")
	if spare_row is Button:
		(spare_row as Button).pressed.emit()
	check(str(warband.roster.equipped_of(gear_merc).get("main", "")) == worn_before,
		"and the press does not change the lent copy by itself (%s)" % doll.status_text())
	var worn := await _wait_until(func(): return str(
		warband.roster.equipped_of(gear_merc).get("main", "")) == "sword_arming", 12.0)
	check(worn, "The host's answer wears the piece on the guest's copy (%s) after [%s]" % [
		str(warband.roster.equipped_of(gear_merc).get("main", "")), doll.status_text()])
	check(str(flow.session.controller.seat_loadout(gear_merc).get("main", "")) == "sword_arming",
		"and the guest's own body wears it (%s)" % str(
			flow.session.controller.seat_loadout(gear_merc).get("main", "")))
	doll.close()
	_submit({"kind": "gear", "tag": "gear", "merc": gear_merc,
		"worn": str(warband.roster.equipped_of(gear_merc).get("main", ""))})

	var told := await _wait_until(func(): return guest_left or flow.session == null, WATCHDOG_SECONDS)
	if not told or not guest_left:
		_submit({"kind": "error", "tag": "finish", "detail": "the host never dismissed the guest"})
	await _client_done(0 if guest_left else 1)

func _own_peer() -> int:
	var id := root.multiplayer.get_unique_id()
	return id if id > 0 else 1

func _own_merc() -> int:
	if world == null or flow == null or flow.session == null or flow.session.controller == null:
		return -1
	return int(flow.session.controller.merc_for_peer(_own_peer()))

func _watching_merc() -> int:
	var body = flow.session.controller.watching() if flow.session != null \
		and flow.session.controller != null else null
	if body == null or not is_instance_valid(body):
		return -1
	return int(flow.session.controller.merc_of(body))

func _on_probe(tag: String) -> void:
	if world == null or not is_instance_valid(world):
		_submit({"kind": "error", "tag": tag, "detail": "the guest has no world"})
		return
	if tag == "old_gate_hint":
		var run: RunDirector = world.roguelite
		_submit({"tag": tag, "stage_id": run.stage.get_instance_id() if not run.is_preparing() and is_instance_valid(run.stage) else 0})
		return
	if tag == "slow_gate_start":
		_slow_gate_start.call_deferred()
		return
	if tag.begins_with("resume_gate:"):
		reports["resume_gate"] = tag.get_slice(":", 1).to_int()
		return
	if tag.begins_with("linked_floor:"):
		var level := tag.get_slice(":", 1).to_int()
		var run: RunDirector = world.roguelite
		await _wait_until(func(): return run.level == level and not run.is_preparing(), 10.0)
		_reject_off_field_pose(0 if level == 1 else run.pose_field() - 1, TRAIL_POINT)
		_submit({"tag": tag, "floor": _linked_floor(),
			"stage_id": run.stage.get_instance_id() if is_instance_valid(run.stage) else 0})
		return
	if tag == "seat":
		await _wait_until(func(): return _own_merc() > 0, 5.0)
	elif tag == "watch":
		# The controller acquires its watch during physics_step; the HUD paints
		# that transition on the next tick. Observe what the guest can read.
		await _wait_until(func(): return _own_merc() <= 0 and _watching_merc() > 0 \
			and bool(_probe_payload(tag).mission_watch), 5.0)
	elif tag == "brood_sync":
		_submit({"tag": tag, "bodies": _blood_signatures(), "relics": _relic_signatures()})
		return
	elif tag == "cache_spent":
		_submit({"tag": tag, "gold": world.roguelite.gold(), "relics": _relic_signatures()})
		return
	elif tag == "ranked_ice":
		var casts = world.roguelite.elite_rites
		await _wait_until(func():
			for sign_rite in casts._live.values():
				if sign_rite.rite == "rime_javelins" and sign_rite.released: return true
			return false, 3.8)
		var count := 0
		var remote := false
		var size_factor := 0.0
		for sign_rite in casts._live.values():
			if sign_rite.rite == "rime_javelins" and sign_rite.released:
				count += 1
				remote = sign_rite.mirror and sign_rite.caster.replica and sign_rite.targets().is_empty()
				size_factor = sign_rite.caster._rank_size
		_submit({"tag": tag, "school":"rime_javelins" if count else "", "copies":count, "remote":remote, "size":size_factor})
		return
	elif tag == "gates_open":
		_submit({"tag": tag, "gates": _gate_count()})
		return
	elif tag == "sign_compact":
		await _click_guest_compact()
		return
	elif tag in ["skill_chest_ready", "mod_chest_ready"]:
		reports[tag] = true
		return
	elif tag.get_slice(":", 0) in ["skill_chest", "mod_chest"]:
		await _aim_chest_reward(tag.get_slice(":", 0), tag.get_slice(":", 1).to_int(), tag.get_slice(":", 2).to_int())
		return
	elif tag == "late":
		# The band's new body arrives with the host's warband copy and its
		# snapshots, on their own clocks: the report waits for the replica.
		var fielded := await _wait_until(func():
			if flow.session == null or flow.session.controller == null:
				return false
			for merc_id in warband.roster.ids():
				if warband.roster.name_of(merc_id) == LATE_NAME:
					return is_instance_valid(flow.session.controller.body_of(merc_id))
			return false, 5.0)
		var late_payload := _probe_payload(tag)
		late_payload["fields_late"] = fielded
		_submit(late_payload)
		return
	elif tag == "revive":
		# The guest's own G, held: the scene's revive verb through the intent
		# channel, exactly as the key press runs it.
		var controls = flow.session.controller if flow.session != null else null
		if controls == null or controls.active_actor == null:
			_submit({"kind": "probe", "tag": tag, "opened": false})
			return
		var opened := bool(controls.act("revive", true))
		_submit({"kind": "probe", "tag": tag, "opened": opened})
		return
	elif tag == "recruiter":
		# The warband screen is a local page; the board on it is the host's. Read
		# what a guest's page shows, and press the verb behind it anyway.
		var page = world.get("screen")
		if page == null:
			_submit({"kind": "probe", "tag": tag, "hides_hires": false})
			return
		page.open()
		await process_frame
		var rows_hidden := true
		for hire_row in page._hire_rows:
			if (hire_row["root"] as Node).visible:
				rows_hidden = false
		var hire: Dictionary = warband.hire(warband.town_board()[0])
		_submit({"kind": "probe", "tag": tag, "hides_hires": rows_hidden,
			"hired": bool(hire.get("ok", false)),
			"message": str(hire.get("message", ""))})
		page.close()
		return
	elif tag == "corpse":
		# The record is a reliable RPC behind the kill's snapshot: wait for it, then
		# take the lot through the same intent a row click sends.
		var vacuum = world.get("loot")
		await _wait_until(func(): return _target_corpse(vacuum) > 0, 5.0)
		var id := _target_corpse(vacuum)
		if id > 0:
			world.request_corpse_take(id, "", true)
		_submit({"kind": "probe", "tag": tag, "corpses": vacuum.corpse_ids().size() if id > 0 else 0,
			"corpse": id})
		return
	elif tag == "drop":
		# The host's K test: the guest's own hand on its own world's drop, which
		# travels as an intent and is booked on the other machine. The drop is
		# announced on the host's loot poll, so wait for the copy to land here and
		# take the piece the test named, not whatever else happens to lie nearer.
		var arrived := await _wait_until(func():
			var nearest = world._nearest_pickup()
			return is_instance_valid(nearest) and nearest.item_id == "sword_short", 5.0)
		var cleared := false
		if arrived:
			var mirror = world._nearest_pickup()
			world.call("_try_loot")
			cleared = await _wait_until(func(): return not is_instance_valid(mirror) or mirror.collected, 3.0)
		_submit({"kind": "probe", "tag": tag, "near": arrived, "cleared": cleared})
		return
	_submit(_probe_payload(tag))


## Field the matching scene mob on the guest; the stream applies by node name.
## Wait for the actual crosshair, weapon and playout tick, not a frame count.
func _on_strike(feet: Vector3, first_tick: int) -> void:
	if flow.session == null or flow.session.controller == null:
		return
	var controller = flow.session.controller
	var actor = controller.active_actor
	var target = _field_target(feet, true)
	var camera = controller.camera_rig
	var ready := await _wait_until(func():
		if not is_instance_valid(controller) or not is_instance_valid(target) or not _sword_ready(actor):
			return false
		if not controller.input_enabled or controller.active_actor != actor or not target.visible \
				or not target.alive or controller.view_tick() < first_tick or actor.global_position.distance_to(feet) >= 1.7:
			return false
		# Account for the slope and this mercenary's actual eye height. The
		# shoulder offset lines the ray up in X; pitch it through the torso.
		var torso: Vector3 = feet.lerp(target.get_aim_position(), 0.75)
		var eye_y: float = actor.global_position.y + camera.EYE_HEIGHT * actor.body_scale()
		var pitch := atan2(eye_y - torso.y, actor.global_position.z - torso.z)
		camera.rotate_view(-camera.yaw, pitch - camera.pitch)
		return controller.aim_sample().target == target, 5.0)
	if not is_instance_valid(controller):
		return
	var sent := false
	if ready:
		# One ordinary main-hand click. Check that it actually queued a verb,
		# not just that a synthetic input event was constructed.
		var held := int(controller.sync._link.held)
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_WHEEL_DOWN # The original right-hand overhead, via its binding.
		click.position = root.get_visible_rect().get_center()
		click.pressed = true
		root.push_input(click, true)
		click.pressed = false
		root.push_input(click, true)
		sent = int(controller.sync._link.held) > held
	# What the host is about to rewind against, from the guest's own books: the
	# clock that answers `view_tick()` and the delay a remote body is really
	# drawn at. They have to be the same number or the blow is judged against a
	# moment nobody was looking at.
	var replica = controller.body_for_peer(1)
	var replica_delay := -1.0
	if replica != null and is_instance_valid(replica):
		var timeline = replica.get("_timeline")
		if timeline != null:
			replica_delay = float(timeline.floor_delay_ticks)
	_submit({"kind": "strike", "tag": "strike", "actor": actor != null,
		"sent": sent, "view": controller.view_tick(),
		"newest": int(controller._clock.newest_tick()),
		"clock_delay": float(controller._clock.timeline.floor_delay_ticks),
		"replica_delay": replica_delay,
		"uplink": int(controller.sync._link.released),
		"owned": int(controller.merc_for_peer(controller.local_peer_id)),
		"active": int(controller.merc_of(actor)) if is_instance_valid(actor) else -1,
		"weapon": str(actor.rig.weapon) if is_instance_valid(actor) else "gone",
		"target_visible": is_instance_valid(target) and target.visible, "first_tick": first_tick,
		"on_target": is_instance_valid(target) and controller.aim_sample().target == target,
		"input_enabled": controller.input_enabled})

func _probe_payload(tag: String) -> Dictionary:
	var controller = flow.session.controller if flow.session != null else null
	var watching := _watching_merc()
	var holder := ""
	var lines: Array[String] = []
	var hud = world.get("hud")
	if hud != null and is_instance_valid(hud):
		if hud.has_method("body_lines"):
			lines = hud.body_lines()
		if controller != null:
			holder = str(flow.session.name_of(controller.watched_peer()))
	var watched_name: String = warband.roster.name_of(watching) if watching > 0 else ""
	return {
		"kind": "probe",
		"tag": tag,
		"role": str(flow.warband_role()) if flow != null else "",
		"start_area": str(world.get("start_area")),
		"lent": bool(warband.lent) if warband != null else false,
		"roster": warband.roster.count() if warband != null else -1,
		"own_merc": _own_merc(),
		"own_body": _own_merc() > 0 and controller != null and controller.body_of(_own_merc()) != null,
		"watching": watching,
		"watching_holder": holder,
		"mission_watch": lines.size() >= 2 and not watched_name.is_empty() \
			and lines[0].to_lower().contains(watched_name.to_lower()) and not holder.is_empty() \
			and lines[1].to_lower().contains(holder.to_lower()),
		"body_lines": lines,
		"gold": warband.gold() if warband != null else -1,
		"failed": failed_checks,
	}

func _on_finish() -> void:
	guest_left = true
	if flow != null:
		flow.leave_warband()

func _submit(payload: Dictionary) -> void:
	if not is_instance_valid(report) or not root.multiplayer.has_multiplayer_peer() \
			or not root.multiplayer.get_peers().has(1):
		return
	payload["checks"] = checks
	payload["failures"] = failures
	report.submit.rpc_id(1, payload)

func _client_done(code: int) -> void:
	# The session is over: the guest's own campaign must be the one it wrote.
	if warband != null and not flow.session:
		check(not bool(warband.lent), "The loan ends with the session")
		check(warband.roster.count() == 1 and warband.roster.name_of(warband.roster.ids()[0]) == "Own Man",
			"The guest's own campaign comes back (%d bodies)" % warband.roster.count())
	await process_frame
	if flow != null and flow.session != null:
		flow.leave_warband()
	_remove(client_purse)
	await process_frame
	quit(code if failures == 0 else 1)
