extends SceneTree

## The Kuiper belt: a second belt world past Neptune, played as the main belt is.
##
##  - It is in the scene as a KuiperBelt (an AsteroidBelt), of the "belt" body type, and is the
##    last launch endpoint, outward of Neptune and its moons.  Its band runs 36–50 AU, and
##    nothing in it is drawn crossing Neptune's orbit: the band's inner edge is past Neptune's
##    moons and structures, and every rock's perihelion is on or outside it.
##  - Its 480 rocks are its real populations: the cold classicals thin, near-circular and between
##    42.4 and 47 AU; the resonances crowded, the 3:2 far more than a spot between them.
##  - The main belt is untouched by the split: its 160 rocks — the same rocks — its band, its
##    constants.
##  - Quaoar is the hub: its orbit, inside the band all the way round.  The launch planner flies
##    there, and Game hands it an orbital angle.
##  - Its composition is the whole belt's mass, rock and ice: water first, the volatile ices there,
##    no helium-3.
##  - Mining it thins it on its own count, and short-period comets with it: untouched 1.0, it gone
##    1 − the Kuiper share, both belts gone the Oort cloud's share.
##  - Belt rules: what may stand there, colony founding, never an impact target, engulfment list,
##    sunlight, the sandbox's loadout, the species epithet, the encyclopedia.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

func _take(g: Node, body: String, share: float) -> void:
	var base: Dictionary = (g._body_composition(body) as Dictionary)["crust"]
	for c: String in base:
		var want: float = float(base[c]) * share - g._removed_grams(body, "crust", c)
		g._record_removed(body, "crust", c, want)

func _drawn(belt: Node) -> int:
	var n: int = 0
	for mm: MultiMesh in belt.get("_multimeshes"):
		n += mm.instance_count if mm.visible_instance_count < 0 else mm.visible_instance_count
	return n

func _run() -> void:
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(30): await process_frame
	var g: Node = current_scene
	# Loaded, not named: the classes reach autoloads, which a test script compiles ahead of.
	var KB: GDScript = load("res://kuiper_belt.gd")
	var AB: GDScript = load("res://asteroid_belt.gd")
	var SB: GDScript = load("res://sandbox_save.gd")
	var kb: Node = g.get_node_or_null("WorldRoot/Planets/kuiper_belt")
	var ab: Node = g.get_node_or_null("WorldRoot/Planets/asteroid_belt")

	# ── In the world ──
	check(kb != null and kb.get_script() == KB and KB.get_base_script() == AB,
		"the Kuiper belt is in the scene, a belt world")
	if kb == null:
		print("FAILS: %d" % fails)
		quit()
		return
	check(g.body_kind("kuiper_belt") == "belt", "of the belt body type: %s" % g.body_kind("kuiper_belt"))
	var eps: Array = g.launch_endpoints()
	var ids: Array = eps.map(func(e: Array) -> String: return str(e[1]))
	check(ids.back() == "kuiper_belt" and eps.back()[0] == "Kuiper Belt",
		"the last launch endpoint, as 'Kuiper Belt': %s" % [eps.back()])
	check(ids.find("kuiper_belt") > ids.find("neptune"), "outward of Neptune")
	var band: Vector2 = kb.band_radii()
	var M: float = float(AB.ORBIT_RADIUS_MULT)
	check(is_equal_approx(band.x, log(37.0) * M) and is_equal_approx(band.y, log(51.0) * M),
		"its band runs 36–50 AU: %s" % band)
	# Clear of Neptune as drawn: its orbit at aphelion, plus the furthest of its moons and its
	# structures from it, all inside the band's inner edge.
	var nep: Node3D = g.get_node("WorldRoot/Planets/neptune")
	var nep_apo: float = log(float(nep._semi_major_axis_au) * (1.0 + float(nep._eccentricity)) + 1.0) * M
	var reach: float = 0.0
	for lane: Dictionary in (nep.get("_infra") as Array):
		reach = maxf(reach, float(lane["radius"]) * nep.scale.x
			+ load("res://planet.gd").infra_structure_size(nep.scale.x) * 0.5)
	for c: Node in nep.get_children():
		if c is Node3D and str(c.name).contains("_moon_"):
			reach = maxf(reach, (c as Node3D).global_position.distance_to(nep.global_position))
	check(reach > 3.0, "Neptune's moons and structures are measured: %.2f" % reach)
	check(nep_apo + reach + 0.5 < band.x,
		"the band starts clear of Neptune and all around it: %.2f + %.2f vs %.2f" % [nep_apo, reach, band.x])

	# ── Its rocks ──
	var n: int = int(kb.rock_count)
	check(n == int(KB.ROCK_COUNT), "%d rocks" % n)
	var held: int = 0
	for mm: MultiMesh in kb.get("_multimeshes"):
		held += mm.instance_count
	check(held == n, "all of them in its multimeshes: %d" % held)
	var pops: PackedStringArray = kb.get("_pops")
	var a: PackedFloat32Array = kb.get("_a_au")
	var e: PackedFloat32Array = kb.get("_ecc")
	var amp: PackedFloat32Array = kb.get("_incl_amp")
	check(pops.size() == n, "every rock has a population: %d" % pops.size())
	var cold_ok: bool = true
	var n_cold: int = 0
	var in_3_2: int = 0
	var between: int = 0
	var a_lo: float = INF
	var a_hi: float = 0.0
	for i in range(n):
		a_lo = minf(a_lo, a[i])
		a_hi = maxf(a_hi, a[i])
		var incl: float = asin(clampf(amp[i] / (log(a[i] + 1.0) * M), -1.0, 1.0))
		if pops[i] == "cold":
			n_cold += 1
			if a[i] < 42.4 or a[i] > 47.0 or e[i] > 0.08 or incl > deg_to_rad(4.0) + 1e-4:
				cold_ok = false
		if absf(a[i] - float(KB.RES_3_2)) < 0.35:
			in_3_2 += 1
		if absf(a[i] - 41.0) < 0.35:
			between += 1
	check(a_lo >= 34.5 and a_hi <= 48.2, "every rock inside the belt: %.1f–%.1f AU" % [a_lo, a_hi])
	# No rock comes in past the band's edge, so none crosses Neptune's orbit, and the plutinos are
	# still the eccentric ones that cap allows.
	var q_lo: float = INF
	var e_plutino: float = 0.0
	var n_plutino: int = 0
	for i in range(n):
		q_lo = minf(q_lo, a[i] * (1.0 - e[i]))
		if pops[i] == "plutino":
			e_plutino += e[i]
			n_plutino += 1
	check(q_lo >= float(KB.INNER_AU) - 1e-3, "no rock's perihelion inside the band: %.2f AU" % q_lo)
	check(n_plutino > 0 and e_plutino / float(n_plutino) > 0.04,
		"plutinos keep what eccentricity fits: mean %.3f" % (e_plutino / float(maxi(n_plutino, 1))))
	check(cold_ok and n_cold > n / 5, "the cold classicals thin and near-circular at 42.4–47 AU (%d)" % n_cold)
	check(in_3_2 > 4 * maxi(between, 1), "Neptune's 3:2 crowded, %d, against %d at 41 AU" % [in_3_2, between])
	# Read from the belt's own record: a headless run has no renderer, and a MultiMesh keeps no
	# colours.
	var tints: PackedColorArray = kb.get("_tints")
	check(tints.size() == n, "every rock is coloured: %d" % tints.size())
	var reds: int = 0
	var greys: int = 0
	var cold_red: int = 0
	for i in range(mini(n, tints.size())):
		var c: Color = tints[i]
		if c.r > c.b * 1.5:
			reds += 1
			if pops[i] == "cold":
				cold_red += 1
		elif c.b < 0.6:
			greys += 1
	check(reds > n / 2, "mostly red: %d of %d" % [reds, n])
	check(greys > n / 5, "and a real share of neutral grey: %d" % greys)
	check(cold_red >= int(0.9 * float(n_cold)), "the cold classicals red: %d of %d" % [cold_red, n_cold])

	# ── The main belt as it was ──
	check(int(ab.rock_count) == 160 and int(ab.get("ASTEROID_COUNT")) == 160, "the main belt keeps its 160 rocks")
	check(is_equal_approx(ab.band_radii().x, log(3.1) * M) and is_equal_approx(ab.band_radii().y, log(4.3) * M),
		"and its 2.1–3.3 AU band: %s" % ab.band_radii())
	var ab_a: PackedFloat32Array = ab.get("_a_au")
	var ab_ok: bool = true
	for x: float in ab_a:
		if x < float(AB.BELT_INNER_AU) or x > float(AB.BELT_OUTER_AU):
			ab_ok = false
	check(ab_ok, "its rocks still inside it")
	# And the very same rocks: the hooks are called in the order the inline code drew them, so the
	# main belt's sequence is the one it always had.  Sums of three of its arrays, taken from the
	# belt before the Kuiper belt was split out of it.
	var fp := Vector3.ZERO
	for x: float in ab_a:
		fp.x += x
	for x: float in ab.get("_ecc"):
		fp.y += x
	for x: float in ab.get("_size"):
		fp.z += x
	check(absf(fp.x - 432.8660) < 1e-3 and absf(fp.y - 10.37148) < 1e-4 and absf(fp.z - 19.37089) < 1e-4,
		"the main belt's rocks are the ones it always had: %s" % fp)

	# ── Quaoar, the hub ──
	var pd: Dictionary = PlanetData.PLANETS["kuiper_belt"]
	var peri: float = float(pd["semi_major_axis_au"]) * (1.0 - float(pd["eccentricity"]))
	var apo: float = float(pd["semi_major_axis_au"]) * (1.0 + float(pd["eccentricity"]))
	check(absf(float(pd["semi_major_axis_au"]) - 43.33) < 0.01 and absf(peri - 41.73) < 0.05,
		"Quaoar's orbit: a %.2f, perihelion %.2f AU" % [float(pd["semi_major_axis_au"]), peri])
	check(peri > float(KB.INNER_AU) and apo < float(KB.OUTER_AU),
		"inside the band all the way round: %.1f–%.1f AU" % [peri, apo])
	var r_hub: float = Vector2(kb.position.x, kb.position.z).length()
	check(r_hub > log(peri + 1.0) * M - 0.1 and r_hub < log(apo + 1.0) * M + 0.1,
		"the hub is on that orbit: r %.1f" % r_hub)
	# Its drawn orbit line, every point of it, outside the band's inner edge.
	var line_lo: float = INF
	for pt: Vector3 in kb._orbit_path_points(160):
		line_lo = minf(line_lo, Vector2(pt.x, pt.z).length())
	check(line_lo >= band.x, "and its orbit line never comes in past the band: %.2f vs %.2f" % [line_lo, band.x])
	check(absf(float(LaunchPlanner.PLANET_ORBIT_AU.get("Kuiper Belt", 0.0)) - 43.33) < 0.01,
		"the launch planner flies to Quaoar")
	check(g._build_orbital_state().has("kuiper_belt"), "and is given its orbital angle")

	# ── What it is made of ──
	var crust: Dictionary = (g._body_composition("kuiper_belt") as Dictionary).get("crust", {})
	var total: float = 0.0
	var top: String = ""
	for c: String in crust:
		total += float(crust[c])
		if top == "" or float(crust[c]) > float(crust[top]):
			top = c
	check(absf(total / (float(pd["mass_kg"]) * 1000.0) - 1.0) < 0.01, "the whole belt's mass: %s g" % String.num_scientific(total))
	check(top == "H2O", "water ice first: %s" % top)
	for c: String in ["CO2", "CO", "CH4", "N2", "NH3", "C", "SiO2", "Fe"]:
		check(crust.has(c), "%s is there" % c)
	check(not crust.has("He3"), "no helium-3")

	# ── Mined ──
	check(is_equal_approx(g.belt_remaining_fraction("kuiper_belt"), 1.0), "untouched, it is whole")
	check(is_equal_approx(g.impact_rate_mult(), 1.0), "and impacts come as they always did")
	_take(g, "kuiper_belt", 0.5)
	kb._sync_rock_count()
	check(absf(g.belt_remaining_fraction("kuiper_belt") - 0.5) < 1e-6, "half taken leaves half")
	check(_drawn(kb) == n / 2, "it draws half its rocks: %d" % _drawn(kb))
	ab._sync_rock_count()
	check(is_equal_approx(g.belt_remaining_fraction(), 1.0) and _drawn(ab) == 160,
		"the main belt is its own count: %s, %d drawn" % [g.belt_remaining_fraction(), _drawn(ab)])
	_take(g, "kuiper_belt", 1.0)
	kb._sync_rock_count()
	check(_drawn(kb) == 0, "mined out, it draws none")
	var ks: float = float(g.IMPACT_KUIPER_SHARE)
	var cs: float = float(g.IMPACT_COMET_SHARE)
	check(ks > 0.0 and ks < cs, "the Kuiper belt feeds part of the comets: %s of %s" % [ks, cs])
	check(is_equal_approx(g.impact_rate_mult(), 1.0 - ks), "its short-period comets go with it: %s" % g.impact_rate_mult())
	check(g._impact_gap_min() == int(round(float(g.IMPACT_GAP_MIN) / (1.0 - ks))), "and impacts come that much less often")
	_take(g, "asteroid_belt", 1.0)
	check(is_equal_approx(g.impact_rate_mult(), cs - ks), "both gone, only the Oort cloud's: %s" % g.impact_rate_mult())
	var cat: String = load("res://wiki_data.gd")._mechanics_page("catastrophes", g)
	check(cat.contains("Kuiper belt") and cat.contains("Oort cloud"), "the encyclopedia says so")
	var page: String = load("res://wiki_data.gd")._mechanics_page("kuiper", g)
	check(page.contains("Quaoar") and page.contains("0 % of its mass is left"), "and has its own page")

	# ── A belt like the other ──
	var mine: Dictionary = g._find_building_def("Mine")
	var farm: Dictionary = g._find_building_def("Farm")
	check(not mine.is_empty() and g._fits_body(mine, "kuiper_belt"), "a mine stands there")
	check(not farm.is_empty() and not g._fits_body(farm, "kuiper_belt"), "a farm does not")
	check(g._building_type_label(["rocky", "belt"]).contains("Kuiper"), "and the build rules say so")
	g._establish_colony_base("kuiper_belt")
	var founded: Array = g.planet_buildings.get("kuiper_belt", [])
	var unfit: Array = []
	for b in founded:
		var bname: String = str(b.get("name", "")) if b is Dictionary else str(b)
		var def: Dictionary = g._find_building_def(bname)
		if not def.is_empty() and not g._fits_body(def, "kuiper_belt"):
			unfit.append(bname)
	check(not founded.is_empty() and unfit.is_empty(), "a colony is founded with what can stand there: %d, unfit %s" % [founded.size(), unfit])
	g.colonized_planets.append("kuiper_belt")
	check(not g._impact_targets().has("kuiper_belt"), "never an impact target")
	check(g._PLANET_NAMES.has("kuiper_belt") and is_equal_approx(float(g.PLANET_ORBIT_AU["kuiper_belt"]), float(KB.INNER_AU)),
		"the Sun's growth is measured against its inner edge")
	var sun: float = g._insolation_at("kuiper_belt")
	check(absf(1.0 / sun - 43.33 * 43.33) < 20.0, "sunlight at Quaoar's distance: 1/%.0f" % (1.0 / sun))
	check(EvolutionTreeData.epithet_for("kuiper_belt") == "kuiperian", "its people are kuiperian")
	check((SB.WORLDS as Array).has("kuiper_belt"), "the sandbox settles it")
	var loadout: Dictionary = SB._buildings().get("kuiper_belt", {})
	var bad: Array = []
	for bname: String in loadout:
		if not SB._allowed_in_belt(bname):
			bad.append(bname)
	check(not loadout.is_empty() and bad.is_empty(), "with only what a belt allows: %s" % [bad])

	print("FAILS: %d" % fails)
	quit()
