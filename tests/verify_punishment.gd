extends SceneTree

## Third-party punishment: our allies punish an aggression against the alliance, and keep trying
## until the system responsible has been punished.
##
##  - An aggression is a weapon fired at a human world by a government we had not struck (or
##    declared war on) first — an answer to our first strike is not one — or an allied system
##    taken by force.  Only opened while there is an ally; a government never punishes itself.
##  - The nearest ally whose view the act has reached, by light, fires; nothing fires before.
##  - One strike in flight per offender.  The target's lasers get a shot at it; one stopped is
##    tried again once word of it gets back to the sender; one that gets through removes the
##    civilisation and settles the account, which also closes if the system goes some other way.
##  - A conquered ally stops being an ally.
##  - The map draws allied strikes from the ally; the intel and the politics page say what is
##    owed; all of it survives a save.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

## Stars near `from`, nearest first, skipping Sol and `skip`.
func _near(stars: Array, from: Vector3, skip: Array) -> Array:
	var out: Array = []
	for s: Dictionary in stars:
		var nm: String = str(s["name"])
		if nm == "Sol" or skip.has(nm):
			continue
		out.append([(s["pos"] as Vector3).distance_to(from), nm])
	out.sort()
	return out

func _run() -> void:
	seed(20260927)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(40): await process_frame
	var g: Node = current_scene
	var rt: Node = root.get_node("ResearchTree")
	var sm = g.sidebar.star_map
	var SM = load("res://StarMapPanel.gd")
	var stars: Array = SM.all_stars()

	# ── A staged neighbourhood ──
	# X, the offender, some way out; A, the ally nearest it; B, an ally further off.  Y and Y2 are
	# two systems of one government; W takes the allied C, within its reach, while the ally D
	# stands beyond that reach.
	var byname: Dictionary = {}
	for s: Dictionary in stars:
		byname[str(s["name"])] = s
	var ring: Array = _near(stars, Vector3.ZERO, [])
	var X: String = str(ring[20][1])
	var xpos: Vector3 = byname[X]["pos"]
	var around_x: Array = _near(stars, xpos, [X])
	# Past any companion in the same system: the ally is a neighbour, light-years off.
	var ai: int = 0
	while float(around_x[ai][0]) < 2.0:
		ai += 1
	var A: String = str(around_x[ai][1])
	var B: String = str(around_x[ai + 6][1])
	var dXA: float = float(around_x[ai][0])
	var dXB: float = float(around_x[ai + 6][0])
	var Y: String = str(ring[30][1])
	var Y2: String = str(ring[31][1])
	var W: String = str(ring[40][1])
	var wpos: Vector3 = byname[W]["pos"]
	var around_w: Array = _near(stars, wpos, [W, X, A, B, Y, Y2])
	var C: String = str(around_w[0][1])
	var D: String = str(around_w[3][1])
	print("X %s, ally A %s at %.1f ly from it, ally B %s; Y/Y2 %s/%s; W %s, allies C %s, D %s" % [
		X, A, dXA, B, Y, Y2, W, C, D])
	check(dXA > 1.0, "the ally is a real distance from the offender: %.2f ly" % dXA)

	var year0: int = int(g.year)
	var fac := func(id: String, temper: String) -> Dictionary:
		return {"id": id, "name": "The %s" % id, "alignment": temper, "race_id": "race_t_%s" % id,
			"race_name": id}
	g.star_factions = {X: "aggressive", A: "peaceful", B: "peaceful", Y: "peaceful", Y2: "peaceful"}
	g.star_polity = {X: "pX", A: "pA", B: "pB", Y: "pY", Y2: "pY"}
	# How each regards us is its government's (Game._attitude_of): these dicts carry no attitude,
	# so it is the one their temperament meant before the two were apart — X hostile, the rest
	# friendly.  Y's government is peaceful like its systems: it fires on us only once at war.
	g._factions = {"pX": fac.call("pX", "aggressive"), "pA": fac.call("pA", "peaceful"),
		"pB": fac.call("pB", "peaceful"), "pY": fac.call("pY", "peaceful")}
	for st: String in g.star_factions:
		g._alien_since[st] = float(year0) - 5.0e4     # one missile, no lasers yet
		g._detected_aliens[st] = true
		g._faction_known[str(g.star_polity[st])] = {"since": float(year0), "aligned": true}
	g._diplo_status = {}
	g._first_hostile = {}
	g._punish_owed = {}
	g.allied_strikes = []
	g.incoming_attacks.clear()
	g.interstellar_attacks.clear()

	# ── No alliance, nothing owed — but who fired first is still recorded ──
	g._record_aggression(X, "fired a missile at Earth", true)
	check(g._punish_owed.is_empty(), "with no allies nobody owes a punishment")
	check(str(g._first_hostile.get("pX", "")) == "them", "but X's government struck first: '%s'" % g._first_hostile.get("pX", ""))
	# An ally of the offender's own government does not punish it.
	g.star_polity[A] = "pX"
	g._diplo_status[A] = "allied"
	g._record_aggression(X, "fired a missile at Earth", true)
	check(g._punish_owed.is_empty(), "a government does not punish itself")
	g.star_polity[A] = "pA"

	# ── The real path: X fires on us, the alliance takes it up ──
	g._diplo_status = {A: "allied", B: "allied"}
	g._launch_alien_attacks(5.0e4)
	check(not g.incoming_attacks.is_empty(), "X fires on us")
	check(g._punish_owed.has(X), "and the alliance owes it a punishment")
	var rec: Dictionary = g._punish_owed.get(X, {})
	check(int(rec.get("attempts", -1)) == 0 and float(rec.get("year", 0.0)) == float(year0),
		"opened this year with no strike yet: %s" % rec)
	check(str(rec.get("act", "")).begins_with("fired"), "it records what X did: '%s'" % rec.get("act", ""))
	var acts0: int = int(rec.get("acts", 0))
	g._record_aggression(X, "fired again", true)
	check(int(g._punish_owed[X]["acts"]) == acts0 + 1, "a further act is counted on the same account")

	# ── Nothing fires before the light of it reaches an ally ──
	g._apply_alliance_punishment()
	check(g.allied_strikes.is_empty(), "no ally has seen it yet, so nothing fires")
	g.year = year0 + int(ceil(dXA)) + 1
	g.star_factions.erase(A)
	g._apply_alliance_punishment()
	check(g.allied_strikes.is_empty(), "B, further off, has not seen it yet either")
	g.star_factions[A] = "peaceful"
	g.year = year0 + int(ceil(dXB)) + 1        # both have seen it now
	g._apply_alliance_punishment()
	check(g.allied_strikes.size() == 1, "once its light reaches them, a strike leaves: %d" % g.allied_strikes.size())
	var strike: Dictionary = g.allied_strikes[0] if not g.allied_strikes.is_empty() else {}
	check(str(strike.get("by", "")) == A, "from the nearest ally to have seen it: %s" % strike.get("by", ""))
	check(str(strike.get("target", "")) == X, "at X")
	var due: float = float(strike.get("end_year", 0.0))
	check(absf(due - (float(g.year) + dXA / float(g.RKKV_BETA))) < 0.01,
		"flying the ally-to-offender distance at missile speed: due %.2f" % due)
	check(int(g._punish_owed[X]["attempts"]) == 1, "the account counts the attempt")
	g._apply_alliance_punishment()
	check(g.allied_strikes.size() == 1, "one strike at a time: the next waits on this one")

	# ── Shown: on the map from the ally, in the intel, on the politics page ──
	g.sidebar.hide_all()
	sm.show()
	g.refresh_star_map()
	for _i in range(2): await process_frame
	var drawn: bool = false
	for a: Dictionary in sm.get("_attacks"):
		if str(a.get("kind", "")) == "allied" and str(a.get("source", "")) == A and str(a.get("target", "")) == X:
			drawn = true
	check(drawn, "the map is given the allied strike, from A to X")
	var intel: Dictionary = g._alien_intel_for(X, g._telescope_power(), g._star_distance_ly(X))
	check(int(intel.get("punish", -1)) == 1, "X's intel says one strike so far: %s" % intel.get("punish", -1))
	sm.set_alien_intel({X: intel})
	check(sm._intel_block(X).contains("Allied punishment pending: 1 strike so far"),
		"the map's readout says so")
	var rep: Dictionary = g.faction_report("pX", false)
	var det: Dictionary = rep.get("detail", {})
	check(int(det.get("punish_n", 0)) == 1 and int(det.get("punish_strikes", 0)) == 1,
		"the politics page's report has it: %s/%s" % [det.get("punish_n", "?"), det.get("punish_strikes", "?")])
	sm.hide()

	# ── It gets through: X is removed, the account settled ──
	g.year = int(ceil(due))
	g._check_allied_strikes()
	check(g.allied_strikes.is_empty(), "the strike has landed")
	check(not g.star_factions.has(X), "the civilisation at X is gone")
	check(not g._punish_owed.has(X), "and the account is settled")

	# ── Defended: stopped, then tried again once the sender hears ──
	check(is_zero_approx(g._allied_intercept_chance(0)), "no lasers stop nothing")
	check(is_equal_approx(g._allied_intercept_chance(int(g.PUNISH_DEFENCE_HALF)), 0.5),
		"%d lasers stop half" % int(g.PUNISH_DEFENCE_HALF))
	check(g._allied_intercept_chance(40) > g._allied_intercept_chance(4), "more stop more")
	g.star_factions[X] = "aggressive"
	g._alien_since[X] = float(g.year) - 9.0e7          # a thousand lasers
	g._detected_aliens[X] = true
	g._record_aggression(X, "fired a missile at Earth", true)
	check(g._punish_owed.has(X), "a new aggression opens a new account")
	g.year += int(ceil(dXA)) + 1
	g._apply_alliance_punishment()
	var s2: Dictionary = g.allied_strikes[0] if not g.allied_strikes.is_empty() else {}
	var due2: float = float(s2.get("end_year", 0.0))
	g.year = int(ceil(due2))
	g._check_allied_strikes()
	check(g.star_factions.has(X), "a thousand lasers stop the strike")
	check(g._punish_owed.has(X), "and the account stays open")
	var heard: float = due2 + dXA
	check(absf(float(g._punish_owed.get(X, {}).get("next", 0.0)) - heard) < 0.01,
		"until word of it reaches A: %.2f vs %.2f" % [float(g._punish_owed.get(X, {}).get("next", 0.0)), heard])
	g._apply_alliance_punishment()
	check(g.allied_strikes.is_empty() or heard <= float(g.year), "nothing fires before A has heard")
	g.year = int(ceil(heard))
	g._apply_alliance_punishment()
	check(g.allied_strikes.size() == 1, "then the alliance tries again")
	check(int(g._punish_owed.get(X, {}).get("attempts", 0)) == 2, "attempt two: %s" % g._punish_owed.get(X, {}).get("attempts", 0))

	# ── Removed some other way: the alliance stands down ──
	# With a strike in flight, which lands on nothing and settles it.
	g._wipe_system(X)
	g.year = int(ceil(float(g.allied_strikes[0]["end_year"]))) if not g.allied_strikes.is_empty() else g.year
	g._check_allied_strikes()
	check(g.allied_strikes.is_empty(), "the strike in flight lands on nothing and is done")
	check(not g._punish_owed.has(X), "and the account with it")
	# With nothing in flight, at the next pass.
	g.star_factions[X] = "aggressive"
	g._record_aggression(X, "fired a missile at Earth", true)
	check(g._punish_owed.has(X), "reopened")
	g.star_factions.erase(X)
	g._apply_alliance_punishment()
	check(not g._punish_owed.has(X), "a system removed by somebody else is not punished again")
	check(g.allied_strikes.is_empty(), "and nobody fires at it")
	# Settled while a strike flies, and settled again by newcomers: they are not punished.
	g.star_factions[X] = "aggressive"
	g._record_aggression(X, "fired a missile at Earth", true)
	g.year += int(ceil(dXB)) + 1
	g._apply_alliance_punishment()
	g._punish_owed.erase(X)
	g.year = int(ceil(float(g.allied_strikes[0]["end_year"]))) if not g.allied_strikes.is_empty() else g.year
	g._check_allied_strikes()
	check(g.star_factions.has(X), "a strike whose account is closed does not hit whoever lives there now")
	check(g.allied_strikes.is_empty(), "and it is done")

	# ── Answering us is not an aggression ──
	rt.force_unlock("relativistic_navigation")
	rt.resources["energy"] = 1.0e40
	g._planet_inv("earth")["Missile"] = 10.0
	g.star_factions[Y] = "aggressive"
	g.star_factions[Y2] = "aggressive"
	g._on_message_requested(Y, "war")
	check(str(g._first_hostile.get("pY", "")) == "us", "declaring war on Y is striking first: '%s'" % g._first_hostile.get("pY", ""))
	g._record_aggression(Y, "fired a missile at Earth", true)
	check(not g._punish_owed.has(Y), "so Y's strike back is its answer, and nobody punishes it")
	g._record_aggression(Y2, "fired a missile at Earth", true)
	check(not g._punish_owed.has(Y2), "nor its government's other system's")
	# And the record holds whoever struck first, whatever follows.
	g._first_hostile.erase("pY")
	g._on_missile_requested(Y, float(g.VN_GAMMA), float(g.VN_ACCEL), 1)
	check(str(g._first_hostile.get("pY", "")) == "us", "a missile at Y is striking first too")
	g.star_factions[X] = "aggressive"
	g._first_hostile["pX"] = "them"
	g._note_our_hostility(X)
	check(str(g._first_hostile["pX"]) == "them", "answering X does not make us the aggressor")

	# ── An ally that is gone punishes nobody ──
	g.star_factions = {X: "aggressive", A: "peaceful", B: "peaceful"}
	g.star_polity = {X: "pX", A: "pA", B: "pB"}
	g._diplo_status = {A: "allied", B: "allied"}
	check(g._punishers_of(X).has(A) and g._punishers_of(X).has(B), "both allies punish X")
	g.star_factions.erase(A)
	check(not g._punishers_of(X).has(A), "a destroyed ally does not")
	g.star_factions[A] = "peaceful"

	# ── On the game's own clock ──
	# Every step above called the pieces directly; this runs one through the year tick, quiet
	# otherwise (no elapsed alien time, nothing inbound).
	g._alien_since[X] = float(g.year) - 5.0e4
	g._first_hostile = {}
	g._punish_owed = {}
	g.allied_strikes = []
	g.incoming_attacks.clear()
	g._record_aggression(X, "fired a missile at Earth", true)
	g.year += int(ceil(dXA)) + 1
	g._alien_last_year = float(g.year)
	g._on_years_advanced_fast(1)
	check(g.allied_strikes.size() == 1, "the year tick launches the alliance's strike: %d" % g.allied_strikes.size())
	var due3: float = float(g.allied_strikes[0]["end_year"]) if not g.allied_strikes.is_empty() else float(g.year)
	g.year = int(ceil(due3)) + 1
	g._alien_last_year = float(g.year)
	g.incoming_attacks.clear()
	g._on_years_advanced_fast(1)
	check(not g.star_factions.has(X) and not g._punish_owed.has(X), "and lands it: X punished")

	# ── An ally taken by force ──
	g.star_factions = {W: "aggressive", C: "peaceful", D: "peaceful"}
	g.star_polity = {W: "pW", C: "pC", D: "pD"}
	g._factions = {"pW": fac.call("pW", "aggressive"), "pC": fac.call("pC", "peaceful"),
		"pD": fac.call("pD", "peaceful")}
	g._alien_since[W] = float(g.year) - 9.0e7
	g._alien_since[C] = float(g.year) - 10.0
	g._alien_since[D] = float(g.year) - 10.0
	g._diplo_status = {C: "allied", D: "allied"}
	g._punish_owed = {}
	g._alien_wars(2.0e4)
	# W's lasers win every raid; whichever ally it took first is the act on record, the alliance
	# that is left being the other.
	var taken: Array = []
	for st: String in [C, D]:
		if str(g.star_polity.get(st, "")) == "pW":
			taken.append(st)
			check(str(g._diplo_status.get(st, "")) != "allied", "%s is no longer an ally under its new government" % st)
	check(not taken.is_empty(), "W takes an allied system")
	check(g._punish_owed.has(W), "and the alliance owes W a punishment for it")
	var act: String = str(g._punish_owed.get(W, {}).get("act", ""))
	check(taken.any(func(st: String) -> bool: return act.contains(st)), "for the taking: '%s'" % act)
	check(int(g._punish_owed.get(W, {}).get("acts", 0)) == taken.size(), "each taking counted: %s" % g._punish_owed.get(W, {}).get("acts", 0))

	# ── Saved ──
	g.allied_strikes = [{"by": D, "target": W, "start_year": float(g.year), "end_year": float(g.year) + 50.0}]
	g._first_hostile = {"pW": "them", "pY": "us"}
	var owed_before: Dictionary = g._punish_owed.duplicate(true)
	g.save_game("user://saves/punishment.json")
	g._punish_owed = {}
	g.allied_strikes = []
	g._first_hostile = {}
	g.load_game("user://saves/punishment.json")
	check(g._punish_owed.has(W) and int(g._punish_owed[W]["acts"]) == int(owed_before[W]["acts"]),
		"what is owed survives a save")
	check(g.allied_strikes.size() == 1 and str(g.allied_strikes[0]["by"]) == D, "so do the strikes in flight")
	check(str(g._first_hostile.get("pY", "")) == "us" and str(g._first_hostile.get("pW", "")) == "them",
		"and who struck first")

	print("FAILS: %d" % fails)
	quit()
