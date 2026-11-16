extends SceneTree

## Endings, catastrophes, defence, flights and the lightened Sun say and do what happened.
##
## ── What was wrong ──
##
## ENDING ACHIEVEMENTS. _collapse_ending names a recent catastrophe's ending "Impact", "Pandemic"
## or "Nuclear war", but _grant_ending_achievement matched only "Population collapse", so a real
## collapse after a catastrophe never granted Lucifer's Hammer, A Canticle for Leibowitz or The
## Last Man.  The tests that covered them called the grant with the generic name.
##
## NO TARGETS. _impact_targets kept a world that had gone, and once nothing in the system was left
## the impact trigger indexed an empty list; the console's `impact` went straight into it.
##
## GONE TARGETS. An interception was offered, and paid for by a standing order, against a
## projectile aimed at a colony the previous projectile had just destroyed.
##
## RAZING YEAR. A nuclear war rolled its death toll with the scheduled year but which buildings
## survive with the present one, so the same war reached late razed a different set.
##
## NOBODY THERE. A nuclear war or a plague that found nobody to reach still recorded itself as the
## last catastrophe, so a collapse in the colonies soon after ended as "Nuclear war".
##
## CARD DATES. An event card was dated with the year it was drawn, not the year of the event; in
## fast mode the queue drains a frame at a time while the clock runs on.
##
## NEVER. The Game wrappers for the fate dates did int() of INF for a star with no giant phase,
## which is the most negative int: "never" became the earliest year, and the encyclopedia printed
## the envelope ejecting in year -9.2e18.
##
## FLIGHT DRAW. Every flight to one star in one year shared one loss roll, so a colony ship and a
## recon probe sent together were lost together or not at all.
##
## SUN SIZE. A star lifted across 0.5 M☉ was drawn thirteen times smaller in one step, because the
## helium-dwarf fate used the giant branch's radius scale.  The Sun's lanes, children of the drawn
## star, followed it inward with no floor, into the swarm's shell and then almost to the surface.
##
## CONSOLE. `lineage Wolf 359` read the world as "Wolf" and the trait as "359".  `shkadov 1e200`
## stopped the star dead: (u/c)² overflowed in the integrator and the speed came out u/INF = 0.
##
## ── What is asserted ──
##
## ENDING ACHIEVEMENTS. A collapse soon after each catastrophe, ended through trigger_game_over
## with what _collapse_ending gives, grants that catastrophe's achievement and The Last Man.
##
## NO TARGETS. With Earth gone and no colony in the system there is nothing to strike; the impact
## changes nothing, records nothing, and the console says so instead of failing.
##
## GONE TARGETS. A second missile at a colony the first destroyed is neither offered nor paid
## for, under a defend-any order or none, in the system and between the stars.  A standing order
## does not fire for a world that has gone.
##
## RAZING YEAR. The same scheduled war reached in different years leaves the same buildings.
##
## NOBODY THERE. A war or plague with nobody to reach leaves no record and the ending stays a
## population collapse; one that lands is recorded.
##
## CARD DATES. A card shows its event's year.
##
## NEVER. At 0.4 M☉ the three dates are later than any year and the encyclopedia prints none.
##
## FLIGHT DRAW. A colony ship and a probe to the same star in the same year are rolled apart, and
## each is the same on asking again.
##
## SUN SIZE. The drawn star is continuous across 0.5 M☉ (and close across 0.08), and the Sun's
## lanes sit where they do around the pristine Sun at 0.9 and 0.4 M☉.
##
## CONSOLE. A multi-word star takes a splice and a request; `shkadov 1e200` drives the star to c.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

## Any announcement queued since `from` with this title.
func _announced(g: Node, from: int, title: String) -> bool:
	var list: Array = g._pending_event_notifications
	for i in range(from, list.size()):
		if str((list[i] as Dictionary).get("title", "")) == title:
			return true
	return false

func _colonise_planet(g: Node, body: String) -> void:
	if not g.colonized_planets.has(body):
		g.colonized_planets.append(body)
	g.world_pop[body] = 1.0e6
	g.planet_buildings[body] = ["Mine", "Colony Dome"]
	g.active_buildings[body] = {}
	g._mark_prod_dirty()

func _count(list: Array, what: String) -> int:
	var n: int = 0
	for b in list:
		if str(b) == what:
			n += 1
	return n

func _console(g: Node) -> Node:
	for nd in g.find_children("*", "CanvasLayer", true, false):
		if nd.get_script() != null and str(nd.get_script().resource_path).ends_with("DevConsole.gd"):
			return nd
	return null

func _run() -> void:
	seed(20261116)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var rt: Node = root.get_node("ResearchTree")
	var ss: Node = root.get_node("SolarSystem")
	var con: Node = _console(g)
	check(con != null, "the console is there")
	for n: ResearchNode in load("res://ResearchTreeData.gd").build():
		rt.force_unlock(str(n.id))
	g.year = 3000


	# ── Ending achievements ──
	for spec: Array in [["asteroid", "Impact", "lucifers_hammer"],
			["nuclear", "Nuclear war", "canticle"], ["pandemic", "Pandemic", ""]]:
		g.achievements_earned = {}
		g.game_over = false
		g._last_catastrophe = {"kind": spec[0], "year": g.year - 5}
		var ending: Array = g._collapse_ending()
		check(str(ending[0]) == str(spec[1]), "the ending is named %s: %s" % [spec[1], ending[0]])
		g.trigger_game_over(str(ending[0]), str(ending[1]))
		if str(spec[2]) != "":
			check(g.achievements_earned.has(spec[2]),
				"a collapse after %s grants %s: %s" % [spec[0], spec[2], str(g.achievements_earned.keys())])
		check(g.achievements_earned.has("last_man"),
			"and The Last Man: %s" % str(g.achievements_earned.keys()))
	g.game_over = false
	ss.paused = false
	g._last_catastrophe = {}
	g.achievements_earned = {}


	# ── Nobody there ──
	var earth_roster: Array = (g.planet_buildings.get("earth", []) as Array).duplicate()
	var earth_pop: float = float(g.world_pop.get("earth", 0.0))
	var colonies: Array = g.colonized_planets.duplicate()
	g.colonized_planets = []
	g.world_pop["earth"] = 0.0
	g._trigger_nuclear_war(g.year)
	check(g._last_catastrophe.is_empty(),
		"a war with nobody on Earth leaves no record: %s" % str(g._last_catastrophe))
	g._trigger_pandemic(g.year)
	check(g._last_catastrophe.is_empty(),
		"nor does a plague with nobody to reach: %s" % str(g._last_catastrophe))
	check(str(g._collapse_ending()[0]) == "Population collapse",
		"so a collapse soon after is a population collapse: %s" % str(g._collapse_ending()[0]))
	g.world_pop["earth"] = 1.0e9
	g._trigger_nuclear_war(g.year)
	check(str(g._last_catastrophe.get("kind", "")) == "nuclear",
		"a war that is fought is recorded: %s" % str(g._last_catastrophe))
	g._last_catastrophe = {}


	# ── Razing year ──
	var mines: Array = []
	for _i in range(200):
		mines.append("Mine")
	var kept: Array = []
	for now: int in [3000, 3007]:
		g.year = now
		g.world_pop["earth"] = 1.0e9
		g.planet_buildings["earth"] = mines.duplicate()
		g._trigger_nuclear_war(2990)
		kept.append(_count(g.planet_buildings["earth"], "Mine"))
	check(int(kept[0]) == int(kept[1]),
		"the war scheduled for 2990 razes the same whether reached in 3000 or 3007: %s" % str(kept))
	check(int(kept[0]) > 0 and int(kept[0]) < 200, "and razes some, not all: %s" % str(kept))
	g.year = 3000
	g.planet_buildings["earth"] = earth_roster
	g.world_pop["earth"] = earth_pop
	g.colonized_planets = colonies
	g._last_catastrophe = {}
	g._mark_prod_dirty()


	# ── Gone targets ──
	g.planet_buildings["earth"] = (g.planet_buildings.get("earth", []) as Array) + ["Orbital Laser"]
	g._mark_prod_dirty("earth")
	g._recompute_production_cache()
	check(g._has_orbital_laser(), "an array stands")
	var cost: float = g.sidebar.star_map.laser_energy(0.0)
	var any: String = g.sidebar.automation_panel.DEFEND_ANY
	_colonise_planet(g, "mars")
	g._automation_rules = [{"id": 1, "type": "defend", "planet": any,
		"asteroids": true, "weapons": true, "enabled": true}]
	rt.resources["energy"] = cost * 10.0
	var e0: float = float(rt.resources["energy"])
	var n0: int = g._pending_event_notifications.size()
	g.incoming_attacks = [
		{"source": "", "target": "mars", "kind": "missile", "end_year": float(g.year),
			"no_intercept": true},
		{"source": "", "target": "mars", "kind": "missile", "end_year": float(g.year)},
	]
	g._check_incoming_attacks()
	check(not g.colonized_planets.has("mars"), "the first missile destroys the Mars colony")
	check(absf(float(rt.resources["energy"]) - e0) < 1.0,
		"and the standing order pays for no shot at the second: %s of %s" % [
			str(rt.resources["energy"]), str(e0)])
	check(not _announced(g, n0, "Projectile destroyed"), "nor claims to have destroyed it")
	check(g._pending_threat.is_empty(), "nothing is raised")
	check(g.incoming_attacks.is_empty(), "and both are gone: %s" % str(g.incoming_attacks))
	check(not g._auto_defend("mars", "asteroid"),
		"a standing order does not fire for a world that has gone")
	check(absf(float(rt.resources["energy"]) - e0) < 1.0, "and charges nothing for it")

	# Between the stars, and with no order to answer for the player: no warning goes up.
	g._automation_rules = []
	var far: String = ""
	for s: Dictionary in g.sidebar.star_map.all_stars():
		var nm: String = str(s["name"])
		if not g._col_star_set.has(nm) and not g.star_factions.has(nm) and not g.is_cluster(nm) \
				and g._star_distance_ly(nm) > 2.0:
			far = nm
			break
	check(far != "", "a free star to settle")
	g.colonized_stars.append(far)
	g._col_star_set[far] = true
	g.world_pop[far] = 1.0e6
	g.incoming_attacks = [
		{"source": "", "target": far, "kind": "missile", "end_year": float(g.year),
			"no_intercept": true},
		{"source": "", "target": far, "kind": "berserker", "end_year": float(g.year)},
	]
	g._check_incoming_attacks()
	check(not g._col_star_set.has(far), "the first strike takes the colony at %s" % far)
	check(g._pending_threat.is_empty(),
		"and the second stops nothing to ask about it: %s" % str(g._pending_threat))
	if not g._pending_threat.is_empty():
		g._on_threat_accept()
	check(g.incoming_attacks.is_empty(), "both are resolved: %s" % str(g.incoming_attacks))
	# Earth itself, still there, is still defended: the guard is about gone worlds only.
	g.incoming_attacks = [{"source": "", "target": "earth", "kind": "missile",
		"end_year": float(g.year)}]
	g._check_incoming_attacks()
	check(not g._pending_threat.is_empty(), "a missile at Earth is still offered")
	g._on_threat_fire()
	check(g.incoming_attacks.is_empty(), "and shot down")
	ss.paused = false
	ss.ui_paused = false
	paused = false


	# ── No targets ──
	var held: Array = g.colonized_planets.duplicate()
	var roster_before: Array = (g.planet_buildings.get("earth", []) as Array).duplicate()
	g.colonized_planets = []
	g._disassembled["earth"] = true
	check(g._impact_targets().is_empty(), "Earth gone and nothing settled: nothing to strike: %s"
		% str(g._impact_targets()))
	g._trigger_asteroid_impact()
	check(g._last_catastrophe.is_empty(), "an impact with nowhere to land records nothing")
	check(g.planet_buildings.get("earth", []) == roster_before,
		"and plants no Biomass Burner on the world that has gone")
	g._raise_asteroid_threat()
	check(g._pending_threat.is_empty(), "no warning is raised")
	con._output.clear()
	con._run("impact")
	check(str(con._output.get_parsed_text()).contains("no inhabited world"),
		"the console says there is nothing to strike: %s" % str(con._output.get_parsed_text()))
	g._disassembled.erase("earth")
	g.colonized_planets = held
	check(not g._impact_targets().is_empty(), "with Earth back there is a target again")


	# ── Card dates ──
	g.year = 5_000_000
	g._show_event_card({"id": "x", "year": 1234, "title": "Dated", "desc": "", "category": "warning"})
	var vbox: Node = g._event_notif_vbox
	var card: Node = vbox.get_child(vbox.get_child_count() - 1)
	var labels: Array = card.find_children("*", "Label", true, false)
	check(not labels.is_empty() and str((labels[0] as Label).text) == "1234",
		"a card shows the year of its event, not the clock: %s" % (
			str((labels[0] as Label).text) if not labels.is_empty() else "no label"))
	card.queue_free()
	g.year = 3000


	# ── Never ──
	var WD = load("res://wiki_data.gd")
	check(WD._mechanics_page("sol", g).contains("ejects its envelope"),
		"a pristine Sun has a nebula year in the encyclopedia")
	ss.set_star_mass(0.4)
	check(not ss.sun_fate_dates_known(), "0.4 M☉ has no giant phase")
	check(g.sun_nebula_year() > 1000000000000000000 and g.sun_red_giant_year() > 1000000000000000000
			and g.sun_warning_year() > 1000000000000000000,
		"and its dates are later than any year: %d %d %d" % [
			g.sun_red_giant_year(), g.sun_warning_year(), g.sun_nebula_year()])
	check(not (g.year >= g.sun_nebula_year()), "so the year is never past the nebula")
	var page: String = WD._mechanics_page("sol", g)
	check(not page.contains("ejects its envelope") and page.contains("never ejects"),
		"the encyclopedia prints no year for it")
	ss.reset_star()


	# ── Flight draw ──
	var differ: int = 0
	var steady: bool = true
	for i in range(400):
		var nm: String = "Sample%d" % i
		var ship: bool = g._flight_survives(250.0, 4.0, nm, 2100, "colony")
		var probe: bool = g._flight_survives(250.0, 4.0, nm, 2100, "probe")
		if ship != probe:
			differ += 1
		if g._flight_survives(250.0, 4.0, nm, 2100, "probe") != probe:
			steady = false
	check(differ > 60, "a colony ship and a probe to one star in one year are rolled apart: %d of 400 differ" % differ)
	check(steady, "and each gives the same answer when asked again")


	# ── Sun size ──
	var SMod = load("res://star_model.gd")
	var age: float = ss.stellar_age()
	var above: float = float(SMod.appearance_at(age, 0.5001)["visual_mult"])
	var below: float = float(SMod.appearance_at(age, 0.4999)["visual_mult"])
	check(absf(below / above - 1.0) < 0.01,
		"the drawn star is continuous across 0.5 M☉: %s vs %s" % [str(above), str(below)])
	var lit: float = float(SMod.appearance_at(age, 0.0801)["visual_mult"])
	var dark: float = float(SMod.appearance_at(age, 0.0799)["visual_mult"])
	check(dark / lit > 0.5 and dark / lit < 2.0,
		"and close across the fusion floor: %s vs %s" % [str(lit), str(dark)])
	var sun: Node3D = g.get_node("WorldRoot/Planets/sun")
	sun._create_infra_lanes()
	ss.reset_star()
	sun._update_sun_appearance(g.year)
	var pristine: float = sun.infra_slot_world_pos("Orbital Laser", 0, 1).distance_to(sun.global_position)
	for m: float in [0.9, 0.4]:
		ss.set_star_mass(m)
		sun._update_sun_appearance(g.year)
		var d: float = sun.infra_slot_world_pos("Orbital Laser", 0, 1).distance_to(sun.global_position)
		check(absf(d / pristine - 1.0) < 0.001,
			"at %.1f M☉ the Sun's lanes stay where they were: %.3f vs %.3f" % [m, d, pristine])
	ss.reset_star()
	sun._update_sun_appearance(g.year)


	# ── Console ──
	var SD = load("res://stock_data.gd")
	var tid: String = str(SD.trait_ids()[0])
	g._world_stock["Wolf 359"] = SD.baseline()
	# Living people as well as the record: a splice needs a population to work on.
	g.world_pop["Wolf 359"] = 1.0e6
	con._output.clear()
	con._run("lineage Wolf 359 " + tid)
	check(str((g._world_stock["Wolf 359"] as Dictionary).get("splice", "")) == tid,
		"a splice reaches Wolf 359: %s" % str(con._output.get_parsed_text()))
	con._output.clear()
	con._run("lineage Wolf 359")
	var said: String = str(con._output.get_parsed_text())
	check(not said.contains("lives at Wolf.") and said.contains("Wolf 359"),
		"a request is for Wolf 359, not Wolf: %s" % said)
	g._world_stock.erase("Wolf 359")
	g.world_pop.erase("Wolf 359")

	var c: float = SMod.LIGHT_SPEED_MS
	var cov0: float = float(ss.star_mirror_coverage)
	var dir0: Vector3 = ss.star_thrust_dir
	var drift0: Vector3 = ss.star_drift_ly
	var dist0: float = float(ss.star_drift_dist_ly)
	ss.set_star_mirror_coverage(1.0)
	ss.star_thrust_dir = Vector3(1.0, 0.0, 0.0)
	ss.star_velocity_ms = 0.0
	con._run("shkadov 1e200")
	ss.advance_star_thrust(1.0)
	check(float(ss.star_velocity_ms) > 0.99 * c,
		"shkadov 1e200 drives the star to c: %s m/s" % str(ss.star_velocity_ms))
	ss.star_velocity_ms = 0.0
	ss.star_thrust_mult = 1.0
	ss.star_thrust_dir = dir0
	ss.star_drift_ly = drift0
	ss.star_drift_dist_ly = dist0
	ss.set_star_mirror_coverage(cov0)

	print("FAILS: %d" % fails)
	quit()
