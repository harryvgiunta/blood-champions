class_name AbilityIndex
extends RefCounted
## Derived index of automatic attack abilities and passive ability upgrades.
## The combat and upgrade catalogs own compatibility and effect definitions.

const AbilityRules = preload("res://scripts/ability_rules.gd")
const AbilityCopy = preload("res://scripts/ui/ability_copy.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")

const KIND_ACTIVE := "active"
const KIND_UPGRADE := "upgrade"


## Attack proc definitions in stable catalog order.
static func active_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in AbilityRules.catalog_ids():
		var definition := AbilityRules.by_id(id)
		var copy := AbilityCopy.new(definition, 1, AbilityRules.is_starter(id))
		out.append({
			"id": id,
			"name": str(definition.get("name", id)),
			"kind": KIND_ACTIVE,
			"weapon_classes": definition.weapon_classes,
			"family": AbilityRules.type_of(definition),
			"families": AbilityRules.families_of(definition),
			"category": AbilityRules.type_of(definition),
			"cost": float(definition.stamina_cost),
			"element": copy.element,
			"tint": copy.tint,
			"automatic": true,
			"max_stacks": AbilityRules.MAX_PROC_LEVEL,
			"starter": AbilityRules.is_starter(id),
			"ready": true,
			"description": "Rank 1 · " + copy.description(),
		})
	return out


## Full ability-family catalog in pool order, including pending verb upgrades.
static func upgrade_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in Mods.all():
		var id := str(row.id)
		if Mods.family_of(id) != Mods.FAMILY_ABILITY:
			continue
		var verb := Mods.verb_of(id)
		var tags := Mods.tags_of(id)
		out.append({
			"id": id,
			"name": Mods.name_of(id),
			"kind": KIND_UPGRADE,
			"weapon_classes": row.weapon_classes,
			"requires": row.get("requires", ""),
			"family": Mods.FAMILY_ABILITY,
			"families": [Mods.FAMILY_ABILITY],
			"verb": verb,
			"tags": tags,
			"category": verb if not verb.is_empty() else str(tags[0]) if not tags.is_empty() else "ability",
			"rarity": Mods.rarity_of(id),
			"max_stacks": Mods.max_stacks(id),
			"cost": 0,
			"automatic": false,
			"starter": false,
			"ready": Mods.ready_of(id),
			"description": str(Mods.get_mod(id).get("description", "")),
		})
	return out


## The merged list: every attack proc, then every ability upgrade. Ids never
## collide across the two kinds; the test pins that.
static func entries() -> Array[Dictionary]:
	var out := active_entries()
	out.append_array(upgrade_entries())
	return out


static func counts() -> Dictionary:
	var active := AbilityRules.catalog_ids().size()
	var upgrades := 0
	var live_upgrades := 0
	for row in Mods.all():
		if row.family == Mods.FAMILY_ABILITY:
			upgrades += 1
			if Mods.ready_of(str(row.id)):
				live_upgrades += 1
	return {"active": active, "upgrade": upgrades, "total": active + upgrades,
		"live_upgrade": live_upgrades}


## One entry by id, whichever kind owns it. Empty for anything neither catalog
## knows.
static func find(id: String) -> Dictionary:
	for entry in entries():
		if str(entry.id) == id:
			return entry
	return {}


## The verb upgrades grouped by verb, in display order. Each value is the rows
## that write that verb, so a doc, a card or a test can say "the throw upgrades"
## without re-reading the pool.
static func upgrades_by_verb() -> Dictionary:
	var out := {}
	for verb in Mods.VERB_ORDER:
		out[verb] = []
	for entry in upgrade_entries():
		var verb := str(entry.get("verb", ""))
		if out.has(verb):
			(out[verb] as Array).append(entry)
	return out
