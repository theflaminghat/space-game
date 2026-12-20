extends SceneTree
var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(20): await process_frame
	var g: Node = current_scene
	var ss: Node = root.get_node("SolarSystem")
	var row: HBoxContainer = g.get_node("main_ui/VBoxContainer3/HBoxContainer/HBoxContainer")
	var buttons: Array = row.get_children()
	print("buttons: ", buttons.map(func(b): return "%s%s" % [b.text, "" if not b.disabled else "(locked)"]))
	check(buttons.size() == g.SPEED_TIERS.size(), "one button per tier")
	# At 1945 only the first two rungs are open.
	print("year ", g.year, " unlocked ", g.unlocked_speed_tiers(), " spd ", ss.seconds_per_day)
	check(g.unlocked_speed_tiers() == 2, "two tiers at 1945")
	check(is_equal_approx(ss.seconds_per_day, g.TIMESCALE_BASE), "base rate at 1x")
	check(not buttons[1].disabled and buttons[2].disabled, "2x open, 5x locked")
	check(buttons[0].button_pressed, "1x selected")
	# Pressing a locked button is impossible; asking for it clamps.
	g.set_speed_tier(9)
	check(g._speed_tier == 1, "asking for a locked tier clamps to the fastest unlocked: %d" % g._speed_tier)
	buttons[1].emit_signal("pressed")
	check(is_equal_approx(ss.seconds_per_day, g.TIMESCALE_BASE / 2.0), "2x halves seconds per day: %s" % ss.seconds_per_day)
	check(buttons[1].button_pressed and not buttons[0].button_pressed, "selection follows the press")
	# The base rate never changes with the year (the old curve did).
	var before: float = ss.seconds_per_day
	g.year = 5000
	g._update_timescale()
	check(is_equal_approx(ss.seconds_per_day, before), "rate unchanged by the year at a fixed tier")
	check(g.unlocked_speed_tiers() == 7, "seven tiers by year 5000: %d" % g.unlocked_speed_tiers())
	check(not buttons[6].disabled and buttons[7].disabled, "10k open, 100k locked at year 5000")
	var notes: Array = g._pending_event_notifications.filter(func(n): return str(n["id"]).begins_with("speed_tier_"))
	print("unlock announcements: ", notes.map(func(n): return n["title"]))
	check(notes.size() >= 1, "an unlock is announced")
	# Every rung, once unlocked, gives its multiplier.
	g.year = 100000000
	g._update_timescale()
	check(g.unlocked_speed_tiers() == g.SPEED_TIERS.size() - 1, "1T× still locked at 1e8: %d" % g.unlocked_speed_tiers())
	g.year = 1000000000
	g._update_timescale()
	check(g.unlocked_speed_tiers() == g.SPEED_TIERS.size(), "all tiers unlocked in deep time")
	check(str(g.SPEED_TIERS.back()["label"]) == "1T×" and float(g.SPEED_TIERS.back()["mult"]) == 1.0e12,
		"the top rung is 1T×")
	for i in range(g.SPEED_TIERS.size()):
		g.set_speed_tier(i)
		var want: float = g.TIMESCALE_BASE / float(g.SPEED_TIERS[i]["mult"])
		check(is_equal_approx(ss.seconds_per_day, want), "tier %d gives %s" % [i, want])
	check(is_equal_approx(ss.speed_multiplier(), 1.0e12), "and reads as 1T×: %s" % ss.speed_multiplier())

	# ── A slow frame keeps its speed ──
	# Godot hands _process at most max_physics_steps_per_frame ticks of time a frame (0.133 s at the
	# default 8), so a late galaxy's half-second frames ran every rung at a quarter of its label.
	# Fast mode lifts the cap to FAST_FRAME_MAX_SECONDS; day-by-day mode keeps the engine's.
	var normal_steps: int = g._normal_physics_steps
	# Timed in 1945, at a fast rung forced past the ladder: any fast-mode frame is the same code, and
	# a fresh run moved to 1e7 meets its neighbours' relativistic strikes mid-timing.
	g.year = 1945
	for k: String in ["_next_impact_year", "_next_pandemic_year", "_next_nuclear_year", "_next_ai_year"]:
		g.set(k, 1000000000000)                              # no warning stops the clock mid-timing
	g._pending_threat = {}
	var mult: float = 1.0e5
	g._user_speed_mult = mult
	ss.seconds_per_day = g.TIMESCALE_BASE / mult
	await process_frame
	await process_frame
	check(Engine.max_physics_steps_per_frame >= ceili(g.FAST_FRAME_MAX_SECONDS * Engine.physics_ticks_per_second),
		"fast mode lifts the frame cap: %d" % Engine.max_physics_steps_per_frame)
	ss.paused = false
	ss.ui_paused = false
	var sleeper := GDScript.new()
	sleeper.source_code = "extends Node\nfunc _process(_d: float) -> void:\n\tOS.delay_msec(400)\n"
	sleeper.reload()
	var slow := Node.new()
	slow.set_script(sleeper)
	root.add_child(slow)
	await process_frame
	await process_frame
	var y0: float = float(g.year)
	var t0: int = Time.get_ticks_usec()
	for _i in range(6):
		await process_frame
	var real_s: float = float(Time.get_ticks_usec() - t0) / 1.0e6
	var got: float = (float(g.year) - y0) / real_s
	var nominal: float = mult / (g.TIMESCALE_BASE * 365.25)
	print("400 ms frames at 100k×: %s yr/s of %s (%.0f%%)" % [got, nominal, got / nominal * 100.0])
	check(not ss.paused and not ss.ui_paused, "nothing paused the clock while it was timed: %s %s %s" % [
		ss.paused, ss.ui_paused, str(g._pending_threat.get("kind", ""))])
	check(not g.game_over, "the run is alive to be timed: %s — %s" % [
		g.game_over_screen._cause_label.text, g.game_over_screen._desc_label.text])
	check(got > 0.8 * nominal, "a 400 ms frame runs at its label, not a third of it: %.0f%%" % (got / nominal * 100.0))
	slow.queue_free()
	g.set_speed_tier(0)
	await process_frame
	await process_frame
	check(Engine.max_physics_steps_per_frame == normal_steps,
		"day-by-day mode has the engine's cap back: %d" % Engine.max_physics_steps_per_frame)
	print("FAILS: ", fails)
	quit()
