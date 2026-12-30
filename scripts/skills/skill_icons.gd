extends RefCounted
## Enamel miniatures for the Armory, skill bar and inventory. All drawing is in
## 96-unit plates. Rasterize at double size once per design, before mipmapping.
const Skills = preload("res://scripts/skills/skill_rules.gd")
static var _icons: Dictionary[String, Texture2D] = {}

static func icon(id: String) -> Texture2D:
	if _icons.has(id): return _icons[id]
	var subject := _figure(id)
	if subject.is_empty(): return null
	var tint := Skills.color(id)
	var svg := PLATE % [tint.darkened(0.42).to_html(false), tint.to_html(false), subject]
	var image := Image.new()
	if image.load_svg_from_string(svg, 2.0) != OK:
		push_error("Cannot draw skill: " + id)
		return null
	image.fix_alpha_edges()
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	_icons[id] = texture
	return texture

const PLATE := """<svg xmlns="http://www.w3.org/2000/svg" width="96" height="96" viewBox="0 0 96 96">
<defs>
 <radialGradient id="well"><stop stop-color="#%s"/><stop offset="1" stop-color="#0b1019"/></radialGradient>
 <linearGradient id="steel" x2="0.3" y2="1"><stop stop-color="#fffce5"/><stop offset="0.45" stop-color="#d3faff"/><stop offset="1" stop-color="#699bc7"/></linearGradient>
 <linearGradient id="gold" x2="0" y2="1"><stop stop-color="#fff6bf"/><stop offset="0.5" stop-color="#ffc65f"/><stop offset="1" stop-color="#c6632a"/></linearGradient>
 <linearGradient id="fire" x2="0" y2="1"><stop stop-color="#ce2437"/><stop offset="0.45" stop-color="#ff5419"/><stop offset="1" stop-color="#ffcf33"/></linearGradient>
 <linearGradient id="bone" x2="0.3" y2="1"><stop stop-color="#fffef1"/><stop offset="0.6" stop-color="#efdbac"/><stop offset="1" stop-color="#998477"/></linearGradient>
 <linearGradient id="spirit" x2="0" y2="1"><stop stop-color="#dffff0"/><stop offset="0.4" stop-color="#48efbf"/><stop offset="1" stop-color="#197285"/></linearGradient>
</defs>
<path fill="url(#well)" stroke="#070c13" stroke-width="3" d="M10 2H86L94 10V86L86 94H10L2 86V10Z"/>
<path fill="none" stroke="#%s" stroke-opacity="0.58" stroke-width="2" d="M13 4H83L92 13V83L83 92H13L4 83V13Z"/>
<g stroke-linejoin="round" stroke-linecap="round">%s</g>
<path fill="url(#gold)" d="M3 19V10L10 3H19Q7 7 3 19M77 3H86L93 10V19Q89 7 77 3M93 77V86L86 93H77Q89 89 93 77M19 93H10L3 86V77Q7 89 19 93"/>
</svg>"""

# Motifs share a pivot: a fan, volley or complete orbit can use a single cut.
static func _stamp(art: String, transform: String) -> String:
	return '<g transform="%s">%s</g>' % [transform, art]

static func _mirror(half: String) -> String:
	return half + _stamp(half, "translate(96 0) scale(-1 1)")

static func _orbit(art: String, count: int) -> String:
	var result := ""
	for i in count:
		result += _stamp(art, "rotate(%s 48 48)" % (360.0 * i / count))
	return result

const GLINT := '<path fill="#fffdd9" d="M0 -12L2 -2L9 0L2 2L0 12L-2 2L-9 0L-2 -2Z"/>'
const KNIFE := """
<path fill="url(#gold)" stroke="#181423" stroke-width="3" d="M-4 -21H4V-5L7 0L0 7L-7 0L-4 -5Z"/>
<path fill="url(#steel)" stroke="#0b1b33" stroke-width="3" d="M0 -65L10 -28L5 -18H-5L-10 -28Z"/>
<path fill="#456b91" d="M0 -57L8 -28L0 -21Z"/>
<path fill="#fffde1" d="M0 -62L-5 -27L0 -20L-8 -27Z"/>
<path fill="url(#gold)" d="M-13 -24L0 -20L13 -24L9 -16H-9Z"/>
<circle r="3" fill="#341e26"/>"""
const ARROW := """
<path fill="url(#gold)" d="M-3 -42L-8 -49V-66L0 -59L8 -66V-49L3 -42V-16H-3Z"/>
<path fill="#fffac8" d="M-1 -60H1V-19H-1Z"/>
<path fill="url(#steel)" stroke="#101d2b" stroke-width="2" d="M0 0L-11 -24L0 -20L11 -24Z"/>
<path fill="#5689a8" d="M0 -5V-19L9 -22Z"/>"""
const FLAME := """
<path fill="url(#fire)" d="M0 0Q-24 -6 -15 -30L-10 -21Q-13 -37 3 -55Q-1 -40 8 -31L11 -38Q26 -13 0 0"/>
<path fill="#fff19a" d="M0 -2Q-13 -9 -8 -23L-3 -15L2 -36Q3 -24 9 -20Q11 -8 0 -2"/>
<path fill="#fffef0" d="M0 -3Q-6 -9 1 -18L5 -10Z"/>"""
const WING := """
<path fill="url(#fire)" d="M48 58C27 60 12 47 10 27L22 39Q9 19 12 8L40 37L45 22L45 48Z"/>
<path fill="#ffe76c" d="M46 49L17 22Q24 39 36 46L20 40Q30 53 46 55Z"/>
<path fill="#ee5a26" d="M38 57Q25 62 12 51Q17 63 30 65L21 73Q40 69 43 58Z"/>"""
const RIB := """
<path fill="url(#bone)" stroke="#15232c" stroke-width="2" d="M28 79L18 81C4 56 10 25 37 11Q16 37 26 66L31 71Z"/>
<path fill="#ffffe7" d="M16 61Q10 36 33 16Q17 37 16 61"/>
<path fill="url(#bone)" stroke="#15232c" stroke-width="2" d="M43 84L33 81Q14 39 46 16Q31 43 41 71L46 76Z"/>
<path fill="#ffffe7" d="M32 65Q20 37 44 19Q31 34 32 65"/>"""
const SHARD := """
<path fill="url(#bone)" stroke="#14202d" stroke-width="2.5" d="M0 0L-6 28Q-16 34 -9 41L0 40L6 44Q16 39 7 31L6 16L3 20Z"/>
<path fill="#fffbe5" d="M0 7L0 31L-8 38L-4 28Z"/>
<path fill="#50edc0" d="M-4 44L0 61L4 46Z"/>"""

const SENTINEL := """
<path fill="url(#steel)" stroke="#101a30" stroke-width="3" d="M-28 32L-24 16L-10 10H10L24 16L28 32L0 38Z"/>
<path fill="#234263" d="M-23 21L0 30L23 21L17 32L0 36L-17 32Z"/>
<path fill="url(#gold)" stroke="#181b2b" stroke-width="3" d="M-17 6V-13Q-17 -25 0 -29Q17 -25 17 -13V6L0 24Z"/>
<path fill="#102038" d="M-15 -7L0 -2L15 -7V0L4 5L2 18H-2L-4 5L-15 0Z"/>
<path fill="#e1fffb" d="M-13 -4L-4 -1V2L-11 0ZM13 -4L4 -1V2L11 0Z"/>
<path fill="url(#steel)" d="M0 -35L5 -28L2 -7L0 -2L-2 -7L-5 -28Z"/>"""
const PINION := """
<path fill="url(#steel)" stroke="#102444" stroke-width="2" d="M44 53C39 27 26 37 8 11Q8 34 26 40L10 35Q14 49 31 52L17 51Q24 63 39 64Z"/>
<path fill="#fffde1" d="M8 11Q22 29 36 33L23 30ZM11 36L32 45L22 44ZM18 52L35 56L27 57Z"/>
<path fill="#4b8ab2" d="M19 30L38 39L41 47ZM24 46L40 50L39 55ZM29 58L39 59L37 62Z"/>
<path fill="#9aeaf9" d="M16 62Q30 76 38 67L28 84L29 74ZM29 12L35 18L34 27L26 20Z"/>"""

const COMET := """
<path fill="url(#fire)" d="M-10 4Q-21 -11 -36 -51Q-27 -39 -19 -36Q-23 -45 -35 -58Q-12 -47 -4 -30L-3 -39Q10 -24 11 -3Z"/>
<path fill="#ffcf43" d="M-8 4Q-10 -17 -26 -37L-11 -25L-17 -40Q4 -20 7 -2Z"/>
<circle r="13" fill="#ff6b25" stroke="#631624" stroke-width="2"/>
<circle r="10" fill="#ffdf56"/><path fill="#fffde6" d="M-6 3L-7 -5L-3 -9L4 -7L8 1L4 6L0 3L0 -2Z"/>"""
const LINK := """
<rect x="-7" y="-12" width="14" height="24" rx="7" fill="none" stroke="#071a28" stroke-width="9"/>
<rect x="-7" y="-12" width="14" height="24" rx="7" fill="none" stroke="url(#steel)" stroke-width="5"/>"""

static func _figure(id: String) -> String:
	match id:
		"throw":
			return """
<path fill="#f0ad51" d="M7 58L33 18L44 13L7 58M29 88L63 55L76 48L57 72Z"/>
<path fill="#fff2ae" d="M7 73L34 39L35 48M32 75L69 43L62 55Z"/>""" + _stamp(KNIFE, "translate(21 76) rotate(45) scale(1.42)") + _stamp(GLINT, "translate(62 19)")
		"fan_of_knives":
			var fan := '<path fill="#63d6df" d="M11 34Q48 -5 85 34Q48 5 11 34M21 67L48 76L75 67L48 88Z"/>'
			for angle: int in [-60, 60, -30, 30, 0]:
				var size := 1.04 - absf(angle) * 0.0055
				fan += _stamp(KNIFE, "translate(48 76) rotate(%d) scale(%s)" % [angle, size])
			return fan
		"ember_edge":
			return """
<path fill="url(#fire)" d="M24 71Q8 51 23 29L24 45Q41 32 36 13Q49 20 46 32L69 8L84 14L82 38L74 34Q70 53 82 49Q65 74 43 70Z"/>
<path fill="#ffe455" d="M25 62L42 29L42 44L75 16L58 53L73 47Q62 68 36 64Z"/>
<path fill="#fffede" stroke="#7f2424" stroke-width="3" d="M26 57L65 16L84 10L78 31L39 70Z"/>
<path fill="url(#gold)" d="M33 63L81 14L76 30L39 68Z"/>
<path fill="url(#gold)" stroke="#471727" stroke-width="3" d="M30 60L19 49L10 50L17 59L24 65L9 78L17 86L31 72L38 81L50 84L47 74Z"/>
<path fill="#ec3e17" d="M23 64L30 57L38 67L30 73Z"/>""" + _stamp(GLINT, "translate(66 19)")
		"earthsplitter":
			return """
<path fill="#ba7040" d="M7 60L21 42L42 35L20 66L36 70L18 86H8ZM86 84H60L76 60L61 39L77 43L88 55Z"/>
<path fill="url(#gold)" d="M6 55L27 49L17 61L7 65ZM22 41L39 36L31 45L12 49ZM64 41L80 43L88 55L75 51ZM77 58L88 64L69 81Z"/>
<path fill="#fb6826" d="M43 84L20 84L49 60L30 59L51 30L44 52L67 51Z"/>
<path fill="#fff7ac" d="M36 86L56 57L37 56L49 37L43 53L63 54Z"/>
<path fill="#ffb955" d="M48 40L22 13L42 27L48 6L54 26L75 13ZM14 36L9 21L22 28ZM77 37L82 27L88 29Z"/>""" + _stamp(GLINT, "translate(48 34) scale(1.5)")
		"whirling_axe":
			return _orbit('<path fill="url(#gold)" d="M7 58C-1 17 45 -11 76 20L81 12L84 37L59 30L68 25C42 1 11 24 7 58"/>', 2) + """
<g transform="rotate(35 48 48)">
<path stroke="#20151b" stroke-width="3" fill="url(#gold)" d="M43 12H53V71L57 79L48 86L39 79L43 71Z"/>
<path fill="#692c1e" d="M43 50L53 55V61L43 56ZM43 60L53 65V71L43 66Z"/>
<path stroke="#19182b" stroke-width="3" fill="url(#steel)" d="M39 22L61 25L71 17Q86 36 70 58Q59 37 39 40Z"/>
<path fill="#496481" d="M51 27L65 24Q72 33 66 47L52 37Z"/>
<path fill="#fffdec" d="M72 22Q83 40 70 54Q77 38 72 22Z"/>
<path fill="url(#gold)" d="M40 18H55V43H40Z"/><circle fill="#60332b" cx="48" cy="31" r="4"/>
</g>"""
		"blade_dance":
			return """
<path fill="#ba345e" d="M11 53Q24 20 77 12Q33 35 11 53M76 37Q29 25 9 27Q65 39 76 37M24 88Q79 60 89 18Q61 52 24 88"/>
<path fill="url(#steel)" d="M6 60Q19 15 82 9Q42 21 6 60M10 26Q74 21 87 78Q64 41 10 26M13 85Q46 70 88 18Q72 73 13 85"/>
<path fill="#ffc984" d="M21 55Q60 48 68 28Q59 53 21 55M65 73L81 82L75 68Z"/>""" + _stamp(GLINT, "translate(38 30)") + _stamp(GLINT, "translate(67 54) scale(1.2)")
		"earthquake":
			return """
<path fill="#e87128" d="M9 39L30 45L18 15L41 35L50 7L58 34L80 14L67 46L88 32L71 61L47 74L27 65Z"/>
<path fill="url(#gold)" d="M9 27L18 30L21 38L11 34ZM31 15L41 12L38 25ZM57 8L68 13L60 22ZM78 27L86 23L83 35Z"/>
<path fill="#fff09c" d="M17 48L39 50L30 28L48 42L59 24L57 49L76 43L48 64Z"/>
<path fill="#63362b" d="M8 62L28 51L44 58L30 83L12 77ZM65 51L87 57L84 75L71 81L50 59ZM33 82L48 62L67 84Z"/>
<path fill="#ffbc63" d="M8 62L28 51L44 58L28 67ZM65 51L87 57L68 64L50 59ZM38 76L48 62L61 77L49 80Z"/>
<path fill="#fff1c8" d="M33 44C-5 53 3 70 38 71C2 65 9 55 33 44M61 43C100 53 94 68 59 71C91 62 84 52 61 43"/>"""
		"impale":
			return """
<path fill="#f76255" d="M9 62L38 13L43 16ZM33 88L63 52L83 48ZM11 75L50 22L33 57Z"/>
<path fill="url(#gold)" stroke="#161622" stroke-width="3" d="M9 79L55 33L63 41L17 87Z"/>
<path fill="url(#steel)" stroke="#17203a" stroke-width="3" d="M88 8L72 45L45 51L48 27Z"/>
<path fill="#547491" d="M85 11L70 43L48 48Z"/>
<path fill="#fffad5" d="M10 80L49 39L51 41ZM48 29L85 11L52 32Z"/>
<path fill="#ff9661" d="M17 44C6 72 60 91 52 60C50 78 14 54 17 44M34 26C23 57 77 75 72 41C68 65 31 37 34 26"/>"""
		"bladestorm":
			return _orbit("""
<path fill="#58c8e9" d="M12 56Q0 15 44 6L34 12Q10 26 12 56"/>
<path fill="url(#steel)" stroke="#14253a" stroke-width="3" d="M15 41Q38 -3 80 24Q47 20 37 46L20 51Z"/>
<path fill="#557197" d="M19 41Q40 10 68 21Q43 21 34 43Z"/>
<path fill="url(#gold)" d="M16 35L39 46L36 53L32 49L26 60L19 56L24 45Z"/>""", 3) + _stamp(GLINT, "translate(48 48) scale(1.3)")
		"shield_ricochet":
			return """
<path fill="#54dce5" d="M8 30L23 18L84 37L65 68L88 80L54 81L43 53L55 60L70 43Z"/>
<path fill="#ddfffc" d="M8 26L23 19L77 36L23 24ZM83 38L65 68L74 43Z"/>
<circle cx="35" cy="56" r="28" fill="url(#gold)" stroke="#191b2c" stroke-width="3"/>
<circle cx="35" cy="56" r="21" fill="#18465f" stroke="#fff6ce" stroke-width="2"/>
<path fill="url(#steel)" d="M35 35L41 49L56 56L41 62L35 77L29 62L14 56L29 49Z"/>
<circle cx="35" cy="56" r="8" fill="url(#gold)" stroke="#254568" stroke-width="3"/>""" + _stamp(GLINT, "translate(78 38) scale(1.3)")
		"big_arrow":
			return """
<path fill="#74caff" d="M8 49L31 12L43 9ZM45 87L80 55L84 42ZM9 61L36 31L28 47ZM36 86L59 61L54 73Z"/>
<g transform="rotate(45 48 48)">
<path fill="url(#steel)" stroke="#112446" stroke-width="3" d="M48 49L32 68L32 82L39 75L34 87L34 95L48 86L62 95L62 87L57 75L64 82L64 68Z"/>
<path fill="#2984bc" d="M34 70L45 59V65L34 76ZM62 70L51 59V65L62 76ZM37 88L45 77V83ZM59 88L51 77V83Z"/>
<path fill="url(#gold)" stroke="#261c31" stroke-width="3" d="M43 24H53V89L48 97L43 89Z"/>
<path fill="#fffed2" d="M45 28H48V90L45 87Z"/>
<path fill="url(#steel)" stroke="#101932" stroke-width="3" d="M48 -2L69 40L54 34L48 45L42 34L27 40Z"/>
<path fill="#346298" d="M48 3L65 37L48 26V40L43 31L32 36Z"/>
<path fill="#fffde8" d="M48 3L48 26L32 36Z"/>
<path fill="url(#gold)" d="M48 10L53 29L48 37L43 29Z"/>
</g>""" + _stamp(GLINT, "translate(65 20) scale(.8)")
		"pyromancer":
			return """
<path fill="#ed5034" d="M7 49Q24 -16 78 24Q31 -3 7 49M11 62Q16 32 37 29Q20 38 11 62"/>
<path fill="url(#fire)" d="M8 71L24 78L19 65L36 75L35 57L46 71L54 61L58 77L84 69L73 80L88 83Q55 92 14 84Z"/>
<path fill="#fff7a1" d="M18 82L36 81L42 73L49 81L68 78L62 83Z"/>""" + _stamp(COMET, "translate(32 50) rotate(16) scale(.47)") + _stamp(COMET, "translate(78 34) rotate(-19) scale(.57)") + _stamp(COMET, "translate(58 52) rotate(-9) scale(1.02 .79)") + _stamp(GLINT, "translate(60 55) scale(.7)")
		"grapple_hook":
			return """
<path fill="#49bcb7" d="M9 48Q12 9 52 8Q19 17 9 48M47 86Q72 80 86 54Q84 83 47 86"/>""" + _stamp(LINK, "translate(20 74) rotate(34)") + _stamp(LINK, "translate(36 60) rotate(65)") + """
<path fill="url(#gold)" stroke="#151a2e" stroke-width="3" d="M32 52L64 21L74 30L44 63L32 66L29 59Z"/>
<path fill="url(#steel)" stroke="#10253a" stroke-width="3" d="M73 15L88 8L81 25Q89 66 49 68L43 73L48 47L56 56Q72 53 66 32Q45 25 40 41L49 49L23 54L28 48Q30 7 73 15Z"/>
<path fill="#357599" d="M84 13L78 24Q84 60 50 65L47 69L55 60Q78 55 70 28ZM29 50L35 43Q39 22 63 26Q40 16 29 50Z"/>
<path fill="url(#gold)" stroke="#332339" stroke-width="2" d="M30 48L49 67L41 70L26 55ZM48 31L63 46L70 35L59 24Z"/>
<circle fill="#184453" stroke="#ffe398" stroke-width="3" cx="59" cy="35" r="6"/>""" + _stamp(GLINT, "translate(70 18) scale(.9)")
		"arrow_rain":
			return """
<path fill="#7fbba8" d="M25 8L8 51L12 31ZM53 12L23 71L42 21ZM86 34L68 87L83 59Z"/>
<path fill="#f6cf67" d="M17 83L25 82L18 68L31 80L48 73L41 82L62 86L33 88Z"/>""" + _stamp(ARROW, "translate(12 65) rotate(21) scale(.86)") + _stamp(ARROW, "translate(58 75) rotate(21) scale(.94)") + _stamp(ARROW, "translate(32 84) rotate(21) scale(1.18)")
		"barrage":
			return """
<path fill="#62d2a0" d="M11 38L62 28L54 34ZM7 59L64 57L37 62ZM9 13L42 17L15 20ZM9 80L39 74L27 81Z"/>""" + _stamp(ARROW, "translate(74 18) rotate(-99) scale(.83)") + _stamp(ARROW, "translate(74 78) rotate(-81) scale(.83)") + _stamp(ARROW, "translate(91 48) rotate(-90) scale(1.21)")
		"meteor":
			return """
<path fill="url(#fire)" d="M12 56L24 19L28 35L57 8L52 22L88 7L76 32L88 27L60 60L78 58L44 82Z"/>
<path fill="#ffdb49" d="M16 62L44 22L42 36L81 13L61 44L74 37L43 73Z"/>
<path fill="#fffab5" d="M22 57L70 21L40 70Z"/>
<path fill="#722034" stroke="#ff7933" stroke-width="5" d="M10 63L19 45L37 40L53 51L56 67L41 82L19 79Z"/>
<path fill="#f36825" d="M14 61L28 52L42 56L36 70L33 58L26 57ZM32 79L20 65L33 72L52 60Z"/>
<path fill="#fff2a1" d="M16 56L22 46L37 43L48 50L33 48L25 50ZM61 73L80 64L68 74ZM8 34L20 22L11 41Z"/>"""
		"fire_tornado":
			return """
<path fill="url(#fire)" d="M48 86C70 69 36 68 34 58Q25 45 19 27L29 33L27 12L41 29L56 6L55 25L78 13L64 42L71 41Q58 55 61 65Q69 84 48 86"/>
<path fill="#ffe25b" d="M53 73L47 48L29 27L44 35L52 19L55 37L72 25L58 57Z"/>
<path fill="#f26524" d="M12 43C-9 23 40 9 67 10C16 20 9 37 24 37ZM22 65C4 49 45 42 64 41L29 56L42 59Z"/>
<path fill="#fff5ad" d="M9 34C26 48 94 23 78 12C116 31 22 62 9 34M20 58C40 67 88 44 79 33C99 50 43 78 20 58M34 72Q73 70 74 56Q77 81 34 72M32 87Q68 80 65 69Q79 87 32 87"/>"""
		"fire_nova":
			return _orbit('<path fill="url(#fire)" d="M29 28Q44 21 48 6L52 17L62 8L56 20L66 23L56 28Z"/><path fill="#ffe252" d="M36 26L48 14L49 21L57 18L53 27Z"/>', 6) + """
<circle cx="48" cy="48" r="26" fill="#722131" stroke="#fff295" stroke-width="5"/>
<path fill="#ff6830" d="M48 22L54 41L74 48L54 54L48 74L42 54L22 48L42 41Z"/>""" + _stamp(GLINT, "translate(48 48) scale(1.75)")
		"flame_wall":
			return _mirror(_stamp(FLAME, "translate(21 73) scale(.84 1.08)")) + _stamp(FLAME, "translate(48 79) scale(1.17 1.3)") + """
<path fill="#773036" stroke="#ff9236" stroke-width="3" d="M9 57H31V69H9ZM34 57H60V69H34ZM63 57H87V69H63ZM9 72H19V84H9ZM22 72H45V84H22ZM48 72H73V84H48ZM76 72H87V84H76Z"/>
<path fill="#ffde5f" d="M8 54H88L79 61L62 58L52 66L45 59L23 62Z"/>"""
		"phoenix":
			return _mirror(WING) + """
<path fill="url(#fire)" d="M37 45L42 35L49 13L53 22L63 30L53 31L58 49L64 82L52 69L48 90L42 67L32 82Z"/>
<path fill="#fff6ad" d="M36 36L45 43L45 30L49 21L60 28L51 29L53 43L62 34L51 56L48 75L44 55Z"/>
<path fill="#5f1428" d="M48 24L53 26L49 28Z"/>"""
		"bone_prison":
			return """
<path fill="url(#spirit)" d="M9 78Q49 95 87 78Q76 59 48 76Q19 60 9 78M32 47Q48 16 64 47L48 71Z"/>
<path fill="#20313b" d="M39 44L47 48L44 54ZM57 44L49 48L52 54Z"/>""" + _mirror(RIB)
		"bone_shrapnel":
			return """
<path fill="#5adcb7" d="M48 86L7 56L29 66L21 46L43 64L48 45L53 64L74 45L67 67L88 56Z"/>
<path fill="#fff9d7" d="M11 37L19 42L12 44ZM26 9L36 14L31 20ZM67 12L62 27L60 17ZM84 43L89 37L89 45ZM41 84L22 80L19 73ZM62 79L82 70L74 80Z"/>""" + _mirror(_stamp(SHARD, "translate(8 18) rotate(-31) scale(.93)")) + _stamp(SHARD, "translate(48 6) scale(1.21)")
		"raise_dead":
			return """
<path fill="url(#spirit)" d="M20 74L9 41L24 51L26 15L35 40L46 8L57 41L78 17L71 52L88 38L78 73Z"/>
<g fill="url(#bone)" stroke="#162433" stroke-width="3">
<path d="M39 83L38 59L29 51L34 40L59 36L69 49L59 61L63 83Z"/>
<path d="M29 53L16 42L18 31L27 39L37 43ZM33 41L24 23L29 12L34 21L42 39ZM43 38L39 17L46 7L50 17L52 37ZM53 37L56 18L65 12L65 25L62 38ZM61 40L71 25L80 23L78 34L68 49Z"/>
<path fill="none" d="M38 59L59 61M48 64L49 79M29 30L36 27M42 25L50 24M55 28L63 29M67 33L74 37"/>
</g>
<path fill="#244752" stroke="#a1ffcc" stroke-width="2" d="M8 84L20 71L32 76L39 70L65 76L74 68L88 84Z"/>"""
		"soul_harvest":
			return _mirror("""
<path fill="url(#spirit)" d="M44 79C4 74 12 42 27 31Q36 24 23 14Q53 16 37 40Q12 61 44 79M23 76Q4 68 9 37Q12 28 7 21Q27 32 15 46Q10 60 23 76"/>
<path fill="#c1ffe5" d="M24 60Q18 41 32 33Q29 44 24 60"/>""") + """
<path fill="url(#fire)" stroke="#23172b" stroke-width="3" d="M48 86C41 76 22 65 31 51Q39 39 48 51Q57 39 65 51C74 65 55 76 48 86"/>
<path fill="#ffe9ab" d="M34 61Q35 46 45 54L39 56L39 66Z"/>""" + _stamp(GLINT, "translate(48 30)")
		"the_boys":
			return _mirror(_stamp(SENTINEL, "translate(24 38) scale(.70)")) + _stamp(SENTINEL, "translate(48 49)") + _stamp(GLINT, "translate(48 76) scale(.65)")
		"ambush":
			return """
<path fill="#8656be" d="M11 66Q24 53 14 23Q31 38 25 55ZM66 58Q81 47 82 16Q95 39 66 58M65 74L87 56Q83 72 65 74"/>
<path fill="#100f24" stroke="#b49bfa" stroke-width="3" d="M9 71Q17 57 21 35Q25 17 45 8Q71 21 70 53L77 65L47 85Z"/>
<path fill="#654995" d="M12 67L24 38Q26 19 45 10L64 35L46 24L20 52L29 49ZM43 60L63 45L52 68Z"/>
<path fill="#efe8ff" d="M23 43L45 17L58 30L45 23ZM31 37L43 41L40 45ZM59 35L47 41L49 45Z"/>
<path fill="#be75ef" d="M25 50L45 55L61 47L45 63Z"/>""" + _stamp(KNIFE, "translate(21 79) rotate(59) scale(1.12 .98)") + _stamp(GLINT, "translate(75 46) scale(.72)")
		"fly":
			return _mirror(PINION) + """
<path fill="url(#gold)" stroke="#243252" stroke-width="2" d="M48 6L64 45L54 39L48 84L42 39L32 45Z"/>
<path fill="#fffde8" d="M48 10V60L44 33L37 40Z"/>
<path fill="#80d8fa" d="M42 85L37 77L41 68ZM54 85L59 77L55 68Z"/>""" + _stamp(GLINT, "translate(48 37) scale(.7)")
		"avatar":
			return _orbit('<path fill="url(#gold)" d="M48 5L53 22H43Z"/>', 12) + """
<circle cx="48" cy="44" r="27" fill="#2c4663" stroke="#ffdb7d" stroke-width="4"/>""" + _mirror("""
<path fill="url(#steel)" stroke="#112443" stroke-width="2" d="M48 89L10 73L15 53L33 48L48 62Z"/>
<path fill="#3c6589" d="M13 72L18 61L41 72L21 68L38 82ZM21 55L32 51L39 63Z"/>
<path fill="#fffde4" d="M15 54L32 49L34 53L14 61Z"/>""") + """
<path fill="url(#steel)" stroke="#122345" stroke-width="3" d="M48 10L55 31L71 20L65 46L61 56L48 69L35 56L31 46L25 20L41 31Z"/>
<path fill="#325678" d="M30 29L45 39L48 60L51 39L66 29L62 46L55 49L56 57L48 64L40 57L41 49L34 46Z"/>
<path fill="#fff9c0" d="M34 39L44 43L45 47L36 44ZM62 39L52 43L51 47L60 44Z"/>
<path fill="url(#gold)" d="M48 12L53 31L48 40L43 31ZM48 67L58 74L48 87L38 74Z"/>""" + _stamp(GLINT, "translate(48 75) scale(.65)")
		"corpse_explosion":
			return _orbit('<path fill="#d83941" d="M21 25L36 29L32 12L43 23L50 6L56 30L67 18L65 33Z"/><path fill="#ffb23b" d="M34 29L50 17L53 30L59 29L47 43Z"/>', 4) + """
<path fill="url(#bone)" stroke="#301932" stroke-width="3" d="M25 50Q20 26 44 22L50 35L46 42L54 36L51 22Q76 24 70 51L76 54L63 60L60 73L53 68L48 74L44 69L37 73L35 62L24 57Z"/>
<path fill="#481e34" d="M31 41L45 46Q41 60 32 53ZM64 40L52 46Q53 59 64 52ZM48 52L53 62L43 62Z"/>
<path fill="#ff5947" d="M34 46L42 48L38 51ZM62 46L54 48L58 51Z"/>
<path fill="#ffeba7" d="M8 18L21 23L18 30ZM69 20L80 8L76 21ZM15 78L24 71L25 80ZM77 69L89 76L82 78Z"/>"""
		"fireball":
			return _stamp(COMET, "translate(48 52) rotate(35) scale(1.15)") + _stamp(GLINT, "translate(68 28) scale(.75)")
		"fire_ray":
			return '<path fill="url(#fire)" stroke="#4c1317" stroke-width="2" d="M12 72L76 16L84 24L22 82Z"/><path fill="#fff39a" d="M18 74L79 20L82 23L21 77Z"/>' + _stamp(GLINT, "translate(74 24) scale(1.2)") + _stamp(GLINT, "translate(22 72) scale(.8)")
		"bone_spear":
			return _stamp('<path fill="url(#bone)" stroke="#14202d" stroke-width="2.5" d="M0 -34L9 -4L4 34H-4L-9 -4Z"/><path fill="#d5f9ff" d="M0 -28L3 -3V28H-3V-3Z"/>', "translate(48 48) rotate(45) scale(1.15)") + _stamp(GLINT, "translate(72 24) scale(.75)")
		"summon_demon":
			return """
<path fill="#200d14" stroke="#ff6b22" stroke-width="2" d="M12 12L26 42L10 48L24 58L18 76L44 62L52 62L78 76L72 58L86 48L70 42L84 12L66 36L56 44H40L30 36Z"/>
<path fill="#a31c1a" stroke="#180a10" stroke-width="3" d="M22 84L26 56L40 48H56L70 56L74 84Z"/>
<path fill="#ff6624" d="M27 59L40 53L36 66ZM69 59L56 53L60 66Z"/>
<path fill="#382d38" stroke="#130b12" stroke-width="3" d="M34 38Q34 22 48 20Q62 22 62 38L56 52H40Z"/>
<path fill="#523c40" stroke="#140c12" stroke-width="3" d="M35 30Q18 24 22 8Q31 18 39 24ZM61 30Q78 24 74 8Q65 18 57 24Z"/>
<path fill="#ff2618" d="M48 23L52 30L48 33L44 30Z"/>
<path fill="#ffd548" d="M38 35L45 37L43 40L38 38ZM58 35L51 37L53 40L58 38Z"/>
<path fill="#fff3d2" d="M41 44L43 49L45 44L48 49L51 44L53 49L55 44Z"/>
<path fill="url(#fire)" d="M74 22L86 14L82 42L70 74L64 70L72 40Z"/>
<path fill="#fff29a" d="M76 26L82 20L78 44L68 70Z"/>""" + _stamp(GLINT, "translate(80 18) scale(.7)")
		"temporal_afterimage":
			return """
<ellipse cx="48" cy="76" rx="32" ry="10" fill="none" stroke="#82e8ff" stroke-width="3" opacity="0.85"/>
<ellipse cx="48" cy="76" rx="22" ry="6" fill="none" stroke="#b98cff" stroke-width="2" opacity="0.9"/>
<g opacity="0.48">""" + _stamp(SENTINEL, "translate(32 45) scale(.86)") + """</g>
<g opacity="0.88">""" + _stamp(SENTINEL, "translate(56 47) scale(.94)") + """</g>
<circle cx="48" cy="20" r="9" fill="#182742" stroke="#82e8ff" stroke-width="2.5"/>
<path stroke="#fff5b0" stroke-width="2.5" stroke-linecap="round" d="M48 14V20L53 23"/>""" + _stamp(GLINT, "translate(74 26) scale(.7)")
		"spectral_orbit":
			return """
<ellipse cx="48" cy="48" rx="38" ry="15" transform="rotate(-28 48 48)" fill="none" stroke="#62f2ff" stroke-width="3"/>
<ellipse cx="48" cy="48" rx="38" ry="15" transform="rotate(28 48 48)" fill="none" stroke="#b67bff" stroke-width="3"/>
<ellipse cx="48" cy="48" rx="24" ry="24" fill="none" stroke="#ffd966" stroke-width="2.2" opacity="0.75"/>
<circle cx="48" cy="48" r="8" fill="#d6fcff" stroke="#244868" stroke-width="2"/>""" \
				+ _stamp(KNIFE, "translate(18 28) rotate(-32) scale(.82)") \
				+ _stamp(KNIFE, "translate(78 28) rotate(32) scale(.82)") \
				+ _stamp(KNIFE, "translate(20 70) rotate(-145) scale(.82)") \
				+ _stamp(KNIFE, "translate(76 70) rotate(145) scale(.82)") \
				+ _stamp(GLINT, "translate(48 14) scale(.75)")
	return ""
