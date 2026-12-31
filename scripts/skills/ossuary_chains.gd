extends Node3D
## Ossuary Mastery — Chain-Hook Ragdoll Corpse Tethers.
##
## Every rank of Ossuary Mastery (`bone_power`) adds +1 ragdoll corpse chain
## slot (up to 10). Slaying enemies on a floor automatically shoots a barbed
## iron meat-hook & forged chain from your waist into the fallen mob, dragging
## the ACTUAL ragdoll corpse behind you across the terrain!
##
## Each attached corpse grants +10% spell & necromancy damage. Chains reset at
## the start of each level so you must harvest & drag fresh corpses on every
## floor to unlock the damage bonus.

const Meatball = preload("res://scripts/skills/screaming_meatball.gd")
const BloodFx = preload("res://scripts/blood_fx.gd")
const Sfx = preload("res://scripts/audio/sfx.gd")

const KEY := &"ossuary_chains"
const BONUS_PER_CORPSE := 0.05
const CHAIN_LINKS := 8
const BASE_ROPE_LENGTH := 2.25
const ROPE_STAGGER := 0.42
const GRAVITY := 18.0
const GROUND_DRAG := 7.5
const AIR_DRAG := 1.4
const MIN_SEPARATION := 0.72
const WAIST_HEIGHT := 0.92
const CHAIN_IRON := Color("2b2f36")
const HOOK_STEEL := Color("8d96a0")
const BLOOD_RED := Color("7d0c14")


class ChainVisuals:
	static var _mats: Dictionary = {}
	static var _link_mesh: Mesh
	static var _hook_mesh: Mesh

	static func mat(key: String, color: Color, metallic: float, roughness: float) -> StandardMaterial3D:
		if _mats.has(key):
			return _mats[key] as StandardMaterial3D
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.metallic = metallic
		m.roughness = roughness
		_mats[key] = m
		return m

	static func link_mesh() -> Mesh:
		if _link_mesh != null:
			return _link_mesh
		var t := TorusMesh.new()
		t.inner_radius = 0.032
		t.outer_radius = 0.056
		t.rings = 10
		t.ring_segments = 6
		_link_mesh = t
		return _link_mesh

	static func build_hook() -> Node3D:
		var root := Node3D.new()
		root.name = "MeatHook"
		var iron := mat("chain_iron", CHAIN_IRON, 0.88, 0.42)
		var steel := mat("hook_steel", HOOK_STEEL, 0.94, 0.26)
		var blood := mat("hook_blood", BLOOD_RED, 0.12, 0.20)
		var shank := MeshInstance3D.new()
		var sm := CylinderMesh.new()
		sm.top_radius = 0.022
		sm.bottom_radius = 0.026
		sm.height = 0.24
		sm.radial_segments = 6
		shank.mesh = sm
		shank.rotation.x = PI * 0.5
		shank.material_override = iron
		root.add_child(shank)
		var barb := MeshInstance3D.new()
		var bm := CylinderMesh.new()
		bm.top_radius = 0.004
		bm.bottom_radius = 0.032
		bm.height = 0.22
		bm.radial_segments = 6
		barb.mesh = bm
		barb.position = Vector3(0.0, -0.05, 0.08)
		barb.rotation = Vector3(-0.75, 0.0, 0.0)
		barb.material_override = steel
		root.add_child(barb)
		var clot := MeshInstance3D.new()
		var cm := SphereMesh.new()
		cm.radius = 0.075
		cm.height = 0.13
		cm.radial_segments = 8
		cm.rings = 5
		clot.mesh = cm
		clot.position = Vector3(0.0, 0.0, 0.05)
		clot.material_override = blood
		root.add_child(clot)
		return root

	static func build_chain_links(parent: Node3D) -> Array[MeshInstance3D]:
		var links: Array[MeshInstance3D] = []
		var iron := mat("chain_iron", CHAIN_IRON, 0.88, 0.42)
		var lm := link_mesh()
		for i in CHAIN_LINKS:
			var mi := MeshInstance3D.new()
			mi.name = "ChainLink_%d" % i
			mi.mesh = lm
			mi.material_override = iron
			parent.add_child(mi)
			links.append(mi)
		return links


var caster: Node3D
var entries: Array[Dictionary] = []
var _clock := 0.0
var _ray := PhysicsRayQueryParameters3D.new()


static func ensure_rig(actor: Node3D, stage: Node3D = null) -> Node3D:
	if not is_instance_valid(actor):
		return null
	if actor.has_meta(KEY):
		var existing = actor.get_meta(KEY)
		if is_instance_valid(existing) and not existing.is_queued_for_deletion():
			return existing as Node3D
	var host: Node3D = stage if is_instance_valid(stage) else actor.get_parent() as Node3D
	if not is_instance_valid(host):
		return null
	var rig = new()
	rig.name = "OssuaryChains_%d" % int(actor.get("slot") if actor.get("slot") != null else 0)
	rig.caster = actor
	rig.top_level = true
	actor.set_meta(KEY, rig)
	if not actor.tree_exiting.is_connected(rig._dismiss):
		actor.tree_exiting.connect(rig._dismiss, CONNECT_ONE_SHOT)
	host.add_child(rig)
	return rig


static func active_rig(actor: Node3D) -> Node3D:
	if not is_instance_valid(actor) or not actor.has_meta(KEY):
		return null
	var existing = actor.get_meta(KEY)
	if is_instance_valid(existing) and not existing.is_queued_for_deletion():
		return existing as Node3D
	return null


static func tethered_count_of(actor: Node3D) -> int:
	var rig := active_rig(actor)
	return int(rig.call("count")) if rig != null else 0


static func try_tether_kill(actor: Node3D, target: Node3D, max_cap: int, director = null) -> bool:
	if max_cap <= 0 or not is_instance_valid(actor) or not is_instance_valid(target):
		return false
	if target.has_meta(&"meatball_absorbed") or target.has_meta(&"ossuary_chained") or target.has_meta(&"mace_launched"):
		return false
	if target.get("is_critter") == true:
		return false
	var stage: Node3D = null
	if is_instance_valid(director) and director.get("stage") is Node3D and is_instance_valid(director.stage):
		stage = director.stage as Node3D
	var rig := ensure_rig(actor, stage)
	if rig == null:
		return false
	return bool(rig.call("attach_corpse", target, max_cap, director))


static func trim_of(actor: Node3D, max_cap: int) -> void:
	var rig := active_rig(actor)
	if rig != null:
		rig.call("trim_to", maxi(0, max_cap))


static func clear(actor: Node3D) -> void:
	var rig := active_rig(actor)
	if rig != null:
		rig.call("_dismiss")


func _ready() -> void:
	_ray.collision_mask = 1


func count() -> int:
	var alive_n := 0
	for e: Dictionary in entries:
		if is_instance_valid(e.get("corpse")):
			alive_n += 1
	return alive_n


func attach_corpse(corpse: Node3D, max_cap: int, director = null) -> bool:
	if not is_instance_valid(corpse) or entries.size() >= max_cap:
		return false
	if corpse.has_meta(&"ossuary_chained") or corpse.has_meta(&"meatball_absorbed"):
		return false
	corpse.set_meta(&"ossuary_chained", true)
	if is_instance_valid(director) and director.get("corpses") is Array:
		(director.corpses as Array).erase(corpse)

	var start_pos := corpse.global_position
	if not start_pos.is_finite():
		start_pos = caster.global_position + Vector3(0.0, 0.25, 2.0)

	# Strip floor-falling ragdoll timers/collision while keeping the REAL mob corpse & Skeleton3D!
	var ragdoll_info: Dictionary = Meatball.GoreMass.prepare_corpse_ragdoll(corpse)
	var idx := entries.size()

	var holder := Node3D.new()
	holder.name = "ChainedCorpse_%d" % idx
	add_child(holder)

	var pivot := Node3D.new()
	pivot.name = "RagdollPivot"
	holder.add_child(pivot)
	if corpse.get_parent() != null:
		corpse.get_parent().remove_child(corpse)
	pivot.add_child(corpse)
	var py := float(ragdoll_info.get("pelvis_y", 0.90))
	corpse.position = Vector3(0.0, -py, 0.0)
	corpse.rotation = Vector3.ZERO
	corpse.visible = true

	var hook := ChainVisuals.build_hook()
	pivot.add_child(hook)
	var links := ChainVisuals.build_chain_links(holder)

	var rope_len := BASE_ROPE_LENGTH + ROPE_STAGGER * float(idx % 4) + 0.18 * float(idx / 4)
	var fan_side := (-1.0 if idx % 2 == 0 else 1.0) * (0.28 + 0.14 * float(idx / 2))
	var start_world := Vector3(start_pos.x, start_pos.y + 0.30, start_pos.z)
	pivot.global_position = start_world

	var entry := {
		"corpse": corpse,
		"holder": holder,
		"pivot": pivot,
		"hook": hook,
		"links": links,
		"skeleton": ragdoll_info.get("skeleton", null),
		"bones": ragdoll_info.get("bones", []),
		"pos": start_world,
		"vel": Vector3(0.0, 2.2, 0.0),
		"rope_len": rope_len,
		"fan_side": fan_side,
		"seed": float(idx) * 2.31 + _clock * 1.9,
		"blood_cd": 0.0,
		"flop_ang": Vector3.ZERO,
		"flop_vel": Vector3.ZERO,
		"base_basis": Basis.IDENTITY,
		"drag_dir": Vector3.FORWARD,
	}
	entries.append(entry)
	_update_chain_visual(entry, _waist_anchor(entry))

	Sfx.play("tap_iron", start_world)
	Sfx.play("hit_blunt", start_world)
	if is_instance_valid(caster):
		BloodFx.impact(caster, start_world, Vector3.UP, 24.0, false)
	return true


func trim_to(max_cap: int) -> void:
	while entries.size() > max_cap:
		var removed: Dictionary = entries.pop_back()
		_free_entry(removed)


func _free_entry(e: Dictionary) -> void:
	var holder: Node3D = e.get("holder")
	var corpse: Node3D = e.get("corpse")
	if is_instance_valid(holder):
		holder.queue_free()
	elif is_instance_valid(corpse):
		corpse.queue_free()


func _waist_anchor(entry: Dictionary) -> Vector3:
	if not is_instance_valid(caster):
		return Vector3.ZERO
	var rig = caster.get("rig")
	var right: Vector3 = rig.global_basis.x if is_instance_valid(rig) else Vector3.RIGHT
	var back: Vector3 = rig.global_basis.z if is_instance_valid(rig) else Vector3.BACK
	right.y = 0.0
	back.y = 0.0
	var r_dir := right.normalized() if right.length_squared() > 0.001 else Vector3.RIGHT
	var b_dir := back.normalized() if back.length_squared() > 0.001 else Vector3.BACK
	return caster.global_position + Vector3.UP * WAIST_HEIGHT \
		+ r_dir * clampf(float(entry.fan_side) * 0.35, -0.35, 0.35) + b_dir * 0.22


func step(dt: float) -> void:
	_clock += dt
	if not is_instance_valid(caster) or caster.get("alive") == false or caster.get("downed") == true:
		_dismiss()
		return
	if entries.is_empty():
		return

	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	var keep: Array[Dictionary] = []
	for e: Dictionary in entries:
		if not is_instance_valid(e.get("corpse")) or not is_instance_valid(e.get("pivot")):
			_free_entry(e)
			continue
		keep.append(e)
	entries = keep
	if entries.is_empty():
		return

	var safe_dt := minf(dt, 0.05)

	# 1. Integrate gravity, floor scrape, and taut iron-chain pull for each ragdoll corpse
	for e: Dictionary in entries:
		var anchor := _waist_anchor(e)
		var pos: Vector3 = e.pos
		var vel: Vector3 = e.vel
		var rope_len := float(e.rope_len)

		# Gravity
		vel.y -= GRAVITY * safe_dt
		pos += vel * safe_dt

		# Terrain height floor support (corpse drags & bumps over real ground!)
		var grounded := false
		var floor_y := caster.global_position.y
		if space != null:
			_ray.from = Vector3(pos.x, maxf(pos.y, caster.global_position.y) + 2.6, pos.z)
			_ray.to = Vector3(pos.x, minf(pos.y, caster.global_position.y) - 6.5, pos.z)
			var hit := space.intersect_ray(_ray)
			if not hit.is_empty():
				floor_y = (hit.position as Vector3).y
		var min_y := floor_y + 0.24
		if pos.y <= min_y:
			pos.y = min_y
			if vel.y < 0.0:
				vel.y = 0.0
			grounded = true

		# Taut chain constraint — yanks the ragdoll corpse cleanly behind the player!
		var delta_vec := pos - anchor
		var dist := delta_vec.length()
		var yank_force := Vector3.ZERO
		if dist > rope_len and dist > 0.0001:
			var out_dir := delta_vec / dist
			var stretch := dist - rope_len
			pos = anchor + out_dir * rope_len
			if pos.y < min_y:
				pos.y = min_y
			var outward_spd := vel.dot(out_dir)
			if outward_spd > 0.0:
				vel -= out_dir * outward_spd
			# Transfer chain snap pull into corpse velocity + slight gritty ground hop!
			var pull_vel := -out_dir * (stretch / maxf(safe_dt, 0.008)) * 0.48
			vel += pull_vel
			if grounded and stretch > 0.12:
				vel.y = maxf(vel.y, minf(2.8, stretch * 4.5))
			yank_force = -out_dir * clampf(stretch * 35.0, 4.0, 32.0)

		# Ground friction vs aerial pendulum drag
		var drag := GROUND_DRAG if grounded else AIR_DRAG
		vel.x = move_toward(vel.x, 0.0, drag * safe_dt)
		vel.z = move_toward(vel.z, 0.0, drag * safe_dt)
		if not grounded:
			vel.y = move_toward(vel.y, 0.0, AIR_DRAG * 0.5 * safe_dt)

		e["pos"] = pos
		e["vel"] = vel
		e["grounded"] = grounded
		e["yank"] = yank_force

	# 2. Gentle corpse-to-corpse separation so dragged bodies fan out naturally behind you
	for i in entries.size():
		for j in range(i + 1, entries.size()):
			var a_pos: Vector3 = entries[i].pos
			var b_pos: Vector3 = entries[j].pos
			var diff := b_pos - a_pos
			diff.y = 0.0
			var d := diff.length()
			if d < MIN_SEPARATION:
				var push_dir := (diff / d) if d > 0.001 else Vector3(cos(float(i + j)), 0.0, sin(float(i + j)))
				var push := (MIN_SEPARATION - d) * 0.35
				entries[i].pos = a_pos - push_dir * push
				entries[j].pos = b_pos + push_dir * push

	# 3. Pose each corpse horizontally limp along the chain + flail its REAL Skeleton3D ragdoll bones!
	for e: Dictionary in entries:
		var anchor := _waist_anchor(e)
		var pos: Vector3 = e.pos
		var vel: Vector3 = e.vel
		var pivot: Node3D = e.pivot
		pivot.global_position = pos

		var to_anchor := anchor - pos
		var flat := Vector3(to_anchor.x, 0.0, to_anchor.z)
		var drag_dir: Vector3 = e.get("drag_dir", Vector3.FORWARD)
		if flat.length_squared() > 0.01:
			drag_dir = drag_dir.lerp(flat.normalized(), minf(1.0, safe_dt * 9.0)).normalized()
			e["drag_dir"] = drag_dir
		var up_ref := Vector3.UP
		var look_b := Basis.looking_at(drag_dir, up_ref)
		# Lay the corpse limp & prone behind the meat-hook (or dangling vertically if airborne!)
		var grounded := bool(e.get("grounded", true))
		var lie_pitch := -PI * 0.46 if grounded else -0.35
		var base_b := look_b * Basis(Vector3.RIGHT, lie_pitch)
		e["base_basis"] = base_b

		var spd := vel.length()
		var whip_world: Vector3 = (-vel * 1.45 + (e.get("yank", Vector3.ZERO) as Vector3) * 0.65 + Vector3.DOWN * 9.5).limit_length(36.0)
		var intensity := clampf(0.45 + spd * 0.24, 0.45, 2.4)
		Meatball.GoreMass.step_corpse_ragdoll(e, safe_dt, _clock, whip_world, intensity)

		_update_chain_visual(e, anchor)

		# Gritty crimson blood drag streaks while scraping over the floor
		var b_cd := float(e.get("blood_cd", 0.0)) - safe_dt
		if grounded and spd > 2.2 and b_cd <= 0.0:
			b_cd = 0.24
			BloodFx.impact(caster, pos, -drag_dir, 9.0, false)
		e["blood_cd"] = maxf(0.0, b_cd)


func _update_chain_visual(entry: Dictionary, anchor: Vector3) -> void:
	var pos: Vector3 = entry.pos
	var links: Array = entry.get("links", [])
	if links.is_empty():
		return
	var span := pos - anchor
	var dist := span.length()
	var rope_len := float(entry.rope_len)
	var slack := maxf(0.0, rope_len - dist)
	var sag := minf(0.75, slack * 0.42)
	var n := links.size()
	for i in n:
		var mi: MeshInstance3D = links[i]
		if not is_instance_valid(mi):
			continue
		var t := (float(i) + 0.5) / float(n)
		var pt := anchor.lerp(pos, t)
		pt.y -= sin(t * PI) * sag
		var t_next := minf(1.0, t + 0.05)
		var pt_next := anchor.lerp(pos, t_next)
		pt_next.y -= sin(t_next * PI) * sag
		var tangent := pt_next - pt
		if tangent.length_squared() < 0.00001:
			tangent = span if dist > 0.001 else Vector3.FORWARD
		tangent = tangent.normalized()
		var up_ref := Vector3.UP if absf(tangent.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
		var b := Basis.looking_at(tangent, up_ref)
		# Alternate chain links 90° around the chain axis so it reads like a real linked iron chain!
		if i % 2 == 1:
			b = b * Basis(Vector3.FORWARD, PI * 0.5)
		var link_stretch := clampf((dist / float(n)) / 0.095, 0.85, 3.2)
		mi.global_transform = Transform3D(b.scaled(Vector3(1.0, 1.0, link_stretch)), pt)


func _physics_process(delta: float) -> void:
	step(delta)


func _dismiss() -> void:
	if is_queued_for_deletion():
		return
	for e: Dictionary in entries:
		_free_entry(e)
	entries.clear()
	if is_instance_valid(caster) and caster.has_meta(KEY) and caster.get_meta(KEY) == self:
		caster.remove_meta(KEY)
	queue_free()


func _exit_tree() -> void:
	if is_instance_valid(caster) and caster.has_meta(KEY) and caster.get_meta(KEY) == self:
		caster.remove_meta(KEY)
