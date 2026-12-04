extends Node3D
## A sealed, personal run card. Constructors (including late-join replay) only
## draw it. One host collection opens it against the owner's *current* hand.

const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const Art = preload("res://scripts/roguelite/card_art.gd")
const KIND := "fortune"
const LARGE_SPECIES := ["hell_goat", "beast", "gargoyle"]
const RETURN_SPEED := 16.0

var director
var seat: int
var merc: int
var _ai := false
var _check_in := 0.0


static func hunt_scale(spec: Dictionary) -> float:
	var ranked := str(spec.get("rank", "")) in ["elite", "boss"]
	return 5.0 if ranked or spec.get("boss", false) or spec.get("elite", false) \
		or spec.get("matriarch", false) or spec.get("species", "") in LARGE_SPECIES else 1.0


## Called only after the host has spent a relic or hostile receipt. RNG belongs
## to the run's fortune stream, not its wave, gates, purse or attack procs.
static func try_drop(d, run, key: String, scale_by: float, at: Vector3) -> void:
	if d.is_client() or not d.run_active or not is_instance_valid(d.stage) \
			or not is_instance_valid(run) or run.engine == null or not is_instance_valid(run.body) \
			or not at.is_finite():
		return
	var chance := clampf(float(run.engine.stat(key)) * scale_by, 0.0, 1.0)
	if chance <= 0.0 or d._fortune_rng.randf() >= chance:
		return
	# Cast from the victim's feet, not from above the room: an airborne kill
	# settles onto its own storey, a relic stays where it was broken.
	var world_stage: Node3D = d.stage
	var space := world_stage.get_world_3d().direct_space_state
	var ground := space.intersect_ray(PhysicsRayQueryParameters3D.create(
		at + Vector3.UP * 0.35, at + Vector3.DOWN * 80.0, 1))
	if not ground.is_empty():
		at = ground.position
	var payload := {"owner": int(run.peer_id), "merc": int(run.merc_id),
		"owner_name": d._peer_name(run.peer_id), "field": d._floor_serial, "seed": d.run_seed}
	var prop: Node3D = d._spawn_prop(KIND, at, payload)
	d._broadcast_prop(prop, KIND, payload)


func stand(d, at: Vector3, payload: Dictionary) -> void:
	director = d
	seat = int(payload.owner)
	merc = int(payload.merc)
	_ai = seat >= d.ALLY_PEER_BASE
	name = "FortuneCard"
	Props.tag_prop(self, KIND, payload)
	d.stage.add_child(self)
	global_position = at
	var plate := Sprite3D.new()
	plate.texture = Art.frame(Mods.RARITY_COMMON, true)
	plate.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	plate.pixel_size = 0.62 / plate.texture.get_width()
	plate.position.y = 0.66
	add_child(plate)
	var seal := Sprite3D.new()
	seal.texture = Art.sigil(Mods.FAMILY_RELIC)
	seal.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	seal.pixel_size = 0.36 / seal.texture.get_width()
	seal.position = plate.position
	seal.render_priority = 1
	add_child(seal)
	var label := Label3D.new()
	label.font = Props.DISPLAY_FONT
	label.font_size = 56
	label.pixel_size = 0.0028
	label.position.y = 1.18
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.text = "%s · FORTUNE" % str(payload.owner_name).to_upper()
	add_child(label)
	set_physics_process(_ai or not d.is_client())


func _physics_process(delta: float) -> void:
	if is_queued_for_deletion():
		return
	if not _ai:
		_check_in -= delta
		if _check_in > 0.0:
			return
		_check_in = 0.4
	var run = director.players.get(seat)
	if not is_instance_valid(run) or int(run.merc_id) != merc or not is_instance_valid(run.body) \
			or not run.body.alive or run.body.is_queued_for_deletion():
		if not director.is_client():
			discard()
		return
	if not _ai or run.body.downed:
		return
	# A squadmate has no G key and may be a bowshot away. Its card flies
	# home visibly and uses exactly the same checked transfer on arrival.
	global_position = global_position.move_toward(run.body.global_position, RETURN_SPEED * delta)
	if not director.is_client() and global_position.distance_to(run.body.global_position) < 0.45:
		take(run.body, seat)


func owns(actor, peer: int) -> bool:
	var run = director.players.get(peer)
	return peer == seat and is_instance_valid(run) and int(run.merc_id) == merc \
		and is_instance_valid(actor) and run.body == actor


func take(actor, peer: int) -> void:
	if director.is_client() or not director.run_active or not owns(actor, peer):
		return
	if not actor.alive or actor.downed or global_position.distance_to(actor.global_position) > director.INTERACT_REACH:
		if peer < director.ALLY_PEER_BASE:
			_owner_notice("Stand within reach of your fortune card.")
		return
	var serial := int(get_meta("serial"))
	if director.prop_for_serial(serial) != self:
		return
	var run = director.players[seat]
	_retire(serial)  # Remove the serial before the upgrade invokes any hooks.
	var id := _pick(run)
	var result: Dictionary = run.take_mod(id) if not id.is_empty() else {"ok": false,
		"message": "No fortune card fits your remaining upgrades."}
	var message := str(result.get("message", ""))
	director._broadcast({"t": "fortune_end", "serial": serial, "seed": director.run_seed,
		"field": director._floor_serial, "id": id if result.get("ok", false) else "",
		"message": message})
	if seat == director.local_peer():
		_owner_notice(message)
	director.state_changed.emit()


## Refusal is private: use the same notice the normal HUD already reads,
## not the director's party-wide status announcement.
func _owner_notice(message: String) -> void:
	if seat == director.local_peer():
		var hud = director.world.get("hud") if is_instance_valid(director.world) else null
		if is_instance_valid(hud):
			hud.set_status(message, 3.5)
	else:
		var session = director._session()
		if is_instance_valid(session):
			session.send_roguelite_to(seat, {"t": "notice", "text": message, "seconds": 3.5})


func _pick(run) -> String:
	var pool: Array[String] = []
	var tiers := Mods.source_tiers(Mods.SOURCE_CACHE, director.stage_index + 1)
	var tags: Array = run.carrier_tags()
	for row in Mods.live_rows():
		# A random gift never forces a Greed bargain on its recipient.
		if row.rarity == Mods.RARITY_GREED or not tiers.has(row.rarity):
			continue
		var id := str(row.id)
		if int(run.engine.stacks.get(id, 0)) < Mods.max_stacks(id) and Mods.row_fits_carrier(id, tags):
			pool.append(id)
	return "" if pool.is_empty() else pool[director._fortune_rng.randi_range(0, pool.size() - 1)]


func discard() -> void:
	var serial := int(get_meta("serial"))
	if director.is_client() or director.prop_for_serial(serial) != self:
		return
	_retire(serial)
	director._broadcast({"t": "fortune_end", "serial": serial, "field": director._floor_serial,
		"seed": director.run_seed})


func _retire(serial: int) -> void:
	director._opened[serial] = true
	director._props_by_serial.erase(serial)
	director._props.erase(self)
	set_physics_process(false)
	hide()
	queue_free()


func mirror_end(event: Dictionary) -> void:
	_retire(int(event.serial))
	var id := str(event.get("id", ""))
	var run = director.players.get(seat)
	if not is_instance_valid(run) or int(run.merc_id) != merc:
		return
	if not id.is_empty():
		director._apply_mod({"peer": seat, "id": id, "message": event.get("message", "")})
	elif seat == director.local_peer() and event.has("message"):
		director._status(str(event.message), 3.5)
