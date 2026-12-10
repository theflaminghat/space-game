extends SceneTree

## Sol's evolution reaches what it says it does, and is drawn and felt as what it is.
##
## ── What was wrong ──
##
## EARTH SURVIVED THE GIANT. The red-giant tip was 215 R☉, which at SUN_RADIUS_BASE_AU is 0.99975
## AU: 0.025 % short of Earth's orbit.  Earth was never engulfed by the red giant the HUD warned
## about, and died 620 million years later at the nebula instead.
##
## STEPPED-OVER PEAK. The engulfment check compared the photosphere's radius at the year it ran,
## so a tick that carried the star over a peak never saw it.  At speed one tick is tens of
## thousands of years, and the tip, once it reaches Earth, is past Earth's orbit for under a
## million.
##
## THE WHITE DWARF THAT NEVER FADED. Past the nebula the star was the track's last row held
## forever: 3,000 L☉, for all time.  The Dyson swarm's yield is multiplied by the luminosity, so a
## civilisation that outlived Sol kept a swarm at 3,000 times its yield on a dead star.  The helium
## white dwarf a lightened Sun becomes was already 1e-3 L☉.
##
## THE LIGHT. The six lamps that light the system kept the energy and colour they were built with,
## so Earth looked the same under a 1e-5 L☉ brown dwarf as under the 4,000 L☉ AGB tip.
##
## CLIPPED COLOURS. The disc was a lit material with an emission of up to 16 on top, and under the
## scene's linear tonemapping every channel clipped: the red-giant branch was drawn yellow, the tip
## and the AGB orange, the star after the helium flash white.
##
## INVISIBLE REMNANTS. A white dwarf was drawn at its true ratio to today's Sun, 0.013, a fraction
## of a pixel in the system view, and the system looked as if it had no star.
##
## WHITE-HOT BLACK HOLES. The star map laid its white core on every star big enough for it,
## whatever its colour, so a black hole had a white-hot centre.
##
## ── What is asserted ──
##
## EARTH SURVIVED THE GIANT. A pristine Sun is past 1 AU at the tip and has engulfed Earth through
## the real yearly check before the nebula, while a Sun lifted to 0.8 M☉ does not reach it.
##
## STEPPED-OVER PEAK. A check before the photosphere reaches Earth and the next one after the helium
## flash has shrunk it again still engulf Earth.  A check whose span holds no peak engulfs nothing.
##
## THE WHITE DWARF THAT NEVER FADED. Past the nebula a pristine Sun is a white dwarf: 1e-3 L☉, the
## helium dwarf's radius and look; the swarm's power with it is a thousandth of what it is today.
##
## THE LIGHT. Today's lamps are exactly as built.  Under the giants they are brighter and red;
## under a brown dwarf they are a twentieth as bright.
##
## CLIPPED COLOURS. The disc's material is unshaded with no emission, and the disc is the model's
## colour on the giant branch.
##
## INVISIBLE REMNANTS. A white dwarf and a brown dwarf are drawn no smaller than SUN_MIN_VISUAL_MULT.
##
## WHITE-HOT BLACK HOLES. A black hole's and an extinguished Sol's colours get no core; a shining
## star's gets all of it.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)


func _initialize() -> void:
	_run.call_deferred()


func _engulfed(g: Node) -> Array:
	return (g.get("_engulfed_planets") as Dictionary).keys().filter(
		func(k): return not "_moon_" in str(k))


func _lamps(sun: Node) -> Array:
	return sun.get_children().filter(func(c): return c is OmniLight3D and c.has_meta("base_energy"))


func _run() -> void:
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(30):
		await process_frame
	var g: Node = current_scene
	var ss: Node = root.get_node("SolarSystem")
	var SM = load("res://star_model.gd")
	var P = load("res://planet.gd")
	var Map = load("res://StarMapPanel.gd")
	var sun: Node3D = g.get_node("WorldRoot/Planets/sun")
	ss.reset_star()
	g.has_left_solar_system = true      # engulfment runs; the run itself is not ended

	# ── Earth survived the giant ──
	var tip_au: float = ss.sun_radius_au(float(SM.RED_GIANT_AGE))
	check(tip_au > 1.0, "the pristine tip is past Earth's orbit: %s AU" % str(tip_au))
	g.year = 7_589_000_000
	g._check_extinction_events()
	g.year = int(SM.RED_GIANT_AGE)
	g._check_extinction_events()
	check(_engulfed(g).has("earth"), "Earth is engulfed at the tip: %s" % str(_engulfed(g)))
	check(g.year < g.sun_nebula_year(), "which is before the nebula")
	ss.set_star_mass(0.8)
	check(ss.sun_radius_au(ss.sun_red_giant_year()) < 1.0,
		"a Sun lifted to 0.8 M☉ peaks inside Earth's orbit: %s AU" % str(ss.sun_radius_au(ss.sun_red_giant_year())))
	ss.reset_star()

	# ── Stepped-over peak ── (a fresh run: engulfment is for good)
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(30):
		await process_frame
	g = current_scene
	sun = g.get_node("WorldRoot/Planets/sun")
	g.has_left_solar_system = true
	g.year = 7_589_000_000
	g._check_extinction_events()
	check(not _engulfed(g).has("earth"), "Earth stands before the photosphere reaches it")
	g.year = 7_592_000_000                # past the helium flash: 10 R☉ again
	check(ss.sun_radius_au(float(g.year)) < 0.1, "the star has shrunk back by the next check")
	g._check_extinction_events()
	check(_engulfed(g).has("earth"), "and Earth is still engulfed by the peak between: %s" % str(_engulfed(g)))
	check(not _engulfed(g).has("mars"), "Mars, which the peak never reached, is not")

	# ── The white dwarf that never faded ──
	var y_wd: float = 9.0e9
	check(ss.sun_luminosity_lsun(y_wd) <= float(SM.WD_LUMINOSITY_LSUN) + 1e-12,
		"past the nebula the Sun gives a white dwarf's light: %s L☉" % str(ss.sun_luminosity_lsun(y_wd)))
	check(is_equal_approx(ss.sun_radius_solar(y_wd), float(SM.WD_RADIUS_SOLAR)),
		"at a white dwarf's radius: %s R☉" % str(ss.sun_radius_solar(y_wd)))
	var co: Dictionary = SM.appearance_at(ss.stellar_age(y_wd), 1.0)
	var he: Dictionary = SM.appearance_at(SM.RED_GIANT_AGE + 1.0e9, 0.45)
	check((co["color"] as Color).is_equal_approx(he["color"]) and is_equal_approx(float(co["emiss_mult"]),
		float(he["emiss_mult"])), "and drawn as the helium dwarf is: %s vs %s" % [str(co), str(he)])
	g.solar_satellites_deployed = 100
	g.year = 2026
	var p_today: float = g._swarm_power()
	g.year = int(y_wd)
	var p_wd: float = g._swarm_power()
	check(p_today > 0.0 and p_wd <= p_today * 1.0e-3 + 1e-9,
		"the swarm on the white dwarf gives a thousandth of today's: %s vs %s" % [str(p_wd), str(p_today)])
	g.solar_satellites_deployed = 0

	# ── The light, the colours, the remnants ──
	var lamps: Array = _lamps(sun)
	check(lamps.size() == 6, "the six lamps carry what they were built with: %d" % lamps.size())
	sun._update_sun_appearance(2026)
	var mat: ShaderMaterial = sun.get("_sun_mat")
	var today_ok: bool = true
	for l: OmniLight3D in lamps:
		today_ok = today_ok and is_equal_approx(l.light_energy, float(l.get_meta("base_energy"))) \
			and l.light_color.is_equal_approx(l.get_meta("base_color"))
	check(today_ok, "today's Sun lights the system exactly as before")
	check(mat.shader.code.contains("render_mode unshaded") and not mat.shader.code.contains("EMISSION"),
		"the disc is unshaded with no emission")
	for age: float in [7.0e9, 7.5e9, 7.59e9, 8.2e9]:
		sun._update_sun_appearance(int(age))
		var look_col: Color = SM.appearance_at(age, 1.0)["color"]
		var disc: Color = mat.get_shader_parameter("base_color")
		check(disc.is_equal_approx(look_col),
			"at %s the disc is the model's colour: %s vs %s" % [str(age), str(disc), str(look_col)])
		var l0: OmniLight3D = lamps[0]
		check(l0.light_energy > float(l0.get_meta("base_energy")) * 1.5 and l0.light_color.g < 0.7,
			"and the giant lights the planets brighter and redder: %s %s" % [str(l0.light_energy), str(l0.light_color)])
	sun._update_sun_appearance(int(y_wd))
	check(sun.scale.x >= sun.get("_sun_base_scale").x * float(P.SUN_MIN_VISUAL_MULT) - 1e-6,
		"the white dwarf is drawn no smaller than the floor: %s" % str(sun.scale.x))
	ss.set_star_mass(0.08)
	sun._update_sun_appearance(2026)
	var l1: OmniLight3D = lamps[0]
	var ratio: float = l1.light_energy / float(l1.get_meta("base_energy"))
	check(ratio < 0.07, "a brown dwarf lights the planets at a twentieth: %s" % str(ratio))
	check(sun.scale.x >= sun.get("_sun_base_scale").x * float(P.SUN_MIN_VISUAL_MULT) - 1e-6,
		"and is drawn no smaller than the floor: %s" % str(sun.scale.x))
	var brown: Color = mat.get_shader_parameter("base_color")
	check(brown.v > 0.2, "nor black: %s" % str(brown))
	ss.reset_star()
	sun._update_sun_appearance(2026)

	# ── White-hot black holes ──
	var SE = load("res://stellar_evolution.gd")
	var bh: Color = SE.state(30.0, 1.0e9, Color(0.8, 0.87, 1.0))["color"]
	check(Map.core_heat(bh) == 0.0, "a black hole has no white core: %s" % str(bh))
	check(Map.core_heat(SM.appearance_at(2026.0, 0.08)["color"]) == 0.0, "nor an extinguished Sol")
	check(Map.core_heat(Color(1.0, 0.93, 0.66)) == 1.0 and Map.core_heat(Color(0.85, 0.9, 1.0)) == 1.0,
		"a G star and a white dwarf have all of it")

	print("FAILS: ", fails)
	quit()
