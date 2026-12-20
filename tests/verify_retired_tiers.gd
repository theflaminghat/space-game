extends SceneTree

## A retired tier keeps working where it stands, and no more of it can be made.  A tier needs
## the research its building needs as well as its own.
##
## ── What was wrong ──
##
## Tier III of the Mine, Workshop, Research Lab, Observatory and Battery Bank opens with
## autonomous_factories, by which point a successor does the same job for less per tonne
## (verify_no_dominated_buildings).  They could not simply be taken out of the catalogue: a
## save holding a Mine III would load a building with no definition, which produces nothing.
## buildings.gd "build_levels" keeps them defined and marks them retired.
##
## And a generated tier was gated on its level's research alone.  Tier II of anything opened with
## precision_manufacturing, so an Orbital Power Grid II could be built before the research that
## opens the Orbital Power Grid.
##
## ── What is asserted ──
##
## RETIRED. With every research node and plenty of everything in hand, a retired tier cannot be
## built, a tier II cannot be upgraded into one, and the tier below it can still be built.  The
## build list hides it where none stand and shows it where some do.  One standing produces what
## its tier does.  The automation picker does not offer it.
##
## GATES. A tier II needs its building's own research as well as precision_manufacturing.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

func _listed(g: Node, planet: String, name: String) -> bool:
	g.current_planet = planet
	for e: Dictionary in g._get_catalog_for_display():
		if str(e["name"]) == name:
			return true
	return false

func _stock(g: Node, def: Dictionary, planet: String) -> void:
	for k: String in (def.get("cost", {}) as Dictionary):
		if k != "energy":
			g._add_stockpile(k, float(def["cost"][k]) * 4.0, planet)

func _run() -> void:
	seed(20261114)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(40): await process_frame
	var g: Node = current_scene
	var rt: Node = root.get_node("ResearchTree")

	# ── Gates: before any research is forced ──
	rt.force_unlock("precision_manufacturing")
	var grid2: Dictionary = g._find_building_def("Orbital Power Grid II")
	check(not rt.is_unlocked("megastructure_materials"), "the Grid's own research is not in hand")
	check(g._unmet_requirement(grid2) == "megastructure_materials",
		"so tier II of it still needs it, precision_manufacturing or not: %s" % g._unmet_requirement(grid2))
	check(g._unmet_requirement(g._find_building_def("Mine II")) == "",
		"while a tier II whose building needs nothing opens with precision_manufacturing")

	# ── Retired tiers, with everything researched ──
	for n in load("res://ResearchTreeData.gd").build():
		rt.force_unlock(str(n.id))
	rt.resources["energy"] = 1.0e30
	check(g._unmet_requirement(grid2) == "", "with the research in hand, tier II of the Grid opens")
	for base: String in ["Mine", "Workshop", "Research Lab", "Observatory", "Battery Bank"]:
		var two: String = base + " II"
		var three: String = base + " III"
		var d3: Dictionary = g._find_building_def(three)
		check(not d3.is_empty(), "%s is still defined" % three)
		_stock(g, d3, "earth")
		_stock(g, g._find_building_def(two), "earth")
		g.build_queue.clear()
		check(not g.try_build("earth", three), "%s cannot be built" % three)
		check(g.try_build("earth", two), "%s still can" % two)
		check(g._next_level_name(two) == "", "and %s is the top of the line: next is '%s'" % [two, g._next_level_name(two)])
		check(g._next_level_name(base) == two, "with %s still upgrading into %s" % [base, two])
		var roster: Array = g.planet_buildings["earth"]
		roster.erase(three)
		g.planet_buildings["earth"] = roster
		g._mark_prod_dirty("earth")
		check(not _listed(g, "earth", three), "%s is not on Earth's build list with none standing" % three)
		(g.planet_buildings["earth"] as Array).append(three)
		g._mark_prod_dirty("earth")
		check(_listed(g, "earth", three), "and is once one stands, so it can be run or demolished")
	g.build_queue.clear()

	# One standing still works: another Mine III on Earth mines what a Mine III mines.
	g.active_buildings.clear()
	g._prod_planet.clear()
	g._mark_prod_dirty()
	g._recompute_production_cache()
	var before: float = float(g.get("_bld_minerals"))
	(g.planet_buildings["earth"] as Array).append("Mine III")
	g._mark_prod_dirty("earth")
	g._recompute_production_cache()
	var rated: float = float((g._find_building_def("Mine III")["production"] as Dictionary)["minerals"])
	var gained: float = float(g.get("_bld_minerals")) - before
	check(absf(gained - rated) <= rated * 1e-6,
		"a Mine III standing on Earth mines its rating: %s of %s" % [gained, rated])

	# The automation picker offers what can be built and nothing else.
	var panel: Node = g.sidebar.automation_panel
	# The picker is a class and a level of it: the classes under their categories' headings, and
	# the levels the chosen class can still be built at.
	var classes: OptionButton = panel.get("_b_class") as OptionButton
	var levels: OptionButton = panel.get("_b_level") as OptionButton
	check(classes != null and levels != null, "the automation panel picks a building class and a level")
	if classes != null and levels != null:
		var names: Array = []
		var heads: Array = []
		var mine_at: int = -1
		for i in range(classes.item_count):
			if classes.is_item_separator(i):
				heads.append(classes.get_item_text(i))
				continue
			names.append(str(classes.get_item_metadata(i)))
			if str(classes.get_item_metadata(i)) == "Mine":
				mine_at = i
		check(heads.has("Power") and heads.has("Extraction"), "the classes are under category headings: %s" % str(heads))
		check(names.has("Mine") and not names.has("Mine II"), "a class is a building, not a tier of one")
		classes.select(mine_at)
		panel._fill_build_levels()
		var tiers: Array = []
		for i in range(levels.item_count):
			tiers.append(str(levels.get_item_metadata(i)))
		check(tiers == ["Mine", "Mine II"], "the Mine's levels are I and II and not the retired III: %s" % str(tiers))
		check(levels.get_item_text(1) == "II", "shown as numerals: %s" % levels.get_item_text(1))
		levels.select(1)
		var n0: int = panel._rules.size()
		panel._b_planet.select(panel.PLANETS.find("Earth"))
		panel._on_add_build()
		check(panel._rules.size() == n0 + 1 and str(panel._rules.back()["building"]) == "Mine II",
			"a rule is made for the tier chosen: %s" % str(panel._rules.back() if panel._rules.size() > n0 else {}))
		# A class with one level has nothing to choose.
		for i in range(classes.item_count):
			if not classes.is_item_separator(i):
				classes.select(i)
				panel._fill_build_levels()
				if levels.item_count == 1:
					break
		check(levels.item_count == 1 and levels.disabled, "a one-level class leaves the level picker shut: %d" % levels.item_count)

	print("FAILS: %d" % fails)
	quit()
