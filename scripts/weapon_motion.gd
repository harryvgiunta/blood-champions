extends RefCounted
## Additive keys for ordinary melee only. Each line is a pair of poses:
## gather -> chamber, then catch -> collect. XYZ are cm out from the hand's
## side, up, forward; W is pitch in degrees. The last vector is phrasing:
## lead into load, lead out of catch, shoulder turn (degrees), edge drag.
## Positive leads arrive early. The hand can start home while the edge hangs.
const SHORT := [
	Vector4(4, 4, -3, -6), Vector4(2, 6, -2, 8),
	Vector4(1, -2, 1, -7), Vector4(5, 3, -4, 4), Vector4(0.06, 0.05, 4, 0.06)]
const ARMING := [
	Vector4(6, 1, -2, -9), Vector4(4, 9, -3, 6),
	Vector4(-3, -3, 1, -8), Vector4(6, 5, -2, 7), Vector4(0.03, -0.03, 6, 0.10)]
const GREAT := [
	Vector4(3, -5, 1, -8), Vector4(1, 6, 3, 6),
	Vector4(-4, -2, 1, -4), Vector4(1, 6, -2, 5), Vector4(-0.07, -0.09, 7, 0.14)]
const CLEAVER := [
	Vector4(2, 7, -4, 3), Vector4(6, 3, -3, 13),
	Vector4(-1, -6, 0, -12), Vector4(4, 1, -5, -3), Vector4(0.09, -0.06, 5, 0.12)]
const CLUB := [
	Vector4(7, -5, -3, -12), Vector4(5, 5, -2, 8),
	Vector4(-2, -4, 0, -14), Vector4(6, -3, -4, 3), Vector4(-0.04, 0.03, 7, 0.13)]
const BRANCH := [
	Vector4(5, -6, 0, -10), Vector4(3, 3, 2, 10),
	Vector4(-5, -2, -1, -3), Vector4(3, 4, -3, -4), Vector4(-0.10, -0.06, 8, 0.16)]
# Same rig slot, three different silhouettes: a deep drop, a compact
# shoulder hitch, and a wide, flatter loop that springs back up.
const AXE := [
	Vector4(5, -3, -3, -8), Vector4(2, 9, -2, 14),
	Vector4(-1, -5, -1, -13), Vector4(3, -2, -4, -5), Vector4(-0.05, -0.08, 7, 0.15)]
const HATCHET := [
	Vector4(2, 6, -4, 6), Vector4(3, 2, -5, 11),
	Vector4(2, -2, -2, -9), Vector4(3, 4, -6, 4), Vector4(0.10, 0.06, 4, 0.07)]
const THROWING_AXE := [
	Vector4(8, -1, -2, -12), Vector4(6, 4, -1, 4),
	Vector4(-4, 1, 0, -5), Vector4(7, 6, -1, 9), Vector4(0.02, 0.10, 6, 0.09)]
const JAVELIN := [
	Vector4(4, 2, -4, -5), Vector4(1, 7, -6, 5),
	Vector4(-2, 1, 1, -5), Vector4(3, -3, -7, 3), Vector4(0.08, -0.05, 5, 0.11)]
const IRON := [
	Vector4(3, -2, -4, -10), Vector4(2, 4, -6, 12),
	Vector4(1, 1, -3, -6), Vector4(3, 4, -5, 9), Vector4(0.08, 0.11, 4, 0.05)]
const SHIV := [
	Vector4(6, -6, -2, -15), Vector4(3, 1, -4, 5),
	Vector4(-1, -4, -1, -9), Vector4(6, -2, -3, -4), Vector4(-0.06, 0.07, 7, 0.08)]
const KNIFE := [
	Vector4(5, 6, -2, 5), Vector4(1, 5, -3, 16),
	Vector4(0, -1, 0, -12), Vector4(5, 6, -2, 11), Vector4(0.11, 0.02, 3, 0.04)]
const EMBER := [
	Vector4(3, 2, 1, -6), Vector4(5, 7, 2, 7),
	Vector4(-5, 1, 1, -4), Vector4(2, 7, -1, 6), Vector4(0.07, 0.04, 5, 0.08)]
const BONE := [
	Vector4(5, -5, 2, -8), Vector4(2, 2, 1, 4),
	Vector4(-6, -4, 0, -6), Vector4(1, 3, -2, -3), Vector4(-0.08, -0.07, 8, 0.14)]
const GNARLED := [
	Vector4(4, -3, 1, -7), Vector4(3, 4, 2, 6),
	Vector4(-5, -2, 0, -5), Vector4(2, 5, -2, 2), Vector4(-0.03, -0.02, 7, 0.11)]

const SWORDS := [SHORT, ARMING, GREAT, CLUB, BRANCH, AXE, JAVELIN, SHORT]
const DAGGERS := [IRON, SHIV, KNIFE]
const STAVES := [EMBER, BONE, GNARLED]
const RHYTHM := 4

static func sword(index: int, item: String, makeshift: bool) -> Array:
	if index == 7 or (index == 0 and (makeshift or item == "sword_makeshift")): return SHORT
	if index == 5:
		if item == "hatchet_makeshift": return HATCHET
		if item == "throwing_axe": return THROWING_AXE
	return SWORDS[clampi(index, 0, SWORDS.size() - 1)]

# Signed local time: [-1,0] before contact, [0,1] after it. No dependence
# on delta, previous frames or local attack rate. Zero throughout contact.
static func beat(time: float, window: Vector2, end: float) -> float:
	if time < window.x: return maxf(-1.0, time / window.x - 1.0)
	if time > window.y and end > window.y: return minf(1.0, (time - window.y) / (end - window.y))
	return 0.0

# The bump has zero slope at both ends. With these biases its time map is
# monotone; the original source key and velocity survive at both joins.
static func phrase(u: float, bias: float) -> float:
	var arch := 4.0 * u * (1.0 - u)
	return u + bias * arch * arch

static func envelope(u: float) -> float:
	return smoothstep(0.0, 0.36, u) * (1.0 - smoothstep(0.64, 1.0, u))

static func sample(keys: Array, phase: float) -> Vector4:
	if phase == 0.0: return Vector4.ZERO
	var rhythm: Vector4 = keys[RHYTHM]
	var loading := phase < 0.0
	var u := phrase(phase + 1.0 if loading else phase, rhythm.x if loading else rhythm.y)
	var first: Vector4 = keys[0 if loading else 2]
	var last: Vector4 = keys[1 if loading else 3]
	var pose := first.lerp(last, smoothstep(0.23, 0.77, u))
	var weight := envelope(u)
	# Rotation trails translation on a second curve. No end correction pop.
	var late := phrase(u, -rhythm.w)
	pose *= weight * 0.01
	pose.w = deg_to_rad(lerpf(first.w, last.w, smoothstep(0.23, 0.77, late))) \
		* envelope(late)
	return pose
