extends RefCounted
## A landing, not a key release, buys the next flight. UNLANDED prevents a
## transfer or respawn over a drop from counting as a free refill.
const BASE_CAPACITY := 1
const MAX_CAPACITY := BASE_CAPACITY + 5 # Five Double Jump perk stacks.
const UNLANDED := MAX_CAPACITY + 1 # Still fits the flight byte's three spent bits.
const GRAVITY := 20.0
const TAKEOFF := 7.0
const AIR_KICK := 5.8
const LATERAL_KICK_SPEED := 8.5
const ROLL_LIFT := 6.0
## Drive down as hard as we spring up. Normal jumps (including a paid kick
## out of a strike) keep their ordinary gravity. The spare high bit of the
## flight byte lets an owner replay this arc without replaying an attack.
const STRIKE_GRAVITY := 64.0
const STRIKE_BIT := 128

enum Edge { NONE, JUMP, ROLL }

var grounded := false
var spent := UNLANDED
var capacity := BASE_CAPACITY
var strike_flight := false

func reset() -> void:
	grounded = false
	spent = UNLANDED
	capacity = BASE_CAPACITY
	strike_flight = false

func set_bonus_jumps(bonus: int) -> void:
	capacity = clampi(BASE_CAPACITY + bonus, BASE_CAPACITY, MAX_CAPACITY)

func after_move(floor_contact: bool) -> void:
	grounded = floor_contact
	if grounded:
		spent = 0
		strike_flight = false

func can_jump() -> bool:
	return grounded or spent < capacity

## Called once per integrated press (including replay, from its own baseline).
func launch() -> float:
	if not can_jump():
		return 0.0
	strike_flight = false
	if grounded:
		return TAKEOFF
	spent += 1
	return AIR_KICK

func falling(current_y: float, dt: float) -> float:
	return -1.0 if grounded else current_y - (STRIKE_GRAVITY if strike_flight else GRAVITY) * dt

## First discrete velocity of an arc returning to support just BEFORE the
## damage tick (the runner pays its cue before that tick's move_and_slide).
## Solve on the actual clock, including a fractional-frame takeoff and haste.
static func strike_speed(before: float, contact: float, dt: float) -> float:
	var flight := contact - before - 1.5 * dt
	return maxf(0.0, 0.5 * STRIKE_GRAVITY * (flight - dt))

static func can_lift(body: CharacterBody3D, support: KinematicCollision3D, speed: float, dt: float) -> bool:
	if speed <= 0.0 or not body.is_on_floor():
		return false
	# Cached floor can be a departed platform. Sweep the real capsule for
	# both the supporting face and the entire proposed flight envelope.
	var apex_speed := speed + 0.5 * STRIKE_GRAVITY * dt
	return body.test_move(body.global_transform, Vector3.DOWN * 0.02, support) \
		and support.get_normal().dot(body.up_direction) >= cos(body.floor_max_angle) \
		and not body.test_move(body.global_transform, Vector3.UP * (apex_speed * apex_speed / (2.0 * STRIKE_GRAVITY)))

static func packed_capacity(bits: int) -> int:
	return clampi((bits >> 4) & 7, 0, MAX_CAPACITY)

## One small integer at the ACK's exact end pose. The guest needs the host's
## kit even when the run engine itself only exists on the authority.
func pack() -> int:
	return (STRIKE_BIT if strike_flight else 0) | (capacity << 4) | (spent << 1) | int(grounded)

func restore(bits: int) -> void:
	grounded = bool(bits & 1)
	spent = clampi((bits >> 1) & 7, 0, UNLANDED)
	capacity = packed_capacity(bits)
	strike_flight = bool(bits & STRIKE_BIT)
