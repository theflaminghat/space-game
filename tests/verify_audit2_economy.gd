extends SceneTree

## The economy's panels set what they show, and the simulation does what they say.
##
## ── What was wrong ──
##
## PRODUCTION RATES. A job's slider and typed field stopped at 1e12 g/day, but the 1945 wheat line
## alone is 3.6e12 and Earth eats 4.6e12.  Nudging the wheat slider one tick set it to 8.9e11;
## typing "3.6T" gave 1e12; typing past the end of a slider already there changed nothing while the
## field went on showing the typed figure.  Any typed figure came back rounded to a slider step.
##
## KEEP LIMITS. A limit set on a moon's Inventory tab was stored under the moon's id but enforced on
## its planet's stores, which are the moon's: "Keep 10 g" of water on Luna held Earth's water to
## 10 g while Earth's tab said "Keep all", and the limit outlived Luna.
##
## BROWNOUT READOUTS. The Extraction header, the Inventory rows and the Info tab's compute ignored a
## brownout: Earth with no power showed its mines turning 6e10 g/day while nothing was dug.
##
## MATCH CRUST. The Extraction tab's reset said so before letting go of the world, so Game's push
## found the same world bound and rebuilt nothing.  While paused the sliders kept the old
## allocation, and the next drag was saved under "" with Earth left on abundance.  Switching to the
## tab never refreshed it, and the throttled refresh does not run while paused.
##
## SWARM ROOM. build_room said a Swarm Collector Array had unlimited room, so its Build buttons
## stayed live on a full swarm while try_build refused every press.
##
## LINK FUEL. The power offered to the link counted the fuel-burning plants off-world at their
## supply as of the last rebuild, which can be many ticks old: 24 dry reactors on Venus were offered
## as running, and fuel delivered since a rebuild was never offered at all.
##
## AUTOMATION. A fast-mode frame that crossed a year ran the standing orders twice, once from the
## year hook and once from the frame's own game-day pass: two launches where one was meant.
##
## RECIPES. Three recipes turned real compounds into the abstract Matter pool with nothing behind
## it, and Reversible Microchip Fabrication made 16 g of chips out of 7 g of wafer.
##
## TIERS. The research tree's tiers came from a breadth-first walk that settled each node at its
## first parent, so about half the tree read a tier too low in the encyclopedia.
##
## DISPLAY. The Info tab's composition only rebuilt when a twentieth of a percent of the body had
## gone, so a deposit being mined out read what it held when the tab opened.  The Production tab was
## titled "Earth Moon 0" on Luna.  Every moon's lineage was "selenian".
##
## ── What is asserted ──
##
## PRODUCTION RATES. The wheat row's slider sits at 3.6e12, and one tick down is one step from it.
## A typed "3.6T" is the job's rate exactly, and reaches Game; a typed 5e22 is kept and widens the
## slider, and the field reads back what it stores.  The new-job form adds at the typed rate.
##
## KEEP LIMITS. A limit set on Luna is Earth's limit, shown on both tabs, and clearing it on Earth's
## tab clears it.  A save with a limit under the moon's id folds it onto Earth, the lower winning.
##
## BROWNOUT READOUTS. In a brownout, and out of one, the Extraction header and the Inventory rows
## equal what a day's mining lands; the Info tab's compute is zero with the grid down.
##
## MATCH CRUST. With the game paused, the reset clears the allocation and the page rebuilds from the
## crust at once; the next drag is stored for Earth; nothing can store an allocation under "".
## Switching back to the tab while paused shows the current mine rate.
##
## SWARM ROOM. A full swarm leaves no room in the catalogue and try_build agrees; three slots free
## are three arrays' room.
##
## LINK FUEL. After the fuel pass, with Venus dry and then fed, the off-world power offered is what
## a full rebuild from the same supply says it is.
##
## AUTOMATION. One fast frame crossing a year starts one launch.
##
## RECIPES. No recipe outputs a pool; none outside agriculture makes more grams than it eats.
##
## TIERS. Every node's tier is one more than its deepest prerequisite's.
##
## DISPLAY. The Info tab's crust masses follow mining while it stays open; the Production tab says
## Luna; the named moons' lineages have their own epithets.  The Build panel's own button patching
## for the swarm is display-only and not driven here.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

func _held_at(g: Node, key: String) -> float:
	var t: float = 0.0
	for k: String in (g.compound_inventory.get(key, {}) as Dictionary):
		t += float(g.compound_inventory[key][k])
	return t

func _near(a: float, b: float, rel: float = 1.0e-9) -> bool:
	return absf(a - b) <= maxf(absf(a), absf(b)) * rel + 1.0e-6

## The id of `planet`'s job running `recipe`, or -1.
func _job_id(p: Node, planet: String, recipe: String) -> int:
	for j: Dictionary in p._jobs:
		if str(j.get("planet", "")) == planet and str(j.get("recipe", "")) == recipe:
			return int(j["id"])
	return -1

func _job_rate(jobs: Array, id: int) -> float:
	for j: Dictionary in jobs:
		if int(j.get("id", -1)) == id:
			return float(j.get("rate", -1.0))
	return -1.0

## The mass shown for `formula` in the Info tab's `layer` section, read off the rows as drawn.
func _comp_text(page: Node, layer_label: String, formula: String) -> String:
	var kids: Array = page._composition_container.get_children()
	for i in range(kids.size() - 1):
		var head = kids[i]
		if not (head is Button) or not str(head.text).ends_with(layer_label):
			continue
		for row in (kids[i + 1] as Node).get_children():
			if not (row is HBoxContainer):
				continue
			var left: Node = row.get_child(0)
			if str((left.get_child(1) as Label).text) == formula:
				return str((row.get_child(1).get_child(0) as Label).text)
	return ""

func _run() -> void:
	seed(20261116)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var rt: Node = root.get_node("ResearchTree")
	var ss: Node = root.get_node("SolarSystem")
	var Pp = load("res://ProductionPanel.gd")
	for n in load("res://ResearchTreeData.gd").build():
		rt.force_unlock(str(n.id))
	rt.resources["energy"] = 1.0e30
	var earth_roster: Array = (g.planet_buildings["earth"] as Array).duplicate()
	g._mark_prod_dirty()
	g._get_total_production()


	# ── PRODUCTION RATES ──
	var p: Node = g.production_panel
	p.set_planet("mars")
	p.set_planet("earth")
	var wheat: int = _job_id(p, "earth", "Wheat Cultivation")
	check(wheat >= 0, "a new run has a wheat line on Earth")
	check(_job_rate(p._jobs, wheat) == 3.6e12, "at 3.6e12 g/day: %s" % str(_job_rate(p._jobs, wheat)))
	var field: LineEdit = p._job_rate_labels.get(wheat, null)
	var slider: HSlider = field.get_parent().get_child(1) if field != null else null
	check(slider != null, "the wheat row has its slider")
	var lv: float = log(3.6e12) / log(10.0)
	check(absf(slider.value - lv) <= Pp.LOG_STEP,
		"the slider sits at the line's rate: %s vs %s" % [str(slider.value), str(lv)])
	check(_job_rate(p._jobs, wheat) == 3.6e12, "and building the row leaves the rate alone")
	slider.value = slider.value - Pp.LOG_STEP
	var nudged: float = _job_rate(p._jobs, wheat)
	check(nudged > 3.0e12 and nudged < 3.6e12,
		"one tick down is one step down, not a cut to the ceiling: %s" % str(nudged))
	field.text_submitted.emit("3.6T")
	check(_job_rate(p._jobs, wheat) == 3.6e12,
		"a typed 3.6T is the line's rate exactly: %s" % str(_job_rate(p._jobs, wheat)))
	check(_job_rate(g._production_jobs, wheat) == 3.6e12,
		"and Game runs it: %s" % str(_job_rate(g._production_jobs, wheat)))
	check(Pp._parse_rate(field.text) == 3.6e12, "the field reads back what is stored: %s" % field.text)
	field.text_submitted.emit("5e22")
	check(_job_rate(p._jobs, wheat) == 5.0e22,
		"a figure past the slider's end is kept as typed: %s" % str(_job_rate(p._jobs, wheat)))
	check(slider.max_value >= log(5.0e22) / log(10.0),
		"and the slider widens to it: max %s" % str(slider.max_value))
	check(Pp._parse_rate(field.text) == 5.0e22, "the field still reads back what is stored: %s" % field.text)
	field.text_submitted.emit("3.6T")
	check(_job_rate(g._production_jobs, wheat) == 3.6e12, "wheat is back where it started")
	# The new-job form.
	p._rate_label.text_submitted.emit("2.5T")
	var free_recipe: String = ""
	for r: Dictionary in p._all_recipes:
		if not p._recipe_running_here(str(r["name"])):
			free_recipe = str(r["name"])
			break
	p._selected_recipe_name = free_recipe
	p._on_add_pressed()
	var added: int = _job_id(p, "earth", free_recipe)
	check(added >= 0 and _job_rate(p._jobs, added) == 2.5e12,
		"the form adds a line at the typed rate: %s" % str(_job_rate(p._jobs, added)))
	if added >= 0:
		p._on_remove_pressed(added)
	# DISPLAY: the title names a moon.
	p.set_planet("earth_moon_0")
	check(str(p._title_label.text) == "Manufacturing — Luna", "the tab is titled: %s" % p._title_label.text)
	p.set_planet("earth")


	# ── KEEP LIMITS ──
	var inv: Dictionary = g._planet_inv("earth")
	inv["H2O"] = 1.0e9
	g.keep_limits = {}
	g.current_planet = "earth_moon_0"
	g._on_inventory_keep("H2O", 10.0)
	check(not g.keep_limits.has("earth_moon_0"), "a limit set on Luna is not kept under Luna's id")
	check(float((g.get_planet_data("earth")["keep_limits"] as Dictionary).get("H2O", -1.0)) == 10.0,
		"Earth's tab shows the limit on the water it holds")
	check(float((g.get_planet_data("earth_moon_0")["keep_limits"] as Dictionary).get("H2O", -1.0)) == 10.0,
		"and so does Luna's, whose stores are Earth's")
	check(float(inv.get("H2O", 0.0)) == 10.0, "the water is held to it: %s" % str(inv.get("H2O")))
	g.current_planet = "earth"
	g._on_inventory_keep("H2O", -1.0)
	check(g.keep_limits.is_empty(), "clearing it on Earth's tab clears it: %s" % str(g.keep_limits))
	inv["H2O"] = 1.0e9
	g._enforce_keep_limits()
	check(float(inv.get("H2O", 0.0)) == 1.0e9, "and the water is let be: %s" % str(inv.get("H2O")))
	# A save from before: a limit under the moon's id.
	g.keep_limits = {"earth_moon_0": {"H2O": 5.0, "CaO": 7.0}, "earth": {"H2O": 50.0}}
	var kl: Dictionary = g.get_planet_data("earth")["keep_limits"]
	check(float(kl.get("H2O", -1.0)) == 5.0 and float(kl.get("CaO", -1.0)) == 7.0,
		"a moon-keyed limit folds onto its planet, the lower winning: %s" % str(kl))
	check(not g.keep_limits.has("earth_moon_0"), "and is no longer kept under the moon")
	g.keep_limits = {}
	inv["H2O"] = 1.0e9


	# ── BROWNOUT READOUTS ──
	for phase in ["brownout", "healthy"]:
		if phase == "brownout":
			g.planet_buildings["earth"] = ["Mine", "Mine", "Mine", "Mine", "Mine", "Mine"]
		else:
			g.planet_buildings["earth"] = earth_roster.duplicate()
		g._mark_prod_dirty()
		g._get_total_production()
		if phase == "brownout":
			check(g._grid_ratio < 1.0e-6, "mines and no power is a brownout: %s" % str(g._grid_ratio))
		else:
			check(g._grid_ratio > 0.99, "Earth's own roster carries itself: %s" % str(g._grid_ratio))
		var shown: float = float(g.extraction_data("earth")["mine_rate"])
		var pd: Dictionary = g.get_planet_data("earth")
		var rows: float = 0.0
		for c: String in (pd["mined_resources"] as Dictionary):
			rows += float(pd["mined_resources"][c])
		var before: float = _held_at(g, "earth")
		g._accumulate_compounds(1.0)
		var landed: float = _held_at(g, "earth") - before
		check(_near(shown, landed, 1.0e-6),
			"%s: the Extraction header is what a day lands: %s vs %s g" % [phase, str(shown), str(landed)])
		check(_near(rows, landed, 1.0e-6),
			"%s: and so are the Inventory rows: %s vs %s g" % [phase, str(rows), str(landed)])
		if phase == "brownout":
			check(float(pd["compute"]) == 0.0, "with the grid down the Info tab's compute is zero: %s"
				% str(pd["compute"]))
		else:
			check(landed > 0.0 and float(pd["compute"]) > 0.0, "and with it up, both are running")


	# ── MATCH CRUST ──
	ss.paused = true
	g.select_planet("earth")
	var tabs: TabContainer = g._planet_tabs
	var page: Node = g._extraction_page
	tabs.current_tab = page.get_index()
	check(page.visible and str(page._planet) == "earth", "the Extraction tab is up on Earth")
	(page._sliders["Fe2O3"] as HSlider).value = 100.0
	check(float((g.extraction_focus.get("earth", {}) as Dictionary).get("Fe2O3", 0.0)) > 0.99,
		"dragging iron ore to the top sets Earth's allocation: %s" % str(g.extraction_focus.get("earth")))
	page._on_reset_pressed()
	check(not g.extraction_focus.has("earth"), "the reset clears it")
	check(str(page._planet) == "earth", "and the page is bound to Earth again: '%s'" % str(page._planet))
	var abund: Dictionary = {}
	for row: Dictionary in (g.extraction_data("earth")["rows"] as Array):
		abund[str(row["compound"])] = float(row["abundance"])
	check(absf(float(page._weights.get("Fe2O3", 1.0)) - float(abund.get("Fe2O3", 0.0))) < 1.0e-6,
		"the sliders show the crust at once, paused: iron ore at %s" % str(page._weights.get("Fe2O3")))
	(page._sliders["SiO2"] as HSlider).value = 80.0
	check(g.extraction_focus.has("earth") and not g.extraction_focus.has(""),
		"the next drag is Earth's: %s" % str(g.extraction_focus.keys()))
	g.set_extraction_focus("", {"SiO2": 1.0})
	check(not g.extraction_focus.has(""), "nothing is stored for no world")
	g.set_extraction_focus("earth", {})
	# Tab switch while paused.
	tabs.current_tab = g.planet_info_page.get_index()
	var rate_before: float = float(page._mine_rate)
	for _i in range(10):
		g.planet_buildings["earth"].append("Mine")
	g._mark_prod_dirty()
	tabs.current_tab = page.get_index()
	var rate_now: float = float(g.extraction_data("earth")["mine_rate"])
	check(rate_now > rate_before and _near(float(page._mine_rate), rate_now),
		"switching back, paused, shows the mines as they are: %s vs %s (was %s)" % [
			str(page._mine_rate), str(rate_now), str(rate_before)])
	g.planet_buildings["earth"] = earth_roster.duplicate()
	g._mark_prod_dirty()


	# ── DISPLAY: the composition follows mining ──
	tabs.current_tab = g.planet_info_page.get_index()
	g.planet_info_page.set_planet_info(g.get_planet_data("earth"))
	await process_frame
	var ch4_before: String = _comp_text(g.planet_info_page, "Crust", "CH4")
	check(ch4_before != "", "the Info tab lists Earth's crustal methane")
	g.set_extraction_focus("earth", {"CH4": 1.0})
	g._get_total_production()
	# A third of what is left: enough to move the figure, not enough to take the row away.
	var ch4_left: float = float(g._layer_remaining("earth", "crust").get("CH4", 0.0))
	g._accumulate_compounds(ch4_left / 3.0 / float(g.extraction_data("earth")["mine_rate"]))
	g.set_extraction_focus("earth", {})
	g.planet_info_page.set_planet_info(g.get_planet_data("earth"))
	await process_frame
	var ch4_after: String = _comp_text(g.planet_info_page, "Crust", "CH4")
	check(ch4_after != "" and ch4_after != ch4_before,
		"and shows it going as it is mined: %s -> %s" % [ch4_before, ch4_after])
	ss.paused = false


	# ── SWARM ROOM ──
	g.planet_buildings["sun"] = []
	g.build_queue.erase("sun")
	g._pending_swarm = 0
	g.solar_satellites_deployed = g._swarm_max()
	g._mark_prod_dirty()
	check(g.swarm_room() == 0, "the swarm is full")
	check(g.build_room("sun", g.SWARM_BUILDING) == 0, "so there is no room for an array")
	g.current_planet = "sun"
	var listed: bool = false
	for e: Dictionary in g._get_catalog_for_display():
		if int(e.get("swarm_panels", 0)) > 0:
			listed = true
			check(int(e["build_room"]) == 0, "%s offers no room in the catalogue: %d" % [
				str(e["name"]), int(e["build_room"])])
	check(listed, "the arrays are in the Sun's catalogue")
	check(not g.try_build("sun", g.SWARM_BUILDING), "and try_build agrees")
	g.solar_satellites_deployed = g._swarm_max() - 3
	g._mark_prod_dirty()
	check(g.build_room("sun", g.SWARM_BUILDING) == 3, "three slots free are room for three: %d"
		% g.build_room("sun", g.SWARM_BUILDING))
	g.solar_satellites_deployed = 0
	g.current_planet = "earth"
	g._mark_prod_dirty()


	# ── LINK FUEL ──
	g.planet_buildings.erase("venus")
	(g._planet_inv("venus") as Dictionary).erase("EnrichedU")
	g._establish_colony_base("venus")
	# A colony lands with fuel for its reactors; take it away so they start dry.
	(g._planet_inv("venus") as Dictionary).erase("EnrichedU")
	g._consume_fuel(1.0)
	var off_dry: float = float(g._off_world_energy)
	g._prod_planet.clear()
	g._mark_prod_dirty()
	g._recompute_production_cache()
	check(_near(off_dry, float(g._off_world_energy)),
		"dry reactors on Venus are not offered to the link: %s vs %s W after a rebuild" % [
			str(off_dry), str(g._off_world_energy)])
	g._add_stockpile("EnrichedU", 1.0e15, "venus")
	g._consume_fuel(1.0)
	var off_fed: float = float(g._off_world_energy)
	check(off_fed > off_dry + 1.0e9, "fed, they are, the tick they are fed: %s -> %s W" % [
		str(off_dry), str(off_fed)])
	g._prod_planet.clear()
	g._mark_prod_dirty()
	g._recompute_production_cache()
	check(_near(off_fed, float(g._off_world_energy)),
		"as a rebuild would say: %s vs %s W" % [str(off_fed), str(g._off_world_energy)])
	g.planet_buildings.erase("venus")
	g._mark_prod_dirty()


	# ── AUTOMATION ──
	for res in ["Rocket", "Propellant", "Steel", "Al", "Microchip"]:
		g._add_stockpile(res, 1.0e20, "earth")
	g._automation_rules = [{"type": "launch", "enabled": true, "mission": "Research Probe",
		"origin": "earth", "target": "mars", "keep": 10, "fuel": "Propellant", "arrival": "orbit"}]
	var probes0: int = g._count_active_launches("Research Probe", "earth", "mars")
	g._user_speed_mult = 1.0e6
	ss.seconds_per_day = g.TIMESCALE_BASE / 1.0e6
	var spd: float = ss.seconds_per_day
	check(spd < g.FAST_THRESHOLD, "the clock is in fast mode: %s s/day" % str(spd))
	g.time_accum = 0.0
	var year0: int = g.year
	ss.paused = false
	ss.ui_paused = false
	paused = false
	g._process(spd * 365.25 * 1.5)
	check(g.year == year0 + 1, "the frame crossed a year: %d -> %d" % [year0, g.year])
	var probes1: int = g._count_active_launches("Research Probe", "earth", "mars")
	check(probes1 == probes0 + 1, "and the standing order started one launch, not two: %d -> %d"
		% [probes0, probes1])
	g._automation_rules = []
	g.set_speed_tier(0)


	# ── RECIPES ──
	var pools: Array = g.GLOBAL_POOLS
	for r: Dictionary in RecipeData.RECIPES:
		var outs: Dictionary = r.get("outputs", {})
		var ins: Dictionary = r.get("inputs", {})
		var m_in: float = 0.0
		var m_out: float = 0.0
		for k: String in ins:
			if not pools.has(k):
				m_in += float(ins[k])
		for k: String in outs:
			check(not pools.has(k), "%s outputs a real compound, not %s" % [str(r["name"]), k])
			if not pools.has(k):
				m_out += float(outs[k])
		if str(r.get("category", "")) != "agriculture":
			check(m_out <= m_in * (1.0 + 1.0e-9),
				"%s makes no more than it eats: %s g from %s g" % [str(r["name"]), str(m_out), str(m_in)])


	# ── TIERS ──
	var wrong: Array = []
	for n in rt.nodes.values():
		var want: int = 0
		for pid in n.prerequisites:
			if rt.nodes.has(pid):
				want = maxi(want, int(rt.nodes[pid].tier) + 1)
		if int(n.tier) != want:
			wrong.append("%s %d/%d" % [str(n.id), int(n.tier), want])
	check(wrong.is_empty(), "every tier is one past its deepest prerequisite: %d wrong %s" % [
		wrong.size(), str(wrong.slice(0, 5))])


	# ── DISPLAY: lineages ──
	var etd = load("res://EvolutionTreeData.gd")
	var seen: Dictionary = {}
	for mid: String in load("res://planet_data.gd").MOON_NAMES:
		var ep: String = etd.epithet_for(mid)
		check(not seen.has(ep), "%s's lineage is its own, not %s's: %s" % [mid, str(seen.get(ep, "")), ep])
		seen[ep] = mid
	check(etd.epithet_for("earth_moon_0") == "selenian", "Luna's is still selenian")
	check(etd.epithet_for("sun") != "sun", "solar orbit's has a word: %s" % etd.epithet_for("sun"))

	print("FAILS: %d" % fails)
	quit()
