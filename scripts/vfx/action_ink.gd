extends RefCounted
## Action pages are baked in weapon, hand, chest, missile or confirmed contact
## space. A cue draws in the solver's frame; it cannot simulate a hit or cast.
const Frames = preload("res://scripts/vfx/action_socket.gd")
const Clock = preload("res://scripts/vfx/action_ink_clock.gd")
const PROGRAM = preload("res://scripts/vfx/action_ink.gdshader")
const STOCK = preload("res://assets/vfx/action_ink.res")
const POWDER = preload("res://assets/vfx/soft_smoke.res")
const ORDINARY := "greatsword_overhead"
const LAMPS := &"ability_spill_light"
const DRAW_RANGE := 84.0
const MAX_LIGHTS := 4
const MAX_PAGES := 148
const ACTIVE := &"action_impressions"
static var _book: Dictionary = STOCK.get_meta(&"events")
static var _empty: Array = []

static func has_id(id: String) -> bool:
	return _book.has(id)

static func pages(id: String, event: String, index := -1) -> Array:
	var stages: Dictionary = _book.get(id,{})
	if index >= 0:
		var numbered := "%s:%d" % [event,index]
		if stages.has(numbered): return stages[numbered]
	if stages.has(event): return stages[event]
	if index > 0 and id == "barrage" and event == "shot":
		return stages.get("shot:0",_empty)
	return _empty

static func has_event(id: String, event: String, index := -1) -> bool:
	return not pages(id,event,index).is_empty()

static func paint() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = PROGRAM
	mat.set_shader_parameter(&"powder",POWDER)
	return mat

class Impression extends MeshInstance3D:
	var ink: ShaderMaterial
	var age := 0.0
	var seconds := 1.0
	var repeating := false
	var roll := 0.0
	var rig: Node3D
	var follows := false
	var anchor: String
	var id: String
	var direction: Vector3
	var followed_at: Vector3
	var target: Vector3
	var ctx := {}
	var tied_action := ""
	var ground_scrape := false

	func sync_mount() -> void:
		var shown := is_visible_in_tree()
		set_process(shown)
		if shown and not is_in_group(ACTIVE): add_to_group(ACTIVE)
		elif not shown and is_in_group(ACTIVE): remove_from_group(ACTIVE)

	func _process(delta: float) -> void:
		age += delta
		if not repeating and age >= seconds:
			hide()
			queue_free()
			return
		if follows:
			if not tied_action.is_empty() and is_instance_valid(rig) and rig.get("ability_id") != tied_action:
				queue_free()
				return
			if not is_instance_valid(rig) or not rig.is_visible_in_tree() or rig.global_position.distance_squared_to(followed_at)>4.0:
				hide()
				queue_free()
				return
			followed_at = rig.global_position
			ctx.erase(&"joints")
			var pose := Frames.socket(rig,id,anchor,direction,target,Vector3.INF,ctx)
			if pose.origin.is_finite():
				if ground_scrape:
					# A runner can lower steel over a ledge. Only show friction
					# where the actual tip passes within a handbreadth of soil.
					var height := pose.origin.y - rig.global_position.y
					if height > 0.29 or height < -0.20:
						hide()
						return
					var floor_pose := Frames.ground(rig,pose.origin,-direction,0.17)
					if not floor_pose.origin.is_finite() or pose.origin.y < floor_pose.origin.y - 0.03:
						hide()
						return
					pose = floor_pose
					show()
				global_transform = pose
			else:
				hide()
				queue_free()
				return
		if roll != 0.0: rotation.z = age * roll
		ink.set_shader_parameter(&"phase",fposmod(age/seconds,1.0) if repeating else minf(1.0,age/seconds))

static func _near(parent: Node3D, at: Vector3, reach: float) -> bool:
	if not is_instance_valid(parent) or not parent.is_inside_tree() or DisplayServer.get_name() == "headless": return false
	var eye := parent.get_viewport().get_camera_3d()
	return is_instance_valid(eye) and eye.global_position.distance_squared_to(at) <= reach*reach

static func _make(parent: Node3D, recipe: Dictionary, at: Transform3D, mounted := false, repeat := false) -> Impression:
	var piece := Impression.new()
	piece.name = &"ActionImpression"
	piece.mesh = recipe.mesh
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	piece.ink = paint()
	piece.ink.set_shader_parameter(&"sustained",repeat)
	piece.ink.set_shader_parameter(&"phase",0.0)
	if recipe.anchor == "scissor": piece.ink.set_shader_parameter(&"instant_onset",true)
	if recipe.anchor == "ray": piece.ink.set_shader_parameter(&"solar_column",true)
	piece.material_override = piece.ink
	piece.seconds = recipe.seconds
	piece.repeating = repeat
	if mounted: piece.roll = recipe.get("roll", 0.0)
	piece.visibility_range_end = DRAW_RANGE
	piece.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	piece.process_priority = 3 # after the fitted rig and displayed missile
	piece.top_level = not mounted
	parent.add_child(piece)
	if mounted: piece.transform = at
	else: piece.global_transform = at
	if repeat:
		piece.visibility_changed.connect(piece.sync_mount)
		piece.sync_mount()
	else: piece.add_to_group(ACTIVE)
	return piece

static func _clock(rig: Node3D) -> Clock:
	return rig.get_meta(&"performance_clock") as Clock if is_instance_valid(rig) and rig.has_meta(&"performance_clock") else null

static func cancel_load(rig: Node3D, id: String) -> void:
	var current := _clock(Frames.live(rig))
	if current != null and current.id == id: current.release_load()

static func prepare(parent: Node3D, rig: Node3D, id: String, runner: Node, heading: Vector3) -> void:
	if not is_instance_valid(rig) or not parent or not _near(parent,rig.global_position,DRAW_RANGE): return
	var old := _clock(rig)
	if old != null: old.retire()
	if rig.has_meta(&"stroke_station"): rig.remove_meta(&"stroke_station")
	if not has_event(id,"load") and id not in ["charge","dash","silk_reprise","shield_charge",ORDINARY]: return
	var clock := Clock.new()
	clock.name = &"ActionInkClock"
	clock.attach(parent,rig,id,runner,heading,beat)
	rig.set_meta(&"performance_clock",clock)
	if id in ["bandage","healing_potion"]:
		var data: Dictionary = rig.CONSUMABLE_DATA["bandage" if id == "bandage" else "potion"]
		clock.medicine_length = float(data.seconds)
	var aim := Vector3.INF
	if is_instance_valid(runner) and is_instance_valid(runner.get("combat")): aim = runner.combat.aim_point
	beat(parent,rig,id,"load",0,heading,aim)

static func consume_start(parent: Node3D, rig: Node3D, id: String) -> void:
	prepare(parent,rig,id,null,-rig.global_basis.z)

## A secondary spell has no body pose clock. Group its wind-up pages so the
## matching release or interruption can retire just that occurrence.
static func layer_load(parent: Node3D, rig: Node3D, id: String, heading: Vector3, aim: Vector3) -> Node3D:
	var batch := pages(id, "load", 0)
	if batch.is_empty() or not _near(parent, rig.global_position, DRAW_RANGE): return null
	var carrier := Node3D.new()
	parent.add_child(carrier)
	_draw_pages(carrier, rig, rig, null, batch, id, "load", heading, aim, Vector3.INF, {"foot": "right"})
	return carrier

static func beat(parent: Node3D, rig: Node3D, id: String, event: String, index: int, heading: Vector3, aim := Vector3.INF, origin := Vector3.INF) -> bool:
	var event_pages := pages(id,event,index)
	if event_pages.is_empty(): return false
	if not is_instance_valid(rig) or not _near(parent,rig.global_position,DRAW_RANGE): return true
	var source := Frames.live(rig)
	var clock := _clock(source)
	if event not in ["load","step","brake","heel"] and clock != null and clock.id == id: clock.release_load()
	var left := (event in ["step","brake"] and index == 1) or (event == "brake" and id == "shield_charge") or event == "heel" or id in ["needle_rush","shield_shove","tidegate","skewer"]
	var ctx := {"foot":"left" if left else "right"}
	if index == 0 and event in ["arc","wave"] and id in ["crosscut","moth_stitch"] and is_instance_valid(source):
		var frame := Frames.weapon(rig,"right",heading)
		source.set_meta(&"stroke_station",{"id":id,"tip":frame.origin-frame.basis.z,
			"edge":Frames.socket(rig,id,"edge",heading,aim,origin,ctx),"feet":rig.global_position})
	_draw_pages(parent,rig,source,clock,event_pages,id,event,heading,aim,origin,ctx)
	if (event == "ring" and id in ["ground_breaker","fault_stamp"]) or (id == "meridian_fall" and event == "arc"):
		var signed := rig.has_meta(&"sign_source_rig")
		if clock != null and not signed:
			clock.earth_armed = true # wait for the actual edge to finish the drop
		else:
			_draw_pages(parent,rig,source,clock,pages(id,"impact"),id,"impact",heading,aim,origin,ctx)
	return true

static func _draw_pages(parent: Node3D, rig: Node3D, src: Node3D, clock: Clock, batch: Array, id: String, event: String, heading: Vector3, aim: Vector3, origin: Vector3, ctx: Dictionary) -> void:
	for recipe: Dictionary in batch:
		if parent.get_tree().get_node_count_in_group(ACTIVE) >= MAX_PAGES: return
		var anchor: String = recipe.anchor
		if id == "fire_ray" and event == "beam" and anchor == "staff" and parent.has_method(&"open_ink"):
			_make(parent,recipe,Transform3D.IDENTITY,true)
			continue
		var at := Frames.socket(rig,id,anchor,heading,aim,origin,ctx)
		if not at.origin.is_finite(): continue
		var piece := _make(parent,recipe,at)
		if id == "dash" and recipe.tag == "burr":
			piece.ground_scrape = true
			piece.hide()
		if recipe.follow and is_instance_valid(src):
			piece.rig = src
			piece.follows = true
			piece.direction = heading
			piece.target = aim
			piece.anchor = anchor
			piece.id = id
			if id == "fire_ray" or (id in ["charge","dash","shield_charge"] and event != "brake"): piece.tied_action = id
			piece.followed_at = src.global_position
			piece.ctx["foot"] = ctx["foot"]
		if event == "load" and clock != null: clock.load_pieces.append(piece)

## A mount never invents a shot or owns its clock. For a ray local -Z spans
## one solved beam; for a shaft the authored wake stays behind its real tip.
static func mount(carrier: Node3D, id: String, event: String, local_frame := Transform3D.IDENTITY, index := 0) -> Node3D:
	var batch := pages(id,event,index)
	if batch.is_empty() or not is_instance_valid(carrier) or not carrier.is_inside_tree() or DisplayServer.get_name() == "headless": return null
	if carrier.get_tree().get_node_count_in_group(ACTIVE) >= MAX_PAGES: return null
	var holder := Node3D.new()
	holder.name = &"PerformedInk"
	carrier.add_child(holder)
	holder.transform = local_frame
	for spec: Dictionary in batch: _make(holder,spec,Transform3D.IDENTITY,true,true)
	return holder

static func impact(parent: Node3D, id: String, point: Vector3, normal: Vector3, event: String, extent := 1.0, terrain := false, index := -1, edge := Vector3.INF) -> void:
	if not _near(parent,point,DRAW_RANGE): return
	var up := normal.normalized() if normal.is_finite() and normal.length_squared() > 0.0001 else Vector3.UP
	var tangent := Vector3.FORWARD.slide(up).normalized()
	if tangent.is_zero_approx(): tangent = Vector3.UP.slide(up).normalized()
	for recipe: Dictionary in pages(id,event,index):
		if parent.get_tree().get_node_count_in_group(ACTIVE) >= MAX_PAGES: return
		var at := Transform3D(Basis.looking_at(tangent,up),point+0.017*up)
		if recipe.anchor == "contact_upright": at = Transform3D(Frames.axis(-normal.slide(Vector3.UP)),point)
		if str(recipe.tag) == "fog" and (not terrain or up.y < 0.5): continue
		if recipe.anchor in ["support","boot"] or recipe.tag == "scorch":
			at = Frames.ground(parent,edge if edge.is_finite() else point,Vector3.FORWARD,1.65)
			if not at.origin.is_finite(): continue
		at.basis = at.basis.scaled_local(Vector3.ONE*maxf(0.01,extent))
		_make(parent,recipe,at)

static func carried_light(parent: Node3D, at: Vector3, tint: Color, metres: float, energy: float) -> OmniLight3D:
	if not _near(parent,at,22.0) or parent.get_tree().get_node_count_in_group(LAMPS)>=MAX_LIGHTS: return null
	var lamp := OmniLight3D.new()
	lamp.light_color = tint
	lamp.light_energy = energy
	lamp.omni_range = metres
	lamp.omni_attenuation = 1.45
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = 16.0
	lamp.distance_fade_length = 6.0
	lamp.shadow_enabled = false
	parent.add_child(lamp)
	lamp.global_position = at
	lamp.add_to_group(LAMPS)
	return lamp

static func flash(parent: Node3D, at: Vector3, tint: Color, metres: float, energy: float, seconds: float) -> void:
	var lamp := carried_light(parent,at,tint,metres,energy)
	if lamp == null: return
	var fade := lamp.create_tween()
	fade.tween_property(lamp,"light_energy",0.0,seconds).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	fade.tween_callback(lamp.queue_free)
