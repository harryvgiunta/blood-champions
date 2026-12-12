extends RefCounted
## One rank, before gear and run modifiers. In particular, show full draw for
## arrows, damage per second for a ray, and each cut's share for a wave.
const Rules = preload("res://scripts/ability_rules.gd")
const Elements = preload("res://scripts/elements.gd")

var element := ""
var tint := Color.WHITE
var status := ""
var outcome: String
var trigger: String
var cost: String
var _short_trigger: String


func _init(row: Dictionary, rank: int, staff_cast: bool) -> void:
	var id := str(row.id)
	var power := Rules.proc_power(id, rank)
	var odds := String.num(Rules.proc_chance(id, rank) * 100.0, 1) + "%"
	cost = String.num(float(row.stamina_cost), 2)
	var event := "main-hand swing"
	if Rules.on_melee_hit(row):
		event = "melee hit"
	elif Rules.on_shield_block(row):
		event = "shield block"
	elif Rules.type_of(row) == Rules.TYPE_BOW:
		event = "primary shot"
	elif Rules.type_of(row) == Rules.TYPE_STAFF:
		event = "staff swing or cast"
	elif Rules.type_of(row) == Rules.TYPE_ANY and Rules.is_spell(row):
		event = "main attack or staff cast"
	trigger = "%s chance per %s" % [odds, event]
	_short_trigger = "%s per %s" % [odds, event]
	if staff_cast and Rules.is_spell(row):
		trigger = "Right click: guaranteed when affordable\n%s chance per staff swing" % odds
		_short_trigger = "Right click: 100%% if affordable · %s per swing" % odds

	var effect: Dictionary = row.get("effect", {})
	var damage := Rules.damage_for(row, null) * power
	element = str(row.element)
	tint = Elements.tint(element)
	if damage > 0.0:
		var benefit := Elements.summary(element)
		if effect.has("poison_dps"):
			# This arrow replaces the standard dose; it doesn't apply both.
			benefit = "Poison: %s damage/s for %ss at full draw. Slows %d%%." % [
				_num(float(effect.poison_dps) * power), _num(effect.poison_seconds), Elements.POISON_SLOW * 100]
		status = "%s · %s Max %d stacks." % [element.capitalize(), benefit, Elements.CAP]
		if element == Elements.ICE:
			status += " Freeze cooldown: %ds." % Elements.FREEZE_REST
	outcome = _result(row, effect, power, damage)
	if damage == 0.0: outcome = element.capitalize() + " · " + outcome


func stats() -> String:
	# Non-damaging techniques already lead with their outcome instead of a status.
	var activation := "%s\nBase stamina cost: %s" % [trigger, cost]
	return activation if status.is_empty() else outcome + "\n" + activation


func compact() -> String:
	return "%s\n%s · Base cost: %s stamina" % [outcome, _short_trigger, cost]


func description() -> String:
	return compact() if status.is_empty() else compact() + "\n" + status


static func _num(value: float) -> String:
	return String.num(value, 2)


static func _result(row: Dictionary, effect: Dictionary, power: float, damage: float) -> String:
	var hit := _num(damage) + " base damage"
	var kind := str(effect.get("kind", ""))
	match kind:
		"ward":
			return "Absorb %s%% of each hit for %ss. Pay %s stamina per damage absorbed." % [
				_num(float(effect.absorb) * 100.0), _num(float(effect.seconds) * power), _num(effect.stamina_scale)]
		"":
			if row.id == "dash":
				return "Dash %s m toward your aim instead of striking." % _num(11.0 * power)
			return "Charge forward at double speed for %ss." % _num(row.travel_seconds)
		"weapon_imbue":
			return "Ignite or refresh for %d sec. Further melee hits burst for %s in %s m. Right click: Fireball." % [
				int(effect.seconds), hit, _num(effect.splash_radius)]
		"beam":
			return "Channel a %s m ray for %ss: %s/s in %ss ticks." % [
				_num(effect.range), _num(row.duration), hit, _num(effect.tick_seconds)]
		"backstab":
			return "Blink behind your aimed target and stab for %s." % hit
		"projectile":
			var pierce := int(effect.pierce)
			if effect.radius > 0.0:
				var through := "Pierce %d, then burst" % pierce if pierce > 0 else "Burst on impact"
				return "%s in a %s m radius · %s" % [through, _num(effect.radius), hit]
			return "Hit up to %d foes in a line · %s per hit" % [pierce + 1, hit]
		"barrage", "volley", "piercing_shot":
			var shots := int(effect.get("shots", 1))
			var action := "Single shot"
			if kind == "piercing_shot":
				action = "Shoot through up to %d foes" % (int(effect.pierce) + 1)
			elif shots > 1:
				action = "%d-shot %s" % [shots, "fan" if kind == "volley" else "barrage"]
			return "%s · %s per hit at full draw" % [action, hit]
		"melee_wave":
			var cuts := PackedStringArray()
			for share: float in effect.wave_scales:
				cuts.append(_num(damage * share))
			return "Sweeping cuts: %s base damage in order · %d foes per cut" % [
				" / ".join(cuts), int(effect.victims_per_wave)]
		"melee_ring", "melee_arc":
			if effect.get("path_damage", false):
				return "Lunge %s m · %s once per foe in your path" % [_num(effect.dash_distance), hit]
			var strikes := 0
			for cue: Dictionary in row.cues:
				if cue.cue in ["arc", "ring"]: strikes += 1
			var action := "Strike all around you (%s m)" % _num(effect.radius)
			if kind == "melee_arc":
				action = "Strike a %d° arc (%s m)" % [int(effect.arc_degrees), _num(effect.radius)]
			if strikes > 1:
				action += " %d times" % strikes
				hit += " each"
			if effect.get("stagger", 0.0) > 0.0:
				hit += " · %ss stagger" % _num(effect.stagger)
			if effect.get("require_sight", false):
				hit += " · Cover blocks it"
			return "%s · %s" % [action, hit]
	return hit
