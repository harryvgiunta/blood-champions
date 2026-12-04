extends Node3D
## Isolated, physics-backed town field. Keep the real scene's damage, ability,
## projectile and possession handlers; omit unrelated encounters, UI and saves.
const Director = preload("res://scripts/roguelite/run_director.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
const Session = preload("res://scripts/warband/warband_session.gd")
const Possession = preload("res://scripts/warband/possession_controller.gd")
const Abilities = preload("res://scripts/warband/warband_abilities.gd")

class FieldDirector extends Director:
	signal sent(packet: Dictionary)
	func _broadcast(event: Dictionary) -> void:
		super(event)
		if not _client: sent.emit(bytes_to_var(var_to_bytes(event)))

# Replace the ENet transport only. Launch observation, guest effect-root
# resolution and terminal playout still belong to the actual session.
class FieldStream extends Session:
	signal delivered(packet: Dictionary)
	func _has_peers() -> bool: return delivered.has_connections()
	func send_roguelite_event(event: Dictionary) -> void:
		delivered.emit(bytes_to_var(var_to_bytes(event)))

var warband
var controller: Possession
var abilities: Abilities
var roguelite: FieldDirector
var bodies: Array = []
var guards: Array = []
var projectiles: Array = []
var _client := false
var flow
var town
var combat_scene
var eye := Camera3D.new()
var quarry: Body
var stream: FieldStream
var other
var merc := 0
var fixed_tick := 0
var framing := Vector3.ZERO
var camera_offset := Vector3(2.6, 1.6, 3.2)
var ledger: Array[Dictionary] = []

func _ready() -> void:
	warband = get_node("/root/Warband")
	# This script is also preloaded by SceneTree CLI tests, before autoload
	# identifiers exist. Resolve the real world's stateless combat receivers
	# only after startup; do not start a second campaign or model its damage.
	combat_scene = load("res://scripts/warband/world_scene.gd").new()
	combat_scene.projectiles = projectiles
	var floor_body := StaticBody3D.new()
	floor_body.name = "TerrainBody"
	var slab := BoxShape3D.new(); slab.size = Vector3(92, 1, 92)
	var collider := CollisionShape3D.new(); collider.shape = slab
	floor_body.add_child(collider)
	var plate := MeshInstance3D.new(); var block := BoxMesh.new(); block.size = slab.size
	var paint := StandardMaterial3D.new(); paint.albedo_color = Color(0.24, 0.27, 0.26)
	block.material = paint; plate.mesh = block; floor_body.add_child(plate)
	floor_body.position.y = -0.5; add_child(floor_body)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-52, -28, 0)
	sun.shadow_enabled = true; add_child(sun)
	var sky := WorldEnvironment.new(); sky.environment = Environment.new()
	sky.environment.background_mode = Environment.BG_COLOR
	sky.environment.background_color = Color(0.22, 0.28, 0.34)
	sky.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	sky.environment.ambient_light_color = Color(0.8, 0.80, 0.78); add_child(sky)
	controller = Possession.new(); controller.auto_simulate = false
	controller.input_enabled = false
	add_child(controller); controller.setup(warband, null, self)
	var starts: Array[Vector3] = [Vector3(0, 0.06, 0)]
	bodies = controller.spawn_mercenaries(starts, not _client, [merc])
	if not _client:
		controller.activate(1, merc)
		quarry = controller.active_body(1)
		# No external input queue: rehearsal drives update_input before body.step.
		if is_instance_valid(quarry): quarry.frame_driven = false
	else:
		# A retained arrow names its victim by roster ID on both peers.
		quarry = controller.body_of(merc)
	abilities = Abilities.new(); add_child(abilities); abilities.setup(self, controller)
	roguelite = FieldDirector.new(); add_child(roguelite); roguelite.setup(self)
	combat_scene.roguelite = roguelite
	stream = FieldStream.new(); stream.world = self; stream.controller = controller
	stream._role = "client" if _client else "host"
	add_child(eye); eye.fov = 48; eye.current = true

func _exit_tree() -> void:
	if is_instance_valid(stream): stream.free()
	if is_instance_valid(combat_scene): combat_scene.free()

func _keep_projectile(shaft) -> void: combat_scene._keep_projectile(shaft)

func effect_root(event: Dictionary) -> Node3D: return combat_scene.effect_root(event)

func link(copy) -> void:
	other = copy
	roguelite.sent.connect(copy.receive_event)
	stream.delivered.connect(copy.receive_event)
	get_tree().node_added.connect(stream._on_world_node_added)

func _on_enemy_attack(attacker, amount: float, victim) -> void:
	combat_scene._on_enemy_attack(attacker,amount,victim)

func _process(_delta: float) -> void:
	eye.global_position = framing + camera_offset
	eye.look_at(framing)

func _physics_process(delta: float) -> void:
	fixed_tick += 1
	if not _client:
		# Input is supplied by the choreography; ordinary physics/defence own
		# the quarry. No keyboard or possession-camera polling in this venue.
		if is_instance_valid(quarry): controller.physics_step(delta)
		if other != null and fixed_tick % Session.MOB_SEND_TICKS == 0:
			var entries := stream.collect_mob_entries(Session.MOB_REACH_METRES, bodies)
			other.stream.apply_mob_states(fixed_tick, bytes_to_var(var_to_bytes(entries)))
			if is_instance_valid(quarry): other.quarry.apply_snapshot(bytes_to_var(var_to_bytes(quarry.snapshot())), fixed_tick)
		if other != null and fixed_tick % Session.MISSILE_SEND_TICKS == 0:
			for entry in stream.collect_new_missiles():
				if entry.size() == 4: other.stream.receive_arrow(entry[0], entry[1], entry[2], entry[3])
				else: other.stream.receive_throw(entry)
	else:
		stream._flush_signs()
	roguelite.tick(delta)

func receive_event(packet: Dictionary) -> void:
	ledger.append({"t":fixed_tick,"event":packet})
	stream.receive_roguelite(packet)

func subject(label: String):
	for guard in guards:
		if is_instance_valid(guard) and str(guard.name) == label: return guard
	return null

func begin_recall(actor):
	var conductor = roguelite.practice.elite_rites
	var book: Dictionary = conductor._members.get(actor,{})
	if not "returning_falx" in book.get("ids",[]) or not conductor._can_open(actor): return null
	return conductor.begin(actor,quarry,"returning_falx",book.power)
