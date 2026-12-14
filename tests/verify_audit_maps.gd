extends SceneTree

## The maps follow Sol, the run and the clock: what they show and what Game charges agree once
## the Shkadov thruster has moved the star, once a save is loaded in the same process, and at any
## game speed.
##
## ── What was wrong ──
##
## SELECTION. The star map held its selection as an index into all_stars() or star_clusters(),
## and both are rebuilt — the catalogue re-sorted by live distance as Sol drifts, the cluster
## patch re-centred as it crosses tiles. The index then named whatever took its place, or ran
## past the end of a shorter list; an open launch dialog confirmed against the new star.
##
## NAME INDEX. Game._star_lookup rebuilt its name index when the catalogue's SIZE changed. At the
## MAX_RESOLVED cap a star forming swaps members without changing the count, so a newborn was
## unknown to Game: 0 ly away, at the origin, and a flight to it was planned at nothing.
##
## HOME CELL. Its bounding planes were carved from the loaded patch, so once Sol travelled two
## tiles out and the home tile was evicted they were gone, in_sol_cell() held everywhere, and the
## catalogue fell to the sixty named stars.
##
## SAME-PROCESS LOAD. set_galaxy_seed returned early for an unchanged seed, so a load kept the
## stars formed later in the session, the later telescope range and Sol's later position.
##
## SOL'S FRAME. The 3D sky took directions from the origin, the launch dialog and info box quoted
## the catalogue's distance from Sol's starting point, and the galaxy map's region distance and
## the front's distance were measured from the origin too — all wrong by the drift.
##
## STALE CACHES. The cluster position index used for flight tracks was "built once" though the
## shell streams; the territory slice outlived a recarved focus; the Alliance button kept a
## cluster's tooltip; forecast cards compared ids only and kept stale text; the timeline's year
## was only pushed while it was already open.
##
## FILTER AND CUTOFF. A timeline click could select a star the layer filter hides, and colonies
## past STAR_RENDER_MAX_LY were culled although the comment exempted them.
##
## THE SUN. The map drew a 1 M☉ catalogue star aged by the calendar, and the swarm's lanes read
## the stage table by calendar year; a Sun held young by husbandry was a red giant on both.
##
## THE FRONT. claimed_after was one linear step, overshooting over a long span, and a cell pushed
## into at most one neighbour per call with a chance capped at a half, so at fast-mode spans the
## front and the statistical regions spread a fraction as fast as on the day clock.
##
## ── What is asserted ──
##
## Each paragraph above, through the code path it broke: the selection survives a rebuild by name
## and is dropped when its object is gone, with the dialog refusing to fire; the name index knows
## a newborn at the cap; the home cell holds two tiles out; a same-process load gives the sky of
## the loaded year and set_sol_frame puts it where Sol is; directions, distances and the front
## are measured from Sol now; the caches follow what they index; the filter and cutoff exempt
## what they say; the map's Sun and the swarm's lanes follow StarModel; the front's claim is the
## closed form and both automata spread about as fast at 45 000 years a tick as at 5 000.
##
## Not driven headlessly: the galaxy maps' Sol marker (a single draw call each) and the star
## map's _max_star_dist depth normalisation.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

const SEED: int = 20260927

## Grow a front from one full cell for `total` years in steps of `dt`, and count its cells.
func _grow_front(g: Node, seed_id: String, dt: float, total: float, y0: int) -> int:
	g.front_cells = {seed_id: 1.0}
	g._front_cursor = 0
	var t: float = 0.0
	while t < total:
		t += dt
		g.year = y0 + int(t)
		g._advance_front(dt)
	return g.front_cells.size()

## The same for the statistical regions, from one wholly settled region.
func _grow_regions(g: Node, seed_id: String, dt: float, total: float, y0: int) -> int:
	g._regions = {}
	var reg: Dictionary = g._get_region(seed_id)
	reg["colonized"] = float(reg["colonizable"])
	reg["pop"] = 1.0e9
	g._region_last_year = float(y0)
	var t: float = 0.0
	while t < total:
		t += dt
		g.year = y0 + int(t)
		g._update_regions()
	var n: int = 0
	for id: String in g._regions:
		if float((g._regions[id] as Dictionary)["colonized"]) > 0.0:
			n += 1
	return n

func _run() -> void:
	seed(20261114)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var ss: Node = root.get_node("SolarSystem")
	var sm = g.sidebar.star_map
	var SM = load("res://StarMapPanel.gd")
	var SMod = load("res://star_model.gd")
	var FD = load("res://vn_front.gd")
	SM.set_galaxy_seed(SEED)
	g.galaxy_seed = SEED
	ss.reset_star()
	SM.set_sky_frame(Vector3.ZERO, float(g.year))
	var gx: Vector3 = SM.galactic_basis()[0]
	var home_t: Vector2i = SM.tile_of(Vector3.ZERO)
	var reach0: float = SM.sol_cell_reach_ly()
	check(reach0 > 100.0, "the home cell has a reach: %s ly" % str(reach0))

	# ── The front's claim is the closed form ──
	var one: float = FD.claimed_after(0.0, 1.0, 5.0e4)
	check(absf(one - (1.0 - exp(-1.0))) < 1.0e-6,
		"50 000 years claims 1 − 1/e of an empty cell, not all of it: %s" % str(one))
	var split: float = FD.claimed_after(FD.claimed_after(0.0, 1.0, 2.0e4), 1.0, 3.0e4)
	check(absf(split - one) < 1.0e-6,
		"and one span lands where two shorter ones do: %s vs %s" % [str(split), str(one)])
	check(FD.claimed_after(0.1, 0.3, 1.0e9) <= 0.3 + 1.0e-9, "still capped by the room left")

	# ── The timeline: the year on opening, and cards that read differently ──
	g.year = 98765
	g.sidebar.hide_all()
	g.sidebar._on_timeline_pressed()
	check(g.timeline_panel.visible, "the timeline opened")
	check(str(g.timeline_panel._year_label.text) == "Year: 98765",
		"and shows the year now, not the last one pushed: '%s'" % str(g.timeline_panel._year_label.text))
	g.sidebar.hide_all()
	var canvas = g.timeline_panel._canvas
	var card := {"id": "forecast_asteroid_99065", "year": 99065, "category": "warning",
		"title": "Projected impact: Earth", "desc": "300 yr from now"}
	canvas.set_forecast_events([card])
	var later: Dictionary = card.duplicate()
	later["desc"] = "299 yr from now"
	canvas.set_forecast_events([later])
	check(str((canvas._forecast_events[0] as Dictionary)["desc"]) == "299 yr from now",
		"a forecast card with the same id but new text is replaced: '%s'"
			% str((canvas._forecast_events[0] as Dictionary)["desc"]))
	canvas.set_forecast_events([])
	g.year = 1945

	# ── The Sun, as the game has it ──
	var planets: Node = g.get_node("WorldRoot/Planets")
	ss.current_year = 7_589_000_000
	ss.star_age_offset_years = 7.5e9        # husbandry has held it near the start of its life
	check(planets._sun_visual_mult() < 1.01,
		"a Sun held young keeps the swarm's lanes where they were: x%s" % str(planets._sun_visual_mult()))
	sm.set_year(7.589e9)
	var st: Dictionary = sm._sol_state()
	check(str(st["phase"]) == "Main sequence" and not bool(st["remnant"]),
		"and the star map draws it as the young star it is: %s" % str(st["phase"]))
	var look: Dictionary = SMod.appearance_at(ss.stellar_age(7.589e9), ss.star_mass_msun)
	check((st["color"] as Color).is_equal_approx(look["color"] as Color),
		"in StarModel's colour: %s vs %s" % [str(st["color"]), str(look["color"])])
	ss.star_age_offset_years = 0.0
	check(planets._sun_visual_mult() > 10.0,
		"left alone it is at the red-giant tip, and the lanes grow: x%s" % str(planets._sun_visual_mult()))
	check(str(sm._sol_state()["phase"]) == "Red giant", "and the map draws a giant")
	ss.current_year = g.year
	sm.set_year(float(g.year))

	# ── The filter, the tooltip and the cutoff ──
	var near_cluster: String = _pick(SM, home_t, [Vector3.ZERO], [])
	check(sm.focus_star(near_cluster), "a cluster in the home tile can be focused")
	check(str(sm._ally_btn.tooltip_text).contains("cluster"), "and Alliance explains why it is shut")
	check(sm.focus_star("Barnard's Star"), "a star can be focused")
	check(str(sm._ally_btn.tooltip_text) == "",
		"and the cluster's tooltip goes with the cluster: '%s'" % str(sm._ally_btn.tooltip_text))
	sm.set_star_class_shown(sm.STAR_CLASS_EMPTY, false)
	check(not sm.focus_star("Wolf 359"), "a star the filter hides cannot be focused")
	check(sm.selected_star() != "Wolf 359",
		"so it is not selected unseen: '%s'" % sm.selected_star())
	sm.set_star_class_shown(sm.STAR_CLASS_EMPTY, true)
	# The cutoff is measured from the frame, and every star resolved at the start of a run is in
	# the home cluster, a few hundred light-years across: framed 2 000 ly out, all of them are past
	# it, and a colony at one is drawn anyway.
	var keep_ref: Vector3 = sm._ref_pos
	sm._ref_pos = gx * 2000.0
	sm._sv_key = []
	sm._ensure_star_view_cache(SM.all_stars(), 1.0)
	var vega: int = sm._star_index("Vega")
	check(vega >= 0 and not (sm._sv_idx as PackedInt32Array).has(vega),
		"framed 2 000 ly out, Vega is past STAR_RENDER_MAX_LY and not drawn")
	sm.set_interstellar_state({"Vega": true}, [], 0.0)
	sm._sv_key = []
	sm._ensure_star_view_cache(SM.all_stars(), 1.0)
	check(vega >= 0 and (sm._sv_idx as PackedInt32Array).has(vega),
		"a colony there is drawn past STAR_RENDER_MAX_LY")
	sm.set_interstellar_state({}, [], 0.0)
	sm._ref_pos = keep_ref
	sm._sv_key = []

	# ── The selection is held by name across a catalogue rebuild ──
	var new_sol: Vector3 = gx * 140.0
	var stay: String = ""
	var gone: String = ""
	var cat: Array = SM.all_stars()
	for i in range(cat.size() / 2, cat.size()):
		var s: Dictionary = cat[i]
		var p: Vector3 = s["pos"]
		if stay == "" and p.distance_to(new_sol) < 100.0:
			stay = str(s["name"])
		if gone == "" and p.distance_to(new_sol) > reach0 + 50.0:
			gone = str(s["name"])
	check(stay != "" and gone != "", "found a star that stays in range and one that leaves")
	var fired: Array = []
	sm.probe_requested.connect(func(n: String, _g: float, _a: float) -> void: fired.append(n))
	check(sm.focus_star(gone), "selected a star that is about to leave the catalogue")
	sm._open_action_dialog("probe")
	ss.star_drift_ly = new_sol
	SM.set_sky_frame(ss.sol_position(), float(g.year))
	check(sm.selected_star() == "", "once it has left, nothing is selected: '%s'" % sm.selected_star())
	sm._on_dialog_confirm()
	check(fired.is_empty(), "and the open dialog does not fire at whatever took its index: %s" % str(fired))
	ss.star_drift_ly = Vector3.ZERO
	SM.set_sky_frame(Vector3.ZERO, float(g.year))
	check(sm.focus_star(stay), "selected a star that stays")
	ss.star_drift_ly = new_sol
	SM.set_sky_frame(ss.sol_position(), float(g.year))
	check(sm.selected_star() == stay, "it is still selected after the rebuild: '%s' vs '%s'" % [
		sm.selected_star(), stay])
	check(sm._selected >= 0 and str((SM.all_stars()[sm._selected] as Dictionary)["name"]) == stay,
		"at its new index")
	check(absf(sm._selected_dist() - g._star_distance_ly(stay)) < 1.0e-3,
		"the dialog's distance is the one Game charges: %s vs %s" % [
			str(sm._selected_dist()), str(g._star_distance_ly(stay))])
	sm.focus_star("Proxima Centauri")
	check(absf(sm._selected_dist() - g._star_distance_ly("Proxima Centauri")) < 1.0e-3
			and sm._selected_dist() > 100.0,
		"Proxima is quoted from where Sol is: %s ly" % str(sm._selected_dist()))

	# ── The sky, the regions and the front, from where Sol is ──
	var drift: Vector3 = gx * 2000.0
	ss.star_drift_ly = drift
	SM.set_sky_frame(drift, float(g.year))
	var sky: Node = g.get_node("WorldRoot/StarSky")
	var pts: Array = sky.star_points()
	var prox: int = sm._star_index("Proxima Centauri")
	var want: Vector3 = ((SM.all_stars()[prox] as Dictionary)["pos"] as Vector3 - drift).normalized()
	check(prox >= 0 and prox < pts.size()
			and ((pts[prox] as Dictionary)["dir"] as Vector3).distance_to(want) < 1.0e-4,
		"the 3D sky puts Proxima where it is seen from Sol now")
	var hid: String = g._region_id(Vector3.ZERO)
	var info: Dictionary = g.galaxy_region_info(hid)
	check(absf(float(info["dist_sol_ly"]) - (g._region_center(hid) - drift).length()) < 1.0,
		"the galaxy map measures Sol's old tile from Sol: %s ly" % str(info["dist_sol_ly"]))
	if g.front_active():
		var best: float = INF
		for id: String in g.front_cells:
			best = minf(best, (g._region_center(id) as Vector3).distance_to(drift))
		check(absf(g._front_distance_ly() - best) < 1.0,
			"the front's distance is from Sol now: %s vs %s" % [str(g._front_distance_ly()), str(best)])
	else:
		check(false, "this run was expected to have a front")
	ss.star_drift_ly = Vector3.ZERO
	SM.set_sky_frame(Vector3.ZERO, float(g.year))

	# ── The territory slice follows a recarved focus ──
	var slice0: Array = SM.cluster_slice(0.0)
	check(not slice0.is_empty(), "there is a slice through the home tile")
	var focus0: PackedInt32Array = SM.focus_cluster_indices()
	var hop: Vector3 = Vector3.INF
	var cl_all: Array = SM.star_clusters()
	for ci in range(cl_all.size()):
		var c: Dictionary = cl_all[ci]
		if (c["tile"] as Vector2i) == home_t and not focus0.has(ci) and (c["pos"] as Vector3).length() > 1500.0:
			hop = c["pos"]
			break
	SM.set_cluster_origin(hop)
	check(SM.loaded_tile() == home_t, "the hop stayed inside the home tile")
	var focus1: PackedInt32Array = SM.focus_cluster_indices()
	var stale: int = 0
	for cell: Dictionary in SM.cluster_slice(0.0):
		if not focus1.has(int(cell["index"])):
			stale += 1
	check(stale == 0, "the slice is cut from the new focus: %d cells from the old one" % stale)
	SM.set_cluster_origin(Vector3.ZERO)

	# ── Streaming: clusters by name, the track index, and the home cell two tiles out ──
	var keep_t: Vector2i = home_t + Vector2i(1, 0)
	var lose_t: Vector2i = home_t + Vector2i(-1, 0)
	var far_t: Vector2i = home_t + Vector2i(2, 0)
	# Picked by where they lie, not by index: the shell is a sphere, so a tile's clusters are in it
	# or not by their distance from its centre.
	var keep_c: String = _pick(SM, keep_t, [Vector3.ZERO, SM.tile_center(keep_t)], [])
	var lose_c: String = _pick(SM, lose_t, [Vector3.ZERO], [SM.tile_center(far_t)])
	var far_c: String = _pick(SM, far_t, [SM.tile_center(far_t)], [])
	check(sm._target_pos(near_cluster, []), "a flight track can find a cluster in the start patch")
	check(sm.focus_star(keep_c), "selected %s" % keep_c)
	SM.set_cluster_origin(SM.tile_center(keep_t))
	check(SM.loaded_tile() == keep_t, "the patch re-centred on %s" % str(keep_t))
	check(sm.selected_star() == keep_c, "the same cluster is still selected: '%s'" % sm.selected_star())
	check(sm._selected_cluster >= 0
			and str((SM.star_clusters()[sm._selected_cluster] as Dictionary)["name"]) == keep_c,
		"at its index in the new patch")
	SM.set_cluster_origin(Vector3.ZERO)
	check(sm.focus_star(lose_c), "selected %s" % lose_c)
	var far: Vector3 = SM.tile_center(far_t)
	ss.star_drift_ly = far
	SM.set_cluster_origin(far)
	SM.set_sky_frame(far, float(g.year))
	check(not SM.loaded_tiles().has(home_t), "two tiles out, the home tile is no longer loaded")
	check(sm.selected_star() == "", "a cluster whose tile was evicted is deselected: '%s'" % sm.selected_star())
	var out: Array = []
	check(sm._target_pos(far_c, out), "and a track can find a cluster in a tile loaded since")
	check(absf(SM.sol_cell_reach_ly() - reach0) < 1.0e-3,
		"the home cell keeps its reach: %s vs %s" % [str(SM.sol_cell_reach_ly()), str(reach0)])
	check(SM.in_sol_cell(Vector3(10.0, 0.0, 0.0), 10.0), "the origin's neighbourhood is still the home cell")
	check(not SM.in_sol_cell(far, far.length()), "and where Sol is now is not")
	check(g._outside_sol_cell(far), "so Game sees a star there as outside it")
	check(SM.all_stars().size() > SM.STARS.size() + 500,
		"the sky is still generated around Sol: %d stars" % SM.all_stars().size())
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	check(not SM._proc_star_at(rng, "audit_probe").is_empty(), "and the home field can still place a star")
	ss.star_drift_ly = Vector3.ZERO
	SM.set_cluster_origin(Vector3.ZERO)
	SM.set_sky_frame(Vector3.ZERO, float(g.year))

	# ── A same-process load gives the loaded year's sky; Game's index knows newborns at the cap ──
	g.year = 2000000
	var early: Array = SM.advance_star_formation(2.0e6)
	check(early.size() > 0, "stars have formed by two million years: %d" % early.size())
	var path: String = "user://saves/audit_maps.json"
	check(g.save_game(path), "saved at two million years")
	SM.set_observation_range(3000.0)
	ss.star_drift_ly = new_sol
	SM.set_sky_frame(new_sol, float(g.year))
	check(SM.all_stars().size() == SM.MAX_RESOLVED, "the catalogue is at its cap: %d" % SM.all_stars().size())
	g._star_lookup("Sirius")                 # the index, built at the cap
	var born: Array = SM.advance_star_formation(5.0e8)
	var names: Dictionary = {}
	for s: Dictionary in SM.all_stars():
		names[str(s["name"])] = true
	var newborn: String = ""
	for n in born:
		if names.has(str(n)):
			newborn = str(n)
			break
	check(SM.all_stars().size() == SM.MAX_RESOLVED and newborn != "",
		"stars formed into the catalogue without changing its size")
	var nb_entry: Dictionary = g._star_lookup(newborn)
	check(nb_entry.has("pos"), "Game's index knows the newborn %s" % newborn)
	if nb_entry.has("pos"):
		var d_true: float = ((nb_entry["pos"] as Vector3) - ss.sol_position()).length()
		check(d_true > 1.0 and absf(g._star_distance_ly(newborn) - d_true) < 1.0e-3,
			"and its distance: %s ly" % str(g._star_distance_ly(newborn)))
	g.load_game(path)
	check(g.year == 2000000, "loaded at two million years: %d" % g.year)
	check(absf(SM.observation_range() - reach0) < 1.0e-3,
		"the telescopes' later reach is gone: %s ly" % str(SM.observation_range()))
	check(SM.loaded_tile() == home_t, "the patch is back about the origin")
	# The load itself puts back the stars formed by then, so the next tick has none to admit: had
	# it admitted them, it would have reported every one as newly formed.
	var formed: int = 0
	for s: Dictionary in SM.all_stars_full():
		if s.has("born"):
			formed += 1
	check(formed == early.size(),
		"the load admits exactly the stars formed by then: %d vs %d" % [formed, early.size()])
	var readmitted: Array = SM.advance_star_formation(float(g.year))
	check(readmitted.is_empty(), "and the next tick admits none again: %d" % readmitted.size())
	var unborn: int = 0
	for s: Dictionary in SM.all_stars_full():
		if float(s.get("born", 0.0)) > float(g.year):
			unborn += 1
	check(unborn == 0, "and none from later in the session: %d" % unborn)
	SM.set_sol_frame(far, float(g.year))
	check(SM.loaded_tile() == far_t, "set_sol_frame moves the patch to where Sol is")
	var nearest: float = INF
	for s: Dictionary in SM.all_stars():
		nearest = minf(nearest, (s["pos"] as Vector3).distance_to(far))
	check(nearest < 50.0, "and the sky with it: nearest star %s ly" % str(nearest))
	SM.set_sol_frame(Vector3.ZERO, float(g.year))
	ss.star_drift_ly = Vector3.ZERO

	# ── Spreading keeps pace at fast-mode spans ──
	var seed_id: String = g._region_id(g._region_origin())
	g.front_on = true
	var fine: int = 0
	var coarse: int = 0
	for y0 in [100000, 5700000]:
		fine += _grow_front(g, seed_id, 5000.0, 1.0e6, y0)
		coarse += _grow_front(g, seed_id, 45000.0, 1.0e6, y0)
	var ratio: float = float(coarse) / float(maxi(fine, 1))
	check(ratio > 0.6 and ratio < 1.6,
		"a million years of front is about the same size in 45 000-year ticks as in 5 000: %d vs %d" % [
			coarse, fine])
	var rfine: int = 0
	var rcoarse: int = 0
	for y0 in [100000, 5700000]:
		rfine += _grow_regions(g, hid, 1000.0, 4.0e5, y0)
		rcoarse += _grow_regions(g, hid, 2.0e5, 4.0e5, y0)
	check(float(rcoarse) > 0.5 * float(rfine),
		"and so is the settled galaxy in 200 000-year ticks: %d vs %d" % [rcoarse, rfine])

	ss.reset_star()
	print("FAILS: %d" % fails)
	quit()


## The first cluster of tile `t` well inside a shell centred near each of `inside`, and well
## outside one centred near each of `outside`.
func _pick(SM, t: Vector2i, inside: Array, outside: Array) -> String:
	var r: float = SM.CLUSTER_SHELL_LY
	for c: Dictionary in (SM.tile_clusters(t) as Array):
		if bool(c.get("is_home", false)):
			continue
		var p: Vector3 = c["pos"]
		var ok: bool = true
		for q: Vector3 in inside:
			ok = ok and p.distance_to(q) < r - 400.0
		for q: Vector3 in outside:
			ok = ok and p.distance_to(q) > r + 400.0
		if ok:
			return str(c["name"])
	return ""
