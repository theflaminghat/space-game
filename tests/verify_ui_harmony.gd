extends SceneTree

## The menu sounds make a chord progression, and every dissonance in it is resolved.
##
## ── What was wrong ──
##
## Every press played its sound a few percent off pitch, at random: a microtonal smear with no
## relation from one press to the next, so a run of clicks was a run of slightly out-of-tune
## notes.
##
## ── What is asserted ──
##
## Twenty thousand presses through UIHarmony, seeded, with a realistic mix of roles and gaps —
## most quick, some long enough to reset — and every note checked:
##
## IN TUNE. Every pitch is a degree of just-tuned C major in its role's register, and the chords
## are pure: the major triads 4:5:6, the minor one 10:12:15.
## IN HARMONY. A note not marked dissonant is a tone of the chord it was played over.
## RESOLVED. A dissonant note is followed — by the very next note, whatever plays it — by a chord
## tone one step away. Never two dissonances in a row. The dominant's seventh goes down to the
## tonic's third, and the harmony moves to I to receive it.
## A PROGRESSION. The chord only moves forward through I - vi - IV - V, or back to I after a
## pause; V is only ever followed by I.
## IN CHARACTER. SELECT lands on the chord's root; BACK plays its root or fifth, below where
## SELECT lands, so leaving falls away; MOVE never repeats the note it just played.
## AND NOTHING HANGS. resolve() plays the resolution with no press at all, and has nothing to
## play when nothing is hanging.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		if fails <= 20:
			print("FAIL: ", msg)

func _initialize() -> void:
	var H = load("res://ui_harmony.gd")

	# ── The tuning ──
	for c: Array in H.PROGRESSION:
		var root: float = H.SCALE[int(c[0])]
		var third: float = H.SCALE[int(c[1])] / root
		var fifth: float = H.SCALE[int(c[2])] / root
		third = third if third >= 1.0 else third * 2.0
		fifth = fifth if fifth >= 1.0 else fifth * 2.0
		check(is_equal_approx(fifth, 1.5), "%s: a pure fifth, 3:2: %f" % [str(c), fifth])
		check(is_equal_approx(third, 1.25) or is_equal_approx(third, 1.2),
			"%s: a pure third, 5:4 or 6:5: %f" % [str(c), third])

	# ── Twenty thousand presses ──
	var h = H.new(20261205)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var t: float = 0.0
	var prev: Dictionary = {}
	var prev_chord: int = 0
	var dissonances: int = 0
	var resolutions: int = 0
	var sevenths: int = 0
	var chords_seen: Dictionary = {}
	var select_root_ratio: Dictionary = {}   # chord -> SELECT's root ratio
	for i in range(20000):
		var r: float = rng.randf()
		var role: String = "move" if r < 0.7 else ("select" if r < 0.9 else "back")
		var gap: float = 4.0 if rng.randf() < 0.03 else rng.randf_range(0.05, 0.6)
		t += gap
		var n: Dictionary = h.next(role, t)
		var reg: Array = H.REGISTERS[role]
		var step: int = int(n["step"])
		var tones: Array = H.PROGRESSION[int(n["chord"])]
		check(step >= int(reg[0]) and step <= int(reg[1]), "#%d %s: inside its register: %d" % [i, role, step])
		check(is_equal_approx(float(n["ratio"]), H.ratio(step)), "#%d: pitched at its degree" % i)
		chords_seen[int(n["chord"])] = true
		# The progression.
		var c: int = int(n["chord"])
		if c != prev_chord:
			var forward: bool = c == (prev_chord + 1) % H.PROGRESSION.size()
			check(forward or c == 0, "#%d: the harmony moves forward or home: %s -> %s" % [
				i, H.CHORD_NAMES[prev_chord], H.CHORD_NAMES[c]])
			if prev_chord == H.DOMINANT:
				check(c == 0, "#%d: V goes to I: -> %s" % [i, H.CHORD_NAMES[c]])
		# Harmony and resolution.
		if bool(prev.get("dissonant", false)):
			check(bool(n["resolves"]), "#%d: the note after a dissonance resolves it" % i)
			check(not bool(n["dissonant"]), "#%d: never two dissonances in a row" % i)
			check(tones.has(int(n["degree"])), "#%d: onto a chord tone" % i)
			var by: int = absi(int(n["degree"]) - int(prev["degree"]))
			check(by == 1 or by == 6, "#%d: by step, %s to %s" % [
				i, H.DEGREE_NAMES[int(prev["degree"])], H.DEGREE_NAMES[int(n["degree"])]])
			if int(prev["chord"]) == H.DOMINANT and int(prev["degree"]) == 3:
				sevenths += 1
				check(int(n["degree"]) == 2 and c == 0,
					"#%d: the seventh falls to the tonic's third: %s over %s" % [
						i, H.DEGREE_NAMES[int(n["degree"])], H.CHORD_NAMES[c]])
			resolutions += 1
		if bool(n["dissonant"]):
			dissonances += 1
			check(role == "move", "#%d: only MOVE steps off the chord" % i)
			check(not tones.has(int(n["degree"])), "#%d: a dissonance is off the chord" % i)
		elif not bool(n["resolves"]):
			check(tones.has(int(n["degree"])), "#%d %s: %s is in %s" % [
				i, role, H.DEGREE_NAMES[int(n["degree"])], H.CHORD_NAMES[c]])
			if role == "select":
				check(int(n["degree"]) == int(tones[0]), "#%d: SELECT lands on the root" % i)
			if role == "back":
				check(int(n["degree"]) == int(tones[0]) or int(n["degree"]) == int(tones[2]),
					"#%d: BACK plays the root or the fifth" % i)
			if role == "select":
				select_root_ratio[c] = float(n["ratio"])
			if role == "back" and select_root_ratio.has(c):
				check(float(n["ratio"]) < float(select_root_ratio[c]),
					"#%d: BACK falls below SELECT's root" % i)
			if role == "move" and str(prev.get("role", "")) == "move" and not bool(prev.get("dissonant", false)) \
					and int(prev["chord"]) == c:
				check(step != int(prev["step"]), "#%d: MOVE does not repeat its last note" % i)
		prev = n
		prev_chord = c
	check(dissonances > 1000, "dissonance happens: %d" % dissonances)
	check(resolutions == dissonances or resolutions == dissonances - 1,
		"and every one is resolved: %d of %d" % [resolutions, dissonances])
	check(sevenths > 20, "the dominant's seventh is among them: %d" % sevenths)
	check(chords_seen.size() == H.PROGRESSION.size(), "every chord is reached: %d" % chords_seen.size())

	# ── Nothing hangs ──
	var q = H.new(99)
	var tt: float = 100.0
	var hung: Dictionary = {}
	for _i in range(500):
		tt += 0.1
		var n2: Dictionary = q.next("move", tt)
		if bool(n2["dissonant"]):
			hung = n2
			break
	check(not hung.is_empty() and q.pending() >= 0, "a dissonance can be left hanging")
	var res: Dictionary = q.resolve(tt + 0.5)
	check(not res.is_empty() and bool(res["resolves"]) and q.pending() < 0,
		"resolve() plays its resolution with nothing pressed")
	check(q.resolve(tt + 1.0).is_empty(), "and has nothing to play once nothing hangs")
	print("%d notes: %d dissonances, %d resolved, %d dominant sevenths" % [20000, dissonances, resolutions, sevenths])
	print("FAILS: %d" % fails)
	quit()
