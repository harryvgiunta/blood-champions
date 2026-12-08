extends RefCounted
## Stage-local horizontal footprints, captured while geometry is planted. Opening
## posts are needed even on private stages that haven't had a physics frame yet.
## Keep the clearance in the index, so a candidate reads just its own cell.
const CLEARANCE := 1.6 # Includes the scaled gargoyle and the Maw's 1.504 m cylinder.
const CELL := 6.0
var cells: Dictionary[Vector2i, Array] = {}


func add_bounds(bounds: AABB) -> void:
	var rect := Rect2(bounds.position.x, bounds.position.z, bounds.size.x, bounds.size.z).grow(CLEARANCE)
	var first := Vector2i((rect.position / CELL).floor())
	var last := Vector2i((rect.end / CELL).floor())
	for x in range(first.x, last.x + 1):
		for z in range(first.y, last.y + 1):
			var key := Vector2i(x, z)
			if not cells.has(key): cells[key] = []
			cells[key].append(rect)


## TreeKit, the village kit and the pit emit upright posts and transformed boxes.
## `holder` is relative to the solid's own frame (island or cave plan).
func add_shape(holder: CollisionShape3D) -> void:
	var size: Vector3
	if holder.shape is CylinderShape3D:
		var cylinder := holder.shape as CylinderShape3D
		size = Vector3(cylinder.radius * 2.0, cylinder.height, cylinder.radius * 2.0)
	elif holder.shape is BoxShape3D:
		size = (holder.shape as BoxShape3D).size
	else:
		return
	add_bounds(holder.transform * AABB(-size * 0.5, size))


func blocks(point: Vector2) -> bool:
	var cell := Vector2i((point / CELL).floor())
	if cells.has(cell):
		for rect: Rect2 in cells[cell]:
			if rect.has_point(point): return true
	return false
