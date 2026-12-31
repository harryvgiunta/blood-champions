extends Node3D
## Humanoid presentation for the camp's watchers.
##
## A watcher is one of the wood's three creatures - the Hollow warden, the
## Ossuary stalker or the Gallowsroot - standing on the warband's own rig: the
## ranger's 65 bones, fitted steps, authored swing, guard, flinch and fall, and
## a body skin made from the creature's own mesh (`tools/prepare_watcher_skins.py`
## fits that mesh onto this skeleton, so the skin *is* the creature and the
## clips are a human's). That is the whole point of this node: the wood's mobs
## used to play six creature clips and read as stop-motion in a fight, and now
## they trade blows with the same shoulders, hips and feet the warband does.
##
## The mob still owns the fight - `DevilMob` decides when a body notices, winds
## up, strikes, guards, staggers and dies - and this node answers the same API
## the creature sampler did, so no scene had to change:
##
##   * `set_motion` drives the fitted rig's distance-based gait;
##   * `set_combat` samples the chosen stroke against the mob's windup, strike
##     and recovery clocks, including a replica joining partway through;
##   * `set_poise` raises the authored guard loop and folds the body into the
##     crouch a crouch-armed variant rests in;
##   * `die` hands the skeleton to the shared ragdoll, exactly as a ranger's
##     corpse does.
##
## Nothing here decides damage, sight, reach or reward. It decides how a body
## that has already decided looks while it does it.

const DevilVisual = preload("res://scripts/devil_mob_visual.gd")
const WatcherRig = preload("res://scripts/warband/watcher_fitted_rig.gd")
const CorpsePhysics = preload("res://scripts/corpse_physics.gd")
const Catalog = preload("res://scripts/player_state.gd")
const MobLod = preload("res://scripts/mob_lod.gd")
const Perf = preload("res://scripts/perf_probe.gd")
const MASK_PAINT = preload("res://assets/characters/watchers/watcher_masks_albedo.png")
const MASK_NORMAL = preload("res://assets/characters/watchers/watcher_masks_normal.png")
const MASK_ORM = preload("res://assets/characters/watchers/watcher_masks_orm.png")

## The watcher species, by the mob id a scene sets: the skin the fit tool
## exported, the creature GLB whose PBR atlases it borrows (the skin ships no
## images of its own), and the measured fit scale - the creature's neck height
## over the ranger's, which is both how the skin was authored and how tall the
## body stands at runtime. `tests/watcher_variants_regression.gd` compares the
## three skin numbers against the exported metadata.
##
## The Hollow runt wears the warden's own skin and its own atlases: it is the same
## creature, younger, so its fit is the warden's measured one and its size comes
## from the variant's silhouette (`cage_watcher.VARIANTS`, 0.58-0.70 against the
## full bodies' 0.88-1.30) rather than from a second export.
const SPECIES := {
	"hollow_warden": {
		"skin": "res://assets/characters/watchers/ironwood_watcher_hollow_warden.glb",
		"materials": "res://assets/characters/forest/ironwood_hollow_warden.glb",
		"node": "Watcher_HollowWarden",
		"fit": 1.1312,
		"display": "Hollow warden",
	},
	"ossuary_stalker": {
		"skin": "res://assets/characters/watchers/ironwood_watcher_ossuary_stalker.glb",
		"materials": "res://assets/characters/forest/ironwood_ossuary_stalker.glb",
		"node": "Watcher_OssuaryStalker",
		"fit": 1.0260,
		"display": "Ossuary stalker",
	},
	"gallowsroot": {
		"skin": "res://assets/characters/watchers/ironwood_watcher_gallowsroot.glb",
		"materials": "res://assets/characters/forest/ironwood_gallowsroot.glb",
		"node": "Watcher_Gallowsroot",
		"fit": 1.1444,
		"display": "Gallowsroot",
	},
	"hollow_runt": {
		"skin": "res://assets/characters/watchers/ironwood_watcher_hollow_warden.glb",
		"materials": "res://assets/characters/forest/ironwood_hollow_warden.glb",
		"node": "Watcher_HollowWarden",
		"fit": 1.1312,
		"display": "Hollow runt",
	},
}
## A watcher is a warden whatever an older scene sets.
const WARDEN_ID := "hollow_warden"

## Three families of strokes, with a forehand and a backhand path for the sweep.
const SWINGS := DevilVisual.SWINGS

## Nominal clock of the fitted rig; the sampler maps the actual contact window
## of each variant onto the strike, rather than treating 55% as every clip's hit.
const BLADE_IMPACT_SHARE := DevilVisual.BLADE_IMPACT_SHARE
const STRIKE_DAMAGE_SHARE := DevilVisual.STRIKE_DAMAGE_SHARE
const SWING_STATES := ["WINDUP", "STRIKE", "RECOVER"]

## The rig's flinch is a pose, not a clip: `Archer._apply_hit_react_pose` runs for
## this long and eases out over 0.42 s.
const FLINCH_SECONDS := 0.34

## A stalking watcher hunches without dropping into the rig's full squat.
const CROUCH_AMOUNT := 0.62

## Where a body is aimed at: the chest of the authored rig, in metres, times the
## rendered height. Every skin is fitted onto that same rig, so one fraction is
## honest for a stalker and a warden alike.
const CHEST_HEIGHT := 1.50
const FRONT_RANGE := 5.0

var mob_id := WARDEN_ID
var profile: Dictionary = {}
## The rig wearing the skin.
var rig
## The silhouette multiplier this variant was built to, before the species' own
## fit scale.
var silhouette := 1.0

var _species := WARDEN_ID
var _attack := ""
var _state := ""
var _dead := false
## Elevation of the ballistic line. Tracking and locking it belongs to the bow
## controller; this is just the pitch the rig shows on the authority and guest.
var bow_pitch := 0.0
var _blocking := false
var _crouched := false
var _tint := Color.WHITE
var _paint: Array[StandardMaterial3D] = []
var _base: Array[Color] = []
var _held_item := ""
## The piece in the left hand: "" for every watcher but the road's shield-bearing
## runts, whose board is strapped on and shown on the rig.
var _held_off := ""
var _band := -1
## Whether the last distance reading was inside `MobLod.POSE_NEAR`: a rig in a
## hall poses every other frame, one at arm's length every frame.
var _near := true
var _last_stride := 1
var _parked := false
var _mob # Optional for a detached visual; gameplay parents it under DevilMob._body.



func _ready() -> void:
	name = "WatcherVisual"
	_species = str(mob_id) if SPECIES.has(str(mob_id)) else WARDEN_ID
	var spec: Dictionary = SPECIES[_species]
	var actor := get_parent().get_parent()
	if actor is CharacterBody3D and "replica" in actor:
		_mob = actor
	rig = WatcherRig.new()
	rig.name = "WatcherRig"
	# One facing, one quarry: the mob turns this body itself, and the walk cycle
	# may pose the legs but must not snap it onto its velocity while it circles.
	rig.heading_locked = true
	# One piece, built when it is handed over: a watchman carries the club it was
	# given and nothing else, and thirteen weapons per body is ten thousand nodes
	# in a wood that already holds sixty of them.
	rig.sparse_props = true
	# Its pose is only ever looked at: the brain lands the blows, so the rig may
	# pose more coarsely where the camera cannot see it well.
	rig.view_paced = true
	rig.body_skin = {"path": str(spec["skin"]), "node": str(spec["node"]),
		"height": _fit() * silhouette}
	add_child(rig)
	rig.fit_contacts(_species)
	_dress_surfaces()


## The species this body is, and the creature it is wearing.
func species() -> String:
	return _species


func species_display() -> String:
	return str((SPECIES[_species] as Dictionary).get("display", _species))


## The measured fit scale of the skin this body wears.
func fit_scale() -> float:
	return _fit()


# --- the mob surface --------------------------------------------------------

## Use the spawn identity, not a process-local instance id, for the starting
## foot. Bodies keep different phases without changing the baked stride length.
func configure_gait(actor_seed: int, speed_scale: float = 1.0) -> void:
	var walk := float(profile.get("walk_speed", 1.35)) * speed_scale
	var run := float(profile.get("run_speed", 3.60)) * speed_scale
	rig.configure_gait(walk, run, lerpf(walk, run, 0.42), actor_seed)


func contact_length() -> float:
	return rig.contact_length(true) if rig.weapon in ["sword", "dagger"] else 0.0


func set_support_normal(normal: Vector3) -> void:
	rig.set_support_normal(normal)


## The legs and the gait. Called on every mob tick; the rig's own physics clock
## advances the authored cycle between them.
func set_motion(velocity: Vector3, grounded: bool) -> void:
	if not is_instance_valid(rig):
		return
	# A view-paced rig poses from the drawn frame, after this tick, so its turn is
	# taken there (`Archer._process`); solving it here would be thrown away.
	rig.aim_at(_forward_point(), not rig.view_paced)
	rig.read_playout = _mob != null and _mob.replica
	rig.set_locomotion(velocity, grounded)


## The authority owns the clock, even if the first state received is STRIKE.
func set_combat(state: String, time: float) -> void:
	var previous := _state
	_state = state
	if not is_instance_valid(rig):
		return
	if _dead:
		return
	if state == "DEAD":
		die()
		return
	rig.sample_invocation(state, time, profile)
	if state in SWING_STATES:
		if rig.weapon == "bow":
			_sample_bow(state, time)
		elif rig.weapon in ["sword", "dagger"]:
			rig.sample_mob_melee(str(SWINGS.get(_attack, "overhead")), state, time,
				_windup(), float(profile.get("strike", 0.20)), float(profile.get("recover", 0.65)))
	elif state == "STAGGER" and previous != state:
		_flinch()
	elif previous in SWING_STATES:
		if rig.has_melee("right"):
			rig.abort_melee("right")
		if rig.phase in ["DRAWING", "HOLDING"]:
			rig.cancel_draw()


## A held guard and the crouched rest. Both are stances the rig authors; the
## controller only says which one the body is in.
func set_poise(blocking: bool, crouched: bool) -> void:
	if blocking == _blocking and crouched == _crouched:
		return
	_blocking = blocking
	_crouched = crouched
	if not is_instance_valid(rig):
		return
	rig.set_blocking(blocking, -global_basis.z)
	rig.set_crouch(CROUCH_AMOUNT if crouched and not blocking else 0.0)


## The body is down: stop the authored clock and hand the skeleton to the shared
## ragdoll, the way every ranger corpse in the game falls.
func die(direction: Vector3 = Vector3.ZERO) -> void:
	if _dead:
		return
	_dead = true
	_state = "DEAD"
	_blocking = false
	_crouched = false
	if not is_instance_valid(rig):
		return
	rig.enter_corpse_pose()
	Perf.begin("corpse.limp")
	CorpsePhysics.start_limp(rig, direction)
	Perf.end()


func is_dead() -> bool:
	return _dead


func get_clip_name() -> String:
	return rig.current_clip() if is_instance_valid(rig) else ""


## Range budget, on the same bands every body in the wood uses: the rig is the
## heaviest thing in the world, so past `MobLod.ANIMATE_DISTANCE` it stops
## evaluating tracks and past `SHADOW_DISTANCE` it stops casting.
func set_distance(distance: float) -> void:
	var band := MobLod.band(distance)
	var near := distance <= MobLod.POSE_NEAR
	var is_boss := _mob != null and bool(_mob.get_meta(&"roguelite_boss", false))
	var stride := MobLod.crowd_pose_stride(distance, band, is_boss)
	if band == _band and near == _near and stride == _last_stride:
		return
	_band = band
	_near = near
	_last_stride = stride
	_apply_clock()


## Parked by the culler: the body is hidden and parked, so the rig must stop
## posing too - an invisible rig that keeps sampling tracks is the same cost as
## a visible one.
func set_parked(parked: bool) -> void:
	if parked == _parked:
		return
	_parked = parked
	_apply_clock()


func _apply_clock() -> void:
	if not is_instance_valid(rig) or _dead:
		return
	rig.set_gait_clock(not _parked and _band < 2)
	# Past the shadow band the body is a figure across a room - a den asleep
	# next door, a hunter still closing - and keeps its authored cycle on the mid
	# tick budget's clock. Under heavy Level 50 crowds, adaptive stride & shadow
	# trimming keep 50+ mobs smooth while bosses keep crisp detail.
	rig.set_pose_stride(_last_stride)
	var is_boss := _mob != null and bool(_mob.get_meta(&"roguelite_boss", false))
	rig.set_shadow_casting(not _parked and (_band <= 0 and (is_boss or MobLod.crowd_count < 32)))


# --- the fight --------------------------------------------------------------

## An archer holds until an actual shot is booked (a trunk can still deny it).
## A skipped windup snapshot can join a draw; recovery without a loose lets
## the string down rather than inventing a shot or holding forever.
func _sample_bow(state: String, time: float) -> void:
	if state == "RECOVER":
		if rig.phase in ["DRAWING", "HOLDING"]:
			rig.cancel_draw()
		return
	var impact := _windup() + float(profile.get("strike", 0.20)) * STRIKE_DAMAGE_SHARE
	var elapsed := time if state == "WINDUP" else _windup() + time
	if rig.phase != "DRAWING" and rig.phase != "HOLDING":
		if state == "STRIKE" and elapsed >= impact:
			return # Never re-nock a shaft that already left.
		rig.finish_recovery()
		rig.begin_draw()
	# The body supplies elapsed time even between packet corrections. Let it
	# pull the string, rather than also advancing the bow's player charge clock.
	rig.charge_frozen = true
	if rig.phase == "DRAWING":
		# Joining mid-draw needs the raised shoulder AND the pulled string.
		rig._phase_time = elapsed
	rig.draw_amount = clampf(elapsed / maxf(impact, 0.001), 0.0, 1.0)


func _windup() -> float:
	return maxf(0.0, float(profile.get("effective_windup", profile.get("windup", 0.55))))


## Nominal duration used by the fitted sampler; useful to inspect a live swing.
func _swing_seconds() -> float:
	return maxf(0.08, (_windup() + float(profile.get("strike", 0.20)) * STRIKE_DAMAGE_SHARE)
		/ BLADE_IMPACT_SHARE)


## A real blow breaks the swing, the draw and the guard: the body takes the
## recoil instead of finishing the cut.
func _flinch() -> void:
	if not is_instance_valid(rig):
		return
	rig.cancel_draw()
	rig.abort_melee("right")
	rig.set_hit_react(FLINCH_SECONDS)


func cast_origin() -> Vector3:
	# The club stays in the right hand; a bow leaves the string hand free.
	rig._update_pose(0.0)
	return rig.string_hand.global_position if rig.weapon == "bow" else rig.bow_hand.global_position


func refresh_strike_pose() -> void:
	rig._update_pose(0.0)


## Loosed the visual string. The arrow itself belongs to the mob that fired it,
## so this only plays the release.
func release_bow() -> void:
	if is_instance_valid(rig) and rig.weapon == "bow":
		rig.release_string()


## Where a shaft leaves the body: the real bow when one is in hand, else chest
## height a hand's width ahead of the body. The bow is only trusted when the
## skeleton was solved this frame - a view-paced rig poses when the camera asks,
## and a shaft that left from a pose three frames old would leave from the wrong
## place.
func bow_origin() -> Vector3:
	if is_instance_valid(rig) and rig.weapon == "bow" and is_instance_valid(rig.active_bow) \
			and rig.pose_is_current():
		return rig.get_arrow_origin()
	return global_position + Vector3.UP * (CHEST_HEIGHT * 0.86 * _height()) - global_basis.z * 0.45


# --- the piece in the hand --------------------------------------------------

## Arm this body with a catalog piece: the rig holds the real model the warband
## holds - the club, the shiv, the branch, the shortbow - through its own weapon
## slots, so the piece is gripped by the hand bones and follows every clip.
func set_held_weapon(item_id: String) -> void:
	if item_id == _held_item:
		return
	_held_item = item_id
	_dress_weapon()


## The catalog id the rig is actually holding, or "" when the hand is empty.
func held_item() -> String:
	if _held_item.is_empty() or not is_instance_valid(rig):
		return ""
	var item: Dictionary = Catalog.ITEMS.get(_held_item, {})
	match str(item.get("kind", "")):
		"bow":
			return _held_item if rig.weapon == "bow" else ""
		"dagger":
			return _held_item if rig.weapon == "dagger" else ""
		"sword":
			return _held_item if rig.weapon == "sword" else ""
	return ""


## Strap a board to the left hand, or clear it. Only a shield is honoured: a
## watcher's off hand carries a board and nothing else, and a piece the rig cannot
## hold one-handed is refused by `Archer.set_shield` itself.
func set_held_off(item_id: String) -> void:
	if item_id == _held_off:
		# Still the same hand, but the piece in the other one may have changed:
		# a board is only legal beside a one-hander, and `set_shield` decides that.
		_dress_off()
		return
	_held_off = item_id
	_dress_off()


## True while the board is actually strapped to the rig's left arm.
func shield_up() -> bool:
	return is_instance_valid(rig) and bool(rig.shield_equipped)


func _dress_off() -> void:
	if _dead or not is_instance_valid(rig):
		return
	var item: Dictionary = Catalog.ITEMS.get(_held_off, {})
	if str(item.get("kind", "")) != "shield":
		rig.set_shield(false)
		return
	rig.set_shield_variant(rig.shield_variant_for(_held_off))
	rig.set_shield(true)


func _dress_weapon() -> void:
	if _dead or not is_instance_valid(rig):
		return
	var item: Dictionary = Catalog.ITEMS.get(_held_item, {})
	var kind := str(item.get("kind", ""))
	var index := int(item.get("index", 0))
	# A watcher swings one piece: no staff, no focus, no off-hand blade. The left
	# hand is the board's (`_dress_off`), and it is dressed after this so a change
	# of weapon never takes the board off a body that still holds it.
	rig.set_staff(0, false)
	rig.set_off_focus("", 0, false)
	rig.set_off_weapon("", 0, false)
	match kind:
		"sword":
			rig.set_sword(index)
			rig.set_weapon("sword")
		"dagger":
			rig.set_dagger_index(index)
			rig.set_weapon("dagger")
		"bow":
			rig.set_bow(index)
			rig.set_weapon("bow")
		_:
			rig.set_weapon("none")
	_dress_off()


# --- the variant's own dial -------------------------------------------------

## The body's build: the creature's fit scale times the variant's silhouette.
func set_silhouette(scale: float) -> void:
	silhouette = clampf(scale, 0.50, 2.00)
	if is_instance_valid(rig):
		rig.set_body_height(_fit() * silhouette)


## The paint: every surface of the skin is the body's own copy, so tinting one
## warden cannot repaint the one beside it.
func set_tint(tint: Color) -> void:
	_tint = tint
	for index in _paint.size():
		_paint[index].albedo_color = _base[index] * _dye(_paint[index].resource_name)


func tint() -> Color:
	return _tint


## The height the body is actually drawn at, relative to the authored ranger rig.
func body_scale() -> float:
	return rig.body_scale() if is_instance_valid(rig) else _fit() * silhouette


# --- the authored vocabulary ------------------------------------------------

## The swings this body can be told to play.
func attack_names() -> Array[String]:
	var out: Array[String] = []
	for name in SWINGS.keys():
		out.append(str(name))
	out.sort()
	return out


## The rig clip one of those swings plays, for whoever promises a scene it will
## be shown (and for the regression that asks the asset whether it exists).
func attack_clip(name: String) -> String:
	return _clip_for(str(SWINGS.get(name, "")))


func _clip_for(variant: String) -> String:
	if not is_instance_valid(rig):
		return ""
	if variant in ["diagonal_left", "diagonal_right"]:
		# `Archer._melee_clip_for`: a diagonal reuses the authored heavy clip.
		return "Sword_Overhead"
	if variant == "stab":
		return "Dagger_Stab"
	return "Sword_High_Chop" if rig.swings_two_handed() else "Sword_Overhead_OneHand"


func block_clip() -> String:
	if is_instance_valid(rig) and rig.swings_two_handed():
		return "Sword_Block_Loop"
	return "Sword_Block_Loop_OneHand"


## The recoil is a pose on this rig, not a clip: an empty name is honest.
func stagger_clip() -> String:
	return ""


func crouch_clip() -> String:
	return "Crouch_Idle_Loop"


func current_attack() -> String:
	return _attack


func set_attack(name: String) -> void:
	_attack = name


func has_clip(clip: String) -> bool:
	return is_instance_valid(rig) and rig.has_clip(clip)


# --- hit zones and blood ----------------------------------------------------

func head_hitbox_center() -> Vector3:
	if is_instance_valid(rig):
		return rig.head_hitbox_center()
	return global_position + Vector3.UP * _height()


func head_hit_profile() -> Vector2:
	if is_instance_valid(rig):
		return rig.head_hit_profile()
	return Vector2(0.34, 0.14) * _height()


## The skinned monster the blood field measures: the creature's own cloth over
## the live skeleton, so a stain lands on the coat a blade went through.
func blood_anchor() -> Node3D:
	var root: Node3D = rig.skin_root() if is_instance_valid(rig) else null
	return root if root != null else self


## Where the blow came from: the right hand on the belt to the piece's haft.
func strike_hand_position() -> Vector3:
	if not is_instance_valid(rig):
		return global_position
	return rig.get_blade_tip("right")


# --- dressing ---------------------------------------------------------------

func _fit() -> float:
	return float((SPECIES[_species] as Dictionary).get("fit", 1.0))


func _height() -> float:
	return rig.body_scale() if is_instance_valid(rig) else _fit() * silhouette


## A point in front of the body at chest height: what the rig's own aim solve
## turns the chest onto while it cuts, so a watcher holds its quarry instead of
## its walk direction.
func _forward_point() -> Vector3:
	var forward := -global_basis.z
	var chest := global_position + Vector3.UP * (CHEST_HEIGHT * _height())
	if rig.weapon == "bow":
		# Aim well down the line, not at a point five metres from the chest:
		# the bow is offset at the shoulder and would visibly converge inward.
		return chest + (forward * cos(bow_pitch) + Vector3.UP * sin(bow_pitch)) * 40.0
	return chest + forward * FRONT_RANGE + Vector3.UP * FRONT_RANGE * tan(float(profile.get("pose_pitch", 0.0)))


## Give every surface of the skin the creature's own material, copied so the
## tint is this body's.
func _dress_surfaces() -> void:
	var sources := DevilVisual.source_palette(str(SPECIES[_species].materials)).named
	_paint.clear()
	_base.clear()
	if not is_instance_valid(rig):
		return
	for mesh in rig.skin_meshes():
		if mesh == null or mesh.mesh == null:
			continue
		for surface in mesh.mesh.get_surface_count():
			# Recut panels may be emitted in a different order from the native
			# forest mesh. Never bind e.g. the socket atlas to a cloth panel.
			var slot := mesh.mesh.surface_get_material(surface) as Material
			var source := sources.get(slot.resource_name) as StandardMaterial3D
			if source == null:
				continue
			var tuned := source.duplicate() as StandardMaterial3D
			if tuned == null:
				continue
			tuned.albedo_color *= _atlas_gain(source.resource_name)
			tuned.resource_name = source.resource_name
			tuned.vertex_color_use_as_albedo = true
			tuned.vertex_color_is_srgb = false
			if source.resource_name == "Forest_Ember":
				tuned.emission_energy_multiplier = 0.74
			elif source.resource_name == "Forest_Void":
				# The fitter reserves this head-only surface for the carved mask
				# and its sockets. Never change the bark on a coat to dress a face.
				tuned.albedo_color = Color.WHITE
				tuned.albedo_texture = MASK_PAINT
				tuned.normal_enabled = true
				tuned.normal_texture = MASK_NORMAL
				tuned.normal_scale = 1.0
				tuned.roughness = 1.0
				tuned.roughness_texture = MASK_ORM
				tuned.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
				tuned.ao_enabled = true
				tuned.ao_texture = MASK_ORM
				tuned.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
				tuned.metallic_specular = 0.34
				tuned.emission_enabled = false
			tuned.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			mesh.set_surface_override_material(surface, tuned)
			_paint.append(tuned)
			_base.append(tuned.albedo_color)
			tuned.albedo_color *= _dye(source.resource_name)


## Dye soaks into cloth, less into hide. Bone, smoke-black horn and wood
## keep their own pigments instead of inheriting a purple or green wash.
func _dye(surface_name: String) -> Color:
	match surface_name:
		"Forest_Cloth": return _tint
		"Forest_Leather", "Forest_Moss": return Color.WHITE.lerp(_tint, 0.55)
		"Forest_Bark", "Forest_Antler": return Color.WHITE.lerp(_tint, 0.22)
	return Color.WHITE


## Multipliers on the authored sRGB maps, not flat replacement colours. The
## warden's grave-cloth is only about RGB(36, 21, 25) before light or dye;
## pull its woven folds up to charcoal. The other two wear lighter sackcloth
## over brown hide. Keep the hood cavity and the stalker's sockets black.
func _atlas_gain(surface_name: String) -> Color:
	match surface_name:
		"Forest_Cloth":
			if _species == WARDEN_ID or _species == "hollow_runt":
				return Color(2.28, 3.46, 3.28)
			return Color(1.60, 1.94, 2.04)
		"Forest_Leather": return Color(1.26, 1.46, 1.55)
		"Forest_Bark": return Color(1.13, 1.19, 1.14)
		"Forest_Moss": return Color(1.36, 1.48, 1.31)
		"Forest_Antler": return Color(0.86, 0.93, 0.97)
		"Forest_Bone": return Color(0.93, 0.94, 0.92)
	return Color.WHITE

