extends Node
## The floor owns one ledger of finite, world-space fixtures. No scene poll,
## client attack request or mob registration. The only writer is a host hit.

const Body = preload("res://scripts/roguelite/breakable_body.gd")
const Art = preload("res://scripts/roguelite/breakable_art.gd")
const Posts = preload("res://scripts/roguelite/relic_posts.gd")
const Effects = preload("res://scripts/roguelite/relic_effects.gd")
const Sfx = preload("res://scripts/audio/sfx.gd")
const Sounds = preload("res://scripts/audio/sfx_library.gd")
const MAX_IGNITIONS := 4  # Including the first keg, across the entire chain.

var director
var _root: Art.Shatters
var _live: Dictionary = {}    # serial -> body; only survivors are replayable
var _spent: Dictionary = {}   # terminal even if a duplicate constructor arrives
var _seed := -1
var _field := -1
var _closed := true
var _chain_left := -1
var _next_hit_sound := 0
var _break_window := 0
var _break_count := 0
var _survey_frame := 0
var _survey: Posts.Survey  # Host only; static footing is shared by all this floor's seals.


func _ready() -> void:
	set_physics_process(false)


func _exit_tree() -> void:
	clear_floor()


func setup(owner_director) -> void:
	director = owner_director


## Host: call after standing the faction or the market fixtures. Leave a
## physics step for the new floor and removed colliders before surveying.
func begin_floor() -> void:
	if not Posts.can_survey(director) or _same_floor():
		return
	_open()
	_survey_frame = Engine.get_physics_frames() + 2
	set_physics_process(true)


func _physics_process(_delta: float) -> void:
	if Engine.get_physics_frames() < _survey_frame:
		return
	set_physics_process(false)
	if _survey != null or _closed or not _same_floor():
		return
	var serial := 0
	_survey = Posts._survey(director)
	if _survey == null:
		return
	var bonus := 0 if director.market_level else Posts.bonus_posts(director)
	for post in _survey.layout(bonus):
		serial += 1
		var body := _mount(serial, post.kind, post.at)
		body.struck.connect(_on_hit)
		director._broadcast(_receipt("spawn", body))


## Existing relics remain breakable after a wave clears or market gates open.
func _relic_floor() -> bool:
	return director.run_active and director.level > 0 and (not director.shop_level or director.market_level) \
		and is_instance_valid(director.stage) and director.stage.is_inside_tree()


func _combat_floor() -> bool:
	return not director.shop_level and _relic_floor()


func _same_floor() -> bool:
	return _seed == director.run_seed and _field == director._floor_serial


func _open() -> void:
	clear_floor()
	_seed = director.run_seed
	_field = director._floor_serial
	_closed = false


func clear_floor() -> void:
	# Do not forget the closed (seed, field): a late packet cannot re-open it
	# before the next state arrives. Also take away any still playing shatters.
	_closed = true
	set_physics_process(false)
	for body in _live.values():
		if is_instance_valid(body):
			body.retire()
	_live.clear()
	_spent.clear()
	_survey = null
	if is_instance_valid(_root):
		_root.hide()
		_root.queue_free()
	_root = null


func _mount(serial: int, kind: String, at: Vector3) -> Body:
	# An unseen terminal is only a tombstone. Do not instantiate the library
	# or any draw handles until this peer actually has a fixture to show.
	if _root == null:
		_root = Art.shatter_pool()
		_root.name = "FieldRelics%d" % _field
		director.stage.add_child(_root)
	var body := Body.new()
	body.configure(serial, kind, (_seed ^ (_field * 317) ^ (serial * 6151)) & 0x7fffffff,
		director.is_client())
	body.position = _root.to_local(at)
	_root.add_child(body)
	_root.reserve()
	# Each design has three short break takes. Use the mixer's existing cache
	# so a cold terminal never opens an Ogg on the contact thread.
	if DisplayServer.get_name() != "headless":
		var cue: String = Sfx.RELICS[kind][1]
		for take in int(Sounds.entry(cue).get("count", 1)):
			Sounds.stream(cue, take)
	_live[serial] = body
	return body


func _receipt(op: String, body: Body) -> Dictionary:
	return {"t": "relic", "op": op, "seed": _seed, "field": _field,
		"id": body.serial, "kind": body.kind, "at": body.global_position,
		"hp": body.health, "rev": body.version}


func _on_hit(body: Body, damage: float, source: int) -> void:
	if director.is_client() or not _relic_floor() or not _same_floor() or _closed \
			or not body.alive or _live.get(body.serial) != body:
		return
	var hp := maxf(0.0, body.health - damage)
	if hp >= body.health:
		return
	var blast := hp == 0.0 and body.kind == "powder_keg"
	var first := blast and _chain_left < 0
	if first:
		_chain_left = MAX_IGNITIONS
	if blast:
		if _chain_left <= 0:
			return
		_chain_left -= 1
	body.health = hp
	body.version += 1
	if hp > 0.0:
		director._broadcast(_receipt("hit", body))
		body.show_wear()
		_sound(body.kind, false, body.get_aim_position())
		return
	var event := _receipt("break", body)
	# Spend before ANY call which can cascade (another keg, a mob's death,
	# an ability, a new level). The broken collider leaves the query layer now.
	_retire(body)
	director._broadcast(event)
	director.roll_relic_fortune(source, event.at)
	if first:
		director.begin_blast_rewards()
	Effects.resolve(self, event.kind, event.at, source)
	if first:
		_chain_left = -1
		director.end_blast_rewards()


func _retire(body: Body) -> void:
	var at := body.global_position
	_live.erase(body.serial)
	_spent[body.serial] = true
	body.retire()
	_root.play(at, body.kind, body.visual_seed)
	_sound(body.kind, true, at)


func _sound(kind: String, broken: bool, at: Vector3) -> void:
	var now := Time.get_ticks_msec()
	if broken:
		if now >= _break_window:
			_break_count = 0
			_break_window = now + 200
		if _break_count >= 3:
			return
		_break_count += 1
	else:
		if now < _next_hit_sound:
			return
		_next_hit_sound = now + 75
	Sfx.relic(kind, broken, at)


## Chain only powder to powder. Both endpoints are above their own floors;
## straight-line 3D range plus the physics ray rules out cross-storey leaks.
func chain_kegs(origin: Vector3, source: int) -> void:
	if _chain_left <= 0 or _closed or not _same_floor():
		return
	var lift := Vector3.UP * Effects.KEG_LIFT
	for other in _live.values():
		if _chain_left <= 0:
			break
		if not other.alive or other.kind != "powder_keg":
			continue
		var at: Vector3 = other.global_position
		if at.distance_squared_to(origin) <= Effects.KEG_RADIUS * Effects.KEG_RADIUS \
				and Effects.visible(director, origin + lift, at + lift):
			_on_hit(other, other.health, source)


## Host-only placement seam for director.summon_breach. It owns spawning,
## registering and counting its new enemies; a relic never edits the roster.
func breach_points(at: Vector3, count: int) -> Array[Vector3]:
	if director.is_client() or _closed or not _same_floor() or not _combat_floor() \
			or director.level_cleared or not director.wave_active or _survey == null \
			or not at.is_finite() or not director.stage.contains(at) or count <= 0:
		return []
	var held: Array[Vector3] = []
	reserve_live_posts(held)
	_survey.refresh(director)
	return _survey.cluster(at, mini(count, 3), held)


func reserve_live_posts(posts: Array[Vector3]) -> void:
	for other in _live.values():
		posts.append(other.global_position)


## Same reliable channel as state. Each packet describes the remaining state,
## not a damage delta. A terminal without a body records only its tombstone:
## a late join must not hear yesterday's battle or pay its cache again.
func apply_event(event: Dictionary) -> void:
	if not director.is_client() or not _relic_floor() or event.get("t") != "relic" \
			or int(event.get("seed", -1)) != director.run_seed \
			or int(event.get("field", -1)) != director._floor_serial:
		return
	var id := int(event.get("id", 0))
	var kind := str(event.get("kind", ""))
	if director.market_level and kind not in Posts.MARKET_KINDS:
		return
	var op := str(event.get("op", ""))
	var at: Vector3 = event.get("at", Vector3.INF)
	var hp := float(event.get("hp", -1.0))
	var rev := int(event.get("rev", -1))
	if id <= 0 or not Body.POOLS.has(kind) or not at.is_finite() or not is_finite(hp) \
			or hp < 0.0 or hp > float(Body.POOLS[kind]) or rev < 0 \
			or op not in ["spawn", "hit", "break"] or (op == "break") != (hp == 0.0):
		return
	if not _same_floor():
		_open()
	if _closed or _spent.has(id):
		return
	var body: Body = _live.get(id)
	if body != null and (body.kind != kind or rev <= body.version or hp >= body.health):
		return
	if op == "break":
		if body == null:
			_spent[id] = true
		else:
			_retire(body)
		return
	if body == null:
		body = _mount(id, kind, at)
	body.version = rev
	body.health = hp
	if hp < float(Body.POOLS[kind]):
		body.show_wear(op == "hit")
	if op == "hit":
		_sound(kind, false, body.get_aim_position())


func sync_peer(peer: int = 0) -> void:
	if director.is_client() or _closed or not _same_floor() or not _relic_floor():
		return
	for body in _live.values():
		var packet := _receipt("spawn", body)
		if peer > 1 and director.has_method("_send_to"):
			director._send_to(peer, packet)
		else:
			director._broadcast(packet)
