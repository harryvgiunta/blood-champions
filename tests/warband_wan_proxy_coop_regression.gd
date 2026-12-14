extends SceneTree
## Two real ENet processes communicating strictly through `tools/udp_impairment_proxy.py`
## (110 ms real RTT, +/-12 ms one-way jitter, 3% steady + Gilbert-Elliott burst packet
## loss, and 2% packet reordering on EVERY UDP datagram including ENet Ch 0..4).
##
## Proves end-to-end production WAN resilience:
## 1. Wrong room password is rejected with a clear reason over real impaired UDP.
## 2. Valid join transfers an oversized MTU-chunked campaign intact under loss/reorder.
## 3. Predicted walking + Ch 1 movement reaches host, ENet RTT telemetry reflects the
##    real link (>= 50 ms), and a Ch 3 reliable 3D World Ping spawns on the guest.
## 4. Host `kick_peer(peer_id, reason)` delivers the exact kick reason cleanly.
## 5. Locked room (`allow_joins = false`) rejects a subsequent join with a clear reason.
## 6. Proxy stats confirm real UDP datagrams were forwarded and dropped below ENet.

const REPORT_NAME := "WanProxyReport"
const ControllerScript = preload("res://scripts/warband/possession_controller.gd")
const SessionScript = preload("res://scripts/warband/warband_session.gd")
const CombatReceipts = preload("res://scripts/warband/combat_receipts.gd")
const NetLimits = preload("res://scripts/net_limits.gd")
const WorldPingScript = preload("res://scripts/warband/world_ping.gd")

const ROOM_PW := "ironwood99"
const KICK_MSG := "Kicked by WAN test"

var checks := 0
var failures := 0
var warband
var battlefield: PingBattlefield
var controller: ControllerScript
var session: SessionScript
var reports: Dictionary = {}
var child_pid := -1
var proxy_pid := -1


class PingBattlefield:
	extends Node3D
	var guards: Array = []
	var bodies: Array = []
	var pickups: Array = []
	var projectiles: Array = []
	var corpses: Array = []
	var roguelite = null
	var hud = null
	var received_pings: Array[Dictionary] = []

	func show_world_ping(at: Vector3, slot: int, label: String, local: bool = false) -> void:
		received_pings.append({"at": at, "slot": slot, "label": label, "local": local})
		WorldPingScript.spawn(self, at, slot, label)


class Report:
	extends Node
	signal submitted(payload: Dictionary)

	@rpc("any_peer", "call_remote", "reliable", 0)
	func submit(payload: Dictionary) -> void:
		submitted.emit(payload)


func _initialize() -> void:
	call_deferred("run")


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("WAN_PROXY_FAIL  ", message)


func _wait_until(predicate: Callable, timeout: float = 15.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if bool(predicate.call()):
			return true
		await process_frame
	return bool(predicate.call())


func _free_udp_port() -> int:
	var probe := PacketPeerUDP.new()
	if probe.bind(0) != OK:
		return 0
	var p := probe.get_local_port()
	probe.close()
	return p


func _remove_file(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func _read_kv_file(path: String) -> Dictionary:
	var out: Dictionary = {}
	if not FileAccess.file_exists(path):
		return out
	var fh := FileAccess.open(path, FileAccess.READ)
	if fh == null:
		return out
	for line in fh.get_as_text().split("\n"):
		var eq: int = line.find("=")
		if eq > 0:
			out[line.substr(0, eq).strip_edges()] = line.substr(eq + 1).strip_edges()
	return out


func _build_field(authoritative: bool) -> bool:
	warband = root.get_node_or_null("Warband")
	if warband == null:
		check(false, "The Warband autoload exists")
		return false
	warband.reset_state()
	if authoritative:
		var host_id: int = warband.ensure_host_player()
		# Oversized roster so campaign transfer requires MTU-safe chunking across impaired UDP.
		for idx in 6:
			var saved_id: int = warband.enlist_player("ProxyVet_%d" % idx)
			warband.grant_gear(saved_id, "iron_sword", 4)
		warband.grant_gear(host_id, "iron_sword", 1)
	battlefield = PingBattlefield.new()
	battlefield.name = "Battlefield"
	root.add_child(battlefield)
	var ground := StaticBody3D.new()
	ground.name = "Ground"
	ground.collision_layer = 1
	ground.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80.0, 0.6, 80.0)
	shape.shape = box
	shape.position.y = -0.3
	ground.add_child(shape)
	battlefield.add_child(ground)
	var camera := Camera3D.new()
	camera.name = "FieldCamera"
	camera.current = true
	camera.position = Vector3(0.0, 12.0, 26.0)
	battlefield.add_child(camera)
	camera.look_at(Vector3(0.0, 1.0, 0.0))
	controller = ControllerScript.new()
	controller.name = "Soul"
	battlefield.add_child(controller)
	controller.setup(warband, camera, battlefield)
	if authoritative:
		controller.spawn_player(1, warband.ensure_host_player(), Vector3(-4.0, 0.0, 0.0), true)
	session = SessionScript.new()
	session.name = "WarbandSession"
	battlefield.add_child(session)
	session.shared_warband = true
	session.setup(controller, warband)
	session.world = battlefield
	return true


func _client_peer() -> int:
	for peer_id in session.connected_peers():
		if peer_id != 1:
			return peer_id
	return 0


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--wan-proxy-client"):
		await _client_run()
	else:
		await _host_run()


func _host_run() -> void:
	var host_port := _free_udp_port()
	var proxy_port := _free_udp_port()
	check(host_port > 0 and proxy_port > 0 and host_port != proxy_port,
		"Allocated distinct UDP ports for host (%d) and WAN proxy (%d)" % [host_port, proxy_port])
	if not _build_field(true):
		await _print_and_quit("", "", "")
		return
	var report := Report.new()
	report.name = REPORT_NAME
	report.submitted.connect(func(p: Dictionary) -> void:
		var k := str(p.get("kind", ""))
		if not k.is_empty():
			reports[k] = p)
	root.add_child(report)

	var user_dir := OS.get_user_data_dir()
	var ready_file := user_dir.path_join("wan_proxy_ready.txt")
	var stats_file := user_dir.path_join("wan_proxy_stats.txt")
	var result_file := user_dir.path_join("wan_proxy_client_result.json")
	_remove_file(ready_file)
	_remove_file(stats_file)
	_remove_file(result_file)

	check(session.host(host_port, "Host", ROOM_PW), "Host opens password-protected session")
	var payload := session.campaign_payload()
	check(not NetLimits.fits([payload]),
		"Host campaign payload exceeds one NetLimits datagram (%d bytes) so real-UDP chunking runs"
			% NetLimits.message_size([payload]))

	var python_exe := OS.get_environment("IRONWOOD_PYTHON")
	if python_exe.is_empty():
		python_exe = "python"
	var proxy_script := ProjectSettings.globalize_path("res://tools/udp_impairment_proxy.py")
	var proxy_args := PackedStringArray([
		proxy_script,
		"--listen-host", "127.0.0.1",
		"--listen-port", str(proxy_port),
		"--target-host", "127.0.0.1",
		"--target-port", str(host_port),
		"--latency-ms", "55",
		"--jitter-ms", "12",
		"--loss-pct", "3",
		"--burst-enter-pct", "2",
		"--burst-exit-pct", "45",
		"--reorder-pct", "2",
		"--seed", "2026",
		"--duration", "40",
		"--ready-file", ready_file,
		"--stats-file", stats_file,
	])
	proxy_pid = OS.create_process(python_exe, proxy_args)
	check(proxy_pid > 0, "Real UDP WAN impairment proxy launched")
	var proxy_ready := await _wait_until(func(): return FileAccess.file_exists(ready_file), 6.0)
	check(proxy_ready, "UDP WAN impairment proxy bound port %d" % proxy_port)
	if not proxy_ready:
		await _print_and_quit(ready_file, stats_file, result_file)
		return

	var child_args := PackedStringArray([
		"--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", get_script().resource_path, "--",
		"--wan-proxy-client", str(proxy_port), result_file,
	])
	child_pid = OS.create_process(OS.get_executable_path(), child_args)
	check(child_pid > 0, "Guest process launched targeting UDP proxy port %d" % proxy_port)

	# Wait for Phase 2 guest to clear wrong-password test, join with ROOM_PW, and seat.
	var seated := await _wait_until(func():
		var peer := _client_peer()
		return peer > 1 and controller.body_for_peer(peer) != null, 18.0)
	check(seated, "Guest survived impaired UDP handshake + chunked campaign and seated on host")
	if seated:
		var client_peer := _client_peer()
		var guest_body = controller.body_for_peer(client_peer)
		var start_pos: Vector3 = guest_body.global_position
		# Emit a Ch 3 reliable 3D World Ping across the impaired UDP link.
		CombatReceipts.record_fx("world_ping", Vector3(5.0, 1.0, -3.0), [0, 1, "Host"])

		# Wait for guest Phase 2 report (movement + world_ping receipt).
		var got_phase2 := await _wait_until(func(): return reports.has("phase2"), 14.0)
		check(got_phase2, "Guest completed Phase 2 movement and ping over real impaired UDP")
		var moved_on_host: bool = is_instance_valid(guest_body) and guest_body.global_position.distance_to(start_pos) > 0.35
		check(moved_on_host,
			"Host simulated guest movement across real impaired UDP (moved=%.2fm)"
				% (guest_body.global_position.distance_to(start_pos) if is_instance_valid(guest_body) else 0.0))

		var stats: Dictionary = session.link_stats(client_peer)
		var rtt_ms := float(stats.get("rtt_ms", 0.0))
		check(rtt_ms >= 50.0,
			"ENet link telemetry measured genuine proxy WAN RTT (rtt=%.1fms)" % rtt_ms)
		check(not bool(stats.get("stalled", true)),
			"Active WAN session link is healthy and not stalled")

		if got_phase2:
			var p2: Dictionary = reports["phase2"]
			check(int(p2.get("roster_count", 0)) >= 8,
				"Guest received full chunked warband roster over impaired UDP (%d)" % int(p2.get("roster_count", 0)))
			check(bool(p2.get("ping_received", false)),
				"Guest received reliable 3D world_ping beacon over impaired UDP (%s)" % str(p2.get("ping", {})))
			check(not bool(p2.get("guest_stalled", true)),
				"Guest heartbeat monitor stayed healthy over impaired UDP")

		# Phase 2 -> 3: Lock room immediately and kick guest with explicit reason.
		session.allow_joins = false
		check(session.kick_peer(client_peer, KICK_MSG), "Host initiated kick_peer cleanly")
		var kicked_out := await _wait_until(func(): return not session.connected_peers().has(client_peer), 8.0)
		check(kicked_out, "Host disconnected kicked guest cleanly")

	# Wait for client to finish Phase 3 (locked-room rejection) and write result_file.
	var got_results := await _wait_until(func(): return FileAccess.file_exists(result_file), 16.0)
	check(got_results, "Guest completed all 3 auth/WAN phases and wrote final report")
	if got_results:
		var raw := FileAccess.get_file_as_string(result_file)
		var parsed: Variant = JSON.parse_string(raw)
		check(parsed is Dictionary, "Guest final result JSON parsed cleanly")
		if parsed is Dictionary:
			var res: Dictionary = parsed
			var pw_reason := str(res.get("wrong_pw_reason", ""))
			var kick_reason := str(res.get("kick_reason", ""))
			var lock_reason := str(res.get("locked_reason", ""))
			check(pw_reason.to_lower().contains("password"),
				"Phase 1 wrong password returned explicit reason ('%s')" % pw_reason)
			check(kick_reason == KICK_MSG,
				"Phase 2 host kick delivered exact reason ('%s')" % kick_reason)
			check(lock_reason.to_lower().contains("solo") or lock_reason.to_lower().contains("closed"),
				"Phase 3 locked room returned explicit reason ('%s')" % lock_reason)
			check(int(res.get("failures", 1)) == 0,
				"All client-side WAN proxy assertions passed (failures=%d)" % int(res.get("failures", 1)))

	# Wait briefly so proxy flushes latest stats, then verify real UDP packet flow & loss.
	await create_timer(0.3).timeout
	var pstats := _read_kv_file(stats_file)
	var c2s_sent := int(pstats.get("c2s_sent", "0"))
	var s2c_sent := int(pstats.get("s2c_sent", "0"))
	var total_drops := int(pstats.get("c2s_drop", "0")) + int(pstats.get("s2c_drop", "0"))
	check(c2s_sent >= 30 and s2c_sent >= 30,
		"UDP impairment proxy forwarded bidirectional ENet traffic (c2s=%d s2c=%d)" % [c2s_sent, s2c_sent])
	check(total_drops > 0,
		"UDP impairment proxy dropped genuine UDP datagrams below ENet (drops=%d)" % total_drops)

	await _print_and_quit(ready_file, stats_file, result_file)


func _print_and_quit(ready_file: String, stats_file: String, result_file: String) -> void:
	if child_pid > 0 and OS.is_process_running(child_pid):
		OS.kill(child_pid)
	if proxy_pid > 0 and OS.is_process_running(proxy_pid):
		OS.kill(proxy_pid)
	if session != null:
		session.leave()
	if battlefield != null:
		battlefield.queue_free()
	await process_frame
	if not ready_file.is_empty():
		_remove_file(ready_file)
	if not stats_file.is_empty():
		_remove_file(stats_file)
	if not result_file.is_empty():
		_remove_file(result_file)
	print("WARBAND_WAN_PROXY_COOP_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _client_run() -> void:
	var args := OS.get_cmdline_user_args()
	var idx := args.find("--wan-proxy-client")
	var proxy_port := int(args[idx + 1])
	var result_file := str(args[idx + 2])
	if not _build_field(false):
		quit(1)
		return
	var report := Report.new()
	report.name = REPORT_NAME
	root.add_child(report)

	var state := {"campaign": {}, "ended": false, "end_reason": ""}
	session.campaign_received.connect(func(p: Dictionary) -> void:
		state["campaign"] = p)
	session.session_ended.connect(func(reason: String) -> void:
		state["ended"] = true
		state["end_reason"] = reason)

	# --- Phase 1: Wrong room password ---
	state["ended"] = false
	state["end_reason"] = ""
	session.world = battlefield
	check(session.join("127.0.0.1", proxy_port, "ProxyGuest", "wrongpass"), "Phase 1 join starts")
	var rejected_pw := await _wait_until(func(): return bool(state["ended"]), 12.0)
	var wrong_pw_reason := str(state["end_reason"])
	check(rejected_pw and wrong_pw_reason.to_lower().contains("password"),
		"Phase 1 client received wrong-password rejection ('%s')" % wrong_pw_reason)
	await create_timer(0.15).timeout

	# --- Phase 2: Valid join + chunked campaign + walking + world_ping + host kick ---
	state["campaign"] = {}
	state["ended"] = false
	state["end_reason"] = ""
	session.world = battlefield
	check(session.join("127.0.0.1", proxy_port, "ProxyGuest", ROOM_PW), "Phase 2 valid join starts")
	var got_camp := await _wait_until(
		func(): return not (state["campaign"] as Dictionary).is_empty() or bool(state["ended"]), 12.0)
	var kick_reason := ""
	if got_camp and not bool(state["ended"]):
		var payload: Dictionary = state["campaign"]
		var parsed: Variant = JSON.parse_string(str(payload.get("warband", "")))
		check(parsed is Dictionary, "Phase 2 chunked campaign parsed cleanly")
		if parsed is Dictionary:
			warband.lend(parsed, int(payload.get("gold", 0)))
			session.report_fielded()
			var seated := await _wait_until(func(): return controller.active_actor != null, 10.0)
			check(seated, "Phase 2 guest seated with active_actor")
			if seated:
				var walk_down := InputEventKey.new()
				walk_down.keycode = KEY_W
				walk_down.physical_keycode = KEY_W
				walk_down.pressed = true
				Input.parse_input_event(walk_down)
				for _i in 45:
					await physics_frame
				var walk_up := InputEventKey.new()
				walk_up.keycode = KEY_W
				walk_up.physical_keycode = KEY_W
				walk_up.pressed = false
				Input.parse_input_event(walk_up)

				var got_ping := await _wait_until(func(): return not battlefield.received_pings.is_empty(), 6.0)
				var first_ping: Dictionary = battlefield.received_pings[0] if not battlefield.received_pings.is_empty() else {}
				var ping_ok := got_ping and str(first_ping.get("label", "")) == "Host" \
					and Vector3(first_ping.get("at", Vector3.ZERO)).distance_to(Vector3(5.0, 1.0, -3.0)) < 0.1
				if root.multiplayer.has_multiplayer_peer() and root.multiplayer.get_peers().has(1):
					report.submit.rpc_id(1, {
						"kind": "phase2",
						"roster_count": warband.roster.count(),
						"ping_received": ping_ok,
						"ping": first_ping,
						"guest_stalled": session.link_stalled(),
					})
				var got_kick := await _wait_until(func(): return bool(state["ended"]), 8.0)
				kick_reason = str(state["end_reason"])
				check(got_kick and kick_reason == KICK_MSG,
					"Phase 2 client received exact host kick reason ('%s')" % kick_reason)

	await create_timer(0.25).timeout

	# --- Phase 3: Locked room rejection ---
	state["ended"] = false
	state["end_reason"] = ""
	session.world = battlefield
	check(session.join("127.0.0.1", proxy_port, "ProxyGuest", ROOM_PW), "Phase 3 locked join starts")
	var rejected_lock := await _wait_until(func(): return bool(state["ended"]), 12.0)
	var locked_reason := str(state["end_reason"])
	check(rejected_lock and (locked_reason.to_lower().contains("solo") or locked_reason.to_lower().contains("closed")),
		"Phase 3 client received locked-room rejection ('%s')" % locked_reason)

	var out := {
		"wrong_pw_reason": wrong_pw_reason,
		"kick_reason": kick_reason,
		"locked_reason": locked_reason,
		"failures": failures,
	}
	var fh := FileAccess.open(result_file, FileAccess.WRITE)
	if fh != null:
		fh.store_string(JSON.stringify(out))
		fh.close()
	session.leave()
	battlefield.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)
