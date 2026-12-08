extends SceneTree
## python tools/run_tests.py --only rest_longarms_checks
## Observe the shipped socket assignment, mesh and deformed Ranger hands.
## Never inject rest weight or call the pose helper from the test.

const Archer = preload("res://scripts/archer.gd")
const Kit = preload("res://scripts/player_state.gd")
const Looks = preload("res://scripts/warband/warband_looks.gd")
const Staff = preload("res://scripts/staff.gd")
const HandSamples = preload("res://tests/melee_skin_samples.gd")
const ITEMS := ["sword_great", "branch_heavy", "javelin_iron", "staff_fire", "staff_bone"]
var failures := 0
var samples := 0
var worst_gap := 0.0
var lowest := INF
var skin := HandSamples.new()

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func sample(r: Archer, item: String, weight: float, height: float) -> void:
	samples += 1
	var staff := r._staff_shown()
	var held := r.active_staff if staff else r.active_sword
	var label := "%s height=%.2f weight=%.3f" % [item,height,weight]
	var right := r._bone_world(r._arms[1][2])
	var left := r._bone_world(r._arms[0][2])
	var main := held.to_local(right*r._sword_grip.origin)
	var other := held.to_local(left*r._sword_grip_left.origin)
	var expected: float = -r.STAFF_SUPPORT_SPAN if staff else r._rear_grip_depth()
	var shaft := -held.global_basis.z.normalized()
	check(held.is_visible_in_tree(),label+" prop hidden")
	check(Vector2(other.x,other.y).length() < 0.003,label+" support beside shaft: "+str(other))
	check(absf((other.z-main.z)-expected) < 0.013,label+" support at wrong station: "+str(other-main))
	for socket: Transform3D in [right*r._sword_grip,left*r._sword_grip_left]:
		check(-socket.basis.z.normalized().dot(shaft) > 0.99,label+" grasp across shaft")
	if staff:
		var nominal := float(r.STAFF_DATA[r.staff_index].length)*0.5+0.25
		check(absf(main.z+nominal)<0.003,label+" grounded visual slid through palms: "+str(main.z))
		check(other.z < main.z and other.z > Staff.SHAFT_START-float(r.STAFF_DATA[r.staff_index].length),label+" guide off the wood")
	var mesh := held.get_node("Model") as MeshInstance3D
	var bottom := INF
	for i in mesh.mesh.get_surface_count():
		var points: PackedVector3Array = mesh.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
		for p in points:
			bottom = minf(bottom,(mesh.global_transform*p).y-r.global_position.y)
	lowest = minf(lowest,bottom)
	check(bottom>0.055*height,label+" mesh lies on ground: "+str(bottom))
	var heel_z := Staff.SHAFT_START if staff else mesh.get_aabb().end.z
	var heel := held.to_global(Vector3(0,0,heel_z))
	var head := r.get_blade_tip("right")
	var face := r.head_hitbox_center()
	check(Geometry3D.get_closest_point_to_segment(face,heel,head).distance_to(face)>0.20*height,label+" shaft through head")
	for side in 2:
		var hip := r._bone_world(r._legs[side][0]).origin
		var knee := r._bone_world(r._legs[side][1]).origin
		var leg := Geometry3D.get_closest_points_between_segments(heel,head,hip,knee)
		check(leg[0].distance_to(leg[1])>0.096*height,label+" shaft through thigh "+str(side))
	if weight < 0.999:
		return
	for side in 2:
		var hand := right if side == 1 else left
		var shoulder := r._bone_world(r._arms[side][0]).origin
		var elbow := r._bone_world(r._arms[side][1]).origin
		var drop := Vector2(shoulder.y-elbow.y,shoulder.y-hand.origin.y)/height
		check(drop.x>0.13 and drop.y>0.18,"%s arm %d raised like a guard: elbow/wrist drop %s" % [label,side,drop])
		var reach := shoulder.distance_to(elbow)+elbow.distance_to(hand.origin)
		check(shoulder.distance_to(hand.origin)<0.95*reach,label+" locked elbow")
		var touch := skin.sample(r,held,"r" if side == 1 else "l")
		worst_gap = maxf(worst_gap,touch.x)
		check(touch.x<0.028 and touch.y<0.0,label+" finger pads not opposed on material: "+str(touch))
	if staff or item == "javelin_iron":
		check(shaft.y>0.83,label+" tall implement not upright")
	else:
		check(shaft.y < -0.38 and head.y<right.origin.y-0.35*height,label+" point still presented at guard")

func run() -> void:
	for height: float in [0.86,1.14]:
		var r := Archer.new()
		r.appearance = Looks.profile_for(1 if height < 1.0 else 14)
		r.position = Vector3(4,2,-6)
		r.rotation.y = 1.17 if height < 1.0 else -2.14
		root.add_child(r)
		r.set_physics_process(false)
		r.set_body_height(height)
		skin = HandSamples.new()
		skin.bind(r)
		for item: String in ITEMS:
			r.apply_loadout(Kit.build_loadout(item,"",{}))
			r.set_locomotion(-r.global_basis.z*2.0,true)
			for i in 20:
				r.advance_animation(1.0/30.0)
			r.set_locomotion(Vector3.ZERO,true)
			var middle := false
			var settled := 0
			for i in 240:
				r.advance_animation(1.0/30.0)
				var w: float = r._rest_weight
				if w < 0.20:
					continue
				middle = middle or (w>0.25 and w<0.75)
				if w < 0.999 or settled%9 == 0:
					sample(r,item,w,height)
				if w >= 0.999:
					settled += 1
				if settled >= 30:
					break
			check(middle and settled>=30,item+" did not pass through midweight and sustain full rest")
		r.free()
	print("REST_LONGARMS_REGRESSION samples=%d failures=%d min_mesh_floor=%.3f max_pad_gap=%.4f" % [samples,failures,lowest,worst_gap])
	quit(int(failures != 0))
