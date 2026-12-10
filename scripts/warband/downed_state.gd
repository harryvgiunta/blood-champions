class_name DownedRules
extends RefCounted
## Shared damage, bleed-out and presentation rules for a downed player.

const Contracts = preload("res://scripts/warband/warband_contracts.gd")

## A clock assembled out of frame deltas lands a hair either side of the whole
## second it was meant to measure (fifty 0.1 s ticks sum to 4.999999999999998),
## so the downed clocks finish inside a millisecond of their target. That is far
## below anything a player can feel and far above the rounding, and it never lets
## the previous tenth of a second pass.
const CLOCK_SLACK := 0.001
## A body on the ground drips rather than pours: one pulse every 1.2 s when it
## first falls, one every 0.6 s as the clock runs out, each carrying a little more
## blood than the last.
const DRIP_SLOW_SECONDS := 1.2
const DRIP_FAST_SECONDS := 0.6
const DRIP_VOLUME_MIN := 2.0
const DRIP_VOLUME_MAX := 8.0

## One hit on a standing body. Returns the contract's
## `{ok, state, health, damage, overkill, downed, died}` record untouched.
static func resolve(health: float, max_health: float, amount: float) -> Dictionary:
	return Contracts.resolve_damage(health, max_health, amount)

## A blow on an already-downed body: the same 10% threshold, read as a finisher
## rather than as damage.
static func finishes(max_health: float, amount: float) -> bool:
	return Contracts.finishes_downed(max_health, amount)

## Health a revive hands back: the contract's fraction, never more than the
## body's maximum and never less than a single point - a body that stands up at
## zero health would read as downed again on the very next hit.
static func revive_health(max_health: float, fraction: float = Contracts.REVIVE_HEALTH_FRACTION) -> float:
	var ceiling := maxf(1.0, max_health)
	return clampf(ceiling * clampf(fraction, 0.0, 1.0), 1.0, ceiling)

## True once a downed body has been on the ground long enough to bleed out.
static func bled_out(seconds: float) -> bool:
	return seconds >= Contracts.DOWNED_BLEED_SECONDS - CLOCK_SLACK

## The wound effect reads the same clock as the authority's bleed-out decision.
static func bleed_fraction(seconds: float) -> float:
	return clampf(seconds / Contracts.DOWNED_BLEED_SECONDS, 0.0, 1.0)

## Seconds between two drips. Slow while the body still has time, fast once the
## clock is nearly out: the quickening is the only in-world sign of a timer the
## player cannot see, so the rate carries it rather than a bar over the body.
static func drip_interval(fraction: float) -> float:
	return lerpf(DRIP_SLOW_SECONDS, DRIP_FAST_SECONDS, clampf(fraction, 0.0, 1.0))

## Blood one drip carries, rising with the bleed fraction so the last seconds lay
## down more than the first. A presentation weight, not damage.
static func drip_volume(fraction: float) -> float:
	return lerpf(DRIP_VOLUME_MIN, DRIP_VOLUME_MAX, clampf(fraction, 0.0, 1.0))
