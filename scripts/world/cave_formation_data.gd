extends Resource
## Material-free output of one sealed chamber's formation recipe. Ordered like
## FormationStand: an atlas cell is one ArrayMesh (including all imported LOD
## indices); a native group references its original GLB piece by name instead
## of embedding its geometry, materials or textures here.
const DIR := "res://assets/world/cave/stands/"
@export var draws: Array[Dictionary] = []
@export var stops: Array = []
@export var tips: Array = []
