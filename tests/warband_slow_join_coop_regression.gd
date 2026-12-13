extends SceneTree
## Two real ENet processes verifying that a slow-loading guest joining a large
## campaign is neither dropped during synchronous world construction nor stuck
## in spectator mode and kicked out.
##
## Specifically exercises both fixes:
## 1. Oversized `campaign_payload` / `receive_warband` transfers travel via
##    MTU-safe `receive_chunk` frames (< `NetLimits.MTU`).
## 2. Raised ENet peer timeouts survive a 7-second client main-thread stall
##    between `receive_campaign` and `report_fielded()` (well past ENet's
##    default 5 s `ENET_PEER_TIMEOUT_MINIMUM`).

const REPORT_NAME := "SlowJoinReport"
const ControllerScript = preload("res://scripts/warband/possession_controller.gd")
const SessionScript = preload("res://scripts/warband/warband_session.gd")
const NetLimits = preload("res://scripts/net_limits.gd")

const STALL_MS := 7000

var checks := 0
var failures := 0
var warband
var battlefield: Node3D
var controller: ControllerScript
var session: SessionScript
var reports: Dictionary = {}
var child_pid := -1
var leave_requested := false


func _initialize() -> void:
	call_deferred("run")


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("SLOW_JOIN_FAIL  ", message)


func _wait_until(predicate: Callable, timeout: float = 15.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if bool(predicate.call()):
			return true
		await process_frame
	return bool(predicate.call())


class Report:
	extends Node
	signal submitted(payload: Dictionary)
	signal leave_requested()

	@rpc("any_peer", "call_remote", "reliable")
	func submit(payload: Dictionary) -> void:
		submitted.emit(payload)

	@rpc("authority", "call_remote", "reliable")
	func leave() -> void:
		leave_requested.emit()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--slow-join-client"):
		await _client_run()
	else:
		await _host_run()


func _build_field(authoritative: bool) -> bool:
	warband = root.get_node_or_null("Warband")
	if warband == null:
		check(false, "The Warband autoload exists")
		return false
	warband.reset_state()
	if authoritative:
		var host_id: int = warband.ensure_host_player()
		# Populate enough saved characters and gear so both `campaign_payload`
		# and `receive_warband` exceed `NetLimits.PAYLOAD` and use chunking.
		for idx in 6:
			var saved_id: int = warband.enlist_player("Veteran_%d" % idx)
			warband.grant_gear(saved_id, "iron_sword", 4)
		warband.grant_gear(host_id, "iron_sword", 1)
	battlefield = Node3D.new()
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
		controller.spawn_player(1, warband.ensure_host_player(), Vector3(-4, 0, 0), true)
	session = SessionScript.new()
	session.name = "WarbandSession"
	battlefield.add_child(session)
	session.shared_warband = true
	session.setup(controller, warband)
	return true


func _client_peer() -> int:
	for peer_id in session.connected_peers():
		if peer_id != 1:
			return peer_id
	return 0


func _host_run() -> void:
	var probe := PacketPeerUDP.new()
	check(probe.bind(0) == OK, "The fixture gets an available UDP port")
	var port := probe.get_local_port()
	probe.close()
	if not _build_field(true):
		await _print_and_quit()
		return
	var report := Report.new()
	report.name = REPORT_NAME
	report.submitted.connect(_store_report)
	root.add_child(report)
	check(session.host(port, "Host"), "Host opens session")
	var payload := session.campaign_payload()
	check(not NetLimits.fits([payload]),
		"Host campaign payload exceeds one NetLimits datagram (%d bytes) so chunking is exercised"
			% NetLimits.message_size([payload]))

	var dropped_early := {"flag": false}
	session.peer_left.connect(func(_id: int) -> void:
		if not reports.has("steady"):
			dropped_early["flag"] = true)

	var child_args := PackedStringArray(["--headless", "--path",
		ProjectSettings.globalize_path("res://"), "--script", get_script().resource_path, "--",
		"--slow-join-client", str(port)])
	child_pid = OS.create_process(OS.get_executable_path(), child_args)
	check(child_pid > 0, "Slow client process starts")

	var joined := await _wait_until(func(): return session.peer_count() == 2, 15.0)
	check(joined, "Slow client connects to host")
	if not joined:
		await _print_and_quit()
		return
	var client_peer := _client_peer()

	# Wait through the client's 7-second main-thread stall + seating + 3-second steady check.
	var finished := await _wait_until(
		func(): return reports.has("steady") or reports.has("error"), 25.0)
	check(finished, "Slow client completes stall, seating, and steady-state check")
	if reports.has("error"):
		check(false, "Client reported error: %s" % str(reports["error"]))
	check(not bool(dropped_early["flag"]), "Host never drops the slow client during its 7 s world-build stall")
	check(session.peer_count() == 2, "Client remains connected after seating")

	if reports.has("steady"):
		var data: Dictionary = reports["steady"]
		var host_guest_id := controller.player_for_peer(client_peer)
		check(host_guest_id > 0 and controller.body_for_peer(client_peer) != null,
			"Host spawned the slow guest's character after the 7 s stall")
		check(int(data.get("own_player", -1)) == host_guest_id,
			"Guest owns the same character id as the host")
		check(bool(data.get("has_active", false)),
			"Guest controls its own active_actor")
		check(not bool(data.get("spectating", true)),
			"Guest is NOT stuck in spectator mode")
		check(str(data.get("role", "")) == "client" and int(data.get("peers", 0)) == 2,
			"Guest stays connected and is not kicked back to title")
		check(not bool(data.get("ended", true)),
			"session_ended never fired on the guest")
		check(int(data.get("roster_count", 0)) >= 8,
			"Guest received the full chunked warband roster (%s)" % str(data.get("roster_count")))
		check(int(data.get("failures", 1)) == 0, "Client-side checks all passed")

	if session.peer_count() == 2:
		report.leave.rpc_id(client_peer)
		await _wait_until(func(): return session.peer_count() == 1, 10.0)
	if child_pid > 0:
		await _wait_until(func(): return not OS.is_process_running(child_pid), 3.0)
	await _print_and_quit()


func _store_report(payload: Dictionary) -> void:
	var kind := str(payload.get("kind", ""))
	if not kind.is_empty():
		reports[kind] = payload


func _print_and_quit() -> void:
	if child_pid > 0 and OS.is_process_running(child_pid):
		OS.kill(child_pid)
	if session != null:
		session.leave()
	if battlefield != null:
		battlefield.queue_free()
	await process_frame
	print("WARBAND_SLOW_JOIN_COOP_REGRESSION checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _client_run() -> void:
	var args := OS.get_cmdline_user_args()
	var index := args.find("--slow-join-client")
	var server_port := int(args[index + 1])
	if not _build_field(false):
		quit(1)
		return
	var report := Report.new()
	report.name = REPORT_NAME
	root.add_child(report)
	report.leave_requested.connect(func(): leave_requested = true)

	var state := {"campaign": {}, "ended": false, "end_reason": ""}
	session.campaign_received.connect(func(payload: Dictionary) -> void:
		state["campaign"] = payload)
	session.session_ended.connect(func(reason: String) -> void:
		state["ended"] = true
		state["end_reason"] = reason)

	check(session.join("127.0.0.1", server_port, "SlowBuddy"), "Client starts join")
	var got_campaign := await _wait_until(
		func(): return not (state["campaign"] as Dictionary).is_empty() or bool(state["ended"]), 12.0)
	if not got_campaign or bool(state["ended"]):
		_submit({"kind": "error", "detail": "no campaign (%s)" % str(state["end_reason"])})
		await _finish_client(1)
		return

	var payload: Dictionary = state["campaign"]
	var parsed: Variant = JSON.parse_string(str(payload.get("warband", "")))
	check(parsed is Dictionary, "Chunked campaign JSON parsed cleanly")
	if not parsed is Dictionary:
		_submit({"kind": "error", "detail": "invalid warband json"})
		await _finish_client(1)
		return
	warband.lend(parsed, int(payload.get("gold", 0)))
	# Mirror WarbandWorld._seat_warband(): host exists first, guest is spectating
	# until `field_ready()` completes.
	controller.local_peer_id = root.multiplayer.get_unique_id()
	var initial_players: Dictionary = payload.get("players", {})
	var initial_positions: Dictionary = payload.get("positions", {})
	for peer_id: int in initial_players:
		controller.spawn_player(peer_id, int(initial_players[peer_id]),
			initial_positions.get(peer_id, Vector3.ZERO), false)

	# Simulate a 7-second synchronous main-thread stall during world load / shader compile.
	# Under ENet's default 5 s peer timeout, the host drops this peer during this stall.
	OS.delay_msec(STALL_MS)

	# Now call report_fielded(), just as WarbandWorld._ready() -> flow.bind() does.
	session.report_fielded()

	var seated := await _wait_until(
		func(): return controller.body_for_peer(controller.local_peer_id) != null or bool(state["ended"]), 10.0)
	if not seated or bool(state["ended"]):
		_submit({"kind": "error", "detail": "stayed spectator or disconnected (%s)" % str(state["end_reason"])})
		await _finish_client(1)
		return

	# Stay connected for 3 full seconds past seating to prove no delayed kick occurs.
	var hold_until := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < hold_until and not bool(state["ended"]):
		await physics_frame

	_submit({
		"kind": "steady",
		"own_player": controller.player_for_peer(controller.local_peer_id),
		"has_active": controller.active_actor != null and controller.active_actor == controller.body_for_peer(controller.local_peer_id),
		"spectating": controller.watching() != null,
		"role": session.role(),
		"peers": session.peer_count(),
		"ended": bool(state["ended"]),
		"roster_count": warband.roster.count(),
	})
	await _wait_until(func(): return leave_requested or bool(state["ended"]), 10.0)
	await _finish_client(0 if failures == 0 and not bool(state["ended"]) else 1)


func _submit(payload: Dictionary) -> void:
	var report := root.get_node_or_null(REPORT_NAME)
	if report == null:
		return
	payload["checks"] = checks
	payload["failures"] = failures
	report.submit.rpc_id(1, payload)


func _finish_client(code: int) -> void:
	if session != null:
		session.leave()
	if battlefield != null:
		battlefield.queue_free()
	await process_frame
	quit(code)
