class_name VoiceLibrary
extends RefCounted
## Who in this world has a voice, which lines they have, and how often a body is
## allowed to say them.
##
## A voice is a folder of takes - `assets/audio/voice/<voice>/<stem>_NN.ogg` -
## and one row per cue. The row says what the cue is for: a level, a pitch
## spread, a chance it fires at all, a cooldown before the same body may say it
## again and, for a line that answers a blow, the share of the pool that blow
## has to take. `SfxLibrary` still owns the take itself, so a line is played by
## the same mixer as a sword landing; this table only decides *whether* and
## *which*.
##
## The files are the only thing a new voice needs. `ensure()` probes the folder
## for the takes that are actually there, so a voice whose recording has not
## been delivered registers nothing and every cue for it is a silent no-op -
## no warning per call, no missing-stream spam. `missing()` is the audit: it
## names the voices and stems whose takes are not on disk yet.
##
## This is the healthy mix the game asks for, in one place:
##   * the *trigger* is logical - a wolf that commits a bite, a body that takes
##     a blow over its threshold, a keeper that is spoken to;
##   * the *cue* is picked by the body's own state, never by a timer;
##   * the *decision to speak* is random - `chance`, then a per-cue cooldown, so
##     a fight has breath in it and a kill does not always get a quip;
##   * the *take* is random too, never twice running (`Audio._variant_for`), and
##     every take carries a pitch spread so three growls are nine sounds.

const DIR := "res://assets/audio/voice/"
## The pool a spoken line plays on (see `AudioManager.VOICES_VOICE`): long
## sounds never steal a combat voice, and a blow never cuts a line.
const POOL := "voice"

## The character id selects a stable human voice across saves and peers.
const PROFILES := ["player", "veteran", "bruiser", "scout", "hothead"]

## One policy for player damage, kills and downed-state lines. Recordings are
## profile-specific; only delivered takes are registered in the audio bank.
const PLAYER_CUES := {
	# A blow that took a real bite of the body's pool: "arrghhhh", "fuck".
	"hurt": {"stem": "hurt", "count": 2, "db": -9.0, "pitch": [0.96, 1.04],
		"chance": 0.55, "cooldown": 3.5, "share": 0.18,
		"unit_size": 5.0, "max_distance": 26.0, "cutoff": 9000.0},
	# A blow that could have ended it: the line the player remembers, so it
	# needs a third of the pool and then its own roll - and it is rarer than
	# `hurt` even when it fires, because a body that says it every fight is
	# reading its own health bar out loud.
	"big_hit": {"stem": "big_hit", "count": 2, "db": -7.0, "pitch": [0.94, 1.02],
		"chance": 0.55, "cooldown": 9.0, "share": 0.35,
		"unit_size": 5.0, "max_distance": 26.0, "cutoff": 9000.0},
	# Leave enough space between kill quips to hear the fight.
	"kill": {"stem": "kill", "count": 3, "db": -10.0, "pitch": [0.94, 1.06],
		"chance": 0.3, "cooldown": 9.0,
		"unit_size": 5.0, "max_distance": 24.0, "cutoff": 9000.0},
	# Downed: the first gasp as the blow lands, then the bleed clock's ragged
	# moans (`VoiceEmitter.DOWNED_AFTER`), and no cooldown at all - it is the
	# only thing that body has left to say.
	"downed": {"stem": "downed", "count": 3, "db": -11.0, "pitch": [0.92, 1.0],
		"chance": 0.9, "cooldown": 0.0,
		"unit_size": 5.0, "max_distance": 22.0, "cutoff": 9000.0},
}

## The keepers share one line set: the same beats - a greeting when the counter
## is approached, a word after a trade - differ only in whose takes answer them.
const KEEPER := {
	"greet": {"stem": "greet", "count": 3, "db": -9.0, "pitch": [0.94, 1.06],
		"chance": 1.0, "cooldown": 6.0,
		"unit_size": 4.0, "max_distance": 22.0, "cutoff": 9000.0},
	"done": {"stem": "done", "count": 2, "db": -11.0, "pitch": [0.96, 1.04],
		"chance": 0.8, "cooldown": 2.0,
		"unit_size": 4.0, "max_distance": 22.0, "cutoff": 9000.0},
}

## voice -> cue -> the row.
##
## `stem`/`count` name the takes (`count` is the cap; the probe stops at the
## first missing index). `db` is the line's place in the mix. `chance` is the
## odds it fires when asked, `cooldown` the seconds before the same body may say
## that cue again, and `share` the fraction of max health a blow must take for a
## damage cue to answer it at all.
const VOICES := {
	## The briar wolf telegraphs its bite and announces its death.
	"wolf": {
		# A growl going into the bite, not on the swing: spatialized with inverse-square
		# falloff and air muffling so distant wolves never bark inside the player's ear.
		"attack": {"stem": "growl", "count": 3, "db": -14.0, "pitch": [0.92, 1.04],
			"chance": 0.38, "cooldown": 5.0,
			"unit_size": 4.5, "max_distance": 32.0, "cutoff": 4000.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
		# The death: every time, pitched down and spatially muffled so packs stay atmospheric.
		"death": {"stem": "death", "count": 6, "db": -10.5, "pitch": [0.80, 0.90],
			"chance": 1.0, "cooldown": 0.0,
			"unit_size": 5.0, "max_distance": 34.0, "cutoff": 4200.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
	},
	## Pale Gorge Shard-Hound: muted crystalline frost-jaw chitter & hollow ice-snuff
	## (distinct from Briar Wolves, tightly spatialized and muffled so packs never whine).
	"frost_hound": {
		"attack": {"stem": "snarl", "count": 5, "db": -16.0, "pitch": [0.90, 1.08],
			"chance": 0.32, "cooldown": 6.0,
			"unit_size": 3.5, "max_distance": 26.0, "cutoff": 3400.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
		"death": {"stem": "death", "count": 5, "db": -13.5, "pitch": [0.88, 1.08],
			"chance": 0.55, "cooldown": 0.35,
			"unit_size": 4.0, "max_distance": 28.0, "cutoff": 3600.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
	},
	## Pale Gorge Rime-Sapling: hollow resonant frozen-wood chatter & crack collapse.
	"rime_sapling": {
		"attack": {"stem": "chatter", "count": 5, "db": -14.5, "pitch": [0.88, 1.08],
			"chance": 0.36, "cooldown": 5.5,
			"unit_size": 4.0, "max_distance": 28.0, "cutoff": 3400.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
		"death": {"stem": "death", "count": 5, "db": -11.5, "pitch": [0.88, 1.08],
			"chance": 0.80, "cooldown": 0.25,
			"unit_size": 4.5, "max_distance": 30.0, "cutoff": 3600.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
	},
	## Drowned Causeway Rotten Sea Captain Boss: brine-soaked undead pirate snarls
	## & dramatic collapsing drowned-admiral death groan (warmly muffled ~3.6 kHz).
	"sea_captain": {
		"attack": {"stem": "attack", "count": 5, "db": -7.0, "pitch": [0.91, 1.06],
			"chance": 0.55, "cooldown": 3.5,
			"unit_size": 8.0, "max_distance": 60.0, "cutoff": 3600.0},
		"death": {"stem": "death", "count": 4, "db": -4.0, "pitch": [0.93, 1.04],
			"chance": 1.0, "cooldown": 0.0,
			"unit_size": 10.0, "max_distance": 76.0, "cutoff": 3600.0},
	},
	## Briarwood Watchers, Hollow Wardens, Ossuary Stalkers, Gallowsroot:
	## hollow creaking ironwood groan & dry rattle collapse.
	"hollow_warden": {
		"attack": {"stem": "attack", "count": 4, "db": -13.5, "pitch": [0.90, 1.08],
			"chance": 0.35, "cooldown": 5.5,
			"unit_size": 4.2, "max_distance": 30.0, "cutoff": 3500.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
		"death": {"stem": "death", "count": 4, "db": -10.5, "pitch": [0.88, 1.08],
			"chance": 0.78, "cooldown": 0.25,
			"unit_size": 4.6, "max_distance": 32.0, "cutoff": 3500.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
	},
	## The Lich Boss: cavernous spectral hiss & shattering phylactery collapse.
	"the_lich": {
		"attack": {"stem": "attack", "count": 5, "db": -6.5, "pitch": [0.92, 1.06],
			"chance": 0.60, "cooldown": 3.5,
			"unit_size": 9.0, "max_distance": 68.0, "cutoff": 3700.0},
		"death": {"stem": "death", "count": 4, "db": -4.0, "pitch": [0.93, 1.04],
			"chance": 1.0, "cooldown": 0.0,
			"unit_size": 11.0, "max_distance": 80.0, "cutoff": 3600.0},
	},
	## Hell Goat & Cinder Devils: guttural volcanic snarl-bleat & cinder crumble.
	"hell_goat": {
		"attack": {"stem": "attack", "count": 4, "db": -13.0, "pitch": [0.90, 1.08],
			"chance": 0.38, "cooldown": 5.0,
			"unit_size": 4.5, "max_distance": 32.0, "cutoff": 3500.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
		"death": {"stem": "death", "count": 4, "db": -10.0, "pitch": [0.88, 1.06],
			"chance": 0.85, "cooldown": 0.25,
			"unit_size": 5.0, "max_distance": 34.0, "cutoff": 3400.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
	},
	## Succubus: eerie dark-fantasy demonic whisper-wail & hollow dissipating sigh.
	"succubus": {
		"attack": {"stem": "attack", "count": 4, "db": -13.5, "pitch": [0.92, 1.06],
			"chance": 0.38, "cooldown": 5.5,
			"unit_size": 4.8, "max_distance": 34.0, "cutoff": 3600.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
		"death": {"stem": "death", "count": 4, "db": -10.5, "pitch": [0.90, 1.06],
			"chance": 0.85, "cooldown": 0.25,
			"unit_size": 5.2, "max_distance": 36.0, "cutoff": 3600.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
	},
	## Devil Spawn & Magma Salamander: sizzling hiss-chitter & bubbling melt.
	"spawn": {
		"attack": {"stem": "attack", "count": 4, "db": -14.5, "pitch": [0.90, 1.10],
			"chance": 0.32, "cooldown": 5.5,
			"unit_size": 3.8, "max_distance": 26.0, "cutoff": 3500.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
		"death": {"stem": "death", "count": 4, "db": -11.5, "pitch": [0.88, 1.08],
			"chance": 0.65, "cooldown": 0.30,
			"unit_size": 4.2, "max_distance": 28.0, "cutoff": 3400.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
	},
	## Demon Beast & Brimstone Ram: sub-bass horned bellow & seismic collapse.
	"beast": {
		"attack": {"stem": "attack", "count": 4, "db": -10.5, "pitch": [0.90, 1.06],
			"chance": 0.45, "cooldown": 4.5,
			"unit_size": 6.0, "max_distance": 42.0, "cutoff": 3400.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
		"death": {"stem": "death", "count": 4, "db": -8.0, "pitch": [0.90, 1.06],
			"chance": 0.95, "cooldown": 0.20,
			"unit_size": 6.5, "max_distance": 46.0, "cutoff": 3300.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
	},
	## Stone & Ashen Gargoyle: grinding stone-jaw screech & crumbling granite shatter.
	"gargoyle": {
		"attack": {"stem": "attack", "count": 4, "db": -12.5, "pitch": [0.90, 1.08],
			"chance": 0.38, "cooldown": 5.0,
			"unit_size": 5.0, "max_distance": 36.0, "cutoff": 3500.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
		"death": {"stem": "death", "count": 4, "db": -9.5, "pitch": [0.88, 1.08],
			"chance": 0.90, "cooldown": 0.25,
			"unit_size": 5.5, "max_distance": 38.0, "cutoff": 3600.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
	},
	## Flying Screech Bat: muted echolocation chitter & fluttering death.
	"screech_bat": {
		"attack": {"stem": "attack", "count": 4, "db": -14.5, "pitch": [0.90, 1.08],
			"chance": 0.32, "cooldown": 5.5,
			"unit_size": 4.0, "max_distance": 28.0, "cutoff": 3400.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
		"death": {"stem": "death", "count": 4, "db": -11.5, "pitch": [0.88, 1.08],
			"chance": 0.70, "cooldown": 0.30,
			"unit_size": 4.4, "max_distance": 30.0, "cutoff": 3300.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
	},
	## Ocular Spider & Spiderlings: chitinous mandible click-hiss & wet arachnid burst.
	"ocular": {
		"attack": {"stem": "attack", "count": 4, "db": -14.5, "pitch": [0.90, 1.10],
			"chance": 0.34, "cooldown": 5.5,
			"unit_size": 3.8, "max_distance": 28.0, "cutoff": 3500.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
		"death": {"stem": "death", "count": 4, "db": -11.5, "pitch": [0.88, 1.08],
			"chance": 0.70, "cooldown": 0.30,
			"unit_size": 4.2, "max_distance": 30.0, "cutoff": 3500.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
	},
	## Blood Spawn & Maw Matriarch: wet visceral pulsing squelch-hiss & viscous rupture.
	"blood_spawn": {
		"attack": {"stem": "attack", "count": 4, "db": -14.0, "pitch": [0.90, 1.08],
			"chance": 0.34, "cooldown": 5.0,
			"unit_size": 4.0, "max_distance": 28.0, "cutoff": 3300.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
		"death": {"stem": "death", "count": 4, "db": -11.0, "pitch": [0.88, 1.08],
			"chance": 0.75, "cooldown": 0.25,
			"unit_size": 4.4, "max_distance": 30.0, "cutoff": 3300.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
	},
	## Drowned Causeway Anchor-Brute: waterlogged diver-bell groan & barnacle bellow.
	"anchor_brute": {
		"attack": {"stem": "attack", "count": 4, "db": -11.0, "pitch": [0.90, 1.06],
			"chance": 0.42, "cooldown": 4.8,
			"unit_size": 5.5, "max_distance": 38.0, "cutoff": 3300.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
		"death": {"stem": "death", "count": 4, "db": -8.5, "pitch": [0.90, 1.06],
			"chance": 0.90, "cooldown": 0.20,
			"unit_size": 6.0, "max_distance": 42.0, "cutoff": 3300.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
	},
	## Drowned Causeway Fin-Stalker: wet amphibious gill-snarl & lunging tide-rasp.
	"fin_stalker": {
		"attack": {"stem": "attack", "count": 4, "db": -13.5, "pitch": [0.90, 1.08],
			"chance": 0.36, "cooldown": 5.0,
			"unit_size": 4.2, "max_distance": 30.0, "cutoff": 3500.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
		"death": {"stem": "death", "count": 4, "db": -10.5, "pitch": [0.88, 1.08],
			"chance": 0.80, "cooldown": 0.25,
			"unit_size": 4.6, "max_distance": 32.0, "cutoff": 3400.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
	},
	## Drowned Causeway Abyssal Mortar: armored crustacean clack & pressurized acid belch.
	"abyssal_mortar": {
		"attack": {"stem": "attack", "count": 4, "db": -12.5, "pitch": [0.90, 1.08],
			"chance": 0.40, "cooldown": 5.0,
			"unit_size": 4.8, "max_distance": 36.0, "cutoff": 3400.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
		"death": {"stem": "death", "count": 4, "db": -9.5, "pitch": [0.88, 1.08],
			"chance": 0.85, "cooldown": 0.25,
			"unit_size": 5.2, "max_distance": 38.0, "cutoff": 3500.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
	},
	## Drowned Causeway Reef-Crab: rapid armored chitin clatter, pincer hiss & shell crack.
	"reef_crab": {
		"alert": {"stem": "alert", "count": 2, "db": -14.0, "pitch": [0.92, 1.08],
			"chance": 0.35, "cooldown": 6.0,
			"unit_size": 4.0, "max_distance": 28.0, "cutoff": 3300.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
		"attack": {"stem": "attack", "count": 2, "db": -13.0, "pitch": [0.90, 1.10],
			"chance": 0.38, "cooldown": 4.5,
			"unit_size": 4.0, "max_distance": 28.0, "cutoff": 3300.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
		"hurt": {"stem": "hurt", "count": 2, "db": -14.5, "pitch": [0.90, 1.08],
			"chance": 0.40, "cooldown": 2.5, "share": 0.14,
			"unit_size": 3.8, "max_distance": 26.0, "cutoff": 3300.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
		"death": {"stem": "death", "count": 2, "db": -10.5, "pitch": [0.88, 1.08],
			"chance": 0.80, "cooldown": 0.25,
			"unit_size": 4.4, "max_distance": 32.0, "cutoff": 3400.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
		"idle": {"stem": "idle", "count": 2, "db": -18.0, "pitch": [0.90, 1.10],
			"chance": 0.22, "cooldown": 8.0,
			"unit_size": 3.2, "max_distance": 22.0, "cutoff": 3200.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
	},
	## Pale Gorge Glacier-Ram: frost-cracking alpine horn bellow & icy avalanche collapse.
	"glacier_ram": {
		"attack": {"stem": "attack", "count": 4, "db": -11.5, "pitch": [0.90, 1.06],
			"chance": 0.42, "cooldown": 4.8,
			"unit_size": 5.5, "max_distance": 40.0, "cutoff": 3400.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
		"death": {"stem": "death", "count": 4, "db": -9.0, "pitch": [0.90, 1.06],
			"chance": 0.90, "cooldown": 0.20,
			"unit_size": 6.0, "max_distance": 44.0, "cutoff": 3400.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
	},
	## Pale Gorge Frost-Valkyrie: ethereal crystalline choir-shriek & glass-prism shatter.
	"frost_valkyrie": {
		"attack": {"stem": "attack", "count": 4, "db": -11.5, "pitch": [0.92, 1.06],
			"chance": 0.42, "cooldown": 5.0,
			"unit_size": 5.5, "max_distance": 42.0, "cutoff": 3700.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
		"death": {"stem": "death", "count": 4, "db": -8.5, "pitch": [0.90, 1.06],
			"chance": 0.95, "cooldown": 0.20,
			"unit_size": 6.2, "max_distance": 46.0, "cutoff": 3700.0,
			"attenuation": SfxLibrary.ATTENUATION_INVERSE_SQUARE},
	},
	## Pale Gorge Glacier Sovereign Boss: regal booming sub-zero frozen warlord roar
	## & shattering crystal-crown death (wide boss reach, warmly muffled ~3.6 kHz).
	"glacier_sovereign": {
		"attack": {"stem": "attack", "count": 5, "db": -6.5, "pitch": [0.91, 1.06],
			"chance": 0.58, "cooldown": 3.5,
			"unit_size": 9.5, "max_distance": 72.0, "cutoff": 3600.0},
		"death": {"stem": "death", "count": 4, "db": -4.0, "pitch": [0.93, 1.04],
			"chance": 1.0, "cooldown": 0.0,
			"unit_size": 11.5, "max_distance": 84.0, "cutoff": 3600.0},
	},
	"player": PLAYER_CUES,
	"veteran": PLAYER_CUES,
	"bruiser": PLAYER_CUES,
	"scout": PLAYER_CUES,
	"hothead": PLAYER_CUES,
	## The town's keepers. They answer the one interaction the square has: a
	## counter being used. `greet` is what they say when you walk up, `done` is
	## the short answer after they have taken your coin - dialogue, not a quest
	## journal, so a quest line is a new cue in this row and nothing else.
	"orla": KEEPER,
	"brann": KEEPER,
	"vey": KEEPER,
	"quartermaster": KEEPER,
}

static var _built := false
static var _events: Dictionary = {}
static var _absent: Array[String] = []


## Probe the folders and register what is actually there with `SfxLibrary`. Runs
## once per process: the table is const, so the only thing that can change the
## answer during a session is a recording appearing on disk, which is a restart.
static func ensure() -> void:
	if _built:
		return
	_built = true
	_events.clear()
	_absent.clear()
	for voice in VOICES.keys():
		var cues: Dictionary = VOICES[voice]
		for cue in cues.keys():
			var spec: Dictionary = cues[cue]
			var stem := str(spec.get("stem", cue))
			var present := _take_count(voice, stem, int(spec.get("count", 1)))
			if present <= 0:
				_absent.append("%s/%s" % [voice, stem])
				continue
			var event := event_name(voice, cue)
			var row := {"dir": DIR, "folder": voice, "stem": stem, "count": present,
				"pool": POOL, "db": float(spec.get("db", 0.0)),
				"pitch": spec.get("pitch", [1.0, 1.0])}
			# The 3D shape and the bus are the take's business, so a row that
			# asks for them passes them through unchanged.
			for key in ["bus", "unit_size", "max_distance", "cutoff", "attenuation"]:
				if spec.has(key):
					row[key] = spec[key]
			SfxLibrary.register(event, row)
			if not _events.has(voice):
				_events[voice] = {}
			_events[voice][cue] = event


## The stable player id, not the transient network peer, chooses the recording.
static func profile_for(player_id: int) -> String:
	var id := maxi(player_id, 1)
	return PROFILES[(id - 1) % PROFILES.size()]


## The mixer's name for one cue: `voice_wolf_death`.
static func event_name(voice: String, cue: String) -> String:
	return "voice_%s_%s" % [voice, cue]


## Whether this body's cue can be heard at all - the voice exists and at least
## one take of that cue is on disk.
static func has(voice: String, cue: String) -> bool:
	ensure()
	var table: Dictionary = _events.get(voice, {})
	return table.has(cue)


## The row that owns the policy for one cue, whether or not its takes exist.
static func row(voice: String, cue: String) -> Dictionary:
	var table: Dictionary = VOICES.get(voice, {})
	return table.get(cue, {})


## The takes the mixer will actually play for one cue (0 when it is silent).
static func takes(voice: String, cue: String) -> int:
	if not has(voice, cue):
		return 0
	return int(SfxLibrary.entry(event_name(voice, cue)).get("count", 0))


static func voices() -> Array:
	ensure()
	return _events.keys()


static func cues(voice: String) -> Array:
	ensure()
	return (_events.get(voice, {}) as Dictionary).keys()


## The voices and stems whose recordings are not in the tree: what a delivery
## has to fill. Sorted so the audit reads the same twice.
static func missing() -> Array[String]:
	ensure()
	var absent := _absent.duplicate()
	absent.sort()
	return absent


## How many consecutive takes of one stem are on disk, capped at `count`. The
## probe stops at the first gap so a folder that ships one take of the three a
## row expects still registers one.
static func _take_count(voice: String, stem: String, count: int) -> int:
	var present := 0
	for index in maxi(count, 1):
		if not ResourceLoader.exists(take_path(voice, stem, index)):
			break
		present += 1
	return present


static func take_path(voice: String, stem: String, index: int) -> String:
	return "%s%s/%s_%02d.ogg" % [DIR, voice, stem, index + 1]
