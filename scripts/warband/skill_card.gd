class_name WarbandSkillCard
extends PanelContainer
## Shared readout for passive ability ranks and carried modifiers.

const AbilityRules = preload("res://scripts/ability_rules.gd")
const SkillRules = preload("res://scripts/skills/skill_rules.gd")
const AbilityCopy = preload("res://scripts/ui/ability_copy.gd")
const Ledger = preload("res://scripts/ui/ledger_theme.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const Combat = preload("res://scripts/combat.gd")
const InventoryArt = preload("res://scripts/ui/inventory_art.gd")
const GROUP_LABEL := {Mods.INVENTORY_DAMAGE: "damage mod", Mods.INVENTORY_ABILITY: "ability mod",
	Mods.INVENTORY_UPGRADE: "upgrade"}

## Per-stat units are explicit: e.g. ability radius is metres, while a speed bonus
## is a fraction. Neither a flag's counter nor a stacking-curve weight is player text.
const PERCENT_LABEL := {
	"damage_mult": "Weapon damage bonus",
	"dot_damage_mult": "Damage over time bonus",
	"nature_damage_mult": "Nature damage bonus",
	"fire_damage_mult": "Fire damage bonus",
	"ice_damage_mult": "Ice damage bonus",
	"physical_damage_mult": "Physical damage bonus",
	"poison_chance": "Chance to inflict Poison",
	"burn_chance": "Chance to inflict Burn",
	"cold_chance": "Chance to inflict Cold",
	"rend_chance": "Chance to add another Bleed",
	"attack_mult": "Attack speed bonus",
	"melee_damage_mult": "Melee damage bonus",
	"melee_attack_mult": "Melee speed bonus",
	"skill_power": "Ability damage bonus",
	"shot_size": "Arrow size bonus",
	"projectile_speed_mult": "Arrow speed bonus",
	"drop_mult": "Arrow drop adjustment",
	"knockback_mult": "Knockback bonus",
	"damage_planted_mult": "Damage bonus while planted (before diminishing returns)",
	"windup_per_shot": "Damage per recent shot",
	"streak_per_hit": "Damage per consecutive hit",
	"arc_chance": "Chance to throw a blade",
	"nova_chance": "Chance of splinters on hit",
	"shot_aura_damage": "Hit damage per second",
	"chain_chance": "Chance of chain lightning",
	"scatter_chance": "Chance of extra arrows",
	"pierce_growth": "Bonus damage per pierce",
	"mace_chance": "Chance of a mace blast",
	"bomb_chance": "Chance to plant a charge",
	"splash_frac": "Hit damage dealt as splash",
	"spike_chance": "Chance of a thorn eruption",
	"double_chance": "Chance of a bonus attack",
	"wave_chance": "Chance to empower swings on melee hit",
	"throw_damage_mult": "Equipped skill damage bonus",
	"double_throw_chance": "Chance to use skill twice",
	"melee_throw_chance": "Skill chance on melee hit",
	"guard_cost_mult": "Guard stamina cost change",
	"max_stamina_mult": "Max stamina bonus",
	"attack_stamina_reduction": "Attack stamina cost reduction",
	"ability_stamina_reduction": "Ability stamina cost reduction",
	"throw_burst_chance": "Chance of splinters",
	"throw_fan_scale": "Weapon damage per blade",
	"triple_throw_chance": "Chance to use skill three times",
	"double_burst_chance": "Chance of a second blast",
	"throw_void": "Weapon damage per pulse",
	"throw_regen_mult": "Throw recharge bonus",
	"roll_blade_scale": "Weapon damage per blade",
	"throw_spin": "Weapon damage per second",
	"ability_recast_chance": "Chance of a bonus attack",
	"bleed_chance": "Chance to cause bleeding",
	"passive_block_chance": "Chance to block (requires shield)",
	"extra_arrow_chance": "Chance of a bonus attack",
	"bow_draw_mult": "Bow draw speed bonus",
	"spell_cast_mult": "Spell casting speed bonus",
	"ability_speed_mult": "Projectile speed bonus",
	"whirlwind_chance": "Chance of a whirlwind",
	"move_mult": "Move speed bonus",
	"max_hp_mult": "Max health bonus",
	"heal_on_clear": "Max health healed per clear",
	"damage_high_hp_mult": "Damage bonus at high health (before diminishing returns)",
	"damage_taken_mult": "Incoming damage change",
	"crit_chance": "Critical hit chance",
	"currency_mult": "Gold earned bonus",
	"damage_close_mult": "Close-range damage bonus",
	"damage_far_mult": "Long-range damage bonus",
	"damage_per_mark": "Damage bonus per distinct status",
	"dodge_chance": "Chance to dodge",
	"damage_per_hp": "Damage per 10 health (before diminishing returns)",
	"damage_per_gold": "Damage per 100 gold (before diminishing returns)",
	"damage_per_kill": "Damage per 20 kills (before diminishing returns)",
	"damage_per_island": "Damage per island cleared (before diminishing returns)",
	"damage_per_stack": "Damage per upgrade stack (before diminishing returns)",
	"shock_on_hurt": "Damage taken returned to enemies",
	"explode_on_kill": "Victim health dealt as damage",
	"fire_burst_fraction": "Victim's max health as Fire damage",
	"element_burst_chance": "Chance on a matching kill",
	"crit_burst": "Critical hit damage dealt as splash",
	"mega_crit_chance": "Chance to upgrade a critical hit",
	"chest_chance": "Chance of an extra chest",
	"roll_speed": "Roll speed bonus",
	"slide_duration": "Slide duration bonus",
	"slide_speed": "Slide speed bonus",
	"drop_chance": "Chance of a cache on kill",
	"enemy_count_mult": "Enemies per wave bonus",
	"enemy_speed_mult": "Enemy speed bonus",
	"enemy_health_mult": "Enemy health bonus",
	"standing_drain": "Max health lost per second standing still",
	"melee_lifesteal": "Melee damage restored as health",
	"attack_on_kill": "Attack speed bonus after a kill",
	"attack_per_island": "Attack speed bonus per island (before diminishing returns)",
	"damage_on_kill": "Damage bonus after a kill",
	"mark_potency.burn": "Burn strength bonus",
	"shop_discount": "Shop discount",
	"levelup_per_island": "Chance to raise an upgrade on clear",
	"extra_chest_kills": "Bonus chest progress per kill",
	"extra_chest_islands": "Bonus cache chance on clear",
	"chest_mods": "Chance of an extra cache or hoard card",
	"mark_damage_taken_mult": "Incoming status damage change",
	"echo_one_chance": "Chance of a bonus attack",
	"echo_two_chance": "Chance of two bonus attacks",
	"echo_three_chance": "Chance of three bonus attacks",
	"relic_card_chance": "Chance of a card from a relic",
	"mob_card_chance": "Chance of a card on kill",
}
const QUANTITY_FORMAT := {
	"flat_damage": "Added damage: %s",
	"spread_add": "Extra spread: %s°",
	"windup_cap": "Recent shots counted: %s",
	"streak_cap": "Consecutive hits counted: %s",
	"ricochet": "Extra bounces: %s",
	"shot_aura_duration": "Field duration: %s s",
	"wave_duration": "Crescent active duration: %s s",
	"pierce": "Extra targets pierced: %s",
	"gold_on_hit": "Gold per hit: %s",
	"heal_on_hit": "Health per hit: %s",
	"flat_heal_on_hit": "Health per hit: %s",
	"homing": "Homing strength: %s",
	"split_shots": "Extra arrows: %s",
	"splash_radius": "Splash radius: %s m",
	"heal_on_kill": "Health per kill: %s",
	"flat_heal_on_kill": "Health per kill: %s",
	"stamina_on_kill": "Stamina per kill: %s",
	"skill_stamina_flat": "Skill stamina cost reduction: %s",
	"melee_reach": "Extra melee reach: %s m",
	"melee_delay": "Wound duration: %s s",
	"roll_charges": "Extra roll charges: %s",
	"roll_regen": "Roll recharge: %s s",
	"throw_cold": "Cold stacks per skill hit: %s",
	"throw_fire": "Burn stacks per skill hit: %s",
	"throw_nature": "Poison stacks per skill hit: %s",
	"throw_delay": "Throw delay: %s s",
	"blast_radius": "Extra blast radius: %s m",
	"throw_stagger": "Stagger duration: %s s",
	"throw_fan": "Blades per fan: %s",
	"throw_charges_flat": "Extra throw charges: %s",
	"roll_repel": "Deflection radius: %s m",
	"throw_void_radius": "Pull radius: %s m",
	"roll_refund_throw": "Throw charges per roll: %s",
	"roll_blades": "Blades per roll: %s",
	"parry_window_add": "Extra parry time: %s s",
	"parry_refund": "Throw charges per parry: %s",
	"throw_spin_radius": "Blade radius: %s m",
	"ability_cleave": "Extra cleave targets: %s",
	"ability_pierce": "Extra targets pierced: %s",
	"ability_radius": "Extra radius before spell limit: %s m",
	"arrow_split": "Extra arrows: %s",
	"projectile_bounce": "Extra bounces: %s",
	"arrow_homing": "Steering strength: %s",
	"max_hp_flat": "Added max health: %s",
	"regen_hp_per_s": "Health per second: %s",
	"regen_window": "Healing window: %s s",
	"crit_mult_flat": "Critical hit damage: %s×",
	"shop_offers": "Extra shop choices: %s",
	"luck": "Added luck: %s",
	"close_range": "Within %s m",
	"far_range": "Beyond %s m",
	"aura_damage": "Damage per second: %s",
	"aura_radius": "Aura radius: %s m",
	"shock_radius": "Retaliation radius: %s m",
	"explode_radius": "Blast radius: %s m",
	"ice_burst_damage": "Base Ice damage: %s",
	"nature_burst_damage": "Base Nature damage: %s",
	"chest_offers": "Change in chest choices: %s",
	"crit_burst_radius": "Burst radius: %s m",
	"mega_crit_mult": "Mega critical damage: %s×",
	"keep_offer": "Unchosen cards kept: %s",
	"death_mark_radius": "Status radius: %s m",
	"roll_distance": "Extra roll distance: %s m",
	"gold_on_hit_taken": "Gold lost when hit: %s",
	"max_hp_flat_on_hit": "Max health change when hit: %s",
	"air_jumps": "Extra air jumps: %s",
	"slide_damage": "Slide damage: %s",
	"relic_extra": "Extra relics per floor: %s",
	"compact_damage_factor": "Damage multiplier: %s×",
	"compact_rate_factor": "Attack speed multiplier: %s×",
	"mark_stacks.bleed": "Bleed on hit: %s",
	"mark_stacks.burn": "Burn on hit: %s",
	"mark_stacks.chill": "Chill on hit: %s",
	"mark_stacks.storm": "Storm on hit: %s",
	"mark_stacks.hex": "Hex on hit: %s",
	"death_marks.storm": "Storm on kill: %s",
}

const WIDTH := 268.0
const PAD := 12.0
const CONTENT := WIDTH - PAD * 2.0

const CREAM := Color("e9e0c9")
const DIM := Color("b7ab93")
const FAINT := Color("8f8272")
const GOLD := Color("e9bf76")
const TEAL := Color("7fc8b4")
const BRASS := Color("7c6a45")
const RULE := Color("4a4232")

static func ability_entry(id: String, rank: int, starter: bool, staff: bool) -> Dictionary:
	var row := AbilityRules.by_id(id)
	var copy := AbilityCopy.new(row, rank, staff)
	var art := AbilityRules.icon_texture(id)
	var stats := copy.stats()
	if starter:
		stats += "\nRank 1 comes from gear and cannot be dropped."
	return {"id": id, "source": "ability", "level": rank, "name": str(row.get("name", id.capitalize())), "active": true,
		"group": Mods.INVENTORY_ABILITY, "rarity": "ability",
		"kind": "Starter ability" if starter else "Ability", "icon": art,
		"element": copy.element, "tint": copy.tint, "brief": copy.trigger, "stats": stats,
		"detail": copy.action, "status": copy.status}

static func mod_entry(id: String, rank: int, engine, family: String, skill_id: String = "throw",
		skill_f_id: String = SkillRules.DEFAULT_F) -> Dictionary:
	var rarity := Mods.rarity_of(id)
	var row := Mods.get_mod(id)
	var group := Mods.inventory_group_of(id)
	var detail := Mods.description_of(id)
	if rarity == Mods.RARITY_GREED:
		detail += " Greed upgrades cannot be dropped."
	var active: bool = engine.fits_equipment(id)
	var lines := PackedStringArray()
	if active:
		var tagged := not (row.get("tags", []) as Array).is_empty()
		if tagged and not engine.row_matches(family, row):
			family = str(row.tags[0]) # A shield quotes the shield, not the sword beside it.
		for key in row.get("stats", {}):
			var line := _stat_line(engine, family, str(key), tagged, skill_id, skill_f_id)
			if not line.is_empty(): lines.append(line)
	var brief := str(lines[0]) if not lines.is_empty() else rarity.capitalize()
	var stats := "Current totals: " + "  ·  ".join(lines) if not lines.is_empty() else ""
	if id == "level_up_skill":
		stats += "\n" + _skill_details(skill_id, skill_f_id)
	if not active:
		brief = "Inactive"
		stats = "Inactive with current equipment"
	return {"id": id, "source": "mod", "level": rank, "kind": "%s %s" % [rarity.capitalize(), GROUP_LABEL[group]],
		"active": active, "group": group, "rarity": rarity, "brief": brief,
		"name": Mods.name_of(id), "detail": detail, "icon": InventoryArt.mod_icon(id), "stats": stats}


## Share the level but spell out each skill's benefit. A mirrored loadout
## needs only one set of numbers, tagged with both bindings.
static func _skill_details(first: String, second: String, reduction: Variant = null, level := 1) -> String:
	var lines := PackedStringArray()
	for id: String in [first, second]:
		if not SkillRules.valid(id):
			continue
		var keys := "F/G" if first == second else ("F" if id == first else "G")
		var heading := "[%s] %s" % [keys, SkillRules.title(id)]
		if reduction == null:
			lines.append(heading + "\n" + SkillRules.growth(id))
		else:
			lines.append("%s: %s s" % [heading, String.num(Combat.throw_interval(reduction, id, level), 2)])
		if first == second: break
	return "\n".join(lines)


static func _stat_line(engine, family: String, key: String, tagged: bool, skill_id: String, skill_f_id: String) -> String:
	match key:
		"wave_step": return "" # Already reflected in wave_damage.
		"proc_coeff_mult": return "" # Projectile metadata, not a bonus to damage or odds.
		"bow_no_nock": return "Automatic nocking"
		"bow_spiral": return "Spiral flight"
		"throw_homing": return "Homing throws"
		"mark_lockout.chill": return "Chill disabled"
		"ability_damage_mult", "spell_damage_mult", "arrow_damage_mult": key = "skill_power"
	var value: float = engine.stat_for(family, key) if tagged else engine.stat(key)
	# The wave scales a fixed base, not the swing that released it.
	if key == "wave_damage": return "Base damage per crescent: %s" % String.num(value * 60.0, 2)
	if key == "throw_cooldown_reduction":
		var level := 1 + int(engine.stat("skill_level"))
		return "Skill cooldowns\n" + _skill_details(skill_id, skill_f_id, value, level)
	if key == "skill_level":
		return "Level %d/%d" % [1 + int(value), SkillRules.MAX_LEVEL]
	if PERCENT_LABEL.has(key):
		return "%s: %s%%" % [PERCENT_LABEL[key], String.num(value * 100.0, 2)]
	if key == "crit_mult_flat": value = engine.crit_multiplier()
	elif key == "heal_on_kill": value += 1.0
	elif key == "mega_crit_mult": value += engine.crit_multiplier() - engine.CRIT_MULTIPLIER
	return str(QUANTITY_FORMAT[key]) % String.num(value, 2)

static func carried(body) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	if not is_instance_valid(body) or not is_instance_valid(body.rig): return entries
	var rig = body.rig
	var primary := AbilityRules.primary_starter(rig)
	var manual := AbilityRules.staff_cast(rig)
	var run = body.get("roguelite")
	if rig.staff_active and (not is_instance_valid(run) or run.ability_levels.is_empty()) and body.get("extra_skills") is Dictionary:
		var rmb_sk: String = str((body.extra_skills as Dictionary).get("rmb", ""))
		if not rmb_sk.is_empty() and not AbilityRules.by_id(rmb_sk).is_empty():
			primary = rmb_sk
			manual = rmb_sk
	if not primary.is_empty() and AbilityRules.primary_family(rig) != AbilityRules.TYPE_UNARMED:
		var rank := int(run.ability_level(primary)) if is_instance_valid(run) else 1
		entries.append(ability_entry(primary, maxi(1, rank), true, primary == manual))
	if not is_instance_valid(run): return entries
	for id in AbilityRules.catalog_ids():
		var rank := int(run.ability_levels.get(id, 0))
		if rank > 0 and id != primary:
			var entry := ability_entry(id, rank, false, manual == id)
			if not run.fits_carried_gear(AbilityRules.by_id(id)):
				entry.active = false
				entry.stats = "Inactive with current equipment\n" + str(entry.stats)
			entries.append(entry)
	var family := AbilityRules.primary_family(rig)
	for row in run.engine.mod_list():
		entries.append(mod_entry(row.id, row.stacks, run.engine, family, body.skill_id, body.skill_f_id))
	return entries

static func tip(entry: Dictionary) -> String:
	return ("%s  ·  Rank %d\n%s\n%s\n%s" % [entry.name, entry.level, entry.detail, entry.stats, entry.get("status", "")]).strip_edges()

func compose(entry: Dictionary) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	custom_minimum_size = Vector2(WIDTH, 0)
	theme = Ledger.get_theme()
	add_theme_stylebox_override("panel", _panel_style())
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", int(PAD))
	margin.add_theme_constant_override("margin_right", int(PAD))
	margin.add_theme_constant_override("margin_top", int(PAD) - 1)
	margin.add_theme_constant_override("margin_bottom", int(PAD) - 1)
	add_child(margin)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 3)
	column.custom_minimum_size.x = CONTENT
	margin.add_child(column)

	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", 9)
	column.add_child(heading)
	var art := TextureRect.new()
	art.custom_minimum_size = Vector2(54, 54)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	art.texture = entry.icon
	heading.add_child(art)
	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	heading.add_child(names)
	_text(names, str(entry.kind), 11, TEAL)
	var title := _text(names, str(entry.name), 21, GOLD, HORIZONTAL_ALIGNMENT_LEFT, Ledger.FONT_DISPLAY)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var cap := AbilityRules.MAX_PROC_LEVEL if entry.source == "ability" else Mods.max_stacks(entry.id)
	_stat(column, "RANK", "%d/%d" % [entry.level, cap])
	_rule(column)
	if not str(entry.detail).is_empty():
		var detail := _text(column, str(entry.detail), 15, CREAM)
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if not str(entry.stats).is_empty():
		var stats := _text(column, str(entry.stats), 14, TEAL)
		stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if not str(entry.get("status", "")).is_empty():
		var status := _text(column, entry.status, 14, entry.tint)
		status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.055, 0.043, 0.032, 0.985)
	style.border_color = BRASS
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.shadow_color = Color(0, 0, 0, 0.55)
	style.shadow_size = 10
	return style


func _text(parent: Node, text: String, font_size: int, color: Color,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, font: Font = null) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = align
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if font != null:
		label.add_theme_font_override("font", font)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _stat(parent: Node, label_text: String, value_text: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(row)
	var key := Label.new()
	key.text = label_text + ":"
	key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	key.add_theme_font_size_override("font_size", 11)
	key.add_theme_color_override("font_color", DIM)
	key.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(key)
	var value := Label.new()
	value.text = value_text
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.add_theme_font_size_override("font_size", 12)
	value.add_theme_color_override("font_color", CREAM)
	value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(value)


func _rule(parent: Node) -> void:
	var rule := ColorRect.new()
	rule.color = RULE
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(rule)
