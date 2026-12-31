extends RefCounted
## Silent guest-side receipt of a Hollow cast. No Caster, Combat, FireRay or
## damage callback is instantiated. The originating field owns this receiver;
## clear it before accepting casts belonging to the next field.

const Fire = preload("res://scripts/warband/demon_fire.gd")
const Art = preload("res://scripts/vfx/schools/infernal_rites.gd")
const Staff = preload("res://scripts/staff_ink.gd")
const Ray = preload("res://scripts/fire_ray.gd")
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const FlyingSpell = preload("res://scripts/flying_spell.gd")
const GrimoireSpell = preload("res://scripts/grimoire_spell.gd")
const OcularAttack = preload("res://scripts/ocular_attack.gd")
const Ember = preload("res://scripts/sanctuary_ember.gd")
const Magma = preload("res://scripts/roguelite/magma_mark.gd")
const LichSpells = preload("res://scripts/warband/lich_spells.gd")
const AbyssalAcid = preload("res://scripts/abyssal_acid.gd")
const FrostLanceWall = preload("res://scripts/frost_lance_wall.gd")
const SeaCaptainSpells = preload("res://scripts/sea_captain_spells.gd")
const GlacierSovereignSpells = preload("res://scripts/glacier_sovereign_spells.gd")
const ORDER := {"begin": 1, "release": 2, "land": 3, "contact": 3, "echo": 3, "end": 4, "cancel": 5}
# Leave room for a patch or a missile from an earlier cast to finish after a
# new windup. Retain terminal stamps, not just live nodes: a replay of an
# already-freed effect must not bring back the fire. A five-second flight can
# overlap fifty releases during a spray; ordinary fire retains eight casts.
const WINDOW := 8
const SONAR_WINDOW := 64
const BOOK_WINDOW := 64 # Mixed volleys retain their independent flights and impact tails.
var _mobs: Dictionary = {}


## A hostile ray is locked, unlike the local player's tracking beam. If the
## receipt carries a terrain solve, use it verbatim; otherwise do one world-only
## clip on the next physics tick. A miss has no faux contact disc at max range.
class LockedRay extends Node3D:
	var direction := Vector3.FORWARD
	var reach := 0.0
	var radius := 0.0
	var birth_age := 0.0

	func draw(line_length: float, wall: bool, normal := Vector3.ZERO) -> void:
		set_physics_process(false)
		var frame := Staff.axis(direction)
		frame.y *= line_length
		frame.x *= radius / Ray.BASE_RADIUS
		frame.z *= radius / Ray.BASE_RADIUS
		var shaft := Art.ray(self)
		shaft.global_transform = Transform3D(frame, global_position)
		shaft.visible = true
		if wall:
			var tip := Art.ray_contact(self)
			var surface := Staff.axis(-direction if normal.is_zero_approx() else normal).scaled(Vector3.ONE * (radius / Ray.BASE_RADIUS))
			tip.global_transform = Transform3D(surface, global_position + direction * line_length)
		Fx.seek(self, birth_age)

	func _physics_process(_delta: float) -> void:
		if is_queued_for_deletion():
			return
		var endpoint := global_position + direction * reach
		var query := PhysicsRayQueryParameters3D.create(global_position, endpoint, 1)
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			draw(reach, false)
		else:
			draw(global_position.distance_to(hit.position), true, hit.normal)


## mob: stable body name; cast: increasing positive serial on that mob; cue:
## begin/release/land/echo/end/cancel. `age_seconds` is time since THIS cue, not
## time since the start of its windup. Every draw cue carries its own spell and
## world coordinates so a late join need not replay earlier phases. Sonar release
## revision 0 and increasing echo revisions carry the complete shots snapshot:
## slot, at, velocity, radius, damage, travelled, segment_distance, energy,
## reflections, echo, age, spent, plus an optional outgoing trail. End/cancel
## outrank every revision.
func receive(parent: Node3D, event: Dictionary, age_seconds: float = 0.0) -> void:
	var mob := str(event.get("mob", ""))
	var serial := int(event.get("cast", 0))
	var cue := str(event.get("cue", ""))
	var rank := int(ORDER.get(cue, 0))
	if mob.is_empty() or serial <= 0 or rank == 0 or not is_instance_valid(parent):
		return
	var spell := str(event.get("spell", ""))
	var book := bool(event.get("book", false))
	var ocular := spell.begins_with("ocular_")
	var ember := spell == Ember.ID
	var magma := Magma.IDS.has(spell)
	var lich := spell.begins_with("lich_")
	var tideborn := AbyssalAcid.IDS.has(spell)
	var frostbound := FrostLanceWall.IDS.has(spell)
	var captain := SeaCaptainSpells.IDS.has(spell)
	var sovereign := GlacierSovereignSpells.IDS.has(spell)
	if ocular and not OcularAttack.IDS.has(spell.trim_prefix("ocular_")): return
	if lich and not LichSpells.IDS.has(spell): return
	if book and not GrimoireSpell.IDS.has(spell): return
	var row: Dictionary = event.get("row", {}) if book else Fire.SPELLS.get(spell, {})
	var sonar := spell == "flying_soundwave"
	if cue == "echo" and not sonar:
		return
	if cue == "contact" and not book and not ocular and not ember: return
	var at: Vector3 = event.get("at", Vector3.INF)
	if rank <= 3 and ((row.is_empty() and not sonar and not ocular and not ember and not magma and not lich and not tideborn and not frostbound and not captain and not sovereign) or not at.is_finite()):
		return
	if not _mobs.has(mob):
		_mobs[mob] = {"latest": 0, "casts": {}}
	var state: Dictionary = _mobs[mob]
	var casts: Dictionary = state.casts
	var window := BOOK_WINDOW if book else (SONAR_WINDOW if sonar else WINDOW)
	if serial <= int(state.latest) - window:
		return
	if serial > int(state.latest):
		state.latest = serial
		for stale in casts.keys():
			if int(stale) <= serial - int(casts[stale].get("window", WINDOW)):
				_retire(casts[stale])
				casts.erase(stale)
	var slot: Dictionary = casts.get(serial, {})
	if book and cue == "contact":
		var revision := int(event.get("revision", 0))
		if int(slot.get("rank", 0)) >= 4 or revision <= int(slot.get("revision", 0)): return
		slot["rank"] = rank
		slot["revision"] = revision
		slot["window"] = window
		casts[serial] = slot
		var node = slot.get("node")
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			node.apply_contact(event, maxf(age_seconds, 0.0))
		else:
			node = GrimoireSpell.mirror(parent, event, maxf(age_seconds, 0.0))
			slot["node"] = node
		slot["tail"] = is_instance_valid(node) and node.tail
		return
	if (ocular or ember) and rank < 4:
		var revision := int(event.get("revision", 0))
		var previous := int(slot.get("rank", 0))
		if previous >= 4 or rank < previous or (rank == previous and revision <= int(slot.get("revision", -1))): return
		slot["rank"] = rank
		slot["revision"] = revision
		slot["window"] = window
		casts[serial] = slot
		var node = slot.get("node")
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			node.apply_receipt(event, maxf(age_seconds, 0.0))
		else:
			var effect_script := Ember if ember else OcularAttack
			slot["node"] = effect_script.mirror(parent, event, maxf(age_seconds, 0.0))
		return
	if sonar and cue in ["release", "echo"]:
		var revision := int(event.get("revision", 0))
		if int(slot.get("rank", 0)) >= 4 or revision <= int(slot.get("revision", -1)):
			return
		slot["rank"] = rank
		slot["revision"] = revision
		slot["window"] = window
		casts[serial] = slot
		var node = slot.get("node")
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			node.apply_echo(event, maxf(age_seconds, 0.0))
		else:
			slot["node"] = FlyingSpell.mirror(parent, event, maxf(age_seconds, 0.0))
		return
	if rank <= int(slot.get("rank", 0)):
		return
	# Natural completion does not snuff out the painted breath/impact tail.
	# An explicit cancellation (or floor reset) always wins, even after end.
	if cue != "end" or not bool(slot.get("tail", false)):
		_retire(slot)
	slot["rank"] = rank
	slot["window"] = maxi(window, int(slot.get("window", WINDOW)))
	casts[serial] = slot
	if rank >= 4:
		if ember and cue == "end" and at.is_finite(): Ember.impact(parent, at)
		return
	var age := maxf(age_seconds, 0.0)
	if magma:
		slot["node"] = Magma.draw(parent, event, age)
		slot["tail"] = spell in [Magma.SHOCKWAVE, Magma.ERUPTION, Magma.POOL]
		return
	if tideborn:
		slot["node"] = AbyssalAcid.mirror(parent, event, age)
		slot["tail"] = spell in [AbyssalAcid.SHOCKWAVE, AbyssalAcid.ACID, AbyssalAcid.BREACH]
		return
	if frostbound:
		slot["node"] = FrostLanceWall.mirror(parent, event, age)
		slot["tail"] = spell in [FrostLanceWall.SHATTER, FrostLanceWall.WHIP, FrostLanceWall.QUAKE, FrostLanceWall.AVALANCHE] \
			or (spell == FrostLanceWall.LANCE and cue == "land")
		return
	if captain:
		slot["node"] = SeaCaptainSpells.mirror(parent, event, age)
		slot["tail"] = true
		return
	if sovereign:
		slot["node"] = GlacierSovereignSpells.mirror(parent, event, age)
		slot["tail"] = true
		return
	if lich:
		slot["node"] = LichSpells.mirror(parent, event, age)
		return
	if book:
		var node = GrimoireSpell.mirror(parent, event, age)
		slot["node"] = node
		slot["tail"] = is_instance_valid(node) and node.tail
		return
	if sonar: return
	var forward: Vector3 = event.get("forward", Vector3.FORWARD)
	var target: Vector3 = event.get("target", Vector3.INF)
	var effect: Node3D
	match cue:
		"begin":
			var windup := float(event.get("windup", row.windup))
			if age < windup:
				effect = _root(parent, "DemonCastTell", at)
				Art.tell(effect, row, windup, event.get("feet", Vector3.INF), forward, target, age)
		"land":
			if str(row.shape) == "projectile":
				effect = Art.release(parent, at, event.get("normal", Vector3.UP), float(row.radius), 0.0, age)
				slot["tail"] = true
		"release":
			match str(row.shape):
				"cone":
					effect = Art.release(parent, at, forward, float(row.radius), float(row.arc_degrees), age)
					slot["tail"] = true
				"projectile":
					if target.is_finite():
						effect = _flight(parent, at, target, float(row.speed), age)
				"hazard":
					effect = _patch(parent, at, row, age)
				"beam":
					effect = _ray(parent, at, forward, row, age, event)
	slot["node"] = effect


func clear() -> void:
	for state: Dictionary in _mobs.values():
		for slot: Dictionary in state.casts.values():
			_retire(slot)
	_mobs.clear()


static func _retire(slot: Dictionary) -> void:
	if is_instance_valid(slot.get("node")):
		var node: Node3D = slot.node
		node.hide()
		node.queue_free()
	slot.erase("node")
	slot.erase("tail")


static func _root(parent: Node3D, title: String, at: Vector3) -> Node3D:
	var root := Node3D.new()
	root.name = title
	parent.add_child(root)
	root.global_position = at
	return root


static func _flight(parent: Node3D, at: Vector3, target: Vector3, speed: float, age: float) -> Node3D:
	var duration := minf(6.0, at.distance_to(target) / speed)
	if age >= duration:
		return null
	var direction := at.direction_to(target)
	var root := _root(parent, "MirrorClovenCoal", at + direction * speed * age)
	Art.missile(root, direction)
	Fx.seek(root, age)
	var t := root.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	t.tween_property(root, "global_position", at.move_toward(target, speed * duration), duration - age)
	# Landing is a separate receipt. Never guess a contact or play a second cue.
	t.tween_callback(root.queue_free)
	return root


static func _patch(parent: Node3D, at: Vector3, row: Dictionary, age: float) -> Node3D:
	var duration := float(row.duration)
	var fade := Fire.Patch.FADE
	if age >= duration + fade:
		return null
	var root := _root(parent, "MirrorEmberRain", at)
	var paint := Art.patch(root, float(row.radius), age)
	var t := root.create_tween().set_parallel(true)
	for ink in paint:
		t.tween_property(ink, "shader_parameter/dissolve_progress", 1.0, fade).from(0.0).set_delay(duration).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	t.chain()
	t.tween_callback(root.queue_free)
	t.custom_step(age)
	return root


static func _ray(parent: Node3D, at: Vector3, heading: Vector3, row: Dictionary, age: float, event: Dictionary) -> Node3D:
	var remaining := float(row.duration) - age
	if remaining <= 0.0 or heading.length_squared() < 0.000001:
		return null
	var root := LockedRay.new()
	root.name = "DemonFireRay"
	root.direction = heading.normalized()
	root.reach = float(row.range)
	root.radius = float(row.radius)
	root.birth_age = age
	parent.add_child(root)
	root.global_position = at
	if event.has("length"):
		root.draw(clampf(float(event.length), 0.0, root.reach), bool(event.get("wall", false)), event.get("normal", Vector3.ZERO))
	var t := root.create_tween()
	t.tween_interval(remaining)
	t.tween_callback(root.queue_free)
	return root
