extends Resource
## Offline output for one fixed town. All resources are immutable; the world
## supplies its own material and nodes when mounting the tiles and collider.
@export var tiles: Array[ArrayMesh] = []
@export var ground: ConcavePolygonShape3D
@export var heights: PackedFloat32Array
@export var low: float
@export var high: float
@export var swamp: Dictionary
@export var wear: PackedByteArray
@export var wear_size: Vector2i
@export var wear_origin: Vector2
