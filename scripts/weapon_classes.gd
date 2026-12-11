extends RefCounted
## Weapon compatibility for reward rows. Staff gear supports melee and spells;
## the ability or upgrade's family tags still narrow its eligible techniques.
const MELEE := 1
const RANGED := 2
const STAFF := 4
const PROJECTILE := RANGED | STAFF
const ALL := MELEE | PROJECTILE


static func for_family(family: String) -> int:
	match family:
		"sword", "dagger", "two_hand", "unarmed", "melee": return MELEE
		"bow", "ranged": return RANGED
		"staff": return MELEE | STAFF
	return 0


static func fits(classes: int, held: int) -> bool:
	return classes > 0 and (classes & ~ALL) == 0 and (classes & held) != 0
