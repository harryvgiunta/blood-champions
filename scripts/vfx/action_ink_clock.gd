extends Node
## Only actions that actually have load, travel or recovery art allocate a
## conductor. It reads the existing motion clock; it never advances the actor.
const Frames = preload("res://scripts/vfx/action_socket.gd")
var id: String
var rig: Node3D
var stage: Node3D
var runner: Node
var heading: Vector3
var send: Callable
var load_pieces: Array[Node] = []
var motion_pieces: Array[Node] = []
var last_progress := 0.0
var previous := Vector3.ZERO
var travelled := 0.0
var step_distance := 0.0
var last_foot := ""
var descended := false
var earth_armed := false
var catch_ticks := 0
var serial := -1
var started := false
var wait_time := 0.0
var medicine_length := 0.0

func attach(parent: Node3D, wearer: Node3D, key: String, source: Node, dir: Vector3, callback: Callable) -> void:
	id = key
	rig = wearer
	stage = parent
	runner = source
	heading = dir
	send = callback
	previous = wearer.global_position
	if is_instance_valid(runner): serial = int(runner.get("activation_serial"))
	process_physics_priority = 95
	rig.add_child(self)

func release_load() -> void:
	for piece in load_pieces:
		if is_instance_valid(piece):
			(piece as Node3D).hide()
			piece.queue_free()
	load_pieces.clear()

func retire() -> void:
	release_load()
	for piece in motion_pieces:
		if is_instance_valid(piece): piece.queue_free()
	motion_pieces.clear()
	set_physics_process(false)
	if is_instance_valid(rig) and rig.has_meta(&"performance_clock") and rig.get_meta(&"performance_clock") == self:
		rig.remove_meta(&"performance_clock")
	queue_free()

func _exit_tree() -> void:
	release_load()
	for piece in motion_pieces:
		if is_instance_valid(piece): piece.queue_free()
	motion_pieces.clear()

func _physics_process(delta: float) -> void:
	if is_queued_for_deletion(): return
	if not is_instance_valid(rig) or not is_instance_valid(stage) or not rig.is_visible_in_tree():
		retire()
		return
	var p := 0.0
	var active := false
	if id == "greatsword_overhead":
		active = rig.has_method(&"is_heavy_overhead") and bool(rig.call(&"is_heavy_overhead"))
		if active: p = float(rig.call(&"melee_progress_for","right"))
	elif medicine_length > 0:
		active = rig.get("consumable_kind") == ("potion" if id == "healing_potion" else "bandage")
		if active: p = clampf(float(rig.get("_phase_time"))/medicine_length,0,1)
	elif is_instance_valid(runner):
		active = runner.get("active_id") == id and runner.get("active") and int(runner.get("activation_serial")) == serial
		if active: p = float(runner.get("elapsed"))/maxf(0.001,float(runner.get("duration")))
	else:
		active = rig.get("ability_id") == id and rig.get("phase") == "ABILITY"
		if active: p = float(rig.call(&"ability_progress"))
	if not active:
		# Reliable load can precede the guest's first active snapshot. Never
		# start another copy of the ability to make its optical clock tick.
		wait_time += delta
		if started or is_instance_valid(runner) or wait_time > 0.18: retire()
		return
	started = true
	if p < last_progress - 0.05:
		retire()
		return
	var delta_pos := rig.global_position - previous
	previous = rig.global_position
	if delta_pos.length_squared() > 4.0:
		release_load() # never connect a pair of world samples across a blink
	else:
		travelled += delta_pos.slide(Vector3.UP).length()
		step_distance += delta_pos.slide(Vector3.UP).length()
	var body := rig.get_parent() as CharacterBody3D
	if id == "greatsword_overhead" and body != null and not body.is_on_floor():
		var flight := bool(body.get("_strike_flight")) if &"_strike_flight" in body else false
		if &"air" in body: flight = bool(body.air.strike_flight)
		if &"replica" in body and body.get("replica"): flight = not bool(body.get("_net_grounded"))
		if flight and not descended and body.velocity.y < -0.25:
			descended = true
			release_load()
			_emit("descent")
	if earth_armed and body != null and body.is_on_floor():
		# Resolve the falling tip, not the end of the combat cone. Spend the
		# optical fracture once as the posed edge approaches its low catch.
		catch_ticks += 1
		var edge := Frames.weapon(rig,"right",heading)
		var point := edge.origin-edge.basis.z
		if point.y <= body.global_position.y + 0.23 or catch_ticks >= 5:
			earth_armed = false
			_emit("impact")
	if id in ["charge","dash"] and travelled > 0.40:
		if id == "charge" and step_distance > 0.9 and body != null and body.is_on_floor():
			var legs: Dictionary = rig.call(&"get_joint_positions")
			var foot := "left" if Vector3(legs.left_foot).y < Vector3(legs.right_foot).y else "right"
			if foot != last_foot:
				last_foot = foot
				step_distance = 0.0
				_emit("step",int(foot == "left"))
		if p >= 0.81 and last_progress < 0.81:
			if id == "dash": _emit("heel")
			else:
				_emit("brake",0)
				_emit("brake",1)
	if id == "silk_reprise" and p >= 0.80 and last_progress < 0.80: _emit("heel")
	if id == "shield_charge" and p >= 0.70 and last_progress < 0.70 and travelled > 0.20: _emit("brake")
	last_progress = p

func _emit(event: String, index := 0) -> void:
	send.call(stage,rig,id,event,index,heading)
