extends SceneTree

## Above SolarSystem.ORBIT_BLUR_ABOVE_MULT the bodies stop being drawn individually and each
## orbit shows a blurred ring instead — except a gas giant, which holds on until its own year takes
## under SolarSystem.GIANT_ORBIT_MIN_SECONDS of real time, and comes back at today's date.
##
## The cutoff used to be a YEAR (ORBIT_FREEZE_YEAR, 1 000 000), from when the timescale was a
## fixed super-linear function of the date so "late" and "fast" meant the same thing. They do not
## any more — the player picks the speed — and the old trigger was one-way: once a run passed the
## year, the bodies never came back however far it slowed down.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

## The ladder rung at `mult`.
func _tier(g: Node, mult: float) -> int:
	for i in range(g.SPEED_TIERS.size()):
		if is_equal_approx(float(g.SPEED_TIERS[i]["mult"]), mult):
			return i
	return 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	seed(20260927)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(40): await process_frame
	var g: Node = current_scene
	var ss: Node = root.get_node("SolarSystem")
	var earth: Node3D = g.get_node("WorldRoot/Planets/earth")
	var torus: Node3D = g.get_node_or_null("WorldRoot/Planets/earth_blur_torus")
	check(torus != null, "the blur ring exists")

	check(is_equal_approx(ss.ORBIT_BLUR_ABOVE_MULT, 100.0),
		"the cutoff is 100x: %s" % str(ss.ORBIT_BLUR_ABOVE_MULT))
	check(is_equal_approx(ss.TIMESCALE_BASE, g.TIMESCALE_BASE),
		"Game and the clock agree on the base rate")

	# ── Every rung of the ladder ──
	g.year = 99_000_000            # so every speed is unlocked
	g._sync_speed_unlocks()
	for i in range(g.SPEED_TIERS.size()):
		g.set_speed_tier(i)
		ss.paused = false
		ss.ui_paused = false
		for _i in range(3): await process_frame
		ss.paused = false
		ss.ui_paused = false
		for _i in range(3): await process_frame
		var mult: float = float(g.SPEED_TIERS[i]["mult"])
		var want_bodies: bool = mult <= ss.ORBIT_BLUR_ABOVE_MULT
		check(ss.orbits_resolvable() == want_bodies,
			"%sx resolvable=%s" % [str(mult), str(ss.orbits_resolvable())])
		check(is_equal_approx(ss.speed_multiplier(), mult),
			"%sx reports its own multiplier: %s" % [str(mult), str(ss.speed_multiplier())])
		# Skip the visual assertions when an event card has paused the run: a pause is
		# SUPPOSED to bring the bodies back so the player can look at them.
		if ss.paused or ss.ui_paused:
			continue
		check(earth.visible == want_bodies,
			"%sx body visible=%s (wanted %s)" % [str(mult), str(earth.visible), str(want_bodies)])
		check(torus.visible == (not want_bodies),
			"%sx blur ring visible=%s (wanted %s)" % [str(mult), str(torus.visible), str(not want_bodies)])

	# ── The giants hold on longer ──
	# Their years are long enough to follow well past the cutoff: each blurs only once its own
	# orbit takes under GIANT_ORBIT_MIN_SECONDS.  At 1 000x all four are drawn and Mars is not;
	# at 10 000x Jupiter and Saturn blur and Uranus and Neptune hold; past that, all are rings.
	var want: Dictionary = {
		1000.0: {"mars": false, "jupiter": true, "saturn": true, "uranus": true, "neptune": true},
		10000.0: {"mars": false, "jupiter": false, "saturn": false, "uranus": true, "neptune": true},
		100000.0: {"mars": false, "jupiter": false, "saturn": false, "uranus": false, "neptune": false},
	}
	for i in range(g.SPEED_TIERS.size()):
		var tm: float = float(g.SPEED_TIERS[i]["mult"])
		if not want.has(tm):
			continue
		g.set_speed_tier(i)
		for _k in range(2):
			ss.paused = false
			ss.ui_paused = false
			for _j in range(3): await process_frame
		if ss.paused or ss.ui_paused:
			continue
		check(not ss.solar_system_active, "%sx is past the system's cutoff" % str(tm))
		for nm: String in want[tm]:
			var body: Node3D = g.get_node("WorldRoot/Planets/" + nm)
			var ring: Node3D = g.get_node("WorldRoot/Planets/%s_blur_torus" % nm)
			var on: bool = bool(want[tm][nm])
			check(body.visible == on and ring.visible == (not on),
				"%sx: %s %s (body %s, ring %s)" % [str(tm), nm, "drawn" if on else "a ring",
					str(body.visible), str(ring.visible)])
	var jupiter: Node3D = g.get_node("WorldRoot/Planets/jupiter")
	var uranus: Node3D = g.get_node("WorldRoot/Planets/uranus")
	var mars: Node3D = g.get_node("WorldRoot/Planets/mars")
	# A giant that is drawn goes round; a body that is a ring holds still.
	g.set_speed_tier(_tier(g, 1000.0))
	for _k in range(2):
		ss.paused = false
		ss.ui_paused = false
		for _j in range(3): await process_frame
	var j0: float = jupiter._mean_anomaly_rad
	var m0: float = mars._mean_anomaly_rad
	for _j in range(5): await process_frame
	if not (ss.paused or ss.ui_paused):
		check(not is_equal_approx(jupiter._mean_anomaly_rad, j0), "at 1 000x Jupiter goes round")
		check(is_equal_approx(mars._mean_anomaly_rad, m0), "and Mars, a ring, holds")
	# Dropping back under a giant's own cutoff, with the system still a blur: it takes up the
	# calendar's date, not the place it froze at.
	g.set_speed_tier(_tier(g, 100000.0))
	for _k in range(2):
		ss.paused = false
		ss.ui_paused = false
		for _j in range(3): await process_frame
	uranus._mean_anomaly_rad = fposmod(uranus._mean_anomaly_rad + 2.0, TAU)   # frozen somewhere else
	g.set_speed_tier(_tier(g, 10000.0))
	ss.paused = false
	ss.ui_paused = false
	await process_frame
	var y: float = g.year_continuous()
	var a_u: float = uranus._semi_major_axis_au
	var due: float = fposmod(uranus._mean_anomaly_epoch
		+ (y - float(uranus.GAME_EPOCH_YEAR)) * TAU / pow(a_u, 1.5), TAU)
	var off: float = absf(angle_difference(uranus._mean_anomaly_rad, due))
	# It was put 2 rad from where it should be.  A frame at 10 000x is a couple of game-years,
	# about a tenth of a radian of Uranus's orbit, so anything inside 0.3 is the date, not the spot.
	check(uranus.visible and off < 0.3,
		"slowing to 10 000x brings Uranus back at today's date: %.4f rad off" % off)
	# Paused, everything shows whatever its own cutoff.
	ss.paused = true
	for _j in range(3): await process_frame
	check(jupiter.visible and mars.visible and uranus.visible, "pausing at 10 000x shows them all")
	ss.paused = false
	for _j in range(3): await process_frame
	if not ss.ui_paused:
		check(not jupiter.visible and uranus.visible, "and unpausing puts Jupiter back in its ring")

	# ── It goes BOTH ways ──
	# The old year trigger never restored anything; this is the half that was missing.
	g.set_speed_tier(9)
	ss.paused = false
	ss.ui_paused = false
	for _i in range(5): await process_frame
	var blurred_at_top: bool = not ss.solar_system_active
	g.set_speed_tier(0)
	ss.paused = false
	ss.ui_paused = false
	for _i in range(5): await process_frame
	check(blurred_at_top, "the fastest rung blurs")
	check(ss.solar_system_active, "and slowing back to 1x restores the bodies")
	check(earth.visible and not torus.visible, "with the ring gone again")

	# ── Pausing shows them whatever the speed ──
	g.set_speed_tier(9)
	for _i in range(5): await process_frame
	ss.paused = true
	for _i in range(5): await process_frame
	check(earth.visible, "pausing at the fastest speed shows the bodies for inspection")
	ss.paused = false

	# ── The year alone no longer decides anything ──
	# A run past the old million-year cutoff, at 1x, draws its planets like any other.
	g.year = 5_000_000
	g.set_speed_tier(0)
	ss.paused = false
	ss.ui_paused = false
	for _i in range(6): await process_frame
	check(ss.solar_system_active,
		"year 5 000 000 at 1x still draws the system (the old cutoff was 1 000 000)")
	check(earth.visible, "and the bodies are there")

	print("FAILS: %d" % fails)
	quit()
