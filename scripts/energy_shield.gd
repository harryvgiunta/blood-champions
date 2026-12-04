extends Node3D
## Mounted at the rig's foot origin. Snapshots may refresh time many times per
## second; only a change of school builds another visual. Reuse that school on
## the next activation. The actor's real ward state alone controls visibility.
const Mantle = preload("res://scripts/vfx/schools/ember_mantle.gd")
const Sanctum = preload("res://scripts/vfx/schools/sanctum_wards.gd")
var _forms: Dictionary = {}
var _current := ""

func dress(id: String) -> void:
	if id == _current: return
	if _forms.has(_current): _forms[_current].hide()
	_current = id
	if not _forms.has(id):
		var form := MeshInstance3D.new()
		form.name = id.to_pascal_case()
		form.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(form)
		if id == "ember_ward": Mantle.mantle(form)
		else: Sanctum.mantle(form, id)
		_forms[id] = form
	_forms[id].show()
