extends Resource
## Derived from the fixed, scaled Weeping Hollow plan, not from a run seed.
## Regenerate with tools/bake_cave_plan.gd after editing its layout or crowd rules.
@export var cells := PackedInt32Array()
## Only the extra maximin lattice positions; authored members, species and facing
## are still read from the den itself. Packed as Vector3s just like the source posts.
@export var extra_posts: Dictionary[String, PackedVector3Array] = {}
## Contents of the per-room skin bake; references by id, not preloaded meshes.
@export var sealed_rooms := PackedStringArray()
