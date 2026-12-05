class_name Sfx
extends RefCounted
const ItemPassives = preload("res://scripts/item_passives.gd")
const Library = preload("res://scripts/audio/sfx_library.gd")
## The combat sound vocabulary, resolved from the thing that swung.
##
## Call sites say what happened ("a blade landed here"), never which file to
## play: this class owns the weapon reading (dagger, blunt, two-handed, blade)
## and hands the event name to the `Audio` autoload. Every entry point is a
## no-op when the autoload is absent, so a headless regression that runs a scene
## without the audio manager still exercises the same combat paths.
##
## A dagger is its own reading, not a small sword. It is the fastest weapon in
## the game (a 0.5 s swing, and the shank passive makes it 0.167 s), so a sword's
## 0.3 s whoosh arriving under every stab reads as a greatsword being swung by a
## man with a knife. The dagger gets its own short takes, a quieter level and a
## brighter pitch - the same recordings, cut to the flick.

## Catalog pieces that are blunt: the makeshift club, the whole tree limb, and
## both staves. Everything else that cuts or pokes is a blade.
const BLUNT_ITEMS := ["club_makeshift", "branch_heavy", "staff_fire", "staff_bone"]
## Catalog pieces that need both hands. The one-handed club gets a shorter
## wake from the heavy material rather than a steel edge hissing past.
const TWO_HAND_ITEMS := ["sword_great", "branch_heavy", "staff_fire", "staff_bone"]
## Catalog pieces swung one-handed from a blade that is barely a blade.
const DAGGER_ITEMS := ["dagger_iron", "dagger_ironwood", "dagger_throwing"]
## `Archer.shield_variant` of the wooden shield (`State.ITEMS["shield_wood"]`):
## the one guard that answers a blow with wood instead of steel.
const WOODEN_SHIELD := 3
## What a weapon reads as when nothing else can say: an empty answer, not a
## guess at a catalog index.
const UNARMED := {"two_handed": false, "blunt": false, "dagger": false}
const STAFF := {"two_handed": true, "blunt": true, "dagger": false, "staff": true}

## A bounded sliding window, per listener, not a cooldown on a combatant. A
## roomful of jaws can't spend the entire world pool on one physics step. Two
## collinear Echo contacts at the same patch also read as one material hit.
class Chorus:
	var _times := PackedInt64Array()
	var _points := PackedVector3Array()
	var _events := PackedStringArray()
	var _head := 0
	var _window: int

	func _init(capacity: int, window_ms: int) -> void:
		_window = window_ms
		_times.resize(capacity)
		_times.fill(-window_ms)
		_points.resize(capacity)
		_events.resize(capacity)

	func admit(event: String, at: Vector3, now: int) -> bool:
		if now - _times[_head] < _window:
			return false
		for i in _times.size():
			if now - _times[i] < _window and _events[i] == event \
					and _points[i].distance_squared_to(at) < 0.36:
				return false
		_times[_head] = now
		_points[_head] = at
		_events[_head] = event
		_head = (_head + 1) % _times.size()
		return true

static var _brood_moves := Chorus.new(4, 140)
static var _fuses := Chorus.new(3, 100)
static var _ruptures := Chorus.new(3, 100)
static var _spell_hits := Chorus.new(4, 90)
# Several grazes down one lane must not spend the terminal impact's slots.
static var _spell_passes := Chorus.new(2, 90)
static var _shaft_hits := Chorus.new(4, 100)
static var _demon_casts := Chorus.new(3, 100)
## One host session joins this group while a field is mounted. Offline and
## on a guest it has no members; Sfx never holds a network/scene reference.
const FIELD_SOUND_SENDERS := &"field_sound_senders"

## Intact material / terminal receipt. Never fall back to a UI latch.
const RELICS := {
	"powder_keg": ["block_wood", "keg"],
	"life_font": ["tap_stone", "water"],
	"wind_font": ["tap_stone", "wind"],
	"guild_cache": ["tap_iron", "coins"],
	"breach_seal": ["tap_stone", "rift"],
}

## Stages are performed once, never inferred from a flight. A continuing
## contact sheds a sliver of heat or bone; the terminal hit spends the mass.
const RITES := {
	"fireball": {"cast": "cinder_loose", "pass": "lance_chip", "impact": "cinder_land"},
	"hellfire_breath": {"cast": "cinder_loose"},
	"ember_rain": {"impact": "cinder_land"},
	"cinder_lance": {"cast": "lance_loose", "pass": "lance_chip", "impact": "lance_stop"},
	"bone_spear": {"cast": "marrow", "pass": "bone_chip", "impact": "bone_break"},
	"grave_bloom": {"cast": "grave_seed", "pass": "bone_chip", "impact": "grave"},
	"orrery_seed": {"cast": "lance_loose", "pass": "tap_iron", "impact": "rift"},
	"fire_ray": {"beam": "ray"},
	"ember_ward": {"ward": "ember_fold"},
	"energy_shield": {"ward": "ward"},
	"focus": {"ward": "focus_lock"},
	"stone_skin": {"ward": "stone_lock"},
}


## Play one loud noise through the manager, at a world point when one is given.
static func play(event: String, at: Variant = null) -> void:
	if at is Vector3 and not at.is_finite():
		return
	var audio := _audio()
	if audio == null:
		return
	audio.play_event(event, at)


## A menu or panel tick: the player's own hand, so it is flat and quiet.
static func ui_click(_at: Variant = null) -> void:
	play("ui_click")


## The soul changing bodies. One per real change of mercenary, at the body the
## soul just stepped into.
static func body_swap(at: Variant = null) -> void:
	play("body_swap", at)


## A piece lifted off the ground, at the drop's position.
static func pickup(at: Variant = null) -> void:
	play("pickup", at)


## A weapon is on its way through the air. `hand` decides which blade of a dual
## pair swung, because the off hand may be the dagger; `variant` is the swing
## the melee already committed to, because a stab and a diagonal cut are not the
## same sound even with the same knife in hand.
static func swing(source: Variant, at: Variant = null, hand: String = "right",
		variant: String = "") -> void:
	var kind := kind_of(source, hand)
	if bool(kind.get("dagger")):
		# A stab is a push, not an arc: it gets the quietest take there is, so
		# the slit of the impact is what the blow is heard as.
		play("stab_dagger" if variant == "stab" else "swing_dagger", at)
		return
	if kind.get("staff", false):
		play("staff_air", at)
		return
	if bool(kind.get("blunt")) and not bool(kind.get("two_handed")):
		play("swing_haft", at)
		return
	play("swing_2h" if bool(kind.get("two_handed")) else "swing_1h", at)


## A blow got through: the blade opens a body, the club crushes one, and a
## dagger's cut is the same recording held small.
static func landed(source: Variant, at: Variant = null, hand: String = "right") -> void:
	var kind := kind_of(source, hand)
	if bool(kind.get("dagger")):
		play("hit_dagger", at)
	elif kind.get("staff", false):
		play("staff_knock", at)
	elif bool(kind.get("blunt")):
		play("hit_blunt", at)
	else:
		play("hit_blade", at)


## Steel met steel - or wood, or a knife. A parry rings; a held block answers
## with whatever the defender is actually holding: a wooden shield or a club
## thuds, a dagger whispers, and only an edged guard rings.
static func defense(at: Variant = null, parried: bool = false,
		defender: Variant = null) -> void:
	var guard: Variant = _guard_of(defender)
	if parried:
		# A stick or a club can turn a blade too, and it knocks rather than rings;
		# a dagger never parries, but if a weak guard is reported as one it must
		# still be the knife's whisper and not steel.
		var p_kind := kind_of(guard)
		if bool(p_kind.get("dagger")):
			play("block_dagger", at)
		elif bool(p_kind.get("blunt")):
			play("block_wood", at)
		else:
			play("parry", at)
		return
	if _property(guard, "shield_equipped") == true:
		if int(_property(guard, "shield_variant")) == WOODEN_SHIELD:
			play("block_wood", at)
			return
		play("block", at)
		return
	var kind := kind_of(guard)
	if bool(kind.get("dagger")):
		play("block_dagger", at)
		return
	if bool(kind.get("blunt")):
		play("block_wood", at)
		return
	play("block", at)


## The body (or its replica) owns the transition. No sound from polling its
## pose, and no RPC or scene nodes are created here.
static func brood(action: String, at: Vector3) -> void:
	match action:
		"jaw", "claw", "body": _play_crowd(action, at, _brood_moves)
		"prime": _play_crowd(action, at, _fuses)
		"burst": _play_crowd(action, at, _ruptures)


static func relic(kind: String, broken: bool, at: Vector3) -> void:
	if not at.is_finite() or not RELICS.has(kind):
		return
	# FieldRelics admits taps and chain breaks per seat; don't put a second
	# cooldown here that could swallow an already-admitted terminal receipt.
	var materials: Array = RELICS[kind]
	play(materials[int(broken)], at)


static func rite(ability_id: String, beat: String, at: Vector3, share_demon: bool = false) -> void:
	if not at.is_finite() or not RITES.has(ability_id):
		return
	var event := str(RITES[ability_id].get(beat, ""))
	if event.is_empty():
		return
	if share_demon:
		# Demon snapshots carry the stance, not the ignition/contact. Staff
		# seals use their own presentation wire and NEVER take this branch.
		field_sound(event, at, true)
		return
	if beat == "impact":
		_play_crowd(event, at, _spell_hits)
	elif beat == "pass":
		_play_crowd(event, at, _spell_passes)
	else:
		play(event, at)


static func _play_crowd(event: String, at: Vector3, chorus: Chorus) -> void:
	if not at.is_finite():
		return
	var audio := _audio()
	if audio == null:
		return
	# Don't let an inaudible room consume the whole budget before a near jaw.
	var view := audio.get_viewport()
	var ear: Node3D = view.get_audio_listener_3d()
	if ear == null:
		ear = view.get_camera_3d()
	var reach := float(Library.entry(event).get("max_distance", 80.0))
	if ear != null and ear.global_position.distance_squared_to(at) > reach * reach:
		return
	if chorus.admit(event, at, Time.get_ticks_msec()):
		audio.play_event(event, at)


static func arrow(at: Variant = null) -> void:
	play("arrow", at)


static func shaft_contact(at: Vector3, flesh: bool, shield: Object = null) -> void:
	var event := "arrow_land" if flesh else "tap_stone"
	if is_instance_valid(shield):
		event = "block_wood" if shield.get("variant") == WOODEN_SHIELD else "block"
	field_sound(event, at, true)


## Only these performed cues lack their own spectator presentation. The
## guest's arrow has mask zero; the guest's demons never simulate a spell.
## Remote calls use the default, so a received sound is never reannounced.
static func field_sound(event: String, at: Vector3, share: bool = false) -> void:
	if not at.is_finite():
		return
	var budget: Chorus
	match event:
		"arrow_land", "tap_stone", "block_wood", "block": budget = _shaft_hits
		"cinder_land": budget = _spell_hits
		"cinder_loose", "ray": budget = _demon_casts
		_: return # No arbitrary event names, UI, or second sound for staff/relic FX.
	if share:
		var tree := Engine.get_main_loop() as SceneTree
		if tree != null:
			# Send before the local distance cull: a guest may be nearer the hit.
			tree.call_group(FIELD_SOUND_SENDERS, &"report_field_sound", event, at)
	_play_crowd(event, at, budget)


static func thrown(at: Variant = null) -> void:
	play("throw", at)


## One boot. The soul's own step is the full take; anybody else's is the same
## recording heard small, and only from a few metres away.
static func footstep(foot: Vector3, local: bool) -> void:
	play("footstep" if local else "footstep_far", foot)


## Hand-specific weapon traits. A staff is blunt for defence, but its lighter
## swept shaft and hollow knock are not a club's attack material.
##
## Three shapes reach this: the ranger rig (`Archer`, which knows its own catalog
## index and which hand holds what), a mob with a catalog piece in hand
## (`held_weapon_id()` or the watcher's `weapon_item`), and a mob with a bare
## limb - which reads as a blade because nothing in the profile says otherwise.
static func kind_of(source: Variant, hand: String = "right") -> Dictionary:
	if source == null or not is_instance_valid(source):
		return UNARMED
	var item := ""
	if source.has_method("held_weapon_id"):
		item = str(source.held_weapon_id())
	if item.is_empty() and source.get("weapon_item") != null:
		item = str(source.get("weapon_item"))
	if not item.is_empty():
		if item in ["staff_fire", "staff_bone"]:
			return STAFF
		return {
			"two_handed": item in TWO_HAND_ITEMS,
			"blunt": item in BLUNT_ITEMS,
			"dagger": item in DAGGER_ITEMS,
		}
	# The rig answers for the hand that swung, which is the only way an off-hand
	# dagger behind a main-hand sword is heard as a dagger.
	if source.has_method("swing_weapon_class"):
		var blade_class := str(source.swing_weapon_class(hand))
		if blade_class == "dagger":
			return {"two_handed": false, "blunt": false, "dagger": true}
		if blade_class == "staff":
			return STAFF
		if blade_class == "blunt":
			# The club and the whole tree limb. The class is read per hand, so an
			# off-hand club is heard as wood beside a main-hand blade.
			return {"two_handed": source.has_method("swings_two_handed") \
				and bool(source.swings_two_handed()), "blunt": true, "dagger": false}
	if not source.has_method("swings_two_handed"):
		return UNARMED
	if source.get("staff_active") == true:
		return STAFF
	var index := 0
	if source.get("sword_index") != null:
		index = int(source.get("sword_index"))
	return {
		"two_handed": bool(source.swings_two_handed()),
		"blunt": ItemPassives.is_blunt_index(index),
		"dagger": false,
	}


## A property read that answers for anything: a missing property, a freed node
## and a plain number all answer null rather than taking the call down.
static func _property(source: Variant, property: String) -> Variant:
	if not is_instance_valid(source):
		return null
	return source.get(property)


## The thing that is actually holding the guard. An `ArenaActor` wears a rig and
## answers nothing about weapons itself, so the rig is what is read; a mob that
## carries its own piece answers for itself, and a bare body answers nothing.
static func _guard_of(defender: Variant) -> Variant:
	if not is_instance_valid(defender):
		return null
	if _property(defender, "shield_equipped") != null:
		return defender
	var rig: Variant = _property(defender, "rig")
	return rig if is_instance_valid(rig) else defender


static func _audio() -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("Audio")
	return null
