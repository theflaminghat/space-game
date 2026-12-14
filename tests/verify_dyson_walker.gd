extends SceneTree

## The Dyson swarm is a Walker star whose panels grow with their level until the shell closes.
##
##  - Its geometry is DysonSwarm's alone, and Game and the renderer both read it: the cap, every
##    lane's radius and plane, and each slot's phase.
##  - The rings all pass through one axis in the ecliptic, spread evenly through half a turn about
##    it.  The first ring to fill stands at right angles to the ecliptic, the next ones spread out,
##    and the ecliptic ring, between the star and the planets, fills last.  It goes round the way
##    the planets do.
##  - Neighbouring rings are close in radius, so a closed shell shows no gaps from outside, and no
##    two share one, so they never meet where they cross.
##  - A panel's area is LEVEL_OUTPUT_MULT per level and the top level fills its slot, so a ring of
##    them is closed and a swarm of them covers every direction from the star, with room to spare.
##  - Game counts the panels by level, launched ones as level I; the biggest take the first slots,
##    and each collects by its area.
##  - The renderer draws each panel its level's width (and the model's thickness), redraws on a
##    retrofit, builds a lane's blur ring as tall as its widest panel, and sends craft to berths
##    on rings far out of the ecliptic.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

## Directions spread evenly over the sphere.
func _fib(n: int) -> Array:
	var out: Array = []
	for i in range(n):
		var y: float = 1.0 - 2.0 * (float(i) + 0.5) / float(n)
		var r: float = sqrt(maxf(0.0, 1.0 - y * y))
		var phi: float = 2.399963229728653 * float(i)
		out.append(Vector3(r * cos(phi), y, r * sin(phi)))
	return out

func _run() -> void:
	seed(20261213)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(40): await process_frame
	var g: Node = current_scene
	var ss: Node = root.get_node("SolarSystem")
	var planets: Node = g.get_node("WorldRoot/Planets")
	var P: int = DysonSwarm.PLANES
	var S: int = DysonSwarm.PER_PLANE

	# ── One geometry ──
	check(g._swarm_max() == P * S and DysonSwarm.max_panels() == P * S,
		"Game caps the swarm at the rings' slots: %d" % g._swarm_max())
	check(planets.get_swarm_max() == P * S, "and the renderer has as many: %d" % planets.get_swarm_max())
	for lane in range(P):
		check(is_equal_approx(float(planets._lane_rvis[lane]), DysonSwarm.lane_rvis(lane))
			and int(planets._lane_cap[lane]) == S
			and (planets._lane_basis[lane] as Basis).is_equal_approx(DysonSwarm.lane_basis(lane)),
			"lane %d is drawn where DysonSwarm puts it" % lane)

	# ── A Walker star ──
	var order: PackedInt32Array = DysonSwarm.plane_order()
	var sorted: Array = Array(order)
	sorted.sort()
	check(sorted == range(P), "every ring fills exactly once: %s" % str(order))
	@warning_ignore("integer_division")
	check(order[0] == P / 2, "the first ring stands at right angles to the ecliptic: k=%d" % order[0])
	check(order[P - 1] == 0 and DysonSwarm.ecliptic_lane() == P - 1, "the ecliptic ring fills last")
	var t1: float = rad_to_deg(DysonSwarm.plane_tilt(order[1]))
	var t2: float = rad_to_deg(DysonSwarm.plane_tilt(order[2]))
	check(absf(minf(t1, 180.0 - t1) - 45.0) < 180.0 / P and absf(minf(t2, 180.0 - t2) - 45.0) < 180.0 / P
		and (t1 - 90.0) * (t2 - 90.0) < 0.0,
		"then one either side, near 45°: %.1f°, %.1f°" % [t1, t2])
	# The last ones before it close in on the ecliptic.
	var tl: float = rad_to_deg(DysonSwarm.plane_tilt(order[P - 2]))
	check(minf(tl, 180.0 - tl) < 180.0 / P + 0.01, "the ring before it is the ecliptic's neighbour: %.1f°" % tl)
	var normals: Array = []
	for lane in range(P):
		var b: Basis = DysonSwarm.lane_basis(lane)
		check(b.x.is_equal_approx(Vector3.RIGHT), "ring %d passes through the shared axis" % lane)
		check(absf(b.determinant() - 1.0) < 1.0e-5 and b.is_equal_approx(b.orthonormalized()),
			"ring %d's frame is orthonormal and right-handed" % lane)
		normals.append(b.y)
	var ecl: Basis = DysonSwarm.lane_basis(DysonSwarm.ecliptic_lane())
	check(absf(ecl.y.dot(Vector3.UP)) > 0.9999, "the last ring is the ecliptic: normal %s" % ecl.y)
	check(ecl.x.cross(ecl.z).dot(Vector3.UP) > 0.9999,
		"and goes round the way the planets do: %s" % ecl.x.cross(ecl.z))
	# Evenly through half a turn: every pair of rings meets at a multiple of 180°/P.
	for i in range(P):
		for j in range(i + 1, P):
			var ang: float = rad_to_deg(acos(clampf(absf((normals[i] as Vector3).dot(normals[j])), 0.0, 1.0)))
			var steps: float = ang / (180.0 / P)
			check(absf(steps - roundf(steps)) < 1.0e-3 and roundf(steps) >= 1.0,
				"rings %d and %d are a whole number of steps apart: %.3f°" % [i, j, ang])

	# Walker phasing: each ring's slots are turned PHASING/T of a lap on from the ring before it.
	var lane_of_k: Dictionary = {}
	for lane in range(P):
		lane_of_k[order[lane]] = lane
	for k in range(P - 1):
		var d: float = fposmod(DysonSwarm.slot_phase(lane_of_k[k + 1], 0)
			- DysonSwarm.slot_phase(lane_of_k[k], 0), TAU)
		check(is_equal_approx(d, TAU * float(DysonSwarm.PHASING) / float(P * S)),
			"ring %d is phased on from ring %d: %.5f rad" % [k + 1, k, d])
	check(is_equal_approx(fposmod(DysonSwarm.slot_phase(0, 1) - DysonSwarm.slot_phase(0, 0), TAU),
		TAU / float(S)), "and its slots are evenly spaced")

	# ── Radii ──
	var ranks: Array = []
	for k in range(P):
		ranks.append(DysonSwarm.radius_rank(k))
	var rs: Array = ranks.duplicate()
	rs.sort()
	check(rs == range(P), "every ring has a radius of its own: %s" % str(ranks))
	for k in range(P):
		var nb: int = (k + 1) % P
		check(absi(int(ranks[k]) - int(ranks[nb])) <= 2,
			"rings %d and %d lie next to each other and are within two steps: %d, %d" % [k, nb, ranks[k], ranks[nb]])
	check(is_equal_approx(DysonSwarm.lane_au(0), DysonSwarm.INNER_AU),
		"the first ring is innermost: %.4f AU" % DysonSwarm.lane_au(0))
	check(is_equal_approx(DysonSwarm.lane_au(P - 1), DysonSwarm.OUTER_AU),
		"the ecliptic ring outermost: %.4f AU" % DysonSwarm.lane_au(P - 1))

	# ── Panel sizes ──
	var top: int = DysonSwarm.top_level()
	check(top == BuildingData.tiers(DysonSwarm.BUILDING).size() and top >= 2,
		"a level per tier of the array: %d" % top)
	check(is_equal_approx(DysonSwarm.level_area(1), 1.0) and is_equal_approx(DysonSwarm.side_fraction(top), 1.0),
		"level I is the unit of area, and the top level fills its slot")
	for lv in range(2, top + 1):
		check(is_equal_approx(DysonSwarm.level_area(lv) / DysonSwarm.level_area(lv - 1), BuildingData.LEVEL_OUTPUT_MULT),
			"level %d is %.1f times level %d's area" % [lv, BuildingData.LEVEL_OUTPUT_MULT, lv - 1])
		check(is_equal_approx(pow(DysonSwarm.side_fraction(lv) / DysonSwarm.side_fraction(lv - 1), 2.0),
			BuildingData.LEVEL_OUTPUT_MULT), "and as much wider as that area makes a square")
	var rv: float = DysonSwarm.lane_rvis(0)
	check(is_equal_approx(atan(DysonSwarm.closed_side(rv) * 0.5 / rv), PI / float(S)),
		"a top-level panel spans exactly its slot as seen from the star")
	# A closed swarm covers every direction from the star, with the overlap to spare that keeps it
	# closed from outside.
	var half_band: float = PI / float(S)
	var worst: float = 0.0
	for d: Vector3 in _fib(4000):
		var best: float = INF
		for n: Vector3 in normals:
			best = minf(best, asin(clampf(absf(d.dot(n)), 0.0, 1.0)))
		worst = maxf(worst, best)
	check(worst < half_band, "every direction is under a closed ring: %.3f° from one, bands %.3f° wide" % [
		rad_to_deg(worst), rad_to_deg(half_band)])
	check(worst < 0.9 * half_band, "with a tenth to spare: %.3f of a band" % (worst / half_band))
	# And a level-I swarm is a sparse one.
	check(DysonSwarm.side_fraction(1) < 0.35, "level I fills a third of its slot or less: %.3f"
		% DysonSwarm.side_fraction(1))

	# Slot → level: the biggest first.
	var counts := PackedInt32Array([5, 3, 2])
	var want: Array = [3, 3, 2, 2, 2, 1, 1, 1, 1, 1, 0]
	var got: Array = []
	for i in range(want.size()):
		got.append(DysonSwarm.level_of_index(i, counts))
	check(got == want, "the biggest panels take the first slots: %s" % str(got))

	# ── Game counts by level ──
	var t2n: String = g.SWARM_BUILDING + " II"
	var t3n: String = g.SWARM_BUILDING + " III"
	g.solar_satellites_deployed = 10
	g.planet_buildings["sun"] = [g.SWARM_BUILDING, g.SWARM_BUILDING, g.SWARM_BUILDING,
		t2n, t2n, t3n, t3n, t3n, t3n]
	g.build_queue["sun"] = []
	g._prod_dirty = true
	var lv: PackedInt32Array = g.swarm_panel_levels()
	check(lv == PackedInt32Array([13, 2, 4]), "launched panels are level I: %s" % str(lv))
	check(g.swarm_panels() == 19, "and the count is all of them: %d" % g.swarm_panels())
	g.solar_satellites_deployed = P * S
	g._prod_dirty = true
	lv = g.swarm_panel_levels()
	check(lv == PackedInt32Array([P * S - 6, 2, 4]),
		"over the cap, the smallest give way: %s" % str(lv))

	# ── Each collects by its area, the biggest in the first slots ──
	var f := func(lane: int) -> float:
		return pow(DysonSwarm.INNER_AU / DysonSwarm.lane_au(lane), 2.0)
	g.solar_satellites_deployed = 0
	g.planet_buildings["sun"] = [g.SWARM_BUILDING]
	g._prod_dirty = true
	var p1: float = g._swarm_power()
	check(p1 > 0.0, "one level-I array collects: %s" % Units.format_si(p1, "W"))
	for tier: Array in [[t2n, 2], [t3n, 3]]:
		g.planet_buildings["sun"] = [tier[0]]
		g._prod_dirty = true
		var pn: float = g._swarm_power()
		check(absf(pn / p1 - DysonSwarm.level_area(int(tier[1]))) < 1.0e-6,
			"a level-%d array collects %.2f times as much: %.4f" % [int(tier[1]),
				DysonSwarm.level_area(int(tier[1])), pn / p1])
	g.solar_satellites_deployed = S
	g.planet_buildings["sun"] = [t3n]
	g._prod_dirty = true
	var expect: float = DysonSwarm.level_area(3) * float(f.call(0)) + float(S - 1) * float(f.call(0)) + float(f.call(1))
	check(absf(g._swarm_power() / p1 - expect / float(f.call(0))) < 1.0e-6,
		"the big one on the first ring, the launched ones after it, one spilling to the next: %.4f vs %.4f"
			% [g._swarm_power() / p1, expect / float(f.call(0))])
	g.set_active_count("sun", t3n, 0)
	g._prod_dirty = true
	check(absf(g._swarm_power() / p1 - float(S)) < 1.0e-6,
		"idled, it collects nothing and the rest move up: %.4f" % (g._swarm_power() / p1))
	g.set_active_count("sun", t3n, 1)

	# ── Drawn at its level's size ──
	var poll: float = float(planets.SWARM_POLL_SEC) + 0.01
	ss.paused = true
	g.solar_satellites_deployed = 2 * S
	var sun_roster: Array = []
	for _i in range(S):
		sun_roster.append(t3n)
	for _i in range(3):
		sun_roster.append(t2n)
	g.planet_buildings["sun"] = sun_roster
	g._prod_dirty = true
	planets._process(poll)
	var mm: MultiMesh = planets._swarm_mm
	check(mm.visible_instance_count == 3 * S + 3, "every panel is drawn: %d" % mm.visible_instance_count)
	var closed: bool = true
	for i in range(S):
		closed = closed and is_equal_approx(float(planets._sw_frac[i]), 1.0)
	check(closed, "the first ring is all top-level panels: closed")
	check(is_equal_approx(float(planets._lane_frac[0]), 1.0)
		and is_equal_approx(float(planets._lane_frac[1]), DysonSwarm.side_fraction(2))
		and is_equal_approx(float(planets._lane_frac[2]), DysonSwarm.side_fraction(1))
		and is_equal_approx(float(planets._lane_frac[3]), DysonSwarm.side_fraction(1))
		and is_equal_approx(float(planets._lane_frac[4]), 0.0),
		"each lane knows its widest panel, and an empty one has none: %s" % str(Array(planets._lane_frac).slice(0, 5)))
	check(is_equal_approx(float(planets._sw_frac[S + 3]), DysonSwarm.side_fraction(1)),
		"past the level IIs, the launched ones are level I")
	# The transform the swarm builds: the face its level's width, the thickness the model's.
	var aabb: AABB = mm.mesh.get_aabb()
	for side: float in [0.1, 0.4]:
		var b: Basis = planets._panel_basis(Vector3.RIGHT, Vector3.BACK, side)
		check(is_equal_approx(aabb.size.x * b.x.length(), side) and is_equal_approx(aabb.size.z * b.z.length(), side),
			"a panel %.2f wide is drawn %.4f by %.4f" % [side, aabb.size.x * b.x.length(), aabb.size.z * b.z.length()])
		check(is_equal_approx(aabb.size.y * b.y.length(), aabb.size.y * float(planets._panel_scale)),
			"and as thin as the model: %.5f" % (aabb.size.y * b.y.length()))
	# Where the swarm puts them: on the ring, facing the star, and a closed ring's panels each
	# exactly its slot wide, on a Sun of any size.
	for f_sun: float in [1.0, 3.0]:
		for i in [0, 1, S - 1]:
			var tr: Transform3D = planets._panel_transform(i, f_sun)
			var r_l: float = float(planets._lane_rvis[0]) * f_sun
			check(absf(tr.origin.length() - r_l) < 1.0e-4 and tr.basis.y.normalized().dot(tr.origin.normalized()) > 0.9999,
				"panel %d stands on its ring facing the star (Sun %.0fx): r %.4f vs %.4f" % [i, f_sun, tr.origin.length(), r_l])
			check(absf(aabb.size.x * tr.basis.x.length() - DysonSwarm.closed_side(r_l)) < 1.0e-4,
				"and is exactly its slot wide: %.4f vs %.4f" % [aabb.size.x * tr.basis.x.length(), DysonSwarm.closed_side(r_l)])
		var tl3: Transform3D = planets._panel_transform(3 * S, f_sun)
		check(absf(aabb.size.x * tl3.basis.x.length()
			- DysonSwarm.side_fraction(1) * DysonSwarm.closed_side(float(planets._lane_rvis[3]) * f_sun)) < 1.0e-4,
			"and a level-I panel its share of its slot")
	# A retrofit: the count stands still and a panel grows.
	sun_roster[S] = t3n
	g.planet_buildings["sun"] = sun_roster
	g._prod_dirty = true
	var before: float = float(planets._sw_frac[S + 2])
	check(planets._refresh_swarm_count(), "a retrofit is noticed")
	check(mm.visible_instance_count == 3 * S + 3, "without a panel more: %d" % mm.visible_instance_count)
	check(float(planets._sw_frac[S]) > before - 1.0e-6 and is_equal_approx(float(planets._sw_frac[S]), 1.0),
		"and the second ring's first slot is now top level")
	check(not planets._refresh_swarm_count(), "and nothing more on the next poll")
	# The blur ring follows its widest panel.
	var sun_f: float = planets._sun_visual_mult()
	planets._swarm_lane_ring(1, sun_f)
	check(is_equal_approx(float(planets._ring_frac[1]), 1.0), "the second ring's blur is a closed panel tall")
	sun_roster.resize(S + 3)
	for i in range(S, S + 3):
		sun_roster[i] = t2n
	g.planet_buildings["sun"] = sun_roster
	g._prod_dirty = true
	planets._process(poll)
	planets._swarm_lane_ring(1, sun_f)
	check(is_equal_approx(float(planets._ring_frac[1]), DysonSwarm.side_fraction(2)),
		"and rebuilt shorter when that one is gone: %.3f" % float(planets._ring_frac[1]))

	# ── Berths far out of the ecliptic ──
	var b0: Vector3 = planets.to_local(planets.swarm_slot_world_pos(0))
	check(absf(b0.z) < 1.0e-3 and absf(b0.length() - DysonSwarm.lane_rvis(0) * sun_f) < 1.0e-3,
		"a berth on the first ring stands in the plane across the ecliptic: %s" % b0)
	var be: Vector3 = planets.to_local(planets.swarm_slot_world_pos(DysonSwarm.ecliptic_lane() * S + 7))
	check(absf(be.y) < 1.0e-3, "and one on the last ring in the ecliptic: %s" % be)

	# For ARCHITECTURE's blur table.
	var per0: float = TAU / DysonSwarm.lane_motion(0)
	var perl: float = TAU / DysonSwarm.lane_motion(P - 1)
	print("a full lane gives way at %.2fx (first) to %.2fx (last); three in, %.1fx" % [
		ss.orbit_blur_mult(per0, S), ss.orbit_blur_mult(perl, S), ss.orbit_blur_mult(per0, 3)])

	# ── Said so ──
	var page: String = load("res://wiki_data.gd")._mechanics_page("swarm", g)
	check(page.contains("Walker star") and page.contains("fills last") and page.contains("closed shell"),
		"the encyclopedia describes the rings, their order and the closed shell")
	check(BuildingData.DESCRIPTIONS[DysonSwarm.BUILDING].contains("closed"),
		"the array's description says the top level closes the ring")

	print("FAILS: %d" % fails)
	quit()
