extends RefCounted
## One subject for a reward's inventory illustration and its 3D specimen.
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")


static func family_piece(family: String) -> String:
	match family:
		"dagger": return "dagger_iron"
		"two_hand": return "sword_great"
		"sword", "melee": return "sword_arming"
		"bow", "ranged": return "bow_recurve"
		"shield": return "shield_kite"
		"staff": return "staff_fire"
	return "focus_tome"


static func mod_form(id: String) -> String:
	# Specific subjects beat family tags. Thus a coin shot, a blood charge
	# and a volley read as three different things from the very same shelf.
	match id:
		"double_nock", "double_tap", "split_shot", "split_fletching": return "paired_shafts"
		"scatter_shot", "arrow_nova", "spiral_shot": return "volley"
		"rapid_fire", "streak", "wind_up": return "xbow_auto"
		"heavy_caliber", "big_shot", "glass_cannon": return "xbow_heavy"
		"steady_draw", "long_flight", "eagle_eye": return "bow_long"
		"quick_draw", "fast_shot": return "bow_short"
		"broadhead", "piercing_points", "piercing_wave", "spike_strike": return "shaft"
		"dagger_arc": return "throwing_axe"
		"mace_shot", "brute_force": return "club_makeshift"
		"slow_hammer": return "warhammer"
		"burn_shot", "ember_spread", "crit_blast": return "fire_seed"
		"venom_oil": return "focus_skull_life"
		"cold_steel": return "sword_arming"
		"lingering_pain": return "focus_skull_death"
		"mark_expert": return "crystal"
		"chill_shot", "glass_springs": return "rime"
		"gemstone", "rising_star": return "crystal"
		"storm_shot", "storm_claws", "chain_lightning", "conducting_bodies": return "staff_fire"
		"health_shot", "health_is_power", "regenerator", "vitality", "heal_on_kill", "heal_on_hit": return "healing_potion"
		"thick_blood", "blood_high", "bleed_shot", "bloodletting", "bloodstorm": return "ichor_vial"
		"bloodthirst", "bleed_claws", "opening_vein": return "wolf_tooth"
		"hex_shot", "piercing_hex", "grim_harvest": return "focus_skull_death"
		"black_hole", "repulsion", "shockwave", "damage_aura", "aura_shot": return "breach_seal"
		"sticky_charge", "splash_shot", "grenadier", "sticky_throw", "throw_burst", "exploding_enemies": return "powder_keg"
		"money_shot", "money_is_power", "misers_tithe", "lucky_single", "bribe": return "coin"
		"double_trouble", "up_the_ante", "lucky_pair": return "coin_pair"
		"collectors_bounty", "lucky_triple": return "coin_triple"
		"big_chests", "bonus_chest", "bonus_chests", "care_package", "faulty_chests", "collector", "hoarder", "rare_treasure", "special_delivery", "streamer_loot", "rich_ground": return "guild_cache"
		"field_dressing": return "bandage_linen"
		"red_ledger", "checklist", "level_up": return "focus_tome"
		"black_contract", "riot_oath": return "sealed_scroll"
		"banquet_bell": return "bell"
		"hollow_crown", "anti_crit": return "armor_plate_head"
		"lead_lining", "fortified_plate", "juggernaut": return "armor_plate_chest"
		"heavy_robes", "copper_lungs": return "armor_cloth_chest"
		"power_punch", "brawler", "light_hands", "quick_hands": return "armor_leather_hands"
		"sharp_claws", "big_claws", "iron_claws": return "wolf_paw"
		"hunters_luck", "hunter_pace": return "wolf_pelt"
		"salvagers_luck", "hunters_focus": return "wolf_tooth"
		"spinning_blade", "whirlwind_edge", "blender": return "blade_wheel"
		"dagger_dash", "homing_blades": return "dagger_throwing"
		"triple_throw", "layered_throw", "throw_ring": return "knife_fan"
		"heavy_throw", "throw_shove": return "throwing_axe"
		"fleet_roll", "featherstep", "lightfoot", "slipstream", "double_jump": return "wind_font"
		"parry_master", "braced_guard", "hard_target": return "shield_buckler"
		"bulwark", "shield_wall": return "shield_tower"
		"spell_siphon", "arcane_focus", "echo_cast": return "focus_skull_life"
		"coral_amulet", "adrenaline_amulet", "lucky_charm": return "pendant"
	if id.begins_with("ring_of_") or id.ends_with("_ring"):
		return "ring"
	var row := Mods.get_mod(id)
	var tags: Array = row.get("tags", [])
	for family in ["dagger", "two_hand", "sword", "bow", "shield", "staff", "melee", "ranged"]:
		if tags.has(family):
			return family_piece(family)
	if Mods.chest_surfaces_of(id).has(Mods.CHEST_SPEED):
		return "armor_leather_feet"
	match str(row.get("family", "")):
		Mods.FAMILY_SHOT: return "shaft"
		Mods.FAMILY_HAND: return "sword_short"
		Mods.FAMILY_ABILITY: return "focus_tome"
	return "pendant"
