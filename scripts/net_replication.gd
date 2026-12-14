extends RefCounted
## The simulated link this process was asked to run under, `(lag, jitter, drop)`
## - seconds, seconds, and a 0..1 chance - from `--coop-lag <seconds> [jitter]
## [drop]` on the user command line or `IRONWOOD_COOP_LAG` /
## `IRONWOOD_COOP_JITTER` / `IRONWOOD_COOP_DROP` in the environment.
## `Vector3.ZERO` - the ordinary case - makes every deferral below an inline call
## with one comparison spent on it.
##
## A two-window local match and a Tailscale match are not the same game: at 0.1 ms
## prediction, interpolation and the hitbox rewind are all measuring the same
## frame and agree for free. This is how a session is asked to prove otherwise.
static func requested_link() -> Vector3:
	var lag := 0.0
	var jitter := 0.0
	var drop := 0.0
	var args := OS.get_cmdline_user_args()
	var index := args.find("--coop-lag")
	if index >= 0 and args.size() > index + 1:
		lag = maxf(0.0, float(args[index + 1]))
		if args.size() > index + 2:
			jitter = maxf(0.0, float(args[index + 2]))
		if args.size() > index + 3:
			drop = clampf(float(args[index + 3]), 0.0, 1.0)
	if lag <= 0.0 and OS.has_environment("IRONWOOD_COOP_LAG"):
		lag = maxf(0.0, float(OS.get_environment("IRONWOOD_COOP_LAG")))
	if jitter <= 0.0 and OS.has_environment("IRONWOOD_COOP_JITTER"):
		jitter = maxf(0.0, float(OS.get_environment("IRONWOOD_COOP_JITTER")))
	if drop <= 0.0 and OS.has_environment("IRONWOOD_COOP_DROP"):
		drop = clampf(float(OS.get_environment("IRONWOOD_COOP_DROP")), 0.0, 1.0)
	return Vector3(lag, maxf(0.0, jitter), drop)


## Optional Gilbert-Elliott burst-loss continuation probability (`--coop-burst`
## or `IRONWOOD_COOP_BURST`, 0..0.9) simulating real Wi-Fi/WAN micro-outages and
## ENet reliable-channel retransmit head-of-line stalls. Defaults to 0.0 so
## existing uniform-loss tests remain bit-for-bit deterministic.
static func requested_burst() -> float:
	var burst := 0.0
	var args := OS.get_cmdline_user_args()
	var index := args.find("--coop-burst")
	if index >= 0 and args.size() > index + 1:
		burst = clampf(float(args[index + 1]), 0.0, 0.9)
	if burst <= 0.0 and OS.has_environment("IRONWOOD_COOP_BURST"):
		burst = clampf(float(OS.get_environment("IRONWOOD_COOP_BURST")), 0.0, 0.9)
	return burst

## The wire's tick rate: one tick per physics frame, held at 60 for every machine
## by `physics/common/physics_ticks_per_second`. Every stride a session fires on
## and every timeline a replica renders from is counted in these ticks, so this
## constant is the one place the wire's unit is written down.
const WIRE_TICK_HZ := 60.0
## One mob sample every fourth tick. The sender's stride (`WarbandSession.
## MOB_SEND_TICKS`) and the delay a replica renders it at are both built from this
## figure, so a body cannot be told the stream arrives at a rate it does not.
const MOB_INTERVAL_SECONDS := 4.0 / WIRE_TICK_HZ

## The client-side netcode primitives every Ironwood scene shares.
##
## `InputRing` is the local ranger's movement history: the owning peer records
## one frame per physics tick and keeps the frames the host has not acknowledged
## yet, so an authoritative correction can be replayed instead of rubber-banding
## the body back to a stale packet.
##
## `SnapshotTimeline` turns uneven arrivals into a smooth playout: it renders a
## remote body by interpolating between two known server states a short delay in
## the past and dead-reckons along its last velocity when a packet drops. The
## playout clock is nudged, never snapped, so a late packet cannot make the body
## jump forward.
##
## Both are pure data structures with no scene access: the same call sequence
## always produces the same result, which is what lets the network regressions
## drive them without a peer.

## Local effects play immediately; remote ones wait for their poses. A later
## local serial must not suppress a queued remote effect. Retire old serials
## without clearing the entire replay history when the window wraps.
class ReceiptWindow:
	const SIZE := 1024
	var highest := 0
	var _seen := PackedInt64Array()

	func accept(serial: int) -> bool:
		if serial <= 0 or serial <= highest - SIZE:
			return false
		if _seen.is_empty():
			_seen.resize(SIZE)
		var slot := serial % SIZE
		if _seen[slot] == serial:
			return false
		_seen[slot] = serial
		highest = maxi(highest, serial)
		return true


class InputRing:
	## One unacknowledged movement frame per physics tick, oldest first.
	const LIMIT := 256

	var records: Array = []
	var next_seq := 0
	var acked := -1

	func clear() -> void:
		records.clear()
		next_seq = 0
		acked = -1

	## Stores `record` as the next frame and returns its sequence number.
	func push(record: Dictionary) -> int:
		var entry := record.duplicate()
		entry["seq"] = next_seq
		next_seq += 1
		records.append(entry)
		while records.size() > LIMIT:
			records.pop_front()
		return int(entry["seq"])

	## Frames the host has applied and that must never be replayed again.
	func acknowledge(seq: int) -> void:
		acked = maxi(acked, seq)
		var keep := 0
		while keep < records.size() and int(records[keep].seq) <= acked:
			keep += 1
		if keep > 0:
			records = records.slice(keep)

	## The frame with this sequence number, or `{}` once it has been dropped.
	func record_at(seq: int) -> Dictionary:
		for record in records:
			if int(record.seq) == seq:
				return record
		return {}

	## Every frame recorded after `seq`, in order.
	func after(seq: int) -> Array:
		var out: Array = []
		for record in records:
			if int(record.seq) > seq:
				out.append(record)
		return out

	func latest_seq() -> int:
		return next_seq - 1

	func size() -> int:
		return records.size()


class SnapshotTimeline:
	## One remote body's server states, keyed by the host's simulation tick.
	const MAX_SAMPLES := 48
	const MIN_DELAY_TICKS := 1.5
	const MAX_DELAY_TICKS := 12.0
	const EXTRAPOLATION_TICKS := 8.0
	const CATCHUP_TICKS := 24.0
	const JITTER_GAIN := 2.0
	const JITTER_SMOOTHING := 0.2
	const DISCONTINUITY_METRES := 4.0

	var samples: Array = []
	var tick_seconds := 1.0 / 60.0
	## How far past the newest sample a body may be carried by its last velocity.
	## In `tick_seconds` units, so a slower stream (the mobs' 15 Hz) spends the
	## same wall-clock time instead of eight of its own ticks.
	var extrapolation_ticks := EXTRAPOLATION_TICKS
	var delay_ticks := MIN_DELAY_TICKS
	## A caller-imposed floor: the scene's `interp_delay`, or two snapshot
	## intervals for a mob stream that arrives slower than the sim tick.
	var floor_delay_ticks := MIN_DELAY_TICKS
	## Movement this big between two samples cannot be travel: it is a blink,
	## a respawn or a scene hand-off, so the buffer restarts there.
	var discontinuity_metres := DISCONTINUITY_METRES
	var playout := 0.0
	var started := false
	var has_advanced := false
	var jitter := 0.0
	var restarts := 0
	var _newest := -1
	var _arrival := 0.0
	var _previous_arrival := 0.0
	var _previous_tick := -1
	var _clock_ticks := 0.0
	var _advanced_since_push := false

	func configure(rate: float) -> void:
		tick_seconds = 1.0 / maxf(rate, 1.0)

	func clear() -> void:
		samples.clear()
		started = false
		has_advanced = false
		playout = 0.0
		_newest = -1
		_previous_tick = -1
		_clock_ticks = 0.0
		_advanced_since_push = false
		jitter = 0.0

	## Restarts the buffer at a known pose (mode changes, first packet).
	func reset_to(position: Vector3, velocity: Vector3 = Vector3.ZERO, yaw: float = 0.0,
			tick: int = 0, now: float = 0.0, payload: Variant = null) -> void:
		clear()
		delay_ticks = maxf(delay_ticks, floor_delay_ticks)
		var entry := {"tick": tick, "pos": position, "vel": velocity, "yaw": yaw}
		if payload != null:
			entry["payload"] = payload
		samples.append(entry)
		_newest = tick
		_previous_tick = tick
		_arrival = now
		_clock_ticks = float(tick)
		_advanced_since_push = false
		started = true
		playout = float(tick) - delay_ticks

	func newest_tick() -> int:
		return _newest

	func oldest_tick() -> int:
		return int(samples[0].tick) if not samples.is_empty() else -1

	## The server tick this body is currently drawn at.
	func render_tick() -> float:
		return playout

	## Our continuous local estimate of the host's arrival-aligned server tick.
	func server_tick() -> float:
		return _clock_ticks if started else float(_newest)

	## True while the buffer is empty ahead of the playout clock.
	func extrapolating() -> bool:
		return not samples.is_empty() and playout > float(samples[-1].tick)

	## Adds one authoritative state. `tick` must increase; a repeated or stale
	## tick is ignored so a reordered datagram cannot rewind the body.
	func push(tick: int, position: Vector3, velocity: Vector3, yaw: float, now: float,
			payload: Variant = null) -> bool:
		if tick <= _newest:
			return false
		if _previous_tick >= 0:
			var expected := float(tick - _previous_tick) * tick_seconds
			var actual := now - _arrival
			jitter = lerpf(jitter, absf(actual - expected), JITTER_SMOOTHING)
			delay_ticks = clampf(maxf(MIN_DELAY_TICKS + jitter / tick_seconds * JITTER_GAIN,
				floor_delay_ticks), MIN_DELAY_TICKS, MAX_DELAY_TICKS)
		var raw_intent := velocity.length()
		if not samples.is_empty():
			# The pose is the truth and the velocity is the authority's intent.
			# A body held against a wall reports its run speed while covering
			# none of it, and dead reckoning along that intent walks the replica
			# into the wall and snaps it back on the next packet - the pop a
			# player reads as a mob near cover jumping. Travel between two
			# samples is what carries forward, never faster than the intent it
			# was measured against; a stream with no velocity field at all (the
			# delve's devils) gets that travel and nothing else.
			var previous: Dictionary = samples[-1]
			var span := float(tick - int(previous.tick)) * tick_seconds
			if span > 0.0001:
				var implied: Vector3 = (position - Vector3(previous.pos)) / span
				if implied.length() < 24.0:
					velocity = implied if raw_intent <= 0.0 else implied.limit_length(raw_intent)
		var entry := {"tick": tick, "pos": position, "vel": velocity, "yaw": yaw}
		if payload != null:
			entry["payload"] = payload
		if not samples.is_empty():
			var previous: Dictionary = samples[-1]
			var span := float(tick - int(previous.tick)) * tick_seconds
			var explained := maxf(Vector3(previous.vel).length(), raw_intent) * span * 1.6 + discontinuity_metres
			if Vector3(previous.pos).distance_to(position) > explained:
				# A teleport, not motion: restart so the body appears at the new
				# pose instead of sliding across the gap.
				samples.clear()
				started = false
				has_advanced = false
				restarts += 1
		samples.append(entry)
		while samples.size() > MAX_SAMPLES:
			samples.pop_front()
		_newest = tick
		_previous_tick = tick
		_previous_arrival = _arrival
		_arrival = now
		if not started:
			started = true
			# The first packet names the playout. Starting it at the bare
			# `MIN_DELAY_TICKS` would put the clock on top of the newest snapshot
			# and leave it ahead of the floor the caller asked for until the
			# second packet arrives.
			delay_ticks = maxf(delay_ticks, floor_delay_ticks)
			_clock_ticks = float(tick)
			playout = _clock_ticks - delay_ticks
		else:
			var diff := float(tick) - _clock_ticks
			if absf(diff) > CATCHUP_TICKS or (not _advanced_since_push and diff > 0.0):
				_clock_ticks = float(tick)
			elif diff > 0.0:
				# Min-latency upper envelope: lock quickly onto fresher arrivals.
				_clock_ticks += diff * 0.35
			else:
				# Late/jittered arrivals pull the clock back very gently so
				# single-packet jitter never brakes smooth playout.
				_clock_ticks += diff * 0.06
		_advanced_since_push = false
		return true

	## Advances the playout clock by a render frame against our continuous
	## server-tick estimate so playout holds an exact 1.000x pace between
	## 15-20 Hz arrivals instead of oscillating on every packet boundary.
	func advance(delta: float) -> void:
		if not started or samples.is_empty():
			return
		var step_ticks := delta / tick_seconds
		var target := _clock_ticks - delay_ticks
		var error := target - playout
		# Advance our continuous server-tick estimate while bounding drift if packets stall.
		_clock_ticks = minf(_clock_ticks + step_ticks, float(_newest) + maxf(extrapolation_ticks, 6.0))
		_advanced_since_push = true
		has_advanced = true
		if absf(error) > CATCHUP_TICKS:
			playout = target + step_ticks
			return
		playout += step_ticks * (1.0 + clampf(error * 0.18, -0.50, 0.35))

	## Returns the latest buffered sample whose tick is at or before `playout`
	## (or the oldest sample if playout has not reached it yet).
	func sample_entry() -> Dictionary:
		if samples.is_empty():
			return {}
		for index in range(samples.size() - 1, -1, -1):
			var candidate: Dictionary = samples[index]
			if float(candidate.tick) <= playout + 0.001:
				return candidate
		return samples[0]

	## The body's pose at the playout clock.
	func sample() -> Dictionary:
		if samples.is_empty():
			return {"pos": Vector3.ZERO, "vel": Vector3.ZERO, "yaw": 0.0, "extrapolated": false}
		var newest: Dictionary = samples[-1]
		if playout >= float(newest.tick):
			var over := minf(playout - float(newest.tick), extrapolation_ticks)
			var velocity: Vector3 = newest.vel
			var out := {"pos": Vector3(newest.pos) + velocity * (over * tick_seconds),
				"vel": velocity, "yaw": float(newest.yaw), "extrapolated": over > 0.001}
			if newest.has("payload"):
				out["payload"] = newest.payload
				out["payload_tick"] = int(newest.tick)
			return out
		var oldest: Dictionary = samples[0]
		if playout <= float(oldest.tick):
			var out := {"pos": Vector3(oldest.pos), "vel": Vector3(oldest.vel),
				"yaw": float(oldest.yaw), "extrapolated": false}
			if oldest.has("payload"):
				out["payload"] = oldest.payload
				out["payload_tick"] = int(oldest.tick)
			return out
		for index in range(1, samples.size()):
			var after: Dictionary = samples[index]
			if playout > float(after.tick):
				continue
			var before: Dictionary = samples[index - 1]
			var span := maxf(float(after.tick) - float(before.tick), 0.0001)
			var weight := clampf((playout - float(before.tick)) / span, 0.0, 1.0)
			var out := {
				"pos": Vector3(before.pos).lerp(Vector3(after.pos), weight),
				"vel": Vector3(before.vel).lerp(Vector3(after.vel), weight),
				"yaw": lerp_angle(float(before.yaw), float(after.yaw), weight),
				"extrapolated": false,
			}
			if before.has("payload"):
				out["payload"] = before.payload
				out["payload_tick"] = int(before.tick)
				if after.has("payload"):
					out["next_payload"] = after.payload
					out["weight"] = weight
			return out
		var last: Dictionary = samples[-1]
		var out := {"pos": Vector3(last.pos), "vel": Vector3(last.vel),
			"yaw": float(last.yaw), "extrapolated": false}
		if last.has("payload"):
			out["payload"] = last.payload
			out["payload_tick"] = int(last.tick)
		return out


## A render buffer for one body: the wire clock, with the playout filled in from
## the body's own `interp_delay` on every snapshot it is handed.
static func body_timeline() -> SnapshotTimeline:
	var timeline := SnapshotTimeline.new()
	timeline.configure(WIRE_TICK_HZ)
	return timeline


## A render buffer for a mob stream. Every mob sample is labelled with the same
## 60 Hz simulation tick the bodies are - one tick is one physics frame here as it
## is everywhere else - and the mobs simply *send* on every fourth one. The two
## knobs that used to be counted in stream intervals (the delay floor and the
## dead-reckoning window) are wall clock, converted through `tick_seconds`, so the
## receiver renders the same 133 ms behind it always did.
##
## The old default configured this timeline at 15 Hz, which meant a mob counter
## that advanced once per packet: after the sender dropped a banked interval on a
## hitch, its numbers no longer mapped to elapsed time and the receiver sized the
## gap from a label that lied. The mobs were the only stream whose tick was a
## packet count.
static func mob_timeline() -> SnapshotTimeline:
	var timeline := SnapshotTimeline.new()
	timeline.configure(WIRE_TICK_HZ)
	# Two snapshot intervals: enough to render across one lost datagram, short
	# enough that a mob's run reads as the run it is.
	timeline.floor_delay_ticks = 2.0 * MOB_INTERVAL_SECONDS / timeline.tick_seconds
	timeline.extrapolation_ticks = 2.0 * MOB_INTERVAL_SECONDS / timeline.tick_seconds
	timeline.discontinuity_metres = 2.0
	return timeline


## The shared playout clock: one timeline fed by every snapshot arrival, so a
## peer can say which server tick it was looking at when it acted.
class NetClock:
	## The clock is a timeline with no body: the tuning lives on the timeline.
	var timeline: SnapshotTimeline = SnapshotTimeline.new()

	func configure(rate: float, delay_seconds: float) -> void:
		timeline.configure(rate)
		timeline.floor_delay_ticks = clampf(delay_seconds / timeline.tick_seconds,
			SnapshotTimeline.MIN_DELAY_TICKS, SnapshotTimeline.MAX_DELAY_TICKS)

	func ingest(tick: int, now: float) -> bool:
		return timeline.push(tick, Vector3.ZERO, Vector3.ZERO, 0.0, now)

	func advance(delta: float) -> void:
		timeline.advance(delta)

	func render_tick() -> int:
		return int(floor(timeline.render_tick()))

	func newest_tick() -> int:
		return timeline.newest_tick()

	func server_tick() -> float:
		return timeline.server_tick()

	func delay_seconds() -> float:
		return timeline.delay_ticks * timeline.tick_seconds

	func clear() -> void:
		timeline.clear()

## A simulated link for the high-frequency streams. Localhost hides netcode
## defects because the past and the present are the same frame: prediction,
## interpolation and the hitbox rewind all look correct at 0.1 ms. Holding every
## high-frequency packet for `lag` seconds (± `jitter`) reproduces a real link —
## including the reordering jitter causes — so a two-window local match shows
## what a Tailscale match shows. Disabled means each callback runs inline and
## costs one comparison.
class LagQueue:
	## The delay applied to each deferred callback, in seconds.
	var lag := 0.0
	## Uniform spread added or subtracted from `lag`, in seconds.
	var jitter := 0.0
	## Chance that a packet marked `lossy` is thrown away instead of delayed. A
	## real link loses datagrams, and the failures a player reports - a mob
	## blinking, a hit that does not land - are loss failures far more often than
	## latency ones. Only streams the wire already sends unreliably may be marked:
	## dropping a reliable intent would be the harness failing the game, not the
	## game failing the link.
	var drop := 0.0
	## Gilbert-Elliott burst continuation probability (0 = independent drops).
	var burst_loss := 0.0
	## Lossy packets thrown away since `configure`.
	var discarded := 0
	## Consecutive burst-loss drops observed (proves real internet burstiness).
	var burst_drops := 0
	## Simulated ENet reliable-channel retransmission stalls.
	var reliable_retransmits := 0
	## Seconds spent *in the queue* by every released packet - from the moment it
	## was deferred to the moment it was let go, not the overshoot past its due
	## time - and how many were released. `mean_wait()` is how a run proves the
	## delay it asked for, instead of proving only that packets passed through a
	## queue at all.
	var waited := 0.0
	var delivered := 0
	## Callbacks still waiting, for a QC readout.
	var held := 0
	## Callbacks released since `configure`: a match proves the link was really on
	## by counting them, so a lag run cannot quietly pass with the switch off.
	var released := 0
	var _items: Array = []
	var _rng := RandomNumberGenerator.new()
	var _in_burst := false
	var _reliable_due: Dictionary = {}
	var _seq := 0

	func configure(seconds: float, spread_seconds: float, loss: float = 0.0, burst: float = 0.0) -> void:
		lag = maxf(seconds,0.0)
		# Jitter wider than the lag would time-travel a packet into the past.
		jitter = clampf(spread_seconds,0.0,lag)
		drop = clampf(loss,0.0,1.0)
		burst_loss = clampf(burst, 0.0, 0.9)
		# Seeded so a repeated run measures the same link.
		_rng.seed = 0x51ED
		_items.clear()
		held = 0
		released = 0
		discarded = 0
		burst_drops = 0
		reliable_retransmits = 0
		_in_burst = false
		_reliable_due.clear()
		_seq = 0
		waited = 0.0
		delivered = 0

	func active() -> bool:
		return lag > 0.0 or jitter > 0.0 or drop > 0.0

	## The mean time a released packet spent held, in seconds.
	func mean_wait() -> float:
		return 0.0 if delivered <= 0 else waited / float(delivered)

	func defer(call: Callable, lossy: bool = false, peer_id: int = 0, channel: int = 0) -> void:
		if not active():
			call.call()
			return
		if lossy and drop > 0.0:
			if burst_loss > 0.0:
				var lost := false
				if _in_burst:
					lost = _rng.randf() < burst_loss
					if lost:
						burst_drops += 1
					else:
						_in_burst = false
				else:
					lost = _rng.randf() < drop
					if lost:
						_in_burst = true
				if lost:
					discarded += 1
					return
			elif _rng.randf() < drop:
				discarded += 1
				return
		var now := Time.get_ticks_msec()/1000.0
		var due := now + maxf(0.0, lag + _rng.randf_range(-jitter, jitter))
		if not lossy:
			# Real ENet reliable-ordered channels ALWAYS preserve FIFO order per
			# (peer, channel) and stall on packet loss instead of reordering.
			var lane := Vector2i(peer_id, channel)
			var prev_due := float(_reliable_due.get(lane, 0.0))
			if drop > 0.0 and drop < 1.0 and _rng.randf() < drop:
				due += maxf(0.04, lag * 1.6 + _rng.randf_range(0.0, jitter))
				reliable_retransmits += 1
			if due < prev_due:
				due = prev_due
			_reliable_due[lane] = due
		_seq += 1
		_items.append({"at": due, "from": now, "seq": _seq, "call": call})
		held = _items.size()

	## Releases what the wall clock has made due. The caller owns the tick: a peer
	## drains once per physics frame, so a held packet lands on the frame the link
	## would have delivered it.
	func drain() -> void:
		release(Time.get_ticks_msec() / 1000.0)

	## Runs every callback whose delay has elapsed, sorted by exact due time
	## (and enqueue order on ties). Due calls are collected first so a callback
	## may queue more work without disturbing the sweep.
	func release(now: float) -> void:
		if _items.is_empty():
			return
		var due: Array = []
		var pending: Array = []
		for item in _items:
			if float(item.at) <= now:
				due.append(item)
			else:
				pending.append(item)
		_items = pending
		held = _items.size()
		if due.size() > 1:
			due.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				var da := float(a.at)
				var db := float(b.at)
				if absf(da - db) > 0.000001:
					return da < db
				return int(a.seq) < int(b.seq))
		for item in due:
			waited += maxf(0.0, now - float(item.get("from", item.at)))
			delivered += 1
			(item.call as Callable).call()
		released += due.size()

	func clear() -> void:
		_items.clear()
		held = 0
		released = 0
		discarded = 0
		burst_drops = 0
		reliable_retransmits = 0
		_in_burst = false
		_reliable_due.clear()
		_seq = 0
		waited = 0.0
		delivered = 0
