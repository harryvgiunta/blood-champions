extends RefCounted
## Primary weapon compatibility for reward rows. A missing or unknown class never fits.
const MELEE := 1
const RANGED := 2
const STAFF := 4
const PROJECTILE := RANGED | STAFF
const ALL := MELEE | PROJECTILE


static func for_family(family: String) -> int:
	match family:
		"sword", "dagger", "two_hand", "unarmed", "melee": return MELEE
		"bow", "ranged": return RANGED
		"staff": return STAFF
	return 0


static func fits(classes: int, held: int) -> bool:
	return classes > 0 and (classes & ~ALL) == 0 and (classes & held) != 0
