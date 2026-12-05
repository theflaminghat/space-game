class_name UIHarmony
extends RefCounted

## What pitch the next menu sound is played at, so that one press after another is a chord
## progression rather than a random walk.
##
## ── The key, and why it is in tune ──
##
## C major, because both samples already are C: the 523 Hz blip is C5 and the 262 Hz one C4.
## Tuned in just intonation — every degree a small whole-number ratio to C — rather than equal
## temperament, because these blips are close to pure sine tones, and between pure tones an
## equal-tempered third beats audibly where a just one is still. In this tuning the major triads
## are 4:5:6 and the minor one 10:12:15: three consecutive members of one harmonic series,
## which is the most literal sense in which a run of these sounds makes a harmonic sequence.
##
## ── The progression ──
##
## I - vi - IV - V, and round again: C, A minor, F, G. The harmony moves on every CHORD_SOUNDS
## sounds, and after IDLE_RESET_SEC with nothing pressed it starts again at I, so a new burst of
## clicking begins at home. V only ever moves to I.
##
## Each role keeps its character within that:
##
##   MOVE    arpeggiates the chord near where its last note was, never the same note twice
##           running — a menu being scrolled is a chord being spread
##   SELECT  lands on the chord's root: doing something is the most settled thing there is
##   BACK    a bass note: the lowest of the chord's root and fifth in a register below SELECT's,
##           so leaving falls away beneath where choosing landed — G3 under C, as BACK always was
##
## ── Dissonance, and its resolution ──
##
## Now and then (DISSONANCE_CHANCE, MOVE only) a note leaves the chord: a neighbour tone a step
## off one of its notes, or — over V — the dominant's seventh, F against G-B-D. Whatever sounds
## next, of any role, resolves it by step: the neighbour back to the chord tone it came from, the
## seventh down to E, which is not in V, so the harmony moves on to I to receive it. Nothing is
## left hanging even if nothing is pressed: ui_sound.gd plays the resolution itself a moment
## later (resolve()). And there is never a second dissonance before the first is resolved.
##
## Pure state and arithmetic, so it can be run through thousands of presses in a test.

## C D E F G A B, as just ratios to C.
const SCALE: Array = [1.0, 9.0 / 8.0, 5.0 / 4.0, 4.0 / 3.0, 3.0 / 2.0, 5.0 / 3.0, 15.0 / 8.0]
const DEGREE_NAMES: Array = ["C", "D", "E", "F", "G", "A", "B"]
## I vi IV V, as scale degrees, root first.
const PROGRESSION: Array = [[0, 2, 4], [5, 0, 2], [3, 5, 0], [4, 6, 1]]
const CHORD_NAMES: Array = ["I", "vi", "IV", "V"]
const DOMINANT: int = 3
## Sounds per chord before the harmony moves on.
const CHORD_SOUNDS: int = 4
## How often MOVE steps off the chord.
const DISSONANCE_CHANCE: float = 0.15
## Quiet this long and the next sound starts again at I.
const IDLE_RESET_SEC: float = 3.0

## Where each role plays, in steps from its own sample (a step is one scale degree; step 0 is the
## sample's C, -7 the C an octave below it). Each spans at least seven steps, so every degree is
## available to every role and a resolution never has nowhere to go. MOVE's is G4 to A5 around
## its C5 sample; SELECT's B3 to A4 around its C4; BACK's E3 to D4, below SELECT's, on the same.
const REGISTERS: Dictionary = {"move": [-3, 5], "select": [-1, 5], "back": [-5, 1]}

## Where the harmony is: an index into PROGRESSION.
var chord: int = 0
var _count: int = 0
## The degree an unresolved dissonance has to resolve to, or -1.
var _pending: int = -1
var _last_step: Dictionary = {}
var _last_time: float = -1.0e9
var _rng := RandomNumberGenerator.new()


func _init(seed_value: int = 0) -> void:
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()


## A step as a pitch ratio to its sample.
static func ratio(step: int) -> float:
	return float(SCALE[posmod(step, 7)]) * pow(2.0, float(floori(float(step) / 7.0)))


static func degree(step: int) -> int:
	return posmod(step, 7)


## The degree an unresolved dissonance must go to, or -1 when nothing is hanging.
func pending() -> int:
	return _pending


## The next note for `role`, `now` being the time in seconds:
## {role, step, ratio, degree, chord, dissonant, resolves}.
func next(role: String, now: float) -> Dictionary:
	if _pending < 0 and now - _last_time > IDLE_RESET_SEC:
		chord = 0
		_count = 0
	_last_time = now
	var reg: Array = REGISTERS.get(role, REGISTERS["move"])
	var prev: int = int(_last_step.get(role, (int(reg[0]) + int(reg[1])) / 2))
	var step: int
	var dissonant: bool = false
	var resolves: bool = false
	if _pending >= 0:
		# A degree outside this chord is the dominant's seventh going to the tonic's third: the
		# harmony moves on to receive it.
		while not (PROGRESSION[chord] as Array).has(_pending):
			_advance()
		step = _nearest(reg, prev, [_pending])
		resolves = true
		_pending = -1
	else:
		var tones: Array = PROGRESSION[chord]
		match role:
			"select":
				step = _nearest(reg, prev, [tones[0]])
			"back":
				step = _lowest(reg, [tones[0], tones[2]])
			_:
				if _rng.randf() < DISSONANCE_CHANCE:
					var d: Array = _dissonance(reg, prev, tones)
					step = int(d[0])
					_pending = int(d[1])
					# A chord tone after all when no neighbour fitted the register.
					dissonant = _pending >= 0
				else:
					step = _arpeggio(reg, prev, tones)
	_last_step[role] = step
	var note: Dictionary = {
		"role": role, "step": step, "ratio": ratio(step), "degree": degree(step),
		"chord": chord, "dissonant": dissonant, "resolves": resolves,
	}
	_count += 1
	if _count >= CHORD_SOUNDS and _pending < 0:
		_advance()
	return note


## The resolution of a hanging dissonance, played on its own — or {} when nothing hangs.
func resolve(now: float) -> Dictionary:
	if _pending < 0:
		return {}
	return next("move", now)


func _advance() -> void:
	chord = (chord + 1) % PROGRESSION.size()
	_count = 0


## The step in `reg` nearest `near` whose degree is one of `degrees`.
func _nearest(reg: Array, near: int, degrees: Array) -> int:
	var best: int = int(reg[0])
	var best_d: int = 1 << 20
	for s in range(int(reg[0]), int(reg[1]) + 1):
		if degrees.has(degree(s)) and absi(s - near) < best_d:
			best_d = absi(s - near)
			best = s
	return best


## The lowest step in `reg` whose degree is one of `degrees`.
func _lowest(reg: Array, degrees: Array) -> int:
	for s in range(int(reg[0]), int(reg[1]) + 1):
		if degrees.has(degree(s)):
			return s
	return int(reg[0])


## A chord tone near the last note, not the last note itself.
func _arpeggio(reg: Array, prev: int, tones: Array) -> int:
	var near: Array = []
	for s in range(int(reg[0]), int(reg[1]) + 1):
		if tones.has(degree(s)) and s != prev and absi(s - prev) <= 4:
			near.append(s)
	if near.is_empty():
		return _nearest(reg, prev, tones)
	return int(near[_rng.randi() % near.size()])


## [step, degree it must resolve to]: over V the seventh, otherwise a neighbour tone a step off a
## chord tone near the last note.
func _dissonance(reg: Array, prev: int, tones: Array) -> Array:
	if chord == DOMINANT:
		var seventh: int = (int(tones[0]) + 6) % 7          # F over G
		return [_nearest(reg, prev, [seventh]), (seventh + 6) % 7]   # down a step, to E
	var anchor: int = _nearest(reg, prev, tones)
	var options: Array = []
	for off: int in [-1, 1]:
		var s: int = anchor + off
		if s >= int(reg[0]) and s <= int(reg[1]) and not tones.has(degree(s)):
			options.append(s)
	if options.is_empty():
		return [_arpeggio(reg, prev, tones), -1]
	return [int(options[_rng.randi() % options.size()]), degree(anchor)]
