extends RefCounted
## Shared stamina pool and drain rates.
##
## The frontier, arena and delve all spend the same resource. Keep the pool
## here so the HUDs, the actors and the ability costs cannot drift apart.

const MAX := 1000.0
const SPRINT_DRAIN_PER_SECOND := 19.0
const REGEN_PER_SECOND := 13.0
const SPRINT_RESUME := 25.0
const SPRINT_EXHAUSTED := 1.0
## A raised guard is held with the whole body: it drains faster than the pool
## knits back (13/s), so holding one through a fight is a losing trade. The blow
## a guard actually stops is charged again on top of this, in `Combat`.
const GUARD_DRAIN_PER_SECOND := 20.0
## The pool a fighter needs before an arm will come up. Below it the guard is
## refused outright, so a spent body cannot raise one and a break cannot be
## undone by holding the button.
const GUARD_MIN := 25.0

## Attack and ability savings are separate; ten 5% stacks halve a cost.
static func cost(actor, base_cost: float, ability: bool = false) -> float:
	var reduction := 0.0
	var run = actor.roguelite
	if run != null:
		reduction = run.engine.stat("ability_stamina_reduction" if ability else "attack_stamina_reduction")
	return base_cost * (1.0 - clampf(reduction, 0.0, 0.5))


static func can_pay(actor, base_cost: float, ability: bool = false) -> bool:
	return actor.stamina >= cost(actor, base_cost, ability)


static func spend(actor, base_cost: float, ability: bool = false) -> bool:
	return spend_price(actor, cost(actor, base_cost, ability))


## Check and pay a final price without applying percentage discounts again.
static func spend_price(actor, price: float) -> bool:
	if actor.stamina < price:
		return false
	actor.stamina -= price
	return true
