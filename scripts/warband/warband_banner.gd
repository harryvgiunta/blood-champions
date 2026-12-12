extends CanvasLayer
## The strip `GameFlow` keeps on screen for a whole co-op session: the role, the
## endpoint, how many souls are on the field, and the last refusal verbatim.
##
## A guest's refusal never reaches the world HUD: the controller only publishes
## refusals it decided itself, and a guest's request is refused by the host over
## the wire, so without this strip the second player would be pressing a key that
## silently does nothing. It lives under the flow, which outlives every scene.

const LAYER := 40
const HOLD_SECONDS := 8.0
const Ledger = preload("res://scripts/ui/ledger_theme.gd")
const TEAL := Color("b5d9c9")
const WARN := Color("e2a06a")

## Session state stays readable beside the field, never over the encounter title.
var state_text := ""
## The last refusal in the router's own words. Kept after the line fades so a
## player who looked away can still read what happened.
var reason := ""

var _panel: PanelContainer
var _state_label: Label
var _reason_label: Label
var _hold := 0.0

func _ready() -> void:
	layer = LAYER
	_build()
	set_process(false)

func show_state(text: String, warn: bool = false) -> void:
	state_text = text
	if _state_label != null:
		_state_label.text = text
		_state_label.add_theme_color_override("font_color", WARN if warn else TEAL)
	_refresh_visibility()

func note_refusal(text: String) -> void:
	reason = text
	_hold = HOLD_SECONDS
	set_process(not text.is_empty())
	if _reason_label != null:
		_reason_label.text = ("Refused: " + text) if not text.is_empty() else ""
	_refresh_visibility()

## The two lines a player can read right now.
func reason_line() -> String:
	if _reason_label == null or not _reason_label.visible:
		return ""
	return _reason_label.text

func _process(delta: float) -> void:
	if _hold <= 0.0:
		return
	_hold -= delta
	if _hold <= 0.0 and _reason_label != null:
		_reason_label.text = ""
		_refresh_visibility()
		set_process(false)

func _refresh_visibility() -> void:
	if _panel == null:
		return
	var has_reason := _reason_label != null and not _reason_label.text.is_empty()
	_panel.visible = not state_text.is_empty() or has_reason
	if _reason_label != null:
		_reason_label.visible = has_reason

func _build() -> void:
	_panel = PanelContainer.new()
	_panel.name = "SessionBadge"
	_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	# Leave the bottom-right action slot clear for Throw in co-op.
	_panel.offset_left = -168
	_panel.offset_right = -168
	_panel.offset_top = -16
	_panel.offset_bottom = -16
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.055, 0.075, 0.075, 0.90)
	style.border_color = Color("a68a59")
	style.border_width_left = 2
	style.content_margin_left = 12
	style.content_margin_right = 11
	style.content_margin_top = 3
	style.content_margin_bottom = 4
	_panel.add_theme_stylebox_override("panel", style)
	_panel.visible = false
	add_child(_panel)
	var lines := VBoxContainer.new()
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lines.add_theme_constant_override("separation", 1)
	_panel.add_child(lines)
	_state_label = Label.new()
	_state_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_state_label.add_theme_font_size_override("font_size", 16)
	_state_label.add_theme_color_override("font_color", TEAL)
	_state_label.add_theme_font_override("font", Ledger.FONT_BODY)
	lines.add_child(_state_label)
	_reason_label = Label.new()
	_reason_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reason_label.add_theme_font_size_override("font_size", 16)
	_reason_label.add_theme_color_override("font_color", WARN)
	_reason_label.add_theme_font_override("font", Ledger.FONT_BODY)
	_reason_label.visible = false
	lines.add_child(_reason_label)
