extends SceneTree

## The year past an int's reach (Years).
##
## Game.year was a typed int, and an int64 stops at 9.2e18 years, short of the degenerate era
## (1e20) and the heat death (1e100) the deep-time achievements ask for.  It is an int now until
## Years.FLOAT_AT and a float from there.  The int code the game is full of does not fail on a
## float past 9.2e18 — it converts it to -9223372036854775808 without a word — so this runs the
## whole game at 2e18, 1e20, 1e50 and 1e99 with real frames and then looks for that number
## anywhere it could have landed: every property of Game, the cards, the HUD, the timeline, the
## graph and the Sun.  Then it checks what the deep-time years are for: the achievements, rolls
## that still differ year to year, a flight that still lands, and a save that still loads.
##
## Below the threshold nothing may change, and the first block holds the year to that.

var fails: int = 0

## Script errors raised while it runs: there must be none in deep time.
class ScriptErrorLog extends Logger:
	var count: int = 0
	var first: String = ""
	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtrace: Array[ScriptBacktrace]) -> void:
		if error_type != Logger.ERROR_TYPE_SCRIPT:
			return
		if count == 0:
			first = "%s at %s (%s:%d)" % [rationale if rationale != "" else code, function, file, line]
		count += 1
	func _log_message(_message: String, _error: bool) -> void:
		pass

func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

## Every place under `v` an int wrapped to the bottom of its range, or a text printed one: path → value.
func _scan(v: Variant, path: String, out: Dictionary, depth: int = 0) -> void:
	if out.size() > 20 or depth > 6:
		return
	match typeof(v):
		TYPE_INT:
			if int(v) <= -9000000000000000000:
				out[path] = v
		TYPE_STRING, TYPE_STRING_NAME:
			if str(v).contains("-922337203685477"):
				out[path] = str(v).left(120)
		TYPE_DICTIONARY:
			for k: Variant in v:
				_scan(k, path + "{key}", out, depth + 1)
				_scan(v[k], "%s.%s" % [path, str(k)], out, depth + 1)
		TYPE_ARRAY:
			var a: Array = v
			for i in range(mini(a.size(), 4000)):
				_scan(a[i], "%s[%d]" % [path, i], out, depth + 1)

func _scan_node(n: Object, label: String) -> Dictionary:
	var out: Dictionary = {}
	for p: Dictionary in n.get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE == 0:
			continue
		_scan(n.get(str(p["name"])), "%s.%s" % [label, str(p["name"])], out)
	return out

## Real frames at the top speed rung, each a `span`-year step.
func _frames(g: Node, ss: Node, span: float, n: int) -> void:
	for _i in range(n):
		g._process(span * ss.seconds_per_day * 365.25)
		await process_frame

func _run() -> void:
	seed(20261219)
	var gs: Node = root.get_node("GameSession")
	gs.should_load_on_start = false
	gs.current_save_path = "user://saves/deepyear_scratch.json"
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	g.set_process(false)
	var rt: Node = root.get_node("ResearchTree")
	var ss: Node = root.get_node("SolarSystem")
	g.settings_menu._autosave_option.selected = 0        # nothing saves over anything mid-test
	ss.paused = false
	ss.ui_paused = false
	for n: ResearchNode in load("res://ResearchTreeData.gd").build():
		rt.force_unlock(str(n.id))
	rt.resources["energy"] = 1.0e30

	# ── Below the threshold it is the int it was ──
	check(g.year is int, "a new run's year is an int: %s" % type_string(typeof(g.year)))
	g.year = 3.0e7
	check(g.year is int and g.year == 30000000, "a float handed in below the threshold is the int it would have been")
	g.year += 5
	check(g.year is int, "and an int sum stays an int")
	check(Years.add(int(Years.FLOAT_AT) - 10, 5) is int, "just short of the threshold, still an int")
	check(Years.add(int(Years.FLOAT_AT) - 10, 50) is float, "across it, a float")
	g.year = int(Years.FLOAT_AT) + 7
	check(g.year is float, "an int that has climbed past it is a float")
	check(Years.salt(2026) == 2026 and Years.salt(5.0e17) == 500000000000000000,
		"a roll salt is the year itself while an int holds it")
	check(Years.cal(2024) == 2024 and g.is_leap(2024) and not g.is_leap(2100),
		"and the calendar is the calendar")

	# A run to deep time needs somebody alive there: colonies out among the stars.
	var sm = g.sidebar.star_map
	var placed: int = 0
	for s: Dictionary in sm.all_stars():
		var nm: String = str(s["name"])
		if g.star_factions.has(nm) or g.is_cluster(nm) or g._star_distance_ly(nm) < 3.0:
			continue
		g._colonize_star(nm)
		g.world_pop[nm] = 1.0e9
		placed += 1
		if placed >= 25:
			break
	# They secede over a frame this long, as an unsupplied colony does; the run lives on in the
	# galaxy's statistical regions, which hold people and do not declare for themselves.
	g._regions["0,0"] = {"colonized": 1.0e4, "pop": 1.0e13, "colonizable": 1.0e6}
	g.set_speed_tier(g.SPEED_TIERS.size() - 1)

	var errs := ScriptErrorLog.new()
	OS.add_logger(errs)
	var last = g.year
	for y: float in [2.0e18, 1.0e20, 1.0e50, 1.0e99]:
		g.year = y
		g._extinction_checked_year = g.year
		g._alien_last_year = y
		g._region_last_year = y
		g._cluster_last_year = y
		await _frames(g, ss, y * 1.0e-6, 12)
		check(g.year is float and g.year > y, "at %s the clock runs: %s" % [str(y), str(g.year)])
		check(not g.game_over, "and the run is alive there: %s %s %s" % [str(g.game_over),
			str(g.game_over_screen._cause_label.text), g.game_over_screen._desc_label.text])
		if g.game_over:
			print("ended: ", g.achievements_earned.keys(), " pop ", g._total_population(),
				" colonies ", g.colonized_stars.size())
		var bad: Dictionary = _scan_node(g, "Game")
		bad.merge(_scan_node(ss, "SolarSystem"))
		bad.merge(_scan_node(g.timeline_panel._canvas, "Timeline"))
		bad.merge(_scan_node(g.statistics_page._graph, "Graph"))
		check(bad.is_empty(), "at %s no int has wrapped and no text printed one: %s" % [str(y), str(bad)])
		var unbounded: Array = []
		for k: Variant in g.stats:
			if typeof(g.stats[k]) == TYPE_FLOAT and not is_finite(float(g.stats[k])):
				unbounded.append("stats.%s=%s" % [str(k), str(g.stats[k])])
		for k: Variant in g.statistics_page._graph.history_data:
			for v: Variant in g.statistics_page._graph.history_data[k]:
				if not is_finite(float(v)):
					unbounded.append("graph.%s=%s" % [str(k), str(v)])
					break
		for k: Variant in g.get_node("/root/ResearchTree").resources:
			if not is_finite(float(g.get_node("/root/ResearchTree").resources[k])):
				unbounded.append("resources.%s" % str(k))
		check(unbounded.is_empty(), "at %s every figure is finite: %s" % [str(y), str(unbounded)])
		var hud: String = g._fmt_year_hud()
		check(not hud.contains("-") and hud != "", "the HUD shows the year: '%s'" % hud)
		check(ss.current_year is float and float(ss.current_year) >= y,
			"SolarSystem is told the year: %s" % str(ss.current_year))
		g.refresh_timeline_panel()      # pushed while it shows, and as it is opened
		check(float(g.timeline_panel._canvas.current_year()) >= y, "and so is the timeline")
		var hist: Array = g.statistics_page._graph.history_years
		check(not hist.is_empty() and float(hist[hist.size() - 1]) >= y,
			"and the graph: %s" % str(hist.back() if not hist.is_empty() else "empty"))
		check(ss.stellar_age(float(g.year)) > 1.0e10,
			"the Sun is as old as the year says: %s" % str(ss.stellar_age(float(g.year))))
		# A schedule can trail the clock — each check waits out a real-time cooldown, which a dozen
		# quick frames do not — but it holds a deep year, not a wrapped one.
		for k: String in ["_next_impact_year", "_next_pandemic_year", "_next_nuclear_year", "_next_ai_year"]:
			check(g.get(k) is float and float(g.get(k)) >= 2.0e18,
				"%s is a deep year, not a wrapped int: %s" % [k, str(g.get(k))])
		check(float(g.year) > float(last), "and the year only goes up")
		last = g.year
		if y >= 1.0e20:
			g._check_achievements()
			check(g.achievements_earned.has("city_and_stars"), "the degenerate era is reached")
	g._check_achievements()
	check(g.achievements_earned.has("tau_zero"), "Tau Zero is earned")
	g.year = 1.0e100
	g._check_achievements()
	check(g.achievements_earned.has("last_question"), "and so is The Last Question at 1e100")
	check(errs.count == 0, "no script errors in deep time: %d %s" % [errs.count, errs.first])

	# Rolls still differ from one deep year to the next, and repeat for the same one.
	var r1: float = g._roll("deep_test", 1.0e20)
	var r2: float = g._roll("deep_test", 1.0e20 + 16384.0)
	var r3: float = g._roll("deep_test", 3.0e40)
	check(r1 != r2 and r2 != r3 and r1 == g._roll("deep_test", 1.0e20),
		"a roll salted with a deep year is its own year's: %s %s %s" % [r1, r2, r3])

	# A flight launched at 1e50 lands, and its readout counts days rather than wrapping.
	g.year = 1.0e50
	var n0: int = g.active_launches.size()
	g._on_launch_requested({"origin": "earth", "target": "mars", "cargo": {}, "start_offset": 0,
		"duration": 200, "rockets": 1, "fuel_id": "Propellant", "fuel_amount": 1.0,
		"mission": "Survey", "arrival": "land"})
	if g.active_launches.size() > n0:
		var disp: Array = g._compute_launch_display_data()
		var rem: int = int((disp.back() as Dictionary).get("days_remaining", -1))
		check(rem >= 0 and rem <= 400, "a deep-time flight shows its days left: %d" % rem)
		await _frames(g, ss, 1.0e45, 2)
		var active: int = 0
		for l: Dictionary in g.active_launches:
			active += 1 if str(l.get("status", "")) == "active" else 0
		check(active == 0, "and lands once the clock is past its day: %d still flying" % active)

	# The forecast does not repeat one event to its cap where a gap is finer than the year.
	var fc: Array = g.forecast_events()
	var years_seen: Dictionary = {}
	for e: Dictionary in fc:
		years_seen[str(e["year"]) + str(e["kind"])] = true
	check(years_seen.size() == fc.size(), "no forecast event is listed twice: %d of %d" % [years_seen.size(), fc.size()])

	# A save at 1e50 loads as 1e50.
	g.year = 1.0e50
	g.peak_population_year = g.year
	var path: String = "user://saves/deepyear_test.json"
	check(g.save_game(path), "a deep-time run saves")
	var text: String = FileAccess.get_file_as_string(path)
	check(not text.contains("-922337203685477"), "with no wrapped int in the file")
	check(g.load_game(path), "and loads")
	check(g.year is float and g.year == 1.0e50, "the year comes back: %s" % str(g.year))
	check(g.peak_population_year is float and float(g.peak_population_year) == 1.0e50,
		"and the dated records with it: %s" % str(g.peak_population_year))
	check(float(g.achievements_earned.get("last_question", 0)) >= 1.0e99,
		"an achievement keeps the year it was earned: %s" % str(g.achievements_earned.get("last_question")))
	check(Years.digits(1.0e20) == "100000000000000000000", "a name prints every digit")
	check(g._default_save_name().begins_with("Humanity 1"), "and a deep run's default save name is its year: %s" % g._default_save_name())
	if OS.get_environment("DEEP_KEEP") == "":
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	print("FAILS: %d" % fails)
	quit()
