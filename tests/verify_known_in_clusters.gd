extends SceneTree
## The real stars and the named landmarks belong to the generated clusters they sit in, and load
## with them.
##
## ── What was wrong ──
##
## A handful of the real catalogue's stars lie outside the home cluster (Rigel and Deneb always;
## Betelgeuse, Antares, Polaris and Spica as the home cell's walls fall), and all_stars() took the
## whole catalogue unfiltered, so from the first year they were the only stars resolved anywhere
## past the home cell, standing alone among clusters drawn as points.  The landmarks were drawn wherever the zoom band allowed, whatever
## the patch held: Omega Centauri, 47 Tucanae and M13 are in the halo, above and below the slab
## the clusters fill, and the Eagle, the Double Cluster and Carina were in tiles the patch had not
## loaded, so all six stood in empty space past the edge of the clusters on the map.
##
## ── What is checked ──
##
## CATALOGUE. At the start all_stars() holds exactly the real stars in the home cell, each of them
## in the Sol Cluster; the rest are catalogue_beyond_home(), each in a cluster of its own, and
## absent.  all_stars_full() still has every one, and Game finds Deneb where it is.
## LOADING. Sol moved beside Rigel resolves Rigel and not Deneb; back home, Rigel goes.  The patch
## moved off the home tile takes the home cluster's stars and its landmarks with it, and they come
## back with it.
## LANDMARKS. Each is tied to the nearest seed in the shell when it lies inside the shell and the
## slab, and to nothing otherwise.  The eight with nothing (the halo globulars, and the Lagoon, the
## Rosette, the Eagle, the Double Cluster and Carina, beyond the shell's 3 000 ly) have no alpha at
## any zoom and a right-click on one does not frame on it; one with a cluster is drawn and can be
## framed on.
## GAME. A probe surveying beside Deneb finds it.  Seeding neighbours never settles a star beyond
## the home cluster, even when asked for more polities than the home cluster holds.

var fails: int = 0

func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

func _screen_of(sm, pos: Vector3) -> Vector2:
	var center: Vector2 = sm.size * 0.5
	return sm._project(sm._rel(pos), sm._view_basis(), center, sm._fit_scale(center))

func _real(SM, nm: String) -> Dictionary:
	for s: Dictionary in SM.STARS:
		if str(s["name"]) == nm:
			return s
	return {}

func _landmark(sm, nm: String) -> Dictionary:
	for m: Dictionary in sm._landmarks:
		if str(m["name"]) == nm:
			return m
	return {}

## A zoom from `zooms` at which the band draws something at `pos`, or -1.
func _zoom_showing(sm, pos: Vector3, zooms: Array) -> float:
	for z: float in zooms:
		sm._zoom = z
		if sm._detail_alpha(sm._rel(pos).length()) > 0.0:
			return z
	return -1.0

func _run() -> void:
	seed(20261209)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var ss: Node = root.get_node("SolarSystem")
	var sm = g.sidebar.star_map
	var SM = load("res://StarMapPanel.gd")
	g.sidebar.show_star_map()
	ss.paused = true
	for _i in range(6): await process_frame
	check(sm.size.x > 300.0 and sm.size.y > 300.0, "the map has a real size: %s" % str(sm.size))
	var home_name: String = SM.SOL_CLUSTER_NAME

	# ── The catalogue at the start: the home cluster's real stars, and no others ──
	# Which real stars are beyond the home cell depends on where its walls fall, so it is read off
	# in_sol_cell; Rigel (860 ly) and Deneb (2 600 ly) are beyond any home cell there could be.
	var far_real: Array = []
	for s: Dictionary in SM.STARS:
		if not SM.in_sol_cell(s["pos"] as Vector3, (s["pos"] as Vector3).length()):
			far_real.append(str(s["name"]))
	far_real.sort()
	var beyond: Array = []
	for s: Dictionary in SM.catalogue_beyond_home():
		beyond.append(str(s["name"]))
	beyond.sort()
	print("real stars beyond the home cell: %s" % str(beyond))
	check(beyond == far_real and far_real.has("Rigel") and far_real.has("Deneb"),
		"catalogue_beyond_home() is the real stars outside the home cell: %s vs %s" % [
			str(beyond), str(far_real)])
	check(str(SM.cluster_containing(Vector3.ZERO).get("name", "")) == home_name,
		"the origin is in the Sol Cluster")
	var real_in: Array = []
	var stray: Array = []
	for s: Dictionary in SM.all_stars():
		if SM.STARS.has(s):
			real_in.append(str(s["name"]))
			if str(SM.cluster_containing(s["pos"] as Vector3).get("name", "")) != home_name:
				stray.append(str(s["name"]))
	check(real_in.size() == SM.STARS.size() - far_real.size(),
		"the map holds %d real stars at the start: %d" % [SM.STARS.size() - far_real.size(), real_in.size()])
	check(stray.is_empty(), "and every one is in the Sol Cluster: %s" % str(stray))
	var full: Dictionary = {}
	for s: Dictionary in SM.all_stars_full():
		full[str(s["name"])] = true
	for nm: String in far_real:
		var cl: String = str(SM.cluster_containing(_real(SM, nm)["pos"] as Vector3).get("name", ""))
		check(cl != "" and cl != home_name, "%s is in a cluster of its own: '%s'" % [nm, cl])
		check(sm._star_index(nm) < 0, "%s is not on the map at the start" % nm)
		check(full.has(nm), "but %s is still in the full catalogue" % nm)
	var deneb_pos: Vector3 = _real(SM, "Deneb")["pos"]
	check(g._star_pos("Deneb").distance_to(deneb_pos) < 1.0,
		"Game finds Deneb where it is: %s" % str(g._star_pos("Deneb")))

	# ── Stars resolved around Sol load the real ones there ──
	var year: float = float(g.year)
	var rigel_pos: Vector3 = _real(SM, "Rigel")["pos"]
	ss.star_drift_ly = rigel_pos - rigel_pos.normalized() * 30.0
	SM.set_sky_frame(ss.sol_position(), year)
	check(sm._star_index("Rigel") >= 0, "Sol beside Rigel resolves Rigel")
	check(sm._star_index("Deneb") < 0, "but not Deneb, 2 000 ly further on")
	check(sm._star_index("Sirius") >= 0, "and the home cluster's stars stay while it is loaded")
	ss.star_drift_ly = Vector3.ZERO
	SM.set_sky_frame(ss.sol_position(), year)
	check(sm._star_index("Rigel") < 0, "back home, Rigel goes again")

	# ── The landmarks belong to the loaded clusters they sit in ──
	sm._sync_landmark_clusters()
	var gz: Vector3 = SM.galactic_basis()[2]
	# Straight up out of Sol's own tile: in the slab there is a cluster, above it none.  The halo
	# globulars are also in unloaded tiles, so this is what tells the slab test apart.
	var half_h: float = SM.HEX_HEIGHT_LY * 0.5
	check(not SM.cluster_containing(gz * (half_h - 200.0)).is_empty(),
		"a point in the slab above Sol is in a cluster")
	check(SM.cluster_containing(gz * (half_h + 200.0)).is_empty(),
		"and one just above the slab is in none")
	for m: Dictionary in sm._landmarks:
		var p: Vector3 = m["pos"]
		var want: String = ""
		if absf(p.dot(gz)) <= SM.HEX_HEIGHT_LY * 0.5 \
				and p.distance_to(SM.shell_centre()) <= SM.CLUSTER_SHELL_LY:
			var bd: float = INF
			for c: Dictionary in SM.star_clusters():
				var d: float = (c["pos"] as Vector3).distance_to(p)
				if d < bd:
					bd = d
					want = str(c["name"])
		check(str(m["cluster"]) == want, "%s belongs to '%s': '%s'" % [m["name"], want, m["cluster"]])
	var none: Array = ["47 Tucanae", "Omega Centauri", "M13 (Hercules)",
		"Lagoon Nebula (M8)", "Rosette Nebula",
		"Eagle Nebula (M16)", "Double Cluster", "Carina Nebula"]
	var some: Array = ["Hyades", "Pleiades (M45)", "Beehive (M44)", "Orion Nebula (M42)"]
	for nm: String in some:
		check(str(_landmark(sm, nm).get("cluster", "")) != "", "%s is in a loaded cluster" % nm)
	var zooms: Array = [20.0, 8.0, 4.0, 2.0, 1.0, 0.7, 0.4]
	for nm: String in none:
		var m: Dictionary = _landmark(sm, nm)
		check(str(m.get("cluster", "x")) == "", "%s is in no loaded cluster" % nm)
		var drawn_at: Array = []
		for z: float in zooms:
			sm._zoom = z
			if sm._landmark_alpha(m) > 0.0:
				drawn_at.append(z)
		check(drawn_at.is_empty(), "so it is drawn at no zoom: %s" % str(drawn_at))
	for nm: String in some:
		var m: Dictionary = _landmark(sm, nm)
		var z: float = _zoom_showing(sm, m["pos"], zooms)
		sm._zoom = z
		check(z > 0.0 and sm._landmark_alpha(m) > 0.0, "%s is drawn at zoom %s" % [nm, z])

	# A right-click frames on a landmark that is drawn and not on one that is not.
	var omega: Dictionary = _landmark(sm, "Omega Centauri")
	var oz: float = _zoom_showing(sm, omega["pos"], zooms)
	check(oz > 0.0, "the band reaches Omega Centauri's distance at zoom %s" % oz)
	sm._zoom = oz
	sm.queue_redraw()
	await process_frame
	sm._try_set_frame(_screen_of(sm, omega["pos"]))
	check(sm._ref_name != "Omega Centauri", "a right-click on its spot does not frame on it: '%s'" % sm._ref_name)
	sm._try_set_frame(Vector2(-1000.0, -1000.0))
	var plei: Dictionary = _landmark(sm, "Pleiades (M45)")
	sm._zoom = _zoom_showing(sm, plei["pos"], zooms)
	sm.queue_redraw()
	await process_frame
	sm._try_set_frame(_screen_of(sm, plei["pos"]))
	check(sm._ref_name == "Pleiades (M45)", "and one on the Pleiades does: '%s'" % sm._ref_name)
	sm._try_set_frame(Vector2(-1000.0, -1000.0))
	check(sm._ref_name == "Sol", "the frame is back on Sol")

	# ── The patch moved off the home tile takes the home cluster with it ──
	var home_t: Vector2i = SM.tile_of(Vector3.ZERO)
	SM.set_cluster_origin(SM.tile_center(home_t + Vector2i(3, 0)))
	check(not SM.loaded_tiles().has(home_t), "the patch has moved off the home tile")
	check(sm._star_index("Sirius") < 0, "Sirius is gone with the home cluster")
	var home_real: int = 0
	for s: Dictionary in SM.all_stars():
		if SM.in_sol_cell(s["pos"] as Vector3, (s["pos"] as Vector3).length()):
			home_real += 1
	check(home_real == 0, "and so is every other star in the home cell: %d" % home_real)
	sm._sync_landmark_clusters()
	check(str(_landmark(sm, "Pleiades (M45)")["cluster"]) == "", "the Pleiades are unloaded too")
	SM.set_cluster_origin(Vector3.ZERO)
	check(SM.loaded_tiles().has(home_t), "the patch is back on the home tile")
	check(sm._star_index("Sirius") >= 0, "and Sirius is back with it")
	sm._sync_landmark_clusters()
	check(str(_landmark(sm, "Pleiades (M45)")["cluster"]) != "", "and the Pleiades")

	# ── Game: the probe survey and the neighbours ──
	var picks: Array = g._nearest_uncolonised(deneb_pos + SM.galactic_basis()[0] * 1.0, 2, INF)
	check(picks.size() > 0 and str(picks[0]) == "Deneb",
		"a probe a light-year from Deneb finds it: %s" % str(picks))
	g.setup_neighbours_total = 100000
	g.setup_neighbours_hostile = 0
	g._seed_star_factions()
	check(g.star_factions.size() > 6, "asked for every polity there is, the seeding fills the home cluster: %d" % g.star_factions.size())
	var settled: Array = []
	for nm: String in far_real:
		if g.star_factions.has(nm) or g.star_polity.has(nm):
			settled.append(nm)
	check(settled.is_empty(), "and settles none of the real stars beyond it: %s" % str(settled))

	ss.paused = false
	print("FAILS: %d" % fails)
	quit()
