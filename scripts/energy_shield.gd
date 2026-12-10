extends Node3D
## Mounted at the rig's foot origin. Snapshots may refresh time many times per
## second; only a change of school builds another visual. Reuse that school on
## the next activation. The actor's real ward state alone controls visibility.
const Mantle = preload("res://scripts/vfx/schools/ember_mantle.gd")
const Sanctum = preload("res://scripts/vfx/schools/sanctum_wards.gd")
var _forms: Dictionary = {}
var _current := ""

func _ready() -> void:
	var rig := get_parent()
	var body := rig.get_parent() if rig != null else null
	if body != null and body.has_signal(&"killed"):
		body.connect(&"killed", _on_death)

func _on_death(_slot: int, _source_id: int) -> void:
	if _forms.has(_current): _forms[_current].hide()
	hide() # The corpse can outlive its ward; no detached sleeves or emitters.

func dress(id: String) -> void:
	var body := get_parent().get_parent()
	var living := not (&"alive" in body) or bool(body.get(&"alive"))
	if id == _current:
		_forms[id].visible = living
		if _forms[id].has_meta(&"ward_form"):
			var worn := _forms[id].get_meta(&"ward_form") as Sanctum.Worn
			if worn != null: worn.refresh() # A shortened/extended snapshot changes erosion, not identity.
		return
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
	_forms[id].visible = living
