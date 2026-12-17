extends SceneTree

## The grid, the mines and the stores report what is actually there.
##
## ── What was wrong ──
##
## THROTTLE. The energy boosts multiplied everything generated, off-world power included, and the
## link then took away only the unboosted part it could not carry.  The boost's share of every
## stranded watt arrived anyway: 1e15 W offered down a 2 TW link landed 1.1e15.
##
## SWARM. The grid added the swarm as the last rebuild rated it and offered the link the live
## figure, so the two parted as the Sun's light moved: a dimmer star put 1e22 W on the grid from
## nowhere, a brighter one browned it out.  Nothing rebuilt the cache when the light drifted
## (ageing, lifting, husbandry), and a Sunshade only dimmed the collectors at the rebuild after
## the one that counted it.
##
## IDLE ARRAYS. A Swarm Collector Array idled on the Active slider stopped paying upkeep and went
## on beaming its full power.
##
## CAPACITY. The Production tab's pools were keyed off the demand map's "planet|pool" keys as if
## they were planets, which wrote junk entries and overwrote Earth's arable pool with a factory
## floor's capacity and no demand.  A job on a world with no roster got no capacity at all.  And
## with no jobs running, every world read "No capacity here".  (The fix gave a world with no roster
## BASE_MC of its own; the economy audit took that back, since nobody staffed it, and gave it to
## every world with something built on it instead.)
##
## STAFFING. The labour force counted interstellar colonists as hands on the home factory floor.
##
## MINES. They went on filling the stores in a brownout, and dug more than a deposit held in a
## long slice; once a crust was gone production.minerals went on adding to the Matter pool.
## Lifted hydrogen went into the Sun's stores without reaching the Matter pool.
##
## STORES. A moon's goods are kept under its planet's key, but the item count, the spending and
## the launch panels' stock maps read the moon's own id: Robots at a Titan colony counted as
## none, and Luna could never launch.
##
## READOUTS. The star-lifting notice printed an infinite year below 0.5 M☉.  The natural/built
## capacity split left out the stock and what is left of the ground, so it did not add up to the
## total, and the growth rate left out the stock's growth multiplier.  The extraction readouts
## split over the crust as it was, so a dug-out deposit still showed as arriving.  The planet
## page's "link full" warning read two fields nothing set.
##
## ── What is asserted ──
##
## THROTTLE. With the link full and the boosts above one, doubling what the swarm offers does not
## change the grid's energy.
##
## SWARM. A cache that has not been told the star changed still adds and offers one swarm figure:
## no jump when the Sun dims, no brownout when it brightens.  The frame's production pass notices
## a drift past the tolerance and rebuilds to what a rebuild from scratch gives, re-rating the
## Sun without recounting its roster; a century's drift does not.  One rebuild that counts a new
## shade gives the shaded figure.
##
## IDLE ARRAYS. Arrays switched off beam nothing and still hold their lane slots.
##
## CAPACITY. No pool key is a pool of a pool, Earth's arable pool carries the wheat line, a job on
## a world with nothing built gets no floor and one with a roster but no factories runs, and with
## no jobs Earth still has its capacity.
##
## STAFFING. An interstellar colony's people do not move the staffing fraction.
##
## MINES. A browned-out grid deposits nothing.  A crust dug to its last tonnes gives what it had
## and no more, and the Matter pool moves by exactly what landed in the stores.  Lifted hydrogen
## moves the Matter pool by its own mass.
##
## STORES. A Titan colony's Robots count and can be spent; Luna settled beside Earth does not
## double Earth's stores; every moon origin is in both launch stock maps, at its planet's stores.
##
## READOUTS. The lifting notice below 0.5 M☉ prints no infinity.  The split adds up to the
## capacity on a part-dismantled Earth, on both pages.  The growth shown is the growth
## _update_population then produces.  A dug-out deposit is not offered on the Extraction page and
## reads zero on the planet page.  The Sun's page carries the link figures when the link is full.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	_run.call_deferred()

## Every gram held in every world's stores.
func _held(g: Node) -> float:
	var t: float = 0.0
	for p: String in g.compound_inventory:
		var inv: Dictionary = g.compound_inventory[p]
		for k: String in inv:
			t += float(inv[k])
	return t

func _held_at(g: Node, key: String) -> float:
	var t: float = 0.0
	for k: String in (g.compound_inventory.get(key, {}) as Dictionary):
		t += float(g.compound_inventory[key][k])
	return t

## The grid's always-on generation as a rebuild of every world from nothing gives it.
func _fresh_energy(g: Node) -> float:
	g._prod_planet.clear()
	g._mark_prod_dirty()
	g._recompute_production_cache()
	return float(g._bld_energy)

func _run() -> void:
	seed(20261115)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var rt: Node = root.get_node("ResearchTree")
	var ss: Node = root.get_node("SolarSystem")
	var SD = load("res://stock_data.gd")
	for n in load("res://ResearchTreeData.gd").build():
		rt.force_unlock(str(n.id))
	rt.resources["energy"] = 1.0e30
	var earth_roster: Array = (g.planet_buildings["earth"] as Array).duplicate()
	g._mark_prod_dirty()
	g._get_total_production()

	# ── CAPACITY ──
	g._production_jobs = []
	g._process_production(0.0)
	var cap0: Dictionary = g._last_mc_state.get("earth", {})
	check(float(cap0.get("capacity", 0.0)) > 0.0,
		"with no jobs running Earth still has its capacity: %s" % str(cap0))
	g.planet_buildings.erase("venus")
	g._mark_prod_dirty()
	g._add_stockpile("Fe2O3", 1.0e12, "venus")
	g._add_stockpile("Coal", 1.0e12, "venus")
	g._production_jobs = [
		{"id": 9001, "recipe": "Wheat Cultivation", "planet": "earth", "rate": 1.0},
		{"id": 9002, "recipe": "Iron Smelting", "planet": "venus", "rate": 1.0},
	]
	g._get_total_production()
	var fe0: float = g._get_stockpile("Fe", "venus")
	g._process_production(1.0)
	var mc: Dictionary = g._last_mc_state
	for k in mc:
		check(str(k).count("|") <= 1, "no pool key names a pool of a pool: %s" % str(k))
	var farm: Dictionary = mc.get("earth|farm", {})
	check(float(farm.get("demand", 0.0)) > 0.0,
		"Earth's arable pool carries the wheat line's demand: %s" % str(farm))
	var want_farm: float = g._pool_built("farm", "earth") * g._automation_factor() * g._mc_staffing()
	check(absf(float(farm.get("capacity", -1.0)) - want_farm) <= want_farm * 1.0e-9,
		"at Earth's arable capacity, not a factory floor's: %s vs %s" % [
			str(farm.get("capacity")), str(want_farm)])
	# Nothing built on Venus, and nobody there: no factory floor, so the line makes nothing.  It
	# used to run on a BASE_MC nobody staffed (verify_econ_audit).
	check(float((mc.get("venus", {}) as Dictionary).get("capacity", 0.0)) == 0.0,
		"a world with nothing built has no floor: %s" % str(mc.get("venus", {})))
	check(g._get_stockpile("Fe", "venus") == fe0, "and a job there makes nothing")
	# One structure there, and its manual capacity is on the labour bill and the line runs.
	g.planet_buildings["venus"] = ["Mine"]
	g._mark_prod_dirty("venus")
	g._get_total_production()
	g._process_production(1.0)
	check(float((g._last_mc_state.get("venus", {}) as Dictionary).get("capacity", 0.0)) > 0.0,
		"a world with a roster and no factories still has its manual capacity")
	check(g._get_stockpile("Fe", "venus") > fe0, "and a job there runs: %s -> %s g of iron" % [
		str(fe0), str(g._get_stockpile("Fe", "venus"))])
	g.planet_buildings.erase("venus")
	g._mark_prod_dirty("venus")
	g._get_total_production()
	g._production_jobs = []

	# ── STAFFING ──
	var earth_pop: float = float(g.world_pop["earth"])
	g.world_pop["earth"] = 1.0e3
	g.stats["current_population"] = 1.0e3
	var staff_home: float = g._mc_staffing()
	check(staff_home < 0.99, "a thousand people cannot staff Earth's industry: %s" % str(staff_home))
	g.world_pop["Tau Ceti"] = 1.0e12
	g.stats["current_population"] = 1.0e3 + 1.0e12
	check(absf(g._mc_staffing() - staff_home) < 1.0e-12,
		"and a trillion colonists four hundred years away do not help: %s vs %s" % [
			str(g._mc_staffing()), str(staff_home)])
	g.world_pop.erase("Tau Ceti")
	g.world_pop["earth"] = earth_pop
	g.stats["current_population"] = earth_pop

	# ── MINES in a brownout ──
	g.planet_buildings["earth"] = ["Mine", "Mine", "Mine", "Mine", "Mine", "Mine"]
	g._mark_prod_dirty()
	g._get_total_production()
	check(g._grid_ratio < 0.01, "mines and no power is a brownout: %s" % str(g._grid_ratio))
	var held_dark: float = _held_at(g, "earth")
	g._accumulate_compounds(10.0)
	check(_held_at(g, "earth") == held_dark,
		"a browned-out grid lifts no ore: %s -> %s g" % [str(held_dark), str(_held_at(g, "earth"))])
	g.planet_buildings["earth"] = earth_roster.duplicate()
	g._mark_prod_dirty()
	g._get_total_production()
	check(g._grid_ratio > 0.99, "Earth's own roster carries itself: %s" % str(g._grid_ratio))

	# ── THROTTLE ──
	var mult: float = (1.0 + rt.get_boost("energy_production")) * g._policy_energy_mult()
	check(mult > 1.05, "the boosts are above one: %s" % str(mult))
	g.planet_buildings["sun"] = []
	g.solar_satellites_deployed = 100
	g._mark_prod_dirty()
	var e100: float = float(g._get_total_production()["energy"])
	check(float(g._link_offered) > float(g._link_delivered) * 100.0,
		"a hundred panels swamp the unaided link: %s offered, %s carried" % [
			Units.format_si(g._link_offered, "W"), Units.format_si(g._link_delivered, "W")])
	g.solar_satellites_deployed = 200
	g._mark_prod_dirty()
	var e200: float = float(g._get_total_production()["energy"])
	# Loose, because the swarm's 1e23 W is added and taken away again around the home grid's
	# 1e12, which costs the sum its last few digits.  Without the fix the gap is the boost's cut
	# of a hundred panels, ten orders of magnitude past this.
	check(absf(e200 - e100) <= absf(e100) * 1.0e-4,
		"a full link delivers the same however much more is offered: %s vs %s" % [
			Units.format_si(e200, "W"), Units.format_si(e100, "W")])

	# ── SWARM: one figure, added and offered ──
	var swarm_sun: Array = []
	for _i in range(10):
		swarm_sun.append(g.SWARM_BUILDING)
	g.planet_buildings["sun"] = swarm_sun
	var mars: Array = []
	for _i in range(40):
		mars.append("Solar Farm")
	g.planet_buildings["mars"] = mars
	g._mark_prod_dirty()
	var e0: float = float(g._get_total_production()["energy"])
	var ratio0: float = g._grid_ratio
	# The star changes and nothing has rebuilt yet — what every read between a change and the
	# next rebuild sees.
	ss.set_star_mass(0.8)
	g._combine_production()
	check(float(g._cached_prod["energy"]) <= e0 * (1.0 + 1.0e-6) + 1.0,
		"a dimmer star puts no power on the grid from nowhere: %s vs %s" % [
			Units.format_si(float(g._cached_prod["energy"]), "W"), Units.format_si(e0, "W")])
	ss.reset_star()
	g.year += 5_000_000
	g._combine_production()
	check(g._grid_ratio >= ratio0 - 1.0e-9,
		"nor a brighter one a brownout: grid at %s, was %s" % [str(g._grid_ratio), str(ratio0)])
	g.year -= 5_000_000

	# ── SWARM: the drift is noticed ──
	g._prod_planet.clear()
	g._mark_prod_dirty()
	g._get_total_production()
	var sun_tally: Dictionary = g._prod_planet["sun"]["tally"]
	var rec_before: Dictionary = g._prod_planet["sun"]
	var sf_before: float = float(g._prod_solar_factor)
	g.year += 100
	g._get_total_production()
	check(float(g._prod_solar_factor) == sf_before and is_same(g._prod_planet["sun"], rec_before),
		"a century of the Sun's drift is inside the tolerance and rebuilds nothing")
	g.year -= 100
	ss.set_star_mass(0.8)
	g._get_total_production()
	check(not is_same(g._prod_planet["sun"], rec_before), "a dimmer star re-rates the Sun")
	check(is_same(g._prod_planet["sun"]["tally"], sun_tally),
		"without recounting its roster")
	check(absf(float(g._bld_swarm) - float(g._swarm_power())) <= float(g._swarm_power()) * 1.0e-9,
		"the swarm is rated to the dimmer star: %s vs %s" % [
			Units.format_si(float(g._bld_swarm), "W"), Units.format_si(float(g._swarm_power()), "W")])
	var drifted: float = float(g._bld_energy)
	check(absf(drifted - _fresh_energy(g)) <= absf(drifted) * 1.0e-9,
		"and so are the Solar Farms: %s, a rebuild from scratch gives %s" % [
			Units.format_si(drifted, "W"), Units.format_si(float(g._bld_energy), "W")])
	ss.reset_star()

	# ── SWARM: a shade counts in the rebuild that counts it ──
	var unshaded: float = _fresh_energy(g)
	g.planet_buildings["sun"] = swarm_sun.duplicate()
	for _i in range(5000):
		(g.planet_buildings["sun"] as Array).append("Sunshade Constellation")
	g._mark_prod_dirty("sun")
	g._recompute_production_cache()
	var once: float = float(g._bld_energy)
	check(ss.insolation_mult() < 0.95, "the shades intercept light: %s" % str(ss.insolation_mult()))
	check(once < unshaded, "one rebuild dims the farms: %s vs %s" % [
		Units.format_si(once, "W"), Units.format_si(unshaded, "W")])
	check(absf(once - _fresh_energy(g)) <= absf(once) * 1.0e-9,
		"to exactly the shaded figure: %s vs %s" % [
			Units.format_si(once, "W"), Units.format_si(float(g._bld_energy), "W")])
	g.planet_buildings["sun"] = swarm_sun
	g._mark_prod_dirty("sun")
	g._recompute_production_cache()
	check(absf(float(g._bld_energy) - unshaded) <= absf(unshaded) * 1.0e-9,
		"and taking them down puts it back in one: %s vs %s" % [
			Units.format_si(float(g._bld_energy), "W"), Units.format_si(unshaded, "W")])

	# ── READOUTS: the link warning ──
	g._get_total_production()
	var sun_d: Dictionary = g.get_planet_data("sun")
	check(float(sun_d.get("link_offered", 0.0)) > float(sun_d.get("link_delivered", 0.0)) + 1.0,
		"the Sun's page carries what the full link strands: %s offered, %s carried" % [
			str(sun_d.get("link_offered")), str(sun_d.get("link_delivered"))])
	check(not g.get_planet_data("earth").has("link_offered"),
		"Earth's grid is local and has no link figures")

	# ── IDLE ARRAYS ──
	g.solar_satellites_deployed = 0
	var arrays: Array = []
	for _i in range(100):
		arrays.append(g.SWARM_BUILDING)
	g.planet_buildings["sun"] = arrays
	g._mark_prod_dirty()
	g._recompute_production_cache()
	check(g._swarm_power() > 0.0, "a hundred arrays beam power")
	g.set_active_count("sun", g.SWARM_BUILDING, 0)
	g._recompute_production_cache()
	check(g._swarm_power() == 0.0 and float(g._bld_swarm) == 0.0,
		"switched off, they beam nothing: %s" % Units.format_si(g._swarm_power(), "W"))
	check(g.swarm_panels() == 100, "and still hold their slots: %d" % g.swarm_panels())
	g.set_active_count("sun", g.SWARM_BUILDING, 100)
	g.planet_buildings["sun"] = []
	g._mark_prod_dirty()

	# ── READOUTS: a dug-out deposit ──
	g.planet_buildings["mars"] = ["Mine", "Mine", "Mine"]
	g._mark_prod_dirty()
	g._get_total_production()
	var mcrust: Dictionary = (g._body_composition("mars") as Dictionary)["crust"]
	var gone: String = ""
	for c: String in mcrust:
		if gone == "" or float(mcrust[c]) > float(mcrust[gone]):
			gone = c
	g._record_removed("mars", "crust", gone, float(mcrust[gone]))
	var listed: bool = false
	for row: Dictionary in (g.extraction_data("mars")["rows"] as Array):
		if str(row["compound"]) == gone:
			listed = true
	check(not listed, "the Extraction page does not offer %s, which is dug out" % gone)
	var mined: Dictionary = g.get_planet_data("mars")["mined_resources"]
	check(float(mined.get(gone, -1.0)) == 0.0,
		"and the planet page shows none arriving: %s" % str(mined.get(gone)))
	var had: float = g._get_stockpile(gone, "mars")
	g._accumulate_compounds(1.0)
	check(g._get_stockpile(gone, "mars") == had, "which is what the mines deliver")

	# ── MINES: a crust dug to its last tonnes ──
	g.planet_buildings["mercury"] = ["Mine", "Mine", "Mine", "Mine", "Mine"]
	var hcrust: Dictionary = (g._body_composition("mercury") as Dictionary)["crust"]
	for c: String in hcrust:
		g._record_removed("mercury", "crust", c, maxf(0.0, float(hcrust[c]) - 1.0e6))
	g._mark_prod_dirty()
	var left: float = g._layer_mass_left("mercury", "crust")
	check(left > 0.0 and left <= 1.0e6 * float(hcrust.size()), "Mercury's crust is nearly gone: %s g" % str(left))
	var days: float = 1.0e6
	g._get_total_production()
	var pool0: float = float(rt.resources["minerals"])
	var held0: float = _held(g)
	var merc0: float = _held_at(g, "mercury")
	# The mines mirror what they dig into the Matter pool themselves; _process no longer adds
	# production.minerals for the slice (they run before it is worked out).
	g._accumulate_compounds(days)
	var got: float = _held_at(g, "mercury") - merc0
	check(got <= left * (1.0 + 1.0e-9) and got >= left * (1.0 - 1.0e-9),
		"Mercury gives what it had and no more: %s g of %s" % [str(got), str(left)])
	check(g._layer_mass_left("mercury", "crust") <= left * 1.0e-9,
		"and is dug out: %s g left" % str(g._layer_mass_left("mercury", "crust")))
	var gained: float = _held(g) - held0
	var moved: float = float(rt.resources["minerals"]) - pool0
	check(absf(moved - gained) <= absf(gained) * 1.0e-6,
		"the Matter pool moves by what landed in the stores: %s vs %s g" % [str(moved), str(gained)])
	g.planet_buildings.erase("mercury")
	g._mark_prod_dirty()

	# ── STORES: moons ──
	g.colonized_planets.append("saturn_moon_0")
	check(not g.colonized_planets.has("saturn"), "Titan is settled and Saturn is not")
	var robots0: float = g._player_item_count("Robot")
	g._add_stockpile("Robot", 5.0e5, "saturn_moon_0")
	check(absf(g._player_item_count("Robot") - robots0 - 5.0e5) < 1.0e-6,
		"Robots landed at Titan are on hand: %s" % str(g._player_item_count("Robot") - robots0))
	check(g._consume_player_item("Robot", robots0 + 5.0e5), "and can be spent")
	check(g._get_stockpile("Robot", "saturn_moon_0") < 1.0e-6, "out of Titan's stores")
	g._add_stockpile("Rocket", 1.0e6, "earth")
	g._add_stockpile("Rocket", 2.0e6, "saturn_moon_0")
	var rockets: float = g._get_stockpile("Rocket", "earth") + g._get_stockpile("Rocket", "saturn")
	g.colonized_planets.append("earth_moon_0")
	check(absf(g._player_item_count("Rocket") - rockets) < 1.0e-6,
		"Luna settled beside Earth does not double Earth's stores: %s vs %s" % [
			str(g._player_item_count("Rocket")), str(rockets)])
	var stock: Dictionary = g._build_launch_stock()
	var sats: Dictionary = g._build_satellite_stock()
	for e: Array in g.launch_endpoints():
		var id: String = str(e[1])
		check(stock.has(id) and sats.has(id), "%s is in both launch stock maps" % id)
	check(float((stock.get("earth_moon_0", {}) as Dictionary).get("Rocket", 0.0))
			== g._get_stockpile("Rocket", "earth"),
		"Luna launches on Earth's rockets: %s" % str((stock.get("earth_moon_0", {}) as Dictionary).get("Rocket")))
	check(float((stock.get("saturn_moon_0", {}) as Dictionary).get("Rocket", 0.0)) == 2.0e6,
		"Titan on Saturn's stores")
	check(float((stock.get("mars_moon_0", {}) as Dictionary).get("Rocket", -1.0))
			== g._get_stockpile("Rocket", "mars"),
		"and an unsettled moon on its planet's")
	g.colonized_planets.erase("saturn_moon_0")
	g.colonized_planets.erase("earth_moon_0")

	# ── READOUTS: the capacity split ──
	var ecomp: Dictionary = g._body_composition("earth")
	g._body_removed.erase("earth")
	for layer: String in ecomp:
		for c: String in (ecomp[layer] as Dictionary):
			g._record_removed("earth", layer, c, float((ecomp[layer] as Dictionary)[c]) * 0.9)
	var ps: Dictionary = g._population_stats("earth")
	var k_earth: float = float(ps["capacity"])
	var split_sum: float = float(ps["natural_capacity"]) + float(ps["artificial_capacity"])
	check(k_earth > 0.0 and absf(split_sum - k_earth) <= k_earth * 1.0e-9,
		"a tenth of Earth left: natural and built add up to the capacity: %s vs %s" % [
			str(split_sum), str(k_earth)])
	var pd: Dictionary = g.get_planet_data("earth")
	var pd_sum: float = float(pd["natural_capacity"]) + float(pd["artificial_capacity"])
	check(absf(pd_sum - g._world_capacity("earth")) <= k_earth * 1.0e-9,
		"and on the planet page: %s vs %s" % [str(pd_sum), str(g._world_capacity("earth"))])
	g._body_removed.erase("earth")
	g._pop_cap_mult_cache = -1.0

	# ── READOUTS: the growth rate ──
	g._world_stock["earth"] = SD.set_traits(SD.baseline(), ["rapid_maturation"])
	check(SD.growth_mult_of(g.stock_of("earth")) > 2.0, "Earth's stock is quick to breed")
	var k: float = g._world_capacity("earth")
	g.world_pop["earth"] = floorf(k * 0.5)
	g.stats["current_population"] = float(g.world_pop["earth"])
	var p0: float = float(g.world_pop["earth"])
	var shown: float = float(g._population_stats("earth")["growth"])
	g._update_population(1.0)
	var grew: float = (float(g.world_pop["earth"]) - p0) / p0 * 365.25 * 100.0
	check(shown > 0.0 and absf(grew / shown - 1.0) < 0.01,
		"the growth shown is the growth that happens: %.4f %%/yr shown, %.4f %%/yr grown" % [shown, grew])
	g._world_stock.erase("earth")

	# ── MINES: lifted hydrogen ──
	g.planet_buildings["sun"] = ["Star Lifter"]
	g._mark_prod_dirty()
	g._get_total_production()
	rt.resources["energy"] = 1.0e30
	var pool_l: float = float(rt.resources["minerals"])
	var h2_0: float = g._get_stockpile("H2", "sun")
	g._run_star_lifters(1.0)
	var lifted: float = g._get_stockpile("H2", "sun") - h2_0
	check(lifted > 0.0, "the lifter lifts: %s g" % str(lifted))
	check(absf(float(rt.resources["minerals"]) - pool_l - lifted) <= lifted * 1.0e-9,
		"and the Matter pool counts it: %s vs %s g" % [
			str(float(rt.resources["minerals"]) - pool_l), str(lifted)])

	# ── READOUTS: lifting past helium ignition ──
	ss.set_star_mass(0.45)
	check(not ss.sun_fate_dates_known(), "at 0.45 M☉ there is no giant phase")
	g._pending_event_notifications.clear()
	g._announce_star_lifting(0.47)
	var notes: Array = g._pending_event_notifications
	check(not notes.is_empty(), "the milestone is announced")
	if not notes.is_empty():
		var desc: String = str((notes.back() as Dictionary)["desc"]).to_lower()
		check(desc.find("inf") < 0 and desc.find("nan") < 0,
			"with no infinite year in it: %s" % desc)
	g._pending_event_notifications.clear()
	ss.reset_star()
	g.planet_buildings["sun"] = []
	g._mark_prod_dirty()

	print("FAILS: %d" % fails)
	quit()
