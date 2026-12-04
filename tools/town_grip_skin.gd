extends RefCounted
## Skin the *visible* naked arms asset from this running package. A projected X
## and a negative wrist-order alone aren't a collision. Count left skin triangles
## whose edges actually enter the right skin (and vice versa) in the same pose.
## No collision capsules, assumed forearm radius or private IK target is used.
static func sample(rig) -> Dictionary:
	var hands := rig.find_child("Armor_Naked_Hands", true, false) as MeshInstance3D
	if not hands or not hands.is_visible_in_tree() or not hands.skin:
		push_error("Missing visible bare skin")
		return {}
	var sk := rig.skeleton as Skeleton3D
	var skin := hands.skin
	var tf: Array[Transform3D] = []
	var rest_tf: Array[Transform3D] = []
	var labels := PackedStringArray()
	for i in skin.get_bind_count():
		var name := str(skin.get_bind_name(i))
		var bone := sk.find_bone(name)
		if bone < 0:
			push_error("Missing skin bind: " + name)
			return {}
		tf.append(sk.global_transform * sk.get_bone_global_pose(bone) * skin.get_bind_pose(i))
		rest_tf.append(sk.global_transform * sk.get_bone_global_rest(bone) * skin.get_bind_pose(i))
		labels.append(name)
	var faces := [PackedVector3Array(), PackedVector3Array()]
	var regions := [PackedStringArray(), PackedStringArray()]
	var tip_edges := PackedFloat32Array()
	var grasp := {}
	# Some cuff triangles' strongest bind is spine_03 on EITHER arm. Identify
	# their physical side in bind pose, not by guessing unsuffixed names are right.
	var arm_l := sk.global_transform * sk.get_bone_global_rest(sk.find_bone("upperarm_l")).origin
	var arm_r := sk.global_transform * sk.get_bone_global_rest(sk.find_bone("upperarm_r")).origin
	var forged: bool = rig.weapon == "sword" and not rig.staff_active and rig.sword_index == 2 and rig.active_sword.visible
	for surface in hands.mesh.get_surface_count():
		var a := hands.mesh.surface_get_arrays(surface)
		var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		var joints: PackedInt32Array = a[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
		var stride := joints.size() / verts.size()
		var posed := PackedVector3Array()
		var rest := PackedVector3Array()
		var names := PackedStringArray()
		for v in verts.size():
			var point := Vector3.ZERO
			var neutral := Vector3.ZERO
			var strongest := -1.0
			var name := ""
			for k in stride:
				var slot := v * stride + k
				var w := weights[slot]
				if w <= 0: continue
				var j := joints[slot]
				point += (tf[j] * verts[v]) * w
				neutral += (rest_tf[j] * verts[v]) * w
				if w > strongest:
					strongest = w
					name = labels[j]
			names.append(name)
			posed.append(point)
			rest.append(neutral)
			if forged and ("_03_" in name or name.begins_with("thumb_")):
				# Signed radial distance to the *leather* (not the centreline),
				# only over the actual z-span of the 31 cm greatsword grip.
				var p: Vector3 = rig.active_sword.to_local(point)
				if p.z >= -0.04 and p.z <= 0.27:
					var gap := Vector2(p.x, p.y).length() - 0.028
					var key := name.get_slice("_", 0) + name.right(2)
					grasp[key] = minf(grasp.get(key, INF), gap)
		for i in range(0, idx.size(), 3):
			var first := names[idx[i]]
			var centre := (rest[idx[i]] + rest[idx[i+1]] + rest[idx[i+2]]) / 3.0
			var side := 0 if centre.distance_squared_to(arm_l) < centre.distance_squared_to(arm_r) else 1
			regions[side].append(first)
			for k in 3:
				var v := idx[i + k]
				faces[side].append(posed[v])
				var next := idx[i + (k + 1) % 3]
				if "_03_" in names[v] or "thumb_" in names[v]:
					var length := rest[v].distance_to(rest[next])
					if length > 0.002:
						tip_edges.append(posed[v].distance_to(posed[next]) / length)
	var hits := [0, 0]
	var counts := [0, 0]
	var sites := {}
	for side in 2:
		var other := TriangleMesh.new()
		if not other.create_from_faces(faces[1-side]):
			push_error("No opposite skin triangles")
			return {}
		var points: PackedVector3Array = faces[side]
		counts[side] = points.size() / 3
		for t in range(0, points.size(), 3):
			for k in 3:
				var impact := other.intersect_segment(points[t+k], points[t+(k+1)%3])
				if not impact.is_empty():
					var who := str(regions[side][t/3]) + ":" + str(regions[1-side][impact.face_index])
					sites[who] = sites.get(who, 0) + 1
					hits[side] += 1
					break
	if tip_edges.is_empty():
		push_error("No skinned fingertips")
		return {}
	tip_edges.sort()
	return {"tris_lr": counts, "piercing_tris_lr": hits, "piercing_regions": sites,
		"fingertip_edge_ratio_p01": tip_edges[floori(0.01 * tip_edges.size())],
		"fingertip_edge_ratio_p99": tip_edges[floori(0.99 * tip_edges.size())],
		"digit_leather_min_signed_m": grasp}
