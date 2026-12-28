extends "res://scripts/skills/skill_forms.gd"
## Large-scale sculpted 3D tableaux (solid + volumetric energy pairs).
## Footprints are unit XZ disks; heights are in metres unless scaled by size.

const FLAME := ["meteor", "fire_tornado", "fire_nova", "flame_wall", "phoenix", "ember_edge", "pyromancer"]
const GRAVE := ["bone_prison", "bone_shrapnel", "raise_dead", "soul_harvest", "corpse_explosion"]
const STONE := ["earthsplitter", "earthquake"]


static func shadow(id: String) -> Color:
	if id in FLAME: return Color("8f0d16")
	if id == "corpse_explosion": return Color("6f0d3a")
	if id in GRAVE or id == "ambush": return Color("1e0d42")
	if id in STONE: return Color("5a2210")
	if id == "grapple_hook": return Color("0b444c")
	if id in ["whirling_axe", "throw"]: return Color("6e2b14")
	return Color("0c2a52")


static func profile(id: String, kind: String) -> String:
	match kind:
		"bolt":
			return id if id in ["meteor", "whirling_axe", "shield_ricochet", "impale", "fan_of_knives",
				"barrage", "bone_shrapnel", "big_arrow", "grapple_hook"] else "throw"
		"slash": return "whirl" if id == "bladestorm" else "sear" if id in FLAME else "cut"
		"tell": return "sigil" if id in GRAVE else "target" if id == "arrow_rain" else "sun"
		"impact":
			if id == "ambush": return "ambush"
			return "flare" if id in FLAME else "shatter" if id in GRAVE or id in STONE else "spark"
		"storm":
			if id in ["arrow_rain", "phoenix", "bone_prison", "fire_tornado", "pyromancer", "fly"]: return id
			if id == "meteor": return "crater"
			return "faults" if id in STONE else "spiral"
		"ring":
			if id == "fan_of_knives": return "fan_ring"
			if id in STONE: return "quake"
			if id in FLAME: return "nova"
			if id == "ambush": return "cloak"
			if id == "avatar": return "ascend"
			if id in GRAVE: return "veil"
	return kind


## Returns {"solid": ArrayMesh or null, "energy": ArrayMesh or null}.
func build_pair(form: String) -> Dictionary:
	match form:
		"spark", "flare", "shatter": _burst(form)
		"ambush": _ambush()
		"cut", "whirl", "sear": _cut(form)
		"beam": _thread()
		"chain": _grapple(false)
		"mortar": _comet()
		"pyromancer": _fire_patch()
		"fly": _fly_wings()
		"line": _earthsplitter_line()
		"wall": _flame_wall()
		"summon": _reaper_wraith()
		"target", "sigil", "sun": _tell(form)
		"ring", "veil", "nova", "quake", "cloak", "ascend", "fan_ring": _wave(form)
		"arrow_rain": _arrow_rain()
		"phoenix": _phoenix_tableau()
		"bone_prison": _bone_prison()
		"fire_tornado", "spiral": _fire_tornado(form == "fire_tornado")
		"crater", "faults": _eruption(form == "crater")
		_: _bolt(form)
	return {
		"solid": _solid.to_mesh() if _solid.has_data() else null,
		"energy": _energy.to_mesh() if _energy.has_data() else null,
	}


# ==============================================================================
#  AMBUSH & AVATAR
# ==============================================================================

func _ambush() -> void:
	# Razor crossing 3D curved X-slash flared clearly toward attacker!
	for side: float in [-1.0, 1.0]:
		var pts: Array[Vector3] = []
		var rts: Array[Vector3] = []
		var ws: Array[float] = []
		for i in 13:
			var u := float(i) / 12.0
			var s := u * 2.0 - 1.0
			var arc_z := -0.45 - 0.16 * (1.0 - s * s)
			pts.append(Vector3(0.68 * side * s, 0.88 * s, arc_z))
			rts.append(Vector3(-0.88 * side, 0.68, 0.0).normalized())
			ws.append(0.28 * sin(u * PI))
		_use_energy(BURST, 0.35 + side * 0.25, E_WAKE)
		_ribbon(pts, rts, ws, 1.0, 0.65, 0.98, 0.2)
		_use_solid(BURST, 0.2, RADIANT)
		_tube(pts, [0.02, 0.045, 0.06, 0.055, 0.04, 0.03, 0.02, 0.03, 0.045, 0.05, 0.04, 0.025, 0.01], 5, 0.98, 0.94)


# ==============================================================================
#  GROUND TELLS & EXPANDING RINGS
# ==============================================================================

func _tell(form: String) -> void:
	# Crisp procedural arcane elemental targeting sigil (seed 30 selects sigil mode, NO clock bars!).
	_use_energy(SEAL, 30.0, E_GROUND)
	_uv_disc(1.0, 48, 0.02, 0.72 if form == "sun" else 0.68, 0.88)
	# Crisp beveled shrinking countdown perimeter ring!
	_use_energy(COUNTDOWN, 0.0, E_WAKE)
	_soft_ring(0.98, 0.052, 48, 0.045, 0.88, 0.92)
	# Raised 3D cardinal rune spikes anchoring the tell in physical space.
	var count := 4 if form == "target" else 6 if form == "sigil" else 8
	_use_solid(SEAL, 0.0, METAL if form == "sun" else RADIANT if form == "target" else BONE)
	for i in count:
		var ang := float(i) * TAU / float(count)
		var dir := _radial(ang)
		var side := dir.cross(Y).normalized()
		var p_out := dir * 0.96 + Y * 0.02
		var p_in := dir * 0.80 + Y * 0.07
		_bevel_blade(p_out, p_in, side * 0.036, 0.028, 0.68, 0.42)


func _wave(form: String) -> void:
	if form == "fan_ring":
		# Fan of Knives: crisp expanding double razor-steel wave + sweeping radial slash arcs!
		_use_energy(WAVE, 0.0, E_WAKE)
		_soft_ring(0.98, 0.24, 48, 0.08, 0.96, 0.92)
		_soft_ring(0.84, 0.16, 48, 0.36, 0.88, 0.80)
		for i in 16:
			var ang := float(i) * TAU / 16.0
			var dir := _radial(ang)
			var tan_v := dir.cross(Y).normalized()
			_use_energy(WAVE, float(i) * 0.31, E_WAKE)
			_ribbon(
				[dir * 0.72 - tan_v * 0.16 + Y * 0.12, dir * 0.96 + Y * 0.26, dir * 1.12 + tan_v * 0.18 + Y * 0.42],
				[tan_v, (tan_v + dir * 0.25).normalized(), tan_v],
				[0.14, 0.32, 0.10],
				0.98, 0.56, 0.92, 0.10
			)
		return
	if form == "cloak":
		# Ambush shadow-cloak: soft swirling violet-black mist curtain + shrinking ring (no hard cones!).
		_use_energy(WAVE, 0.0, E_MIST)
		var segs := 16
		for i in segs:
			var a := TAU * float(i) / float(segs)
			var d := _radial(a)
			var side := d.cross(Y).normalized()
			_use_energy(WAVE, float(i) * 0.41, E_MIST)
			_ribbon([d * 0.78 + Y * 0.02, d * 0.68 + Y * 0.95, d * 0.48 + Y * 1.95],
				[side, side, side], [0.22, 0.42, 0.14], 0.56, 0.18, 0.58, 0.0)
		_use_energy(COUNTDOWN, 0.0, E_WAKE)
		_soft_ring(0.98, 0.09, 36, 0.04, 0.78, 0.82)
		return
	if form == "ascend":
		# Avatar celestial silver pillar + sleek gleaming metallic halos!
		for i in 14:
			var a := TAU * float(i) / 14.0
			var d := _radial(a)
			var side := d.cross(Y).normalized()
			_use_energy(RIB, float(i) * 0.45, E_MIST)
			_ribbon([d * 0.92 + Y * 0.04, d * 0.90 + Y * 1.75, d * 0.84 + Y * 3.5],
				[side, side, side], [0.24, 0.28, 0.09], 0.72, 0.36, 0.62, 0.0)
		_use_solid(RIB, 0.0, METAL)
		for i in 3:
			var ring_pts: Array[Vector3] = []
			var ring_r: Array[float] = []
			var tilt := float(i - 1) * 0.26
			for j in 28:
				var a := TAU * float(j) / 28.0
				var p := Vector3(cos(a) * (0.94 + float(i) * 0.07), 0.65 + float(i) * 0.62 + sin(a) * tilt, sin(a) * (0.94 + float(i) * 0.07))
				ring_pts.append(p)
				ring_r.append(0.028)
			_tube(ring_pts, ring_r, 6, 0.68, 0.72, true)
		_use_energy(WAVE, 0.0, E_WAKE)
		_soft_ring(1.0, 0.14, 40, 0.04, 0.76, 0.80)
		return
	if form == "quake":
		# Earthquake: expanding basalt spikes with MOLTEN glowing bases and cool dark stone peaks!
		_use_energy(WAVE, 0.0, E_GROUND)
		_soft_ring(0.96, 0.16, 44, 0.04, 0.82, 0.84)
		_soft_ring(0.76, 0.09, 44, 0.03, 0.56, 0.52)
		for i in 22:
			var ang := float(i) * TAU / 22.0 + 0.13 * sin(float(i) * 3.7)
			var dir := _radial(ang)
			var foot := dir * (0.94 + 0.05 * sin(float(i) * 5.3))
			var rise := 0.86 + 0.54 * absf(sin(float(i) * 2.9))
			_use_solid(ROCK_WAVE, float(i) * 0.37, ROCK)
			_spike_boulder(foot - Y * 0.14, foot + Y * rise + dir * 0.16, 0.15 + 0.04 * absf(cos(float(i))), 6, float(i) * 1.4, 0.76, 0.10)
		return
	# Fire Nova / Corpse Explosion Veil:
	# Tall roaring licking 3D volumetric fire plumes surging outward around the ring!
	var is_fire := form == "nova"
	_use_energy(WAVE, 0.0, E_FIRE if is_fire else E_MIST)
	_soft_ring(0.95, 0.16, 44, 0.05, 0.82, 0.76)
	var plumes := 28 if is_fire else 22
	for i in plumes:
		var ang := float(i) * TAU / float(plumes)
		var dir := _radial(ang)
		var side := dir.cross(Y).normalized()
		var rise := (1.55 if is_fire else 1.25) + 0.65 * absf(sin(float(i) * 3.7))
		_use_energy(WAVE, float(i) * 0.43, E_FIRE if is_fire else E_MIST)
		_ribbon(
			[dir * 0.88 + Y * 0.02, dir * 0.96 + Y * rise * 0.52, dir * 1.06 + Y * rise],
			[side, (side + dir * 0.18).normalized(), side],
			[0.24, 0.32, 0.14],
			0.92, 0.28, 0.90, 0.10
		)
		if i % 2 == 0:
			_ribbon(
				[dir * 0.88 + Y * 0.02, dir * 0.95 + Y * rise * 0.45, dir * 1.04 + Y * rise * 0.90],
				[dir, dir, dir],
				[0.18, 0.24, 0.09],
				0.88, 0.22, 0.78, 0.08
			)


# ==============================================================================
#  EARTHSPLITTER (CRACKED MAGMA FISSURE + ERUPTING 3D BASALT MONOLITHS)
# ==============================================================================

func _earthsplitter_line() -> void:
	# Soft feathered linear glowing molten fissure trench (seed >= 50 selects linear fissure shader!).
	_use_energy(CRACK, 100.0, E_GROUND)
	var steps := 14
	var cs: Array[Vector3] = []
	var rs: Array[Vector3] = []
	var ws: Array[float] = []
	for i in steps + 1:
		var u := float(i) / float(steps)
		cs.append(-Z * u + X * sin(float(i) * 1.3) * 0.08)
		rs.append(X)
		ws.append(1.18)
	_ribbon(cs, rs, ws, 0.96, 0.96, 0.96, 0.96)
	# Erupting jagged closed 3D basalt rock spires bursting upward along both sides of the trench!
	for i in 12:
		var along := (float(i) + 0.5) / 12.0
		var s := -1.0 if i % 2 == 0 else 1.0
		var z_p := -along
		var x_p := s * (0.46 + 0.24 * absf(sin(float(i) * 2.1)))
		var h := 0.85 + 0.65 * absf(cos(float(i) * 1.7))
		_use_solid(CRACK, along, ROCK)
		_spike_boulder(
			Vector3(x_p, -0.18, z_p),
			Vector3(x_p + s * 0.28, h, z_p + 0.04 * sin(float(i))),
			0.24 + 0.08 * absf(sin(float(i) * 3.1)),
			6,
			float(i) * 2.3,
			0.62, # glowing magma base!
			0.12  # cool dark basalt peak!
		)


# ==============================================================================
#  FLAME WALL (MOLTEN COAL BED + THICK MULTI-LAYERED VOLUMETRIC FIRE SLABS)
# ==============================================================================

func _flame_wall() -> void:
	# Continuous soft feathered molten coal/lava bed running the exact span (seed >= 50 -> strip mode!).
	_use_energy(CRACK, 100.0, E_GROUND)
	var bed_c: Array[Vector3] = []
	var bed_r: Array[Vector3] = []
	var bed_w: Array[float] = []
	for i in 17:
		var u := float(i) / 16.0
		bed_c.append(-Z * u + Y * 0.02)
		bed_r.append(X)
		bed_w.append(0.88)
	_ribbon(bed_c, bed_r, bed_w, 0.94, 0.94, 0.95, 0.95)
	# Layered thick 3D volumetric fire curtains & billowing crossed flame columns along the wall!
	var pillars := 18
	for i in pillars:
		var u := (float(i) + 0.5) / float(pillars)
		var phase := float(i) * 2.39996
		var z_p := -u
		var x_jit := sin(phase) * 0.20
		var h := 0.86 + 0.28 * sin(phase * 1.9)
		# Main vertical billowing flame plume facing sideways (depth across X).
		_use_energy(WALL, phase, E_FIRE)
		_ribbon(
			[Vector3(x_jit, -0.02, z_p), Vector3(x_jit + 0.08 * cos(phase), h * 0.5, z_p), Vector3(x_jit - 0.06 * sin(phase), h, z_p)],
			[Z, Z, Z],
			[0.14, 0.17, 0.11],
			0.98, 0.42, 0.92, 0.24
		)
		# Crossed diagonal fin so looking straight down the wall reads as thick roaring fire!
		var yaw_v := Vector3(sin(phase), 0.0, cos(phase)).normalized()
		_use_energy(WALL, phase + 1.5, E_FIRE)
		_ribbon(
			[Vector3(x_jit * 0.6, -0.02, z_p), Vector3(x_jit * 0.6, h * 0.46, z_p), Vector3(x_jit * 0.6, h * 0.94, z_p)],
			[yaw_v, yaw_v, yaw_v],
			[0.16, 0.19, 0.10],
			0.94, 0.36, 0.82, 0.18
		)
	# Two continuous longitudinal overlapping volumetric fire curtains (front/back thickness).
	for side: float in [-1.0, 1.0]:
		_use_energy(WALL, 1.2 + side * 0.9, E_FIRE)
		var segs := 16
		var bot_c: Array[Vector3] = []
		var mid_c: Array[Vector3] = []
		var top_c: Array[Vector3] = []
		for i in segs + 1:
			var u := float(i) / float(segs)
			bot_c.append(Vector3(side * 0.18, 0.0, -u))
			mid_c.append(Vector3(side * (0.22 + 0.08 * sin(u * 12.0 + side)), 0.52, -u))
			top_c.append(Vector3(side * 0.06, 1.06, -u))
		for i in segs:
			var u0 := float(i) / float(segs)
			var u1 := float(i + 1) / float(segs)
			_quad(bot_c[i], bot_c[i + 1], mid_c[i + 1], mid_c[i], 0.98, 0.98, 0.72, 0.72, 0.86, 0.0, 0.5)
			# Remap UV cleanly so U=0 at bottom, U=1 at top, V=-1..1 across segment!
			_buf.uvs[_buf.uvs.size() - 6] = Vector2(0.0, u0 * 2.0 - 1.0)
			_buf.uvs[_buf.uvs.size() - 5] = Vector2(0.0, u1 * 2.0 - 1.0)
			_buf.uvs[_buf.uvs.size() - 4] = Vector2(0.55, u1 * 2.0 - 1.0)
			_buf.uvs[_buf.uvs.size() - 3] = Vector2(0.0, u0 * 2.0 - 1.0)
			_buf.uvs[_buf.uvs.size() - 2] = Vector2(0.55, u1 * 2.0 - 1.0)
			_buf.uvs[_buf.uvs.size() - 1] = Vector2(0.55, u0 * 2.0 - 1.0)
			_quad(mid_c[i], mid_c[i + 1], top_c[i + 1], top_c[i], 0.72, 0.72, 0.25, 0.25, 0.62, 0.5, 1.0)
			_buf.uvs[_buf.uvs.size() - 6] = Vector2(0.55, u0 * 2.0 - 1.0)
			_buf.uvs[_buf.uvs.size() - 5] = Vector2(0.55, u1 * 2.0 - 1.0)
			_buf.uvs[_buf.uvs.size() - 4] = Vector2(1.0, u1 * 2.0 - 1.0)
			_buf.uvs[_buf.uvs.size() - 3] = Vector2(0.55, u0 * 2.0 - 1.0)
			_buf.uvs[_buf.uvs.size() - 2] = Vector2(1.0, u1 * 2.0 - 1.0)
			_buf.uvs[_buf.uvs.size() - 1] = Vector2(1.0, u0 * 2.0 - 1.0)


# ==============================================================================
#  PYROMANCER BURNING GROUND PATCH
# ==============================================================================

func _fire_patch() -> void:
	# Feathered glowing molten coal/lava ground bed (zero square borders, zero sharp ring!).
	_use_energy(SEAL, 0.0, E_GROUND)
	_uv_disc(1.02, 48, 0.025, 0.94, 0.96)
	# Layered swirling 3D volumetric fire plumes (3 concentric rings at staggered heights & leans!).
	for ring in 3:
		var count := 14 if ring == 0 else 10 if ring == 1 else 6
		var rad := 0.72 if ring == 0 else 0.44 if ring == 1 else 0.18
		var h_base := 0.68 if ring == 0 else 0.98 if ring == 1 else 1.24
		for i in count:
			var ang := float(i) * TAU / float(count) + float(ring) * 0.55
			var phase := ang + float(ring) * 2.1
			var out := _radial(ang)
			var side := out.cross(Y).normalized()
			var foot := out * rad + Y * 0.02
			var h := h_base + 0.24 * sin(phase * 3.1)
			_use_energy(CINDER, phase, E_FIRE)
			_ribbon(
				[foot, foot + out * 0.06 + Y * h * 0.5, foot - out * 0.04 + Y * h],
				[side, side, side],
				[0.24, 0.28, 0.16],
				0.98, 0.34, 0.94, 0.16
			)
			# Crossed radial fin for full 3D density from every angle!
			if i % 2 == 0:
				_ribbon(
					[foot, foot + Y * h * 0.46, foot + Y * h * 0.92],
					[out, out, out],
					[0.20, 0.22, 0.11],
					0.92, 0.28, 0.80, 0.10
				)


# ==============================================================================
#  FIRE TORNADO (VOLUMETRIC INNER CORE + WIDE SPIRAL CURTAINS + 3D DEBRIS)
# ==============================================================================

func _fire_tornado(fire: bool) -> void:
	# Soft feathered molten vortex scorch disc on the ground (NO razor-thin hoop!).
	_use_energy(SEAL, 0.0, E_GROUND)
	_uv_disc(0.95, 44, 0.03, 0.90, 0.86)
	# Counter-rotating thick volumetric inner fire cone!
	var style := E_FIRE if fire else E_MIST
	for shell in 2:
		_use_energy(FUNNEL, float(shell) * 3.14, style)
		var height_top := 4.4 if shell == 0 else 5.0
		var r_bot := 0.22 if shell == 0 else 0.34
		var r_top := 0.62 if shell == 0 else 0.90
		var segs := 20
		var v_steps := 10
		var prev_ring: Array[int] = []
		for j in v_steps + 1:
			var u := float(j) / float(v_steps)
			var r := lerpf(r_bot, r_top, pow(u, 1.3))
			var twist := u * (5.2 if shell == 0 else -4.0) + float(shell) * 1.5
			var y_p := 0.04 + u * height_top
			var cur_ring: Array[int] = []
			for i in segs + 1:
				var vf := float(i) / float(segs)
				var d := _radial(vf * TAU + twist)
				var wobble := 1.0 + 0.12 * sin(vf * TAU * 3.0 + u * 6.0)
				cur_ring.append(_v(d * r * wobble + Y * y_p, d, u, vf * 2.0 - 1.0, 0.86 - u * 0.48, 0.82 if shell == 0 else 0.50))
			if j > 0:
				for i in segs:
					_buf.idx.append_array(PackedInt32Array([
						prev_ring[i], prev_ring[i + 1], cur_ring[i + 1],
						prev_ring[i], cur_ring[i + 1], cur_ring[i]
					]))
			prev_ring = cur_ring
	# Wide sweeping spiral fire ribbons curling outside the vortex core!
	for i in 6:
		var phase := float(i) * TAU / 6.0
		_use_energy(FUNNEL, phase, style)
		var cs: Array[Vector3] = []
		var rs: Array[Vector3] = []
		var ws: Array[float] = []
		var steps := 28
		for j in steps + 1:
			var u := float(j) / float(steps)
			var d := _radial(u * 6.8 + phase)
			var rad := 0.24 + 0.72 * pow(u, 1.2)
			cs.append(d * rad + Y * (u * 4.8))
			rs.append((d * 0.28 + Y * 0.94).normalized())
			ws.append(0.28 + 0.48 * sin(u * PI))
		_ribbon(cs, rs, ws, 0.86, 0.26, 0.88, 0.08)
	# Swirling 3D charred volcanic rocks & burning chunks lifted up the vortex!
	for i in 18:
		var seed_v := float(i) * 0.53
		var d := _radial(float(i) * 2.39996)
		var r := 0.32 + 0.38 * absf(sin(float(i) * 1.9))
		_use_solid(ASH, seed_v, ROCK)
		_rock(d * r + Y * 0.15, Vector3(0.11, 0.08, 0.09), float(i) * 2.7, 0.20, 0.96, 1)


# ==============================================================================
#  BONE PRISON (CURVED ANATOMICAL 3D CATHEDRAL RIBCAGE + NECROTIC SIGIL)
# ==============================================================================

func _bone_prison() -> void:
	# Soft feathered dark-violet necrotic rune sigil anchoring the prison on the ground.
	_use_energy(SEAL, 0.0, E_GROUND)
	_uv_disc(1.06, 48, 0.03, 0.72, 0.92)
	# 16 massive curved anatomical pale-ivory 3D bone ribs springing firmly out of the ground!
	var rib_count := 16
	for i in rib_count:
		var ang := float(i) * TAU / float(rib_count)
		var dir := _radial(ang)
		var side := dir.cross(Y).normalized()
		var h := 2.45 + 0.55 * sin(float(i) * 2.7)
		var curve_pts: Array[Vector3] = [
			dir * 1.00 - Y * 0.28,           # socket deeply anchored below ground!
			dir * 1.08 + Y * (h * 0.28),     # flared bowing outward
			dir * 1.02 + Y * (h * 0.58) + side * 0.05,
			dir * 0.84 + Y * (h * 0.84) + side * 0.07,
			dir * 0.60 + Y * h + side * 0.04 # sharp razor tip curving inward like a ribcage!
		]
		var curve_r := [0.095, 0.072, 0.062, 0.042, 0.008]
		_use_solid(RIB, float(i) * 0.31, BONE)
		_tube(curve_pts, curve_r, 8, 0.12, 0.44, false, true)
		# Sculpted subtle bone ridge collar around mid-rib (no protruding flat darts!).
		_rock(curve_pts[2], Vector3(0.084, 0.052, 0.084), float(i) * 1.9, 0.18, 0.42, 1)
		# Smaller jagged secondary bone tooth anchored between ribs!
		var mid_ang := ang + PI / float(rib_count)
		var mdir := _radial(mid_ang)
		_spike_boulder(mdir * 0.98 - Y * 0.18, mdir * 0.92 + Y * (0.68 + 0.25 * absf(cos(float(i) * 3.1))), 0.085, 5, float(i) * 1.3, 0.12, 0.44)
		# Ghostly violet wisps curling up between the bone ribs!
		_use_energy(RIB, float(i) * 0.47, E_MIST)
		_ribbon(
			[dir * 0.98 + Y * 0.02, dir * 1.04 + Y * (h * 0.45), dir * 0.72 + Y * (h * 0.96)],
			[side, side, side],
			[0.18, 0.22, 0.06],
			0.72, 0.32, 0.68, 0.0
		)


# ==============================================================================
#  PHOENIX & FLY (SCULPTED ARCHED MULTI-TIER 3D WINGS + FEATHER/ARROW RAIN)
# ==============================================================================

func _build_3d_wings(fire: bool, mode: int, span_scale := 1.0) -> void:
	for s: float in [-1.0, 1.0]:
		var arm_pts: Array[Vector3] = [
			Vector3(s * 0.10 * span_scale, 1.34, 0.06),
			Vector3(s * 0.36 * span_scale, 1.34 + 0.38 * span_scale, 0.16 * span_scale),
			Vector3(s * 0.76 * span_scale, 1.34 + 0.94 * span_scale, 0.32 * span_scale),
			Vector3(s * 1.18 * span_scale, 1.34 + 1.40 * span_scale, 0.48 * span_scale),
		]
		_use_solid(mode, 0.0, RADIANT if fire else METAL)
		_tube(arm_pts, [0.048 * span_scale, 0.056 * span_scale, 0.044 * span_scale, 0.016 * span_scale], 6, 0.68, 0.82)
		for j in 12:
			var u := float(j) / 11.0
			var root := arm_pts[1].lerp(arm_pts[3], u * 0.92 + 0.05)
			var reach := lerpf(0.58, 1.05, sin(u * PI * 0.85)) * span_scale
			var tip := root + Vector3(s * reach * (0.85 - 0.35 * (1.0 - u)), lerpf(-0.56, 0.38, u) * span_scale, lerpf(0.28, 0.52, u) * span_scale)
			var camber := Vector3(0.0, 0.07 * span_scale, -0.04 * span_scale)
			_use_solid(mode, u, RADIANT)
			_bevel_blade(root, tip + camber, Vector3(0.0, 0.076 * span_scale, 0.03 * span_scale), 0.018 * span_scale, 0.72 - u * 0.22, 0.34)
			_use_energy(mode, u + s * 0.4, E_FIRE if fire else E_MIST)
			_ribbon(
				[root, root.lerp(tip, 0.55) + camber * 0.8, tip + Vector3(s * 0.14 * span_scale, 0.07 * span_scale, 0.18 * span_scale)],
				[Vector3(0.0, 1.0, 0.0), Vector3(0.0, 1.0, 0.0), Vector3(0.0, 1.0, 0.0)],
				[0.05 * span_scale, 0.12 * span_scale, 0.04 * span_scale],
				0.82, 0.28 if fire else 0.56, 0.86, 0.06
			)
		for j in 8:
			var u := float(j) / 7.0
			var root := arm_pts[0].lerp(arm_pts[2], u)
			var tip := root + Vector3(s * lerpf(0.32, 0.56, u) * span_scale, lerpf(-0.42, -0.06, u) * span_scale, lerpf(0.22, 0.36, u) * span_scale)
			_use_solid(mode, u + 0.3, RADIANT)
			_bevel_blade(root + Z * 0.04, tip, Vector3(0.0, 0.058 * span_scale, 0.018 * span_scale), 0.015 * span_scale, 0.62, 0.36)


func _phoenix_tableau() -> void:
	_use_energy(SEAL, 0.0, E_GROUND)
	_uv_disc(0.98, 44, 0.025, 0.72, 0.72)
	_build_3d_wings(true, PLUME, 0.56)
	for i in 24:
		var seed_v := fmod(float(i) * 0.618034, 1.0)
		var foot := _radial(float(i) * 2.39996) * sqrt(float(i + 1) / 24.0) * 0.90
		_use_solid(RAIN, seed_v, ROCK)
		_rock(foot + Y * 0.08, Vector3(0.042, 0.084, 0.042), float(i) * 1.9, 0.42, 0.96, 1)
		_use_energy(RAIN, seed_v, E_FIRE)
		var side := Vector3(0.058, 0.0, 0.022).rotated(Y, float(i) * 1.37)
		_ribbon([foot, foot + Y * 0.46, foot + Y * 1.08], [side, side, side], [0.85, 1.12, 0.20], 0.88, 0.24, 0.88, 0.0)


func _fly_wings() -> void:
	_build_3d_wings(false, WING_FLAP, 0.96)
	for ring_i in 2:
		_use_energy(WAVE, float(ring_i) * 1.6, E_MIST)
		_soft_ring(0.75 + float(ring_i) * 0.26, 0.12, 36, 0.28 + float(ring_i) * 0.55, 0.76, 0.68)


# ==============================================================================
#  ARROW RAIN (SCULPTED 3D BROADHEAD ARROWS + ARCANE TARGET GROUND ZONE)
# ==============================================================================

func _arrow_rain() -> void:
	_use_energy(SEAL, 30.0, E_GROUND)
	_uv_disc(1.0, 44, 0.025, 0.68, 0.76)
	for i in 30:
		var seed_v := fmod(float(i) * 0.618034, 1.0)
		var foot := _radial(float(i) * 2.39996) * sqrt(float(i + 1) / 30.0) * 0.94
		var side := X.rotated(Y, float(i) * 1.17)
		var side2 := side.cross(Y).normalized()
		_use_solid(RAIN, seed_v, METAL)
		_bevel_blade(foot - Y * 0.06, foot + Y * 0.28, side * 0.032, 0.018, 0.78, 0.68)
		_tube([foot + Y * 0.22, foot + Y * 1.28], [0.014, 0.011], 5, 0.42, 0.62)
		_bevel_blade(foot + Y * 0.98, foot + Y * 1.28 + side * 0.052, side2 * 0.010, 0.006, 0.76, 0.5)
		_bevel_blade(foot + Y * 0.98, foot + Y * 1.28 - side * 0.052, side2 * 0.010, 0.006, 0.76, 0.5)
		_use_energy(RAIN, seed_v, E_WAKE)
		_ribbon([foot + Y * 0.16, foot + Y * 1.25, foot + Y * 2.35], [side, side, side], [0.038, 0.055, 0.010], 0.80, 0.34, 0.76, 0.0)


# ==============================================================================
#  ERUPTION (METEOR CRATER / EARTHSPLITTER IMPACT)
# ==============================================================================

func _eruption(fire: bool) -> void:
	_use_energy(SEAL, 0.0, E_GROUND)
	_uv_disc(1.04, 48, 0.03, 0.96 if fire else 0.78, 0.94)
	# Ring of jagged 3D basalt crater boulders blasting outward!
	for i in 18:
		var ang := float(i) * TAU / 18.0
		var dir := _radial(ang)
		var foot := dir * (0.58 + 0.22 * sin(float(i) * 2.3))
		var h := 0.65 + 0.55 * absf(cos(float(i) * 3.1))
		_use_solid(RIB, float(i) * 0.41, ROCK)
		_spike_boulder(foot - Y * 0.16, foot + dir * 0.34 + Y * h, 0.16 + 0.04 * absf(sin(float(i))), 6, float(i) * 1.7, 0.82 if fire else 0.45, 0.14)
		# Billowing curved eruption plumes!
		_use_energy(RIB, float(i) * 0.52, E_FIRE if fire else E_MIST)
		_ribbon(
			[foot, foot + dir * 0.18 + Y * (h * 0.65), foot + dir * 0.28 + Y * (h * 1.55)],
			[dir.cross(Y).normalized(), dir.cross(Y).normalized(), dir.cross(Y).normalized()],
			[0.24, 0.32, 0.14],
			0.98, 0.28, 0.92, 0.1
		)


# ==============================================================================
#  RAISE DEAD (SCULPTED 3D SPECTRAL REAPER WRAITH)
# ==============================================================================

func _reaper_wraith() -> void:
	# Sleek, tall, menacing dark-obsidian hooded reaper with glowing eyes, delicate bone ribcage & wisps!
	_use_solid(SPIRIT, 0.0, BONE)
	var cowl_pts: Array[Vector3] = [
		Vector3(0.0, 0.72, 0.02),
		Vector3(0.0, 0.86, -0.02),
		Vector3(0.0, 0.98, 0.04),
		Vector3(0.0, 1.07, 0.14),
	]
	_tube(cowl_pts, [0.135, 0.14, 0.095, 0.014], 10, 0.14, 0.34, false, true)
	for s: float in [-1.0, 1.0]:
		var pauldron: Array[Vector3] = [
			Vector3(s * 0.08, 0.75, 0.03),
			Vector3(s * 0.19, 0.79, 0.0),
			Vector3(s * 0.27, 0.72, -0.03),
			Vector3(s * 0.30, 0.62, -0.06),
		]
		_tube(pauldron, [0.042, 0.054, 0.040, 0.014], 6, 0.12, 0.28)
		var arm: Array[Vector3] = [
			Vector3(s * 0.21, 0.69, -0.02),
			Vector3(s * 0.24, 0.53, -0.08),
			Vector3(s * 0.19, 0.55, -0.22),
		]
		_tube(arm, [0.032, 0.024, 0.020], 6, 0.14, 0.42)
		for f in 3:
			var knuckle := arm[2] + Vector3(s * float(f - 1) * 0.022, 0.0, 0.0)
			_bevel_blade(knuckle, knuckle + Vector3(0.0, 0.018 * float(f), -0.095), Vector3(0.0, 0.012, 0.0), 0.009, 0.58, 0.38)
	for r in 3:
		var ry := 0.66 - float(r) * 0.072
		var rr := 0.115 - float(r) * 0.014
		for s: float in [-1.0, 1.0]:
			_tube([
				Vector3(0.0, ry, 0.07),
				Vector3(s * rr, ry + 0.01, 0.0),
				Vector3(s * rr * 0.52, ry - 0.015, -0.09),
			], [0.015, 0.013, 0.008], 5, 0.18, 0.38)
	# Rich violet soul-heart crystal & crisp twin piercing eyes!
	_use_solid(SPIRIT, 0.0, RADIANT)
	_rock(Vector3(0.0, 0.58, -0.04), Vector3(0.044, 0.088, 0.044), 1.1, 0.55, 0.72, 1)
	for s: float in [-1.0, 1.0]:
		_rock(Vector3(s * 0.046, 0.835, -0.11), Vector3(0.020, 0.013, 0.016), 0.5, 0.98, 1.0, 1)
	for i in 12:
		var a := TAU * float(i) / 12.0
		var d := _radial(a)
		var side := d.cross(Y).normalized()
		var hem_y := -0.04 + 0.09 * sin(float(i) * 2.1)
		_use_energy(SPIRIT, float(i) * 0.53, E_MIST)
		_ribbon(
			[Vector3(d.x * 0.15, 0.74, d.z * 0.12), Vector3(d.x * 0.18, 0.36, d.z * 0.15 + 0.05), Vector3(d.x * 0.13, hem_y, d.z * 0.13 + 0.20)],
			[side, side, side],
			[0.09, 0.13, 0.04],
			0.58, 0.18, 0.88, 0.04
		)
