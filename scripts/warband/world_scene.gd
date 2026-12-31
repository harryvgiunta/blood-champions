extends Node3D
## BLOOD CHAMPIONS: the town and the run, in one continuous world.
## The host fields one campaign character per connected player. Guests build
## those same characters from the host's roster and simulate only prediction.

const ControllerScript = preload("res://scripts/warband/possession_controller.gd")
const SkillRunner = preload("res://scripts/skills/skill_runner.gd")
const MobSenses = preload("res://scripts/mob_senses.gd")
const PointerGate = preload("res://scripts/pointer_gate.gd")
const HudScript = preload("res://scripts/warband/warband_hud.gd")
## The `I` panel is the corpse screen, which extends the paperdoll: a living body's
## gear and a dead body's pockets are the same panel, so every equip path, the
## change signal and `is_open()` are unchanged.
const PaperdollScript = preload("res://scripts/warband/corpse_loot_panel.gd")
const GearDropScript = preload("res://scripts/warband/gear_drop.gd")
const TipsScript = preload("res://scripts/warband/warband_tips.gd")
const LootScript = preload("res://scripts/warband/loot_vacuum.gd")
const CrawlScript = preload("res://scripts/warband/crawl_to_safety.gd")
const ReviveScript = preload("res://scripts/warband/revive_channel.gd")
const WorldPingScript = preload("res://scripts/warband/world_ping.gd")
const Perf = preload("res://scripts/perf_probe.gd")
## The arena loop: the director that runs a wave campaign and the plate it reads.
const RogueliteDirectorScript = preload("res://scripts/roguelite/run_director.gd")
const RogueliteHudScript = preload("res://scripts/roguelite/roguelite_hud.gd")
## The host's debug console (`F9`): the arena's switches, the catalogues and
## the way between floors. Built with the plate so the world can answer a press
## before the first run.
const AdminConsoleScript = preload("res://scripts/roguelite/admin_console.gd")
## The thin bars over a wave's wounded bodies: one canvas item for the whole
## island, drawn only for hostiles that have taken damage.
const MobBarsScript = preload("res://scripts/roguelite/mob_health_bars.gd")
## The F12 overlay asks this world for its own line through the overlay's group.
const PerfOverlayScript = preload("res://scripts/perf_overlay.gd")
## The scene half of the item skills: one node for the whole campaign, exactly
## as `main.gd` keeps one for the frontier. Without it a warband body could start
## a skill's clock and never fire the arrow or the spell the clock was counting.
const AbilitiesScript = preload("res://scripts/warband/warband_abilities.gd")
const Elements = preload("res://scripts/elements.gd")
## The campaign's Escape window. The frontier's quick menu belongs to a level of
## that game; the world opens this one, which writes the same warband save and
## leaves for the same title.
const MenuScript = preload("res://scripts/warband/warband_menu.gd")
const TorchScript = preload("res://scripts/warband/torch_light.gd")
const TownScript = preload("res://scripts/warband/town_hub.gd")
const Contracts = preload("res://scripts/warband/warband_contracts.gd")
const State = preload("res://scripts/player_state.gd")
## Bows and thrown steel. The warband mode had no projectile spawner at all: a
## body could draw a bow, release it, and the arrow simply never existed. These are
## the same classes the frontier and the arena spawn, with the campaign's target
## layers.
const ArrowScript = preload("res://scripts/arrow.gd")
const ThrownScript = preload("res://scripts/thrown_weapon.gd")
const CombatScript = preload("res://scripts/combat.gd")
const CombatReceipts = preload("res://scripts/warband/combat_receipts.gd")
const SfxScript = preload("res://scripts/audio/sfx.gd")
const BloodFx = preload("res://scripts/blood_fx.gd")
const TerrainScript = preload("res://scripts/warband/terrain.gd")
const GroundShade = preload("res://scripts/world/ground_shade.gd")
## The take-it-all: shift and a right click on a body or a drop, the body ducks
## and the warband takes everything on it in one go.
const LootHandScript = preload("res://scripts/warband/loot_hand.gd")
## The tiny loot window a plain right click on a body opens, and the looted list
## every booked piece is written to.
const LootFeedScript = preload("res://scripts/warband/loot_feed.gd")
const GearCompare = preload("res://scripts/ui/gear_compare.gd")

## Where the square stands. It was the far end of the road once; the road is
## gone, so the anchor is frozen here and the town is simply a place.
const TOWN_AT := Vector3(-1.0, 0.0, -1580.0)
## The source a blow from the world's own ground is booked under: damage scaling,
## the threat a body remembers and the killer's name all read it.
const WORLD_SOURCE := 92
## Half-size of the flat pad cut into the field for the town. It has to be wider
## than the stockade ring (`town_hub.WALL_RADIUS` 22) or the wall stakes would be
## planted on the field's own rolling ground - and not much wider, because every
## metre past the wall is a flat apron of pale pad outside a dark stockade, which
## reads as concrete rather than as a clearing.
const TOWN_PAD := 26.0
## How close a body has to stand to something to loot it by hand.
const LOOT_REACH := 2.6
const SELL_HOLD_SECONDS := 0.8
## `ArenaActor` clamps a body to a square around the world origin, and the town
## stands more than a kilometre and a third south of the camp: this is the whole
## map, with room to spare. A bound that fitted one area would wall the world in
## halfway down the trail - and a bound that stops a step short of the gate is
## worse than either, because the body simply stops walking in the middle of the
## road and nothing on screen says why.
const BODY_BOUNDS := 1900.0
## Guards only pursue players within this radius.
const AGGRO_RADIUS := 55.0
const RETARGET_TICKS := 3
## Player arrows hit terrain and hostiles, not other players.
const PROJECTILE_HIT_MASK := 1 | 2
## A thrown piece finds the warband's own bodies as well as the wood's: a blade
## that sticks in a player is the whole point of throwing one, and the thrower's
## own body is excluded at launch. Arrows keep to the world and the mobs.
const THROWN_HIT_MASK := 1 | 2 | 4
## A ceiling on live missiles, oldest freed first, so a long trail fight cannot
## grow the tree without bound.
const PROJECTILE_CAP := 64
## How long the warband lies in the mud before the world stops pretending.
const WIPE_BEAT := 2.5
## Show the revive lesson when a teammate goes down nearby.
const REVIVE_LESSON_RADIUS := 12.0
const REVIVE_LESSON_STEP := "lesson_revive"
## The door the menu's "exit to title" row opens.
const TITLE_SCENE := "res://title.tscn"
## What a co-op guest is told when it reaches for a latch, a counter or the
## Hollow's mouth: those are worked from the host's own hands. A corpse and a
## drop are the guest's to search, and ride the intent channel like a swing.
const GUEST_HANDS_TEXT := "No loot or counter within reach. The host opens the waygate."
## The world's three one-line lessons. Each is a key and a command, offered once,
## the first time the fact it names is true: a teammate down, the player's own
## body down, and a wound with nobody near enough to punish a bandage. They are
## the same channel the opening teaches with - nothing pauses, nothing is read.
const REVIVE_LESSON := {"keys": "HOLD R", "text": "REVIVE A FALLEN TEAMMATE"}
const BANDAGE_LESSON := {"keys": "Z", "text": "BANDAGE · +35 · HOLD STILL"}
const DOWNED_LESSON := {"keys": "WASD", "text": "CRAWL TO A TEAMMATE FOR REVIVE"}


## The damage lesson's two numbers: a bandage is three seconds of wrapping and 35
## health, and it is taught the first time a body is badly hurt with nobody close
## enough to punish the channel. The radius is a fight's breath, not the whole wood.
const BANDAGE_LESSON_STEP := "lesson_bandage"
const BANDAGE_LESSON_HEALTH := 0.6
const BANDAGE_LESSON_RADIUS := 22.0
const DOWNED_LESSON_STEP := "lesson_downed"

var warband
var flow
## The mixer, driven every physics tick to match the run state (main soundtrack
## in Hearthstead, markets, shops and post-clear relief; combat rotation on
## active fighting floors; boss theme on active boss encounters).
var audio
var controller
var camera: Camera3D
var atmosphere: WorldEnvironmentKit
var hud
## The one ability scene for the campaign: bodies are bound as they are adopted.
var abilities
## Escape's window: the warband's own quick menu, on a layer above the HUD.
var menu
var paperdoll
## The one hint channel: a key and a command under the crosshair.
var tips
var loot
var revive
var _retarget_ticks := 0
## The take-it-all, the loot window, the looted list, and the campaign's map sheet.
var loot_hand
var loot_feed
## The arena run: director, island and its plate. Always present; idle until the
## Start Run Portal opens a run.
var roguelite
var roguelite_hud
var admin_console
var mob_bars
var town
var bodies: Array = []
var guards: Array = []
## Every weapon on the ground, in one list, for the one loot vacuum.
var pickups: Array = []
## "town" (Hearthstead - where a fresh run and a resumed save both stand),
## "checkpoint" (the autosave's bookmark) or "guest" (a co-op guest fielding the
## host's bodies). Read from `GameFlow.world_start`.
var start_area := "town"

## Every arrow and thrown blade in flight. Nothing else in this mode owns them.
var projectiles: Array = []
## A local R press stays live through the round trip, including while awaiting
## approval and at 99%. Only its matching host result or a release ends it.
var _revive_hold := {}
var _reviving: bool:
	get: return not _revive_hold.is_empty()
var _revive_id := 0
var _revive_start_tick := -1
var _revive_start_msec := -1
var _revive_start_offset := 0.0
var _revive_player := -1
var _panel_blocked_input := false
var _town_suspended := false
var _last_ping_msec: Dictionary = {}
var _local_ping_msec := 0
var _prompt_text := ""
var _focus_pickup: WarbandPickup
var _ground_pickup_highlighted := false
var _sell_drop_id := 0
var _sell_elapsed := 0.0
var _focus_corpse := 0
## The player's own body went down while a panel was up: the tip is offered on
## the first frame the screen is clear again rather than written over a read.
var _downed_tip_pending := false
var _roster_elapsed := 0.0
var _wipe_beat := -1.0
var _wiped := false
## Guests mirror the host's characters, enemies and loot. Only the host writes checkpoints.
var _client := false
## Update the spectator label only when the watched player changes.
var _watched_body = null
## What the heightfield was baked to: `{triangles, cell, min, max}`.
var _terrain: Dictionary = {}
## Where the town square stands, worked out before the ground so its pad can be
## cut into the field.
var _town_at := Vector3.ZERO


func _ready() -> void:
	# The F12 overlay (`perf_overlay.gd`) reads its world line from this group.
	add_to_group(PerfOverlayScript.CONTEXT_GROUP)
	warband = get_node_or_null("/root/Warband")
	if warband == null:
		push_error("WarbandWorld needs the Warband autoload")
		return
	flow = get_node_or_null("/root/GameFlow")
	audio = get_node_or_null("/root/Audio")
	_client = flow != null and str(flow.warband_role()) == "client"
	start_area = _wanted_start()
	# Set up the shared materials before combat; their textures are baked assets.
	BloodFx.prewarm()
	_build_ground()
	_build_camera()
	_build_soul()
	# The ability scene exists before the bodies do: `_adopt_bodies()` binds each
	# one as it is seated, and a body bound after its first cue would swallow it.
	_build_abilities()
	_build_ui()
	_build_menu()
	_build_loot()
	_build_revive()
	_build_areas()
	_build_roguelite()
	controller.possession_changed.connect(_on_player_bound)
	_seat_warband()
	# The blood field is the shared one: a scene that owns its own pool of stains
	# owns its own budget too.
	BloodFx.field_for(self)
	# No capture here: `_tick_frame` asks `PointerGate` every frame, so a world
	# that opens in the background (or before the player has clicked into this
	# window) never warps the desktop's pointer into itself.
	_write_prompt("")
	_announce()
	if flow != null:
		# `bind()` is where the flow seats the session on these bodies: a host
		# opens its socket, a guest tells the host it can be put into one.
		flow.bind(self)
	CombatReceipts.local_hit_listener = _on_local_hit_feedback
	_wire_open_world_fire_stages()


func _notification(what: int) -> void:
	# Switching windows can swallow key-up. Never leave the host working a
	# hold that the local player can no longer release.
	if what in [NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		_sell_drop_id = 0
		if _reviving: _cancel_revive()


func _exit_tree() -> void:
	var tree := get_tree()
	if tree != null and tree.paused:
		tree.paused = false
	if CombatReceipts.local_hit_listener == _on_local_hit_feedback:
		CombatReceipts.local_hit_listener = Callable()


func _on_local_hit_feedback(attacker_slot: int, headshot: bool, crit: bool, kill: bool) -> void:
	if hud == null or not is_instance_valid(hud):
		return
	var soul = _soul()
	if not is_instance_valid(soul) or int(soul.slot) != attacker_slot:
		return
	hud.show_hitmarker(headshot, crit, kill)


func _wire_open_world_fire_stages() -> void:
	if _client or roguelite == null or not roguelite.has_method("_on_fire_stage"):
		return
	for guard in guards:
		if is_instance_valid(guard) and guard.has_signal("fire_stage"):
			var cb := Callable(roguelite, "_on_fire_stage")
			if not guard.fire_stage.is_connected(cb):
				guard.fire_stage.connect(cb)


func _process(delta: float) -> void:
	Perf.begin("world.process")
	_note_hitch()
	_tick_frame(delta)
	Perf.end()


## A frame long enough to be felt is written to the log, once a second at most,
## with what the world can see of it: the frame's own time, the physics steps it
## ran, the draw calls and the count of bodies below. A session that stuttered can
## then be read back from its log instead of described from memory - the report
## "it freezes when a room comes into range" is what this line was added for.
const HITCH_USEC := 45000
var _last_frame_us := 0
var _hitch_clock := 0.0

func _note_hitch() -> void:
	var now := Time.get_ticks_usec()
	var spent := now - _last_frame_us if _last_frame_us > 0 else 0
	_last_frame_us = now
	_hitch_clock += float(spent) / 1000000.0
	if spent < HITCH_USEC or _hitch_clock < 1.0:
		return
	_hitch_clock = 0.0
	var logger := get_node("/root/Log")
	logger.event("hitch", "a frame the player would feel", {
		"ms": roundi(float(spent) / 1000.0),
		"tick": Engine.get_physics_frames(),
		"fps": roundi(Engine.get_frames_per_second()),
		# The engine's own split: process is the drawn frame's CPU, physics the
		# steps it ran. A hitch whose physics figure is small and whose process
		# figure is also small is neither - it is the GPU or the driver, and the
		# draw-call count beside it says which way to look.
		"process_ms": snappedf(float(Performance.get_monitor(Performance.TIME_PROCESS)) * 1000.0, 0.01),
		"physics_ms": snappedf(float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0, 0.01),
		"draws": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"objects": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		"guards": guards.size() if guards != null else 0,
	}, logger.LEVEL_WARN)


func _tick_frame(_delta: float) -> void:
	if controller == null:
		return
	var panel_open := _panel_open()
	if panel_open:
		if not _panel_blocked_input and controller.input_enabled:
			_panel_blocked_input = true
			controller.input_enabled = false
		controller.cancel_attack()
	elif _panel_blocked_input:
		_panel_blocked_input = false
		controller.input_enabled = true
	if hud != null:
		hud.draft_aiming = not panel_open and roguelite_hud != null and roguelite_hud.draft_open()
	var wanted := PointerGate.wanted(panel_open)
	if Input.mouse_mode != wanted:
		Input.mouse_mode = wanted


## The F12 overlay's line about this world (`perf_overlay.gd`): what the frame
## is running, which is what its timings are read against.
func perf_context() -> PackedStringArray:
	var living := 0
	var total := 0
	for body in bodies:
		if is_instance_valid(body):
			total += 1
			if body.get("alive") == true:
				living += 1
	# The wilderness wolves and the warren's wardens append themselves to
	# `guards`, so the one list is every hostile the world runs. A parked body
	# (`dormant`, the culler's sleep) has no physics tick and no draw call.
	var hostiles := 0
	var parked := 0
	for guard in guards:
		if is_instance_valid(guard) and guard.get("alive") == true:
			hostiles += 1
			if guard.get("dormant") == true:
				parked += 1
	var missiles := 0
	for missile in projectiles:
		if is_instance_valid(missile):
			missiles += 1
	var drops := 0
	for drop in pickups:
		if is_instance_valid(drop):
			drops += 1
	return PackedStringArray([
		"world    %d/%d bodies   %d hostiles (%d parked)   %d missiles   %d drops"
		% [living, total, hostiles, parked, missiles, drops]])


func _physics_process(delta: float) -> void:
	Perf.begin("world.physics")
	_step_world(delta)
	Perf.end()


func _step_world(delta: float) -> void:
	if not is_instance_valid(controller):
		_sell_drop_id = 0
		if _reviving: _clear_revive()
		_update_prompt()
		return
	_sync_watch()
	_sync_town_active()
	controller.physics_step(delta)
	sync_field_inventories()
	# Range, obstruction, damage and bleed-out are read from this simulation step,
	# not a render delta that might cover several steps (or none).
	_tick_revive(delta)
	# Hostile senses can update less frequently than the movement clock.
	_retarget_ticks += 1
	if _retarget_ticks >= RETARGET_TICKS:
		_retarget_ticks = 0
		_retarget_enemies()
	if roguelite != null:
		Perf.begin("roguelite.tick")
		roguelite.tick(delta)
		Perf.end()
	Perf.begin("world.books")
	_sync_roster(delta)
	Perf.end()
	Perf.begin("world.prompts")
	_update_prompt()
	if _sell_drop_id != 0: _tick_sale(delta)
	_push_downed_tip()
	_update_bandage_tip()
	Perf.end()
	Perf.begin("world.flow")
	_sync_run_music()
	_check_checkpoints()
	_check_wipe(delta)
	Perf.end()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_F9:
			# The host's console. It is a debug door, so it opens on every machine
			# and refuses a guest's presses rather than hiding a window that would
			# read only.
			if admin_console != null:
				admin_console.toggle()
				get_viewport().set_input_as_handled()
		KEY_I:
			if paperdoll.is_open():
				paperdoll.close()
			else:
				_hide_panels()
				paperdoll.open(_local_player_id())
			get_viewport().set_input_as_handled()
		KEY_U:
			if paperdoll.is_spellbook_open():
				paperdoll.close()
			else:
				_hide_panels()
				paperdoll.open_spellbook(_local_player_id())
			get_viewport().set_input_as_handled()
		KEY_T:
			if roguelite != null and roguelite.is_running() and roguelite_hud != null and roguelite_hud.has_method("toggle_lectern"):
				if roguelite_hud.is_lectern_open():
					roguelite_hud.close_all()
				else:
					_hide_panels()
					roguelite_hud.open_lectern()
				get_viewport().set_input_as_handled()
		KEY_ESCAPE:
			if admin_console != null and admin_console.close_top():
				get_viewport().set_input_as_handled()
				return
			if roguelite_hud != null and roguelite_hud.close_top():
				get_viewport().set_input_as_handled()
				return
			# The warband's window is the menu: close it, close whatever panel is
			# under it, or open it. The menu is the settings page's door now, so
			# Escape no longer opens a second, narrower settings window.
			if menu != null and menu.is_open():
				# One page at a time: the controls and sound pages hand the frame
				# back, and only the menu itself closes on the next press.
				if not menu.back():
					menu.close()
				get_viewport().set_input_as_handled()
			elif _panel_open():
				_hide_panels()
				get_viewport().set_input_as_handled()
			else:
				_open_menu()
				get_viewport().set_input_as_handled()
		KEY_P:
			if not _panel_open():
				_open_menu()
				get_viewport().set_input_as_handled()
		KEY_K:
			_try_loot()
			get_viewport().set_input_as_handled()
		KEY_B:
			if _try_world_ping():
				get_viewport().set_input_as_handled()
		KEY_R:
			if roguelite != null and roguelite.has_gate_vote() and not _reviving:
				roguelite.ready_gate_vote(controller.local_peer_id)
			else:
				_try_interact(event.shift_pressed)
			get_viewport().set_input_as_handled()


## `R` held is the revive channel: hold it for `REVIVE_CHANNEL_SECONDS` (five) on a
## downed teammate and they stand up with `REVIVE_HEALTH_FRACTION` of their health.
## The key is consumed on press only when a downed body is actually in reach, so a
## tap of `R` still cuts a latch, opens a counter or searches a corpse when nobody
## is on the floor beside you; releasing early drops the work and spends nothing.
func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_MIDDLE:
		if _try_world_ping():
			get_viewport().set_input_as_handled()
			return
	if _loot_click(event):
		return
	if not (event is InputEventKey) or event.echo:
		return
	if event.keycode == KEY_X and _sale_input(event.pressed):
		get_viewport().set_input_as_handled()
		return
	if event.keycode != KEY_R: return
	if event.pressed:
		if _reviving or _begin_revive():
			get_viewport().set_input_as_handled()
	elif _reviving:
		_cancel_revive()
		get_viewport().set_input_as_handled()


# --- the world's ground and sky --------------------------------------------

## The ground the camp, the trail and the town all stand on: one heightfield
## (`terrain.gd`), baked once, with one trimesh collider and one `height_at` the
## whole world samples. The camp pocket and the town square are padded flat inside
## it; the walk between them rolls over the wood's own rises and hollows.
##
## Under it, the net: a catch floor below the lowest point of the field, so a body
## pushed through a collider lands somewhere rather than falling out of the map.
func _build_ground() -> void:
	var style := WorldStyle.hearthstead()
	_town_at = TOWN_AT
	_terrain = TerrainScript.install(self, style, load("res://assets/world/hearthstead_ground.res"))
	# The net: a slab under the strip's lowest point, as wide and as long as the
	# field it protects. Nothing that slips through the mesh is ever lost.
	var net := StaticBody3D.new()
	net.name = "CatchFloor"
	net.position = Vector3(
		TerrainScript.ORIGIN.x + float(TerrainScript.COLS) * TerrainScript.CELL * 0.5,
		TerrainScript.floor_bottom() - 2.0,
		TerrainScript.ORIGIN.y + float(TerrainScript.ROWS) * TerrainScript.CELL * 0.5)
	net.collision_layer = 1
	net.collision_mask = 0
	add_child(net)
	var net_shape := CollisionShape3D.new()
	var net_box := BoxShape3D.new()
	net_box.size = Vector3(float(TerrainScript.COLS) * TerrainScript.CELL + 120.0, 0.4,
		float(TerrainScript.ROWS) * TerrainScript.CELL + 120.0)
	net_shape.shape = net_box
	net.add_child(net_shape)


func _build_camera() -> void:
	camera = Camera3D.new()
	camera.name = "WorldCamera"
	camera.current = true
	camera.fov = 62.0
	camera.near = 0.08
	camera.far = 160.0
	camera.position = Vector3(0.0, 14.0, 30.0)
	add_child(camera)
	camera.look_at(Vector3(0.0, 1.0, 0.0))
	atmosphere = WorldEnvironmentKit.new()
	atmosphere.name = "CampaignAir"
	add_child(atmosphere)


func _build_soul() -> void:
	controller = ControllerScript.new()
	controller.name = "Soul"
	controller.auto_simulate = false
	add_child(controller)
	controller.setup(warband, camera, self)
	# Guests already have their ENet ID when the world opens. Solo and host use 1.
	if _client:
		controller.local_peer_id = multiplayer.get_unique_id()
	# Scene actions from remote players use the same authority checks.
	controller.world_action = Callable(self, "_on_world_action")
	controller.field_access = sync_field_access
	# The wood's own bodies join the host's rewind: a guest's blade has to find
	# the watcher the guest's screen showed, not the one that has moved since.
	controller.lag_extras = Callable(self, "_lag_bodies")


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "HudLayer"
	add_child(layer)
	hud = HudScript.new()
	hud.name = "WarbandHud"
	layer.add_child(hud)
	hud.configure(warband)
	hud.configure_coop(self)
	paperdoll = PaperdollScript.new()
	paperdoll.name = "Paperdoll"
	add_child(paperdoll)
	paperdoll.inventory_request = inventory_action
	paperdoll.corpse_request = request_corpse_take
	tips = TipsScript.new()
	tips.name = "Tips"
	add_child(tips)


## Route each character's attack effects into this world.
func _build_abilities() -> void:
	abilities = AbilitiesScript.new()
	abilities.name = "Abilities"
	add_child(abilities)
	abilities.setup(self, controller)


## Escape's window, on a layer above the HUD so the dim and the ledger cover the
## bars. It pauses nothing: the world is one continuous place and the menu only
## owns the pointer while it is up.
func _build_menu() -> void:
	var layer := CanvasLayer.new()
	layer.name = "MenuLayer"
	# Above the HUD's own `LAYER` (6): the menu's dim must sit over the bars, and
	# below the tips' 7, because the prompt under the crosshair is read over it.
	layer.layer = 7
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	menu = MenuScript.new()
	menu.name = "WarbandMenu"
	layer.add_child(menu)
	menu.configure("EXIT TO TITLE")
	menu.resumed.connect(_on_menu_resumed)
	menu.exit_requested.connect(_on_menu_exit_requested)


func _build_loot() -> void:
	loot = LootScript.new()
	loot.name = "Loot"
	add_child(loot)
	var ground := Node3D.new()
	ground.name = "GroundDrops"
	add_child(ground)
	loot.setup(warband, ground)
	loot.collector_owner = _loot_owner
	loot.field_point = is_field_point
	pickups = loot.pickups()
	loot.drop_taken.connect(_on_pickup_taken)
	controller.loot = loot
	# The take-it-all. It lives beside the vacuum because it is the vacuum's other
	# hand: the same booking path, started by a gesture instead of a key.
	loot_hand = LootHandScript.new()
	loot_hand.name = "LootHand"
	add_child(loot_hand)
	loot_hand.setup(self)
	# The loot feed records each collected item once.
	loot_feed = LootFeedScript.new()
	loot_feed.name = "LootFeed"
	add_child(loot_feed)
	loot.booked.connect(_on_loot_booked)
	loot.corpse_changed.connect(_on_ground_corpse_changed)


func _on_ground_corpse_changed(id: int, remaining: Array) -> void:
	if id == _focus_corpse and remaining.is_empty():
		_focus_corpse = 0
		_write_prompt("")


func _on_loot_booked(item_id: String, collector_peer: int, display_name: String) -> void:
	note_booked(item_id, "" if collector_peer == controller.local_peer_id else soul_name(collector_peer), display_name)
	# The host forwards each pickup to the guests' loot feeds.
	if flow != null and flow.session != null:
		flow.session.announce_booked(item_id, collector_peer, display_name)


## Omit the collector name for the local player's own pickups.
func note_booked(item_id: String, who: String = "", display_name: String = "") -> void:
	if loot_feed != null and not item_id.is_empty():
		loot_feed.note(item_id, who, display_name)


func _build_revive() -> void:
	revive = ReviveScript.new()
	revive.name = "Revive"
	revive.resolved.connect(_on_revive_resolved)
	add_child(revive)


# --- the three areas -------------------------------------------------------

## Build the camp and the town into one coordinate space. The camp is at the
## origin; the town stands past the trail's far end, which is measured off the
## lane's own constants so a moved mouth moves the trail with it.
func _build_areas() -> void:
	town = TownScript.new()
	town.name = "Town"
	town.host = self
	town.position = _town_at
	add_child(town)
	town.embed(self)
	# Read the stand that TownHub just built, including the gate gap. All
	# heightfield tiles already share one material private to this terrain.
	var shade := GroundShade.new("town", TownScript.WALL_RADIUS + TownScript.WOOD_DEPTH + 18.0)
	var stand := town.get_node("TownWood") as Node3D
	for child in stand.get_children():
		var trunk := child as MultiMeshInstance3D
		if trunk == null or not String(trunk.name).begins_with("Trunk_"):
			continue
		# Scatter names the leaf and trunk chunks with the same variant/cell suffix.
		var leaf_path := NodePath("Leaves_" + String(trunk.name).trim_prefix("Trunk_"))
		var leaves := stand.get_node_or_null(leaf_path) as MultiMeshInstance3D
		var batch := trunk.multimesh
		var box := batch.mesh.get_aabb()
		if leaves != null:
			box = box.merge(leaves.multimesh.mesh.get_aabb())
		for i in batch.instance_count:
			var pose := batch.get_instance_transform(i)
			var size_at := pose.basis.y.length()
			var height := box.end.y * size_at
			shade.tree(pose.origin, height, height * 0.04,
				maxf(box.size.x, box.size.z) * 0.5 * size_at, leaves != null)
	var tile := $Terrain.get_child(0) as MeshInstance3D
	shade.bind(tile.material_override as ShaderMaterial, stand.global_position)


## The roguelite loop's own node and plate. Built with the other areas so the
## director can answer a request made before the first run, and so a guest's HUD
## exists before the host's first state arrives.
func _build_roguelite() -> void:
	roguelite = RogueliteDirectorScript.new()
	roguelite.name = "Roguelite"
	add_child(roguelite)
	roguelite.setup(self)
	loot.collect_run_drop = roguelite.collect_inventory_drop
	roguelite.run_started.connect(func() -> void:
		if tips != null and tips.current_tip() == "first_waygate":
			tips.hide())
	paperdoll.configure(warband, controller, roguelite)
	roguelite_hud = RogueliteHudScript.new()
	roguelite_hud.name = "RoguelitePlate"
	add_child(roguelite_hud)
	roguelite_hud.setup(self, roguelite)
	admin_console = AdminConsoleScript.new()
	admin_console.name = "AdminConsole"
	add_child(admin_console)
	admin_console.setup(self, roguelite)
	mob_bars = MobBarsScript.new()
	mob_bars.name = "HostileBars"
	add_child(mob_bars)
	mob_bars.setup(self, roguelite)
	var ledger = get_node_or_null("/root/Roguelite")
	if ledger != null and ledger.has_signal("announcement") \
			and not ledger.announcement.is_connected(_on_roguelite_announcement):
		ledger.announcement.connect(_on_roguelite_announcement)


## A key banked, a weapon opened: the meta ledger's own line, said once on the
## world's status strip. A guest hears it for the keys the host's run paid too.
func _on_roguelite_announcement(text: String) -> void:
	if hud != null and hud.has_method("set_status") and not text.is_empty():
		hud.set_status(text, 3.5)


# --- the warband -----------------------------------------------------------

func _seat_warband() -> void:
	if _client:
		var field := _guest_field()
		var players: Dictionary = field.get("players", {})
		var positions: Dictionary = field.get("positions", {})
		for peer: int in players:
			spawn_peer(peer, int(players[peer]), positions.get(peer))
	else:
		spawn_peer(1, warband.ensure_host_player(), _campaign_post(0))


## Only the session publishes new peers. Saved characters who are not connected
## have no body in the scene and receive no simulation, loot or run upgrades.
func spawn_peer(peer: int, player_id: int, at: Variant = null):
	if peer != 1 and get_tree() != null and get_tree().paused:
		_set_world_paused(false)
	var existing = controller.body_for_peer(peer)
	if existing != null:
		return existing
	var post: Vector3
	if at is Vector3:
		post = at
	elif roguelite.is_running():
		# The director saves this position before moving the new player onto the island.
		post = _campaign_post(bodies.size())
	else:
		var anchor = controller.focus_body()
		if is_instance_valid(anchor):
			var ring := _spawn_ring(anchor.global_position, 8)
			post = ring[bodies.size() % ring.size()]
		else:
			post = _checkpoint_ground()
	if not _client:
		_set_field_scope(player_id, is_field_point(post))
	var actor = controller.spawn_player(peer, player_id, post, not _client)
	if actor != null:
		bodies.append(actor)
		_adopt_body(actor)
		revive.set_bodies(bodies)
	return actor


func remove_peer(peer: int) -> void:
	var actor = controller.body_for_peer(peer)
	if actor == null:
		return
	if not _client: sync_field_access(actor)
	if not _client and not roguelite.is_running():
		_store_vitals(actor)
	if _reviving and (peer == controller.local_peer_id or peer == _revive_hold.target_peer):
		_cancel_revive()
	revive.cancel(peer)
	bodies.erase(actor)
	controller.remove_player(peer)
	revive.set_bodies(bodies)

func _campaign_post(index: int) -> Vector3:
	if start_area == "checkpoint" and warband.checkpoint_area() != "town":
		var point := _checkpoint_ground()
		if index == 0:
			return point
		var offset := Vector3.RIGHT.rotated(Vector3.UP, TAU * float(index - 1) / 8.0) * 2.0
		return TerrainScript.grounded(Vector3(point.x + offset.x, 0.0, point.z + offset.z))
	var posts: Array = town.spawn_posts()
	return town.global_position + posts[index % posts.size()]


## Where a trail bookmark stands on the ground. Zero is a marker from a file that
## named no position: the lane's first stretch past the camp is the safe answer.
func _checkpoint_ground() -> Vector3:
	var point: Vector3 = warband.checkpoint_position()
	if point.is_zero_approx():
		point = TOWN_AT
	return TerrainScript.grounded(point)


## Separate players on resume and ground each post on the current terrain.
func _spawn_ring(at: Vector3, count: int) -> Array[Vector3]:
	var posts: Array[Vector3] = []
	for index in count:
		var angle := TAU * float(index) / float(maxi(1, count))
		var point := at + Vector3(cos(angle) * 1.8, 0.0, sin(angle) * 1.8)
		posts.append(_grounded_post(Vector3(point.x, 0.0, point.z)))
	if posts.is_empty():
		posts.append(at)
	return posts


## The ground under a point, whichever ground the party stands on: the island's
## own floor while a run is live, the campaign's heightfield otherwise.
func _grounded_post(at: Vector3) -> Vector3:
	if roguelite != null and roguelite.is_running() and roguelite.stage != null \
			and is_instance_valid(roguelite.stage):
		var stage = roguelite.stage
		return stage.floor_point(Vector2(at.x - stage.global_position.x,
			at.z - stage.global_position.z))
	return TerrainScript.grounded(Vector3(at.x, 0.0, at.z))


func _adopt_body(actor) -> void:
	var player_id: int = controller.player_of(actor)
	# The warband's enemies in this world are the wood's own mobs (layer 2).
	# `ArenaActor` is born hostile to other arena bodies (layer 4), which in a
	# world with nowhere to duel would swing through every watcher for nothing.
	actor.combat.target_mask = 2
	actor.bounds = BODY_BOUNDS
	# The body's skill clock needs a scene listener before its first cue, or
	# the beat fires into nothing: one scene node, bound once per body.
	if abilities != null:
		abilities.bind_body(actor)
	_wire_crawl(actor)
	_wire_projectiles(actor)
	if player_id > 0:
		actor.downed_started.connect(_on_body_downed.bind(actor))
		# A guard that took a blow comes down and stays down until the button is
		# pressed again. Notify the local player: a guard
		# that dropped with the button still held is otherwise indistinguishable
		# from a button that stopped working.
		actor.guard_broken.connect(_on_guard_broken.bind(actor))
	# A worn hand torch is light, and light belongs to the body carrying it.
	if player_id > 0:
		var torch := TorchScript.new()
		actor.add_child(torch)
		torch.setup(actor, player_id, warband)



## Every body's bowstring and throwing hand. A body that is not authoritative is
## somebody's prediction: it draws and releases on screen, and only the simulation
## that owns it spawns the missile that can hurt anyone.
##
## Every body's bowstring and throwing hand. Arrows are unlimited in Blood
## Champions: there is no quiver and no gate, so a bow is never refused.
func _wire_projectiles(actor) -> void:
	if actor == null or not is_instance_valid(actor):
		return
	var combat = actor.get("combat")
	if combat == null:
		return
	if not combat.shot.is_connected(_on_body_shot):
		combat.shot.connect(_on_body_shot.bind(actor))
	if not combat.thrown.is_connected(_on_body_thrown):
		combat.thrown.connect(_on_body_thrown.bind(actor))
	if not combat.skill_requested.is_connected(_on_body_skill):
		combat.skill_requested.connect(_on_body_skill.bind(actor))
	combat.ammo_gate = Callable()


## Kept for every caller that asked whether a shaft could leave the quiver. There
## is no quiver to spend in this game, so the answer is always yes.
func spend_arrow() -> bool:
	return true


## A bow released. The shot leaves along the camera's crosshair ray - the same ray
## the controller aimed the body down - and carries the bow's own charge damage.
func _on_body_shot(origin: Vector3, direction: Vector3, speed: float, charge: float,
		actor) -> void:
	if not _projectile_authority(actor):
		if is_instance_valid(actor) and bool(actor.get("predicting")) and bool(actor.get("is_local")) \
				and bool(actor.get("alive")) and not bool(actor.get("downed")):
			_spawn_predicted_arrow(actor, origin, direction, speed)
		return
	# An arena run owns its own shot: the plan, the spend and the fan all go
	# through the director, which is the only thing that knows this body's mods.
	if roguelite != null and roguelite.is_running() \
			and roguelite.fire(actor, origin, direction, speed, charge):
		return
	# The shaft leaves the quiver as it leaves the string. A draw let through
	# before the count ran out - a stale prediction, a hand-fired signal - still
	# gets no free arrow.
	if not spend_arrow():
		return
	var rig = actor.rig
	var damage := CombatScript.bow_damage(rig, charge) * float(rig.last_arrow_damage_scale)
	var arrow := ArrowScript.new()
	arrow.source_id = int(actor.slot)
	arrow.shooter = actor
	arrow.hit_mask = PROJECTILE_HIT_MASK
	arrow.authoritative_damage = true
	arrow.heal_on_hit = rig.bow_heal_on_hit()
	if is_instance_valid(abilities):
		arrow.on_hit = abilities.projectile_hook(actor)
	actor.tag_released_arrow(arrow)
	_arm_projectile(arrow, actor)
	add_child(arrow)
	arrow.launch(origin, direction, speed, damage, _projectile_exclude(actor),
		rig.last_arrow_visual_origin, 0)
	_keep_projectile(arrow)


func _spawn_predicted_arrow(actor, origin: Vector3, direction: Vector3, speed: float) -> void:
	var arrow := ArrowScript.new()
	arrow.bolt = is_instance_valid(actor.rig) and actor.rig.is_crossbow()
	arrow.shooter = actor
	arrow.authoritative_damage = false
	arrow.predicted_cosmetic = true
	arrow.hit_mask = PROJECTILE_HIT_MASK
	var launch_speed := speed
	var shot_scale := 1.0
	if roguelite != null and roguelite.is_running() and is_instance_valid(actor.roguelite) and actor.roguelite.engine != null:
		var eng = actor.roguelite.engine
		launch_speed *= maxf(0.2, 1.0 + float(eng.stat("projectile_speed_mult"))
			+ float(eng.stat_for("bow", "ability_speed_mult")))
		arrow.gravity_scale = maxf(0.0, 1.0 + float(eng.stat("drop_mult")))
		arrow.spiral = 4.0 if actor.roguelite.ability_spiral("bow") else 0.0
		shot_scale = clampf(1.0 + float(eng.stat("shot_size")), 0.5, 2.5)
	add_child(arrow)
	if absf(shot_scale - 1.0) > 0.01:
		arrow.scale = Vector3.ONE * shot_scale
	var visual_start: Vector3 = actor.rig.last_arrow_visual_origin if is_instance_valid(actor.rig) else Vector3.INF
	arrow.launch(origin, direction, launch_speed, 0.0, _projectile_exclude(actor), visual_start, 0)
	var shot_seq := int(actor.get("pending_predicted_shot_seq"))
	arrow.shot_seq = shot_seq
	arrow.shot_index = actor.rig.release_index
	arrow.shooter_peer = int(actor.peer_id)
	if flow != null and flow.session != null and flow.session.has_method("register_predicted_arrow"):
		flow.session.register_predicted_arrow(shot_seq, arrow)


## Only the matching physical copy can lodge. A miss never disarms its owner.
func _claim_thrown_piece(target, shooter: Node3D, peer: int, player_id: int, claim: Dictionary) -> bool:
	if not is_instance_valid(shooter) or controller.body_for_peer(peer) != shooter or _loot_owner(peer) != player_id:
		return false
	if not sync_field_access(target) or not is_same(warband.worn_copies.get("%d:main" % player_id), claim):
		return false
	return bool(warband.take_player_drop(player_id, "worn", "main", claim.item).ok)


func _on_body_skill(point: Vector3, secondary: bool, actor) -> void:
	if _projectile_authority(actor) and not actor.downed:
		SkillRunner.launch(self, actor, point, secondary)


## The Throw skill releases the main weapon, never its ammunition or a spell.
func _on_body_thrown(origin: Vector3, direction: Vector3, speed: float, charge: float,
		weapon: String, weapon_index: int, secondary: bool, actor) -> void:
	if not _projectile_authority(actor):
		if is_instance_valid(actor) and bool(actor.get("predicting")) and bool(actor.get("is_local")) \
				and bool(actor.get("alive")) and not bool(actor.get("downed")):
			_spawn_predicted_throw(actor, origin, direction, speed, weapon, weapon_index)
		return
	if roguelite != null and roguelite.is_running() \
			and roguelite.throw_weapon(actor, origin, direction, speed, charge,
				weapon, weapon_index, secondary):
		return
	var damage := CombatScript.throw_damage(actor.rig)
	var thrown := ThrownScript.new()
	thrown.equip(actor, weapon, weapon_index)
	thrown.hit_mask = THROWN_HIT_MASK
	thrown.authoritative_damage = true
	if is_instance_valid(abilities):
		thrown.on_hit = abilities.projectile_hook(actor)
	if int(actor.get("pending_shot_seq")) > 0:
		thrown.shot_seq = int(actor.pending_shot_seq)
		thrown.shooter_peer = int(actor.peer_id)
		actor.pending_shot_seq = 0
	_arm_projectile(thrown, actor)
	add_child(thrown)
	var peer := int(actor.peer_id)
	var player_id := _loot_owner(peer)
	if not actor.is_boy and player_id > 0 and not warband.is_armory_issue(player_id, "main"):
		var claim: Dictionary = warband.worn_copies.get("%d:main" % player_id, {})
		if not claim.is_empty():
			thrown.piece_id = claim.item
			thrown.claim_piece = _claim_thrown_piece.bind(actor, peer, player_id, claim)
	thrown.launch(origin, direction, speed, damage, _projectile_exclude(actor))
	_keep_projectile(thrown)


func _spawn_predicted_throw(actor, origin: Vector3, direction: Vector3, speed: float,
		weapon: String, weapon_index: int) -> void:
	var thrown := ThrownScript.new()
	thrown.equip(actor, weapon, weapon_index)
	thrown.hit_mask = THROWN_HIT_MASK
	thrown.authoritative_damage = false
	thrown.predicted_cosmetic = true
	add_child(thrown)
	thrown.launch(origin, direction, speed, 0.0, _projectile_exclude(actor))
	var shot_seq := int(actor.get("pending_predicted_shot_seq"))
	thrown.shot_seq = shot_seq
	thrown.shooter_peer = int(actor.peer_id)
	if flow != null and flow.session != null and flow.session.has_method("register_predicted_throw"):
		flow.session.register_predicted_throw(shot_seq, thrown)


## A missile the host spawns for a peer's body is resolved against the bodies that
## peer saw: the shaft carries the same one-second window its owner's blade does.
## The host's own shots carry a zero window and resolve against the present.
## Guarded on the controller's callable: a scene with no `PossessionController`
## (a test, a fixture) simply has no history to rewind.
func _arm_projectile(missile, actor) -> void:
	if is_instance_valid(actor) and actor.combat.release_strike != null:
		missile.strike = actor.combat.release_strike
	if controller == null or not is_instance_valid(actor):
		return
	missile.lag_comp = controller.lag_history
	missile.lag_ticks = int(actor.combat.lag_ticks)


## Every hostile this world keeps a hurtbox for, as one flat list: the watcher
## camps, the wilderness wolves and the trail's own guard list.
func _lag_bodies() -> Array:
	var out: Array = []
	for guard in guards:
		if is_instance_valid(guard) and guard.get("alive") == true:
			out.append(guard)
	return out


## Who may spawn a live missile: only the body whose simulation is this machine's.
func _projectile_authority(actor) -> bool:
	if actor == null or not is_instance_valid(actor):
		return false
	if not bool(actor.get("authoritative")):
		return false
	return bool(actor.get("alive"))


## The bodies and shields a shot must not hit on its first frame: the hand that
## spent it.
func _projectile_exclude(actor) -> Array[RID]:
	var excluded: Array[RID] = []
	if actor != null and is_instance_valid(actor):
		excluded.append(actor.get_rid())
		var shield = actor.rig.active_shield if actor.get("rig") != null else null
		if is_instance_valid(shield):
			excluded.append(shield.get_rid())
	return excluded


## Deferred network art must never outlive the practice field that fired it.
func effect_root(event: Dictionary) -> Node3D:
	if not event.has("practice_epoch"):
		return self
	if not is_instance_valid(roguelite) or not is_instance_valid(roguelite.practice):
		return null
	return roguelite.practice.epoch_root(int(event.practice_epoch))


## Book a missile in the one list and hold the list to its cap.
func _keep_projectile(missile) -> void:
	if missile == null:
		return
	for index in range(projectiles.size() - 1, -1, -1):
		if not is_instance_valid(projectiles[index]):
			projectiles.remove_at(index)
	projectiles.append(missile)
	while projectiles.size() > PROJECTILE_CAP:
		var oldest = projectiles.pop_front()
		if is_instance_valid(oldest):
			var lodged_v: Variant = oldest.get("lodged")
			if lodged_v == null or not bool(lodged_v):
				oldest.queue_free()


func _wire_crawl(actor) -> void:
	if actor == null or not is_instance_valid(actor):
		return
	var crawl = CrawlScript.new()
	crawl.name = "Crawl"
	actor.add_child(crawl)
	crawl.attach(actor)
	# Only the host drags a body: a guest's copy of a crawl is in the host's
	# snapshots, and a second crawl here would fight them.
	crawl.set_physics_process(not _client)
# --- the co-op role --------------------------------------------------------
#
# The world is the same place on every machine, but only the host owns it: a
# guest fields the host's bodies from the host's lent warband and follows the
# host's word on everything else.


## What a guest's world must copy from this one to field the same mobs: whether
## the camp was built past its opening. Sent with the campaign.
func guest_layout() -> Dictionary:
	return {"start": start_area}

## The host's answer this guest's world is built on (`GameFlow.guest_field`).
func _guest_field() -> Dictionary:
	if flow == null or not flow.get("guest_field") is Dictionary:
		return {}
	return flow.guest_field

## This peer's character, or null while entering the scene.
func _soul():
	return controller.active_actor if is_instance_valid(controller) and is_instance_valid(controller.active_actor) else null

func _local_player_id() -> int:
	return controller.player_for_peer(controller.local_peer_id) if controller != null else -1

## Spectators follow a living teammate. The HUD shows which player is in view.
func _sync_watch() -> void:
	var watched = controller.watching()
	if watched == _watched_body:
		return
	_watched_body = watched
	if hud == null:
		return
	var local_id := _local_player_id()
	if watched == null:
		hud.set_watching("")
		hud.set_body(_soul(), warband.roster.name_of(local_id), local_id)
		return
	hud.set_body(null, "", local_id)
	var watched_name: String = warband.roster.name_of(controller.player_of(watched))
	hud.set_watching(watched_name, soul_name(controller.watched_peer()))

## Peer display name for spectator labels and personal reward chests.
func soul_name(peer_id: int) -> String:
	if peer_id <= 0 or flow == null or flow.session == null:
		return ""
	return str(flow.session.name_of(peer_id))

## World interactions are resolved on the sender's own body on the host.
func _on_world_action(actor, action: String, value) -> bool:
	if actor == null or not is_instance_valid(actor):
		return false
	match action:
		"revive":
			return _revive_from(actor, value)
		"loot":
			return _loot_from(actor, value)
		"ping":
			return _ping_from(actor, value)
	return false


func _ping_from(actor, value) -> bool:
	if _client or not is_instance_valid(actor) or not value is Dictionary:
		return false
	var at: Variant = value.get("at")
	if not at is Vector3 or not (at as Vector3).is_finite():
		return false
	if (at as Vector3).distance_to(actor.global_position) > 120.0:
		return false
	var peer := int(actor.peer_id)
	var now := Time.get_ticks_msec()
	if now - int(_last_ping_msec.get(peer, -1000)) < 500:
		return false
	_last_ping_msec[peer] = now
	var kind := clampi(int(value.get("kind", WorldPingScript.KIND_MOVE)),
		WorldPingScript.KIND_MOVE, WorldPingScript.KIND_LOOT)
	var who := str(actor.get("display_name"))
	show_world_ping(at as Vector3, kind, who, true, int(actor.slot))
	return true


func show_world_ping(at: Vector3, kind: int = WorldPingScript.KIND_MOVE,
		who: String = "", replicate: bool = false, sender_slot: int = -1) -> Node3D:
	if not at.is_finite():
		return null
	var beacon := WorldPingScript.spawn(self, at, kind, who)
	var cue := "rift" if kind == WorldPingScript.KIND_ENEMY else ("coins" if kind == WorldPingScript.KIND_LOOT else "tap_iron")
	SfxScript.play(cue, at)
	if replicate and not _client:
		CombatReceipts.record_fx("world_ping", at, [kind, sender_slot, who])
	return beacon


func _try_world_ping() -> bool:
	var actor = _soul()
	if not _interaction_ready(actor):
		return false
	if roguelite_hud != null and roguelite_hud.draft_open():
		return false
	var now := Time.get_ticks_msec()
	if now - _local_ping_msec < 550:
		return false
	var sample: Dictionary = controller.aim_sample()
	var at: Vector3 = sample.get("point", Vector3.INF)
	if not at.is_finite() or at.distance_to(actor.global_position) > 110.0:
		return false
	_local_ping_msec = now
	var kind := WorldPingScript.KIND_MOVE
	var hit_target: Variant = sample.get("target")
	if is_instance_valid(hit_target) and hit_target is Node3D and hit_target != actor:
		if bool(hit_target.get("alive")) and not hit_target.has_meta("ironwood_player"):
			kind = WorldPingScript.KIND_ENEMY
		elif hit_target is WarbandPickup:
			kind = WorldPingScript.KIND_LOOT
	if kind == WorldPingScript.KIND_MOVE:
		for drop in pickups:
			if is_instance_valid(drop) and not drop.collected and drop.global_position.distance_squared_to(at) <= 2.25:
				kind = WorldPingScript.KIND_LOOT
				break
	if _client:
		return controller.act("ping", {"at": at, "kind": kind})
	show_world_ping(at, kind, str(actor.get("display_name")), true, int(actor.slot))
	return true


## The wire names a physical copy (or a corpse record), never a position.
func _loot_from(actor, value) -> bool:
	if not is_instance_valid(actor) or not value is Dictionary or not value.get("id") is int:
		return false
	return loot_for_peer(int(actor.peer_id), str(value.get("kind", "")), int(value.id),
		str(value.get("item", "")))


## The sender owns the hands. Only a legacy boolean press picks the nearest
## patient here; a guest's named patient is never replaced by a closer one.
func _revive_from(actor, value: Variant) -> bool:
	var peer := int(actor.peer_id)
	if _client or peer <= 0 or revive == null or controller.body_for_peer(peer) != actor:
		return false
	if value is bool:
		if not value:
			return revive.release(peer, 0, 0)
		var nearest = _revive_target_for(actor)
		return nearest != null and revive.begin(peer, nearest)
	if not value is Dictionary or not value.get("pressed") is bool \
			or not value.get("id") is int or value.id <= 0 \
			or not value.get("target_peer") is int or value.target_peer <= 0:
		return false
	if not value.pressed:
		return revive.release(peer, value.id, value.target_peer)
	var target = controller.body_for_peer(value.target_peer)
	var opened: bool = revive.begin(peer, target, value.id)
	var refuse: String = "" if opened else str(revive.refuse_reason(peer, target))
	_reply_revive(peer, value.id, value.target_peer, "started" if opened else "refused", refuse)
	return opened

func _on_revive_resolved(peer: int, id: int, target_peer: int, reason: String) -> void:
	var state := "complete" if reason.is_empty() else "cancelled"
	if controller != null and peer == controller.local_peer_id:
		if _reviving and int(_revive_hold.get("id", 0)) == id:
			_clear_revive()
		if is_instance_valid(hud) and reason != ReviveScript.REASON_RELEASED:
			hud.set_status(_revive_feedback_text(state, reason), 2.2)
	_reply_revive(peer, id, target_peer, state, reason)

func _reply_revive(peer: int, id: int, target_peer: int, state: String, reason: String = "") -> void:
	if flow != null and flow.session != null:
		flow.session.send_interaction_reply(peer, {"kind":"revive", "id":id, "target_peer":target_peer,
			"state":state, "tick":controller.sim_tick(), "reason":reason})

## The guards this machine may point at a body. A replica is the host's mob shown
## here: giving it a target would arm a brain that never runs, and a stale target
## is exactly what a late snapshot then drags a wolf towards.
func _local_guards() -> Array:
	if not _client:
		return guards
	var local: Array = []
	for guard in guards:
		if not is_instance_valid(guard):
			continue
		if bool(guard.get("replica")):
			continue
		local.append(guard)
	return local


func _retarget_enemies() -> void:
	for enemy in _local_guards():
		if not is_instance_valid(enemy) or not enemy.get("alive") or not enemy.has_method("hunt"):
			continue
		if enemy.has_method("hunting") and enemy.hunting():
			continue
		var target = nearest_standing_body(enemy.global_position)
		if target != null and enemy.global_position.distance_squared_to(target.global_position) <= AGGRO_RADIUS * AGGRO_RADIUS:
			enemy.hunt(target)


func _on_player_bound(peer_id: int, player_id: int) -> void:
	if peer_id == controller.local_peer_id:
		if hud != null:
			hud.set_body(_soul(), warband.roster.name_of(player_id), player_id)
		if paperdoll != null:
			paperdoll.follow_controlled(player_id)
	_write_prompt("")


## Both local inventory controls and authenticated guest requests enter here.
func inventory_action(verb: String, kind: String, key: String, expected: String = "") -> Dictionary:
	if _client:
		if flow != null and flow.session != null and flow.session.send_inventory_action(verb, kind, key, expected):
			return {"ok":true, "pending":true, "message":"Requested."}
		return {"ok":false, "message":"Host is unavailable."}
	return inventory_for_peer(controller.local_peer_id, verb, kind, key, expected)

func inventory_for_peer(peer: int, verb: String, kind: String, key: String, expected: String) -> Dictionary:
	var refused := {"ok":false, "message":"That item is not available."}
	if _client or warband.lent or _wiped or controller == null or loot == null or peer <= 0:
		return refused
	var player_id: int = controller.player_for_peer(peer)
	var actor = controller.body_for_peer(peer)
	if player_id <= 0 or not _can_work(actor):
		return refused
	if not sync_field_access(actor):
		return GearDropScript.personal_action(warband, player_id, verb, kind, key, expected)
	var at := Vector3.ZERO
	if verb == "drop":
		at = GearDropScript.drop_point(actor.global_position, GearDropScript.forward_of(actor))
		if not is_field_point(at): return {"ok":false, "message":"Gear cannot enter town."}
	var run = roguelite.players.get(peer) if roguelite != null and roguelite.is_running() else null
	var result: Dictionary
	if kind in ["run_pack", "run_worn", "mod", "ability"]:
		if run == null:
			return refused
		result = roguelite.inventory_action(peer, verb, kind, key, expected)
	elif kind in ["pack", "worn"]:
		if kind == "worn" and run != null and run.armor.has(key):
			return refused
		var overlays: Dictionary = run.armor.duplicate() if run != null else {}
		if run != null:
			if not run.weapon_piece.is_empty():
				overlays["main"] = run.weapon_piece
			if not run.off_weapon_piece.is_empty():
				overlays["off"] = run.off_weapon_piece
		result = GearDropScript.personal_action(warband, player_id, verb, kind, key, expected, overlays)
		if result.ok and run != null:
			if result.has("slot") and run.armor.has(result.slot):
				roguelite.uncover_armor(peer, result.slot)
				controller.refresh_gear(player_id)
			elif kind == "pack" and str(result.get("slot", "")) == "main":
				run._roster_main_id = key
				run.weapon_piece = {}
				run.set_weapon(key)
				run.ensure_weapon_piece()
				controller.refresh_gear(player_id)
			elif kind == "worn" and verb in ["unequip", "drop"] and key == "main":
				run._roster_main_id = ""
				run.weapon_piece = {}
				run.set_weapon("")
				controller.refresh_gear(player_id)
	else:
		return refused
	if result.ok and verb == "drop":
		var payload: Dictionary = result.get("drop", {})
		var drop: WarbandPickup = spawn_pickup(result.item_id, at, false, result.get("label", ""), payload.get("kind", "gear"), payload)
		drop.floor_bound = run != null
	return result

func clear_run_inventory_drops() -> void:
	if _client:
		return # The reliable removal of each exact copy is sufficient on guests.
	for i in range(pickups.size() - 1, -1, -1):
		var drop: WarbandPickup = pickups[i]
		if drop.floor_bound:
			drop.collect()


# --- the fight the world keeps ---------------------------------------------

## The nearest standing body to a point: what a watcher is aimed at and where a
## reinforcement wave is pointed.
func nearest_standing_body(point: Vector3):
	var best = null
	var best_distance := INF
	for body in bodies:
		if not is_instance_valid(body) or not bool(body.get("alive")) or bool(body.get("downed")) \
				or body.get("floor_pending") == true or not MobSenses.can_target(body):
			continue
		var distance: float = body.global_position.distance_to(point)
		if distance < best_distance:
			best_distance = distance
			best = body
	return best


## One weapon on the ground, in the one vacuum. The camp's watchers and the
## trail's cultists both drop through here.
func spawn_pickup(item_id: String, at: Vector3, announced: bool = false, label: String = "", kind: String = "gear", payload: Dictionary = {}):
	# A guest's ground carries only what the host announced: its own areas' drops
	# are the host's drops, and they arrive through the session.
	if _client and not announced:
		return null
	if loot == null or item_id.is_empty():
		return null
	return loot.spawn(item_id, at, label, kind, payload)


## Drop the enemy's held weapon separately so its corpse cannot award the same item twice.
func drop_held_weapon(enemy) -> bool:
	var dropped := false
	# The off hand first, so the blade is the last thing to hit the dirt.
	for off in [true, false]:
		var item_id: String = GearDropScript.strip_enemy_hand(enemy, off)
		if item_id.is_empty():
			continue
		var at: Vector3 = (enemy as Node3D).global_position
		var pickup = spawn_pickup(item_id, GearDropScript.drop_point(at,
			GearDropScript.forward_of(enemy)))
		dropped = true
	return dropped


## One hostile dies, and the world pays for it once. The wilderness band reports
## here and nowhere else - the camp's watchers and the trail's cultists have their
## own areas' handlers for the lesson's bookkeeping, but the purse belongs to the
## world, so the reward cannot be booked twice. The same kill arms one warband
## body: a party's kit is won off what it puts down, never issued.
func _on_enemy_defeated(enemy, reward: int) -> void:
	if not is_instance_valid(enemy) or enemy.has_meta(&"admin_practice"):
		return
	# A guest is shown the host's kill: the host pays the shared purse, drops the
	# steel, books the corpse and the orders, and every piece of that reaches this
	# machine through the session. Here the dead hand only lets go of its blade.
	if _client:
		for off in [true, false]:
			GearDropScript.strip_enemy_hand(enemy, off)
		return
	if not bool(enemy.get("replica")):
		enemy.add_to_group(&"skill_corpses")
		_pay_kill(reward)
	# The steel comes out of its hand and lands in the dirt; what it still wears is
	# the corpse screen's, so nothing is on offer twice. The body stays on the one
	# hostile list, exactly as the trail's and the warren's fallen do.
	drop_held_weapon(enemy)
	if loot != null and loot.has_method("register_corpse"):
		# The vacuum's own `corpse_registered` is what fills a guest's screen;
		# every area that books a kill this way is copied without a second call.
		loot.register_corpse(enemy)


## Book a reward into the shared purse and let the strip above it hear about it.
## `Warband` is the one funnel - it writes the same `PlayerState` credits every
## mode spends - but it announces nothing itself, so the purse is repainted here.
func _pay_kill(reward: int, combat_receipt: bool = true) -> void:
	if reward <= 0 or warband == null:
		return
	warband.award_gold(reward, combat_receipt)
	# The strip reads `warband.gold()` and only repaints when it is told to; the
	# purse lives in `PlayerState`, so `award_gold` announces nothing by itself.
	if hud != null and hud.has_method("_refresh_purse"):
		hud.call("_refresh_purse")


## A hostile's blow lands on a warband body. The mob emits the swing; the body's
## own guard answers it, exactly as it does in the camp and on the trail - a blade
## raised into the attacker's face turns the hit, and a parry staggers the animal
## instead of cutting the body. Nothing here weighs the blow a second time: the
## mob already carries its own scale.
func _on_enemy_attack(attacker, amount: float, victim) -> void:
	if not is_instance_valid(attacker) or not is_instance_valid(victim):
		return
	# Only a body this mode drives has a guard to answer with: anything else the
	# signal names is not a fighter here and is left alone.
	if not victim.has_method("receive_melee") and not victim.has_method("take_damage"):
		return
	# A body on the floor is out of the fight and a dead one cannot be put down
	# twice: both are the roster's business now, not the mob's.
	var alive = victim.get("alive")
	if alive != null and not bool(alive):
		return
	if bool(victim.get("downed")):
		return
	amount *= Elements.exposure(victim, Elements.PHYSICAL)
	var outcome := -1
	if victim.has_method("receive_melee"):
		outcome = int(victim.receive_melee(amount, WORLD_SOURCE,
			attacker.global_position))
	elif victim.has_method("take_damage"):
		victim.take_damage(amount, WORLD_SOURCE)
		outcome = CombatScript.DEFENSE_NONE
	if outcome == CombatScript.DEFENSE_PARRY and attacker.has_method("stagger"):
		attacker.stagger(CombatScript.PARRY_STAGGER)
	if outcome in [CombatScript.DEFENSE_PARRY, CombatScript.DEFENSE_BLOCK, CombatScript.DEFENSE_WEAK_BLOCK]:
		var hit_at: Vector3 = victim.get_aim_position() if victim.has_method("get_aim_position") else victim.global_position + Vector3.UP * 1.15
		var is_parry := outcome == CombatScript.DEFENSE_PARRY
		SfxScript.defense(hit_at, is_parry, victim)
		CombatScript.spawn_impact(self, hit_at, "parry" if is_parry else "block")
		var def_kind := CombatReceipts.DefenseKind.PARRY if is_parry else (
			CombatReceipts.DefenseKind.BLOCK if outcome == CombatScript.DEFENSE_BLOCK else CombatReceipts.DefenseKind.WEAK_BLOCK)
		var def_slot := int(victim.get("slot")) if victim.get("slot") != null else -1
		CombatReceipts.record_defense(hit_at, def_kind, SfxScript.defense_event(is_parry, victim), def_slot, WORLD_SOURCE)


func _on_body_downed(_slot: int, actor) -> void:
	if roguelite != null and roguelite.is_running():
		return
	if town != null:
		actor.home_ground = town.in_square(actor)
	if controller != null and actor != null and is_instance_valid(actor) \
			and actor == _soul():
		_downed_tip_pending = true
		_push_downed_tip()
	_push_revive_tip(actor)


## Only the local player needs a warning when their guard breaks.
func _on_guard_broken(_slot: int, actor) -> void:
	if hud == null or controller == null or actor == null or not is_instance_valid(actor):
		return
	if actor != _soul():
		return
	hud.set_status("GUARD DOWN  -  OUT OF WIND", 1.6)


## Offer the revive lesson the first time a teammate falls nearby.
func _push_revive_tip(actor) -> void:
	if tips == null or controller == null or revive == null:
		return
	if actor == null or not is_instance_valid(actor):
		return
	if not bool(actor.get("downed")) or not bool(actor.get("alive")):
		return
	var soul = _soul()
	if soul == null or not is_instance_valid(soul) or soul == actor:
		return
	if not bool(soul.get("alive")) or bool(soul.get("downed")):
		return
	if soul.global_position.distance_to(actor.global_position) > REVIVE_LESSON_RADIUS:
		return
	tips.tip(REVIVE_LESSON_STEP, str(REVIVE_LESSON["keys"]), str(REVIVE_LESSON["text"]))


func _push_downed_tip() -> void:
	if tips == null or not _downed_tip_pending:
		return
	if _panel_open() or controller == null:
		return
	var soul = _soul()
	if soul == null or not is_instance_valid(soul):
		return
	if not bool(soul.get("downed")) or not bool(soul.get("alive")):
		# Somebody stood the body up before the tip could be offered: what it would
		# say is no longer true.
		_downed_tip_pending = false
		return
	_downed_tip_pending = false
	tips.tip(DOWNED_LESSON_STEP, str(DOWNED_LESSON["keys"]), str(DOWNED_LESSON["text"]))


## Teach bandaging when the local player is wounded and no enemy is close enough to interrupt.
func _update_bandage_tip() -> void:
	if tips == null or controller == null:
		return
	if _panel_open():
		return
	var soul = _soul()
	if soul == null or not is_instance_valid(soul):
		return
	if not bool(soul.get("alive")) or bool(soul.get("downed")):
		return
	var pool := maxf(1.0, float(soul.get("max_health")))
	if float(soul.get("health")) / pool > BANDAGE_LESSON_HEALTH:
		return
	if _hostile_near((soul as Node3D).global_position, BANDAGE_LESSON_RADIUS):
		return
	tips.tip(BANDAGE_LESSON_STEP, str(BANDAGE_LESSON["keys"]), str(BANDAGE_LESSON["text"]))


## Whether a hostile this machine drives is standing within `radius` of a point.
## A replica is the host's mob shown here and is not hunting anybody locally, so
## it is not in the answer.
func _hostile_near(at: Vector3, radius: float) -> bool:
	for guard in _local_guards():
		if not is_instance_valid(guard) or not bool(guard.get("alive")):
			continue
		if (guard as Node3D).global_position.distance_to(at) <= radius:
			return true
	return false


func _on_pickup_taken(drop_id: int) -> void:
	if drop_id == _sell_drop_id: _sell_drop_id = 0
	if is_instance_valid(_focus_pickup) and _focus_pickup.drop_id == drop_id:
		_focus_pickup = null
		_write_prompt("")


## Character receiving this player's pickup, or -1 if the player has left.
func _loot_owner(peer_id: int) -> int:
	var actor = controller.body_for_peer(peer_id)
	if actor == null or not is_instance_valid(actor):
		return -1
	if actor.get("floor_pending") == true or not sync_field_access(actor) \
			or not bool(actor.get("alive")) or bool(actor.get("downed")):
		return -1
	return controller.player_for_peer(peer_id)

func is_field_point(at: Vector3) -> bool:
	return town == null or not town.contains_point(at)

func _set_field_scope(player_id: int, field: bool, expedition: bool = false) -> void:
	if field: warband.enter_field(player_id, expedition)
	else: warband.enter_town(player_id)

func sync_field_inventories() -> void:
	if not _client:
		for body in bodies: sync_field_access(body)

## Verify ground on every take, as a teleport or a move may precede the next tick.
func sync_field_access(actor) -> bool:
	if not is_instance_valid(actor): return false
	var field := is_field_point(actor.global_position)
	if not _client:
		var player_id: int = controller.player_of(actor)
		if player_id <= 0: return false
		if not field and not warband.is_in_town(player_id): actor.clear_lodged()
		_set_field_scope(player_id, field, field and roguelite != null and roguelite.is_running() and is_instance_valid(actor.roguelite))
	return field


## The roster is the truth a reload loads: mirror health and downed state while
## the world lasts, so a body that fell on the trail is found exactly as it fell.
func _sync_roster(delta: float) -> void:
	if _client or roguelite.is_running():
		return
	_roster_elapsed += delta
	if _roster_elapsed < 0.4:
		return
	_roster_elapsed = 0.0
	for actor in bodies:
		_store_vitals(actor)


func _store_vitals(actor) -> void:
	var player_id: int = controller.player_of(actor)
	if player_id <= 0:
		return
	var state := Contracts.HealthState.ALIVE
	if not actor.alive:
		state = Contracts.HealthState.DEAD
	elif actor.downed:
		state = Contracts.HealthState.DOWNED
	warband.roster.set_health(player_id, actor.health)
	warband.roster.set_state(player_id, state)
	if actor.downed:
		warband.roster.find(player_id).downed_seconds = actor.downed_seconds


## Outside a run, the host handles a wipe when every fielded player is down or dead.
func _check_wipe(delta: float) -> void:
	# The host decides a wipe and reloads its checkpoint; a guest's world follows
	# it there when the host's campaign arrives again.
	if _wiped or _client:
		return
	# An arena run decides its own loss (`RogueliteDirector._tick_down_check`):
	# a wipe on the island would reload a campaign checkpoint under the fight.
	if roguelite != null and roguelite.is_running():
		_wipe_beat = -1.0
		return
	if not _all_bodies_out():
		_wipe_beat = -1.0
		return
	# The square is where the band gets its feet back: a party knocked down in the
	# town is not a wipe, and reloading a checkpoint under a scrap in the market
	# would yank both players out of the lobby they are standing in.
	var focus = controller.focus_body()
	if town != null and focus != null and is_instance_valid(focus) and town.in_square(focus):
		_wipe_beat = -1.0
		return
	# The beat starts once, on the frame the last body goes down, and is only
	# counted down from there: restarting it every frame is a wipe that never
	# finishes.
	if _wipe_beat < 0.0:
		_wipe_beat = WIPE_BEAT
		if hud != null:
			hud.set_status("The warband is down. The wood takes what is left.", WIPE_BEAT)
	_wipe_beat -= delta
	if _wipe_beat > 0.0:
		return
	_wiped = true
	_sync_roster(1.0)
	if revive != null:
		revive.set_bodies([])
	# A checkpoint is the way back from a wipe; with none (the opening, a fresh
	# campaign) the wood still takes what is left.
	_reload_checkpoint()


func _all_bodies_out() -> bool:
	if bodies.is_empty():
		return false
	for actor in bodies:
		if not is_instance_valid(actor):
			continue
		if bool(actor.get("alive")) and not bool(actor.get("downed")):
			return false
	return true


# --- run soundtrack --------------------------------------------------------
#
# Chill music covers Hearthstead, markets, shops and post-clear relief. Fighting
# floors have their own rotation, and the boss theme plays until the boss falls.

## Hold the mix to the current run state. Idempotent and polled every physics
## tick so host and co-op guests alike follow state transitions cleanly.
func _sync_town_active() -> void:
	var want_suspend: bool = roguelite != null and bool(roguelite.is_running())
	if want_suspend == _town_suspended:
		return
	_town_suspended = want_suspend
	if is_instance_valid(town):
		town.visible = not want_suspend
		town.process_mode = Node.PROCESS_MODE_DISABLED if want_suspend else Node.PROCESS_MODE_INHERIT
	var terr := get_node_or_null("Terrain") as Node3D
	if is_instance_valid(terr):
		terr.visible = not want_suspend


func _sync_run_music() -> void:
	if audio == null:
		return
	if roguelite != null and roguelite.is_running():
		var biome := "wilderness"
		if is_instance_valid(roguelite.stage):
			biome = str(roguelite.stage.biome_id)
		if audio.has_method("set_biome_acoustics"):
			audio.set_biome_acoustics(biome)
		if bool(roguelite.level_cleared) or bool(roguelite.shop_level):
			audio.play_chill_music(roguelite.pose_field())
		elif bool(roguelite.boss_level) or (roguelite.has_method("optin_boss_active") and bool(roguelite.optin_boss_active())):
			audio.play_music(audio.BOSS_TRACK)
		else:
			audio.play_combat_music(roguelite.pose_field())
		return
	if audio.has_method("set_biome_acoustics"):
		audio.set_biome_acoustics("town")
	audio.reset_combat_rotation()
	audio.play_chill_music()


# --- checkpoints (autosave) ------------------------------------------------
#
# Two moments in the campaign begin a new stretch, and each one writes the
# warband's own save with a bookmark: the camp's six watchers down and the players
# on the road (the tutorial is over, the run starts), and the town square first
# entered. The bookmark only ever moves forward through `CHECKPOINT_ORDER`, so
# walking back and forth does not hammer the disk - and a session that played
# the opening, whose camp still reads as cleared, cannot pull the town bookmark
# back to the trail on the next frame and then forward again on the one after.
# A wipe loads it, and the title's campaign list opens on it.

## The bookmarks in the order the campaign reaches them.
const CHECKPOINT_ORDER := ["trail_start", "town"]

func _check_checkpoints() -> void:
	if warband == null or controller == null or _wiped or _client:
		return
	if roguelite != null and roguelite.is_running():
		return
	var actor = controller.focus_body()
	if actor == null or not is_instance_valid(actor) or not bool(actor.get("alive")):
		return
	if town != null and town.in_square(actor) and tips != null:
		tips.tip("first_waygate", "R", "Open the blue waygate to begin a run.", 6.0)


func _checkpoint_ahead(id: String) -> bool:
	return CHECKPOINT_ORDER.find(id) > CHECKPOINT_ORDER.find(warband.checkpoint_id())


func _save_checkpoint(_id: String, _area: String, _position: Vector3, _label: String) -> void:
	pass


func _reload_checkpoint() -> bool:
	return false


# --- interaction -----------------------------------------------------------

## The one `R`: a cage latch in the camp, a counter in the town, a corpse at your
## feet, or a piece of steel lying loose. The camp is asked first, because its
## latches stand in the ground a body walks on - and a camp that refused the press
## (nothing in reach) hands it on rather than eating it.
func _try_interact(off_hand: bool = false) -> void:
	var actor = _soul()
	if not is_instance_valid(actor) or not actor.alive or actor.downed:
		if hud != null:
			hud.set_status("Spectating.", 2.5)
		return
	if actor.get("floor_pending") == true:
		return
	# A ground drop directly under the crosshair outranks proximity-only props
	# (such as a piece dropped right beside the Peddler), while a directly aimed
	# prop specimen (e.g. a Fortune card seal) still keeps priority.
	var aimed_prop: bool = roguelite != null and roguelite.is_running() and bool(roguelite.has_aimed_prop(actor))
	if not aimed_prop:
		var sighted := _sighted_pickup(actor)
		if sighted != null:
			_take_pickup(sighted)
			return
	# The island's own furniture outranks the wood's counters: a chest, a draft,
	# a portal. A guest's press is a request the host answers.
	if roguelite != null and roguelite.is_running() and roguelite.interact(actor):
		return
	if town != null and is_instance_valid(town.armory) and not (roguelite != null and roguelite.is_running()):
		var stand: String = town.armory.service_at(actor.global_position, actor)
		if not stand.is_empty():
			town.armory.use(actor, stand, off_hand)
			return
	if town != null:
		var service: String = town.service_at(actor.global_position, actor)
		if service == "roguelite_portal" and roguelite != null and roguelite.party_size() > 1:
			roguelite.interact_gate_vote(controller.local_peer_id, 0)
			return
		if (not _client or _guest_counter(service)) and not service.is_empty():
			town.interact_at(controller.local_peer_id, actor.global_position)
			return
	if not _loot_input_ready(actor) or not is_field_point(actor.global_position):
		return
	# A fallen body at your feet is a container: `R` opens its character screen. A
	# body that has already given everything answers false, and the press falls
	# through to the ordinary line.
	if loot != null and loot.has_method("corpse_at"):
		var corpse_id: int = loot.corpse_at(actor.global_position, LOOT_REACH)
		if corpse_id != 0 and paperdoll.open_corpse(loot, corpse_id):
			return
	var pickup = _nearest_pickup()
	if pickup != null:
		_try_loot()
		return
	if _client and hud != null:
		hud.set_status(GUEST_HANDS_TEXT, 3.0)
	else:
		_interaction_status()

func _guest_counter(service: String) -> bool:
	return service == "quartermaster" or service in TownScript.VENDOR_SERVICES


## A right click on lootable ground is the loot, not the guard - and it is the
## take itself, at once, with no window and no channel (`WarbandLootHand.take_now`):
## a corpse gives its whole list, a drop gives itself and the pile it fell in, and
## wearable pieces replace the collector's gear. `K` takes only the nearest piece.
##
## The world sees the press before the player controller does (`_input` runs ahead of
## `_unhandled_input`, and consuming the event stops it reaching the guard), so a
## right click with a body or a drop under the crosshair and in the body's reach
## takes it and never raises a guard. Below, in the delve, the same gesture empties
## the container into the delve inventory. A right click with nothing lootable
## there is left alone and raises the guard exactly as before.
##
## "Under the crosshair" is the ray's own answer, not a radius around it: a fighter
## the player is looking at is what the press was for, so the ray's living target
## is handed to the hand and it refuses the loot. A corpse is the exception on
## purpose - it answers `alive` false, so the body you just put down is still a
## click away from being searched.
func _loot_click(event: InputEvent) -> bool:
	if loot_hand == null or controller == null:
		return false
	if not (event is InputEventMouseButton):
		return false
	var mouse := event as InputEventMouseButton
	if not mouse.pressed:
		return false
	var actor = _soul()
	if not _loot_input_ready(actor) or not is_field_point(actor.global_position):
		return false
	if mouse.button_index == MOUSE_BUTTON_LEFT:
		# The left button is the blade's. Empty hands cannot swing, and a click
		# that does nothing at all is the one report this game keeps getting, so
		# name the missing piece.
		if str(actor.rig.weapon) in ["", "none"] and hud != null:
			hud.set_status("Your hands are empty. Equip a weapon in inventory (I).", 2.5)
		return false
	if mouse.button_index != MOUSE_BUTTON_RIGHT:
		return false
	var target := _click_target(actor)
	if target.is_empty():
		return false
	if _client:
		# The host validates the take and replicates the resulting pickup.
		_request_take(target)
		get_viewport().set_input_as_handled()
		return true
	if loot_hand.take_now(actor, target).is_empty():
		return false
	get_viewport().set_input_as_handled()
	return true


## Send one take to the host for the local player. `target` is the hand's own
## resolution (`{kind, corpse_id, pickup}`), so every guest press names the same
## container the local one would have taken. A body is emptied whole; a drop is
## always its own piece (and the host sweeps the pile beside it).
func _request_take(target: Dictionary) -> void:
	var kind := str(target.get("kind", ""))
	if kind == "corpse":
		controller.act("loot", {"kind": "corpse_pile", "id": target.corpse_id})
	elif kind == "drop":
		var pickup = target.get("pickup")
		if pickup == null or not is_instance_valid(pickup):
			return
		controller.act("loot", {"kind": "drop_pile", "id": pickup.drop_id})


## The corpse screen's request hook (`WarbandPaperdoll.corpse_request`), which
## names the take `(corpse_id, item_id, all)`.
func request_corpse_take(corpse_id: int, item_id: String, all: bool) -> Dictionary:
	if corpse_id <= 0 or not _can_work(_soul()):
		return {"ok":false}
	var item := "" if all else item_id
	if _client:
		var sent: bool = controller.act("loot", {"kind":"corpse", "id":corpse_id, "item":item})
		return {"ok":sent, "pending":sent}
	return {"ok":loot_for_peer(controller.local_peer_id, "corpse", corpse_id, item)}


## What `R` says when it found nothing to use.
func _interaction_status() -> void:
	if hud == null:
		return
	hud.set_status("Nothing within reach.", 3.0)


func _nearest_pickup():
	var actor = _soul()
	return loot_hand.nearest_drop(actor, actor.global_position) if _can_work(actor) else null


func _click_target(actor) -> Dictionary:
	var sample: Dictionary = controller.aim_sample()
	return loot_hand.target_at(actor, sample.point, sample.target, sample.origin)


func _can_work(actor) -> bool:
	return LootHandScript.can_work(actor) and actor.get("floor_pending") != true

func _interaction_ready(actor) -> bool:
	return is_instance_valid(controller) and controller.input_enabled and not _panel_open() \
		and not _wiped and _can_work(actor)

func _loot_input_ready(actor) -> bool:
	return not _reviving and _interaction_ready(actor)


func _sighted_pickup(actor) -> WarbandPickup:
	if loot_hand == null or not _loot_input_ready(actor) or not is_field_point(actor.global_position):
		return null
	var target := _click_target(actor)
	if not bool(target.get("sighted", false)):
		return null
	var pickup: Variant = target.get("pickup")
	return pickup as WarbandPickup if pickup is WarbandPickup and is_instance_valid(pickup) and not pickup.collected else null


func _take_pickup(pickup: WarbandPickup) -> void:
	if pickup == null or not is_instance_valid(pickup) or pickup.collected:
		return
	if _client:
		controller.act("loot", {"kind": "quick", "id": pickup.drop_id})
		if hud != null:
			hud.set_status("Taking %s..." % str(pickup.label_text()), 1.5)
		return
	var taken := loot_for_peer(controller.local_peer_id, "quick", pickup.drop_id)
	if hud != null:
		hud.set_status("Collected %s." % pickup.label_text() if taken else "Cannot take that item.", 2.5)


## A guest's press is an intent: the piece is on the host's ground and the pool
## is the host's, so the host collects it for the player and tells everyone.
func _try_loot() -> void:
	var actor = _soul()
	if not _loot_input_ready(actor) or not is_field_point(actor.global_position):
		return
	var pickup = _nearest_pickup()
	if pickup == null:
		# Replicas carry only the art. Sending the action says nothing about
		# whether the host found a recoverable piece or room to receive it.
		var pulled: bool = controller.act("loot_stuck")
		if not _client:
			_show_lodged_result(pulled)
		return
	_take_pickup(pickup)


## Intercept X before the controller's shoulder swap only for a vote or a
## quoted drop. A short tap still swaps shoulders; a hold sells one copy.
func _sale_input(pressed: bool) -> bool:
	if not pressed:
		if _sell_drop_id == 0: return false
		_sell_drop_id = 0
		if _sell_elapsed < 0.3 and _loot_input_ready(_soul()):
			controller.camera_rig.swap()
		return true
	if roguelite == null or _panel_open(): return false
	if roguelite.has_gate_vote():
		roguelite.cancel_gate_vote(controller.local_peer_id)
		return true
	if pickups.is_empty(): return false
	_update_prompt()
	if _focus_pickup == null or roguelite.sale_price(_focus_pickup.rarity) <= 0: return false
	_sell_drop_id = _focus_pickup.drop_id
	_sell_elapsed = 0.0
	return true


## Focus is resolved again each physics step. Never transfer a partial hold to
## a neighbour, including an identical drop left behind by another player.
func _tick_sale(delta: float) -> void:
	if _focus_pickup == null or _focus_pickup.drop_id != _sell_drop_id or roguelite.has_gate_vote():
		_sell_drop_id = 0
		return
	_sell_elapsed += delta
	if _sell_elapsed < SELL_HOLD_SECONDS: return
	var id := _sell_drop_id
	_sell_drop_id = 0
	controller.act("loot", {"kind":"sell", "id":id})


func _show_lodged_result(ok: bool) -> void:
	if is_instance_valid(hud):
		hud.set_status("Pulled a blade back out." if ok else "Nothing within reach.", 2.0 if ok else 1.5)


## One take the wire asked a body to make. `peer_id` is the ENet sender the
## session read, never a value the guest chose; the body is looked up from the
## router, and the target must be inside that body's reach.
func loot_for_peer(peer_id: int, kind: String, target_id: int, item_id: String = "") -> bool:
	if _client or controller == null or loot == null or peer_id <= 0:
		return false
	var actor = controller.body_for_peer(peer_id)
	if target_id <= 0 or not _can_work(actor):
		return false
	if kind in ["quick", "drop_pile", "sell"]:
		for pickup in pickups:
			if not is_instance_valid(pickup) or pickup.drop_id != target_id or pickup.collected:
				continue
			if actor.global_position.distance_to(pickup.global_position) > LOOT_REACH:
				return false
			if kind == "sell":
				if _wiped or not is_field_point(pickup.global_position) or _loot_owner(peer_id) <= 0:
					return false
				return roguelite.sell_drop(peer_id, pickup)
			if kind == "drop_pile":
				return not loot_hand.take_now(actor, {"kind": "drop", "pickup": pickup}, peer_id).is_empty()
			return bool(loot.quick_loot(pickup, peer_id).ok)
		return false
	var corpse_id := target_id
	if kind not in ["corpse", "corpse_pile"] or not loot.has_corpse(corpse_id):
		return false
	if (actor as Node3D).global_position.distance_to(loot.corpse_position(corpse_id)) \
			> LOOT_REACH:
		return false
	if kind == "corpse_pile":
		return not loot_hand.take_now(actor, {"kind": "corpse", "corpse_id": corpse_id}, peer_id).is_empty()
	var result: Dictionary
	if item_id.is_empty():
		result = loot.take_all_from_corpse(corpse_id, peer_id)
	elif loot.corpse_items(corpse_id).has(item_id):
		result = loot.take_from_corpse(corpse_id, item_id, peer_id)
	else:
		return false
	return bool(result.get("ok", false))



# --- revive ----------------------------------------------------------------

func _revive_target():
	return _revive_target_for(_soul())


## The nearest downed teammate within revive range, or null.
func _revive_target_for(actor):
	if revive == null or not is_instance_valid(actor):
		return null
	var best = null
	var best_distance := INF
	for body in bodies:
		if not revive.can_revive(actor, body):
			continue
		var distance: float = actor.global_position.distance_to(body.global_position)
		if distance <= best_distance:
			best_distance = distance
			best = body
	return best


func _begin_revive() -> bool:
	if _reviving or not _interaction_ready(_soul()):
		return false
	var target = _revive_target()
	if target == null:
		return false
	_revive_player = _local_player_id()
	if _revive_player <= 0 or target.peer_id <= 0:
		return false
	# Seed from process time to keep a late reply from a previous world distinct.
	_revive_id = maxi(_revive_id + 1, Time.get_ticks_usec())
	_revive_hold = {"pressed":true, "id":_revive_id, "target_peer":target.peer_id}
	_revive_start_tick = -1
	_revive_start_msec = -1
	_revive_start_offset = 0.0
	if _client:
		_write_prompt("Requesting revive...")
		if not controller.act("revive", _revive_hold):
			_clear_revive()
	elif not revive.begin(controller.local_peer_id, target, _revive_id):
		_clear_revive()
	return true


func _revive_feedback_text(state: String, reason: String) -> String:
	if state == "complete":
		return "Teammate revived."
	match reason:
		ReviveScript.REASON_OUT_OF_REACH: return "Move closer to revive."
		ReviveScript.REASON_BLOCKED: return "Line of sight blocked."
		ReviveScript.REASON_HURT: return "Revive interrupted — took damage."
		ReviveScript.REASON_DEAD: return "Teammate has fallen."
		ReviveScript.REASON_NOT_DOWNED: return "Teammate is already up."
		ReviveScript.REASON_REVIVER_DOWNED: return "You were downed."
		ReviveScript.REASON_REVIVER_LOST: return "Revive cancelled."
	return "That one cannot be brought back." if state == "refused" else "Revive interrupted."


## Reliable, private results from the host. An old acknowledgement must never
## reopen a released hold or stop the next press on the same teammate.
func interaction_reply(event: Dictionary) -> void:
	if not _client:
		return
	if event.get("kind") == "loot_stuck":
		if _can_work(_soul()):
			_show_lodged_result(event.get("ok") == true)
		return
	if event.get("kind") != "revive" or not _reviving or event.get("id") != _revive_hold.id \
			or event.get("target_peer") != _revive_hold.target_peer:
		return
	if not _interaction_ready(_soul()) or _local_player_id() != _revive_player:
		_cancel_revive()
		return
	match event.get("state"):
		"started":
			_revive_start_tick = int(event.get("tick", -1))
			_revive_start_msec = Time.get_ticks_msec()
			var actor = _soul()
			_revive_start_offset = float(actor.prediction_one_way_seconds()) \
				if is_instance_valid(actor) and actor.has_method("prediction_one_way_seconds") else 0.0
		"refused", "cancelled", "complete":
			_clear_revive()
			if is_instance_valid(hud):
				var reason := str(event.get("reason", ""))
				if reason != ReviveScript.REASON_RELEASED:
					hud.set_status(_revive_feedback_text(str(event.state), reason), 2.2)


func _clear_revive() -> void:
	# The original dictionary may still be queued on a simulated link.
	_revive_hold = {}
	_revive_start_tick = -1
	_revive_start_msec = -1
	_revive_start_offset = 0.0
	_write_prompt("")


func _cancel_revive() -> void:
	if not _reviving:
		return
	var hold := _revive_hold
	_clear_revive()
	if not is_instance_valid(controller):
		return
	if _client:
		# act() needs a live local hero. A release must still follow the press
		# through the same reliable queue if our body died or was unbound.
		if is_instance_valid(controller.sync):
			controller.sync.send_action(_revive_player, "revive",
				{"pressed":false, "id":hold.id, "target_peer":hold.target_peer}, null, controller.view_tick())
	elif revive != null:
		revive.cancel(controller.local_peer_id)


func _tick_revive(delta: float) -> void:
	if _reviving and (not _interaction_ready(_soul()) or _local_player_id() != _revive_player):
		_cancel_revive()
	if not _client:
		revive.tick(delta)
	if not _reviving:
		return
	var target = controller.body_for_peer(_revive_hold.target_peer)
	if not is_instance_valid(target) or target.get("floor_pending") == true:
		_cancel_revive()
		return
	var progress: float
	if _client:
		if _revive_start_msec < 0:
			return
		# Local monotonic accumulation anchored to the host's "started" ack plus
		# one-way downlink avoids lagging behind delayed `view_tick()`, while also
		# honoring host start tick progress when a late ack arrives.
		_revive_start_offset += maxf(delta, 0.0)
		var tick_elapsed := 0.0
		if _revive_start_tick >= 0:
			tick_elapsed = maxf(0.0, float(controller.view_tick() - _revive_start_tick) / float(PossessionController.SIM_TICK_HZ))
		var elapsed := maxf(_revive_start_offset, tick_elapsed)
		progress = clampf(elapsed / Contracts.REVIVE_CHANNEL_SECONDS, 0.0, 0.99)
	else:
		if not revive.channeling(controller.local_peer_id):
			_clear_revive()
			return
		progress = revive.progress(controller.local_peer_id)
	_write_prompt("REVIVING %s  %d%%" % [target.display_name, mini(99, roundi(progress * 100.0))])


# --- the one HUD line ------------------------------------------------------

## The prompt: the counter under the body's nose, then the camp's lesson. It is the
## only standing line the world writes, and it is empty where no place has
## something to say; the key legend that used to sit under it is gone - the lesson
## cards and the tips teach the controls, and nothing on this HUD repeats them
## over a fight.
func _update_prompt() -> void:
	_focus_pickup = null
	_ground_pickup_highlighted = false
	_focus_corpse = 0
	if roguelite_hud != null and roguelite_hud.draft_open():
		roguelite.clear_item_focus()
		if hud != null:
			hud.set_ground_compare({})
		# The focused specimen already carries its own take and leave bindings.
		_write_prompt("" if roguelite_hud.draft_highlighted() >= 0 else "Aim at a reward   ·   Esc / B  Leave")
		return
	var actor = _soul()
	var can_interact := _interaction_ready(actor)
	if hud == null or not can_interact or _reviving:
		if is_instance_valid(roguelite):
			roguelite.clear_item_focus()
		if hud != null:
			hud.set_ground_compare({})
		if not can_interact or not _reviving:
			_write_prompt("")
		return
	var text := ""
	# A nearby teammate's revive prompt takes priority over loot and services.
	var fallen = _revive_target()
	if fallen != null:
		if roguelite != null:
			roguelite.clear_item_focus()
		hud.set_ground_compare({})
		_write_prompt("HOLD R  ·  PICK UP %s" % warband.roster.name_of(
			int(controller.player_of(fallen))).to_upper())
		return
	var armory_item_id := ""
	var prop_active := false
	var aimed_prop := false
	var in_town := false
	if roguelite != null and roguelite.is_running():
		# The run plate owns the floor, encounter and purse. Only an action or
		# a destination belongs beside the player; do not poll the full wire state
		# just to repeat its counters over the fight.
		text = str(roguelite.prompt_line(actor))
		prop_active = roguelite.active_prop(actor) != null
		aimed_prop = prop_active and bool(roguelite.has_aimed_prop(actor))
	elif town != null and town.in_square(actor):
		in_town = true
		var service: String = town.service_at(actor.global_position, actor)
		if service.begins_with("armory_item:"):
			armory_item_id = service.trim_prefix("armory_item:")
		if _client and service == "roguelite_portal":
			text = "R  ·  Open Waygate (Ready Check)"
		elif _client and not service.is_empty() and not service.begins_with("armory_") and not _guest_counter(service):
			text = "The host tends the town's business."
		elif not service.is_empty():
			text = town.prompt_line(actor, service)
	var ground_state := {}
	if not in_town and (text.is_empty() or not prop_active or not pickups.is_empty()):
		ground_state = _ground_prompt_state(actor)
	var ground := str(ground_state.get("text", ""))
	var ground_sighted := bool(ground_state.get("sighted", false))
	var ground_rmb := bool(ground_state.get("rmb", false))
	var ground_nearest := bool(ground_state.get("nearest", false))
	# A directly sighted drop beats proximity-only props (such as a displaced
	# piece lying right beside the Peddler), and any ground loot beats ambient
	# floor reminders ("Choose a gate.") when no prop is in reach.
	var ground_owns_r := not ground.is_empty() and ((ground_sighted and not aimed_prop) or not prop_active)
	if ground_owns_r:
		if ground_sighted and not aimed_prop and prop_active and roguelite != null:
			roguelite.clear_item_focus()
		text = ground
	else:
		_focus_corpse = 0
	if _focus_pickup != null:
		var price := 0
		if roguelite != null and not roguelite.has_gate_vote():
			price = roguelite.sale_price(_focus_pickup.rarity)
		if price > 0 and _sell_drop_id == _focus_pickup.drop_id:
			text = "Selling %s  ·  %d gold\nHold X  ·  %d%%" % [_focus_pickup.label_text(), price,
				floori(100.0 * _sell_elapsed / SELL_HOLD_SECONDS)]
		elif ground_owns_r:
			if price > 0:
				var hint := "Hold X · Sell for %d gold" % price
				text = text + "\n" + hint if not text.is_empty() else hint
		else:
			# A prop still owns R (e.g. Peddler & Forge), so advertise the
			# ground drop's pickup keys (RMB / K) alongside Hold X to sell.
			var drop_actions := PackedStringArray()
			if ground_rmb and ground_nearest:
				drop_actions.append("RMB / K · Take")
			elif ground_rmb:
				drop_actions.append("RMB · Gather")
			elif ground_nearest:
				drop_actions.append("K · Take")
			if price > 0:
				drop_actions.append("Hold X · Sell for %d gold" % price)
			if not drop_actions.is_empty():
				var drop_line := "%s  ·  %s" % [_focus_pickup.label_text(), "   ".join(drop_actions)]
				text = text + "\n" + drop_line if not text.is_empty() else drop_line
	var cmp := {}
	var ground_visible := _ground_pickup_highlighted
	if not ground_visible and _focus_pickup != null and is_instance_valid(camera):
		ground_visible = camera.is_position_in_frustum(_focus_pickup.global_position)
	if _focus_pickup != null and ground_visible and _focus_pickup.pickup_kind not in ["ability", "mod"]:
		var p_piece: Dictionary = _focus_pickup.run_payload.get("piece", {}) if _focus_pickup.run_payload is Dictionary else {}
		var runner = roguelite.player_of_peer(controller.local_peer_id) if (roguelite != null and roguelite.is_running()) else null
		cmp = GearCompare.for_actor(_focus_pickup.item_id, p_piece, runner, warband, _local_player_id())
	elif not armory_item_id.is_empty():
		cmp = GearCompare.for_actor(armory_item_id, {}, null, warband, _local_player_id())
	hud.set_ground_compare(cmp)
	_write_prompt(text)


## RMB resolves at the reticle. R takes a directly sighted drop or searches at
## the feet (corpse first); K takes the nearest loose piece. Offer a verb only
## for the object it would act on.
func _ground_prompt(actor) -> String:
	return str(_ground_prompt_state(actor).get("text", ""))


func _ground_prompt_state(actor) -> Dictionary:
	if loot_hand == null or not is_field_point(actor.global_position):
		return {}
	var near_drop: WarbandPickup = _nearest_pickup()
	var near_corpse: int = loot.corpse_at(actor.global_position, LOOT_REACH)
	if near_drop == null and near_corpse == 0:
		return {}
	var target := _click_target(actor)
	var actions := PackedStringArray()
	if not target.is_empty():
		actions.append("RMB · Gather")
	var corpse_id := int(target.get("corpse_id", near_corpse))
	if corpse_id != 0:
		_focus_corpse = corpse_id
		if corpse_id == near_corpse:
			actions.append("R · Search")
		return {"text": "Remains of %s\n%s" % [loot.corpse_label(corpse_id), "   ".join(actions)]}
	_focus_pickup = target.get("pickup", near_drop)
	var sighted := bool(target.get("sighted", false))
	_ground_pickup_highlighted = _focus_pickup != null and (sighted or target.get("pickup") == _focus_pickup)
	var is_nearest := _focus_pickup == near_drop
	if is_nearest:
		actions.append("R / K · Take" if near_corpse == 0 else "K · Take")
	elif sighted:
		actions.append("R · Take")
	var text := "   ".join(actions)
	if sighted:
		var detail := str(State.ITEMS.get(_focus_pickup.item_id, {}).get("summary", ""))
		if _focus_pickup.pickup_kind in ["ability", "mod"]:
			detail = "Ability rank" if _focus_pickup.pickup_kind == "ability" else "Upgrade rank"
		text = "%s  ·  %s\n%s" % [_focus_pickup.label_text(), detail, text]
	return {
		"text": text,
		"sighted": sighted,
		"rmb": not target.is_empty(),
		"nearest": is_nearest,
	}


## The one line under the crosshair. Only the prompt is written: it is the world
## saying an action is available, not a key legend.
func _write_prompt(prompt: String) -> void:
	if hud == null:
		return
	if prompt != _prompt_text:
		_prompt_text = prompt
		hud.set_prompt(prompt)


func prompt_text() -> String:
	return _prompt_text


func _hide_panels() -> void:
	if paperdoll != null and paperdoll.is_open():
		paperdoll.close()
	if roguelite_hud != null:
		roguelite_hud.close_all()
	if admin_console != null:
		admin_console.close()
	if town != null:
		town.close_panels()


func _panel_open() -> bool:
	# The menu is a panel for the pointer's purposes - it takes the cursor - but
	# Escape closes it through its own branch rather than through `_hide_panels`.
	if menu != null and menu.is_open():
		return true
	if paperdoll != null and paperdoll.is_open():
		return true
	if roguelite_hud != null and roguelite_hud.open_panels():
		return true
	if admin_console != null and admin_console.is_open():
		return true
	return town != null and town.panels_open()


## Escape opens the warband menu. The body keeps standing where it stood, but it
## stops taking commands while the ledger is up: a click on the ledger must never
## swing a weapon. `resumed` restores the body on every way the menu closes.
func _can_pause_tree() -> bool:
	if _client:
		return false
	if flow != null and flow.get("session") != null:
		var session = flow.get("session")
		var role := str(session.role()) if session.has_method("role") else "offline"
		if role == "client":
			return false
		if role == "host" and session.has_method("peer_stats_list") \
				and not (session.peer_stats_list() as Array).is_empty():
			return false
	return true


func _set_world_paused(want_pause: bool) -> void:
	var tree := get_tree()
	if tree == null:
		return
	var should_pause := want_pause and _can_pause_tree()
	tree.paused = should_pause
	if menu != null:
		menu.set_paused_state(should_pause)


func _open_menu() -> void:
	if menu == null:
		return
	menu.open()
	_set_world_paused(true)
	if controller != null:
		if controller.input_enabled:
			_panel_blocked_input = true
		controller.input_enabled = false


func _on_menu_resumed() -> void:
	_set_world_paused(false)
	if controller != null and not _panel_open():
		_panel_blocked_input = false
		controller.input_enabled = true


func _on_menu_exit_requested() -> void:
	if menu != null:
		menu.close()
	var tree := get_tree()
	if tree == null:
		return
	tree.paused = false
	if flow != null:
		flow.goto(flow.TITLE_SCENE)
	else:
		tree.change_scene_to_file(TITLE_SCENE)




# --- the town's readout ----------------------------------------------------

var quartermaster:
	get:
		return town.quartermaster if town != null else null
var quartermaster_desk:
	get:
		return town.quartermaster_desk if town != null else null
var signpost:
	get:
		return town.signpost if town != null else null
var flame:
	get:
		return town.flame if town != null else null
var fire_light:
	get:
		return town.fire_light if town != null else null


func service_at(point: Vector3, actor = null) -> String:
	return town.service_at(point, actor) if town != null else ""


func service_point(service: String) -> Vector3:
	return town.service_point(service) if town != null else Vector3.ZERO


func interact_at(peer_id: int, point: Vector3) -> String:
	return town.interact_at(peer_id, point) if town != null else ""


# --- the readout -----------------------------------------------------------

## What this world is, measured: the three areas' numbers, the budget it holds
## itself to, and the ground a body can stand on.
func stats() -> Dictionary:
	return {
		"nodes": _count_nodes(self),
		"draws": _count_type(self, "MultiMeshInstance3D"),
		"meshes": _count_type(self, "MeshInstance3D"),
		"lights": _count_type(self, "OmniLight3D"),
		"shapes": _count_type(self, "CollisionShape3D"),
		"bodies": bodies.size(),
		"guards": guards.size(),
		"pickups": pickups.size(),
		"start": start_area,
		"town_wood": int(town.wood.get("trees", 0)) if town != null else 0,
		"town_at": town.global_position if town != null else Vector3.ZERO,
		"terrain_tris": int(_terrain.get("triangles", 0)),
		"terrain_cell": float(_terrain.get("cell", 0.0)),
		"height_min": float(_terrain.get("min", 0.0)),
		"height_max": float(_terrain.get("max", 0.0)),
	}


func _count_nodes(node: Node) -> int:
	var total := 0
	for child in node.get_children():
		total += 1 + _count_nodes(child)
	return total


func _count_type(node: Node, type_name: String) -> int:
	var total := 0
	for child in node.get_children():
		if child.is_class(type_name):
			total += 1
		total += _count_type(child, type_name)
	return total


# --- startup ---------------------------------------------------------------

## Where the campaign puts this body down: Hearthstead for a fresh run, a saved
## checkpoint for a resumed one, or the host's field for a guest.
func _wanted_start() -> String:
	if flow == null:
		return "town"
	var wanted := str(flow.world_start)
	if wanted == "guest" and _client:
		return "guest"
	if wanted == "checkpoint":
		return "checkpoint" if warband != null and warband.has_checkpoint() else "town"
	return "town" if wanted == "town" else "town"


## Say what the world was built from, once, in one line: the start it opened on,
## the bodies and hostiles it fields, the wood it grew and the ground under it. A
## harness reads this line back to prove the world it asked for is the one built.
func _announce() -> void:
	var readout: Dictionary = stats()
	print("WARBAND_WORLD_READY start=%s bodies=%d guards=%d trees=%d nodes=%d draws=%d shapes=%d ground=%.1f..%.1fm/%d tris"
		% [start_area, bodies.size(), guards.size(), int(readout["town_wood"]),
			int(readout["nodes"]), int(readout["draws"]), int(readout["shapes"]),
			float(readout["height_min"]), float(readout["height_max"]),
			int(readout["terrain_tris"])])
