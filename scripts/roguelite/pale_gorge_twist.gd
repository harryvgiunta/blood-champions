class_name PaleGorgeTwist
extends Node3D
## Biome combat-twist manager mounted on RogueliteStage for `biome_id == "pale_gorge"`.
## Owns:
## 1. Destructible Frozen Monoliths (via GlacierMonolith.FloorManager) with
##    host-authoritative damage/shatter replication and late-join peer sync.
## 2. Sheer Ice Dash-Sling deterministic surface query (`surface_at`) matching
##    PaleGorge.sheer_ice_factor() and glacier_floor.gdshader patches.
## 3. Frost-skate dash trail VFX and audio cue (`on_player_ice_dash`).

const PaleGorge := preload("res://scripts/roguelite/pale_gorge.gd")
const Monolith := preload("res://scripts/roguelite/glacier_monolith.gd")
const Frost := preload("res://scripts/frost_lance_wall.gd")
const Fx := preload("res://scripts/vfx/mesh_vfx.gd")
const Sfx := preload("res://scripts/audio/sfx.gd")

const EVENT_TYPE := "gorge_monolith"
const ICE_THRESHOLD := 0.35
const ICE_TRACTION_SCALE := 0.28
const ICE_ROLL_BOOST := 1.65
const ICE_SLIDE_BOOST := 1.55

var _director = null
var _stage = null
var _manager := Monolith.FloorManager.new()
var _revisions: Dictionary = {} # monolith_id -> latest revision
var _seed := -1
var _field := -1
var _is_client := false
var _black_ice_active := false
var _prism_pull_active := false
var _prism_center := Vector3.ZERO
var _prism_radius := 26.0
var _prism_pull := 4.4


## Driven by Glacier Sovereign's Black-Ice Ricochet: flash-freezes the ENTIRE arena
## floor into frictionless black ice, tripling player dash/slide momentum!
func set_black_ice(active: bool) -> void:
	_black_ice_active = active


## Driven by Glacier Sovereign's Prism-Core Detonation: pulls players gently toward the eye.
func set_prism_pull(active: bool, center: Vector3 = Vector3.ZERO, radius: float = 26.0, pull: float = 4.4) -> void:
	_prism_pull_active = active
	_prism_center = center
	_prism_radius = maxf(1.0, radius)
	_prism_pull = pull


func _ready() -> void:
	add_to_group("pale_gorge_twist")


func _exit_tree() -> void:
	clear()


## Mount all 12 Destructible Frozen Monoliths for the Pale Gorge floor.
func begin_floor(director, stage) -> void:
	clear()
	_director = director
	_stage = stage if stage != null else get_parent()
	_is_client = bool(director.is_client()) if is_instance_valid(director) and director.has_method("is_client") else false
	_seed = int(director.get("run_seed")) if is_instance_valid(director) and director.get("run_seed") != null else 0
	_field = int(director.get("_floor_serial")) if is_instance_valid(director) and director.get("_floor_serial") != null else 0
	var floor_scale := _compute_floor_scale(director)
	var mounted: Array = _manager.mount_floor(self, _stage, director, floor_scale, _is_client)
	for mono in mounted:
		_revisions[mono.id] = 0
		if not _is_client:
			mono.damaged.connect(_on_monolith_damaged)
			mono.shattered.connect(_on_monolith_shattered)


func clear() -> void:
	_manager.clear()
	_revisions.clear()
	_black_ice_active = false
	_prism_pull_active = false


func monoliths() -> Array:
	return _manager.live_monoliths()


func get_monolith(monolith_id: int) -> Monolith:
	return _manager.get_monolith(monolith_id) as Monolith


func _compute_floor_scale(director) -> float:
	if not is_instance_valid(director):
		return 1.0
	var lvl := maxi(1, int(director.get("level"))) if director.get("level") != null else 1
	var loop_n := maxi(0, int(director.get("loop_count"))) if director.get("loop_count") != null else 0
	return 1.0 + 0.12 * float(lvl - 1) + 0.60 * float(loop_n)


func _packet(op: String, mono: Monolith, source_id := -1) -> Dictionary:
	return {
		"t": EVENT_TYPE,
		"op": op,
		"seed": _seed,
		"field": _field,
		"id": mono.id,
		"hp": mono.hp,
		"max_hp": mono.max_hp,
		"rev": int(_revisions.get(mono.id, 0)),
		"pos": mono.global_position,
		"source": source_id,
	}


func _on_monolith_damaged(monolith_id: int, _hp: float, _max_hp: float,
		_pos: Vector3, source_id: int) -> void:
	if _is_client:
		return
	var mono := _manager.get_monolith(monolith_id) as Monolith
	if mono == null:
		return
	_revisions[monolith_id] = int(_revisions.get(monolith_id, 0)) + 1
	if is_instance_valid(_director) and _director.has_method("_broadcast"):
		_director._broadcast(_packet("hit", mono, source_id))


func _on_monolith_shattered(monolith_id: int, _pos: Vector3, source_id: int) -> void:
	if _is_client:
		return
	_manager.mark_spent(monolith_id)
	_revisions[monolith_id] = int(_revisions.get(monolith_id, 0)) + 1
	var mono := _manager.get_monolith(monolith_id) as Monolith
	if mono != null and is_instance_valid(_director) and _director.has_method("_broadcast"):
		_director._broadcast(_packet("shatter", mono, source_id))


## Co-op guest event receiver for `gorge_monolith` reliable packets.
func apply_event(event: Dictionary) -> void:
	if not _is_client or str(event.get("t", "")) != EVENT_TYPE:
		return
	if is_instance_valid(_director):
		if int(event.get("seed", -1)) != _seed or int(event.get("field", -1)) != _field:
			return
	var monolith_id := int(event.get("id", 0))
	var op := str(event.get("op", ""))
	var rev := int(event.get("rev", -1))
	var new_hp := float(event.get("hp", -1.0))
	if monolith_id <= 0 or rev < 0 or op not in ["state", "hit", "shatter"]:
		return
	if rev <= int(_revisions.get(monolith_id, -1)):
		return
	_revisions[monolith_id] = rev
	var mono := _manager.get_monolith(monolith_id) as Monolith
	if mono == null:
		if op == "shatter" or new_hp <= 0.0:
			_manager.mark_spent(monolith_id)
		return
	match op:
		"hit":
			mono.apply_remote_damage(new_hp, true)
		"shatter":
			_manager.mark_spent(monolith_id)
			mono.apply_remote_shatter(true)
		"state":
			if new_hp <= 0.0:
				_manager.mark_spent(monolith_id)
				mono.apply_remote_shatter(false)
			elif new_hp < mono.max_hp:
				mono.apply_remote_damage(new_hp, false)


## Host-only late-join snapshot synchronization for all damaged/shattered monoliths.
func sync_peer(peer_id: int = 0) -> void:
	if _is_client or not is_instance_valid(_director):
		return
	for mono_id: int in _manager.monoliths:
		var mono := _manager.get_monolith(mono_id) as Monolith
		if mono == null:
			continue
		if mono.alive and mono.hp >= mono.max_hp:
			continue
		var packet := _packet("state", mono, -1)
		if peer_id > 1 and _director.has_method("_send_to"):
			_director._send_to(peer_id, packet)
		elif _director.has_method("_broadcast"):
			_director._broadcast(packet)


## Deterministic Sheer Ice Dash-Sling surface query matching glacier_floor.gdshader,
## plus Glacier Sovereign Black-Ice triple-dash & Prism-Core magnetic pull!
func surface_at(world_pos: Vector3, is_dashing: bool = false) -> Dictionary:
	var stage_ref = _stage if is_instance_valid(_stage) else get_parent()
	var surf := query_surface(stage_ref, world_pos)
	if _black_ice_active:
		surf["traction_scale"] = 0.14
		surf["roll_boost"] = 2.85
		surf["slide_boost"] = 2.65
		surf["on_ice"] = true
	if _prism_pull_active:
		var off := Vector2(world_pos.x - _prism_center.x, world_pos.z - _prism_center.z)
		var dist := off.length()
		if dist > 2.2 and dist <= _prism_radius:
			var pull_v := (-off / dist) * _prism_pull * (0.35 if is_dashing else 1.0)
			surf["current_vel"] = Vector3(pull_v.x, 0.0, pull_v.y)
	return surf


static func query_surface(stage, world_pos: Vector3) -> Dictionary:
	var factor := PaleGorge.sheer_ice_factor(stage, world_pos)
	if factor > ICE_THRESHOLD:
		return {
			"traction_scale": ICE_TRACTION_SCALE,
			"roll_boost": ICE_ROLL_BOOST,
			"slide_boost": ICE_SLIDE_BOOST,
			"on_ice": true,
		}
	return {
		"traction_scale": 1.0,
		"roll_boost": 1.0,
		"slide_boost": 1.0,
		"on_ice": false,
	}


## Sparkling frost-skate trail bursts & crystal skate audio when a player
## executes a Sheer Ice Dash-Sling (roll or slide on a sheer-ice lane).
func on_player_ice_dash(world_pos: Vector3, dir: Vector3) -> void:
	if not world_pos.is_finite():
		return
	Sfx.play("ice_sling", world_pos)
	if DisplayServer.get_name() == "headless" or not is_inside_tree():
		return
	var flat := Vector3(dir.x, 0.0, dir.z)
	flat = flat.normalized() if flat.length_squared() > 0.0001 else Vector3.FORWARD
	var wake := Node3D.new()
	wake.name = "IceDashSlingFx"
	wake.top_level = true
	add_child(wake)
	wake.global_position = world_pos + Vector3.UP * 0.14
	Fx.particles(wake, "crystal_shard", Frost.ICE_CORE, {
		"amount": 16, "life": 0.48, "size": 0.16, "speed": 4.8,
		"direction": (-flat + Vector3.UP * 0.45).normalized(),
		"spread": 38.0, "gravity": Vector3.DOWN * 5.5, "one_shot": true,
	})
	Fx.particles(wake, "diamond_ember", Frost.ICE_BRIGHT, {
		"amount": 14, "life": 0.55, "size": 0.11, "speed": 2.4,
		"direction": (-flat + Vector3.UP * 0.65).normalized(),
		"spread": 55.0, "gravity": Vector3.UP * 0.3, "one_shot": true,
	})
	# Crisp twin frost-skate shimmer line on the ice behind the sling takeoff.
	var back_end := world_pos - flat * 2.2 + Vector3.UP * 0.06
	var side := Vector3(-flat.z, 0.0, flat.x) * 0.24
	Fx.line(wake, world_pos + side + Vector3.UP * 0.06, back_end + side, Frost.ICE_CORE, 0.09, 0.42, true)
	Fx.line(wake, world_pos - side + Vector3.UP * 0.06, back_end - side, Frost.ICE_CORE, 0.09, 0.42, true)
	Fx.expire(wake, 0.65)
