class_name ArenaNavigation
extends NavigationRegion3D
## Regions belong to their viewport's World3D, including during gate preparation.
## NavigationRegion3D performs the map transfer itself when the subtree reparents.

static var revision := 0
static var _live: Array[ArenaNavigation] = []
var _bounds := AABB()
var _mesh: NavigationMesh
var _joined_frame := -1
var _ready_map := RID()


func _enter_tree() -> void:
	_live.append(self)
	revision += 1
	_joined_frame = Engine.get_physics_frames()
	_refresh_bounds()
	if not navigation_mesh_changed.is_connected(_refresh_bounds):
		navigation_mesh_changed.connect(_refresh_bounds)


func _exit_tree() -> void:
	_live.erase(self)
	revision += 1


func _refresh_bounds() -> void:
	_mesh = navigation_mesh
	_bounds = AABB()
	_joined_frame = Engine.get_physics_frames()
	_ready_map = RID()
	revision += 1
	if _mesh == null:
		return
	var vertices := _mesh.get_vertices()
	if vertices.is_empty():
		return
	_bounds = AABB(vertices[0], Vector3.ZERO)
	for vertex in vertices:
		_bounds = _bounds.expand(vertex)
	# Include feet just outside the eroded navmesh and bodies still landing.
	_bounds = _bounds.grow(4.0)
	_bounds.position.y -= 4.0
	_bounds.size.y += 12.0


func matches(body: CharacterBody3D) -> bool:
	return is_inside_tree() and get_world_3d() == body.get_world_3d() \
		and _bounds.has_point(to_local(body.global_position))


static func for_body(body: CharacterBody3D) -> ArenaNavigation:
	for region in _live:
		if region.matches(body):
			return region
	return null


func synchronized() -> bool:
	if not is_inside_tree() or not enabled or _mesh == null \
			or Engine.get_physics_frames() <= _joined_frame + 1:
		return false
	var map := get_world_3d().navigation_map
	if not map.is_valid() or NavigationServer3D.region_get_map(get_rid()) != map \
			or not NavigationServer3D.map_is_active(map) \
			or NavigationServer3D.map_get_iteration_id(map) == 0:
		return false
	if _ready_map == map:
		return true
	# A new World3D can publish its empty first map before the asynchronous
	# region builder finishes. A map iteration alone is not a mounted route.
	var vertices := _mesh.get_vertices()
	if vertices.is_empty() or NavigationServer3D.map_get_closest_point_owner(map, to_global(vertices[0])) != get_rid():
		return false
	_ready_map = map
	return true


## Empty means wait, not permission to take a direct shortcut across a void.
## Only called on a steering cache miss, never once per body per physics tick.
static func route(region: ArenaNavigation, from: Vector3, to: Vector3) -> PackedVector3Array:
	if not is_instance_valid(region) or not region.synchronized():
		return PackedVector3Array()
	var map := region.get_world_3d().navigation_map
	if not region._bounds.has_point(region.to_local(to)):
		return PackedVector3Array()
	var path := NavigationServer3D.map_get_path(map, from, to, true, region.navigation_layers)
	# The server can return a partial path for a disconnected destination. Keep
	# the hunter safely waiting rather than treating the last reachable bank as
	# the beginning of a straight-line bridge to the other island.
	if path.is_empty() or path[-1].distance_squared_to(to) > 2.0 * 2.0:
		return PackedVector3Array()
	return path
