class_name LecternPanel
extends Control
## Unified, Fog-of-War Obscured Radial Skill Constellation Viewer.
##
## Players view ONLY the tree they have carved out for themselves:
## - Discovered nodes (owned, weapon-granted, or gear-granted) shine brightly
##   with full icons, names, ranks, descriptions, and hotkey bindings.
## - Frontier nodes (unowned, 1 hop away from a discovered node) appear shrouded
##   as "?" silhouettes with zero leaked names, stats, or icons.
## - Deep unexplored nodes are completely hidden inside the nebula fog.
## - Skill Points come from Skill Chests (+1/chest, +2 on Bosses via the extra Boss
##   Ascension Box), Peddler purchases (100g, doubling each buy), and +SP Gear.
## - Extra Skill Points may rank up already-discovered nodes; unexplored nodes stay behind RNG.

const Ledger = preload("res://scripts/ui/ledger_theme.gd")
const LecternTree = preload("res://scripts/roguelite/lectern_tree.gd")
const GearStats = preload("res://scripts/roguelite/gear_stats.gd")
const SkillIcons = preload("res://scripts/skills/skill_icons.gd")
const TreeNodeIcons = preload("res://scripts/roguelite/tree_node_icons.gd")
const PointerGate = preload("res://scripts/pointer_gate.gd")

const INK := Color(0.95, 0.90, 0.76)
const MUTED := Color(0.68, 0.62, 0.50)
const BRASS := Color(0.88, 0.73, 0.40)
const FOG_TEXT := Color(0.56, 0.58, 0.70)
const LOCKED_RED := Color(0.94, 0.45, 0.40)
const OK_GREEN := Color(0.54, 0.90, 0.62)
const KEYSTONE_GOLD := Color(1.0, 0.78, 0.28)
const COMBO_CYAN := Color(0.45, 0.92, 1.0)
const TIER_RADII: Array[float] = [195.0, 370.0, 545.0, 720.0, 895.0]

var director = null
var _selected_id := ""
var _selected_slot := "f"
var _canvas: TreeCanvas
var _title_label: Label
var _status_label: Label
var _sp_breakdown_label: Label
var _slot_buttons: Dictionary = {}
var _clear_slot_button: Button
var _inspector_box: VBoxContainer


class TreeCanvas extends Control:
	var owner_panel
	var pan := Vector2.ZERO
	var zoom := 0.72
	var dragging := false
	var drag_start := Vector2.ZERO
	var pan_start := Vector2.ZERO
	var hovered_id := ""
	var visible_nodes: Array[String] = []
	var node_vis: Dictionary = {}   # id -> "discovered" | "prereq" | "frontier"
	var positions: Dictionary = {}  # id -> organic world Vector2
	var layout_edges: Array[Dictionary] = []
	var layout_roots: Array[String] = []
	var prereq_for: Dictionary = {} # ancestor_id -> Array[String] of item-granted skills
	var _icon_cache: Dictionary = {}
	var _pulse_time := 0.0

	func _init() -> void:
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_CLICK

	func _process(delta: float) -> void:
		if is_visible_in_tree():
			_pulse_time += delta
			queue_redraw()

	func _world_to_screen(p: Vector2) -> Vector2:
		return size * 0.5 + (p + pan) * zoom

	func _screen_to_world(p: Vector2) -> Vector2:
		return (p - size * 0.5) / zoom - pan

	func rebuild_visibility(ranks: Dictionary, granted: Dictionary, bonuses: Dictionary) -> void:
		var layout := LecternTree.compute_organic_layout(ranks, granted, bonuses)
		visible_nodes.clear()
		node_vis = layout.vis
		positions = layout.positions
		layout_edges = layout.edges
		layout_roots = layout.roots
		prereq_for = layout.prereq_for
		for id: String in node_vis:
			visible_nodes.append(id)
		queue_redraw()

	func fit_discovered() -> void:
		if visible_nodes.is_empty():
			pan = Vector2.ZERO
			zoom = 0.52
			queue_redraw()
			return
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for id: String in visible_nodes:
			var p: Vector2 = positions[id]
			lo.x = minf(lo.x, p.x)
			lo.y = minf(lo.y, p.y)
			hi.x = maxf(hi.x, p.x)
			hi.y = maxf(hi.y, p.y)
		# Always keep the central Origin Sigil in frame for spatial orientation.
		lo.x = minf(lo.x, -120.0)
		lo.y = minf(lo.y, -120.0)
		hi.x = maxf(hi.x, 120.0)
		hi.y = maxf(hi.y, 120.0)
		var center := (lo + hi) * 0.5
		var span := (hi - lo) + Vector2(360.0, 360.0)
		var view := size if size.x > 100.0 and size.y > 100.0 else Vector2(880.0, 620.0)
		zoom = clampf(minf(view.x / maxf(1.0, span.x), view.y / maxf(1.0, span.y)), 0.24, 0.92)
		pan = -center
		queue_redraw()

	func _node_radius(shape: String, vis: String) -> float:
		if vis == "frontier":
			return 20.0 if shape != "keystone" else 24.0
		match shape:
			"keystone": return 36.0
			"skill": return 29.0
			"notable": return 28.0
			_: return 23.0

	func _pick_node(screen_pos: Vector2) -> String:
		var world := _screen_to_world(screen_pos)
		var best := ""
		var best_d := INF
		for id: String in visible_nodes:
			var vis := str(node_vis.get(id, "hidden"))
			var r := _node_radius(str(LecternTree.NODES[id].get("shape", "minor")), vis) + 10.0
			var d := world.distance_to(positions[id])
			if d <= r and d < best_d:
				best_d = d
				best = id
		return best

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
				zoom = clampf(zoom * 1.12, 0.22, 1.45)
				queue_redraw()
				accept_event()
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
				zoom = clampf(zoom / 1.12, 0.22, 1.45)
				queue_redraw()
				accept_event()
			elif mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					dragging = true
					drag_start = mb.position
					pan_start = pan
				else:
					if dragging and mb.position.distance_to(drag_start) < 6.0:
						var hit := _pick_node(mb.position)
						if not hit.is_empty():
							owner_panel._select_node(hit)
					dragging = false
				accept_event()
		elif event is InputEventMouseMotion:
			var mm := event as InputEventMouseMotion
			if dragging:
				pan = pan_start + (mm.position - drag_start) / zoom
				queue_redraw()
			else:
				var prev := hovered_id
				hovered_id = _pick_node(mm.position)
				if hovered_id != prev:
					queue_redraw()

	func _get_icon(node_id: String) -> Texture2D:
		if not _icon_cache.has(node_id):
			_icon_cache[node_id] = TreeNodeIcons.icon(node_id)
		return _icon_cache[node_id]

	func _get_emblem(node_id: String) -> Texture2D:
		var k := "emb:" + node_id
		if not _icon_cache.has(k):
			_icon_cache[k] = TreeNodeIcons.emblem(node_id)
		return _icon_cache[k]

	func _draw_dashed_line(a: Vector2, b: Vector2, col: Color, thick: float, dash: float = 10.0, gap: float = 8.0) -> void:
		var total := a.distance_to(b)
		if total < 1.0:
			return
		var dir := (b - a) / total
		var d := 0.0
		while d < total:
			var end_d := minf(total, d + dash)
			draw_line(a + dir * d, a + dir * end_d, col, thick)
			d += dash + gap

	func _draw() -> void:
		# Deep shrouded star-chart sky
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.032, 0.035, 0.056, 0.99))

		var data: Dictionary = owner_panel._tree_state()
		var ranks: Dictionary = data.ranks
		var granted: Dictionary = data.granted
		var bonuses: Dictionary = data.bonuses
		var bias: Dictionary = data.get("practice_bias", {})
		var bound_slots: Dictionary = data.get("bound_slots", {})
		var avail_sp := int(data.avail_sp)
		var known_sectors: Dictionary = LecternTree.discovered_branches(ranks, granted, bonuses)
		var selected: String = owner_panel._selected_id
		var font := Ledger.FONT_BODY
		var dfont := Ledger.FONT_DISPLAY
		var origin := _world_to_screen(Vector2.ZERO)

		# Concentric tier rings + subtle radial sector spokes
		for i in TIER_RADII.size():
			var rr: float = TIER_RADII[i] * zoom
			draw_arc(origin, rr, 0.0, TAU, 96, Color(0.18, 0.21, 0.30, 0.24 if i == 0 else 0.14), 1.2)
		for br: String in LecternTree.SECTOR_ORDER:
			var ang := float(LecternTree.SECTOR_ANGLES[br])
			var dir := Vector2(cos(ang), sin(ang))
			var lit := known_sectors.has(br)
			var bcol: Color = LecternTree.BRANCH_COLORS.get(br, BRASS)
			var spoke_col := Color(bcol.r, bcol.g, bcol.b, 0.22) if lit else Color(0.16, 0.18, 0.25, 0.14)
			draw_line(origin + dir * (64.0 * zoom), origin + dir * (960.0 * zoom), spoke_col, 1.2)
			# Constellation name ONLY lights up once discovered; otherwise obscured as "???"!
			var lbl_pos := _world_to_screen(dir * 1005.0)
			if lbl_pos.x > -180.0 and lbl_pos.x < size.x + 180.0 and lbl_pos.y > -80.0 and lbl_pos.y < size.y + 80.0:
				var lbl_txt := str(LecternTree.BRANCH_LABELS[br]) if lit else "???"
				var lbl_col := bcol.lightened(0.24) if lit else Color(0.32, 0.35, 0.44, 0.55)
				draw_string(dfont, lbl_pos + Vector2(-95, 6), lbl_txt,
					HORIZONTAL_ALIGNMENT_CENTER, 190, clampi(roundi(19.0 * maxf(0.55, zoom)), 11, 20), lbl_col)

		# Origin sigil at (0, 0)
		var pulse := 0.72 + 0.28 * sin(_pulse_time * 2.1)
		draw_circle(origin, 46.0 * zoom, Color(0.10, 0.08, 0.16, 0.85))
		draw_arc(origin, 46.0 * zoom, 0.0, TAU, 36, Color(BRASS.r, BRASS.g, BRASS.b, 0.55 * pulse), maxf(1.4, 2.2 * zoom))
		draw_arc(origin, 28.0 * zoom, 0.0, TAU, 24, Color(0.62, 0.54, 0.92, 0.42 * pulse), maxf(1.0, 1.6 * zoom))
		if zoom >= 0.34:
			draw_string(dfont, origin + Vector2(-50, 5), "ORIGIN",
				HORIZONTAL_ALIGNMENT_CENTER, 100, clampi(roundi(13.0 * zoom / 0.72), 9, 15), Color(BRASS.r, BRASS.g, BRASS.b, 0.88))

		# 1. Links radiating outward from Origin to EVERY organic root node
		#    (including item-revealed rank-0 prerequisites and first weapon skills!)
		var ring_r := 46.0 * zoom
		for id: String in layout_roots:
			if not positions.has(id):
				continue
			var r_vis := str(node_vis.get(id, "hidden"))
			var node: Dictionary = LecternTree.NODES[id]
			var to_pos := _world_to_screen(positions[id])
			var span := to_pos - origin
			var start_pos := origin + span.normalized() * minf(ring_r, span.length()) if span.length_squared() > 1.0 else origin
			var bcol: Color = LecternTree.BRANCH_COLORS.get(str(node.branch), BRASS)
			if r_vis == "prereq":
				_draw_dashed_line(start_pos, to_pos, Color(BRASS.r, BRASS.g, BRASS.b, 0.56 * pulse), maxf(1.5, 2.4 * zoom))
			else:
				draw_line(start_pos, to_pos, Color(bcol.r, bcol.g, bcol.b, 0.78), maxf(1.8, 3.1 * zoom))
				draw_circle(start_pos, maxf(2.5, 4.0 * zoom), bcol.lightened(0.25))

		# 2. Edges between visible nodes inside the organic custom constellation
		for edge: Dictionary in layout_edges:
			var req_id := str(edge.from)
			var id := str(edge.to)
			if not positions.has(req_id) or not positions.has(id):
				continue
			var from_vis := str(node_vis.get(req_id, "hidden"))
			var to_vis := str(edge.to_vis)
			var node: Dictionary = LecternTree.NODES[id]
			var from_pos := _world_to_screen(positions[req_id])
			var to_pos := _world_to_screen(positions[id])
			var is_combo := bool(edge.combo)
			var bcol: Color = LecternTree.BRANCH_COLORS.get(str(node.branch), BRASS)
			if to_vis == "frontier":
				var fcol := Color(COMBO_CYAN.r, COMBO_CYAN.g, COMBO_CYAN.b, 0.44 * pulse) if is_combo else Color(0.55, 0.58, 0.72, 0.36 * pulse)
				_draw_dashed_line(from_pos, to_pos, fcol, maxf(1.2, 2.0 * zoom), maxf(5.0, 9.0 * zoom), maxf(4.0, 7.0 * zoom))
			elif from_vis == "prereq" or to_vis == "prereq":
				_draw_dashed_line(from_pos, to_pos, Color(BRASS.r, BRASS.g, BRASS.b, 0.65 * pulse), maxf(1.5, 2.5 * zoom))
			else:
				var col := COMBO_CYAN.lerp(bcol, 0.45) if is_combo else bcol.lightened(0.18)
				draw_line(from_pos, to_pos, col, maxf(1.8, (4.2 if is_combo else 3.4) * zoom))

		# 3. Nodes: discovered rendered in full glory, frontier shrouded as "?"!
		for id: String in visible_nodes:
			var vis := str(node_vis.get(id, "hidden"))
			var node: Dictionary = LecternTree.NODES[id]
			var shape := str(node.get("shape", "minor"))
			var p := _world_to_screen(positions[id])
			var r := maxf(7.0, _node_radius(shape, vis) * zoom)
			var is_combo := LecternTree.is_combo_node(id)

			if vis == "frontier":
				# Shrouded mystery silhouette — NO name, icon, or stats leaked!
				var mist_col := COMBO_CYAN if is_combo else Color(0.58, 0.62, 0.76)
				draw_circle(p, r + 5.0 * zoom, Color(mist_col.r, mist_col.g, mist_col.b, 0.10 * pulse))
				draw_circle(p, r, Color(0.08, 0.09, 0.14, 0.90))
				draw_arc(p, r, 0.0, TAU, 24, Color(mist_col.r, mist_col.g, mist_col.b, 0.52 if (id == selected or id == hovered_id) else 0.34), maxf(1.3, 2.0 * zoom))
				var q_sz := clampi(roundi(18.0 * zoom / 0.72), 10, 22)
				draw_string(dfont, p + Vector2(-r, q_sz * 0.35), "✦?" if is_combo else "?",
					HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, q_sz, Color(mist_col.r, mist_col.g, mist_col.b, 0.85))
				continue

			var is_prereq := vis == "prereq"
			var branch_col: Color = LecternTree.BRANCH_COLORS.get(str(node.branch), BRASS)
			var rank := int(ranks.get(id, 0))
			var max_rank := int(node.max_rank)
			var is_skill := str(node.kind) == "skill"
			var sk := str(node.get("skill", ""))
			var eff := LecternTree.effective_skill_rank(sk, ranks, granted, bonuses) if is_skill else rank
			var can_up := (not is_prereq) and avail_sp > 0 and rank < max_rank
			var fill := branch_col.darkened(0.76) if is_prereq else branch_col.darkened(0.58)
			var rim := BRASS.lerp(Color(0.55, 0.55, 0.65), 0.35) if is_prereq else (KEYSTONE_GOLD if shape == "keystone" else (COMBO_CYAN if is_combo else branch_col.lightened(0.28)))

			if id == selected or id == hovered_id:
				draw_circle(p, r + 8.0 * zoom, Color(rim.r, rim.g, rim.b, 0.34))
			elif can_up:
				draw_circle(p, r + 5.0 * zoom, Color(BRASS.r, BRASS.g, BRASS.b, 0.18 * pulse))

			var icon_mod := Color(0.86, 0.86, 0.92, 0.78) if is_prereq else Color.WHITE
			if shape == "keystone":
				_draw_star(p, r * 1.08, r * 0.62, 8, fill, rim, maxf(1.8, 3.0 * zoom))
				var ktex := _get_emblem(id)
				if ktex != null:
					var kr := r * 0.66
					draw_texture_rect(ktex, Rect2(p - Vector2(kr, kr), Vector2(kr * 2.0, kr * 2.0)), false, icon_mod)
				if is_skill and bound_slots.has(sk) and zoom >= 0.36:
					_draw_hotkey_pill(p - Vector2(r, r), str(bound_slots[sk]), zoom, dfont, KEYSTONE_GOLD)
			elif shape == "notable":
				_draw_diamond(p, r * 1.06, fill, rim, maxf(1.6, 2.7 * zoom))
				var ntex := _get_emblem(id)
				if ntex != null:
					var nr := r * 0.68
					draw_texture_rect(ntex, Rect2(p - Vector2(nr, nr), Vector2(nr * 2.0, nr * 2.0)), false, icon_mod)
			elif shape == "skill":
				var rect := Rect2(p - Vector2(r, r), Vector2(r * 2.0, r * 2.0))
				draw_rect(rect, fill, true)
				draw_rect(rect, rim, false, maxf(1.6, 2.6 * zoom))
				var tex := _get_icon(id)
				if tex != null:
					draw_texture_rect(tex, rect.grow(-r * 0.14), false, icon_mod)
				if bound_slots.has(sk) and zoom >= 0.36:
					_draw_hotkey_pill(rect.position, str(bound_slots[sk]), zoom, dfont, Color(0.92, 0.78, 0.44))
			else:
				draw_circle(p, r, fill)
				draw_arc(p, r, 0.0, TAU, 24, rim, maxf(1.5, 2.3 * zoom))
				var mtex := _get_emblem(id)
				if mtex != null:
					var mr := r * 0.74
					draw_texture_rect(mtex, Rect2(p - Vector2(mr, mr), Vector2(mr * 2.0, mr * 2.0)), false, icon_mod)

			if node.has("attune_practice"):
				var ap := str(node.attune_practice)
				var bdir := int(bias.get(ap, 1)) if rank > 0 else 0
				var dot_col := OK_GREEN if bdir > 0 else (LOCKED_RED if bdir < 0 else FOG_TEXT)
				var dot_sym := "+" if bdir > 0 else ("−" if bdir < 0 else "0")
				var dot_r := maxf(7.0, 10.5 * zoom)
				var dot_pos := p + Vector2(r * 0.72, -r * 0.72)
				draw_circle(dot_pos, dot_r, Color(0.05, 0.06, 0.09, 0.96))
				draw_arc(dot_pos, dot_r, 0.0, TAU, 16, dot_col, maxf(1.2, 1.8 * zoom))
				var dot_fsz := clampi(roundi(13.0 * zoom / 0.72), 9, 15)
				draw_string(dfont, dot_pos + Vector2(-dot_r, dot_fsz * 0.36), dot_sym,
					HORIZONTAL_ALIGNMENT_CENTER, dot_r * 2.0, dot_fsz, dot_col)

			if zoom >= 0.38:
				var fsize := clampi(roundi(12.0 * zoom / 0.72), 9, 14)
				var lbl := str(node.name)
				var tw := maxf(80.0, float(lbl.length()) * fsize * 0.60 + 14.0)
				var box_y := p.y + r + 3.0
				var box_h := float(fsize) * 2.25 + 6.0
				draw_rect(Rect2(p.x - tw * 0.5, box_y, tw, box_h), Color(0.032, 0.035, 0.056, 0.88), true)
				draw_string(font, Vector2(p.x - tw * 0.5, box_y + fsize + 1.0), lbl,
					HORIZONTAL_ALIGNMENT_CENTER, tw, fsize,
					KEYSTONE_GOLD if shape == "keystone" else (COMBO_CYAN if is_combo else INK))
				var rank_str := "%d/%d" % [rank, max_rank]
				if is_skill and eff > rank:
					rank_str += "+%d" % (eff - rank)
				if is_prereq:
					rank_str = "0/%d ★" % max_rank
				draw_string(font, Vector2(p.x - 45.0, box_y + fsize * 2.0 + 3.0), rank_str,
					HORIZONTAL_ALIGNMENT_CENTER, 90.0, maxi(9, fsize - 1),
					BRASS.lightened(0.20) if (can_up or is_prereq) else OK_GREEN)

		# Empty-tree atmospheric guide
		if visible_nodes.is_empty():
			draw_string(dfont, Vector2(0.0, size.y * 0.5 - 86.0), "YOUR CONSTELLATION AWAITS",
				HORIZONTAL_ALIGNMENT_CENTER, size.x, 26, BRASS)
			draw_string(font, Vector2(40.0, size.y * 0.5 - 56.0),
				"The entire tree is shrouded in fog. Clear a floor to earn +1 Skill Point\nand open your Skill Chest (3 RNG choices: Starter, Known Upgrade, or New Fork).",
				HORIZONTAL_ALIGNMENT_CENTER, maxf(120.0, size.x - 80.0), 15, FOG_TEXT)

	func _draw_hotkey_pill(top_left: Vector2, hk_lbl: String, z: float, dfont: Font, border: Color) -> void:
		var hk_size := clampi(roundi(11.0 * z / 0.72), 9, 13)
		var bw := maxf(18.0, float(hk_lbl.length()) * float(hk_size) * 0.68 + 8.0)
		var bh := float(hk_size) + 5.0
		var brect := Rect2(top_left + Vector2(-2.0, -2.0), Vector2(bw, bh))
		draw_rect(brect, Color(0.05, 0.06, 0.09, 0.96), true)
		draw_rect(brect, border, false, 1.2)
		draw_string(dfont, Vector2(brect.position.x, brect.position.y + float(hk_size) + 1.0), hk_lbl,
			HORIZONTAL_ALIGNMENT_CENTER, bw, hk_size, Color(1.0, 0.96, 0.84))

	func _draw_diamond(center: Vector2, r: float, fill: Color, rim: Color, thick: float) -> void:
		var pts := PackedVector2Array([
			center + Vector2(0, -r), center + Vector2(r, 0),
			center + Vector2(0, r), center + Vector2(-r, 0),
		])
		draw_colored_polygon(pts, fill)
		pts.append(pts[0])
		draw_polyline(pts, rim, thick)

	func _draw_star(center: Vector2, outer: float, inner: float, spikes: int, fill: Color, rim: Color, thick: float) -> void:
		var pts := PackedVector2Array()
		for i in spikes * 2:
			var ang := -PI * 0.5 + float(i) * PI / float(spikes)
			var rad := outer if (i % 2 == 0) else inner
			pts.append(center + Vector2(cos(ang), sin(ang)) * rad)
		draw_colored_polygon(pts, fill)
		pts.append(pts[0])
		draw_polyline(pts, rim, thick)


func setup(director_node) -> void:
	director = director_node
	name = "LecternPanelOverlay"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	hide()
	_build()


func _panel_skin(border_col := Color(0.32, 0.28, 0.22, 0.9)) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.055, 0.058, 0.088, 0.98)
	box.border_color = border_col
	box.set_border_width_all(2)
	box.set_corner_radius_all(6)
	box.content_margin_left = 14
	box.content_margin_right = 14
	box.content_margin_top = 12
	box.content_margin_bottom = 12
	return box


func _build() -> void:
	var shade := ColorRect.new()
	shade.color = Color(0.012, 0.012, 0.028, 0.84)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(shade)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	add_child(margin)

	var frame := PanelContainer.new()
	frame.name = "LecternFrame"
	frame.theme = Ledger.get_theme()
	frame.add_theme_stylebox_override("panel", _panel_skin(BRASS.darkened(0.18)))
	margin.add_child(frame)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	frame.add_child(col)

	# Header
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	col.add_child(header)
	_title_label = Label.new()
	_title_label.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	_title_label.add_theme_font_size_override("font_size", 28)
	_title_label.add_theme_color_override("font_color", BRASS)
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title_label)

	_sp_breakdown_label = Label.new()
	_sp_breakdown_label.add_theme_font_size_override("font_size", 14)
	_sp_breakdown_label.add_theme_color_override("font_color", MUTED)
	header.add_child(_sp_breakdown_label)

	var z_out := Button.new()
	z_out.text = "−"
	z_out.custom_minimum_size.x = 34
	z_out.pressed.connect(func() -> void: _canvas.zoom = clampf(_canvas.zoom / 1.18, 0.22, 1.45); _canvas.queue_redraw())
	header.add_child(z_out)
	var z_reset := Button.new()
	z_reset.text = "FIT"
	z_reset.pressed.connect(func() -> void: _canvas.fit_discovered())
	header.add_child(z_reset)
	var z_in := Button.new()
	z_in.text = "+"
	z_in.custom_minimum_size.x = 34
	z_in.pressed.connect(func() -> void: _canvas.zoom = clampf(_canvas.zoom * 1.18, 0.22, 1.45); _canvas.queue_redraw())
	header.add_child(z_in)

	var close_btn := Button.new()
	close_btn.name = "CloseLectern"
	close_btn.text = "CLOSE · T / ESC"
	close_btn.pressed.connect(hide)
	header.add_child(close_btn)

	# Main split: Unified Obscured Constellation Canvas (left) + Inspector (right)
	var main_row := HBoxContainer.new()
	main_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_row.add_theme_constant_override("separation", 10)
	col.add_child(main_row)

	var canvas_frame := PanelContainer.new()
	canvas_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var cbox := StyleBoxFlat.new()
	cbox.bg_color = Color(0.032, 0.035, 0.056, 1.0)
	cbox.border_color = Color(0.30, 0.26, 0.20, 0.92)
	cbox.set_border_width_all(1)
	cbox.set_corner_radius_all(4)
	canvas_frame.add_theme_stylebox_override("panel", cbox)
	main_row.add_child(canvas_frame)

	_canvas = TreeCanvas.new()
	_canvas.owner_panel = self
	_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas_frame.add_child(_canvas)

	var inspector := PanelContainer.new()
	inspector.name = "NodeInspector"
	inspector.custom_minimum_size = Vector2(325, 0)
	inspector.add_theme_stylebox_override("panel", _panel_skin(Color(0.38, 0.32, 0.22, 0.95)))
	main_row.add_child(inspector)
	_inspector_box = VBoxContainer.new()
	_inspector_box.add_theme_constant_override("separation", 8)
	inspector.add_child(_inspector_box)

	# Bottom hotkey bar
	var hk_row := HBoxContainer.new()
	hk_row.add_theme_constant_override("separation", 6)
	col.add_child(hk_row)
	for slot_key: String in LecternTree.HOTKEYS:
		var sbtn := Button.new()
		sbtn.name = "Hotkey_" + slot_key
		sbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sbtn.custom_minimum_size.y = 40
		sbtn.tooltip_text = "Left-click to select [%s] · Right-click to clear" % str(LecternTree.HOTKEY_LABELS[slot_key])
		sbtn.pressed.connect(_select_slot.bind(slot_key))
		sbtn.gui_input.connect(_on_slot_gui_input.bind(slot_key))
		hk_row.add_child(sbtn)
		_slot_buttons[slot_key] = sbtn
	_clear_slot_button = Button.new()
	_clear_slot_button.name = "Hotkey_clear"
	_clear_slot_button.text = "CLEAR"
	_clear_slot_button.custom_minimum_size = Vector2(88, 40)
	_clear_slot_button.tooltip_text = "Clear the selected hotbar slot (press U anytime for your Spellbook)."
	_clear_slot_button.pressed.connect(func() -> void: _on_clear_slot(_selected_slot))
	hk_row.add_child(_clear_slot_button)

	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 14)
	_status_label.add_theme_color_override("font_color", INK)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_status_label)


func open_panel() -> void:
	show()
	PointerGate.release()
	var state := _tree_state()
	var ranks: Dictionary = state.ranks
	var granted: Dictionary = state.granted
	var bonuses: Dictionary = state.bonuses
	if _canvas != null:
		_canvas.rebuild_visibility(ranks, granted, bonuses)
		if _selected_id.is_empty() or LecternTree.visibility_state(_selected_id, ranks, granted, bonuses) == "hidden":
			_selected_id = ""
			for id: String in LecternTree.NODES:
				if LecternTree.is_discovered(id, ranks, granted, bonuses):
					_selected_id = id
					break
		_canvas.fit_discovered()
	refresh()


func _select_node(id: String) -> void:
	var state := _tree_state()
	var vis := LecternTree.visibility_state(id, state.ranks, state.granted, state.bonuses)
	if vis == "hidden":
		return
	_selected_id = id
	if _canvas != null:
		_canvas.queue_redraw()
	refresh()


func _select_slot(slot_key: String) -> void:
	_selected_slot = slot_key
	refresh()


func _run_player():
	if not is_instance_valid(director):
		return null
	return director.players.get(int(director.local_peer()))


func _tree_state() -> Dictionary:
	var run = _run_player()
	var ranks: Dictionary = run.lectern_ranks if is_instance_valid(run) else {}
	var worn: Dictionary = run.worn_all() if is_instance_valid(run) else {}
	var granted: Dictionary = run._granted_skills() if is_instance_valid(run) else GearStats.granted_skills(worn)
	var bonuses: Dictionary = GearStats.skill_bonuses(worn)
	if is_instance_valid(run) and run.engine != null:
		bonuses["all_skills"] = int(round(float(run.engine.stat("all_skills"))))
	var earned_sp := int(run.skill_points_earned) if is_instance_valid(run) else 0
	var gear_sp := int(run.gear_skill_points()) if is_instance_valid(run) else 0
	var spent_sp := int(run.spent_skill_points()) if is_instance_valid(run) else 0
	var avail_sp := int(run.available_skill_points()) if is_instance_valid(run) else 0
	var debt_sp := int(run.skill_point_debt()) if is_instance_valid(run) else 0
	var bias: Dictionary = run.practice_bias if is_instance_valid(run) else {}
	var bound_slots := {}
	var body = run.body if is_instance_valid(run) else null
	if is_instance_valid(body) and body.has_method("skill_for_slot"):
		for slot_key: String in LecternTree.HOTKEYS:
			var bound := str(body.skill_for_slot(slot_key))
			if not bound.is_empty() and not bound_slots.has(bound):
				bound_slots[bound] = str(LecternTree.HOTKEY_LABELS[slot_key])
	return {
		"run": run, "ranks": ranks, "granted": granted, "bonuses": bonuses,
		"practice_bias": bias,
		"bound_slots": bound_slots,
		"earned_sp": earned_sp, "gear_sp": gear_sp, "spent_sp": spent_sp,
		"avail_sp": avail_sp, "debt_sp": debt_sp,
	}


func refresh() -> void:
	if not visible or not is_instance_valid(director):
		return
	var state := _tree_state()
	var run = state.run
	var ranks: Dictionary = state.ranks
	var granted: Dictionary = state.granted
	var bonuses: Dictionary = state.bonuses
	var avail_sp := int(state.avail_sp)
	var earned_sp := int(state.earned_sp)
	var gear_sp := int(state.gear_sp)
	var spent_sp := int(state.spent_sp)
	var debt_sp := int(state.debt_sp)
	var disc_n := LecternTree.discovered_count(ranks, granted, bonuses)

	_title_label.text = "YOUR SKILL TREE  ·  %d SP" % avail_sp
	_sp_breakdown_label.text = "Earned +%d  ·  Spent %d  ·  %d/%d uncovered" % [
		earned_sp, spent_sp, disc_n, LecternTree.node_count()]

	if _canvas != null:
		_canvas.rebuild_visibility(ranks, granted, bonuses)

	_rebuild_inspector(ranks, granted, bonuses, avail_sp, state.get("practice_bias", {}))

	var body = run.body if is_instance_valid(run) else null
	var selected_bound := ""
	for slot_key: String in LecternTree.HOTKEYS:
		var sbtn: Button = _slot_buttons[slot_key]
		var bound := str(body.skill_for_slot(slot_key)) if (is_instance_valid(body) and body.has_method("skill_for_slot")) else ""
		if slot_key == _selected_slot:
			selected_bound = bound
		var lbl := str(LecternTree.HOTKEY_LABELS[slot_key])
		sbtn.text = "[%s]\n%s" % [lbl, bound.replace("_", " ").capitalize() if not bound.is_empty() else "— Empty —"]
		sbtn.modulate = Color(1.0, 0.92, 0.60) if slot_key == _selected_slot else Color(0.84, 0.84, 0.88)
	if _clear_slot_button != null:
		_clear_slot_button.text = "CLEAR\n[%s]" % str(LecternTree.HOTKEY_LABELS[_selected_slot])
		_clear_slot_button.disabled = selected_bound.is_empty()
	if _status_label != null and _status_label.text.is_empty():
		_status_label.text = "Drag to pan · Wheel to zoom · +1 SP/chest (+2 on bosses), buy SP at Peddler (100g, doubles), or equip +SP gear."


func _rebuild_inspector(ranks: Dictionary, granted: Dictionary, bonuses: Dictionary, avail_sp: int, practice_bias: Dictionary = {}) -> void:
	for child in _inspector_box.get_children():
		_inspector_box.remove_child(child)
		child.queue_free()

	if _selected_id.is_empty() or not LecternTree.NODES.has(_selected_id):
		var head := Label.new()
		head.text = "SHROUDED TREE"
		head.add_theme_font_override("font", Ledger.FONT_DISPLAY)
		head.add_theme_font_size_override("font_size", 24)
		head.add_theme_color_override("font_color", BRASS)
		_inspector_box.add_child(head)
		var blurb := Label.new()
		blurb.text = "Clear floors to open Skill Chests (+1 SP/chest; Floor 1 guarantees an active skill). Boss levels drop 2 Skill Chests (+2 SP, including a Boss Ascension Box pushing you into higher tiers).\n\n• Weapon Direction: Staff biases caster trees, Sword biases melee, Bow biases marksman\n• Peddler: Buy extra Skill Points (starts at 100g, doubles each purchase)\n• Attunement: Favor or suppress any practice\n\nSpend banked SP from chests, Peddler purchases, or +SP gear on any discovered node here."
		blurb.add_theme_font_size_override("font_size", 14)
		blurb.add_theme_color_override("font_color", INK)
		blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_inspector_box.add_child(blurb)
		return

	var id := _selected_id
	var vis := LecternTree.visibility_state(id, ranks, granted, bonuses)
	var node: Dictionary = LecternTree.NODES[id]
	var is_combo := LecternTree.is_combo_node(id)

	if vis == "hidden":
		return

	if vis == "frontier":
		# ZERO leakage of name, icon, stats, or description!
		var qhead := Label.new()
		qhead.text = "COMBO MYSTERY" if is_combo else "UNEXPLORED NODE"
		qhead.add_theme_font_override("font", Ledger.FONT_DISPLAY)
		qhead.add_theme_font_size_override("font_size", 24)
		qhead.add_theme_color_override("font_color", COMBO_CYAN if is_combo else FOG_TEXT)
		_inspector_box.add_child(qhead)
		_inspector_box.add_child(HSeparator.new())
		var qdesc := Label.new()
		qdesc.text = "This node lies shrouded in fog.\n\nUncover new paths through End-of-Level Skill Chests and Boss Ascension Boxes. Unexplored nodes cannot be unlocked directly."
		qdesc.add_theme_font_size_override("font_size", 14)
		qdesc.add_theme_color_override("font_color", MUTED)
		qdesc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_inspector_box.add_child(qdesc)
		var prereqs: Dictionary = node.prereqs
		var met_count := 0
		for req_id: String in prereqs:
			var rnode: Dictionary = LecternTree.NODES[req_id]
			var rsk := str(rnode.get("skill", req_id))
			var have := int(ranks.get(req_id, 0)) + int(granted.get(rsk, 0)) + int(bonuses.get(rsk, 0))
			if have >= int(prereqs[req_id]):
				met_count += 1
		var lock_lbl := Label.new()
		lock_lbl.text = "LINKS READY: %d / %d" % [met_count, prereqs.size()]
		lock_lbl.add_theme_font_size_override("font_size", 13)
		lock_lbl.add_theme_color_override("font_color", OK_GREEN if met_count >= prereqs.size() else FOG_TEXT)
		_inspector_box.add_child(lock_lbl)
		return

	var shape := str(node.get("shape", "minor"))
	var branch := str(node.branch)
	var accent: Color = KEYSTONE_GOLD if shape == "keystone" else (COMBO_CYAN if is_combo else LecternTree.BRANCH_COLORS.get(branch, BRASS))
	var is_skill := str(node.kind) == "skill"
	var sk := str(node.get("skill", ""))
	var rank := int(ranks.get(id, 0))
	var max_rank := int(node.max_rank)
	var eff := LecternTree.effective_skill_rank(sk, ranks, granted, bonuses) if is_skill else rank
	var g_bonus := eff - rank if is_skill else 0

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	_inspector_box.add_child(top)
	var tex := TreeNodeIcons.icon(id)
	if tex != null:
		var icon := TextureRect.new()
		icon.texture = tex
		icon.custom_minimum_size = Vector2(48, 48)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		top.add_child(icon)
	var title_col := VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title_col)
	var title := Label.new()
	title.text = str(node.name)
	title.add_theme_font_override("font", Ledger.FONT_DISPLAY)
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", accent.lightened(0.18))
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_col.add_child(title)
	var badge := Label.new()
	var s_lbl: String = str({"minor": "MINOR PASSIVE", "notable": "NOTABLE", "skill": "ACTIVE SKILL", "keystone": "KEYSTONE"}.get(shape, "NODE"))
	var combo_tag := "  ·  COMBO" if is_combo else ""
	badge.text = "%s%s  ·  %s  ·  T%d" % [s_lbl, combo_tag, str(LecternTree.BRANCH_LABELS[branch]), int(node.tier)]
	badge.add_theme_font_size_override("font_size", 12)
	badge.add_theme_color_override("font_color", COMBO_CYAN if is_combo else MUTED)
	badge.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_col.add_child(badge)

	_inspector_box.add_child(HSeparator.new())

	var r_lbl := Label.new()
	var is_prereq_view := vis == "prereq"
	var p_for: Array = LecternTree.item_prereq_chain(ranks, granted, bonuses).get(id, [])
	if is_prereq_view:
		r_lbl.text = "RANK  0 / %d   ·   PREREQ FOR %s" % [max_rank, ", ".join(p_for)]
		r_lbl.add_theme_color_override("font_color", BRASS.lightened(0.18))
	else:
		r_lbl.text = "RANK  %d / %d" % [rank, max_rank] + ("   (+%d weapon/gear)" % g_bonus if g_bonus > 0 else "")
		r_lbl.add_theme_color_override("font_color", OK_GREEN if (rank > 0 or g_bonus > 0) else INK)
	r_lbl.add_theme_font_size_override("font_size", 15)
	r_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspector_box.add_child(r_lbl)

	var desc := Label.new()
	desc.text = str(node.text)
	desc.add_theme_font_size_override("font_size", 14)
	desc.add_theme_color_override("font_color", INK)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspector_box.add_child(desc)

	var next_lines := LecternTree.rank_bonus_summary(id, rank, ranks, practice_bias)
	if not next_lines.is_empty() and rank < max_rank:
		var bonus_lbl := Label.new()
		bonus_lbl.text = ("%s\n• %s" % ["NEXT RANK:" if rank > 0 else "RANK 1 BONUS:", "\n• ".join(next_lines)])
		bonus_lbl.add_theme_font_size_override("font_size", 13)
		bonus_lbl.add_theme_color_override("font_color", OK_GREEN.lightened(0.12))
		bonus_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_inspector_box.add_child(bonus_lbl)

	if is_prereq_view:
		var boost_lbl := Label.new()
		boost_lbl.text = "Unfogged because your equipped item grants a skill past this node. Skill Chests now have 5× boosted odds to offer it!"
		boost_lbl.add_theme_font_size_override("font_size", 13)
		boost_lbl.add_theme_color_override("font_color", BRASS)
		boost_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_inspector_box.add_child(boost_lbl)

	if node.has("attune_practice"):
		var practice := str(node.attune_practice)
		var cur_dir := int(practice_bias.get(practice, 1)) if rank > 0 else 0
		_inspector_box.add_child(HSeparator.new())
		var att_head := Label.new()
		att_head.text = "PRACTICE ATTUNEMENT  ·  %s" % LecternTree.practice_bias_label(practice, ranks, practice_bias)
		att_head.add_theme_font_size_override("font_size", 13)
		att_head.add_theme_color_override("font_color", OK_GREEN if cur_dir > 0 else (LOCKED_RED if cur_dir < 0 else FOG_TEXT))
		att_head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_inspector_box.add_child(att_head)
		var toggle_box := VBoxContainer.new()
		toggle_box.add_theme_constant_override("separation", 4)
		_inspector_box.add_child(toggle_box)
		for opt in [[1, "▲ MORE LIKELY", OK_GREEN], [0, "— NEUTRAL", FOG_TEXT], [-1, "▼ LESS LIKELY", LOCKED_RED]]:
			var odir := int(opt[0])
			var obtn := Button.new()
			obtn.name = "Bias_%s_%d" % [practice, odir]
			obtn.text = str(opt[1]) + ("  (ACTIVE)" if (rank > 0 and cur_dir == odir) else "")
			obtn.disabled = rank <= 0
			obtn.modulate = (opt[2] as Color).lightened(0.18) if (rank > 0 and cur_dir == odir) else Color(0.84, 0.84, 0.88)
			obtn.pressed.connect(_on_set_bias.bind(practice, odir))
			toggle_box.add_child(obtn)

	# Prerequisites: reveal discovered parents; obscure unknown ones as "???"!
	var prereqs: Dictionary = node.prereqs
	if not prereqs.is_empty():
		_inspector_box.add_child(HSeparator.new())
		var phead := Label.new()
		phead.text = "LINKED PREREQUISITES"
		phead.add_theme_font_size_override("font_size", 12)
		phead.add_theme_color_override("font_color", MUTED)
		_inspector_box.add_child(phead)
		for req_id: String in prereqs:
			var req_node: Dictionary = LecternTree.NODES[req_id]
			var need := int(prereqs[req_id])
			var req_sk := str(req_node.get("skill", req_id))
			var have := int(ranks.get(req_id, 0)) + int(granted.get(req_sk, 0)) + int(bonuses.get(req_sk, 0))
			var met := have >= need
			var req_disc := LecternTree.is_unfogged(req_id, ranks, granted, bonuses)
			var pbtn := Button.new()
			pbtn.text = "%s  %s  (%d/%d)" % ["✓" if met else "✕", str(req_node.name) if req_disc else "???", have, need]
			pbtn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			pbtn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			pbtn.modulate = OK_GREEN if met else LOCKED_RED
			pbtn.disabled = not req_disc
			if req_disc:
				pbtn.pressed.connect(_select_node.bind(req_id))
			_inspector_box.add_child(pbtn)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_inspector_box.add_child(spacer)

	# Rank up using Skill Points ONLY (never gold, never undiscovered nodes!)
	var buy_btn := Button.new()
	buy_btn.name = "SpendSP_" + id
	buy_btn.custom_minimum_size.y = 42
	buy_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if is_prereq_view:
		buy_btn.text = "ROLL IN SKILL CHEST (5× ODDS)"
		buy_btn.disabled = true
	elif rank >= max_rank:
		buy_btn.text = "MAXED"
		buy_btn.disabled = true
	elif avail_sp < 1:
		buy_btn.text = "NEED 1 SKILL POINT"
		buy_btn.disabled = true
	else:
		buy_btn.text = "RANK UP  ·  1 SP"
		buy_btn.disabled = false
		buy_btn.theme_type_variation = &"PrimaryButton"
	buy_btn.pressed.connect(_on_buy.bind(id))
	_inspector_box.add_child(buy_btn)

	if is_skill and eff > 0:
		var bind_btn := Button.new()
		bind_btn.name = "Bind_" + id
		bind_btn.text = "BIND TO [%s]" % str(LecternTree.HOTKEY_LABELS[_selected_slot])
		bind_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		bind_btn.pressed.connect(_on_bind.bind(sk))
		_inspector_box.add_child(bind_btn)

	var perm_lbl := Label.new()
	perm_lbl.text = "Skill choices are permanent for this run."
	perm_lbl.add_theme_font_size_override("font_size", 11)
	perm_lbl.add_theme_color_override("font_color", MUTED)
	perm_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_inspector_box.add_child(perm_lbl)


func _on_buy(node_id: String) -> void:
	if not is_instance_valid(director):
		return
	var res: Dictionary = director.lectern_buy(int(director.local_peer()), node_id)
	_status_label.text = str(res.get("message", ""))
	refresh()


func _on_bind(skill_id: String) -> void:
	if not is_instance_valid(director):
		return
	var res: Dictionary = director.lectern_bind(int(director.local_peer()), _selected_slot, skill_id)
	_status_label.text = str(res.get("message", ""))
	refresh()


func _on_set_bias(practice: String, dir: int) -> void:
	if not is_instance_valid(director):
		return
	var res: Dictionary = director.set_practice_bias(int(director.local_peer()), practice, dir)
	_status_label.text = str(res.get("message", ""))
	refresh()


func _on_clear_slot(slot_key: String) -> void:
	if not is_instance_valid(director):
		return
	var res: Dictionary = director.lectern_bind(int(director.local_peer()), slot_key, "")
	_status_label.text = str(res.get("message", ""))
	refresh()


func _on_slot_gui_input(event: InputEvent, slot_key: String) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			_on_clear_slot(slot_key)
			(_slot_buttons[slot_key] as Control).accept_event()
