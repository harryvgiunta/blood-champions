extends RefCounted
## Immutable, socket-local models. Read the imported mesh resources directly;
## even a crowd of differently equipped bodies shares one set of surfaces.
const BANK := "res://assets/props/weapons/armory.glb"
static var _models: Dictionary[String, Mesh] = {}

static func model(id: String) -> Mesh:
	if _models.is_empty():
		var state := (load(BANK) as PackedScene).get_state()
		for i in state.get_node_count():
			if state.get_node_type(i) != &"MeshInstance3D":
				continue
			for p in state.get_node_property_count(i):
				if state.get_node_property_name(i,p) == &"mesh":
					_models[String(state.get_node_name(i))] = state.get_node_property_value(i,p)
					break
	return _models[id]


static func mount(parent: Node3D, id: String) -> MeshInstance3D:
	var view := MeshInstance3D.new()
	view.name = "Model"
	view.mesh = model(id)
	parent.add_child(view)
	return view
