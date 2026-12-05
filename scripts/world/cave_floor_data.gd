extends Resource
## One chamber's untransformed plan-space floor. Materials and physics bodies
## belong to the room instance, never to this shared bake.
@export var mesh: ArrayMesh
@export var tiles: Array[ConcavePolygonShape3D] = []
