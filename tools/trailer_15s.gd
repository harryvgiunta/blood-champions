extends SceneTree
## Live 60fps in-engine capture choreographer for the 15-second Blood Champions gameplay trailer.
## Captures 6 choreographed high-octane gameplay shots separated by crisp black curtains so
## `tools/build_trailer_15s.py` can detect exact frame boundaries and cut to the beat of boss_theme.ogg.

const WORLD := "res://scenes/warband_world.tscn"
const Props := preload("res://scripts/roguelite/roguelite_props.gd")
const Director := preload("res://scripts/roguelite/run_director.gd")
const AbilityRules := preload("res://scripts/ability_rules.gd")
const ProcFx := preload("res://scripts/roguelite/proc_fx.gd")
const Body := preload("res://scripts/warband/warband_body.gd")
const ArmorData := preload("res://scripts/armor_data.gd")
const SuperbossFx := preload("res://scripts/roguelite/superboss_fx.gd")

const OUT_DIR := "C:/tmp/ironwood/blood_champions/.runtime/trailer_15s"

var world: Node
var d
var body: Node3D
var cam: Camera3D
var curtain: ColorRect
var curtain_layer: CanvasLayer
var shots_log: Array = []
var draw_idx := 0


func _initialize() -> void:
	call_deferred("_run")


func _step(frames: int = 1) -> void:
	for _i in frames:
		await process_frame
		draw_idx += 1


func _curtain_on(frames: int = 12) -> void:
	curtain.visible = true
	await _step(frames)


func _curtain_off(frames: int = 2) -> void:
	await _step(frames)
	curtain.visible = false


func _aim(pos: Vector3, look_pt: Vector3, fov: float = 56.0, roll_deg: float = 0.0) -> void:
	cam.fov = fov
	cam.global_position = pos
	if pos.distance_squared_to(look_pt) > 0.01:
		cam.look_at(look_pt, Vector3.UP)
	if absf(roll_deg) > 0.01:
		cam.rotate_object_local(Vector3.FORWARD, deg_to_rad(roll_deg))
	cam.make_current()


func _smooth(t: float) -> float:
	var c := clampf(t, 0.0, 1.0)
	return c * c * (3.0 - 2.0 * c)


func _dress_hero(armor_prefix: String, weapon_id: String) -> void:
	var warband = world.get("warband")
	var player_id := int(world.controller.player_of(body))
	d.admin_give_weapon(1, weapon_id)
	if warband != null and player_id > 0:
		for slot in ["head", "chest", "hands", "legs", "feet"]:
			var item_id := "armor_%s_%s" % [armor_prefix, slot]
			warband.grant_gear(player_id, item_id, 1)
			warband.equip_player(player_id, slot, item_id)
	if body.has_method("revive") and not bool(body.alive):
		body.revive()
	body.health = body.max_health
	body.stamina = body.max_stamina
	body._exhausted = false


func _place_hero(pos: Vector3, face_target: Vector3) -> void:
	body.global_position = pos
	body.velocity = Vector3.ZERO
	var flat := face_target - pos
	flat.y = 0.0
	if flat.length_squared() > 0.01:
		var yaw := atan2(-flat.x, -flat.z)
		body.rotation.y = yaw
		if is_instance_valid(body.get("rig")):
			body.rig.rotation.y = 0.0
	if is_instance_valid(body.get("combat")):
		body.combat.aim_point = face_target + Vector3.UP * 1.1


func _cast_hero(ability_id: String, aim_pos: Vector3, mobile_spell: bool = false) -> void:
	var def: Dictionary = AbilityRules.by_id(ability_id)
	if def.is_empty():
		return
	body.stamina = body.max_stamina
	body._exhausted = false
	if is_instance_valid(body.get("combat")):
		body.combat.aim_point = aim_pos + Vector3.UP * 1.0
	var flat := aim_pos - body.global_position
	flat.y = 0.0
	if flat.length_squared() > 0.01:
		body.rotation.y = atan2(-flat.x, -flat.z)
	var runner = body.get("ability_runner")
	if is_instance_valid(runner):
		runner.cancel()
		runner._begin(def, 5, 1.05, 1.0, mobile_spell)


func _ground_pt(stage: Node3D, off: Vector3) -> Vector3:
	var mid: Vector3 = stage.midway_point()
	var pt := mid + off
	if stage.has_method("mob_foot"):
		var rel := Vector2(pt.x - stage.global_position.x, pt.z - stage.global_position.z)
		var foot: Vector3 = stage.mob_foot(rel)
		if foot.is_finite():
			return foot
	return pt


func _find_boss(species: String = "") -> Node3D:
	for mob in d.live_mobs():
		if not is_instance_valid(mob):
			continue
		var spec: Dictionary = d._mob_specs.get((mob as Node).get_instance_id(), {})
		if species.is_empty():
			if bool(spec.get("boss", false)):
				return mob as Node3D
		elif str(mob.get("mob_id")) == species or str(spec.get("species", "")) == species:
			return mob as Node3D
	return null


func _spawn_actor(spec: Dictionary, pos: Vector3) -> Node3D:
	var before: int = d._mobs.size()
	d._spawn_spec(spec, pos)
	if d._mobs.size() > before:
		return d._mobs[d._mobs.size() - 1] as Node3D
	return null


func _hide_ui() -> void:
	var hud_layer := world.get_node_or_null("HudLayer")
	if hud_layer != null:
		hud_layer.visible = false
	var menu_layer := world.get_node_or_null("MenuLayer")
	if menu_layer != null:
		menu_layer.visible = false
	if is_instance_valid(world.roguelite_hud):
		world.roguelite_hud.visible = false
	if is_instance_valid(body) and is_instance_valid(body.get("_label")):
		body._label.layers = 0


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var flow = root.get_node("GameFlow")
	flow.active = false
	flow.world_start = "town"

	# Mute background music so the movie records pure crisp live combat SFX!
	var audio = root.get_node_or_null("Audio")
	if audio != null and audio.has_method("set_music_muted"):
		audio.set_music_muted(true)

	# Fullscreen black curtain to cleanly frame transitions between shots.
	curtain_layer = CanvasLayer.new()
	curtain_layer.layer = 120
	curtain = ColorRect.new()
	curtain.color = Color.BLACK
	curtain.set_anchors_preset(Control.PRESET_FULL_RECT)
	curtain.visible = true
	curtain_layer.add_child(curtain)
	root.add_child(curtain_layer)

	world = (load(WORLD) as PackedScene).instantiate()
	root.add_child(world)
	for _i in 1200:
		if world.controller != null and not world.bodies.is_empty():
			break
		await physics_frame
	d = world.roguelite
	body = world.bodies[0] as Node3D
	Body.god_mode = true

	cam = Camera3D.new()
	cam.name = "TrailerCam"
	cam.near = 0.1
	cam.far = 700.0
	world.add_child(cam)
	cam.make_current()
	_hide_ui()

	d.run_seed = 77742
	d.start_run()
	await _step(6)
	_hide_ui()

	# =========================================================================
	# SHOT 1: THE BRIARWOOD — THE LICH + FIREBALL / FIRE RAY / CHAIN LIGHTNING
	# =========================================================================
	d._enter_level(5, 0, "wilderness", {}, null)
	await _step(10)
	_hide_ui()
	var st1: Node3D = d.stage
	var mid1: Vector3 = st1.midway_point()
	_dress_hero("briarwood", "staff_fire")
	d._free_mobs()
	var lich: Node3D = _spawn_actor({"kind": "forest", "species": "the_lich", "cost": 18.0, "boss": true}, _ground_pt(st1, Vector3(0.0, 0.0, -5.2)))
	var w1: Node3D = _spawn_actor({"kind": "forest", "species": "watcher", "cost": 3.0}, _ground_pt(st1, Vector3(-3.8, 0.0, -3.2)))
	var w2: Node3D = _spawn_actor({"kind": "forest", "species": "watcher", "cost": 3.0}, _ground_pt(st1, Vector3(3.8, 0.0, -3.6)))
	var w3: Node3D = _spawn_actor({"kind": "forest", "species": "archer", "cost": 3.0}, _ground_pt(st1, Vector3(-1.8, 0.0, -6.8)))
	var w4: Node3D = _spawn_actor({"kind": "forest", "species": "stalker", "cost": 3.0, "elite": true, "archetype": "rampaging"}, _ground_pt(st1, Vector3(2.5, 0.0, -1.8)))
	var hero1_pos := _ground_pt(st1, Vector3(-0.6, 0.0, 3.6))
	var lich_pos: Vector3 = lich.global_position if is_instance_valid(lich) else (mid1 + Vector3(0, 0, -5.2))
	_place_hero(hero1_pos, lich_pos)
	var cam1_a := hero1_pos + Vector3(4.6, 2.5, 4.4)
	var cam1_b := hero1_pos + Vector3(-2.4, 2.3, 3.6)
	_aim(cam1_a, lich_pos + Vector3(0.0, 1.35, 0.5), 55.0)
	await _curtain_off(4)
	var s1_start := draw_idx
	var s1_frames := 162 # 2.70s
	for f in s1_frames:
		var t := float(f) / float(s1_frames)
		var focus := lich.global_position if is_instance_valid(lich) else lich_pos
		if f == 6:
			_cast_hero("fireball", focus, false)
		elif f == 34:
			ProcFx.overheat_explosion(st1, focus + Vector3.UP * 1.1, 4.6)
			ProcFx.blast_front(st1, focus + Vector3.UP * 0.2, 5.5, Color(1.0, 0.42, 0.12))
			var pts := []
			for m in [w1, w2, w3, w4]:
				if is_instance_valid(m):
					pts.append((m as Node3D).global_position + Vector3.UP * 1.0)
			ProcFx.chain_web(st1, focus + Vector3.UP * 1.2, pts, Color(0.42, 0.88, 1.0))
			ProcFx.kill_pop(st1, focus + Vector3.UP * 1.2, Color(0.92, 0.12, 0.10), 2.4)
		elif f == 68:
			_cast_hero("fire_ray", focus, true)
		elif f == 104:
			ProcFx.nova_ring(st1, hero1_pos + Vector3.UP * 0.4, Color(1.0, 0.48, 0.10), 10)
			ProcFx.overheat_explosion(st1, focus + Vector3(-1.2, 1.0, 0.8), 3.8)
			ProcFx.gold_glints(st1, focus + Vector3.UP * 1.2, Color(1.0, 0.84, 0.20), 2.6)
		elif f == 132:
			_cast_hero("cinder_lance", focus, false)
		var e := _smooth(t)
		_aim(cam1_a.lerp(cam1_b, e), focus.lerp(hero1_pos, 0.22) + Vector3(0.0, 1.35, 0.0), lerpf(58.0, 50.0, e))
		await _step(1)
	shots_log.append({"id": "01_briarwood_lich", "start_draw": s1_start, "end_draw": draw_idx})
	await _curtain_on(14)

	# =========================================================================
	# SHOT 2: THE DROWNED CAUSEWAY — SURGE WAVE + ROTTEN SEA CAPTAIN
	# =========================================================================
	d._enter_level(10, 1, "drowned_causeway", {}, null)
	await _step(12)
	_hide_ui()
	var st2: Node3D = d.stage
	var mid2: Vector3 = st2.midway_point()
	_dress_hero("causeway", "sword_great")
	d._free_mobs()
	var captain: Node3D = _spawn_actor({"kind": "tideborn", "species": "sea_captain", "cost": 18.0, "boss": true}, _ground_pt(st2, Vector3(0.0, 0.0, -5.0)))
	_spawn_actor({"kind": "tideborn", "species": "anchor_brute", "cost": 4.0}, _ground_pt(st2, Vector3(-5.2, 0.0, -2.0)))
	_spawn_actor({"kind": "tideborn", "species": "fin_stalker", "cost": 3.0}, _ground_pt(st2, Vector3(4.8, 0.0, -1.6)))
	var hero2_pos := _ground_pt(st2, Vector3(0.8, 0.0, 3.2))
	var cap_pos: Vector3 = captain.global_position if is_instance_valid(captain) else (mid2 + Vector3(0, 0, -5.0))
	_place_hero(hero2_pos, cap_pos)
	# Pre-roll the Crashing Surge Wave so it enters right across the causeway as the cut opens!
	if is_instance_valid(st2.twist) and st2.twist.has_method("trigger_surge"):
		st2.twist.trigger_surge(1, 1, 0.05, 3.2)
	if is_instance_valid(captain) and captain.has_method("_begin_captain_spell"):
		captain._begin_captain_spell("broadside", (hero2_pos - cap_pos).normalized())
	await _step(34) # Let wave crest enter view and broadside wind up!
	var cam2_a := mid2 + Vector3(7.2, 3.6, 7.6)
	var cam2_b := mid2 + Vector3(-5.2, 2.9, 7.2)
	_aim(cam2_a, cap_pos + Vector3(0.0, 1.5, 1.0), 58.0)
	await _curtain_off(2)
	var s2_start := draw_idx
	var s2_frames := 162 # 2.70s
	for f in s2_frames:
		var t := float(f) / float(s2_frames)
		var focus := captain.global_position if is_instance_valid(captain) else cap_pos
		if f == 14:
			_cast_hero("spin_slash", focus, false)
			ProcFx.whirl_vortex(st2, body.global_position + Vector3.UP * 0.4, 4.2, Color(0.28, 0.92, 0.88))
		elif f == 52:
			if is_instance_valid(captain) and captain.has_method("_begin_captain_spell"):
				captain._begin_captain_spell("maelstrom", (body.global_position - focus).normalized())
		elif f == 78:
			_cast_hero("ground_breaker", focus, false)
			ProcFx.blast_front(st2, body.global_position + Vector3.UP * 0.25, 5.2, Color(0.22, 0.94, 0.82))
			ProcFx.kill_pop(st2, focus + Vector3.UP * 1.4, Color(0.95, 0.16, 0.14), 2.5)
		elif f == 118:
			_cast_hero("wide_sweep", focus, false)
			ProcFx.splash_gout(st2, focus + Vector3.UP * 0.5, 4.0, Color(0.18, 0.85, 0.95))
		var e := _smooth(t)
		_aim(cam2_a.lerp(cam2_b, e), focus.lerp(body.global_position, 0.30) + Vector3(0.0, 1.35, 0.0), lerpf(60.0, 52.0, e))
		await _step(1)
	shots_log.append({"id": "02_causeway_captain", "start_draw": s2_start, "end_draw": draw_idx})
	await _curtain_on(14)

	# =========================================================================
	# SHOT 3: THE PALE GORGE — GLACIER SOVEREIGN + ICE LANCES & BLACK-ICE BUZZSAW
	# =========================================================================
	d._enter_level(15, 2, "pale_gorge", {}, null)
	await _step(12)
	_hide_ui()
	var st3: Node3D = d.stage
	var mid3: Vector3 = st3.midway_point()
	_dress_hero("gorge", "bow_long")
	d._free_mobs()
	var sov: Node3D = _spawn_actor({"kind": "frostbound", "species": "glacier_sovereign", "cost": 18.0, "boss": true}, _ground_pt(st3, Vector3(0.0, 0.0, -4.5)))
	_spawn_actor({"kind": "frostbound", "species": "frost_valkyrie", "cost": 4.0}, _ground_pt(st3, Vector3(-5.0, 0.0, -3.5)))
	_spawn_actor({"kind": "frostbound", "species": "shard_hound", "cost": 3.0}, _ground_pt(st3, Vector3(4.6, 0.0, -1.8)))
	var hero3_pos := _ground_pt(st3, Vector3(-2.4, 0.0, 5.2))
	var sov_pos: Vector3 = sov.global_position if is_instance_valid(sov) else (mid3 + Vector3(0, 0, -4.5))
	_place_hero(hero3_pos, sov_pos)
	if is_instance_valid(sov) and sov.has_method("_begin_sovereign_spell"):
		sov._begin_sovereign_spell("spears", (hero3_pos - sov_pos).normalized())
	await _step(22)
	var cam3_a := mid3 + Vector3(-8.4, 4.4, 8.8)
	var cam3_b := mid3 + Vector3(7.2, 3.4, 7.8)
	_aim(cam3_a, sov_pos + Vector3(0.0, 1.5, 0.5), 56.0)
	await _curtain_off(2)
	var s3_start := draw_idx
	var s3_frames := 156 # 2.60s
	for f in s3_frames:
		var t := float(f) / float(s3_frames)
		var focus := sov.global_position if is_instance_valid(sov) else sov_pos
		if f == 12:
			_cast_hero("rain_of_ash", focus, false)
		elif f == 44:
			if is_instance_valid(sov) and sov.has_method("_begin_sovereign_spell"):
				sov._begin_sovereign_spell("black_ice", (body.global_position - focus).normalized())
			# Shatter a nearby Frozen Monolith for crisp crystal burst!
			if is_instance_valid(st3.twist) and st3.twist.has_method("monoliths"):
				var monos: Array = st3.twist.monoliths()
				if not monos.is_empty() and is_instance_valid(monos[0]) and monos[0].has_method("take_damage"):
					monos[0].take_damage(9999.0, 1)
		elif f == 78:
			_cast_hero("long_piercing_shot", focus, false)
			ProcFx.spike_ring(st3, focus + Vector3.UP * 0.2, 5.2, Color(0.50, 0.90, 1.0))
			ProcFx.crit_star(st3, focus + Vector3.UP * 1.4, Color(0.85, 0.98, 1.0))
		elif f == 116:
			_cast_hero("triple_fan", focus, false)
			ProcFx.nova_ring(st3, focus + Vector3.UP * 0.5, Color(0.45, 0.88, 1.0), 12)
		var e := _smooth(t)
		_aim(cam3_a.lerp(cam3_b, e), focus.lerp(hero3_pos, 0.25) + Vector3(0.0, 1.3, 0.0), lerpf(58.0, 51.0, e))
		await _step(1)
	shots_log.append({"id": "03_pale_gorge_sovereign", "start_draw": s3_start, "end_draw": draw_idx})
	await _curtain_on(14)

	# =========================================================================
	# SHOT 4: BLACK SANCTUARY — BRIMSTONE RAM + CALDERA SHOCKWAVE & ERUPTIONS
	# =========================================================================
	d._enter_level(20, 3, "sanctuary", {}, null)
	await _step(12)
	_hide_ui()
	var st4: Node3D = d.stage
	var mid4: Vector3 = st4.midway_point()
	_dress_hero("sanctuary", "sword_great")
	d._free_mobs()
	var ram: Node3D = _spawn_actor({"kind": "sanctuary", "species": "brimstone_ram", "cost": 18.0, "boss": true}, _ground_pt(st4, Vector3(0.0, 0.0, -4.2)))
	_spawn_actor({"kind": "sanctuary", "species": "magma_salamander", "cost": 4.0}, _ground_pt(st4, Vector3(-4.8, 0.0, -1.8)))
	_spawn_actor({"kind": "sanctuary", "species": "ash_zealot", "cost": 4.0}, _ground_pt(st4, Vector3(4.8, 0.0, -2.4)))
	var hero4_pos := _ground_pt(st4, Vector3(0.4, 0.0, 3.0))
	var ram_pos: Vector3 = ram.global_position if is_instance_valid(ram) else (mid4 + Vector3(0, 0, -4.2))
	_place_hero(hero4_pos, ram_pos)
	if is_instance_valid(ram) and ram.has_method("_begin_shockwave_cast"):
		ram._begin_shockwave_cast(true)
	await _step(26)
	var cam4_a := mid4 + Vector3(7.8, 2.8, 8.4)
	var cam4_b := mid4 + Vector3(-4.6, 5.4, 8.2)
	_aim(cam4_a, ram_pos + Vector3(0.0, 1.5, 0.6), 58.0)
	await _curtain_off(2)
	var s4_start := draw_idx
	var s4_frames := 156 # 2.60s
	for f in s4_frames:
		var t := float(f) / float(s4_frames)
		var focus := ram.global_position if is_instance_valid(ram) else ram_pos
		if f == 24:
			# Hero leaps dramatically over the fiery Caldera Shockwave!
			body.velocity.y = 8.4
			_cast_hero("executioner", focus, false)
		elif f == 56:
			ProcFx.overheat_explosion(st4, focus + Vector3.UP * 1.1, 5.4)
			ProcFx.blast_front(st4, focus + Vector3.UP * 0.3, 6.5, Color(1.0, 0.34, 0.08))
			if is_instance_valid(ram) and ram.has_method("_begin_eruption_cast"):
				ram._begin_eruption_cast((body.global_position - focus).normalized(), true)
		elif f == 94:
			_cast_hero("spin_slash", focus, false)
			ProcFx.nova_ring(st4, body.global_position + Vector3.UP * 0.5, Color(1.0, 0.45, 0.10), 12)
		elif f == 124:
			ProcFx.overheat_explosion(st4, focus + Vector3(1.8, 1.0, 1.2), 4.2)
		var e := _smooth(t)
		_aim(cam4_a.lerp(cam4_b, e), focus.lerp(body.global_position, 0.28) + Vector3(0.0, 1.5, 0.0), lerpf(60.0, 53.0, e))
		await _step(1)
	shots_log.append({"id": "04_sanctuary_brimstone_ram", "start_draw": s4_start, "end_draw": draw_idx})
	await _curtain_on(14)

	# =========================================================================
	# SHOT 5: THE HOLLOW — TWIN BRANCHING BIOME PORTALS + GILDED TREASURE AMBUSH
	# =========================================================================
	d._enter_level(8, 1, "caves", {}, null)
	await _step(12)
	_hide_ui()
	var st5: Node3D = d.stage
	var mid5: Vector3 = st5.midway_point()
	_dress_hero("hollow", "sword_great")
	d._free_mobs()
	d.queue_clear()
	d._clear_stage_props()
	d.wave_active = false
	d.level_cleared = true
	# Stand 2 glowing branching biome portals facing the camera + centered Risk Shrine + gleaming Gilded Treasure Mound!
	var g_left := _ground_pt(st5, Vector3(-4.4, 0.0, -4.8))
	var g_right := _ground_pt(st5, Vector3(4.4, 0.0, -4.8))
	var g_shrine := _ground_pt(st5, Vector3(0.0, 0.0, -5.2))
	var g_mound := _ground_pt(st5, Vector3(0.0, 0.0, -0.8))
	Props.portal(st5, g_left, "drowned_causeway", "THE DROWNED CAUSEWAY", {
		"biome": "drowned_causeway", "biome_choice": true, "yaw": 0.32,
		"label": "NEXT REALM · DROWNED CAUSEWAY",
		"contract": {"kind": "combat", "biome": "drowned_causeway", "chest": {"payout": "gear", "tier": "rare"}},
	})
	Props.portal(st5, g_right, "pale_gorge", "THE PALE GORGE", {
		"biome": "pale_gorge", "biome_choice": true, "yaw": -0.32,
		"label": "NEXT REALM · THE PALE GORGE",
		"contract": {"kind": "combat", "biome": "pale_gorge", "chest": {"payout": "gear", "tier": "rare"}},
	})
	Props.risk_shrine(st5, g_shrine, {"mult": 3, "tier": "rare", "label": "RISK SHRINE · 3× ENEMIES"})
	var mound: Node3D = Props.chest(st5, g_mound, "treasure_mound", {
		"style": "treasure_mound", "tier": "legendary", "payout": "hoard",
		"optin_boss_trigger": true, "label": "GILDED TREASURE MOUND",
	})
	# Warm golden key light over the Gilded Treasure Mound so it gleams against the dark cavern!
	var hoard_light := OmniLight3D.new()
	hoard_light.light_color = Color(1.0, 0.84, 0.36)
	hoard_light.light_energy = 4.2
	hoard_light.omni_range = 12.0
	st5.add_child(hoard_light)
	hoard_light.global_position = g_mound + Vector3(0.0, 2.8, 1.4)
	var hero5_pos := _ground_pt(st5, Vector3(-0.6, 0.0, 2.8))
	_place_hero(hero5_pos, g_mound)
	var cam5_a := mid5 + Vector3(2.4, 2.5, 6.4)
	var cam5_b := mid5 + Vector3(-2.8, 2.8, 6.8)
	_aim(cam5_a, g_mound.lerp(g_shrine, 0.42) + Vector3(0.0, 1.7, 0.0), 58.0)
	await _curtain_off(3)
	var s5_start := draw_idx
	var s5_frames := 144 # 2.40s
	var ambush_boss: Node3D = null
	for f in s5_frames:
		var t := float(f) / float(s5_frames)
		if f == 46:
			# Poke the bear!! Golden explosion -> Gargoyle ambush erupts out of the treasure mound!
			if is_instance_valid(mound):
				mound.queue_free()
			ProcFx.gold_glints(st5, g_mound + Vector3.UP * 0.8, Color(1.0, 0.84, 0.16), 4.0)
			ProcFx.blast_front(st5, g_mound + Vector3.UP * 0.3, 6.2, Color(1.0, 0.82, 0.18))
			ProcFx.level_pillar(st5, g_mound, Color(1.0, 0.84, 0.18))
			ambush_boss = _spawn_actor({"kind": "devil", "species": "gargoyle", "cost": 18.0, "boss": true}, g_mound)
			_cast_hero("ground_breaker", g_mound, false)
		elif f == 86:
			var tgt := ambush_boss.global_position if is_instance_valid(ambush_boss) else g_mound
			ProcFx.overheat_explosion(st5, tgt + Vector3.UP * 1.1, 4.4)
			ProcFx.gold_glints(st5, tgt + Vector3.UP * 1.2, Color(1.0, 0.84, 0.20), 3.2)
			_cast_hero("wide_sweep", tgt, false)
		var e := _smooth(t)
		var look_t := g_mound.lerp(g_shrine, 0.35) + Vector3(0.0, 1.9, 0.0)
		_aim(cam5_a.lerp(cam5_b, e), look_t, lerpf(60.0, 54.0, e))
		await _step(1)
	shots_log.append({"id": "05_hollow_portals_ambush", "start_draw": s5_start, "end_draw": draw_idx})
	await _curtain_on(14)

	# =========================================================================
	# SHOT 6: LOOP 2 SUPERBOSS INSANITY — 3 GIANT TINTED SUPERBOSSES COLLIDE!!
	# =========================================================================
	d.loop_count = 2
	d._enter_level(25, 4, "sanctuary", {}, null)
	await _step(12)
	_hide_ui()
	var st6: Node3D = d.stage
	var mid6: Vector3 = st6.midway_point()
	_dress_hero("sanctuary", "staff_fire")
	d._free_mobs()
	# Spawn THREE 1.45x GIANT TINTED SUPERBOSSES from 3 DIFFERENT BIOMES in one apocalyptic arena!
	var sb_crimson: Node3D = _spawn_actor({
		"kind": "sanctuary", "species": "brimstone_ram", "cost": 18.0, "boss": true,
		"superboss": SuperbossFx.CRIMSON,
	}, _ground_pt(st6, Vector3(0.0, 0.0, -5.0)))
	var sb_void: Node3D = _spawn_actor({
		"kind": "frostbound", "species": "glacier_sovereign", "cost": 18.0, "boss": true,
		"superboss": SuperbossFx.VOID,
	}, _ground_pt(st6, Vector3(-4.6, 0.0, -3.4)))
	var sb_storm: Node3D = _spawn_actor({
		"kind": "tideborn", "species": "sea_captain", "cost": 18.0, "boss": true,
		"superboss": SuperbossFx.STORM,
	}, _ground_pt(st6, Vector3(4.6, 0.0, -3.4)))
	# Cross-biome chaos escort!
	_spawn_actor({"kind": "frostbound", "species": "shard_hound", "cost": 3.0}, _ground_pt(st6, Vector3(-2.6, 0.0, 0.2)))
	_spawn_actor({"kind": "tideborn", "species": "fin_stalker", "cost": 3.0}, _ground_pt(st6, Vector3(2.8, 0.0, 0.4)))
	var hero6_pos := _ground_pt(st6, Vector3(0.0, 0.0, 3.8))
	_place_hero(hero6_pos, mid6 + Vector3(0.0, 0.0, -4.4))
	# Trigger signature boss attacks across all 3 giant Superbosses!
	if is_instance_valid(sb_crimson) and sb_crimson.has_method("_begin_shockwave_cast"):
		sb_crimson._begin_shockwave_cast(true)
	if is_instance_valid(sb_storm) and sb_storm.has_method("_begin_captain_spell"):
		sb_storm._begin_captain_spell("maelstrom", Vector3(0.0, 0.0, 1.0))
	if is_instance_valid(sb_void) and sb_void.has_method("_begin_sovereign_spell"):
		sb_void._begin_sovereign_spell("spears", Vector3(0.3, 0.0, 1.0).normalized())
	await _step(18)
	# Keep camera cleanly inside the central nave so cathedral pillars never graze the lens!
	var cam6_a := mid6 + Vector3(2.4, 2.7, 8.2)
	var cam6_b := mid6 + Vector3(-2.8, 5.6, 10.6)
	_aim(cam6_a, mid6 + Vector3(0.0, 2.2, -3.4), 60.0)
	await _curtain_off(2)
	var s6_start := draw_idx
	var s6_frames := 210 # 3.50s (trimmed to ~3.00s climax!)
	for f in s6_frames:
		var t := float(f) / float(s6_frames)
		var p_crim := sb_crimson.global_position if is_instance_valid(sb_crimson) else (mid6 + Vector3(0, 0, -5.2))
		var p_void := sb_void.global_position if is_instance_valid(sb_void) else (mid6 + Vector3(-5.8, 0, -3.2))
		var p_strm := sb_storm.global_position if is_instance_valid(sb_storm) else (mid6 + Vector3(5.8, 0, -3.2))
		if f == 12:
			_cast_hero("fire_ray", p_crim, true)
			SuperbossFx.spawn_pulse_vfx(st6, SuperbossFx.STORM, p_strm, [hero6_pos + Vector3(2.4, 0, -1.5), p_strm + Vector3(-2.0, 0, 2.8), mid6 + Vector3(0.8, 0, 0.2)])
		elif f == 44:
			SuperbossFx.spawn_pulse_vfx(st6, SuperbossFx.CRIMSON, p_crim, [hero6_pos])
			ProcFx.chain_web(st6, hero6_pos + Vector3.UP * 1.2, [p_crim + Vector3.UP * 2.0, p_void + Vector3.UP * 2.0, p_strm + Vector3.UP * 2.0], Color(0.45, 0.90, 1.0))
			ProcFx.overheat_explosion(st6, p_crim + Vector3.UP * 1.5, 5.2)
		elif f == 80:
			SuperbossFx.spawn_pulse_vfx(st6, SuperbossFx.VOID, p_void, [hero6_pos + Vector3(-2.5, 0, -1.0)])
			_cast_hero("fireball", p_void, false)
			ProcFx.nova_ring(st6, hero6_pos + Vector3.UP * 0.5, Color(1.0, 0.36, 0.14), 14)
		elif f == 116:
			SuperbossFx.spawn_pulse_vfx(st6, SuperbossFx.STORM, p_strm, [p_crim + Vector3(2.2, 0, 2.0), p_void + Vector3(2.5, 0, 2.2), hero6_pos + Vector3(-1.5, 0, -2.0)])
			SuperbossFx.spawn_pulse_vfx(st6, SuperbossFx.CRIMSON, p_crim, [mid6])
			ProcFx.overheat_explosion(st6, mid6 + Vector3(0.0, 1.3, -2.0), 6.0)
			ProcFx.chain_web(st6, hero6_pos + Vector3.UP * 1.2, [p_void + Vector3.UP * 2.2, p_crim + Vector3.UP * 2.2, p_strm + Vector3.UP * 2.2], Color(0.95, 0.45, 1.0))
		elif f == 154:
			SuperbossFx.spawn_pulse_vfx(st6, SuperbossFx.GILDED, mid6 + Vector3(0, 0, -3.0), [hero6_pos])
			SuperbossFx.spawn_pulse_vfx(st6, SuperbossFx.STORM, p_strm, [mid6 + Vector3(-2.5, 0, 0.5), mid6 + Vector3(2.5, 0, -0.5)])
			ProcFx.blast_front(st6, mid6 + Vector3(0, 0.4, -2.5), 7.5, Color(1.0, 0.22, 0.12))
			_cast_hero("cinder_lance", p_crim, false)
		var e := _smooth(t)
		var cam_p := cam6_a.lerp(cam6_b, e)
		# Subtle dramatic battle tremor on big strikes!
		if (f >= 44 and f < 54) or (f >= 116 and f < 130) or (f >= 154 and f < 168):
			cam_p += Vector3(sin(float(f) * 2.7) * 0.18, cos(float(f) * 3.1) * 0.14, 0.0)
		_aim(cam_p, mid6 + Vector3(0.0, lerpf(1.8, 2.7, e), -3.2), lerpf(62.0, 58.0, e))
		await _step(1)
	shots_log.append({"id": "06_loop2_superbosses", "start_draw": s6_start, "end_draw": draw_idx})
	await _curtain_on(12)

	var mf := FileAccess.open(OUT_DIR + "/manifest.json", FileAccess.WRITE)
	if mf != null:
		mf.store_string(JSON.stringify({"fps": 60, "shots": shots_log, "total_draws": draw_idx}, "\t"))
		mf.close()
	print("TRAILER_CAPTURE_OK draws=%d shots=%d" % [draw_idx, shots_log.size()])
	Body.god_mode = false
	if audio != null and audio.has_method("set_music_muted"):
		audio.set_music_muted(false)
	quit(0)
