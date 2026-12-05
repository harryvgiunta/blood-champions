extends SceneTree
## Standalone CPU-side repro, not a frame-rate benchmark. Drive the island TAB
## handler and the squad guard verb on a real WarbandBody. No save, arena,
## target mob or GPU timing required. Report timings; gate on work, not ms.
const Body = preload("res://scripts/warband/warband_body.gd")
const Squad = preload("res://scripts/warband/squad_drive.gd")
const Director = preload("res://scripts/roguelite/run_director.gd")
const Runner = preload("res://scripts/roguelite/run_player.gd")
const State = preload("res://scripts/player_state.gd")
const Preview = preload("res://scripts/character_preview.gd")
const Looks = preload("res://scripts/warband/warband_looks.gd")
const Sword = preload("res://scripts/sword.gd")
const Perf = preload("res://scripts/perf_probe.gd")
const DT := 1.0 / 60.0

# Godot can log the bad conversion and return an identity quaternion without
# failing the script. Count native errors over the actual solves, not strings
# in an old log. A release engine may compile out that native check.
class RotationErrors extends Logger:
	var count := 0

	func _log_error(function: String, _file: String, _line: int, code: String,
			_rationale: String, _editor: bool, _type: int, _traces: Array[ScriptBacktrace]) -> void:
		if function == "get_quaternion" and code.contains("!is_rotation()"):
			count += 1

var failures := 0
var body := Body.new()
var primitives := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func run() -> void:
	var profile := Looks.profile_for(4)
	preview_first_use(profile)
	body.appearance = profile
	body.authoritative = true
	root.add_child(body)
	body.rig.set_physics_process(false)
	swap_cleaver()
	shield_transition()
	body.free()
	await process_frame # retire the builders' queued parts
	print("WEAPON_SWAP_PACING_REGRESSION failures=", failures)
	quit(1 if failures else 0)

func preview_first_use(profile: Dictionary) -> void:
	var preview := Preview.new()
	root.add_child(preview)
	var kit := State.build_loadout("sword_makeshift", "shield_wood", {})
	var naked_cached := ResourceLoader.has_cached("res://assets/characters/armor/ironwood_naked.glb")
	var start := Time.get_ticks_usec()
	preview.present(profile, kit) # Gear page's first standing portrait
	var first_us := Time.get_ticks_usec() - start
	var first: Node3D = preview.rig
	check(is_instance_valid(first) and preview.rig.shield_equipped and preview.rig.active_sword.is_visible_in_tree(),
		"First preview actually displays the cleaver and board")
	start = Time.get_ticks_usec()
	preview.present(profile, kit)
	print("preview CPU us: first=", first_us, " same=", Time.get_ticks_usec() - start,
		" naked scene already cached before first present=", naked_cached)
	check(preview.rig == first, "An identical portrait refresh must keep its rig")
	preview.free()

func on_part_added(node: Node) -> void:
	if node is MeshInstance3D and node.mesh is PrimitiveMesh and node.get_parent() is Sword and body.rig.is_ancestor_of(node):
		primitives += 1

func swap_cleaver() -> void:
	var director := Director.new()
	var runner := Runner.new()
	runner.bind(body, director, 1, 1, "bow_long", "sword_makeshift")
	director.players[1] = runner
	director._apply_hands(runner, "ranged")
	# Warm both item families. A selector may legitimately populate a lazy
	# cache on first wear; it must not re-forge the same asset every TAB.
	var first_tab := Time.get_ticks_usec()
	director.swap_hands(body)
	print("first TAB to cleaver us=", Time.get_ticks_usec() - first_tab)
	var blade: Node3D = body.rig.active_sword
	check(is_instance_valid(blade) and body.rig.held_main_id == "sword_makeshift" and blade.is_visible_in_tree(),
		"TAB selects the catalog cleaver")
	if is_instance_valid(blade):
		primitives = 0
		node_added.connect(on_part_added)
		var was_enabled := Perf.enabled
		Perf.enabled = true
		for hand in ["bow_long", "sword_makeshift"]:
			var before := primitives
			Perf.restart()
			var start := Time.get_ticks_usec()
			director.swap_hands(body)
			var us := Time.get_ticks_usec() - start
			var solves := 0
			for row in Perf.rows():
				if row.name == "rig.pose":
					solves += int(row.calls)
			print("warm TAB to ", hand, ": us=", us, " pose calls=", solves, " blade primitives built=", primitives - before)
			var shown: Node3D = body.rig.active_bow if hand == "bow_long" else body.rig.active_sword
			check(body.rig.held_main_id == hand and is_instance_valid(shown) and shown.is_visible_in_tree(),
				"TAB really changes the raised hand: " + hand)
		Perf.enabled = was_enabled
		node_added.disconnect(on_part_added)
		check(primitives == 0, "A warmed bow/cleaver round trip constructed %d blade primitives inline" % primitives)
	runner.unbind()
	runner.free()
	director.free()

func shield_transition() -> void:
	var rig = body.rig
	var errors := RotationErrors.new()
	var squad := Squad.new()
	var to_target := Vector3(0.7, 0, -3.0)
	# _fight_watcher aims a blow at the target; _advance can raise the board
	# on the *route* heading during that same swing. Those yaws need not be
	# identical. The player's interrupting block cancels the swing instead.
	var route := to_target.rotated(Vector3.UP, deg_to_rad(3.0))
	OS.add_logger(errors)
	for id in ["shield_buckler", "shield_kite", "shield_tower", "shield_wood"]:
		body.rig.apply_loadout(State.build_loadout("sword_short", id, {}))
		check(rig.shield_equipped and rig.active_shield.variant == rig.shield_variant_for(id), "Wearing " + id)
		rig.advance_animation(0.25)
		# Control: the chosen model height and the variant's scaled visible
		# shell alone shouldn't cause a conversion error, even at pitch.
		var before := errors.count
		body.set_block(true, (to_target + Vector3.UP).normalized())
		check(body.combat.blocking, id + " ordinary guard accepted")
		rig.advance_animation(DT)
		body.set_block(false, Vector3.ZERO)
		rig.advance_animation(0.25)
		check(errors.count == before, id + " ordinary pitched guard produced a rotation error")
		body.combat.set_aim(body.global_position + to_target + Vector3.UP)
		check(body.combat.begin_melee(), id + " starts a real one-hand swing")
		rig.advance_animation(DT)
		before = errors.count
		squad._advance(body, body.global_position + route, {}, 1.0, true)
		check(body.combat.blocking, id + " squad raised the board on approach")
		# Do not set a bone, scale or target basis. Sample inside the live fade,
		# before its early-out. All basis axes can be unit length yet skewed.
		rig.advance_animation(DT)
		var board: Basis = rig._board_target.basis
		var skew := absf(board.x.dot(board.z))
		var proper := board.is_equal_approx(board.orthonormalized()) and board.determinant() > 0.0
		print(id, " guard: height=", rig.body_scale(), " abs(x.z)=", skew,
			" det=", board.determinant(), " native errors=", errors.count - before)
		check(proper and errors.count == before, id + " moving guard must have a proper shield rotation and no native error")
		body.combat.stop()
		rig.advance_animation(rig.melee_seconds("right")) # let the cancelled hand's recovery expire
	OS.remove_logger(errors)
