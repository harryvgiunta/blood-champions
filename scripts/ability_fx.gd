extends RefCounted
## Shared shot mathematics and the two remaining ordinary-combat presentation
## hooks. Catalog skills use their performed mesh compositions directly.
const BladeTrail = preload("res://scripts/blade_trail.gd")
const Fx = preload("res://scripts/vfx/mesh_vfx.gd")
const Palette = preload("res://scripts/vfx/vfx_palette.gd")
const STEEL: Color = Palette.COLOURS["proc_steel"]

## Deterministic yaw/pitch offset for one shot of a burst. Every peer derives
## the same pattern from the cue index, so the host's damaging arrow and the
## clients' visual arrows follow the same line.
static func shot_offsets(definition: Dictionary, shot_index: int) -> Vector2:
	var effect: Dictionary = definition.get("effect", {})
	var shots := maxi(int(effect.get("shots", 1)), 1)
	var spread := deg_to_rad(float(effect.get("spread_degrees", 0.0)))
	var vertical := deg_to_rad(float(effect.get("vertical_spread_degrees", 0.0)))
	if shots <= 1:
		return Vector2.ZERO
	var yaw := 0.0
	if shots == 3:
		yaw = [-1.0, 0.0, 1.0][clampi(shot_index, 0, 2)]
	else:
		var pattern := [-0.85, 0.95, -0.45, 0.55, -0.15, 0.25, -0.7, 0.7]
		yaw = float(pattern[shot_index % pattern.size()])
	var pitch := 0.0
	if vertical > 0.0:
		var vertical_pattern := [0.4, -0.35, 0.15, -0.1, 0.3, -0.25]
		pitch = float(vertical_pattern[shot_index % vertical_pattern.size()])
	return Vector2(yaw * spread, pitch * vertical)


static func rotate_direction(direction: Vector3, yaw: float, pitch: float) -> Vector3:
	var result := direction.rotated(Vector3.UP, yaw)
	if absf(pitch) > 0.00001:
		var right := result.cross(Vector3.UP)
		if right.length_squared() > 0.000001:
			result = result.rotated(right.normalized(), pitch)
	return result.normalized()


## Poison onset or a confirmed freeze, never a projectile timeout.
static func burst(parent: Node3D, at: Vector3, color: Color, scale: float = 1.0) -> void:
	if not is_instance_valid(parent): return
	var root := Fx.impact(parent, at, color, scale)
	root.name = "ElementBurst"



## A timed accent on the equipped hand's pose-sampled wake; it cannot open
## a stroke by itself or keep drawing into guard/recovery.
static func blade_trail(parent: Node3D, rig, seconds: float, color: Color = STEEL,
		hand: String = "right") -> void:
	if not is_instance_valid(parent) or not is_instance_valid(rig):
		return
	BladeTrail.pigment(rig, hand, seconds, color)


