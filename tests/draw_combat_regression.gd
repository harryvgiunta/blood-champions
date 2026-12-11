extends SceneTree
## Explicit Combat draws also serve AI; the player controller owns held-button
## full-charge release. These cases exercise manual release fractions directly.

const Archer = preload("res://scripts/archer.gd")
const Combat = preload("res://scripts/combat.gd")
const State = preload("res://scripts/player_state.gd")
const Body = preload("res://scripts/warband/warband_body.gd")
var failures := 0
var checks := 0
var charges: Array[float] = []
var directions: Array[Vector3] = []
var origins: Array[Vector3] = []
var speeds: Array[float] = []
var rig
var combat

class ContactMarker extends CharacterBody3D:
	var alive := true
	var hits := 0
	var health := 500.0

	func _ready() -> void:
		collision_layer = 2
		collision_mask = 0
		var shape := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = 0.09
		shape.shape = sphere
		add_child(shape)

	func get_aim_position() -> Vector3:
		return global_position

	func take_damage(amount: float, _source: int, _headshot: bool) -> void:
		health -= amount
		hits += 1

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)

func advance(seconds: float) -> void:
	var remaining := seconds
	while remaining > 0.000001:
		var delta := minf(0.01, remaining)
		rig.advance_animation(delta)
		combat.advance(delta)
		remaining -= delta

## Mark the midpoint of a dry stroke with a small real collider and put its
## twin at the exact same bearing, below the swept steel. A fan centred on the
## actor would hit both; a second clip event would count the first one twice.
func check_measured_contacts(holder: Node3D) -> void:
	combat.set_aim(Vector3(0,1.2,-10))
	for item: String in ["sword_makeshift", "sword_great"]:
		rig.apply_loadout(State.build_loadout(item, "", {}))
		advance(1.25)
		var variant := "hewing_cut" if item == "sword_great" else "rising_return"
		check(combat.begin_melee("right",variant),"The authority accepts %s" % variant)
		var duration: float = rig.melee_seconds("right")
		advance(duration*0.50)
		var base: Vector3 = rig.get_blade_base()
		var at := base.lerp(rig.get_blade_tip(),0.68)
		advance(duration)
		var on_edge := ContactMarker.new()
		var below := ContactMarker.new()
		on_edge.position = at
		below.position = Vector3(at.x,0.12,at.z)
		holder.add_child(on_edge)
		holder.add_child(below)
		await physics_frame
		await physics_frame
		check(combat.begin_melee("right",variant),"%s can be deliberately repeated" % variant)
		advance(duration*0.26)
		check(on_edge.hits == 0,"The chamber has no damage")
		advance(duration)
		check(on_edge.hits == 1 and below.hits == 0,
			"%s sweeps the marked steel once; the collider below it is missed (%d/%d)" % [variant,on_edge.hits,below.hits])
		check(combat.begin_melee("right",variant),"Begin the guard interrupt")
		advance(duration*0.15)
		check(combat.start_block(Vector3.FORWARD,true) and not rig.is_melee(),"Guard takes the hands during the load")
		advance(duration)
		combat.stop_block()
		check(on_edge.hits == 1,"The cancelled stroke cannot spend a future hit")
		combat.damage_enabled = false
		check(combat.begin_melee("right",variant),"The same stroke can play presentation only")
		advance(duration+0.1)
		check(on_edge.hits == 1,"Replica steel cannot deal damage")
		combat.damage_enabled = true
		on_edge.free()
		below.free()

func check_shortsword_height(holder: Node3D) -> void:
	rig.apply_loadout(State.build_loadout("sword_short", "", {}))
	advance(1.25)
	var feet: Vector3 = rig.global_position
	var low := ContactMarker.new()
	low.position = feet + Vector3(0.04, 0.22, -1.1)
	holder.add_child(low)
	await physics_frame
	await physics_frame
	var distant := feet + Vector3(0, 1.25, -20)
	combat.set_aim(distant)
	check(combat.begin_melee("right", "diagonal_right"), "A shortsword starts over a shin-high target")
	advance(0.06)
	var packed: Array = rig.pack_animation_state(rig.get_animation_state())
	var pose: Vector3 = Archer.unpack_animation_state(packed).aim
	check(combat.aim_point == distant and absf(pose.y - low.position.y) < 0.001 \
			and absf(pose.x - feet.x) < 0.001 and absf(pose.z - low.position.z) < 0.01,
		"A far reticle stays put; the packed cut lowers without turning toward the off-centre body")
	var away := feet + Vector3(10, 1.25, -1)
	combat.set_aim(away)
	check(rig.get_animation_state().aim == away, "Turning away drops the old target height")
	combat.set_aim(distant)
	check(rig.get_animation_state().aim == distant, "Returning to that bearing does not reacquire mid-cut")
	advance(1.25)
	var ceiling := low.position + Vector3.UP * 0.09
	combat.set_aim(ceiling)
	check(combat.begin_melee("right", "diagonal_left"), "A close reticle can place the return cut")
	check(absf(rig.get_animation_state().aim.y - low.position.y) < 0.001 and combat.aim_point == ceiling,
		"A reticle on the target's ceiling presents the return through its centre")
	advance(1.25)
	var wall := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.6, 1.5, 0.1)
	collider.shape = box
	wall.add_child(collider)
	wall.position = feet + Vector3(0, 0.75, -0.6)
	holder.add_child(wall)
	await physics_frame
	await physics_frame
	combat.set_aim(distant)
	check(combat.begin_melee("right", "diagonal_right") and rig.get_animation_state().aim == distant,
		"A wall in front of the small body keeps the cut on the neutral reticle")
	wall.free()
	low.free()

func run() -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	var player := Body.new()
	player.authoritative = true
	holder.add_child(player)
	player.configure(1, "Archer", Vector3.ZERO)
	player.ability.roll_sample = func(): return 1.0
	# This rehearsal isolates draw/contact clocks rather than exhaustion.
	player.max_stamina = 100000.0
	player.stamina = player.max_stamina
	rig = player.rig
	rig.set_physics_process(false)
	combat = player.combat
	combat.target_mask = 2
	combat.set_aim(Vector3(0, 1.7, -20))
	combat.shot.connect(func(origin, direction, speed, charge):
		charges.append(charge)
		directions.append(direction)
		origins.append(origin)
		speeds.append(speed))
	combat.set_motion(Vector3.ZERO, false, true)
	for bow in 3:
		for fraction in [0.0, 0.25, 0.5, 1.0]:
			advance(1.24)
			rig.set_bow(bow)
			var before := charges.size()
			check(combat.begin_draw(), "Ready bow accepts a held draw")
			advance(rig.charge_seconds() * fraction)
			check(absf(rig.draw_amount - fraction) < 0.0001, "Charge bar follows the weapon's effective draw duration, including the raise")
			check(charges.size() == before, "An explicit draw without a held player trigger waits for its caller")
			combat.release_draw()
			check(charges.size() == before + 1, "One mouse release emits one arrow")
			check(absf(charges[-1] - fraction) < 0.0001, "Damage multiplier equals actual draw fraction")
			var expected: float = [35.0, 38.0, 60.0][bow] * fraction
			check(absf(Combat.damage_for(bow, charges[-1]) - expected) < 0.001, "Released damage scales linearly from zero to full damage")
			var expected_speed: float = float(Archer.BOW_DATA[bow].speed) * lerpf(0.45,1.0,charges[-1])
			check(absf(speeds[-1] - expected_speed) < 0.001, "Arrow launch speed scales with the bow and charge")
			combat.release_draw()
			check(charges.size() == before + 1, "Repeated release cannot duplicate a shot")
			check(not combat.begin_draw() and not rig.active_bow.nocked_arrow.visible, "Every release spends the arrow and requires re-nocking, even at zero charge")
	check(Combat.damage_for(1,-1.0) == 0.0 and Combat.damage_for(1,2.0) == 38.0, "Damage multiplier clamps to zero through one")
	check(is_equal_approx(float(Archer.BOW_DATA[0].speed),66.0) and is_equal_approx(float(Archer.BOW_DATA[1].speed),84.0) and is_equal_approx(float(Archer.BOW_DATA[2].speed),102.0), "Bow arrows launch at 66/84/102 m/s")
	for mode in 3:
		advance(1.24)
		rig.set_bow(2)
		var motion := Vector3.ZERO if mode == 0 else Vector3(5 if mode == 1 else 8,0,0)
		combat.set_motion(motion,mode == 2,true)
		check(combat.begin_draw(), "Nocked bow can start drawing in every movement mode")
		advance(rig.charge_seconds() * 0.5)
		combat.release_draw()
		check(absf(charges[-1] - 0.5) < 0.0001, "Half a longbow draw gives 50% damage even while moving")
		advance(rig.release_seconds() + 0.01)
		check(rig.phase == "RECOVER" and not combat.begin_draw(), "Next draw cannot interrupt the arrow retrieval animation")
		advance(rig.recover_seconds() - 0.02)
		check(not combat.can_draw(), "Bow remains unavailable until re-nocking finishes")
		advance(0.01)
		check(combat.can_draw() and rig.active_bow.nocked_arrow.visible, "Bow is ready at the animation boundary without an additional movement cooldown")
		print("BOW_RECOVERY movement=",combat.movement_mode," seconds=",rig.release_seconds()+rig.recover_seconds()," charge=",charges[-1])
	combat.set_motion(Vector3.ZERO,false,true)
	advance(1.24)
	rig.set_bow(1)
	combat.begin_draw()
	advance(0.8)
	combat.set_aim(Vector3(-8,1.7,-20))
	var left: Vector3 = rig.active_bow.get_arrow_direction()
	var before := charges.size()
	combat.set_aim(Vector3(8,1.7,-20))
	advance(2.0)
	check(left.dot(rig.active_bow.get_arrow_direction()) < 0.90, "Aim follows pointer changes while holding")
	check(charges.size() == before and rig.phase == "HOLDING", "An explicit AI draw can remain held until its caller releases")
	var fixed_point: Vector3 = combat.aim_point
	advance(2.0)
	check(combat.aim_point == fixed_point, "No entity tracking or automatic target lock")
	combat.release_draw()
	check(charges.size() == before + 1 and directions[-1].x > 0.25, "Release uses the latest aim, not the initial click")
	check(directions[-1].dot((fixed_point-origins[-1]).normalized())>0.99999,"Released arrow follows the actual aim line without gravity compensation")
	advance(0.5)
	rig.set_bow(2)
	combat.stop()
	rig.set_weapon("sword")
	advance(0.2)
	rig.set_weapon("bow")
	check(not combat.begin_draw(), "Cancellation and equipment swaps cannot skip arrow retrieval")
	advance(0.53)
	check(combat.can_draw(), "Equipment swaps preserve recovery progress rather than restarting it")
	combat.begin_draw()
	advance(0.6)
	var held_fraction: float = rig.draw_amount
	rig.set_bow(0)
	rig.set_armor(2)
	check(rig.phase == "DRAWING" and is_equal_approx(rig.draw_amount,held_fraction), "Cover-intent cancellation does not change ordinary mid-draw equipment behavior")
	combat.stop()
	combat.release_draw()
	check(charges.size() == before + 1, "Cancel does not fire a charged shot")
	check(combat.can_draw(), "Canceling an unshot arrow does not invent a cooldown")
	combat.begin_draw()
	combat.release_draw()
	advance(0.1)
	rig.set_roll(0.5, Vector3.FORWARD)
	combat.stop()
	check(not combat.begin_draw(), "Rolling cannot bypass arrow recovery")
	rig.set_roll(-1.0, Vector3.FORWARD)
	advance(1.13)
	check(combat.can_draw(), "Recovery finishes normally after a roll")
	combat.begin_draw()
	combat.release_draw()
	rig.advance_animation(1.23)
	combat.advance(1.23)
	check(combat.can_draw(), "A long frame carries release time into recovery without extra delay")
	# Magical Nock takes the nock, not the draw. The string is still pulled at the
	# bow's own clock, but nothing visits the quiver: the next shaft is on the
	# string as the shot settles, the drawing hand stays on the string, and the
	# bow is ready to draw again a settle later. A plain bow keeps the retrieval.
	advance(1.55)
	rig.set_bow(2)
	var full_draw: float = rig.charge_seconds()
	rig.bow_no_nock = true
	check(is_equal_approx(rig.charge_seconds(), full_draw), "Magical Nock does not change the bow's draw speed")
	check(combat.begin_draw(), "a Magical Nock bow draws on the press")
	advance(full_draw * 0.5)
	check(rig.phase == "DRAWING" and absf(rig.draw_amount-0.5) < 0.001, "the string is pulled at its own speed (%.2f)" % rig.draw_amount)
	combat.release_draw()
	advance(rig.release_seconds() + rig.recover_seconds() * 0.55)
	check(rig.phase == "RECOVER", "the shot settles on the bow's own short settle")
	check(rig.active_bow.nocked_arrow.visible, "the next shaft is back on the string at once")
	var quiver_top: Vector3 = rig._quiver.to_global(Vector3(0,0.29,0))
	var string_hand: Vector3 = rig.string_hand.global_position
	var on_string := string_hand.distance_to(rig.active_bow.get_nock_position())
	var on_quiver := string_hand.distance_to(quiver_top)
	check(on_quiver > 0.30, "the drawing hand never reaches the quiver (%.3f m)" % on_quiver)
	check(on_string > 0.10, "and the nock is not played by hand (%.3f m)" % on_string)
	advance(rig.recover_seconds())
	check(combat.can_draw(), "and the next draw is open a settle later")
	rig.bow_no_nock = false
	check(is_equal_approx(rig.charge_seconds(), full_draw), "removing Magical Nock keeps the same draw clock")
	check(combat.begin_draw(), "the same bow without the row draws again")
	advance(full_draw * 0.5)
	combat.release_draw()
	advance(rig.release_seconds() + rig.recover_seconds() * 0.42)
	check(rig.phase == "RECOVER" and not rig.active_bow.nocked_arrow.visible, "a plain bow spends the shaft and fetches another")
	quiver_top = rig._quiver.to_global(Vector3(0,0.29,0))
	string_hand = rig.string_hand.global_position
	on_quiver = string_hand.distance_to(quiver_top)
	on_string = string_hand.distance_to(rig.active_bow.get_nock_position())
	check(on_quiver < 0.10, "and the authored hand is in the quiver at the same beat (%.3f m)" % on_quiver)
	check(on_string > 0.30, "with the string bare (%.3f m)" % on_string)
	await check_measured_contacts(holder)
	await check_shortsword_height(holder)
	holder.queue_free()
	await process_frame
	print("DRAW_COMBAT_REGRESSION checks=",checks," failures=",failures)
	quit(0 if failures == 0 else 1)
