extends Node
## Autoload `GameFlow`: the door between the game's scenes.
##
## Blood Champions is one world: Hearthstead, the road through the wood and the
## deep wood it ends at all stand in one scene, and walking is the only way
## between them. This node is the only thing that changes scene - PLAY opens the
## world, a checkpoint reload reopens it, and a guest whose session ended goes
## back to the title - so a test can drive a whole scene without being teleported
## out of it.
##
## `active` stays false until the flow is entered from the title menu, which is
## what keeps a regression harness's world from reloading a checkpoint under it.
##
## The title's two doors land here: PLAY (`play`, the one world, resumed and
## hosted) and JOIN GAME (`join_campaign`). The older HOST GAME/CHECKPOINT doors
## remain as the session's own verbs for the tests and a guest hand-off.

## The world is one scene: Hearthstead, the road through the wood and the deep
## wood it ends at all stand in this one scene, and walking is the only way
## between them.
const WORLD_SCENE := "res://scenes/warband_world.tscn"
## Where a guest goes when its session ends under it: the host left, or never
## answered.
const TITLE_SCENE := "res://title.tscn"

## HOST GAME's two doors: a fresh campaign at Hearthstead, or the saved warband on
## its last checkpoint.
const HOST_NEW := "new"
const HOST_CHECKPOINT := "checkpoint"
## How long JOIN GAME waits on the title for the host's campaign. ENet gives up on
## an unreachable address by itself; this catches a host that is there but never
## sends a warband.
const JOIN_TIMEOUT_SECONDS := 20.0

const WarbandSessionScript := preload("res://scripts/warband/warband_session.gd")
const WarbandBannerScript := preload("res://scripts/warband/warband_banner.gd")
const CombatWarmup = preload("res://scripts/vfx/combat_warmup.gd")
const UPnPHelper = preload("res://scripts/warband/upnp_helper.gd")
## Where the warband's socket lives. The flow is the one node that survives a
## hand-off, so it owns the session: a session created by the title screen would
## be freed with the title screen, and every peer would drop at the exact moment
## the world loaded. The node path is the RPC address, which is why it sits under
## an autoload - `/root/GameFlow/WarbandLink` is the same on every peer whatever
## scene each of them happens to be in.
const WARBAND_LINK := "WarbandLink"
const WARBAND_BANNER := "WarbandBanner"

## A line for the title: why a join came to nothing, why a session ended.
signal notice_posted(text: String)
## Transient status for a committed rendered title door; empty unlocks the menu.
signal title_entry_changed(text: String)

var active := false
var last_scene := ""
## Where the world puts the warband down when it opens: `"town"` for Hearthstead,
## where a fresh run and a resumed save without a bookmark both stand,
## `"checkpoint"` for the autosave's bookmark, and `"guest"` for a co-op guest
## fielding the host's bodies. The world reads it once, in its own `_ready`.
var world_start := "town"
var transitions := 0
## The co-op request in force: `{mode, address, port, name, scene}`. It stays here
## (not in the menu) so the flow - the only thing that outlives the menu - can
## honour it once the scene that fields the bodies exists.
var warband_intent: Dictionary = {}
## The live `WarbandSession`, or null outside co-op.
var session = null
## The persistent strip that names the role and repeats a refusal verbatim.
var banner = null
var upnp := UPnPHelper.new()
## What a guest's world needs from the host's campaign to stand the same bodies
## in the same wood: `{bodies, focus, layout}` from `WarbandSession.campaign_payload`.
## Empty until the host has answered.
var guest_field: Dictionary = {}
var _warband_scene := ""
var _notice := ""
var _join_clock := 0.0
## True while this node is closing its own session, so the session's goodbye is
## not mistaken for the host leaving.
var _closing := false
var _quitting := false

# The cached resource belongs to one rendered title visit; the permission to
# enter belongs to one (shorter-lived) commitment. Neither owns a worker node.
enum TitleDoor { IDLE, COMMITTED, OPENING }
var _warm_title: Node
var _door := TitleDoor.IDLE
var _door_world: PackedScene
var _entry_number := 0
var _world_loading := false
var _combat_warmup: Node3D

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	if DisplayServer.get_name() != "headless":
		get_tree().auto_accept_quit = false

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and is_inside_tree():
		quit_game()

## The title button, campaign menu and system close button share one exit.
## A guest never writes its host's roster to its own save on the way out.
func quit_game() -> void:
	if _quitting:
		return
	_quitting = true
	if is_instance_valid(_combat_warmup):
		_combat_warmup.queue_free()
	var scene := get_tree().current_scene
	if scene != null and scene.scene_file_path == WORLD_SCENE:
		var warband := get_node("/root/Warband")
		if not warband.lent:
			warband.save_state()
	_end_warband_link("quit game")
	await get_node("/root/Audio").finish_playback()
	# An immediate Quit can interrupt the threaded world read. Leave the
	# resource loader alive until its owner collects the ticket; otherwise
	# shutdown can unload the importer while it is still parsing scripts.
	while _world_loading:
		await get_tree().process_frame
	get_tree().quit()

## JOIN GAME waits on the title until the host's campaign arrives.
func _process(delta: float) -> void:
	if str(warband_intent.get("mode", "")) != "join" or not guest_field.is_empty():
		set_process(false)
		return
	_join_clock += delta
	if _join_clock >= JOIN_TIMEOUT_SECONDS:
		_guest_over("The host at %s:%d never sent its warband." % [
			str(warband_intent.get("address", "")), int(warband_intent.get("port", 0))])

## A campaign from the title's list: the warband where its last checkpoint
## stands, or Hearthstead when that campaign has nothing saved in it yet. The
## folder is the title's to bind (`SaveSlots`); this only reads what it bound.
func enter_warband() -> void:
	var warband := get_node_or_null("/root/Warband")
	if warband == null:
		return
	_end_warband_link("a campaign of this machine's own")
	active = true
	if warband.load_state() and warband.roster.count() > 0:
		world_start = "checkpoint" if warband.has_checkpoint() else "town"
		goto(WORLD_SCENE)
		return
	warband.reset_state()
	warband.save_state()
	world_start = "town"
	goto(WORLD_SCENE)

## NEW CAMPAIGN: one naked body in Hearthstead's square, whatever the save says.
## The campaign folder is the title's to make (`SaveSlots.new_slot` + `bind`), so
## this writes a new campaign and never an old one.
func start_campaign() -> void:
	var warband := get_node_or_null("/root/Warband")
	_end_warband_link("a new campaign")
	active = true
	_fresh_campaign(warband)
	goto(WORLD_SCENE)

## Reset personal packs and the campaign purse together on a fresh start.
func _fresh_campaign(warband) -> void:
	var state := get_node_or_null("/root/PlayerState")
	if state != null:
		state.reset(true)
	if warband != null:
		warband.reset_state()
		warband.ensure_host_player()
	world_start = "town"

## Restore character records and gear from the checkpoint. Loading wakes downed
## players but not dead ones. The purse is separate so a reload never replays a payment.
func restore_checkpoint() -> bool:
	var warband := get_node_or_null("/root/Warband")
	if warband == null or not warband.has_checkpoint():
		return false
	if not warband.load_state():
		return false
	if not warband.has_checkpoint():
		# The file on disk was older than the marker this process held.
		return false
	if warband.checkpoint_standing() <= 0:
		return false
	world_start = "checkpoint"
	return true

## The wipe's door: restore the bookmark and open the world on it.
func retry_checkpoint() -> bool:
	if not restore_checkpoint():
		return false
	goto(WORLD_SCENE)
	return true

## Seat the co-op session on a scene's bodies. Scenes call this from their own
## `_ready`: a scene binding is the moment its bodies exist, which is the earliest
## a session may be attached to them - and the latest, because the first snapshot
## must describe bodies the wire has seen.
func bind(scene: Node) -> void:
	if scene == null:
		return
	_seat_warband_link(scene)

## The title calls this after its first main-window draw. An immediate door
## press may claim the same ticket first. Idle preparation touches no game state.
func warm_title_world(title: Node) -> void:
	if _quitting or title == null or title == _warm_title or DisplayServer.get_name() == "headless":
		return
	if title != get_tree().current_scene or title.scene_file_path != TITLE_SCENE:
		return
	_warm_title = title
	# A directly launched world, preview, or canceled/abandoned scene must
	# never do a title's worth of driver linking during live play.
	if not CombatWarmup.finished and not is_instance_valid(_combat_warmup):
		_combat_warmup = CombatWarmup.new()
		title.add_child(_combat_warmup)
	title.tree_exiting.connect(_release_title_world, CONNECT_ONE_SHOT)
	_queue_title_load()

func _release_title_world() -> void:
	_warm_title = null
	_door_world = null
	if _door != TitleDoor.IDLE:
		leave_warband()

func _begin_title_entry(message: String) -> void:
	var title := get_tree().current_scene
	warm_title_world(title)
	if title == null or title != _warm_title:
		return
	_door = TitleDoor.COMMITTED
	_entry_number += 1
	title_entry_changed.emit(message)
	_queue_title_load() # Reuse the ticket, or retry a failed idle read on commitment.

func _queue_title_load() -> void:
	if not _world_loading and _door_world == null:
		_world_loading = true
		_load_title_world.call_deferred()

func _load_title_world() -> void:
	if _warm_title == null or _quitting:
		_world_loading = false
		return
	var issued_for := _entry_number
	var packed: PackedScene
	if ResourceLoader.load_threaded_request(WORLD_SCENE, "PackedScene") == OK:
		var status := ResourceLoader.THREAD_LOAD_IN_PROGRESS
		while status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			await get_tree().process_frame
			status = ResourceLoader.load_threaded_get_status(WORLD_SCENE)
		# Collect even a failed terminal request so a later click can retry.
		if status != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			packed = ResourceLoader.load_threaded_get(WORLD_SCENE) as PackedScene
	_world_loading = false
	if _warm_title == null or _quitting:
		return
	if packed == null:
		if _door != TitleDoor.IDLE:
			if issued_for != _entry_number:
				# A failed idle/canceled ticket is not this new click's retry.
				_queue_title_load()
			else:
				_title_load_failed()
		return
	_door_world = packed
	if _door == TitleDoor.OPENING:
		_enter_loaded_world.call_deferred()

func _open_campaign_world() -> void:
	if _door == TitleDoor.IDLE:
		goto(WORLD_SCENE)
		return
	if _door == TitleDoor.OPENING:
		return # A newer campaign updated the loan; it does not need a second door.
	_door = TitleDoor.OPENING
	if warband_intent.get("mode") == "join":
		title_entry_changed.emit("Opening Hearthstead…")
	if _door_world != null:
		# A warm hit still has main-thread scene construction ahead. Let the
		# player see the committed status before that work occupies the window.
		if not RenderingServer.frame_post_draw.is_connected(_enter_loaded_world):
			RenderingServer.frame_post_draw.connect(_enter_loaded_world, CONNECT_ONE_SHOT | CONNECT_DEFERRED)

func _enter_loaded_world() -> void:
	if _door != TitleDoor.OPENING or _door_world == null or _quitting:
		return
	if _warm_title != get_tree().current_scene or _warm_title.is_queued_for_deletion():
		leave_warband()
		return
	# Disk preparation and renderer preparation run concurrently. Keep drawing
	# the cancelable title if the first real driver links are still pending.
	if is_instance_valid(_combat_warmup) and _combat_warmup.is_inside_tree():
		if not _combat_warmup.tree_exited.is_connected(_enter_loaded_world):
			_combat_warmup.tree_exited.connect(_enter_loaded_world, CONNECT_ONE_SHOT | CONNECT_DEFERRED)
		return
	var packed := _door_world
	_door = TitleDoor.IDLE
	_change_scene(WORLD_SCENE, packed)


func _title_load_failed() -> void:
	_door_world = null
	active = false
	_end_warband_link("world load failed")
	_post_notice("Hearthstead could not be opened. Please try again.")

func goto(path: String) -> void:
	if _door != TitleDoor.IDLE:
		_end_warband_link("another scene was requested")
	_change_scene(path)

func _change_scene(path: String, packed: PackedScene = null) -> void:
	if packed == null and (path.is_empty() or not ResourceLoader.exists(path)):
		push_warning("GameFlow: %s is not a scene" % path)
		return
	var warband := get_node_or_null("/root/Warband")
	if warband != null and not warband.lent:
		warband.save_state()
	# A session lives and dies with the scene that fields its bodies: leaving that
	# scene ends it (a host's departure closes the socket, and every guest hears
	# it), so nobody keeps a controller that no longer exists. Opening the same
	# world again - a checkpoint reload, the menu's LOAD, a guest following its
	# host - keeps the socket and lets go of the bodies that are about to go.
	if session != null and not _warband_scene.is_empty():
		if path != _warband_scene:
			_end_warband_link("left the field")
		else:
			session.detach_scene()
	var tree := get_tree()
	if tree == null:
		return
	# A tutorial card may be holding the tree still; the next scene must not
	# open paused behind it.
	tree.paused = false
	if packed == null:
		tree.call_deferred("change_scene_to_file", path)
	elif tree.change_scene_to_packed(packed) != OK:
		_title_load_failed()
		return
	else:
		# The title is gone, but world._ready has not necessarily bound yet.
		# A guest disconnect from this point must route back to title.
		_warband_scene = path
	last_scene = path
	transitions += 1

## The last line `notice_posted` carried, handed over once: the title shows it
## when it opens after a session ended under the player.
func take_notice() -> String:
	var text := _notice
	_notice = ""
	return text

func _post_notice(text: String) -> void:
	_notice = text
	notice_posted.emit(text)

# --- campaign co-op -----------------------------------------------------------
#
# One host, one warband. HOST GAME opens the world on this machine and the socket
# with it; JOIN GAME connects first, is sent the host's whole warband, and only
# then opens the world on it. The guest sees their campaign character's pack
# and the campaign purse; their solo save is not written while connected.

## PLAY: the game's only door. One world on this machine, opened as a host so
## friends can join it, resumed from its save when there is one and seeded with
## the first band when there is not. The party always stands in Hearthstead: the
## town is the lobby, the rack and the portal.
func play(port: int, player_name: String, password: String = "") -> void:
	if _quitting or _door != TitleDoor.IDLE:
		return
	var warband := get_node_or_null("/root/Warband")
	if warband == null:
		return
	_end_warband_link("a new game")
	_begin_title_entry("Loading Hearthstead…")
	active = true
	if warband.load_state(true) and warband.roster.count() > 0:
		world_start = "town"
	else:
		_fresh_campaign(warband)
	_request_host(warband, port, player_name, password)
	warband.save_state() # PLAY returns all characters to town, including disconnected guests.
	_open_campaign_world()


## HOST GAME. `start` is `HOST_NEW` (a fresh naked body at Hearthstead) or
## `HOST_CHECKPOINT` (the saved warband on its bookmark, or the town end when it
## has none). A checkpoint door with nothing saved behind it opens a fresh run.
func host_campaign(port: int, player_name: String, start: String = HOST_NEW, password: String = "") -> void:
	var warband := get_node_or_null("/root/Warband")
	if warband == null:
		return
	_end_warband_link("another campaign was hosted")
	if start == HOST_CHECKPOINT and warband.load_state() and warband.roster.count() > 0:
		world_start = "checkpoint" if warband.has_checkpoint() else "town"
	else:
		_fresh_campaign(warband)
	_request_host(warband, port, player_name, password)
	goto(WORLD_SCENE)

func _request_host(warband, port: int, player_name: String, password: String) -> void:
	# The body and portrait read the roster before the host socket opens.
	warband.roster.rename(warband.ensure_host_player(), player_name)
	_request_warband({"mode": "host", "address": "127.0.0.1", "port": port,
		"name": player_name, "password": password.strip_edges(), "scene": WORLD_SCENE})

## JOIN GAME. The socket opens here, on the title; the host answers with its
## campaign (`_on_campaign_received`), and only then does the world open.
func join_campaign(address: String, port: int, player_name: String, password: String = "") -> void:
	if _quitting or _door != TitleDoor.IDLE:
		return
	_end_warband_link("another campaign was joined")
	_begin_title_entry("Joining %s:%d…" % [address, port])
	_request_warband({"mode": "join", "address": address, "port": port,
		"name": player_name, "password": password.strip_edges(), "scene": WORLD_SCENE})
	if not session.join(address, port, player_name, password):
		_guest_over("Could not reach %s:%d." % [address, port])
		return
	_join_clock = 0.0
	set_process(true)
	print("WARBAND_FLOW join address=%s port=%d name=%s" % [address, port, player_name])
	_paint_warband_banner()

## Leave the session from this peer. A guest's departure hands its body back to
## the host's field; a host's closes the socket and every guest hears `The host
## left.`
func leave_warband() -> void:
	_end_warband_link("left the battle")

## "offline", "host" or "client".
func warband_role() -> String:
	return str(session.role()) if session != null else "offline"

func _request_warband(intent: Dictionary) -> void:
	warband_intent = intent.duplicate()
	guest_field = {}
	active = true
	_attach_warband_link()

## Create the session and its strip. Both hang under the flow, so both outlive
## every scene.
func _attach_warband_link() -> void:
	if session == null:
		session = WarbandSessionScript.new()
		session.name = WARBAND_LINK
		session.shared_warband = true
		add_child(session)
		session.role_changed.connect(_on_warband_role_changed)
		session.peer_joined.connect(_on_warband_peer_changed)
		session.peer_left.connect(_on_warband_peer_changed)
		session.gear_refused.connect(_on_warband_gear_refused)
		session.campaign_received.connect(_on_campaign_received)
		session.session_ended.connect(_on_session_ended)
	if banner == null:
		banner = WarbandBannerScript.new()
		banner.name = WARBAND_BANNER
		add_child(banner)
	_paint_warband_banner()

## The host's campaign reached this guest: lend its warband and open the world
## on it. It arrives again when the host's world opens anew, and the guest's
## world follows it there.
func _on_campaign_received(payload: Dictionary) -> void:
	var warband := get_node_or_null("/root/Warband")
	if warband == null or str(warband_intent.get("mode", "")) != "join":
		return
	var parsed: Variant = JSON.parse_string(str(payload.get("warband", "")))
	if not parsed is Dictionary:
		_guest_over("The host's warband could not be read.")
		return
	set_process(false)
	warband.lend(parsed, int(payload.get("gold", 0)))
	guest_field = {
		"players": payload.players,
		"positions": payload.positions,
		"layout": payload.get("layout", {}),
	}
	world_start = "guest"
	print("WARBAND_FLOW campaign players=%d" % guest_field.players.size())
	# A second campaign during the accepted scene swap just replaces the data
	# _ready will seat. A subsequent broadcast to an already live world reloads it.
	if get_tree().current_scene != null or _warband_scene.is_empty():
		_open_campaign_world()

## The world that fields the bodies has arrived. Attach the session to its
## controller - the bodies are already on the field, so this is the first moment
## a snapshot could be honest - and then open the socket, or tell the host this
## guest is ready to be put into a body.
func _seat_warband_link(scene: Node) -> void:
	if session == null or warband_intent.is_empty():
		return
	if str(scene.scene_file_path) != str(warband_intent.get("scene", "")):
		return
	var warband := get_node_or_null("/root/Warband")
	var controller = scene.get("controller")
	if warband == null or controller == null:
		return
	_warband_scene = str(warband_intent.get("scene", ""))
	session.setup(controller, warband)
	# The world is more than its bodies: the same session carries its mobs, the
	# loot on its ground and its missiles.
	session.attach_world(scene as Node3D)
	if str(warband_intent.get("mode", "")) == "join":
		if session.role() != "client":
			_guest_over("The host left.")
			return
		session.report_fielded()
		_paint_warband_banner()
		return
	if session.role() == "offline":
		var port := int(warband_intent.get("port", 0))
		var player_name := str(warband_intent.get("name", "Host"))
		var password := str(warband_intent.get("password", ""))
		if not session.host(port, player_name, password):
			_fail_warband("Could not open UDP %d on this machine." % port)
			return
		if not upnp.completed.is_connected(_on_upnp_completed):
			upnp.completed.connect(_on_upnp_completed)
		upnp.open_port(port)
		print("WARBAND_FLOW host port=%d name=%s" % [port, player_name])
	else:
		# The host's world opened again under the same socket (a checkpoint
		# reload, the menu's LOAD): every guest rebuilds its own on it.
		session.broadcast_campaign()
	_paint_warband_banner()


func _on_upnp_completed(_ok: bool, _external_ip: String, _message: String) -> void:
	_paint_warband_banner()


## Joinable host endpoints (Tailscale, UPnP external, LAN) for pause menu & copy.
func join_endpoints() -> Dictionary:
	var addrs := UPnPHelper.local_addresses()
	var port := int(warband_intent.get("port", 7777))
	var ts := str(addrs.get("tailscale", ""))
	var lan := str(addrs.get("lan", ""))
	var ext := str(upnp.external_ip) if upnp.active else ""
	var best_ip := ts if not ts.is_empty() else (ext if not ext.is_empty() else (lan if not lan.is_empty() else "127.0.0.1"))
	var kind := "Tailscale" if not ts.is_empty() else ("Internet (UPnP)" if not ext.is_empty() else ("LAN" if not lan.is_empty() else "Local"))
	return {
		"tailscale": ts,
		"lan": lan,
		"external": ext,
		"port": port,
		"best": "%s:%d" % [best_ip, port],
		"kind": kind,
		"upnp_status": upnp.status,
	}


func _paint_warband_banner(note: String = "") -> void:
	if banner == null:
		return
	if not note.is_empty():
		banner.show_state(note, true)
		return
	var role := warband_role()
	var port := int(warband_intent.get("port", 0))
	var players: int = session.peer_count() if session != null else 0
	var text := ""
	var warn := false
	if role == "host":
		var privacy := ""
		if session != null and not bool(session.get("allow_joins")):
			privacy = " · Locked"
		elif session != null and not str(session.get("room_password")).is_empty():
			privacy = " · Pass"
		text = ("Host · UDP %d%s" % [port, privacy]) if players <= 1 \
			else ("Host · %d players · UDP %d%s" % [players, port, privacy])
	elif role == "client" and session != null and session.link_stalled():
		text = "Connection stalled — waiting for host…"
		warn = true
	elif role == "client" and players >= 2:
		var address := str(warband_intent.get("address", ""))
		text = "Guest · %d players · %s:%d" % [players, address, port]
	elif str(warband_intent.get("mode", "")) == "join":
		text = "Joining %s:%d…" % [str(warband_intent.get("address", "")), port]
	elif not warband_intent.is_empty():
		text = "Opening session…"
	banner.show_state(text, warn)

## The host could not open its socket: it plays on alone, and the strip says why.
func _fail_warband(message: String) -> void:
	print("WARBAND_FLOW failed: %s" % message)
	warband_intent.clear()
	_warband_scene = ""
	if banner != null:
		banner.show_state(message, true)

func _on_warband_role_changed(_role: String) -> void:
	_paint_warband_banner()

func _on_warband_peer_changed(_peer_id: int) -> void:
	_paint_warband_banner()

## A gear change the host turned down: the guest asked, nothing moved, and the
## host's own words are what it is told.
func _on_warband_gear_refused(message: String) -> void:
	if banner != null and not message.is_empty():
		banner.note_refusal(message)

## The socket closed under this peer (the host left, the address never answered).
func _on_session_ended(reason: String) -> void:
	if _closing:
		return
	if str(warband_intent.get("mode", "")) == "join":
		_guest_over(reason)

## A guest's session is over: its own campaign comes back and, when the host's
## world was already up around it, the title opens with the reason on it.
func _guest_over(reason: String) -> void:
	var in_world := not _warband_scene.is_empty()
	print("WARBAND_FLOW guest over (%s)" % reason)
	# The scene hand-off ends the loan *after* the save decision. Returning
	# the books first would write a stale local campaign over a newer save.
	if in_world:
		goto(TITLE_SCENE)
	else:
		_end_warband_link(reason)
	_post_notice(reason)

## Drop the socket and the strip, and give a guest its own warband back. The
## controller reference goes first: the scene that owns those bodies is on its
## way out, and a session left holding it would step a corpse between the free
## and the next scene's ready.
func _end_warband_link(reason: String) -> void:
	var was_waiting := _door != TitleDoor.IDLE
	if was_waiting:
		active = false
		_door = TitleDoor.IDLE
	_closing = true
	upnp.close_port()
	if session != null:
		print("WARBAND_FLOW closed (%s)" % reason)
		session.leave()
		# Free the canonical RPC path immediately for cancel + same-frame JOIN.
		remove_child(session)
		session.queue_free()
		session = null
	_closing = false
	if banner != null:
		remove_child(banner)
		banner.queue_free()
		banner = null
	_warband_scene = ""
	warband_intent.clear()
	guest_field = {}
	set_process(false)
	var warband := get_node_or_null("/root/Warband")
	if warband != null and bool(warband.get("lent")):
		warband.end_loan()
	if was_waiting:
		title_entry_changed.emit("")
