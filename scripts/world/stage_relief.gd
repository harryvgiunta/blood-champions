extends RefCounted
## The raised ground a run is fought on: terraces, the ramps that climb them, the
## spans between them, and the plinths, arches and broken walls that make a floor
## worth fighting over.
##
## Both of the run's open biomes used to be one plane - the wood a disc of turf
## under the trees, the Hollow's chamber one hall of a cave. A body could see the
## whole fight from where it stood and take every one of them at the same height.
## This stands a handful of assemblies on that floor and hands back the footprint
## of every piece, so that nothing else in the level is put inside one.
##
## The three rules the fight is built on:
##
## 1. **Every rise is one jump or one ramp.** A body leaves the ground at 7 m/s
##    under 20 m/s² (`warband_body.gd`), so a jump from the floor clears
##    `JUMP_REACH` (1.22 m). A plinth stands `HOP_TOP` (0.9 m) over its ground, each
##    tread above it `TREAD` (0.85 m), and a deck `DECK_TOP` (2.6 m) up with a ramp
##    of rise 1 in `RAMP_RUN` (26.6°, well inside the 45° floor angle every body
##    walks at). Nothing here is authored at a height a body can see and not take.
## 2. **What a body walks on is what it sees.** Every slab's collider is the same
##    box on the same transform as its mesh: there is no invisible ledge, and no
##    surface the eye can see and the foot fall through.
## 3. **Every piece names its footprint** - `[centre, radius]` in the frame it was
##    built in - and nothing that stands a body may go inside one: not a wave's
##    post, not a chest or a gate, not a tree.
##
## Nothing in here reads the run or the plan: the caller brings the ground, the
## materials, the points the level has already claimed and the frame to build in,
## and gets the footprints back. That is what lets one module dress a disc of turf
## and a rectangle of cave rock without knowing which is which.

const VillageKit = preload("res://scripts/world/village_kit.gd")

## How high one jump from level ground reaches: 7 m/s up, 20 m/s² down.
const JUMP_REACH := 1.22
## A plinth to hop onto, the tread above it, a deck and a tower's own deck.
const HOP_TOP := 0.9
const TREAD := 0.85
const DECK_TOP := 2.6
const TOWER_TOP := 4.2
## A ramp's rise against its run. 1 in 2 is 26.6 degrees.
const RAMP_RUN := 2.0
## How wide the ground a body climbs is, and the span between two decks.
const RAMP_WIDTH := 3.4
const SPAN_WIDTH := 3.0
## A deck's own footprint, and the floor left open between two decks for a span
## to cross: a body walks under the span and fights in the gap of it.
const DECK_LONG := 7.5
const DECK_WIDE := 6.5
const GAP := 8.0
## How thick the slab a body runs over is, and the cap of dressed stone on a
## block's top - the two faces that make a terrace read as built.
const SLAB := 0.55
const CAP := 0.24
## How far a block's stone runs under the lowest ground it stands on. A footing,
## not a plinth: it is what keeps a terrace on a slope from showing a gap at its
## foot, and it is buried.
const FOOTING := 1.2
## How high the kerb on a span stands, the rail above it, and the pilasters that
## mark a deck's corners.
const KERB := 0.16
const RAIL := 0.95
const PILASTER := 1.05
## How many square metres of floor one assembly is worth: the lair gets the most,
## a chamber the size of an apse one, and neither a level nor a level's ground
## decides how many - only how much of it there is.
const PER_ASSEMBLY := 2400.0
## The ground each kind of assembly takes, `[along, across]` in metres on its own
## axis, ramps included. What has to be clear for it to stand at all.
const EXTENT := {
	"crossing": [34.0, 8.0],
	"tower": [20.0, 8.0],
	"stair": [14.0, 6.0],
	"arch": [12.0, 6.0],
	"ruin": [16.0, 5.0],
}
## What each kind of assembly is worth trying: the bridge first wherever the
## ground takes it, and the smallest piece last, so a chamber too tight for a high
## road still gets its plinths and its wall.
const ORDER := ["crossing", "tower", "stair", "arch", "ruin"]


## What one island's relief is built into and out of: the node the meshes hang
## from, the solid body the colliders go on, the ground under a point, the three
## materials a piece is made of, and the ground already spoken for.
class Site:
	var host: Node3D
	var solids: StaticBody3D
	## `(x, z) -> the floor's height there`, in the frame the relief is built in.
	var ground: Callable
	## `(point) -> whether the ground offers this point at all`: the island's own
	## turf, or the inner rectangle of a chamber.
	var within: Callable
	## The bulk of a piece, the surface a body walks on, and its posts and rails.
	var mass: Material
	var walk: Material
	var frame: Material
	var rng: RandomNumberGenerator
	## Everything already standing here, `[point, radius]`: what no assembly may be
	## stood on top of.
	var keep: Array = []
	## Every footprint this ground has given, `[point, radius]`.
	var claims: Array = []
	## The kinds of assembly stood here, in the order they were stood.
	var built_kinds: Array = []
	## How many assemblies were stood, and how many pieces have been built.
	var built := 0
	var index := 0

	func height(x: float, z: float) -> float:
		return float(ground.call(x, z))

	## The lowest ground under a footprint: what a block is footed on, so a
	## terrace on a slope shows no gap at its foot.
	func foot(centre: Vector2, size: Vector2) -> float:
		var low := height(centre.x, centre.y)
		for corner in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5),
				Vector2(-0.5, 0.5)]:
			low = minf(low, height(centre.x + corner.x * size.x,
				centre.y + corner.y * size.y))
		return low

	func claim(centre: Vector2, radius: float) -> void:
		claims.append([centre, radius])

	## A name no other piece of this ground shares, so a rebuilt level's nodes are
	## the same nodes every time.
	func label(kind: String) -> String:
		return "Relief_%s_%d" % [kind, index]


# --- the two grounds ---------------------------------------------------------

## The wood's relief: assemblies spread round the island's ring, each turned
## across it so its span reads from the middle of the map. `keep` is what the run
## has already claimed - the party's own entry line, the reward cluster the chests
## and gates stand in, and the middle a stray body is put back on. Returns every
## footprint, `[centre, radius]` in the island's frame.
static func wood(host: Node3D, solids: StaticBody3D, radius: float, keep: Array,
		mass: Material, walk: Material, frame: Material, seed_value: int) -> Array:
	var site := _site(host, solids, mass, walk, frame, seed_value, keep)
	site.ground = func(_x: float, _z: float) -> float: return 0.0
	# A body that strays is set down in the middle of the map: the turf has to be
	# there, and the hard wall is at the far side of the band, so the relief stops
	# a stride short of the treeline.
	var edge := radius - 7.0
	site.within = func(point: Vector2) -> bool: return point.length() <= edge
	var want := clampi(roundi(PI * radius * radius / PER_ASSEMBLY), 2, 5)
	var candidates: Array = []
	var spokes := 24
	for index in spokes:
		var angle := TAU * float(index) / float(spokes) + site.rng.randf_range(-0.11, 0.11)
		var distance := radius * 0.56 + site.rng.randf_range(-4.0, 4.0)
		var at := Vector2(cos(angle), sin(angle)) * distance
		# Across the ring rather than out of it: a span that walks round the island
		# is a span from almost anywhere on it.
		candidates.append([at, Vector2(-sin(angle), cos(angle))])
	_shuffle(candidates, site.rng)
	_lay(site, want, candidates)
	return site.claims


## The Hollow's relief for one chamber, in the plan's frame: the same assemblies,
## stood out of the cave's own rock on the ground the plan already laid, clear of
## the ways out, the lights and props the plan places and the party's own line.
## `inner` is the room's floor inset by the wall margin; `keep` is
## `[point, radius]` the room has already spoken for. The dripstone grown in the
## room is the caller's to leave out of `keep` or not: it is rock, and a terrace is
## built out of rock.
static func cave(host: Node3D, solids: StaticBody3D, inner: Rect2, keep: Array,
		ground: Callable, mass: Material, walk: Material, frame: Material,
		seed_value: int) -> Array:
	var site := _site(host, solids, mass, walk, frame, seed_value, keep)
	site.ground = ground
	site.within = func(point: Vector2) -> bool: return inner.has_point(point)
	# Along the room rather than across it: a high road runs the way the hall does,
	# and its ramps land on floor that is there.
	var axis := Vector2(1.0, 0.0) if inner.size.x >= inner.size.y else Vector2(0.0, 1.0)
	var want := clampi(roundi(inner.get_area() / PER_ASSEMBLY), 1, 5)
	# One candidate a cell of a 26 m grid, so a hall the size of the lair is asked
	# for several and a niche-sized room is asked for one.
	var cell := 26.0
	var cols := maxi(1, roundi(inner.size.x / cell))
	var rows := maxi(1, roundi(inner.size.y / cell))
	var candidates: Array = []
	for row in rows:
		for col in cols:
			var at := Vector2(
				inner.position.x + inner.size.x * (float(col) + 0.5) / float(cols),
				inner.position.y + inner.size.y * (float(row) + 0.5) / float(rows))
			at += Vector2(site.rng.randf_range(-3.0, 3.0), site.rng.randf_range(-3.0, 3.0))
			candidates.append([at, axis])
	_shuffle(candidates, site.rng)
	_lay(site, want, candidates)
	return site.claims


## A site with everything but its ground and its shape: the two grounds differ in
## those and in nothing else.
static func _site(host: Node3D, solids: StaticBody3D, mass: Material, walk: Material,
		frame: Material, seed_value: int, keep: Array) -> Site:
	var site := Site.new()
	site.host = host
	site.solids = solids
	site.mass = mass
	site.walk = walk
	site.frame = frame
	site.keep = keep
	site.rng = RandomNumberGenerator.new()
	site.rng.seed = seed_value + 7919
	return site


## Stand `want` assemblies on the candidates that will take them: for each spot
## the largest kind that is clear there, then the next spot. A ground too tight
## for any of them is a ground that gets no relief - never a half-built one.
##
## The first assembly is always a span wherever one fits, because a bridge across
## the floor is what this ground is for; after that the kinds are the draw's, so a
## level is a high road and then whatever else its ground took - a tower, the
## plinths, an arch, a wall.
static func _lay(site: Site, want: int, candidates: Array) -> void:
	for candidate in candidates:
		if site.built >= want:
			return
		var at: Vector2 = candidate[0]
		var axis: Vector2 = candidate[1]
		var kinds: Array = ORDER.duplicate()
		_shuffle(kinds, site.rng)
		if not site.built_kinds.has("crossing"):
			kinds.erase("crossing")
			kinds.push_front("crossing")
		for kind in kinds:
			var extent: Array = EXTENT[str(kind)]
			if not _clear(site, at, axis, float(extent[0]), float(extent[1])):
				continue
			site.index += 1
			_build(site, str(kind), at, axis)
			site.built_kinds.append(str(kind))
			site.built += 1
			break


## Whether a piece `along` by `across` on `axis`, centred here, is all on floor
## this ground offers and clear of everything already standing in it. Sampled on a
## three-by-three of the footprint rather than walked cell by cell: a prop inside a
## terrace's stone is a prop the deck hides, and a prop a hand's width off its edge
## is what this has to catch.
static func _clear(site: Site, centre: Vector2, axis: Vector2, along: float,
		across: float) -> bool:
	var side := Vector2(-axis.y, axis.x)
	for row in 3:
		for column in 3:
			var at := centre + axis * along * 0.5 * (float(column) - 1.0) \
				+ side * across * 0.5 * (float(row) - 1.0)
			if not bool(site.within.call(at)):
				return false
			for entry in site.keep:
				if at.distance_to(entry[0]) < float(entry[1]):
					return false
	for entry in site.claims:
		if centre.distance_to(entry[0]) < float(entry[1]) + 2.0:
			return false
	return true


static func _build(site: Site, kind: String, at: Vector2, axis: Vector2) -> void:
	match kind:
		"crossing":
			crossing(site, at, axis)
		"tower":
			tower(site, at)
		"stair":
			stair(site, at, axis)
		"arch":
			arch(site, at, Vector2(-axis.y, axis.x))
		_:
			ruin(site, at, Vector2(-axis.y, axis.x))


# --- the assemblies ----------------------------------------------------------

## Two decks, a span between them and a ramp off each: the high road. The ground
## under the span stays open, so a party can walk through it and be shot at from
## above, and the two ramps put both decks one walk from the floor. The only way
## up is a ramp or the plinths of a `stair` stood beside it.
static func crossing(site: Site, centre: Vector2, axis: Vector2) -> void:
	var m := VillageKit.Merged.new()
	var along := axis.normalized()
	var across := Vector2(-along.y, along.x)
	var yaw := -along.angle()
	var deck := Vector2(DECK_LONG, DECK_WIDE)
	var a := centre - along * (GAP * 0.5 + deck.x * 0.5)
	var b := centre + along * (GAP * 0.5 + deck.x * 0.5)
	var top_a := block(site, m, a, deck, DECK_TOP, yaw)
	var top_b := block(site, m, b, deck, DECK_TOP, yaw)
	# The span meets each deck on its own top, so ground that falls away under one
	# of them is a bridge that leans into it and not a step at its end.
	var a_edge := a + along * deck.x * 0.5
	var b_edge := b - along * deck.x * 0.5
	_plane(site, m, a_edge, top_a, b_edge, top_b, SPAN_WIDTH, SLAB)
	_rails(site, m, a_edge, top_a, b_edge, top_b, SPAN_WIDTH)
	# A ramp off each deck's outer side: the two of them are the way up.
	climb(site, m, a - along * deck.x * 0.5, -along, top_a)
	climb(site, m, b + along * deck.x * 0.5, along, top_b)
	# Pilasters on the corners nearest the span: they mark the deck's edge without
	# closing it, so a body can still step off on the four open sides.
	for end in [[a, top_a], [b, top_b]]:
		var at: Vector2 = end[0]
		var top: float = end[1]
		for side in [-1.0, 1.0]:
			_pilaster(site, m, at + across * (deck.y * 0.5 - 0.45) * float(side), top, yaw)
	m.commit(site.host, site.label("Crossing"))
	# Three footprints, not one circle: the two decks with their ramps, and the
	# span between them. A straight piece claims a straight piece of ground.
	var reach := deck.x * 0.5 + DECK_TOP * RAMP_RUN + 1.4
	site.claim(a, reach)
	site.claim(b, reach)
	site.claim(centre, GAP * 0.5 + 1.5)


## A deck on four posts at `TOWER_TOP`, a rail round three sides of it and one
## ramp: the high ground that sees the whole level, and open underneath, so a
## party can be under it as well as on it.
static func tower(site: Site, centre: Vector2) -> void:
	var m := VillageKit.Merged.new()
	var deck := 5.6
	var half := deck * 0.5
	var top := site.height(centre.x, centre.y) + TOWER_TOP
	# The deck: a slab, not a block, so the ground under it is a place to stand.
	var slab := Vector3(deck, 0.42, deck)
	var slab_at := Vector3(centre.x, top - 0.21, centre.y)
	VillageKit.add_box(m, slab, slab_at, site.walk)
	VillageKit.add_collider(site.solids, Transform3D.IDENTITY, slab, slab_at)
	# Its four posts, footed under the lowest ground the deck covers.
	for corner in [Vector2(-1.0, -1.0), Vector2(1.0, -1.0), Vector2(1.0, 1.0),
			Vector2(-1.0, 1.0)]:
		var at: Vector2 = centre + Vector2(corner) * (half - 0.4)
		var low := site.foot(at, Vector2(1.0, 1.0)) - 0.4
		var foot := Vector3(at.x, low, at.y)
		var head := Vector3(at.x, top - 0.42, at.y)
		VillageKit.add_beam(m, foot, head, 0.30, site.frame, 6)
		VillageKit.add_post_collider(site.solids, Transform3D.IDENTITY, 0.32,
			top - 0.42 - low, foot)
	# The rail: a kerb and a rope round three sides, the ramp's side left open.
	for side in [Vector2(0.0, -1.0), Vector2(0.0, 1.0), Vector2(-1.0, 0.0)]:
		var at: Vector2 = centre + Vector2(side) * (half - 0.12)
		var size: Vector3 = Vector3(deck - 0.24, PILASTER, 0.24) if Vector2(side).x == 0.0 \
			else Vector3(0.24, PILASTER, deck - 0.24)
		var rail_at := Vector3(at.x, top + PILASTER * 0.5, at.y)
		VillageKit.add_box(m, size, rail_at, site.frame)
		VillageKit.add_collider(site.solids, Transform3D.IDENTITY, size, rail_at)
	climb(site, m, centre + Vector2(half, 0.0), Vector2.RIGHT, top)
	m.commit(site.host, site.label("Tower"))
	site.claim(centre, half + TOWER_TOP * RAMP_RUN * 0.7)
	site.claim(centre + Vector2(half + TOWER_TOP * RAMP_RUN * 0.5, 0.0),
		TOWER_TOP * RAMP_RUN * 0.5 + 1.5)


## Three plinths a body hops, and the landing they reach: the way up that needs no
## ramp and no ramp's room, one jump a tread, and the perch a body shoots from
## once it is there.
static func stair(site: Site, centre: Vector2, axis: Vector2) -> void:
	var m := VillageKit.Merged.new()
	var along := axis.normalized()
	var step := 2.7
	var plinth := Vector2(1.8, 1.8)
	# The plinths climb toward the landing, each its own footing on the ground.
	var rises := [HOP_TOP, HOP_TOP + TREAD, HOP_TOP + TREAD * 2.0]
	for index in rises.size():
		block(site, m, centre + along * (step * (float(index) - 1.5)), plinth,
			float(rises[index]))
	# The landing the last tread reaches, a hand's width above it.
	var landing := centre + along * step * 1.5
	block(site, m, landing, Vector2(3.8, 3.8), DECK_TOP)
	m.commit(site.host, site.label("Stair"))
	site.claim(centre, step * 2.0 + 2.0)


## Two pillars and the lintel over them: a body walks under it, an arrow does not,
## and the ground between them is the one place on the floor with a roof of its
## own.
static func arch(site: Site, centre: Vector2, axis: Vector2) -> void:
	var m := VillageKit.Merged.new()
	var along := axis.normalized()
	var yaw := -along.angle()
	var span := 5.6
	var pillar := 1.1
	var head := 4.4
	for side in [-1.0, 1.0]:
		block(site, m, centre + along * span * 0.5 * float(side),
			Vector2(pillar, pillar), head, yaw)
	var top := site.height(centre.x, centre.y) + head
	var lintel := Vector3(span + pillar, 1.0, 1.4)
	var lintel_at := Vector3(centre.x, top + 0.5, centre.y)
	VillageKit.add_box(m, lintel, lintel_at, site.mass, yaw)
	VillageKit.add_collider(site.solids, Transform3D.IDENTITY, lintel, lintel_at, yaw)
	m.commit(site.host, site.label("Arch"))
	site.claim(centre, span * 0.5 + 2.0)


## A broken wall of standing stone: the cover a fight is fought behind, and the one
## thing on this ground nobody takes at a walk. Three lengths, each broken off at
## its own height, so a body can shoot over the low end and be hidden by the tall.
static func ruin(site: Site, centre: Vector2, axis: Vector2) -> void:
	var m := VillageKit.Merged.new()
	var along := axis.normalized()
	var across := Vector2(-along.y, along.x)
	var yaw := -along.angle()
	var runs := [[-3.6, 4.6, 1.35], [1.6, 3.2, 1.05], [5.8, 2.2, 0.72]]
	for run in runs:
		var at := centre + along * float(run[0]) + across * 0.25 * float(run[0])
		block(site, m, at, Vector2(float(run[1]), 0.85), float(run[2]), yaw)
	m.commit(site.host, site.label("Ruin"))
	site.claim(centre, 7.5)


# --- the pieces --------------------------------------------------------------

## One solid block of the ground's own stone, footed under the lowest ground it
## stands on and capped with a dressed surface `rise` above its own middle.
## Returns the height of the cap's top: what a ramp or a span is tied to.
static func block(site: Site, m: VillageKit.Merged, centre: Vector2, size: Vector2,
		rise: float, yaw: float = 0.0) -> float:
	var top := site.height(centre.x, centre.y) + rise
	var low := site.foot(centre, size) - FOOTING
	var height := top - low
	if height <= CAP + 0.05:
		return top
	# The bulk, then its cap: two boxes, because the cap's edge is what a body
	# reads as built stone rather than as a boulder.
	VillageKit.add_box(m, Vector3(size.x, height - CAP, size.y),
		Vector3(centre.x, (top - CAP + low) * 0.5, centre.y), site.mass, yaw)
	VillageKit.add_box(m, Vector3(size.x + 0.16, CAP, size.y + 0.16),
		Vector3(centre.x, top - CAP * 0.5, centre.y), site.walk, yaw)
	VillageKit.add_collider(site.solids, Transform3D.IDENTITY,
		Vector3(size.x, height, size.y),
		Vector3(centre.x, (top + low) * 0.5, centre.y), yaw)
	return top


## The one way up a deck: a slab from the floor to the deck's own edge. Its foot is
## sunk half a metre into the ground, so the bottom of a ramp reads as a threshold
## and never as a lip a body has to jump.
static func climb(site: Site, m: VillageKit.Merged, edge: Vector2, outward: Vector2,
		head_y: float) -> void:
	var rise := head_y - site.height(edge.x, edge.y)
	if rise < 0.4:
		return
	var dir := outward.normalized()
	var foot := edge + dir * (rise * RAMP_RUN)
	var ground := site.height(foot.x, foot.y)
	var run := (edge - foot).length()
	if run < 0.5:
		return
	var slope := (head_y - ground) / run
	var sunk := 0.7
	# The extension goes *past* the foot and under the floor: an offcut of slab
	# buried at the bottom of the ramp, never a ramp cut short of its own run -
	# which is what makes a slope steeper than the one it was authored as.
	_plane(site, m, foot + dir * sunk, ground - slope * sunk, edge, head_y, RAMP_WIDTH, SLAB)


## A slab whose top face runs from `a` at `a_y` to `b` at `b_y`: the piece a body
## climbs and the piece it crosses on. The mesh and the collider are one box on one
## transform, which is the whole reason this is a function and not three lines at
## every call site.
static func _plane(site: Site, m: VillageKit.Merged, a: Vector2, a_y: float,
		b: Vector2, b_y: float, width: float, thick: float) -> void:
	var span := b - a
	var run := span.length()
	if run < 0.25:
		return
	var dir := span / run
	var rise := b_y - a_y
	var angle := atan2(rise, run)
	var normal := Vector3(-sin(angle) * dir.x, cos(angle), -sin(angle) * dir.y)
	var top := Vector3((a.x + b.x) * 0.5, (a_y + b_y) * 0.5, (a.y + b.y) * 0.5)
	var at := top - normal * (thick * 0.5)
	var size := Vector3(sqrt(run * run + rise * rise), thick, width)
	var yaw := -dir.angle()
	VillageKit.add_box(m, size, at, site.walk, yaw, 0.0, angle)
	VillageKit.add_collider(site.solids, Transform3D.IDENTITY, size, at, yaw, 0.0, angle)


## A span's edge: a kerb beam along each side and the rope over it, on stanchions.
## Presentational on purpose - a parapet a body cannot cross would be a cage on the
## one piece of ground the map is built to jump off.
static func _rails(site: Site, m: VillageKit.Merged, a: Vector2, a_y: float,
		b: Vector2, b_y: float, width: float) -> void:
	var span := b - a
	var run := span.length()
	if run < 0.5:
		return
	var dir := span / run
	var side := Vector2(-dir.y, dir.x)
	for face in [-1.0, 1.0]:
		var offset := side * width * 0.5 * float(face)
		var low_a := Vector3(a.x + offset.x, a_y + KERB, a.y + offset.y)
		var low_b := Vector3(b.x + offset.x, b_y + KERB, b.y + offset.y)
		VillageKit.add_beam(m, low_a, low_b, 0.075, site.frame, 5)
		VillageKit.add_beam(m, low_a + Vector3(0.0, RAIL, 0.0),
			low_b + Vector3(0.0, RAIL, 0.0), 0.035, site.frame, 4)
		var posts := maxi(2, roundi(run / 3.5))
		for post in posts + 1:
			var t := float(post) / float(posts)
			var foot := low_a.lerp(low_b, t)
			VillageKit.add_beam(m, foot, foot + Vector3(0.0, RAIL, 0.0), 0.05,
				site.frame, 4)


## A pilaster: the stone a deck's corner is marked with, one jump over.
static func _pilaster(site: Site, m: VillageKit.Merged, at: Vector2, top: float,
		yaw: float) -> void:
	var size := Vector3(0.72, PILASTER, 0.72)
	var centre := Vector3(at.x, top + PILASTER * 0.5, at.y)
	VillageKit.add_box(m, size, centre, site.mass, yaw)
	VillageKit.add_collider(site.solids, Transform3D.IDENTITY, size, centre, yaw)


# --- helpers -----------------------------------------------------------------

## Fisher-Yates on the site's own stream: the layout of a level is a function of
## its seed, so a rebuild - a biome change, a new depth block, a regression - is
## the same level.
static func _shuffle(values: Array, rng: RandomNumberGenerator) -> void:
	for index in range(values.size() - 1, 0, -1):
		var other := rng.randi_range(0, index)
		var held = values[index]
		values[index] = values[other]
		values[other] = held
