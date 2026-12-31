class_name RogueliteHud
extends CanvasLayer
## A field ledger for the encounter and resources. Shops use a board;
## a chest's private hand stands in the island itself.
##
## Combat counters read the live run, including changes that don't emit
## state_changed (spawns, revives and gold drain). Each part of the plate
## redraws only when its own inputs change.
##
## Only the shop holds the pointer. The wipe receipt lives in the
## field ledger's corner; its one button dismisses the local copy, not the run.

const Ledger = preload("res://scripts/ui/ledger_theme.gd")
const AbilityRules = preload("res://scripts/ability_rules.gd")
const AbilityCopy = preload("res://scripts/ui/ability_copy.gd")
const InventoryArt = preload("res://scripts/ui/inventory_art.gd")
const Armor = preload("res://scripts/armor_data.gd")
const State = preload("res://scripts/player_state.gd")
const GearStats = preload("res://scripts/roguelite/gear_stats.gd")
const ArmorLoot = preload("res://scripts/roguelite/armor_loot.gd")
const LecternTree = preload("res://scripts/roguelite/lectern_tree.gd")
const SkillIcons = preload("res://scripts/skills/skill_icons.gd")
const TreeNodeIcons = preload("res://scripts/roguelite/tree_node_icons.gd")
const Mods = preload("res://scripts/roguelite/mod_catalog.gd")
const LecternPanel = preload("res://scripts/roguelite/lectern_panel.gd")
const Props = preload("res://scripts/roguelite/roguelite_props.gd")
const ChestLocator = preload("res://scripts/roguelite/chest_locator.gd")
const PointerGate = preload("res://scripts/pointer_gate.gd")
const GearCompare = preload("res://scripts/ui/gear_compare.gd")

const LAYER := 7
enum ShopPage { WEAPONS, GEAR, FORGE, SUPPLIES, WARES, TRAINING, COMPACTS }
const CARD_COLUMNS := 3
const CARD_GAP := 14
const SHOP_CARD_WIDTH := 380.0
## Panel margins and room for a vertical scrollbar, even before it appears.
const SHOP_GUTTER := 44.0 + 24.0
const Card = preload("res://scripts/roguelite/reward_card.gd")
const INK := Color(0.94, 0.88, 0.72)
const MUTED := Color(0.70, 0.64, 0.52)
const BRASS := Color(0.85, 0.72, 0.42)
const TAB_ACCENTS := {
	ShopPage.WEAPONS: Color("f8ca59"),
	ShopPage.GEAR: Color("5cd8ff"),
	ShopPage.FORGE: Color("ff8442"),
	ShopPage.SUPPLIES: Color("65e898"),
}
const TAB_TITLES := {
	ShopPage.WEAPONS: "WEAPONS",
	ShopPage.GEAR: "GEAR",
	ShopPage.FORGE: "FORGE",
	ShopPage.SUPPLIES: "SUPPLIES",
}


## Animated border shimmer & twinkling star sparkles around Peddler tab buttons
## so unselected shop sections visibly beckon while the active tab stays highlighted.
class TabSparkleOverlay extends Control:
	var accent := Color("f8ca59")
	var selected := false
	var phase := 0.0
	var elapsed := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _perimeter_point(t: float, rect: Rect2) -> Vector2:
		var u := fposmod(t, 1.0)
		var w := rect.size.x
		var h := rect.size.y
		var perim := 2.0 * (w + h)
		if perim <= 1.0:
			return rect.position
		var d := u * perim
		if d < w:
			return Vector2(rect.position.x + d, rect.position.y)
		d -= w
		if d < h:
			return Vector2(rect.end.x, rect.position.y + d)
		d -= h
		if d < w:
			return Vector2(rect.end.x - d, rect.end.y)
		d -= w
		return Vector2(rect.position.x, rect.end.y - d)

	func _draw_star(center: Vector2, radius: float, colour: Color) -> void:
		if radius <= 0.4 or colour.a <= 0.02:
			return
		var outer := radius
		var inner := radius * 0.28
		var pts := PackedVector2Array([
			center + Vector2(0.0, -outer),
			center + Vector2(inner, -inner),
			center + Vector2(outer, 0.0),
			center + Vector2(inner, inner),
			center + Vector2(0.0, outer),
			center + Vector2(-inner, inner),
			center + Vector2(-outer, 0.0),
			center + Vector2(-inner, -inner),
		])
		draw_colored_polygon(pts, colour)
		draw_circle(center, maxf(1.2, radius * 0.26), Color(1.0, 0.99, 0.94, minf(1.0, colour.a * 1.2)))

	func _draw() -> void:
		if size.x < 8.0 or size.y < 8.0:
			return
		var inset := Rect2(Vector2(1.5, 1.5), size - Vector2(3.0, 3.0))
		if selected:
			# Clear, unmistakable steady golden-accent highlight on the active tab.
			var pulse := 0.84 + 0.16 * sin(elapsed * 2.8)
			draw_rect(inset.grow(1.5), Color(accent.r, accent.g, accent.b, 0.28 * pulse), false, 4.0)
			draw_rect(inset, Color(accent.lightened(0.28).r, accent.lightened(0.28).g, accent.lightened(0.28).b, 0.98), false, 2.2)
			draw_line(Vector2(inset.position.x + 8.0, inset.position.y + 2.0),
				Vector2(inset.end.x - 8.0, inset.position.y + 2.0),
				Color(1.0, 0.97, 0.86, 0.72 * pulse), 2.0)
			draw_line(Vector2(inset.position.x + 10.0, inset.end.y - 2.0),
				Vector2(inset.end.x - 10.0, inset.end.y - 2.0),
				Color(accent.r, accent.g, accent.b, 0.92), 2.5)
			for corner in [inset.position + Vector2(4.0, 4.0), Vector2(inset.end.x - 4.0, inset.position.y + 4.0)]:
				_draw_star(corner, 4.5 * pulse, Color(1.0, 0.97, 0.84, 0.88 * pulse))
			return

		# Unselected options: vibrant breathing colored rim + orbiting comet streaks + twinkling sparkles.
		var breathe := 0.55 + 0.45 * sin(elapsed * 2.6 + phase * TAU)
		var rim_col := Color(accent.r, accent.g, accent.b, 0.46 + 0.34 * breathe)
		draw_rect(inset, rim_col, false, 1.8)

		# Two opposite glowing comet trails orbiting the button border in shifting accent/gold hues.
		var base_t := elapsed * 0.24 + phase
		for comet_idx in 2:
			var head_t := base_t + float(comet_idx) * 0.5
			var streak_col := accent.lightened(0.22) if comet_idx == 0 else Color("ffe89a").lerp(accent, 0.35)
			var steps := 10
			var prev := _perimeter_point(head_t, inset)
			for s in range(1, steps + 1):
				var frac := float(s) / float(steps)
				var pt := _perimeter_point(head_t - frac * 0.14, inset)
				var alpha := pow(1.0 - frac, 1.7) * 0.92
				draw_line(prev, pt, Color(streak_col.r, streak_col.g, streak_col.b, alpha), lerpf(3.2, 1.0, frac))
				prev = pt
			var head_pt := _perimeter_point(head_t, inset)
			_draw_star(head_pt, 5.8 + 1.4 * breathe, Color(streak_col.r, streak_col.g, streak_col.b, 0.96))

		# Six twinkling star sparkles distributed around the perimeter.
		for k in 6:
			var twinkle := sin(elapsed * (3.6 + float(k) * 0.55) + phase * 9.0 + float(k) * 1.9)
			if twinkle <= 0.15:
				continue
			var strength := clampf((twinkle - 0.15) / 0.85, 0.0, 1.0)
			var u := fposmod(float(k) / 6.0 + elapsed * 0.035 + phase * 0.5, 1.0)
			var pt := _perimeter_point(u, inset)
			var sparkle_col := Color(1.0, 0.98, 0.88).lerp(accent, 0.45 if k % 2 == 0 else 0.78)
			sparkle_col.a = strength * 0.95
			_draw_star(pt, lerpf(2.2, 6.2, strength), sparkle_col)

var world = null
var director = null
var _root: Control
var _locator: ChestLocator
var _top: PanelContainer
var _island_label: Label
var _wave_label: Label
var _hostile_label: Label
var _purse_label: Label
var _luck_label: Label
var _weapon_label: Label
var _overheat_label: Label
var _meatball_label: Label
var _warthog_label: Label
var _orbit_label: Label
var _ossuary_label: Label
var _avatar_label: Label
var _mace_kb_label: Label
var _liar_label: Label
var _risk_label: Label
var _hotkey_bar: HBoxContainer
var _hotkey_widgets: Dictionary = {}
var _hotkey_icons: Dictionary = {}
var _spellbook_badge: PanelContainer
var _spellbook_count_lbl: Label
var _skill_tree_badge: PanelContainer
var _skill_tree_count_lbl: Label
var _forge_button: Button
var _trial_label: Label
var _downed_label: Label
var _recap: PanelContainer
var _recap_title: Label
var _recap_floor: Label
var _recap_record: Label
var _recap_kills: Label
var _recap_earned: Label
var _recap_bank_caption: Label
var _recap_bank: Label
var _recap_gold: Label
var _recap_guide: Label
var _recap_released_aim := false
var _overlay: Control
var _overlay_title: Label
var _overlay_body: VBoxContainer
var _overlay_hint: Label
var _overlay_serial := 0
var _shop_open := false
var _gear_only := false
var _shop_page := ShopPage.WARES
var _shop_wares: Array = []
var _shop_heading := ""
var _shop_gold := 0
var _shop_scroll: ScrollContainer
var _training_button: Button
var _gear_button: Button
var _reroll_slot: Control
var _reroll_button: Button
var _reroll_quote := {}
var _close_shop: Button
var _supplies_button: Button
var _forge_card: Card
var _forge_controls: VBoxContainer
var _forge_target := "main"
var _tab_sparkles: Dictionary = {}  # ShopPage -> TabSparkleOverlay
var _tab_fx_time := 0.0
var _lectern: LecternPanel
var _compare_popup: GearCompare.ComparePopup
var _gear_choice: Control
var _gear_choice_serial := 0
var _gear_choice_slide_sig := ""
var _gear_choice_pending := false
var _gear_choice_count := 0
var _shop_buttons: Array[Button] = []
var _last_biome := ""
var _last_loop := -1
var _last_level := -1
var _last_island := -1
var _last_stop := ""
var _last_trial := ""
var _last_double := false
var _last_risk := ""
var _last_hostiles := -1
var _last_mob_slots := -1
var _last_kills := -1
var _last_gold := -1
var _last_keys := -1
var _last_luck := 0
var _last_physics_frame := -1
@onready var _meta = get_node_or_null("/root/Roguelite")


func setup(world_node: Node3D, director_node) -> void:
	world = world_node
	director = director_node
	layer = LAYER
	_build()
	director.run_started.connect(_on_run_started)
	director.run_wiped.connect(_show_recap)
	director.state_changed.connect(world.hud.refresh_inventory)


func _build() -> void:
	_root = Control.new()
	_root.name = "RoguelitePlate"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_locator = ChestLocator.new()
	_root.add_child(_locator)
	_locator.setup(director)

	# Let the ledger shrink again when a long floor or trial name changes.
	var corner := VBoxContainer.new()
	corner.position = Vector2(14, 14)
	corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(corner)
	_top = PanelContainer.new()
	_top.name = "RunLedger"
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.visible = false
	_top.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_top.custom_minimum_size.x = 352
	var iron := Ledger.iron_panel()
	iron.content_margin_left = 15
	iron.content_margin_right = 15
	iron.content_margin_top = 8
	iron.content_margin_bottom = 9
	_top.add_theme_stylebox_override("panel", iron)
	corner.add_child(_top)
	var ledger := VBoxContainer.new()
	ledger.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ledger.add_theme_constant_override("separation", 1)
	_top.add_child(ledger)
	var folio := _ledger_row(ledger)
	_wave_label = _ledger_label(folio, 15, BRASS)
	_wave_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_trial_label = _ledger_label(folio, 15, Ledger.BONE_DIM)
	_island_label = _ledger_label(ledger, 29, Ledger.BONE)
	_island_label.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	var rule := ColorRect.new()
	rule.color = Color("786440")
	rule.custom_minimum_size.y = 1
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ledger.add_child(rule)
	var counts := _ledger_row(ledger)
	_hostile_label = _ledger_label(counts, 17, Ledger.BONE)
	_hostile_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_purse_label = _ledger_label(counts, 16, BRASS)
	_luck_label = _ledger_label(counts, 16, BRASS)
	_luck_label.hide()
	_weapon_label = _ledger_label(ledger, 15, INK)
	_weapon_label.hide()
	_overheat_label = _ledger_label(ledger, 15, Color("ff9442"))
	_overheat_label.hide()
	_meatball_label = _ledger_label(ledger, 15, Color("d978ff"))
	_meatball_label.hide()
	_warthog_label = _ledger_label(ledger, 15, Color("ff9a38"))
	_warthog_label.hide()
	_orbit_label = _ledger_label(ledger, 15, Color("76eaff"))
	_orbit_label.hide()
	_ossuary_label = _ledger_label(ledger, 15, Color("c9a4ff"))
	_ossuary_label.hide()
	_avatar_label = _ledger_label(ledger, 15, Color("e6f2ff"))
	_avatar_label.hide()
	_mace_kb_label = _ledger_label(ledger, 15, Color("cdeeff"))
	_mace_kb_label.hide()
	_liar_label = _ledger_label(ledger, 15, Color("ff9e9e"))
	_liar_label.hide()
	_risk_label = _ledger_label(ledger, 14, Color(1.0, 0.74, 0.42))
	_risk_label.hide()

	# Full 7-slot Active Hotkey Bar (RMB, F, G, 1, 2, 3, 4) with live cooldown sweeps
	# plus a compact [U] Spellbook indicator lighting up whenever >7 skills are owned.
	_hotkey_bar = HBoxContainer.new()
	_hotkey_bar.name = "ActiveHotkeyBar"
	_hotkey_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hotkey_bar.offset_left = -354
	_hotkey_bar.offset_right = 354
	_hotkey_bar.offset_top = -88
	_hotkey_bar.offset_bottom = -14
	_hotkey_bar.add_theme_constant_override("separation", 8)
	_hotkey_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	_hotkey_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hotkey_bar.hide()
	_root.add_child(_hotkey_bar)
	for slot_key: String in LecternTree.HOTKEYS:
		var slot_panel := PanelContainer.new()
		slot_panel.name = "Slot_" + slot_key
		slot_panel.custom_minimum_size = Vector2(68, 68)
		slot_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sbox := StyleBoxFlat.new()
		sbox.bg_color = Color(0.08, 0.08, 0.11, 0.92)
		sbox.border_color = Color(0.50, 0.42, 0.28, 0.94)
		sbox.set_border_width_all(2)
		sbox.set_corner_radius_all(5)
		sbox.content_margin_left = 4
		sbox.content_margin_right = 4
		sbox.content_margin_top = 4
		sbox.content_margin_bottom = 4
		slot_panel.add_theme_stylebox_override("panel", sbox)
		var holder := Control.new()
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot_panel.add_child(holder)
		var icon := TextureRect.new()
		icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(icon)
		var cd_mask := ColorRect.new()
		cd_mask.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		cd_mask.color = Color(0.02, 0.02, 0.04, 0.72)
		cd_mask.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cd_mask.hide()
		holder.add_child(cd_mask)
		var cd_lbl := Label.new()
		cd_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		cd_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cd_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cd_lbl.add_theme_font_override("font", Ledger.FONT_DISPLAY)
		cd_lbl.add_theme_font_size_override("font_size", 16)
		cd_lbl.add_theme_color_override("font_color", Color(1.0, 0.92, 0.72))
		cd_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
		cd_lbl.add_theme_constant_override("outline_size", 3)
		cd_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(cd_lbl)
		var cap := Label.new()
		cap.name = "HotkeyBadge"
		cap.text = str(LecternTree.HOTKEY_LABELS[slot_key])
		cap.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		cap.offset_left = -2
		cap.offset_top = -2
		cap.grow_horizontal = Control.GROW_DIRECTION_END
		cap.grow_vertical = Control.GROW_DIRECTION_END
		cap.custom_minimum_size = Vector2(20, 18)
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cap.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cap.add_theme_font_override("font", Ledger.FONT_DISPLAY)
		cap.add_theme_font_size_override("font_size", 11 if slot_key == "rmb" else 13)
		cap.add_theme_color_override("font_color", Color(1.0, 0.96, 0.84))
		cap.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
		cap.add_theme_constant_override("outline_size", 2)
		var cap_box := StyleBoxFlat.new()
		cap_box.bg_color = Color(0.05, 0.06, 0.09, 0.96)
		cap_box.border_color = Color(0.92, 0.78, 0.44, 0.96)
		cap_box.set_border_width_all(1)
		cap_box.set_corner_radius_all(3)
		cap_box.content_margin_left = 4
		cap_box.content_margin_right = 4
		cap_box.content_margin_top = 1
		cap_box.content_margin_bottom = 1
		cap.add_theme_stylebox_override("normal", cap_box)
		cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(cap)
		var rank_lbl := Label.new()
		rank_lbl.name = "RankBadge"
		rank_lbl.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		rank_lbl.offset_left = -30
		rank_lbl.offset_top = -17
		rank_lbl.offset_right = 2
		rank_lbl.offset_bottom = 2
		rank_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		rank_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		rank_lbl.add_theme_font_override("font", Ledger.FONT_BODY)
		rank_lbl.add_theme_font_size_override("font_size", 11)
		rank_lbl.add_theme_color_override("font_color", Color(0.75, 0.96, 0.78))
		rank_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
		rank_lbl.add_theme_constant_override("outline_size", 2)
		var rank_box := StyleBoxFlat.new()
		rank_box.bg_color = Color(0.04, 0.05, 0.08, 0.88)
		rank_box.set_corner_radius_all(3)
		rank_box.content_margin_left = 3
		rank_box.content_margin_right = 3
		rank_box.content_margin_top = 0
		rank_box.content_margin_bottom = 1
		rank_lbl.add_theme_stylebox_override("normal", rank_box)
		rank_lbl.hide()
		rank_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(rank_lbl)
		_hotkey_bar.add_child(slot_panel)
		_hotkey_widgets[slot_key] = {"panel": slot_panel, "icon": icon, "cd_mask": cd_mask, "cd_lbl": cd_lbl, "cap": cap, "rank": rank_lbl}

	_spellbook_badge = PanelContainer.new()
	_spellbook_badge.name = "SpellbookBadge"
	_spellbook_badge.custom_minimum_size = Vector2(62, 68)
	_spellbook_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var book_box := StyleBoxFlat.new()
	book_box.bg_color = Color(0.08, 0.09, 0.12, 0.90)
	book_box.border_color = Color(0.42, 0.38, 0.30, 0.88)
	book_box.set_border_width_all(2)
	book_box.set_corner_radius_all(5)
	book_box.content_margin_left = 4
	book_box.content_margin_right = 4
	book_box.content_margin_top = 4
	book_box.content_margin_bottom = 4
	_spellbook_badge.add_theme_stylebox_override("panel", book_box)
	var bhold := Control.new()
	bhold.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_spellbook_badge.add_child(bhold)
	var u_cap := Label.new()
	u_cap.text = "U"
	u_cap.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	u_cap.offset_left = -2
	u_cap.offset_top = -2
	u_cap.custom_minimum_size = Vector2(20, 18)
	u_cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	u_cap.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	u_cap.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	u_cap.add_theme_font_size_override("font_size", 13)
	u_cap.add_theme_color_override("font_color", Color(1.0, 0.96, 0.84))
	var ucap_box := StyleBoxFlat.new()
	ucap_box.bg_color = Color(0.05, 0.06, 0.09, 0.96)
	ucap_box.border_color = Color(0.92, 0.78, 0.44, 0.96)
	ucap_box.set_border_width_all(1)
	ucap_box.set_corner_radius_all(3)
	ucap_box.content_margin_left = 4
	ucap_box.content_margin_right = 4
	u_cap.add_theme_stylebox_override("normal", ucap_box)
	u_cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bhold.add_child(u_cap)
	_spellbook_count_lbl = Label.new()
	_spellbook_count_lbl.name = "SpellbookCount"
	_spellbook_count_lbl.text = "BOOK"
	_spellbook_count_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_spellbook_count_lbl.offset_top = 14
	_spellbook_count_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_spellbook_count_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_spellbook_count_lbl.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	_spellbook_count_lbl.add_theme_font_size_override("font_size", 14)
	_spellbook_count_lbl.add_theme_color_override("font_color", INK)
	_spellbook_count_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	_spellbook_count_lbl.add_theme_constant_override("outline_size", 2)
	_spellbook_count_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bhold.add_child(_spellbook_count_lbl)
	_hotkey_bar.add_child(_spellbook_badge)

	_skill_tree_badge = PanelContainer.new()
	_skill_tree_badge.name = "SkillTreeBadge"
	_skill_tree_badge.custom_minimum_size = Vector2(68, 68)
	_skill_tree_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t_box := StyleBoxFlat.new()
	t_box.bg_color = Color(0.08, 0.08, 0.14, 0.92)
	t_box.border_color = Color(0.56, 0.44, 0.78, 0.92)
	t_box.set_border_width_all(2)
	t_box.set_corner_radius_all(5)
	t_box.content_margin_left = 4
	t_box.content_margin_right = 4
	t_box.content_margin_top = 4
	t_box.content_margin_bottom = 4
	_skill_tree_badge.add_theme_stylebox_override("panel", t_box)
	var thold := Control.new()
	thold.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_skill_tree_badge.add_child(thold)
	var t_cap := Label.new()
	t_cap.text = "T"
	t_cap.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	t_cap.offset_left = -2
	t_cap.offset_top = -2
	t_cap.custom_minimum_size = Vector2(20, 18)
	t_cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t_cap.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	t_cap.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	t_cap.add_theme_font_size_override("font_size", 13)
	t_cap.add_theme_color_override("font_color", Color(1.0, 0.96, 0.84))
	var tcap_box := StyleBoxFlat.new()
	tcap_box.bg_color = Color(0.05, 0.06, 0.09, 0.96)
	tcap_box.border_color = Color(0.92, 0.78, 0.44, 0.96)
	tcap_box.set_border_width_all(1)
	tcap_box.set_corner_radius_all(3)
	tcap_box.content_margin_left = 4
	tcap_box.content_margin_right = 4
	t_cap.add_theme_stylebox_override("normal", tcap_box)
	t_cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thold.add_child(t_cap)
	_skill_tree_count_lbl = Label.new()
	_skill_tree_count_lbl.name = "SkillTreeCount"
	_skill_tree_count_lbl.text = "TREE"
	_skill_tree_count_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_skill_tree_count_lbl.offset_top = 14
	_skill_tree_count_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_skill_tree_count_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_skill_tree_count_lbl.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	_skill_tree_count_lbl.add_theme_font_size_override("font_size", 13)
	_skill_tree_count_lbl.add_theme_color_override("font_color", INK)
	_skill_tree_count_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	_skill_tree_count_lbl.add_theme_constant_override("outline_size", 2)
	_skill_tree_count_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	thold.add_child(_skill_tree_count_lbl)
	_hotkey_bar.add_child(_skill_tree_badge)

	_downed_label = Label.new()
	_downed_label.name = "Downed"
	_downed_label.text = "Downed  ·  Spectating until the living clear this floor"
	_downed_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_downed_label.offset_left = -300
	_downed_label.offset_right = 300
	_downed_label.offset_top = -196
	_downed_label.offset_bottom = -160
	_downed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_downed_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_downed_label.add_theme_font_override("font", Ledger.FONT_BODY)
	_downed_label.add_theme_color_override("font_color", Ledger.BONE)
	_downed_label.add_theme_color_override("font_outline_color", Color("271418"))
	_downed_label.add_theme_constant_override("outline_size", 4)
	_downed_label.add_theme_font_size_override("font_size", 22)
	_downed_label.visible = false
	_root.add_child(_downed_label)

	_overlay = Control.new()
	_overlay.name = "Overlay"
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.visible = false
	_root.add_child(_overlay)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.02, 0.03, 0.68)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.add_child(shade)
	var panel := PanelContainer.new()
	panel.name = "ShopPanel"
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.theme = Ledger.get_theme()
	# The window wears the same rendered iron plate every other panel in the game
	# does; a flat rectangle behind a set of textured cards reads as a debug box.
	panel.add_theme_stylebox_override("panel", _panel_skin())
	_overlay.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)
	var header := _ledger_row(column)
	_overlay_title = _ledger_label(header, 25, BRASS)
	_overlay_title.name = "ShopTitle"
	_overlay_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_overlay_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	_overlay_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_overlay_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_close_shop = Button.new()
	_close_shop.name = "CloseShop"
	_close_shop.text = "LEAVE SHOP"
	_close_shop.pressed.connect(close_all)
	header.add_child(_close_shop)
	var shelves := _ledger_row(column)
	shelves.add_theme_constant_override("separation", 10)
	_gear_button = _make_shop_tab("GearShop", ShopPage.WEAPONS, _turn_weapons, 0.0)
	_training_button = _make_shop_tab("Training", ShopPage.GEAR, _turn_gear, 0.25)
	_forge_button = _make_shop_tab("ForgeShop", ShopPage.FORGE, _turn_forge, 0.50)
	_supplies_button = _make_shop_tab("SuppliesShop", ShopPage.SUPPLIES, _turn_supplies, 0.75)
	for button in [_gear_button, _training_button, _forge_button, _supplies_button]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		shelves.add_child(button)
	# Keep a permanent fifth slot so hiding Re-roll on Forge/Supplies never
	# widens or shifts the four tab buttons.
	_reroll_slot = Control.new()
	_reroll_slot.name = "RerollSlot"
	_reroll_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reroll_slot.custom_minimum_size.y = 44
	_reroll_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shelves.add_child(_reroll_slot)
	_reroll_button = Button.new()
	_reroll_button.name = "Reroll"
	_reroll_button.theme_type_variation = &"PrimaryButton"
	_reroll_button.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_reroll_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_reroll_button.tooltip_text = "Refresh Peddler weapons & gear (scales with floor level and rises every reroll)."
	_reroll_button.pressed.connect(_on_reroll_pressed)
	_reroll_slot.add_child(_reroll_button)

	_shop_scroll = ScrollContainer.new()
	_shop_scroll.name = "ShopScroll"
	_shop_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_shop_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_shop_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	_shop_scroll.follow_focus = true
	column.add_child(_shop_scroll)
	_overlay_body = VBoxContainer.new()
	_overlay_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_overlay_body.add_theme_constant_override("separation", 8)
	_shop_scroll.add_child(_overlay_body)
	_overlay.resized.connect(_size_shop)
	_overlay_hint = Label.new()
	_overlay_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_overlay_hint.add_theme_color_override("font_color", MUTED)
	_overlay_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_overlay_hint.custom_minimum_size.y = 40
	_overlay_hint.add_theme_font_size_override("font_size", 15)
	column.add_child(_overlay_hint)
	_lectern = LecternPanel.new()
	_lectern.setup(director)
	_root.add_child(_lectern)
	_build_recap()
	_compare_popup = GearCompare.ComparePopup.new()
	_root.add_child(_compare_popup)


## The ledger's iron nine-slice, shared by the shop board and wipe receipt.
func _panel_skin() -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = Ledger.plate_texture("iron", "idle")
	box.texture_margin_left = Ledger.PLATE_MARGIN.x
	box.texture_margin_right = Ledger.PLATE_MARGIN.x
	box.texture_margin_top = Ledger.PLATE_MARGIN.y
	box.texture_margin_bottom = Ledger.PLATE_MARGIN.y
	box.content_margin_left = 22
	box.content_margin_right = 22
	box.content_margin_top = 16
	box.content_margin_bottom = 14
	return box


func _ledger_row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(row)
	return row


func _ledger_label(parent: Control, size: int, colour: Color, text: String = "") -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", Ledger.FONT_BODY)
	label.add_theme_color_override("font_color", colour)
	label.add_theme_font_size_override("font_size", size)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _make_shop_tab(node_name: String, page: ShopPage, action: Callable, phase_offset: float) -> Button:
	var btn := Button.new()
	btn.name = node_name
	btn.text = str(TAB_TITLES[page])
	btn.custom_minimum_size = Vector2(0, 44)
	btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	btn.add_theme_font_size_override("font_size", 18)
	btn.pressed.connect(action)
	var fx := TabSparkleOverlay.new()
	fx.name = "TabSparkles"
	fx.accent = TAB_ACCENTS[page]
	fx.phase = phase_offset
	btn.add_child(fx)
	_tab_sparkles[page] = fx
	return btn


func _style_shop_tab(btn: Button, page: ShopPage, active: bool) -> void:
	var accent: Color = TAB_ACCENTS[page]
	var title := str(TAB_TITLES[page])
	btn.text = "◆ %s ◆" % title if active else title
	btn.modulate = Color.WHITE
	var normal := StyleBoxFlat.new()
	normal.set_corner_radius_all(5)
	normal.content_margin_left = 10
	normal.content_margin_right = 10
	normal.content_margin_top = 6
	normal.content_margin_bottom = 6
	if active:
		normal.bg_color = accent.darkened(0.66)
		normal.bg_color.a = 0.96
		normal.border_color = accent.lightened(0.24)
		normal.set_border_width_all(2)
		normal.border_width_bottom = 3
	else:
		normal.bg_color = Color(0.09, 0.10, 0.13, 0.92).lerp(accent.darkened(0.78), 0.35)
		normal.border_color = accent.darkened(0.15)
		normal.set_border_width_all(1)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = accent.darkened(0.56 if active else 0.68)
	hover.bg_color.a = 0.96
	hover.border_color = accent.lightened(0.32)
	hover.set_border_width_all(2)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_stylebox_override("focus", hover)
	var text_col := Color(1.0, 0.97, 0.86) if active else accent.lightened(0.30)
	btn.add_theme_color_override("font_color", text_col)
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.98, 0.90))
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.98, 0.90))
	btn.add_theme_color_override("font_focus_color", Color(1.0, 0.98, 0.90))
	var fx: TabSparkleOverlay = _tab_sparkles.get(page)
	if fx != null:
		fx.selected = active
		fx.queue_redraw()


func _process(delta: float) -> void:
	# State changes can fire several times during a simulation step. Sample its
	# final values once for presentation; the modal owns the pointer every draw.
	var frame := Engine.get_physics_frames()
	if frame != _last_physics_frame:
		_last_physics_frame = frame
		_refresh()
	if _shop_open and not _gear_only:
		_tab_fx_time += delta
		for fx: TabSparkleOverlay in _tab_sparkles.values():
			if is_instance_valid(fx) and fx.is_visible_in_tree():
				fx.elapsed = _tab_fx_time
				fx.queue_redraw()
	if open_panels():
		PointerGate.release()


func _refresh() -> void:
	if _top == null:
		return
	var running := is_instance_valid(director) and bool(director.is_running())
	if _top.visible != running:
		_top.visible = running
		_show_band_purse(not running)
	if not running:
		_locator.clear_target()
		if _downed_label.visible:
			_downed_label.hide()
		if is_instance_valid(_hotkey_bar):
			_hotkey_bar.hide()
		if is_instance_valid(_weapon_label):
			_weapon_label.hide()
		if is_instance_valid(_overheat_label):
			_overheat_label.hide()
		if is_instance_valid(_meatball_label):
			_meatball_label.hide()
		if is_instance_valid(_warthog_label):
			_warthog_label.hide()
		if is_instance_valid(_orbit_label):
			_orbit_label.hide()
		if is_instance_valid(_ossuary_label):
			_ossuary_label.hide()
		if is_instance_valid(_avatar_label):
			_avatar_label.hide()
		if is_instance_valid(_mace_kb_label):
			_mace_kb_label.hide()
		if is_instance_valid(_liar_label):
			_liar_label.hide()
		return
	_refresh_level()
	var local = _local_player()
	_refresh_weapon_and_hotkeys(local)
	_locator.refresh(world, local, draft_open())
	if _shop_open:
		var stall: Node3D = director.prop_for_serial(_overlay_serial)
		if not is_instance_valid(stall) or not is_instance_valid(local) or not is_instance_valid(local.body) \
				or not local.body.alive or local.body.downed \
				or local.body.global_position.distance_to(stall.global_position) > director.INTERACT_REACH + 0.5:
			close_all()
	var downed := is_instance_valid(local) and bool(director.wave_active) and bool(local.is_downed())
	if _downed_label.visible != downed:
		_downed_label.visible = downed
	# The director adds on spawn, erases on defeat, and clears on stage change.
	# Preserve its count semantics (notably replica exclusion) without walking
	# the encounter again for a purse, luck or downed-body update.
	var mob_slots: int = director._mobs.size()
	var kills: int = director.total_kills
	var hostiles := _last_hostiles
	if director.is_client() or mob_slots != _last_mob_slots or kills != _last_kills:
		_last_mob_slots = mob_slots
		_last_kills = kills
		hostiles = int(director.live_hostile_count()) if director.has_method("live_hostile_count") else int(director._live_mobs())
	if hostiles != _last_hostiles:
		_last_hostiles = hostiles
		_hostile_label.text = "%d %s" % [hostiles, "hostile" if hostiles == 1 else "hostiles"]
	var gold := int(director.gold())
	if gold != _last_gold:
		_last_gold = gold
		_purse_label.text = "%d gold" % gold
	var luck := int(local.luck()) if is_instance_valid(local) else 0
	if luck != _last_luck:
		_last_luck = luck
		_luck_label.text = "Luck %d" % luck
		_luck_label.visible = luck > 0
	# Shared payouts and other shoppers change affordability, not these
	# offers. Leave the exact quotes, scroll and any held button in place.
	if _shop_open and gold != _shop_gold:
		_show_shop_gold(gold)


func _refresh_level() -> void:
	var biome: String = director.biome_id
	var biome_changed := biome != _last_biome
	if biome_changed or director.level != _last_level:
		_last_biome = biome
		_island_label.text = RunDirector.floor_name(biome).capitalize()
	var stop := ""
	var optin_boss: bool = director.has_method("optin_boss_active") and bool(director.optin_boss_active())
	var miniboss_live: bool = bool(director.get("_miniboss_active")) and not bool(director.level_cleared)
	if director.market_level:
		stop = "Market"
	elif optin_boss:
		stop = "Opt-In Boss Ambush"
	elif director.boss_level:
		stop = "Boss defeated" if director.level_cleared else "Boss floor"
	elif director.level_cleared:
		stop = "Cleared"
	elif miniboss_live:
		stop = "Wandering Mini-Boss"
	var contract: Dictionary = director.active_contract
	var params: Dictionary = contract.get("trial_params", {})
	var trial := str(params.get("label", contract.get("trial", "")))
	var chest: Variant = contract.get("chest")
	var doubled := chest is Dictionary and int(chest.get("mult", 1)) > 1 and not bool(director.boss_level)
	var level: int = director.level
	var loop_n: int = int(director.get("loop_count")) if director.get("loop_count") != null else 0
	var island := int(director.stage_index) + 1
	var risk := ""
	var risk_short := ""
	var p_mult := int(director.get("_pending_risk_mult"))
	var p_tier := str(director.get("_pending_risk_tier")).to_upper()
	if p_mult >= 2:
		risk = "NEXT LEVEL: %d× ENEMIES · %s CHEST" % [p_mult, p_tier]
		risk_short = "%d× Next" % p_mult
	elif bool(director.get("_risk_shrine_active")):
		var r_mult := int(director.get("_risk_mult"))
		var r_tier := str(director.get("_risk_reward_tier")).to_upper()
		var mult_tag := ("%d× " % r_mult) if r_mult >= 2 else ""
		var tier_tag := (" · %s CHEST" % r_tier) if not r_tier.is_empty() else ""
		if director.level_cleared:
			risk = "RISK %sCLEARED%s" % [mult_tag, tier_tag]
			risk_short = "%d× Cleared" % r_mult if r_mult >= 2 else "Risk Cleared"
		else:
			risk = "RISK: %sLEVEL%s" % [mult_tag, tier_tag]
			risk_short = "%d× Risk" % r_mult if r_mult >= 2 else "Risk"
	if biome_changed or loop_n != _last_loop or level != _last_level or island != _last_island or stop != _last_stop \
			or trial != _last_trial or doubled != _last_double or risk != _last_risk:
		_last_loop = loop_n
		_last_level = level
		_last_island = island
		_last_stop = stop
		_last_trial = trial
		_last_double = doubled
		_last_risk = risk
		var region: String = "BLOOD ARENA" if biome == "arena" else str(RogueliteStage.biome(biome).get("region", "REALM"))
		if loop_n > 0:
			_wave_label.text = "LOOP %d  ·  ACT %d/5 %s   /   FLOOR %02d / %d" % [loop_n, island, region, level, RunDirector.FINAL_LEVEL]
		else:
			_wave_label.text = "ACT %d/5 %s   /   FLOOR %02d / %d" % [island, region, level, RunDirector.FINAL_LEVEL]
		var tags := PackedStringArray()
		if loop_n > 0:
			if director.boss_level:
				tags.append("LOOP %d · SUPERBOSSES" % loop_n)
			else:
				tags.append("LOOP %d · %.1f× SWARMS" % [loop_n, float(director.loop_swarm_mult())])
			var guests: Variant = director.get("_guest_biomes")
			if guests is Array and not (guests as Array).is_empty():
				var g_names := PackedStringArray()
				for gb in (guests as Array):
					g_names.append(str(RogueliteStage.biome(str(gb)).get("region", str(gb).to_upper())))
				tags.append("BREACH: " + " + ".join(g_names))
		if biome == "arena":
			tags.append("2× GOLD BONUS")
		elif biome == "drowned_causeway":
			tags.append("SURGE WAVES")
		elif biome == "pale_gorge":
			tags.append("SHATTERED ICE")
		if not stop.is_empty():
			tags.append(stop)
		if not risk_short.is_empty():
			tags.append(risk_short)
		elif not trial.is_empty() and (stop.is_empty() or trial != "open") and not (RunDirector.is_detour_biome(biome) and trial == "2× Gold Bonus"):
			tags.append(trial if doubled else trial.capitalize() + " trial")
		if doubled:
			tags.append("2× reward")
		_trial_label.text = "  ·  ".join(tags)
		_risk_label.text = risk
		_risk_label.visible = not risk.is_empty()


## The ledger keeps the keys banked from boss chests even after a wipe.
func _banked_keys() -> int:
	return int(_meta.keys) if _meta != null else 0


func _local_player():
	if director == null:
		return null
	if world != null and world.get("controller") != null:
		return director.players.get(int(world.controller.local_peer_id))
	return director.players.get(1)


# --- the last page ----------------------------------------------------------

## Build the last page with the HUD, including its themed button and plate.
## Settling a wipe only fills in the figures and reveals the existing page.
func _build_recap() -> void:
	_recap = PanelContainer.new()
	_recap.name = "RunRecap"
	_recap.hide()
	_recap.position = Vector2(14, 14)
	_recap.custom_minimum_size.x = 424
	_recap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_recap.theme = Ledger.get_theme()
	_recap.add_theme_stylebox_override("panel", _panel_skin())
	_root.add_child(_recap)
	var page := VBoxContainer.new()
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_theme_constant_override("separation", 5)
	_recap.add_child(page)
	_ledger_label(page, 15, BRASS, "HEARTHSTEAD     /     RUN LEDGER")
	_recap_title = _ledger_label(page, 35, Ledger.BONE, "The band has fallen")
	_recap_title.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	_recap_floor = _ledger_label(page, 23, Ledger.BONE)
	_recap_record = _ledger_label(page, 18, BRASS)

	var totals := GridContainer.new()
	totals.columns = 2
	totals.mouse_filter = Control.MOUSE_FILTER_IGNORE
	totals.add_theme_constant_override("h_separation", 18)
	totals.add_theme_constant_override("v_separation", 0)
	page.add_child(HSeparator.new())
	page.add_child(totals)
	_recap_kills = _recap_row(totals, "Hostiles defeated")
	_recap_earned = _recap_row(totals, "Skill ranks unlocked")
	_recap_bank_caption = _ledger_label(totals, 18, Ledger.BONE_DIM, "Final weapon")
	_recap_bank_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_recap_bank = _recap_value(totals)
	_recap_gold = _recap_row(totals, "Gold carried (resets next run)")
	page.add_child(HSeparator.new())
	_ledger_label(page, 17, Ledger.BONE, "Starter kits wait in Hearthstead's Armory.")
	_ledger_label(page, 17, Ledger.BONE, "Lost on death: run gear, supplies, and skill tree.")
	_recap_guide = _ledger_label(page, 18, BRASS)
	_recap_guide.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var dismiss := Button.new()
	dismiss.name = "Dismiss"
	dismiss.text = "Close ledger   ·   Esc"
	dismiss.theme_type_variation = &"PrimaryButton"
	dismiss.focus_mode = Control.FOCUS_NONE
	# A click re-arms the world's capture. Act on the press, before the pointer
	# can move to the reticle between the down and up events.
	dismiss.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	dismiss.pressed.connect(func() -> void:
		get_viewport().set_input_as_handled()
		_dismiss_recap())
	page.add_child(dismiss)


## The host sent the fight's closing figures, not a request to pay anything.
## This page never joins open_panels(): the warband keeps moving.
func _show_recap(receipt: Dictionary, previous_best: int, banked_keys: int) -> void:
	if director.is_running():
		return
	_refresh() # Retire the combat plate even on a guest between physics ticks.
	var loop_n := int(receipt.get("loop", 0))
	var reached := int(receipt.level)
	var eff_reached := int(receipt.get("effective_level", reached + loop_n * RunDirector.FINAL_LEVEL))
	if receipt.get("reason") == "victory":
		_recap_title.text = "Victory — Loop %d Conquered!" % loop_n if loop_n > 0 else "Victory — All 5 Realms Conquered!"
	else:
		_recap_title.text = "The band has fallen  ·  Loop %d" % loop_n if loop_n > 0 else "The band has fallen"
	if loop_n > 0:
		_recap_floor.text = "Loop %d · Floor %d (Depth %d)   ·   %s" % [
			loop_n, reached, eff_reached, RunDirector.floor_name(str(receipt.biome)).capitalize()]
	else:
		_recap_floor.text = "Floor %d   ·   %s" % [reached, RunDirector.floor_name(str(receipt.biome)).capitalize()]
	_recap_record.visible = previous_best >= 0
	if previous_best >= 0:
		var record := "Best remains floor %d" % previous_best
		if eff_reached > previous_best:
			record = "New depth record   ·   previously floor %d" % previous_best \
				if previous_best > 0 else "New depth record   ·   first recorded floor"
		elif eff_reached == previous_best:
			record = "Depth record tied   ·   floor %d" % eff_reached
		_recap_record.text = record
	_recap_kills.text = str(int(receipt.kills))
	var local_run = _local_player()
	var total_ranks := 0
	var final_wep := "Starter"
	if is_instance_valid(local_run):
		for r in local_run.lectern_ranks.values():
			total_ranks += int(r)
		var wp: Dictionary = local_run.weapon_piece
		if not wp.is_empty():
			final_wep = GearStats.display_name(wp)
		elif not str(local_run.weapon_id).is_empty() and State.ITEMS.has(local_run.weapon_id):
			final_wep = str(State.ITEMS[local_run.weapon_id].name)
	_recap_earned.visible = true
	_recap_earned.text = str(total_ranks)
	_recap_bank_caption.visible = true
	_recap_bank.visible = true
	_recap_bank.text = final_wep
	_recap_gold.text = str(int(receipt.gold))
	_recap_guide.text = "Swap class kit in the Starter Armory, or press R at the blue waygate."
	_recap.reset_size()
	_recap.show()
	# Offer a cursor once, not every frame. Clicking anywhere else still plays
	# normally; no veil, focus grab or pause, even if the other peer never clicks.
	_recap_released_aim = PointerGate.armed
	PointerGate.armed = false
	PointerGate.release()


func _recap_row(grid: GridContainer, caption: String) -> Label:
	_ledger_label(grid, 18, Ledger.BONE_DIM, caption).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return _recap_value(grid)


func _recap_value(grid: GridContainer) -> Label:
	var amount := _ledger_label(grid, 20, Ledger.BONE)
	amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return amount


func _on_run_started() -> void:
	# If the host starts while this guest is still reading, restore the aim
	# engagement the receipt released. The world's focus/capture policy still
	# decides whether this window may actually take the mouse.
	if _recap_released_aim:
		PointerGate.armed = true
	_dismiss_recap()


func _dismiss_recap() -> void:
	if _recap != null:
		_recap.hide()
	_recap_released_aim = false


# --- the draft and the shop -------------------------------------------------

@warning_ignore("unused_parameter")
func open_draft(serial: int, offers: Array, title: String = "REWARD CHEST",
		hint: String = "Equip one piece immediately, or sell it right now for gold.",
		kind: String = "gear", tier: String = "") -> void:
	if offers.is_empty() or (kind != "gear" and kind != "skill") or not is_instance_valid(director) or not is_instance_valid(world):
		return
	var chest: Node3D = director.prop_for_serial(serial)
	if Props.prop_kind(chest) != "chest" or not is_instance_valid(world.controller):
		return
	var payload := Props.payload_of(chest)
	var owner := int(payload.get("owner", 0))
	var peer := int(director.local_peer())
	var actor = world.controller.active_body()
	if (owner > 0 and owner != peer) or director._offers_for(serial, peer) != offers \
			or not is_instance_valid(actor) or not actor.alive or actor.downed \
			or actor.global_position.distance_to(chest.global_position) > director.INTERACT_REACH + 1.0:
		return
	var slide_sig := "%d:%s:%s" % [serial, kind, ",".join(offers.map(func(x): return str(x)))]
	if is_instance_valid(_gear_choice) and _gear_choice_serial == serial and _gear_choice_slide_sig == slide_sig:
		return
	close_all()
	_gear_choice_slide_sig = slide_sig
	var driver = world.controller
	driver.cancel_attack()
	if actor.combat.blocking:
		driver.act("block", {"pressed": false, "forward": Vector3.ZERO})
	if kind == "skill":
		_open_skill_choice(serial, chest, offers, title, hint)
	else:
		_open_gear_choice(serial, chest, offers, title, hint)


## 3-option RNG Skill Chest modal:
##   0) Starter node on a random constellation
##   1) Already known (but not maxed) node upgrade
##   2) New tree/fork (including cross-branch combo unlocks)
func _open_skill_choice(serial: int, chest: Node3D, offers: Array, title: String, hint: String) -> void:
	_close_gear_choice()
	var payload := Props.payload_of(chest)
	var skill_meta_list: Array = payload.get("skill_offers", [])
	var meta_by_id := {}
	for row in skill_meta_list:
		if row is Dictionary and row.has("id"):
			meta_by_id[str(row.id)] = row
	var modal := Control.new()
	modal.name = "SkillChoiceOverlay"
	modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(modal)
	_gear_choice = modal
	_gear_choice_serial = serial
	_gear_choice_pending = false
	_gear_choice_count = offers.size()
	PointerGate.release()

	var shade := ColorRect.new()
	shade.color = Color(0.015, 0.015, 0.036, 0.78)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	modal.add_child(shade)

	var panel := PanelContainer.new()
	panel.name = "SkillChoicePanel"
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.offset_left = -600
	panel.offset_right = 600
	panel.offset_top = -340
	panel.offset_bottom = 340
	panel.theme = Ledger.get_theme()
	panel.add_theme_stylebox_override("panel", _panel_skin())
	modal.add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	panel.add_child(col)

	var local_run = _local_player()
	var avail_sp := int(local_run.available_skill_points()) if is_instance_valid(local_run) else 0

	var header := _ledger_row(col)
	var heading := _ledger_label(header, 28, Color("d3a8ff"), title.to_upper())
	heading.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var sp_pill := _ledger_label(header, 16, BRASS if avail_sp > 0 else Color("e57c6c"),
		"SKILL POINTS: %d" % avail_sp)
	sp_pill.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	var view_btn := Button.new()
	view_btn.name = "ViewTreeBtn"
	view_btn.text = "VIEW MY TREE [T]"
	view_btn.pressed.connect(func() -> void: open_lectern())
	header.add_child(view_btn)

	var close_btn := Button.new()
	close_btn.text = "STEP AWAY  ·  ESC"
	close_btn.pressed.connect(_close_gear_choice)
	header.add_child(close_btn)

	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 14)
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(cards)

	var peer := int(director.local_peer())
	var ranks: Dictionary = local_run.lectern_ranks if is_instance_valid(local_run) else {}
	for index in offers.size():
		var nid := str(offers[index])
		if not LecternTree.has_node(nid):
			continue
		var node: Dictionary = LecternTree.NODES[nid]
		var info: Dictionary = meta_by_id.get(nid, {})
		var slot_kind := str(info.get("slot_kind", "fork"))
		var is_combo := LecternTree.is_combo_node(nid)
		var shape := str(node.get("shape", "minor"))
		var branch := str(node.get("branch", "vitality"))
		var is_skill := str(node.get("kind", "")) == "skill"
		var sk := str(node.get("skill", ""))
		var cur_rank := int(ranks.get(nid, 0))
		var max_rank := int(node.get("max_rank", 1))
		var b_label := str(LecternTree.BRANCH_LABELS.get(branch, branch.to_upper()))

		var card_box := VBoxContainer.new()
		card_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card_box.add_theme_constant_override("separation", 6)
		cards.add_child(card_box)

		var banner_lbl := Label.new()
		banner_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		banner_lbl.add_theme_font_size_override("font_size", 13)
		var prereq_for: Array = info.get("prereq_for", [])
		var info_tag := str(info.get("tag", ""))
		if not prereq_for.is_empty():
			banner_lbl.text = "★ PREREQ FOR %s  ·  %s" % [str(prereq_for[0]).to_upper(), b_label]
			banner_lbl.add_theme_color_override("font_color", Color("ffd166"))
		elif slot_kind == LecternTree.OFFER_FIRST_SKILL:
			banner_lbl.text = "✦ %s" % (info_tag if not info_tag.is_empty() else "FIRST ACTIVE SKILL  ·  %s" % b_label)
			banner_lbl.add_theme_color_override("font_color", Color("73ebff") if info_tag.begins_with("WILD SKILL") else Color("ffcf6e"))
		elif slot_kind == LecternTree.OFFER_BOSS_UPGRADE:
			banner_lbl.text = "★ %s" % (info_tag if not info_tag.is_empty() else "ASCENSION UPGRADE  ·  %s" % b_label)
			banner_lbl.add_theme_color_override("font_color", Color("ffd166"))
		elif is_combo and slot_kind == "fork":
			banner_lbl.text = "★ COMBO FORK  ·  %s" % " + ".join(LecternTree.node_branches(nid).map(func(b): return str(LecternTree.BRANCH_LABELS.get(b, b.to_upper()))))
			banner_lbl.add_theme_color_override("font_color", Color("73ebff"))
		elif slot_kind == LecternTree.OFFER_STARTER:
			banner_lbl.text = "✦ RANDOM STARTER  ·  %s" % b_label
			banner_lbl.add_theme_color_override("font_color", BRASS.lightened(0.2))
		elif slot_kind == LecternTree.OFFER_KNOWN:
			banner_lbl.text = "▲ KNOWN UPGRADE  ·  %s" % b_label
			banner_lbl.add_theme_color_override("font_color", Color("7eeea0"))
		else:
			banner_lbl.text = "⑂ NEW FORK  ·  %s" % b_label
			banner_lbl.add_theme_color_override("font_color", Color("c9a4ff"))
		card_box.add_child(banner_lbl)

		var s_lbl: String = str({"minor": "MINOR PASSIVE", "notable": "NOTABLE", "skill": "ACTIVE SKILL", "keystone": "KEYSTONE"}.get(shape, "NODE"))
		var meta := "%s  ·  T%d\nRank %d → %d / %d" % [s_lbl, int(node.get("tier", 0)), cur_rank, cur_rank + 1, max_rank]
		var pbias: Dictionary = local_run.practice_bias if is_instance_valid(local_run) else {}
		if node.has("attune_practice"):
			var ap := str(node.attune_practice)
			meta += "\nBias: %s" % LecternTree.practice_bias_label(ap, ranks, pbias)
		var bonus_lines := LecternTree.rank_bonus_summary(nid, cur_rank, ranks, pbias)
		var body_txt := str(node.get("text", ""))
		if not bonus_lines.is_empty():
			var b_head := "LEVEL-UP BONUS:" if cur_rank > 0 else "GAINED AT RANK 1:"
			body_txt = "%s\n• %s\n\n%s" % [b_head, "\n• ".join(bonus_lines), body_txt]
		var card_rarity := "legendary" if shape == "keystone" else ("rare" if is_combo else ("epic" if is_skill else ("uncommon" if slot_kind == LecternTree.OFFER_KNOWN else "common")))
		var tex: Texture2D = TreeNodeIcons.icon(nid)
		var card := Card.new()
		card.compose(str(node.get("name", nid)), meta, body_txt, card_rarity, tex)
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		card.disabled = true
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		card_box.add_child(card)

		var pick_btn := Button.new()
		pick_btn.name = "Equip_%d" % index
		pick_btn.custom_minimum_size.y = 40
		pick_btn.text = "[%d] %s" % [index + 1, "RANK UP (+1)" if cur_rank > 0 else "UNCOVER & LEARN"]
		pick_btn.theme_type_variation = &"PrimaryButton"
		pick_btn.disabled = false
		pick_btn.pressed.connect(_on_chest_equip.bind(peer, serial, index, nid, false))
		card_box.add_child(pick_btn)

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 18)
	col.add_child(footer)
	var hint_lbl := _ledger_label(footer, 14, MUTED, hint)
	hint_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var leave_btn := Button.new()
	leave_btn.name = "CloseSkillChest"
	leave_btn.text = "LEAVE FOR NOW  ·  ESC"
	leave_btn.pressed.connect(_close_gear_choice)
	footer.add_child(leave_btn)


func _on_skill_skip(_peer: int, _serial: int) -> void:
	_close_gear_choice()


## Sleek chest gear modal offering instant EQUIP or SELL (+Xg) for every rolled piece.
func _open_gear_choice(serial: int, chest: Node3D, offers: Array, title: String, hint: String) -> void:
	_close_gear_choice()
	var payload := Props.payload_of(chest)
	var gear_map: Dictionary = payload.get("gear", {})
	var modal := Control.new()
	modal.name = "GearChoiceOverlay"
	modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(modal)
	if _compare_popup != null:
		_root.move_child(_compare_popup, -1)
	_gear_choice = modal
	_gear_choice_serial = serial
	_gear_choice_pending = false
	_gear_choice_count = offers.size()
	PointerGate.release()

	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.02, 0.04, 0.72)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	modal.add_child(shade)

	var panel := PanelContainer.new()
	panel.name = "GearChoicePanel"
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.offset_left = -590
	panel.offset_right = 590
	panel.offset_top = -280
	panel.offset_bottom = 280
	panel.theme = Ledger.get_theme()
	panel.add_theme_stylebox_override("panel", _panel_skin())
	modal.add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	panel.add_child(col)

	var header := _ledger_row(col)
	var heading := _ledger_label(header, 28, BRASS, title.to_upper())
	heading.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close_btn := Button.new()
	close_btn.text = "STEP AWAY  ·  ESC"
	close_btn.pressed.connect(_close_gear_choice)
	header.add_child(close_btn)

	var local_run = _local_player()
	var cur_wep: Dictionary = local_run.ensure_weapon_piece() if is_instance_valid(local_run) else {}
	var cur_wep_id := str(cur_wep.get("item_id", ""))
	var cur_arch := GearStats.archetype_of(cur_wep_id) if not cur_wep.is_empty() else ""
	var cur_is_starter_wep := cur_wep_id in ["staff_makeshift", "sword_makeshift", "bow_twig"]
	if not cur_wep.is_empty():
		var cur_off: Dictionary = local_run.off_weapon_piece if is_instance_valid(local_run) else {}
		var cur_text := "Current Weapon: %s  (%s)" % [
			GearStats.display_name(cur_wep), GearStats.archetype_label(cur_wep_id)]
		if not cur_off.is_empty():
			var off_label := "Weapon + Shield" if RunPlayer.is_shield_id(str(cur_off.get("item_id", ""))) else "Dual Wielding"
			cur_text = "%s: %s  +  %s" % [
				off_label, GearStats.display_name(cur_wep), GearStats.display_name(cur_off)]
		var cmp := _ledger_label(col, 14, MUTED, cur_text)
		cmp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 14)
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(cards)

	var peer := int(director.local_peer())
	for index in offers.size():
		var uid := str(offers[index])
		var piece: Dictionary = gear_map.get(uid, {})
		if piece.is_empty():
			continue
		var slot_s := str(piece.get("slot", ""))
		var is_wep := slot_s == GearStats.WEAPON_SLOT
		var rarity := str(piece.get("rarity", Mods.RARITY_COMMON))
		var is_unique := rarity == GearStats.RARITY_UNIQUE or bool(piece.get("unique", false))
		var is_pivot := is_wep and not cur_arch.is_empty() and GearStats.archetype_of(str(piece.get("item_id", ""))) != cur_arch
		var replaces_starter_armor := false
		var cur_slot_name := ""
		if not is_wep and is_instance_valid(local_run):
			var worn_run: Dictionary = local_run.off_weapon_piece if slot_s == GearStats.SHIELD_SLOT else local_run.armor_piece(slot_s)
			if worn_run.is_empty():
				if slot_s in Armor.SLOTS:
					replaces_starter_armor = true
			else:
				cur_slot_name = str(worn_run.get("name", ""))
		var sell_val := int(local_run.sell_price_of(piece)) if is_instance_valid(local_run) else GearStats.sell_price(piece)
		var card_box := VBoxContainer.new()
		card_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card_box.add_theme_constant_override("separation", 6)
		cards.add_child(card_box)

		var banner_lbl := Label.new()
		banner_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		banner_lbl.add_theme_font_size_override("font_size", 12)
		if is_unique and is_pivot:
			banner_lbl.text = "★ UNIQUE %s  ·  BUILD PIVOT!" % GearStats.archetype_label(str(piece.item_id))
			banner_lbl.add_theme_color_override("font_color", GearStats.UNIQUE_COLOR)
		elif is_unique:
			banner_lbl.text = "★ UNIQUE DROP"
			banner_lbl.add_theme_color_override("font_color", GearStats.UNIQUE_COLOR)
		elif is_wep and cur_is_starter_wep:
			banner_lbl.text = "▲ WEAPON UPGRADE%s" % ("  ·  PIVOT!" if is_pivot else "")
			banner_lbl.add_theme_color_override("font_color", Color("80f0a0"))
		elif is_pivot:
			banner_lbl.text = "⇄ %s PIVOT OPTION" % GearStats.archetype_label(str(piece.item_id))
			banner_lbl.add_theme_color_override("font_color", Color("7ed4ff"))
		elif replaces_starter_armor and slot_s in Armor.SLOTS:
			banner_lbl.text = "▲ REPLACES STARTER GARB (+%s%% ARMOR)" % String.num(Armor.reduction_for(piece.set, slot_s) * 100.0, 1)
			banner_lbl.add_theme_color_override("font_color", Color("80f0a0"))
		elif not cur_slot_name.is_empty():
			banner_lbl.text = "REPLACES: %s" % cur_slot_name.to_upper()
			banner_lbl.add_theme_color_override("font_color", MUTED)
		else:
			banner_lbl.text = " "
		card_box.add_child(banner_lbl)

		var norm_rar := GearStats.normalize_rarity(rarity)
		var mod_n := GearStats.explicit_mod_count(piece)
		var ilvl := int(piece.get("ilvl", piece.get("level", 1)))
		var meta := "%s  ·  %s  ·  iLvl %d%s" % [
			GearStats.rarity_label(norm_rar).to_upper(),
			(GearStats.archetype_label(str(piece.item_id)) + " · T%d" % int(piece.get("base_tier", piece.get("tier", 0)))) if is_wep else Armor.slot_label(slot_s),
			ilvl,
			"" if is_unique else "  ·  %d mods" % mod_n]
		if is_wep:
			var phys_ln := GearStats.weapon_phys_line(str(piece.get("item_id", "")), piece)
			if not phys_ln.is_empty():
				meta += "\n" + phys_ln
		elif slot_s in Armor.SLOTS:
			meta += "\n%s%% %s guard" % [String.num(Armor.reduction_for(piece.set, slot_s) * 100.0, 1),
				"head" if slot_s == "head" else "body"]
		elif slot_s == GearStats.SHIELD_SLOT:
			meta += "\nOff-hand shield · Pairs with 1H weapons"
		var terms := "\n".join(GearStats.lines(piece.get("stats", {}), piece))
		var card := Card.new()
		card.compose(GearStats.display_name(piece), meta, terms,
			norm_rar, InventoryArt.item_icon(str(piece.get("item_id", ""))))
		if is_unique:
			card.modulate = Color(1.08, 0.96, 0.88)
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		card.disabled = true
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		card_box.add_child(card)

		var btns := HBoxContainer.new()
		btns.add_theme_constant_override("separation", 8)
		card_box.add_child(btns)
		var can_dw_offer: bool = is_wep and is_instance_valid(local_run) and local_run.can_dual_wield() \
			and RunPlayer.is_one_hand_melee_id(str(piece.get("item_id", ""))) \
			and RunPlayer.is_one_hand_melee_id(cur_wep_id)
		var equip_btn := Button.new()
		equip_btn.name = "Equip_%d" % index
		equip_btn.text = ("[%d] MAIN" if can_dw_offer else "[%d] EQUIP") % (index + 1)
		equip_btn.theme_type_variation = &"PrimaryButton"
		equip_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		equip_btn.pressed.connect(_on_chest_equip.bind(peer, serial, index, uid, false))
		btns.add_child(equip_btn)
		var group: Array[Control] = [card, equip_btn]
		var hover_btns: Array[Button] = [equip_btn]
		if can_dw_offer:
			var off_btn := Button.new()
			off_btn.name = "OffEquip_%d" % index
			off_btn.text = "OFF-HAND"
			off_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			off_btn.pressed.connect(_on_chest_equip.bind(peer, serial, index, uid, true))
			btns.add_child(off_btn)
			group.append(off_btn)
			hover_btns.append(off_btn)
		var sell_btn := Button.new()
		sell_btn.name = "Sell_%d" % index
		sell_btn.text = "SELL  +%dG" % sell_val
		sell_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sell_btn.pressed.connect(_on_chest_sell.bind(peer, serial, index, uid))
		btns.add_child(sell_btn)
		group.append(sell_btn)
		hover_btns.append(sell_btn)
		card.mouse_entered.connect(_show_compare_for_piece.bind(card, piece))
		card.mouse_exited.connect(_hide_compare_unless.bind(card, group))
		for b: Button in hover_btns:
			b.mouse_entered.connect(_show_compare_for_piece.bind(card, piece))
			b.focus_entered.connect(_show_compare_for_piece.bind(card, piece))
			b.mouse_exited.connect(_hide_compare_unless.bind(card, group))
			b.focus_exited.connect(_hide_compare_unless.bind(card, group))

	var hint_lbl := _ledger_label(col, 15, MUTED, hint)
	hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _set_gear_choice_disabled(disabled: bool) -> void:
	if not is_instance_valid(_gear_choice):
		return
	for btn in _gear_choice.find_children("*", "Button", true, false):
		var b := btn as Button
		if b != null and (b.name.begins_with("Equip_") or b.name.begins_with("OffEquip_") or b.name.begins_with("Sell_")):
			b.disabled = disabled


func _on_chest_equip(peer: int, serial: int, index: int, uid: String, to_offhand: bool = false) -> void:
	if _gear_choice_pending:
		return
	var res: Dictionary = director.choose_draft(peer, serial, index, uid, to_offhand)
	if is_instance_valid(world) and world.get("hud") != null and world.hud.has_method("set_status"):
		world.hud.set_status(str(res.get("message", "")), 3.5)
	if bool(res.get("ok", false)):
		if director.is_client():
			_gear_choice_pending = true
			_set_gear_choice_disabled(true)
		elif res.has("next_slide") and res.next_slide is Dictionary:
			var ns: Dictionary = res.next_slide
			open_draft(serial, ns.get("offers", []), str(ns.get("title", "FLOOR REWARDS")),
				str(ns.get("hint", "")), str(ns.get("kind", "gear")), str(ns.get("tier", "")))
		else:
			_close_gear_choice()
	elif director.prop_for_serial(serial) == null:
		_close_gear_choice()


func _on_chest_sell(peer: int, serial: int, index: int, uid: String) -> void:
	if _gear_choice_pending:
		return
	var res: Dictionary = director.sell_chest_offer(peer, serial, index, uid)
	if is_instance_valid(world) and world.get("hud") != null and world.hud.has_method("set_status"):
		world.hud.set_status(str(res.get("message", "")), 3.5)
	if bool(res.get("ok", false)):
		if director.is_client():
			_gear_choice_pending = true
			_set_gear_choice_disabled(true)
		elif res.has("next_slide") and res.next_slide is Dictionary:
			var ns: Dictionary = res.next_slide
			open_draft(serial, ns.get("offers", []), str(ns.get("title", "FLOOR REWARDS")),
				str(ns.get("hint", "")), str(ns.get("kind", "gear")), str(ns.get("tier", "")))
		else:
			_close_gear_choice()
	elif director.prop_for_serial(serial) == null:
		_close_gear_choice()


func _close_gear_choice() -> void:
	_hide_compare()
	if is_instance_valid(_gear_choice):
		_gear_choice.queue_free()
	_gear_choice = null
	_gear_choice_serial = 0
	_gear_choice_slide_sig = ""
	_gear_choice_pending = false
	_gear_choice_count = 0


func _show_compare_for_piece(anchor: Control, piece: Dictionary) -> void:
	if _compare_popup == null or piece.is_empty():
		_hide_compare()
		return
	var runner = _local_player()
	var pid := int(world.controller.player_for_peer(director.local_peer())) if (is_instance_valid(world) and world.get("controller") != null) else -1
	var wb = world.get("warband") if is_instance_valid(world) else null
	var cmp := GearCompare.for_actor(str(piece.get("item_id", "")), piece, runner, wb, pid)
	if cmp.is_empty():
		_hide_compare()
	else:
		_compare_popup.show_beside(anchor, cmp)


func _hide_compare() -> void:
	if _compare_popup != null:
		_compare_popup.clear()


func _hide_compare_for(anchor: Control) -> void:
	if _compare_popup != null and _compare_popup.anchor_is(anchor):
		_compare_popup.clear()


func _hide_compare_unless(anchor: Control, controls: Array[Control]) -> void:
	if _compare_popup == null or not _compare_popup.anchor_is(anchor):
		return
	for ctrl in controls:
		if is_instance_valid(ctrl) and ctrl.is_visible_in_tree():
			if ctrl.has_focus() or ctrl.get_global_rect().has_point(ctrl.get_viewport().get_mouse_position()):
				return
	_compare_popup.clear()


func open_lectern() -> void:
	close_all()
	if is_instance_valid(_lectern):
		_lectern.open_panel()


func toggle_lectern() -> void:
	if is_instance_valid(_lectern) and _lectern.visible:
		_lectern.hide()
	else:
		open_lectern()


func is_lectern_open() -> bool:
	return is_instance_valid(_lectern) and _lectern.visible


func refresh_lectern() -> void:
	if is_instance_valid(_lectern) and _lectern.visible:
		_lectern.refresh()


func refresh_forge() -> void:
	if _shop_open and _shop_page == ShopPage.FORGE:
		_draw_shop(ShopPage.FORGE, true)


func draft_screen_point(_index: int) -> Vector2:
	return Vector2.INF


func draft_highlighted() -> int:
	return -1


func draft_count() -> int:
	return _gear_choice_count if is_instance_valid(_gear_choice) else 0


func draft_accepted(serial: int) -> void:
	if is_instance_valid(_gear_choice) and _gear_choice_serial == serial:
		_close_gear_choice()


func draft_refused(serial: int, offers: Array, message: String) -> void:
	if is_instance_valid(_gear_choice) and _gear_choice_serial == serial:
		_gear_choice_pending = false
		_set_gear_choice_disabled(false)
		if not message.is_empty() and is_instance_valid(world.hud):
			world.hud.set_status(message, 2.5)
		if offers.is_empty():
			_close_gear_choice()


func _close_draft(_accepted: bool = false) -> void:
	_close_gear_choice()


## The frame never grows with the stock. Only its shelves scroll, leaving the
## purse, training allowance, exit and the director's reply in view.
func _shop_width() -> float:
	return minf(_overlay.size.x - 32.0, SHOP_GUTTER + CARD_COLUMNS * SHOP_CARD_WIDTH + (CARD_COLUMNS - 1) * CARD_GAP)


func _fit_forge_layout(shop_width: float) -> void:
	if not is_instance_valid(_forge_card) or not is_instance_valid(_forge_controls):
		return
	var inner := maxf(320.0, shop_width - SHOP_GUTTER - 20.0)
	var card_w := minf(410.0, floorf(inner * 0.51))
	var ctrl_w := minf(390.0, floorf(inner - card_w))
	_forge_card.custom_minimum_size.x = card_w
	_forge_controls.custom_minimum_size.x = ctrl_w


func _size_shop() -> void:
	if not _shop_open:
		return
	var width := _shop_width()
	var height := minf(_overlay.size.y - 32.0, 840.0)
	var grid: GridContainer = _overlay_body.get_node("Cards")
	grid.columns = clampi(floori((width - SHOP_GUTTER + CARD_GAP) / (SHOP_CARD_WIDTH + CARD_GAP)), 1, CARD_COLUMNS)
	_fit_forge_layout(width)
	var panel: PanelContainer = _overlay.get_node("ShopPanel")
	panel.offset_left = -width * 0.5
	panel.offset_right = width * 0.5
	panel.offset_top = -height * 0.5
	panel.offset_bottom = height * 0.5
	_link_shop_focus(grid)


func open_shop(serial: int, wares: Array) -> void:
	_close_draft()
	_close_gear_choice()
	if is_instance_valid(_lectern): _lectern.hide()
	_overlay_serial = serial
	_shop_open = true
	_shop_wares = wares
	_gear_only = Props.prop_kind(director.prop_for_serial(serial)) == Props.GEAR_STALL
	_gear_button.visible = not _gear_only
	_training_button.visible = not _gear_only
	_forge_button.visible = not _gear_only
	_supplies_button.visible = not _gear_only
	_draw_shop(ShopPage.GEAR if _gear_only else ShopPage.WEAPONS)


func refresh_shop(serial: int, wares: Array) -> void:
	if _shop_open and _overlay_serial == serial:
		_shop_wares = wares
		_draw_shop(_shop_page, true)


func show_shop_notice(text: String) -> void:
	if _shop_open and is_instance_valid(_overlay_hint) and not text.is_empty():
		_overlay_hint.text = text


func _show_shop_gold(gold: int) -> void:
	_shop_gold = gold
	_overlay_title.text = "%s  ·  %d GOLD" % [_shop_heading, gold]
	_reroll_button.disabled = _reroll_quote.is_empty() or gold < int(_reroll_quote.price)
	for button in _shop_buttons:
		if button is Card:
			button.show_price(gold)


func _turn_weapons() -> void:
	if _shop_open:
		_draw_shop(ShopPage.WEAPONS)


func _turn_gear() -> void:
	if _shop_open:
		_draw_shop(ShopPage.GEAR)


func _turn_forge() -> void:
	if _shop_open:
		_draw_shop(ShopPage.FORGE)


func _turn_supplies() -> void:
	if _shop_open:
		_draw_shop(ShopPage.SUPPLIES)


func _on_reroll_pressed() -> void:
	if not _shop_open or _reroll_button.disabled or _reroll_quote.is_empty(): return
	var result: Dictionary = director.reroll(_overlay_serial, director.local_peer(), _reroll_quote)
	_overlay_hint.text = result.message
	if result.ok: _shop_scroll.scroll_vertical = 0


func _turn_training() -> void:
	if _shop_open:
		_draw_shop(ShopPage.WARES if _shop_page == ShopPage.TRAINING else ShopPage.TRAINING)


func _turn_ledger(turn: Button) -> void:
	if turn.is_inside_tree():
		_draw_shop(ShopPage.WARES if _shop_page == ShopPage.COMPACTS else ShopPage.COMPACTS)


func _draw_shop(page: ShopPage, refreshing: bool = false) -> void:
	var focused := get_viewport().gui_get_focus_owner()
	var previous := focused.name if refreshing and focused != null else &""
	_clear_shelves()
	var peer := int(director.local_peer())
	var runner = _local_player()
	if page in [ShopPage.WARES, ShopPage.TRAINING, ShopPage.COMPACTS]:
		page = ShopPage.WEAPONS
	_shop_page = page
	_style_shop_tab(_gear_button, ShopPage.WEAPONS, page == ShopPage.WEAPONS)
	_style_shop_tab(_training_button, ShopPage.GEAR, page == ShopPage.GEAR)
	_style_shop_tab(_forge_button, ShopPage.FORGE, page == ShopPage.FORGE)
	_style_shop_tab(_supplies_button, ShopPage.SUPPLIES, page == ShopPage.SUPPLIES)

	if page == ShopPage.FORGE:
		_shop_heading = "PEDDLER  ·  FORGE"
		_reroll_quote = {}
		_reroll_button.visible = false
		_draw_forge_tab(runner, peer)
		_show_shop_gold(int(director.gold()))
		_size_shop()
		_overlay.show()
		if not refreshing:
			_shop_scroll.scroll_vertical = 0
			_overlay_hint.add_theme_color_override("font_color", MUTED)
			_overlay_hint.text = "Pay gold to upgrade any non-Unique item up the rarity ladder (Normal 2 -> Magic 4 -> Rare 6 mods) or reforge all random mods."
		return

	var tab_key := "weapons" if page == ShopPage.WEAPONS else ("gear" if page == ShopPage.GEAR else "supplies")
	var in_stock := 0
	for ware: Dictionary in _shop_wares:
		if str(ware.get("tab", "gear")) == tab_key and (tab_key == "supplies" or not ware.get("sold", false)):
			in_stock += 1
	_shop_heading = "PEDDLER  ·  %s" % tab_key.to_upper()
	if tab_key != "supplies":
		_shop_heading += "  ·  %d LEFT" % in_stock
	_reroll_quote = {} if page == ShopPage.SUPPLIES else director.reroll_quote(_overlay_serial, peer, true)
	_reroll_button.visible = not _reroll_quote.is_empty()
	if _reroll_button.visible:
		_reroll_button.text = "RE-ROLL  ·  FREE!" if int(_reroll_quote.price) <= 0 else "RE-ROLL  ·  %d GOLD" % int(_reroll_quote.price)

	var grid := GridContainer.new()
	grid.name = "Cards"
	grid.add_theme_constant_override("h_separation", CARD_GAP)
	grid.add_theme_constant_override("v_separation", CARD_GAP)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_overlay_body.add_child(grid)
	for index in _shop_wares.size():
		var ware: Dictionary = _shop_wares[index]
		if str(ware.get("tab", "gear")) != tab_key:
			continue
		var card := _shop_card(ware, runner, 0)
		card.name = "%s_%d" % [tab_key.capitalize(), index]
		card.pressed.connect(_on_shop_pressed.bind(card, _overlay_serial, peer, index, director.shop_quote(ware, peer)))
		grid.add_child(card)
		_shop_buttons.append(card)
	if grid.get_child_count() == 0:
		var empty := _ledger_label(_overlay_body, 20, INK)
		empty.text = "Nothing left on this shelf. Try re-rolling."
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_show_shop_gold(int(director.gold()))
	_size_shop()
	_overlay.show()
	if not refreshing:
		_shop_scroll.scroll_vertical = 0
		_overlay_hint.add_theme_color_override("font_color", MUTED)
		match page:
			ShopPage.WEAPONS:
				_overlay_hint.text = "Swap weapons to pivot your build mid-run. Staves cast their granted skill on Right Click."
			ShopPage.GEAR:
				_overlay_hint.text = "PoE-style gear rolls local weapon stats, global modifiers, luck, and +skill bonuses."
			ShopPage.SUPPLIES:
				_overlay_hint.text = "Buy Bandages (Z), Healing Potions (V), and Field Triage. Skill Points are earned strictly 1 per floor from your reward chest."
	_shop_scroll.follow_focus = not refreshing
	var target: Control = _close_shop
	if refreshing:
		for button: Button in [_gear_button, _training_button, _forge_button, _supplies_button, _reroll_button, _close_shop]:
			if button.name == previous and button.visible and not button.disabled:
				target = button
		for button in _shop_buttons:
			if button.name == previous:
				target = button
				break
	elif grid.get_child_count() > 0:
		target = _shop_buttons[0]
	target.grab_focus()
	_shop_scroll.follow_focus = true


func _draw_forge_tab(runner, peer: int) -> void:
	var grid := GridContainer.new()
	grid.name = "Cards"
	grid.columns = 1
	_overlay_body.add_child(grid)
	if not is_instance_valid(runner):
		return
	var targets: Array[Dictionary] = runner.craft_targets() if runner.has_method("craft_targets") else []
	if targets.is_empty():
		return
	var selected_entry: Dictionary = {}
	for entry: Dictionary in targets:
		if str(entry.key) == _forge_target:
			selected_entry = entry
			break
	if selected_entry.is_empty():
		selected_entry = targets[0]
		_forge_target = str(selected_entry.key)

	# Item selector strip: craft ANY equipped or packed item!
	var strip := HFlowContainer.new()
	strip.name = "ForgeItemStrip"
	strip.add_theme_constant_override("h_separation", 6)
	strip.add_theme_constant_override("v_separation", 6)
	strip.alignment = FlowContainer.ALIGNMENT_CENTER
	_overlay_body.add_child(strip)
	for entry: Dictionary in targets:
		var tkey := str(entry.key)
		var tp: Dictionary = entry.piece
		var trar := GearStats.normalize_rarity(str(tp.get("rarity", GearStats.RARITY_NORMAL)))
		var btn := Button.new()
		btn.name = "ForgePick_" + tkey.replace(":", "_")
		btn.custom_minimum_size = Vector2(118, 32)
		var short_nm := GearStats.display_name(tp)
		if short_nm.length() > 16:
			short_nm = short_nm.substr(0, 15) + "…"
		btn.text = "%s: %s" % [str(entry.label), short_nm]
		btn.add_theme_color_override("font_color", GearStats.rarity_color(trar))
		if tkey == _forge_target:
			btn.theme_type_variation = &"PrimaryButton"
		btn.pressed.connect(func() -> void:
			_forge_target = tkey
			_draw_shop(ShopPage.FORGE, true))
		strip.add_child(btn)
		_shop_buttons.append(btn)

	var piece: Dictionary = selected_entry.piece
	var purse := int(director.gold())
	var rarity := GearStats.normalize_rarity(str(piece.get("rarity", GearStats.RARITY_NORMAL)))
	var is_unique := GearStats.is_unique_piece(piece)
	var mod_n := GearStats.explicit_mod_count(piece)
	var ilvl := int(piece.get("ilvl", piece.get("level", 1)))
	var up_cost := int(runner.forge_upgrade_cost(piece))
	var rf_cost := int(runner.forge_reforge_cost(piece))
	var next_r := GearStats.next_craft_rarity(rarity)
	var slot_s := str(piece.get("slot", ""))
	var is_wep := slot_s == GearStats.WEAPON_SLOT

	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 20)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	_overlay_body.add_child(box)

	var card := Card.new()
	var meta := "%s  ·  %s  ·  iLvl %d%s" % [
		GearStats.rarity_label(rarity).to_upper(),
		(GearStats.archetype_label(str(piece.item_id)) + " · T%d" % int(piece.get("base_tier", piece.get("tier", 0)))) if is_wep else Armor.slot_label(slot_s),
		ilvl,
		"" if is_unique else "  ·  %d / 6 mods" % mod_n]
	if is_wep:
		var forge_phys := GearStats.weapon_phys_line(str(piece.item_id), piece)
		if not forge_phys.is_empty():
			meta += "\n" + forge_phys
	elif slot_s in Armor.SLOTS:
		meta += "\n%s%% %s guard" % [String.num(Armor.reduction_for(int(piece.get("set", 0)), slot_s) * 100.0, 1),
			"head" if slot_s == "head" else "body"]
	var terms := "\n".join(GearStats.lines(piece.get("stats", {}), piece))
	card.compose(GearStats.display_name(piece), meta, terms,
		rarity, InventoryArt.item_icon(str(piece.get("item_id", ""))))
	card.custom_minimum_size = Vector2(420, 285)
	card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	card.disabled = true
	box.add_child(card)
	_forge_card = card

	var controls := VBoxContainer.new()
	controls.custom_minimum_size.x = 390
	controls.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	controls.add_theme_constant_override("separation", 10)
	controls.alignment = BoxContainer.ALIGNMENT_BEGIN
	box.add_child(controls)
	_forge_controls = controls

	var preview_box := VBoxContainer.new()
	preview_box.custom_minimum_size.y = 128
	preview_box.add_theme_constant_override("separation", 6)
	controls.add_child(preview_box)
	var next_cnt := GearStats.mod_counts_for_rarity(next_r) if not next_r.is_empty() else Vector2i.ZERO
	var head_txt := "UNIQUE RELIC (FIXED)" if is_unique else (
		"MAX CRAFTED TIER (RARE · 6 MODS)" if next_r.is_empty() else
		"UPGRADE: %s (%d) -> %s (%d MODS)" % [
			GearStats.rarity_label(rarity).to_upper(), mod_n,
			GearStats.rarity_label(next_r).to_upper(),
			next_cnt.x + next_cnt.y])
	var preview_head := _ledger_label(preview_box, 19, GearStats.rarity_color(next_r) if not next_r.is_empty() else BRASS, head_txt)
	preview_head.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	var preview_body := ""
	if is_unique:
		preview_body = "Handcrafted Uniques cannot be tier-upgraded or reforged."
	elif not next_r.is_empty():
		preview_body = "• Adds +1 random Prefix & +1 random Suffix weighted by iLvl %d.\n• Preserves all existing implicits & modifiers.\n• Pool includes junk & low-tier rolls — gamble wisely!" % ilvl
	else:
		preview_body = "• Rare (Yellow) is the highest crafted tier (3 Prefixes + 3 Suffixes).\n• Use Reforge below to reroll all 6 modifiers at iLvl %d." % ilvl
	var body_lbl := _ledger_label(preview_box, 14, MUTED, preview_body)
	body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	var up_btn := Button.new()
	up_btn.name = "ForgeUpgrade"
	up_btn.custom_minimum_size.y = 44
	if is_unique:
		up_btn.text = "UNIQUES CANNOT BE UPGRADED"
		up_btn.disabled = true
	elif up_cost < 0 or next_r.is_empty():
		up_btn.text = "MAX CRAFTED TIER (RARE)"
		up_btn.disabled = true
	else:
		up_btn.text = "UPGRADE TO %s (+2 MODS)  ·  %d GOLD" % [GearStats.rarity_label(next_r).to_upper(), up_cost]
		up_btn.disabled = purse < up_cost
	if not up_btn.disabled: up_btn.theme_type_variation = &"PrimaryButton"
	up_btn.pressed.connect(func() -> void:
		var res: Dictionary = director.forge_upgrade(peer, _forge_target)
		_overlay_hint.text = str(res.get("message", ""))
		_overlay_hint.add_theme_color_override("font_color", Color("7fe39c") if bool(res.get("ok", false)) else Color("e57c6c"))
		_draw_shop(ShopPage.FORGE, true))
	controls.add_child(up_btn)

	var rf_btn := Button.new()
	rf_btn.name = "ForgeReforge"
	rf_btn.custom_minimum_size.y = 42
	if is_unique:
		rf_btn.text = "UNIQUES CANNOT BE REFORGED"
		rf_btn.disabled = true
	else:
		rf_btn.text = "REFORGE ALL MODS (%d)  ·  %d GOLD" % [maxi(2, mod_n), rf_cost]
		rf_btn.disabled = rf_cost < 0 or purse < rf_cost
	rf_btn.pressed.connect(func() -> void:
		var res: Dictionary = director.forge_reforge(peer, _forge_target)
		_overlay_hint.text = str(res.get("message", ""))
		_overlay_hint.add_theme_color_override("font_color", Color("7fe39c") if bool(res.get("ok", false)) else Color("e57c6c"))
		_draw_shop(ShopPage.FORGE, true))
	controls.add_child(rf_btn)
	_shop_buttons.append(up_btn)
	_shop_buttons.append(rf_btn)
	_fit_forge_layout(_shop_width())


func _refresh_weapon_and_hotkeys(local) -> void:
	if not is_instance_valid(local):
		if is_instance_valid(_hotkey_bar): _hotkey_bar.hide()
		if is_instance_valid(_weapon_label): _weapon_label.hide()
		if is_instance_valid(_overheat_label): _overheat_label.hide()
		if is_instance_valid(_meatball_label): _meatball_label.hide()
		if is_instance_valid(_warthog_label): _warthog_label.hide()
		if is_instance_valid(_orbit_label): _orbit_label.hide()
		if is_instance_valid(_ossuary_label): _ossuary_label.hide()
		if is_instance_valid(_avatar_label): _avatar_label.hide()
		if is_instance_valid(_mace_kb_label): _mace_kb_label.hide()
		if is_instance_valid(_liar_label): _liar_label.hide()
		return
	var piece: Dictionary = local.ensure_weapon_piece()
	if not piece.is_empty():
		var rar := str(piece.get("rarity", "common"))
		var col := GearStats.UNIQUE_COLOR if rar == GearStats.RARITY_UNIQUE else ArmorLoot.colour_of(piece)
		var star := "★ " if rar == GearStats.RARITY_UNIQUE else ""
		var off_suffix := ""
		if local.has_active_offhand() and not local.off_weapon_piece.is_empty():
			off_suffix = "  +  %s" % GearStats.display_name(local.off_weapon_piece)
		_weapon_label.text = "%s%s  [%s]%s" % [star, GearStats.display_name(piece), GearStats.archetype_label(str(piece.item_id)), off_suffix]
		_weapon_label.add_theme_color_override("font_color", col)
		_weapon_label.show()
	else:
		_weapon_label.hide()
	if is_instance_valid(_overheat_label):
		var oh_stacks := int(local.overheat_stacks()) if local.has_method("overheat_stacks") else 0
		var oh_max := int(local.overheat_max_stacks()) if local.has_method("overheat_max_stacks") else 0
		if oh_stacks > 0 and oh_max > 0:
			var pct := roundi(float(local.overheat_attack_speed_bonus()) * 100.0)
			var critical := oh_stacks >= oh_max - 1
			_overheat_label.text = "OVERHEAT  %d / %d  (+%d%% ATK SPD)%s" % [
				oh_stacks, oh_max, pct, "  ·  CRITICAL!" if critical else ""]
			_overheat_label.add_theme_color_override("font_color", Color("ff5828") if critical else Color("ffaa44"))
			_overheat_label.show()
		else:
			_overheat_label.hide()
	if is_instance_valid(_meatball_label):
		var mb_count := int(local.meatball_count()) if local.has_method("meatball_count") else 0
		if mb_count > 0:
			var sz_pct := roundi((float(local.meatball_size_multiplier()) - 1.0) * 100.0)
			var dmg_pct := roundi(float(local.meatball_blunt_bonus()) * 100.0)
			_meatball_label.text = "MEATBALL  %d %s  (+%d%% SIZE · +%d%% BLUNT · SCROLL TO YEET!)" % [
				mb_count, "BODY" if mb_count == 1 else "BODIES", sz_pct, dmg_pct]
			_meatball_label.add_theme_color_override("font_color", Color("ff6be6") if mb_count >= 6 else Color("d978ff"))
			_meatball_label.show()
		else:
			_meatball_label.hide()
	if is_instance_valid(_warthog_label):
		var wh_on: bool = local.has_method("warthog_active") and bool(local.warthog_active())
		if wh_on:
			var spd: float = float(local.warthog_speed())
			var mult: float = float(local.warthog_speed_damage_multiplier())
			var low_g: float = float(local.body.low_gravity_left) if is_instance_valid(local.body) else 0.0
			var dump_active: bool = local.warthog_dump != null and bool(local.warthog_dump.active)
			var dump_cd: float = float(local.warthog_dump.cooldown_left) if local.warthog_dump != null else 0.0
			var tag := "BRRRT! LOW-G %.1fs" % low_g if (dump_active or low_g > 0.05) else (
				"SCROLL: MAG DUMP READY" if dump_cd <= 0.05 else "MAG DUMP %.1fs" % dump_cd)
			_warthog_label.text = "WARTHOG  %.1f m/s (%.2fx RAILGUN)  ·  %s" % [spd, mult, tag]
			_warthog_label.add_theme_color_override("font_color", Color("ff5c28") if (dump_active or spd >= 14.0) else Color("ffaa48"))
			_warthog_label.show()
		else:
			_warthog_label.hide()
	if is_instance_valid(_orbit_label):
		var orb_n := int(local.spectral_orbit_count()) if local.has_method("spectral_orbit_count") else 0
		var orb_t := float(local.spectral_orbit_time_left()) if local.has_method("spectral_orbit_time_left") else 0.0
		if orb_n > 0 or orb_t > 0.05:
			var status := "GYROSCOPE %.1fs" % orb_t if orb_t > 0.05 else "DECAYING"
			_orbit_label.text = "SPECTRAL ORBIT  %d %s  ·  %s" % [
				orb_n, "BLADE" if orb_n == 1 else "BLADES", status]
			_orbit_label.add_theme_color_override("font_color", Color("ffd966") if orb_n >= 40 else Color("76eaff"))
			_orbit_label.show()
		else:
			_orbit_label.hide()
	if is_instance_valid(_ossuary_label):
		var os_cap := int(local.ossuary_chain_cap()) if local.has_method("ossuary_chain_cap") else 0
		if os_cap > 0:
			var os_cur := int(local.ossuary_tethered_count()) if local.has_method("ossuary_tethered_count") else 0
			var os_pct := roundi(float(local.ossuary_spell_damage_bonus()) * 100.0) if local.has_method("ossuary_spell_damage_bonus") else 0
			var tail := "  ·  KILL TO TETHER" if os_cur == 0 else ("  ·  MAX CHAINS" if os_cur >= os_cap else "")
			_ossuary_label.text = "OSSUARY CHAINS  %d / %d CORPSES  (+%d%% SPELL DMG%s)" % [
				os_cur, os_cap, os_pct, tail]
			_ossuary_label.add_theme_color_override("font_color", Color("c9a4ff") if os_cur > 0 else Color("8c829e"))
			_ossuary_label.show()
		else:
			_ossuary_label.hide()
	if is_instance_valid(_avatar_label):
		var av_left := float(local.body.skill_effects.avatar_left) if (is_instance_valid(local.body) and local.body.skill_effects != null) else 0.0
		if av_left > 0.05:
			_avatar_label.text = "AVATAR RAMPAGE  %.1fs  (UNCONTROLLED · +300%% DMG · UNSTOPPABLE!)" % av_left
			_avatar_label.show()
		else:
			_avatar_label.hide()
	if is_instance_valid(_mace_kb_label):
		var has_kb := bool(local.has_mace_knockback_build()) if local.has_method("has_mace_knockback_build") else false
		if has_kb:
			if bool(local.mace_knockback_active()):
				var pct := roundi(float(local.mace_launch_chance()) * 100.0)
				var kb_x := float(local.mace_knockback_speed_mult())
				var lspd := roundi(float(local.mace_launch_speed()))
				_mace_kb_label.text = "GRAND SLAM  %d%% LAUNCH  ·  %.1fx KB (%d m/s FROM ATK SPD)" % [pct, kb_x, lspd]
				_mace_kb_label.add_theme_color_override("font_color", Color("cdeeff"))
			else:
				_mace_kb_label.text = "GRAND SLAM  (EQUIP A 2H MACE TO ACTIVATE)"
				_mace_kb_label.add_theme_color_override("font_color", Color("8a96a3"))
			_mace_kb_label.show()
		else:
			_mace_kb_label.hide()
	if is_instance_valid(_liar_label):
		if local.has_method("has_any_liar") and bool(local.has_any_liar()):
			var hand_l := "right" if bool(local.hand_has_liar("right")) else "left"
			var l_hits := int(local.liar_hits(hand_l))
			var l_mult := float(local.liar_length_mult(hand_l))
			var l_pct := roundi(float(local.liar_bleed_bonus(hand_l)) * 100.0)
			var l_base := float(local.body.rig.melee_reach(hand_l)) if (is_instance_valid(local.body) and is_instance_valid(local.body.rig)) else 1.35
			var l_ft := roundi(l_base * l_mult * 3.28084)
			_liar_label.text = "THE LIAR  %d %s  ·  %.2fx LENGTH (%dft)  ·  +%d%% BLEED & CLEAVE" % [
				l_hits, "HIT" if l_hits == 1 else "HITS", l_mult, l_ft, l_pct]
			_liar_label.add_theme_color_override("font_color", Color("ffd466") if l_ft >= 35 else Color("ff9e9e"))
			_liar_label.show()
		else:
			_liar_label.hide()

	var hide_bar := open_panels() or draft_open()
	_hotkey_bar.visible = not hide_bar
	if hide_bar:
		return
	var body = local.body
	var bound_unique := {}
	for slot_key: String in LecternTree.HOTKEYS:
		var w: Dictionary = _hotkey_widgets[slot_key]
		var sk := str(body.skill_for_slot(slot_key)) if (is_instance_valid(body) and body.has_method("skill_for_slot")) else ""
		if not sk.is_empty():
			bound_unique[sk] = true
		var icon: TextureRect = w.icon
		var cd_mask: ColorRect = w.cd_mask
		var cd_lbl: Label = w.cd_lbl
		var rank_lbl: Label = w.rank
		if sk.is_empty():
			icon.texture = null
			cd_mask.hide()
			cd_lbl.text = ""
			rank_lbl.text = ""
			rank_lbl.hide()
			(w.panel as PanelContainer).modulate = Color(0.65, 0.65, 0.68, 0.68)
		else:
			if not _hotkey_icons.has(sk):
				_hotkey_icons[sk] = SkillIcons.icon(sk)
			icon.texture = _hotkey_icons[sk]
			(w.panel as PanelContainer).modulate = Color.WHITE
			var left := float(local.slot_cooldowns.get(slot_key, 0.0))
			if slot_key == "f" and body.combat != null:
				left = maxf(left, float(body.combat.throw_cooldown))
			elif slot_key == "g" and body.combat != null:
				left = maxf(left, float(body.combat.skill_f_cooldown))
			if left > 0.01:
				cd_mask.show()
				cd_lbl.text = "%.1f" % left if left < 10.0 else "%d" % ceili(left)
			else:
				cd_mask.hide()
				cd_lbl.text = ""
			var rk := int(local.effective_skill_level(sk))
			rank_lbl.text = "L%d" % rk if rk > 0 else ""
			rank_lbl.visible = not rank_lbl.text.is_empty()
	if _spellbook_badge != null and _spellbook_count_lbl != null:
		var unlocked_n: int = int(local.unlocked_active_skills().size()) if local.has_method("unlocked_active_skills") else 0
		var overflow := maxi(0, unlocked_n - bound_unique.size())
		_spellbook_badge.visible = unlocked_n > 0
		if overflow > 0:
			_spellbook_count_lbl.text = "+%d\nBOOK" % overflow
			_spellbook_count_lbl.add_theme_color_override("font_color", Color(1.0, 0.88, 0.44))
			_spellbook_badge.modulate = Color(1.12, 1.04, 0.86, 1.0)
		else:
			_spellbook_count_lbl.text = "BOOK"
			_spellbook_count_lbl.add_theme_color_override("font_color", MUTED)
			_spellbook_badge.modulate = Color(0.84, 0.84, 0.88, 0.84)
	if _skill_tree_badge != null and _skill_tree_count_lbl != null:
		var sp_left := int(local.available_skill_points()) if local.has_method("available_skill_points") else 0
		_skill_tree_badge.visible = true
		if sp_left > 0:
			_skill_tree_count_lbl.text = "+%d SP\nTREE" % sp_left
			_skill_tree_count_lbl.add_theme_color_override("font_color", Color(1.0, 0.88, 0.42))
			_skill_tree_badge.modulate = Color(1.18, 1.08, 0.88, 1.0)
		else:
			_skill_tree_count_lbl.text = "TREE"
			_skill_tree_count_lbl.add_theme_color_override("font_color", Color(0.82, 0.78, 0.96))
			_skill_tree_badge.modulate = Color(0.84, 0.84, 0.92, 0.88)


## Make off-screen rows reachable by D-pad as well as Tab. The scroll view
## follows focus even when an entire row is sold out or training is spent.
func _link_shop_focus(grid: GridContainer) -> void:
	var turn: Button = _overlay_body.get_node_or_null("TurnLedger")
	var count := grid.get_child_count()
	var controls: Array[Button] = []
	for button: Button in [_gear_button, _training_button, _forge_button, _supplies_button, _reroll_button]:
		if button.visible: controls.append(button)
	var primary := controls[0] if not controls.is_empty() else _close_shop
	var first := _shop_buttons[0] if count > 0 else primary
	var above := turn if turn != null else primary
	var entry := turn if turn != null else first
	_close_shop.focus_neighbor_bottom = _close_shop.get_path_to(entry if primary == _close_shop else primary)
	for i in controls.size():
		var button := controls[i]
		button.focus_neighbor_top = button.get_path_to(_close_shop)
		button.focus_neighbor_bottom = button.get_path_to(entry)
		button.focus_neighbor_left = button.get_path_to(controls[maxi(0, i - 1)])
		button.focus_neighbor_right = button.get_path_to(controls[mini(i + 1, controls.size() - 1)])
	if turn != null:
		turn.focus_neighbor_top = turn.get_path_to(_gear_button)
		turn.focus_neighbor_bottom = turn.get_path_to(first)
	for i in count:
		var card := _shop_buttons[i]
		var up := _shop_buttons[i - grid.columns] if i >= grid.columns else above
		var down := _shop_buttons[i + grid.columns] if i + grid.columns < count else (_close_shop if _gear_only else _training_button)
		card.focus_neighbor_top = card.get_path_to(up)
		card.focus_neighbor_bottom = card.get_path_to(down)
		card.focus_neighbor_left = card.get_path_to(_shop_buttons[maxi(0, i - 1)])
		card.focus_neighbor_right = card.get_path_to(_shop_buttons[mini(count - 1, i + 1)])
	# The tree order already runs header -> optional ledger -> cards.
	var last := _shop_buttons[count - 1] if count > 0 else (turn if turn != null else primary)
	last.focus_next = last.get_path_to(_close_shop)
	_close_shop.focus_previous = _close_shop.get_path_to(last)
	_close_shop.focus_neighbor_top = _close_shop.focus_previous


func _gear_card(ware: Dictionary, runner) -> Card:
	var piece: Dictionary = ware.piece
	var is_wep := str(piece.get("slot", "")) == GearStats.WEAPON_SLOT
	var norm_rar := GearStats.normalize_rarity(str(ware.rarity))
	var is_unique := norm_rar == GearStats.RARITY_UNIQUE or bool(piece.get("unique", false))
	var ilvl := int(piece.get("ilvl", piece.get("level", 1)))
	var mod_n := GearStats.explicit_mod_count(piece)
	var meta := "%s  ·  %s  ·  iLvl %d%s" % [
		GearStats.rarity_label(norm_rar).to_upper(),
		(GearStats.archetype_label(str(piece.item_id)) + " · T%d" % int(piece.get("base_tier", piece.get("tier", 0)))) if is_wep else Armor.slot_label(piece.slot),
		ilvl,
		"" if is_unique else "  ·  %d mods" % mod_n]
	if is_wep:
		var shop_phys := GearStats.weapon_phys_line(str(piece.item_id), piece)
		if not shop_phys.is_empty():
			meta += "\n" + shop_phys
		if bool(piece.get("pivot", false)):
			meta += "\n⇄ BUILD PIVOT"
	elif piece.slot in Armor.SLOTS:
		var guard := String.num(Armor.reduction_for(piece.set, piece.slot) * 100.0, 1)
		meta += "\n%s%% %s guard" % [guard, "head" if piece.slot == "head" else "body"]
	elif str(piece.get("slot", "")) == GearStats.SHIELD_SLOT:
		meta += "\nOff-hand shield · Pairs with 1H weapons"
	var can_auto_dw: bool = is_wep and is_instance_valid(runner) and runner.can_dual_wield() \
		and str(runner.off_weapon_id).is_empty() \
		and RunPlayer.is_one_hand_melee_id(str(piece.item_id)) \
		and RunPlayer.is_one_hand_melee_id(str(runner.weapon_id))
	if can_auto_dw:
		meta += "\n⚔ Pairs with %s (Dual Wield)" % GearStats.display_name(runner.ensure_weapon_piece())
	var terms := "\n".join(GearStats.lines(piece.stats, piece))
	var norm_ware_rar := GearStats.normalize_rarity(str(ware.rarity))
	var card := Card.new()
	card.compose(GearStats.display_name(piece), meta, terms,
		norm_ware_rar, InventoryArt.item_icon(piece.item_id))
	if is_unique:
		card.modulate = Color(1.08, 0.96, 0.88)
	var sold := bool(ware.get("sold", false))
	var buy_lbl := "SOLD" if sold else ("BUY & DUAL WIELD" if can_auto_dw else "BUY & EQUIP")
	var priced := _price_card(card, ware, buy_lbl, sold or not is_instance_valid(runner))
	priced.mouse_entered.connect(_show_compare_for_piece.bind(priced, piece))
	priced.focus_entered.connect(_show_compare_for_piece.bind(priced, piece))
	priced.mouse_exited.connect(_hide_compare_for.bind(priced))
	priced.focus_exited.connect(_hide_compare_for.bind(priced))
	return priced


func _shop_card(ware: Dictionary, runner, left: int) -> Card:
	if str(ware.get("kind", "")) == "supply":
		var card := Card.new()
		var sk := str(ware.get("supply", ""))
		if sk == "skill_point":
			var icon: Texture2D = TreeNodeIcons.icon("fate_compass")
			var cur_price := int(ware.get("price", 100))
			var bought := int(ware.get("bought_count", 0))
			var sp_meta := "SKILL POINT  ·  NEXT: %dG%s" % [cur_price * 2, "  ·  BOUGHT ×%d" % bought if bought > 0 else ""]
			card.compose(str(ware.name), sp_meta, str(ware.get("description", "")), str(ware.rarity), icon)
			return _price_card(card, ware, "BUY +1 SP", not is_instance_valid(runner))
		var icon := InventoryArt.item_icon("bandage_linen" if sk == "bandage" else "healing_potion")
		card.compose(str(ware.name), "SUPPLY  ·  CONSUMABLE", str(ware.get("description", "")), str(ware.rarity), icon)
		return _price_card(card, ware, "BUY", not is_instance_valid(runner))
	if ware.has("piece"):
		return _gear_card(ware, runner)
	if _shop_page == ShopPage.GEAR: return _gear_card(ware, runner)
	var training := _shop_page == ShopPage.TRAINING
	var compacts := _shop_page == ShopPage.COMPACTS
	var skill := training and str(ware.kind) == "ability"
	var id := str(ware.id)
	var rank := 0
	if training:
		rank = int(ware.rank)
	elif is_instance_valid(runner):
		rank = int(runner.engine.stacks_of(id))
	var cap := AbilityRules.MAX_PROC_LEVEL if skill else Mods.max_stacks(id)
	var rarity := str(ware.rarity) if training else Mods.rarity_of(id)
	var meta: String
	var terms: String
	var icon := AbilityRules.icon_texture(id) if skill else InventoryArt.mod_icon(id)
	var copy: AbilityCopy
	if skill:
		var definition := AbilityRules.by_id(id)
		meta = "SKILL  ·  %s" % AbilityRules.family_label(definition)
		var manual := is_instance_valid(runner) and is_instance_valid(runner.body) and AbilityRules.staff_cast(runner.body.rig) == id
		copy = AbilityCopy.new(definition, mini(rank + 1, cap), manual)
		terms = ("Next: " if rank < cap else "") + copy.compact()
	elif compacts:
		var row := Mods.get_mod(id)
		meta = "GREED  ·  OWN %d/%d" % [rank, cap]
		terms = "Gain: %s\nCost: %s" % [row.benefit, row.cost]
	else:
		meta = "%s  ·  %s" % [Mods.family_label_of(id), rarity.capitalize()]
		terms = Mods.description_of(id)
	var sold := bool(ware.get("sold", false))
	if not compacts:
		meta += "\nRank %d/%d" % [rank, cap]
		if not sold and rank < cap:
			meta += "  ·  Next %d/%d" % [rank + 1, cap]
	var action := "TRAIN" if training else ("SIGN" if compacts else "BUY")
	var unavailable := ""
	if sold:
		unavailable = "SOLD"
	elif rank >= cap:
		unavailable = "AT CAP"
	elif training and left <= 0:
		unavailable = "SPENT"
	if not unavailable.is_empty():
		action = unavailable
	var card := Card.new()
	if training:
		card.name = ("TrainAbility_" if skill else "TrainMod_") + id
	card.compose(str(ware.name), meta, terms, rarity, icon)
	if skill:
		card.set_status(copy.status, copy.tint)
	return _price_card(card, ware, action, not is_instance_valid(runner) or not unavailable.is_empty())


func _price_card(card: Card, ware: Dictionary, action: String, locked: bool) -> Card:
	var price := int(ware.price)
	card.set_offer(action, price, locked)
	card.custom_minimum_size.x = SHOP_CARD_WIDTH
	card.size_flags_vertical = Control.SIZE_FILL
	var deal := "Special Delivery  ·  Half price" if ware.get("bargain", false) else ""
	var list_price := int(ware.get("list_price", price))
	if list_price > price:
		if not deal.is_empty():
			deal += "  ·  "
		deal += "Was %d gold" % list_price
	if not deal.is_empty():
		card.set_deal(deal)
	return card


func _on_shop_pressed(card: Button, serial: int, peer: int, index: int, quote: Dictionary) -> void:
	if not card.is_inside_tree() or card.disabled or peer != director.local_peer():
		return
	var result: Dictionary
	if _shop_page == ShopPage.TRAINING:
		result = director.train(serial, peer, quote)
	else:
		result = director.buy(serial, index, peer, quote)
	# A client's ok means sent, not sold. Only inventory/stock refreshes
	# change the cards, ranks, purse or training allowance.
	if _shop_open and serial == _overlay_serial:
		_overlay_hint.text = str(result.message)
		_overlay_hint.add_theme_color_override("font_color", Color("7fe39c") if result.ok else Color("e57c6c"))
		_show_shop_gold(int(director.gold()))
	if result.ok:
		if is_instance_valid(world) and world.get("hud") != null and world.hud.has_method("set_status"):
			world.hud.set_status(str(result.message), 3.5)
		else:
			director._status(str(result.message), 3.5)


func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(_gear_choice) and not _gear_choice_pending and event is InputEventKey and event.pressed and not event.echo:
		var pick := -1
		match event.keycode:
			KEY_1: pick = 0
			KEY_2: pick = 1
			KEY_3: pick = 2
		if pick >= 0 and pick < _gear_choice_count:
			var btn := _gear_choice.find_child("Equip_%d" % pick, true, false) as Button
			if btn != null and not btn.disabled:
				get_viewport().set_input_as_handled()
				btn.pressed.emit()
				return
	if (_shop_open or is_instance_valid(_gear_choice)) and event is InputEventJoypadButton and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		close_all()


func _clear_shelves() -> void:
	_hide_compare()
	for child in _overlay_body.get_children():
		_overlay_body.remove_child(child)
		child.queue_free()
	_shop_buttons.clear()
	_forge_card = null
	_forge_controls = null


func _clear_overlay() -> void:
	_clear_shelves()
	_close_draft()
	_shop_wares = []
	_overlay_serial = 0
	_shop_open = false


func open_panels() -> bool:
	return (_overlay != null and _overlay.visible) \
		or (is_instance_valid(_lectern) and _lectern.visible) \
		or is_instance_valid(_gear_choice)


func draft_open() -> bool:
	return is_instance_valid(_gear_choice)


func close_all() -> void:
	_hide_compare()
	_dismiss_recap()
	if _overlay != null:
		_overlay.visible = false
	if is_instance_valid(_lectern):
		_lectern.hide()
	_close_gear_choice()
	_clear_overlay()


func clear_plate() -> void:
	_top.visible = false
	_show_band_purse(true)
	_downed_label.visible = false
	close_all()


## The guest's gold mirror belongs beside banked keys while a run is up.
## Outside a run the band header owns that space again.
func _show_band_purse(shown: bool) -> void:
	var band = world.get("hud") if is_instance_valid(world) else null
	if is_instance_valid(band) and band.has_method("show_purse"):
		band.show_purse(shown)


## Escape, from the world's own handler: close the modal before it falls through
## to the game menu. True when it consumed the press.
func close_top() -> bool:
	if draft_open() or open_panels():
		close_all()
		return true
	if _recap != null and _recap.visible:
		_dismiss_recap()
		return true
	return false


func _exit_tree() -> void:
	_close_draft()
