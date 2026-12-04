extends RefCounted
## A landing, not a key release, buys the next flight. UNLANDED prevents a
## transfer or respawn over a drop from counting as a free refill.
const MAX_EXTRA := 5
const UNLANDED := MAX_EXTRA + 1
const GRAVITY := 20.0
const TAKEOFF := 7.0
const AIR_KICK := 5.8
const ROLL_LIFT := 6.0

enum Edge { NONE, JUMP, ROLL }

var grounded := false
var spent := UNLANDED
var capacity := 0

func reset() -> void:
	grounded = false
	spent = UNLANDED
	capacity = 0

func after_move(floor_contact: bool) -> void:
	grounded = floor_contact
	if grounded:
		spent = 0

func can_jump() -> bool:
	return grounded or spent < capacity

## Called once per integrated press (including replay, from its own baseline).
func launch() -> float:
	if not can_jump():
		return 0.0
	if grounded:
		return TAKEOFF
	spent += 1
	return AIR_KICK

func falling(current_y: float, dt: float) -> float:
	return -1.0 if grounded else current_y - GRAVITY * dt

## One small integer at the ACK's exact end pose. The guest needs the host's
## kit even when the run engine itself only exists on the authority.
func pack() -> int:
	return (capacity << 4) | (spent << 1) | int(grounded)

func restore(bits: int) -> void:
	grounded = bool(bits & 1)
	spent = clampi((bits >> 1) & 7, 0, UNLANDED)
	capacity = clampi(bits >> 4, 0, MAX_EXTRA)
