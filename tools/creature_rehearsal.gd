extends SceneTree
## Use tools/creature_rehearsal.py. Catalog construction on a real physical
## field; the second World3D consumes serialized constructors and mob states,
## never host nodes. Each take gets a fresh, normally possessed quarry.
const Field = preload("res://tools/creature_rehearsal_field.gd")
const Probe = preload("res://tools/creature_pose_probe.gd")
const Catalog = preload("res://scripts/roguelite/admin_mob_catalog.gd")
const Blood = preload("res://scripts/roguelite/blood_spawn.gd")
const Identity = preload("res://tests/admin_mob_catalog_regression.gd")
const Arrow = preload("res://scripts/arrow.gd")
const SEED := 73193
const LIMIT := 1080
var host: Field
var guest: Field
var viewport: SubViewport
var mob
var replica
var take := {}
var origin_tick := 0
var melee_tick := -1
var arrow_tick := -1
var cast_tick := -10000
var named_tick := -1
var flight_host: Arrow
var flight_copy: Arrow
var spec: Dictionary
var mode: String
var folder: String
var render := true
var capture := true
var seen_bins := {}
var failed := 0
var matrix: Array[Dictionary] = []
var latest_hp := 0.0

func _initialize() -> void: call_deferred("run")

func run() -> void:
	folder = OS.get_environment("IRONWOOD_CREATURE_OUT")
	var sandbox := OS.get_environment("IRONWOOD_CREATURE_PROFILE").replace("\\", "/").simplify_path().to_lower()
	if folder.is_empty() or sandbox.is_empty() or not OS.get_user_data_dir().replace("\\", "/").simplify_path().to_lower().begins_with(sandbox+"/"):
		push_error("Use tools/creature_rehearsal.py (isolated save profile required)"); quit(2); return
	render = DisplayServer.get_name() != "headless"
	root.get_node("PerfOverlay").set_open(false)
	root.get_node("Audio").set_music_muted(true)
	var service := Field.FieldDirector.new()
	var catalog: Array = service.admin_mob_catalog()
	service.free()
	var ids := OS.get_environment("IRONWOOD_CREATURE_IDS").split(",",false)
	var ranks := OS.get_environment("IRONWOOD_CREATURE_RANKS").split(",",false)
	var found := {}; var plan: Array = []
	for entry: Dictionary in catalog:
		if not ids.is_empty() and entry.id not in ids: continue
		for rank in entry.ranks:
			if not ranks.is_empty() and rank not in ranks: continue
			var selected := Catalog.spec_for(entry.id,rank)
			for action in _actions(selected): plan.append([selected,action])
			found[entry.id] = true
	for id in ids:
		if not found.has(id): push_error("Unknown ID/rank selection: " + id); quit(2); return
	if plan.is_empty(): push_error("No catalog cases"); quit(2); return
	for item in plan:
		spec = item[0]; mode = item[1]
		var slug := "%s_%s_%s" % [spec.id,spec.rank,mode]
		take = {"id":spec.id,"rank":spec.rank,"action":mode,"seed":SEED ^ String(spec.id).hash(),
			"samples":{},"events":[],"errors":[],"host_states":[],"guest_states":[]}
		seed(take.seed)
		var bin := "%s_%s_%s_%s_%s" % [spec.kind,spec.species,spec.rank,spec.get("weapon",spec.get("main",spec.get("arm",""))),mode]
		if spec.get("hatchling",false): bin += "_mini"
		capture = render and (not seen_bins.has(bin) or OS.get_environment("IRONWOOD_CREATURE_ALL_IMAGES") == "1")
		take["art_bin"] = bin
		await _field()
		await _exercise()
		await _dismiss()
		if take.errors.is_empty() and capture: seen_bins[bin] = slug
		if not take.errors.is_empty(): failed += 1
		var filename := slug + ".json"
		_save(filename,take)
		matrix.append({"id":spec.id,"rank":spec.rank,"action":mode,"record":filename,"errors":take.errors,"art_bin":bin})
		print("CREATURE_ROW ", slug, " ", take.errors)
	_save("manifest.json",{"physics_hz":60,"rendered":render,"catalog":catalog,"cases":matrix,"art_examples":seen_bins,
		"selected_ids":Array(ids),"selected_ranks":Array(ranks),"failed":failed})
	await root.get_node("Audio").finish_playback()
	print("CREATURE_MATRIX_END cases=%s failed=%s" % [matrix.size(),failed]); quit(1 if failed else 0)

func _actions(s: Dictionary) -> Array:
	if s.get("volatile",false): return ["rupture"]
	if s.get("matriarch",false): return ["litter", "stroke", "bite"]
	if s.has("form"): return ["bite", "stroke"]
	if s.kind == "archer": return ["arrow","cast"] if not str(s.spell).is_empty() else ["arrow"]
	if s.kind in ["flying", "ocular"] or s.species == "abyssal_mortar": return ["cast"]
	if s.kind == "caster": return ["cast", "melee"]
	if s.get("weapon","") == "bow" or str(s.get("main","")).begins_with("bow_"): return ["arrow"]
	if s.kind == "clone" and s.rank == "boss" and s.id == "clone_2_sword_arming": return ["melee","recall"]
	return ["melee"]

func _save(filename: String, data: Dictionary) -> void:
	var f := FileAccess.open(folder.path_join(filename),FileAccess.WRITE)
	if f == null: push_error("Cannot write " + filename); failed += 1; return
	f.store_string(JSON.stringify(data,"\t")); f.close()

func _field() -> void:
	var band = root.get_node("Warband"); band.reset_state()
	var id: int = band.ensure_host_player()
	viewport = SubViewport.new(); viewport.own_world_3d = true; viewport.size = root.size
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	guest = Field.new(); guest._client = true; guest.player_id = id; viewport.add_child(guest)
	host = Field.new(); host.player_id = id; root.add_child(host); current_scene = host
	host.link(guest)
	for _i in 24: await physics_frame
	origin_tick = host.fixed_tick
	melee_tick = -1; arrow_tick = -1; cast_tick = -10000
	named_tick = -1
	flight_host = null; flight_copy = null

func tick() -> int: return host.fixed_tick - origin_tick

func _event(key: String, detail: Variant = null) -> void:
	take.events.append({"tick":tick(),"key":key,"detail":detail})

func _melee(attacker, _amount: float, victim) -> void:
	if victim == host.quarry and attacker == mob: melee_tick = tick(); _event("melee_resolved")

func _fire(event: Dictionary) -> void:
	_event("fire_"+str(event.cue),event)
	if event.cue == "release" and (spec.kind in ["flying", "ocular"] or event.spell == "abyssal_acid" or event.spell == spec.get("spell","")): cast_tick = tick()

func _track_node(node: Node) -> void:
	if not node is Arrow or not node.ability_id.is_empty(): return
	if node.get_viewport() == viewport and not node.authoritative_damage:
		flight_copy = node
		return
	if node.get_viewport() == root and node.shooter == mob and not node.impacted.is_connected(_arrow_impact):
		flight_host = node
		_event("arrow_birth")
		node.impacted.connect(_arrow_impact,CONNECT_ONE_SHOT)

func _arrow_impact(hit: bool, at: Vector3) -> void:
	_event("arrow_impact",{"hit":hit,"at":Probe.xyz(at)})
	if hit and at.distance_to(host.quarry.get_aim_position()) < 1.7: arrow_tick = tick()

func _loading(body) -> bool:
	match mode:
		"arrow": return body.state in ["SHOOT","WINDUP"]
		"melee": return body.state == "WINDUP" or (spec.kind == "clone" and body.state == "STRIKE")
		"cast": return body.state == "CAST" or (spec.species == "abyssal_mortar" and body.state == "WINDUP")
		"bite": return body.state == "BITE"
		"stroke": return body.state == "STROKE"
		"rupture": return body.state == "FUSE"
		"litter": return body.state == "MAW_LOAD"
		"recall": return body.state == "RITE"
	return false

func _frame_camera(field: Field, actor) -> void:
	var target := field.quarry.global_position
	var at: Vector3 = actor.global_position
	var size := clampf(float(spec.height),0.8,3.8)
	var side := (at-target).cross(Vector3.UP).normalized()
	if side.length_squared() < 0.01: side = Vector3.RIGHT
	field.framing = at.lerp(target,0.45) + Vector3.UP * maxf(0.65,size*0.39)
	field.camera_offset = (side*0.93 + (at-target).normalized()*0.26 + Vector3.UP*0.34) * maxf(3.1,maxf(size*2.5,at.distance_to(target)*1.65))

func _snap(beat: String, probe: Probe, field: Field, peer: String) -> void:
	var key := peer + "_" + beat
	var s := probe.sample(); s.tick = tick(); s.quarry_hp = field.quarry.health
	s.quarry_feet = Probe.xyz(field.quarry.global_position)
	s.reach_m = _gap(probe.body,field.quarry)
	if mode == "arrow":
		var shaft := flight_host if peer == "host" else flight_copy
		if is_instance_valid(shaft):
			s.flight = {"at":Probe.xyz(shaft.global_position),"velocity":Probe.xyz(shaft.velocity),
				"flying":shaft.flying,"authority":shaft.authoritative_damage,"age":shaft.age}
	if capture:
		var filename := "%s_%s_%s_%s.jpg" % [spec.id,spec.rank,mode,key]
		var image := field.get_viewport().get_texture().get_image()
		if image == null or image.is_empty() or image.save_jpg(folder.path_join(filename),0.91) != OK:
			take.errors.append("No rendered " + key)
		else: s.jpg = filename
	take.samples[key] = s

func _gap(a: Node3D, b: Node3D) -> float:
	var d := a.global_position - b.global_position; return Vector2(d.x,d.z).length()

func _drive() -> void:
	var toward: Vector3 = mob.global_position - host.quarry.global_position
	var gap := Vector2(toward.x,toward.z).length()
	var direction := Vector2.ZERO
	if host.quarry.downed: return
	# A bow can (and should) give ground. A clone switches off its blade at
	# distance; the opponent closes on foot, never drags either combatant.
	if spec.get("matriarch",false) and mode == "bite":
		var radial := Vector2(toward.x,toward.z).normalized()
		if mob.state.begins_with("MAW_"):
			# Ten actual hatchlings will chase the old lane. Run round the
			# flank instead of pinning their mother's jaw behind them.
			var side: Vector3 = mob.global_basis.x
			var goal: Vector3 = mob.global_position + side * 8.0 + mob.global_basis.z * 3.0
			var to_goal := goal-host.quarry.global_position
			if to_goal.length() > 0.45: direction = Vector2(to_goal.x,to_goal.z).normalized()
		elif mob._brood_spent and mob.state != "BITE":
			# Sidestep the first (nail) stroke, then contest the open jaw
			# at its shoulder. Stop steering when it actually commits.
			var along := 0.82 if gap > 2.15 else -0.12
			direction = (radial*along + radial.orthogonal()*0.52).normalized()
	elif spec.get("matriarch",false) and mob.state in ["MAW_LOAD","MAW_OPEN","MAW_CLOSE"] and gap < 17:
		direction = -Vector2(toward.x,toward.z).normalized()
	elif take.samples.has("host_recover") and gap < 22.0 and not spec.get("volatile",false):
		direction = -Vector2(toward.x,toward.z).normalized()
	elif spec.kind == "clone" and mode == "melee" and gap > 9.0:
		direction = Vector2(toward.x,toward.z).normalized()
	elif mode == "arrow" and (spec.kind == "clone" or (spec.kind == "archer" and spec.rank != "normal")):
		# Clone draws at >11 m; the elite archer breaks contact below 9 m.
		if gap < 16.0 and not _loading(mob): direction = -Vector2(toward.x,toward.z).normalized()
	host.quarry.update_input(direction,mode == "arrow" or (mode == "bite" and spec.get("matriarch",false)))

func _exercise() -> void:
	if not is_instance_valid(host.quarry) or not host.quarry.is_on_floor(): take.errors.append("Possessed quarry not grounded"); return
	var result: Dictionary = host.roguelite.admin_spawn_mob(spec.id,spec.rank,1,1)
	if not result.get("ok",false) or result.get("names",[]).size() != 1:
		take.errors.append("Admin refused: " + str(result)); return
	var label: String = str(result.names[0]); mob = host.subject(label); replica = guest.subject(label)
	if not is_instance_valid(mob) or not is_instance_valid(replica) or not replica.replica:
		take.errors.append("Missing named host/guest practice constructor " + label); return
	for actor in [mob,replica]:
		var mismatch := Identity.mismatch(spec,actor)
		if not mismatch.is_empty(): take.errors.append(mismatch)
	var hp := Probe.new(mob); var gp := Probe.new(replica)
	host.quarry.struck_by.connect(func(attacker):
		if attacker == mob: named_tick = tick())
	if mob.has_signal("attacked"): mob.attacked.connect(_melee)
	if mob.has_signal("fire_stage"): mob.fire_stage.connect(_fire)
	if mob.has_signal("hatchling_born"): mob.hatchling_born.connect(func(_s, at): _event("birth",Probe.xyz(at)))
	node_added.connect(_track_node)
	latest_hp = host.quarry.health
	var last_at: Vector3 = mob.global_position; var last_phase := hp.gait(); var distance := 0.0
	var cycles := 0.0; var measured_m := 0.0; var n := 0; var on_ground := 0
	var native_m := 0.0; var native_expected_m := 0.0
	var previous_host := ""; var previous_guest := ""; var load_tick := -1; var hit_tick := -1
	var guest_load := -1; var guest_hit := -1; var was_snapped := false
	var opening := -1; var timing := -1.0; var min_gap := INF
	var commitment := -1
	var birth_count := 0; var falx; var farthest := 0.0; var returned := false
	var recall_opened := false
	for frame in LIMIT:
		if not is_instance_valid(mob) or not is_instance_valid(replica): break
		_drive(); _frame_camera(host,mob); _frame_camera(guest,replica)
		if render: await RenderingServer.frame_post_draw
		else: await physics_frame
		if not is_instance_valid(mob) or not is_instance_valid(replica): break
		var state := str(mob.state); var gs := str(replica.state); var t := tick()
		if mode == "arrow":
			if not take.samples.has("host_release") and is_instance_valid(flight_host) and flight_host.flying and flight_host.velocity.length() > 1.0:
				_snap("release",hp,host,"host")
			if not take.samples.has("guest_release") and is_instance_valid(flight_copy) and flight_copy.flying and flight_copy.velocity.length() > 1.0:
				_snap("release",gp,guest,"guest")
		var change: Vector3 = mob.global_position - last_at; var step := Vector2(change.x,change.z).length()
		var phase := hp.gait(); var grounded: bool = mob.is_on_floor()
		if grounded: on_ground += 1
		if (grounded or spec.kind == "flying") and step > 0.001 and state in ["IDLE","CHASE","CIRCLE","RETURN","HUNT","CHARGE","APPROACH"]:
			distance += step
			if last_phase >= 0 and phase >= 0 and state == previous_host:
				# A backstep unwinds the stance phase instead of wrapping forward.
				var dphase := absf(wrapf(phase-last_phase,-0.5,0.5))
				cycles += dphase; measured_m += step; n += 1
				var stride := hp.native_stride()
				if stride > 0.0:
					native_m += step; native_expected_m += stride*dphase
		last_phase = phase; last_at = mob.global_position
		var gap := _gap(mob,host.quarry); min_gap = minf(gap,min_gap)
		if state != previous_host: take.host_states.append([t,state]); opening = t
		if gs != previous_guest: take.guest_states.append([t,gs])
		if _loading(mob) and state != previous_host and hit_tick < 0: commitment = t
		if mode == "recall":
			if not recall_opened and distance >= 0.12:
				falx = host.begin_recall(mob)
				recall_opened = is_instance_valid(falx)
			if is_instance_valid(falx) and falx.released and not falx._tracks.is_empty():
				var arm := _falx_offset(falx)
				var away := Vector2(arm.x,arm.z).length()
				if arm.is_finite(): farthest = maxf(away,farthest)
				if arm.is_finite() and falx.age > 1.05 and away < farthest*0.35 and not returned:
					returned = true; _event("falx_return",{"away":away,"maximum":farthest}); _snap("recall",hp,host,"host")
		if _loading(mob) and hit_tick < 0 and (t-opening == 4 or (load_tick < 0 and t-opening >= 1)):
			load_tick = t; _snap("load",hp,host,"host")
		if _loading(replica) and guest_hit < 0 and (guest_load < 0 or gs != previous_guest):
			guest_load = t; _snap("load",gp,guest,"guest")
		var dropped := latest_hp - host.quarry.health
		var own_snap := mob is Blood and bool(mob._snapped) and not was_snapped
		if mob is Blood: was_snapped = mob._snapped and state in ["BITE","STROKE"]
		if dropped > 0.0: _event("quarry_damage",{"hp":host.quarry.health,"paid":dropped,"state":state,"gap":gap})
		var paid := false
		match mode:
			"melee": paid = dropped > 0 and abs(t-melee_tick) <= 1 and melee_tick >= 0
			"arrow": paid = dropped > 0 and abs(t-arrow_tick) <= 1 and arrow_tick >= 0
			"cast": paid = dropped > 0 and abs(t-named_tick) <= 1 and t-cast_tick < 160 and t-melee_tick > 1 and t-arrow_tick > 1 and not _elite_paid()
			"bite", "stroke": paid = own_snap and state == mode.to_upper() and dropped > 0 and mob._melee_contact(host.quarry,mode == "bite")
			"rupture": paid = state == "BURST" and dropped > 0
			"recall": paid = is_instance_valid(falx) and falx._receipts.get(0,{}).has(host.quarry) and dropped > 0
			"litter":
				birth_count = 0
				for e in take.events:
					if e.key == "birth": birth_count += 1
				paid = birth_count == 1 and state == "MAW_OPEN" # deployment, not a simulated wound
		latest_hp = host.quarry.health
		if paid and load_tick >= 0 and hit_tick < 0:
			hit_tick = t; timing = float(hit_tick-load_tick)/60.0
			_snap("contact",hp,host,"host"); take["contact_hp_paid"] = dropped
			if mode == "melee" and mob.get("profile") is Dictionary and gap > float(mob.profile.reach)*1.25+0.15:
				take.errors.append("Melee outside scaled reach")
			_check_clock_and_reach(commitment,hit_tick,gap,hp)
		if hit_tick >= 0 and guest_hit < 0 and guest_load >= 0 and _copy_contact(gs,gp,guest_load,load_tick,hit_tick,t):
			guest_hit = t; _snap("contact",gp,guest,"guest")
		if mode == "recall" and returned and not take.samples.has("guest_recall"):
			for mirrored in guest.roguelite.practice.elite_rites._live.values():
				if mirrored.rite != "returning_falx" or mirrored._tracks.is_empty(): continue
				var arm := _falx_offset(mirrored)
				if mirrored.released and mirrored.age > 1.05 and Vector2(arm.x,arm.z).length() < farthest*0.4:
					_snap("recall",gp,guest,"guest"); break
		if hit_tick >= 0 and t-hit_tick >= 5 and not take.samples.has("host_recover") and _recover(hp) and (mode != "litter" or birth_count == 10) and (mode != "recall" or returned):
			_snap("recover",hp,host,"host")
		if guest_hit >= 0 and t-guest_hit >= 5 and not take.samples.has("guest_recover") and _recover(gp):
			_snap("recover",gp,guest,"guest")
		previous_host = state; previous_guest = gs
		var stationary: bool = spec.species == "abyssal_mortar"
		if take.samples.has("host_recover") and take.samples.has("guest_recover") and (stationary or (distance > 0.10 and cycles > 0.01)): break
		if host.quarry.downed and hit_tick < 0: break
	node_added.disconnect(_track_node)
	if mode == "arrow" and (not take.samples.has("host_release") or not take.samples.has("guest_release")):
		take.errors.append("No live shaft trajectory on host/copy")
	take["motion"] = {"ground_ticks":on_ground,"grounded_gait_m":distance,"cycles":cycles,"paired_distance_m":measured_m,
		"paired_ticks":n,"metres_per_cycle":measured_m/maxf(cycles,0.00001),"min_gap_m":min_gap,"load_sample_to_contact_s":timing}
	if native_m > 0.25:
		take.motion["native_travel_m"] = native_m; take.motion["native_cycles_in_metres"] = native_expected_m
		if absf(native_m-native_expected_m) > maxf(0.08,native_m*0.16):
			take.errors.append("Played gait distance disagrees with scaled native stride")
	if spec.kind == "flying":
		if distance < 0.10 or n < 2 or cycles < 0.01: take.errors.append("Missing freely achieved flight and wingbeat cycle")
	elif spec.species == "abyssal_mortar":
		pass # Stationary bolted siege turret intentionally does not walk.
	elif on_ground < 2 or distance < 0.10 or n < 2 or cycles < 0.01:
		take.errors.append("Missing freely achieved grounded stride")
	if is_instance_valid(mob) and mob is Blood and measured_m > 0.1 and absf(measured_m-cycles*Blood.STRIDE_METRES*mob.body_size) > maxf(0.035,measured_m*0.07):
		take.errors.append("Distance-scaled VAT cadence mismatch")
	for peer in ["host","guest"]: _check_samples(peer)
	if mode == "recall" and (not returned or not take.samples.has("guest_recall")):
		take.errors.append("Returning Falx did not return on both fields")

func _falx_offset(cast) -> Vector3:
	# Dummy rendering has no readable GPU buffer. Use the actual swept
	# chord for the simulation and the visible blade for rendered receipts.
	if render:
		if cast._pieces == null or cast._pieces.visible_instance_count == 0: return Vector3.INF
		return cast._pieces.get_instance_transform(0).origin
	var track = cast._tracks[0]
	return track.sample(cast.age,track.segment(cast.age)) - cast.origin

func _elite_paid() -> bool:
	for cast in host.roguelite.practice.elite_rites._live.values():
		for victims in cast._receipts.values():
			if victims.has(host.quarry): return true
	return false

func _check_clock_and_reach(start: int, end: int, gap: float, probe: Probe) -> void:
	var expected := -1.0
	if mode in ["bite","stroke"]:
		expected = mob._bite_seconds*Blood.SNAP if mode == "bite" else mob._stroke_seconds*mob._stroke.impact
		var tip_reach := 0.0
		var paths: Array = [mob._stroke.upper,mob._stroke.lower] if mode == "bite" else [mob._stroke.edge]
		for path in paths:
			for p: Vector3 in path: tip_reach = maxf(tip_reach,Vector2(p.x,p.z).length())
		var supported := (tip_reach*1.14+0.12)*float(mob.body_size) + 0.5
		take["baked_contact_bound_m"] = supported
		if gap > supported: take.errors.append("Body paid beyond baked contact sweep")
	elif mode == "melee" and mob.get("profile") is Dictionary:
		if str(mob.profile.get("behaviour", "")) == "charger":
			var actual_s := float(end - start) / 60.0
			take["expected_load_to_payment_s"] = float(mob.profile.effective_windup)
			take["actual_load_to_payment_s"] = actual_s
			if start < 0 or actual_s < float(mob.profile.effective_windup) - 3.1/60.0:
				take.errors.append("Commit-to-impact clock disagrees with scaled combat time")
			return
		expected = float(mob.profile.effective_windup) + float(mob.profile.strike)*0.34
	elif mode == "melee" and probe.rig != null:
		take["kit_reach_m"] = probe.rig.melee_reach("right")
		if gap > float(take.kit_reach_m) + 0.46: take.errors.append("Clone paid beyond its held kit")
	elif mode == "rupture": expected = Blood.FUSE_SECONDS
	if expected > 0:
		take["expected_load_to_payment_s"] = expected
		take["actual_load_to_payment_s"] = float(end-start)/60.0
		if start < 0 or absf(take.actual_load_to_payment_s-expected) > 3.1/60.0:
			take.errors.append("Commit-to-impact clock disagrees with scaled combat time")

func _copy_contact(gs: String, gp: Probe, begin: int, start: int, hit: int, now: int) -> bool:
	if mode in ["bite","stroke"]:
		if gs != mode.to_upper(): return false
		var data: Color = gp.body._handle._skin.data
		return data.r == (2.0 if mode == "bite" else 6.0) and data.g >= (Blood.SNAP if mode == "bite" else gp.body._stroke.impact) - 0.025
	if mode == "rupture": return gs == "BURST"
	if mode == "litter": return gs == "MAW_OPEN"
	if mode == "melee" and spec.kind != "clone":
		# Use the copy's reconstructed swing clock, not first sight of the
		# STRIKE state (the authority actually pays at 34% of that window).
		return gs == "STRIKE" and float(gp.body._state_time) >= float(gp.body.profile.strike)*0.34 - 0.001
	# Projectiles have their own flight clock. The guest's *replicated quarry
	# health*, never a local damage callback, marks the copy's arrival.
	if mode in ["arrow","cast","recall"]: return guest.quarry.health <= host.quarry.health + 0.001
	return now-begin >= hit-start and gs in ["STRIKE","RECOVER"]

func _recover(probe: Probe) -> bool:
	var s := str(probe.body.state)
	if mode == "arrow" and spec.kind == "clone":
		# SHOOT covers several draw/loose/retrieve cycles; READY can last
		# less than a brain tick. Observe the actual archer on each peer.
		return probe.rig != null and probe.rig.weapon == "bow" and probe.rig.phase == "RECOVER"
	if mode == "rupture": return s == "BURST" # intentionally no living recovery
	return s in ["RECOVER","CIRCLE","CHASE","READY","RETURN","IDLE","MAW_CLOSE"]

func _check_samples(peer: String) -> void:
	for beat in ["load","contact","recover"]:
		if not take.samples.has(peer+"_"+beat): take.errors.append("Missing " +peer+" "+beat); return
	var a: Dictionary = take.samples[peer+"_load"]; var b: Dictionary = take.samples[peer+"_contact"]
	if a.playing.is_empty() or a.points_m.is_empty(): take.errors.append(peer + ": missing played pose/landmarks"); return
	if spec.has("form"):
		for key in ["jaw_lower","jaw_upper","nail","sole"]:
			if not a.points_m.has(key): take.errors.append(peer+": missing addressed VAT landmark "+key)
	elif mode == "melee" and a.get("shaft_stroke", false):
		var lines: Array[Vector3] = []
		var tips: Array[Vector3] = []
		for pose in [a.body_space_m, b.body_space_m]:
			if not pose.has("blade_base") or not pose.has("blade_tip"):
				take.errors.append(peer+": missing shaft in committed action"); return
			var p: Array = pose.blade_base; var q: Array = pose.blade_tip
			tips.append(Vector3(q[0], q[1], q[2]))
			lines.append(tips.back() - Vector3(p[0], p[1], p[2]))
		if minf(lines[0].length(), lines[1].length()) < 0.2 or tips[1].distance_to(tips[0]) < 0.10:
			take.errors.append(peer+": visible shaft did not travel from chamber to contact")
		elif a.get("sampled_swing", "") in ["diagonal_left", "diagonal_right", "overhead"] and lines[0].angle_to(lines[1]) < 0.12:
			take.errors.append(peer+": shaft translated without swinging")
	elif mode == "melee" or (spec.kind == "native" and mode == "arrow"):
		var expected := str(a.get("expected_native_clip",a.get("expected_hand_clip","")))
		var played := false
		for player in a.playing.values():
			if player.clip == expected and not expected.is_empty(): played = true
		if not played: take.errors.append(peer+": load never sampled the committed swing ("+expected+")")
	if mode == "rupture": return # retired VAT slot; the blast and injury are the contact evidence
	var span := 0.0
	for key in a.body_space_m:
		if b.body_space_m.has(key):
			var x: Array = a.body_space_m[key]; var y: Array = b.body_space_m[key]
			span = maxf(span,Vector3(x[0]-y[0],x[1]-y[1],x[2]-y[2]).length())
	take[peer+"_max_local_motion_m"] = span
	# Pupil dilation and lid peeling deform the skin without translating their
	# hinge origins. Measure those authored rotations/scales as well as travel.
	var turn := 0.0
	var scale_change := 0.0
	for key in a.get("bone_frames", {}):
		if not b.get("bone_frames", {}).has(key): continue
		var x: Array = a.bone_frames[key]
		var y: Array = b.bone_frames[key]
		turn = maxf(turn, Quaternion(x[0], x[1], x[2], x[3]).angle_to(Quaternion(y[0], y[1], y[2], y[3])))
		scale_change = maxf(scale_change, Vector3(x[4] - y[4], x[5] - y[5], x[6] - y[6]).length())
	take[peer+"_max_bone_turn_radians"] = turn
	take[peer+"_max_bone_scale_change"] = scale_change
	if span < 0.003 and turn < 0.035 and scale_change < 0.02:
		take.errors.append(peer+": no anatomical stroke between live samples")

func _dismiss() -> void:
	var clear: Dictionary = host.roguelite.admin_clear_spawned()
	for i in 3: await physics_frame
	take["teardown"] = {"clear":clear,"host_guards":host.guards.size(),"guest_guards":guest.guards.size(),
		"host_field":host.roguelite.practice.rites_open(),"guest_field":guest.roguelite.practice.rites_open(),
		"host_rites":host.roguelite.practice.elite_rites._live.size(),"guest_rites":guest.roguelite.practice.elite_rites._live.size()}
	if take.teardown.host_field or take.teardown.guest_field or take.teardown.host_rites or take.teardown.guest_rites:
		take.errors.append("Dismiss left practice field or casts")
	if not host.guards.is_empty() or not guest.guards.is_empty() or is_instance_valid(mob) or is_instance_valid(replica):
		take.errors.append("Dismiss left practice bodies")
	host.other = null; host.queue_free(); viewport.queue_free(); await process_frame; await process_frame
	mob = null; replica = null
