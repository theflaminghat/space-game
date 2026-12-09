extends SceneTree

## One orbital radiator, and a field that stands on the ground.
##
## There were three radiators: the Thermal Radiator (4 GW), the Orbital Radiator Array (4e14 W,
## three levels to 4.9e15) and the Radiator Swarm (2e21 W, to 2.45e22).  The Thermal Radiator is a
## field of panels on the ground, yet the catalogue offered it on the Sun, the gas giants and the
## belt.  And between the Array's top and the Swarm lay a gap of four hundred thousand times that
## nothing filled.  The Swarm is gone, and the Array climbs a ladder of its own instead.
##
## What has to hold:
##   the Radiator Swarm is nowhere: catalogue, unlocks, encyclopedia, sandbox, lanes, lane models,
##     and its model and the script that built it are deleted
##   the lane orders still run 0..n-1 once each, which Planet.infra_band_outer reads the edge off
##   the Thermal Radiator is offered only on a rocky world, and try_build refuses it anywhere else
##   the Array has five levels, all buildable: 100x the radiating of the level below for 3x the
##     bill, each cheaper per watt, gated on Stellar Power, the two shared tier nodes, then
##     Megastructure Materials and Megastructure Fabrication, each gate following the one below
##   it covers the swarm: a few at level IV per inner panel, a couple of dozen at V for a full ring
##   nothing else moved: the shared ladder is 3.5x on the shared nodes, a building with no
##     "build_levels" can build all three of its tiers, the Mine's third is still retired, and no
##     catalogue entry carries the authored ladder keys
##   the research panel and the encyclopedia name the Array levels a node opens
##   the lane draws every level of the Array, and a carrier bound for a level IV flies to it
##   a save with Radiator Swarms loads them as Array Vs: rosters, queue, switched-on counts and
##     rules, one for one, shedding at least the heat they did

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

const OLD: String = "Radiator Swarm"
const OLD_TIERS: Array = ["Radiator Swarm", "Radiator Swarm II", "Radiator Swarm III"]
## What each tier of the swarm shed, before it went.
const OLD_CAP: Array = [2.0e21, 7.0e21, 2.45e22]
const ARRAY: String = "Orbital Radiator Array"
const SUFFIXES: Array = ["", " II", " III", " IV", " V"]
const GATES: Array = ["", "precision_manufacturing", "autonomous_factories",
	"megastructure_materials", "megastructure_fabrication"]
const THERMAL: String = "Thermal Radiator"

func _run() -> void:
	seed(20261209)
	var gs: Node = root.get_node("GameSession")
	gs.should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(40): await process_frame
	var g: Node = current_scene
	var BD = load("res://buildings.gd")
	var UL = load("res://unlocks.gd")
	var P = load("res://planet.gd")
	var RT: Node = root.get_node("ResearchTree")

	# ── The swarm is gone ──
	var left: Array = []
	for b: Dictionary in BD.all():
		if str(b["name"]).begins_with(OLD):
			left.append(str(b["name"]))
	check(left.is_empty(), "no tier of the Radiator Swarm is in the catalogue: %s" % str(left))
	check(not UL.BUILDING_UNLOCK_REQUIREMENTS.has(OLD), "nor in the unlocks")
	check(not BD.DESCRIPTIONS.has(OLD), "nor in the encyclopedia")
	check(not load("res://sandbox_save.gd").PLANET_LOADOUT.has(OLD), "nor in the sandbox")
	var orders: Array = []
	for spec: Dictionary in P.INFRA_LANES:
		check(str(spec["type"]) != OLD, "nor in the lanes")
		orders.append(int(spec["order"]))
	check(not P.LANE_MODELS.has("rad_swarm"), "nor in the lane models")
	for f: String in ["res://models/orbital_radiator_swarm.glb", "res://models/orbital_radiator_swarm_albedo.png",
			"res://models/orbital_radiator_swarm_normal.png", "res://tools/radiator_swarm.py"]:
		check(not FileAccess.file_exists(f), "nor on disk: %s" % f)
	orders.sort()
	var want_orders: Array = []
	for i in range(P.INFRA_LANES.size()):
		want_orders.append(i)
	check(orders == want_orders, "the lanes run 0..%d once each: %s" % [P.INFRA_LANES.size() - 1, str(orders)])

	# ── The Thermal Radiator stands on ground ──
	for tier: String in BD.tiers(THERMAL):
		check((BD.find(tier).get("allowed_types", []) as Array) == ["rocky"],
			"%s is offered on rocky worlds only: %s" % [tier, str(BD.find(tier).get("allowed_types"))])
	RT.force_unlock("space_power_infrastructure")
	var td: Dictionary = g._find_building_def(THERMAL)
	for body: String in ["sun", "jupiter", "saturn", "asteroid_belt"]:
		check(not g._fits_body(td, body), "a Thermal Radiator cannot stand on %s" % body)
	for body: String in ["earth", "mars", "mercury"]:
		check(g._fits_body(td, body), "a Thermal Radiator can stand on %s" % body)
	var old_planet: String = g.current_planet
	for body: String in ["sun", "jupiter", "asteroid_belt"]:
		g.current_planet = body
		var listed := false
		for e: Dictionary in g._get_catalog_for_display():
			if str(e["name"]) == THERMAL:
				listed = true
		check(not listed, "the build list on %s does not offer it" % body)
	g.current_planet = old_planet

	# ── The Array's ladder ──
	var caps: Array = []
	var level1: Dictionary = BD.find(ARRAY)
	for i in range(SUFFIXES.size()):
		var nm: String = ARRAY + str(SUFFIXES[i])
		var d: Dictionary = BD.find(nm)
		check(not d.is_empty(), "%s exists" % nm)
		if d.is_empty():
			caps.append(0.0)
			continue
		check(int(d.get("level", 0)) == i + 1, "%s is level %d" % [nm, i + 1])
		check(bool(d.get("buildable", true)) and not bool(d.get("retired", false)),
			"%s can be built" % nm)
		check(str(d.get("level_research", "")) == str(GATES[i]),
			"%s needs %s: %s" % [nm, GATES[i], d.get("level_research", "")])
		var cap: float = float(d.get("radiator_capacity", 0.0))
		caps.append(cap)
		check(is_equal_approx(cap, 4.0e14 * pow(100.0, float(i))),
			"%s sheds %s" % [nm, Units.format_si(cap, "W")])
		var c1: Dictionary = level1.get("cost", {})
		var ci: Dictionary = d.get("cost", {})
		check(c1.keys() == ci.keys(), "%s is built from what level I is" % nm)
		for k: String in c1:
			check(is_equal_approx(float(ci.get(k, 0.0)), float(c1[k]) * pow(3.0, float(i))),
				"%s costs 3^%d of level I's %s" % [nm, i, k])
		if i > 0:
			var prev: Dictionary = BD.find(ARRAY + str(SUFFIXES[i - 1]))
			var per_w_prev: float = float((prev["cost"] as Dictionary)["Steel"]) / float(prev["radiator_capacity"])
			var per_w: float = float(ci["Steel"]) / cap
			check(per_w < per_w_prev, "%s is cheaper per watt than the level below" % nm)
	check(BD.find(ARRAY + " VI").is_empty(), "and there is no sixth")
	check(str(UL.BUILDING_UNLOCK_REQUIREMENTS.get(ARRAY, "")) == "stellar_energy_harvesting",
		"the Array opens with Stellar Power")
	# Each gate past the shared ones follows the gate below it, so the levels open in order.
	var fab: Object = RT.get_research_node("megastructure_fabrication")
	var mat: Object = RT.get_research_node("megastructure_materials")
	check(fab != null and mat != null, "both megastructure nodes exist")
	if fab != null and mat != null:
		check((fab.prerequisites as Array).has("megastructure_materials"),
			"Megastructure Fabrication follows Megastructure Materials")
		check((mat.prerequisites as Array).has("stellar_energy_harvesting"),
			"Megastructure Materials follows Stellar Power")

	# Locked and opened in order, through the same check try_build uses.
	for id: String in ["stellar_energy_harvesting", "precision_manufacturing", "autonomous_factories"]:
		RT.force_unlock(id)
	RT.reset_node("megastructure_fabrication")
	RT.reset_node("megastructure_materials")
	check(g._unmet_requirement(g._find_building_def(ARRAY + " III")) == "",
		"level III is open with the shared nodes")
	check(g._unmet_requirement(g._find_building_def(ARRAY + " IV")) == "megastructure_materials",
		"level IV waits for Megastructure Materials: %s" % g._unmet_requirement(g._find_building_def(ARRAY + " IV")))
	RT.force_unlock("megastructure_materials")
	check(g._unmet_requirement(g._find_building_def(ARRAY + " IV")) == "", "and opens with it")
	check(g._unmet_requirement(g._find_building_def(ARRAY + " V")) == "megastructure_fabrication",
		"level V waits for Megastructure Fabrication")
	RT.force_unlock("megastructure_fabrication")
	check(g._unmet_requirement(g._find_building_def(ARRAY + " V")) == "", "and opens with it")

	# ── It covers the swarm ──
	var lsun: float = root.get_node("SolarSystem").sun_luminosity_lsun(float(g.year))
	var panel_w: float = g.SWARM_SAT_POWER * g.SWARM_COLLECTORS_PER_PANEL * lsun
	var was_deployed: int = int(g.solar_satellites_deployed)
	g.solar_satellites_deployed = g._swarm_max()
	var ring_w: float = g._swarm_power()
	g.solar_satellites_deployed = was_deployed
	var per_panel: float = panel_w / float(caps[3])
	var per_ring: float = ring_w / float(caps[4])
	check(per_panel >= 1.0 and per_panel <= 10.0,
		"an inner swarm panel takes a handful at level IV: %.1f" % per_panel)
	check(per_ring >= 5.0 and per_ring <= 60.0,
		"a full ring takes a few dozen at level V: %.1f (ring %s)" % [per_ring, Units.format_si(ring_w, "W")])

	# ── Nothing else moved ──
	var grid2: Dictionary = BD.find("Orbital Power Grid II")
	check(is_equal_approx(float(grid2.get("beam_recv", 0.0)),
		float(BD.find("Orbital Power Grid").get("beam_recv", 0.0)) * BD.LEVEL_OUTPUT_MULT),
		"the shared ladder is still 3.5x")
	check(str(grid2.get("level_research", "")) == "precision_manufacturing", "on the shared node")
	check(bool(BD.find("Orbital Power Grid III").get("buildable", true)),
		"a building with no build_levels builds all three of its tiers")
	check(BD.find("Orbital Power Grid IV").is_empty(), "and has no fourth")
	check(not bool(BD.find("Mine III").get("buildable", true)), "the Mine's third tier is still retired")
	var carrying: Array = []
	for b: Dictionary in BD.all():
		for k: String in BD.LADDER_KEYS:
			if b.has(k):
				carrying.append("%s.%s" % [b["name"], k])
	check(carrying.is_empty(), "no catalogue entry carries an authored ladder key: %s" % str(carrying))

	# ── The panels say what a node opens ──
	check(BD.tiers_opened_by("megastructure_materials") == [ARRAY + " IV"],
		"Megastructure Materials opens Array IV: %s" % str(BD.tiers_opened_by("megastructure_materials")))
	check(BD.tiers_opened_by("megastructure_fabrication") == [ARRAY + " V"],
		"Megastructure Fabrication opens Array V: %s" % str(BD.tiers_opened_by("megastructure_fabrication")))
	check(BD.tiers_opened_by("precision_manufacturing").is_empty(),
		"a shared node lists no single building's level")
	var ui: Node = g.research_ui
	if ui != null and ui.has_method("_format_unlocks"):
		var txt: String = ui._format_unlocks(mat)
		check(txt.contains(ARRAY + " IV"), "the research panel's Megastructure Materials names Array IV")
		var pm_txt: String = ui._format_unlocks(RT.get_research_node("precision_manufacturing"))
		check(pm_txt.contains("the %s at 100× output" % ARRAY),
			"and precision_manufacturing says the Array's level II is 100x")
	else:
		check(false, "the research panel is there to ask")
	var W = load("res://wiki_data.gd")
	var page: String = W._research_page("megastructure_fabrication", g)
	check(page.contains("Unlocks level 5 of the"), "the encyclopedia's Megastructure Fabrication names level 5")

	# ── The lane draws every level ──
	var planets: Node = g.get_node("WorldRoot/Planets")
	var earth: Node = planets.get_node("earth")
	var roster: Array = g.planet_buildings.get("earth", [])
	for nm: String in [ARRAY, ARRAY, ARRAY + " IV", ARRAY + " IV", ARRAY + " V"]:
		roster.append(nm)
	g.planet_buildings["earth"] = roster
	g._mark_prod_dirty("earth")
	g._recompute_production_cache()
	var shown: int = -1
	for lane: Dictionary in earth._infra:
		if str(lane["type"]) == ARRAY:
			earth._infra_poll = 1.0
			earth._update_infra(0.0)
			shown = (lane["mm"] as MultiMesh).visible_instance_count
	check(shown == 5, "two at level I, two at IV and one at V: five drawn: %d" % shown)
	check(earth.infra_slot_world_pos(ARRAY + " IV", 0, 5).distance_to(earth.global_position) > 0.5 * earth.scale.x,
		"a carrier bound for a level IV flies to the Array's lane, not the planet's centre")

	# ── A save written with Radiator Swarms ──
	var path: String = "user://verify_radiator_ladder.json"
	g.planet_buildings["earth"] = (g.planet_buildings["earth"] as Array).filter(
		func(b: Variant) -> bool: return not str(b).begins_with(ARRAY))
	g.build_queue.clear()
	g.active_buildings.clear()
	check(g.save_game(path), "saved")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var pb: Dictionary = data["planet_buildings"]
	if not pb.has("sun") or not (pb["sun"] is Dictionary):
		pb["sun"] = {}
	(pb["sun"] as Dictionary)[OLD] = 2
	(pb["sun"] as Dictionary)[OLD + " II"] = 1
	(pb["sun"] as Dictionary)[OLD + " III"] = 3
	data["build_queue"] = {"sun": [{"building": OLD + " II", "work": 10.0, "progress": 2.0}]}
	# One of the threes is switched off; the others have no entry, so all of them are on.
	data["active_buildings"] = {"sun": {OLD + " III": 2}}
	data["automation_rules"] = [{"type": "build", "planet": "sun", "building": OLD,
		"target": 4, "enabled": true}]
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()
	g.load_game(path)
	for _i in range(3): await process_frame

	var sr: Array = g.planet_buildings.get("sun", [])
	check(sr.count(ARRAY + " V") == 6, "the six swarms are six Array Vs: %d" % sr.count(ARRAY + " V"))
	var stale: Array = []
	for pname: String in g.planet_buildings:
		for b in g.planet_buildings[pname]:
			if str(b).begins_with(OLD):
				stale.append("%s on %s" % [b, pname])
	check(stale.is_empty(), "no swarm is left standing anywhere: %s" % str(stale))
	var q: Array = g.build_queue.get("sun", [])
	check(q.size() == 1 and str((q[0] as Dictionary).get("building", "")) == ARRAY + " V",
		"the swarm under construction finishes as an Array V: %s" % str(q))
	check(g.active_count("sun", ARRAY + " V") == 5,
		"the one switched off stays off: %d of 6 on" % g.active_count("sun", ARRAY + " V"))
	var rule: Dictionary = (g._automation_rules[0] as Dictionary) if not g._automation_rules.is_empty() else {}
	check(str(rule.get("building", "")) == ARRAY + " V",
		"a rule keeping swarms keeps Array Vs: %s" % str(rule.get("building", "none")))
	var had: float = 2.0 * float(OLD_CAP[0]) + 1.0 * float(OLD_CAP[1]) + 2.0 * float(OLD_CAP[2])
	var has: float = float(caps[4]) * g.active_count("sun", ARRAY + " V")
	check(has >= had, "what is switched on sheds at least what it did: %s vs %s"
		% [Units.format_si(has, "W"), Units.format_si(had, "W")])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	print("FAILS: %d" % fails)
	quit()
