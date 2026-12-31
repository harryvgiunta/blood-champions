class_name TreeNodeIcons
extends RefCounted
## Bespoke procedural 96x96 SVG enamel icons for ALL 173 unified skill tree nodes.
## - Active skill nodes reuse SkillIcons plates (and render unframed emblems inside
##   keystones when needed).
## - Every passive, notable, combo, attunement, and keystone node has its own
##   distinct hand-authored SVG miniature, rendered in two cached styles:
##     1) `icon(node_id)`   -> framed 96x96 enamel plate (Skill Chest cards, Inspector, Skill squares)
##     2) `emblem(node_id)` -> transparent-background 96x96 emblem (Tree Canvas circles, diamonds, stars)

const LecternTree = preload("res://scripts/roguelite/lectern_tree.gd")
const SkillIcons = preload("res://scripts/skills/skill_icons.gd")

static var _plate_cache: Dictionary[String, Texture2D] = {}
static var _emblem_cache: Dictionary[String, Texture2D] = {}


static func icon(node_id: String) -> Texture2D:
	if _plate_cache.has(node_id):
		return _plate_cache[node_id]
	if not LecternTree.NODES.has(node_id):
		return SkillIcons.icon(node_id)
	var node: Dictionary = LecternTree.NODES[node_id]
	if str(node.get("kind", "")) == "skill":
		var sk := str(node.get("skill", node_id))
		var sk_tex := SkillIcons.icon(sk)
		if sk_tex != null:
			_plate_cache[node_id] = sk_tex
			return sk_tex
	var subject := _node_figure(node_id)
	if subject.is_empty():
		return null
	var branch := str(node.get("branch", "vitality"))
	var shape := str(node.get("shape", "minor"))
	var is_combo := LecternTree.is_combo_node(node_id)
	var tint: Color = LecternTree.BRANCH_COLORS.get(branch, Color("d9b366"))
	var svg := ""
	if shape == "keystone":
		svg = PLATE_KEYSTONE % [tint.darkened(0.46).to_html(false), tint.lightened(0.18).to_html(false), subject]
	elif is_combo:
		svg = PLATE_COMBO % [tint.darkened(0.48).to_html(false), tint.to_html(false), subject]
	else:
		svg = PLATE_REGULAR % [tint.darkened(0.45).to_html(false), tint.to_html(false), subject]
	var tex := _rasterize(svg, node_id)
	if tex != null:
		_plate_cache[node_id] = tex
	return tex


static func emblem(node_id: String) -> Texture2D:
	if _emblem_cache.has(node_id):
		return _emblem_cache[node_id]
	if not LecternTree.NODES.has(node_id):
		return null
	var node: Dictionary = LecternTree.NODES[node_id]
	var subject := ""
	if str(node.get("kind", "")) == "skill":
		var sk := str(node.get("skill", node_id))
		subject = SkillIcons._figure(sk)
	else:
		subject = _node_figure(node_id)
	if subject.is_empty():
		return null
	var svg := EMBLEM_SVG % [subject]
	var tex := _rasterize(svg, node_id + ":emblem")
	if tex != null:
		_emblem_cache[node_id] = tex
	return tex


static func _rasterize(svg: String, label: String) -> Texture2D:
	var image := Image.new()
	if image.load_svg_from_string(svg, 2.0) != OK:
		push_error("TreeNodeIcons: cannot rasterize SVG for " + label)
		return null
	image.fix_alpha_edges()
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


const SHARED_DEFS := """
 <linearGradient id="steel" x2="0.3" y2="1"><stop stop-color="#fffce5"/><stop offset="0.45" stop-color="#d3faff"/><stop offset="1" stop-color="#699bc7"/></linearGradient>
 <linearGradient id="gold" x2="0" y2="1"><stop stop-color="#fff6bf"/><stop offset="0.5" stop-color="#ffc65f"/><stop offset="1" stop-color="#c6632a"/></linearGradient>
 <linearGradient id="fire" x2="0" y2="1"><stop stop-color="#ce2437"/><stop offset="0.45" stop-color="#ff5419"/><stop offset="1" stop-color="#ffcf33"/></linearGradient>
 <linearGradient id="bone" x2="0.3" y2="1"><stop stop-color="#fffef1"/><stop offset="0.6" stop-color="#efdbac"/><stop offset="1" stop-color="#998477"/></linearGradient>
 <linearGradient id="spirit" x2="0" y2="1"><stop stop-color="#dffff0"/><stop offset="0.4" stop-color="#48efbf"/><stop offset="1" stop-color="#197285"/></linearGradient>
 <linearGradient id="crimson" x2="0" y2="1"><stop stop-color="#ff9fb0"/><stop offset="0.45" stop-color="#e5243b"/><stop offset="1" stop-color="#6e0c22"/></linearGradient>
 <linearGradient id="void" x2="0" y2="1"><stop stop-color="#f2b8ff"/><stop offset="0.48" stop-color="#a24dff"/><stop offset="1" stop-color="#2c1054"/></linearGradient>
 <linearGradient id="emerald" x2="0" y2="1"><stop stop-color="#dcffeb"/><stop offset="0.45" stop-color="#3de08e"/><stop offset="1" stop-color="#0f543d"/></linearGradient>
 <linearGradient id="cyan" x2="0" y2="1"><stop stop-color="#e6fcff"/><stop offset="0.45" stop-color="#47d7ff"/><stop offset="1" stop-color="#124e78"/></linearGradient>
 <linearGradient id="bronze" x2="0.2" y2="1"><stop stop-color="#ffe0a6"/><stop offset="0.5" stop-color="#cc7d3d"/><stop offset="1" stop-color="#522616"/></linearGradient>
 <linearGradient id="obsidian" x2="0" y2="1"><stop stop-color="#9ba9cc"/><stop offset="0.48" stop-color="#454e6b"/><stop offset="1" stop-color="#171a26"/></linearGradient>"""

const PLATE_REGULAR := """<svg xmlns="http://www.w3.org/2000/svg" width="96" height="96" viewBox="0 0 96 96">
<defs>
 <radialGradient id="well"><stop stop-color="#%s"/><stop offset="1" stop-color="#0b1019"/></radialGradient>""" + SHARED_DEFS + """
</defs>
<path fill="url(#well)" stroke="#070c13" stroke-width="3" d="M10 2H86L94 10V86L86 94H10L2 86V10Z"/>
<path fill="none" stroke="#%s" stroke-opacity="0.62" stroke-width="2" d="M13 4H83L92 13V83L83 92H13L4 83V13Z"/>
<g stroke-linejoin="round" stroke-linecap="round">%s</g>
<path fill="url(#gold)" d="M3 19V10L10 3H19Q7 7 3 19M77 3H86L93 10V19Q89 7 77 3M93 77V86L86 93H77Q89 89 93 77M19 93H10L3 86V77Q7 89 19 93"/>
</svg>"""

const PLATE_COMBO := """<svg xmlns="http://www.w3.org/2000/svg" width="96" height="96" viewBox="0 0 96 96">
<defs>
 <radialGradient id="well"><stop stop-color="#%s"/><stop offset="0.6" stop-color="#0d2538"/><stop offset="1" stop-color="#080c16"/></radialGradient>""" + SHARED_DEFS + """
</defs>
<path fill="url(#well)" stroke="#070c13" stroke-width="3" d="M12 2H84L94 12V84L84 94H12L2 84V12Z"/>
<path fill="none" stroke="#6cecff" stroke-opacity="0.82" stroke-width="2.4" d="M14 5H82L91 14V82L82 91H14L5 82V14Z"/>
<path fill="none" stroke="#%s" stroke-opacity="0.48" stroke-width="1.4" d="M17 9H79L87 17V79L79 87H17L9 79V17Z"/>
<g stroke-linejoin="round" stroke-linecap="round">%s</g>
<path fill="#73f0ff" d="M8 2L14 8L8 14L2 8ZM88 2L94 8L88 14L82 8ZM88 82L94 88L88 94L82 88ZM8 82L14 88L8 94L2 88Z"/>
</svg>"""

const PLATE_KEYSTONE := """<svg xmlns="http://www.w3.org/2000/svg" width="96" height="96" viewBox="0 0 96 96">
<defs>
 <radialGradient id="well"><stop stop-color="#%s"/><stop offset="0.65" stop-color="#1b1424"/><stop offset="1" stop-color="#09070f"/></radialGradient>""" + SHARED_DEFS + """
</defs>
<path fill="url(#well)" stroke="#070c13" stroke-width="3" d="M14 2H82L94 14V82L82 94H14L2 82V14Z"/>
<path fill="none" stroke="url(#gold)" stroke-width="3" d="M15 5H81L91 15V81L81 91H15L5 81V15Z"/>
<circle cx="48" cy="48" r="39" fill="none" stroke="#%s" stroke-opacity="0.34" stroke-width="1.6" stroke-dasharray="6 4"/>
<g stroke-linejoin="round" stroke-linecap="round">%s</g>
<path fill="url(#gold)" d="M48 1L53 9H43ZM48 95L53 87H43ZM1 48L9 43V53ZM95 48L87 43V53Z"/>
</svg>"""

const EMBLEM_SVG := """<svg xmlns="http://www.w3.org/2000/svg" width="96" height="96" viewBox="0 0 96 96">
<defs>""" + SHARED_DEFS + """
</defs>
<g stroke-linejoin="round" stroke-linecap="round">%s</g>
</svg>"""


static func _s(art: String, xf: String) -> String:
	return '<g transform="%s">%s</g>' % [xf, art]


static func _m(half: String) -> String:
	return half + _s(half, "translate(96 0) scale(-1 1)")


static func _o(art: String, count: int) -> String:
	var out := ""
	for i in count:
		out += _s(art, "rotate(%s 48 48)" % (360.0 * float(i) / float(count)))
	return out


# =============================================================================
# REUSABLE ENAMEL ART MOTIFS (centered near 0,0 unless noted)
# =============================================================================
const GLINT := '<path fill="#fffdd9" d="M0 -11L2.2 -2.2L10 0L2.2 2.2L0 11L-2.2 2.2L-10 0L-2.2 -2.2Z"/>'
const FLAME := """
<path fill="url(#fire)" stroke="#3d0e17" stroke-width="2.5" d="M0 24C-24 18 -20 -6 -9 -16L-7 -5C-8 -22 3 -34 10 -40C6 -24 16 -17 17 -4C24 -10 26 16 0 24Z"/>
<path fill="#ffea78" d="M0 20C-13 15 -11 -2 -3 -11L0 -4C3 -18 11 -16 10 -2C14 4 12 16 0 20Z"/>
<path fill="#fffef0" d="M0 16C-6 12 -5 2 1 -4C6 2 6 12 0 16Z"/>"""
const SKULL := """
<path fill="url(#bone)" stroke="#181b28" stroke-width="3" d="M-22 2C-24 -22 -14 -32 0 -32C14 -32 24 -22 22 2L17 14L14 26H-14L-17 14Z"/>
<path fill="#1a1c2a" d="M-14 -6Q-8 -13 -3 -5Q-6 4 -14 1ZM14 -6Q8 -13 3 -5Q6 4 14 1ZM0 2L4 12H-4Z"/>
<path stroke="#181b28" stroke-width="2.4" d="M-8 17V25M0 17V25M8 17V25"/>"""
const BONE := """
<path fill="url(#bone)" stroke="#1a1e2a" stroke-width="2.6" d="M-28 -5Q-36 -11 -31 -18Q-24 -22 -19 -14L19 -14Q24 -22 31 -18Q36 -11 28 -5Q36 1 31 8Q24 12 19 4L-19 4Q-24 12 -31 8Q-36 1 -28 -5Z"/>
<path fill="#fffef0" d="M-18 -9H18V-5H-18Z"/>"""
const SWORD := """
<path fill="url(#steel)" stroke="#101b30" stroke-width="2.6" d="M0 -36L8 -22L6 14H-6L-8 -22Z"/>
<path fill="#4a7099" d="M0 -32L5 -21L4 13H0Z"/>
<path fill="url(#gold)" stroke="#241620" stroke-width="2.4" d="M-16 12H16L13 19H-13ZM-4 19H4V32L0 37L-4 32Z"/>
<circle cy="34" r="4.5" fill="url(#gold)" stroke="#241620" stroke-width="2"/>"""
const DAGGER := """
<path fill="url(#steel)" stroke="#101b30" stroke-width="2.5" d="M0 -34L7 -10L4 10H-4L-7 -10Z"/>
<path fill="#4e79a0" d="M0 -30L5 -10L3 9H0Z"/>
<path fill="url(#gold)" stroke="#241620" stroke-width="2.2" d="M-11 9H11L8 14H-8ZM-3 14H3V28L0 32L-3 28Z"/>"""
const AXE := """
<path fill="url(#bronze)" stroke="#1c141c" stroke-width="2.6" d="M-3.5 -32H3.5V34H-3.5Z"/>
<path fill="url(#steel)" stroke="#101b30" stroke-width="2.6" d="M2 -25Q20 -30 28 -14Q26 6 8 10L2 2Z"/>
<path fill="#fffde8" d="M20 -21Q26 -12 22 0Q20 -10 17 -19Z"/>
<path fill="url(#gold)" d="M-5 -20H5V-8H-5Z"/>"""
const MAUL := """
<path fill="url(#bronze)" stroke="#1c141c" stroke-width="2.6" d="M-4 -20H4V35H-4Z"/>
<path fill="url(#obsidian)" stroke="#0f1524" stroke-width="3" d="M-24 -28H24L28 -14L24 0H-24L-28 -14Z"/>
<path fill="url(#steel)" d="M-20 -25H20L22 -18H-22Z"/>
<path fill="url(#gold)" d="M-6 -30H6V2H-6Z"/>"""
const SHIELD := """
<path fill="url(#steel)" stroke="#0f192b" stroke-width="3" d="M0 -32L26 -22V4C26 20 12 31 0 36C-12 31 -26 20 -26 4V-22Z"/>
<path fill="#23486b" d="M0 -25L20 -17V3C20 16 10 25 0 29C-10 25 -20 16 -20 3V-17Z"/>
<path fill="url(#gold)" d="M0 -25V29M-20 -3H20" stroke="url(#gold)" stroke-width="4"/>
<circle r="6" fill="url(#gold)" stroke="#17243a" stroke-width="2"/>"""
const ARROW := """
<path fill="url(#gold)" stroke="#241620" stroke-width="1.8" d="M-2.5 -24H2.5V22H-2.5Z"/>
<path fill="url(#steel)" stroke="#101b30" stroke-width="2.2" d="M0 -36L10 -15L0 -19L-10 -15Z"/>
<path fill="#e3faff" stroke="#182a42" stroke-width="1.8" d="M-2 12L-11 26L-2 23L2 23L11 26L2 12Z"/>"""
const BOW := """
<path fill="none" stroke="url(#gold)" stroke-width="5.5" d="M-10 -32C18 -20 18 20 -10 32"/>
<path fill="none" stroke="#fff6d4" stroke-width="2" d="M-10 -30L-10 30"/>
<path fill="url(#steel)" stroke="#122138" stroke-width="2" d="M-14 -34L-7 -28L-12 -25ZM-14 34L-7 28L-12 25Z"/>"""
const HEART := """
<path fill="url(#crimson)" stroke="#260914" stroke-width="3" d="M0 30C-18 18 -30 4 -28 -12C-26 -26 -10 -30 0 -16C10 -30 26 -26 28 -12C30 4 18 18 0 30Z"/>
<path fill="#ffd6de" d="M-18 -14C-16 -22 -8 -22 -4 -14C-10 -16 -14 -12 -16 -4Z"/>"""
const DROPLET := """
<path fill="url(#crimson)" stroke="#2b0813" stroke-width="2.6" d="M0 -28C16 -6 22 6 20 16C18 26 9 32 0 32C-9 32 -18 26 -20 16C-22 6 -16 -6 0 -28Z"/>
<path fill="#ffc7d2" d="M-9 8C-10 -1 -5 -10 -1 -16C-4 -5 -4 4 -2 12Z"/>"""
const CROWN := """
<path fill="url(#gold)" stroke="#29161a" stroke-width="2.8" d="M-28 16L-32 -16L-14 0L0 -24L14 0L32 -16L28 16Z"/>
<path fill="#ffe89e" d="M-26 10H26V16H-26Z"/>
<circle cx="0" cy="-6" r="4.5" fill="url(#crimson)" stroke="#29161a" stroke-width="1.8"/>
<circle cx="-16" cy="4" r="3.5" fill="url(#cyan)" stroke="#29161a" stroke-width="1.5"/>
<circle cx="16" cy="4" r="3.5" fill="url(#cyan)" stroke="#29161a" stroke-width="1.5"/>"""
const COIN := """
<circle r="24" fill="url(#gold)" stroke="#2e1814" stroke-width="3"/>
<circle r="18" fill="none" stroke="#fff7c8" stroke-width="2" stroke-dasharray="5 3"/>
<path fill="#fff4b8" d="M0 -12L3.5 -3.5L12 0L3.5 3.5L0 12L-3.5 3.5L-12 0L-3.5 -3.5Z"/>"""
const ANVIL := """
<path fill="url(#obsidian)" stroke="#0d111a" stroke-width="3" d="M-34 -10H26L34 -2H18L14 14L24 26H-24L-14 14L-18 0C-26 0 -32 -4 -34 -10Z"/>
<path fill="url(#steel)" d="M-30 -8H24L28 -4H-24Z"/>"""
const CHEST := """
<path fill="url(#bronze)" stroke="#1f1214" stroke-width="3" d="M-28 -14H28V22H-28Z"/>
<path fill="url(#gold)" stroke="#1f1214" stroke-width="2.6" d="M-30 -14C-28 -26 -16 -30 0 -30C16 -30 28 -26 30 -14Z"/>
<path fill="url(#gold)" stroke="#1f1214" stroke-width="2.2" d="M-28 -4H28V3H-28ZM-7 -8H7V10H-7Z"/>
<circle cy="1" r="3" fill="#24151a"/>"""
const PORTAL_ARCH := """
<path fill="url(#obsidian)" stroke="#0d0e1a" stroke-width="3" d="M-28 32V-4C-28 -24 -16 -34 0 -34C16 -34 28 -24 28 -4V32H16V-2C16 -15 9 -22 0 -22C-9 -22 -16 -15 -16 -2V32Z"/>
<path fill="url(#void)" d="M-15 30V-2C-15 -14 -9 -21 0 -21C9 -21 15 -14 15 -2V30Z"/>
<ellipse cx="0" cy="4" rx="9" ry="15" fill="none" stroke="#f5c9ff" stroke-width="2.5"/>
<ellipse cx="0" cy="4" rx="4" ry="8" fill="#fff0ff"/>"""
const TOTEM := """
<path fill="url(#obsidian)" stroke="#0b0d17" stroke-width="3" d="M-12 34L-16 -14L0 -34L16 -14L12 34Z"/>
<path fill="url(#crimson)" d="M0 -24L8 -12L0 0L-8 -12ZM-7 6H7L5 18H-5Z"/>
<path fill="#ffd966" d="M0 -18L4 -12L0 -6L-4 -12Z"/>
<path fill="url(#gold)" d="M-18 28H18V35H-18Z"/>"""
const COMPASS := """
<circle r="30" fill="none" stroke="url(#gold)" stroke-width="3.5"/>
<circle r="22" fill="none" stroke="#f2b8ff" stroke-width="1.6" stroke-dasharray="4 4"/>
<path fill="url(#gold)" stroke="#241428" stroke-width="2" d="M0 -34L7 -7L34 0L7 7L0 34L-7 7L-34 0L-7 -7Z"/>
<path fill="url(#void)" d="M0 -22L4 -4L22 0L4 4L0 22L-4 4L-22 0L-4 -4Z"/>
<circle r="5" fill="#fff7cc" stroke="#241428" stroke-width="2"/>"""
const EYE := """
<path fill="#141e33" stroke="url(#gold)" stroke-width="3" d="M-34 0C-18 -22 18 -22 34 0C18 22 -18 22 -34 0Z"/>
<circle r="13" fill="url(#cyan)" stroke="#0f2540" stroke-width="2.5"/>
<circle r="6" fill="#0d1324"/>
<circle cx="-4" cy="-4" r="3" fill="#ffffff"/>"""
const WING := """
<path fill="url(#steel)" stroke="#142642" stroke-width="2.4" d="M-26 20C-28 -10 -4 -28 28 -30C16 -12 8 -4 24 -8C10 6 2 10 16 10C0 22 -12 24 -26 20Z"/>
<path fill="#fffef0" d="M-18 12C-16 -6 0 -20 22 -24C6 -10 -4 2 -18 12Z"/>"""
const BOOT := """
<path fill="url(#bronze)" stroke="#1e1318" stroke-width="3" d="M-16 -26H8V4L26 10C30 12 30 24 22 24H-18V-26Z"/>
<path fill="url(#gold)" d="M-18 -26H10V-18H-18ZM-18 18H26V25H-18Z"/>"""
const GAUNTLET := """
<path fill="url(#steel)" stroke="#121c30" stroke-width="3" d="M-18 28L-22 0L-18 -20H-8V-26H2V-24H12V-18H20V6L14 28Z"/>
<path fill="url(#gold)" d="M-20 14H16V22H-20ZM-18 -14H18V-8H-18Z"/>
<path stroke="#121c30" stroke-width="2.4" d="M-8 -20V-4M2 -24V-4M12 -18V-4"/>"""
const HOURGLASS := """
<path fill="url(#gold)" stroke="#26161d" stroke-width="2.5" d="M-22 -30H22V-23H-22ZM-22 23H22V30H-22Z"/>
<path fill="#172840" stroke="url(#steel)" stroke-width="2.6" d="M-17 -23H17L4 0L17 23H-17L-4 0Z"/>
<path fill="url(#gold)" d="M-11 -17H11L2 -3H-2ZM-11 20L0 8L11 20Z"/>"""
const DIE := """
<rect x="-18" y="-18" width="36" height="36" rx="7" fill="url(#bone)" stroke="#1d1824" stroke-width="3"/>
<circle cx="-8" cy="-8" r="3.4" fill="#211626"/>
<circle cx="8" cy="-8" r="3.4" fill="#211626"/>
<circle cx="0" cy="0" r="3.4" fill="#c92639"/>
<circle cx="-8" cy="8" r="3.4" fill="#211626"/>
<circle cx="8" cy="8" r="3.4" fill="#211626"/>"""
const URN := """
<path fill="url(#obsidian)" stroke="#0f1522" stroke-width="3" d="M-12 -28H12L10 -18C22 -10 24 10 14 24L18 32H-18L-14 24C-24 10 -22 -10 -10 -18Z"/>
<path fill="url(#spirit)" d="M-14 -4C-4 -10 4 -10 14 -4C12 10 8 16 0 18C-8 16 -12 10 -14 -4Z"/>
<path fill="url(#gold)" d="M-14 -28H14V-22H-14Z"/>"""
const SCYTHE := """
<path fill="url(#bronze)" stroke="#1a121a" stroke-width="2.6" d="M-18 32L14 -26L20 -22L-12 36Z"/>
<path fill="url(#steel)" stroke="#111a2e" stroke-width="2.8" d="M16 -28C-4 -34 -24 -22 -30 -4C-16 -14 -2 -16 14 -14Z"/>
<path fill="#fffde8" d="M12 -26C-4 -30 -18 -20 -26 -8C-14 -18 -2 -20 10 -19Z"/>"""
const BANNER := """
<path fill="url(#gold)" stroke="#24161a" stroke-width="2.4" d="M-24 -32H-18V34H-24Z"/>
<path fill="url(#void)" stroke="#160f28" stroke-width="2.8" d="M-18 -28H24V12L3 2L-18 12Z"/>
<path fill="url(#bone)" d="M3 -20L10 -10L3 0L-4 -10Z"/>"""
const SCROLL := """
<path fill="url(#bone)" stroke="#2a1d1c" stroke-width="2.8" d="M-20 -26H20V26H-20Z"/>
<path fill="url(#gold)" stroke="#2a1d1c" stroke-width="2.4" d="M-26 -28H26V-19H-26ZM-26 19H26V28H-26Z"/>
<path stroke="#694c3e" stroke-width="2.4" d="M-12 -10H12M-12 -2H12M-12 6H6"/>
<circle cx="10" cy="11" r="6" fill="url(#crimson)" stroke="#2a1218" stroke-width="2"/>"""
const PRISM := """
<path fill="url(#cyan)" stroke="#112742" stroke-width="2.8" d="M0 -34L22 -6L14 28L0 34L-14 28L-22 -6Z"/>
<path fill="#ffffff" fill-opacity="0.55" d="M0 -32L-18 -6L0 4Z"/>
<path fill="#134e75" fill-opacity="0.45" d="M0 -32L18 -6L12 26L0 32Z"/>"""
const BOLT := """
<path fill="url(#gold)" stroke="#291616" stroke-width="2.4" d="M4 -32L-16 2H0L-8 32L18 -4H2Z"/>
<path fill="#fffde6" d="M2 -24L-10 0H2L-4 22L12 -2H1Z"/>"""
const CHAIN_LINK := """
<rect x="-8" y="-15" width="16" height="30" rx="8" fill="none" stroke="#101826" stroke-width="8"/>
<rect x="-8" y="-15" width="16" height="30" rx="8" fill="none" stroke="url(#steel)" stroke-width="4.4"/>"""


# =============================================================================
# 138 BESPOKE PASSIVE / NOTABLE / COMBO / ATTUNEMENT / KEYSTONE FIGURES
# =============================================================================
static func _node_figure(id: String) -> String:
	match id:
		# ===================== PYROMANCY (15) =====================
		"pyro_spark": # Kindling — bright fire spark & crossed tinder sticks
			return """
<path fill="url(#bronze)" stroke="#2b1214" stroke-width="2.6" d="M16 74L74 52L78 60L20 82ZM20 52L78 74L74 82L16 60Z"/>""" \
				+ _s(FLAME, "translate(48 44) scale(.78)") + _s(GLINT, "translate(30 24) scale(.75)") + _s(GLINT, "translate(68 22) scale(.85)")
		"fire_power": # Pyromancy Mastery — towering crowned flame pillar
			return '<circle cx="48" cy="52" r="32" fill="#4f121b" stroke="#ff9638" stroke-width="2.5"/>' \
				+ _s(FLAME, "translate(48 52) scale(1.18)") + _s(GLINT, "translate(48 16) scale(.9)")
		"pyro_burn": # Charred Marrow — blackened smoking bone engulfed in ember licks
			return _s(BONE, "translate(48 56) rotate(-25) scale(1.05)") \
				+ _s(FLAME, "translate(34 42) scale(.55)") + _s(FLAME, "translate(62 46) scale(.62)") + _s(GLINT, "translate(48 24) scale(.7)")
		"pyro_sear": # Scorching Brand — glowing white-hot iron brand rune
			return '<circle cx="48" cy="48" r="30" fill="none" stroke="url(#fire)" stroke-width="5"/>' \
				+ '<path fill="url(#fire)" stroke="#3d0e17" stroke-width="2.5" d="M48 14L62 48L48 82L34 48Z"/>' \
				+ '<path fill="#fff4a8" d="M48 24L56 48L48 72L40 48Z"/>' \
				+ _s(GLINT, "translate(48 48) scale(1.2)")
		"pyro_reach": # Wide Hearth — concentric expanding fire blast rings
			return '<circle cx="48" cy="48" r="36" fill="none" stroke="#ff5e1a" stroke-width="4" stroke-dasharray="10 5"/>' \
				+ '<circle cx="48" cy="48" r="24" fill="none" stroke="#ffbd3b" stroke-width="3.5"/>' \
				+ _s(FLAME, "translate(48 50) scale(.68)") \
				+ _o('<path fill="#ffe878" d="M48 6L53 16H43Z"/>', 4)
		"pyro_cinder_ward": # Ashborne Skin — fire-rimmed dark steel shield plate
			return _s(SHIELD, "translate(48 50) scale(.95)") \
				+ '<path fill="none" stroke="url(#fire)" stroke-width="4.5" d="M22 30L48 18L74 30V54C74 68 60 79 48 84C36 79 22 68 22 54Z"/>' \
				+ _s(FLAME, "translate(48 50) scale(.52)")
		"pyro_ignite_blade": # Ignited Steel — blazing sword cutting across a flame arc
			return '<path fill="url(#fire)" d="M12 68Q42 12 86 24Q54 34 22 76Z"/>' \
				+ _s(SWORD, "translate(50 50) rotate(42) scale(1.05)") + _s(FLAME, "translate(64 30) scale(.52)")
		"pyro_nova_proc": # Living Furnace — iron furnace grate glowing molten orange with radial burst
			return _o('<path fill="url(#fire)" d="M48 8L54 24H42Z"/>', 8) \
				+ '<circle cx="48" cy="48" r="22" fill="#3b111a" stroke="url(#gold)" stroke-width="4"/>' \
				+ '<path stroke="#ffcf48" stroke-width="3" d="M34 40H62M34 48H62M34 56H62M48 30V66"/>'
		"pyro_overheat": # Overheat — superheated pressure dial/thermometer bursting into fire
			return '<circle cx="48" cy="64" r="18" fill="url(#fire)" stroke="#2b0d14" stroke-width="3"/>' \
				+ '<rect x="40" y="16" width="16" height="44" rx="8" fill="#2c1018" stroke="url(#gold)" stroke-width="3"/>' \
				+ '<rect x="44" y="22" width="8" height="42" rx="4" fill="#ffe666"/>' \
				+ _s(FLAME, "translate(24 38) rotate(-25) scale(.42)") + _s(FLAME, "translate(72 38) rotate(25) scale(.42)") \
				+ _s(GLINT, "translate(48 16) scale(.9)")
		"pyro_magma": # Molten Heart — cracked magma heart pulsing with lava veins
			return _s(HEART, "translate(48 48) scale(1.05)") \
				+ '<path fill="none" stroke="#ffea6e" stroke-width="3" d="M48 26L42 44L54 54L46 72M30 42L44 46M66 40L52 50"/>' \
				+ _s(GLINT, "translate(48 44) scale(.7)")
		"pyro_solar": # Solar Core — blazing 12-ray golden sun disk
			return _o('<path fill="url(#fire)" d="M48 6L54 24H42Z"/>', 12) \
				+ '<circle cx="48" cy="48" r="22" fill="url(#gold)" stroke="#5c161c" stroke-width="3"/>' \
				+ '<circle cx="48" cy="48" r="13" fill="#fff8be"/>'
		"pyro_meteor_proc": # Starfall Brand — blazing comet descending onto a glowing target reticle
			return '<circle cx="32" cy="64" r="18" fill="none" stroke="#ffcf54" stroke-width="3"/>' \
				+ '<path stroke="#ffcf54" stroke-width="2.4" d="M32 42V86M10 64H54"/>' \
				+ '<path fill="url(#fire)" d="M28 56L54 22L56 32L84 10L68 40L78 38L44 70Z"/>' \
				+ '<path fill="#ffe878" d="M34 58L74 18L44 64Z"/>' \
				+ '<circle cx="34" cy="62" r="11" fill="url(#gold)" stroke="#52141c" stroke-width="2.6"/>' \
				+ _s(GLINT, "translate(34 62) scale(.8)")
		"ks_cinder_pact": # Cinder Pact — chained burning skull chalice / pact sigil
			return '<path fill="url(#fire)" d="M14 78Q48 4 82 78Q48 64 14 78Z"/>' \
				+ _s(CHAIN_LINK, "translate(22 50) rotate(30) scale(.8)") + _s(CHAIN_LINK, "translate(74 50) rotate(-30) scale(.8)") \
				+ _s(FLAME, "translate(48 48) scale(.95)") + _s(CROWN, "translate(48 22) scale(.55)")
		"ks_glass_pyre": # Glass Pyre — shattered glowing crystal prism radiating fire
			return _o('<path fill="url(#fire)" d="M48 6L54 26H42Z"/>', 6) \
				+ _s(PRISM, "translate(48 48) scale(1.02)") \
				+ '<path stroke="#ff4d1a" stroke-width="3" d="M36 32L52 48L42 66M58 34L48 50"/>' \
				+ _s(GLINT, "translate(48 46) scale(1.3)")
		"ks_twinflame": # Twinflame — twin intertwined fire spirals orbiting an hourglass
			return _s(FLAME, "translate(30 50) rotate(-18) scale(.88)") \
				+ _s(FLAME, "translate(66 50) rotate(18) scale(.88)") \
				+ _s(HOURGLASS, "translate(48 52) scale(.62)") + _s(GLINT, "translate(48 20) scale(.9)")

		# ===================== NECROMANCY (19) =====================
		"necro_marrow": # Cold Marrow — frost-pale skull & crossed icy marrow bones
			return _s(BONE, "translate(48 50) rotate(38) scale(1.05)") \
				+ _s(BONE, "translate(48 50) rotate(-38) scale(1.05)") \
				+ '<circle cx="48" cy="50" r="14" fill="url(#spirit)" stroke="#142b38" stroke-width="2.5"/>' \
				+ _s(GLINT, "translate(48 50) scale(.85)")
		"necro_leech": # Grave Sip — spectral chalice catching crimson-spirit life essence
			return '<path fill="url(#bone)" stroke="#1b1a28" stroke-width="2.8" d="M24 24H72L62 56H34ZM43 56H53V74H64V82H32V74H43Z"/>' \
				+ '<path fill="url(#crimson)" d="M30 30H66L58 50H38Z"/>' \
				+ _s(DROPLET, "translate(48 20) scale(.42)") + _s(GLINT, "translate(64 22) scale(.65)")
		"bone_power": # Ossuary Mastery — chained skull tethered by iron links
			return _s(CHAIN_LINK, "translate(20 68) rotate(45) scale(.75)") \
				+ _s(CHAIN_LINK, "translate(76 68) rotate(-45) scale(.75)") \
				+ _s(SKULL, "translate(48 44) scale(.92)") + '<circle cx="40" cy="40" r="4" fill="#54f7c8"/><circle cx="56" cy="40" r="4" fill="#54f7c8"/>'
		"necro_marrow_vessel": # Undying Vessels — glowing spectral ossuary urn
			return _s(URN, "translate(48 52) scale(1.02)") \
				+ '<path fill="url(#spirit)" d="M48 8Q58 20 48 28Q38 20 48 8Z"/>' + _s(GLINT, "translate(48 48) scale(.75)")
		"necro_wither": # Withering Hex — violet hex star dripping toxic spectral mist
			return '<path fill="none" stroke="url(#void)" stroke-width="4" d="M48 12L78 68H18ZM48 84L78 28H18Z"/>' \
				+ '<circle cx="48" cy="48" r="14" fill="#231238" stroke="url(#spirit)" stroke-width="3"/>' \
				+ _s(SKULL, "translate(48 48) scale(.42)")
		"necro_grave_tactician": # Grave Tactician — bone hourglass wreathed in spirit glow
			return _s(HOURGLASS, "translate(48 48) scale(1.02)") \
				+ '<path fill="url(#spirit)" d="M36 30H60L48 46ZM36 68L48 54L60 68Z"/>' \
				+ _s(GLINT, "translate(22 30) scale(.65)") + _s(GLINT, "translate(74 66) scale(.65)")
		"necro_corpse_proc": # Plague Detonation — shattering green-flame skull burst
			return _o('<path fill="url(#spirit)" d="M48 6L55 24H41Z"/>', 8) \
				+ _s(SKULL, "translate(48 50) scale(.84)") \
				+ '<path stroke="#ff6e3a" stroke-width="3" d="M34 34L48 48L62 34M48 48V68"/>'
		"necro_spire": # Rattle of Spines — jagged vertebral bone spire shooting upward
			return '<path fill="url(#void)" d="M48 10L68 78H28Z"/>' \
				+ '<path fill="url(#bone)" stroke="#161b29" stroke-width="2.6" d="M48 10L57 28H39ZM35 34H61L56 46H40ZM31 52H65L59 64H37ZM27 70H69L62 82H34Z"/>' \
				+ _s(GLINT, "translate(48 18) scale(.8)")
		"screaming_meatball": # The Screaming Meatball — spiked war maul encrusted with howling skulls!
			return _s(MAUL, "translate(48 56) rotate(25) scale(.95)") \
				+ '<circle cx="48" cy="40" r="24" fill="url(#crimson)" stroke="#240b14" stroke-width="3"/>' \
				+ _s(SKULL, "translate(48 40) scale(.68)") \
				+ _s(SKULL, "translate(28 34) rotate(-25) scale(.36)") + _s(SKULL, "translate(68 34) rotate(25) scale(.36)") \
				+ _o('<path fill="url(#bone)" d="M48 10L52 20H44Z"/>', 6)
		"combo_pyro_plague": # Cremation Pact (Pyro + Necro) — blazing inferno skull
			return _s(FLAME, "translate(48 44) scale(1.25)") \
				+ _s(SKULL, "translate(48 54) scale(.78)") \
				+ '<circle cx="41" cy="50" r="4" fill="#ffdf48"/><circle cx="55" cy="50" r="4" fill="#ffdf48"/>'
		"necro_grave_proc": # Grave Tide — wave of rising skeletal claws & spirit surge
			return '<path fill="url(#spirit)" d="M8 76Q28 42 48 58Q68 42 88 76V86H8Z"/>' \
				+ _s(SKULL, "translate(26 48) scale(.48)") + _s(SKULL, "translate(70 48) scale(.48)") \
				+ _s(SKULL, "translate(48 34) scale(.62)")
		"immolated_creations": # Immolated Creations — flaming crowned ribcage/minion aura!
			return '<circle cx="48" cy="48" r="36" fill="none" stroke="url(#fire)" stroke-width="4" stroke-dasharray="9 4"/>' \
				+ _s(FLAME, "translate(48 46) scale(1.15)") \
				+ _s(SKULL, "translate(48 52) scale(.68)") \
				+ '<circle cx="42" cy="49" r="3.5" fill="#fff799"/><circle cx="54" cy="49" r="3.5" fill="#fff799"/>'
		"necro_rupture": # Marrow Burst — cracked bone radiating shockwave shards
			return '<circle cx="48" cy="48" r="30" fill="none" stroke="url(#spirit)" stroke-width="3.5" stroke-dasharray="7 5"/>' \
				+ _s(BONE, "translate(32 48) rotate(-25) scale(.68)") + _s(BONE, "translate(64 48) rotate(25) scale(.68)") \
				+ _s(GLINT, "translate(48 48) scale(1.4)")
		"necro_lord_banner": # Pale Legion — tattered necromancer battle standard with skull crest
			return _s(BANNER, "translate(50 48) scale(1.08)") \
				+ _s(SKULL, "translate(52 40) scale(.52)") + _s(GLINT, "translate(28 18) scale(.7)")
		"necro_blood_veil": # Shroud of Ash — shadowed cloak hood & glowing crimson eyes
			return '<path fill="url(#obsidian)" stroke="url(#void)" stroke-width="3" d="M48 12C24 18 16 44 16 80L48 68L80 80C80 44 72 18 48 12Z"/>' \
				+ '<path fill="#0b0914" d="M48 24C34 28 30 44 32 58H64C66 44 62 28 48 24Z"/>' \
				+ '<path fill="#ff4763" d="M37 42L45 45L39 48ZM59 42L51 45L57 48Z"/>'
		"ks_bone_sovereign": # Bone Sovereign — armored crowned skeleton king
			return _s(SHIELD, "translate(48 56) scale(.85)") \
				+ _s(SKULL, "translate(48 50) scale(.74)") + _s(CROWN, "translate(48 22) scale(.85)")
		"necro_soul_crown": # Deathspeaker — floating spectral crown radiating spirit orbs
			return _s(CROWN, "translate(48 52) scale(1.05)") \
				+ '<circle cx="20" cy="24" r="7" fill="url(#spirit)"/><circle cx="48" cy="14" r="8" fill="url(#spirit)"/><circle cx="76" cy="24" r="7" fill="url(#spirit)"/>'
		"ks_lich_bargain": # Lich's Bargain — glowing phylactery gem cracked over a skull
			return _s(PRISM, "translate(48 48) scale(1.05)") \
				+ _s(SKULL, "translate(48 48) scale(.62)") + _s(CROWN, "translate(48 18) scale(.6)")
		"ks_reapers_toll": # Reaper's Toll — crossed twin crimson-edged grim scythes
			return _s(SCYTHE, "translate(48 48) scale(1.05)") \
				+ _s(SCYTHE, "translate(48 48) scale(-1.05 1.05)") + _s(DROPLET, "translate(48 64) scale(.55)")

		# ===================== MARKSMAN (18) =====================
		"ranged_power": # Deadeye — arrow splitting a golden bullseye target
			return '<circle cx="48" cy="48" r="32" fill="#13253b" stroke="url(#cyan)" stroke-width="3.5"/>' \
				+ '<circle cx="48" cy="48" r="20" fill="none" stroke="url(#gold)" stroke-width="3"/>' \
				+ '<circle cx="48" cy="48" r="8" fill="url(#crimson)"/>' \
				+ _s(ARROW, "translate(48 48) rotate(45) scale(.95)")
		"extra_jump": # Extra Jump — winged boot surging above twin wind chevrons
			return '<path fill="none" stroke="url(#cyan)" stroke-width="4" d="M22 76L48 60L74 76M26 60L48 46L70 60"/>' \
				+ _s(WING, "translate(62 32) scale(.65)") + _s(BOOT, "translate(38 34) rotate(-18) scale(.68)")
		"mark_quickdraw": # Quickdraw — drawn warbow trailing cyan speed streaks
			return '<path fill="url(#cyan)" d="M10 34H42L34 40H10ZM6 48H38L30 54H6ZM10 62H42L34 68H10Z"/>' \
				+ _s(BOW, "translate(62 48) scale(1.0)") + _s(ARROW, "translate(58 48) rotate(90) scale(.85)")
		"mark_pierce": # Piercing Velocity — razor arrow punching cleanly through a cracked plate
			return '<path fill="url(#obsidian)" stroke="url(#steel)" stroke-width="2.5" d="M44 16H56V80H44Z"/>' \
				+ _s(ARROW, "translate(48 48) rotate(90) scale(1.18)") \
				+ _s(GLINT, "translate(50 48) scale(1.1)")
		"mark_steady": # Steady Aim — precision crosshair sights locked on glowing star
			return '<circle cx="48" cy="48" r="30" fill="none" stroke="url(#gold)" stroke-width="3.5"/>' \
				+ '<path stroke="url(#cyan)" stroke-width="3.5" d="M48 10V32M48 64V86M10 48H32M64 48H86"/>' \
				+ '<circle cx="48" cy="48" r="8" fill="#fff39e"/>'
		"move_haste": # Windstep — sleek winged strider boot in motion
			return _s(BOOT, "translate(44 54) scale(.95)") + _s(WING, "translate(60 32) scale(.82)") \
				+ '<path fill="url(#cyan)" d="M10 64H28L22 70H10ZM12 74H32L26 80H12Z"/>'
		"mark_ricochet": # Ricochet Craft — zigzagging luminous arrow bouncing off two sparks
			return '<path fill="none" stroke="url(#cyan)" stroke-width="4.5" d="M14 78L34 26L62 66L82 18"/>' \
				+ '<path fill="url(#steel)" d="M84 14L70 22L82 30Z"/>' \
				+ _s(GLINT, "translate(34 26) scale(.95)") + _s(GLINT, "translate(62 66) scale(.95)")
		"mark_shadow": # Shadow Stride — twin ghostly afterimage silhouettes darting sideways
			return '<path fill="url(#void)" opacity="0.5" d="M22 78L30 40L44 48L36 78Z"/><circle cx="32" cy="28" r="9" fill="url(#void)" opacity="0.5"/>' \
				+ '<path fill="url(#cyan)" stroke="#122138" stroke-width="2.6" d="M44 78L52 38L72 48L62 78Z"/><circle cx="56" cy="26" r="10" fill="url(#cyan)" stroke="#122138" stroke-width="2.6"/>' \
				+ '<path stroke="#d9f9ff" stroke-width="3" d="M12 50H32M16 62H36"/>'
		"mark_spellshot": # Spellshot Quiver — quiver overflowing with flaming & spectral-tipped arrows
			return '<path fill="url(#bronze)" stroke="#211418" stroke-width="3" d="M32 40H64L58 84H38Z"/>' \
				+ _s(ARROW, "translate(38 30) rotate(-18) scale(.7)") + _s(ARROW, "translate(58 30) rotate(18) scale(.7)") \
				+ _s(FLAME, "translate(36 22) scale(.42)") + _s(GLINT, "translate(60 22) scale(.85)")
		"a10_warthog": # The Medieval A-10 Warthog — winged blazing warbow with roaring jet flame!
			return _s(WING, "translate(28 38) scale(-.85 .85)") + _s(WING, "translate(68 38) scale(.85)") \
				+ _s(FLAME, "translate(48 68) rotate(180) scale(.82)") \
				+ _s(BOW, "translate(48 42) rotate(-90) scale(.88)") \
				+ _s(ARROW, "translate(48 34) scale(.85)") + _s(GLINT, "translate(48 16) scale(.85)")
		"mark_eagle": # Eagle Eye — razor-sharp glowing cyan hawk eye
			return _s(EYE, "translate(48 48) scale(1.08)") \
				+ _s(WING, "translate(20 26) rotate(-20) scale(-.48 .48)") + _s(WING, "translate(76 26) rotate(20) scale(.48)")
		"combo_shadow_reaper": # Grave Ambush (Marksman + Necromancy) — hooded skull & poisoned arrow
			return _s(SKULL, "translate(48 48) scale(.78)") \
				+ _s(ARROW, "translate(48 48) rotate(45) scale(1.12)") \
				+ '<circle cx="40" cy="44" r="4" fill="#67f2ff"/><circle cx="56" cy="44" r="4" fill="#67f2ff"/>'
		"mark_apex_feather": # Quicksilver Draw — shimmering silver-gold twin fletched feathers
			return _s(WING, "translate(36 52) rotate(-25) scale(.85)") \
				+ _s(WING, "translate(60 46) rotate(18) scale(.75)") + _s(GLINT, "translate(54 22) scale(.95)")
		"mark_rain_proc": # Skyfall Quiver — trio of arrows diving diagonally from a storm cloud
			return '<path fill="url(#obsidian)" stroke="url(#cyan)" stroke-width="2.4" d="M22 28C16 28 14 18 24 16C28 8 46 8 52 14C62 10 76 16 74 28Z"/>' \
				+ _s(ARROW, "translate(28 60) rotate(160) scale(.62)") \
				+ _s(ARROW, "translate(48 66) rotate(160) scale(.68)") \
				+ _s(ARROW, "translate(68 58) rotate(160) scale(.62)")
		"mark_volley": # Volley Fletcher — three fanned arrows launched together
			return _s(ARROW, "translate(30 50) rotate(-26) scale(.88)") \
				+ _s(ARROW, "translate(66 50) rotate(26) scale(.88)") \
				+ _s(ARROW, "translate(48 46) scale(1.02)")
		"ks_sniper": # Sniper's Vow — gilded long-range scope crosshair & blazing arrow tip
			return '<circle cx="48" cy="48" r="34" fill="#0d1c30" stroke="url(#gold)" stroke-width="4"/>' \
				+ '<circle cx="48" cy="48" r="18" fill="none" stroke="#ff595e" stroke-width="2.5"/>' \
				+ '<path stroke="url(#gold)" stroke-width="3" d="M48 8V88M8 48H88"/>' \
				+ _s(ARROW, "translate(48 48) rotate(45) scale(.78)") + _s(GLINT, "translate(48 48) scale(1.1)")
		"ks_storm_shafts": # Storm of Shafts — 5-arrow fan exploding outward in a cyclone ring
			return '<circle cx="48" cy="48" r="34" fill="none" stroke="url(#cyan)" stroke-width="3" stroke-dasharray="8 4"/>' \
				+ _s(ARROW, "translate(48 56) rotate(-42) scale(.76)") \
				+ _s(ARROW, "translate(48 56) rotate(-21) scale(.84)") \
				+ _s(ARROW, "translate(48 56) rotate(21) scale(.84)") \
				+ _s(ARROW, "translate(48 56) rotate(42) scale(.76)") \
				+ _s(ARROW, "translate(48 54) scale(.95)")
		"ks_windrider": # Windrider — twin soaring angelic pinions around a cyclone core
			return _s(WING, "translate(28 48) scale(-.95 .95)") + _s(WING, "translate(68 48) scale(.95)") \
				+ '<circle cx="48" cy="48" r="14" fill="url(#cyan)" stroke="#112b45" stroke-width="2.8"/>' \
				+ _s(GLINT, "translate(48 48) scale(1.15)")

		# ===================== DUAL WIELD (14) =====================
		"dual_wield": # Dual Wield — iconic crossed twin steel blades
			return _s(SWORD, "translate(48 48) rotate(-40) scale(1.02)") \
				+ _s(SWORD, "translate(48 48) rotate(40) scale(1.02)") + _s(GLINT, "translate(48 24) scale(.8)")
		"dw_offhand_power": # Ambidextrous — mirrored crimson-gold twin dirks pointing opposite ways
			return '<circle cx="48" cy="48" r="30" fill="none" stroke="#ff6699" stroke-width="3"/>' \
				+ _s(DAGGER, "translate(36 48) rotate(-18) scale(1.0)") \
				+ _s(DAGGER, "translate(60 48) rotate(162) scale(1.0)")
		"dw_splash": # Cross-Slash Splash — glowing pink-crimson X-slash cleaving outward
			return '<path fill="url(#crimson)" d="M10 18L24 10L86 76L72 86ZM72 10L86 18L24 86L10 76Z"/>' \
				+ '<path fill="#fff3c4" d="M16 20L22 14L80 76L74 82ZM74 14L80 20L22 82L16 76Z"/>' \
				+ _s(GLINT, "translate(48 48) scale(1.3)")
		"dw_flurry": # Relentless Twins — triple rapid stacked blade strikes
			return _s(DAGGER, "translate(28 52) rotate(-32) scale(.88)") \
				+ _s(DAGGER, "translate(48 44) rotate(-32) scale(.96)") \
				+ _s(DAGGER, "translate(68 52) rotate(-32) scale(.88)") \
				+ '<path stroke="#ff8cb4" stroke-width="3" d="M14 74Q48 60 82 74"/>'
		"dw_fire_proc": # Blazing Twins — twin fire-wreathed crossed daggers
			return _s(FLAME, "translate(48 44) scale(1.05)") \
				+ _s(DAGGER, "translate(48 52) rotate(-42) scale(.96)") \
				+ _s(DAGGER, "translate(48 52) rotate(42) scale(.96)")
		"dw_knives_proc": # Dagger Storm — ring of 6 spinning throwing knives
			return _o(_s(DAGGER, "translate(48 22) scale(.56)"), 6) + _s(GLINT, "translate(48 48) scale(1.1)")
		"dw_axe_proc": # Spinning Fang — twin spinning bearded hand-axes
			return '<circle cx="48" cy="48" r="32" fill="none" stroke="#ff7aa8" stroke-width="3" stroke-dasharray="12 6"/>' \
				+ _s(AXE, "translate(42 46) rotate(-30) scale(.92)") \
				+ _s(AXE, "translate(54 50) rotate(150) scale(.92)")
		"dw_whirlwind_proc": # Twin Tempest — dual curved blades forming a rose-cyan vortex
			return '<circle cx="48" cy="48" r="32" fill="none" stroke="url(#cyan)" stroke-width="3.5"/>' \
				+ '<path fill="url(#steel)" stroke="#14233b" stroke-width="2.6" d="M16 44C20 14 54 10 74 28C54 22 36 30 34 48Z"/>' \
				+ '<path fill="url(#crimson)" stroke="#291020" stroke-width="2.6" d="M80 52C76 82 42 86 22 68C42 74 60 66 62 48Z"/>' \
				+ _s(GLINT, "translate(48 48) scale(1.1)")
		"combo_tempest_volley": # Cyclone Quiver (Dual Wield + Marksman) — axe + arrows in a spinning storm
			return '<circle cx="48" cy="48" r="33" fill="none" stroke="url(#cyan)" stroke-width="3" stroke-dasharray="9 5"/>' \
				+ _s(AXE, "translate(44 50) rotate(-35) scale(.92)") \
				+ _s(ARROW, "translate(56 44) rotate(35) scale(.95)") \
				+ _s(ARROW, "translate(62 56) rotate(55) scale(.75)")
		"dw_blood_dance": # Dance of Blades — crimson ribbon swirling around two curved blades
			return '<path fill="none" stroke="url(#crimson)" stroke-width="6" d="M16 70C20 20 76 76 80 26"/>' \
				+ _s(DAGGER, "translate(36 46) rotate(30) scale(.95)") \
				+ _s(DAGGER, "translate(60 50) rotate(-30) scale(.95)") + _s(DROPLET, "translate(48 72) scale(.42)")
		"dw_rending_cross": # Rending Cross — wide sweeping twin greatswords slicing outward
			return '<path fill="#ff5c8a" d="M8 46L48 34L88 46L48 58Z"/>' \
				+ _s(SWORD, "translate(48 48) rotate(-58) scale(1.08)") \
				+ _s(SWORD, "translate(48 48) rotate(58) scale(1.08)")
		"ks_ambidexterity": # Master of Two Blades — golden crowned crossed master swords
			return _s(SWORD, "translate(48 54) rotate(-36) scale(1.08)") \
				+ _s(SWORD, "translate(48 54) rotate(36) scale(1.08)") \
				+ _s(CROWN, "translate(48 22) scale(.72)") + _s(GLINT, "translate(48 52) scale(.95)")
		"ks_shadow_twins": # Phantom Twins — twin mirrored void-pink assassin hoods & crossed blades
			return _s(DAGGER, "translate(26 60) rotate(-22) scale(.86)") \
				+ _s(DAGGER, "translate(70 60) rotate(22) scale(.86)") \
				+ '<path fill="url(#void)" stroke="#140c24" stroke-width="2.6" d="M32 14C20 18 16 32 18 46L32 42L46 46C48 32 44 18 32 14Z"/>' \
				+ '<path fill="#0b0816" d="M32 22C25 25 24 34 25 40H39C40 34 39 25 32 22Z"/>' \
				+ '<path fill="#73f0ff" d="M27 32L31 34L28 36ZM37 32L33 34L36 36Z"/>' \
				+ '<path fill="url(#crimson)" stroke="#240814" stroke-width="2.6" d="M64 14C52 18 48 32 50 46L64 42L78 46C80 32 76 18 64 14Z"/>' \
				+ '<path fill="#0b0816" d="M64 22C57 25 56 34 57 40H71C72 34 71 25 64 22Z"/>' \
				+ '<path fill="#ffdf66" d="M59 32L63 34L60 36ZM69 32L65 34L68 36Z"/>'
		"ks_twin_cyclone": # Twin Cyclone — four blazing swords orbiting a golden vortex eye
			return '<circle cx="48" cy="48" r="34" fill="none" stroke="#ff6699" stroke-width="4"/>' \
				+ _o(_s(SWORD, "translate(48 24) rotate(45) scale(.6)"), 4) \
				+ '<circle cx="48" cy="48" r="11" fill="url(#gold)" stroke="#2b1220" stroke-width="2.5"/>'

		# ===================== MARTIAL (22) =====================
		"shield_wall": # Bulwark Stance — braced tower shield with defensive golden chevrons
			return _s(SHIELD, "translate(48 48) scale(1.04)") \
				+ '<path fill="none" stroke="#fff7c4" stroke-width="3.2" d="M34 52L48 38L62 52"/>'
		"melee_power": # Iron Grip — steel gauntlet clenching a raised sword hilt
			return _s(SWORD, "translate(48 42) scale(1.02)") \
				+ _s(GAUNTLET, "translate(48 64) scale(.72)")
		"attack_haste": # Swift Steel — sword slashing with bright gold velocity trails
			return '<path fill="url(#gold)" d="M10 34Q38 14 78 24Q46 28 16 48ZM14 54Q44 38 82 48Q48 52 20 68Z"/>' \
				+ _s(SWORD, "translate(52 50) rotate(50) scale(.98)")
		"martial_tough": # Tempered Back — riveted iron cuirass chestplate
			return '<path fill="url(#steel)" stroke="#121b2d" stroke-width="3" d="M24 22L38 16H58L72 22L78 44L68 78H28L18 44Z"/>' \
				+ '<path fill="#395778" d="M30 28H66L62 70H34Z"/>' \
				+ '<path fill="url(#gold)" d="M45 20H51V72H45ZM26 42H70V48H26Z"/>'
		"extra_swing": # Flurry Trigger — ghosted double-swing sword echo
			return '<g opacity="0.45">' + _s(SWORD, "translate(38 48) rotate(-25) scale(1.0)") + '</g>' \
				+ _s(SWORD, "translate(56 48) rotate(22) scale(1.05)") + _s(GLINT, "translate(68 22) scale(.9)")
		"crit_mastery": # Keen Edge — gleaming razor blade edge with blazing critical spark
			return '<path fill="url(#steel)" stroke="#111d33" stroke-width="3" d="M18 78L64 14L78 20L34 84Z"/>' \
				+ '<path fill="#ffffff" d="M22 74L64 18L68 20L27 77Z"/>' \
				+ _s(GLINT, "translate(64 20) scale(1.55)")
		"mace_velocity": # Kinetic Swing — speeding war maul with golden impact arcs
			return '<path fill="none" stroke="url(#gold)" stroke-width="4" d="M16 70Q16 20 68 18"/>' \
				+ '<path fill="none" stroke="#fff3b5" stroke-width="2.5" d="M24 76Q28 34 72 30"/>' \
				+ _s(MAUL, "translate(56 46) rotate(40) scale(.95)")
		"martial_reach": # Long Reach — elongated polearm/halberd stretching corner-to-corner
			return '<path fill="url(#bronze)" stroke="#1c141c" stroke-width="2.6" d="M14 82L64 32L70 38L20 88Z"/>' \
				+ '<path fill="url(#steel)" stroke="#101b30" stroke-width="2.8" d="M84 12L66 44L52 30Z"/>' \
				+ '<path fill="url(#steel)" stroke="#101b30" stroke-width="2.4" d="M52 34Q68 44 64 62Q54 50 44 44Z"/>' \
				+ _s(GLINT, "translate(80 16) scale(.85)")
		"martial_momentum": # War Momentum — charging armored helm pushing forward through wind lines
			return '<path fill="url(#gold)" d="M8 32H30L24 38H8ZM6 48H28L22 54H6ZM10 64H32L26 70H10Z"/>' \
				+ '<path fill="url(#steel)" stroke="#121c30" stroke-width="3" d="M36 22C54 16 74 28 74 52L64 76H36V22Z"/>' \
				+ '<path fill="#141e33" d="M48 42H72V50H48Z"/>' \
				+ '<path fill="url(#crimson)" d="M40 16C54 6 70 10 78 24C64 20 52 20 40 24Z"/>'
		"martial_blood": # Bloodletting — serrated blade dripping bright crimson blood
			return _s(SWORD, "translate(46 44) rotate(28) scale(.95)") \
				+ _s(DROPLET, "translate(28 66) scale(.46)") + _s(DROPLET, "translate(64 66) scale(.58)")
		"mace_grand_slam": # Grand Slam — colossal glowing warhammer shattering a flying meteor star!
			return '<circle cx="48" cy="48" r="35" fill="none" stroke="url(#gold)" stroke-width="3.5" stroke-dasharray="10 5"/>' \
				+ _s(MAUL, "translate(44 50) rotate(-32) scale(1.08)") \
				+ _s(BOLT, "translate(70 30) rotate(25) scale(.65)") + _s(GLINT, "translate(70 58) scale(1.3)")
		"martial_sunder": # Heavy Cleave — giant axe cleaving a cracked iron shield in two
			return '<path fill="url(#obsidian)" stroke="#101828" stroke-width="2.6" d="M18 32L40 24L36 74L20 62Z"/>' \
				+ '<path fill="url(#obsidian)" stroke="#101828" stroke-width="2.6" d="M56 24L78 32L76 62L60 74Z"/>' \
				+ _s(AXE, "translate(48 48) scale(1.05)")
		"shield_thorns_notable": # Spiked Boss — spiked iron shield erupting thorns outward
			return _o('<path fill="url(#steel)" stroke="#121e30" stroke-width="2" d="M48 6L54 22H42Z"/>', 8) \
				+ _s(SHIELD, "translate(48 48) scale(.86)")
		"martial_2h_whirlwind": # Tempest Cleaver — greatsword whirling inside a golden gale ring
			return '<path fill="none" stroke="url(#gold)" stroke-width="4.5" d="M16 48A32 32 0 1 1 80 48"/>' \
				+ '<path fill="none" stroke="url(#cyan)" stroke-width="3.5" d="M80 48A32 32 0 0 1 16 48"/>' \
				+ _s(SWORD, "translate(48 48) rotate(35) scale(1.05)")
		"martial_brutal": # Brutal Force — heavy clenched iron fist cracking stone waves
			return _o('<path fill="url(#gold)" d="M48 10L53 24H43Z"/>', 6) \
				+ _s(GAUNTLET, "translate(48 50) scale(1.05)")
		"martial_duelist": # Master-at-Arms — crossed sword, axe & shield crest
			return _s(SWORD, "translate(48 48) rotate(-42) scale(.98)") \
				+ _s(AXE, "translate(48 48) rotate(42) scale(.98)") \
				+ _s(SHIELD, "translate(48 54) scale(.62)")
		"combo_battle_mage": # Spellblade's Oath (Martial + Pyromancy) — flaming sword inside an arcane rune ring
			return '<circle cx="48" cy="48" r="32" fill="none" stroke="url(#cyan)" stroke-width="3.2"/>' \
				+ _s(FLAME, "translate(48 44) scale(.92)") \
				+ _s(SWORD, "translate(48 48) rotate(40) scale(1.05)") + _s(GLINT, "translate(24 24) scale(.85)")
		"martial_quake_proc": # Tremor Strikes — warhammer smashing the ground into jagged fissures
			return _s(MAUL, "translate(48 36) scale(.88)") \
				+ '<path fill="url(#bronze)" stroke="#241314" stroke-width="2.6" d="M10 66L32 58L48 72L64 58L86 66L80 84H16Z"/>' \
				+ '<path stroke="#ffe878" stroke-width="3" d="M48 56L34 78M48 56L62 78M48 56V84"/>'
		"ks_berserker": # Berserker's Oath — crimson horned rage helm & crossed battle-axes
			return _s(AXE, "translate(48 50) rotate(-38) scale(1.02)") \
				+ _s(AXE, "translate(48 50) rotate(38) scale(1.02)") \
				+ '<path fill="url(#crimson)" stroke="#240812" stroke-width="3" d="M30 40C30 22 66 22 66 40L60 66H36Z"/>' \
				+ '<path fill="url(#bone)" stroke="#241418" stroke-width="2.4" d="M32 34Q14 26 16 10Q24 22 36 28ZM64 34Q82 26 80 10Q72 22 60 28Z"/>' \
				+ '<path fill="#fff399" d="M38 42L46 46H38ZM58 42L50 46H58Z"/>'
		"ks_executioner": # Executioner — curved dark-steel headsman's cleaver axe & skull
			return '<path fill="url(#bronze)" stroke="#1a1014" stroke-width="3" d="M26 78L64 14L72 19L34 83Z"/>' \
				+ '<path fill="url(#obsidian)" stroke="#101524" stroke-width="3" d="M52 22C74 18 86 34 80 62C66 50 56 48 44 50Z"/>' \
				+ '<path fill="url(#steel)" d="M76 26C84 36 82 48 77 58C72 48 72 38 76 26Z"/>' \
				+ '<path fill="url(#crimson)" d="M78 44C82 50 80 56 76 62C72 56 72 50 78 44Z"/>' \
				+ _s(SKULL, "translate(32 42) scale(.56)") + _s(DROPLET, "translate(76 72) scale(.38)")
		"ks_iron_fortress": # Iron Fortress — crenellated steel castle bastion wall
			return '<path fill="url(#obsidian)" stroke="#0d1220" stroke-width="3" d="M14 82V30H28V42H40V26H56V42H68V30H82V82Z"/>' \
				+ '<path fill="url(#steel)" d="M18 34H24V78H18ZM44 30H52V78H44ZM72 34H78V78H72Z"/>' \
				+ '<path fill="url(#gold)" stroke="#241614" stroke-width="2.4" d="M36 82V56C36 48 60 48 60 56V82Z"/>'
		"ks_aegis_juggernaut": # Living Fortress — crowned spiked tower shield wreathed in iron plates
			return _o('<path fill="url(#gold)" d="M48 6L53 20H43Z"/>', 8) \
				+ _s(SHIELD, "translate(48 52) scale(.98)") + _s(CROWN, "translate(48 22) scale(.72)")

		# ===================== VITALITY (17) =====================
		"cast_haste": # Arcane Cadence — glowing emerald-cyan spiral metronome / cast sigil
			return '<circle cx="48" cy="48" r="32" fill="none" stroke="url(#emerald)" stroke-width="3.5" stroke-dasharray="12 5"/>' \
				+ _s(BOLT, "translate(48 48) scale(.92)") + _s(GLINT, "translate(24 24) scale(.8)") + _s(GLINT, "translate(72 72) scale(.8)")
		"vitality": # Heartblood — vibrant beating ruby heart radiating emerald life
			return '<circle cx="48" cy="48" r="34" fill="#123828" stroke="url(#emerald)" stroke-width="3"/>' \
				+ _s(HEART, "translate(48 50) scale(.94)")
		"endurance": # Iron Lungs — twin armored lung-wing bellows breathing emerald wind
			return _s(WING, "translate(28 50) rotate(25) scale(-.82 .82)") \
				+ _s(WING, "translate(68 50) rotate(-25) scale(.82)") \
				+ '<path fill="url(#emerald)" stroke="#0f2e22" stroke-width="2.6" d="M44 16H52V54L48 68L44 54Z"/>'
		"vit_bloodrush": # Bloodrush — surging crimson pulse wave & blood droplets
			return '<path fill="none" stroke="url(#crimson)" stroke-width="5" d="M8 52H26L36 22L48 74L60 32L70 52H88"/>' \
				+ _s(DROPLET, "translate(76 26) scale(.48)") + _s(GLINT, "translate(36 22) scale(.8)")
		"vit_luck": # Fortune's Favor — gleaming four-leaf emerald clover & gold sparkle
			return '<circle cx="36" cy="36" r="14" fill="url(#emerald)" stroke="#0e3826" stroke-width="2.8"/>' \
				+ '<circle cx="60" cy="36" r="14" fill="url(#emerald)" stroke="#0e3826" stroke-width="2.8"/>' \
				+ '<circle cx="36" cy="60" r="14" fill="url(#emerald)" stroke="#0e3826" stroke-width="2.8"/>' \
				+ '<circle cx="60" cy="60" r="14" fill="url(#emerald)" stroke="#0e3826" stroke-width="2.8"/>' \
				+ '<path fill="url(#emerald)" stroke="#0e3826" stroke-width="2.5" d="M46 58L42 84H52L50 58Z"/>' \
				+ _s(GLINT, "translate(48 48) scale(1.15)")
		"vit_second_wind": # Second Wind — circular emerald-gold wind vortex
			return '<path fill="none" stroke="url(#emerald)" stroke-width="5.5" d="M22 48A26 26 0 1 1 68 64"/>' \
				+ '<path fill="url(#emerald)" d="M74 58L58 60L68 74Z"/>' \
				+ '<path fill="none" stroke="url(#cyan)" stroke-width="4" d="M74 48A26 26 0 0 1 28 32"/>' \
				+ '<path fill="url(#cyan)" d="M22 38L38 36L28 22Z"/>' \
				+ _s(GLINT, "translate(48 48) scale(1.0)")
		"armor_skin": # Stone Guard — faceted granite armor hexagon plate
			return '<path fill="url(#obsidian)" stroke="url(#steel)" stroke-width="3.2" d="M48 12L78 28V68L48 84L18 68V28Z"/>' \
				+ '<path fill="url(#emerald)" opacity="0.55" d="M48 22L68 34V62L48 74L28 62V34Z"/>' \
				+ '<path stroke="#d9ffe8" stroke-width="2.5" d="M48 12V84M18 28L78 68M78 28L18 68" opacity="0.45"/>'
		"vit_first_light": # First Light — rising golden dawn sun over green hills
			return _o('<path fill="url(#gold)" d="M48 10L53 26H43Z"/>', 8) \
				+ '<circle cx="48" cy="52" r="20" fill="url(#gold)" stroke="#472814" stroke-width="2.6"/>' \
				+ '<path fill="url(#emerald)" stroke="#0f3626" stroke-width="2.6" d="M10 74Q32 54 54 66Q72 56 86 74V84H10Z"/>'
		"vit_thick_blood": # Giant's Blood — giant armored heart wrapped in iron bands
			return _s(HEART, "translate(48 50) scale(1.08)") \
				+ '<path fill="url(#steel)" stroke="#142033" stroke-width="2.4" d="M22 42H74V50H22ZM44 26H52V74H44Z"/>'
		"vit_prospector": # Prospector — crossed mining pickaxe & golden treasure chest
			return _s(CHEST, "translate(48 58) scale(.76)") \
				+ '<path fill="url(#steel)" stroke="#121e30" stroke-width="2.6" d="M20 26Q48 12 76 26L68 34Q48 24 28 34Z"/>' \
				+ '<path fill="url(#bronze)" stroke="#241514" stroke-width="2.4" d="M45 20H51V46H45Z"/>'
		"vit_sky_leap": # Windwalker Leap — soaring feathered wings lifting off a glowing cloud
			return _s(WING, "translate(28 42) scale(-.9 .9)") + _s(WING, "translate(68 42) scale(.9)") \
				+ '<path fill="url(#cyan)" stroke="#12304a" stroke-width="2.4" d="M22 76C14 76 14 62 28 62C34 52 62 52 68 62C82 62 82 76 74 76Z"/>'
		"combo_bulwark_titan": # Bastion of Blood (Martial + Vitality) — spiked shield with glowing crimson heart boss
			return _o('<path fill="url(#steel)" d="M48 6L53 20H43Z"/>', 8) \
				+ _s(SHIELD, "translate(48 48) scale(.92)") + _s(HEART, "translate(48 48) scale(.56)")
		"vit_last_stand": # Last Stand — cracked heart blazing with fierce golden determination
			return _s(HEART, "translate(48 50) scale(.98)") \
				+ '<path fill="none" stroke="#fff7b0" stroke-width="3.5" d="M48 26L42 44L54 52L46 74"/>' \
				+ _s(SWORD, "translate(48 48) scale(.72)")
		"vit_omni_power": # Polymath — radiant 6-pointed star weaving fire, spirit, steel & gold
			return '<circle cx="48" cy="48" r="34" fill="none" stroke="url(#gold)" stroke-width="3"/>' \
				+ '<path fill="url(#cyan)" stroke="#122640" stroke-width="2.4" d="M48 12L78 66H18Z"/>' \
				+ '<path fill="url(#gold)" stroke="#2e1814" stroke-width="2.4" opacity="0.85" d="M48 84L78 30H18Z"/>' \
				+ _s(GLINT, "translate(48 48) scale(1.25)")
		"ks_juggernaut": # Juggernaut — massive crowned iron colossus helmet & shoulder pauldrons
			return '<path fill="url(#obsidian)" stroke="#0d1320" stroke-width="3" d="M12 78L20 48L48 42L76 48L84 78Z"/>' \
				+ '<path fill="url(#steel)" stroke="#101a2e" stroke-width="3" d="M30 56V26C30 14 66 14 66 26V56L48 70Z"/>' \
				+ '<path fill="#101c2e" d="M34 36H62V43H34Z"/><path fill="url(#emerald)" d="M38 38H45V41H38ZM51 38H58V41H51Z"/>' \
				+ _s(CROWN, "translate(48 16) scale(.62)")
		"ks_midas": # Midas Touch — gilded golden gauntlet dripping gleaming coins!
			return '<path fill="url(#gold)" stroke="#331812" stroke-width="3" d="M30 78L26 48L24 30H33V20H42V16H52V20H61V28H69V50L62 78Z"/>' \
				+ '<path stroke="#331812" stroke-width="2.6" d="M33 30V46M42 20V46M52 20V46M61 28V48M27 60H64M29 68H62"/>' \
				+ '<path fill="url(#gold)" stroke="#331812" stroke-width="2.6" d="M26 52L16 42L21 36L29 44Z"/>' \
				+ _s(COIN, "translate(20 24) scale(.42)") + _s(COIN, "translate(76 26) scale(.46)") \
				+ _s(COIN, "translate(74 72) scale(.40)") + _s(GLINT, "translate(47 52) scale(.95)")
		"ks_relentless": # Relentless — blazing infinite emerald-gold figure-8 energy loop
			return '<path fill="none" stroke="url(#emerald)" stroke-width="9" d="M26 48C26 30 42 30 48 48C54 66 70 66 70 48C70 30 54 30 48 48C42 66 26 66 26 48Z"/>' \
				+ '<path fill="none" stroke="#fff8ba" stroke-width="3" d="M26 48C26 30 42 30 48 48C54 66 70 66 70 48C70 30 54 30 48 48C42 66 26 66 26 48Z"/>' \
				+ _s(GLINT, "translate(48 48) scale(1.1)")

		# ===================== PEDDLER (11) =====================
		"peddler_appraise": # Appraiser's Eye — brass monocle/loupe magnifying a sparkling gem
			return '<circle cx="44" cy="44" r="24" fill="#17243a" stroke="url(#gold)" stroke-width="4.5"/>' \
				+ '<path fill="url(#gold)" stroke="#2e1814" stroke-width="2.6" d="M60 60L84 82L78 88L54 66Z"/>' \
				+ _s(PRISM, "translate(44 44) scale(.48)") + _s(GLINT, "translate(36 34) scale(.7)")
		"peddler_reroll_cut": # Marked Dice — twin tumbling lucky ivory dice
			return _s(DIE, "translate(34 40) rotate(-16) scale(.86)") \
				+ _s(DIE, "translate(62 58) rotate(18) scale(.86)")
		"peddler_haggle": # Silver Tongue — balanced merchant gold scales
			return '<path fill="url(#gold)" stroke="#2b1714" stroke-width="2.4" d="M45 16H51V78H66V84H30V78H45Z"/>' \
				+ '<path stroke="url(#gold)" stroke-width="4" d="M18 30H78"/>' \
				+ '<path fill="url(#steel)" stroke="#142236" stroke-width="2.2" d="M12 52H34L23 64Z"/>' \
				+ '<path fill="url(#gold)" stroke="#2b1714" stroke-width="2.2" d="M62 52H84L73 64Z"/>' \
				+ '<path stroke="#ffe8a6" stroke-width="2" d="M23 30L14 52M23 30L32 52M73 30L64 52M73 30L82 52"/>'
		"peddler_more_weapons": # Armory Cart — wheeled weapons rack bristling with sword & axe
			return _s(SWORD, "translate(36 38) rotate(-15) scale(.75)") \
				+ _s(AXE, "translate(60 38) rotate(15) scale(.75)") \
				+ '<path fill="url(#bronze)" stroke="#211214" stroke-width="2.8" d="M16 50H80L74 70H22Z"/>' \
				+ '<circle cx="30" cy="76" r="10" fill="url(#gold)" stroke="#241514" stroke-width="2.8"/>' \
				+ '<circle cx="66" cy="76" r="10" fill="url(#gold)" stroke="#241514" stroke-width="2.8"/>'
		"peddler_forge_deal": # Smith's Patron — blacksmith hammer striking a glowing anvil
			return _s(ANVIL, "translate(48 64) scale(.92)") \
				+ _s(MAUL, "translate(54 30) rotate(-42) scale(.72)") + _s(GLINT, "translate(46 48) scale(.95)")
		"peddler_more_gear": # Wide Pack — leather-and-brass adventurer's bulging pack
			return '<rect x="20" y="26" width="56" height="54" rx="12" fill="url(#bronze)" stroke="#211214" stroke-width="3"/>' \
				+ '<path fill="url(#gold)" stroke="#211214" stroke-width="2.4" d="M20 44H76V52H20ZM32 20H64V28H32Z"/>' \
				+ '<rect x="40" y="42" width="16" height="16" rx="3" fill="url(#gold)" stroke="#211214" stroke-width="2.4"/>'
		"peddler_smuggler": # Black Market — hooded shadowy merchant mask & golden skeleton key
			return '<path fill="url(#obsidian)" stroke="url(#gold)" stroke-width="2.8" d="M18 32C28 20 68 20 78 32L72 56C60 66 36 66 24 56Z"/>' \
				+ '<path fill="#ffca4f" d="M28 40L42 44L32 48ZM68 40L54 44L64 48Z"/>' \
				+ '<circle cx="32" cy="74" r="9" fill="none" stroke="url(#gold)" stroke-width="4"/>' \
				+ '<path stroke="url(#gold)" stroke-width="4" d="M41 74H76M64 74V83M72 74V83"/>'
		"peddler_free_roll": # House Comp — golden casino token spinning inside circular arrows
			return '<path fill="none" stroke="url(#gold)" stroke-width="4" d="M18 48A30 30 0 1 1 78 48"/>' \
				+ '<path fill="url(#gold)" d="M84 44L72 44L78 56Z"/>' \
				+ _s(COIN, "translate(48 48) scale(.86)")
		"ks_golden_anvil": # Golden Anvil — radiant gold-plated anvil & forged sparks
			return _o('<path fill="url(#gold)" d="M48 6L53 20H43Z"/>', 8) \
				+ '<path fill="url(#gold)" stroke="#331910" stroke-width="3" d="M14 44H74L82 52H66L62 68L72 80H24L34 68L30 54C22 54 16 50 14 44Z"/>' \
				+ _s(GLINT, "translate(48 34) scale(1.25)")
		"ks_guild_charter": # Guild Charter — grand wax-sealed parchment scroll & crown
			return _s(SCROLL, "translate(48 54) scale(1.02)") + _s(CROWN, "translate(48 18) scale(.62)")
		"ks_royal_vault": # Royal Vault — ornate crowned vault coffer overflowing with gold & gems
			return _s(CHEST, "translate(48 56) scale(1.04)") \
				+ _s(CROWN, "translate(48 22) scale(.75)") \
				+ _s(GLINT, "translate(22 30) scale(.8)") + _s(GLINT, "translate(74 30) scale(.8)")

		# ===================== PORTALS (12) =====================
		"portal_arena_call": # Blood Gate — crimson colosseum archway glowing with battle fire
			return _s(PORTAL_ARCH, "translate(48 50) scale(1.0)") \
				+ '<path fill="url(#crimson)" d="M34 78V48C34 36 40 30 48 30C56 30 62 36 62 48V78Z"/>' \
				+ _s(SWORD, "translate(48 54) scale(.56)")
		"portal_totem_call": # Totem Beacon — glowing runic risk monolith pulsing purple-red rays
			return _o('<path fill="url(#void)" d="M48 8L53 22H43Z"/>', 6) \
				+ _s(TOTEM, "translate(48 50) scale(1.0)")
		"portal_bounty": # Wayfarer's Tithe — gold coins orbiting a violet rift portal
			return _s(PORTAL_ARCH, "translate(48 50) scale(.84)") \
				+ _s(COIN, "translate(24 68) scale(.48)") + _s(COIN, "translate(72 68) scale(.48)")
		"portal_chest_grade": # Gilded Totems — golden-trimmed totem hovering over a treasure chest
			return _s(TOTEM, "translate(32 48) scale(.78)") \
				+ _s(CHEST, "translate(62 60) scale(.66)") + _s(GLINT, "translate(62 28) scale(.95)")
		"portal_arena_spoils": # Gladiator's Purse — overflowing crimson-gold coin pouch & crossed blades
			return _s(SWORD, "translate(48 44) rotate(-38) scale(.82)") + _s(SWORD, "translate(48 44) rotate(38) scale(.82)") \
				+ '<path fill="url(#crimson)" stroke="url(#gold)" stroke-width="3" d="M34 34H62L56 44C72 52 72 78 48 82C24 78 24 52 40 44Z"/>' \
				+ _s(COIN, "translate(48 62) scale(.46)")
		"portal_escalate": # Rift Escalation — triple jagged lightning chevrons surging up a rift
			return '<path fill="url(#void)" stroke="#160a28" stroke-width="2.6" d="M48 10L74 48L48 86L22 48Z"/>' \
				+ '<path fill="none" stroke="#ffcf48" stroke-width="4.5" d="M30 64L48 48L66 64M30 48L48 32L66 48M34 32L48 20L62 32"/>'
		"portal_wayfarer": # Rift Tempered — void-infused traveler's cloak & shield emblem
			return '<circle cx="48" cy="48" r="34" fill="none" stroke="url(#void)" stroke-width="3.5" stroke-dasharray="8 4"/>' \
				+ _s(SHIELD, "translate(48 48) scale(.84)") + _s(BOOT, "translate(48 50) scale(.46)")
		"combo_gilded_warlord": # Plunderer's Tithe (Peddler + Portals) — crowned gold coin over a portal arch
			return _s(PORTAL_ARCH, "translate(48 52) scale(.92)") \
				+ _s(COIN, "translate(48 52) scale(.62)") + _s(CROWN, "translate(48 18) scale(.64)")
		"portal_extra_chest": # Rift Plunder — twin chests emerging from a glowing violet rift
			return '<ellipse cx="48" cy="48" rx="34" ry="20" fill="url(#void)" opacity="0.55"/>' \
				+ _s(CHEST, "translate(34 48) scale(.62)") + _s(CHEST, "translate(64 56) scale(.62)") \
				+ _s(GLINT, "translate(48 22) scale(.95)")
		"ks_blood_sovereign": # Blood Sovereign — crimson horned crown over blazing Blood Arena portal
			return _s(PORTAL_ARCH, "translate(48 54) scale(.92)") \
				+ '<path fill="url(#crimson)" d="M35 80V52C35 41 41 35 48 35C55 35 61 41 61 52V80Z"/>' \
				+ _s(CROWN, "translate(48 20) scale(.82)")
		"ks_rift_overlord": # Rift Overlord — triple-ringed jagged dimensional eye & crown
			return '<ellipse cx="48" cy="48" rx="38" ry="18" transform="rotate(-30 48 48)" fill="none" stroke="url(#void)" stroke-width="3.5"/>' \
				+ '<ellipse cx="48" cy="48" rx="38" ry="18" transform="rotate(30 48 48)" fill="none" stroke="url(#gold)" stroke-width="3.5"/>' \
				+ _s(TOTEM, "translate(48 52) scale(.76)") + _s(CROWN, "translate(48 18) scale(.56)")
		"ks_shrine_keeper": # Shrine Keeper — golden-haloed obsidian Risk Totem with glowing core
			return '<circle cx="48" cy="48" r="35" fill="none" stroke="url(#gold)" stroke-width="4"/>' \
				+ _o('<path fill="url(#gold)" d="M48 6L52 16H44Z"/>', 8) \
				+ _s(TOTEM, "translate(48 50) scale(.96)")

		# ===================== ATTUNEMENT (10) =====================
		"fate_compass": # Attunement Compass — ornate 8-point celestial brass compass rose
			return _s(COMPASS, "translate(48 48) scale(1.06)")
		"attune_pyromancy": # Attune: Pyromancy — compass ring framing roaring fire
			return '<circle cx="48" cy="48" r="34" fill="none" stroke="#ff80df" stroke-width="3.2" stroke-dasharray="9 4"/>' \
				+ '<circle cx="48" cy="48" r="26" fill="#2c1022" stroke="url(#fire)" stroke-width="2.5"/>' \
				+ _s(FLAME, "translate(48 52) scale(.82)")
		"attune_necromancy": # Attune: Necromancy — compass ring framing glowing skull
			return '<circle cx="48" cy="48" r="34" fill="none" stroke="#ff80df" stroke-width="3.2" stroke-dasharray="9 4"/>' \
				+ '<circle cx="48" cy="48" r="26" fill="#1e1233" stroke="url(#void)" stroke-width="2.5"/>' \
				+ _s(SKULL, "translate(48 50) scale(.68)")
		"attune_martial": # Attune: Martial — compass ring framing greatsword & shield
			return '<circle cx="48" cy="48" r="34" fill="none" stroke="#ff80df" stroke-width="3.2" stroke-dasharray="9 4"/>' \
				+ '<circle cx="48" cy="48" r="26" fill="#2b2012" stroke="url(#gold)" stroke-width="2.5"/>' \
				+ _s(SHIELD, "translate(48 50) scale(.68)") + _s(SWORD, "translate(48 48) rotate(35) scale(.62)")
		"attune_dual_wield": # Attune: Dual Wield — compass ring framing twin crossed daggers
			return '<circle cx="48" cy="48" r="34" fill="none" stroke="#ff80df" stroke-width="3.2" stroke-dasharray="9 4"/>' \
				+ '<circle cx="48" cy="48" r="26" fill="#2e1020" stroke="#ff5c8a" stroke-width="2.5"/>' \
				+ _s(DAGGER, "translate(48 48) rotate(-40) scale(.76)") + _s(DAGGER, "translate(48 48) rotate(40) scale(.76)")
		"attune_marksman": # Attune: Marksman — compass ring framing bow & arrow
			return '<circle cx="48" cy="48" r="34" fill="none" stroke="#ff80df" stroke-width="3.2" stroke-dasharray="9 4"/>' \
				+ '<circle cx="48" cy="48" r="26" fill="#102436" stroke="url(#cyan)" stroke-width="2.5"/>' \
				+ _s(BOW, "translate(52 48) scale(.66)") + _s(ARROW, "translate(48 48) rotate(90) scale(.66)")
		"attune_assassin": # Attune: Assassin — compass ring framing venomous curved stiletto & crescent shadow
			return '<circle cx="48" cy="48" r="34" fill="none" stroke="#ff80df" stroke-width="3.2" stroke-dasharray="9 4"/>' \
				+ '<circle cx="48" cy="48" r="26" fill="#0d2929" stroke="#38e8d4" stroke-width="2.5"/>' \
				+ '<path fill="#38e8d4" opacity="0.40" d="M28 54A20 20 0 1 0 58 28A14 14 0 1 1 28 54Z"/>' \
				+ _s(DAGGER, "translate(50 48) rotate(24) scale(.86)")
		"assassin_poise": # Silent Fang — hooded jade-shadow dagger & gleaming fang spark
			return '<path fill="url(#obsidian)" stroke="#38e8d4" stroke-width="2.6" d="M20 72C22 36 32 18 48 16C64 18 74 36 76 72Z"/>' \
				+ '<path fill="#38e8d4" d="M36 42L45 45L39 48ZM60 42L51 45L57 48Z"/>' \
				+ _s(DAGGER, "translate(48 56) rotate(-32) scale(.84)") + _s(GLINT, "translate(66 32) scale(.85)")
		"ks_nightblade": # Nightblade's Vow — triple radial throwing knives over eclipsed obsidian crescent
			return '<circle cx="48" cy="48" r="34" fill="#101824" stroke="#38e8d4" stroke-width="3"/>' \
				+ '<path fill="#38e8d4" opacity="0.55" d="M24 58A26 26 0 1 0 64 22A19 19 0 1 1 24 58Z"/>' \
				+ _s(DAGGER, "translate(48 48) rotate(-35) scale(.82)") \
				+ _s(DAGGER, "translate(48 48) rotate(0) scale(.88)") \
				+ _s(DAGGER, "translate(48 48) rotate(35) scale(.82)") \
				+ _s(GLINT, "translate(48 20) scale(.95)")
		"attune_vitality": # Attune: Vitality — compass ring framing ruby heart
			return '<circle cx="48" cy="48" r="34" fill="none" stroke="#ff80df" stroke-width="3.2" stroke-dasharray="9 4"/>' \
				+ '<circle cx="48" cy="48" r="26" fill="#102e22" stroke="url(#emerald)" stroke-width="2.5"/>' \
				+ _s(HEART, "translate(48 50) scale(.72)")
		"attune_peddler": # Attune: Peddler — compass ring framing gleaming gold coin
			return '<circle cx="48" cy="48" r="34" fill="none" stroke="#ff80df" stroke-width="3.2" stroke-dasharray="9 4"/>' \
				+ '<circle cx="48" cy="48" r="26" fill="#2b2010" stroke="url(#gold)" stroke-width="2.5"/>' \
				+ _s(COIN, "translate(48 48) scale(.80)")
		"attune_portals": # Attune: Portals — compass ring framing void portal arch
			return '<circle cx="48" cy="48" r="34" fill="none" stroke="#ff80df" stroke-width="3.2" stroke-dasharray="9 4"/>' \
				+ '<circle cx="48" cy="48" r="26" fill="#211033" stroke="url(#void)" stroke-width="2.5"/>' \
				+ _s(PORTAL_ARCH, "translate(48 50) scale(.66)")
		"ks_fate_weaver": # Fate Weaver — cosmic astrolabe eye weaving golden threads of destiny
			return '<circle cx="48" cy="48" r="36" fill="none" stroke="url(#gold)" stroke-width="3.2"/>' \
				+ '<ellipse cx="48" cy="48" rx="36" ry="15" transform="rotate(-35 48 48)" fill="none" stroke="#ff80df" stroke-width="2.8"/>' \
				+ '<ellipse cx="48" cy="48" rx="36" ry="15" transform="rotate(35 48 48)" fill="none" stroke="url(#cyan)" stroke-width="2.8"/>' \
				+ _s(EYE, "translate(48 48) scale(.76)") + _s(GLINT, "translate(48 14) scale(.85)")

		# ===================== FLOODED POOL PASSIVES (65 NEW BESPOKE ICONS) =====================
		# --- Pyromancy (+8) ---
		"pyro_tinder":
			return '<path fill="url(#bronze)" stroke="#241010" stroke-width="2.4" d="M18 70L76 58L74 66L16 78Z"/>' \
				+ _s(FLAME, "translate(42 46) scale(.66)") + _s(GLINT, "translate(66 30) scale(.72)")
		"pyro_embers":
			return _s(HEART, "translate(48 54) scale(.76)") + _s(FLAME, "translate(48 34) scale(.60)")
		"pyro_smoke":
			return '<circle cx="48" cy="48" r="28" fill="url(#obsidian)" stroke="#ff8844" stroke-width="2.8"/>' \
				+ _s(WING, "translate(48 50) scale(.68)") + _s(FLAME, "translate(30 62) scale(.42)")
		"pyro_flare":
			return _s(BOLT, "translate(44 48) rotate(18) scale(.86)") + _s(FLAME, "translate(64 32) scale(.44)")
		"pyro_ash_step":
			return _s(BOOT, "translate(44 54) scale(.84)") + _s(FLAME, "translate(66 44) rotate(22) scale(.50)")
		"pyro_crucible":
			return _s(URN, "translate(48 54) scale(.88)") + _s(FLAME, "translate(48 26) scale(.54)")
		"pyro_wildfire":
			return _o('<path fill="url(#fire)" d="M48 10L53 26H43Z"/>', 6) + _s(FLAME, "translate(48 54) scale(.72)")
		"pyro_sunforge":
			return _s(ANVIL, "translate(48 64) scale(.82)") + '<circle cx="48" cy="30" r="14" fill="url(#fire)" stroke="#ffef9e" stroke-width="2.6"/>' \
				+ _s(GLINT, "translate(48 30) scale(.8)")
		# --- Necromancy (+8) ---
		"necro_dust":
			return _s(URN, "translate(48 52) scale(.82)") + _s(GLINT, "translate(30 26) scale(.55)") + _s(GLINT, "translate(66 28) scale(.65)")
		"necro_sinew":
			return _s(CHAIN_LINK, "translate(34 48) rotate(-32) scale(.82)") + _s(BONE, "translate(56 50) rotate(28) scale(.78)")
		"necro_chill":
			return _s(PRISM, "translate(48 48) scale(.84)") + _s(SKULL, "translate(48 50) scale(.48)")
		"necro_reap":
			return _s(SCYTHE, "translate(48 50) scale(.88)") + _s(DROPLET, "translate(68 62) scale(.38)")
		"necro_husk":
			return _s(SHIELD, "translate(48 50) scale(.82)") + _s(SKULL, "translate(48 50) scale(.52)")
		"necro_dirge":
			return _s(HOURGLASS, "translate(44 50) scale(.82)") + _s(BONE, "translate(62 30) rotate(45) scale(.48)")
		"necro_legion_stride":
			return _s(BOOT, "translate(44 56) scale(.78)") + _s(BANNER, "translate(60 36) scale(.54)")
		"necro_catacomb":
			return _s(PORTAL_ARCH, "translate(48 52) scale(.84)") + _s(SKULL, "translate(48 54) scale(.50)")
		# --- Marksman (+8) ---
		"mark_fletch":
			return _s(ARROW, "translate(40 50) rotate(-32) scale(.92)") + _s(WING, "translate(60 44) scale(.52)")
		"mark_keen":
			return _s(EYE, "translate(48 44) scale(.82)") + _s(ARROW, "translate(48 66) rotate(90) scale(.62)")
		"mark_brace":
			return _s(BOW, "translate(46 48) scale(.88)") + _s(HOURGLASS, "translate(66 50) scale(.44)")
		"mark_footwork":
			return _s(BOOT, "translate(46 56) scale(.84)") + _s(ARROW, "translate(52 28) rotate(72) scale(.66)")
		"mark_barbed":
			return _s(ARROW, "translate(48 48) rotate(40) scale(.98)") + _s(DROPLET, "translate(32 64) scale(.44)")
		"mark_quiver":
			return _s(ARROW, "translate(34 48) rotate(-14) scale(.80)") + _s(ARROW, "translate(48 48) scale(.84)") + _s(ARROW, "translate(62 48) rotate(14) scale(.80)")
		"mark_breeze":
			return _s(WING, "translate(36 44) rotate(-18) scale(.78)") + _s(ARROW, "translate(58 54) rotate(55) scale(.76)")
		"mark_hawk":
			return _s(EYE, "translate(48 34) scale(.66)") + _s(BOW, "translate(50 62) rotate(-90) scale(.66)") + _s(GLINT, "translate(48 16) scale(.65)")
		# --- Assassin (+7) ---
		"asn_step":
			return _s(BOOT, "translate(48 54) scale(.86)") + '<path fill="#38e8d4" opacity="0.55" d="M18 76H78L68 84H28Z"/>'
		"asn_nick":
			return _s(DAGGER, "translate(46 48) rotate(32) scale(.92)") + '<circle cx="66" cy="30" r="8" fill="url(#emerald)" stroke="#102b20" stroke-width="2.2"/>'
		"asn_feint":
			return _s(DAGGER, "translate(36 48) rotate(-25) scale(.82)") + _s(WING, "translate(62 46) scale(.58)")
		"asn_wrist":
			return _s(GAUNTLET, "translate(44 54) scale(.72)") + _s(DAGGER, "translate(62 34) rotate(38) scale(.68)")
		"asn_cloak":
			return '<path fill="url(#obsidian)" stroke="#38e8d4" stroke-width="2.6" d="M48 16L76 76H20Z"/>' + _s(SHIELD, "translate(48 54) scale(.54)")
		"asn_artery":
			return _s(DAGGER, "translate(48 44) rotate(-42) scale(.88)") + _s(DROPLET, "translate(60 66) scale(.50)") + _s(DROPLET, "translate(36 68) scale(.34)")
		"asn_viper":
			return _s(EYE, "translate(48 34) scale(.68)") + _s(DAGGER, "translate(36 62) rotate(-30) scale(.64)") + _s(DAGGER, "translate(60 62) rotate(30) scale(.64)")
		# --- Dual Wield (+6) ---
		"dw_grip":
			return _s(SWORD, "translate(34 50) rotate(-18) scale(.78)") + _s(DAGGER, "translate(62 50) rotate(18) scale(.82)")
		"dw_parry":
			return _s(SWORD, "translate(48 48) rotate(-44) scale(.84)") + _s(SWORD, "translate(48 48) rotate(44) scale(.84)") + '<circle cx="48" cy="48" r="10" fill="#ff5c8a" stroke="#240b18" stroke-width="2.4"/>'
		"dw_tempo":
			return _s(HOURGLASS, "translate(48 48) scale(.76)") + _s(DAGGER, "translate(22 48) scale(.62)") + _s(DAGGER, "translate(74 48) scale(.62)")
		"dw_shears":
			return _s(AXE, "translate(44 48) rotate(-26) scale(.80)") + _s(DAGGER, "translate(58 50) rotate(32) scale(.84)")
		"dw_momentum":
			return _s(BOOT, "translate(36 58) scale(.72)") + _s(SWORD, "translate(60 40) rotate(35) scale(.76)")
		"dw_frenzy":
			return _s(CROWN, "translate(48 22) scale(.58)") + _s(AXE, "translate(34 58) rotate(-24) scale(.72)") + _s(SWORD, "translate(62 58) rotate(24) scale(.72)")
		# --- Martial (+8) ---
		"mar_grit":
			return _s(GAUNTLET, "translate(48 52) scale(.88)") + _s(HEART, "translate(48 46) scale(.42)")
		"mar_heft":
			return _s(MAUL, "translate(48 50) rotate(-22) scale(.92)") + _s(GLINT, "translate(68 28) scale(.72)")
		"mar_footing":
			return _s(BOOT, "translate(36 56) scale(.72)") + _s(ANVIL, "translate(58 60) scale(.56)")
		"mar_pommel":
			return _s(SWORD, "translate(48 46) rotate(135) scale(.92)") + _s(BOLT, "translate(32 30) scale(.52)")
		"mar_shield_rim":
			return _s(SHIELD, "translate(48 50) scale(.92)") + _o('<path fill="url(#gold)" d="M48 10L51 19H45Z"/>', 6)
		"mar_vanguard":
			return _s(BANNER, "translate(50 48) scale(.88)") + _s(SHIELD, "translate(36 58) scale(.54)")
		"mar_cleave_arc":
			return '<path fill="none" stroke="url(#gold)" stroke-width="5" d="M16 66A36 36 0 0 1 80 34"/>' + _s(AXE, "translate(52 52) rotate(32) scale(.86)")
		"mar_warlord":
			return _s(CROWN, "translate(48 24) scale(.64)") + _s(MAUL, "translate(48 58) rotate(20) scale(.78)") + _s(SHIELD, "translate(32 60) scale(.46)")
		# --- Vitality (+7) ---
		"vit_marrow":
			return _s(HEART, "translate(48 50) scale(.84)") + _s(BONE, "translate(48 52) rotate(-22) scale(.64)")
		"vit_breath":
			return _s(WING, "translate(34 48) scale(.64)") + _s(WING, "translate(62 48) scale(-.64 .64)") + '<circle cx="48" cy="52" r="10" fill="url(#emerald)" stroke="#0f3b26" stroke-width="2.4"/>'
		"vit_briar":
			return _s(SHIELD, "translate(48 50) scale(.78)") + _o('<path fill="url(#emerald)" d="M48 8L53 22H43Z"/>', 5)
		"vit_vigil":
			return _s(EYE, "translate(48 38) scale(.72)") + _s(HEART, "translate(48 64) scale(.50)")
		"vit_resilience":
			return _s(ANVIL, "translate(48 60) scale(.78)") + _s(HEART, "translate(48 36) scale(.54)")
		"vit_vigor":
			return _s(HEART, "translate(44 52) scale(.86)") + _s(BOLT, "translate(62 36) scale(.58)")
		"vit_bastion":
			return _s(SHIELD, "translate(48 50) scale(.94)") + _s(HEART, "translate(48 48) scale(.48)") + _s(CROWN, "translate(48 18) scale(.48)")
		# --- Peddler (+5) ---
		"ped_coin":
			return _s(COIN, "translate(38 56) scale(.78)") + _s(COIN, "translate(60 40) scale(.66)")
		"ped_scale":
			return _s(SCROLL, "translate(44 52) scale(.76)") + _s(COIN, "translate(64 62) scale(.54)")
		"ped_tongs":
			return _s(ANVIL, "translate(48 62) scale(.76)") + _s(COIN, "translate(48 30) scale(.58)")
		"ped_ledger":
			return _s(SCROLL, "translate(48 50) scale(.92)") + _s(DIE, "translate(66 64) scale(.44)")
		"ped_broker":
			return _s(CHEST, "translate(48 58) scale(.82)") + _s(EYE, "translate(48 26) scale(.56)")
		# --- Portals (+5) ---
		"por_compass":
			return _s(COMPASS, "translate(48 50) scale(.82)") + _s(TOTEM, "translate(48 50) scale(.44)")
		"por_stride":
			return _s(PORTAL_ARCH, "translate(44 50) scale(.76)") + _s(BOOT, "translate(62 60) scale(.56)")
		"por_ward":
			return _s(PORTAL_ARCH, "translate(48 50) scale(.84)") + _s(SHIELD, "translate(48 54) scale(.50)")
		"por_spoils":
			return _s(TOTEM, "translate(36 52) scale(.72)") + _s(COIN, "translate(62 56) scale(.62)")
		"por_mastery":
			return _s(PORTAL_ARCH, "translate(48 52) scale(.86)") + _s(CROWN, "translate(48 20) scale(.56)") + _s(TOTEM, "translate(48 56) scale(.42)")
		# --- Attunement (+3) ---
		"att_clarity":
			return _s(PRISM, "translate(48 48) scale(.82)") + _s(COMPASS, "translate(48 48) scale(.54)")
		"att_focus":
			return _s(EYE, "translate(48 48) scale(.86)") + _s(COIN, "translate(48 74) scale(.40)")
		"att_nexus":
			return _s(COMPASS, "translate(48 48) scale(.88)") + _s(PRISM, "translate(48 48) scale(.52)") + _s(GLINT, "translate(24 24) scale(.7)")
	return ""
