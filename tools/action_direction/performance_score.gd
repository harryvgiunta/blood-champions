extends RefCounted
## Offline score reader. A bake consumes the complete set or nothing; the caller
## validates each source name against the AnimationPlayer it actually imported.
const Rules = preload("res://scripts/ability_rules.gd")
const BRIEFS := "res://tools/action_direction/briefs.json"
const POSES := "res://tools/action_direction/poses"
const ARCHER := "res://scripts/archer.gd"
const ORDINARY := "greatsword_overhead"
const MEDICINES := {"bandage": "bandage", "healing_potion": "potion"}
const WIDTH := {"hip": 3, "twist": 5, "lf": 4, "rf": 4, "lh": 3, "rh": 3}
const ROTATIONS := ["right_rot", "left_rot"]
const HZ := 60.0

var id: String
var source: String
var seconds: float
var times: Array[float] = []
var landmarks: Array[float] = []

var _knots: Array[float] = []
var _widths: Dictionary
# Column 0 is source phase. Remaining columns are the components of _widths,
# in insertion order. Arrays stay float64 throughout score evaluation.
var _rows: Array[PackedFloat64Array] = []
var _slopes: Array[PackedFloat64Array] = []


static func _error(message: String) -> bool:
	push_error("Action performance: " + message)
	return false


static func _parse_object(text: String, label: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK:
		_error("%s:%d: %s" % [label, json.get_error_line(), json.get_error_message()])
		return {}
	if not json.data is Dictionary or json.data.is_empty():
		_error(label + ": expected a nonempty object")
		return {}
	return json.data


static func _read_object(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		_error("Cannot read %s: %s" % [path, error_string(FileAccess.get_open_error())])
		return {}
	return _parse_object(file.get_as_text(), path)


static func _medicine_table() -> Dictionary:
	# Loading Archer can load the very library we are about to bake. Extract
	# only this top-level dictionary, and parse it as data, never as a script.
	# Godot JSON accepts the literal's trailing member comma.
	var pattern := RegEx.new()
	pattern.compile(r"(?ms)^const[ \t]+CONSUMABLE_DATA[ \t]*:?=[ \t]*(\{.*?^\})[ \t]*\r?$")
	var found := pattern.search(FileAccess.get_file_as_string(ARCHER))
	if found == null:
		_error(ARCHER + ": cannot locate literal CONSUMABLE_DATA")
		return {}
	return _parse_object(found.get_string(1), ARCHER + ":CONSUMABLE_DATA")


static func _number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))


static func _in_range(value: Variant, upper: float) -> bool:
	return _number(value) and value >= 0.0 and value <= upper


static func _name(value: Variant) -> bool:
	return value is String and not value.is_empty() and value == value.strip_edges()


static func load_all() -> Array:
	var briefs := _read_object(BRIEFS)
	if briefs.is_empty():
		return []
	var expected := Rules.performed_ids()
	expected.append_array([ORDINARY, "bandage", "healing_potion"])
	expected.sort()
	if expected.size() != 55 or briefs.size() != expected.size():
		_error("Expected 52 catalog entries plus overhead and two medicines; found %d ids and %d briefs" % [expected.size(), briefs.size()])
		return []
	var files := PackedStringArray()
	for i in expected.size():
		var key: String = expected[i]
		if not key.is_valid_ascii_identifier() or (i > 0 and key == expected[i - 1]):
			_error("Unsafe or duplicate id: " + key)
			return []
		var brief: Variant = briefs.get(key)
		if not brief is Dictionary or not _name(brief.get("motion")) or not _name(brief.get("vfx")):
			_error(BRIEFS + ": missing or invalid brief for " + key)
			return []
		files.append(key + ".json")

	var dir := DirAccess.open(POSES)
	if dir == null:
		_error("Cannot open " + POSES)
		return []
	for filename in dir.get_files():
		if filename.get_extension().to_lower() == "json" and not files.has(filename):
			_error("Unexpected score: " + POSES.path_join(filename))
			return []
	var medicines := _medicine_table()
	if medicines.is_empty():
		return []
	var scores := []
	for i in expected.size():
		var path := POSES.path_join(files[i])
		var doc := _read_object(path)
		if doc.is_empty():
			return []
		var score = new()
		score.id = expected[i]
		if not score._read_keys(doc, path) or not score._set_clock(medicines):
			return []
		scores.append(score)
	return scores


func _read_keys(doc: Dictionary, path: String) -> bool:
	if doc.size() != 3 or doc.get("id") != id or not _name(doc.get("source")) or not doc.get("keys") is Array:
		return _error(path + ": expected matching id, source clip name and keys array")
	source = doc.source
	var keys: Array = doc["keys"]
	if keys.size() < 6 or keys.size() > 15:
		return _error(path + ": expected 6 to 15 authored keys")
	_widths = WIDTH.duplicate()
	for key in keys:
		if not key is Dictionary:
			return _error(path + ": each key must be an object")
		for rot in ROTATIONS:
			if key.has(rot):
				_widths[rot] = 3
	for i in keys.size():
		var key: Dictionary = keys[i]
		var label := "%s keys[%d]" % [path, i]
		if not _in_range(key.get("p"), 1.0) or not _in_range(key.get("src"), 1.0):
			return _error(label + ": p and src must be finite normalized numbers")
		var p := float(key.p)
		if (i == 0 and p != 0.0) or (i > 0 and p <= _knots[i - 1]) or (i == keys.size() - 1 and p != 1.0):
			return _error(label + ": key times must strictly increase from 0 to 1")
		for field in key:
			if field != "p" and field != "src" and not _widths.has(field):
				return _error(label + ": unknown field " + str(field))
		var row := PackedFloat64Array([float(key.src)])
		for field: String in _widths:
			var width: int = _widths[field]
			if not key.has(field) and field in ROTATIONS:
				row.resize(row.size() + width) # Unspecified additive rotation is zero.
				continue
			var vector: Variant = key.get(field)
			if not vector is Array or vector.size() != width:
				return _error("%s.%s: expected %d components" % [label, field, width])
			for component in vector:
				if not _number(component):
					return _error("%s.%s: expected finite numbers" % [label, field])
				row.append(float(component))
		_knots.append(p)
		_rows.append(row)
	return true


func _set_clock(medicines: Dictionary) -> bool:
	if id == ORDINARY:
		# This score is in High Chop SOURCE time, before the runtime swing warp.
		if source != "Sword_High_Chop":
			return _error(id + ": ordinary overhead requires the Ranger High Chop source")
		seconds = 1.0
		landmarks.append_array([0.22, 0.36, 0.41, 0.52, 0.66])
	else:
		var definition: Dictionary = Rules.by_id(id)
		if definition.get("id") != id:
			return _error(id + ": missing catalog definition")
		if MEDICINES.has(id):
			var kind: String = MEDICINES[id]
			var medicine: Variant = medicines.get(kind)
			if definition.get("consume") != kind or not medicine is Dictionary or not _number(medicine.get("seconds")):
				return _error(id + ": missing channel clock in CONSUMABLE_DATA")
			if source != medicine.get("clip"):
				return _error(id + ": score does not use the channel's attached-prop clip")
			seconds = float(medicine.seconds)
		else:
			if not _number(definition.get("duration")):
				return _error(id + ": missing or nonfinite duration")
			seconds = float(definition.duration)
		if seconds <= 0.0:
			return _error(id + ": duration must be positive")
		for clock in ["strike_leap", "travel_seconds"]:
			if definition.has(clock):
				if not _in_range(definition[clock], seconds):
					return _error(id + ": invalid " + clock)
				landmarks.append(float(definition[clock]) / seconds)
		var cues: Variant = definition.get("cues", [])
		if not cues is Array or (cues.is_empty() and not MEDICINES.has(id)):
			return _error(id + ": missing cue clock")
		var last := -1.0
		for cue in cues:
			if not cue is Dictionary or not _name(cue.get("cue")) or not _in_range(cue.get("at"), seconds):
				return _error(id + ": invalid cue name or time")
			var at := float(cue.at)
			if at < last:
				return _error(id + ": cues out of order")
			last = at # Simultaneous shots are valid; one sample serves the whole volley.
			landmarks.append(at / seconds)
	_sort_unique(landmarks)
	# Godot looks up transform keys with a 1e-5 time tolerance, not float
	# equality. Give an exact game-clock event priority over its rounded score
	# spelling, and move the spline knot WITH its value before computing slopes.
	# A physical tick takes third priority. Intentional 0.0001 sprint seams
	# remain two keys; never collapse two distinctly authored poses.
	for i in _knots.size():
		var p := _knots[i]
		for event: float in landmarks:
			if absf(p - event) <= 0.00001:
				_knots[i] = event
				break
		if i > 0 and _knots[i] - _knots[i - 1] <= 0.00001:
			return _error(id + ": adjacent pose knots not resolvable by AnimationPlayer")
	landmarks.append_array(_knots)
	_sort_unique(landmarks)
	times.assign(landmarks)
	for tick in ceili(seconds * HZ):
		var t := float(tick) / HZ / seconds
		var hi := landmarks.bsearch(t)
		if (hi == landmarks.size() or landmarks[hi] - t > 0.00001) and (hi == 0 or t - landmarks[hi - 1] > 0.00001):
			times.append(t)
	_sort_unique(times)
	return _build_slopes()


static func _sort_unique(values: Array[float]) -> void:
	values.sort()
	var count := 0
	for value: float in values:
		if count == 0 or value != values[count - 1]:
			values[count] = value
			count += 1
	values.resize(count)


func _build_slopes() -> bool:
	# Minmod-limited cubic Hermite. Both endpoint slopes on any interval
	# have its secant's sign and at most its magnitude, so the curve cannot
	# overshoot. Adjacent intervals share a derivative even through reversals.
	var previous := PackedFloat64Array()
	for i in range(_rows.size() - 1):
		var span := _knots[i + 1] - _knots[i]
		var secants := PackedFloat64Array()
		var slopes := PackedFloat64Array()
		for j in _rows[i].size():
			var d := (_rows[i + 1][j] - _rows[i][j]) / span
			if not is_finite(d):
				return _error("%s: unrepresentable slope at key %d" % [id, i])
			secants.append(d)
			if i == 0:
				slopes.append(d)
			elif signf(d) == signf(previous[j]):
				slopes.append(signf(d) * minf(absf(d), absf(previous[j])))
			else:
				slopes.append(0.0)
		_slopes.append(slopes)
		previous = secants
	_slopes.append(previous)
	return true


func sample(p: float) -> Dictionary:
	if not is_finite(p):
		_error(id + ": nonfinite sample time")
		return {}
	p = clampf(p, 0.0, 1.0)
	var hi := _knots.bsearch(p)
	var values := _rows[hi]
	if p != _knots[hi]:
		var lo := hi - 1
		var span := _knots[hi] - _knots[lo]
		var t := (p - _knots[lo]) / span
		var blend := t * t * (3.0 - 2.0 * t)
		var left := t * (1.0 - t) * (1.0 - t) * span
		var right := -t * t * (1.0 - t) * span
		values = PackedFloat64Array()
		for j in _rows[lo].size():
			var a := _rows[lo][j]
			var b := _rows[hi][j]
			values.append(lerpf(a, b, blend) + left * _slopes[lo][j] + right * _slopes[hi][j])
	var out := {"src": values[0]}
	var column := 1
	for field in _widths:
		var width: int = _widths[field]
		var vector: Array[float] = []
		for j in width:
			vector.append(values[column + j])
		out[field] = vector
		column += width
	return out
