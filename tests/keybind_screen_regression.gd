extends SceneTree
## GHOST OF THE WARBAND: the CONTROLS sheet, and the three windows that open it.
##
## `keybind_page.gd` is a reference plate, not a rebinding UI - the warband's keys
## live in the scenes - so what can regress is the drawing: a key that does
## something must be lit, two tiles must never sit on one another, every action
## must be reached by an arrowhead that ends on its own label, and the board must
## fit the page it is given. The second half is the wiring: the campaign's own
## menu and the settings window each open the sheet one page deep and hand Escape
## back the same way they always have.
##
## Built headless: layout is pure arithmetic on the page's own size, so none of
## this needs a renderer.

const PageScript = preload("res://scripts/ui/keybind_page.gd")
const WarbandMenuScript = preload("res://scripts/warband/warband_menu.gd")
const SettingsScript = preload("res://scripts/ui/settings_menu.gd")

## The keys the campaign actually reads. Every one of them must be washed blood:
## a controls sheet that leaves a live key as dead bone is the one lie it can tell.
const BOUND := ["W", "A", "S", "D", "SHIFT", "SPACE", "C", "F", "X", "CTRL",
	"LMB", "RMB", "WHEEL", "R", "Q", "E", "G", "K", "I", "Z", "V", "ESC"]

var checks := 0
var failures := 0


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)
		print("KEYS_FAIL  ", message)


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	await _check_board()
	await _check_menus()
	_finish()


# --- the sheet -------------------------------------------------------------

func _check_board() -> void:
	var page = PageScript.new()
	page.name = "Keys"
	page.size = Vector2(1100, 640)
	root.add_child(page)
	await process_frame
	await process_frame

	var labels: Array[String] = page.action_labels()
	check(page.leaders().any(func(line): return line.key == "R" and line.label == "USE · LATCH"),
		"R points to the interaction control")
	for wanted in ["MOVE", "SPRINT", "JUMP", "CROUCH", "SHOULDER", "ATTACK",
			"GUARD / CUT", "STAB", "OVERHEAD", "SKILLS", "STRAFE", "BANDAGE", "POTION",
			"USE · LATCH", "TAKE", "GEAR", "MENU"]:
		check(labels.has(wanted), "the sheet names %s (%s)" % [wanted, str(labels)])

	var movement := page.get_node("Movement") as Label
	var foot := page.get_node("Footnote") as Label
	var hint := movement.text.to_lower()
	check(not labels.has("COVER") and foot.text.contains("T: Skill Tree") and foot.text.contains("Skill Chests & SP"),
		"the controls sheet drops cover and names Skill Tree & Skill Chests")
	check(movement.is_visible_in_tree() and hint.contains("hold q to strafe left")
		and hint.contains("hold e to strafe right"), "the sheet teaches both held directions")
	check(hint.contains("hold q or e and press shift + space to dive"),
		"the dive needs a held direction as well as the roll chord")
	check(foot.is_visible_in_tree() and foot.text.contains("Space: jump")
		and foot.text.contains("Shift + Space: roll"), "ordinary jump and roll remain visible")
	check(not (" ".join(labels) + hint + foot.text).to_lower().contains("sidestep"),
		"the sheet does not advertise a retired move")

	# Every bound key is lit, and nothing that is dead is.
	var lit: Array[String] = page.lit_keys()
	for token in BOUND:
		check(lit.has(token), "%s is one of the lit keys (%s)" % [token, str(lit)])
	for unbound in ["T", "TAB", "F1", "F5", "[", "]", "B", "1", "5", "9", "0"]:
		check(not lit.has(unbound), "%s must not advertise a removed control" % unbound)

	_check_layout(page)

	# No tile sits on another, and none leaves the board it is drawn on.
	var tokens: Array = []
	for token in ["ESC", "F1", "F12", "TAB", "Q", "W", "E", "A", "S", "D", "G",
			"C", "SPACE", "SHIFT", "SHIFT_R", "LMB", "RMB", "WHEEL", "BACKSPACE"]:
		var tile: Control = page.key_tile(token)
		check(tile != null, "%s has a tile" % token)
		if tile != null:
			tokens.append([token, tile])
	for i in tokens.size():
		for j in range(i + 1, tokens.size()):
			var a: Control = tokens[i][1]
			var b: Control = tokens[j][1]
			var overlap := Rect2(a.position, a.size).intersects(Rect2(b.position, b.size))
			check(not overlap, "%s and %s do not overlap (%s / %s)"
				% [tokens[i][0], tokens[j][0], str(a.position), str(b.position)])
	var board: Vector2 = page.board_size()
	check(board.x > 0.0 and board.y > 0.0, "the board has a size (%s)" % str(board))

	# A small page shrinks the board instead of piling labels on keys.
	page.size = Vector2(700, 480)
	await process_frame
	await process_frame
	var small: Vector2 = page.board_size()
	check(small.x < board.x, "a smaller page scales the board down (%s < %s)"
		% [str(small), str(board)])
	_check_layout(page)
	page.size = page.custom_minimum_size
	await process_frame
	_check_layout(page)

	page.queue_free()
	await process_frame


func _check_layout(page: PageScript) -> void:
	var bounds := Rect2(Vector2.ZERO, page.size).grow(0.5)
	var board := page.get_node("Board") as Control
	var plate := Rect2(board.position, board.size * board.scale).grow(-0.5)
	check(bounds.encloses(plate), "keyboard and mouse fit on the page at %s" % page.size)
	var labels: Array[Label] = []
	for child in page.get_children():
		if not child is Label:
			continue
		var rect: Rect2 = child.get_rect()
		check(bounds.encloses(rect) and not rect.intersects(plate),
			"%s fits clear of the board at %s (%s)" % [child.text, page.size, rect])
		for other in labels:
			check(not rect.intersects(other.get_rect()), "%s and %s have room at %s"
				% [child.text, other.text, page.size])
		labels.append(child)

	var strafe := {}
	var skills := {}
	var leaders := page.leaders()
	check(leaders.size() == page.arrow_count(), "every drawn thread is listed")
	for run in leaders:
		var label := String(run["label"])
		var rect := page.action_rect(label)
		var tip: Vector2 = run["tip"]
		check(rect.has_area() and rect.grow(0.5).has_point(tip),
			"%s's arrow ends on its label at %s (%s vs %s)" % [label, page.size, tip, rect])
		if label == "STRAFE":
			strafe[run["key"]] = tip
		if label == "SKILLS":
			skills[run["key"]] = tip
	check(skills.has("F") and skills.has("G") and skills.F != skills.G,
		"F and G have distinct arrows to SKILLS at %s" % page.size)
	check(strafe.has("Q") and strafe.has("E") and strafe["Q"] != strafe["E"],
		"Q and E have distinct arrows to STRAFE at %s" % page.size)


# --- the two windows -------------------------------------------------------

func _check_menus() -> void:
	# The campaign's own menu: the same sheet, the same one-page rule.
	var band = WarbandMenuScript.new()
	band.name = "WarbandMenu"
	root.add_child(band)
	await process_frame
	band.open()
	check(band.keys_button != null, "the campaign menu has a KEYS row")
	band.show_page("keys")
	check(band.page() == "keys", "and the sheet is a page of it (%s)" % band.page())
	check(band.keys_page != null and band.keys_page.is_inside_tree(),
		"with the board in the tree")
	check(band.back() and band.page() == "menu", "Escape walks back to the rows")
	band.close()
	band.queue_free()
	await process_frame

	# The settings window, the title's door to it.
	var settings = SettingsScript.new()
	settings.name = "Settings"
	root.add_child(settings)
	await process_frame
	settings.open()
	check(settings.keys_button != null, "settings has a KEYS row")
	settings.show_page("keys")
	check(settings.page() == "keys", "the sheet is a page of settings (%s)" % settings.page())
	var wide: float = 0.0
	if settings.has_node("SettingsRoot/SettingsFrame"):
		wide = settings.get_node("SettingsRoot/SettingsFrame").size.x
	check(wide > SettingsScript.PANEL_SIZE.x + 1.0,
		"the settings window grows for the sheet (%d)" % int(wide))
	settings.show_page("root")
	check(settings.page() == "root", "and comes back to the index")
	settings.close()
	settings.queue_free()
	await process_frame


func _finish() -> void:
	print("KEYBIND_SCREEN_REGRESSION checks=", checks, " failures=", failures)
	quit(0 if failures == 0 else 1)
