class_name VendorMenu
extends Control
## A market keeper's medicine board. Purchases use the shared purse and supplies.

signal changed
signal purchased(item_id: String)

const State = preload("res://scripts/player_state.gd")
const LedgerFrameScript = preload("res://scripts/ui/ledger_frame.gd")
const LedgerThemeScript = preload("res://scripts/ui/ledger_theme.gd")
const ItemHover = preload("res://scripts/warband/item_hover.gd")

const INK := LedgerThemeScript.INK
const MUTED := LedgerThemeScript.INK_MUTED

const PANEL_SIZE := Vector2(640, 620)

var _warband = null
var _town
var _vendor_index := 0
var _open := false
var _built := false

var _keeper: Label
var _line: Label
## What the band is carrying of each medicine, under the keeper's line: the count
## a press of BUY raises and a bandage spends.
var _pack: Label
var _purse: Label
var _status: Label
var _stock_list: VBoxContainer

func _ready() -> void:
	if not _built:
		_build()
	# A panel configured before it entered the tree was built without a viewport
	# rect; fixing the anchors here keeps the screen-sized overlay honest either way.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = _open

## Point this one panel at a keeper seat. Safe before or after the node enters
## the tree; the board is rebuilt because the stock is the keeper's, not the
## panel's.
func configure(town, vendor_index: int) -> void:
	_town = town
	_warband = town.warband
	if State.VENDORS.is_empty():
		_vendor_index = 0
	else:
		_vendor_index = clampi(vendor_index, 0, State.VENDORS.size() - 1)
	if not _built:
		_build()
	_apply_keeper()
	refresh()

func open() -> void:
	if not _built:
		_build()
	_open = true
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_apply_keeper()
	refresh()

func close() -> void:
	_open = false
	visible = false

func is_open() -> bool:
	return _open

func vendor_index() -> int:
	return _vendor_index

func keeper_name() -> String:
	return str(_vendor().get("name", "Keeper"))

func keeper_tag() -> String:
	return str(_vendor().get("tag", "KEEPER"))

func keeper_line() -> String:
	return str(_vendor().get("line", ""))

func status_text() -> String:
	return str(_status.text) if _status != null else ""

## The band's medicine as one line, drawn under the keeper's own.
func pack_line() -> String:
	var bandages := int(_warband.supply_count("bandage")) if _warband != null else 0
	var potions := int(_warband.supply_count("potion")) if _warband != null else 0
	return "SHARED MEDICINE  ·  BANDAGES %d  ·  POTIONS %d" % [bandages, potions]

## The keeper's stock, filtered to ids this build actually carries at a price.
## Rows: `{item_id, name, category, price, affordable, bundle}`. `price` is what
## the BUY button costs for one visit to the shelf: a piece sold by the bunch
## (ammunition) lists the bunch, because that is what the coin buys.
func stock_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if _warband == null or State.VENDORS.is_empty():
		return rows
	var gold: int = _warband.gold()
	var stock: Array = _vendor().get("stock", [])
	for entry in stock:
		var item_id := str(entry)
		var item: Dictionary = State.ITEMS.get(item_id, {})
		if item.is_empty() or not item.has("supply"):
			continue
		var price := int(item.get("price", 0))
		if price <= 0:
			continue
		var bundle := State.item_bundle(item_id)
		var cost := price * bundle
		rows.append({
			"item_id": item_id,
			"name": str(item.get("name", item_id)),
			"category": str(item.get("category", "")),
			"price": cost,
			"affordable": gold >= cost,
			"bundle": bundle,
		})
	return rows

## Buy one piece of this keeper's stock. Refused before the purse is touched when
## the piece is not actually on the board, so a caller can never buy the whole
## catalogue through a keeper who does not carry it.
func buy(item_id: String) -> Dictionary:
	if _warband == null:
		return {"ok": false, "message": "The keeper is not here.", "item_id": item_id, "cost": 0}
	var result: Dictionary = _town.buy_medicine(_town.VENDOR_SERVICES[_vendor_index], item_id)
	show_result(item_id, result)
	return result

func show_result(item_id: String, result: Dictionary) -> void:
	_set_status(str(result.get("message", "")))
	refresh()
	if result.ok:
		purchased.emit(item_id)

func refresh() -> void:
	if not _built:
		return
	_purse.text = "%d G" % (_warband.gold() if _warband != null else 0)
	_pack.text = pack_line()
	_fill_lists()
	changed.emit()

# --- construction ----------------------------------------------------------

func _vendor() -> Dictionary:
	if State.VENDORS.is_empty():
		return {}
	return State.VENDORS[_vendor_index] as Dictionary

func _apply_keeper() -> void:
	if not _built:
		return
	_keeper.text = keeper_name()
	_line.text = "%s  ·  %s" % [keeper_tag(), keeper_line()]

func _set_status(text: String) -> void:
	if _status != null and not text.is_empty():
		_status.text = text

func _build() -> void:
	if _built:
		return
	_built = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = LedgerThemeScript.get_theme()

	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.015, 0.01, 0.55)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var frame = LedgerFrameScript.new()
	frame.name = "Frame"
	frame.configure("The Keepers", "coin")
	frame.set_anchors_preset(Control.PRESET_CENTER)
	frame.offset_left = -PANEL_SIZE.x * 0.5
	frame.offset_right = PANEL_SIZE.x * 0.5
	frame.offset_top = -PANEL_SIZE.y * 0.5
	frame.offset_bottom = PANEL_SIZE.y * 0.5
	add_child(frame)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.body.add_child(column)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	column.add_child(head)
	_keeper = _label(head, "", 22, INK)
	_keeper.add_theme_font_override("font", LedgerThemeScript.FONT_DISPLAY)
	_keeper.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_purse = _label(head, "", 22, INK)
	_purse.add_theme_font_override("font", LedgerThemeScript.FONT_DISPLAY)
	_purse.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_line = _label(column, "", 13, MUTED)
	_line.add_theme_font_override("font", LedgerThemeScript.FONT_ITALIC)
	_pack = _label(column, "", 12, MUTED)

	_stock_list = _column(column, "MEDICINE  ·  BUY")

	_status = _label(column, "", 12, LedgerThemeScript.TEAL)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(0, 34)

	_apply_keeper()

func _column(parent: Node, heading: String) -> VBoxContainer:
	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", 4)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(side)
	_label(side, heading, 10, MUTED)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 300)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side.add_child(scroll)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 2)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	return list

func _label(parent: Node, text: String, font_size: int, color: Color) -> Label:
	var result := Label.new()
	result.text = text
	result.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	result.add_theme_font_size_override("font_size", font_size)
	result.add_theme_color_override("font_color", color)
	parent.add_child(result)
	return result

# --- rows ------------------------------------------------------------------

func _fill_lists() -> void:
	_clear(_stock_list)
	var stock := stock_rows()
	if stock.is_empty():
		_label(_stock_list, "The keeper holds nothing today.", 13, MUTED)
	for row in stock:
		_stock_row(row)

func _stock_row(row: Dictionary) -> void:
	var item_id := str(row["item_id"])
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	# A bunch row says how many shafts the coin buys: the price beside it is the
	# whole bunch, so "Arrow  ×10   20 G" is one purchase, not ten.
	var label := str(row["name"])
	if int(row.get("bundle", 1)) > 1:
		label = "%s  ×%d" % [label, int(row["bundle"])]
	var name_label := ItemHover.LabelRow.new()
	name_label.text = label
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.add_theme_font_size_override("font_size", 16)
	name_label.add_theme_color_override("font_color", INK)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.show_item(item_id, _warband,
		"Click BUY - the keeper asks %d G." % int(row["price"]), int(row["bundle"]))
	line.add_child(name_label)
	var price_label := _label(line, "%d G" % int(row["price"]), 14, MUTED)
	price_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	price_label.custom_minimum_size = Vector2(64, 0)
	var buy_button := Button.new()
	buy_button.text = "BUY"
	buy_button.custom_minimum_size = Vector2(74, 30)
	buy_button.add_theme_font_size_override("font_size", 11)
	buy_button.disabled = not bool(row["affordable"])
	buy_button.pressed.connect(_on_buy.bind(item_id))
	line.add_child(buy_button)
	_stock_list.add_child(line)

func _clear(list: VBoxContainer) -> void:
	if list == null:
		return
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()

func _on_buy(item_id: String) -> void:
	buy(item_id)
