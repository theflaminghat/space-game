extends SceneTree

## Stars, neighbours and the front keep their places once Sol has moved and colonies come and go.
##
## ── What was wrong ──
##
## LOOKUP. _star_lookup knew a home-field or newborn star only while all_stars() held it, and that
## list is cut around where Sol is now.  After a long drift a colony at such a star read as being
## at the origin — no distance, instant trades, no allegiance drift.  A cluster in a tile the patch
## had evicted read the same way, and a probe landing there founded a star colony at the origin.
##
## CROWDED. _seed_star_factions settled every star it drew until it had found `total` polities,
## and a star in a polity already found joined it.  The home cell spans about ten polity cells, so
## Crowded turned thousands of the 6 060 catalogue stars alien.
##
## UNREGISTERED CIVILISATIONS. A chunk star the generator gave a civilisation was registered only
## once it entered the resolved sky.  The swarm targeted and colonised such stars, which then
## became ours and theirs at once; _seed_generated_factions never checked our colonies.
##
## FRONT. Our regions grew and seeded into cells the rival front held, and claimed_after cut the
## front's share down to the room our share left, so a cell it held at 0.95 fell to nothing.
##
## RESETTLED. _colonize_star kept a star's old loyalty, secession and news.  A resettled seceder
## began in open secession and could never secede again.
##
## POLITY IDS. A seceding colony took serial _factions.size() + 1 and an alien splinter took
## _factions.size(), so the next splinter after a secession in the same cell got the same id and
## overwrote the seceded colony's polity.
##
## FROM WHERE SOL IS. Earth and every in-system world were placed in the origin's tile on the
## galaxy map.  The detailed radius was measured from the origin.  The swarm's cheap rejection of
## the resolved sky assumed every catalogue star lay within the telescopes' range of Sol, which
## the real catalogue does not: a colony beside Deneb never weighed Deneb.
##
## CREWED ARRIVALS. A crewed Colony Ship landing in a cluster started a self-replicating lineage
## and was announced as a probe.  An interstellar Colony Ship read its founders off the standing
## order on arrival rather than taking the ones it left with.
##
## ── What is asserted ──
##
## LOOKUP. After an 8 000 ly drift, a colony at a home-field star near the cell's wall keeps its
## position and its distance from Sol, and a cluster in the evicted home tile is still a cluster
## at its own position.
##
## CROWDED. Crowded seeds at most ten inhabited systems, one per polity, with the hostile count
## kept; Standard seeds six.
##
## UNREGISTERED CIVILISATIONS. A civilisation star outside the resolved sky is refused by
## _consider_target and registered; a colony ship arriving at another finds it inhabited and
## founds nothing; a civilisation star we already hold is not registered by
## _seed_generated_factions, while one beside it is.
##
## FRONT. A region in a cell the front holds at 0.95 grows to no more than 5 %; a full region does
## not cut the front's share when the front next advances; and a full region does not seed any
## neighbour the front denies.
##
## RESETTLED. A seceded colony, cleared by our missiles and resettled by a colony ship, starts with
## no loyalty record, no secession and no news, and secedes again when it goes.
##
## POLITY IDS. An alien splinter founded after a secession, in the same cell, gets an id of its
## own and leaves the seceded colony's polity as it was.  A save without the counter starts it
## past every serial in use.
##
## FROM WHERE SOL IS. After the drift Sol's own tile shows Earth's presence and counts it in the
## galaxy map's sidebar; a star near Sol in a taken region is still a target.  A colony beside
## Deneb sends to Deneb.
##
## CREWED ARRIVALS. A crewed ship landing in a cluster founds the foothold, no lineage, and says
## a colony ship landed.  An interstellar Colony Ship launched with Minimal founders founds a
## Minimal colony though the order was changed to Broad during the flight.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

## Any announcement queued since `from` whose title is `title` and whose text contains `part`.
func _announced(g: Node, from: int, title: String, part: String = "") -> bool:
	var list: Array = g._pending_event_notifications
	for i in range(from, list.size()):
		var e: Dictionary = list[i]
		if str(e.get("title", "")) == title and (part == "" or str(e.get("desc", "")).contains(part)):
			return true
	return false

## Catalogued stars between `lo` and `hi` ly out that nobody lives at.
func _free_stars(g: Node, sm, lo: float, hi: float, n: int) -> Array:
	var out: Array = []
	for s: Dictionary in sm.all_stars():
		var nm: String = str(s["name"])
		if g.star_factions.has(nm) or g._col_star_set.has(nm) or g.is_cluster(nm) \
				or g.star_polity.has(nm) or bool(s.get("civ", false)):
			continue
		var d: float = g._star_distance_ly(nm)
		if d > lo and d < hi:
			out.append(nm)
		if out.size() >= n:
			break
	return out

## A colony ship arriving at `target` this year.
func _arrive(g: Node, target: String, vn: bool = false) -> void:
	g.interstellar_missions.append({
		"target": target, "vn": vn, "lost": false,
		"start_year": float(g.year) - 10.0, "end_year": float(g.year),
		"speed_c": 0.5, "gamma": 1.2, "accel_time_frac": 0.5, "accel_dist_frac": 0.5,
	})
	g._check_interstellar_arrivals()

func _run() -> void:
	seed(20261116)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var rt: Node = root.get_node("ResearchTree")
	var ss: Node = root.get_node("SolarSystem")
	var SM = load("res://StarMapPanel.gd")
	var SC = load("res://star_chunks.gd")
	var P = load("res://polities.gd")
	var FD = load("res://vn_front.gd")
	for n: ResearchNode in load("res://ResearchTreeData.gd").build():
		rt.force_unlock(str(n.id))
	rt.resources["energy"] = 1.0e30
	var gx: Vector3 = SM.galactic_basis()[0]
	var gy: Vector3 = SM.galactic_basis()[1]
	var home_t: Vector2i = SM.tile_of(Vector3.ZERO)
	check(g.front_active(), "this run has a front")

	# ── Crowded seeds one home system per polity ──
	g.setup_neighbours_total = 10
	g.setup_neighbours_hostile = 7
	g._seed_star_factions()
	var crowded_pols := {}
	var crowded_hostile := {}
	for star: String in g.star_factions:
		var pid: String = str(g.star_polity.get(star, ""))
		crowded_pols[pid] = true
		if str(g.star_factions[star]) == "aggressive":
			crowded_hostile[pid] = true
	print("Crowded: %d inhabited systems in %d polities, %d hostile" % [
		g.star_factions.size(), crowded_pols.size(), crowded_hostile.size()])
	check(g.star_factions.size() <= 10,
		"Crowded seeds at most ten systems, not thousands: %d" % g.star_factions.size())
	check(g.star_factions.size() == crowded_pols.size(),
		"one home system per polity: %d systems, %d polities" % [
			g.star_factions.size(), crowded_pols.size()])
	check(crowded_hostile.size() == mini(7, crowded_pols.size()),
		"the hostile count is kept: %d" % crowded_hostile.size())
	g.setup_neighbours_total = 6
	g.setup_neighbours_hostile = 3
	g._seed_star_factions()
	check(g.star_factions.size() == 6, "Standard seeds six: %d" % g.star_factions.size())

	# ── A colony beside Deneb sends to Deneb ──
	var deneb: Dictionary = g._star_lookup("Deneb")
	check(not deneb.is_empty() and not g.star_factions.has("Deneb"), "Deneb is there and free")
	var by_deneb: Vector3 = (deneb["pos"] as Vector3) + gx * 1.0
	var local_n: int = 0
	for s: Dictionary in SC.stars_near(by_deneb, g.VN_SURVEY_LY, g.galaxy_seed, float(g.year)):
		if not SM.in_sol_cell(s["pos"], (s["pos"] as Vector3).length()):
			local_n += 1
	print("stars in the survey beside Deneb: %d" % local_n)
	var picks: Array = g._nearest_uncolonised(by_deneb, 2, INF)
	check(picks.size() > 0 and str(picks[0]) == "Deneb",
		"a colony a light-year from Deneb sends to it first: %s" % str(picks))

	# ── Civilisations the generator placed count before Sol is near them ──
	var civs: Array = []
	for s: Dictionary in SC.stars_near(gy * 1500.0, 500.0, g.galaxy_seed, float(g.year)):
		var p: Vector3 = s["pos"]
		if bool(s.get("civ", false)) and not SM.in_sol_cell(p, p.length()) \
				and not g.star_factions.has(str(s["name"])):
			civs.append(s)
	check(civs.size() >= 2, "there are unregistered civilisation stars to work with: %d" % civs.size())
	if civs.size() >= 2:
		var c2: Dictionary = civs[0]
		var c2n: String = str(c2["name"])
		var c2p: Vector3 = c2["pos"]
		var cand: Array = []
		var kept: bool = g._consider_target(cand, c2, c2p, c2p.distance_to(gy * 1500.0), 2,
			{}, {}, false)
		check(not kept, "the swarm does not target a civilisation it has not registered yet")
		check(g.star_factions.has(c2n), "and it is registered now")
		var c3n: String = str((civs[1] as Dictionary)["name"])
		var at: int = g._pending_event_notifications.size()
		_arrive(g, c3n)
		check(not g._col_star_set.has(c3n), "a colony ship arriving at one founds nothing")
		check(g.star_factions.has(c3n), "the system is registered on arrival")
		check(_announced(g, at, "First contact at %s" % c3n), "and it is first contact")

	# ── An interstellar Colony Ship takes the founders it left with ──
	var near: Array = _free_stars(g, SM, 4.0, 60.0, 12)
	check(near.size() >= 6, "there are near free stars: %d" % near.size())
	check(g.set_colony_stock("minimal", []) == "", "the order is Minimal")
	var ship_to: String = str(near[0])
	g._on_colonize_requested(ship_to, 1.5, 9.81)
	var ship: Dictionary = {}
	for m: Dictionary in g.interstellar_missions:
		if str(m.get("target", "")) == ship_to:
			ship = m
	check(not ship.is_empty(), "the colony ship launched")
	if not ship.is_empty():
		check(str((ship.get("stock", {}) as Dictionary).get("founders", "")) == "minimal",
			"it carries its founders on the launch record")
		ship["lost"] = false
		ship["end_year"] = float(g.year)
		check(g.set_colony_stock("broad", []) == "", "the order is changed to Broad in flight")
		g._check_interstellar_arrivals()
		check(g._col_star_set.has(ship_to), "the ship founds its colony")
		check(str(g.stock_of(ship_to).get("founders", "")) == "minimal",
			"with the Minimal founders it left with: %s" % str(g.stock_of(ship_to).get("founders", "")))
		check(absf(float(g.world_pop.get(ship_to, 0.0)) - 1.0e5) < 1.0,
			"a hundred thousand of them: %s" % str(g.world_pop.get(ship_to, 0.0)))
	g.set_colony_stock("standard", [])

	# ── A crewed ship in a cluster is a foothold, not a lineage ──
	var crewed_cl: String = "Cluster %d:%d-002" % [home_t.x, home_t.y]
	check(g.is_cluster(crewed_cl), "%s is a cluster" % crewed_cl)
	var at_cl: int = g._pending_event_notifications.size()
	_arrive(g, crewed_cl)
	check(g.cluster_colonized.has(crewed_cl), "the colony ship founds the foothold")
	check(not g._vn_seeds.has(crewed_cl) and not g._vn_pending.has(crewed_cl),
		"and no self-replicating lineage")
	check(_announced(g, at_cl, "Foothold in %s" % crewed_cl, "colony ship"),
		"the card says a colony ship landed")

	# ── A resettled seceder starts again, and can go again ──
	var sec: String = str(near[2])
	g._colonize_star(sec)
	g.world_pop[sec] = 1.0e6
	g.colony_loyalty[sec] = 0.0
	g._secede_colony(sec)
	check(g._seceded.has(sec) and not g._col_star_set.has(sec), "the colony secedes")
	g.interstellar_attacks.append({"target": sec, "kind": "missile",
		"start_year": float(g.year) - 1.0, "end_year": float(g.year)})
	g._check_interstellar_attacks()
	check(not g.star_factions.has(sec), "our missiles clear it")
	_arrive(g, sec)
	check(g._col_star_set.has(sec), "a colony ship resettles it")
	check(not g.colony_loyalty.has(sec) or float(g.colony_loyalty[sec]) >= 0.99,
		"with no loyalty carried over: %s" % str(g.colony_loyalty.get(sec, "none")))
	check(not g._seceded.has(sec), "no secession on record")
	check(not str(g.colony_report(sec).get("text", "")).contains("secession"),
		"and no news of one: '%s'" % str(g.colony_report(sec).get("text", "")))
	g._secede_colony(sec)
	check(not g._col_star_set.has(sec), "it can secede again")

	# ── Polity ids: a splinter after a secession gets its own ──
	# The seceder is the only source, and its government is made too big to hold together, so
	# the system it founds next is a splinter in its own neighbourhood.
	var pid1: String = str(g.star_polity.get(sec, ""))
	check(pid1 != "" and g._factions.has(pid1), "the seceded colony is a polity")
	var name1: String = str((g._factions.get(pid1, {}) as Dictionary).get("name", ""))
	var keep_factions: Dictionary = g.star_factions.duplicate()
	var keep_polity: Dictionary = g.star_polity.duplicate()
	for i in range(g.POLITY_SPLIT_SYSTEMS):
		g.star_polity["held_%d" % i] = pid1
	var before_polity: Dictionary = g.star_polity.duplicate()
	# Where it lands is the nearest of a random sample, and Sol sits on a corner of the faction
	# grid, so a near seceder's cell holds only part of the home field.  The spread's rolls are
	# keyed by the year, so the year is stepped until one lands in the seceder's own cell — the
	# case this checks — rather than relying on whichever sample one year happens to draw.
	var year0 = g.year
	var tgt: String = ""
	var same_cell: bool = false
	for attempt in range(64):
		g.year = year0 + attempt
		g.star_factions = {sec: "peaceful"}
		g.star_polity = before_polity.duplicate()
		g._spread_aliens(1.0 / g.ALIEN_SPREAD_RATE)
		tgt = ""
		for star: String in g.star_polity:
			if not before_polity.has(star):
				tgt = star
		same_cell = tgt != "" and P._cell(g._star_pos(tgt), P.FACTION_CELL_LY) \
			== P._cell(g._star_pos(sec), P.FACTION_CELL_LY)
		if same_cell:
			break
	g.year = year0
	check(tgt != "", "the overgrown government founds a system")
	if tgt != "":
		print("the splinter at %s is in the seceder's cell: %s" % [tgt, same_cell])
		check(same_cell, "the test needs the splinter in the seceder's own cell")
		check(str(g.star_polity[tgt]) != pid1,
			"it is a polity of its own: %s" % str(g.star_polity[tgt]))
		check(str((g._factions.get(pid1, {}) as Dictionary).get("name", "")) == name1,
			"and the seceded colony's polity is untouched: '%s'" % name1)
	g.star_factions = keep_factions
	g.star_polity = keep_polity
	g._polity_serial = -1
	var serial: int = g._next_polity_serial()
	var clash: bool = false
	for fid: String in g._factions:
		if fid.ends_with("_s%d" % serial):
			clash = true
	check(not clash, "a save without the counter starts it past every serial in use: %d" % serial)

	# ── The front holds what it reached first, both ways ──
	g._regions = {}
	var home_id: String = g._region_id(Vector3.ZERO)
	g.front_cells[home_id] = 0.95
	var reg: Dictionary = g._get_region(home_id)
	reg["colonized"] = 1.0
	reg["pop"] = g.COLONY_SEED_POP
	g._region_last_year = float(g.year) - 3.0e5
	g._update_regions()
	var able: float = float(reg["colonizable"])
	check(float(reg["colonized"]) <= 0.05 * able + 1.0,
		"our region grows into no more than the front left: %s of %s" % [
			str(reg["colonized"]), str(able)])
	reg["colonized"] = able                  # as an older run could have it
	for _i in range(int(ceil(float(g.front_cells.size()) / float(g.FRONT_PER_TICK))) + 2):
		g._advance_front(1000.0)
	check(g.front_share(home_id) >= 0.95,
		"the front keeps the share it held: %s" % str(g.front_share(home_id)))
	check(FD.claimed_after(0.95, 0.0, 1.0e5) >= 0.95, "claimed_after gives nothing back")
	var parts: PackedStringArray = home_id.split(",")
	for d: Vector2i in g.HEX_DIRS:
		g.front_cells["%d,%d" % [int(parts[0]) + d.x, int(parts[1]) + d.y]] = 0.9
	g.front_cells[home_id] = 0.0
	g._region_last_year = float(g.year) - 1.0e6
	g._update_regions()
	var seeded: int = 0
	for d: Vector2i in g.HEX_DIRS:
		var nid: String = "%d,%d" % [int(parts[0]) + d.x, int(parts[1]) + d.y]
		if float((g._regions.get(nid, {}) as Dictionary).get("colonized", 0.0)) > 0.0:
			seeded += 1
	check(seeded == 0, "a full region seeds no neighbour the front denies: %d" % seeded)
	g._regions = {}

	# ── After a long drift ──
	var field: String = ""
	var field_pos: Vector3 = Vector3.ZERO
	for s: Dictionary in SM.all_stars_full():
		var p: Vector3 = s["pos"]
		# Out towards the home cell's wall, wherever that is for this galaxy.
		if SM._home_field.has(s) and p.length() > 0.6 * SM.sol_cell_reach_ly() \
				and not g.star_factions.has(str(s["name"])):
			field = str(s["name"])
			field_pos = p
			break
	check(field != "", "found a home-field star towards the cell's wall: %.0f ly" % field_pos.length())
	g._colonize_star(field)
	var cl_name: String = "Cluster %d:%d-001" % [home_t.x, home_t.y]
	var cl_pos: Vector3 = g._star_pos(cl_name)
	check(g.is_cluster(cl_name) and cl_pos != Vector3.ZERO, "a cluster in the home tile")
	var drift: Vector3 = gy * 8000.0
	ss.star_drift_ly = drift
	SM.set_sky_frame(drift, float(g.year))
	SM.set_cluster_origin(drift)
	var in_cat: bool = false
	for s: Dictionary in SM.all_stars():
		if str(s["name"]) == field:
			in_cat = true
	check(not in_cat, "the drift has carried the field star out of the resolved sky")
	check(g._star_pos(field).distance_to(field_pos) < 1.0e-3,
		"the colony keeps its position: %s" % str(g._star_pos(field)))
	check(absf(g._star_distance_ly(field) - field_pos.distance_to(drift)) < 1.0,
		"and its distance from Sol: %s ly" % str(g._star_distance_ly(field)))
	check(not SM.loaded_tiles().has(home_t), "the home tile has been evicted")
	check(g.is_cluster(cl_name), "a cluster in the evicted tile is still a cluster")
	check(g._star_pos(cl_name).distance_to(cl_pos) < 1.0e-3,
		"at its own position: %s" % str(g._star_pos(cl_name)))

	# Earth is where Sol is.
	var sol_id: String = g._region_id(drift)
	check(sol_id != g._region_id(Vector3.ZERO), "Sol has changed tiles")
	g._tile_presence.clear()
	g._refresh_tile_presence()
	check(float(g._tile_presence.get(sol_id, 0.0)) >= 0.35,
		"Sol's tile shows Earth's presence: %s" % str(g._tile_presence.get(sol_id, 0.0)))
	check(int(g.galaxy_region_info(sol_id)["detailed_colonies"]) >= 1,
		"and the sidebar counts Earth there")

	# The detailed radius is about Sol now.
	var by_sol: Dictionary = {}
	for s: Dictionary in SM.all_stars():
		var p: Vector3 = s["pos"]
		var nm: String = str(s["name"])
		if p.distance_to(drift) < 100.0 and p.distance_to(drift) > 1.0 \
				and not bool(s.get("civ", false)) and not g.star_factions.has(nm) \
				and not g._col_star_set.has(nm):
			by_sol = s
			break
	check(not by_sol.is_empty(), "a free star near Sol after the drift")
	if not by_sol.is_empty():
		var bp: Vector3 = by_sol["pos"]
		check(not g.front_denies_pos(bp), "outside the front")
		g._region_colonize(bp)
		check(g._region_taken(bp), "its region is taken")
		var cand2: Array = []
		check(g._consider_target(cand2, by_sol, bp, bp.distance_to(drift), 2, {}, {}, false),
			"a star %d ly from Sol is still a world worth a probe" % int(bp.distance_to(drift)))
		g._regions = {}

	# A civilisation star we already hold stays ours; the one beside it is registered.  The
	# telescopes are given a reach of their own first: the floor is the home cell's reach, and at
	# a couple of hundred light-years the sky around a drifted Sol holds less than one
	# civilisation on average.
	SM.set_observation_range(450.0)
	SM.set_sky_frame(drift, float(g.year))
	var civ_here: Array = []
	for s: Dictionary in SM.all_stars():
		if bool(s.get("civ", false)) and not g.star_factions.has(str(s["name"])) \
				and not g.star_polity.has(str(s["name"])):
			civ_here.append(str(s["name"]))
	check(civ_here.size() >= 2, "unregistered civilisation stars near Sol: %d" % civ_here.size())
	if civ_here.size() >= 2:
		g._colonize_star(str(civ_here[0]))
		g._seed_generated_factions()
		check(not g.star_factions.has(str(civ_here[0])),
			"a civilisation star we hold is not handed to them")
		check(g.star_factions.has(str(civ_here[1])), "one we do not is registered")

	ss.star_drift_ly = Vector3.ZERO
	SM.set_sky_frame(Vector3.ZERO, float(g.year))
	SM.set_cluster_origin(Vector3.ZERO)
	ss.reset_star()
	print("FAILS: ", fails)
	quit()
