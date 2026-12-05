extends Node3D
## Two-handed staff. The heel is at SHAFT_START; the head runs down local -Z.
## The actor seats this whole rigid mesh at the current station between its palms.

const Geo = preload("res://scripts/geo.gd")
## Limits of the physical shaft, shared with the grounded carry socket.
const SHAFT_START := -0.09
const SHAFT_RADIUS := 0.030
var staff_kind := 0
var blade_length := 1.75
var contact_tip_z := 0.0

func _ready() -> void:
	_build()


## The altar's record of this copy. Only a change of rung rebuilds the shaft.
func _clear() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()


func _build() -> void:
	_clear()
	var top := SHAFT_START
	var bottom := top-blade_length
	var middle := (top+bottom)*0.5
	if staff_kind == 0:
		var wood := Geo.material(Color("4b3524"))
		var iron := Geo.material(Color("7d7164"),0.6,0.42)
		var ember := Geo.material(Color("ff8a3c"),0.15,0.45)
		var core := Geo.material(Color("ffd27a"),0.1,0.3)
		Geo.cylinder(self,SHAFT_RADIUS,0.024,blade_length,Vector3(0,0,middle),wood,10).rotation.x = PI*0.5
		for height in [top-0.12, middle+0.34, bottom+0.20]:
			Geo.cylinder(self,0.036,0.036,0.045,Vector3(0,0,float(height)),iron,10).rotation.x = PI*0.5
		for side in [-1,1]:
			Geo.beam(self,Vector3(0,0,bottom+0.12),Vector3(0.075*side,0,bottom-0.12),0.011,iron,6)
		Geo.sphere(self,0.068,Vector3(0,0,bottom-0.03),ember,Vector3(1.0,1.0,1.35))
		Geo.sphere(self,0.040,Vector3(0,0,bottom-0.03),core)
	else:
		var bone := Geo.material(Color("d6c9a8"),0.05,0.6)
		var dark := Geo.material(Color("2a241d"))
		var wrap := Geo.material(Color("5a3b26"))
		Geo.cylinder(self,SHAFT_RADIUS,0.022,blade_length,Vector3(0,0,middle),bone,10).rotation.x = PI*0.5
		Geo.cylinder(self,0.035,0.035,0.20,Vector3(0,0,top-0.12),wrap,10).rotation.x = PI*0.5
		Geo.cylinder(self,0.033,0.033,0.05,Vector3(0,0,bottom+0.30),dark,10).rotation.x = PI*0.5
		Geo.sphere(self,0.072,Vector3(0,0,bottom-0.02),bone,Vector3(1.0,1.1,0.95))
		Geo.box(self,Vector3(0.075,0.045,0.055),Vector3(0,0.0,bottom-0.09),bone)
		for side in [-1,1]:
			Geo.sphere(self,0.018,Vector3(0.030*side,0.012,bottom-0.075),dark)
	contact_tip_z = Geo.bake_parts(self).get_aabb().position.z
