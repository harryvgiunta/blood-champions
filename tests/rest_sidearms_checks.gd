extends SceneTree
## Companion to the town replay: inspect both deformed hands, the ENTIRE blade
## (including the quillons), the physical shield grip, and enemy blade pairs.
## Set IRONWOOD_REST_SIDEARM to either catalog ID to isolate its cases.
const Archer = preload("res://scripts/archer.gd")
const Kit = preload("res://scripts/player_state.gd")
const Armor = preload("res://scripts/armor_data.gd")
const HandSamples = preload("res://tests/melee_skin_samples.gd")
const PAIRS := [["sword_short", ""], ["sword_arming", "sword_arming"],
	["sword_makeshift", "dagger_ironwood"], ["sword_short", "sword_makeshift"],
	["dagger_iron", "shield_tower"], ["dagger_ironwood", "shield_buckler"],
	["dagger_throwing", ""], ["hatchet_makeshift", "shield_wood"],
	["throwing_axe", "shield_kite"], ["", "shield_kite"], ["axe_makeshift", "focus_skull"],
	["club_makeshift", "focus_skull_life"], ["dagger_iron", "focus_skull_death"],
	["sword_arming", "focus_tome"], ["club_makeshift", "torch_hand"]]
var failures := 0
var cases := 0
var skin := HandSamples.new()

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func blade(r: Archer, mesh_root: Node3D, arm: int, m: float, label: String) -> void:
	var mesh := mesh_root.get_node("Model") as MeshInstance3D
	var pads := skin.sample(r,mesh_root,"r" if arm == 1 else "l")
	check(pads.x < 0.028 and pads.y < 0.0,label+" unsupported hilt; pad gap/opposition: "+str(pads))
	var j := r.get_joint_positions()
	var side: Vector3 = (j.right_shoulder-j.left_shoulder).slide(Vector3.UP).normalized()
	var centre: Vector3 = (j.left_shoulder+j.right_shoulder)*0.5
	var out := side if arm == 1 else -side
	var axis := -mesh_root.global_basis.z.normalized()
	check(axis.y < -0.23 and axis.dot(out) > 0.04,label+" edge raised or pointing inward: "+str(axis))
	var mate_wrist: Vector3 = j.left_wrist if arm == 1 else j.right_wrist
	var mate_elbow: Vector3 = j.left_elbow if arm == 1 else j.right_elbow
	var mate_lane := maxf(out.dot(mate_wrist-centre),out.dot(mate_elbow-centre))
	var near := INF
	var low := INF
	var high := -INF
	for s in mesh.mesh.get_surface_count():
		var points: PackedVector3Array = mesh.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
		for v in points:
			var p := mesh.to_global(v)
			near = minf(near,out.dot(p-centre))
			low = minf(low,p.y)
			high = maxf(high,p.y)
	# Plane bounds on triangle vertices also hold everywhere on their faces.
	check(near > 0.225*m and near-mate_lane > 0.13*m,label+" guard/heel crossed the body or other bracer: "+str(near))
	check(low-r.global_position.y > 0.09*m and r.head_hitbox_center().y-high > 0.23*m,label+" fails floor/helmet envelope")
	var solid := mesh.mesh.generate_triangle_mesh()
	# Sweep concentric lines through the forearm and shin/thigh envelopes,
	# including neighbouring quillon faces rather than just the blade axis.
	for a in 2:
		var leg: PackedInt32Array = r._legs[a]
		for b in 2:
			check(clear_limb(mesh,solid,r._bone_world(leg[b]).origin,r._bone_world(leg[b+1]).origin,0.095*m),label+" blade against leg")
	check(clear_limb(mesh,solid,r._bone_world(r._arms[arm][1]).origin,r._bone_world(r._arms[arm][2]).origin,0.050*m),label+" quillon against bracer")

func clear_limb(model: Node3D, solid: TriangleMesh, a: Vector3, b: Vector3, radius: float) -> bool:
	var along := a.direction_to(b)
	var across := along.cross(Vector3.FORWARD if absf(along.z)<0.9 else Vector3.UP).normalized()
	for ray in 17:
		var offset := Vector3.ZERO if ray == 16 else across.rotated(along,TAU*float(ray%8)/8.0)*radius*(1.0 if ray<8 else 0.5)
		if not solid.intersect_segment(model.to_local(a+offset),model.to_local(b+offset)).is_empty():
			return false
	return true

## A grip can be perfectly attached and still swing behind the runner or
## fold the wrist back over the bracer. Check the arm through whole strides
## and the rendered face once the physical board has caught up.
func shield_carry(r: Archer, m: float, label: String) -> void:
	var forward := -r.global_basis.z
	var board: Node3D = r.active_shield
	var bar := board.get_node("Visual/GripBar") as MeshInstance3D
	for speed: float in [5.5,8.5,0.0]:
		r.set_locomotion(forward*speed,true)
		var worst_bend := 0.0
		var lead := INF
		for tick in 60:
			r.advance_animation(1.0/60.0)
			var shoulder := r._bone_world(r._arms[0][0]).origin
			var elbow := r._bone_world(r._arms[0][1]).origin
			var wrist := r._bone_world(r._arms[0][2]).origin
			var knuckle := r._bone_world(r._bones.middle_01_l).origin
			worst_bend = maxf(worst_bend,(wrist-elbow).angle_to(knuckle-wrist))
			lead = minf(lead,forward.dot(wrist-shoulder)/m)
		await physics_frame
		await physics_frame
		var pose := label+" "+r._display_clip
		check(lead > 0.04 and worst_bend < deg_to_rad(50.0),pose+" arm trails or folds: "+str(Vector2(lead,rad_to_deg(worst_bend))))
		var face: Vector3 = -board.visible_basis().z
		check(face.dot(forward)>0.3 and face.dot(-r.global_basis.x)>0.45,pose+" not facing forward and out: "+str(face))
		var socket := r._bone_world(r._arms[0][2])*r._sword_grip_left
		check(bar.to_local(socket.origin).length()<0.005 and -socket.basis.z.normalized().dot(bar.global_basis.y.normalized())>0.99,pose+" lost the centre of the bar")

func inspect(r: Archer, main: String, off: String, m: float) -> void:
	var label := "%s/%s %.2f" % [main,off,m]
	check(r._rest_weight > 0.99,label+" never settled")
	if not main.is_empty():
		blade(r,r.active_dagger if r.weapon == "dagger" else r.active_sword,1,m,label+" main")
	var left := r._bone_world(r._arms[0][2])
	var socket := left*r._sword_grip_left
	if off.begins_with("shield_"):
		var board: Node3D = r.active_shield
		check(is_instance_valid(board), label+" missing shield")
		if not is_instance_valid(board): return
		var bar := board.get_node("Visual/GripBar") as MeshInstance3D
		var local := bar.to_local(socket.origin)
		check(board.collision_layer == Archer.Shield.SHIELD_LAYER and bar.is_visible_in_tree(),label+" missing board or blocker")
		check(Vector2(local.x,local.z).length()<0.004 and absf(local.y)<(bar.mesh as CylinderMesh).height*0.5 and board.to_local(socket.origin).z>0.07,label+" misses real rear grip: "+str(local))
		check(absf(socket.basis.z.normalized().dot(bar.global_basis.y.normalized()))>0.99,label+" fingers across handle axis")
	elif off.begins_with("focus_"):
		var focus: Node3D = r.active_focus
		var pad := focus.to_local(left*Vector3(0.029,0.089,0.008))
		if off == "focus_tome":
			check(absf(pad.x)<0.084 and pad.z < -0.085 and pad.z > -0.314 and absf(pad.y+0.01)<0.012,label+" misses book cover")
		else:
			check(absf(pad.distance_to(Vector3(0,0.01,-0.19))-0.080)<0.014 and pad.y<0.0,label+" misses underside of skull")
	elif off == "torch_hand":
		var anchor := r.offhand_anchor()
		check(anchor.basis.y.normalized().dot(-socket.basis.z.normalized())>0.99 and anchor.origin.distance_to(socket.origin)<0.002,label+" torch shaft not inside grasp")
	elif not off.is_empty():
		check(r.weapon == "dual",label+" missing off-hand blade")
		if r.weapon == "dual": blade(r,r.active_off_weapon,0,m,label+" off")
	else:
		check(r._bone_world(r._arms[0][0]).origin.y-left.origin.y > 0.33*m,label+" free wrist still raised")

func run() -> void:
	var filter := OS.get_environment("IRONWOOD_REST_SIDEARM")
	var plate := Armor.SET_IDS.find("plate")
	for m: float in [0.86,1.14]:
		var r := Archer.new()
		r.position = Vector3(2,1.25,-4)
		r.rotation.y = 1.07 if m<1.0 else -1.28
		root.add_child(r)
		r.set_physics_process(false)
		r.set_ground_sampler(func(_p: Vector3) -> float: return 1.25)
		r.set_body_height(m)
		skin.bind(r)
		for pair: Array in PAIRS:
			if not filter.is_empty() and filter not in pair: continue
			var armor := {"head":plate,"hands":plate,"legs":plate}
			var enemy_pair: bool = Kit.ITEMS.get(pair[1],{}).get("category","") == "1h"
			r.apply_loadout(Kit.build_enemy_loadout(pair[0],pair[1],armor) if enemy_pair else Kit.build_loadout(pair[0],pair[1],armor))
			r.set_locomotion(Vector3.ZERO,true)
			for tick in 250: r.advance_animation(1.0/60.0)
			await physics_frame # AnimatableBody3D commits the shield to physics
			await physics_frame
			inspect(r,pair[0],pair[1],m)
			if r.shield_equipped:
				await shield_carry(r,m,pair[1])
			cases += 1
		r.free()
		skin = HandSamples.new()
	check(cases>0,"No sidearm case matched "+filter)
	print("REST_SIDEARMS_REGRESSION cases=",cases," failures=",failures)
	quit(1 if failures else 0)
