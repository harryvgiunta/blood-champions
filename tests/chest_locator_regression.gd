extends SceneTree
## Compass and personal markers. The ability-chest rehearsal owns real walking, the
## R prompt, opening/closing a draft and the rendered view through both shoulders.

const Director = preload("res://scripts/roguelite/run_director.gd")
const Locator = preload("res://scripts/roguelite/chest_locator.gd")
const Player = preload("res://scripts/roguelite/run_player.gd")

var failures := 0


func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		push_error(why)


func _initialize() -> void:
	call_deferred("exercise")


func marked(chest: Node3D) -> bool:
	var pin := chest.get_node_or_null("PersonalChestMarker") as Sprite3D
	return pin != null and pin.is_visible_in_tree() and pin.texture != null


func exercise() -> void:
	var field := Node3D.new()
	root.add_child(field)
	var d := Director.new()
	field.add_child(d)
	d.world = field
	d.stage = field
	d.run_active = true
	d.run_seed = 412
	d._floor_serial = 8
	# Install the HUD after the first wave drop; the nearer wrong-colour
	# personal box must not win. Later boxes arrive through the spawn signal.
	var other := d._spawn_prop("chest", Vector3(0, 0, 2), {"owner": 7, "style": "mini"})
	var first := d._spawn_prop("chest", Vector3(0, 0, 12), {"owner": 1})
	var locator := Locator.new()
	field.add_child(locator)
	locator.setup(d)
	d._spawn_prop("shop", Vector3.ZERO, {"stock": {1: []}})
	d._spawn_prop("portal", Vector3.ZERO, {"biome": "wilderness"})
	var second := d._spawn_prop("chest", Vector3(16, 0, 0), {"owner": 1, "style": "elite"})
	locator.locate(Vector3.ZERO, Basis.IDENTITY, 1)
	check(locator.target_serial == first.get_meta("serial") and locator._count == 2,
		"both of my chests have pips, never a paid stall, gate or another soul's reward")
	check(locator.metres == 12 and locator._pips[locator._nearest].is_equal_approx(Vector2.DOWN),
		"nearest chest directly behind: the needle points back and reads its distance")
	locator.locate(Vector3.ZERO, Basis(Vector3.UP, PI), 1)
	check(locator._pips[locator._nearest].is_equal_approx(Vector2.UP), "turning to face it turns the needle forward")
	locator.locate(Vector3(15, 0, 0), Basis(Vector3.RIGHT, PI / 2), 1)
	check(locator.target_serial == second.get_meta("serial") and locator.metres == 1
		and locator._pips[locator._nearest].is_equal_approx(Vector2.RIGHT),
		"walking selects the new nearest; steep pitch preserves the right-hand bearing")
	check(not marked(first) and not marked(second), "a solo player has no ownership clutter")
	for peer: int in [1, 7]:
		var player := Player.new()
		field.add_child(player)
		player.bind(null, d, peer, peer, "bow_long")
		d.players[peer] = player
	var shared := d._spawn_prop("chest", Vector3(4, 0, 0), {"owner": 0})
	locator.locate(Vector3.ZERO, Basis.IDENTITY, 1)
	check(marked(first) and marked(second) and not marked(other) and not marked(shared),
		"when a guest joins, all of my boxes get markers, not just the nearest one or the shared Key")
	var pin := first.get_node("PersonalChestMarker") as Sprite3D
	var low := pin.position.y
	var detail := first.get_node("FocusDetail") as Node3D
	detail.show()
	check(pin.position.y > low + 1.0, "the marker clears the owner plaque during inspection")
	detail.hide()
	locator.refresh(field, null, true)
	check(not marked(first) and not marked(second), "a draft leaves the view clear of ownership icons")
	locator.locate(Vector3.ZERO, Basis.IDENTITY, 7)
	check(marked(other) and not marked(first) and not marked(second) and not marked(shared),
		"the guest sees only the guest's own mini cache")
	d._door = {"ticket": 14}
	locator.refresh(field, null, false)
	check(not locator.visible and locator.target_serial == 0 and not marked(other), "a pending gate has no live route or markers")
	d._door.clear()
	d._clear_stage_props()
	locator.locate(Vector3.ZERO, Basis.IDENTITY, 1)
	check(not locator.visible, "old field never paints, even before deferred frees")

	# Reliable replay: the shared gear chest was only dealt to two players.
	# A guest's receipt can spend its helping while the prop stays on the floor.
	d._client = true
	var piece := {"uid": "g_shared_1", "slot": "chest", "set": 1, "item_id": "armor_leather_chest",
		"name": "Leather Jerkin", "rarity": "common", "level": 1, "stats": {"max_hp_flat": 12}}
	var payload := {"payout": "gear", "offer_kind": "gear", "style": "mini",
		"offers": {1: ["g_shared_1"], 7: ["g_shared_1"]}, "gear": {"g_shared_1": piece}}
	var event := {"t": "prop", "kind": "chest", "serial": 81, "at": Vector3(4, 0, 0), "payload": payload}
	d.apply_event(event)
	d.apply_event(event)
	locator.locate(Vector3.ZERO, Basis.IDENTITY, 3)
	check(not locator.visible, "a soul with no offer on a shared gear chest gets no pip")
	locator.locate(Vector3.ZERO, Basis.IDENTITY, 1)
	check(locator.target_serial == 81 and locator._count == 1, "a replayed prop still makes just one eligible pip")
	d.apply_event({"t": "draft_reply", "serial": 81, "ok": true, "claimed": true, "field": 8, "seed": 412})
	locator.locate(Vector3.ZERO, Basis.IDENTITY, 1)
	check(not locator.visible, "a guest's acknowledged share isn't advertised a second time")
	locator.locate(Vector3.ZERO, Basis.IDENTITY, 7)
	check(locator.target_serial == 81, "the other dealt peer can still find the shared chest")
	d.apply_event({"t": "prop_gone", "serial": 81})
	locator.locate(Vector3.ZERO, Basis.IDENTITY, 7)
	check(not locator.visible, "prop_gone retires the route in the same frame")
	event.serial = 82
	event.users = {1: true}
	d.apply_event(event)
	locator.locate(Vector3.ZERO, Basis.IDENTITY, 1)
	check(not locator.visible, "late-sync replays spent shares, not just the standing wood")
	var restored := d.prop_for_serial(82)
	restored.free()
	locator.locate(Vector3.ZERO, Basis.IDENTITY, 7)
	check(not locator.visible, "a freed prop cannot leave an invalid target")
	field.free()
	print("CHEST_LOCATOR_REGRESSION failures=", failures)
	quit(0 if failures == 0 else 1)
