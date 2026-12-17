extends SceneTree

## A world that has gone is gone everywhere, Earth included, and what is left of it is accounted
## for.
##
## ── What was wrong ──
##
## A GONE EARTH. _is_inhabited, _inhabited_worlds and _home_worlds checked only the Sun's
## engulfment list and treated Earth as always there.  A disassembled Earth was shown as inhabited,
## stayed an impact target (one that planted a Biomass Burner on nothing and divided the toll by a
## roster one too long), kept its base storage, and stayed a world a trade could go through and
## land at.
##
## STORAGE READOUT. The per-world storage figure gave the base allocation to any buildable body —
## solar orbit, Luna, every moon of a colony — while the pool gave it only to Earth and the
## colonised planets, so the worlds did not add up to the pool.
##
## DISASSEMBLY BILL. A tick was charged for its full rate even when the layer had less than that
## left, and the difference was never refunded: the last scrap of every layer cost a full tick.
##
## MOONS' STORES. A moon's stores are kept under its planet's key.  Taking the planet apart moved
## that store home, so a Titan colony lost its food to Earth when Saturn went.
##
## PRODUCTION LINES. A job on an engulfed or disassembled world kept running on the manual base
## capacity, drawing on the grid and filling the dead world's store.
##
## LINEAGE RECORDS. A gone world kept its colonisation year, stock and split threshold, so it was
## announced as a new lineage and the Population tab offered splices that could never finish.
##
## DISCOVERY. A colony's sequence clock reset to zero on each find, so one visit gave at most one
## trait however long it spanned; at the fastest timescales discovery ran hundreds of times slower
## in game time.
##
## COLONY BASE. Every colony was set down with three Mines, twenty-four Nuclear Plants and a Colony
## Dome, none of which can stand on a gas giant, and the reactors came with no fuel, so they made
## nothing.
##
## ── What is asserted ──
##
## COLONY BASE. A Colony Ship landing at Jupiter leaves only buildings that fit there, housing
## among them; one landing at Mars leaves reactors whose fuel is met in full.
##
## DISCOVERY. One pass of three and a half discovery periods gives a distinct colony a full genome.
##
## DISASSEMBLY BILL. A tick that finishes Mars's atmosphere costs the binding energy of what was
## left of it, not of a full tick's worth.
##
## PRODUCTION LINES and LINEAGE RECORDS. Engulfing Mercury drops its line and its lineage records.
## Put back, as an older save would hold them, the line produces nothing there, the world does not
## diverge, and no splice is offered or accepted.
##
## MOONS' STORES. Saturn taken apart under a Titan colony leaves Titan its food and sends none of it
## to Earth; Uranus with no settled moon still sends its stores home.
##
## STORAGE READOUT. Luna and solar orbit, with nothing built, contribute no storage; Mars does.
##
## A GONE EARTH. After Earth is taken apart it is not inhabited, not a home world, not an impact
## target, holds no base storage and is not a trade world; its stores reach a colony, so the goods
## on hand are unchanged; and an unanswered trade sent from Earth returns its goods to a colony.

var fails := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		print("FAIL: ", msg)

## Everything taken off `body` so far, by the removal ledger.
func _removed_from(g: Node, body: String) -> float:
	var t: float = 0.0
	var by_layer: Dictionary = g._body_removed.get(body, {})
	for layer in by_layer:
		for c in by_layer[layer]:
			t += float(by_layer[layer][c])
	return t

func _initialize() -> void:
	_run.call_deferred()

## Catalogued stars more than `min_ly` out, nearest first, that nobody lives at.
func _free_stars(g: Node, sm: Node, min_ly: float, n: int) -> Array:
	var out: Array = []
	for s: Dictionary in sm.all_stars():
		var nm: String = str(s["name"])
		if g.star_factions.has(nm) or g._col_star_set.has(nm) or g.is_cluster(nm):
			continue
		if g._star_distance_ly(nm) > min_ly:
			out.append(nm)
		if out.size() >= n:
			break
	return out

func _colonise_planet(g: Node, body: String) -> void:
	if not g.colonized_planets.has(body):
		g.colonized_planets.append(body)
	g.world_pop[body] = 1.0e6
	g.planet_buildings[body] = ["Mine", "Mine", "Colony Dome"]
	g.active_buildings[body] = {}
	g._mark_prod_dirty()

func _arrive(g: Node, id: int, target: String) -> void:
	g.active_launches.append({"id": id, "status": "active", "mission": "Colony Ship",
		"target": target, "origin": "earth",
		"end_year": g.year, "end_month": g.month, "end_day": g.day})

func _run() -> void:
	seed(20261116)
	root.get_node("GameSession").should_load_on_start = false
	change_scene_to_file("res://node_3d.tscn")
	for _i in range(45): await process_frame
	var g: Node = current_scene
	var rt: Node = root.get_node("ResearchTree")
	var sm = g.sidebar.star_map
	var SD = load("res://stock_data.gd")
	for n: ResearchNode in load("res://ResearchTreeData.gd").build():
		rt.force_unlock(str(n.id))
	rt.resources["energy"] = 1.0e17
	var base_min: float = float(g._PLANET_BASE_STORAGE["minerals"])


	# ── Colony base: what lands fits, and the reactors are fuelled ──
	g.active_launches = []
	_arrive(g, 9101, "jupiter")
	_arrive(g, 9102, "mars")
	g._process_launch_arrivals()
	check(g.colonized_planets.has("jupiter") and g.colonized_planets.has("mars"),
		"both Colony Ships found their colonies")
	var jup: Array = g.planet_buildings.get("jupiter", [])
	var misfit: Array = []
	for b in jup:
		if not g._fits_body(g._find_building_def(str(b)), "jupiter"):
			misfit.append(str(b))
	check(not jup.is_empty() and misfit.is_empty(),
		"everything set down at Jupiter can stand there: %s" % str(misfit))
	check(jup.has("Orbital Habitat"), "and the founders have somewhere to live: %s" % str(jup))
	check((g.planet_buildings.get("mars", []) as Array).has("Nuclear Plant"),
		"a rocky colony still gets its reactors")
	g._recompute_production_cache()
	check(g._world_capacity("jupiter") > 0.0, "so Jupiter holds people")
	g._consume_fuel(1.0)
	var mars_fac: float = float((g._fuel_factor.get("mars", {}) as Dictionary).get("Nuclear Plant", 0.0))
	check(mars_fac >= 0.999, "and their fuel is met: %s" % str(mars_fac))


	# ── Discovery keeps the whole span ──
	g._world_stock["mars"] = g.stock_of("__nobody__")
	g._colonized_year["mars"] = g.year - 2000000
	g._split_thresholds["mars"] = 500000
	g._advance_lineages(3.5 * float(SD.DISCOVER_YEARS))
	var mars_traits: Array = g.stock_of("mars")["traits"]
	check(mars_traits.size() == int(SD.MAX_TRAITS),
		"three and a half discovery periods in one pass write a full genome: %s" % str(mars_traits))


	# ── Disassembly pays for what it takes ──
	var atmo: Dictionary = g._body_composition("mars").get("atmosphere", {})
	var atmo_total: float = 0.0
	for c: String in atmo:
		atmo_total += float(atmo[c])
	var keep: float = 2.5e13 / atmo_total
	for c: String in atmo:
		g._record_removed("mars", "atmosphere", c, float(atmo[c]) * (1.0 - keep))
	g.atmospheric_co2.erase("mars")
	(g.planet_buildings["mars"] as Array).append("Planetary Disassembler")
	g._mark_prod_dirty("mars")
	g._recompute_production_cache()
	var ds: Dictionary = g.disassembly_state("mars")
	check(str(ds.get("layer", "")) == "atmosphere" and float(ds.get("rate", 0.0)) > 0.0,
		"Mars is being taken apart from its atmosphere: %s" % str(ds))
	var fair: float = float(ds["layer_left"]) * float(ds["j_per_gram"]) / float(g.DAY_SECONDS)
	check(float(ds["rate"]) > float(ds["layer_left"]) * 100.0, "and a day's rate far exceeds what is left")
	var e0: float = float(rt.resources["energy"])
	var r0: float = _removed_from(g, "mars")
	g._run_disassembly(1.0)
	var spent: float = e0 - float(rt.resources["energy"])
	var taken: float = _removed_from(g, "mars") - r0
	check(g._layer_mass_left("mars", "atmosphere") < 2.5e13 * 1.0e-6,
		"the atmosphere is finished in the tick: %s g left" % str(g._layer_mass_left("mars", "atmosphere")))
	# The rest of the day goes on into the crust (a frame used to stop at the end of a layer), and
	# what is paid is what was taken: the atmosphere's last at no more than its own price.
	check(taken > float(ds["layer_left"]) * 1.5, "and the day goes on into the crust: %s g taken" % str(taken))
	var fair_all: float = taken * float(ds["j_per_gram"]) / float(g.DAY_SECONDS)
	check(spent >= fair * (1.0 - 1.0e-6) and absf(spent - fair_all) <= fair_all * 1.0e-6,
		"and the bill is for what was taken: %s vs %s" % [str(spent), str(fair_all)])
	(g.planet_buildings["mars"] as Array).erase("Planetary Disassembler")
	g._mark_prod_dirty("mars")
	g._recompute_production_cache()


	# ── An engulfed world's lines and lineage go with it ──
	_colonise_planet(g, "mercury")
	g._colonized_year["mercury"] = g.year - 5000000
	g._split_thresholds["mercury"] = 500000
	g._world_stock["mercury"] = g.stock_of("__nobody__")
	var line: Dictionary = {"id": 9201, "recipe": "Iron Smelting", "planet": "mercury", "rate": 1.0e6}
	g._production_jobs.append(line.duplicate())
	g._destroy_engulfed_planets(0.5)
	check(g._world_gone("mercury"), "Mercury is engulfed")
	var on_mercury: int = 0
	for j in g._production_jobs:
		if str(j.get("planet", "")) == "mercury":
			on_mercury += 1
	check(on_mercury == 0, "its production line goes with it")
	check(not g._colonized_year.has("mercury") and not g._world_stock.has("mercury")
		and not g._split_thresholds.has("mercury"), "and its lineage records")
	# What a save written before that holds.
	g._production_jobs.append(line.duplicate())
	g._colonized_year["mercury"] = g.year - 5000000
	g._split_thresholds["mercury"] = 500000
	g._world_stock["mercury"] = g.stock_of("__nobody__")
	var minv: Dictionary = g._planet_inv("mercury")
	minv["Fe2O3"] = 1.0e12
	minv["Coal"] = 1.0e12
	var fe0: float = float(minv.get("Fe", 0.0))
	g._process_production(10.0)
	check(float(minv.get("Fe", 0.0)) == fe0 and float(minv["Fe2O3"]) == 1.0e12,
		"a line on a world that has gone produces nothing: %s Fe" % str(minv.get("Fe", 0.0)))
	check(not g._last_mc_state.has("mercury"), "and has no capacity there")
	g._check_population_splits()
	check(not g._variant_parent.has("mercury"), "a world that has gone does not diverge")
	var a_trait: String = str(SD.trait_ids()[0])
	check(g.splice_block_reason("mercury", a_trait) != "", "nor is a splice offered there")
	check(g.splice_trait("mercury", a_trait) != "", "or accepted")
	check(g.population_lineage_state("mercury").is_empty(), "and the Population tab shows no people")
	g._production_jobs = g._production_jobs.filter(func(j): return str(j.get("planet", "")) != "mercury")


	# ── A planet taken apart under a settled moon leaves the moon its stores ──
	_colonise_planet(g, "saturn")
	_colonise_planet(g, "saturn_moon_0")       # Titan
	var tinv: Dictionary = g._planet_inv("saturn_moon_0")
	tinv["Algae"] = 5.0e12
	var einv: Dictionary = g._planet_inv("earth")
	var earth_algae: float = float(einv.get("Algae", 0.0))
	g._finish_disassembly("saturn")
	check(float(g._planet_inv("saturn_moon_0").get("Algae", 0.0)) == 5.0e12,
		"Titan keeps its food when Saturn goes: %s" % str(g._planet_inv("saturn_moon_0").get("Algae", 0.0)))
	check(float(einv.get("Algae", 0.0)) == earth_algae, "and none of it lands on Earth")
	_colonise_planet(g, "uranus")
	g._planet_inv("uranus")["Ti"] = 7.0e9
	var earth_ti: float = float(einv.get("Ti", 0.0))
	g._finish_disassembly("uranus")
	check(absf(float(einv.get("Ti", 0.0)) - (earth_ti + 7.0e9)) < 1.0,
		"with no settled moon, a world's stores still come home")


	# ── Per-world storage agrees with the pool ──
	check(float(g._get_planet_storage_cap("earth_moon_0")["minerals"]) == 0.0,
		"Luna, unsettled and with nothing built, holds no storage: %s" % str(g._get_planet_storage_cap("earth_moon_0")))
	if not g.planet_buildings.has("sun") or (g.planet_buildings["sun"] as Array).is_empty():
		check(float(g._get_planet_storage_cap("sun")["minerals"]) == 0.0, "nor does solar orbit")
	check(float(g._get_planet_storage_cap("mars")["minerals"]) >= base_min, "a colony does")


	# ── A gone Earth ──
	check(not g.colonized_planets.has("earth_moon_0"), "Luna is not settled")
	einv["Steel"] = 3.0e9
	var steel_on_hand: float = g._player_item_count("Steel")
	g._finish_disassembly("earth")
	check(g._world_gone("earth"), "Earth is taken apart")
	check(not g._is_inhabited("earth") and not g._inhabited_worlds().has("earth"),
		"it is not inhabited: %s" % str(g._inhabited_worlds()))
	check(not bool(g._population_stats("earth")["inhabited"]), "and the Population tab says so")
	check(not g._home_worlds().has("earth"), "it is not a home world: %s" % str(g._home_worlds()))
	check(not g._impact_targets().has("earth"), "nor an impact target: %s" % str(g._impact_targets()))
	check(float(g._get_planet_storage_cap("earth")["minerals"]) == 0.0, "it holds no storage")
	var want_caps: float = 0.0
	for p in g.colonized_planets:
		want_caps += base_min
	for p: String in g.planet_buildings:
		for b in g.planet_buildings[p]:
			var stor: Dictionary = (g._bdef_cache.get(str(b), {}) as Dictionary).get("storage", {})
			want_caps += float(stor.get("minerals", 0.0))
	var got_caps: float = float(g._compute_storage_caps()["minerals"])
	check(absf(got_caps - want_caps) <= want_caps * 1.0e-9,
		"and the pool counts no base for it: %s vs %s" % [str(got_caps), str(want_caps)])
	check(absf(g._player_item_count("Steel") - steel_on_hand) <= steel_on_hand * 1.0e-9,
		"its stores reach a colony, so the goods on hand are unchanged: %s vs %s" % [
			str(g._player_item_count("Steel")), str(steel_on_hand)])
	var trades_from_earth: bool = false
	for w: Array in g._trade_worlds():
		if str(w[1]) == "earth":
			trades_from_earth = true
	check(not trades_from_earth, "it is not a world a trade can go through")
	var stars: Array = _free_stars(g, sm, 2.0, 1)
	check(stars.size() == 1, "there is an empty star to send to")
	var earth_steel: float = float(g._planet_inv("earth").get("Steel", 0.0))
	var held: float = g._player_item_count("Steel")
	g._resolve_trade({"target": str(stars[0]), "kind": "trade", "world": "earth", "own": false,
		"offer": {"Steel": 1000.0}, "request": {}, "start_year": float(g.year),
		"end_year": float(g.year)})
	check(float(g._planet_inv("earth").get("Steel", 0.0)) == earth_steel,
		"an unanswered proposal's goods do not land on the Earth that is gone")
	check(absf(g._player_item_count("Steel") - (held + 1000.0)) < 1.0e-3,
		"they come back to a colony: %s vs %s" % [str(g._player_item_count("Steel")), str(held + 1000.0)])

	print("FAILS: ", fails)
	quit()
