extends RefCounted
## Host-owned, non-stacking hostile ailments. Refreshing a dose extends its
## remaining life, not its damage rate; fifty spiderlings cannot multiply poison.
const POISON_TICK := 0.5
var poison_left := 0.0
var poison_dps := 0.0
var poison_source := -1
var poison_clock := 0.0
var poison_damage := 0.0
var corrosion_left := 0.0
var corrosion := 0.0
var petrify_left := 0.0

func apply(body, id: String, seconds: float, magnitude: float, source: int) -> void:
	if not body.authoritative or not body.alive or body.downed or body.god_mode or seconds <= 0.0:
		return
	match id:
		"poison":
			if magnitude <= 0.0: return
			if magnitude >= poison_dps or poison_left <= 0.0:
				poison_dps = magnitude
				poison_source = source
			poison_left = maxf(poison_left, seconds)
		"corrosion":
			corrosion_left = maxf(corrosion_left, seconds)
			corrosion = maxf(corrosion, clampf(magnitude, 0.0, 1.0))
		"petrify":
			petrify_left = maxf(petrify_left, clampf(seconds, 1.0, 3.0))
			body.ability.reset()
			body.roll.reset()
			body.slide.reset()
			body.stagger(petrify_left)
			body.jump_requested = false
			body.move_direction = Vector2.ZERO
			body.run_requested = false

func advance(body, delta: float) -> void:
	if not body.authoritative: return
	if not body.alive or body.downed:
		clear()
		return
	petrify_left = maxf(0.0, petrify_left - delta)
	corrosion_left = maxf(0.0, corrosion_left - delta)
	if corrosion_left <= 0.0: corrosion = 0.0
	if poison_left <= 0.0: return
	var elapsed := minf(maxf(delta, 0.0), poison_left)
	poison_left = maxf(0.0, poison_left - elapsed)
	poison_clock += elapsed
	poison_damage += poison_dps * elapsed
	if poison_clock + 0.000001 >= POISON_TICK or poison_left <= 0.0:
		var damage := poison_damage
		var source := poison_source
		poison_clock = 0.0
		poison_damage = 0.0
		if poison_left <= 0.0: poison_dps = 0.0
		body.take_damage(damage, source, false, false)

func packet() -> Variant:
	if poison_left <= 0.0 and corrosion_left <= 0.0 and petrify_left <= 0.0:
		return null
	return Vector4(poison_left, corrosion_left, corrosion, petrify_left)

func receive(value: Variant) -> void:
	if value == null:
		clear()
		return
	var word: Vector4 = value
	poison_left = word.x
	corrosion_left = word.y
	corrosion = word.z
	petrify_left = word.w

func clear() -> void:
	poison_left = 0.0
	poison_dps = 0.0
	poison_source = -1
	poison_clock = 0.0
	poison_damage = 0.0
	corrosion_left = 0.0
	corrosion = 0.0
	petrify_left = 0.0
