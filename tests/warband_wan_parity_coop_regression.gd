extends SceneTree
## Real-world internet (WAN) multiplayer parity regression.
##
## Spawns two real ENet Godot processes (host + guest) communicating over a
## harsh residential-internet link on BOTH uplink and downlink:
##   - 90 ms one-way latency (~180 ms RTT)
##   - ±25 ms jitter (packet reordering / arrival variance)
##   - 6% packet loss + 45% Gilbert-Elliott burst continuation (consecutive drops
##     and ENet reliable-channel head-of-line retransmit stalls)
##
## Verifies guest parity with Player 1 across every reported symptom:
##   1. Zero-lag Frame-0 local prediction (locomotion, no rubber-band snaps,
##      melee swings with alternating combo sides, guard, throw, bow & crossbow
##      cosmetic launch + duplicate-free authoritative reconciliation).
##   2. Live aim accuracy while rapidly turning & strafe-sprinting ("shots go
##      where the guest is looking NOW, not a second ago") + lag-compensated
##      hits & headshots on moving mobs.
##   3. Authoritative 60 Hz combat receipt stream: DamageNumbers, HEADSHOT,
##      CRIT, elemental DoT ticks, SLAIN lethal banners, crosshair hitmarkers,
##      immediate health-bar updates, BloodSpawn & RangerClone hit parity,
##      TrainingDummy ping hitmarkers, and defense/guard-break receipts.

const Watcher = preload("res://scripts/warband/cage_watcher.gd")
const BloodSpawn = preload("res://scripts/roguelite/blood_spawn.gd")
const RangerClone = preload("res://scripts/ranger_clone.gd")
const ArrowScript = preload("res://scripts/arrow.gd")
const ThrownScript = preload("res://scripts/thrown_weapon.gd")
const CombatReceipts = preload("res://scripts/warband/combat_receipts.gd")
const DamageNumbers = preload("res://scripts/damage_numbers.gd")
const Elements = preload("res://scripts/elements.gd")
const CombatScript = preload("res://scripts/combat.gd")

const REPORT_NAME := "WanParityReport"
const TRAIL_POINT := Vector3(6.0, 0.0, -90.0)
const WATCHDOG_SECONDS := 75.0

## Harsh residential internet profile (180 ms RTT, ±25 ms jitter, 6% bursty loss).
const WAN_LAG := "0.09"
const WAN_JITTER := "0.025"
const WAN_DROP := "0.06"
const WAN_BURST := "0.45"

var checks := 0
var failures := 0
var failed_checks: Array[String] = []
var warband
var state
var flow
var world: Node3D
var report: Report
var child_pid := -1
var host_save := ""
var client_save := ""
var host_purse := ""
var client_purse := ""
var deadline_ms := 0
var reports: Dictionary = {}
var required_peer := 0
var peer_lost := false
var host_closing := false
var guest_left := false

## Host-side observers for guest's authoritative arrows & moving target.
var _host_arrows: Array[Dictionary] = []
var _moving_target: Node3D = null
var _moving_origin := Vector3.ZERO
var _moving_phase := 0.0
var _moving_active := false

## Guest-side observers for spawned DamageNumbers and predicted arrows/throws.
var _guest_numbers: Array[Dictionary] = []
var _guest_number_nodes: Array = []


class Report:
	extends Node
	signal submitted(payload: Dictionary)
	signal command_received(cmd: String, data: Dictionary)
	signal finish_requested()

	@rpc("any_peer", "call_remote", "reliable")
	func submit(payload: Dictionary) -> void:
		submitted.emit(payload)

	@rpc("authority", "call_remote", "reliable")
	func command(cmd: String, data: Dictionary = {}) -> void:
		command_received.emit(cmd, data)

	@rpc("authority", "call_remote", "reliable")
	func finish() -> void:
		finish_requested.emit()


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		failed_checks.append(label)
		print("WARBAND_WAN_PARITY_FAIL  ", label)
		push_error(label)


func _new_temp(tag: String) -> String:
	return OS.get_user_data_dir().path_join("wan_parity_%s_%d_%d.json" % [
		tag, OS.get_process_id(), Time.get_ticks_usec()])


func _remove(path: String) -> void:
	if not path.is_empty() and FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func _wait_until(predicate: Callable, timeout: float) -> bool:
	var limit := int(timeout * 1000.0)
	if deadline_ms > 0:
		limit = mini(limit, deadline_ms - Time.get_ticks_msec())
	var until := Time.get_ticks_msec() + maxi(limit, 0)
	while Time.get_ticks_msec() < until:
		if peer_lost:
			return false
		if bool(predicate.call()):
			return true
		await process_frame
	return not peer_lost and bool(predicate.call())


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	if OS.get_cmdline_user_args().has("--coop-wan-client"):
		await _client_run()
	else:
		await _host_run()


# --- host ------------------------------------------------------------------

func _host_run() -> void:
	deadline_ms = Time.get_ticks_msec() + int(WATCHDOG_SECONDS * 1000.0)
	create_timer(WATCHDOG_SECONDS, true, false, true).timeout.connect(_on_host_timeout)

	# Enable harsh WAN link on the host process too (child inherits via env).
	OS.set_environment("IRONWOOD_COOP_LAG", WAN_LAG)
	OS.set_environment("IRONWOOD_COOP_JITTER", WAN_JITTER)
	OS.set_environment("IRONWOOD_COOP_DROP", WAN_DROP)
	OS.set_environment("IRONWOOD_COOP_BURST", WAN_BURST)

	warband = root.get_node_or_null("Warband")
	state = root.get_node_or_null("PlayerState")
	flow = root.get_node_or_null("GameFlow")
	check(warband != null and state != null and flow != null, "Autoloads exist on host")
	if warband == null or state == null or flow == null:
		await _host_done()
		return

	host_save = _new_temp("host_save")
	client_save = _new_temp("client_save")
	host_purse = host_save + ".purse"
	client_purse = client_save + ".purse"
	root.get_node("Roguelite").save_path = host_save + ".run"

	state.save_path = host_purse
	state.reset(false)
	warband.save_path = host_save
	warband.reset_state()
	var host_id: int = warband.ensure_host_player()
	warband.enter_field(host_id)
	warband.save_checkpoint("trail_start", "trail", TRAIL_POINT, "WAN_HOST")

	var probe := PacketPeerUDP.new()
	check(probe.bind(0) == OK, "Allocated free UDP port for WAN test")
	var port := probe.get_local_port()
	probe.close()
	if port <= 0:
		await _host_done()
		return

	flow.active = true
	flow.host_campaign(port, "WanHost", flow.HOST_CHECKPOINT)
	var loaded := await _wait_until(func():
		return current_scene != null and current_scene.get("controller") != null \
			and flow.session != null and str(flow.warband_role()) == "host", 20.0)
	check(loaded, "Host opened ENet socket on port %d and loaded warband world" % port)
	if not loaded:
		await _host_done()
		return
	world = current_scene
	world.child_entered_tree.connect(_on_host_world_child)

	report = Report.new()
	report.name = REPORT_NAME
	report.submitted.connect(_store_report)
	root.add_child(report)

	var child_args := PackedStringArray(["--headless", "--path",
		ProjectSettings.globalize_path("res://"), "--script", get_script().resource_path,
		"--", "--coop-wan-client", str(port), client_save,
		"--coop-lag", WAN_LAG, WAN_JITTER, WAN_DROP, "--coop-burst", WAN_BURST])
	child_pid = OS.create_process(OS.get_executable_path(), child_args)
	check(child_pid > 0, "Launched real WAN guest child process")
	if child_pid <= 0:
		await _host_done()
		return

	var joined := await _wait_until(func():
		return _client_peer() > 0 and flow.session.controller.body_for_peer(_client_peer()) != null \
			and reports.has("ready"), 25.0)
	var guest_peer := _client_peer()
	check(joined and guest_peer > 0, "Guest connected over WAN link and entered world (peer=%d)" % guest_peer)
	if not joined or guest_peer <= 0:
		await _host_done()
		return
	required_peer = guest_peer
	flow.session.peer_left.connect(func(pid: int):
		if pid == required_peer and not host_closing:
			peer_lost = true)

	# Quiet open lane away from town guards / camp watchers.
	for guard in world.get("guards"):
		if is_instance_valid(guard):
			guard.set("replica", true)

	await _run_wan_scenarios(guest_peer)
	await _host_done()


func _on_host_world_child(node: Node) -> void:
	if node is ArrowScript:
		var arrow := node as ArrowScript
		# Record on the next physics frame after launch() populates velocity & shot_seq.
		call_deferred("_record_host_arrow", arrow)


func _record_host_arrow(arrow: ArrowScript) -> void:
	if not is_instance_valid(arrow) or not arrow.flying:
		return
	if arrow.shooter_peer > 1 or (is_instance_valid(arrow.shooter) and int(arrow.shooter.get("peer_id")) > 1):
		_host_arrows.append({
			"seq": int(arrow.shot_seq),
			"peer": int(arrow.shooter_peer),
			"origin": arrow.global_position,
			"dir": arrow.velocity.normalized() if arrow.velocity.length_squared() > 0.01 else Vector3.ZERO,
			"bolt": bool(arrow.bolt),
			"speed": arrow.velocity.length(),
		})


func _equip_guest(guest_peer: int, item_id: String) -> bool:
	var guest_char: int = flow.session.controller.player_for_peer(guest_peer)
	var actor = flow.session.controller.body_for_peer(guest_peer)
	if guest_char <= 0 or not is_instance_valid(actor):
		return false
	warband.enter_field(guest_char)
	warband.grant_gear(guest_char, item_id, 1)
	var res: Dictionary = world.inventory_for_peer(guest_peer, "equip", "pack", item_id, "")
	if not bool(res.get("ok", false)):
		warband.roster.equip(guest_char, "main", item_id)
		warband.roster.equip(guest_char, "off", "")
		warband.changed.emit()
	flow.session.controller.refresh_gear(guest_char)
	return await _wait_until(func():
		return is_instance_valid(actor) and str(actor.rig.held_main_id) == item_id, 3.0)


func _spawn_host_watcher(label: String, feet: Vector3, hp: float = 120.0) -> Node3D:
	var mob := Watcher.new()
	mob.name = label
	mob.mob_id = "hollow_warden"
	mob.replica = false
	world.add_child(mob)
	mob.global_position = feet
	mob.home = feet
	mob.safe_center = Vector3.INF
	mob.max_health = hp
	mob.health = hp
	mob.replica = true # Suppress random AI wander while keeping authoritative take_damage? No!
	# Keep replica = false so take_damage works authoritatively, and suppress wander via dormant = false + targets = [].
	mob.replica = false
	mob.targets = []
	mob.player = null
	mob._senses.seen = false
	world.guards.append(mob)
	return mob


func _spawn_host_blood(label: String, feet: Vector3, hp: float = 40.0) -> Node3D:
	var mob := BloodSpawn.new()
	mob.name = label
	mob.configure({"form": 1, "seed": 23}, 1.0, 1.0, 1.0)
	mob.replica = false
	world.add_child(mob)
	mob.global_position = feet
	mob.max_health = hp
	mob.health = hp
	mob.targets = []
	world.guards.append(mob)
	return mob


func _spawn_host_clone(label: String, feet: Vector3, hp: float = 50.0) -> Node3D:
	var mob := RangerClone.new()
	mob.name = label
	world.add_child(mob)
	mob.configure(7, 1, true, "scene")
	mob.auto_ai = false
	mob.spawn_at(feet)
	mob.max_health = hp
	mob.health = hp
	mob.targets = []
	world.guards.append(mob)
	return mob


func _run_wan_scenarios(guest_peer: int) -> void:
	var actor = flow.session.controller.body_for_peer(guest_peer)
	var host_body = flow.session.controller.body_for_peer(1)
	# Deterministic non-proc roll for ordinary swing/arrow/aim scenarios; Scenario 2c
	# explicitly flips roll_sample to 0.0 to test skill-proc arrow retirement too.
	actor.ability.roll_sample = func() -> float: return 1.0
	var stand: Vector3 = world._grounded_post(TRAIL_POINT + Vector3(0.0, 0.0, -14.0))
	actor.teleport_to(stand, 0.0)
	host_body.teleport_to(world._grounded_post(stand + Vector3(-8.0, 0.0, 4.0)), 0.0)
	check(await _equip_guest(guest_peer, "sword_arming"), "Host equipped sword_arming on guest")

	# --- Scenario 1: Frame-0 prediction (locomotion, melee, guard, throw) ---
	reports.erase("s1_prediction")
	report.command.rpc_id(guest_peer, "s1_prediction", {"stand": stand})
	var s1_ok := await _wait_until(func(): return reports.has("s1_prediction"), 14.0)
	check(s1_ok, "Scenario 1 completed on WAN guest")
	if s1_ok:
		var s1: Dictionary = reports["s1_prediction"]
		check(bool(s1.get("melee_frame0", false)),
			"Guest melee swing starts immediately on Frame 0 (not 180ms RTT): %s" % s1)
		check(str(s1.get("swing1_variant", "")) == "diagonal_right" \
				and str(s1.get("swing2_variant", "")) == "diagonal_left",
			"Guest melee taps alternate diagonal_right -> diagonal_left (%s -> %s)" % [
				str(s1.get("swing1_variant", "")), str(s1.get("swing2_variant", ""))])
		check(bool(s1.get("guard_frame0", false)) and bool(s1.get("guard_released", false)),
			"Guest guard engages and releases on Frame 0 (%s)" % s1)
		check(bool(s1.get("throw_predicted", false)),
			"Guest weapon throw spawns Frame-0 predicted visual blade (%s)" % s1)
		check(int(s1.get("throw_dupes", 99)) <= 1,
			"Guest thrown blade reconciles with zero duplicates (count=%d)" % int(s1.get("throw_dupes", 99)))
		check(float(s1.get("max_snap", 99.0)) < 1.0 and float(s1.get("moved_dist", 0.0)) > 1.0,
			"Guest locomotion is responsive with zero rubber-band snaps under 180ms WAN (moved=%.2fm max_snap=%.2fm)" % [
				float(s1.get("moved_dist", 0.0)), float(s1.get("max_snap", 99.0))])
		check(bool(s1.get("footsteps_local", false)),
			"Guest local footsteps/bloody-feet prediction ticks without waiting on host")

	# --- Scenario 2: Live aim parity while turning + sprinting (bow & crossbow) ---
	check(await _equip_guest(guest_peer, "bow_long"), "Host equipped bow_long on guest")
	actor.teleport_to(stand, 0.0)
	_host_arrows.clear()
	reports.erase("s2_bow_aim")
	report.command.rpc_id(guest_peer, "s2_bow_aim", {"stand": stand})
	var s2_ok := await _wait_until(func(): return reports.has("s2_bow_aim"), 14.0)
	check(s2_ok, "Scenario 2 (bow turn-and-fire) completed on WAN guest")
	if s2_ok:
		var s2: Dictionary = reports["s2_bow_aim"]
		check(bool(s2.get("draw_frame0", false)), "Guest bow draw begins on Frame 0")
		check(bool(s2.get("arrow_frame0", false)), "Guest bow release launches Frame-0 predicted arrow")
		check(int(s2.get("arrow_dupes", 99)) <= 1,
			"Guest bow arrow reconciles seamlessly with zero duplicates (count=%d)" % int(s2.get("arrow_dupes", 99)))
		var wanted_seq := int(s2.get("shot_seq", 0))
		var live_aim: Vector3 = s2.get("release_aim", Vector3.ZERO)
		var arrived := await _wait_until(func():
			for row in _host_arrows:
				if int(row.seq) == wanted_seq:
					return true
			return not _host_arrows.is_empty(), 2.5)
		check(arrived, "Host fired authoritative arrow for guest's turn-and-sprint shot")
		if arrived:
			var match_row: Dictionary = _host_arrows[-1]
			for row in _host_arrows:
				if int(row.seq) == wanted_seq:
					match_row = row
					break
			var expected_dir: Vector3 = (live_aim - Vector3(match_row.origin)).normalized()
			var actual_dir: Vector3 = Vector3(match_row.dir).normalized()
			var angle_deg := rad_to_deg(acos(clampf(expected_dir.dot(actual_dir), -1.0, 1.0)))
			check(angle_deg < 6.0,
				"Host arrow flies toward guest's LIVE post-turn aim, not 1s-old aim (err=%.2f deg, seq=%d/%d)" % [
					angle_deg, int(match_row.seq), wanted_seq])

	report.command.rpc_id(guest_peer, "s2_rejected")
	check(await _wait_until(func(): return reports.has("s2_rejected"), 6.0)
		and reports.s2_rejected.retired and actor.pending_shot_seq == 0,
		"The host retires a guest-only release without leaving a sequence for the next shot")

	# The three predicted shafts share a release sequence. Observe the actual
	# guest tree through the return trip, not just the host's total.
	report.command.rpc_id(guest_peer, "s2_volley")
	var volley_ok := await _wait_until(func(): return reports.has("s2_volley"), 9.0)
	var volley: Dictionary = reports.get("s2_volley", {})
	check(volley_ok and volley.get("predicted") == 3 and volley.get("peak") == 3,
		"Guest sees exactly three arrows throughout a volley, including adoption: %s" % volley)

	# Crossbow instant Frame-0 launch & live aim parity
	check(await _equip_guest(guest_peer, "xbow_heavy"), "Host equipped xbow_heavy on guest")
	await _wait_until(func(): return is_instance_valid(actor) and actor.rig.hands_ready_for_action(), 2.0)
	actor.teleport_to(stand, 0.0)
	_host_arrows.clear()
	reports.erase("s2_xbow_aim")
	report.command.rpc_id(guest_peer, "s2_xbow_aim", {"stand": stand})
	var xbow_ok := await _wait_until(func(): return reports.has("s2_xbow_aim"), 12.0)
	check(xbow_ok, "Scenario 2b (crossbow live aim) completed on WAN guest")
	if xbow_ok:
		var xb: Dictionary = reports["s2_xbow_aim"]
		check(bool(xb.get("bolt_frame0", false)), "Guest crossbow launches Frame-0 predicted bolt: %s" % xb)
		check(int(xb.get("bolt_dupes", 99)) <= 1,
			"Guest crossbow bolt reconciles with zero duplicates (count=%d arrows=%s)" % [
				int(xb.get("bolt_dupes", 99)), str(xb.get("arrow_info", []))])
		var xb_arrived := await _wait_until(func(): return not _host_arrows.is_empty(), 2.5)
		check(xb_arrived, "Host fired authoritative crossbow bolt for guest (host_phase=%s host_bow=%d host_ready=%s held=%s)" % [
			str(actor.rig.phase), int(actor.rig.bow_index), str(actor.rig.hands_ready_for_action()),
			str(flow.session.controller._held_attacks.has(actor))])
		if xb_arrived:
			var row: Dictionary = _host_arrows[-1]
			var live_aim: Vector3 = xb.get("release_aim", Vector3.ZERO)
			var expected_dir: Vector3 = (live_aim - Vector3(row.origin)).normalized()
			var angle_deg := rad_to_deg(acos(clampf(expected_dir.dot(Vector3(row.dir).normalized()), -1.0, 1.0)))
			check(angle_deg < 6.0, "Host crossbow bolt matches live post-turn aim (err=%.2f deg)" % angle_deg)

	# --- Scenario 2c: Guaranteed Bow Skill Proc retires Frame-0 predicted bolt cleanly ---
	actor.ability.roll_sample = func() -> float: return 0.0
	await _wait_until(func(): return is_instance_valid(actor) and actor.rig.hands_ready_for_action(), 2.0)
	reports.erase("s2_skill_proc")
	report.command.rpc_id(guest_peer, "s2_skill_proc", {})
	var proc_ok := await _wait_until(func(): return reports.has("s2_skill_proc"), 10.0)
	actor.ability.roll_sample = func() -> float: return 1.0
	check(proc_ok, "Scenario 2c (crossbow skill-proc reconciliation) completed on WAN guest")
	if proc_ok:
		var sp: Dictionary = reports["s2_skill_proc"]
		check(bool(sp.get("retired_cleanly", false)),
			"Skill proc retires Frame-0 predicted bolt with zero orphan cosmetic duplicates (%s)" % sp)

	# --- Scenario 3: Lag-compensated shot on a MOVING target under 180ms WAN ---
	check(await _equip_guest(guest_peer, "bow_long"), "Re-equipped bow_long for moving-target lag comp")
	actor.teleport_to(stand, 0.0)
	var move_base: Vector3 = world._grounded_post(stand + Vector3(-1.8, 0.0, -5.5))
	var mover := _spawn_host_watcher("WanMovingWatcher", move_base, 140.0)
	_moving_target = mover
	_moving_origin = move_base
	_moving_phase = 0.0
	_moving_active = true
	physics_frame.connect(_step_moving_target)
	var history = flow.session.controller.lag_history
	var mover_recorded := await _wait_until(func():
		return is_instance_valid(mover) and history.candidates(history.latest_tick()).has(mover), 3.0)
	check(mover_recorded, "Host recorded moving target in lag-compensation history")
	reports.erase("s3_moving_headshot")
	report.command.rpc_id(guest_peer, "s3_moving_headshot",
		{"stand": stand, "base": move_base, "first_tick": history.latest_tick()})
	var s3_ok := await _wait_until(func(): return reports.has("s3_moving_headshot"), 14.0)
	var mover_hit := await _wait_until(func():
		return is_instance_valid(mover) and mover.health < 139.5, 3.0)
	_moving_active = false
	if physics_frame.is_connected(_step_moving_target):
		physics_frame.disconnect(_step_moving_target)
	check(s3_ok and mover_hit,
		"Lag-compensated arrow hits moving mob under 180ms WAN + 6%% burst loss (hp=%.1f)" % [
			float(mover.health) if is_instance_valid(mover) else -1.0])
	if is_instance_valid(mover):
		mover.queue_free()
		world.guards.erase(mover)

	# --- Scenario 4: Full hit feedback, DamageNumbers, hitmarkers & defenses ---
	actor.teleport_to(stand, 0.0)
	var w_feet: Vector3 = world._grounded_post(stand + Vector3(-1.4, 0.0, -4.5))
	var b_feet: Vector3 = world._grounded_post(stand + Vector3(0.0, 0.0, -4.8))
	var c_feet: Vector3 = world._grounded_post(stand + Vector3(1.5, 0.0, -4.5))
	var watcher := _spawn_host_watcher("WanWatcher", w_feet, 100.0)
	var blood := _spawn_host_blood("WanBloodSpawn", b_feet, 40.0)
	var clone := _spawn_host_clone("WanClone", c_feet, 50.0)

	reports.erase("s4_armed")
	report.command.rpc_id(guest_peer, "s4_arm", {"stand": stand, "w": w_feet, "b": b_feet, "c": c_feet})
	var s4_armed := await _wait_until(func(): return reports.has("s4_armed"), 8.0)
	check(s4_armed, "Guest fielded Watcher, BloodSpawn, and RangerClone replicas for feedback check")
	if s4_armed:
		var slot := int(actor.slot)
		# 1. Normal hit on Watcher
		watcher.take_damage(18.0, slot, false)
		await create_timer(0.10).timeout
		# 2. Critical Headshot on Watcher (same-tick atomic receipt correlation)
		watcher.take_damage(26.0, slot, true)
		DamageNumbers.critical(watcher)
		await create_timer(0.10).timeout
		# 3. Elemental Fire DoT tick on Watcher
		watcher.set_meta(Elements.TICK_TINT, Elements.tint(Elements.FIRE))
		watcher.take_damage(3.4, slot, false)
		watcher.remove_meta(Elements.TICK_TINT)
		await create_timer(0.10).timeout
		# 4. Lethal kill on Watcher
		watcher.take_damage(120.0, slot, false)
		await create_timer(0.10).timeout
		# 5. Hit + kill on BloodSpawn (previously invisible on guests!)
		blood.take_damage(15.0, slot, false)
		await create_timer(0.08).timeout
		blood.take_damage(60.0, slot, false)
		await create_timer(0.10).timeout
		# 6. Hit + kill on RangerClone (previously invisible on guests!)
		clone.take_damage(19.0, slot, false)
		await create_timer(0.08).timeout
		clone.take_damage(60.0, slot, false)
		await create_timer(0.10).timeout
		# 7. TrainingDummy target ping (crosshair hitmarker without HP pool)
		CombatReceipts.record_target_ping(slot, stand + Vector3(0.0, 1.3, -4.0), false)
		await create_timer(0.08).timeout
		# 8. Defense + Guard-break receipts on guest's own body
		CombatReceipts.record_defense(actor.get_aim_position(), CombatReceipts.DefenseKind.PARRY, "parry", slot, -1)
		CombatReceipts.record_defense(actor.get_aim_position(), CombatReceipts.DefenseKind.GUARD_BROKEN, "guard_break", slot, -1)
		# Allow 180ms RTT + reliable retransmit margin for all receipts to arrive.
		await create_timer(0.85).timeout

		reports.erase("s4_report")
		report.command.rpc_id(guest_peer, "s4_collect", {})
		var s4_done := await _wait_until(func(): return reports.has("s4_report"), 8.0)
		check(s4_done, "Guest returned full hit-feedback & damage-number audit report")
		if s4_done:
			var r: Dictionary = reports["s4_report"]
			check(int(r.get("receipt_hits", 0)) >= 8,
				"Guest received all authoritative 60 Hz HIT receipts (%d >= 8)" % int(r.get("receipt_hits", 0)))
			check(int(r.get("receipt_defenses", 0)) >= 2,
				"Guest received parry + guard-break DEFENSE receipts (%d >= 2)" % int(r.get("receipt_defenses", 0)))
			check(int(r.get("damage_numbers", 0)) >= 8,
				"Guest spawned DamageNumbers for every hit across Watcher, BloodSpawn & Clone (%d >= 8)" % int(r.get("damage_numbers", 0)))
			check(bool(r.get("saw_headshot", false)),
				"Guest displayed HEADSHOT damage number receipt")
			check(bool(r.get("saw_crit", false)),
				"Guest displayed CRIT damage number receipt folded atomically with headshot")
			check(bool(r.get("saw_elem_dot", false)),
				"Guest displayed fractional colored elemental DoT tick number (%s)" % str(r.get("texts", [])))
			check(bool(r.get("saw_slain", false)),
				"Guest displayed SLAIN lethal finish receipt")
			check(bool(r.get("saw_blood_number", false)),
				"Guest displayed DamageNumbers on BloodSpawn (previously missing)")
			check(bool(r.get("saw_clone_number", false)),
				"Guest displayed DamageNumbers on RangerClone (previously missing)")
			check(int(r.get("hitmarkers", 0)) >= 8,
				"Guest crosshair hitmarker pulsed on every active hit + TrainingDummy ping (%d >= 8)" % int(r.get("hitmarkers", 0)))
			check(bool(r.get("watcher_hp_receipt", false)),
				"Guest MobHealthBars received immediate receipt HP tick without waiting for 15 Hz snapshot")

			# Verify WAN link genuinely ran with real delay, jitter & packet loss on BOTH peers.
			var host_link = flow.session._link
			check(host_link.mean_wait() >= 0.065 and host_link.mean_wait() <= 0.17,
				"Host WAN link enforced realistic internet one-way latency (mean=%.3fs)" % host_link.mean_wait())
			check(host_link.discarded > 0 and host_link.released > 40,
				"Host WAN link dropped unreliable packets (discarded=%d burst=%d retrans=%d released=%d)" % [
					host_link.discarded, host_link.burst_drops, host_link.reliable_retransmits, host_link.released])
			check(float(r.get("guest_wait", 0.0)) >= 0.065 and float(r.get("guest_wait", 0.0)) <= 0.17,
				"Guest WAN uplink enforced realistic internet latency (mean=%.3fs)" % float(r.get("guest_wait", 0.0)))
			check(int(r.get("guest_discarded", 0)) > 0 and int(r.get("guest_released", 0)) > 40,
				"Guest WAN uplink experienced real packet loss (discarded=%d burst=%d retrans=%d released=%d)" % [
					int(r.get("guest_discarded", 0)), int(r.get("guest_burst", 0)),
					int(r.get("guest_retrans", 0)), int(r.get("guest_released", 0))])
			check(int(r.get("client_failures", 1)) == 0,
				"All guest-side WAN parity assertions passed (failures=%d: %s)" % [
					int(r.get("client_failures", 1)), str(r.get("client_failed", []))])


func _step_moving_target() -> void:
	if not _moving_active or not is_instance_valid(_moving_target):
		return
	var dt := 1.0 / 60.0
	_moving_phase += dt
	# Smooth constant-velocity lateral stride at 2.4 m/s across the firing lane
	# (~0.55m displacement over 180ms RTT + interp delay, beyond capsule radius without lag comp).
	var x_off := fmod(_moving_phase * 2.4, 3.8)
	var next_pos: Vector3 = world._grounded_post(_moving_origin + Vector3(x_off, 0.0, 0.0))
	(_moving_target as CharacterBody3D).velocity = Vector3(2.4, 0.0, 0.0)
	_moving_target.global_position = next_pos


func _client_peer() -> int:
	if flow == null or flow.session == null:
		return 0
	for peer_id in flow.session.connected_peers():
		if int(peer_id) != 1:
			return int(peer_id)
	return 0


func _store_report(payload: Dictionary) -> void:
	var tag := str(payload.get("tag", "report"))
	reports[tag] = payload


func _on_host_timeout() -> void:
	if not host_closing:
		check(false, "WAN parity test exceeded %.0fs watchdog" % WATCHDOG_SECONDS)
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
	print("WARBAND_WAN_PARITY_COOP_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)


# --- guest (client) --------------------------------------------------------

func _client_run() -> void:
	deadline_ms = Time.get_ticks_msec() + int((WATCHDOG_SECONDS - 4.0) * 1000.0)
	var args := OS.get_cmdline_user_args()
	var index := args.find("--coop-wan-client")
	if index < 0 or args.size() < index + 3:
		quit(1)
		return
	var port := int(args[index + 1])
	client_save = args[index + 2]
	client_purse = client_save + ".purse"
	root.get_node("Roguelite").save_path = client_save + ".run"
	warband = root.get_node_or_null("Warband")
	state = root.get_node_or_null("PlayerState")
	flow = root.get_node_or_null("GameFlow")
	state.save_path = client_purse
	state.reset(false)
	warband.save_path = client_save
	warband.reset_state()

	flow.active = true
	flow.join_campaign("127.0.0.1", port, "WanGuest")

	report = Report.new()
	report.name = REPORT_NAME
	report.command_received.connect(_on_client_command)
	report.finish_requested.connect(_on_client_finish)
	root.add_child(report)

	var joined := await _wait_until(func():
		return current_scene != null and current_scene.get("controller") != null \
			and current_scene.controller.active_actor != null \
			and current_scene.controller.active_actor.predicting, 22.0)
	if not joined:
		quit(1)
		return
	world = current_scene
	world.child_entered_tree.connect(_on_guest_world_child)
	for guard in world.get("guards"):
		if is_instance_valid(guard):
			guard.set("replica", true)

	_submit({"tag": "ready"})
	while not guest_left and Time.get_ticks_msec() < deadline_ms:
		await create_timer(0.05).timeout
	if flow != null and flow.session != null:
		flow.leave_warband()
	_remove(client_save)
	_remove(client_purse)
	_remove(client_save + ".run")
	quit(0 if failures == 0 else 1)


func _on_guest_world_child(node: Node) -> void:
	if node is Label3D and node.get_script() == DamageNumbers:
		_guest_number_nodes.append(node)
		# Snapshot fields on the next frame so same-tick DamageNumbers.critical() has styled it.
		call_deferred("_snapshot_guest_number", node)


func _snapshot_guest_number(node: Node) -> void:
	if not is_instance_valid(node):
		return
	_guest_numbers.append({
		"text": str(node.get("text")),
		"head": bool(node.get("_head")),
		"critical": bool(node.get("_critical")),
		"finish": str(node.get("_finish")),
		"victim_id": int(node.get("_victim_id")),
		"modulate": node.get("modulate"),
	})


func _on_client_finish() -> void:
	guest_left = true


func _submit(payload: Dictionary) -> void:
	if not is_instance_valid(report) or not root.multiplayer.has_multiplayer_peer() \
			or not root.multiplayer.get_peers().has(1):
		return
	report.submit.rpc_id(1, payload)


func _push_mouse(button: MouseButton, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.position = root.get_visible_rect().get_center()
	ev.pressed = pressed
	root.push_input(ev, true)


func _push_key(keycode: Key, pressed: bool, shift := false) -> void:
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = pressed
	ev.shift_pressed = shift
	root.push_input(ev, true)


func _count_live_arrows() -> int:
	var count := 0
	for child in world.get_children():
		if child is ArrowScript and is_instance_valid(child) and child.flying:
			count += 1
	return count


func _count_live_throws() -> int:
	var count := 0
	for child in world.get_children():
		if child is ThrownScript and is_instance_valid(child) and child.flying:
			count += 1
	return count


func _on_client_command(cmd: String, data: Dictionary) -> void:
	match cmd:
		"s1_prediction":
			await _guest_s1_prediction(data)
		"s2_bow_aim":
			await _guest_s2_bow_aim(data)
		"s2_rejected":
			await _guest_rejected_shot()
		"s2_volley":
			await _guest_volley()
		"s2_xbow_aim":
			await _guest_s2_xbow_aim(data)
		"s2_skill_proc":
			await _guest_s2_skill_proc()
		"s3_moving_headshot":
			await _guest_s3_moving_headshot(data)
		"s4_arm":
			await _guest_s4_arm(data)
		"s4_collect":
			_guest_s4_collect()


func _guest_s1_prediction(data: Dictionary) -> void:
	var controller = flow.session.controller
	var actor = controller.active_actor
	var stand: Vector3 = data.stand
	await _wait_until(func():
		return is_instance_valid(actor) and actor.rig.weapon == "sword" \
			and actor.global_position.distance_to(stand) < 2.0, 5.0)
	var camera = controller.camera_rig
	camera.rotate_view(-camera.yaw, -camera.pitch)
	await physics_frame

	# 1. Locomotion under 180ms WAN + burst loss: predicted walk (proving real local footsteps)
	# plus dodge-steps verifying zero visible rubber-banding on the glided character & camera.
	var start_pos: Vector3 = actor.rig.global_position
	var prev_pos := start_pos
	var max_snap := 0.0
	var peak_moved := 0.0
	var foot_active := false
	var walk_down := InputEventKey.new()
	walk_down.keycode = KEY_W
	walk_down.physical_keycode = KEY_W
	walk_down.pressed = true
	Input.parse_input_event(walk_down)
	for i in 28:
		await physics_frame
		var cur: Vector3 = actor.rig.global_position
		if i > 1:
			max_snap = maxf(max_snap, prev_pos.distance_to(cur))
		peak_moved = maxf(peak_moved, start_pos.distance_to(cur))
		if actor.get("_footsteps") != null and (actor._footsteps._gap[0] > 0.0 or actor._footsteps._gap[1] > 0.0):
			foot_active = true
		prev_pos = cur
	var walk_up := InputEventKey.new()
	walk_up.keycode = KEY_W
	walk_up.physical_keycode = KEY_W
	walk_up.pressed = false
	Input.parse_input_event(walk_up)
	controller.act("step", Vector3.RIGHT)
	for i in 22:
		await physics_frame
		var cur: Vector3 = actor.rig.global_position
		if i > 1:
			max_snap = maxf(max_snap, prev_pos.distance_to(cur))
		peak_moved = maxf(peak_moved, start_pos.distance_to(cur))
		if actor.get("_footsteps") != null and (actor._footsteps._gap[0] > 0.0 or actor._footsteps._gap[1] > 0.0):
			foot_active = true
		prev_pos = cur
	controller.act("step", Vector3.LEFT)
	for i in 20:
		await physics_frame
		var cur: Vector3 = actor.rig.global_position
		max_snap = maxf(max_snap, prev_pos.distance_to(cur))
		if actor.get("_footsteps") != null and (actor._footsteps._gap[0] > 0.0 or actor._footsteps._gap[1] > 0.0):
			foot_active = true
		prev_pos = cur
	var moved_dist := peak_moved
	var footsteps_local: bool = foot_active

	# Wait for recovery before testing Frame-0 combat swings.
	await _wait_until(func():
		return actor.rig.can_begin_melee("right") and not actor.combat.blocking, 2.0)

	# 2. Frame-0 Melee swing 1 -> diagonal_right
	_push_mouse(MOUSE_BUTTON_LEFT, true)
	var melee_frame0 := bool(actor.rig.is_melee())
	var swing1_variant := str(actor.rig.melee_variant("right"))
	_push_mouse(MOUSE_BUTTON_LEFT, false)

	# Wait for recovery, then tap LMB again -> diagonal_left!
	await _wait_until(func(): return not actor.rig.is_melee() and actor.rig.can_begin_melee("right"), 2.0)
	_push_mouse(MOUSE_BUTTON_LEFT, true)
	var swing2_variant := str(actor.rig.melee_variant("right"))
	_push_mouse(MOUSE_BUTTON_LEFT, false)
	await _wait_until(func(): return not actor.rig.is_melee() and actor.rig.can_begin_melee("right"), 2.0)

	# 3. Frame-0 Guard engage & release
	_push_mouse(MOUSE_BUTTON_RIGHT, true)
	var guard_frame0 := bool(actor.combat.blocking) and bool(actor.rig.is_blocking())
	await physics_frame
	_push_mouse(MOUSE_BUTTON_RIGHT, false)
	var guard_released := not bool(actor.combat.blocking)

	# 4. Frame-0 Weapon Throw & duplicate-free reconciliation
	await _wait_until(func(): return actor.combat.can_throw(), 2.0)
	_push_key(KEY_T, true)
	var throw_predicted := false
	for child in world.get_children():
		if child is ThrownScript and bool(child.predicted_cosmetic) and int(child.shot_seq) > 0:
			throw_predicted = true
			break
	_push_key(KEY_T, false)
	# Watch across 1.5 RTT (~0.35s) for any duplicate live thrown blades.
	var max_live_throws := _count_live_throws()
	for _i in 22:
		await physics_frame
		max_live_throws = maxi(max_live_throws, _count_live_throws())

	_submit({
		"tag": "s1_prediction",
		"melee_frame0": melee_frame0,
		"swing1_variant": swing1_variant,
		"swing2_variant": swing2_variant,
		"guard_frame0": guard_frame0,
		"guard_released": guard_released,
		"throw_predicted": throw_predicted,
		"throw_dupes": max_live_throws,
		"max_snap": max_snap,
		"moved_dist": moved_dist,
		"footsteps_local": footsteps_local,
	})


func _guest_rejected_shot() -> void:
	var controller = flow.session.controller
	var actor = controller.active_actor
	await _wait_until(func(): return actor.combat.can_draw(), 2.0)
	# A locally valid draw which never reached the host. The release is a
	# valid verb, but the host has no draw from which to launch a projectile.
	var sample: Dictionary = controller.aim_sample()
	actor.predict_action("draw", sample.point, sample.origin)
	var seq: int = controller._next_shot_seq()
	controller._act("release", {"aim": sample.point, "shot_seq": seq}, sample.origin)
	var key := Vector2i(seq, 0)
	var pred: ArrowScript = flow.session._predicted_arrows.get(key)
	var spawned := is_instance_valid(pred) and pred.predicted_cosmetic
	var retired := await _wait_until(func(): return not flow.session._predicted_arrows.has(key), 1.5)
	_submit({"tag": "s2_rejected", "retired": spawned and retired and (not is_instance_valid(pred) or not pred.visible)})


func _guest_s2_bow_aim(_data: Dictionary) -> void:
	var controller = flow.session.controller
	var actor = controller.active_actor
	await _wait_until(func():
		return is_instance_valid(actor) and actor.rig.weapon == "bow" and not actor.rig.is_crossbow() \
			and actor.rig.hands_ready_for_action(), 5.0)
	var camera = controller.camera_rig
	# Start facing straight north (yaw = 0) for several frames so stale pre-turn aim fills the WAN queue.
	camera.rotate_view(-camera.yaw, -camera.pitch)
	for _i in 10:
		await physics_frame
	# Begin drawing while facing north -> verify Frame-0 draw prediction!
	_push_mouse(MOUSE_BUTTON_LEFT, true)
	var draw_frame0 := str(actor.rig.phase) == "DRAWING"
	# Draw to ~60% (before full-draw auto-release) so we test manual rapid turn-and-release!
	await _wait_until(func(): return str(actor.rig.phase) == "DRAWING" and float(actor.rig.draw_amount) >= 0.55, 1.5)
	# NOW rapidly whip camera by 65 degrees right immediately before releasing!
	camera.rotate_view(deg_to_rad(-65.0), deg_to_rad(-4.0))
	await physics_frame
	var release_sample: Dictionary = controller.aim_sample()
	var release_aim: Vector3 = release_sample["point"]
	_push_mouse(MOUSE_BUTTON_LEFT, false)
	var arrow_frame0 := false
	var shot_seq := 0
	for child in world.get_children():
		if child is ArrowScript and bool(child.predicted_cosmetic) and int(child.shot_seq) > 0:
			arrow_frame0 = true
			shot_seq = int(child.shot_seq)
			break
	# Observe across ~0.40s (>2 RTT) to prove authoritative adoption never creates a duplicate arrow.
	var max_live_arrows := _count_live_arrows()
	for _i in 24:
		await physics_frame
		max_live_arrows = maxi(max_live_arrows, _count_live_arrows())
	_submit({
		"tag": "s2_bow_aim",
		"draw_frame0": draw_frame0,
		"arrow_frame0": arrow_frame0,
		"shot_seq": shot_seq,
		"release_aim": release_aim,
		"arrow_dupes": max_live_arrows,
	})


func _guest_volley() -> void:
	var controls = world.controller
	var actor = controls.active_actor
	await _wait_until(func(): return actor.rig.hands_ready_for_action() and actor.stamina > 40.0, 3.0)
	var camera = controls.camera_rig
	camera.rotate_view(-camera.yaw, -camera.pitch - 0.02)
	await physics_frame
	var old := world.get_children()
	_push_mouse(MOUSE_BUTTON_RIGHT, true)
	await _wait_until(func(): return actor.rig.draw_amount >= 0.45, 1.5)
	_push_mouse(MOUSE_BUTTON_RIGHT, false)
	var predicted := 0
	var peak := 0
	for i in 32:
		var count := 0
		for child in world.get_children():
			if child is ArrowScript and not old.has(child) and child.flying:
				count += 1
				if i == 0 and child.predicted_cosmetic: predicted += 1
		peak = maxi(peak, count)
		await physics_frame
	_submit({"tag":"s2_volley", "predicted":predicted, "peak":peak})


func _guest_s2_xbow_aim(_data: Dictionary) -> void:
	var controller = flow.session.controller
	var actor = controller.active_actor
	await _wait_until(func():
		return is_instance_valid(actor) and actor.rig.weapon == "bow" and actor.rig.is_crossbow() \
			and actor.rig.hands_ready_for_action() and _count_live_arrows() == 0, 5.0)
	var camera = controller.camera_rig
	camera.rotate_view(-camera.yaw, -camera.pitch)
	for _i in 8:
		await physics_frame
	# Whip 55 degrees left immediately before firing crossbow!
	camera.rotate_view(deg_to_rad(55.0), deg_to_rad(-2.0))
	await physics_frame
	var release_aim: Vector3 = controller.aim_sample()["point"]
	var pre_phase := str(actor.rig.phase)
	var pre_ready := bool(actor.rig.hands_ready_for_action())
	var pre_stamina := float(actor.stamina)
	var pre_held := bool(controller._attack_held)
	_push_mouse(MOUSE_BUTTON_LEFT, true)
	var post_phase := str(actor.rig.phase)
	var bolt_frame0 := false
	for child in world.get_children():
		if child is ArrowScript and bool(child.predicted_cosmetic) and int(child.shot_seq) > 0:
			bolt_frame0 = true
			break
	_push_mouse(MOUSE_BUTTON_LEFT, false)
	var max_live_arrows := _count_live_arrows()
	var arrow_info: Array = []
	for _i in 24:
		await physics_frame
		var n := _count_live_arrows()
		if n > max_live_arrows:
			max_live_arrows = n
			arrow_info.clear()
			for child in world.get_children():
				if child is ArrowScript and is_instance_valid(child) and child.flying:
					arrow_info.append({"pred": child.predicted_cosmetic, "seq": child.shot_seq, "bolt": child.bolt, "age": snappedf(child.age, 0.01)})
	_submit({
		"tag": "s2_xbow_aim",
		"bolt_frame0": bolt_frame0,
		"bolt_dupes": max_live_arrows,
		"arrow_info": arrow_info,
		"release_aim": release_aim,
		"pre_phase": pre_phase,
		"post_phase": post_phase,
		"pre_ready": pre_ready,
		"pre_stamina": pre_stamina,
		"pre_held": pre_held,
		"live_now": _count_live_arrows(),
	})


func _guest_s2_skill_proc() -> void:
	var controller = flow.session.controller
	var actor = controller.active_actor
	await _wait_until(func():
		return is_instance_valid(actor) and actor.rig.weapon == "bow" and actor.rig.is_crossbow() \
			and actor.rig.hands_ready_for_action() and _count_live_arrows() == 0, 5.0)
	_push_mouse(MOUSE_BUTTON_LEFT, true)
	var seq: int = controller._shot_seq_counter
	var pred: ArrowScript = flow.session._predicted_arrows.get(Vector2i(seq, 0))
	var spawned := is_instance_valid(pred) and pred.predicted_cosmetic and pred.bolt and pred.flying
	_push_mouse(MOUSE_BUTTON_LEFT, false)
	# Verify this shot AND every earlier member of the volley. A stuck arrow
	# from a lost birth is still a prediction even after it stops flying.
	var retired := await _wait_until(func():
		return flow.session._predicted_arrows.is_empty() and (not is_instance_valid(pred) \
			or not pred.predicted_cosmetic or not pred.visible), 1.5)
	_submit({
		"tag": "s2_skill_proc", "seq": seq, "spawned_pred": spawned,
		"remaining": flow.session._predicted_arrows.keys(), "retired_cleanly": spawned and retired,
	})


func _aim_camera_at(target_point: Vector3) -> void:
	var controller = flow.session.controller
	var camera = controller.camera_rig
	if camera == null:
		return
	# Fixed-point iterate 4 times because shoulder-offset camera origin shifts as yaw rotates.
	for _step in 4:
		var ray: Dictionary = camera.aim_ray()
		var origin: Vector3 = ray.origin
		var delta := target_point - origin
		var horiz := Vector2(delta.x, delta.z).length()
		if horiz < 0.05:
			return
		var want_yaw := atan2(-delta.x, -delta.z)
		var want_pitch := atan2(-delta.y, horiz)
		camera.rotate_view(angle_difference(camera.yaw, want_yaw), want_pitch - camera.pitch)


func _guest_s3_moving_headshot(data: Dictionary) -> void:
	var controller = flow.session.controller
	var actor = controller.active_actor
	var first_tick := int(data.first_tick)
	var mover := Watcher.new()
	mover.name = "WanMovingWatcher"
	mover.mob_id = "hollow_warden"
	mover.replica = true
	world.add_child(mover)
	mover.global_position = data.base
	world.guards.append(mover)

	await _wait_until(func():
		return is_instance_valid(actor) and actor.rig.weapon == "bow" and not actor.rig.is_crossbow() \
			and actor.rig.hands_ready_for_action() and controller.view_tick() >= first_tick + 6 and mover.visible, 6.0)
	# Draw bow while tracking the MOVING replica's torso as drawn on our delayed timeline!
	_push_mouse(MOUSE_BUTTON_LEFT, true)
	for _i in 20:
		await physics_frame
		if is_instance_valid(mover):
			_aim_camera_at(mover.global_position.lerp(mover.get_aim_position(), 0.72))
		if str(actor.rig.phase) == "DRAWING" and float(actor.rig.draw_amount) >= 0.65:
			break
	if is_instance_valid(mover):
		_aim_camera_at(mover.global_position.lerp(mover.get_aim_position(), 0.72))
	await physics_frame
	if is_instance_valid(mover):
		_aim_camera_at(mover.global_position.lerp(mover.get_aim_position(), 0.72))
	_push_mouse(MOUSE_BUTTON_LEFT, false)
	await create_timer(0.55).timeout
	mover.queue_free()
	world.guards.erase(mover)
	_submit({"tag": "s3_moving_headshot", "done": true})


var _s4_watcher: Node3D
var _s4_blood: Node3D
var _s4_clone: Node3D
var _s4_hitmarkers_before := 0


func _guest_s4_arm(data: Dictionary) -> void:
	var controller = flow.session.controller
	var stand: Vector3 = data.stand
	await _wait_until(func():
		return is_instance_valid(controller.active_actor) \
			and controller.active_actor.global_position.distance_to(stand) < 2.0, 4.0)
	_s4_watcher = Watcher.new()
	_s4_watcher.name = "WanWatcher"
	_s4_watcher.mob_id = "hollow_warden"
	_s4_watcher.replica = true
	world.add_child(_s4_watcher)
	_s4_watcher.global_position = data.w
	_s4_watcher.max_health = 100.0
	_s4_watcher.health = 100.0
	world.guards.append(_s4_watcher)

	_s4_blood = BloodSpawn.new()
	_s4_blood.name = "WanBloodSpawn"
	_s4_blood.configure({"form": 1, "seed": 23}, 1.0, 1.0, 1.0)
	_s4_blood.replica = true
	world.add_child(_s4_blood)
	_s4_blood.global_position = data.b
	_s4_blood.max_health = 40.0
	_s4_blood.health = 40.0
	world.guards.append(_s4_blood)

	_s4_clone = RangerClone.new()
	_s4_clone.name = "WanClone"
	world.add_child(_s4_clone)
	_s4_clone.configure(7, 1, false, "scene")
	_s4_clone.spawn_at(data.c)
	_s4_clone.max_health = 50.0
	_s4_clone.health = 50.0
	world.guards.append(_s4_clone)

	# Aim directly at the center of the three targets so none are behind the camera.
	_aim_camera_at(data.b + Vector3(0.0, 1.0, 0.0))
	await physics_frame
	_guest_numbers.clear()
	_guest_number_nodes.clear()
	CombatReceipts.reset()
	_s4_hitmarkers_before = world.hud.hitmarker_count()
	_submit({"tag": "s4_armed"})


func _guest_s4_collect() -> void:
	var w_id := _s4_watcher.get_instance_id() if is_instance_valid(_s4_watcher) else -1
	var b_id := _s4_blood.get_instance_id() if is_instance_valid(_s4_blood) else -1
	var c_id := _s4_clone.get_instance_id() if is_instance_valid(_s4_clone) else -1
	var saw_head := false
	var saw_crit := false
	var saw_dot := false
	var saw_slain := false
	var saw_blood := false
	var saw_clone := false
	var texts: Array[String] = []
	for entry in _guest_numbers:
		var t := str(entry.text)
		texts.append(t)
		if bool(entry.head):
			saw_head = true
		if bool(entry.critical):
			saw_crit = true
		if t.contains("."):
			saw_dot = true
		if str(entry.finish) == "SLAIN":
			saw_slain = true
		if int(entry.victim_id) == b_id:
			saw_blood = true
		if int(entry.victim_id) == c_id:
			saw_clone = true
	var link = flow.session.controller.sync._link
	_submit({
		"tag": "s4_report",
		"receipt_hits": CombatReceipts.received_hits,
		"receipt_defenses": CombatReceipts.received_defenses,
		"receipt_fx": CombatReceipts.received_fx,
		"damage_numbers": _guest_numbers.size(),
		"saw_headshot": saw_head,
		"saw_crit": saw_crit,
		"saw_elem_dot": saw_dot,
		"saw_slain": saw_slain,
		"saw_blood_number": saw_blood,
		"saw_clone_number": saw_clone,
		"texts": texts,
		"hitmarkers": world.hud.hitmarker_count() - _s4_hitmarkers_before,
		"watcher_hp_receipt": is_instance_valid(_s4_watcher) and _s4_watcher.has_meta(&"receipt_hp_tick"),
		"guest_wait": link.mean_wait(),
		"guest_discarded": link.discarded,
		"guest_burst": link.burst_drops,
		"guest_retrans": link.reliable_retransmits,
		"guest_released": link.released,
		"client_failures": failures,
		"client_failed": failed_checks,
	})
