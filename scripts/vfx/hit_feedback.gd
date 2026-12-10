class_name MeshHitFeedback
extends Node
## A paid-hit receipt drives only overlay uniforms. Mesh transforms are also read
## by fitted blood and arrow contacts, so even leaf draws must remain untouched.
const Stock = preload("res://scripts/vfx/mesh_vfx_materials.gd")
const SECONDS := 0.05
const PUNCH := 0.035
static var _draw_enabled := DisplayServer.get_name() != "headless"

class Surface:
	var draw: MeshInstance3D
	var overlay: Material
	var held := false

var surfaces: Array[Surface] = []
var remaining := 0.0
var _root: Node3D
var _dirty := true
var _paint: ShaderMaterial

## Only callers that have resolved defenses and written HP call this method.
static func paid(actor, before: float, after: float, render_root: Node3D) -> void:
	if before <= after:
		return
	actor._hit_serial += 1
	pulse(actor, render_root)

## Admission seeds the receipt, including interest re-entry and seat replacement.
## HP deltas are deliberately not receipts: drain, healing and packet loss exist.
static func observe(actor, serial: int, admission: bool, render_root: Node3D) -> void:
	if admission:
		stop(actor)
	var forward: bool = not admission and serial > actor._hit_serial
	actor._hit_serial = serial if admission else maxi(actor._hit_serial, serial)
	if forward:
		pulse(actor, render_root)

static func pulse(actor, render_root: Node3D) -> void:
	# Authority still books/replicates the serial. A dedicated server has no
	# presentation to punch and must not allocate per-hit overlay leases.
	if not _draw_enabled: return
	if not is_instance_valid(render_root) or not actor.is_visible_in_tree():
		return
	if not is_instance_valid(actor._hit_feedback):
		var feedback := MeshHitFeedback.new()
		actor._hit_feedback = feedback
		feedback._root = render_root
		actor.add_child(feedback)
		feedback._watch(render_root)
		actor.visibility_changed.connect(feedback._visibility_changed)
	actor._hit_feedback.refresh()

static func stop(actor) -> void:
	if is_instance_valid(actor._hit_feedback):
		actor._hit_feedback.cancel()
		actor._hit_feedback.queue_free()
	actor._hit_feedback = null

func _ready() -> void:
	_paint = Stock.hit_overlay().duplicate() as ShaderMaterial
	set_process(false)

func _watch(node: Node) -> void:
	if node.is_in_group(&"mesh_vfx_surfaces") or node is BoneAttachment3D:
		return
	if not node.child_entered_tree.is_connected(_child_entered):
		node.child_entered_tree.connect(_child_entered)
	for child in node.get_children():
		_watch(child)

func _child_entered(child: Node) -> void:
	_dirty = true
	_watch(child)

func _collect(node: Node) -> void:
	if node.is_in_group(&"mesh_vfx_surfaces") or node is BoneAttachment3D:
		return
	# Body and fitted armor are skinned; held props and spell meshes are not.
	if node is MeshInstance3D and node.skin != null:
		var safe := true
		for child in node.get_children():
			if child is Node3D:
				safe = false
		if safe:
			var surface := Surface.new()
			surface.draw = node
			surfaces.append(surface)
	for child in node.get_children():
		_collect(child)

func refresh() -> void:
	# Restore our own last write before taking a new baseline: rapid hits never
	# multiply yesterday's punch. A later external overlay/transform wins.
	cancel()
	if _dirty:
		surfaces.clear()
		_collect(_root)
		_dirty = false
	for surface in surfaces:
		var draw := surface.draw
		if not is_instance_valid(draw) or not draw.is_visible_in_tree():
			continue
		surface.overlay = draw.material_overlay
		surface.held = true
		draw.material_overlay = _paint
	remaining = SECONDS
	_draw_punch()
	set_process(true)

func _draw_punch() -> void:
	var weight := remaining / SECONDS
	_paint.set_shader_parameter(&"scale_punch", 1.0 + PUNCH * weight * weight)

func _process(delta: float) -> void:
	advance(delta)

## Explicit delta also lets deterministic fixtures exercise the shipping clock.
func advance(delta: float) -> void:
	remaining = maxf(0.0, remaining - delta)
	if remaining <= 0.0:
		cancel()
	else:
		_draw_punch()

func cancel() -> void:
	for surface in surfaces:
		if not surface.held:
			continue
		var draw := surface.draw
		if is_instance_valid(draw):
			if draw.material_overlay == _paint:
				draw.material_overlay = surface.overlay
		surface.held = false
		surface.overlay = null
	remaining = 0.0
	set_process(false)

func _visibility_changed() -> void:
	if not get_parent().is_visible_in_tree():
		cancel()

func _exit_tree() -> void:
	cancel()
